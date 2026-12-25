// Flat faces held as nets, such as the wall a straight side leaves along a spline: `flat_spline_face`
// of `crates/kernel-solidcore/src/body.rs`, for nets that are flat to rounding. The original also takes
// one flat within its face's tolerance.

///|
/// How far a net's points may lie off its plane, as a part of its size.
const NET_FLAT : Double = 1.0e-9

///|
/// A point and the normal of a flat face: `flat_side`, or a net whose points all lie in one plane. The
/// normal goes the way the surface's own does.
fn flat_face(surface : @brep.Surface) -> (@values.Vec3, @values.Vec3)? {
  if flat_side(surface) is Some(side) {
    return Some(side)
  }
  let net = match surface {
    Spline(points~, ..) => points
    RationalSpline(homogeneous~, ..) =>
      homogeneous.map(row => {
        row.map(h => @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w))
      })
    _ => return None
  }
  guard net.get(0) is Some([origin, ..]) else { return None }
  // twice the area the net's cells cover, each with its own normal
  let mut sum = @values.vec3(0.0, 0.0, 0.0)
  let mut size = 0.0
  for i, row in net {
    for j, p in row {
      size = fmax(size, (p - origin).len())
      if net.get(i + 1) is Some(next) &&
        next.get(j) is Some(a) &&
        row.get(j + 1) is Some(b) {
        sum = sum + (a - p).cross(b - p)
      }
    }
  }
  guard sum.normalized() is Some(n) &&
    net.all(row => row.all(p => (p - origin).dot(n).abs() <= NET_FLAT * size)) else {
    return None
  }
  Some((origin, n))
}
