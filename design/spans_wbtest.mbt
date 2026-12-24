///|
test "values are found by the keys of their object alone" {
  let text =
    #| { "a\"]" : "}{", "s\u006betch" :[ 1 ,{"x":[]}, "]," ,-2.5e3], "n":{"x" : 7 } , "x":null}
  let start = past_spaces(text, 0)
  let at = (span : Span) => text[span.start:span.end].to_owned()
  let value = name => field(text, start, name).map(at)
  assert_eq(value("a\"]"), Some("\"}{\""))
  assert_eq(value("x"), Some("null"))
  assert_eq(value("y"), None)
  guard field(text, start, "sketch") is Some(list) else { fail("no list") }
  assert_eq(items(text, list.start).map(at), [
    "1", "{\"x\":[]}", "\"],\"", "-2.5e3",
  ])
  guard field(text, start, "n") is Some(n) else { fail("no object") }
  assert_eq(field(text, n.start, "x").map(at), Some("7"))
  assert_eq(items("[ ]", 0).length(), 0)
  assert_true(field("{ }", 0, "x") is None)
}

///|
test "text that is no JSON gives places inside it" {
  for
    text in [
      "[", "{", "[1", "{\"a", "{\"a\"", "{\"a\":", "{\"a\\", "[,", "[]]", "{\"a\":}",
    ] {
    for span in items(text, 0) {
      assert_true(span.start <= span.end && span.end <= text.length())
    }
    if field(text, 0, "a") is Some(span) {
      assert_true(span.start <= span.end && span.end <= text.length())
    }
  }
}
