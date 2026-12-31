// Which point of a cloud a line of sight passes. Ported from `crates/engine/src/point_cloud_pick.rs`,
// without its index: all points are looked at.

///|
/// How far behind the nearest point others still count as the front of the cloud, in times of how
/// far from the line a point may be.
const FRONT_BAND : Double = 2.0

///|
/// A point of a cloud that was picked.
pub struct Picked {
  index : Int32
  point : @values.Vec3
  /// How far along the line it is, and how far from it.
  depth : Double
  away : Double
}

///|
/// The point nearest to a line from `from` along `way`, for its distance: one no farther from the
/// line than `radius` and `spread` for each mm along it, `farthest` along it at most. Only points that the
/// filters keep, and of these those in front.
pub fn PointCloud::pick(
  self : PointCloud,
  from : @values.Vec3,
  way : @values.Vec3,
  radius~ : Double,
  spread~ : Double = 0.0,
  farthest~ : Double = @double.infinity,
) -> Picked? {
  guard self.transform.inverse() is Some(back) &&
    way.normalized() is Some(way) &&
    from.is_finite() &&
    @values.is_finite(radius) &&
    @values.is_finite(spread) else {
    return None
  }
  let radius = most(radius, 0.0)
  let spread = most(spread, 0.0)
  if radius == 0.0 && spread == 0.0 {
    return None
  }
  let o = back.point(from) - self.origin
  let d = back.vector(way)
  let filters = self.filters.filter_map(f => {
    self.source(f.property, Point).map(s => (f.keep, s))
  })
  let mut limit = farthest
  let mut front = @double.infinity
  let found : Array[(Picked, Double)] = []
  for i in 0..<self.length() {
    let x = self.points[i * 3].to_double() - o.x
    let y = self.points[i * 3 + 1].to_double() - o.y
    let z = self.points[i * 3 + 2].to_double() - o.z
    let t = x * d.x + y * d.y + z * d.z
    if !(t >= 0.0 && t <= limit) {
      continue
    }
    let reach = radius + spread * t
    let (x, y, z) = (x - d.x * t, y - d.y * t, z - d.z * t)
    let away = x * x + y * y + z * z
    if !(away <= reach * reach) ||
      !filters.all(f => f.0.has(self.values_of(f.1, i, [i])[0])) {
      continue
    }
    let away = away.sqrt()
    if t < front {
      front = t
      limit = least(limit, t + FRONT_BAND * reach)
    }
    let off = if reach > 1.0e-12 { away / reach } else { away }
    found.push(({ index: i, point: self.point(i), depth: t, away, }, off))
  }
  let mut best : (Picked, Double)? = None
  for one in found {
    if one.0.depth <= limit &&
      !(best is Some((old, off)) &&
      (off < one.1 || (off == one.1 && old.depth <= one.0.depth))) {
      best = Some(one)
    }
  }
  best.map(b => b.0)
}
