// New in this port, not ported: the contact of an arc's round on a wall whose own parameter
// doesn't run evenly with the arc's.

///|
/// The curve of `new`, an arc moved along its wall from the arc `old`, in the wall's parameters
/// from `x` to `y`. `pcurve` is that of `old`: along the wall both have the same parameter where
/// they are at one angle round the cylinder `wall`. Refused where `old` isn't straight there.
fn beside_arc(
  wall : @brep.Surface,
  old : DEdge,
  pcurve : @brep.Curve2,
  new : DEdge,
  x : @values.Vec2,
  y : @values.Vec2,
) -> @brep.Curve2 raise DressError {
  let (t0, t1) = new.interval
  let level = (x.x - y.x).abs() > (x.y - y.y).abs()
  let across = (p : @values.Vec2) => if level { p.y } else { p.x }
  let along = (p : @values.Vec2) => if level { p.x } else { p.y }
  let size = (along(y) - along(x)).abs()
  let (o0, o1) = old.interval
  let first = across(pcurve_at(pcurve, o0).0)
  for i in 1..<33 {
    let t = o0 + (o1 - o0) * i.to_double() / 32.0
    guard (across(pcurve_at(pcurve, t).0) - first).abs() < 1.0e-9 * size else {
      raise NotCovered("an arc that is curved in its wall")
    }
  }
  guard (across(x) - across(y)).abs() < 1.0e-9 * size else {
    raise NotCovered("an arc that is curved in its wall")
  }
  guard wall is Cylinder(frame~, ..) else {
    raise NotCovered("an arc that is curved in its wall")
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let (on_old, _) = curve_at(old.nurbs.unwrap_or(old.curve), o0)
  let (on_new, _) = curve_at(new.nurbs.unwrap_or(new.curve), t0)
  let back = axis.scale((on_old - on_new).dot(axis))
  let place = (t : Double) => {
    let (p, _) = curve_at(new.nurbs.unwrap_or(new.curve), t)
    let (s, _) = old.parameter_of(p + back)
    along(pcurve_at(pcurve, s).0)
  }
  guard (place(t0) - along(x)).abs() < 1.0e-9 * size &&
    (place(t1) - along(y)).abs() < 1.0e-9 * size else {
    raise NotCovered("an arc that is curved in its wall")
  }
  let mut off = 0.0
  for i in 1..<16 {
    let w = i.to_double() / 16.0
    let even = along(x) + (along(y) - along(x)) * w
    off = fmax(off, (place(t0 + (t1 - t0) * w) - even).abs())
  }
  if off < 1.0e-12 * size {
    return straight2(new.interval, x, y)
  }
  let (knots, points) = fitted(w => {
    v3(place(t0 + (t1 - t0) * w), across(x), 0.0)
  })
  Spline(
    knots=knots.map(k => t0 + (t1 - t0) * k),
    points=points.map(p => if level { v2(p.x, p.y) } else { v2(p.y, p.x) }),
  )
}
