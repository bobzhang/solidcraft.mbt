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

///|
/// The original's `Document::rule_units`: a rule typed in an inch design keeps that unit for
/// numbers such as that of `w - 0.15`.
test "a sheet metal rule of a design in inches says so" {
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"A\",\"units\":\"in\",\"next_id\":1,\"params\":[],\"features\":[],\"sheet\":{\"rules\":[{\"name\":\"Old\",\"thickness\":\"0.1\",\"bend_radius\":\"Thickness\"}]}}",
  )
  assert_eq(design.units(), "in")
  // The rule there reads its bare numbers in mm.
  assert_eq(design.sheet_rule("0.1", "Thickness"), "Sheet1")
  assert_eq(design.sheet_rule("0.1", "Thickness"), "Sheet1")
  guard @json.parse(@utf8.decode(design.save()))
    is Object({ "sheet": Object({ "rules": Array([old, made]), .. }), .. }) else {
    fail("not two rules")
  }
  guard old is Object(old) && made is Object(made) else { fail("no rules") }
  assert_true(old.get("units") is None)
  assert_eq(made.get("units"), Some(Json::string("in")))
}

///|
test "a design that names no unit is in mm" {
  let units = fields => {
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"A\",\"next_id\":1,\"params\":[],\"features\":[]\{fields}}",
      ),
    ).units()
  }
  assert_eq(units(""), "mm")
  assert_eq(units(",\"units\":\"cm\""), "cm")
  assert_eq(units(",\"units\":\"furlongs\""), "mm")
}
