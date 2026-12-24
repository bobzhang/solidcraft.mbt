// `profile.rs`: the enclosed area of a planar loop of edges in space, with probes
// beside it.

///|
/// An oriented planar boundary curve, independent of a kernel's topology.
#derive(Eq, Debug)
pub(all) enum BoundaryCurve {
  /// A straight edge, in traversal order.
  Line(@values.Vec3, @values.Vec3)
  /// A circular edge with its analytic frame (`x` the unit vector at angle 0 in
  /// the circle's plane, `y` a quarter turn on) and oriented angular interval (its
  /// start and end angle, in traversal order).
  Circle(
    centre~ : @values.Vec3,
    x~ : @values.Vec3,
    y~ : @values.Vec3,
    radius~ : Double,
    interval~ : (Double, Double),
  )
}

///|
/// Exact enclosed area and probes just inside a planar loop and above its plane.
/// Circular sectors contribute their analytic area, rather than a chord polygon's.
pub fn boundary_area_and_probes(
  curves : ArrayView[BoundaryCurve],
  plane : @values.Plane,
  eps : Double,
) -> (Double, Array[@values.Vec3]) {
  let mut area = 0.0
  let mids = []
  for curve in curves {
    let (a, b, mid, tangent, sector) = match curve {
      Line(a, b) => (a, b, (a + b).scale(0.5), b - a, 0.0)
      Circle(centre~, x~, y~, radius~, interval=(start, end)) => {
        let point = (t : Double) => {
          centre + (x.scale(@det.cos(t)) + y.scale(@det.sin(t))).scale(radius)
        }
        let t = (start + end) * 0.5
        let sweep = end - start
        (
          point(start),
          point(end),
          point(t),
          (y.scale(@det.cos(t)) - x.scale(@det.sin(t))).scale(sweep),
          radius *
          radius *
          (sweep - @det.sin(sweep)) *
          x.cross(y).dot(plane.normal()),
        )
      }
    }
    area += plane.to_local(a).cross(plane.to_local(b)) + sector
    mids.push((mid, tangent))
  }
  let sign = if area < 0.0 { -1.0 } else { 1.0 }
  let probes = []
  for at in mids {
    if probes.length() == 3 {
      break
    }
    if at.1.normalized() is Some(way) {
      let inward = plane.normal().cross(way).scale(sign)
      probes.push(at.0 + inward.scale(eps) + plane.normal().scale(eps))
    }
  }
  (area.abs() * 0.5, probes)
}
