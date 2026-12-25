// Ported from crates/feature-holes/src/hole_spacing.rs: whether the centres of holes with one axis
// lie on a circle, and evenly round it.

///|
/// The most holes on one circle.
const MAX_ON_CIRCLE : Int32 = 64

///|
/// The kernel's zone tolerance for a model of about `size` (`size_estimate_to_zone_tol_3d`).
fn zone_tolerance(size : Double) -> Double {
  if size >= 0.5 && size <= 500.0 {
    1.0e-5
  } else if size >= 500.0 && size <= 50000.0 {
    1.0e-4
  } else if size >= 0.005 && size <= 0.5 {
    1.0e-6
  } else if size >= 50000.0 && size <= 5.0e6 {
    1.0e-3
  } else if size >= 0.00005 && size <= 0.005 {
    1.0e-7
  } else if size > 0.0 {
    @det.powf(10.0, (@det.log10(size.abs()) / 2.0).floor()) * 1.0e-5
  } else {
    // One centre alone.
    0.0
  }
}

///|
/// What the centres of holes lie on: the centre and diameter of their circle when they are off one
/// line, and whether they are evenly spaced.
fn hole_circle(
  centres : Array[Vec3],
  normal : Vec3,
) -> ((Vec3, Double)?, Bool) raise DrawingError {
  let refused = (why : String) => Invalid("bolt circle: \{why}")
  if centres.length() < 2 || centres.length() > MAX_ON_CIRCLE {
    raise refused("the spacing takes 2 to 64 round items")
  }
  let origin = centres[0]
  let points = centres.map(c => c - normal.scale((c - origin).dot(normal)))
  let mut ends = (0, 1)
  let mut size = -1.0
  for i, a in points {
    for j in (i + 1)..<points.length() {
      let d = a.dist(points[j])
      if d > size {
        ends = (i, j)
        size = d
      }
    }
  }
  let tol = zone_tolerance(size)
  for i, a in points {
    for j in (i + 1)..<points.length() {
      if a.dist(points[j]) <= tol {
        raise refused("two of the round items share one centre")
      }
    }
  }
  let (a, b) = (points[ends.0], points[ends.1])
  let u = (b - a).scale(1.0 / size)
  let v = normal.cross(u)
  let planar = points.map(p => vec2((p - a).dot(u), (p - a).dot(v)))
  let mut off = 0
  let mut far = 0.0
  for k, p in planar {
    if p.y.abs() > far.abs() {
      off = k
      far = p.y
    }
  }
  if far.abs() <= tol {
    return (None, false)
  }
  let c = planar[off]
  let x0 = 0.5 * size
  let y0 = (c.x * c.x + c.y * c.y - size * c.x) / (2.0 * c.y)
  let radius = @det.hypot(x0, y0)
  if !finite(radius) ||
    planar.any(p => (@det.hypot(p.x - x0, p.y - y0) - radius).abs() > tol) {
    return (None, false)
  }
  let angle = (p : Vec2) => @det.atan2(p.y - y0, p.x - x0)
  let start = angle(planar[0])
  let turned = planar.mapi((i, p) => (rem_euclid(angle(p) - start, TAU), i))
  turned.sort()
  let n = turned.length()
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for i in 0..<n {
    let gap = points[turned[i].1].dist(points[turned[(i + 1) % n].1])
    lo = fmin(lo, gap)
    hi = fmax(hi, gap)
  }
  (Some((a + u.scale(x0) + v.scale(y0), 2.0 * radius)), hi - lo <= tol)
}
