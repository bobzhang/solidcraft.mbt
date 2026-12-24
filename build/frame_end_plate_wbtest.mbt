// End plates. The tests are those of `crates/doc/src/end_plate.rs` on solids and designs, by their
// names and with their numbers; members run between points there drawn as lines of sketches. Left
// out: those of the caches, of marks, of the file format, and of the names a session pins (what the
// pinned names do is tested).

///|
/// A design's run after its last step.
fn state_of(features : Array[String]) -> Run raise {
  let run = Run::new(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":99,\"params\":[],\"features\":[\{features.join(",")}]}",
      ),
    ),
    None,
  )
  for r in run.evaluate() {
    match r.outcome {
      Failed(why) | NotCovered(why) => fail(why)
      _ => ()
    }
  }
  run
}

///|
fn plated_member(
  id : Int32,
  name : String,
  from : (Double, Double),
  to : (Double, Double),
  profile~ : String,
  more~ : String = "",
) -> String {
  members_between(
    id,
    name,
    [(p3(from.0, from.1, 0.0), p3(to.0, to.1, 0.0))],
    profile~,
    more~,
  )
}

///|
let plated_tube : String = "{\"kind\":\"rect_tube\",\"width\":\"40\",\"height\":\"40\",\"wall\":\"3\"}"

///|
fn plated_beam(height : String) -> String {
  "{\"kind\":\"i_beam\",\"height\":\"\{height}\",\"width\":\"100\",\"web\":\"6\",\"flange\":\"8\"}"
}

///|
/// A 600 tube `T` along X from the origin.
let tube_600 : String = plated_member(
  2,
  "T",
  (0.0, 0.0),
  (600.0, 0.0),
  profile=plated_tube,
)

///|
/// An L of 40 tubes mitred at (`x`, 0): `T` along X and `T (2)` along Y.
fn plated_corner(x : Double) -> String {
  members_between(
    2,
    "T",
    [(p3(0.0, 0.0, 0.0), p3(x, 0.0, 0.0)), (p3(x, 0.0, 0.0), p3(x, 400.0, 0.0))],
    profile=plated_tube,
    more=",\"corner\":\"mitre\"",
  )
}

///|
/// The end of `body` through `at` facing `n`, as a connector's `number`th.
fn plated_end(
  model : Model,
  body : String,
  at : (Double, Double),
  n : (Double, Double),
  number : Int32,
  feature~ : Int32 = 2,
  line~ : String = "pair1",
) -> String raise {
  let n = p3(n.0, n.1, 0.0).normalized().unwrap()
  let pick = end_pick(model, body, p3(at.0, at.1, 0.0), n, line~, feature~)
  "\{pick.strip_suffix("}").unwrap()},\"number\":\{number}}"
}

///|
fn plate_box(half : Double, t : Double, more~ : String = "") -> String {
  plate_rect(-half, half, -half, half, t, more~)
}

///|
fn plate_rect(
  x0 : Double,
  x1 : Double,
  y0 : Double,
  y1 : Double,
  t : Double,
  more~ : String = "",
) -> String {
  "{\"x0\":\"\{x0}\",\"x1\":\"\{x1}\",\"y0\":\"\{y0}\",\"y1\":\"\{y1}\",\"thickness\":\"\{t}\",\"chamfer\":{\"corner\":\"0\",\"top\":\"0\",\"bottom\":\"0\",\"hole_top\":\"0\",\"hole_bottom\":\"0\"}\{more}}"
}

///|
/// An Endplate Connector `EP-1` for square ends of `profile`, with M16 bolts.
fn connector(
  id : Int32,
  ends : Array[String],
  plate : String,
  profile~ : String,
  variant~ : String = "\"tilt\":0,\"axis\":\"x\"",
  holes~ : String = "",
  direction~ : String = "inward",
  mark~ : String = "EP-1",
  more~ : String = "",
) -> String {
  "{\"id\":\{id},\"name\":\"EP\{id}\",\"type\":\"frame_end_plate\",\"suppressed\":false,\"mark\":\"\{mark}\",\"variant\":{\"profile\":{\"source\":\"library\",\"profile\":\{profile}},\{variant}},\"ends\":[\{ends.join(",")}],\"plate\":\{plate},\"holes\":[\{holes}],\"bolt\":\"16\",\"slot\":\"0\",\"direction\":\"\{direction}\"\{more}}"
}

///|
fn face_plate(half : Double, t : Double) -> String {
  ",\"face\":{\"plate\":\{plate_box(half, t)},\"slot\":\"0\"}"
}

///|
/// What the last step says, which must not fail.
fn last_note(model : Model) -> String raise {
  all_made(model)
  model.features().last().unwrap().notes.join("; ")
}

///|
fn has_body(model : Model, name : String) -> Bool {
  model.own_bodies().any(b => b.name == name)
}

///|
fn tube_ends(model : Model) -> Array[String] raise {
  [
    plated_end(model, "T", (0.0, 0.0), (-1.0, 0.0), 1),
    plated_end(model, "T", (600.0, 0.0), (1.0, 0.0), 2),
  ]
}

///|
/// `T` with a connector on both ends.
fn plated_tube_model(
  plate : String,
  holes~ : String = "",
  direction~ : String = "inward",
  more~ : String = "",
) -> Model raise {
  let ends = tube_ends(trim_model([tube_600]))
  trim_model([
    tube_600,
    connector(9, ends, plate, profile=plated_tube, holes~, direction~, more~),
  ])
}

///|
fn spans(box : Box, lo : Double, hi : Double) -> Bool {
  (box.lo.x - lo).abs() < 1.0e-6 && (box.hi.x - hi).abs() < 1.0e-6
}

///|
let square_plate : @frame.PlateNums = {
  x0: -50,
  x1: 50,
  y0: -50,
  y1: 50,
  t: 10,
  hole: 18,
  slot: 0,
  limit: 0,
  corner: 0,
  top: 0,
  bottom: 0,
  hole_top: 0,
  hole_bottom: 0,
}

///|
fn plate_volume(
  p : @frame.PlateNums,
  holes : Array[@frame.HoleAt],
) -> Double raise {
  stock_mass(end_plate_solid(p, holes)).0
}

///|
test "plate_solid_volume_is_region_area_times_thickness" {
  let p = { ..square_plate, x0: -60, x1: 60, y0: -100, y1: 100, corner: 10, }
  let holes : Array[@frame.HoleAt] = [
    { x: -30, y: 50, vertical: false, },
    { x: 30, y: -50, vertical: false, },
  ]
  let want = @profile.Region2Geom::area(@frame.end_plate_region(p, holes)) *
    10.0
  let v = plate_volume(p, holes)
  assert_true((v - want).abs() < 1.0e-6 * want)
}

///|
test "edge_chamfers_take_their_triangles_off" {
  let v = plate_volume({ ..square_plate, top: 2, }, [])
  let want = 100.0 * 100.0 * 10.0 - 4.0 * 100.0 * 2.0 * 2.0 / 2.0
  assert_true((v - want).abs() < 1.0e-3 * want)
  // 1 mm hole chamfers take a ring off each end of the Ø18 hole: a 1 × 1 / 2 triangle turned round
  // the axis at its centroid's radius, 9 + 1/3 (Pappus).
  let hole : Array[@frame.HoleAt] = [{ x: 0, y: 0, vertical: false, }]
  let plain = plate_volume(square_plate, hole)
  let v = plate_volume({ ..square_plate, hole_top: 1, hole_bottom: 1, }, hole)
  let ring = 2.0 * (0.5 * 2.0 * 3.141592653589793 * (9.0 + 1.0 / 3.0))
  assert_true((plain - v - ring).abs() < 1.0e-9 * plain)
  // Every chamfer at once on a chamfered outline with slots both ways.
  let p : @frame.PlateNums = {
    x0: -60,
    x1: 60,
    y0: -100,
    y1: 100,
    t: 12,
    hole: 18,
    slot: 30,
    limit: 0,
    corner: 10,
    top: 1,
    bottom: 1,
    hole_top: 1,
    hole_bottom: 1,
  }
  let holes : Array[@frame.HoleAt] = [
    { x: -30, y: 50, vertical: true, },
    { x: 30, y: -50, vertical: false, },
  ]
  let full = @profile.Region2Geom::area(@frame.end_plate_region(p, holes)) *
    12.0
  let v = plate_volume(p, holes)
  assert_true(v < full && v > full * 0.9)
}

///|
test "end_frames_of_a_square_end_and_a_mitred_end" {
  let corner = plated_corner(600.0)
  let run = state_of([corner])
  let model = trim_model([corner])
  let step = Document::read(run.design).features[0]
  let frame_at = (at : (Double, Double), n : (Double, Double)) => {
    guard @json.parse(plated_end(model, "T", at, n, 1)) is Object(end) else {
      fail("no end")
    }
    run.end_frame(step, end)
  }
  let square = frame_at((0.0, 0.0), (-1.0, 0.0))
  let mitre = frame_at((600.0, 0.0), (1.0, 1.0))
  assert_true(square.plane.origin.len() < 1.0e-6)
  assert_true(mitre.plane.origin.dist(p3(600.0, 0.0, 0.0)) < 1.0e-6)
  assert_true(square.hand == -mitre.hand)
  assert_true(
    square.variant.tilt.abs() < 1.0e-9 &&
    (mitre.variant.tilt - 3.141592653589793 / 4.0).abs() < 1.0e-9,
  )
  // The tube is symmetric: no slope kept. Its vertical axis is the profile's y.
  assert_true(mitre.variant.sign is None && mitre.variant.axis == Y)
  assert_true(@frame.misfit(square.variant, square.variant) is None)
  assert_true(
    @frame.misfit(square.variant, mitre.variant).unwrap().contains("45° cut"),
  )
  // The section lies on the face: 40 square at the square end, 40√2 wide across the mitre.
  let size = (f : EndFrame) => {
    let b = @geom.Aabb2::from_iter(f.section[0].iter())
    (b.max - b.min, b.max + b.min)
  }
  let (s, c) = size(square)
  assert_true((s.x - 40.0).abs() < 1.0e-6 && (s.y - 40.0).abs() < 1.0e-6)
  assert_true(c.x.abs() < 1.0e-6 && c.y.abs() < 1.0e-6)
  let (s, _) = size(mitre)
  assert_true((s.x - 40.0 * 2.0.sqrt()).abs() < 1.0e-6)
  assert_true((s.y - 40.0).abs() < 1.0e-6)
  assert_eq(square.section.length(), 2)
  // The plate's x and y lie in the face.
  for f in [square, mitre] {
    assert_true(f.plane.normal().z.abs() < 1.0e-9)
    assert_true(f.plane.y.z.abs() > 1.0 - 1.0e-9)
  }
  // A side of the tube is no end.
  let side = end_pick(
    model,
    "T",
    p3(0.0, 0.0, 20.0),
    p3(0.0, 0.0, 1.0),
    line="pair1",
  )
  guard @json.parse(side) is Object(side) else { fail("no side") }
  try run.end_frame(step, side) catch {
    Invalid(why) =>
      assert_true(why.contains("the picked face is not an end of the member"))
    e => raise e
  } noraise {
    _ => fail("a side taken for an end")
  }
}

///|
test "end_plates_sit_on_each_end_and_cut_the_member_back" {
  let model = plated_tube_model(plate_box(40.0, 10.0))
  assert_eq(last_note(model), "")
  let (va, a) = cap_box(model, "EP-1.1")
  let (vb, b) = cap_box(model, "EP-1.2")
  for v in [va, vb] {
    assert_true((v - 80.0 * 80.0 * 10.0).abs() < 1.0e-6 * v)
  }
  // Each plate stands where the member's end was.
  assert_true(spans(a, 0.0, 10.0) && spans(b, 590.0, 600.0))
  assert_true(spans(cap_box(model, "T").1, 10.0, 590.0))
}

///|
test "outward_plates_leave_the_member_alone" {
  let model = plated_tube_model(plate_box(40.0, 10.0), direction="outward")
  assert_true(spans(cap_box(model, "T").1, 0.0, 600.0))
  assert_true(spans(cap_box(model, "EP-1.1").1, -10.0, 0.0))
  assert_true(spans(cap_box(model, "EP-1.2").1, 600.0, 610.0))
}

///|
test "face_plate_sits_outside_the_end_plate" {
  let model = plated_tube_model(
    plate_box(40.0, 10.0),
    more=face_plate(50.0, 12.0),
  )
  assert_true(spans(cap_box(model, "T").1, 22.0, 578.0))
  assert_true(spans(cap_box(model, "EP-1.1").1, 12.0, 22.0))
  assert_true(spans(cap_box(model, "EP-1.1 FP").1, 0.0, 12.0))
  assert_true(spans(cap_box(model, "EP-1.2").1, 578.0, 588.0))
  let fp = cap_box(model, "EP-1.2 FP").1
  assert_true(spans(fp, 588.0, 600.0))
  assert_true((fp.hi.y - fp.lo.y - 100.0).abs() < 1.0e-6)
}

///|
/// Two beams 200 deep with a connector on the far end of each, the first then `height` deep.
fn beams_model(
  first : String,
  second : String,
  more~ : String = "",
) -> Model raise {
  let beam = (id : Int32, name : String, y : Double, height : String) => {
    plated_member(id, name, (0.0, y), (600.0, y), profile=plated_beam(height))
  }
  let was = trim_model([beam(2, "B1", 0.0, "200"), beam(3, "B2", 500.0, "200")])
  let ends = [
    plated_end(was, "B1", (600.0, 0.0), (1.0, 0.0), 1),
    plated_end(was, "B2", (600.0, 500.0), (1.0, 0.0), 2, feature=3),
  ]
  trim_model([
    beam(2, "B1", 0.0, first),
    beam(3, "B2", 500.0, second),
    connector(
      9,
      ends,
      plate_rect(-60.0, 60.0, -110.0, 110.0, 10.0),
      profile=plated_beam("200"),
      more~,
    ),
  ])
}

///|
test "a_member_changed_upstream_drops_only_its_plate" {
  let model = beams_model("220", "200")
  let note = last_note(model)
  assert_true(note.contains("EP-1.1") && note.contains("I-Beam 220x100x6"))
  assert_true(!has_body(model, "EP-1.1") && has_body(model, "EP-1.2"))
  // The skipped end's member is left as it was; the other is cut back.
  assert_true(spans(cap_box(model, "B1").1, 0.0, 600.0))
  assert_true(spans(cap_box(model, "B2").1, 0.0, 590.0))
}

///|
test "inward_plates_longer_than_the_member_are_skipped" {
  let short = plated_member(
    3,
    "S",
    (0.0, 200.0),
    (15.0, 200.0),
    profile=plated_tube,
  )
  let was = trim_model([tube_600, short])
  let ends = [
    plated_end(was, "T", (600.0, 0.0), (1.0, 0.0), 1),
    plated_end(was, "S", (15.0, 200.0), (1.0, 0.0), 2, feature=3),
  ]
  let model = trim_model([
    tube_600,
    short,
    connector(
      9,
      ends,
      plate_box(40.0, 10.0),
      profile=plated_tube,
      more=face_plate(40.0, 12.0),
    ),
  ])
  assert_true(
    last_note(model).contains(
      "EP-1.2 needs a longer member for an inward plate 22 mm thick",
    ),
  )
  assert_true(
    !has_body(model, "EP-1.2") &&
    !has_body(model, "EP-1.2 FP") &&
    has_body(model, "EP-1.1 FP"),
  )
  assert_true(spans(cap_box(model, "S").1, 0.0, 15.0))
}

///|
test "every_end_skipped_fails_the_feature_with_the_first_reason" {
  let short = plated_member(
    2,
    "S",
    (0.0, 0.0),
    (15.0, 0.0),
    profile=plated_tube,
  )
  let end = plated_end(trim_model([short]), "S", (15.0, 0.0), (1.0, 0.0), 1)
  trim_refuses(
    [short, connector(9, [end], plate_box(40.0, 20.0), profile=plated_tube)],
    "EP-1.1 needs a longer member",
  )
}

///|
test "an_end_listed_twice_is_skipped_and_the_others_kept" {
  let was = trim_model([tube_600])
  let ends = [
    plated_end(was, "T", (0.0, 0.0), (-1.0, 0.0), 1),
    plated_end(was, "T", (0.0, 0.0), (-1.0, 0.0), 2),
    plated_end(was, "T", (600.0, 0.0), (1.0, 0.0), 3),
  ]
  let model = trim_model([
    tube_600,
    connector(9, ends, plate_box(40.0, 10.0), profile=plated_tube),
  ])
  assert_true(last_note(model).contains("EP-1.2: the same end as EP-1.1"))
  assert_true(
    has_body(model, "EP-1.1") &&
    !has_body(model, "EP-1.2") &&
    has_body(model, "EP-1.3"),
  )
}

///|
/// The holes of a body: a point on each one's axis and its radius.
fn round_holes(
  model : Model,
  name : String,
) -> Array[(@values.Vec3, Double)] raise {
  let out = []
  for face in brep_of(body_named(model, name).shape).faces {
    if face.surface is Cylinder(frame~, radius~) {
      out.push((frame.origin, radius))
    }
  }
  out
}

///|
test "left_handed_ends_get_the_mirror_image" {
  let model = plated_tube_model(
    plate_rect(-40.0, 40.0, -40.0, 80.0, 10.0),
    holes="{\"x\":\"20\",\"y\":\"50\"}",
  )
  // The hole's axis at each end, by the profile's x and y there: the same place on the profile, so
  // mirror images across the member's middle.
  guard round_holes(model, "EP-1.1") is [(a, ra)] &&
    round_holes(model, "EP-1.2") is [(b, rb)] else {
    fail("not one hole each")
  }
  assert_true((ra - 9.0).abs() < 1.0e-6 && (rb - 9.0).abs() < 1.0e-6)
  assert_true((a.y - b.y).abs() < 1.0e-6 && (a.z - b.z).abs() < 1.0e-6)
  assert_true((a.y.abs() - 20.0).abs() < 1.0e-6)
  assert_true((a.z - 50.0).abs() < 1.0e-6)
}

///|
test "a_mirrored_channel_gets_a_plate_on_each_end" {
  let channel = "{\"kind\":\"channel\",\"height\":\"100\",\"width\":\"50\",\"web\":\"6\",\"flange\":\"8\"}"
  let member_ = plated_member(
    2,
    "T",
    (0.0, 0.0),
    (600.0, 0.0),
    profile=channel,
    more=",\"mirror\":true",
  )
  let ends = tube_ends(trim_model([member_]))
  // Wider on the profile's +x side, so a plate the wrong way round shows.
  let model = trim_model([
    member_,
    connector(
      9,
      ends,
      plate_rect(-40.0, 60.0, -60.0, 60.0, 10.0),
      profile=channel,
    ),
  ])
  assert_eq(last_note(model), "")
  let (a, b) = (cap_box(model, "EP-1.1").1, cap_box(model, "EP-1.2").1)
  assert_true(a.lo.x.abs() < 1.0e-6 && (b.hi.x - 600.0).abs() < 1.0e-6)
  // Mirror images across the member's middle.
  assert_true(
    (a.lo.y - b.lo.y).abs() < 1.0e-6 && (a.hi.y - b.hi.y).abs() < 1.0e-6,
  )
  assert_true((a.hi.y + a.lo.y).abs() > 10.0)
}

///|
test "pinned_names_stay_with_their_ends_when_one_is_skipped" {
  let pinned = ",\"body_names\":[\"EP-1.1\",\"\",\"Right plate\"]"
  let made = (model : Model) => {
    model.own_bodies().filter(b => b.feature == 9).map(b => b.name).join(", ")
  }
  assert_eq(made(beams_model("220", "200", more=pinned)), "Right plate")
  // `a_skipped_trailing_end_keeps_its_pinned_name`
  assert_eq(made(beams_model("200", "220", more=pinned)), "EP-1.1")
  assert_eq(made(beams_model("200", "200", more=pinned)), "EP-1.1, Right plate")
}

///|
test "an_end_plate_pinned_as_its_face_plates_name_is_skipped_before_the_cut" {
  let model = plated_tube_model(
    plate_box(40.0, 10.0),
    more="\{face_plate(50.0, 12.0)},\"body_names\":[\"EP-1.1 FP\"]",
  )
  let note = last_note(model)
  assert_true(
    note.contains("EP-1.1") && note.contains("already named EP-1.1 FP"),
  )
  assert_eq(
    model.own_bodies().filter(b => b.feature == 9).map(b => b.name).join(", "),
    "EP-1.2, EP-1.2 FP",
  )
  // The skipped end is not cut back.
  assert_true(spans(cap_box(model, "T").1, 0.0, 578.0))
}

///|
test "turning_the_face_plate_on_keeps_the_pinned_names" {
  let model = plated_tube_model(
    plate_box(40.0, 10.0),
    more="\{face_plate(50.0, 12.0)},\"body_names\":[\"EP-1.1\",\"\",\"EP-1.2\"]",
  )
  assert_eq(last_note(model), "")
  assert_eq(
    model.own_bodies().filter(b => b.feature == 9).map(b => b.name).join(", "),
    "EP-1.1, EP-1.1 FP, EP-1.2, EP-1.2 FP",
  )
}

///|
let mitre_variant : String = "\"tilt\":0.7853981633974483,\"axis\":\"y\""

///|
/// How far along `n` a body reaches, from `at`.
fn far_along(
  model : Model,
  name : String,
  at : @values.Vec3,
  n : @values.Vec3,
) -> Double raise {
  brep_of(body_named(model, name).shape).vertices.fold(
    init=@double.neg_infinity,
    (far, v) => fmax(far, (v.point - at).dot(n)),
  )
}

///|
test "an_inward_plate_on_a_mitred_end_cuts_the_whole_section_back" {
  let corner = plated_corner(600.0)
  let end = plated_end(trim_model([corner]), "T", (600.0, 0.0), (1.0, 1.0), 1)
  let model = trim_model([
    corner,
    connector(
      9,
      [end],
      plate_box(40.0, 10.0),
      profile=plated_tube,
      variant=mitre_variant,
      more=face_plate(50.0, 12.0),
    ),
  ])
  all_made(model)
  // Nothing of the member is left past 22 behind the end's face.
  let n = p3(1.0, 1.0, 0.0).normalized().unwrap()
  let at = p3(600.0, 0.0, 0.0)
  assert_true((far_along(model, "T", at, n) + 22.0).abs() < 1.0e-6)
  assert_true((far_along(model, "EP-1.1", at, n) + 12.0).abs() < 1.0e-6)
  assert_true(far_along(model, "EP-1.1 FP", at, n).abs() < 1.0e-6)
}

///|
test "an_inward_plate_s_section_is_where_the_cut_back_member_meets_its_back_face" {
  let corner = plated_corner(600.0)
  let run = state_of([corner])
  let was = trim_model([corner])
  let step = Document::read(run.design).features[0]
  let mut hands = 0.0
  for body in [("T", "pair1", 1.0), ("T (2)", "pair2", -1.0)] {
    let (name, line, way) = body
    let end = plated_end(was, name, (600.0, 0.0), (way, way), 1, line~)
    guard @json.parse(end) is Object(picked) else { fail("no end") }
    let fr = run.end_frame(step, picked)
    hands += fr.hand
    assert_true(fr.section_at(0.0) == fr.section)
    let model = trim_model([
      corner,
      connector(
        9,
        [end],
        plate_box(40.0, 10.0),
        profile=plated_tube,
        variant=mitre_variant,
        more=face_plate(50.0, 12.0),
      ),
    ])
    all_made(model)
    // The cut-back member's corners on the back face, in plate mm.
    let n = fr.normal()
    let back = fr.plane.origin - n.scale(22.0)
    let met = @geom.Aabb2::from_iter(
      brep_of(body_named(model, name).shape).vertices
      .filter(v => (v.point - back).dot(n).abs() < 1.0e-6)
      .map(v => {
        @values.vec2(
          (v.point - back).dot(fr.plane.x),
          (v.point - back).dot(fr.plane.y),
        )
      })
      .iter(),
    )
    let drawn = @geom.Aabb2::from_iter(fr.section_at(22.0)[0].iter())
    let own = @geom.Aabb2::from_iter(fr.section[0].iter())
    let far = (a : @values.Vec2, b : @values.Vec2) => {
      ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).sqrt()
    }
    assert_true(
      far(drawn.min, met.min) < 1.0e-6 && far(drawn.max, met.max) < 1.0e-6,
    )
    // Moved 22 along the tilt.
    assert_true(far(drawn.min, own.min) > 20.0)
  }
  // One end of each hand.
  assert_eq(hands, 0.0)
}

///|
test "an_inward_stack_reaching_past_a_short_mitred_members_other_end_is_refused" {
  // The first member's mitred end is 100 from its square one at the centre but only 80 on the corner
  // side (56.6 across the face).
  let corner = plated_corner(100.0)
  let end = plated_end(trim_model([corner]), "T", (100.0, 0.0), (1.0, 1.0), 1)
  let with_ = (t : Double) => {
    [
      corner,
      connector(
        9,
        [end],
        plate_box(40.0, t),
        profile=plated_tube,
        variant=mitre_variant,
      ),
    ]
  }
  // 60 normal to the face is 84.9 along the member: past the corner side's 80.
  trim_refuses(with_(60.0), "needs a longer member")
  // 50 leaves the square end whole.
  let model = trim_model(with_(50.0))
  assert_eq(last_note(model), "")
  assert_true(cap_box(model, "T").1.lo.x.abs() < 1.0e-6)
}

///|
test "a_fitted_round_tube_end_is_refused" {
  let round = (d : String) => {
    "{\"kind\":\"round_tube\",\"diameter\":\"\{d}\",\"wall\":\"3\"}"
  }
  let a = plated_member(2, "A", (0.0, 0.0), (600.0, 0.0), profile=round("60"))
  let b = (more : String) => {
    plated_member(
      3,
      "B",
      (300.0, 0.0),
      (300.0, 300.0),
      profile=round("40"),
      more=",\"corner\":\"auto\"\{more}",
    )
  }
  // Picked square, then fitted to A upstream: the end is saddle-shaped.
  let end = plated_end(
    trim_model([a, b("")]),
    "B",
    (300.0, 0.0),
    (0.0, -1.0),
    1,
    feature=3,
  )
  trim_refuses(
    [
      a,
      b(",\"fit_ends\":true"),
      connector(9, [end], plate_box(40.0, 10.0), profile=round("40")),
    ],
    "isn't flat",
  )
}

///|
test "a_connector_with_both_face_and_mating_is_an_error_on_the_feature" {
  let ends = tube_ends(trim_model([tube_600]))
  let model = trim_model([
    tube_600,
    connector(
      8,
      [ends[0]],
      plate_box(40.0, 10.0),
      profile=plated_tube,
      direction="outward",
      more="\{face_plate(50.0, 12.0)},\"mating\":{\"hole\":\"18\",\"slot\":\"6\",\"hole_top\":\"1\",\"hole_bottom\":\"0.5\"}",
    ),
    connector(
      9,
      [ends[1]],
      plate_box(40.0, 10.0),
      profile=plated_tube,
      direction="outward",
      mark="EP-2",
    ),
  ])
  match model.features()[1].outcome {
    Failed(why) =>
      assert_true(why.contains("a face plate or a mating surface, not both"))
    _ => fail("not refused")
  }
  // The rest of the design still evaluates.
  assert_true(
    has_body(model, "EP-2.2") &&
    has_body(model, "T") &&
    !has_body(model, "EP-1.1"),
  )
}
