// The tests of `solidcore/crates/cad-geom/src/plate_layout_tests.rs`, by their names: analytic values for each
// function, and degenerate input (a NaN or zero direction, an empty loop, a zero radius) that returns.

///|
let nan2 : @values.Vec2 = { x: @double.not_a_number, y: @double.not_a_number, }

///|
fn is_nan(x : Double) -> Bool {
  x != x
}

///|
fn poly_loop(points : Array[@values.Vec2]) -> @values.Loop2 {
  let n = points.length()
  { segs: points.mapi((i, a) => Line(a~, b=points[(i + 1) % n])), }
}

///|
/// The square from `(lo, lo)` to `(hi, hi)`, counter-clockwise from `(lo, lo)`.
fn square_loop(lo : Double, hi : Double) -> @values.Loop2 {
  poly_loop([v2(lo, lo), v2(hi, lo), v2(hi, hi), v2(lo, hi)])
}

///|
let no_loop : @values.Loop2 = { segs: [], }

///|
fn strip_x(width : Double, start : Double?) -> Strip {
  { dir: v2(1.0, 0.0), side: 0.0, width, start, }
}

///|
fn strip_y(width : Double, start : Double?) -> Strip {
  { dir: v2(0.0, 1.0), side: 0.0, width, start, }
}

///|
fn within(a : Double, b : Double, tol : Double) -> Unit raise {
  if !((a - b).abs() < tol) {
    fail("\{a}, not \{b}")
  }
}

///|
fn full_arc(radius : Double) -> @values.Seg2 {
  Arc(center=v2(0.0, 0.0), radius~, start=0.0, sweep=TAU)
}

///|
test "collinear_corners_have_no_circle" {
  let u = v2(0.5, 0.75.sqrt())
  let p0 = v2(12.5, -40.0)
  assert_true(
    circle_fit([p0 - u.scale(260.0), p0, p0 + u.scale(260.0)]) is None,
  )
}

///|
test "circle_fit_of_four_points_on_a_circle" {
  let ps = [v2(10.0, 0.0), v2(0.0, 10.0), v2(-10.0, 0.0), v2(0.0, -10.0)]
  assert_true(circle_fit(ps) == Some((v2(0.0, 0.0), 10.0, 0.0)))
  assert_true(circle_fit([]) is None)
  assert_true(circle_fit([nan2, v2(1.0, 0.0), v2(0.0, 1.0)]) is None)
}

///|
test "meet_of_two_lines" {
  let (o, x, q) = (v2(0.0, 0.0), v2(1.0, 0.0), v2(5.0, -3.0))
  assert_true(lines_meet(o, x, q, v2(0.0, 1.0)) == Some(v2(5.0, 0.0)))
  assert_true(lines_meet(o, x, q, v2(-1.0, 0.0)) is None)
  assert_true(lines_meet(o, nan2, q, v2(0.0, 1.0)) is None)
  assert_true(lines_meet(o, o, q, v2(0.0, 1.0)) is None)
}

///|
test "angle_about_a_centre" {
  assert_eq(angle_about(v2(1.0, 1.0), v2(1.0, 3.0)), HALF_PI)
  assert_eq(angle_about(v2(1.0, 1.0), v2(-1.0, 1.0)), PI)
  assert_true(is_nan(angle_about(nan2, v2(1.0, 0.0))))
}

///|
test "onto_circle_radially_and_along_a_direction" {
  let c = v2(0.0, 0.0)
  let x = Some(v2(1.0, 0.0))
  let p = onto_circle(c, 10.0, v2(3.0, 4.0), None).unwrap()
  assert_true(p.dist2(v2(6.0, 8.0)) < 1.0e-12)
  assert_true(onto_circle(c, 10.0, v2(3.0, 0.0), x) == Some(v2(10.0, 0.0)))
  assert_true(onto_circle(c, 10.0, v2(-3.0, 0.0), x) == Some(v2(-10.0, 0.0)))
  assert_true(onto_circle(c, 10.0, v2(0.0, 20.0), x) is None)
  // Degenerate: a zero radius lands on the centre; a NaN direction misses.
  assert_true(onto_circle(c, 0.0, v2(3.0, 4.0), None) == Some(c))
  assert_true(onto_circle(c, 10.0, v2(3.0, 4.0), Some(nan2)) is None)
}

///|
fn quarter_arc(sweep : Double) -> @values.Seg2 {
  Arc(center=v2(0.0, 0.0), radius=10.0, start=0.0, sweep~)
}

///|
let ten : @values.Seg2 = Line(a={ x: 0.0, y: 0.0, }, b={ x: 10.0, y: 0.0, })

///|
let point_seg : @values.Seg2 = Line(a={ x: 1.0, y: 1.0, }, b={ x: 1.0, y: 1.0, })

///|
test "seg_distance_to_lines_and_arcs" {
  let arc = quarter_arc(HALF_PI)
  assert_eq(seg_distance(arc, v2(20.0, 0.0)), 10.0)
  // Past the arc's start: to its end point (10, 0).
  assert_eq(seg_distance(arc, v2(0.0, -5.0)), (100.0 + 25.0).sqrt())
  assert_eq(seg_distance(arc, v2(0.0, 0.0)), 10.0)
  assert_eq(seg_distance(ten, v2(5.0, 3.0)), 3.0)
  assert_eq(seg_distance(ten, v2(13.0, 4.0)), 5.0)
  // Degenerate: a point segment and a zero radius.
  assert_eq(seg_distance(point_seg, v2(4.0, 5.0)), 5.0)
  let zero : @values.Seg2 = Arc(
    center=v2(0.0, 0.0),
    radius=0.0,
    start=0.0,
    sweep=HALF_PI,
  )
  assert_eq(seg_distance(zero, v2(3.0, 4.0)), 5.0)
}

///|
test "seg_length_tangent_and_piece" {
  let line : @values.Seg2 = Line(a=v2(0.0, 0.0), b=v2(3.0, 4.0))
  assert_eq(seg_length(line), 5.0)
  assert_true(seg_tangent(line, 0.5) == v2(0.6, 0.8))
  assert_eq(seg_length(quarter_arc(-HALF_PI)), 5.0 * PI)
  let t = seg_tangent(quarter_arc(HALF_PI), 0.0)
  assert_true(t.dist2(v2(0.0, 1.0)) < 1.0e-15)
  let t = seg_tangent(quarter_arc(-HALF_PI), 0.0)
  assert_true(t.dist2(v2(0.0, -1.0)) < 1.0e-15)
  assert_true(seg_piece(ten, 0.25, 0.5) == Line(a=v2(2.5, 0.0), b=v2(5.0, 0.0)))
  assert_true(seg_piece(ten, 0.0, 1.0) == ten)
  assert_true(
    seg_piece(quarter_arc(HALF_PI), 0.5, 1.0) ==
    Arc(
      center=v2(0.0, 0.0),
      radius=10.0,
      start=HALF_PI * 0.5,
      sweep=HALF_PI * 0.5,
    ),
  )
  // Degenerate: a point has no tangent, a zero radius no length.
  assert_false(@values.is_finite(seg_tangent(point_seg, 0.5).x))
  let zero : @values.Seg2 = Arc(
    center=v2(0.0, 0.0),
    radius=0.0,
    start=0.0,
    sweep=HALF_PI,
  )
  assert_eq(seg_length(zero), 0.0)
  // A NaN parameter gives a NaN arc; a curve comes back whole.
  guard seg_piece(zero, @double.not_a_number, 0.5) is Arc(start~, sweep~, ..) else {
    fail("not an arc")
  }
  assert_true(is_nan(start) && is_nan(sweep))
  let cubic : @values.Seg2 = Cubic(
    p0=v2(0.0, 0.0),
    p1=v2(1.0, 1.0),
    p2=v2(2.0, 1.0),
    p3=v2(3.0, 0.0),
  )
  assert_true(seg_piece(cubic, 0.25, 0.5) == cubic)
}

///|
test "line_crossings_of_lines_and_arcs" {
  let (x, y) = (v2(1.0, 0.0), v2(0.0, 1.0))
  assert_eq(line_crossings(ten, v2(4.0, 0.0), x), [0.4])
  // Past its end, or at it: none.
  assert_true(line_crossings(ten, v2(10.0, 0.0), x).is_empty())
  let circle = full_arc(10.0)
  let ts = line_crossings(circle, v2(0.0, 5.0), y)
  assert_eq(ts.length(), 2)
  within(ts[0], 1.0 / 12.0, 1.0e-12)
  within(ts[1], 5.0 / 12.0, 1.0e-12)
  // Touching or missing the circle: none.
  assert_true(line_crossings(circle, v2(0.0, 10.0), y).is_empty())
  assert_true(line_crossings(circle, v2(0.0, 20.0), y).is_empty())
  // Degenerate: a zero radius and a NaN normal.
  assert_true(line_crossings(full_arc(0.0), v2(0.0, 0.0), y).is_empty())
  assert_true(line_crossings(ten, v2(4.0, 0.0), nan2).is_empty())
}

///|
test "seg_cuts_drop_tiny_pieces" {
  assert_true(seg_cuts(ten, [0.5, 0.2]) == [(0.0, 0.2), (0.2, 0.5), (0.5, 1.0)])
  assert_true(seg_cuts(ten, [0.5, 0.5]) == [(0.0, 0.5), (0.5, 1.0)])
  assert_true(seg_cuts(point_seg, [0.5]).is_empty())
}

///|
test "strip_distance_lines_and_point" {
  let s = strip_x(10.0, Some(0.0))
  assert_eq(strip_distance(v2(0.0, 20.0), s), 15.0)
  assert_eq(strip_distance(v2(-3.0, 9.0), s), 5.0)
  assert_eq(strip_distance(v2(5.0, 2.0), s), 0.0)
  // Through: no start line.
  assert_eq(strip_distance(v2(-30.0, 2.0), strip_x(10.0, None)), 0.0)
  assert_true(
    strip_lines(s) ==
    [
      (v2(0.0, 5.0), v2(0.0, 1.0)),
      (v2(0.0, -5.0), v2(0.0, -1.0)),
      (v2(0.0, 0.0), v2(-1.0, 0.0)),
    ],
  )
  assert_eq(strip_lines(strip_x(10.0, None)).length(), 2)
  let up : Strip = { dir: v2(0.0, 1.0), side: 2.0, width: 10.0, start: None, }
  assert_true(strip_point(up, 3.0, 1.0) == v2(-3.0, 3.0))
  // Degenerate: a NaN direction reads as on the strip (Rust's `max` drops the NaN): the caller checks
  // directions.
  let nan = { ..s, dir: nan2, }
  assert_eq(strip_distance(v2(0.0, 20.0), nan), 0.0)
  assert_true(
    strip_lines(nan).all(l => {
      !@values.is_finite(l.0.x) && !@values.is_finite(l.1.x)
    }),
  )
  assert_false(@values.is_finite(strip_point(nan, 1.0, 1.0).x))
}

///|
test "clip_half_plane_of_a_square" {
  let sq = square_loop(0.0, 10.0)
  let x = v2(1.0, 0.0)
  let half = clip_half_plane(sq, v2(5.0, 0.0), x)
  assert_true(@profile.Loop2Geom::is_closed(half, 1.0e-9))
  within(half.signed_area(), 50.0, 1.0e-12)
  assert_true(clip_half_plane(sq, v2(-1.0, 0.0), x).segs.is_empty())
  // Degenerate: an empty loop, a zero normal.
  assert_true(clip_half_plane(no_loop, v2(5.0, 0.0), x).segs.is_empty())
  // A zero normal has no side: the whole boundary is kept.
  assert_true(clip_half_plane(sq, v2(5.0, 0.0), v2(0.0, 0.0)) == sq)
}

///|
let corner_cut : CornerCut = {
  cutback: 1.0,
  max_angle: 170.0 * PI / 180.0,
  share: 0.45,
}

///|
test "cut_corners_of_a_square" {
  let (cut, limited) = cut_corners(square_loop(0.0, 10.0), corner_cut)
  assert_false(limited)
  assert_eq(cut.segs.length(), 8)
  // Each corner loses a right triangle of legs √2.
  within(cut.signed_area(), 96.0, 1.0e-9)
  let far = { ..corner_cut, cutback: 100.0, }
  assert_true(cut_corners(square_loop(0.0, 10.0), far).1)
  // Degenerate: an empty loop.
  assert_true(cut_corners(no_loop, corner_cut) == (no_loop, false))
}

///|
fn arm_at(deg : Double, through : Bool) -> Arm {
  let a = to_radians(deg)
  {
    strip: {
      dir: v2(@det.cos(a), @det.sin(a)),
      side: 0.0,
      width: 100.0,
      start: if through {
        None
      } else {
        Some(0.0)
      },
    },
    reach: 260.0,
  }
}

///|
let plain_shape : OutlineShape = {
  arc: false,
  setback: 0.0,
  cut: { ..corner_cut, cutback: 0.0, },
}

///|
let plain_limits : OutlineLimits = {
  max_reach: 1500.0,
  arc_tolerance: 0.5,
  open: PI - 1.0e-6,
  min_gap: PI / 180.0,
}

///|
test "plate_outline_of_a_t_joint" {
  let arms = [arm_at(0.0, true), arm_at(90.0, false)]
  guard plate_outline(arms, plain_shape, plain_limits) is Ok(o) else {
    fail("no outline")
  }
  assert_true(!o.arc_refused && !o.cutback_limited)
  assert_eq(o.boundary.segs.length(), 3)
  // The triangle (260, -50), (0, 260), (-260, -50).
  within(o.boundary.signed_area(), 80600.0, 1.0e-6)
}

///|
test "plate_outline_refuses_members_too_close_and_no_plate" {
  let refused = (arms : Array[Arm]) => {
    match plate_outline(arms, plain_shape, plain_limits) {
      Err(why) => Some(why)
      Ok(_) => None
    }
  }
  let chord = arm_at(0.0, true)
  assert_true(refused([chord, arm_at(0.5, false)]) is Some(MembersTooClose))
  // Degenerate: no arms, or a NaN direction, leave no plate.
  assert_true(refused([]) is Some(NoPlate))
  let up = arm_at(90.0, false)
  let nan = { ..up, strip: { ..up.strip, dir: nan2, }, }
  assert_true(refused([chord, nan]) is Some(_))
}

///|
test "boundary_runs_on_a_strip" {
  let strip = strip_x(10.0, None)
  let runs = boundary_runs([strip], square_loop(-10.0, 10.0))
  assert_eq(runs.length(), 8)
  assert_eq(runs.filter(r => r.1 == Some(0)).map(r => seg_length(r.0)), [
    10.0, 10.0,
  ])
  assert_eq(runs.fold(init=0.0, (l, r) => l + seg_length(r.0)), 80.0)
  // Degenerate: an empty loop.
  assert_true(boundary_runs([strip], no_loop).is_empty())
}

///|
test "overhang_pieces_of_a_strip" {
  let strip = strip_x(10.0, None)
  let sq = square_loop(-10.0, 10.0)
  let got = overhang_pieces([strip], [20.0], sq, 0.5)
  assert_eq(got.length(), 2)
  for piece in got {
    let (on, seg, len) = piece
    assert_eq(on, 0)
    within(len, 20.0, 1.0e-12)
    within(seg.start().x, -10.0, 1.0e-12)
  }
  // Degenerate: no reaches, or a NaN direction.
  assert_true(overhang_pieces([strip], [], sq, 0.5).is_empty())
  let nan = { ..strip, dir: nan2, }
  assert_true(overhang_pieces([nan], [20.0], sq, 0.5).is_empty())
}

///|
test "hole_runs_keep_clear_of_the_edge_and_the_other_strip" {
  let strip = strip_x(10.0, None)
  let sq = square_loop(-100.0, 100.0)
  let runs = (samples : Int32, plate : @values.Loop2, others : Array[Strip]) => {
    hole_runs(strip, 0.0, -100.0, 0.5, samples, plate, 10.0, others, 10.0)
  }
  assert_true(
    runs(401, sq, [strip_y(20.0, None)]) == [(-90.0, -20.0), (20.0, 90.0)],
  )
  // Degenerate: an empty loop, or no samples.
  assert_true(runs(401, no_loop, []).is_empty())
  assert_true(runs(0, sq, []).is_empty())
}

///|
test "strip_contact_and_packer_pieces" {
  let sq = square_loop(-100.0, 100.0)
  let on = strip_contact(sq, strip_x(20.0, Some(0.0)))
  within(on.signed_area(), 2000.0, 1.0e-9)
  let own = strip_x(20.0, None)
  let across = strip_y(20.0, None)
  let ps = packer_pieces(sq, own, [across])
  assert_eq(ps.length(), 2)
  for p in ps {
    within(p.signed_area(), 1800.0, 1.0e-9)
  }
  let whole = packer_pieces(sq, own, [])
  assert_eq(whole.length(), 1)
  within(whole[0].signed_area(), 4000.0, 1.0e-9)
  // Degenerate: an empty loop.
  assert_true(strip_contact(no_loop, own).segs.is_empty())
  assert_true(packer_pieces(no_loop, own, [across]).is_empty())
}

///|
/// The plane through (1, 2, 3) tilted 30° about x: x = (1, 0, 0), y = (0, cos 30°, sin 30°).
fn tilted_plane() -> @values.Plane {
  {
    origin: v3(1.0, 2.0, 3.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.75.sqrt(), 0.5),
  }
}

///|
/// The plane z = 50, x = (1, 0, 0), y = (0, 1, 0).
fn plane_at_50() -> @values.Plane {
  { origin: v3(0.0, 0.0, 50.0), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 1.0, 0.0), }
}

///|
/// A point seen from a plane: along its x and y, and above it.
fn seen_in(p : @values.Plane, q : @values.Vec3) -> @values.Vec3 {
  let d = q - p.origin
  v3(d.dot(p.x), d.dot(p.y), d.dot(p.x.cross(p.y)))
}

///|
test "plane_point_and_to_local_round_trip_on_a_tilted_plane" {
  let p = tilted_plane()
  let (s, c) = (0.5, 0.75.sqrt())
  let q = plane_point(p, v2(4.0, 6.0), 0.0)
  assert_true(q.dist(v3(5.0, 2.0 + 6.0 * c, 3.0 + 6.0 * s)) < 1.0e-12)
  assert_true(p.local_of(q).dist2(v2(4.0, 6.0)) < 1.0e-12)
  // 7 along the normal x × y = (0, -sin 30°, cos 30°): the same point in the plane, 7 above it.
  let up = plane_point(p, v2(4.0, 6.0), 7.0)
  assert_true((up - q).dist(v3(0.0, -7.0 * s, 7.0 * c)) < 1.0e-12)
  assert_true(p.local_of(up).dist2(v2(4.0, 6.0)) < 1.0e-12)
  within(seen_in(p, up).z, 7.0, 1.0e-12)
  // Degenerate: a NaN point stays NaN.
  assert_true(is_nan(plane_point(p, v2(@double.not_a_number, 0.0), 0.0).x))
}

///|
test "plane_is_orthonormal_wants_unit_square_finite_axes" {
  let at = plane_at_50()
  assert_true(plane_is_orthonormal(tilted_plane()))
  assert_true(plane_is_orthonormal(at))
  let bad : Array[@values.Plane] = [
    { ..at, y: v3(1.0, 0.0, 0.0), },
    { ..at, x: v3(2.0, 0.0, 0.0), },
    { ..at, origin: v3(@double.not_a_number, 0.0, 0.0), },
    { ..at, x: v3(0.0, 0.0, 0.0), },
  ]
  for p in bad {
    assert_false(plane_is_orthonormal(p))
  }
}

///|
test "line_in_plane_gives_ends_and_direction" {
  let p = plane_at_50()
  let zero = v3(0.0, 0.0, 0.0)
  guard line_in_plane(p, zero, v3(300.0, 300.0, 0.0), 1.0e-6) is Ok((a, b, u)) else {
    fail("no line")
  }
  let c = 0.5.sqrt()
  assert_true(a == v2(0.0, 0.0) && b == v2(300.0, 300.0))
  assert_true(u.dist2(v2(c, c)) < 1.0e-15)
  // On the tilted plane: the ends' coordinates in it.
  let t = tilted_plane()
  let pa = plane_point(t, v2(-3.0, 1.0), 0.0)
  let pb = plane_point(t, v2(5.0, 1.0), 0.0)
  guard line_in_plane(t, pa, pb, 1.0e-6) is Ok((a, b, u)) else {
    fail("no line")
  }
  assert_true(a.dist2(v2(-3.0, 1.0)) < 1.0e-12)
  assert_true(b.dist2(v2(5.0, 1.0)) < 1.0e-12)
  assert_true(u.dist2(v2(1.0, 0.0)) < 1.0e-15)
  // A vertical line, one rising 1 in 300, no length, and degenerate ends.
  let why = (a : @values.Vec3, b : @values.Vec3) => {
    match line_in_plane(p, a, b, 1.0e-6) {
      Err(why) => Some(why)
      Ok(_) => None
    }
  }
  assert_true(why(zero, v3(0.0, 0.0, 10.0)) is Some(NotParallel))
  assert_true(why(zero, v3(300.0, 0.0, 1.0)) is Some(NotParallel))
  let dot = v3(1.0, 2.0, 3.0)
  assert_true(why(dot, dot) is Some(NoLength))
  assert_true(why(v3(@double.not_a_number, 0.0, 0.0), dot) is Some(NoLength))
}

///|
test "line_at_origin_tells_through_from_start_and_end" {
  let nan = @double.not_a_number
  let x = v2(1.0, 0.0)
  let at = (a : Double, b : Double) => {
    line_at_origin(v2(a, 0.0), v2(b, 0.0), x, 0.5)
  }
  assert_true(at(-5.0, 5.0) == Some((x, true)))
  assert_true(at(0.2, 5.0) == Some((x, false)))
  assert_true(at(-5.0, -0.2) == Some((-x, false)))
  // Through but only 0.3 past one end: an end at it.
  assert_true(at(-0.3, 5.0) == Some((x, false)))
  // 1 beside the origin, ending 1 short of it, and degenerate input.
  assert_true(line_at_origin(v2(-5.0, 1.0), v2(5.0, 1.0), x, 0.5) is None)
  assert_true(at(1.0, 5.0) is None)
  assert_true(at(nan, 5.0) is None)
  assert_true(
    line_at_origin(v2(-5.0, 0.0), v2(5.0, 0.0), v2(nan, 0.0), 0.5) is None,
  )
  // A start at the origin with a far end not finite: none, not a branch.
  assert_true(at(0.0, nan) is None)
  assert_true(line_at_origin(v2(0.0, 0.0), v2(5.0, 0.0), x, nan) is None)
}

///|
test "member_frame_maps_the_world_into_the_member" {
  let c = 0.5.sqrt()
  let m = member_frame(plane_at_50(), v2(c, c))
  let q = seen_in(m, v3(300.0 * c, 300.0 * c, 50.0))
  assert_true(q.dist(v3(300.0, 0.0, 0.0)) < 1.0e-9)
  // Its y is the left normal in the plane, its z the plane's normal.
  let q = seen_in(m, v3(-c, c, 51.0))
  assert_true(q.dist(v3(0.0, 1.0, 1.0)) < 1.0e-12)
  // Degenerate: a NaN direction gives NaN entries.
  let m = member_frame(plane_at_50(), v2(@double.not_a_number, 0.0))
  assert_true(is_nan(m.x.x))
}

///|
test "lifted_moves_a_plane_along_its_normal" {
  let at = plane_at_50()
  let up = lifted_plane(at, 10.0)
  assert_true(up.origin == v3(0.0, 0.0, 60.0) && up.x == at.x && up.y == at.y)
  // x × y = (0, -1, 0) on this wall.
  let wall : @values.Plane = { ..at, y: v3(0.0, 0.0, 1.0), }
  let out = lifted_plane(wall, -5.0).origin
  assert_true(out.dist(v3(0.0, 5.0, 50.0)) < 1.0e-12)
  // Degenerate: a NaN height gives a NaN origin.
  assert_true(is_nan(lifted_plane(at, @double.not_a_number).origin.z))
}

///|
test "meets_mean_and_lines_pass_near" {
  let x_axis = (v2(-5.0, 0.0), v2(5.0, 0.0), v2(1.0, 0.0))
  let y_axis = (v2(0.0, -5.0), v2(0.0, 5.0), v2(0.0, 1.0))
  assert_true(meets_mean([x_axis, y_axis]) == Some(v2(0.0, 0.0)))
  // Three lines meeting pairwise at (0, 0), (0, 3) and (3, 0): the mean of the three.
  let slant = (v2(3.0, 0.0), v2(0.0, 3.0), v2(-1.0, 1.0).over(2.0.sqrt()))
  let j = meets_mean([x_axis, y_axis, slant]).unwrap()
  assert_true(j.dist2(v2(1.0, 1.0)) < 1.0e-12)
  assert_true(lines_pass_near([x_axis, y_axis], v2(0.3, -0.4), 0.5))
  assert_false(lines_pass_near([x_axis, y_axis], v2(0.6, 0.0), 0.5))
  // Degenerate: parallel lines only, none, and a NaN point.
  let above = (v2(-5.0, 1.0), v2(5.0, 1.0), v2(1.0, 0.0))
  assert_true(meets_mean([x_axis, above]) is None)
  assert_true(meets_mean([]) is None)
  assert_false(lines_pass_near([x_axis], v2(@double.not_a_number, 0.0), 0.5))
}

///|
test "any_pair_within_checks_every_pair" {
  let ps = [v2(0.0, 0.0), v2(30.0, 0.0), v2(30.0, 22.0)]
  assert_true(any_pair_within(ps, 22.0))
  assert_false(any_pair_within(ps, 21.9))
  assert_false(any_pair_within([ps[0]], 1.0e9))
  // Degenerate: no points, and a NaN one.
  assert_false(any_pair_within([], 1.0))
  let nan = v2(@double.not_a_number, 0.0)
  assert_false(any_pair_within([nan, v2(0.0, 0.0)], 1.0))
}

///|
test "circle_loops_are_one_clockwise_arc_each" {
  let centres = [v2(1.0, 2.0), v2(-3.0, 4.0)]
  let ls = circle_loops(centres, 11.0)
  assert_eq(ls.length(), 2)
  for i, l in ls {
    assert_true(
      l.segs == [Arc(center=centres[i], radius=11.0, start=0.0, sweep=-TAU)],
    )
    within(l.signed_area(), -PI * 121.0, 1.0e-9)
  }
  assert_true(circle_loops([], 11.0).is_empty())
  // Degenerate: a zero, negative or NaN radius gives no loops.
  for r in [0.0, -1.0, @double.not_a_number] {
    assert_true(circle_loops([v2(0.0, 0.0)], r).is_empty())
  }
}
