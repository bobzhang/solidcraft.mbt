// Removing curves and points: `removal_and_references` of
// `crates/sketch/src/tests.rs`, and tests of what the
// original covers through its commands: ties kept through what goes.

///|
test "removal and references" {
  let sk = @sketch.Sketch::new()
  let l1 = sk.add_line(v(0.0, 0.0), v(1.0, 0.0), id="l1")
  guard! sk.resolve_point("l1.end") is Some(e)
  let l2 = sk.add_line(v(1.0, 0.0), v(1.0, 1.0), a=e, id="l2")
  sk.add_constraint(Horizontal(l=l1)) |> ignore
  sk.add_constraint(Vertical(l=l2)) |> ignore
  assert_true(
    refusal(() => sk.add_line(v(0.0, 0.0), v(1.0, 0.0), id="l1")) is Some(_),
  )
  sk.remove_curves([l1])
  assert_eq(sk.curves.length(), 1)
  assert_eq(sk.constraints.length(), 1)
  assert_true(sk.resolve_point("l2.start") is Some(_))
  assert_true(sk.resolve_point("l1.start") is None)
  // The origin and the two points of l2.
  assert_eq(sk.points.length(), 3)
  solved(sk) |> ignore
  assert_eq(reopened(sk), sk)
}

///|
/// Two lines that meet only through the end of a third stay together when that
/// one goes.
test "points tied through a removed curve's end stay tied" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_line(v(0.0, 0.0), v(1.0, 0.0))
  let b = sk.add_line(v(1.0, 0.0), v(2.0, 1.0))
  let c = sk.add_line(v(1.0, 0.0), v(1.0, 5.0))
  let (ea, sb, sc) = (ends(sk, a).1, ends(sk, b).0, ends(sk, c).0)
  sk.add_constraint(Coincident(p=ea, q=sc)) |> ignore
  sk.add_constraint(Coincident(p=sb, q=sc)) |> ignore
  sk.remove_curves([c])
  assert_eq(sk.points.length(), 5)
  assert_eq(sk.constraints.length(), 1)
  assert_true(
    sk.constraints[0].kind is Coincident(p~, q~) &&
    ((p == ea && q == sb) || (p == sb && q == ea)),
  )
}

///|
/// A point held on a line at its very end meets what else ends there.
test "a point on a removed curve at its end is tied to that end" {
  let sk = @sketch.Sketch::new()
  let gone = sk.add_line(v(0.0, 0.0), v(4.0, 0.0))
  let end = ends(sk, gone).1
  let next = sk.add_line(v(4.0, 0.0), v(4.0, 3.0), a=end)
  let other = sk.add_line(v(4.0, 0.0), v(7.0, -1.0))
  let far = sk.add_line(v(2.0, 0.0), v(2.0, -1.0))
  sk.add_constraint(PointOnCurve(p=ends(sk, other).0, c=gone)) |> ignore
  sk.add_constraint(PointOnCurve(p=ends(sk, far).0, c=gone)) |> ignore
  let (next, other) = (sk.curves[next].id, sk.curves[other].id)
  sk.remove_curves([gone])
  assert_eq(sk.constraints.length(), 1)
  assert_true(
    sk.constraints[0].kind is Coincident(p~, q~) &&
    Some(p) == sk.resolve_point("\{other}.start") &&
    Some(q) == sk.resolve_point("\{next}.start"),
  )
}

///|
/// The centre of an ellipse bisects its axes, so it stays while one of them does.
test "a removed ellipse leaves its centre to an axis that stays" {
  let build = () => {
    let sk = @sketch.Sketch::new()
    let c = sk.add_point(v(1.0, 1.0))
    let m = sk.add_point(v(4.0, 1.0))
    let e = sk.add_curve(Ellipse(c~, m~, r=2.0))
    let axis = sk.add_line(v(-2.0, 1.0), v(4.0, 1.0), b=m)
    sk.add_constraint(Midpoint(p=c, l=axis)) |> ignore
    (sk, e, axis, c)
  }
  let (sk, e, axis, c) = build()
  assert_true(
    sk.ellipse_axis_lines(e) is Some((Some((l, _)), None)) && l == axis,
  )
  sk.remove_curves([e])
  assert_eq(sk.points.length(), 4)
  assert_true(sk.constraints[0].kind is Midpoint(p~, ..) && p == c)
  let (sk, e, axis, _) = build()
  sk.remove_curves([axis, e])
  assert_eq(sk.points.length(), 1)
  assert_eq(sk.constraints.length(), 0)
}

///|
test "removing a point takes its curves and constraints, never the origin" {
  let sk = @sketch.Sketch::new()
  let l = rect(sk, [v(0.0, 0.0), v(4.0, 0.0), v(4.0, 3.0), v(0.0, 3.0)])
  hold_all(sk, [Horizontal(l=l[0]), Horizontal(l=l[2]), Fix(p=0)]) |> ignore
  let corner = ends(sk, l[0]).0
  sk.remove_points([0, corner])
  assert_eq(sk.points.length(), 4)
  assert_eq(sk.curves.length(), 2)
  assert_eq(sk.constraints.length(), 2)
  assert_eq(ends(sk, 0).1, ends(sk, 1).0)
  solved(sk) |> ignore
}
