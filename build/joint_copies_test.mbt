// Joints on parts inside components, and in the flexible occurrences of a linked subassembly.

///|
/// A block of 10 x 10 x 10 at the origin in each of `Stand` and `Arm`, both in `Unit`, which is
/// placed at x 100 and at x 200; `more` goes into the design.
fn units_design(more : String) -> @build.Model raise {
  let block = (id : Int32, component : Int32) => {
    "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"component\":\{component},\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Body\{component}\"]}"
  }
  let placed = (
    id : Int32,
    component : Int32,
    parent : Int32,
    x : Int32,
    more : String,
  ) => {
    "{\"id\":\{id},\"component\":\{component},\"parent\":\{parent},\"name\":\"C\{component}:\{id}\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{x},0,0,1]]\{more}}"
  }
  let text = "{\"format\":\"solidcraft/98\",\"name\":\"units\",\"units\":\"mm\",\"next_id\":300,\"params\":[],\"features\":[\{block(1, 2)},\{block(2, 3)}],\"components\":[{\"id\":1,\"name\":\"Unit\",\"parent\":0},{\"id\":2,\"name\":\"Stand\",\"parent\":1},{\"id\":3,\"name\":\"Arm\",\"parent\":1}],\"occurrences\":[\{placed(10, 1, 0, 100, ",\"grounded\":true")},\{placed(11, 1, 0, 200, ",\"grounded\":true")},\{placed(20, 2, 1, 0, "")},\{placed(21, 3, 1, 20, "")}]\{more}}"
  @build.Model::open(@utf8.encode(text))
}

///|
/// The corner of least x, y and z of the body shown on a path.
fn shown_at(model : @build.Model, path : Array[UInt64]) -> @values.Vec3 raise {
  guard model.bodies().iter().find_first(b => b.path == path) is Some(body) &&
    body.brep is Some(brep) else {
    fail("no body there")
  }
  let sum = (p : @values.Vec3) => p.x + p.y + p.z
  let mut low = brep.vertices[0].point
  for v in brep.vertices {
    if sum(v.point) < sum(low) {
      low = v.point
    }
  }
  low
}

///|
fn check_at(
  found : @values.Vec3,
  x : Double,
  y : Double,
  z : Double,
) -> Unit raise {
  assert_true(
    (found.x - x).abs() + (found.y - y).abs() + (found.z - z).abs() < 1.0e-6,
  )
}

///|
let own_sliders : String =
  #|,"links":{"1":{"path":"unit.solidcraft","feature":90,"tree":{"components":{"1":2,"2":3},"occurrences":{"1":20,"2":21},"flexible":{"10":{"1":100},"11":{"1":101}},"fixed":[20]}}},"assembly":{"joints":[{"id":100,"name":"Slide","kind":"slider","a":{"occurrence":10,"inside":[20],"snap":{"type":"frame","origin":[20,0,0],"z":[0,0,1],"x":[1,0,0]}},"b":{"occurrence":10,"inside":[21],"snap":{"type":"frame","origin":[0,0,0],"z":[0,0,1],"x":[1,0,0]}},"flip":true,"values":[0]},{"id":101,"name":"Slide","kind":"slider","a":{"occurrence":11,"inside":[20],"snap":{"type":"frame","origin":[20,0,0],"z":[0,0,1],"x":[1,0,0]}},"b":{"occurrence":11,"inside":[21],"snap":{"type":"frame","origin":[0,0,0],"z":[0,0,1],"x":[1,0,0]}},"flip":true,"values":[0]}]}

///|
test "each occurrence of a flexible subassembly stands in its own pose" {
  let model = units_design(own_sliders)
  model.drive_joint(100, Index(0, "7")) |> ignore
  model.drive_joint(101, Index(0, "-3")) |> ignore
  check_at(shown_at(model, [10, 21]), 120, 0, 7)
  check_at(shown_at(model, [11, 21]), 220, 0, -3)
  check_at(shown_at(model, [10, 20]), 100, 0, 0)
  // The same once saved and opened, and the design's own places as they were.
  let again = @build.Model::open(model.save())
  check_at(shown_at(again, [10, 21]), 120, 0, 7)
  check_at(shown_at(again, [11, 21]), 220, 0, -3)
  assert_eq(part_places(again)[3][3], [20, 0, 0])
  // Taking hold of the second arm moves only that one.
  let drag = again.take_hold(21, @values.vec3(220, 0, -3), path=[11, 21])
  let still = again.save()
  again.drag_frame(drag, @values.vec3(220, 0, 12)) |> ignore
  let shown = @build.Model::open(still)
  shown.let_go(drag) |> ignore
  check_at(shown_at(shown, [11, 21]), 220, 0, 12)
  check_at(shown_at(again, [10, 21]), 120, 0, 7)
  check_at(shown_at(again, [11, 21]), 220, 0, 12)
}

///|
test "a side on one copy of a part inside a component" {
  let model = units_design("")
  let top = model.joint_side(
    OnCopy([11, 21], OnFace(@values.vec3(224, 4, 10), x=None)),
  )
  assert_eq((top.occurrence, top.inside), (11, [21]))
  let setting = model.joint_setting()
  let at = setting.world(11).times(setting.origin_frame(top)).axis(3)
  check_at(at, 225, 5, 10)
  // The first copy is the part itself.
  let top = model.joint_side(
    OnCopy([10, 21], OnFace(@values.vec3(124, 4, 10), x=None)),
  )
  assert_eq((top.occurrence, top.inside), (21, []))
}

///|
test "a sweep goes by the poses" {
  let model = units_design(own_sliders)
  model.drive_joint(101, Index(0, "-15")) |> ignore
  let ask = @limits.Ask::of(101)
  let found = model.sweep_joint(ask, "-15", "15", apply=true)
  assert_true(found.end is Some(_))
  check_at(shown_at(model, [11, 21]), 220, 0, 15)
  check_at(shown_at(model, [10, 21]), 120, 0, 0)
}
