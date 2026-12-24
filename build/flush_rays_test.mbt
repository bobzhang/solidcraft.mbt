// Ribs whose shape hangs on the last digits, and a pick beside a closed face's own line; the
// numbers are the web app 0.70.0's.

///|
fn rib_design(
  before : Array[String],
  a : String,
  b : String,
  more : String,
) -> Bytes {
  design(
    [
      ..before,
      "{\"id\":8,\"name\":\"Sketch8\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XZ\"},\"sketch\":{\"points\":[{\"id\":\"p1\",\"pos\":[\{a}]},{\"id\":\"p2\",\"pos\":[\{b}]}],\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":0,\"b\":1,\"construction\":false}],\"constraints\":[]}}",
      "{\"id\":9,\"name\":\"Rib1\",\"type\":\"rib\",\"sketch\":8,\"curves\":[\"l1\"],\"thickness\":\"2\",\"whole_curves\":true,\"operation\":\"join\"\{more}}",
    ],
  )
}

///|
test "a rib run on from wall to wall stops short of them by the body's tolerance" {
  let model = @build.Model::open(
    rib_design(
      [
        box(1, "0,-10,0", "40 20 10", "new_body"),
        box(2, "3,-7,2", "34 14 20", "cut"),
      ],
      "6,-8",
      "30,-8",
      ",\"extend\":true",
    ),
  )
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  let volume = @boolean.measure(brep).0
  assert_true((volume - 4599.99932518).abs() < 1.0e-7, msg="\{volume}")
  assert_eq(
    (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
    (18, 48, 32),
  )
}

///|
test "a fillet beside a torus's own closing line takes the nearest real edge" {
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "30 50 11", "new_body"),
      "{\"id\":2,\"name\":\"Torus1\",\"type\":\"torus\",\"center\":[30,0,2],\"major\":\"15\",\"minor\":\"4\",\"operation\":\"join\"}",
      "{\"id\":3,\"name\":\"Fillet1\",\"type\":\"fillet\",\"edges\":[[41,0,2]],\"radius\":\"0.5\",\"overflow\":\"keep_edges\"}",
    ]),
  )
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  let volume = @boolean.measure(brep).0
  assert_true((volume - 20284.009662604).abs() < 1.0e-4, msg="\{volume}")
}
