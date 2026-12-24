// `vec_geom.rs`: the geometry of vectors and points, plain data in `values`.

///|
/// What two lengths or coordinates may differ by and still be taken as equal:
/// the least length `normalized` takes a direction from.
pub const EPS : Double = 1.0e-9

///|
/// The squared length below which a vector has no direction for `unitized`, and
/// how far from 1 a squared length may be and still be a unit's.
pub const UNIT_ZERO_SQ : Double = 1.0e-24

///|
/// The geometry of a 2D vector or point.
pub trait Vec2Geom {
  /// The dot product.
  fn dot(Self, @values.Vec2) -> Double
  /// z component of the 3D cross product.
  fn cross(Self, @values.Vec2) -> Double
  /// The length, by `hypot`.
  fn len(Self) -> Double
  /// The squared length.
  fn len2(Self) -> Double
  /// The distance to a point, as `len` of the difference.
  fn dist(Self, @values.Vec2) -> Double
  /// The unit vector by `len`: `None` unless the length is finite and above
  /// `EPS`.
  fn normalized(Self) -> @values.Vec2?
  /// Rotated +90°.
  fn perp(Self) -> @values.Vec2
  /// The angle from the x axis, `atan2(y, x)`.
  fn angle(Self) -> Double
  /// `a.lerp(b, t)`: the point a fraction `t` of the way to `b`.
  fn lerp(Self, @values.Vec2, Double) -> @values.Vec2
  /// The length as `sqrt(x² + y²)`. `len` is `hypot`, which can differ from
  /// this in the last bit: code written with this form keeps it.
  fn length(Self) -> Double
  /// The distance to a point, as `length` of the difference.
  fn distance(Self, @values.Vec2) -> Double
  /// The unit vector by `length`: `None` where the squared length is below
  /// `UNIT_ZERO_SQ`, the vector itself where it is within that of 1.
  fn unitized(Self) -> @values.Vec2?
  /// The unit vector by `len`, each component divided by it: `None` unless the
  /// length is finite and above the given minimum.
  fn unit_above(Self, Double) -> @values.Vec2?
  /// The angle between two directions, 0 to pi: `atan2(cross, dot)` without its
  /// sign.
  fn angle_between(Self, @values.Vec2) -> Double
}

///|
pub impl Vec2Geom for @values.Vec2 with fn dot(self, o) {
  self.x * o.x + self.y * o.y
}

///|
pub impl Vec2Geom for @values.Vec2 with fn cross(self, o) {
  self.x * o.y - self.y * o.x
}

///|
pub impl Vec2Geom for @values.Vec2 with fn len(self) {
  @det.hypot(self.x, self.y)
}

///|
pub impl Vec2Geom for @values.Vec2 with fn len2(self) {
  self.dot(self)
}

///|
pub impl Vec2Geom for @values.Vec2 with fn dist(self, o) {
  (self - o).len()
}

///|
pub impl Vec2Geom for @values.Vec2 with fn normalized(self) {
  let l = self.len()
  if l > EPS && l.is_finite() {
    Some(self.over(l))
  } else {
    None
  }
}

///|
pub impl Vec2Geom for @values.Vec2 with fn perp(self) {
  { x: -self.y, y: self.x, }
}

///|
pub impl Vec2Geom for @values.Vec2 with fn angle(self) {
  @det.atan2(self.y, self.x)
}

///|
/// The unit vector at angle `a` from the x axis (`Vec2::from_angle`).
pub fn from_angle(a : Double) -> @values.Vec2 {
  { x: @det.cos(a), y: @det.sin(a), }
}

///|
pub impl Vec2Geom for @values.Vec2 with fn lerp(self, o, t) {
  self + (o - self).scale(t)
}

///|
pub impl Vec2Geom for @values.Vec2 with fn length(self) {
  @det.sqrt(self.x * self.x + self.y * self.y)
}

///|
pub impl Vec2Geom for @values.Vec2 with fn distance(self, o) {
  Vec2Geom::length(self - o)
}

///|
pub impl Vec2Geom for @values.Vec2 with fn unitized(self) {
  let len_sq = self.x * self.x + self.y * self.y
  if len_sq < UNIT_ZERO_SQ {
    return None
  }
  if (len_sq - 1.0).abs() > UNIT_ZERO_SQ {
    let len = @det.sqrt(len_sq)
    return Some({ x: self.x / len, y: self.y / len, })
  }
  Some(self)
}

///|
pub impl Vec2Geom for @values.Vec2 with fn unit_above(self, min_len) {
  let l = self.len()
  if l.is_finite() && l > min_len {
    Some({ x: self.x / l, y: self.y / l, })
  } else {
    None
  }
}

///|
pub impl Vec2Geom for @values.Vec2 with fn angle_between(self, o) {
  @det.atan2(self.cross(o), self.dot(o)).abs()
}

///|
/// The geometry of a 3D vector or point, of a `Vec3` or a `UnitVec3`: a type
/// that has it gives only `vec`. The other operand is always a `Vec3` (a unit
/// vector's is `d.vec()`).
pub trait Vec3Geom {
  /// The vector itself.
  fn vec(Self) -> @values.Vec3
  /// The dot product.
  fn dot(Self, @values.Vec3) -> Double = _
  /// The cross product.
  fn cross(Self, @values.Vec3) -> @values.Vec3 = _
  /// The length, the square root of `len2`.
  fn len(Self) -> Double = _
  /// The squared length.
  fn len2(Self) -> Double = _
  /// The distance to a point, as `len` of the difference.
  fn dist(Self, @values.Vec3) -> Double = _
  /// The unit vector by `len`: `None` unless the length is finite and above
  /// `EPS`.
  fn normalized(Self) -> @values.Vec3? = _
  /// `a.lerp(b, t)`: the point a fraction `t` of the way to `b`.
  fn lerp(Self, @values.Vec3, Double) -> @values.Vec3 = _
  /// The smaller of each component (the one that is a number, if one is not).
  fn min(Self, @values.Vec3) -> @values.Vec3 = _
  /// The larger of each component (the one that is a number, if one is not).
  fn max(Self, @values.Vec3) -> @values.Vec3 = _
  /// Any unit vector perpendicular to this one (which should be non-zero).
  fn any_perp(Self) -> @values.Vec3 = _
  /// `p.dist_to_segment(a, b)`: distance from this point to the segment `a`–`b`.
  fn dist_to_segment(Self, @values.Vec3, @values.Vec3) -> Double = _
  /// This vector scaled to length 1 (`UnitVec3::new`).
  fn unit(Self) -> UnitVec3? = _
  /// The length, `len` under the name code ported from a kernel wrote it with.
  fn length(Self) -> Double = _
  /// The distance to a point, as the square root of the squared distance.
  fn distance(Self, @values.Vec3) -> Double = _
  /// The unit vector: `None` where the squared length is below `UNIT_ZERO_SQ`,
  /// the vector itself where it is within that of 1.
  fn unitized(Self) -> @values.Vec3? = _
  /// The unit vector as the vector times `1.0 / length`: `None` unless the
  /// length is finite and above zero. A divide by the length rounds differently
  /// in the last bit.
  fn unit_by_reciprocal(Self) -> @values.Vec3? = _
}

///|
pub impl Vec3Geom for @values.Vec3 with fn vec(self) {
  self
}

///|
pub impl Vec3Geom for UnitVec3 with fn vec(self) {
  self.0
}

///|
impl Vec3Geom with fn dot(self, o) {
  let v = self.vec()
  v.x * o.x + v.y * o.y + v.z * o.z
}

///|
impl Vec3Geom with fn cross(self, o) {
  let v = self.vec()
  {
    x: v.y * o.z - v.z * o.y,
    y: v.z * o.x - v.x * o.z,
    z: v.x * o.y - v.y * o.x,
  }
}

///|
impl Vec3Geom with fn len(self) {
  @det.sqrt(self.len2())
}

///|
impl Vec3Geom with fn len2(self) {
  self.dot(self.vec())
}

///|
impl Vec3Geom with fn dist(self, o) {
  (self.vec() - o).len()
}

///|
impl Vec3Geom with fn normalized(self) {
  let l = self.len()
  if l > EPS && l.is_finite() {
    Some(self.vec().over(l))
  } else {
    None
  }
}

///|
impl Vec3Geom with fn lerp(self, o, t) {
  let v = self.vec()
  v + (o - v).scale(t)
}

///|
impl Vec3Geom with fn min(self, o) {
  let v = self.vec()
  { x: v.x.fmin(o.x), y: v.y.fmin(o.y), z: v.z.fmin(o.z), }
}

///|
impl Vec3Geom with fn max(self, o) {
  let v = self.vec()
  { x: v.x.fmax(o.x), y: v.y.fmax(o.y), z: v.z.fmax(o.z), }
}

///|
impl Vec3Geom with fn any_perp(self) {
  let v = self.vec()
  let a = if v.x.abs() < 0.9 { @values.vec3_x } else { @values.vec3_y }
  v.cross(a).normalized().unwrap_or(@values.vec3_z)
}

///|
impl Vec3Geom with fn dist_to_segment(self, a, b) {
  let v = self.vec()
  let ab = b - a
  let l2 = Vec3Geom::len2(ab)
  let t = if l2 > 0.0 {
    ((v - a).dot(ab) / l2).clamp(min=0.0, max=1.0)
  } else {
    0.0
  }
  v.dist(a + ab.scale(t))
}

///|
impl Vec3Geom with fn unit(self) {
  UnitVec3::new(self.vec())
}

///|
impl Vec3Geom with fn length(self) {
  let v = self.vec()
  @det.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
}

///|
impl Vec3Geom with fn distance(self, o) {
  let d = self.vec() - o
  @det.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
}

///|
impl Vec3Geom with fn unitized(self) {
  let v = self.vec()
  let len_sq = v.x * v.x + v.y * v.y + v.z * v.z
  if len_sq < UNIT_ZERO_SQ {
    return None
  }
  if (len_sq - 1.0).abs() > UNIT_ZERO_SQ {
    let len = @det.sqrt(len_sq)
    return Some({ x: v.x / len, y: v.y / len, z: v.z / len, })
  }
  Some(v)
}

///|
impl Vec3Geom with fn unit_by_reciprocal(self) {
  let n = self.length()
  if n.is_finite() && n > 0.0 {
    Some(self.vec().scale(1.0 / n))
  } else {
    None
  }
}

///|
/// The squared length under which a line's direction is taken as no direction.
const NO_DIRECTION_SQ : Double = 1.0e-24

///|
/// The distance of `point` from the line through `line_point` along `line_dir`
/// (not necessarily a unit vector): its distance from its foot on the line. A
/// direction whose squared length is below `1e-24` is no direction, and the
/// line's start is the foot. Numbers that are not finite give a distance that is
/// not finite.
pub fn line_point_distance(
  line_point : @values.Vec3,
  line_dir : @values.Vec3,
  point : @values.Vec3,
) -> Double {
  let along = line_dir.dot(line_dir)
  let param = if along < NO_DIRECTION_SQ {
    0.0
  } else {
    (point - line_point).dot(line_dir) / along
  }
  let foot = line_point + line_dir.scale(param)
  foot.distance(point)
}

///|
/// The point of the line through `through` along `axis` nearest the line of the
/// ray from `origin` along `direction`, no farther than `reach` from `through`:
/// where a pointer's ray through the view crosses an axis line. `axis` and
/// `direction` need not be unit. `None` for an axis or a direction of no length,
/// for an axis whose direction is within `end_on` of the ray's (the absolute
/// cosine of the angle between them is `end_on` or more: the axis is seen end
/// on), and for numbers that are not finite.
///
/// With unit `a` and `d`, `c = a·d` and `w = through - origin`, the squared
/// distance `|w + s·a - t·d|²` is least where `s = (c·(d·w) - a·w) / (1 - c²)`;
/// `s` is held to `[-reach, reach]`.
pub fn axis_line_nearest_ray(
  through : @values.Vec3,
  axis : @values.Vec3,
  origin : @values.Vec3,
  direction : @values.Vec3,
  end_on : Double,
  reach : Double,
) -> @values.Vec3? {
  guard axis.normalized() is Some(a) && direction.normalized() is Some(d) else {
    return None
  }
  let c = a.dot(d)
  // Also refuses a cosine that is not finite, and an `end_on` that is not a
  // number.
  if !c.is_finite() || end_on.is_nan() || c.abs() >= end_on {
    return None
  }
  let w = through - origin
  let s = (c * d.dot(w) - a.dot(w)) / (1.0 - c * c)
  if s.is_finite() && reach.is_finite() {
    Some(through + a.scale(s.clamp(min=-reach.abs(), max=reach.abs())))
  } else {
    None
  }
}

///|
/// The key of the point of `points` nearest `to` (each given with its key): of
/// points equally near, the first; points whose distance is not finite are
/// passed over. `None` when none is left.
pub fn[K] nearest_point(
  points : Iter[(K, @values.Vec3)],
  to : @values.Vec3,
) -> K? {
  let mut best : (Double, K)? = None
  for entry in points {
    let (key, p) = entry
    let away = p.dist(to)
    if away.is_finite() && (best is None || (best is Some((b, _)) && away < b)) {
      best = Some((away, key))
    }
  }
  match best {
    Some((_, key)) => Some(key)
    None => None
  }
}

///|
/// The point of the runs of points `lines` nearest `to`: each run is a line
/// through its points in order. Pieces whose squared length is below `1e-24`
/// have no direction and are passed over. `None` when no run has a piece with
/// length, or when no piece's distance from `to` is finite. Of pieces equally
/// near, the first.
pub fn nearest_on_polylines(
  lines : ArrayView[Array[@values.Vec2]],
  to : @values.Vec2,
) -> @values.Vec2? {
  let mut best : @values.Vec2? = None
  let mut least = @double.infinity
  for line in lines {
    for i in 1..<line.length() {
      let a = line[i - 1]
      let run = line[i] - a
      let along = run.dot(run)
      if along.is_nan() || along < NO_DIRECTION_SQ {
        continue
      }
      let foot = a +
        run.scale(((to - a).dot(run) / along).clamp(min=0.0, max=1.0))
      let away = foot.dist(to)
      // `least` is infinite until there is a best, so a finite distance is less.
      if away.is_finite() && away < least {
        least = away
        best = Some(foot)
      }
    }
  }
  best
}

///|
/// Runs of a polyline outside a rectangle given by its corners in order, with
/// `gap` extra space on all sides. The boundary itself can be drawn. An empty
/// rectangle or one with a side too short to give a direction cuts nothing.
pub fn polyline_outside_rect(
  points : ArrayView[@values.Vec2],
  rect : (@values.Vec2, @values.Vec2, @values.Vec2, @values.Vec2),
  gap : Double,
) -> Array[Array[@values.Vec2]] {
  let (origin, right, _, top) = rect
  let width = right - origin
  let height = top - origin
  guard width.normalized() is Some(u) && height.normalized() is Some(v) else {
    return [points.to_owned()]
  }
  let axes = [(u, width.len() + gap), (v, height.len() + gap)]
  // Liang–Barsky in the rectangle's own axes. Both ends can be outside while
  // the middle of a single segment crosses the entire rectangle.
  fn inside(a : @values.Vec2, b : @values.Vec2) -> (Double, Double)? {
    let mut enter = 0.0
    let mut exit = 1.0
    for entry in axes {
      let (axis, high) = entry
      let from = (a - origin).dot(axis)
      let delta = (b - a).dot(axis)
      if delta == 0.0 {
        if from <= -gap || from >= high {
          return None
        }
        continue
      }
      let t0 = (-gap - from) / delta
      let t1 = (high - from) / delta
      enter = enter.fmax(t0.fmin(t1))
      exit = exit.fmin(t0.fmax(t1))
      if enter >= exit {
        return None
      }
    }
    Some((enter, exit))
  }

  let runs : Array[Array[@values.Vec2]] = []
  fn keep(a : @values.Vec2, b : @values.Vec2) {
    if a != b {
      if runs.last() is Some(run) && run.last() is Some(end) && end == a {
        run.push(b)
      } else {
        runs.push([a, b])
      }
    }
  }

  for i in 1..<points.length() {
    let a = points[i - 1]
    let b = points[i]
    match inside(a, b) {
      Some((enter, exit)) => {
        if enter > 0.0 {
          keep(a, a.lerp(b, enter))
        }
        if exit < 1.0 {
          keep(a.lerp(b, exit), b)
        }
      }
      None => keep(a, b)
    }
  }
  runs
}

///|
/// How far the box `min`..`max` reaches along `direction` from `origin`, as
/// `(low, high)`: on each axis the bound farther along `direction` adds to
/// `high` and the other to `low`, the products `(bound - origin) * direction`
/// summed axis by axis. Numbers that are not finite give sums that are not
/// finite, or NaN.
pub fn span_along(
  min : @values.Vec3,
  max : @values.Vec3,
  origin : @values.Vec3,
  direction : @values.Vec3,
) -> (Double, Double) {
  let mut low = 0.0
  let mut high = 0.0
  fn axis(lo : Double, hi : Double, o : Double, d : Double) {
    let e0 = (lo - o) * d
    let e1 = (hi - o) * d
    low += e0.fmin(e1)
    high += e0.fmax(e1)
  }

  axis(min.x, max.x, origin.x, direction.x)
  axis(min.y, max.y, origin.y, direction.y)
  axis(min.z, max.z, origin.z, direction.z)
  (low, high)
}

///|
/// Where the line through `p` along `dir` (any length but zero) meets the
/// straight lines `lines` furthest from `p` each way, `p` itself being the
/// nearest either end can be: the stretch of that line the lines span through
/// `p`. A line along `dir` meets it nowhere. `None` when `dir` has no length or
/// a number is not finite.
pub fn span_through(
  lines : ArrayView[(@values.Vec2, @values.Vec2)],
  p : @values.Vec2,
  dir : @values.Vec2,
) -> (@values.Vec2, @values.Vec2)? {
  let length = @det.hypot(dir.x, dir.y)
  if !(length > 0.0 && length.is_finite() && p.is_finite()) {
    return None
  }
  let ux = dir.x / length
  let uy = dir.y / length
  let mut low = 0.0
  let mut high = 0.0
  for line in lines {
    let (a, b) = line
    let ex = b.x - a.x
    let ey = b.y - a.y
    let across = ux * ey - uy * ex
    if across.abs() <= 1.0e-12 * @det.hypot(ex, ey) {
      continue
    }
    let wx = a.x - p.x
    let wy = a.y - p.y
    // p + t u = a + s e, solved for t along the line and s along the piece.
    let t = (wx * ey - wy * ex) / across
    let s = (wx * uy - wy * ux) / across
    if t.is_finite() && s >= -1.0e-9 && s <= 1.0 + 1.0e-9 {
      low = low.fmin(t)
      high = high.fmax(t)
    }
  }
  Some(
    (
      { x: p.x + ux * low, y: p.y + uy * low, },
      { x: p.x + ux * high, y: p.y + uy * high, },
    ),
  )
}

///|
/// How far `points` reach along `dir` (any length but zero) from the middle of
/// `a` and `b`, as `(low, high)`: never above 0 and never below it. `None` when
/// `dir` has no length or a number is not finite.
pub fn reach_from_middle(
  points : ArrayView[@values.Vec2],
  a : @values.Vec2,
  b : @values.Vec2,
  dir : @values.Vec2,
) -> (Double, Double)? {
  let length = @det.hypot(dir.x, dir.y)
  if !(length > 0.0 && length.is_finite()) {
    return None
  }
  let ux = dir.x / length
  let uy = dir.y / length
  let mx = (a.x + b.x) * 0.5
  let my = (a.y + b.y) * 0.5
  let mut low = 0.0
  let mut high = 0.0
  for p in points {
    let d = (p.x - mx) * ux + (p.y - my) * uy
    if !d.is_finite() {
      return None
    }
    low = low.fmin(d)
    high = high.fmax(d)
  }
  Some((low, high))
}

///|
/// The unit direction text set along the line from `a` to `b` on paper runs in,
/// so that it reads from below or from the right: the line's own direction, or
/// the opposite one when that points left (beyond `EPS`) or straight down.
/// `None` when the ends are not `EPS` apart.
pub fn reading_way(a : @values.Vec2, b : @values.Vec2) -> @values.Vec2? {
  guard (b - a).normalized() is Some(along) else { return None }
  Some(
    if along.x < -EPS || (along.x.abs() <= EPS && along.y < 0.0) {
      -along
    } else {
      along
    },
  )
}

///|
/// The unit directions leaving a run of points at its two ends,
/// `(first, last)`, along its end segments. `chord` (from the first point
/// towards the last) stands in where an end segment has no length or there is
/// none.
pub fn end_directions(
  points : ArrayView[@values.Vec2],
  chord : @values.Vec2,
) -> (@values.Vec2, @values.Vec2) {
  let first = match points {
    [a, b, ..] => (a - b).normalized()
    _ => None
  }
  let last = match points {
    [.., a, b] => (b - a).normalized()
    _ => None
  }
  (first.unwrap_or(chord.scale(-1.0)), last.unwrap_or(chord))
}

///|
/// `dir`, or its reverse when `to` lies behind `from` along it (by more than
/// `EPS`): the way of `dir` that points from `from` toward `to`. A `to` level
/// with `from` keeps `dir`.
pub fn toward(
  dir : @values.Vec3,
  from : @values.Vec3,
  to : @values.Vec3,
) -> @values.Vec3 {
  if (to - from).dot(dir) < -EPS {
    dir.scale(-1.0)
  } else {
    dir
  }
}

///|
/// Whether a face whose unit normal is `normal` is seen side on along the unit
/// direction `view`: the cosine between them is at most `tol` either way.
pub fn side_on(
  normal : @values.Vec3,
  view : @values.Vec3,
  tol : Double,
) -> Bool {
  normal.dot(view).abs() <= tol
}

///|
/// How far the points `points`, seen along the line from `start` to `end`, run
/// along the stretch between the two: the part of their span along the line
/// that lies between `start` and `end`. Negative when their span misses it.
/// `None` when the stretch has no length or there are no points.
pub fn run_along(
  start : @values.Vec3,
  end : @values.Vec3,
  points : ArrayView[@values.Vec3],
) -> Double? {
  guard (end - start).normalized() is Some(along) && !points.is_empty() else {
    return None
  }
  let length = (end - start).len()
  let first = (points[0] - start).dot(along)
  let mut low = first
  let mut high = first
  for p in points[1:] {
    let at = (p - start).dot(along)
    low = low.fmin(at)
    high = high.fmax(at)
  }
  Some(high.fmin(length) - low.fmax(0.0))
}

///|
/// How far the points of a cylinder's chart (x along the axis in mm, y the angle
/// round it in radians) lie from the straight line through the first and the
/// last of them, in mm on the cylinder of radius `radius`: the chart unrolled,
/// its angles made lengths. A helix on the cylinder is straight there. `None`
/// for fewer than two points, or ends at one place.
pub fn off_unrolled_chord(
  points : ArrayView[@values.Vec2],
  radius : Double,
) -> Double? {
  guard points is [a, .., b] else { return None }
  let dx = b.x - a.x
  let dy = (b.y - a.y) * radius
  let len = @det.hypot(dx, dy)
  if !(len.is_finite() && len > 0.0) {
    return None
  }
  let mut off = 0.0
  for p in points {
    off = off.fmax(((p.x - a.x) * dy - (p.y - a.y) * radius * dx).abs() / len)
  }
  Some(off)
}
