// New in this port, not ported: pcurves on flat faces, and trimmed straight edges.

///|
/// `p`'s place on a plane with unit axes.
fn on_plane(
  origin : @values.Vec3,
  u_axis : @values.Vec3,
  v_axis : @values.Vec3,
  p : @values.Vec3,
) -> @values.Vec2 {
  let w = p - origin
  v2(w.dot(u_axis), w.dot(v_axis))
}

///|
/// The straight pcurve over `[a, b]`.
fn straight2(
  interval : (Double, Double),
  p : @values.Vec2,
  q : @values.Vec2,
) -> @brep.Curve2 {
  let (a, b) = interval
  Spline(knots=[a, a, b, b], points=[p, q])
}

///|
/// An edge's pcurve on a plane, from the edge's own curve.
fn plane_pcurve(
  surface : @brep.Surface,
  edge : DEdge,
) -> @brep.Curve2 raise DressError {
  guard surface is Plane(origin~, u_axis~, v_axis~) else {
    raise NotCovered("an edge laid on a curved face")
  }
  let flat = p => on_plane(origin, u_axis, v_axis, p)
  match edge.nurbs.unwrap_or(edge.curve) {
    Line(..) as line => {
      let (p, _) = curve_at(line, edge.interval.0)
      let (q, _) = curve_at(line, edge.interval.1)
      straight2(edge.interval, flat(p), flat(q))
    }
    Spline(knots~, points~) => Spline(knots~, points=points.map(flat))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=homogeneous.map(h => {
          let w = v3(
            h.x - origin.x * h.w,
            h.y - origin.y * h.w,
            h.z - origin.z * h.w,
          )
          v3(w.dot(u_axis), w.dot(v_axis), h.w)
        }),
      )
    _ => raise NotCovered("a curve without a spline form on a flat face")
  }
}

///|
/// A pcurve over a shorter interval of its edge.
fn recut(
  curve : @brep.Curve2,
  interval : (Double, Double),
) -> @brep.Curve2 raise DressError {
  let straight = curve is Spline(knots~, points~) &&
    knots.length() == 4 &&
    points.length() == 2
  if !straight {
    let (knots, net) = match curve {
      Spline(knots~, points~) =>
        (knots, points.map(p => weighted(v3(p.x, p.y, 0.0), 1.0)))
      RationalSpline(knots~, homogeneous~) =>
        (
          knots,
          homogeneous.map(h => {
            let p : @geom.HPoint = { x: h.x, y: h.y, z: 0.0, w: h.z, }
            p
          }),
        )
    }
    let (knots, net) = clipped_net(knots, net, interval.0, interval.1)
    return if curve is Spline(_) {
      Spline(knots~, points=net.map(h => v2(h.x, h.y)))
    } else {
      RationalSpline(knots~, homogeneous=net.map(h => v3(h.x, h.y, h.w)))
    }
  }
  // on its line, past its ends too
  let knots = pcurve_breaks(curve)
  let a = at(knots, 0)
  let b = at(knots, knots.length() - 1)
  let (p, _) = pcurve_at(curve, a)
  let (q, _) = pcurve_at(curve, b)
  let on = (t : Double) => {
    if t == a {
      p
    } else if t == b {
      q
    } else {
      let s = (t - a) / (b - a)
      v2(p.x + (q.x - p.x) * s, p.y + (q.y - p.y) * s)
    }
  }
  straight2(interval, on(interval.0), on(interval.1))
}
