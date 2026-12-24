// New in this port, not ported: straight ridges that end where a cone stands on the body, as the
// chamfer round a boss's foot does. The original's blend executives (solidcore-blend) trim the
// blend with the cone; here the blend's section is carried on into the cone, and what lies
// inside of that is left.

///|
const BESIDE_CURVED : String = "a blend beside a curved face"

///|
/// The body of the cone that the strip's edge runs into at `v`, over the axis from the lowest to
/// the highest of `points` and `gap` more; nothing where it doesn't end so.
fn Draft::cone_at(
  self : Draft,
  s : Strip,
  v : Int32,
  points : Array[@values.Vec3],
  gap : Double,
) -> @brep.Brep? raise DressError {
  guard self.corner_past_edge(s, v) is Some([f]) else { return None }
  guard at(self.faces, f).surface
    is Cone(frame~, radius_at_origin~, half_angle~) else {
    return None
  }
  // it stands on one of the edge's faces at least, its body inside
  let mut stands = false
  for i, e in self.edges {
    if i != s.edge && (e.ends.0 == v || e.ends.1 == v) {
      let (a, b) = self.edge_faces(i)
      stands = stands || ((a == f || b == f) && self.convex(i) == Some(false))
    }
  }
  guard stands else { return None }
  let axis = frame.x_axis.cross(frame.y_axis)
  let mut low = @double.infinity
  let mut high = -@double.infinity
  for p in points {
    let t = (p - frame.origin).dot(axis)
    low = fmin(low, t)
    high = fmax(high, t)
  }
  // (past the cone the original refuses the size: `the largest distance that fits` is its height)
  let mut foot = @double.infinity
  let mut top = -@double.infinity
  for l in at(self.faces, f).loops {
    for p in self.loop_points(l, 16) {
      let t = (p - frame.origin).dot(axis)
      foot = fmin(foot, t)
      top = fmax(top, t)
    }
  }
  guard low >= foot - 1.0e-7 && high <= top + 1.0e-7 else { raise too_large() }
  low -= gap
  high += gap
  let slope = @det.sin(half_angle) / @det.cos(half_angle)
  let radius = (t : Double) => radius_at_origin + slope * t
  guard radius(low) > 1.0e-3 && radius(high) > 1.0e-3 else {
    raise NotCovered(BESIDE_CURVED)
  }
  let made = @primitives.make_cone(
    frame.origin + axis.scale(low),
    axis,
    radius(low),
    radius(high),
    high - low,
  ) catch {
    e => raise NotCovered(e.message())
  }
  Some(made.brep)
}
