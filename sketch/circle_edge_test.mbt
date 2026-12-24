// Distances to the edges of circles and arcs, from
// `crates/sketch/src/circle_edge_tests.rs` and `line_circle_tests.rs`. Left out
// with what they need: drawing frames, saving, picking
// by a click, and continuation between values.

///|
/// A circle with its radius dimensioned, its centre fixed when `fixed`: the
/// circle and its centre point.
fn sized_circle(
  sk : @sketch.Sketch,
  centre : @values.Vec2,
  r : Double,
  fixed : Bool,
) -> (Int32, Int32) raise {
  let c = sk.add_circle(centre, r)
  let ci = sk.curves[c].kind.point_ids()[0]
  sk.add_constraint(Radius(c~, value=r)) |> ignore
  if fixed {
    sk.add_constraint(Fix(p=ci)) |> ignore
  }
  (c, ci)
}

///|
/// A fixed circle of radius 5 at (20, 15) and a free point.
fn circle_and_free_point(
  p : @values.Vec2,
) -> (@sketch.Sketch, Int32, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let (c, ci) = sized_circle(sk, v(20.0, 15.0), 5.0, true)
  let p = sk.add_point(p)
  (sk, c, ci, p)
}

///|
/// The same with the point kept level with the centre.
fn circle_and_point(p : @values.Vec2) -> (@sketch.Sketch, Int32, Int32) raise {
  let (sk, c, ci, p) = circle_and_free_point(p)
  sk.add_constraint(HorizontalPoints(p=ci, q=p)) |> ignore
  (sk, c, p)
}

///|
/// A fixed circle at the origin and a free one level with it at `x`: both
/// circles and the free centre.
fn two_circles(
  ra : Double,
  x : Double,
  rb : Double,
) -> (@sketch.Sketch, Int32, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let (a, ca) = sized_circle(sk, v(0.0, 0.0), ra, true)
  let (b, cb) = sized_circle(sk, v(x, 0.0), rb, false)
  sk.add_constraint(HorizontalPoints(p=ca, q=cb)) |> ignore
  (sk, a, b, cb)
}

///|
/// A fixed line along x and a circle over it: the line, circle and centre.
fn line_and_circle(
  centre : @values.Vec2,
  r : Double,
) -> (@sketch.Sketch, Int32, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(40.0, 0.0))
  let (a, b) = ends(sk, l)
  hold_all(sk, [Fix(p=a), Fix(p=b)]) |> ignore
  let (c, ci) = sized_circle(sk, centre, r, false)
  (sk, l, c, ci)
}

///|
/// Add a dimension; its index.
fn dimension(sk : @sketch.Sketch, kind : @sketch.ConstraintKind) -> Int32 raise {
  sk.add_constraint(kind) |> ignore
  sk.constraints.length() - 1
}

///|
fn measured(sk : @sketch.Sketch, k : Int32) -> Double raise {
  sk
  .measure(sk.constraints[k].kind)
  .unwrap_or_error(Failure("constraint \{k} is no dimension"))
}

///|
/// Give the dimension a value and solve.
fn drive(
  sk : @sketch.Sketch,
  k : Int32,
  value : Double,
) -> @sketch.SolveReport raise {
  sk.constraints[k].set_value(value)
  solved(sk, what="value \{value}")
}

///|
test "a point to circle distance places the point its gap from the edge" {
  let (sk, c, p) = circle_and_point(v(32.0, 15.0))
  let k = dimension(
    sk,
    PointCircleDistance(
      p~,
      c~,
      value=7.0,
      inside=false,
      far=false,
      axis=Aligned,
    ),
  )
  near(measured(sk, k), 7.0, 1.0e-9)
  solved(sk) |> ignore
  assert_eq(drive(sk, k, 3.0).dof, 0)
  near2(at(sk, p), v(28.0, 15.0), 1.0e-7)
  near(measured(sk, k), 3.0, 1.0e-7)
  drive(sk, k, 0.0) |> ignore
  near2(at(sk, p), v(25.0, 15.0), 1.0e-7)
}

///|
test "a point inside the circle measures how far within the edge it lies" {
  let (sk, c, p) = circle_and_point(v(22.0, 15.0))
  let k = dimension(
    sk,
    PointCircleDistance(p~, c~, value=3.0, inside=true, far=false, axis=Aligned),
  )
  near(measured(sk, k), 3.0, 1.0e-9)
  solved(sk) |> ignore
  drive(sk, k, 1.0) |> ignore
  near2(at(sk, p), v(24.0, 15.0), 1.0e-7)
}

///|
test "two circles apart are placed their gap from each other" {
  let (sk, a, b, cb) = two_circles(5.0, 20.0, 3.0)
  let k = dimension(
    sk,
    CircleCircleDistance(a~, b~, value=12.0, circles=Apart, axis=Aligned),
  )
  near(measured(sk, k), 12.0, 1.0e-9)
  solved(sk) |> ignore
  assert_eq(drive(sk, k, 4.0).dof, 0)
  near2(at(sk, cb), v(12.0, 0.0), 1.0e-7)
  drive(sk, k, 0.0) |> ignore
  near2(at(sk, cb), v(8.0, 0.0), 1.0e-7)
}

///|
test "crossing circles measure how far they overlap" {
  let (sk, a, b, cb) = two_circles(5.0, 6.0, 3.0)
  let k = dimension(
    sk,
    CircleCircleDistance(a~, b~, value=2.0, circles=Crossing, axis=Aligned),
  )
  near(measured(sk, k), 2.0, 1.0e-9)
  drive(sk, k, 1.0) |> ignore
  near2(at(sk, cb), v(7.0, 0.0), 1.0e-7)
}

///|
test "nested circles measure the narrowest gap between them" {
  for swap in [false, true] {
    let (sk, a, b, cb) = two_circles(10.0, 4.0, 3.0)
    let (a, b) = if swap { (b, a) } else { (a, b) }
    let k = dimension(
      sk,
      CircleCircleDistance(a~, b~, value=3.0, circles=Nested, axis=Aligned),
    )
    near(measured(sk, k), 3.0, 1.0e-9)
    drive(sk, k, 1.0) |> ignore
    near2(at(sk, cb), v(6.0, 0.0), 1.0e-7)
  }
}

///|
test "how two circles lie and their gap" {
  let cases : Array[(Double, Double, Double, @sketch.TwoCircles, Double)] = [
    (20.0, 5.0, 3.0, Apart, 12.0),
    (8.0, 5.0, 3.0, Apart, 0.0),
    (6.0, 5.0, 3.0, Crossing, 2.0),
    (4.0, 10.0, 3.0, Nested, 3.0),
    (0.0, 3.0, 10.0, Nested, 7.0),
  ]
  for case in cases {
    let (d, ra, rb, lie, gap) = case
    assert_eq(@sketch.TwoCircles::of(d, ra, rb), lie)
    near(lie.gap(d, ra, rb), gap, 1.0e-12)
    near(lie.centres_apart(gap, ra, rb), d, 1.0e-12)
  }
}

///|
test "arcs are measured to their circles" {
  let sk = @sketch.Sketch::new()
  let p = sk.add_point(v(20.0, 0.0))
  let arc = sk.add_arc(v(20.0, 20.0), v(26.0, 20.0), v(14.0, 20.0))
  let c = sk.add_circle(v(40.0, 20.0), 4.0)
  let l = sk.add_line(v(0.0, 0.0), v(40.0, 0.0))
  let k = dimension(
    sk,
    PointCircleDistance(
      p~,
      c=arc,
      value=14.0,
      inside=false,
      far=false,
      axis=Aligned,
    ),
  )
  let m = dimension(
    sk,
    CircleCircleDistance(a=arc, b=c, value=10.0, circles=Apart, axis=Aligned),
  )
  let n = dimension(
    sk,
    LineCircleDistance(l~, c=arc, value=14.0, inside=false, far=false),
  )
  near(measured(sk, k), 14.0, 1.0e-9)
  near(measured(sk, m), 10.0, 1.0e-9)
  near(measured(sk, n), 14.0, 1.0e-9)
}

///|
test "the dimensions need circles or arcs" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(40.0, 0.0))
  let m = sk.add_line(v(0.0, 10.0), v(40.0, 10.0))
  let c = sk.add_circle(v(20.0, 20.0), 5.0)
  let p = sk.add_point(v(0.0, 30.0))
  refused(
    sk,
    PointCircleDistance(
      p~,
      c=l,
      value=1.0,
      inside=false,
      far=false,
      axis=Aligned,
    ),
  )
  for pair in [(c, c), (c, l), (l, c)] {
    let (a, b) = pair
    refused(
      sk,
      CircleCircleDistance(a~, b~, value=1.0, circles=Apart, axis=Aligned),
    )
  }
  for pair in [(m, l), (c, c), (c, l)] {
    let (l, c) = pair
    refused(sk, LineCircleDistance(l~, c~, value=1.0, inside=false, far=false))
  }
  for value in [-1.0, @double.not_a_number, @double.infinity] {
    refused(
      sk,
      PointCircleDistance(p~, c~, value~, inside=false, far=false, axis=Aligned),
    )
    refused(sk, LineCircleDistance(l~, c~, value~, inside=false, far=false))
  }
}

///|
test "far edges of two circles measure past their centres" {
  let cases : Array[(Bool, Bool, @sketch.TwoCircles, Double)] = [
    (true, true, Overall, 28.0),
    (true, false, FarA, 22.0),
    (false, true, FarB, 18.0),
    (false, false, Apart, 12.0),
  ]
  for case in cases {
    let (far_a, far_b, edges, value) = case
    assert_eq(@sketch.TwoCircles::picked(20.0, 5.0, 3.0, far_a, far_b), edges)
    near(edges.gap(20.0, 5.0, 3.0), value, 1.0e-12)
    near(edges.centres_apart(value, 5.0, 3.0), 20.0, 1.0e-12)
  }
  let (sk, a, b, cb) = two_circles(5.0, 20.0, 3.0)
  let k = dimension(
    sk,
    CircleCircleDistance(a~, b~, value=28.0, circles=Overall, axis=Aligned),
  )
  near(measured(sk, k), 28.0, 1.0e-9)
  assert_eq(drive(sk, k, 30.0).dof, 0)
  near2(at(sk, cb), v(22.0, 0.0), 1.0e-7)
}

///|
test "a far edge dimension reads a distance after the circles nest" {
  for small_first in [true, false] {
    let (sk, a, b, cb) = two_circles(1.0, 12.0, 10.0)
    let k = dimension(
      sk,
      if small_first {
        CircleCircleDistance(a~, b~, value=3.0, circles=FarA, axis=Aligned)
      } else {
        CircleCircleDistance(a=b, b=a, value=3.0, circles=FarB, axis=Aligned)
      },
    )
    near(measured(sk, k), 3.0, 1.0e-9)
    sk.points[cb].pos = v(2.0, 0.0)
    near(measured(sk, k), 7.0, 1.0e-9)
  }
}

///|
/// Centres 20 apart along x and 12 along y, the height dimensioned.
fn two_circles_off_level() -> (@sketch.Sketch, Int32, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let (a, ca) = sized_circle(sk, v(0.0, 0.0), 5.0, true)
  let (b, cb) = sized_circle(sk, v(20.0, 12.0), 3.0, false)
  sk.add_constraint(DistanceY(p=ca, q=cb, value=12.0)) |> ignore
  (sk, a, b, cb)
}

///|
test "a dimension between two circles measures along x or y" {
  let (sk, a, b, _) = two_circles_off_level()
  let cases : Array[(@sketch.TwoCircles, @sketch.LinearAxis, Double)] = [
    (Apart, Horizontal, 12.0),
    (Overall, Horizontal, 28.0),
    (FarA, Horizontal, 22.0),
    (Apart, Vertical, 4.0),
  ]
  for case in cases {
    let (circles, axis, value) = case
    let kind = @sketch.ConstraintKind::CircleCircleDistance(
      a~,
      b~,
      value~,
      circles~,
      axis~,
    )
    near(sk.measure(kind).unwrap(), value, 1.0e-9)
  }
  let back = @sketch.ConstraintKind::CircleCircleDistance(
    a=b,
    b=a,
    value=12.0,
    circles=Apart,
    axis=Horizontal,
  )
  near(sk.measure(back).unwrap(), 12.0, 1.0e-9)
}

///|
test "a horizontal gap between circles moves one along x and keeps its side" {
  let (sk, a, b, cb) = two_circles_off_level()
  let k = dimension(
    sk,
    CircleCircleDistance(a~, b~, value=12.0, circles=Apart, axis=Horizontal),
  )
  solved(sk) |> ignore
  assert_eq(drive(sk, k, 10.0).dof, 0)
  near2(at(sk, cb), v(18.0, 12.0), 1.0e-7)
  drive(sk, k, 2.0) |> ignore
  near2(at(sk, cb), v(10.0, 12.0), 1.0e-7)
}

///|
/// Centres in line across the axis: the solver opens them along it.
test "a dimension along x opens circles whose centres line up" {
  let cases : Array[(@sketch.TwoCircles, Double, Double)] = [
    (Nested, 2.0, 1.0),
    (Crossing, 8.0, 7.0),
  ]
  for case in cases {
    let (circles, from, to) = case
    for start in [0.0, 0.5] {
      let sk = @sketch.Sketch::new()
      let (a, ca) = sized_circle(sk, v(0.0, 0.0), 5.0, true)
      let (b, cb) = sized_circle(sk, v(start, 12.0), 3.0, false)
      sk.add_constraint(DistanceY(p=ca, q=cb, value=12.0)) |> ignore
      let k = dimension(
        sk,
        CircleCircleDistance(
          a~,
          b~,
          value=from - start,
          circles~,
          axis=Horizontal,
        ),
      )
      solved(sk) |> ignore
      assert_eq(drive(sk, k, to).dof, 0)
      near(at(sk, cb).x, 1.0, 1.0e-7)
      near(at(sk, cb).y, 12.0, 1.0e-7)
    }
  }
}

///|
test "a dimension along x between fixed centres changes the free radius" {
  let sk = @sketch.Sketch::new()
  let (a, _) = sized_circle(sk, v(0.0, 0.0), 5.0, true)
  let b = sk.add_circle(v(0.0, 12.0), 3.0)
  let cb = sk.curves[b].kind.point_ids()[0]
  sk.add_constraint(Fix(p=cb)) |> ignore
  let k = dimension(
    sk,
    CircleCircleDistance(a~, b~, value=2.0, circles=Nested, axis=Horizontal),
  )
  solved(sk) |> ignore
  drive(sk, k, 1.0) |> ignore
  near(radius(sk, b), 4.0, 1.0e-7)
  near2(at(sk, cb), v(0.0, 12.0), 1.0e-9)
}

///|
test "a point measures to either edge of a circle aligned or along an axis" {
  let cases : Array[(@values.Vec2, Bool, Bool, @sketch.LinearAxis, Double)] = [
    (v(32.0, 24.0), false, false, Aligned, 10.0),
    (v(32.0, 24.0), false, true, Aligned, 20.0),
    (v(32.0, 24.0), false, false, Horizontal, 7.0),
    (v(32.0, 24.0), false, true, Horizontal, 17.0),
    (v(32.0, 24.0), false, false, Vertical, 4.0),
    (v(32.0, 24.0), false, true, Vertical, 14.0),
    (v(23.0, 40.0), true, false, Horizontal, 2.0),
    (v(23.0, 40.0), false, true, Horizontal, 8.0),
    (v(22.0, 15.0), false, true, Aligned, 7.0),
  ]
  for case in cases {
    let (p, inside, far, axis, value) = case
    let (sk, c, _, p) = circle_and_free_point(p)
    let kind = @sketch.ConstraintKind::PointCircleDistance(
      p~,
      c~,
      value~,
      inside~,
      far~,
      axis~,
    )
    near(sk.measure(kind).unwrap(), value, 1.0e-9)
  }
}

///|
test "a distance to a circle's edge drives the point and keeps its side" {
  let cases : Array[
    (@values.Vec2, Bool, Bool, @sketch.LinearAxis, Double, @values.Vec2),
  ] = [
    (v(32.0, 24.0), false, true, Aligned, 25.0, v(36.0, 27.0)),
    (v(32.0, 24.0), false, false, Horizontal, 3.0, v(28.0, 24.0)),
    (v(32.0, 24.0), false, true, Horizontal, 13.0, v(28.0, 24.0)),
    (v(32.0, 24.0), false, false, Vertical, 3.0, v(32.0, 23.0)),
    (v(8.0, 24.0), false, false, Horizontal, 3.0, v(12.0, 24.0)),
    (v(8.0, 24.0), false, true, Horizontal, 30.0, v(-5.0, 24.0)),
    (v(23.0, 40.0), true, false, Horizontal, 4.0, v(21.0, 40.0)),
    (v(23.0, 40.0), false, true, Horizontal, 6.0, v(21.0, 40.0)),
  ]
  for case in cases {
    let (start, inside, far, axis, value, want) = case
    let (sk, c, _, p) = circle_and_free_point(start)
    let kind = @sketch.ConstraintKind::PointCircleDistance(
      p~,
      c~,
      value=0.0,
      inside~,
      far~,
      axis~,
    )
    let k = dimension(sk, kind.with_value(sk.measure(kind).unwrap()))
    assert_eq(solved(sk).dof, 1)
    near2(at(sk, p), start, 1.0e-9)
    drive(sk, k, value) |> ignore
    near2(at(sk, p), want, 1.0e-6)
  }
}

///|
test "a dimension along x holds and opens a point level with the centre" {
  for case in [(true, false, 4.0), (false, true, 6.0)] {
    let (inside, far, value) = case
    let (sk, c, _, p) = circle_and_free_point(v(20.0, 40.0))
    let k = dimension(
      sk,
      PointCircleDistance(p~, c~, value=5.0, inside~, far~, axis=Horizontal),
    )
    assert_eq(solved(sk).dof, 1)
    drive(sk, k, value) |> ignore
    near2(at(sk, p), v(21.0, 40.0), 1.0e-6)
  }
}

///|
test "a distance to a circle's edge reads a distance after the point crosses it" {
  let (sk, c, _, p) = circle_and_free_point(v(32.0, 15.0))
  for case in [(false, v(23.0, 15.0), 2.0), (true, v(32.0, 15.0), 7.0)] {
    let (inside, to, want) = case
    sk.points[p].pos = to
    let kind = @sketch.ConstraintKind::PointCircleDistance(
      p~,
      c~,
      value=0.0,
      inside~,
      far=false,
      axis=Aligned,
    )
    near(sk.measure(kind).unwrap(), want, 1.0e-9)
  }
}

///|
/// The arc's ends are fixed, so its centre lies at (a, a), and the radius less
/// `a` is 4 when a = 9 − √72.
test "a dimension along x opens an arc's centre level with the point" {
  let sk = @sketch.Sketch::new()
  let arc = sk.add_arc(v(0.0, 0.0), v(5.0, 0.0), v(0.0, 5.0))
  let (a, b) = ends(sk, arc)
  let p = sk.add_point(v(0.0, 10.0))
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Fix(p~),
    PointCircleDistance(
      p~,
      c=arc,
      value=4.0,
      inside=true,
      far=false,
      axis=Horizontal,
    ),
  ])
  |> ignore
  solved(sk) |> ignore
  let want = 9.0 - 72.0.sqrt()
  near2(center(sk, arc), v(want, want), 1.0e-6)
}

///|
test "a line to circle distance places the circle its gap from the line" {
  let (sk, l, c, ci) = line_and_circle(v(20.0, 15.0), 5.0)
  let k = dimension(
    sk,
    LineCircleDistance(l~, c~, value=10.0, inside=false, far=false),
  )
  near(measured(sk, k), 10.0, 1.0e-9)
  solved(sk) |> ignore
  drive(sk, k, 7.0) |> ignore
  near(at(sk, ci).y, 12.0, 1.0e-7)
  near(measured(sk, k), 7.0, 1.0e-7)
  drive(sk, k, 0.0) |> ignore
  near(at(sk, ci).y, 5.0, 1.0e-7)
}

///|
test "a circle below the line stays below it" {
  let (sk, l, c, ci) = line_and_circle(v(20.0, -15.0), 5.0)
  let k = dimension(
    sk,
    LineCircleDistance(l~, c~, value=10.0, inside=false, far=false),
  )
  solved(sk) |> ignore
  drive(sk, k, 3.0) |> ignore
  near(at(sk, ci).y, -8.0, 1.0e-7)
}

///|
test "a line that cuts the circle measures how far its edge reaches past it" {
  let (sk, l, c, ci) = line_and_circle(v(20.0, 3.0), 5.0)
  let k = dimension(
    sk,
    LineCircleDistance(l~, c~, value=2.0, inside=true, far=false),
  )
  near(measured(sk, k), 2.0, 1.0e-9)
  solved(sk) |> ignore
  drive(sk, k, 4.0) |> ignore
  near(at(sk, ci).y, 1.0, 1.0e-7)
}

///|
test "a line to the far edge of a circle places the circle" {
  let (sk, l, c, ci) = line_and_circle(v(20.0, 15.0), 5.0)
  let k = dimension(
    sk,
    LineCircleDistance(l~, c~, value=20.0, inside=false, far=true),
  )
  near(measured(sk, k), 20.0, 1.0e-9)
  drive(sk, k, 30.0) |> ignore
  near(at(sk, ci).y, 25.0, 1.0e-7)
}
