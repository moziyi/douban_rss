///|
/// Decode XML/HTML named and numeric character references.
/// Unknown entities are left untouched.
pub fn decode_xml_entities(input : String) -> String {
  let mut out = ""
  let mut rest = input
  let mut done = false
  while !done {
    match rest.find("&") {
      None => {
        out = out + rest
        done = true
      }
      Some(pos) => {
        out = out + rest[:pos].to_owned()
        let tail = rest[pos:].to_owned()
        match tail.find(";") {
          Some(semi) if semi > 1 && semi <= 12 =>
            match decode_entity(tail[1:semi].to_owned()) {
              Some(replacement) => {
                out = out + replacement
                rest = tail[semi + 1:].to_owned()
              }
              None => {
                out = out + "&"
                rest = tail[1:].to_owned()
              }
            }
          _ => {
            out = out + "&"
            rest = tail[1:].to_owned()
          }
        }
      }
    }
  }
  out
}

///|
fn decode_entity(entity : String) -> String? {
  match entity {
    "amp" => Some("&")
    "lt" => Some("<")
    "gt" => Some(">")
    "quot" => Some("\"")
    "apos" => Some("'")
    "nbsp" => Some(" ")
    _ =>
      if entity.has_prefix("#x") || entity.has_prefix("#X") {
        parse_codepoint(entity[2:].to_owned(), 16)
      } else if entity.has_prefix("#") {
        parse_codepoint(entity[1:].to_owned(), 10)
      } else {
        None
      }
  }
}

///|
fn parse_codepoint(digits : String, radix : Int32) -> String? {
  if digits.length() == 0 {
    return None
  }
  let mut value = 0
  let mut i = 0
  while i < digits.length() {
    let d = digit_value(digits[i].to_int(), radix)
    if d < 0 || value > 0x10FFFF {
      return None
    }
    value = value * radix + d
    i = i + 1
  }
  if value == 0 {
    return None
  }
  match value.to_char() {
    Some(ch) => Some(String::from_array([ch]))
    None => None
  }
}

///|
fn digit_value(code : Int32, radix : Int32) -> Int32 {
  if code >= 48 && code <= 57 {
    code - 48
  } else if radix == 16 && code >= 97 && code <= 102 {
    code - 97 + 10
  } else if radix == 16 && code >= 65 && code <= 70 {
    code - 65 + 10
  } else {
    -1
  }
}

///|
/// Unwrap `<![CDATA[ ... ]]>` if the whole value is a CDATA section.
pub fn unwrap_cdata(value : String) -> String {
  let s = value.trim().to_owned()
  if s.has_prefix("<![CDATA[") && s.has_suffix("]]>") {
    s[9:s.length() - 3].to_owned()
  } else {
    s
  }
}

///|
/// Return the text inside the first opening/closing pair of `tag`,
/// with CDATA unwrapped and XML entities decoded. Missing tags yield "".
pub fn tag_value(block : String, tag : String) -> String {
  match open_tag_end(block, tag, 0) {
    None => ""
    Some(content_start) => {
      let close = "</" + tag + ">"
      match block[content_start:].find(close) {
        None => ""
        Some(end_rel) =>
          decode_xml_entities(
            unwrap_cdata(
              block[content_start:content_start + end_rel].to_owned(),
            ),
          )
      }
    }
  }
}

///|
fn open_tag_end(block : String, tag : String, from : Int32) -> Int32? {
  let open = "<" + tag
  let mut search_from = from
  let mut result : Int32? = None
  let mut done = false
  while !done {
    match block[search_from:].find(open) {
      None => done = true
      Some(rel) => {
        let after = search_from + rel + open.length()
        if after >= block.length() {
          done = true
        } else {
          let next = block[after].to_int()
          if next == 62 || is_ascii_space(next) {
            match block[after:].find(">") {
              None => done = true
              Some(gt_rel) => {
                result = Some(after + gt_rel + 1)
                done = true
              }
            }
          } else {
            search_from = after
          }
        }
      }
    }
  }
  result
}

///|
/// Yield each `<item> ... </item>` block in feed order.
pub fn item_blocks(xml : String) -> Array[String] {
  let blocks : Array[String] = []
  let mut from = 0
  let open = "<item"
  let mut done = false
  while !done {
    match xml[from:].find(open) {
      None => done = true
      Some(rel) => {
        let start = from + rel
        let after = start + open.length()
        if after >= xml.length() {
          done = true
        } else {
          let next = xml[after].to_int()
          if next != 62 && !is_ascii_space(next) {
            from = after
          } else {
            match xml[after:].find(">") {
              None => done = true
              Some(gt) => {
                let content_start = after + gt + 1
                match xml[content_start:].find("</item>") {
                  None => done = true
                  Some(end_rel) => {
                    let end = content_start + end_rel + 7
                    blocks.push(xml[start:end].to_owned())
                    from = end
                  }
                }
              }
            }
          }
        }
      }
    }
  }
  blocks
}

///|
fn is_ascii_space(code : Int32) -> Bool {
  code == 32 || code == 9 || code == 10 || code == 13
}
