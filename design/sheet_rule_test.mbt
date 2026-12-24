///|
test "a sheet metal rule is added once, and the first becomes the active one" {
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"A\",\"units\":\"mm\",\"next_id\":1,\"params\":[],\"features\":[]}",
  )
  assert_eq(design.sheet_rule("2 mm", "Thickness"), "Sheet1")
  assert_eq(design.sheet_rule("3 mm", "Thickness"), "Sheet2")
  // The same again is the same rule.
  assert_eq(design.sheet_rule("2 mm", "Thickness"), "Sheet1")
  guard @json.parse(@utf8.decode(design.save())) is Object(root) &&
    root.get("sheet") is Some(Object(sheet)) &&
    sheet.get("rules") is Some(Array(rules)) else {
    fail("no rules")
  }
  assert_eq(rules.length(), 2)
  assert_eq(sheet.get("active"), Some(Json::string("Sheet1")))
}
