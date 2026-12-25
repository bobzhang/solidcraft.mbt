///|
/// The length parameter `name` has, or why it has none.
fn length_said(design : @design.Design, name : String) -> String {
  design.length_parameter(name).to_string() catch {
    Invalid(why) => why
  }
}

///|
test "a parameter as a length" {
  let design = @design.Design::open(
    b"{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":1,\"params\":[{\"name\":\"gap\",\"expr\":\"12.5 mm\",\"unit\":\"mm\"},{\"name\":\"two\",\"expr\":\"gap * 2 + 1 in\",\"unit\":\"mm\"},{\"name\":\"n\",\"expr\":\"7\",\"unit\":\"\"},{\"name\":\"tilt\",\"expr\":\"30 deg\",\"unit\":\"deg\"},{\"name\":\"bad\",\"expr\":\"gone + 1\",\"unit\":\"mm\"}],\"features\":[]}",
  )
  assert_eq(length_said(design, "gap"), "12.5")
  assert_eq(length_said(design, "two"), "50.4")
  assert_eq(length_said(design, "n"), "7")
  // It is read anew after a change.
  design.set_parameter("gap", "10 mm") |> ignore
  assert_eq(length_said(design, "two"), "45.4")
  assert_eq(
    length_said(design, "tilt"),
    "`tilt` must be a length: expected a length, got an angle",
  )
  assert_eq(
    length_said(design, "bad"),
    "`bad` has no value: unknown parameter `gone`",
  )
  design.remove_parameter("two")
  assert_eq(length_said(design, "two"), "There is no parameter `two`.")
}
