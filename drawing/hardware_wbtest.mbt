// From the tests of crates/doc/src/drawing/hardware_callout.rs and crates/doc/src/drawing/table.rs.

///|
fn pressed(
  kind : HardwareKind,
  thread : String,
  length : Double?,
  count : Int64,
) -> Hardware {
  { kind, thread, length, part: "x.\{thread.to_lower()}", count, }
}

///|
let plain_style : CalloutStyle = {
  units: "mm",
  decimals: 2,
  language: "en",
  count_after: false,
}

///|
test "a hardware callout has the count, the kind, the thread and a length" {
  let nuts = pressed(FlushNut, "M5", None, 4L)
  assert_eq(nuts.text(plain_style), "4× FLUSH NUT M5")
  let studs = pressed(Stud, "M4", Some(10.0), 2L)
  assert_eq(studs.text(plain_style), "2× STUD M4 × 10")
  let standoff = pressed(Standoff, "M4", Some(6.35), 1L)
  assert_eq(standoff.text(plain_style), "STANDOFF M4 × 6.35")
  assert_eq(
    standoff.text({ ..plain_style, units: "in", }),
    "STANDOFF M4 × 0.250",
  )
  assert_true(
    refused_as("unknown length unit `furlong` (such as mm or in)", () => {
      nuts.text({ ..plain_style, units: "furlong", }) |> ignore
    }),
  )
}

///|
test "a hardware callout's name follows the language and its count the style" {
  let nuts = pressed(FlushNut, "M5", None, 2L)
  let german = { ..plain_style, language: "de-DE", }
  assert_eq(nuts.text(german), "2× BÜNDIGE EINPRESSMUTTER M5")
  assert_eq(nuts.text({ ..plain_style, language: "ja", }), "2× FLUSH NUT M5")
  assert_eq(
    nuts.text({ ..plain_style, count_after: true, }),
    "FLUSH NUT M5 (x2)",
  )
  assert_eq(
    pressed(Stud, "M4", Some(10.0), 1L).text(german),
    "EINPRESSBOLZEN M4 × 10",
  )
}

///|
test "hardware in a parts list keeps its key by part and length" {
  let nut = pressed(Nut, "M5", None, 4L).row()
  assert_eq(nut.key, "hardware:x.m5")
  assert_eq(nut.fields["name"], "Self-clinching nut M5")
  assert_eq(nut.fields["quantity"], "4")
  let stud = pressed(Stud, "M4", Some(10.0), 2L).row()
  assert_eq(stud.key, "hardware:x.m4:10")
  assert_eq(stud.fields["description"], "M4 × 10 mm")
}
