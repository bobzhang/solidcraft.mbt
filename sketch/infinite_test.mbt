// Where an infinite line's points sit along it is no freedom, from
// `crates/sketch/src/tests.rs` and `degenerate_line_tests.rs`.

///|
/// An infinite construction line: its points and itself.
fn infinite(
  sk : @sketch.Sketch,
  a : @values.Vec2,
  b : @values.Vec2,
) -> (Int32, Int32, Int32) raise {
  let p = sk.add_point(a)
  let q = sk.add_point(b)
  let l = sk.add_line_pts(p, q)
  sk.curves[l].infinite = true
  sk.curves[l].construction = true
  (p, q, l)
}

///|
test "an infinite line's points sliding along it are no freedom" {
  // Vertical, through the origin.
  let sk = @sketch.Sketch::new()
  let (p, q, l) = infinite(sk, v(0.0, 20.65), v(0.0, -20.0))
  hold_all(sk, [Vertical(l~), PointOnCurve(p=0, c=l)]) |> ignore
  let rep = solved(sk)
  assert_eq((rep.shown_dof(), rep.dof, rep.sliding), (0, 2, 2))
  assert_true(rep.curve_determined[l])
  assert_false(rep.point_determined[p] || rep.point_determined[q])
  // Free, then vertical only.
  let sk = @sketch.Sketch::new()
  let (_, _, l) = infinite(sk, v(3.0, -10.0), v(4.0, 10.0))
  assert_eq(sk.solve().shown_dof(), 2)
  sk.add_constraint(Vertical(l~)) |> ignore
  let rep = sk.solve()
  assert_eq((rep.shown_dof(), rep.dof), (1, 3))
  assert_false(rep.curve_determined[l])
  // A segment.
  let sk = @sketch.Sketch::new()
  sk.add_line(v(3.0, -10.0), v(4.0, 10.0)) |> ignore
  assert_eq(sk.solve().shown_dof(), 4)
  // A slanted line through the origin at a fixed angle.
  let sk = @sketch.Sketch::new()
  let (_, _, l) = infinite(sk, v(-3.0, -5.196), v(3.0, 5.196))
  hold_all(sk, [LineAngle(l~, value=deg(60.0)), PointOnCurve(p=0, c=l)])
  |> ignore
  let rep = solved(sk)
  assert_eq(rep.shown_dof(), 0)
  assert_true(rep.curve_determined[l])
  // A distance from one of its points to a free point keeps that point's slide.
  let sk = @sketch.Sketch::new()
  let (p, _, l) = infinite(sk, v(0.0, 5.0), v(0.0, -5.0))
  let free = sk.add_point(v(7.0, 9.0))
  hold_all(sk, [
    Vertical(l~),
    PointOnCurve(p=0, c=l),
    Distance(p~, q=free, value=10.0),
  ])
  |> ignore
  let rep = sk.solve()
  assert_eq((rep.shown_dof(), rep.sliding), (2, 1))
}

///|
test "a slanted infinite line fixed by angle and offset shows no freedom wherever its points sit" {
  for degrees in [7.0, 23.0, 45.0, 60.0, 89.5, 133.0] {
    for offset in [0.5, 20.0, 200.0] {
      for spread in [0.7, 3.0, 40.0] {
        let what = "\{degrees} deg, offset \{offset}, spread \{spread}"
        let d = from_angle(deg(degrees))
        let foot = perp(d).scale(offset)
        let sk = @sketch.Sketch::new()
        let (_, _, l) = infinite(
          sk,
          foot + d.scale(spread),
          foot - d.scale(2.3 * spread),
        )
        hold_all(sk, [
          LineAngle(l~, value=deg(degrees)),
          PointLineDistance(p=0, l~, value=offset),
        ])
        |> ignore
        let rep = solved(sk, what~)
        assert_eq(rep.shown_dof(), 0, msg=what)
        assert_true(rep.curve_determined[l], msg=what)
      }
    }
  }
}

///|
test "freedoms that are not a slide along an infinite line stay" {
  let sk = @sketch.Sketch::new()
  let (_, _, l) = infinite(sk, v(1.0, 2.0), v(9.0, 7.0))
  let (_, _, m) = infinite(sk, v(-3.0, 8.0), v(5.0, 13.0))
  sk.add_constraint(Parallel(a=l, b=m)) |> ignore
  assert_eq(sk.solve().shown_dof(), 3)
  let sk = @sketch.Sketch::new()
  let (p, _, _) = infinite(sk, v(1.0, 2.0), v(9.0, 7.0))
  let x = sk.add_point(v(4.0, 12.0))
  sk.add_constraint(Distance(p~, q=x, value=10.0)) |> ignore
  assert_eq(sk.solve().shown_dof(), 4)
}

///|
/// Over 400 unknowns there is no look at a pose a short way off: a slide that
/// some row reads stays a freedom.
test "a read slide stays a freedom in a component too large to step" {
  let sk = @sketch.Sketch::new()
  let (p, _, _) = infinite(sk, v(0.0, 0.0), v(10.0, 0.0))
  for i in 1..<=201 {
    let y = i.to_double()
    let x = sk.add_point(v(0.0, y))
    sk.add_constraint(Distance(p~, q=x, value=y)) |> ignore
  }
  let rep = solved(sk)
  assert_eq((rep.dof, rep.sliding, rep.shown_dof()), (205, 1, 204))
}

///|
/// The defining points of an infinite reference can be very close; horizontal
/// or vertical still fixes the direction one sees.
test "an angle keeps a short infinite reference horizontal or vertical" {
  for vertical in [false, true] {
    for from in [(1.0, v(0.0, 0.0)), (-1.0, v(0.0, 0.0)), (1.0, v(25.0, -17.0))] {
      let (sign, origin) = from
      for length in [6.36e-8, 1.0] {
        let what = "vertical \{vertical}, length \{length}"
        let sk = @sketch.Sketch::new()
        sk.points[0].pos = origin
        let direction = (if vertical { v(0.0, 1.0) } else { v(1.0, 0.0) }).scale(
          sign,
        )
        let arm_way = (if vertical { v(-10.0, 12.0) } else { v(12.0, 10.0) }).scale(
          sign,
        )
        let end = sk.add_point(origin + direction.scale(length))
        let arm_end = sk.add_point(origin + arm_way)
        let axis = sk.add_line_pts(0, end, id="axis")
        sk.curves[axis].infinite = true
        sk.curves[axis].construction = true
        let arm = sk.add_line_pts(0, arm_end, id="arm")
        hold_all(sk, [
          if vertical {
            Vertical(l=axis)
          } else {
            Horizontal(l=axis)
          },
          Angle(a=axis, b=arm, value=deg(30.0), flip=false),
        ])
        |> ignore
        solved(sk, what~) |> ignore
        let along = at(sk, end) - origin
        assert_true(len(along) > 0.0, msg=what)
        near2(along.scale(1.0 / len(along)), direction, 1.0e-6, what~)
        let arm = at(sk, arm_end) - origin
        let turned = @det.atan2(dot(perp(along), arm), dot(along, arm))
        near(turned, deg(30.0), 1.0e-6, what~)
      }
    }
  }
}

///|
/// A construction line whose ends are 1e-6 apart, with an angle dimension to it.
test "a saved pose with a collapsed construction line solves" {
  let sk = @sketch.Sketch::new()
  let s1 = sk.add_point(v(-6.616478376301535, -7.876608451910095))
  let e1 = sk.add_point(v(6.616478376301535, 7.876608451910095))
  let e2 = sk.add_point(v(-10.656000978748368, 8.951213010548841))
  let s3 = sk.add_point(v(2.814486877637019e-13, -1.946249554158009e-16))
  let e3 = sk.add_point(v(9.597991615339335e-7, -5.159859446747845e-10))
  let l1 = sk.add_line_pts(s1, e1)
  let l2 = sk.add_line_pts(0, e2)
  let l3 = sk.add_line_pts(s3, e3)
  hold_all(sk, [
    PointOnCurve(p=0, c=l1),
    Midpoint(p=0, l=l1),
    Perpendicular(a=l2, b=l1),
    Horizontal(l=l3),
    Coincident(p=s3, q=0),
    Angle(a=l3, b=l1, value=deg(50.0), flip=false),
  ])
  |> ignore
  solved(sk) |> ignore
}
