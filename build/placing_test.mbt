// Align, Replace Face, Bounding Solid and Vertex Chamfer. Ported from
// `crates/engine/src/cmd/features_more_tests.rs` (`replace_face_align_remove`,
// `replace_face_puts_a_flat_face_onto_a_tilted_plane`, `align_can_keep_the_offset_to_chosen_axes`,
// `align_circle_centres_meet_and_flip`, `align_faces_and_circles_mix`) and
// `crates/engine/tests/unit/cmd/vertex_chamfer_tests.rs`, as the features those commands save.

///|
/// The box around a body's corners.
fn corners_box(body : @build.Body) -> String raise {
  guard body.shape.brep is Some(brep) else { fail("no record") }
  let round = (x : Double) => (x * 1.0e6).round() / 1.0e6 + 0.0
  let lo = [@double.infinity, @double.infinity, @double.infinity]
  let hi = [@double.neg_infinity, @double.neg_infinity, @double.neg_infinity]
  for v in brep.vertices {
    for i, x in [v.point.x, v.point.y, v.point.z] {
      if x < lo[i] {
        lo[i] = x
      }
      if x > hi[i] {
        hi[i] = x
      }
    }
  }
  "[\{lo.map(x => round(x).to_string()).join(", ")}] [\{hi.map(x => round(x).to_string()).join(", ")}]"
}

///|
fn boxed(id : Int32, name : String, corner : String, size : String) -> String {
  let size = size.split(" ").map(s => s.to_owned()).to_array()
  "{\"id\":\{id},\"name\":\"\{name}\",\"type\":\"box\",\"corner\":[\{corner}],\"length\":\"\{size[0]}\",\"width\":\"\{size[1]}\",\"height\":\"\{size[2]}\",\"operation\":\"new_body\",\"body_names\":[\"\{name}\"]}"
}

///|
fn step_of(id : Int32, kind : String, rest : String) -> String {
  "{\"id\":\{id},\"name\":\"S\{id}\",\"type\":\"\{kind}\",\{rest}}"
}

///|
test "align turns a face onto a face and moves points onto points" {
  let steps = [
    boxed(1, "A", "0,0,0", "10 10 10"),
    boxed(2, "B", "50,0,0", "10 10 10"),
    // B's top face onto the plane of A's top: it turns over and stays where it is across it.
    step_of(
      3, "align", "\"bodies\":[\"B\"],\"from\":[55,5,10],\"from_normal\":[0,0,1],\"to\":[5,5,10],\"to_plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[5,5,10],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}}",
    ),
  ]
  let model = opened(steps)
  inspect(corners_box(body(model, "B")), content="[50, 0, 10] [60, 10, 20]")
  let model = opened(
    [
      ..steps,
      step_of(
        4, "align", "\"bodies\":[\"B\"],\"from\":[0,0,10],\"to\":[0,0,30]",
      ),
    ],
  )
  inspect(corners_box(body(model, "B")), content="[50, 0, 30] [60, 10, 40]")
}

///|
test "align keeps the offset to chosen axes" {
  let aligned = (axes : String) => {
    corners_box(
      body(
        opened([
          boxed(1, "A", "0,0,0", "10 10 10"),
          step_of(
            2,
            "align",
            "\"bodies\":[\"A\"],\"from\":[0,0,0],\"to\":[50,20,30]\{axes}",
          ),
        ]),
        "A",
      ),
    )
  }
  inspect(aligned(",\"axes\":[[0,0,1]]"), content="[0, 0, 30] [10, 10, 40]")
  inspect(aligned(",\"axes\":[[1,0,0]]"), content="[50, 0, 0] [60, 10, 10]")
  inspect(aligned(",\"axes\":[[0,1,0]]"), content="[0, 20, 0] [10, 30, 10]")
  inspect(aligned(""), content="[50, 20, 30] [60, 30, 40]")
}

///|
test "rims meet face to face or flush, and corners keep their turn" {
  // The block's hole rim onto the plate's: the two look up and down.
  let aligned = (rest : String) => {
    corners_box(
      body(
        opened([
          boxed(1, "Block", "25,20,0", "60 40 10"),
          step_of(2, "align", "\"bodies\":[\"Block\"],\{rest}"),
        ]),
        "Block",
      ),
    )
  }
  let rims = "\"from\":[35,30,10],\"from_normal\":[0,0,1],\"to\":[14.5,-1,0],\"to_normal\":[0,0,1]"
  inspect(aligned(rims), content="[-35.5, -11, 0] [24.5, 29, 10]")
  inspect(
    aligned("\{rims},\"flip\":true"),
    content="[4.5, -11, -10] [64.5, 29, 0]",
  )
  inspect(
    aligned("\"from\":[25,20,0],\"to\":[14.5,-1,0],\"to_normal\":[0,0,1]"),
    content="[14.5, -1, 0] [74.5, 39, 10]",
  )
}

///|
/// As the app (0.70.0) answers: `flip` against a plane turns a side that faces no way in designs
/// saved since format 90 (about the line along Y through it), and only moves it in older ones.
test "a flipped point onto a plane turns over since format 90" {
  let steps = [
    boxed(1, "B", "50,20,30", "10 12 14"),
    step_of(
      2, "align", "\"bodies\":[\"B\"],\"from\":[50,20,30],\"to\":[0,0,0],\"flip\":true,\"to_plane\":{\"type\":\"origin\",\"name\":\"XY\"}",
    ),
  ]
  inspect(
    corners_box(body(opened(steps), "B")),
    content="[40, 20, -14] [50, 32, 0]",
  )
  let old = @utf8.encode(
    "{\"format\":\"solidcraft/74\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[\{steps.join(",")}]}",
  )
  inspect(
    corners_box(body(@build.Model::open(old), "B")),
    content="[50, 20, 0] [60, 32, 14]",
  )
}

///|
test "replace face moves a flat face onto a plane" {
  let replaced = (plane : String) => {
    after([
      box(1, "0,0,0", "10 10 15", "new_body"),
      step_of(
        2,
        "replace_face",
        "\"faces\":[[5,5,15]],\"target\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,15],\{plane}}}",
      ),
    ])
  }
  // x + z = 15, whichever way the plane looks, and z - x = 15
  let k = 0.7071067811865476
  near(replaced("\"x_dir\":[0,1,0],\"y_dir\":[-\{k},0,\{k}]"), 1000.0)
  near(replaced("\"x_dir\":[0,1,0],\"y_dir\":[\{k},0,-\{k}]"), 1000.0)
  near(replaced("\"x_dir\":[0,1,0],\"y_dir\":[\{k},0,\{k}]"), 2000.0)
  near(
    after([
      box(1, "0,0,0", "10 10 10", "new_body"),
      step_of(
        2, "replace_face", "\"faces\":[[5,5,10]],\"target\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"distance\":\"15\"}",
      ),
    ]),
    1500.0,
  )
}

///|
test "a bounding solid is the box around the bodies and its margins" {
  let model = opened([
    boxed(1, "A", "0,0,0", "10 12 14"),
    boxed(2, "B", "20,0,0", "5 5 5"),
    step_of(
      3, "bounding_solid", "\"bodies\":[],\"margins\":[\"1\",\"2\",\"3\",\"4\",\"5\",\"6\"],\"body_names\":[\"Stock\"]",
    ),
    step_of(4, "bounding_solid", "\"bodies\":[\"B\"],\"margin\":\"-1\""),
    step_of(5, "bounding_solid", "\"bodies\":[\"B\"],\"margin\":\"-2.5\""),
  ])
  inspect(
    corners_box(body(model, "Stock")),
    content="[-1, -3, -5] [27, 16, 20]",
  )
  inspect(corners_box(body(model, "Bounding")), content="[21, 1, 1] [24, 4, 4]")
  assert_true(
    reason(model, 4).contains(
      "margin reaches past the opposite side of the bodies",
    ),
  )
}

///|
const VOLUME : Double = 12000.0

///|
fn corner_off(rest : String) -> Array[String] {
  [box(1, "0,0,0", "40 30 10", "new_body"), step_of(2, "vertex_chamfer", rest)]
}

///|
test "a corner of a block is cut off" {
  // d³ / 6 away, one triangle more
  let steps = corner_off("\"vertices\":[[0,0,0]],\"distance\":\"3\"")
  near(after(steps), VOLUME - 4.5)
  let cut = body(opened(steps), "Body1")
  assert_eq(cut.shape.faces.length(), 7)
  assert_true(face_names(cut).contains("F2:blend(F1:-x|F1:-z)"))
  // 1 along X, 2 along Y, 3 along Z
  near(
    after(
      corner_off(
        "\"vertices\":[[40,30,10]],\"distance\":\"1\",\"distance2\":\"2\",\"distance3\":\"3\"",
      ),
    ),
    VOLUME - 1.0,
  )
  let top = corner_off(
    "\"vertices\":[[0,0,10],[40,0,10],[0,30,10],[40,30,10]],\"distance\":\"2\",\"body\":\"Body1\"",
  )
  near(after(top), VOLUME - 4.0 * 8.0 / 6.0)
  assert_eq(body(opened(top), "Body1").shape.faces.length(), 10)
}

///|
test "corners that can't be cut off say why" {
  let why = (rest : String) => reason(opened(corner_off(rest)), 1)
  assert_true(
    why("\"vertices\":[[5,0,0]],\"distance\":\"2\"").contains(
      "Vertex Chamfer: no vertex at [5, 0, 0]",
    ),
  )
  assert_true(
    why("\"vertices\":[[0,0,0]],\"distance\":\"0\"").contains(
      "the distance must be more than 0 (got 0)",
    ),
  )
  assert_true(
    why("\"vertices\":[[0,0,0]],\"distance\":\"11\"").contains(
      "the distance 11 is longer than an edge at the vertex at [0, 0, 0] (10 long)",
    ),
  )
  assert_true(
    why("\"vertices\":[[0,0,0],[0,0,0]],\"distance\":\"2\"").contains(
      "the vertex at [0, 0, 0] is picked twice",
    ),
  )
  assert_true(
    why("\"vertices\":[[0,0,0],[0,0,10]],\"distance\":\"6\"").contains(
      "overlap on the edge between them (6 + 6 exceeds its length 10)",
    ),
  )
  // the foot of a step is no convex corner
  let model = opened([
    box(1, "0,0,0", "20 12 8", "new_body"),
    box(2, "0,0,8", "8 12 5", "join"),
    step_of(3, "vertex_chamfer", "\"vertices\":[[8,0,8]],\"distance\":\"2\""),
  ])
  assert_true(
    reason(model, 2).contains("only a convex corner of flat faces is chamfered"),
  )
}

///|
/// `vertex_chamfer_body_resolves_by_exact_vertex_membership_and_refuses_ambiguity` of
/// `crates/doc/src/eval.rs`.
test "a corner of several bodies needs its body" {
  let why = (other : String, rest : String) => {
    let model = opened([
      boxed(1, "Left", "0,0,0", "10 10 10"),
      other,
      step_of(3, "vertex_chamfer", "\"distance\":\"1\",\{rest}"),
    ])
    (reason(model, 2), volume(body(model, "Left")))
  }
  let far = boxed(2, "Right", "20,20,20", "10 10 10")
  let next = boxed(2, "Right", "10,0,0", "10 10 10")
  assert_true(
    why(far, "\"vertices\":[[0,0,0],[20,20,20]]").0.contains(
      "multiple bodies (Left, Right)",
    ),
  )
  assert_true(
    why(next, "\"vertices\":[[10,0,0]]").0.contains(
      "ambiguous vertex pick matches multiple bodies (Left, Right)",
    ),
  )
  near(why(far, "\"vertices\":[[10,10,10]]").1, 1000.0 - 1.0 / 6.0)
  near(
    why(next, "\"vertices\":[[10,0,0]],\"body\":\"Left\"").1,
    1000.0 - 1.0 / 6.0,
  )
}
