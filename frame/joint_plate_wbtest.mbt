// The tests of `crates/feature-frames/src/joint_plate_tests.rs`, by their names.

///|
fn pm(
  deg : Double,
  through : Bool,
  start : Double,
  reach : Double,
) -> PlateMember {
  let a = to_radians(deg)
  {
    dir: v2(@det.cos(a), @det.sin(a)),
    side: 0.0,
    width: 100.0,
    flat: 80.0,
    through,
    start,
    ends: None,
    reach,
  }
}

///|
let straight : OutlineSpec = { arc: false, setback: 0.0, cutback: 0.0, }

///|
let arced : OutlineSpec = { arc: true, setback: 0.0, cutback: 0.0, }

///|
fn joint_kk() -> Array[PlateMember] {
  [
    pm(0.0, true, 0.0, 260.0),
    pm(45.0, false, 0.0, 260.0),
    pm(135.0, false, 0.0, 260.0),
  ]
}

///|
fn joint_ll() -> Array[PlateMember] {
  [pm(0.0, false, -50.0, 260.0), pm(90.0, false, -50.0, 260.0)]
}

///|
fn joint_tt(reach : Double) -> Array[PlateMember] {
  [pm(0.0, true, 0.0, reach), pm(90.0, false, 0.0, reach)]
}

///|
fn joint_xx() -> Array[PlateMember] {
  [pm(0.0, true, 0.0, 260.0), pm(90.0, true, 0.0, 260.0)]
}

///|
fn starts_of(l : @values.Loop2) -> Array[(Double, Double)] {
  l.segs.map(s => (s.start().x, s.start().y))
}

///|
fn same_corners(
  l : @values.Loop2,
  want : Array[(Double, Double)],
) -> Unit raise {
  let got = starts_of(l)
  assert_eq(got.length(), want.length())
  for i, w in want {
    within(got[i].0, w.0, 1.0e-3)
    within(got[i].1, w.1, 1.0e-3)
  }
}

///|
/// Why the outline of `ms` is refused; empty when it isn't.
fn outline_refusal(ms : Array[PlateMember], spec : OutlineSpec) -> String {
  try joint_outline(ms, spec) catch {
    Invalid(why) | NotCovered(why) => why
  } noraise {
    _ => ""
  }
}

///|
fn is_arc_of(
  s : @values.Seg2,
  at : (Double, Double),
  r : Double,
  from : (Double, Double),
  to : (Double, Double),
) -> Unit raise {
  guard s is Arc(center~, radius~, sweep~, ..) else { fail("not an arc") }
  let (a, b) = (s.start(), s.end())
  assert_true(sweep > 0.0)
  for
    p in [
      (center.x, at.0),
      (center.y, at.1),
      (radius, r),
      (a.x, from.0),
      (a.y, from.1),
      (b.x, to.0),
      (b.y, to.1),
    ] {
    within(p.0, p.1, 1.0e-3)
  }
}

///|
fn is_arc(s : @values.Seg2) -> Bool {
  s is Arc(..)
}

///|
fn sq(x : Double) -> Double {
  x * x
}

///|
test "k_joint_is_the_trapezoid" {
  let a = 260.0 / 2.0.sqrt()
  let o = joint_outline(joint_kk(), straight)
  same_corners(o.boundary, [(260.0, -50.0), (a, a), (-a, a), (-260.0, -50.0)])
  within(o.boundary.signed_area(), 103792.8066, 1.0e-3)
  assert_true(o.notes.is_empty())
}

///|
test "l_corner_is_a_triangle" {
  let o = joint_outline(joint_ll(), straight)
  same_corners(o.boundary, [(260.0, -50.0), (-50.0, 260.0), (-50.0, -50.0)])
  within(o.boundary.signed_area(), 48050.0, 1.0e-3)
}

///|
test "t_joint_is_a_triangle" {
  let o = joint_outline(joint_tt(260.0), straight)
  same_corners(o.boundary, [(260.0, -50.0), (0.0, 260.0), (-260.0, -50.0)])
}

///|
test "cross_is_a_square_on_the_centrelines" {
  let o = joint_outline(joint_xx(), straight)
  same_corners(o.boundary, [
    (260.0, 0.0),
    (0.0, 260.0),
    (-260.0, 0.0),
    (0.0, -260.0),
  ])
}

///|
test "a_sideways_axis_moves_its_corners" {
  let ms = joint_kk()
  ms[0] = { ..ms[0], side: 10.0, }
  let c = starts_of(joint_outline(ms, straight).boundary)
  let (first, last) = (c[0], c[c.length() - 1])
  within(first.0, 260.0, 1.0e-3)
  within(first.1, -40.0, 1.0e-3)
  within(last.0, -260.0, 1.0e-3)
  within(last.1, -40.0, 1.0e-3)
}

///|
test "members_pointing_the_same_way_are_refused" {
  let ms = [pm(0.0, true, 0.0, 260.0), pm(0.5, false, 0.0, 260.0)]
  assert_true(outline_refusal(ms, straight) != "")
}

///|
fn k_with(change : (PlateMember) -> PlateMember) -> Array[PlateMember] {
  let ms = joint_kk()
  ms[1] = change(ms[1])
  ms
}

///|
test "hostile_numbers_are_refused" {
  let nan = @double.not_a_number
  let cases = [
    k_with(x => { ..x, width: nan, }),
    k_with(x => { ..x, width: 0.0, }),
    k_with(x => { ..x, width: -1.0, }),
    k_with(x => { ..x, reach: @double.infinity, }),
    k_with(x => { ..x, reach: MAX_JOINT_REACH + 1.0, }),
    k_with(x => { ..x, dir: v2(0.8, 0.8), }),
    [pm(0.0, true, 0.0, 260.0)],
    Array::makei(7, i => pm(i.to_double() * 50.0, false, 0.0, 260.0)),
  ]
  for ms in cases {
    assert_true(outline_refusal(ms, straight) != "")
  }
}

///|
test "l_arc_is_a_quarter_disc_on_the_outer_corner" {
  let o = joint_outline(joint_ll(), arced)
  let segs = o.boundary.segs
  is_arc_of(segs[0], (-50.0, -50.0), 310.0, (260.0, -50.0), (-50.0, 260.0))
  assert_eq(segs.map(is_arc), [true, false, false])
  let s = o.boundary.signed_area()
  within(s, PI * 310.0 * 310.0 / 4.0, 1.0e-3)
  within(s, 75476.76, 1.0e-2)
  assert_true(o.notes.is_empty())
}

///|
test "t_arc_is_one_circle_through_three_corners" {
  let o = joint_outline(joint_tt(260.0), arced)
  let c = (0.0, -125.0 / 31.0)
  let r = 8185.0 / 31.0
  within(r, 264.0323, 1.0e-4)
  let segs = o.boundary.segs
  assert_eq(segs.map(is_arc), [true, true, false])
  is_arc_of(segs[0], c, r, (260.0, -50.0), (0.0, 260.0))
  is_arc_of(segs[1], c, r, (0.0, 260.0), (-260.0, -50.0))
  let theta = TAU - 2.0 * @det.asin(260.0 / r)
  within(
    o.boundary.signed_area(),
    r * r / 2.0 * (theta - @det.sin(theta)),
    1.0e-3,
  )
  assert_true(o.notes.is_empty())
}

///|
test "cross_arc_is_a_full_circle" {
  let o = joint_outline(joint_xx(), arced)
  assert_eq(o.boundary.segs.length(), 4)
  for s in o.boundary.segs {
    guard s is Arc(center~, radius~, ..) else { fail("not an arc") }
    within(center.x, 0.0, 1.0e-3)
    within(center.y, 0.0, 1.0e-3)
    within(radius, 260.0, 1.0e-3)
  }
  within(o.boundary.signed_area(), PI * 260.0 * 260.0, 1.0e-3)
  assert_true(o.notes.is_empty())
}

///|
test "corners_off_one_circle_refuse_the_arc" {
  let ms = joint_kk()
  ms[1] = { ..ms[1], reach: 200.0, }
  let o = joint_outline(ms, arced)
  assert_true(o.notes is [ArcRefused])
  assert_true(o.boundary == joint_outline(ms, straight).boundary)
}

///|
test "k_trapezoid_is_cyclic_so_it_takes_an_arc" {
  let o = joint_outline(joint_kk(), arced)
  assert_true(o.notes.is_empty())
  assert_eq(o.boundary.segs.map(is_arc), [true, true, true, false])
  let a = 260.0 / 2.0.sqrt()
  same_corners(o.boundary, [(260.0, -50.0), (a, a), (-a, a), (-260.0, -50.0)])
  // The circle through the trapezoid's corners: centre (0, y0) on its axis.
  let y0 = -2500.0 / (100.0 + 2.0 * a)
  let r = (sq(260.0) + sq(50.0 + y0)).sqrt()
  let segment = (chord : Double) => {
    let theta = 2.0 * @det.asin(chord / (2.0 * r))
    r * r / 2.0 * (theta - @det.sin(theta))
  }
  let side = (sq(260.0 - a) + sq(a + 50.0)).sqrt()
  within(
    o.boundary.signed_area(),
    103792.8066 + 2.0 * segment(side) + segment(2.0 * a),
    1.0e-3,
  )
}

///|
test "arcs_that_would_wind_round_twice_are_refused" {
  // The chord's corners sit 1 mm above the branch's: the three corners go round Kåsa's circle (centre
  // (0, 33900.5)) clockwise, so counter-clockwise arcs would wind twice.
  let ms = [
    { ..pm(0.0, true, 0.0, 260.0), side: 151.0, },
    pm(90.0, false, 0.0, 100.0),
  ]
  let why = outline_refusal(ms, straight)
  assert_true(why != "")
  assert_eq(outline_refusal(ms, arced), why)
}

///|
test "each_width_check_refuses_on_its_own" {
  let width = "a member width that is not positive"
  let flat = "a flat width outside 0 to the member width"
  for
    x in [
      (k_with(x => { ..x, width: 0.0, flat: 0.0, }), width),
      (k_with(x => { ..x, flat: 100.5, }), flat),
      (k_with(x => { ..x, flat: -1.0, }), flat),
    ] {
    assert_true(outline_refusal(x.0, straight).contains(x.1))
  }
}

///|
test "a_side_or_start_past_the_largest_reach_is_refused" {
  let why = "a side or start past 1500 mm from J"
  let ms = joint_kk()
  ms[0] = { ..ms[0], side: -(MAX_JOINT_REACH + 1.0), }
  assert_true(outline_refusal(ms, straight).contains(why))
  let ms = k_with(x => { ..x, start: MAX_JOINT_REACH + 1.0, })
  assert_true(outline_refusal(ms, straight).contains(why))
}

///|
test "k_setback_and_cutback" {
  let o = joint_outline(joint_kk(), { arc: false, setback: 8.0, cutback: 15.0, })
  same_corners(o.boundary, [
    (238.8582, -42.0),
    (251.6551, -24.3744),
    (191.7533, 159.5714),
    (158.3167, 183.8478),
    (-158.3167, 183.8478),
    (-191.7533, 159.5714),
    (-251.6551, -24.3744),
    (-238.8582, -42.0),
  ])
  within(o.boundary.signed_area(), 98707.1291, 1.0e-3)
  assert_true(o.notes.is_empty())
}

///|
test "cutback_is_limited_with_a_note" {
  let o = joint_outline(joint_ll(), { ..straight, cutback: 400.0, })
  assert_true(o.notes is [CutbackLimited])
  within(o.boundary.signed_area(), 24559.4003, 1.0e-3)
  same_corners(o.boundary, [
    (120.5, -50.0),
    (161.3586, 48.6414),
    (48.6414, 161.3586),
    (-50.0, 120.5),
    (-50.0, 89.5),
    (89.5, -50.0),
  ])
}

///|
test "setback_trims_an_arc_exactly" {
  let o = joint_outline(joint_ll(), { ..arced, setback: 8.0, })
  let x = -50.0 + (sq(310.0) - 64.0).sqrt()
  within(x, 259.8968, 1.0e-4)
  guard o.boundary.segs.iter().find_first(is_arc) is Some(arc) else {
    fail("no arc")
  }
  is_arc_of(arc, (-50.0, -50.0), 310.0, (x, -42.0), (-42.0, x))
}

///|
fn clip_refused(l : @values.Loop2, at : @values.Vec2, n : @values.Vec2) -> Bool {
  try clip_checked(l, at, n) catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
test "joint_clip_half_plane_of_a_square" {
  let square = square_loop(0.0, 10.0)
  for x in [(4.0, 1.0, 40.0), (4.0, -1.0, 60.0), (20.0, 1.0, 100.0)] {
    let c = clip_checked(square, v2(x.0, 0.0), v2(x.1, 0.0))
    assert_true(@profile.Loop2Geom::is_closed(c, 1.0e-9))
    within(c.signed_area(), x.2, 1.0e-3)
  }
  let x = v2(1.0, 0.0)
  assert_true(clip_checked(square, v2(-1.0, 0.0), x).segs.is_empty())
  // Only the left edge, on the line, is left: no area, so nothing.
  assert_true(clip_checked(square, v2(0.0, 0.0), x).segs.is_empty())
  assert_true(clip_refused(square, v2(4.0, 0.0), v2(0.0, 0.0)))
  assert_true(clip_refused(square, v2(@double.not_a_number, 0.0), x))
}

///|
test "a_setback_that_would_swallow_the_plate_is_refused" {
  let nan = @double.not_a_number
  for
    x in [
      (50.0, 0.0),
      (60.0, 0.0),
      (-1.0, 0.0),
      (nan, 0.0),
      (0.0, -1.0),
      (0.0, nan),
      (0.0, @double.infinity),
    ] {
    let spec : OutlineSpec = { arc: false, setback: x.0, cutback: x.1, }
    assert_true(outline_refusal(joint_kk(), spec) != "")
  }
  assert_eq(outline_refusal(joint_kk(), { ..straight, setback: 49.0, }), "")
}

///|
test "clip_half_plane_cuts_arcs_exactly" {
  let r = 260.0
  let arc = (start : Double, sweep : Double) => {
    (Arc(center=v2(0.0, 0.0), radius=r, start~, sweep~) : @values.Seg2)
  }
  let quarters : @values.Loop2 = {
    segs: Array::makei(4, i => arc(i.to_double() * PI / 2.0, PI / 2.0)),
  }
  let whole : @values.Loop2 = { segs: [arc(0.0, TAU)], }
  // Its midpoint (0, r) is where the tangent line below touches it.
  let from_below : @values.Loop2 = { segs: [arc(-PI / 2.0, TAU)], }
  let disc = PI * r * r
  // The cap above y = 100: its chord subtends 2 acos(100 / r) at the centre.
  let theta = 2.0 * @det.acos(100.0 / r)
  let cap = r * r / 2.0 * (theta - @det.sin(theta))
  for circle in [quarters, whole, from_below] {
    let up = v2(0.0, 1.0)
    let cut = clip_checked(circle, v2(0.0, 100.0), up)
    assert_true(@profile.Loop2Geom::is_closed(cut, 1.0e-9))
    within(cut.signed_area(), disc - cap, 1.0e-3)
    // A line touching the circle at its top keeps all of it.
    let touch = clip_checked(circle, v2(0.0, r), up)
    assert_true(@profile.Loop2Geom::is_closed(touch, 1.0e-9))
    within(touch.signed_area(), disc, 1.0e-3)
    // Kept above the same line: the circle only touches it, so nothing.
    assert_true(clip_checked(circle, v2(0.0, r), -up).segs.is_empty())
  }
}

///|
let one_line : JointHoles = {
  d0: 22.0,
  edge: 30.0,
  pitch: 60.0,
  end_clear: 30.0,
  lines: One,
}

///|
fn two_lines(staggered : Bool) -> JointHoles {
  { ..one_line, lines: Two(gauge=55.0, staggered~), }
}

///|
/// The holes of `spec` on `ms` laid out by `outline_spec`, as (member, along, across).
fn holes_of(
  ms : Array[PlateMember],
  outline_spec : OutlineSpec,
  spec : JointHoles,
) -> Array[(Int32, Double, Double)] raise {
  joint_holes(ms, joint_outline(ms, outline_spec).boundary, spec).map(h => {
    (h.on, h.along, h.across)
  })
}

///|
fn same_holes(
  got : Array[(Int32, Double, Double)],
  want : Array[(Int32, Double, Double)],
) -> Unit raise {
  assert_eq(got.length(), want.length())
  for i, w in want {
    assert_eq(got[i].0, w.0)
    within(got[i].1, w.1, 1.0e-3)
    within(got[i].2, w.2, 1.0e-3)
  }
}

///|
/// `alongs` on `member`'s axis.
fn on_axis(
  member_ : Int32,
  alongs : Array[Double],
) -> Array[(Int32, Double, Double)] {
  alongs.map(a => (member_, a, 0.0))
}

///|
let chord_alongs : Array[Double] = [
  -210.0, -150.0, -90.0, -30.0, 30.0, 90.0, 150.0, 210.0,
]

///|
test "k_one_line" {
  let ms = joint_kk()
  same_holes(
    holes_of(ms, straight, one_line),
    [
      ..on_axis(0, chord_alongs),
      ..on_axis(1, [217.5, 157.5]),
      ..on_axis(2, [217.5, 157.5]),
    ],
  )
  let o = joint_outline(ms, straight)
  let hs = joint_holes(ms, o.boundary, one_line)
  guard hs.iter().find_first(h => h.on == 1) is Some(h) else { fail("none") }
  within(h.at.x, 153.7957, 1.0e-3)
  within(h.at.y, 153.7957, 1.0e-3)
}

///|
test "k_one_line_with_setback_and_cutback" {
  let spec : OutlineSpec = { arc: false, setback: 8.0, cutback: 15.0, }
  same_holes(
    holes_of(joint_kk(), spec, one_line),
    [
      ..on_axis(0, chord_alongs),
      ..on_axis(1, [214.0, 154.0]),
      ..on_axis(2, [214.0, 154.0]),
    ],
  )
}

///|
test "k_two_lines_staggered" {
  let chord = [-180.0, -120.0, -60.0, 0.0, 60.0, 120.0, 180.0]
  same_holes(
    holes_of(joint_kk(), straight, two_lines(true)),
    [
      ..chord.map(a => (0, a, 27.5)),
      (1, 212.0, -27.5),
      (1, 152.0, -27.5),
      (1, 122.0, 27.5),
      (1, 182.0, 27.5),
      (2, 212.0, 27.5),
      (2, 152.0, 27.5),
      (2, 122.0, -27.5),
      (2, 182.0, -27.5),
    ],
  )
}

///|
test "k_two_lines_opposite" {
  same_holes(holes_of(joint_kk(), straight, two_lines(false)), [
    (1, 190.0, 27.5),
    (1, 130.0, 27.5),
    (1, 190.0, -27.5),
    (2, 190.0, 27.5),
    (2, 190.0, -27.5),
    (2, 130.0, -27.5),
  ])
}

///|
test "a_band_narrower_than_the_hole_gives_no_holes" {
  let ms = joint_kk()
  ms[0] = { ..ms[0], flat: 20.0, }
  assert_true(holes_of(ms, straight, one_line).all(h => h.0 != 0))
}

///|
fn holes_refused(
  ms : Array[PlateMember],
  boundary : @values.Loop2,
  spec : JointHoles,
) -> Bool {
  try joint_holes(ms, boundary, spec) catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
test "hostile_hole_numbers_are_refused" {
  let ms = joint_kk()
  let o = joint_outline(ms, straight)
  let nan = @double.not_a_number
  for
    spec in [
      { ..one_line, pitch: 0.0, },
      { ..one_line, pitch: -1.0, },
      { ..one_line, pitch: nan, },
      { ..one_line, d0: nan, },
      { ..one_line, edge: @double.infinity, },
      { ..one_line, lines: Two(gauge=0.0, staggered=true), },
      { ..one_line, pitch: 5.0e-324, },
      { ..one_line, pitch: 10.0, },
      { ..one_line, d0: 0.5, },
    ] {
    assert_true(holes_refused(ms, o.boundary, spec))
  }
}

///|
test "holes_follow_a_sideways_axis" {
  let ms = joint_kk()
  ms[0] = { ..ms[0], side: 10.0, }
  let o = joint_outline(ms, straight)
  let hs = joint_holes(ms, o.boundary, { ..one_line, pitch: 50.0, })
  // Clear of the chord moved 10 mm up, each brace's run starts past 117.5 (so a sign error in the chord's
  // side would add a hole there).
  for i in [1, 2] {
    let alongs = hs.filter(h => h.on == i).map(h => h.along)
    assert_eq(alongs.length(), 2)
    within(alongs[0], 217.5, 1.0e-3)
    within(alongs[1], 167.5, 1.0e-3)
  }
  let chord = hs.filter(h => h.on == 0)
  let braces = hs.filter(h => h.on != 0)
  assert_true(!chord.is_empty() && !braces.is_empty())
  for h in chord {
    assert_true(h.across.abs() < 1.0e-9 && (h.at.y - 10.0).abs() < 1.0e-9)
  }
  // Clear of the moved chord's body: half its width plus end_clear.
  for h in braces {
    assert_true((h.at.y - 10.0).abs() >= 80.0 - 1.0e-9)
  }
}

///|
test "holes_keep_clear_of_an_arc_edge" {
  // A full r = 260 circle: on y = 0 the run is |x| <= 230 (edge 30) and |x| >= 80 (clear of the other
  // member's half width 50 by 30), so [80, 230] each side, 3 holes centred in each.
  let alongs = [-215.0, -155.0, -95.0, 95.0, 155.0, 215.0]
  same_holes(
    holes_of(joint_xx(), arced, one_line),
    [..on_axis(0, alongs), ..on_axis(1, alongs)],
  )
}

///|
test "a_run_takes_at_most_its_cap" {
  let ms = [pm(0.0, true, 0.0, 1500.0), pm(90.0, false, 0.0, 260.0)]
  let spec : JointHoles = {
    d0: 1.0,
    edge: 1.0,
    pitch: 1.0,
    end_clear: 1.0,
    lines: One,
  }
  let chord = holes_of(ms, straight, spec).filter(h => h.0 == 0).map(h => h.1)
  assert_eq(chord.length(), MAX_HOLES_PER_RUN)
  assert_true(all_finite(chord))
  // The run is symmetric about J, and so are its capped holes.
  within(chord[0] + chord[chord.length() - 1], 0.0, 1.0e-9)
}

///|
test "staggered_lines_on_a_cross_place_each_centre_once" {
  // Each line has a run either side of the other member, [-190, -80] and [80, 190]. At pitch 90 the source
  // holes are -180/-90 and 90/180 and the two stagger bases are three pitches apart; at pitch 60 the bases
  // are half a pitch out of step.
  let ms = joint_xx()
  let o = joint_outline(ms, straight)
  for pitch in [90.0, 60.0] {
    let hs = joint_holes(ms, o.boundary, { ..two_lines(true), pitch, })
    assert_true(hs.any(h => h.along < 0.0) && hs.any(h => h.along > 0.0))
    // Every centre distinct, and along one line a pitch or more from any other.
    for i, a in hs {
      for b in hs[i + 1:] {
        assert_true(a.on != b.on || a.at.dist2(b.at) > 1.0e-6)
        let same_line = a.on == b.on && (a.across - b.across).abs() < 1.0e-9
        assert_true(!same_line || (a.along - b.along).abs() >= pitch - 1.0e-9)
      }
    }
  }
}

///|
test "a_notch_across_one_staggered_line_keeps_the_other_line_out_of_step" {
  // A notch from the top across the upper line only: the upper line has two runs whose holes are out of
  // step, the lower line one run beside both, taking the left run's phase.
  let boundary = poly_loop([
    v2(-300.0, -60.0),
    v2(300.0, -60.0),
    v2(300.0, 60.0),
    v2(20.0, 60.0),
    v2(20.0, 10.0),
    v2(0.0, 10.0),
    v2(0.0, 60.0),
    v2(-300.0, 60.0),
  ])
  let spec = { ..two_lines(true), edge: 5.0, end_clear: 0.0, }
  let hs = joint_holes(joint_xx(), boundary, spec)
  let line = (across : Double) => {
    hs
    .filter(h => h.on == 0 && (h.across - across).abs() < 1.0e-9)
    .map(h => h.along)
  }
  let (upper, lower) = (line(27.5), line(-27.5))
  assert_true(upper.any(a => a < 0.0) && upper.any(a => a > 20.0))
  // The lower line keeps its holes beside the left run; beside the right one, out of step by 10 mm, every one
  // of them would come within half a pitch, so none is left there.
  assert_true(lower.any(a => a < 0.0))
  for b in lower {
    for a in upper {
      assert_true((a - b).abs() >= 30.0 - 1.0e-9)
    }
  }
}

///|
test "a_branch_starting_past_j_keeps_its_holes_on_its_body" {
  // The branch's body starts 250 mm up: its holes keep the edge distance from its end.
  let ms = [pm(0.0, true, 0.0, 600.0), pm(90.0, false, 250.0, 600.0)]
  let o = joint_outline(ms, straight)
  let branch = joint_holes(ms, o.boundary, one_line).filter(h => h.on == 1)
  assert_false(branch.is_empty())
  for h in branch {
    assert_true(h.along >= 250.0 + one_line.edge - 1.0e-9)
  }
  // A branch starting past its search's far end gets no holes, and no huge loop.
  let far = [pm(0.0, true, 0.0, 260.0), pm(90.0, false, 1500.0, 260.0)]
  let o = joint_outline(joint_tt(260.0), straight)
  assert_true(joint_holes(far, o.boundary, one_line).all(h => h.on == 0))
}

///|
test "a_notch_between_two_samples_holds_no_hole" {
  // A 600 mm plate with a 0.3 mm notch from its top down across the chord's hole line, between the samples at
  // 150 and 150.5. The run on y = 0 is [-299.5, 300] and its centres sit at 30.25 + 60 i: one at 150.25, in
  // the notch.
  let (a, b) = (150.1, 150.4)
  let boundary = poly_loop([
    v2(-299.75, -60.0),
    v2(300.25, -60.0),
    v2(300.25, 60.0),
    v2(b, 60.0),
    v2(b, -30.0),
    v2(a, -30.0),
    v2(a, 60.0),
    v2(-299.75, 60.0),
  ])
  let spec = { ..one_line, edge: 0.05, end_clear: 0.0, }
  let hs = joint_holes(joint_xx(), boundary, spec)
  assert_eq(hs.filter(h => h.on == 0).length(), 9)
  // Every hole passes the containment and edge test (end_clear is 0), and none is in the notch.
  for h in hs {
    assert_false(h.at.x >= a && h.at.x <= b)
    let edge = boundary.segs.fold(init=@double.infinity, (d, s) => {
      fmin(d, seg_distance(s, h.at))
    })
    assert_true(@profile.Loop2Geom::contains(boundary, h.at))
    assert_true(edge >= spec.edge - 1.0e-9)
  }
}

///|
let fit_outline : OutlineSpec = { arc: false, setback: 8.0, cutback: 15.0, }

///|
fn same_reaches(got : Array[Double], want : Array[Double]) -> Unit raise {
  assert_eq(got.length(), want.length())
  for i, w in want {
    within(got[i], w, 1.0e-3)
  }
}

///|
test "k_fit_two_three_four" {
  for
    x in [
      (2, [100.0, 240.0, 240.0]),
      (3, [100.0, 320.0, 320.0]),
      (4, [105.0, 400.0, 400.0]),
    ] {
    let (n, want) = x
    let (reaches, short) = fit_reaches(joint_kk(), fit_outline, one_line, [
      n, n, n,
    ])
    same_reaches(reaches, want)
    assert_true(short.is_empty())
  }
}

///|
test "an_impossible_count_is_reported_short" {
  // At 1500 mm the chord takes 3 holes at this pitch and each branch 2.
  let spec = { ..one_line, pitch: 1000.0, }
  let (reaches, short) = fit_reaches(joint_kk(), fit_outline, spec, [4, 4, 4])
  assert_eq(short, [0, 1, 2])
  same_reaches(reaches, Array::make(3, MAX_JOINT_REACH))
}

///|
test "counts_must_match_members" {
  let refused = (counts : Array[Int32]) => {
    try fit_reaches(joint_kk(), fit_outline, one_line, counts) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  assert_true(refused([2, 2]))
  assert_true(refused([2, 2, 2, 2]))
  assert_true(refused([2, MAX_HOLES_PER_RUN + 1, 2]))
}

///|
test "every_member_not_short_has_its_count_on_the_fitted_plate" {
  // On a T at pitch 50, the branch's climb after the chord's moves the chord's edges: the chord once kept its
  // 3 holes on the climb but had 2 on the plate returned.
  let ms = joint_tt(260.0)
  let spec = { ..one_line, pitch: 50.0, }
  let counts = [3, 1]
  let (reaches, short) = fit_reaches(ms, fit_outline, spec, counts)
  let fitted = ms.mapi((i, m) => { ..m, reach: reaches[i], })
  let o = joint_outline(fitted, fit_outline)
  let hs = joint_holes(fitted, o.boundary, spec)
  for i, n in counts {
    let got = hs.filter(h => h.on == i).length()
    assert_eq(got < n, short.contains(i))
  }
  assert_true(short.is_empty())
}

///|
test "edge_runs_on_a_t_plate" {
  let r = 32500.0.sqrt()
  let ms = joint_tt(100.0)
  let o = joint_outline(ms, straight)
  same_corners(o.boundary, [(100.0, -50.0), (0.0, 100.0), (-100.0, -50.0)])
  let (runs, per_member) = edge_runs(ms, o.boundary)
  guard runs is [run] else { fail("not one run") }
  assert_true(run.closed)
  let want = 200.0 + 2.0 * r
  within(run.length, want, 1.0e-3)
  within(want, 560.5551, 1.0e-4)
  let whole : @values.Loop2 = { segs: run.segs, }
  assert_true(@profile.Loop2Geom::is_closed(whole, 1.0e-9))
  let per = [200.0 + 4.0 / 3.0 * r, 2.0 / 3.0 * r]
  within(per[0], 440.3701, 1.0e-4)
  within(per[1], 120.1850, 1.0e-4)
  same_reaches(per_member, per)
}

///|
test "overhang_runs_on_a_t_plate" {
  let ms = joint_tt(260.0)
  let o = joint_outline(ms, straight)
  let runs = overhang_runs(ms, o.boundary)
  let chord = 260.0 * 210.0 / 310.0 - 50.0
  let branch = 260.0 - 310.0 * 50.0 / 260.0 - 50.0
  within(chord, 126.1290, 1.0e-4)
  within(branch, 150.3846, 1.0e-4)
  for i, want in [chord, branch] {
    let got = runs.filter(r => r.on == i)
    assert_eq(got.length(), 2)
    for r in got {
      within(r.length, want, 1.0e-3)
      within(r.seg.start().dist2(r.seg.end()), want, 1.0e-3)
    }
  }
  // The chord's bottom side lies on the plate's edge.
  for r in runs.filter(r => r.on == 0) {
    for p in [r.seg.start(), r.seg.end()] {
      within(p.y, 50.0, 1.0e-9)
    }
  }
}

///|
test "contact_areas_on_a_t_plate" {
  let ms = joint_tt(100.0)
  let o = joint_outline(ms, straight)
  within(contact_area(ms, 0, o.boundary), 13333.3333, 1.0e-3)
  within(contact_area(ms, 1, o.boundary), 6250.0, 1.0e-3)
  let refused = try contact_area(ms, 2, o.boundary) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
}

///|
test "contact_area_on_an_arc" {
  let ms = joint_xx()
  let o = joint_outline(ms, arced)
  let r = 260.0
  let want = 2.0 *
    (50.0 * (r * r - 2500.0).sqrt() + r * r * @det.asin(50.0 / r))
  for i in 0..<2 {
    within(contact_area(ms, i, o.boundary) / want, 1.0, 1.0e-6)
  }
}

///|
test "branch_packer_stops_at_the_chord" {
  let ms = joint_tt(260.0)
  let o = joint_outline(ms, straight)
  let y50 = -50.0 + 310.0 * 210.0 / 260.0
  within(y50, 200.3846, 1.0e-4)
  let want = 100.0 * (y50 - 50.0) + 2.0 * (0.5 * 50.0 * (260.0 - y50))
  within(want, 18019.23, 1.0e-2)
  guard packer_region(ms, 1, [0.0, 10.0], o.boundary) is [p] else {
    fail("not one piece")
  }
  within(p.signed_area(), want, 1.0e-3)
  let corners = starts_of(p)
  for c in corners {
    assert_true(c.0.abs() <= 50.0 + 1.0e-9 && c.1 >= 50.0 - 1.0e-9)
  }
  for
    w in [(50.0, 50.0), (50.0, y50), (0.0, 260.0), (-50.0, y50), (-50.0, 50.0)] {
    assert_true(
      corners.any(c => (c.0 - w.0).abs() < 1.0e-3 && (c.1 - w.1).abs() < 1.0e-3),
    )
  }
  assert_true(packer_region(ms, 0, [0.0, 10.0], o.boundary).is_empty())
}

///|
test "chord_packer_goes_round_a_deeper_branch" {
  let ms = joint_tt(260.0)
  let o = joint_outline(ms, straight)
  let band = 52000.0 - 2.0 * (260.0 / 310.0) * 5000.0
  within(band, 43612.9032, 1.0e-4)
  let ps = packer_region(ms, 0, [10.0, 0.0], o.boundary)
  assert_eq(ps.length(), 3)
  let areas = ps.map(p => p.signed_area())
  within(areas.fold(init=0.0, (a, b) => a + b), band - 5000.0, 1.0e-3)
  // Left of the branch, right of it, and its band behind its start.
  within(areas[0], areas[1], 1.0e-3)
  within(areas[2], 5000.0, 1.0e-3)
  for c in starts_of(ps[2]) {
    assert_true(c.0.abs() <= 50.0 + 1.0e-9)
    assert_true(c.1 >= -50.0 - 1.0e-9 && c.1 <= 1.0e-9)
  }
}

///|
test "crossing_chords_split_into_two" {
  let ms = joint_xx()
  let o = joint_outline(ms, straight)
  // The diamond's width at height y is 2 (260 - |y|).
  let want = 2.0 * 2.0 * (260.0 * 50.0 - 0.5 * 50.0 * 50.0) - 100.0 * 100.0
  guard packer_region(ms, 0, [10.0, 0.0], o.boundary) is [p, q] else {
    fail("not two pieces")
  }
  within(p.signed_area() + q.signed_area(), want, 1.0e-3)
  let (a, b) = (starts_of(p), starts_of(q))
  assert_eq(a.length(), b.length())
  for c in a {
    assert_true(
      b.any(d => (d.0 + c.0).abs() < 1.0e-3 && (d.1 - c.1).abs() < 1.0e-3),
    )
  }
}

///|
test "equal_gaps_go_to_the_lower_member" {
  let ms = joint_tt(260.0)
  let o = joint_outline(ms, straight)
  // The chord keeps its whole band.
  guard packer_region(ms, 0, [10.0, 10.0], o.boundary) is [p] else {
    fail("not one piece")
  }
  within(p.signed_area(), contact_area(ms, 0, o.boundary), 1.0e-3)
  // The branch loses the 100 x 50 of its band on the chord.
  guard packer_region(ms, 1, [10.0, 10.0], o.boundary) is [p] else {
    fail("not one piece")
  }
  within(p.signed_area(), contact_area(ms, 1, o.boundary) - 5000.0, 1.0e-3)
  for c in starts_of(p) {
    assert_true(c.1 >= 50.0 - 1.0e-9)
  }
}

///|
test "thin_gaps_get_no_packer" {
  let ms = joint_tt(260.0)
  let o = joint_outline(ms, straight)
  assert_true(packer_region(ms, 1, [0.0, 0.4], o.boundary).is_empty())
}

///|
test "gaps_must_match_members" {
  let ms = joint_tt(260.0)
  let o = joint_outline(ms, straight)
  let refused = (i : Int32, gaps : Array[Double]) => {
    try packer_region(ms, i, gaps, o.boundary) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  for
    gaps in [
      [10.0],
      [0.0, 10.0, 10.0],
      [-1.0, 10.0],
      [0.0, @double.not_a_number],
      [0.0, @double.infinity],
    ] {
    assert_true(refused(1, gaps))
  }
  assert_true(refused(2, [0.0, 10.0]))
}

///|
test "plate_region_has_a_hole_per_hole" {
  let ms = joint_kk()
  let o = joint_outline(ms, straight)
  let hs = joint_holes(ms, o.boundary, one_line)
  assert_eq(hs.length(), 12)
  let r = drilled_plate(o.boundary, hs, 22.0)
  assert_true(r.outer == o.boundary)
  assert_eq(r.holes.length(), 12)
  for i, l in r.holes {
    guard l.segs is [Arc(center~, radius~, sweep~, ..)] else {
      fail("not one arc")
    }
    assert_true(center == hs[i].at)
    within(radius, 11.0, 1.0e-12)
    within(sweep, -TAU, 1.0e-12)
  }
  assert_true(hole_loops(hs, 22.0) == r.holes)
  within(
    r.holes.fold(init=r.outer.signed_area(), (a, h) => a + h.signed_area()),
    103792.8066 - 12.0 * PI * 11.0 * 11.0,
    1.0e-3,
  )
}

///|
/// A hole at `(x, y)` on member 0.
fn hole_at(x : Double, y : Double) -> JointHole {
  { at: v2(x, y), on: 0, along: x, across: y, }
}

///|
/// Why `drilled_plate` refuses `holes` on `boundary`, at d0 22; empty when it doesn't.
fn drill_refusal(boundary : @values.Loop2, holes : Array[JointHole]) -> String {
  try drilled_plate(boundary, holes, 22.0) catch {
    Invalid(why) | NotCovered(why) => why
  } noraise {
    _ => ""
  }
}

///|
test "a_hole_off_the_edge_is_refused" {
  let o = joint_outline(joint_kk(), straight).boundary
  let edge = "edge distance must be more than half the hole"
  // 10 mm from the bottom edge, under the 11 mm radius.
  assert_true(drill_refusal(o, [hole_at(0.0, -40.0)]).contains(edge))
  // Exactly the radius from it: the circle touches the edge.
  assert_true(drill_refusal(o, [hole_at(0.0, -39.0)]).contains(edge))
  assert_true(
    drill_refusal(o, [hole_at(0.0, -100.0)]).contains(
      "a hole centre outside the plate",
    ),
  )
  assert_true(
    drill_refusal(@profile.Loop2Geom::reversed(o), []).contains(
      "the plate outline must run counter-clockwise",
    ),
  )
}

///|
test "an_outline_whose_area_overflows_is_refused" {
  // Finite corners whose area overflows to a NaN: refused, not taken as a plate.
  let square = square_loop(-1.0e308, 1.0e308)
  assert_true(is_nan(square.signed_area()))
  assert_true(
    drill_refusal(square, []).contains(
      "the plate outline must run counter-clockwise",
    ),
  )
}

///|
/// A member laid along x, its body running `along`.
fn laid_along(through : Bool, along : (Double, Double)) -> LaidMember {
  let on = pm(0.0, through, along.0, 260.0)
  { on, along, top: 0.0, bottom: -100.0, }
}

///|
test "a_packer_piece_stops_where_its_member_does" {
  let band = poly_loop([
    v2(-300.0, -50.0),
    v2(300.0, -50.0),
    v2(300.0, 50.0),
    v2(-300.0, 50.0),
  ])
  let span = (l : @values.Loop2) => {
    starts_of(l).fold(init=(@double.infinity, @double.neg_infinity), (s, c) => {
      (fmin(s.0, c.0), fmax(s.1, c.0))
    })
  }
  // A branch whose body ends at 170: cut there. A through member ending either way: cut both.
  guard trim_packer(band, laid_along(false, (50.0, 170.0))) is Some(p) else {
    fail("nothing left")
  }
  within(span(p).0, -300.0, 1.0e-9)
  within(span(p).1, 170.0, 1.0e-9)
  guard trim_packer(band, laid_along(true, (-120.0, 170.0))) is Some(p) else {
    fail("nothing left")
  }
  within(span(p).0, -120.0, 1.0e-9)
  within(span(p).1, 170.0, 1.0e-9)
  guard trim_packer(band, laid_along(false, (400.0, 500.0))) is Some(p) else {
    fail("nothing left")
  }
  assert_true(span(p) == (-300.0, 300.0))
  assert_true(trim_packer(band, laid_along(true, (400.0, 500.0))) is None)
  // Two lobes meeting at a point: not one simple loop, so refused rather than extruded.
  let lobes = poly_loop([
    v2(0.0, 0.0),
    v2(-100.0, 50.0),
    v2(-100.0, -50.0),
    v2(0.0, 0.0),
    v2(100.0, -50.0),
    v2(100.0, 50.0),
  ])
  let why = try trim_packer(lobes, laid_along(true, (-1000.0, 1000.0))) catch {
    Invalid(why) | NotCovered(why) => why
  } noraise {
    _ => ""
  }
  assert_true(why.contains("not supported yet: a packer in two parts"))
}

///|
test "holes_that_touch_or_overlap_are_refused" {
  let ms = joint_kk()
  let o = joint_outline(ms, straight)
  for
    spec in [
      { ..one_line, pitch: 22.0, },
      { ..one_line, lines: Two(gauge=10.0, staggered=false), },
    ] {
    let hs = joint_holes(ms, o.boundary, spec)
    assert_true(
      drill_refusal(o.boundary, hs).contains("holes that overlap or touch"),
    )
  }
}

///|
test "hole_numbers_past_1e6_are_refused" {
  let refused = (h : JointHole, d0 : Double) => {
    try hole_loops([h], d0) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  assert_true(refused(hole_at(0.0, 0.0), 1.0e300))
  assert_true(refused(hole_at(1.0e7, 0.0), 22.0))
  assert_true(refused(hole_at(0.0, -1.0e7), 22.0))
  assert_false(refused(hole_at(0.0, 0.0), 22.0))
}

///|
test "open_side_corners_slide_onto_the_arc_along_their_edge" {
  // Kåsa's circle sits 0.334 mm off these corners: the chord's corners keep to its bottom edge, y = -50, so
  // the whole bottom edge is a weld run on the chord.
  let ms = joint_kk()
  ms[1] = { ..ms[1], reach: 261.0, }
  let o = joint_outline(ms, arced)
  assert_true(o.notes.is_empty())
  let c = starts_of(o.boundary)
  let (first, last) = (c[0], c[c.length() - 1])
  within(first.1, -50.0, 1.0e-9)
  within(last.1, -50.0, 1.0e-9)
  let segs = o.boundary.segs
  assert_true(segs[segs.length() - 1] is Line(..))
  // Each chord corner's arc up to the chord's top side edge, y = 50.
  guard segs[0] is Arc(center~, radius~, start~, ..) &&
    segs[2] is Arc(start=s2, sweep=w2, ..) else {
    fail("not arcs")
  }
  let a50 = @det.asin((50.0 - center.y) / radius)
  let right = radius * (a50 - start)
  let left = radius * (s2 + w2 - (PI - a50))
  let (_, per_member) = edge_runs(ms, o.boundary)
  within(per_member[0], first.0 - last.0 + right + left, 1.0e-3)
}

///|
fn nearly_open() -> Array[PlateMember] {
  [
    pm(0.0, false, 0.0, 260.0),
    pm(90.0, false, 0.0, 260.0),
    { ..pm(179.9, false, 0.0, 260.0), width: 60.0, flat: 40.0, },
  ]
}

///|
test "a_far_meeting_point_across_an_open_gap_is_a_straight_edge" {
  // The outside edges of the 0° and 179.9° members meet near (11459, -50): too far, so the edge across the gap
  // runs straight from one corner to the other.
  let o = joint_outline(nearly_open(), straight).boundary
  for c in starts_of(o) {
    assert_true((sq(c.0) + sq(c.1)).sqrt() <= MAX_JOINT_REACH + 100.0)
  }
  assert_eq(o.segs.length(), 3)
  let a = to_radians(179.9)
  let (c, s) = (@det.cos(a), @det.sin(a))
  let b = v2(260.0 * c, 260.0 * s) + v2(-s, c).scale(30.0)
  guard o.segs[2] is Line(a=p, b=q) else { fail("not a line") }
  assert_true(p.dist2(b) < 1.0e-9 && q.dist2(v2(260.0, -50.0)) < 1.0e-9)
}

///|
test "hostile_boundaries_are_refused" {
  let ms = joint_tt(100.0)
  let good = joint_outline(ms, straight).boundary
  let nan_end : @values.Loop2 = {
    segs: good.segs.mapi((i, s) => {
      if i == 0 {
        Line(a=v2(@double.not_a_number, -50.0), b=v2(0.0, 100.0))
      } else {
        s
      }
    }),
  }
  let wide : @values.Seg2 = Arc(
    center=v2(0.0, 0.0),
    radius=100.0,
    start=0.0,
    sweep=2.0 * TAU,
  )
  for
    b in [
      nan_end,
      { segs: [full_arc(0.0)], },
      { segs: [full_arc(-100.0)], },
      { segs: [full_arc(@double.infinity)], },
      { segs: [wide], },
    ] {
    assert_true(clip_refused(b, v2(0.0, 0.0), v2(0.0, 1.0)))
    let runs = try edge_runs(ms, b) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(runs)
    assert_true(holes_refused(ms, b, one_line))
  }
}

///|
test "a_sliver_along_the_clip_line_is_no_plate" {
  // Kept: x <= y · 1.5e-10 in the square, a 1.5e-9 mm wide sliver along its left edge.
  let sliver = clip_checked(
    square_loop(0.0, 10.0),
    v2(0.0, 0.0),
    v2(1.0, -1.5e-10),
  )
  assert_true(sliver.segs.is_empty())
}

///|
test "a_capped_run_stays_centred" {
  let got = centred_run((-700.0, 300.0), 1.0)
  assert_eq(got.length(), MAX_HOLES_PER_RUN)
  within(got[0] + got[got.length() - 1], -400.0, 1.0e-9)
}

///|
test "contact_area_follows_a_sideways_axis" {
  // The triangle (100, -40), (0, 100), (-100, -40) is 200 (100 - y) / 140 wide at height y; the chord's band
  // is -40 <= y <= 60.
  let ms = joint_tt(100.0)
  ms[0] = { ..ms[0], side: 10.0, }
  let o = joint_outline(ms, straight)
  same_corners(o.boundary, [(100.0, -40.0), (0.0, 100.0), (-100.0, -40.0)])
  let want = 200.0 / 140.0 * 9000.0
  within(want, 12857.1429, 1.0e-4)
  within(contact_area(ms, 0, o.boundary), want, 1.0e-3)
}

///|
test "cutback_cuts_an_arc_corner_along_the_arc" {
  let o = joint_outline(joint_ll(), { ..arced, cutback: 15.0, })
  assert_true(o.notes.is_empty())
  assert_true(@profile.Loop2Geom::is_closed(o.boundary, 1.0e-9))
  let d = 15.0 * 2.0.sqrt()
  within(d, 21.2132, 1.0e-4)
  let a = d / 310.0
  let on_arc = v2(-50.0 + 310.0 * @det.cos(a), -50.0 + 310.0 * @det.sin(a))
  let mut cut = None
  for s in o.boundary.segs {
    if cut is None &&
      s is Line(a=p, b=q) &&
      p.dist2(v2(260.0 - d, -50.0)) < 1.0e-3 {
      cut = Some(q)
    }
  }
  guard cut is Some(q) else { fail("no cut") }
  assert_true(q.dist2(on_arc) < 1.0e-3)
}

///|
/// Whether `l` is simple: flattened to chords, no two that aren't neighbours touch or cross.
fn is_simple(l : @values.Loop2) -> Bool {
  let pts = []
  for s in l.segs {
    for i, p in @profile.Seg2Geom::polyline(s, 1.0e-2) {
      if i > 0 {
        pts.push(p)
      }
    }
  }
  let n = pts.length()
  let chord = (i : Int32) => (pts[i], pts[(i + 1) % n])
  let on = (p : @values.Vec2, c : (@values.Vec2, @values.Vec2)) => {
    seg_distance(Line(a=c.0, b=c.1), p) <= 1.0e-9
  }
  for i in 0..<n {
    for j in (i + 2)..<n {
      if (j + 1) % n == i {
        continue
      }
      let (e, f) = (chord(i), chord(j))
      let inside = (x : @values.Vec2, c : (@values.Vec2, @values.Vec2)) => {
        (x - c.0).dot2(c.1 - c.0) > 0.0 && (x - c.1).dot2(c.0 - c.1) > 0.0
      }
      let crossing = lines_meet(e.0, e.1 - e.0, f.0, f.1 - f.0) is Some(x) &&
        inside(x, e) &&
        inside(x, f)
      if crossing || on(e.0, f) || on(e.1, f) || on(f.0, e) || on(f.1, e) {
        return false
      }
    }
  }
  true
}

///|
test "a_cutback_under_the_crossing_tolerance_cuts_nothing" {
  let tiny = joint_outline(joint_kk(), { ..straight, cutback: 1.0e-7, })
  assert_true(tiny.boundary == joint_outline(joint_kk(), straight).boundary)
}

///|
const CROSSES : String = "members offset so far from J that the plate crosses itself"

///|
test "a_branch_far_off_j_is_refused_rather_than_crossing" {
  // The 45° branch's corner moves to (1032.5, -665): the edge from it to the 135° corner would cross the
  // chord's bottom edge near x = 152.
  let ms = k_with(x => { ..x, side: -1200.0, })
  assert_true(outline_refusal(ms, straight).contains(CROSSES))
}

///|
test "outlines_are_simple_loops" {
  // Every layout and outline spec the outline tests build: the plate functions take a boundary as the outline
  // gives it, and don't check it for self-crossing.
  let sideways = joint_kk()
  sideways[0] = { ..sideways[0], side: 10.0, }
  let t_sideways = joint_tt(100.0)
  t_sideways[0] = { ..t_sideways[0], side: 10.0, }
  let layouts = [
    joint_kk(),
    joint_ll(),
    joint_tt(100.0),
    joint_tt(260.0),
    joint_xx(),
    sideways,
    k_with(x => { ..x, reach: 261.0, }),
    nearly_open(),
    t_sideways,
  ]
  // Axes far off J, on the chord and on a branch: those that would cross are refused.
  for base in [joint_kk(), joint_tt(260.0)] {
    for i in [0, 1] {
      for side in [-1500.0, -1200.0, -600.0, 600.0, 1200.0, 1500.0] {
        let ms = base.copy()
        ms[i] = { ..ms[i], side, }
        layouts.push(ms)
      }
    }
  }
  let mut checked = 0
  let mut crossing = 0
  for ms in layouts {
    for
      spec in [
        straight,
        arced,
        fit_outline,
        { ..straight, cutback: 400.0, },
        { ..straight, setback: 49.0, },
        { ..arced, setback: 8.0, },
        { ..arced, cutback: 15.0, },
      ] {
      // Some combinations are refused (a set-back of half a member's width, an outline that would cross
      // itself).
      let o = joint_outline(ms, spec) catch {
        Invalid(why) | NotCovered(why) => {
          if why.contains(CROSSES) {
            crossing += 1
          }
          continue
        }
      }
      assert_true(is_simple(o.boundary))
      checked += 1
    }
  }
  assert_true(checked >= 100 && crossing >= 1)
}

///|
test "edge_runs_wrap_past_the_loop_start" {
  let ms = joint_ll()
  let o = joint_outline(ms, straight)
  let (runs, per_member) = edge_runs(ms, o.boundary)
  let h = 100.0 * 2.0.sqrt()
  guard runs is [run] else { fail("not one run") }
  assert_false(run.closed)
  let want = 620.0 + 2.0 * h
  within(want, 902.8427, 1.0e-4)
  within(run.length, want, 1.0e-3)
  // The 100 x 100 square both members cover counts for member 0.
  same_reaches(per_member, [410.0 + h, 210.0 + h])
}

///|
let chord_line : (@values.Vec3, @values.Vec3) = (
  { x: -500.0, y: 0.0, z: 0.0, },
  { x: 500.0, y: 0.0, z: 0.0, },
)

///|
/// The chord and two braces from `(0, y0, 0)` at 45° and 135°.
fn k_lines(y0 : Double) -> Array[(@values.Vec3, @values.Vec3)] {
  [
    chord_line,
    (v3(0.0, y0, 0.0), v3(300.0, y0 + 300.0, 0.0)),
    (v3(0.0, y0, 0.0), v3(-300.0, y0 + 300.0, 0.0)),
  ]
}

///|
fn frame_refused(lines : Array[(@values.Vec3, @values.Vec3)]) -> Bool {
  try joint_frame(plane_at_50(), lines) catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
test "joint_frame_meets_at_the_lines" {
  assert_true(joint_frame(plane_at_50(), k_lines(0.0)) == plane_at_50())
  // J would be the mean (0, 2/3), 0.67 off the chord.
  assert_true(frame_refused(k_lines(2.0)))
  let j = joint_frame(plane_at_50(), k_lines(0.4))
  assert_true(j.origin.dist(v3(0.0, 0.0, 50.0)) <= 0.4)
  within(j.origin.z, 50.0, 1.0e-12)
}

///|
test "axes_tell_through_from_branch" {
  let lines = k_lines(0.0)
  let j = joint_frame(plane_at_50(), lines)
  let c = 0.5.sqrt()
  let chord = joint_axes(j, lines[0])
  assert_true(chord.through)
  within(chord.dir.x.abs(), 1.0, 1.0e-12)
  within(chord.dir.y, 0.0, 1.0e-12)
  let right = joint_axes(j, lines[1])
  let left = joint_axes(j, lines[2])
  assert_true(!right.through && !left.through)
  assert_true(right.dir.dist2(v2(c, c)) < 1.0e-12)
  assert_true(left.dir.dist2(v2(-c, c)) < 1.0e-12)
  let q = seen_in(right.frame, v3(300.0 * c, 300.0 * c, 50.0))
  assert_true(q.dist(v3(300.0, 0.0, 0.0)) < 1.0e-9)
  // Its y is the left normal in the plate, its z the plate normal.
  let q = seen_in(right.frame, v3(-c, c, 51.0))
  assert_true(q.dist(v3(0.0, 1.0, 1.0)) < 1.0e-12)
}

///|
fn body_from(
  lo : (Double, Double, Double),
  hi : (Double, Double, Double),
  outer_radius~ : Double = 10.0,
  width~ : Double = 100.0,
  height~ : Double = 100.0,
) -> JointBody {
  {
    lo: v3(lo.0, lo.1, lo.2),
    hi: v3(hi.0, hi.1, hi.2),
    width,
    height,
    outer_radius,
    reach: 260.0,
  }
}

///|
fn laid_refusal(axes : JointAxes, body : JointBody) -> String {
  try laid_member(axes, body) catch {
    Invalid(why) | NotCovered(why) => why
  } noraise {
    _ => ""
  }
}

///|
test "laid_reads_the_body_bounds" {
  let j = joint_frame(plane_at_50(), k_lines(0.0))
  let a = joint_axes(j, chord_line)
  let whole = body_from((-500.0, -50.0, -100.0), (500.0, 50.0, 0.0))
  let l = laid_member(a, whole)
  assert_eq(l.on.side, 0.0)
  assert_eq(l.on.width, 100.0)
  assert_eq(l.on.flat, 80.0)
  assert_eq(l.on.reach, 260.0)
  assert_true(l.on.through && l.on.dir == a.dir)
  assert_eq(l.top, 0.0)
  assert_eq(l.bottom, -100.0)
  let l = laid_member(a, body_from((-500.0, -40.0, -100.0), (500.0, 60.0, 0.0)))
  assert_eq(l.on.side, 10.0)
  // A branch starts where its body does.
  let b = joint_axes(j, k_lines(0.0)[1])
  let l = laid_member(b, body_from((-35.0, -50.0, -100.0), (420.0, 50.0, 0.0)))
  assert_eq(l.on.start, -35.0)
  // Corners wider than the member, and numbers that are not finite.
  assert_true(laid_refusal(a, { ..whole, outer_radius: 51.0, }) != "")
  let nan = body_from(
    (-500.0, @double.not_a_number, -100.0),
    (500.0, 50.0, 0.0),
  )
  assert_true(laid_refusal(a, nan) != "")
}

///|
test "laid_refuses_a_member_turned_off_square" {
  let a = joint_axes(joint_frame(plane_at_50(), k_lines(0.0)), chord_line)
  let at = (y : Double, z : Double, width : Double, height : Double) => {
    body_from(
      (-500.0, -0.5 * y, -z),
      (500.0, 0.5 * y, 0.0),
      outer_radius=5.0,
      width~,
      height~,
    )
  }
  // A 100 x 200 tube on its side, and spans off by bound noise, are square to the plate.
  let l = laid_member(a, at(200.0, 100.0, 100.0, 200.0))
  assert_eq(l.on.width, 200.0)
  assert_eq(l.on.flat, 190.0)
  assert_eq(
    laid_refusal(a, at(100.0 * (1.0 + 1.0e-9), 100.0, 100.0, 100.0)),
    "",
  )
  // Turned 45° or 3° about its axis, its bounds are wider than the tube.
  for y in [141.42, 105.2, 100.001] {
    assert_true(
      laid_refusal(a, at(y, y, 100.0, 100.0)).contains(
        "not supported yet: a member turned off square to the plate",
      ),
    )
  }
  // A section that is not a size.
  for
    bad in [
      (0.0, 100.0),
      (-100.0, 100.0),
      (@double.not_a_number, 100.0),
      (100.0, 2.0e6),
    ] {
    assert_true(laid_refusal(a, at(100.0, 100.0, bad.0, bad.1)) != "")
  }
}

///|
test "thin_gaps_are_those_too_thin_for_a_packer" {
  let gaps = [0.0, 1.0e-9, 2.0e-6, 0.3, 0.4999, MIN_PACKER, 10.0]
  assert_true(thin_gaps(gaps) == [(2, 2.0e-6), (3, 0.3), (4, 0.4999)])
  assert_true(thin_gaps([]).is_empty())
}

///|
test "members_off_the_plate_or_the_joint_are_refused" {
  let j = joint_frame(plane_at_50(), k_lines(0.0))
  let axes_refused = (line : (@values.Vec3, @values.Vec3)) => {
    try joint_axes(j, line) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  // Rising 1 mm in z over its length.
  let rising = (v3(0.0, 0.0, 0.0), v3(300.0, 300.0, 1.0))
  assert_true(frame_refused([chord_line, rising]))
  assert_true(axes_refused(rising))
  // Ending 5 mm short of J.
  let c = 0.5.sqrt()
  assert_true(axes_refused((v3(5.0 * c, 5.0 * c, 0.0), v3(300.0, 300.0, 0.0))))
  // Passing 5 mm beside J.
  assert_true(axes_refused((v3(-500.0, 5.0, 0.0), v3(500.0, 5.0, 0.0))))
  // A single line, too many, and numbers that are not finite.
  assert_true(frame_refused([chord_line]))
  assert_true(frame_refused(Array::make(MAX_JOINT_MEMBERS + 1, chord_line)))
  let nan = (v3(@double.not_a_number, 0.0, 0.0), v3(300.0, 300.0, 0.0))
  assert_true(frame_refused([chord_line, nan]))
}

///|
test "levels_stack_the_plates_and_gaps" {
  let tb = [(0.0, -100.0), (-10.0, -90.0), (-10.0, -95.0)]
  let ls = joint_kk().mapi((i, on) => {
    ({ on, along: (0.0, 0.0), top: tb[i].0, bottom: tb[i].1, } : LaidMember)
  })
  let l = joint_levels(ls, 10.0)
  assert_eq(l.top, 0.0)
  assert_eq(l.bottom, -100.0)
  assert_eq(l.near_gaps, [0.0, 10.0, 10.0])
  assert_eq(l.far_gaps, [0.0, 10.0, 5.0])
  let refused = (ls : Array[LaidMember], t : Double) => {
    try joint_levels(ls, t) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  for t in [0.0, -1.0, @double.not_a_number, 2.0e6] {
    assert_true(refused(ls, t))
  }
  assert_true(refused([ls[0]], 10.0))
  assert_true(
    refused([ls[0], { ..ls[1], top: @double.infinity, }, ls[2]], 10.0),
  )
}

///|
/// New here: the order the original's planar booleans give their regions in.
test "regions_come_in_the_original_order" {
  let far : @values.Region2 = { outer: square_loop(20.0, 30.0), holes: [], }
  let near : @values.Region2 = {
    outer: poly_loop([
      v2(10.0, 0.0),
      v2(10.0, 10.0),
      v2(0.0, 10.0),
      v2(0.0, 0.0),
    ]),
    holes: [],
  }
  let got = canonical_regions([far, near], 1.0e-7)
  assert_true(got[0].outer == square_loop(0.0, 10.0) && got[1] == far)
}

///|
/// Not of the original: `hole_runs` jumps over samples that can only be the same, and must give what every
/// sample tested on its own gives.
test "hole runs are those of every sample tested" {
  let mut runs = 0
  for ms in [joint_kk(), joint_ll(), joint_xx(), joint_tt(200.0)] {
    for grown in [0.0, 37.0, 140.0, 900.0] {
      let ms = ms.map(m => { ..m, reach: m.reach + grown, })
      for spec in [straight, arced, fit_outline, { ..fit_outline, arc: true, }] {
        let boundary = joint_outline(ms, spec).boundary catch { _ => continue }
        let within = tested(boundary)
        for on, m in ms {
          let others = []
          for i, q in ms {
            if i != on {
              others.push(q.strip())
            }
          }
          let strip = m.strip()
          for across in [0.0, 27.5, -61.3] {
            for limits in [(0.0, 0.0), (30.0, 0.0), (12.5, 20.0), (0.0, 45.0)] {
              let (edge, clear) = limits
              let lo = -m.reach - m.width
              let samples = 4 * (m.reach + m.width).to_int()
              let want : Array[(Double, Double)] = []
              let mut cur : (Double, Double)? = None
              for i in 0..<samples {
                let along = lo + i.to_double() * HOLE_STEP
                if hole_point_valid(
                    strip_point(strip, along, across),
                    boundary,
                    within,
                    edge,
                    others,
                    clear,
                  ) {
                  cur = Some(
                    (if cur is Some((a, _)) { a } else { along }, along),
                  )
                } else if cur is Some(run) {
                  want.push(run)
                  cur = None
                }
              }
              if cur is Some(run) {
                want.push(run)
              }
              let got = hole_runs(
                strip,
                across,
                lo,
                HOLE_STEP,
                samples,
                boundary,
                edge,
                others,
                clear,
              )
              assert_true(got == want)
              runs += want.length()
            }
          }
        }
      }
    }
  }
  assert_true(runs > 500)
}
