// The tests of `crates/doc/src/end_plate.rs` on the plate alone. Those of its solids and of the
// designs are `build`'s; the caches they count aren't ported.

///|
fn plate_nums(slot : Double) -> @frame.PlateNums {
  {
    x0: -60,
    x1: 60,
    y0: -100,
    y1: 100,
    t: 12,
    hole: 18,
    slot,
    limit: 0,
    corner: 10,
    top: 0,
    bottom: 0,
    hole_top: 0,
    hole_bottom: 0,
  }
}

///|
fn hole_at(x : Double, y : Double, vertical : Bool) -> @frame.HoleAt {
  { x, y, vertical, }
}

///|
/// An I-beam 100 deep and 50 wide (web 4.5, flanges 7).
fn ibeam_section() -> Array[Array[@values.Vec2]] raise {
  section_of(
    IBeam(height=100, width=50, web=4.5, flange=7, root_radius=Some(0)),
  )
}

///|
fn section_of(profile : @frame.Profile) -> Array[Array[@values.Vec2]] raise {
  let r = profile.region()
  [r.outer, ..r.holes].map(l => @profile.Loop2Geom::polyline(l, 0.05).items)
}

///|
fn has_line(
  c : Array[@frame.PlateCheck],
  level : @frame.CheckLevel,
  text : String,
) -> Bool {
  c.any(c => c.level == level && c.text == text)
}

///|
fn refusal_of(
  p : @frame.PlateNums,
  holes : Array[@frame.HoleAt],
) -> String raise {
  let _ = @frame.end_plate_region(p, holes) catch {
    Invalid(why) => return why
    e => raise e
  }
  ""
}

///|
test "bolt_clearance_is_iso_273_medium_below_m12_and_bolt_plus_two_above" {
  @debug.assert_eq([4.0, 5, 6, 8, 10, 12, 16, 30].map(@frame.clearance), [
    4.5, 5.5, 6.6, 9, 11, 14, 18, 32,
  ])
}

///|
test "edge_distance_under_one_and_a_half_d_warns" {
  let c = @frame.end_plate_checks(
    plate_nums(0),
    None,
    [hole_at(40, 0, false)],
    16,
    [],
  )
  guard c.iter().find_first(c => c.level == Warn) is Some(warn) else {
    fail("no warning")
  }
  assert_true(
    warn.text.contains("edge distance 20") && warn.text.contains("1.5d = 24"),
  )
  // A slot's edge distance is from its nearer end's centre: 30 long along x puts it 15 nearer.
  let c = @frame.end_plate_checks(
    plate_nums(30),
    None,
    [hole_at(25, 0, false)],
    16,
    [],
  )
  assert_true(
    has_line(
      c,
      Warn,
      "Hole 1: edge distance 20 (from the slot end's centre) is under 1.5d = 24",
    ),
  )
  let c = @frame.end_plate_checks(
    plate_nums(30),
    None,
    [hole_at(25, 0, true)],
    16,
    [],
  )
  @debug.assert_eq(c[0], {
    level: Fine,
    text: "1 hole: edge distances and spacing look fine",
  })
}

///|
test "end_plate_hole_edge_limit_is_read_checked_and_refused_when_negative" {
  // Ø 18 at x 42 on a plate to x 60: its edge is 9 from the side.
  let limited = { ..plate_nums(0), limit: 10, corner: 0, }
  let c = @frame.end_plate_checks(
    limited,
    None,
    [hole_at(42, 0, false), hole_at(0, 0, false), hole_at(-38, 0, false)],
    4,
    [],
  )
  @debug.assert_eq(c.filter(c => c.level == Warn).map(c => c.text), [
    "Hole 1 is 9 mm from the edge, under the 10 mm limit",
  ])
  // The corner chamfer's edge counts too.
  let c = @frame.end_plate_checks(
    { ..limited, corner: 30, },
    None,
    [hole_at(35, 75, false)],
    4,
    [],
  )
  assert_true(
    c.any(c => {
      c.text.has_prefix("Hole 1 is ") &&
      c.text.has_suffix("under the 10 mm limit")
    }),
  )
  // The face plate's own limit, prefixed.
  let c = @frame.end_plate_checks(
    plate_nums(0),
    Some(limited),
    [hole_at(42, 0, false)],
    4,
    [],
  )
  assert_true(
    has_line(
      c,
      Warn,
      "Face plate: Hole 1 is 9 mm from the edge, under the 10 mm limit",
    ),
  )
  // Negative: an error line, and the plate isn't built.
  let bad = { ..plate_nums(0), limit: -1, }
  assert_true(
    has_line(
      @frame.end_plate_checks(bad, None, [], 4, []),
      Err,
      "The Hole Edge Limit can't be negative",
    ),
  )
  assert_true(refusal_of(bad, []).contains("Hole Edge Limit"))
  assert_true(
    refusal_of({ ..plate_nums(0), limit: @double.not_a_number, }, []) != "",
  )
}

///|
test "holes_on_the_web_cut_steel" {
  let sec = ibeam_section()
  let cuts = "Hole 1 cuts into the profile's steel"
  let c = @frame.end_plate_checks(
    plate_nums(0),
    None,
    [hole_at(0, 0, false)],
    16,
    sec,
  )
  assert_true(has_line(c, Warn, cuts))
  // Clear of the web and the flanges, and outside the section: no cut.
  let c = @frame.end_plate_checks(
    plate_nums(0),
    None,
    [hole_at(15, 0, false), hole_at(-15, 0, false), hole_at(0, -75, false)],
    16,
    sec,
  )
  assert_true(!c.any(c => c.text.contains("cuts into")))
  // A slot along y from (15, 0) reaches the flange at y = 43 with its end only when long enough.
  let c = @frame.end_plate_checks(
    plate_nums(80),
    None,
    [hole_at(15, 0, true)],
    16,
    sec,
  )
  assert_true(has_line(c, Warn, cuts))
}

///|
test "holes_in_a_tube_cut_steel_only_across_its_wall" {
  let sec = section_of(
    RectTube(width=60, height=60, wall=4, outer_radius=None, inner_radius=None),
  )
  assert_eq(sec.length(), 2)
  let c = @frame.end_plate_checks(
    plate_nums(0),
    None,
    [hole_at(0, 0, false)],
    16,
    sec,
  )
  assert_true(!c.any(c => c.text.contains("cuts into")))
  // Straddling the wall at x = 26..30.
  let c = @frame.end_plate_checks(
    plate_nums(0),
    None,
    [hole_at(28, 0, false)],
    16,
    sec,
  )
  assert_true(has_line(c, Warn, "Hole 1 cuts into the profile's steel"))
}

///|
test "face_plate_checks_are_prefixed_and_info_comes_last" {
  let sec = ibeam_section()
  let placeholder : @frame.PlateCheck = {
    level: Info,
    text: "These checks are placeholders; the standards rules come later",
  }
  // The end plate is 80 deep, so it doesn't cover the 100-deep section; the face plate is 60 wide.
  let end = { ..plate_nums(0), y0: -40, y1: 40, }
  let face = { ..end, x0: -30, x1: 30, corner: 0, }
  let c = @frame.end_plate_checks(
    end,
    Some(face),
    [hole_at(15, 0, false)],
    16,
    sec,
  )
  @debug.assert_eq(c, [
    { level: Fine, text: "1 hole: edge distances and spacing look fine", },
    {
      level: Warn,
      text: "Face plate: Hole 1: edge distance 15 (from the slot end's centre) is under 1.5d = 24",
    },
    { level: Info, text: "The plate doesn't cover the whole section", },
    placeholder,
  ])
  // The face plate's own Info lines are dropped; errors and spacing carry the prefix.
  let bad = { ..face, top: 7, bottom: 6, }
  let c = @frame.end_plate_checks(plate_nums(0), Some(bad), [], 16, sec)
  @debug.assert_eq(c, [
    {
      level: Err,
      text: "Face plate: The top and bottom edge chamfers add up to the plate thickness or more",
    },
    { level: Info, text: "No holes yet: choose Hole and click in the sketch", },
    placeholder,
  ])
  let c = @frame.end_plate_checks(
    plate_nums(0),
    Some(face),
    [hole_at(0, 30, false), hole_at(0, -5, false)],
    16,
    [],
  )
  assert_true(
    has_line(
      c,
      Warn,
      "Face plate: Holes 1 and 2 are 35 apart at their nearest, under 2.5d = 40",
    ),
  )
}

///|
test "plate_region_area_is_rectangle_less_corners_and_holes" {
  let r = @frame.end_plate_region(plate_nums(0), [
    hole_at(-30, 50, false),
    hole_at(30, -50, false),
  ])
  let want = 120.0 * 200.0 - 4.0 * (10.0 * 10.0 / 2.0) - 2.0 * PI * 9.0 * 9.0
  let area = @profile.Region2Geom::area(r)
  assert_true((area - want).abs() < 1.0e-6 * want)
  assert_true(
    @profile.Loop2Geom::signed_area(r.outer) > 0.0 && r.outer.segs.length() == 8,
  )
  assert_true(
    r.holes.all(h => @profile.Loop2Geom::signed_area(h) < 0.0) &&
    r.holes.length() == 2,
  )
}

///|
test "slotted_holes_run_along_y_when_vertical" {
  for run in [(true, 18.0, 48.0), (false, 48.0, 18.0)] {
    let r = @frame.end_plate_region(plate_nums(30), [hole_at(0, 0, run.0)])
    let l = r.holes[0]
    assert_true(
      @profile.Loop2Geom::signed_area(l) < 0.0 &&
      @profile.Loop2Geom::is_closed(l, 1.0e-9),
    )
    let b = @profile.Loop2Geom::polyline(l, 1.0e-4).bounds()
    assert_true((b.max.x - b.min.x - run.1).abs() < 1.0e-3)
    assert_true((b.max.y - b.min.y - run.2).abs() < 1.0e-3)
  }
}

///|
test "holes_crossing_the_edge_or_each_other_are_refused" {
  assert_true(
    refusal_of(plate_nums(0), [hole_at(55, 0, false)]).contains(
      "Hole 1 crosses the plate's edge",
    ),
  )
  assert_true(
    refusal_of(plate_nums(0), [hole_at(0, 0, false), hole_at(10, 0, false)]).contains(
      "Holes 1 and 2 overlap",
    ),
  )
  // A slot reaching the edge, and slots crossing at right angles, are refused too.
  assert_true(refusal_of(plate_nums(30), [hole_at(0, 80, true)]) != "")
  assert_true(
    refusal_of(plate_nums(30), [hole_at(0, 0, true), hole_at(0, 30, false)]) !=
    "",
  )
  // A corner chamfer cuts into a hole near the corner.
  assert_true(refusal_of(plate_nums(0), [hole_at(-50, 90, false)]) != "")
  let p = plate_nums(0)
  for
    bad in [
      { ..p, x1: p.x0 + 0.5, },
      { ..p, corner: 61, },
      { ..p, hole: 0, },
      { ..p, y1: @double.not_a_number, },
      { ..p, x1: 2.0e6, },
      { ..p, slot: 2.0e6, },
      { ..p, top: 2.0e6, },
    ] {
    assert_true(refusal_of(bad, []) != "")
  }
  assert_true(
    refusal_of(
      plate_nums(0),
      Array::make(@frame.MAX_PLATE_HOLES + 1, hole_at(0, 0, false)),
    ) !=
    "",
  )
  // A chamfer of half the shorter side leaves a hexagon, not zero-length edges.
  assert_eq(
    @frame.end_plate_region({ ..p, corner: 60, }, []).outer.segs.length(),
    6,
  )
}

///|
test "near_boundary_sizes_snap_instead_of_making_sub_micron_edges" {
  let sides = (corner : Double) => {
    @frame.end_plate_region({ ..plate_nums(0), corner, }, []).outer.segs.length()
  }
  assert_eq(sides(1.0e-7), 4)
  assert_eq(sides(-1.0e-7), 4)
  assert_eq(sides(60.0 - 1.0e-7), 6)
  assert_eq(sides(60.0 + 1.0e-7), 6)
  let r = @frame.end_plate_region({ ..plate_nums(1.0e-7), corner: 0, }, [
    hole_at(0, 0, false),
  ])
  assert_eq(r.holes[0].segs.length(), 1)
}

///|
test "chamfers_adding_past_the_thickness_are_refused" {
  let square = (top : Double, bottom : Double) => {
    ..plate_nums(0),
    t: 10,
    corner: 0,
    top,
    bottom,
  }
  let why = (p : @frame.PlateNums) => {
    try @frame.check_end_plate(p) catch {
      Invalid(why) | NotCovered(why) => why
    } noraise {
      _ => ""
    }
  }
  assert_true(
    why(square(6, 6)).contains("add up to the plate thickness or more"),
  )
  // Exactly the thickness leaves a knife edge: refused too.
  assert_true(why(square(5, 5)) != "")
  assert_true(
    why({ ..square(0, 0), hole_top: 6, hole_bottom: 6, }).contains(
      "hole chamfers add up to the plate thickness or more",
    ),
  )
  assert_true(why({ ..square(0, 0), t: @double.not_a_number, }) != "")
  assert_true(why(square(-1, 0)) != "")
  @debug.assert_eq(why(square(2, 1)), "")
}

///|
/// `v` turned `deg` degrees about X, or about Y.
fn rot_x(v : @values.Vec3, deg : Double) -> @values.Vec3 {
  let a = @frame.to_radians(deg)
  let (s, c) = (@det.sin(a), @det.cos(a))
  @values.vec3(v.x, v.y * c - v.z * s, v.y * s + v.z * c)
}

///|
fn rot_y(v : @values.Vec3, deg : Double) -> @values.Vec3 {
  let a = @frame.to_radians(deg)
  let (s, c) = (@det.sin(a), @det.cos(a))
  @values.vec3(v.x * c + v.z * s, v.y, v.z * c - v.x * s)
}

///|
let ux : @values.Vec3 = @values.vec3(1, 0, 0)

///|
let uy : @values.Vec3 = @values.vec3(0, 1, 0)

///|
let uz : @values.Vec3 = @values.vec3(0, 0, 1)

///|
test "square_end_has_no_tilt" {
  assert_true(@frame.tilt_of(uz, uz, ux, uy).0.abs() < 1.0e-12)
  // The start of a member faces back along it: still square.
  assert_true(@frame.tilt_of(uz, -uz, ux, uy).0.abs() < 1.0e-12)
}

///|
test "tilt_about_x" {
  let forty = @frame.to_radians(40)
  let (tilt, axis, sign) = @frame.tilt_of(uz, rot_x(uz, 40), ux, uy)
  assert_true((tilt - forty).abs() < 1.0e-9 && axis == X)
  // Sloping the other way flips the sign, not the tilt.
  let (tilt, axis, other) = @frame.tilt_of(uz, rot_x(uz, -40), ux, uy)
  assert_true((tilt - forty).abs() < 1.0e-9 && axis == X && other == -sign)
  // About y, at a member's start (the face looking back along it).
  let (tilt, axis, _) = @frame.tilt_of(uz, -rot_y(uz, 25), ux, uy)
  assert_true((tilt - @frame.to_radians(25)).abs() < 1.0e-9 && axis == Y)
}

///|
test "compound_cut_is_refused" {
  let why = (n : @values.Vec3) => {
    try @frame.tilt_of(uz, n, ux, uy) catch {
      Invalid(why) | NotCovered(why) => why
    } noraise {
      _ => ""
    }
  }
  assert_true(why(rot_y(rot_x(uz, 30), 20)).contains("compound cut"))
  // A face lying along the member is no end at all.
  assert_true(why(ux) != "")
}

///|
fn i_beam(height : Double) -> @frame.Profile {
  IBeam(height~, width=100, web=5.6, flange=8.5, root_radius=None)
}

///|
let a_channel : @frame.Profile = Channel(
  height=100,
  width=50,
  web=6,
  flange=8,
  root_radius=None,
  toe_radius=None,
  flange_slope=None,
)

///|
fn variant(profile : @frame.Profile?, deg : Double) -> @frame.EndVariant {
  { profile, tilt: @frame.to_radians(deg), axis: X, sign: None, }
}

///|
test "misfit_names_profile_and_angle" {
  let want = variant(Some(i_beam(200)), 40)
  @debug.assert_eq(@frame.misfit(want, variant(Some(i_beam(200)), 40.04)), None)
  let why = (got : @frame.EndVariant) => @frame.misfit(want, got).unwrap_or("")
  assert_true(why(variant(Some(i_beam(200)), 40.1)).contains("40.1°"))
  assert_true(why(variant(Some(a_channel), 40)).contains("Channel 100x50x6"))
  assert_true(
    why(variant(Some(i_beam(210)), 40)).contains("I-Beam 210x100x5.6"),
  )
  // About the other axis, or sloping the other way when the sign counts.
  assert_true(why({ ..want, axis: Y, }) != "")
  let signed = { ..want, sign: Some(1), }
  assert_true(@frame.misfit(signed, { ..signed, sign: Some(-1), }) is Some(_))
  @debug.assert_eq(@frame.misfit(signed, signed), None)
  assert_true(
    @frame.misfit(variant(None, 0), variant(None, 0))
    .unwrap_or("")
    .contains("not supported yet: sketch profiles"),
  )
}

///|
test "channel_is_symmetric_about_x_only" {
  let about = (p : @frame.Profile?) => {
    (@frame.symmetric_about(p, X), @frame.symmetric_about(p, Y))
  }
  @debug.assert_eq(about(Some(a_channel)), (true, false))
  @debug.assert_eq(about(Some(i_beam(200))), (true, true))
  let angle : @frame.Profile = Angle(
    width=50,
    height=50,
    thickness=5,
    root_radius=None,
    toe_radius=None,
  )
  @debug.assert_eq(about(Some(angle)), (false, false))
  @debug.assert_eq(about(None), (false, false))
}
