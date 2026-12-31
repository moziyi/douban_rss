///|
/// Blackbox tests for the public MoonBit RSS -> timeline JSON API.
/// The fixture is an anonymized capture of the raw feed structure;
/// personal identifiers are replaced with placeholders.
const FEED_URL : String = "https://feed.example.test/interests"

///|
fn parse_json(s : String) -> Json {
  @json.parse(s) catch {
    (_ : @json.ParseError) => ({ "error": "parse" } : Json)
  }
}

///|
fn field(obj : Json, key : String) -> String {
  match obj {
    Object(map) =>
      match map.get(key) {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
}

///|
fn items_of(json_str : String) -> Array[Json] {
  match parse_json(json_str) {
    Object(map) =>
      match map.get("items") {
        Some(Array(items)) => items
        _ => []
      }
    _ => []
  }
}

///|
test "real feed produces 10 items in feed order" {
  let items = items_of(
    @douban_rss.rss_to_timeline(@fixtures.SAMPLE_XML, FEED_URL),
  )
  assert_eq(items.length(), 10)
  let ids = items.map(fn(item) { field(item, "id") })
  assert_eq(ids, [
    "5027396685", "5027396524", "5027396398", "4988313182", "4951491351", "4951491188",
    "4951491124", "4951490961", "4951490879", "4951490794",
  ])
}

///|
test "first item maps all fields exactly" {
  let items = items_of(
    @douban_rss.rss_to_timeline(@fixtures.SAMPLE_XML, FEED_URL),
  )
  assert_eq(field(items[0], "id"), "5027396685")
  assert_eq(field(items[0], "title"), "Insufficient Postage")
  assert_eq(field(items[0], "action"), "听过")
  assert_eq(field(items[0], "category"), "music")
  assert_eq(
    field(items[0], "url"),
    "https://music.douban.com/subject/34815691/",
  )
  assert_eq(
    field(items[0], "cover"),
    "https://img3.doubanio.com/view/subject/s/public/s33472727.jpg",
  )
  assert_eq(field(items[0], "rating"), "推荐")
  assert_eq(field(items[0], "published_at"), "2026-12-31T02:10:04Z")
  assert_eq(field(items[0], "comment"), "")
}

///|
test "movie items carry action, category, rating and cover" {
  let items = items_of(
    @douban_rss.rss_to_timeline(@fixtures.SAMPLE_XML, FEED_URL),
  )
  assert_eq(field(items[3], "action"), "看过")
  assert_eq(field(items[3], "category"), "movie")
  assert_eq(field(items[3], "title"), "吉姆皇后")
  assert_eq(field(items[3], "rating"), "推荐")
  assert_eq(
    field(items[3], "cover"),
    "https://img3.doubanio.com/view/photo/s_ratio_poster/public/p2931977249.jpg",
  )
  assert_eq(field(items[3], "published_at"), "2026-11-13T11:52:07Z")
  assert_eq(field(items[5], "rating"), "力荐")
  assert_eq(field(items[7], "rating"), "力荐")
}

///|
test "source metadata uses decoded channel title and provided url" {
  let doc = parse_json(
    @douban_rss.rss_to_timeline(@fixtures.SAMPLE_XML, FEED_URL),
  )
  assert_eq(field(doc, "source_url"), FEED_URL)
  assert_eq(field(doc, "title"), "示例用户 的收藏")
}

///|
test "rfc2822 dates normalize to ISO-8601 UTC" {
  assert_eq(
    @douban_rss.parse_rfc2822_date("Thu, 31 Dec 2026 02:10:04 GMT"),
    "2026-12-31T02:10:04Z",
  )
  assert_eq(
    @douban_rss.parse_rfc2822_date("Fri, 13 Nov 2026 11:52:07 GMT"),
    "2026-11-13T11:52:07Z",
  )
  assert_eq(
    @douban_rss.parse_rfc2822_date("Tue, 01 Jan 2030 08:00:00 +0800"),
    "2030-01-01T00:00:00Z",
  )
  assert_eq(@douban_rss.parse_rfc2822_date("not a date"), "")
  assert_eq(@douban_rss.parse_rfc2822_date(""), "")
}

///|
test "xml entities and cdata are decoded" {
  assert_eq(
    @douban_rss.decode_xml_entities(
      "A &amp; B &lt;C&gt; &quot;D&quot; &apos;E&apos; &#x4E2D; &#65;",
    ),
    "A & B <C> \"D\" 'E' 中 A",
  )
  assert_eq(
    @douban_rss.decode_xml_entities("unknown &foo; stays"),
    "unknown &foo; stays",
  )
}

///|
test "douban action verbs split from titles" {
  assert_eq(
    @douban_rss.split_action("听过Insufficient Postage"),
    ("听过", "Insufficient Postage"),
  )
  assert_eq(
    @douban_rss.split_action("看过吉姆皇后"),
    ("看过", "吉姆皇后"),
  )
  assert_eq(
    @douban_rss.split_action("读过小王子"),
    ("读过", "小王子"),
  )
  assert_eq(
    @douban_rss.split_action("想看星际穿越"),
    ("想看", "星际穿越"),
  )
  assert_eq(@douban_rss.split_action("Plain Title"), ("", "Plain Title"))
}

///|
test "category inferred from douban subject host" {
  assert_eq(
    @douban_rss.category_from_url("https://music.douban.com/subject/1/"),
    "music",
  )
  assert_eq(
    @douban_rss.category_from_url("https://movie.douban.com/subject/2/"),
    "movie",
  )
  assert_eq(
    @douban_rss.category_from_url("https://book.douban.com/subject/3/"),
    "book",
  )
  assert_eq(
    @douban_rss.category_from_url("https://game.douban.com/subject/4/"),
    "game",
  )
  assert_eq(
    @douban_rss.category_from_url("http://www.douban.com/game/26935092/"),
    "game",
  )
  assert_eq(@douban_rss.category_from_url("https://example.com/x"), "")
}

///|
test "missing and malformed fields degrade safely" {
  let broken = {
    let xml =
      #|<rss><channel><title>Broken &amp; Feed</title>
      #|  <item><title>看过无描述</title><link>https://movie.douban.com/subject/9/</link></item>
      #|  <item><description><![CDATA[<img src='https://img.example.com/a.jpg'/><p>推荐: 还行</p>]]></description><pubDate>invalid</pubDate></item>
      #|</channel></rss>
    xml
  }
  let items = items_of(
    @douban_rss.rss_to_timeline(broken, "https://example.com/feed"),
  )
  assert_eq(items.length(), 2)
  assert_eq(field(items[0], "id"), "")
  assert_eq(field(items[0], "title"), "无描述")
  assert_eq(field(items[0], "action"), "看过")
  assert_eq(field(items[0], "category"), "movie")
  assert_eq(field(items[0], "url"), "https://movie.douban.com/subject/9/")
  assert_eq(field(items[0], "cover"), "")
  assert_eq(field(items[0], "rating"), "")
  assert_eq(field(items[0], "published_at"), "")
  assert_eq(field(items[0], "comment"), "")
  assert_eq(field(items[1], "title"), "")
  assert_eq(field(items[1], "cover"), "https://img.example.com/a.jpg")
  assert_eq(field(items[1], "rating"), "还行")
  assert_eq(field(items[1], "published_at"), "")

  let empty = items_of(@douban_rss.rss_to_timeline("", FEED_URL))
  assert_eq(empty.length(), 0)
}

///|
test "json output escapes quotes, backslashes and control characters" {
  let xml = "<rss><channel><title>T</title><item><title>看过A \"B\" \\ C\nD</title><link>https://movie.douban.com/subject/1/</link></item></channel></rss>"
  let out = @douban_rss.rss_to_timeline(xml, FEED_URL)
  assert_true(@json.valid(out))
  let items = items_of(out)
  assert_eq(field(items[0], "title"), "A \"B\" \\ C\nD")
}
