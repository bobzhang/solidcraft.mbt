// Sweeps kept parallel, twisted, sized or guided by rails, read from designs. The numbers
// with twelve digits are the original's app's (0.70.0) for the same designs.

///|
/// The square 10 by 10 on the ground swept along a line up to 40 or, `bent`, up to 30 and on to
/// (20, 50).
fn swept_square(
  options : String,
  bent~ : Bool = false,
  rail~ : (String, String) = ("5,0,0", "8,0,40"),
) -> @build.Model raise {
  let lines = if bent {
    [((0.0, 0.0), (0.0, 30.0)), ((0.0, 30.0), (20.0, 50.0))]
  } else {
    [((0.0, 0.0), (0.0, 40.0))]
  }
  let path = if bent { "\"l1\",\"l2\"" } else { "\"l1\"" }
  @build.Model::open(
    design([
      level(1, 5.0, 0.0),
      upright(2, lines),
      wires(3, [rail]),
      feature(
        4,
        "sweep",
        "\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\{path}],\{options}",
      ),
    ]),
  )
}

///|
fn is_sweep(
  model : @build.Model,
  size : Double,
  faces : (Int32, Int32, Int32),
) -> Unit raise {
  made(model, 3)
  let bar = body(model, "Body1")
  assert_eq(counts(bar), faces)
  assert_true((volume(bar) - size).abs() <= 1.0e-8 * size)
}

///|
test "a sweep keeps its profile parallel round a corner" {
  let kept = "\"orientation\":\"parallel\""
  is_sweep(swept_square(kept, bent=true), 5000.0, (8, 18, 12))
}

///|
test "a sweep twists and changes size along its path" {
  is_sweep(swept_square("\"twist\":\"90 deg\""), 3999.99999922, (6, 12, 8))
  is_sweep(swept_square("\"scale\":\"0.5\""), 2333.33333333, (6, 12, 8))
  let both = "\"twist\":\"90 deg\",\"scale\":\"0.5\""
  is_sweep(swept_square(both), 2333.33333281, (6, 12, 8))
}

///|
test "a sweep follows a guide rail" {
  let guided = "\"rails\":[{\"sketch\":3,\"curves\":[\"w1\"]}]"
  // the same as an end scale of 1.6
  is_sweep(swept_square(guided), 4000.0 * 5.16 / 3.0, (6, 12, 8))
  let short = swept_square(guided, rail=("5,0,0", "8,0,36"))
  let why = short.features()[3].reason().unwrap_or("")
  assert_true(why.contains("a guide rail stops 4 mm short of the path's end"))
}

///|
test "a sweep changes size round a corner" {
  let half = swept_square("\"scale\":\"0.5\"", bent=true)
  is_sweep(half, 3399.89349902, (15, 33, 20))
  // the walls along the two runs are the profile's sides, what lies past the corner is not
  let names = sorted_faces(body(half, "Body1"))
  for side in ["F4:side:l1", "F4:side:l2", "F4:side:l3", "F4:side:l4"] {
    assert_eq(names.filter(n => n.has_prefix(side)).length(), 2)
  }
}

///|
test "a sweep twists round a corner" {
  let twisted = swept_square("\"twist\":\"90 deg\"", bent=true)
  is_sweep(twisted, 5828.45714288, (21, 43, 24))
}

///|
/// A body named Tool and what a solid sweep with `more` makes of it.
fn slid_tool(tool : String, more : String) -> @build.Model raise {
  @build.Model::open(
    design([
      "{\"id\":1,\"name\":\"Tool1\",\"operation\":\"new_body\",\"body_names\":[\"Tool\"],\{tool}}",
      upright(2, [((0.0, 0.0), (9.0, 0.0))]),
      "{\"id\":3,\"name\":\"SolidSweep1\",\"type\":\"solid_sweep\",\"operation\":\"new_body\",\"body_names\":[\"Swept\"],\"tool\":\"Tool\",\{more}}",
    ]),
  )
}

///|
test "a solid sweep holds all its tool passes through" {
  let box = "\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"6\",\"height\":\"4\""
  let sizes = (model : @build.Model, volume_due : Double, faces) => {
    made(model, 2)
    let swept = body(model, "Swept")
    assert_eq(counts(swept), faces)
    assert_true((volume(swept) - volume_due).abs() <= 1.0e-9 * volume_due)
    // the tool stays as it is
    ignore(body(model, "Tool"))
  }
  let slide = (axis, by) => {
    "\"motion\":\"slide\",\"axis\":\{axis},\"distance\":\"\{by}\""
  }
  sizes(slid_tool(box, slide("[0,0,1]", "7")), 660.0, (6, 12, 8))
  sizes(
    slid_tool(box, slide("[8,5,3]", "9.899494936611665")),
    812.0,
    (12, 24, 14),
  )
  // the original's app of the design's day swept only a part of this tube
  // (solid_sweep_saved.rs, `a_torus_0_70_0_swept_short_along_a_line_is_whole_when_opened`)
  let ring = "\"type\":\"torus\",\"center\":[0,0,0],\"major\":\"3\",\"minor\":\"1\""
  let pi = 3.141592653589793
  let whole = 108.0 + 9.0 * pi + pi * (18.0 + 3.0 * pi + 4.0 / 3.0)
  let path = "\"motion\":\"path\",\"path_sketch\":2,\"path\":[\"l1\"]"
  let model = slid_tool(ring, path)
  made(model, 2)
  assert_true((volume(body(model, "Swept")) - whole).abs() <= 1.0e-6 * whole)
}

///|
test "what a solid sweep refuses" {
  let box = "\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"6\",\"height\":\"4\""
  let still = slid_tool(
    box, "\"motion\":\"slide\",\"axis\":[0,0,1],\"distance\":\"0\"",
  )
  assert_eq(
    still.features()[2].reason(),
    Some("solid sweep: the distance must not be zero"),
  )
  let turned = slid_tool(
    box, "\"motion\":\"turn\",\"axis\":[0,0,1],\"origin\":[-5,0,0],\"angle\":\"30 deg\"",
  )
  // as the web app 0.70.0 has it
  made(turned, 2)
  assert_true(
    (volume(body(turned, "Swept")) - 487.138622082).abs() <=
    1.0e-6 * 487.138622082,
  )
  // a ring turned so is not covered
  let ring = slid_tool(
    "\"type\":\"torus\",\"center\":[0,0,0],\"major\":\"3\",\"minor\":\"1\"", "\"motion\":\"turn\",\"axis\":[0,0,1],\"origin\":[-5,0,0],\"angle\":\"30 deg\"",
  )
  assert_true(ring.features()[2].outcome is NotCovered(_))
}

///|
fn surface_swept(more : String) -> @build.Model raise {
  @build.Model::open(
    design([
      level(1, 5.0, 0.0),
      upright(2, [((0.0, 0.0), (0.0, 40.0))]),
      "{\"id\":3,\"name\":\"SurfaceSweep1\",\"type\":\"surface_sweep\",\"body_names\":[\"Sheet\"],\"stays_surface\":true,\"sketch\":1,\"profiles\":{\"type\":\"all\"},\{more}}",
    ]),
  )
}

///|
test "a surface sweep is the walls of the solid one" {
  let model = surface_swept("\"path_sketch\":2,\"path\":[\"l1\"]")
  made(model, 2)
  let sheet = body(model, "Sheet")
  assert_true(sheet.is_surface())
  assert_eq(counts(sheet), (4, 12, 8))
  assert_eq(sorted_faces(sheet), [
    "F3:side:l1", "F3:side:l2", "F3:side:l3", "F3:side:l4",
  ])
  let gone = surface_swept(
    "\"path_sketch\":0,\"path\":[],\"path_body\":\"Box\",\"path_edges\":[[5,0,0]]",
  )
  assert_eq(gone.features()[2].reason(), Some("unknown body `Box`"))
}
