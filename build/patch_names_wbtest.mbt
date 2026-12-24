// The tests of `crates/doc/src/format/v99/patch-3d-loop-arc-names.rs`.

///|
test "only a patch's own numbered edges are read" {
  let read = (s : String) => {
    numbered(s, "F2:face:0~")
    .map(n => {
      let maker = match n.maker {
        Some(id) => "F\{id}"
        None => "-"
      }
      "\{maker} \{n.number}"
    })
    .join(", ")
  }
  assert_eq(read("F2:face:0~57"), "- 57")
  assert_eq(read("F3:blend(F2:face:0~57)|F3:inner(F2:face:0)"), "F3 57")
  assert_eq(
    read("F4:blend(F3:blend(F2:face:0~5)|F3:blend(F2:face:0~6)~1)"),
    "F3 5, F3 6",
  )
  // An edge between two faces is numbered among those between the same two; F12 is another
  // feature.
  assert_eq(read("F1:side|F2:face:0~2"), "")
  assert_eq(read("F3:blend(F1:side|F2:face:0~2)"), "")
  assert_eq(read("F12:face:0~2"), "")
  assert_eq(read("F2:face:0"), "")
  // Names that end too soon, and numbers that are none.
  assert_eq(read("F2:face:0~"), "")
  assert_eq(read("(F2:face:0~1)"), "")
  assert_eq(read("F99999999999999999999999:blend(F2:face:0~1)"), "")
}
