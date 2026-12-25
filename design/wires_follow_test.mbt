///|
/// A 3D line of 40 along x with its end held at `w`, and one straight up from there.
let bent : String =
  #|{
  #|  "format": "solidcraft/99", "name": "Bent", "units": "mm",
  #|  "params": [
  #|    {"name": "w", "expr": "40", "unit": "mm", "model": false}
  #|  ],
  #|  "features": [
  #|    {"id": 1, "name": "Path", "type": "sketch", "plane": {"type":"origin","name":"XY"}, "sketch":
  #|{"points":[],"curves":[],"constraints":[],"wires":[{"id":"w1","space":"component","fit":[[0,0,0],[40,0,0]],"pts":[[0,0,0],[40,0,0]]},{"id":"w2","space":"component","fit":[[40,0,0],[40,0,30]],"pts":[[40,0,0],[40,0,30]]}],
  #|"wire_constraints":[{"id":"k1","type":"fix","p":{"wire":"w1","index":1},"at":[40,0,0],"exprs":{"x":"w"}},{"id":"k2","type":"coincident","a":{"wire":"w1","index":1},"b":{"wire":"w2","index":0}},{"id":"k3","type":"along_axis","line":"w2","axis":"z"}],"wires_joined":true,"counters":{}}}
  #|  ]
  #|}

///|
test "a 3D curve goes with the parameter that holds it" {
  let design = @design.Design::open(@utf8.encode(bent))
  // As saved, nothing is moved at all.
  assert_eq(design.solved(0), design.sketch(0).sketch)
  design.set_parameter("w", "60") |> ignore
  guard! design.solved(0).drawn_wires()
    is [(_, _, [start, end]), (_, _, [foot, top])]
  let near = (a : @values.Vec3, b : @values.Vec3) => {
    (a.x - b.x).abs() + (a.y - b.y).abs() + (a.z - b.z).abs() < 1.0e-6
  }
  assert_true(near(start, @values.vec3(0, 0, 0)))
  assert_true(near(end, @values.vec3(60, 0, 0)))
  assert_true(near(foot, end))
  assert_true(near(top, @values.vec3(60, 0, 30)))
}

///|
test "a 3D curve held to a plane of the model stays, and that is told once a value changed" {
  let held = bent.replace(
    old="{\"id\":\"k3\",\"type\":\"along_axis\",\"line\":\"w2\",\"axis\":\"z\"}",
    new="{\"id\":\"k3\",\"type\":\"on_plane\",\"p\":{\"wire\":\"w2\",\"index\":1},\"plane\":{\"source\":{\"type\":\"construction_plane\",\"feature\":7}}}",
  )
  let design = @design.Design::open(@utf8.encode(held))
  assert_false(design.wires_wait(0))
  design.set_parameter("w", "60") |> ignore
  assert_true(design.wires_wait(0))
  assert_eq(design.solved(0).wires, design.sketch(0).sketch.wires)
}
