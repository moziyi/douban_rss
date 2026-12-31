///|
/// Split a Douban interest title into (action, subject title).
pub fn split_action(raw_title : String) -> (String, String) {
  let s = raw_title.trim().to_owned()
  let actions = [
    "读过", "想读", "在读", "看过", "想看", "在看", "听过", "想听",
    "在听", "玩过", "想玩", "在玩", "用过", "想用", "在用",
  ]
  for action in actions {
    if s.has_prefix(action) {
      return (action, s[action.length():].trim().to_owned())
    }
  }
  ("", s)
}

///|
/// Map a Douban subject link to a timeline category.
pub fn category_from_url(url : String) -> String {
  if url.find("music.douban.com") is Some(_) {
    "music"
  } else if url.find("movie.douban.com") is Some(_) {
    "movie"
  } else if url.find("book.douban.com") is Some(_) {
    "book"
  } else if url.find("game.douban.com") is Some(_) {
    "game"
  } else if url.find("douban.com/game/") is Some(_) {
    "game"
  } else {
    ""
  }
}

///|
fn extract_cover(description : String) -> String {
  let lower = description.to_lower()
  match lower.find("<img") {
    None => ""
    Some(img_pos) =>
      match lower[img_pos:].find("src=") {
        None => ""
        Some(src_rel) => {
          let after = img_pos + src_rel + 4
          let mut start = after
          while start < lower.length() && is_ascii_space(lower[start].to_int()) {
            start = start + 1
          }
          if start >= lower.length() {
            return ""
          }
          let quote = lower[start].to_int()
          if quote == 34 || quote == 39 {
            let content_start = start + 1
            let closing = if quote == 34 { "\"" } else { "'" }
            match description[content_start:].find(closing) {
              None => ""
              Some(end_rel) =>
                decode_xml_entities(
                  description[content_start:content_start + end_rel].to_owned(),
                )
            }
          } else {
            let mut end = start
            while end < description.length() {
              let ch = description[end].to_int()
              if ch == 62 || is_ascii_space(ch) {
                break
              }
              end = end + 1
            }
            decode_xml_entities(description[start:end].to_owned())
          }
        }
      }
  }
}

///|
fn extract_rating(description : String) -> String {
  match description.find("推荐:") {
    None =>
      match description.find("推荐：") {
        None => ""
        Some(pos) => clean_rating(description[pos + 3:].to_owned())
      }
    Some(pos) => clean_rating(description[pos + 3:].to_owned())
  }
}

///|
fn clean_rating(rest : String) -> String {
  let mut end = 0
  while end < rest.length() {
    let ch = rest[end].to_int()
    if ch == 60 || ch == 10 || ch == 13 {
      break
    }
    end = end + 1
  }
  decode_xml_entities(rest[:end].trim().to_owned())
}

///|
fn extract_id(guid : String) -> String {
  match guid.rev_find("/") {
    None => ""
    Some(slash) => {
      let tail = guid[slash + 1:].to_owned()
      if tail.length() == 0 {
        return ""
      }
      let mut i = 0
      while i < tail.length() {
        let ch = tail[i].to_int()
        if ch < 48 || ch > 57 {
          return ""
        }
        i = i + 1
      }
      tail
    }
  }
}

///|
/// Convert a Douban RSS XML document into timeline JSON.
/// Pure function: no I/O, deterministic for a given (xml, source_url) pair.
pub fn rss_to_timeline(xml : String, source_url : String) -> String {
  let channel = match channel_section(xml) {
    Some(section) => section
    None => xml
  }
  let header = match channel.find("<item") {
    None => channel
    Some(pos) => channel[:pos].to_owned()
  }
  let channel_title = tag_value(header, "title")
  let items : Array[Json] = []
  for block in item_blocks(channel) {
    let raw_title = tag_value(block, "title")
    let (action, title) = split_action(raw_title)
    let url = tag_value(block, "link")
    let description = tag_value(block, "description")
    let item : Json = {
      "id": extract_id(tag_value(block, "guid")),
      "title": title,
      "action": action,
      "category": category_from_url(url),
      "url": url,
      "cover": extract_cover(description),
      "rating": extract_rating(description),
      "published_at": parse_rfc2822_date(tag_value(block, "pubDate")),
      "comment": "",
    }
    items.push(item)
  }
  let timeline : Json = {
    "title": channel_title,
    "source_url": source_url,
    "items": items,
  }
  timeline.stringify()
}

///|
fn channel_section(xml : String) -> String? {
  let open = "<channel"
  match xml.find(open) {
    None => None
    Some(start) => {
      let after = start + open.length()
      let content_start = match xml[after:].find(">") {
        None => after
        Some(rel) => after + rel + 1
      }
      match xml[content_start:].find("</channel>") {
        None => Some(xml[content_start:].to_owned())
        Some(rel) => Some(xml[content_start:content_start + rel].to_owned())
      }
    }
  }
}
