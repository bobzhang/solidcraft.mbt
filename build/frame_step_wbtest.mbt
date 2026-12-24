// Frames of straight members. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by their names and
// with their numbers; the designs here hold what its commands store.

///|
/// Frames of tubes 40 × 40 × 3 (outer radius 6, inner 3).
let frame_tube : String = "{\"kind\":\"rect_tube\",\"width\":40,\"height\":40,\"wall\":3}"

///|
/// The same without radii: its area is 40² − 34² = 444.
let frame_square : String = "{\"kind\":\"rect_tube\",\"width\":40,\"height\":40,\"wall\":3,\"outer_radius\":0,\"inner_radius\":0}"

///|
let frame_round : String = "{\"kind\":\"round_tube\",\"diameter\":40,\"wall\":3}"

///|
/// The section area of `frame_tube`.
fn frame_tube_area() -> Double {
  1600.0 - (4.0 - FRAME_PI) * 36.0 - (34.0 * 34.0 - (4.0 - FRAME_PI) * 9.0)
}

///|
/// A line of a frame sketch: its id and ends.
priv struct FrameLine {
  id : String
  a : (Double, Double)
  b : (Double, Double)
}

///|
fn fl(
  id : String,
  ax : Double,
  ay : Double,
  bx : Double,
  by : Double,
) -> FrameLine {
  { id, a: (ax, ay), b: (bx, by), }
}

///|
/// The lines through `points`, `l1`, `l2`…
fn frame_path(points : Array[(Double, Double)]) -> Array[FrameLine] {
  Array::makei(points.length() - 1, i => {
    id: "l\{i + 1}",
    a: points[i],
    b: points[i + 1],
  })
}

///|
/// A 600 × 400 rectangle: `l1` along the bottom, then round.
fn frame_rectangle() -> Array[FrameLine] {
  frame_path([
    (0.0, 0.0),
    (600.0, 0.0),
    (600.0, 400.0),
    (0.0, 400.0),
    (0.0, 0.0),
  ])
}

///|
/// A design with a frame on XY.
fn frame_design(
  lines : Array[FrameLine],
  profile : String,
  more : String,
  params~ : String = "",
) -> Bytes {
  let points = ["{\"id\":\"p0\",\"pos\":[0,0],\"fixed\":true}"]
  let curves = []
  for l in lines {
    let k = points.length()
    for p in [l.a, l.b] {
      points.push(
        "{\"id\":\"p\{points.length()}\",\"pos\":[\{p.0},\{p.1}],\"fixed\":false}",
      )
    }
    curves.push(
      "{\"id\":\"\{l.id}\",\"type\":\"line\",\"a\":\{k},\"b\":\{k + 1},\"construction\":false}",
    )
  }
  let text = "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":3,\"params\":[\{params}],\"features\":[{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":999,\"c\":99,\"l\":99,\"a\":99},\"curves\":[\{curves.join(",")}],\"points\":[\{points.join(",")}]}},{\"id\":2,\"name\":\"Frame1\",\"type\":\"frame_member\",\"suppressed\":false,\"path_sketch\":1,\"profile\":{\"source\":\"library\",\"profile\":\{profile}},\"section_face_order\":true\{more}}]}"
  @utf8.encode(text)
}

///|
/// The members of a frame on XY, or why it is refused.
fn frame_run(
  lines : Array[FrameLine],
  profile : String,
  more : String,
) -> Result[Array[(String, Shape)], String] raise {
  let model = Model::open(frame_design(lines, profile, more))
  match model.features()[1].outcome {
    Made => ()
    NotCovered(why) => return Err("not covered: \{why}")
    Failed(why) => return Err(why)
    _ => return Err("not built")
  }
  Ok(model.own_bodies().to_owned().map(b => (b.name, b.shape)))
}

///|
fn frame_made(
  lines : Array[FrameLine],
  profile : String,
  more : String,
) -> Array[(String, Shape)] raise {
  match frame_run(lines, profile, more) {
    Ok(made) => made
    Err(why) => fail(why)
  }
}

///|
/// A frame's body, its volume and its box.
fn frame_tube_of(
  made : Array[(String, Shape)],
  name : String,
) -> (Double, Box) raise {
  guard made.search_by(b => b.0 == name) is Some(i) else {
    fail("no \{name} among \{made.map(b => b.0).join(", ")}")
  }
  let brep = brep_of(made[i].1)
  brep.validate_built()
  (stock_mass(brep).0, exact_box(brep))
}

///|
fn close3(p : @values.Vec3, x : Double, y : Double, z : Double) -> Bool {
  (p.x - x).abs() < 1.0e-6 &&
  (p.y - y).abs() < 1.0e-6 &&
  (p.z - z).abs() < 1.0e-6
}

///|
/// A body's box, and its volume to a part in 10⁹ (the original's measure allows 10⁻³ there).
fn frame_is(
  made : Array[(String, Shape)],
  name : String,
  volume : Double,
  lo : (Double, Double, Double),
  hi : (Double, Double, Double),
  part~ : Double = 1.0e-9,
) -> Unit raise {
  let (v, b) = frame_tube_of(made, name)
  if !((v - volume).abs() <= part * volume) {
    fail("\{name}: volume \{v}, not \{volume}")
  }
  if !(close3(b.lo, lo.0, lo.1, lo.2) && close3(b.hi, hi.0, hi.1, hi.2)) {
    fail(
      "\{name}: from \{b.lo.x} \{b.lo.y} \{b.lo.z} to \{b.hi.x} \{b.hi.y} \{b.hi.z}",
    )
  }
}

///|
/// What every two bodies share, mm³.
fn frame_overlap(made : Array[(String, Shape)]) -> Double raise {
  let mut sum = 0.0
  for i in 0..<made.length() {
    for j in 0..<i {
      if boolean_brep(brep_of(made[i].1), brep_of(made[j].1), Intersect)
        is Some((c, _)) {
        sum += stock_mass(c).0
      }
    }
  }
  sum
}

///|
fn frame_refused(
  lines : Array[FrameLine],
  profile : String,
  more : String,
  why : String,
) -> Unit raise {
  match frame_run(lines, profile, more) {
    Ok(_) => fail("built, not refused with \{why}")
    Err(said) => if !said.contains(why) { fail(said) }
  }
}

///|
/// Tube names as members get them without any of their own.
fn frame_names(made : Array[(String, Shape)]) -> Array[String] {
  made.map(b => b.0)
}

///|
test "members_follow_every_line_of_a_rectangle" {
  let made = frame_made(frame_rectangle(), frame_tube, "")
  assert_eq(frame_names(made), [
    "Rect Tube 40x40x3", "Rect Tube 40x40x3 (2)", "Rect Tube 40x40x3 (3)", "Rect Tube 40x40x3 (4)",
  ])
  let a = frame_tube_area()
  frame_is(
    made,
    "Rect Tube 40x40x3",
    a * 600.0,
    (0.0, -20.0, -20.0),
    (600.0, 20.0, 20.0),
  )
  frame_is(
    made,
    "Rect Tube 40x40x3 (2)",
    a * 400.0,
    (580.0, 0.0, -20.0),
    (620.0, 400.0, 20.0),
  )
}

///|
test "members_are_made_of_a_standard_size_by_name" {
  let made = frame_made(frame_rectangle(), "{\"size\":\"RSC 203x89\"}", "")
  assert_eq(frame_names(made), [
    "RSC 203x89", "RSC 203x89 (2)", "RSC 203x89 (3)", "RSC 203x89 (4)",
  ])
  frame_is(
    made,
    "RSC 203x89",
    3790.0 * 600.0,
    (0.0, -44.45, -101.6),
    (600.0, 44.45, 101.6),
    part=0.005,
  )
  for
    bad in [
      ("{\"size\":\"RSC 999x99\"}", "nknown size"),
      (
        "{\"size\":\"RSC 203x89\",\"kind\":\"rect_tube\"}", "is a channel profile",
      ),
    ] {
    frame_refused(frame_rectangle(), bad.0, "", bad.1)
  }
}

///|
test "a_mitred_rectangle_meets_at_its_corners" {
  let made = frame_made(frame_rectangle(), frame_tube, ",\"corner\":\"mitre\"")
  let a = frame_tube_area()
  frame_is(
    made,
    "Rect Tube 40x40x3",
    a * 600.0,
    (-20.0, -20.0, -20.0),
    (620.0, 20.0, 20.0),
  )
  frame_is(
    made,
    "Rect Tube 40x40x3 (4)",
    a * 400.0,
    (-20.0, -20.0, -20.0),
    (20.0, 420.0, 20.0),
  )
  // `coped_leaves_mitres_alone`
  let coped = frame_made(
    frame_rectangle(),
    frame_tube,
    ",\"corner\":\"mitre\",\"coped\":true",
  )
  for i, b in made {
    assert_true(stock_mass(brep_of(b.1)) == stock_mass(brep_of(coped[i].1)))
  }
}

///|
/// Lines of 300 or 400 from (`x`, 0) to the origin and of 300 out of it at `deg` degrees.
fn frame_vee(x : Double, deg : Double) -> Array[FrameLine] {
  let t = deg * FRAME_PI / 180.0
  frame_path([(x, 0.0), (0.0, 0.0), (300.0 * @det.cos(t), 300.0 * @det.sin(t))])
}

///|
test "mitres_at_30_70_110_and_140_degrees" {
  for deg in [30.0, 70.0, 110.0, 140.0] {
    let made = frame_made(
      frame_vee(300.0, deg),
      frame_tube,
      ",\"corner\":\"mitre\"",
    )
    assert_eq(made.length(), 2)
    let (v, b) = frame_tube_of(made, "Rect Tube 40x40x3")
    let (w, _) = frame_tube_of(made, "Rect Tube 40x40x3 (2)")
    let want = frame_tube_area() * 300.0
    assert_true(
      (v - want).abs() < 1.0e-9 * want && (w - want).abs() < 1.0e-9 * want,
    )
    assert_true(
      (b.lo.x + 20.0 / @det.tan(deg * FRAME_PI / 360.0)).abs() < 1.0e-6,
    )
  }
  // `a_corner_sharper_than_five_degrees_fails`
  frame_refused(
    frame_vee(300.0, 4.0),
    frame_tube,
    ",\"corner\":\"mitre\"",
    "Corner at (0, 0, 0) is too sharp to finish",
  )
}

///|
test "members_in_line_are_left_square" {
  let made = frame_made(
    frame_path([(0.0, 0.0), (300.0, 0.0), (600.0, 0.0)]),
    frame_tube,
    ",\"corner\":\"mitre\"",
  )
  let v = frame_tube_area() * 300.0
  frame_is(
    made,
    "Rect Tube 40x40x3",
    v,
    (0.0, -20.0, -20.0),
    (300.0, 20.0, 20.0),
  )
  frame_is(
    made,
    "Rect Tube 40x40x3 (2)",
    v,
    (300.0, -20.0, -20.0),
    (600.0, 20.0, 20.0),
  )
}

///|
test "the_third_member_at_a_point_is_fitted_to_the_first_two" {
  let made = frame_made(
    [
      fl("a", 0.0, 0.0, 300.0, 0.0),
      fl("b", 300.0, 0.0, 600.0, 0.0),
      fl("up", 300.0, 0.0, 300.0, 300.0),
    ],
    frame_tube,
    ",\"corner\":\"mitre\",\"names\":{\"up\":\"Up\"}",
  )
  let a = frame_tube_area()
  frame_is(
    made,
    "Rect Tube 40x40x3",
    a * 300.0,
    (0.0, -20.0, -20.0),
    (300.0, 20.0, 20.0),
  )
  frame_is(
    made,
    "Rect Tube 40x40x3 (2)",
    a * 300.0,
    (300.0, -20.0, -20.0),
    (600.0, 20.0, 20.0),
  )
  frame_is(made, "Up", a * 280.0, (280.0, 20.0, -20.0), (320.0, 300.0, 20.0))
  assert_true(frame_overlap(made) < 1.0e-3)
}

///|
test "a_butted_rectangle_runs_its_long_sides_through" {
  let a = frame_tube_area()
  let butt = ",\"corner\":\"butt\""
  let made = frame_made(frame_rectangle(), frame_tube, butt)
  frame_is(
    made,
    "Rect Tube 40x40x3",
    a * 640.0,
    (-20.0, -20.0, -20.0),
    (620.0, 20.0, 20.0),
  )
  frame_is(
    made,
    "Rect Tube 40x40x3 (4)",
    a * 360.0,
    (-20.0, 20.0, -20.0),
    (20.0, 380.0, 20.0),
  )
  for role in ["corner_start", "corner_end"] {
    assert_true(made[0].1.faces.any(n => n.name == "F2:l1:\{role}"))
  }
  // `flip_runs_the_short_sides_through`
  let made = frame_made(frame_rectangle(), frame_tube, butt + ",\"flip\":true")
  frame_is(
    made,
    "Rect Tube 40x40x3",
    a * 560.0,
    (20.0, -20.0, -20.0),
    (580.0, 20.0, 20.0),
  )
  frame_is(
    made,
    "Rect Tube 40x40x3 (4)",
    a * 440.0,
    (-20.0, -20.0, -20.0),
    (20.0, 420.0, 20.0),
  )
}

///|
test "which_member_runs_through_follows_drawing_order_not_pick_order" {
  let lines = frame_path([
    (0.0, -200.0),
    (200.0, 0.0),
    (0.0, 200.0),
    (-200.0, 0.0),
    (0.0, -200.0),
  ])
  let names = ",\"corner\":\"butt\",\"names\":{\"l1\":\"l1\",\"l2\":\"l2\",\"l3\":\"l3\",\"l4\":\"l4\"}"
  let drawn = frame_made(lines, frame_tube, names)
  let picked = frame_made(
    lines,
    frame_tube,
    names + ",\"lines\":[\"l4\",\"l3\",\"l2\",\"l1\"]",
  )
  for b in drawn {
    let (v, box) = frame_tube_of(drawn, b.0)
    frame_is(
      picked,
      b.0,
      v,
      (box.lo.x, box.lo.y, box.lo.z),
      (box.hi.x, box.hi.y, box.hi.z),
    )
  }
}

///|
test "a_coped_butt_frame_matches_the_old_coped_corner_type" {
  // Recorded by the original at 4f4304424; its own 40 × 40 tube.
  for
    more in [
      ",\"corner\":\"butt\",\"coped\":true", ",\"corner\":\"coped_butt\"",
    ] {
    let made = frame_made(frame_rectangle(), frame_tube, more)
    frame_is(
      made,
      "Rect Tube 40x40x3",
      269_326.722_128_267,
      (-20.0, -20.0, -20.0),
      (620.0, 20.0, 20.0),
      part=1.0e-8,
    )
    frame_is(
      made,
      "Rect Tube 40x40x3 (2)",
      152_468.289_152_276,
      (580.0, 14.0, -20.0),
      (620.0, 386.0, 20.0),
      part=1.0e-8,
    )
    frame_is(
      made,
      "Rect Tube 40x40x3 (3)",
      269_326.722_128_268,
      (-20.0, 380.0, -20.0),
      (620.0, 420.0, 20.0),
      part=1.0e-8,
    )
    frame_is(
      made,
      "Rect Tube 40x40x3 (4)",
      152_468.289_152_276,
      (-20.0, 14.0, -20.0),
      (20.0, 386.0, 20.0),
      part=1.0e-8,
    )
  }
}

///|
test "one_corner_is_coped_by_its_override" {
  for
    item in [
      (",\"corner\":\"butt\"", true, 14.0, 380.0),
      (",\"corner\":\"butt\",\"coped\":true", false, 20.0, 386.0),
      (",\"corner\":\"auto\",\"coped\":true", false, 20.0, 386.0),
    ] {
    // The last is `an_auto_corner_fits_plain_by_its_own_coped`.
    let kind = if item.0.contains("auto") { "auto" } else { "butt" }
    let made = frame_made(
      frame_rectangle(),
      frame_tube,
      item.0 +
      ",\"corners\":[{\"members\":[\"l1\",\"l4\"],\"kind\":\"\{kind}\",\"coped\":\{item.1}}]",
    )
    let (_, b) = frame_tube_of(made, "Rect Tube 40x40x3 (4)")
    assert_true(
      (b.lo.y - item.2).abs() < 1.0e-3 && (b.hi.y - item.3).abs() < 1.0e-3,
    )
  }
}

///|
test "a_coped_angle_fills_the_corner_without_gaps" {
  let angle = "{\"kind\":\"angle\",\"width\":50,\"height\":50,\"thickness\":5,\"root_radius\":0,\"toe_radius\":0}"
  let made = frame_made(
    frame_rectangle(),
    angle,
    ",\"corner\":\"butt\",\"coped\":true",
  )
  let corner = 50.0 * 50.0 * 5.0 + 5.0 * 5.0 * 45.0
  for i in [0, 2] {
    let v = stock_mass(brep_of(made[i].1)).0
    assert_true((v - 475.0 * 650.0).abs() < 1.0e-9 * v)
  }
  for i in [1, 3] {
    let (v, b) = frame_tube_of(made, made[i].0)
    assert_true((v - (475.0 * 450.0 - 2.0 * corner)).abs() < 1.0e-9 * v)
    assert_true(
      (b.lo.y + 20.0).abs() < 1.0e-6 && (b.hi.y - 420.0).abs() < 1.0e-6,
    )
  }
}

///|
test "a_coped_round_tube_is_fishmouthed" {
  // A·360 + 2∫(20 − √(400 − z²)) dA over the annulus; Auto fits it so too.
  for
    more in [
      ",\"corner\":\"butt\",\"coped\":true", ",\"corner\":\"auto\"", ",\"corner\":\"auto\",\"mirror\":true",
      ",\"corner\":\"auto\",\"angle\":\"180 deg\"",
    ] {
    let made = frame_made(frame_rectangle(), frame_round, more)
    frame_is(
      made,
      "Round Tube 40x3 (4)",
      129_458.17,
      (-20.0, 0.0, -20.0),
      (20.0, 400.0, 20.0),
      part=1.0e-3,
    )
    // The same integral worked out again to twelve figures.
    frame_is(
      made,
      "Round Tube 40x3 (4)",
      129_458.116_011_298,
      (-20.0, 0.0, -20.0),
      (20.0, 400.0, 20.0),
      part=1.0e-11,
    )
    frame_is(
      made,
      "Round Tube 40x3",
      FRAME_PI * 111.0 * 640.0,
      (-20.0, -20.0, -20.0),
      (620.0, 20.0, 20.0),
    )
  }
}

///|
test "butts_at_70_and_110_degrees_meet_flush" {
  let a = frame_tube_area()
  for deg in [70.0, 110.0, 90.0] {
    for corner in ["butt", "auto"] {
      let s = @det.sin(deg * FRAME_PI / 180.0)
      let made = frame_made(
        frame_vee(400.0, deg),
        frame_tube,
        ",\"corner\":\"\{corner}\"",
      )
      let (t, u) = (
        frame_tube_of(made, "Rect Tube 40x40x3").0,
        frame_tube_of(made, "Rect Tube 40x40x3 (2)").0,
      )
      assert_true((t - a * (400.0 + 20.0 / s)).abs() < 1.0e-9 * t)
      assert_true((u - a * (300.0 - 20.0 / s)).abs() < 1.0e-9 * u)
    }
  }
}

///|
test "a_butt_at_150_degrees_is_flush" {
  let deg = 150.0 * FRAME_PI / 180.0
  let made = frame_made(
    frame_vee(400.0, 150.0),
    frame_tube,
    ",\"corner\":\"butt\"",
  )
  let (t, b) = frame_tube_of(made, "Rect Tube 40x40x3")
  assert_true(
    (t - frame_tube_area() * (400.0 + 20.0 / @det.sin(deg))).abs() < 1.0e-9 * t,
  )
  assert_true(
    (b.lo.x + 20.0 * (1.0 + @det.cos(FRAME_PI / 6.0)) / @det.sin(deg)).abs() <
    1.0e-6,
  )
}

///|
test "auto_at_20_degrees_is_an_angled_butt" {
  let made = frame_made(
    frame_vee(400.0, 160.0),
    frame_tube,
    ",\"corner\":\"auto\"",
  )
  frame_is(
    made,
    "Rect Tube 40x40x3",
    frame_tube_area() * 400.0,
    (0.0, -20.0, -20.0),
    (400.0, 20.0, 20.0),
  )
  let (v, b) = frame_tube_of(made, "Rect Tube 40x40x3 (2)")
  assert_true(
    (v - frame_tube_area() * 300.0).abs() < 1.0e-9 * v && b.hi.x.abs() < 1.0e-6,
  )
  assert_true(made[0].1.faces.any(n => n.name == "F2:l1:corner_end"))
  assert_true(made[1].1.faces.any(n => n.name == "F2:l2:corner_start"))
}

///|
test "auto_at_45_and_140_degrees_mitres" {
  for swing in [45.0, 140.0] {
    let made = frame_made(
      frame_vee(400.0, 180.0 - swing),
      frame_tube,
      ",\"corner\":\"auto\"",
    )
    let (t, b) = frame_tube_of(made, "Rect Tube 40x40x3")
    let (u, _) = frame_tube_of(made, "Rect Tube 40x40x3 (2)")
    assert_true((t - frame_tube_area() * 400.0).abs() < 1.0e-9 * t)
    assert_true((u - frame_tube_area() * 300.0).abs() < 1.0e-9 * u)
    assert_true(
      (b.lo.x + 20.0 / @det.tan((180.0 - swing) * FRAME_PI / 360.0)).abs() <
      1.0e-6,
    )
  }
  frame_refused(
    frame_vee(400.0, 4.0),
    frame_tube,
    ",\"corner\":\"auto\"",
    "Corner at (0, 0, 0) is too sharp to finish",
  )
}

///|
test "auto_rectangle_runs_its_long_sides_through" {
  let a = frame_tube_area()
  for more in ["", ",\"mirror\":true", ",\"angle\":\"180 deg\""] {
    let made = frame_made(
      frame_rectangle(),
      frame_tube,
      ",\"corner\":\"auto\"" + more,
    )
    frame_is(
      made,
      "Rect Tube 40x40x3",
      a * 640.0,
      (-20.0, -20.0, -20.0),
      (620.0, 20.0, 20.0),
    )
    frame_is(
      made,
      "Rect Tube 40x40x3 (4)",
      a * 360.0,
      (-20.0, 20.0, -20.0),
      (20.0, 380.0, 20.0),
    )
  }
}

///|
test "auto_fits_a_t_junction" {
  let made = frame_made(
    [..frame_rectangle(), fl("x", 300.0, 0.0, 300.0, 400.0)],
    frame_tube,
    ",\"corner\":\"auto\",\"names\":{\"x\":\"X\"}",
  )
  assert_eq(made.length(), 5)
  frame_is(
    made,
    "X",
    frame_tube_area() * 360.0,
    (280.0, 20.0, -20.0),
    (320.0, 380.0, 20.0),
  )
}

///|
test "an_auto_x_brace_keeps_one_diagonal_whole" {
  let d1 = fl("d1", 0.0, 0.0, 600.0, 400.0)
  let d2 = fl("d2", 0.0, 400.0, 600.0, 0.0)
  let more = ",\"corner\":\"auto\",\"names\":{\"d1\":\"D1\",\"d2\":\"D2\"}"
  let made = frame_made([..frame_rectangle(), d1, d2], frame_square, more)
  assert_eq(made.length(), 7)
  // A·L − 2C and A·(L/2 − 20/(12/13)) − C, as the original works them out.
  frame_is(
    made,
    "D1",
    279_714.873_823,
    (20.0, 20.0, -20.0),
    (580.0, 380.0, 20.0),
    part=1.0e-10,
  )
  frame_is(
    made,
    "D2",
    130_237.436_911,
    (20.0, 200.0, -20.0),
    (300.0, 380.0, 20.0),
    part=1.0e-10,
  )
  frame_is(
    made,
    "D2 · D1",
    130_237.436_911,
    (300.0, 20.0, -20.0),
    (580.0, 200.0, 20.0),
    part=1.0e-10,
  )
  assert_true(frame_overlap(made) < 1.0e-3)
  let alone = frame_made([..frame_rectangle(), d1], frame_square, more)
  frame_is(
    alone,
    "D1",
    279_714.873_823,
    (20.0, 20.0, -20.0),
    (580.0, 380.0, 20.0),
    part=1.0e-10,
  )
}

///|
test "adding_and_removing_a_crossing_keeps_other_names" {
  let made = frame_made(
    [
      ..frame_rectangle(),
      fl("d1", 0.0, 0.0, 600.0, 400.0),
      fl("d2", 0.0, 400.0, 600.0, 0.0),
      fl("brace", 150.0, 0.0, 150.0, 400.0),
    ],
    frame_tube,
    ",\"corner\":\"auto\",\"names\":{\"d1\":\"D1\",\"d2\":\"D2\"}",
  )
  assert_eq(made.length(), 10)
  let names = frame_names(made)
  assert_true(
    names.contains("D1 · Rect Tube 40x40x3 (5)") &&
    names.contains("D2 · Rect Tube 40x40x3 (5)"),
  )
}

///|
test "a_short_piece_past_a_crossing_keeps_what_lies_past_the_tube" {
  for top in [10.0, 30.0, 50.0] {
    let made = frame_made(
      [fl("h", 0.0, 0.0, 400.0, 0.0), fl("v", 200.0, -100.0, 200.0, top)],
      frame_tube,
      ",\"corner\":\"auto\",\"names\":{\"h\":\"H\",\"v\":\"V\"}",
    )
    let a = frame_tube_area()
    frame_is(made, "V", a * 80.0, (180.0, -100.0, -20.0), (220.0, -20.0, 20.0))
    if top < 20.0 {
      assert_eq(frame_names(made), ["H", "V"])
    } else {
      frame_is(
        made,
        "V · H",
        a * (top - 20.0),
        (180.0, 20.0, -20.0),
        (220.0, top, 20.0),
      )
    }
    assert_true(frame_overlap(made) < 1.0e-3)
  }
}

///|
test "an_error_about_a_piece_names_its_line" {
  frame_refused(
    [
      fl("h", 0.0, 0.0, 400.0, 0.0),
      fl("v", 200.0, -100.0, 200.0, 15.0),
      fl("w", 200.0, 15.0, 400.0, 15.0),
    ],
    frame_tube,
    ",\"corner\":\"auto\",\"coped\":true,\"corners\":[{\"members\":[\"w\",\"v\"],\"kind\":\"butt\"}]",
    "piece of `v` past `h` was cut away completely",
  )
}

///|
test "a_crossing_tubes_far_end_override_still_applies" {
  let lines = [
    fl("a", 0.0, 0.0, 600.0, 0.0),
    fl("b", 600.0, 0.0, 600.0, 400.0),
    fl("c", 300.0, -400.0, 300.0, 400.0),
  ]
  let more = ",\"corner\":\"auto\",\"names\":{\"a\":\"a\",\"b\":\"b\",\"c\":\"c\"}"
  let a = frame_tube_area()
  // The original's command turns `flip` into this order.
  for item in [("\"a\",\"b\"", 620.0, 20.0), ("\"b\",\"a\"", 580.0, -20.0)] {
    let made = frame_made(
      lines,
      frame_tube,
      more + ",\"corners\":[{\"members\":[\{item.0}],\"kind\":\"auto\"}]",
    )
    frame_is(
      made,
      "a · c",
      a * (item.1 - 320.0),
      (320.0, -20.0, -20.0),
      (item.1, 20.0, 20.0),
    )
    frame_is(
      made,
      "b",
      a * (400.0 - item.2),
      (580.0, item.2, -20.0),
      (620.0, 400.0, 20.0),
    )
    frame_is(made, "a", a * 280.0, (0.0, -20.0, -20.0), (280.0, 20.0, 20.0))
  }
}

///|
test "three_tubes_through_a_point_and_one_ending_there_never_overlap" {
  let made = frame_made(
    [
      fl("d", 0.0, 0.0, 600.0, 400.0),
      fl("h", 0.0, 200.0, 600.0, 200.0),
      fl("v", 300.0, 0.0, 300.0, 400.0),
      fl("e", 300.0, 200.0, 450.0, -100.0),
    ],
    frame_tube,
    ",\"corner\":\"auto\",\"names\":{\"d\":\"d\",\"h\":\"h\",\"v\":\"v\",\"e\":\"e\"}",
  )
  assert_eq(frame_names(made), ["d", "h", "h · d", "v", "v · d", "e"])
  assert_true(frame_overlap(made) < 1.0e-3)
}

///|
test "a_tee_on_an_open_section_reaches_across_its_open_side_to_the_far_face" {
  let sections = [
    (
      "{\"kind\":\"angle\",\"width\":50,\"height\":50,\"thickness\":6}", -19.0, -22.0,
    ),
    (
      "{\"kind\":\"channel\",\"height\":60,\"width\":45,\"web\":5,\"flange\":6}",
      -17.5, -17.5,
    ),
  ]
  for s in sections {
    for top in [200.0, 300.0] {
      for coped in [(false, s.1), (true, s.2)] {
        let made = frame_made(
          [fl("h", 0.0, 0.0, 400.0, 0.0), fl("v", 200.0, 0.0, top, 100.0)],
          s.0,
          ",\"corner\":\"butt\",\"coped\":\{coped.0},\"names\":{\"h\":\"H\",\"v\":\"V\"}",
        )
        let (_, b) = frame_tube_of(made, "V")
        assert_true((b.lo.y - coped.1).abs() < 1.0e-3)
        assert_true(frame_overlap(made) < 1.0e-3)
      }
    }
  }
}

///|
test "a_member_fitted_after_an_open_sections_tee_is_cut_to_the_tees_whole_reach" {
  for
    profile in [
      "{\"kind\":\"angle\",\"width\":50,\"height\":50,\"thickness\":6}", "{\"kind\":\"channel\",\"height\":60,\"width\":45,\"web\":5,\"flange\":6}",
    ] {
    for coped in [false, true] {
      let made = frame_made(
        [
          fl("h", 0.0, 0.0, 400.0, 0.0),
          fl("v", 200.0, 0.0, 200.0, 150.0),
          fl("d", 200.0, 0.0, 80.0, 120.0),
        ],
        profile,
        ",\"corner\":\"butt\",\"coped\":\{coped}",
      )
      assert_true(frame_overlap(made) < 1.0e-3)
    }
  }
}

///|
test "coped_cuts_a_crossing_and_an_overlap_to_the_tubes_shape" {
  let mut plain = 0.0
  for item in [(false, 20.0), (true, 14.0)] {
    let made = frame_made(
      [fl("h", 0.0, 0.0, 400.0, 0.0), fl("v", 200.0, -100.0, 200.0, 100.0)],
      frame_tube,
      ",\"corner\":\"butt\",\"coped\":\{item.0},\"names\":{\"h\":\"H\",\"v\":\"V\"}",
    )
    let (v, b) = frame_tube_of(made, "V")
    let (w, c) = frame_tube_of(made, "V · H")
    assert_true(
      (b.hi.y + item.1).abs() < 1.0e-3 && (c.lo.y - item.1).abs() < 1.0e-3,
    )
    assert_true(v > plain + 1.0 && w > plain + 1.0)
    assert_true(frame_overlap(made) < 1.0e-3)
    plain = v
  }
}

///|
test "bad frames are refused" {
  let corner = ",\"corner\":\"butt\",\"corners\":[{\"members\":[\"l1\",\"l3\"],\"kind\":\"mitre\"}]"
  frame_refused(
    frame_rectangle(),
    frame_tube,
    corner,
    "corner override is not at a corner of the frame",
  )
  frame_refused(
    frame_rectangle(),
    frame_tube,
    ",\"lines\":[\"l1\",\"l1\"]",
    "ine `l1` is listed twice",
  )
  frame_refused(
    frame_rectangle(),
    frame_tube,
    ",\"lines\":[\"l9\"]",
    "ine `l9` in Sketch1",
  )
  frame_refused(
    frame_rectangle(),
    "{\"kind\":\"bar\",\"width\":40}",
    "",
    "a bar profile needs `height`",
  )
}

///|
const FRAME_PI : Double = 3.141592653589793

///|
/// Not of the original: a frame is kept while nothing it is built from changes, and built again when a
/// value of its profile, its gap or a corner's does.
test "a kept frame follows its values" {
  let params = "{\"name\":\"wall\",\"expr\":\"3\",\"unit\":\"mm\",\"model\":false},{\"name\":\"gap\",\"expr\":\"0\",\"unit\":\"mm\",\"model\":false},{\"name\":\"other\",\"expr\":\"0\",\"unit\":\"mm\",\"model\":false}"
  let profile = "{\"kind\":\"rect_tube\",\"width\":\"40\",\"height\":\"40\",\"wall\":\"wall\"}"
  let more = ",\"corner\":\"butt\",\"gap\":\"gap\",\"corners\":[{\"members\":[{\"line\":\"l1\"},{\"line\":\"l2\"}],\"kind\":\"mitre\",\"gap\":\"other\"}]"
  let model = Model::open(
    frame_design(frame_rectangle(), profile, more, params~),
  )
  if model.features()[1].outcome is (Failed(why) | NotCovered(why)) {
    fail(why)
  }
  let volumes = () => model.own_bodies().map(b => fit_measure(b.shape).0)
  let first = volumes()
  assert_eq(first.length(), 4)
  let shapes = model.own_bodies().map(b => brep_of(b.shape))
  model.update()
  for i, b in model.own_bodies() {
    assert_true(physical_equal(brep_of(b.shape), shapes[i]))
  }
  let mut last = first
  for change in [("gap", "2"), ("other", "3"), ("wall", "4")] {
    model.set_parameter(change.0, change.1) |> ignore
    let now = volumes()
    assert_true(now != last)
    last = now
  }
}
