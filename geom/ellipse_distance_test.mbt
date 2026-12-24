// The tests of `ellipse_distance.rs`, but for the one of the search stopped at its
// cap, which asks a private function (`ellipse_distance_wbtest.mbt`).

///|
fn flat_ellipse(a : Double, b : Double) -> @geom.Ellipse {
  {
    center: @values.vec3_zero,
    u: @values.vec3(a, 0.0, 0.0),
    v: @values.vec3(0.0, b, 0.0),
  }
}

///|
/// Rust's `f64::to_radians`.
fn to_radians(deg : Double) -> Double {
  deg * (pi / 180.0)
}

///|
let up : @geom.UnitVec3 = @geom.unit_z

///|
/// A line of unit normal `n` at offset `h` clear of the ellipse lies
/// `h − √(a²nx² + b²ny²)` from it: the support function of the ellipse.
test "a line clear of an ellipse lies its support distance away" {
  let e = flat_ellipse(500.0, 100.0)
  for deg in [5.0, 30.0, 47.0, 80.0] {
    let nx = @det.cos(to_radians(deg))
    let ny = @det.sin(to_radians(deg))
    let h = 600.0
    let foot = @values.vec3(nx * h, ny * h, 0.0)
    let along = @values.vec3(-ny, nx, 0.0).scale(2000.0)
    let c = @geom.ellipse_closest(e, Segment(foot - along, foot + along)).unwrap()
    let (d, p, q) = (c.distance, c.on_ellipse, c.on_target)
    let want = h - (250000.0 * nx * nx + 10000.0 * ny * ny).sqrt()
    assert_true(c.certified)
    assert_true(c.gap <= @geom.ELLIPSE_TOLERANCE * 500.0)
    assert_true((d - want).abs() < 1.0e-9, msg="\{deg}°: \{d} want \{want}")
    assert_true(
      (p.x * p.x / 250000.0 + p.y * p.y / 10000.0 - 1.0).abs() < 1.0e-12,
      msg="on the ellipse",
    )
    assert_true((q.x * nx + q.y * ny - h).abs() < 1.0e-9, msg="on the line")
  }
}

///|
/// A point on the major axis beyond the end, and one on the minor axis, are as far
/// as the nearer vertex; a point inside, at (x, 0) with x < a − b²/a, comes nearest
/// off the axes, at distance b·√(1 − x²/(a² − b²)).
test "a point comes nearest where the closed form says" {
  let e = flat_ellipse(5.0, 3.0)
  let d = (x, y, z) => {
    let c = @geom.ellipse_closest(e, Point(@values.vec3(x, y, z))).unwrap()
    guard! c.certified && c.gap == 0.0
    c.distance
  }
  assert_true((d(9.0, 0.0, 0.0) - 4.0).abs() < 1.0e-12)
  assert_true((d(0.0, 7.0, 0.0) - 4.0).abs() < 1.0e-12)
  let x = 1.0
  let want = 3.0 * (1.0 - x * x / (25.0 - 9.0)).sqrt()
  assert_true((d(x, 0.0, 0.0) - want).abs() < 1.0e-12)
  // Off the plane the height adds in quadrature.
  assert_true((d(9.0, 0.0, 3.0) - 5.0).abs() < 1.0e-12)
}

///|
/// On a 1000 by 1 ellipse, a point inside near the end of the major axis, at (x, 0)
/// with x < a − b²/a = 999.999, comes nearest off the axis at b·√(1 − x²/(a² − b²)),
/// with the nearest point at x·a²/(a² − b²) along the major axis. Eberly's root gives
/// it to rounding.
test "a point near the end of a long thin ellipse" {
  let e = flat_ellipse(1000.0, 1.0)
  for x in [999.0, 999.9, 999.99] {
    let c = @geom.ellipse_closest(e, Point(@values.vec3(x, 0.0, 0.0))).unwrap()
    let want = (1.0 - x * x / (1.0e6 - 1.0)).sqrt()
    assert_true((c.distance - want).abs() < 1.0e-12)
    let foot = x * 1.0e6 / (1.0e6 - 1.0)
    assert_true((c.on_ellipse.x - foot).abs() < 1.0e-9)
  }
}

///|
/// The case the original's old search (360 samples, golden section inside the two
/// steps either side of each sampled dip) got wrong. On a 1000 by 1 ellipse, a
/// segment runs between a point 0.01 inside the ellipse at t = 1.5° and a point
/// 0.001 inside it at t = −0.35°. Both dips lie in the one sampled bracket round
/// t = 0, and the golden section there followed the shallower one, reading 0.01. The
/// segment heads into the ellipse from each end (its direction has a negative dot
/// with the outward normal there), so its nearest approach is the deeper end's:
/// exactly 0.001, its distance along the normal at t = −0.35°, well inside the radius
/// of curvature there (about 0.24).
test "two dips in one sample step both get looked at" {
  let e = flat_ellipse(1000.0, 1.0)
  let inside = (deg, depth) => {
    let p = e.at(to_radians(deg))
    let n = @values.vec3(p.x / 1.0e6, p.y, 0.0).normalized().unwrap()
    p - n.scale(depth)
  }
  let a = inside(1.5, 0.01)
  let b = inside(-0.35, 0.001)
  let c = @geom.ellipse_closest(e, Segment(a, b)).unwrap()
  assert_true(c.certified)
  assert_true((c.distance - 0.001).abs() < 1.0e-9)
  assert_true(c.on_target.dist(b) < 1.0e-6, msg="nearest at the deeper end")
}

///|
/// Two ellipses, one the other moved 30 along X: the gap between them is 30 − 2·10
/// along the major axis. A circle round the centre of radius 20 touches the ellipse
/// at its major ends. A plane 2 above the ellipse's plane is 2 from it; one tilted
/// through it crosses it.
test "an ellipse or circle against an ellipse" {
  let v = @values.vec3
  let e = flat_ellipse(10.0, 4.0)
  let near = x => @geom.ellipse_closest(e, x).unwrap()
  let c = near(Ellipse({ ..e, center: v(30.0, 0.0, 0.0), }))
  assert_true(c.certified)
  assert_true((c.distance - 10.0).abs() < 1.0e-9)
  let c = near(Circle(center=@values.vec3_zero, axis=up, radius=20.0))
  assert_true(c.certified)
  assert_true((c.distance - 10.0).abs() < 1.0e-9)
  let c = near(Plane(point=v(0.0, 0.0, 2.0), normal=up))
  assert_true((c.distance - 2.0).abs() < 1.0e-12)
  // Tilted 45° about Y through (5, 0, 0): the ellipse runs from x = −10 to 10 so it
  // crosses; the crossing point lies on both.
  let tilted = @geom.UnitVec3::new(v(1.0, 0.0, 1.0)).unwrap()
  let c = near(Plane(point=v(5.0, 0.0, 0.0), normal=tilted))
  assert_true(c.distance < 1.0e-12)
  assert_true((c.on_ellipse.x - 5.0).abs() < 1.0e-12)
  // Tilted the same way through (15, 0, 0), clear of it: the ellipse's height over it
  // is (10·cos t − 15)/√2, least in size at the end (10, 0, 0), (15 − 10)/√2 away.
  let c = near(Plane(point=v(15.0, 0.0, 0.0), normal=tilted))
  assert_true((c.distance - 5.0 / 2.0.sqrt()).abs() < 1.0e-12)
}

///|
/// Axes given at an angle to each other describe the same ellipse; its nearest point
/// to a point is found in its own axes all the same.
test "axes that are not perpendicular are turned into its own" {
  let e = flat_ellipse(5.0, 3.0)
  let t0 = 0.4
  let skew : @geom.Ellipse = {
    center: e.center,
    u: e.u.scale(@det.cos(t0)) + e.v.scale(@det.sin(t0)),
    v: e.u.scale(@det.cos(t0 + 1.0)) + e.v.scale(@det.sin(t0 + 1.0)),
  }
  let p = @values.vec3(7.0, 2.0, 0.0)
  let q = skew.nearest(p)
  let mut brute = inf
  let mut on = inf
  for i in 0..<200000 {
    let at = skew.at(2.0 * pi * i.to_double() / 200000.0)
    brute = @geom.cmin(brute, at.dist(p))
    on = @geom.cmin(on, at.dist(q))
  }
  assert_true(on < 1.0e-3, msg="\{on} from its samples")
  assert_true(q.dist(p) <= brute + 1.0e-12)
  assert_true(brute - q.dist(p) < 1.0e-6)
}

///|
/// Over a quarter turn that leaves out Eberly's foot the nearest point is found on
/// the range: a 5 by 3 ellipse over t in [π/2, π] against (9, 0). The whole ellipse
/// comes nearest at (5, 0), t = 0, outside it; on the range the squared distance
/// (5·cos t − 9)² + 9·sin² t grows from t = π/2 (its derivative there is
/// 2·9·5 = 90 > 0, and it has no other critical point in the range), so the nearest is
/// the end (0, 3), √90 away.
test "a range that leaves out the foot is searched" {
  let e = flat_ellipse(5.0, 3.0)
  let x : @geom.EllipseTarget = Point(@values.vec3(9.0, 0.0, 0.0))
  let c = @geom.ellipse_closest_over(e, pi / 2.0, pi, x, () => false).unwrap()
  assert_true(c.certified)
  assert_true((c.distance - 90.0.sqrt()).abs() < 1.0e-9)
  assert_true((c.parameter - pi / 2.0).abs() < 1.0e-6)
  // A range that holds the foot gives Eberly's answer as the whole ellipse does.
  let c = @geom.ellipse_closest_over(e, -0.5, 0.5, x, () => false).unwrap()
  assert_true((c.distance - 4.0).abs() < 1.0e-12 && c.parameter.abs() < 1.0e-12)
}

///|
/// An arc is measured as an arc. The ellipse (semi-axes 10 and 4, centred at (5, 0))
/// comes nearest a whole circle of radius 20 about the origin at (20, 0); the arc
/// leaves out 0.05 rad either side of it, so its nearest point is an end, at
/// (20·cos 0.05, ±20·sin 0.05), and the distance is that end's to the ellipse, by
/// Eberly's method.
test "an arc with its nearest piece left out is measured to its end" {
  let v = @values.vec3
  let e = { ..flat_ellipse(10.0, 4.0), center: v(5.0, 0.0, 0.0), }
  let half = 0.05
  let arc : @geom.EllipseTarget = Arc(
    center=@values.vec3_zero,
    axis=up,
    start=v(@det.cos(half), @det.sin(half), 0.0),
    radius=20.0,
    angle=2.0 * pi - 2.0 * half,
  )
  let c = @geom.ellipse_closest(e, arc).unwrap()
  let end = v(20.0 * @det.cos(half), 20.0 * @det.sin(half), 0.0)
  let want = e.nearest(end).dist(end)
  assert_true(c.certified)
  assert_true((c.distance - want).abs() < 1.0e-9)
  assert_true(c.distance > 5.0 + 1.0e-3, msg="not the whole circle's 5")
  assert_true(
    c.on_target.dist(end) < 1.0e-6 ||
    c.on_target.dist(v(end.x, -end.y, 0.0)) < 1.0e-6,
  )
  // The whole circle, as an arc of a full turn, is 5 away.
  let whole : @geom.EllipseTarget = Arc(
    center=@values.vec3_zero,
    axis=up,
    start=@values.vec3_x,
    radius=20.0,
    angle=2.0 * pi,
  )
  let c = @geom.ellipse_closest(e, whole).unwrap()
  assert_true((c.distance - 5.0).abs() < 1.0e-9)
}

///|
/// The search asks its caller whether to stop: told to at once, it stops before it
/// starts; told to after the first ask, it stops at the next.
test "a cancelled search stops" {
  let e = flat_ellipse(10.0, 10.0)
  let ring : @geom.EllipseTarget = Circle(
    center=@values.vec3_zero,
    axis=up,
    radius=20.0,
  )
  let stops = (x : @geom.EllipseTarget, cancelled : () -> Bool) => {
    try @geom.ellipse_closest_over(e, 0.0, 2.0 * pi, x, cancelled) catch {
      EllipseCancelled => true
    } noraise {
      _ => false
    }
  }
  assert_true(stops(ring, () => true))
  let mut asks = 0
  assert_true(
    stops(ring, () => {
      asks += 1
      asks > 1
    }),
  )
  assert_eq(asks, 2, msg="stopped at the first ask inside the loop")
  // A closed form never asks.
  assert_false(stops(Point(@values.vec3(30.0, 0.0, 0.0)), () => true))
}

///|
/// New: what `arc` and `in_plane` refuse, and hostile numbers (no panic, no answer).
test "an ellipse measured with hostile numbers has no closest point" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let arc = @geom.EllipseTarget::arc
  assert_eq(
    arc(o, up, v(2.0, 0.0, 5.0), 3.0, 1.0),
    Some(Arc(center=o, axis=up, start=@values.vec3_x, radius=3.0, angle=1.0)),
  )
  assert_eq(arc(o, up, v(0.0, 0.0, 5.0), 3.0, 1.0), None)
  assert_eq(arc(o, up, @values.vec3_x, -1.0, 1.0), None)
  assert_eq(arc(o, up, @values.vec3_x, 3.0, 7.0), None)
  assert_eq(arc(o, up, @values.vec3_x, 3.0, nan), None)
  assert_eq(@geom.Ellipse::in_plane(o, o, up, 1.0), None)
  assert_eq(@geom.Ellipse::in_plane(o, v(0.0, 0.0, 2.0), up, 1.0), None)
  assert_eq(
    @geom.Ellipse::in_plane(o, v(5.0, 0.0, 0.0), up, 3.0),
    Some(flat_ellipse(5.0, 3.0)),
  )
  let e = flat_ellipse(5.0, 3.0)
  let bad = [nan, inf, -inf, @double.max_value]
  for x in bad {
    let p = v(x, 0.0, 0.0)
    for
      t in (
        [Point(p), Segment(o, p), Ellipse({ ..e, u: p, })] :
        Array[@geom.EllipseTarget]) {
      match @geom.ellipse_closest(e, t) {
        Some(c) => assert_true(c.distance.is_finite())
        None => ()
      }
    }
    assert_eq(
      @geom.ellipse_closest_over(e, 0.0, x, Point(o), () => false) is Some(_),
      x == @double.max_value,
    )
  }
  assert_eq(
    @geom.ellipse_closest_over(e, 1.0, 0.0, Point(o), () => false),
    None,
  )
  // Shrunk to its centre, or flattened to a segment.
  let dot = flat_ellipse(0.0, 0.0)
  assert_eq(dot.nearest(v(3.0, 4.0, 0.0)), o)
  let line = flat_ellipse(5.0, 0.0)
  assert_eq(line.nearest(v(9.0, 4.0, 0.0)), v(5.0, 0.0, 0.0))
  let c = @geom.ellipse_closest(line, Point(v(2.0, 4.0, 0.0))).unwrap()
  assert_true((c.distance - 4.0).abs() < 1.0e-9)
}
