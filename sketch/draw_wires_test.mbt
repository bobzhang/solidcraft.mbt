// Values follow from the numbers given; SolidCraft 0.70.0 writes the same sketch for the same commands.

///|
fn bare() -> @sketch.Sketch raise {
  let nothing : Json = { "points": [], "curves": [], "constraints": [] }
  @sketch.Sketch::from_json(nothing)
}

///|
fn spot(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
test "3D lines drawn end to end stay together" {
  let s = bare()
  let a = s.draw_wire([spot(0, 0, 0), spot(40, 0, 0)], Through)
  let b = s.draw_wire([spot(40, 0, 0), spot(40, 0, 30)], Through)
  assert_eq([a, b], ["w1", "w2"])
  assert_eq(s.join_wire_ends([a, b]).length(), 1)
  s.move_wire_point({ wire: "w1", index: 1, }, spot(50, 5, 0))
  guard! s.drawn_wires() is [(_, _, [_, end]), (_, _, [start, _])]
  assert_eq(end, spot(50, 5, 0))
  assert_eq(start, end)
}

///|
test "an arc needs three points that aren't in a line" {
  let s = bare()
  let said = s.draw_wire([spot(0, 0, 0), spot(1, 1, 1), spot(2, 2, 2)], Arc) catch {
    Invalid(why) => why
    _ => "?"
  }
  assert_eq(
    said, "the three points of a 3D arc must differ and not be collinear",
  )
  assert_true(s.wires.is_empty())
  s.draw_wire([spot(1, 0, 0), spot(0, 1, 0), spot(-1, 0, 0)], Arc) |> ignore
  assert_true(s.drawn_wires() is [(_, Arc, _)])
}

///|
test "a removed 3D curve takes its constraints with it" {
  let s = bare()
  let a = s.draw_wire([spot(0, 0, 0), spot(40, 0, 0)], Through)
  let b = s.draw_wire([spot(40, 0, 0), spot(40, 0, 30)], Through)
  s.join_wire_ends([a, b]) |> ignore
  let law : Map[String, Json] = {
    "type": Json::string("along_axis"),
    "line": Json::string(b),
    "axis": Json::string("z"),
  }
  let id = s.hold_wires(law)
  assert_eq(s.hold_wires(law), id)
  assert_eq(s.wire_laws().length(), 2)
  s.remove_wires([a])
  assert_eq(s.wire_laws().length(), 1)
  s.remove_wires([b])
  assert_true(s.wires.is_empty() && s.wire_laws().is_empty())
}
