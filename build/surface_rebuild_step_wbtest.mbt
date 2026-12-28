// Rebuild Surface: the tests of crates/engine/src/cmd/net_edits_tests.rs, the designs its commands
// would make. Left out: undo and redo, the cold reopen, a component moved, an inch design (the
// command makes the length), and what the command alone refuses.

///|
fn rebuilt_design(steps : Array[String]) -> Model raise {
  trim_model(steps)
}

///|
/// A sketch with one spline (or a spline and lines) through its points.
fn spline_sketch(
  id : Int32,
  plane : String,
  at : Array[(Double, Double)],
  periodic~ : Bool = false,
  closing~ : Bool = false,
) -> String {
  let points = ["{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]}"]
  for i, p in at {
    points.push(
      "{\"fixed\":false,\"id\":\"p\{i + 1}\",\"pos\":[\{p.0},\{p.1}]}",
    )
  }
  let n = if closing { at.length() - 2 } else { at.length() }
  let through = Array::makei(n, i => (i + 1).to_string())
  if periodic {
    through.push("1")
  }
  let curves = [
    "{\"id\":\"c1\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"periodic\":\{periodic},\"pts\":[\{through.join(",")}]}",
  ]
  if closing {
    for k, ends in [(n, n + 1), (n + 1, n + 2), (n + 2, 1)] {
      curves.push(
        "{\"id\":\"c\{k + 2}\",\"construction\":false,\"type\":\"line\",\"a\":\{ends.0},\"b\":\{ends.1}}",
      )
    }
  }
  "{\"id\":\{id},\"name\":\"S\{id}\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":\{plane}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":99,\"c\":99,\"l\":99,\"a\":99},\"curves\":[\{curves.join(",")}],\"points\":[\{points.join(",")}]}}"
}

///|
fn level(z : Double) -> String {
  "{\"origin\":[0,0,\{z}],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}"
}

///|
const DOWN_XZ : String = "{\"origin\":[0,0,0],\"x_dir\":[1,0,0],\"y_dir\":[0,0,-1]}"

///|
fn extrude_first(id : Int32, name : String, by : String) -> String {
  "{\"id\":\{id},\"name\":\"E\{id}\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"type\":\"distance\",\"distance\":\"\{by}\"},\"operation\":\"new_body\",\"body_names\":[\"\{name}\"]}"
}

///|
fn lofted(id : Int32, a : Int32, b : Int32, name : String) -> String {
  "{\"id\":\{id},\"name\":\"L\{id}\",\"type\":\"surface_loft\",\"sections\":[{\"sketch\":\{a},\"curves\":[\"c1\"]},{\"sketch\":\{b},\"curves\":[\"c1\"]}],\"body_names\":[\"\{name}\"]}"
}

///|
fn turned_sheet(axis : String, angle : String, name : String) -> String {
  "{\"id\":2,\"name\":\"R\",\"type\":\"surface_revolve\",\"sketch\":1,\"curves\":[\"c1\"],\"axis\":\{axis},\"angle\":\"\{angle}\",\"faced\":true,\"whole_curves\":true,\"body_names\":[\"\{name}\"]}"
}

///|
fn rebuild_step(
  body : String,
  faces : Array[@values.Vec3],
  degree : (Int32, Int32),
  spans : (Int32, Int32),
  tolerance : String,
  more~ : String = "",
) -> String {
  let at = faces.map(p => "[\{p.x},\{p.y},\{p.z}]").join(",")
  "{\"id\":50,\"name\":\"Rebuild\",\"type\":\"surface_rebuild\",\"body\":\"\{body}\",\"faces\":[\{at}],\"degree\":{\"u\":\{degree.0},\"v\":\{degree.1}},\"spans\":{\"u\":\{spans.0},\"v\":\{spans.1}},\"tolerance\":\"\{tolerance}\"\{more}}"
}

///|
/// The kernel's own account of a rebuild of the body as the design leaves it.
fn rebuild_report(
  model : Model,
  body : String,
  faces : Array[@values.Vec3],
  degree : (Int32, Int32),
  spans : (Int32, Int32),
  tolerance : Double,
  keep~ : Bool = true,
) -> @surfaces.Rebuilt raise {
  let shape = body_named(model, body).shape
  guard shape.brep is Some(brep) else { fail("no record") }
  let edits = faces.map(p => {
    let far = face_distances(brep, p)
    let mut best = 0
    for i, d in far {
      if d < far[best] {
        best = i
      }
    }
    let e : @surfaces.FaceRebuild = { face: best, degree, spans, }
    e
  })
  @surfaces.rebuild_faces(brep, edits, tolerance, keep)
}

///|
fn why_refused(steps : Array[String]) -> String raise {
  let features = rebuilt_design(steps).features()
  for f in features[:features.length() - 1] {
    if f.outcome is (Failed(why) | NotCovered(why)) {
      fail(why)
    }
  }
  match features[features.length() - 1].outcome {
    Failed(why) => why
    NotCovered(why) => fail("not covered: \{why}")
    _ => fail("not refused")
  }
}

///|
fn edges_of(r : @surfaces.Rebuilt, kind : @surfaces.EdgeKind) -> Int32 {
  r.edges
  .iter()
  .filter(e => {
    match (e.1, kind) {
      (Free, Free)
      | (Seam, Seam)
      | (Inner, Inner)
      | (Followed, Followed)
      | (Held, Held) => true
      _ => false
    }
  })
  .count()
}

///|
fn body_measures(model : Model, name : String) -> @tess.Measures raise {
  guard body_named(model, name).shape.brep is Some(brep) else {
    fail("no record")
  }
  @tess.measure(brep)
}

///|
fn body_face_names(model : Model, name : String) -> Array[String] raise {
  body_named(model, name).shape.faces.map(f => f.name)
}

///|
/// 3 sin(2 pi x / 19).
fn wave_at(x : Double) -> Double {
  3.0 * @det.sin(2.0 * 3.141592653589793 * x / 19.0)
}

///|
fn wave_points(
  n : Int32,
  long : Double,
  up : Double,
) -> Array[(Double, Double)] {
  Array::makei(n + 1, i => {
    let x = long * i.to_double() / n.to_double()
    (x, up + wave_at(x))
  })
}

///|
fn lens_steps() -> Array[String] {
  [
    spline_sketch(
      1,
      level(0.0),
      [(60.0, 0.0), (70.0, 8.0), (80.0, 0.0), (70.0, -8.0)],
      periodic=true,
    ),
    extrude_first(2, "Lens", "20"),
  ]
}

///|
let lens_wall : @values.Vec3 = @values.vec3(70.0, 8.0, 10.0)

///|
test "a_periodic_wall_rebuilt_to_its_own_spans_keeps_the_solid_exactly" {
  let before = rebuilt_design(lens_steps())
  let steps = lens_steps()
  steps.push(rebuild_step("Lens", [lens_wall], (3, 1), (4, 1), "0.000001"))
  let model = rebuilt_design(steps)
  all_made(model)
  let r = rebuild_report(before, "Lens", [lens_wall], (3, 1), (4, 1), 1.0e-6)
  debug_inspect(r.faces[0].after, content="(7, 2)")
  assert_true(r.faces[0].bound <= 1.0e-9)
  assert_true((body_measures(model, "Lens").volume - 4880.0).abs() <= 1.0e-6)
  assert_eq(body_face_names(model, "Lens").length(), 3)
  assert_eq(body_face_names(model, "Lens"), body_face_names(before, "Lens"))
  assert_true(edges_of(r, Seam) > 0)
}

///|
test "a_lone_sheet_rebuilt_to_its_own_spans_keeps_its_area_and_free_edges" {
  let steps = [
    spline_sketch(1, level(0.0), [
      (0.0, 0.0),
      (10.0, 5.0),
      (20.0, 0.0),
      (30.0, 5.0),
    ]),
    "{\"id\":2,\"name\":\"E\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"c1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"10\"},\"whole_curves\":true,\"body_names\":[\"Sheet\"]}",
  ]
  let at = p3(10.0, 5.0, 5.0)
  let before = rebuilt_design(steps)
  steps.push(rebuild_step("Sheet", [at], (3, 1), (3, 1), "0.000001"))
  let model = rebuilt_design(steps)
  all_made(model)
  let r = rebuild_report(before, "Sheet", [at], (3, 1), (3, 1), 1.0e-6)
  debug_inspect(r.faces[0].after, content="(6, 2)")
  assert_true(r.faces[0].bound <= 1.0e-9)
  let (was, is_now) = (
    body_measures(before, "Sheet").area,
    body_measures(model, "Sheet").area,
  )
  assert_true((is_now - was).abs() <= 1.0e-9 * was)
  assert_eq(edges_of(r, Free), 4)
}

///|
test "a_dense_loft_rebuilds_lighter_within_its_tolerance_and_is_refused_past_it" {
  let steps = [
    spline_sketch(1, level(0.0), wave_points(200, 100.0, 0.0)),
    spline_sketch(2, level(20.0), wave_points(150, 100.0, 0.0)),
    lofted(3, 1, 2, "Wave"),
  ]
  let on = p3(50.0, wave_at(50.0), 0.0)
  let model = rebuilt_design(steps)
  let r = rebuild_report(model, "Wave", [on], (1, 3), (1, 100), 1.0e-3)
  debug_inspect(r.faces[0].before, content="(2, 129)")
  debug_inspect(r.faces[0].after, content="(2, 103)")
  assert_true(r.faces[0].bound > 0.0 && r.faces[0].bound <= 0.001)
  steps.push(rebuild_step("Wave", [on], (1, 3), (1, 20), "0.001"))
  assert_true(why_refused(steps).contains("past_tolerance"))
}

///|
test "a_wave_wall_rebuilt_in_a_solid_takes_its_caps_with_it" {
  let outline = wave_points(20, 100.0, 10.0)
  outline.push((100.0, 0.0))
  outline.push((0.0, 0.0))
  let steps = [
    spline_sketch(1, level(0.0), outline, closing=true),
    extrude_first(2, "Block", "20"),
  ]
  let wall = p3(50.0, 10.0 + wave_at(50.0), 10.0)
  let before = rebuilt_design(steps)
  steps.push(rebuild_step("Block", [wall], (3, 1), (40, 1), "0.05"))
  let model = rebuilt_design(steps)
  all_made(model)
  let r = rebuild_report(before, "Block", [wall], (3, 1), (40, 1), 0.05)
  let bound = r.faces[0].bound
  assert_true(bound <= 0.05)
  let (a, b) = (
    body_named(before, "Block").shape,
    body_named(model, "Block").shape,
  )
  guard a.brep is Some(was) && b.brep is Some(made) else { fail("no record") }
  let side = @tess.face_area(was, r.faces[0].face)
  let (v0, v1) = (@tess.measure(was).volume, @tess.measure(made).volume)
  assert_true((v1 - v0).abs() <= 1.01 * bound * side)
  assert_true(edges_of(r, Followed) > 0)
  assert_eq(made.faces.length(), was.faces.length())
  assert_eq(made.edges.length(), was.edges.length())
}

///|
fn two_loft_steps() -> Array[String] {
  let points = wave_points(8, 40.0, 0.0)
  [
    spline_sketch(1, level(0.0), points),
    spline_sketch(2, level(20.0), points),
    spline_sketch(3, level(40.0), points),
    lofted(4, 1, 2, "L1"),
    lofted(5, 2, 3, "L2"),
    "{\"id\":6,\"name\":\"Stitch\",\"type\":\"stitch\",\"bodies\":[\"L1\",\"L2\"],\"tolerance\":\"0\"}",
  ]
}

///|
test "a_shared_edge_is_held_by_both_faces_or_refused" {
  let (low, high) = (
    p3(20.0, wave_at(20.0), 10.0),
    p3(20.0, wave_at(20.0), 30.0),
  )
  let steps = two_loft_steps()
  let before = rebuilt_design(steps)
  steps.push(rebuild_step("L1", [low], (3, 3), (4, 4), "5"))
  assert_true(why_refused(steps).contains("held_edge"))
  ignore(steps.pop())
  steps.push(rebuild_step("L1", [low, high], (3, 3), (4, 4), "5"))
  all_made(rebuilt_design(steps))
  let r = rebuild_report(before, "L1", [low, high], (3, 3), (4, 4), 5.0)
  assert_eq(edges_of(r, Inner), 1)
  // with g0 only: the inner edge's normals agree still (`a_g0_rebuild_reports_the_angle…`, told
  // from the area both keep)
  let loose = rebuild_report(
    before,
    "L1",
    [low, high],
    (3, 3),
    (4, 4),
    5.0,
    keep=false,
  )
  assert_eq(edges_of(loose, Inner), 1)
  assert_eq(edges_of(loose, Free), 6)
}

///|
test "a_rational_face_is_rebuilt_to_a_polynomial_net" {
  let at = p3(14.0, 5.0, 0.0)
  let steps = [
    spline_sketch(1, level(0.0), [(10.0, 0.0), (14.0, 5.0), (12.0, 10.0)]),
    turned_sheet("{\"type\":\"sketch_axis\",\"axis\":\"y\"}", "90", "Turned"),
  ]
  let before = rebuilt_design(steps)
  let r = rebuild_report(before, "Turned", [at], (3, 3), (4, 4), 0.1)
  debug_inspect(r.faces[0].after, content="(7, 7)")
  assert_true(r.faces[0].bound > 0.0 && r.faces[0].bound <= 0.1)
  steps.push(rebuild_step("Turned", [at], (3, 3), (4, 4), "0.1"))
  let model = rebuilt_design(steps)
  all_made(model)
  guard body_named(model, "Turned").shape.brep is Some(brep) &&
    brep.faces[0].surface is Spline(..) else {
    fail("a rational net")
  }
}

///|
fn whole_turn_steps() -> Array[String] {
  [
    spline_sketch(1, DOWN_XZ, [(10.0, 0.0), (15.0, -10.0), (12.0, -20.0)]),
    turned_sheet("{\"type\":\"sketch_axis\",\"axis\":\"y\"}", "360", "R"),
  ]
}

///|
test "the_issue_s_whole_turn_is_rebuilt_or_refused_with_its_bound" {
  let at = p3(15.0, 0.0, 10.0)
  let steps = whole_turn_steps()
  let before = rebuilt_design(steps)
  steps.push(rebuild_step("R", [at], (3, 3), (8, 8), "0.001"))
  let why = why_refused(steps)
  assert_true(why.contains("past_tolerance"))
  guard why.find("certified bound is ") is Some(i) else { fail(why) }
  let rest = why[i + "certified bound is ".length():].to_owned()
  guard rest.find(" ") is Some(j) else { fail(why) }
  assert_true(@string.parse_double(rest[:j]) >= 0.1159)
  ignore(steps.pop())
  steps.push(rebuild_step("R", [at], (3, 3), (32, 8), "0.05"))
  let model = rebuilt_design(steps)
  all_made(model)
  let r = rebuild_report(before, "R", [at], (3, 3), (32, 8), 0.05)
  debug_inspect(r.faces[0].after, content="(35, 11)")
  assert_true(r.faces[0].bound >= 0.0051 && r.faces[0].bound <= 0.05)
  assert_true(edges_of(r, Seam) > 0)
  guard body_named(model, "R").shape.brep is Some(brep) &&
    brep.faces[0].surface is Spline(..) else {
    fail("a rational net")
  }
}

///|
test "the_whole_turn_with_a_straight_profile_is_past_its_tolerance" {
  let steps = whole_turn_steps()
  steps.push(rebuild_step("R", [p3(15.0, 0.0, 10.0)], (3, 1), (8, 1), "1"))
  assert_true(why_refused(steps).contains("past_tolerance"))
}

///|
test "a_trimmed_face_is_refused" {
  let steps = lens_steps()
  steps.push(
    "{\"id\":3,\"name\":\"Hole\",\"type\":\"cylinder\",\"base\":[70,-20,10],\"axis\":[0,1,0],\"radius\":\"3\",\"height\":\"40\",\"operation\":\"cut\",\"targets\":[\"Lens\"]}",
  )
  steps.push(
    rebuild_step("Lens", [p3(70.0, 8.0, 15.0)], (3, 1), (4, 1), "0.000001"),
  )
  assert_true(why_refused(steps).contains("trimmed"))
}

///|
test "a_plane_is_refused" {
  let steps = [
    "{\"id\":1,\"name\":\"Box\",\"type\":\"box\",\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"corner\":[-5,-5,0],\"operation\":\"new_body\",\"body_names\":[\"Block\"]}",
    rebuild_step("Block", [p3(0.0, 0.0, 10.0)], (3, 3), (2, 2), "0.1"),
  ]
  assert_true(why_refused(steps).contains("not_spline"))
}

///|
/// Of the hostile parameters those a design can hold, each refused with its own words.
test "hostile_rebuild_parameters_are_refused_and_change_nothing" {
  let before = rebuilt_design(lens_steps())
  let bad = (step : String, says : String) => {
    let steps = lens_steps()
    steps.push(step)
    let model = rebuilt_design(steps)
    let features = model.features()
    guard features[features.length() - 1].outcome is Failed(why) else {
      fail("not refused: \{says}")
    }
    if !why.contains(says) {
      fail("\{why}, not \{says}")
    }
    assert_eq(
      body_measures(model, "Lens").volume,
      body_measures(before, "Lens").volume,
    )
  }
  let with_ = (
    body : String,
    at : @values.Vec3,
    d : (Int32, Int32),
    s : (Int32, Int32),
    t : String,
  ) => rebuild_step(body, [at], d, s, t)
  let (d, s) = ((3, 1), (4, 1))
  for t in ["0", "-1", "101", "1e400", "no_such_parameter"] {
    bad(with_("Lens", lens_wall, d, s, t), "")
  }
  for t in ["0", "-1", "101"] {
    bad(with_("Lens", lens_wall, d, s, t), "tolerance")
  }
  bad(with_("Lens", lens_wall, (0, 1), s, "0.01"), "degree")
  bad(with_("Lens", lens_wall, (17, 1), s, "0.01"), "degree")
  bad(with_("Lens", lens_wall, (-1, 1), s, "0.01"), "degree")
  bad(with_("Lens", lens_wall, d, (0, 1), "0.01"), "span")
  bad(with_("Lens", lens_wall, d, (4095, 1), "0.01"), "spans")
  bad(rebuild_step("Lens", [], d, s, "0.01"), "faces")
  bad(with_("Lens", p3(1000.0, 1000.0, 1000.0), d, s, "0.01"), "no face")
  bad(with_("Nope", lens_wall, d, s, "0.01"), "Nope")
  bad(
    rebuild_step(
      "Lens",
      [lens_wall],
      d,
      s,
      "0.01",
      more=",\"continuity\":\"g1\"",
    ),
    "continuity",
  )
}

///|
test "a_rebuild_replays_with_its_face_names" {
  let before = rebuilt_design(lens_steps())
  let steps = lens_steps()
  steps.push(rebuild_step("Lens", [lens_wall], (3, 1), (8, 1), "0.000001"))
  let model = rebuilt_design(steps)
  all_made(model)
  let r = rebuild_report(before, "Lens", [lens_wall], (3, 1), (8, 1), 1.0e-6)
  debug_inspect(r.faces[0].before, content="(13, 2)")
  debug_inspect(r.faces[0].after, content="(11, 2)")
  assert_eq(body_face_names(model, "Lens"), body_face_names(before, "Lens"))
  assert_true((body_measures(model, "Lens").volume - 4880.0).abs() <= 1.0e-6)
}
