// Faces of a surface turned over: the original's tests
// (reverse_normal_turns_the_thicken_side and
// a_face_pick_beside_an_edge_of_a_long_face_takes_that_face in
// crates/engine/src/cmd/surface.rs, and the cases cov-reverse-normal-* of
// tests/kernel-cases/surfaces) as the designs their commands make.

///|
fn reverse_normal(id : Int32, body : String, more~ : String = "") -> String {
  "{\"id\":\{id},\"name\":\"ReverseNormal\{id}\",\"type\":\"reverse_normal\",\"body\":\"\{body}\"\{more}}"
}

///|
/// The sheet `body` thickened by `by` into a body `Slab`.
fn slab(id : Int32, body : String, by : String) -> String {
  "{\"id\":\{id},\"name\":\"Thicken\{id}\",\"type\":\"thicken\",\"bodies\":[\"\{body}\"],\"thickness\":\"\{by}\",\"operation\":\"new_body\",\"body_names\":[\"Slab\"]}"
}

///|
fn square_sheet(id : Int32, sketch : Int32) -> Array[String] {
  [
    drawn_on(sketch, "0,0,0", "1,0,0", "0,1,0", [
      (0.0, 0.0, 10.0, 0.0),
      (10.0, 0.0, 10.0, 10.0),
      (10.0, 10.0, 0.0, 10.0),
      (0.0, 10.0, 0.0, 0.0),
    ]),
    "{\"id\":\{id},\"name\":\"Patch\{id}\",\"type\":\"patch\",\"sketch\":\{sketch},\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Sheet\"]}",
  ]
}

///|
fn slab_box(
  model : @build.Model,
) -> (Double, (Double, Double), (Double, Double), (Double, Double)) raise {
  guard body(model, "Slab").shape.brep is Some(brep) else { fail("no record") }
  let span = (of : (@values.Vec3) -> Double) => {
    let all = brep.vertices.map(x => of(x.point))
    all.sort()
    (all[0], all[all.length() - 1])
  }
  (
    (@tess.measure(brep).volume * 1.0e6).round() / 1.0e6,
    span(p => p.x),
    span(p => p.y),
    span(p => p.z),
  )
}

///|
test "a patch turned over thickens the other way" {
  let sheet = square_sheet(2, 1)
  let model = opened([..sheet, slab(3, "Sheet", "2")])
  made(model, 2)
  debug_inspect(slab_box(model), content="(200, (0, 10), (0, 10), (0, 2))")
  let model = opened(
    [..sheet, reverse_normal(3, "Sheet"), slab(4, "Sheet", "2")],
  )
  made(model, 2)
  made(model, 3)
  debug_inspect(slab_box(model), content="(200, (0, 10), (0, 10), (-2, 0))")
  // turned twice, it is as it was
  let model = opened(
    [
      ..sheet,
      reverse_normal(3, "Sheet"),
      reverse_normal(4, "Sheet", more=",\"faces\":[[5,5,0]]"),
      slab(5, "Sheet", "2"),
    ],
  )
  made(model, 4)
  debug_inspect(slab_box(model), content="(200, (0, 10), (0, 10), (0, 2))")
}

///|
test "an L of two walls turned over thickens into its corner" {
  let l = drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [
    (0.0, 0.0, 30.0, 0.0),
    (30.0, 0.0, 30.0, 20.0),
  ])
  let walls = "{\"id\":2,\"name\":\"Walls\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"l1\",\"l2\"],\"extent\":{\"distance\":\"20\",\"direction\":\"positive\",\"convention\":\"total_distance\"},\"whole_curves\":true,\"body_names\":[\"L\"]}"
  let model = opened([l, walls, reverse_normal(3, "L"), slab(4, "L", "2")])
  made(model, 3)
  debug_inspect(slab_box(model), content="(1920, (0, 30), (0, 20), (0, 20))")
  // only one of them turned
  let model = opened([
    l,
    walls,
    reverse_normal(3, "L", more=",\"faces\":[[10,0,10]]"),
    slab(4, "L", "2"),
  ])
  made(model, 2)
  assert_eq(face_list(model, "L"), ["F2:side:l1", "F2:side:l2"])
  inspect(
    model.features()[3].reason().unwrap_or(""),
    content="invalid input: not supported yet: thickening a sheet whose faces face different ways (faces 0 and 1): turn them to one side with Reverse Normal first",
  )
}

///|
test "a solid is not turned over" {
  let model = opened([
    box(1, "0,0,0", "2 3 5", "new_body"),
    reverse_normal(2, "Body1"),
    reverse_normal(3, "Nothing"),
  ])
  let said = [1, 2].map(i => model.features()[i].reason().unwrap_or(""))
  assert_eq(said, [
    "invalid input: a solid's faces face out: unstitch it into surfaces first", "unknown body `Nothing`",
  ])
}
