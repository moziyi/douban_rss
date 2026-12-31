///|
/// WASM-GC export boundary. Pure conversion; host owns all I/O.
#export_name("rss_to_timeline")
pub fn rss_to_timeline(xml : String, source_url : String) -> String {
  @douban_rss.rss_to_timeline(xml, source_url)
}
