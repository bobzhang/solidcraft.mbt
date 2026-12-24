// Surfaces through whole designs: areas, volumes, names and refusals worked out by hand.

///|
fn sheet(
  id : Int32,
  sketch : Int32,
  curves : String,
  height : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Wall\{id}\",\"type\":\"surface_extrude\",\"sketch\":\{sketch},\"curves\":[\{curves}],\"extent\":{\"distance\":\"\{height}\",\"direction\":\"positive\",\"convention\":\"total_distance\"},\"whole_curves\":true,\"body_names\":[\"Wall\{id}\"]}"
}

///|
fn flat_patch(id : Int32, sketch : Int32) -> String {
  "{\"id\":\{id},\"name\":\"Patch\{id}\",\"type\":\"patch\",\"sketch\":\{sketch},\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Patch\{id}\"]}"
}

///|
fn thicken(id : Int32, body : String, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Thicken\{id}\",\"type\":\"thicken\",\"bodies\":[\"\{body}\"],\"thickness\":\"2\",\"symmetric\":false,\{more}}"
}

///|
/// The names of a body's faces, shorter ones first.
fn face_list(model : @build.Model, name : String) -> Array[String] raise {
  let names = body(model, name).shape.faces.map(n => n.name)
  names.sort()
  names
}

///|
let square_20 : Array[(Double, Double)] = [
  (0.0, 0.0),
  (20.0, 0.0),
  (20.0, 20.0),
  (0.0, 20.0),
]

///|
test "a wall over two lines is a surface with a face for each" {
  let model = @build.Model::open(
    design([outline(1, "XY", square_20), sheet(2, 1, "\"l2\",\"l1\"", "5")]),
  )
  made(model, 1)
  let wall = body(model, "Wall2")
  assert_true(wall.is_surface())
  assert_eq(face_list(model, "Wall2"), ["F2:side:l1", "F2:side:l2"])
  assert_eq(counts(wall), (2, 7, 6))
  assert_true(model.bodies()[0].sheet)
}

///|
test "a patch is thickened into a plate, which leaves the patch" {
  let model = @build.Model::open(
    design([
      outline(1, "XY", square_20),
      flat_patch(2, 1),
      thicken(
        3, "Patch2", "\"operation\":\"new_body\",\"body_names\":[\"Plate\"]",
      ),
    ]),
  )
  made(model, 2)
  assert_eq(face_list(model, "Patch2"), ["F2:face:0"])
  assert_true(body(model, "Patch2").is_surface())
  let plate = body(model, "Plate")
  assert_false(plate.is_surface())
  guard plate.shape.brep is Some(brep) else { fail("no plate") }
  let (volume, _) = @boolean.measure(brep)
  assert_true((volume - 800.0).abs() < 1.0e-9)
  assert_eq(face_list(model, "Plate"), [
    "F2:face:0", "F3:inner(F2:face:0)", "F3:blend(F2:face:0~1)", "F3:blend(F2:face:0~2)",
    "F3:blend(F2:face:0~3)", "F3:blend(F2:face:0~4)",
  ])
  // A solid isn't thickened.
  let solid = @build.Model::open(
    design([
      box(1, "0,0,0", "1 2 3", "new_body"),
      thicken(2, "Body1", "\"operation\":\"new_body\""),
    ]),
  )
  assert_eq(
    reason(solid, 1),
    "`Body1` is a solid, not a surface body: use Shell for a hollow solid, or Unstitch it into surfaces first",
  )
}

///|
test "surfaces are left out of cuts and joins beside them" {
  let sheet_first = [
    box(1, "0,0,0", "20 20 5", "new_body"),
    outline(2, "XY", square_20),
    flat_patch(3, 2),
  ]
  for operation in ["cut", "join"] {
    let model = @build.Model::open(
      design([..sheet_first, box(4, "5,5,-1", "4 4 9", operation)]),
    )
    made(model, 3)
    assert_eq(counts(body(model, "Patch3")), (1, 4, 4))
    assert_true(body(model, "Patch3").changed == [2])
  }
  let named = @build.Model::open(
    design(
      [
        ..sheet_first, "{\"id\":4,\"name\":\"Box4\",\"type\":\"box\",\"corner\":[5,5,-1],\"length\":\"4\",\"width\":\"4\",\"height\":\"9\",\"operation\":\"cut\",\"participants\":[\"Patch3\"]}",
      ],
    ),
  )
  assert_eq(
    reason(named, 3),
    "Patch3 is a surface body, and a cut needs a solid: cut it with Surface › Trim, or Thicken it first",
  )
}

///|
test "sheets are trimmed, sewn and extended" {
  let trim = (more : String) => {
    "{\"id\":4,\"name\":\"Trim4\",\"type\":\"surface_trim\",\"body\":\"Patch3\",\"keep\":[2,10,0],\"plane\":{\"type\":\"origin\",\"name\":\"XY\"}\{more}}"
  }
  // A wall across the patch at x = 8, and the patch cut by it.
  let base = [
    outline(1, "XY", [(8.0, -5.0), (8.0, 25.0), (30.0, 25.0)]),
    sheet(2, 1, "\"l1\"", "5"),
    outline(5, "XY", square_20),
    "{\"id\":3,\"name\":\"Patch3\",\"type\":\"patch\",\"sketch\":5,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Patch3\"]}",
  ]
  let across = (y : Double) => {
    "{\"id\":2,\"name\":\"Wall2\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"l1\"],\"extent\":{\"distance\":\"5\",\"start_offset\":\"\{y}\",\"direction\":\"positive\",\"convention\":\"total_distance\"},\"whole_curves\":true,\"body_names\":[\"Wall2\"]}"
  }
  let lowered = base.copy()
  lowered[1] = across(-2.0)
  let cut = @build.Model::open(
    design([..lowered, trim(",\"tool_body\":\"Wall2\"")]),
  )
  made(cut, 4)
  assert_eq(face_list(cut, "Patch3"), ["F3:face:0"])
  let ends = body(cut, "Patch3").shape.brep.map_or([], b => {
    b.vertices.map(v => v.point.x)
  })
  ends.sort()
  assert_eq(ends, [0.0, 0.0, 8.0, 8.0])
  // Each by the other, and sewn where they meet.
  let both = @build.Model::open(
    design(
      [
        ..lowered,
        trim(",\"with\":\"Wall2\",\"keep_with\":[[8,10,2]],\"stitch\":true"),
      ],
    ),
  )
  assert_eq(both.features()[4].notes, [])
  let sewn = body(both, "Patch3")
  assert_eq(face_list(both, "Patch3"), ["F3:face:0", "F2:side:l1"])
  assert_true(sewn.is_surface())
  assert_true(both.own_bodies().length() == 1)
  // Itself is no tool.
  let own = @build.Model::open(
    design([..lowered, trim(",\"tool_body\":\"Patch3\"")]),
  )
  assert_eq(reason(own, 4), "the cutting sheet must be another body")
  // The patch goes on past the edge at x = 20.
  let longer = @build.Model::open(
    design(
      [
        ..lowered, "{\"id\":4,\"name\":\"Extend4\",\"type\":\"surface_extend\",\"body\":\"Patch3\",\"distance\":\"7\",\"edges\":[[20,10,0]],\"stays_surface\":true}",
      ],
    ),
  )
  made(longer, 4)
  let far = body(longer, "Patch3").shape.brep.map_or(0.0, b => {
    b.vertices.fold(init=0.0, (m, v) => {
      if v.point.x > m {
        v.point.x
      } else {
        m
      }
    })
  })
  assert_true((far - 27.0).abs() < 1.0e-9)
}

///|
test "a stitch that leaves an opening says so" {
  let floor = outline(1, "XY", square_20)
  let model = (more : String) => {
    @build.Model::open(
      design([
        floor,
        flat_patch(2, 1),
        sheet(3, 1, "\"l1\",\"l2\",\"l3\",\"l4\"", "5"),
        "{\"id\":4,\"name\":\"Stitch4\",\"type\":\"stitch\",\"bodies\":[\"Patch2\",\"Wall3\"],\"tolerance\":\"0\",\"body_names\":[\"Tray\"]\{more}}",
      ]),
    )
  }
  let open = model("")
  made(open, 3)
  assert_eq(open.features()[3].notes, [
    "Stitch result `Tray` remains open (boundary edges: 4).",
  ])
  assert_eq(open.own_bodies().map(b => b.name), ["Tray"])
  assert_true(body(open, "Tray").is_surface())
  assert_eq(face_list(open, "Tray"), [
    "F2:face:0", "F3:side:l1", "F3:side:l2", "F3:side:l3", "F3:side:l4",
  ])
  assert_true(model(",\"allow_open\":true").features()[3].notes.is_empty())
}

///|
/// A half disc of radius 10 drawn in space, its arc by 112 samples, patched and thickened by 2,
/// and a round of 0.5 on edge `number` of the patch.
fn half_disc(format : Int32, number : Int32) -> Bytes {
  let samples = Array::makei(113, k => {
    let a = PI * k.to_double() / 112.0
    let (x, y) = if k == 0 {
      (10.0, 0.0)
    } else if k == 112 {
      (-10.0, 0.0)
    } else {
      (10.0 * @det.cos(a), 10.0 * @det.sin(a))
    }
    "[\{x},\{y},0]"
  }).join(",")
  let sketch = "{\"id\":1,\"name\":\"S\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]}],\"curves\":[],\"constraints\":[],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"arc\":{\"center\":[0,0,0],\"normal\":[0,0,1],\"radius\":10,\"start\":[10,0,0],\"end\":[-10,0,0]},\"pts\":[\{samples}]},{\"id\":\"w2\",\"space\":\"component\",\"pts\":[[-10,0,0],[10,0,0]]}],\"wires_joined\":true}}"
  let patch = "{\"id\":2,\"name\":\"Patch\",\"type\":\"patch\",\"sketch\":1,\"profiles\":{\"type\":\"indices\",\"indices\":[]},\"profiles_3d\":[0],\"body_names\":[\"P\"]}"
  let round = "{\"id\":4,\"name\":\"Round\",\"type\":\"fillet\",\"body\":\"Plate\",\"radius\":\"0.5\",\"edges\":[[0,0,2]],\"edge_names\":[\"F3:blend(F2:face:0~\{number})|F3:inner(F2:face:0)\"]}"
  let text = "{\"format\":\"solidcraft/\{format}\",\"name\":\"Untitled\",\"next_id\":9,\"units\":\"mm\",\"features\":[\{sketch},\{patch},\{thicken(3, "P", "\"operation\":\"new_body\",\"body_names\":[\"Plate\"]")},\{round}]}"
  @utf8.encode(text)
}

///|
test "a side of an older patch of a loop with an arc is found by its number then" {
  // The straight side was edge 57 of 113; the exact patch has two.
  let model = @build.Model::open(half_disc(98, 57))
  made(model, 3)
  guard body(model, "Plate").shape.brep is Some(brep) else { fail("no plate") }
  let (volume, _) = @boolean.measure(brep)
  // As the app has it (`patch_half_discs_saved.rs`).
  assert_true((volume / 313.086_370_272_342_55 - 1.0).abs() < 1.0e-7)
  // A design of today names its edges as they are.
  let model = @build.Model::open(half_disc(99, 57))
  assert_true(reason(model, 3).contains("F3:blend(F2:face:0~57)"))
}
