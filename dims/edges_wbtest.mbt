// The tests that read a frame, an axis or a picked edge in
// `crates/sketch/src/circle_edge_tests.rs` (its solver tests are in `sketch`), the
// tests of `cad-geom`'s `sketch.rs` for the helpers copied here, and, last, the port's
// own for what the original leaves to its UI's tests.

///|
/// A circle of radius `r` at `centre`. The original also sets its radius by a dimension
/// and may fix its centre, which nothing here reads.
fn circle(
  sk : @sketch.Sketch,
  centre : @values.Vec2,
  r : Double,
) -> Int32 raise {
  sk.add_circle(centre, r)
}

///|
/// Circles of radius `ra` at the origin and `rb` at `other`.
fn two_circles(
  ra : Double,
  other : @values.Vec2,
  rb : Double,
) -> (@sketch.Sketch, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let a = circle(sk, origin, ra)
  let b = circle(sk, other, rb)
  (sk, a, b)
}

///|
/// A circle of radius 5 at (20, 15) and a point at `at`.
fn circle_and_point(at : @values.Vec2) -> (@sketch.Sketch, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let c = circle(sk, v(20.0, 15.0), 5.0)
  let p = sk.add_point(at)
  (sk, c, p)
}

///|
fn between(
  a : Int32,
  b : Int32,
  circles : @sketch.TwoCircles,
  axis : LinearAxis,
) -> @sketch.ConstraintKind {
  CircleCircleDistance(a~, b~, value=0.0, circles~, axis~)
}

///|
fn to_edge(
  p : Int32,
  c : Int32,
  far : Bool,
  axis : LinearAxis,
) -> @sketch.ConstraintKind {
  PointCircleDistance(p~, c~, value=0.0, inside=false, far~, axis~)
}

///|
test "the dimensions are drawn between the facing edge points" {
  let (sk, c, p) = circle_and_point(v(32.0, 15.0))
  guard! dim_frame(sk, to_edge(p, c, false, Aligned))
    is Some(Linear(p0~, p1~, dir~))
  assert_true(p0.dist(v(25.0, 15.0)) < 1.0e-12)
  assert_true(p1.dist(v(32.0, 15.0)) < 1.0e-12 && dir.dist(ex) < 1.0e-12)
  // Apart: from a's edge towards b to b's edge towards a.
  let (sk, a, b) = two_circles(5.0, v(20.0, 0.0), 3.0)
  guard! dim_frame(sk, between(a, b, Apart, Aligned))
    is Some(Linear(p0~, p1~, ..))
  assert_true(p0.dist(v(5.0, 0.0)) < 1.0e-12 && p1.dist(v(17.0, 0.0)) < 1.0e-12)
  // Nested, either way round: across the narrowest part of the wall, from 7 to 10.
  let (sk, a, b) = two_circles(10.0, v(4.0, 0.0), 3.0)
  for k in [between(a, b, Nested, Aligned), between(b, a, Nested, Aligned)] {
    guard! dim_frame(sk, k) is Some(Linear(p0~, p1~, ..))
    let (lo, hi) = if p0.x < p1.x { (p0, p1) } else { (p1, p0) }
    assert_true(
      lo.dist(v(7.0, 0.0)) < 1.0e-12 && hi.dist(v(10.0, 0.0)) < 1.0e-12,
      msg=show((p0, p1)),
    )
  }
}

///|
/// The frame of `far_edges_of_two_circles_measure_past_their_centres`, once solved.
test "far edges of two circles are drawn past their centres" {
  let (sk, a, b) = two_circles(5.0, v(22.0, 0.0), 3.0)
  guard! dim_frame(sk, between(a, b, Overall, Aligned))
    is Some(Linear(p0~, p1~, ..))
  assert_true(p0.dist(v(-5.0, 0.0)) < 1.0e-7 && p1.dist(v(25.0, 0.0)) < 1.0e-7)
}

///|
/// The frame of `a_line_to_the_far_edge_of_a_circle_places_the_circle`
/// (`line_circle_tests.rs`), once solved; and to the near edge.
test "a line to either edge of a circle is drawn along its normal" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(40.0, 0.0))
  let c = circle(sk, v(20.0, 25.0), 5.0)
  for ask in [(true, 30.0), (false, 20.0)] {
    let (far, y) = ask
    let k = @sketch.ConstraintKind::LineCircleDistance(
      l~,
      c~,
      value=y,
      inside=false,
      far~,
    )
    guard! dim_frame(sk, k) is Some(Linear(p0~, p1~, ..))
    assert_true(p0.y.abs() < 1.0e-7 && (p1.y - y).abs() < 1.0e-7)
    assert_true(dim_reach(sk, k) is (Some(_), None))
  }
}

///|
test "a click on the half facing away is the far side" {
  let (sk, a, b) = two_circles(5.0, v(20.0, 0.0), 3.0)
  assert_true(picked_far_side(sk, a, b, v(-5.0, 0.0)))
  assert_true(!picked_far_side(sk, a, b, v(5.0, 0.0)))
  assert_true(picked_far_side(sk, b, a, v(23.0, 0.0)))
  assert_true(!picked_far_side(sk, b, a, v(17.0, 0.0)))
  // A click on the side, square to the other circle, or a hair past it, keeps the near
  // edge.
  assert_true(!picked_far_side(sk, a, b, v(0.0, -5.0)))
  assert_true(!picked_far_side(sk, a, b, v(-0.1, -5.0)))
  // Not for the same circle twice, nor between concentric ones.
  assert_true(!picked_far_side(sk, a, a, v(-5.0, 0.0)))
  let (sk, a, b) = two_circles(5.0, origin, 8.0)
  assert_true(!picked_far_side(sk, a, b, v(-5.0, 0.0)))
  // From a line along x, the far side of a circle above it is its upper half.
  let l = sk.add_line(v(-20.0, -10.0), v(20.0, -10.0))
  assert_true(picked_far_side(sk, a, l, v(0.0, 5.0)))
  assert_true(!picked_far_side(sk, a, l, v(0.0, -5.0)))
}

///|
/// Centres 20 apart along x and 12 along y, radii 5 and 3: the near edges are 12 apart
/// along x and 4 along y, the far edges 28 along x.
test "a dimension between two circles measures along x or y" {
  let (sk, a, b) = two_circles(5.0, v(20.0, 12.0), 3.0)
  let cases : Array[
    (@sketch.TwoCircles, LinearAxis, Double, @values.Vec2, @values.Vec2),
  ] = [
    (Apart, Horizontal, 12.0, v(5.0, 0.0), v(17.0, 12.0)),
    (Overall, Horizontal, 28.0, v(-5.0, 0.0), v(23.0, 12.0)),
    (FarA, Horizontal, 22.0, v(-5.0, 0.0), v(17.0, 12.0)),
    (Apart, Vertical, 4.0, v(0.0, 5.0), v(20.0, 9.0)),
  ]
  for case in cases {
    let (circles, axis, value, p0, p1) = case
    let k = between(a, b, circles, axis)
    guard! sk.measure(k) is Some(measured)
    assert_true((measured - value).abs() < 1.0e-9, msg=show(case))
    guard! dim_frame(sk, k) is Some(Linear(p0=q0, p1=q1, dir~))
    assert_true(
      q0.dist(p0) < 1.0e-12 && q1.dist(p1) < 1.0e-12,
      msg=show((case, q0, q1)),
    )
    assert_true(axis.dir() is Some(d) && dir.dist(d) < 1.0e-12, msg=show(dir))
  }
  // Measured from the second circle, the dimension runs the other way along x.
  let k = between(b, a, Apart, Horizontal)
  assert_true(sk.measure(k) is Some(m) && (m - 12.0).abs() < 1.0e-9)
  guard! dim_frame(sk, k) is Some(Linear(dir~, ..))
  assert_true(dir.dist(-ex) < 1.0e-12, msg=show(dir))
}

///|
/// The text of a dimension between two circles chooses its axis as for two points, with the
/// circles' reach along the line through their centres (the centres and the measured edges)
/// for the points: across from it aligned, pulled past an end up or down horizontal,
/// sideways vertical. Centres (0, 0) and (20, 12), radii 5 and 3.
test "where the text is chooses the axis of a dimension between circles" {
  let (sk, a, b) = two_circles(5.0, v(20.0, 12.0), 3.0)
  let gap = between(a, b, Apart, Aligned)
  let overall = between(a, b, Overall, Aligned)
  let cases : Array[(@values.Vec2, LinearAxis, LinearAxis)] = [
    (v(4.0, 16.0), Aligned, Aligned),
    (v(30.0, 30.0), Horizontal, Horizontal),
    (v(40.0, 10.0), Vertical, Vertical),
    (v(-10.0, -12.0), Horizontal, Horizontal),
    (v(-12.0, -1.0), Vertical, Vertical),
    // Past the second centre but across from its far edge: only the overall extent
    // reaches.
    (v(22.0, 16.0), Horizontal, Aligned),
  ]
  for case in cases {
    let (at, near, far) = case
    assert_eq(circles_axis(sk, gap, at), near, msg=show(at))
    assert_eq(circles_axis(sk, overall, at), far, msg=show(at))
  }
}

///|
/// The point (32, 24) is 12 right of the centre, 9 above it and 15 from it, the radius 5: 10
/// or 20 aligned, 7 or 17 along x, 4 or 14 along y, between the edge point and the point.
/// From (23, 40), 3 right of the centre, the circle's rightmost point is 2 past the point
/// and its leftmost one 8 before it. From (22, 15), inside, the edge across the centre is 7
/// away.
test "a point measures to either edge of a circle aligned or along an axis" {
  let cases : Array[
    (@values.Vec2, Bool, Bool, LinearAxis, Double, @values.Vec2),
  ] = [
    (v(32.0, 24.0), false, false, Aligned, 10.0, v(24.0, 18.0)),
    (v(32.0, 24.0), false, true, Aligned, 20.0, v(16.0, 12.0)),
    (v(32.0, 24.0), false, false, Horizontal, 7.0, v(25.0, 15.0)),
    (v(32.0, 24.0), false, true, Horizontal, 17.0, v(15.0, 15.0)),
    (v(32.0, 24.0), false, false, Vertical, 4.0, v(20.0, 20.0)),
    (v(32.0, 24.0), false, true, Vertical, 14.0, v(20.0, 10.0)),
    (v(23.0, 40.0), true, false, Horizontal, 2.0, v(25.0, 15.0)),
    (v(23.0, 40.0), false, true, Horizontal, 8.0, v(15.0, 15.0)),
    (v(22.0, 15.0), false, true, Aligned, 7.0, v(15.0, 15.0)),
  ]
  for case in cases {
    let (at, inside, far, axis, value, edge) = case
    let msg = show(case)
    let (sk, c, p) = circle_and_point(at)
    let k = @sketch.ConstraintKind::PointCircleDistance(
      p~,
      c~,
      value~,
      inside~,
      far~,
      axis~,
    )
    assert_true(sk.measure(k) is Some(m) && (m - value).abs() < 1.0e-9, msg~)
    guard! dim_frame(sk, k) is Some(Linear(p0~, p1~, dir~))
    assert_true(p0.dist(edge) < 1.0e-9 && p1.dist(at) < 1.0e-12, msg~)
    assert_true(((p1 - p0).dot(dir).abs() - value).abs() < 1.0e-9, msg~)
    // Told its side again, it has the side it was given; a far edge's is left alone.
    let other = @sketch.ConstraintKind::PointCircleDistance(
      p~,
      c~,
      value~,
      inside=!inside,
      far~,
      axis~,
    )
    assert_eq(settle_point_side(sk, other), if far { other } else { k }, msg~)
  }
}

///|
/// Across from the two aligned, pulled past an end up or down horizontal, sideways vertical.
/// The centre is (20, 15), the point (40, 27), the radius 5; the far edge takes the reach
/// past the centre.
test "where the text is chooses the axis of a dimension from a point to a circle" {
  let (sk, c, p) = circle_and_point(v(40.0, 27.0))
  let cases : Array[(@values.Vec2, LinearAxis, LinearAxis)] = [
    (v(24.0, 31.0), Aligned, Aligned),
    (v(50.0, 45.0), Horizontal, Horizontal),
    (v(60.0, 25.0), Vertical, Vertical),
    (v(10.0, 0.0), Horizontal, Horizontal),
    (v(19.0, 11.0), Horizontal, Aligned),
  ]
  for case in cases {
    let (at, near, far) = case
    assert_eq(
      circles_axis(sk, to_edge(p, c, false, Aligned), at),
      near,
      msg=show(at),
    )
    assert_eq(
      circles_axis(sk, to_edge(p, c, true, Aligned), at),
      far,
      msg=show(at),
    )
  }
}

///|
test "a click picks a circle's edge for a dimension from a point" {
  let (sk, c, p) = circle_and_point(v(17.0, 40.0))
  let far = (curve : Int32, at : @values.Vec2, axis : LinearAxis) => {
    picked_far_edge_from_point(sk, curve, p, at, axis)
  }
  assert_true(far(c, v(20.0, 10.0), Aligned))
  assert_true(!far(c, v(25.0, 15.0), Aligned))
  assert_true(far(c, v(25.0, 15.0), Horizontal))
  assert_true(!far(c, v(15.0, 15.0), Horizontal))
  let l = sk.add_line(v(0.0, 0.0), v(40.0, 0.0))
  assert_true(!far(l, v(20.0, 0.0), Aligned))
}

///|
/// `cad-geom`: along the 10 long segment from (0, 0) to (0, 10), a point is beside it from
/// y = -1 to y = 11 (a tenth of its length past each end), whatever its x; past that it is
/// past the end it is nearer. Coinciding ends have no beside and no past.
test "a point beside a segment or past one of its ends" {
  let a = v(0.0, 0.0)
  let b = v(0.0, 10.0)
  for y in [-1.0, 0.0, 5.0, 10.0, 11.0] {
    assert_eq(
      end_passed(a, b, v(-30.0, y)),
      None,
      msg="beside at y = \{show(y)}",
    )
  }
  assert_eq(end_passed(a, b, v(3.0, -1.5)), Some(a))
  assert_eq(end_passed(a, b, v(-3.0, 11.5)), Some(b))
  assert_eq(end_passed(a, a, v(0.0, 50.0)), None)
}

///|
/// `cad-geom`.
test "the far half of a circle from a line" {
  let a = v(-20.0, -10.0)
  let b = v(20.0, -10.0)
  let far = (at : @values.Vec2) => far_half_from_line(origin, 5.0, a, b, at)
  assert_true(far(v(0.0, 5.0)))
  assert_true(!far(v(0.0, -5.0)))
  assert_true(!far(v(5.0, 0.0)))
  assert_true(!far(v(5.0, 0.1)))
  assert_true(
    !far_half_from_line(origin, 5.0, v(-1.0, 0.0), v(1.0, 0.0), v(0.0, 5.0)),
  )
  assert_true(!far_half_from_line(origin, 5.0, a, a, v(0.0, 5.0)))
}

///|
/// `cad-geom`: far from the origin the side is told by the circle's own size.
test "the far half does not depend on where the sketch is" {
  for x in [0.0, 1.0e6] {
    let a = v(x - 10.0, 0.0)
    let b = v(x + 10.0, 0.0)
    assert_true(far_half_from_line(v(x, 0.0005), 1.0, a, b, v(x, 1.0005)))
  }
}

///|
/// `cad-geom`: circles of radius 5 at the origin and 3 at (20, 0). Concentric circles, and
/// one inside the other, have no far half.
test "the far half of a circle from another" {
  let p = v(20.0, 0.0)
  assert_true(far_half_from_circle(origin, 5.0, p, 3.0, v(-5.0, 0.0)))
  assert_true(!far_half_from_circle(origin, 5.0, p, 3.0, v(5.0, 0.0)))
  assert_true(far_half_from_circle(p, 3.0, origin, 5.0, v(23.0, 0.0)))
  assert_true(!far_half_from_circle(origin, 5.0, p, 3.0, v(0.0, -5.0)))
  assert_true(!far_half_from_circle(origin, 5.0, origin, 8.0, v(-5.0, 0.0)))
  assert_true(
    !far_half_from_circle(origin, 1.0, v(2.0, 0.0), 10.0, v(-1.0, 0.0)),
  )
}

///|
/// `cad-geom`.
test "how far apart two points are along an axis" {
  let a = v(1.0, 2.0)
  let b = v(4.0, 6.0)
  let ey = @values.vec2_y
  let (d, u) = apart_along(a, b, None)
  assert_true(
    (d - 5.0).abs() < 1.0e-12 &&
    (u.x - 0.6).abs() < 1.0e-15 &&
    (u.y - 0.8).abs() < 1.0e-15,
  )
  assert_eq(apart_along(a, b, Some(ex)), (3.0, ex))
  assert_eq(apart_along(a, b, Some(ey)), (4.0, ey))
  assert_eq(apart_along(b, a, Some(ex)), (3.0, -ex))
  assert_eq(apart_along(a, v(1.0, 9.0), Some(ex)), (0.0, ex))
  assert_eq(apart_along(a, a, None), (0.0, ex))
}

///|
/// `cad-geom`: a circle at (0, 0), the other at (4, 20).
test "the side of a click along an axis picks the far edge" {
  let a = v(0.0, 0.0)
  let b = v(4.0, 20.0)
  assert_eq(far_side_along(a, b, v(5.0, 0.0), ex), Some(false))
  assert_eq(far_side_along(a, b, v(-5.0, 0.0), ex), Some(true))
  // Seen from the other circle, the first lies to the left: its rightmost point is far.
  assert_eq(far_side_along(b, a, v(7.0, 20.0), ex), Some(true))
  assert_eq(far_side_along(b, a, v(1.0, 20.0), ex), Some(false))
  // Along y the other lies above.
  assert_eq(far_side_along(a, b, v(0.0, -5.0), @values.vec2_y), Some(true))
  // Centres one above the other, or a click straight above the centre: no side along x.
  assert_eq(far_side_along(a, v(0.0, 20.0), v(5.0, 0.0), ex), None)
  assert_eq(far_side_along(a, b, v(0.0, 5.0), ex), None)
}

///|
/// `cad-geom`: a circle of radius 5 at (3, 20) from the point (0, 0).
test "the side of a click picks a circle's edge from a point" {
  let far = (x : Double, y : Double, dir : @values.Vec2?) => {
    far_edge_from_point(v(3.0, 20.0), 5.0, origin, v(x, y), dir)
  }
  let along_x = Some(ex)
  let along_y = Some(@values.vec2_y)
  assert_true(!far(3.0, 15.0, None) && far(3.0, 25.0, None))
  assert_true(!far(-2.0, 20.0, along_x) && far(8.0, 20.0, along_x))
  assert_true(!far(-1.0, 23.0, along_x) && far(7.0, 17.0, along_x))
  assert_true(!far(3.0, 15.0, along_y) && far(3.0, 25.0, along_y))
  assert_true(far(3.0, 25.0, along_x) && !far(3.0, 15.0, along_x))
}

///|
/// `cad-geom`, the edge points of `the_distance_from_a_point_to_either_edge_of_a_circle`:
/// from (12, 0) to (5, 0) and (−5, 0); along y, level with the centre, to the highest and
/// the lowest.
test "the edge points of a circle from a point" {
  let edge = (far : Bool, dir : @values.Vec2?) => {
    circle_edge_from_point(origin, 5.0, v(12.0, 0.0), far, dir).0
  }
  assert_eq(edge(false, None), v(5.0, 0.0))
  assert_eq(edge(true, None), v(-5.0, 0.0))
  assert_eq(edge(false, Some(@values.vec2_y)), v(0.0, 5.0))
  assert_eq(edge(true, Some(@values.vec2_y)), v(0.0, -5.0))
}

///|
/// `cad-geom`.
test "a circle's far edge from a point inside or level with it" {
  let far = (p : @values.Vec2, at : @values.Vec2, dir : @values.Vec2?) => {
    far_edge_from_point(origin, 5.0, p, at, dir)
  }
  let left = v(-5.0, 0.0)
  let right = v(5.0, 0.0)
  let inside = v(2.0, 0.0)
  assert_true(far(inside, left, None) && !far(inside, right, None))
  assert_true(!far(origin, left, None) && !far(origin, right, None))
  let below = v(0.0, -20.0)
  assert_true(far(below, left, Some(ex)) && !far(below, right, Some(ex)))
}

///|
/// `cad-geom`.
test "the reach of points along a direction" {
  let points = [v(3.0, 0.0), v(-2.0, 5.0), v(7.0, 1.0), v(-2.0, -4.0)]
  assert_eq(extent_along(points, ex), Some((v(-2.0, 5.0), v(7.0, 1.0))))
  assert_eq(
    extent_along(points, @values.vec2_y),
    Some((v(-2.0, -4.0), v(-2.0, 5.0))),
  )
  assert_eq(extent_along([], ex), None)
}

///|
/// The port's own, by the rule `linear_axis` states, for the points (0, 0) and (20, 10).
test "where the text is chooses the axis of a dimension between points" {
  let a = v(0.0, 0.0)
  let b = v(20.0, 10.0)
  let cases : Array[(@values.Vec2, LinearAxis)] = [
    (v(5.0, 20.0), Aligned),
    (v(22.0, 30.0), Horizontal),
    (v(40.0, 12.0), Vertical),
    (v(-2.0, -20.0), Horizontal),
    (v(-20.0, -2.0), Vertical),
    (v(nan, 0.0), Aligned),
  ]
  for case in cases {
    let (at, axis) = case
    assert_eq(linear_axis(a, b, at), axis, msg=show(at))
  }
  // Two that line up with an axis, or coincide, keep the distance between them.
  assert_eq(linear_axis(a, v(20.0, 0.0), v(40.0, 30.0)), Aligned)
  assert_eq(linear_axis(a, a, v(40.0, 30.0)), Aligned)
  assert_true(is_aligned(Aligned) && !is_aligned(Vertical))
  assert_eq(quarter_turned(Horizontal), Vertical)
  assert_eq(quarter_turned(Vertical), Horizontal)
  assert_eq(quarter_turned(Aligned), Aligned)
}

///|
/// The port's own: `decode_text` is the inverse of `encode_text` for every kind.
test "a stored text place decodes to where it was" {
  let at = v(7.0, 30.0)
  let half_axis = HalfAxis(center=v(1.0, 2.0), dir=@values.vec2_y, len=8.0)
  for f in each_kind() + [half_axis] {
    assert_true(close(decode_text(f, encode_text(f, at)), at), msg=show(f))
    assert_true(
      close(dim_layout(f, Some(encode_text(f, at)), 0.1, origin).text, at),
      msg=show(f),
    )
  }
}

///|
/// The port's own: a circle and an arc have an arc's frames, a line none; hostile indices
/// have none either.
test "arc dimensions of circles, arcs and nothing" {
  let sk = @sketch.Sketch::new()
  let c = circle(sk, v(1.0, 2.0), 5.0)
  let arc = sk.add_arc(origin, v(10.0, 0.0), v(0.0, 10.0))
  let l = sk.add_line(v(0.0, 0.0), v(5.0, 0.0))
  assert_eq(
    dim_frame(sk, ArcLength(c~, value=1.0)),
    Some(ArcLength(center=v(1.0, 2.0), radius=5.0, start=0.0, sweep=TAU)),
  )
  guard! dim_frame(sk, ArcSweep(c=arc, value=1.0))
    is Some(Angular(vertex~, d0~, sweep~))
  assert_true(
    close(vertex, origin) &&
    close(d0, ex) &&
    (sweep - FRAC_PI_2).abs() < 1.0e-12,
  )
  assert_eq(dim_frame(sk, ArcLength(c=l, value=1.0)), None)
  for i in [-1, 99, @int.MAX_VALUE, @int.MIN_VALUE] {
    let kinds : Array[@sketch.ConstraintKind] = [
      ArcLength(c=i, value=1.0),
      Radius(c=i, value=1.0),
      Length(l=i, value=1.0),
      Distance(p=i, q=0, value=1.0),
      Angle(a=l, b=i, value=1.0, flip=false),
      PointLineDistance(p=0, l=i, value=1.0),
      between(c, i, Apart, Horizontal),
    ]
    for k in kinds {
      assert_eq(dim_frame(sk, k), None, msg=show(k))
      ignore(dim_reach(sk, k))
      assert_eq(circles_axis(sk, k, origin), Aligned)
      assert_eq(settle_point_side(sk, k), k)
    }
    assert_true(!picked_far_side(sk, c, i, origin))
    assert_true(!picked_far_side_along(sk, i, c, origin, Vertical))
  }
}

///|
/// The port's own: along x the click's side of the centre decides, and where it cannot be
/// told the half facing away does.
test "a click picks the far side along an axis" {
  let (sk, a, b) = two_circles(5.0, v(4.0, 20.0), 3.0)
  assert_true(picked_far_side_along(sk, a, b, v(-5.0, 0.0), Horizontal))
  assert_true(!picked_far_side_along(sk, a, b, v(5.0, 0.0), Horizontal))
  assert_true(picked_far_side_along(sk, a, b, v(0.0, -5.0), Horizontal))
  assert_true(!picked_far_side_along(sk, a, b, v(-5.0, 0.0), Aligned))
}

///|
/// The port's own: two joined lines' three points share their centre; a lone point, and
/// the origin (point 0 of every sketch), are their own.
test "each point knows the centre of its chain" {
  let sk = @sketch.Sketch::new()
  sk.add_line(v(0.0, 0.0), v(4.0, 0.0)) |> ignore
  sk.add_line(v(4.0, 0.0), v(4.0, 6.0), a=2) |> ignore
  sk.add_point(v(50.0, 50.0)) |> ignore
  let want = v(8.0 / 3.0, 2.0)
  let centres = chain_centres(sk)
  assert_eq(centres.length(), 5)
  assert_eq(centres[0], origin)
  assert_true(centres[1:4].iter().all(c => close(c, want)), msg=show(centres))
  assert_eq(centres[4], v(50.0, 50.0))
  assert_eq(chain_centres(@sketch.Sketch::new()), [origin])
}

///|
/// The port's own, by the rules `extension_start` and `clear_start` state.
test "a leader starts a gap clear of the lines it runs along" {
  let u = ex
  assert_eq(extension_start(origin, v(10.0, 0.0), 1.0), v(1.0, 0.0))
  assert_eq(extension_start(origin, v(0.5, 0.0), 1.0), v(0.5, 0.0))
  assert_eq(extension_start(origin, origin, 1.0), origin)
  // Nothing near, and a leader that ends before its point.
  let far_off : Array[@values.Seg2] = [Line(a=v(0.0, 50.0), b=v(9.0, 50.0))]
  assert_eq(clear_start(origin, u, 20.0, far_off, 1.0), v(1.0, 0.0))
  assert_eq(clear_start(origin, u, -3.0, [], 1.0), v(1.0, 0.0))
  // Along a line 5 long: a gap past its end.
  let run : Array[@values.Seg2] = [Line(a=v(5.0, 0.0), b=origin)]
  let start = clear_start(origin, u, 20.0, run, 1.0)
  assert_true(start.dist(v(6.0, 0.0)) < 1.0e-5, msg=show(start))
  // Along one longer than itself it is never clear: it starts where it ends.
  assert_eq(clear_start(origin, u, 3.0, run, 1.0), v(3.0, 0.0))
}

///|
/// The port's own: a quarter turn taken back.
test "a segment turned back by its view's turn" {
  let l = turned_back(Line(a=v(0.0, 1.0), b=v(-2.0, 0.0)), 1.0, 0.0)
  assert_eq(l, Line(a=v(1.0, 0.0), b=v(0.0, 2.0)))
  guard! turned_back(
      Arc(center=v(0.0, 1.0), radius=2.0, start=FRAC_PI_2, sweep=1.0),
      1.0,
      0.0,
    )
    is Arc(center~, radius~, start~, sweep~)
  assert_true(close(center, v(1.0, 0.0)) && radius == 2.0 && sweep == 1.0)
  assert_true(start.abs() < 1.0e-12)
}
