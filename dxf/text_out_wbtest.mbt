// Ported from the tests of crates/io/src/dxf_out/text_encode.rs.

///|
fn one(source : String) -> String raise {
  guard encode_text(source) is One(value) else { fail("an MTEXT") }
  value
}

///|
fn many(source : String) -> Array[(Int32, String)] raise {
  guard encode_text(source) is Many(groups) else { fail("a TEXT") }
  groups
}

///|
test "one line of at most 256 characters is TEXT, all else MTEXT" {
  for n in [0, 1, 255, 256] {
    assert_eq(one("x".repeat(n)), "x".repeat(n))
  }
  assert_eq(one("中".repeat(256)), "\\U+4E2D".repeat(256))
  assert_eq(many("x".repeat(257)), [(3, "x".repeat(250)), (1, "x".repeat(7))])
  for source in ["one\ntwo", "one\r\ntwo", "one\rtwo"] {
    assert_eq(many(source), [(1, "one\\Ptwo")])
  }
}

///|
test "what DXF keeps for itself is spelled out" {
  assert_eq(one("90° 5% a\\b\tc{}"), "90%%d 5%%% a\\U+005Cb c{}")
  assert_eq(many("90° 5%\na\\b{}"), [
    (1, "90\\U+00B0 5\\U+0025\\Pa\\\\b\\{\\}"),
  ])
  let refused = try encode_text("中😀") catch {
    e => e.message()
  } noraise {
    _ => ""
  }
  assert_eq(
    refused, "character '😀' (U+1F600) at position 2 cannot be written as DXF AC1015 text; only characters through U+FFFF are supported",
  )
}
