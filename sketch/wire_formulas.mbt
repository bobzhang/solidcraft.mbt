// Numbers that carry their derivatives, and the formulas of the 3D constraints written
// once over them: with plain numbers they give the residuals, with `Dual` the exact
// derivatives too. Ported from `solidcore/crates/cad-geom/src/constraint.rs`.

///|
/// Most unknowns one constraint reads: three coordinates of each of its points.
const DUAL_VARS : Int32 = 18

///|
/// What a residual is computed in.
priv trait Num: Add + Sub + Mul + Div + Neg {
  /// A constant, with no derivatives.
  fn num(Double) -> Self
  /// The plain value.
  fn val(Self) -> Double
  fn root(Self) -> Self
  /// The angle of the point (x, self) from the x axis.
  fn angle_from(Self, Self) -> Self
}

///|
impl Num for Double with fn num(v) {
  v
}

///|
impl Num for Double with fn val(self) {
  self
}

///|
impl Num for Double with fn root(self) {
  self.sqrt()
}

///|
impl Num for Double with fn angle_from(self, x) {
  @det.atan2(self, x)
}

///|
/// A value and its derivatives by the unknowns of one constraint.
priv struct Dual {
  v : Double
  d : FixedArray[Double]
}

///|
/// The unknown `i` itself.
fn Dual::unknown(v : Double, i : Int32) -> Dual {
  let d = FixedArray::make(DUAL_VARS, 0.0)
  if i >= 0 && i < DUAL_VARS {
    d[i] = 1.0
  }
  { v, d, }
}

///|
fn Dual::chained(self : Dual, v : Double, f : Double) -> Dual {
  { v, d: self.d.map(x => x * f), }
}

///|
fn Dual::mix(
  self : Dual,
  o : Dual,
  v : Double,
  f : (Double, Double) -> Double,
) -> Dual {
  { v, d: FixedArray::makei(DUAL_VARS, i => f(self.d[i], o.d[i])), }
}

///|
impl Add for Dual with fn add(self, o) {
  self.mix(o, self.v + o.v, (a, b) => a + b)
}

///|
impl Sub for Dual with fn sub(self, o) {
  self.mix(o, self.v - o.v, (a, b) => a - b)
}

///|
impl Mul for Dual with fn mul(self, o) {
  self.mix(o, self.v * o.v, (a, b) => a * o.v + self.v * b)
}

///|
/// Dividing by zero gives numbers that are not finite, which the solve refuses.
impl Div for Dual with fn div(self, o) {
  let q = self.v / o.v
  self.mix(o, q, (a, b) => (a - q * b) / o.v)
}

///|
impl Neg for Dual with fn neg(self) {
  self.chained(-self.v, -1.0)
}

///|
impl Num for Dual with fn num(v) {
  { v, d: FixedArray::make(DUAL_VARS, 0.0), }
}

///|
impl Num for Dual with fn val(self) {
  self.v
}

///|
/// The root of zero has no derivative; it is taken as zero.
impl Num for Dual with fn root(self) {
  let s = self.v.sqrt()
  self.chained(s, if s > 1.0e-150 { 0.5 / s } else { 0.0 })
}

///|
impl Num for Dual with fn angle_from(self, x) {
  let r2 = self.v * self.v + x.v * x.v
  let v = @det.atan2(self.v, x.v)
  if r2 > 1.0e-300 {
    self.mix(x, v, (dy, dx) => (x.v * dy - self.v * dx) / r2)
  } else {
    Num::num(v)
  }
}

///|
/// A point or direction over `Num`.
priv struct V3[T] {
  x : T
  y : T
  z : T
}

///|
/// A constant.
fn[T : Num] V3::of(p : @values.Vec3) -> V3[T] {
  { x: T::num(p.x), y: T::num(p.y), z: T::num(p.z), }
}

///|
fn[T : Num] V3::dot(self : V3[T], o : V3[T]) -> T {
  self.x * o.x + self.y * o.y + self.z * o.z
}

///|
fn[T : Num] V3::cross(self : V3[T], o : V3[T]) -> V3[T] {
  {
    x: self.y * o.z - self.z * o.y,
    y: self.z * o.x - self.x * o.z,
    z: self.x * o.y - self.y * o.x,
  }
}

///|
fn[T : Num] V3::len(self : V3[T]) -> T {
  self.dot(self).root()
}

///|
fn[T : Num] V3::scale(self : V3[T], s : T) -> V3[T] {
  { x: self.x * s, y: self.y * s, z: self.z * s, }
}

///|
fn[T] V3::xyz(self : V3[T]) -> Array[T] {
  [self.x, self.y, self.z]
}

///|
impl[T : Num] Add for V3[T] with fn add(self, o) {
  { x: self.x + o.x, y: self.y + o.y, z: self.z + o.z, }
}

///|
impl[T : Num] Sub for V3[T] with fn sub(self, o) {
  { x: self.x - o.x, y: self.y - o.y, z: self.z - o.z, }
}

///|
/// A length used as a weight: its value, without derivatives.
fn[T : Num] weight(l : T) -> T {
  T::num(fmax(l.val(), 1.0e-9))
}

///|
/// The weight two directions are compared with in millimetres: the geometric mean of
/// their lengths, as a constant.
fn[T : Num] weight_of_two(u : V3[T], v : V3[T]) -> T {
  weight((u.len() * v.len()).root())
}

///|
/// `v` made as long as 1; one of nothing stays so.
fn[T : Num] unit3(v : V3[T]) -> V3[T] {
  let n = v.len()
  v.scale(T::num(1.0) / (if n.val() > 1.0e-12 { n } else { T::num(1.0e-12) }))
}

///|
/// The centre of the circle through three points.
fn[T : Num] circumcenter3(a : V3[T], b : V3[T], c : V3[T]) -> V3[T] {
  let u = b - a
  let v = c - a
  let n = u.cross(v)
  a +
  (n.cross(u).scale(v.dot(v)) + v.cross(n).scale(u.dot(u))).scale(
    T::num(0.5) / n.dot(n),
  )
}

///|
/// The radius of the circle through three points.
fn[T : Num] circumradius3(a : V3[T], b : V3[T], c : V3[T]) -> T {
  (b - a).len() *
  (c - b).len() *
  (a - c).len() /
  (T::num(2.0) * (b - a).cross(c - a).len())
}

///|
/// The offset of a point from the infinite line through `a` and `b`.
fn[T : Num] point_on_line3(p : V3[T], a : V3[T], b : V3[T]) -> Array[T] {
  let d = b - a
  let n = d.len()
  let n = if n.val() > 1.0e-12 { n } else { T::num(1.0e-12) }
  (p - a).cross(d).scale(T::num(1.0) / n).xyz()
}

///|
/// The point's height above the circle's plane, and how far it is off the circle there.
/// Circle points in a line give numbers that are not finite, which the solve refuses.
fn[T : Num] point_on_circle3(
  p : V3[T],
  a : V3[T],
  b : V3[T],
  c : V3[T],
) -> Array[T] {
  let center = circumcenter3(a, b, c)
  let n = unit3((b - a).cross(c - a))
  let d = p - center
  let h = d.dot(n)
  [h, (d - n.scale(h)).len() - (a - center).len()]
}

///|
/// A point on a line, given by two points, or on a circle, given by three.
fn[T : Num] point_on_curve3(p : V3[T], curve : ArrayView[V3[T]]) -> Array[T] {
  match curve {
    [a, b] => point_on_line3(p, a, b)
    [a, b, c] => point_on_circle3(p, a, b, c)
    _ => [T::num(@double.not_a_number)]
  }
}

///|
/// How far `m` is from the plane that halves the chord from `s` to `e`.
fn[T : Num] arc_midpoint3(s : V3[T], m : V3[T], e : V3[T]) -> T {
  let chord = e - s
  let mid = (s + e).scale(T::num(0.5))
  (m - mid).dot(unit3(chord))
}

///|
/// The signed distance from a plane with a normal of length 1.
fn[T : Num] plane_distance3(p : V3[T], origin : V3[T], normal : V3[T]) -> T {
  (p - origin).dot(normal)
}

///|
/// The signed angle of a line to a plane.
fn[T : Num] plane_angle3(start : V3[T], end : V3[T], normal : V3[T]) -> T {
  let run = end - start
  run.dot(normal).angle_from(run.cross(normal).len())
}

///|
/// A line rising at `value` radians to a plane, from 0 to a quarter turn. At a quarter
/// turn the directions are compared, which stays smooth there.
fn[T : Num] plane_angle_residual(
  start : V3[T],
  end : V3[T],
  normal : V3[T],
  reversed : Bool,
  value : Double,
) -> Array[T] {
  let run = end - start
  let u = unit3(run)
  let length = weight(run.len())
  let normal = if reversed { normal.scale(-T::num(1.0)) } else { normal }
  if value >= FRAC_PI_2 - 1.0e-9 {
    (u - normal).scale(length).xyz()
  } else {
    [(u.dot(normal).angle_from(u.cross(normal).len()) - T::num(value)) * length]
  }
}

///|
fn[T : Num] perpendicular_to_plane3(
  start : V3[T],
  end : V3[T],
  normal : V3[T],
) -> Array[T] {
  let u = end - start
  unit3(u).cross(normal).scale(weight(u.len())).xyz()
}

///|
/// The line through `a` and `b` in the plane of the circle and touching it.
fn[T : Num] line_tangent_to_circle3(
  a : V3[T],
  b : V3[T],
  c0 : V3[T],
  c1 : V3[T],
  c2 : V3[T],
) -> Array[T] {
  let center = circumcenter3(c0, c1, c2)
  let n = unit3((c1 - c0).cross(c2 - c0))
  let r = (c0 - center).len()
  let u = unit3(b - a)
  [(a - center).dot(n), (b - center).dot(n), (center - a).cross(u).len() - r]
}

///|
/// The end `near` of a line on the circle, and the line touching it there.
fn[T : Num] line_end_tangent_to_circle3(
  near : V3[T],
  far : V3[T],
  c0 : V3[T],
  c1 : V3[T],
  c2 : V3[T],
) -> Array[T] {
  let center = circumcenter3(c0, c1, c2)
  let n = unit3((c1 - c0).cross(c2 - c0))
  let on = point_on_circle3(near, c0, c1, c2)
  let dir = far - near
  let u = unit3(dir)
  let w = weight(dir.len())
  [on[0], on[1], u.dot(n) * w, u.dot(unit3(near - center)) * w]
}

///|
/// The end `near` on the line through `la` and `lb`, leaving along it towards `far`.
fn[T : Num] direction_tangent_to_line3(
  near : V3[T],
  far : V3[T],
  la : V3[T],
  lb : V3[T],
) -> Array[T] {
  let on_line = point_on_line3(near, la, lb)
  let dir = far - near
  let align = unit3(dir).cross(unit3(lb - la)).scale(weight(dir.len())).xyz()
  [..on_line, ..align]
}

///|
/// The direction, of length 1, of the arc through `s`, `m` and `e` at one of its ends.
fn[T : Num] arc_end_tangent3(
  s : V3[T],
  m : V3[T],
  e : V3[T],
  arc_end : Int32,
) -> V3[T] {
  let at = if arc_end == 0 { s } else { e }
  let n = (m - s).cross(e - s)
  let center = circumcenter3(s, m, e)
  unit3(n.cross(at - center))
}

///|
/// An arc's end on the line through `la` and `lb`, and the arc touching it there.
fn[T : Num] arc_end_tangent_to_line3(
  s : V3[T],
  m : V3[T],
  e : V3[T],
  arc_end : Int32,
  la : V3[T],
  lb : V3[T],
) -> Array[T] {
  let at = if arc_end == 0 { s } else { e }
  let on_line = point_on_line3(at, la, lb)
  let ta = arc_end_tangent3(s, m, e, arc_end)
  let align = ta.cross(unit3(lb - la)).scale(weight((e - s).len())).xyz()
  [..on_line, ..align]
}

///|
/// An arc's end on a circle, and the arc touching it there.
fn[T : Num] arc_end_tangent_to_circle3(
  s : V3[T],
  m : V3[T],
  e : V3[T],
  arc_end : Int32,
  c0 : V3[T],
  c1 : V3[T],
  c2 : V3[T],
) -> Array[T] {
  let at = if arc_end == 0 { s } else { e }
  let on = point_on_circle3(at, c0, c1, c2)
  let ta = arc_end_tangent3(s, m, e, arc_end)
  let nb = (c1 - c0).cross(c2 - c0)
  let cb = circumcenter3(c0, c1, c2)
  let tb = unit3(nb.cross(at - cb))
  let align = ta.cross(tb).scale(weight((e - s).len())).xyz()
  [..on, ..align]
}

///|
/// The end `near` on a plane, leaving along it towards `far`.
fn[T : Num] direction_tangent_to_plane3(
  near : V3[T],
  far : V3[T],
  origin : V3[T],
  normal : V3[T],
) -> Array[T] {
  let dir = far - near
  [
    plane_distance3(near, origin, normal),
    unit3(dir).dot(normal) * weight(dir.len()),
  ]
}

///|
/// An arc's end on a plane, and the arc touching it there.
fn[T : Num] arc_end_tangent_to_plane3(
  s : V3[T],
  m : V3[T],
  e : V3[T],
  arc_end : Int32,
  origin : V3[T],
  normal : V3[T],
) -> Array[T] {
  let at = if arc_end == 0 { s } else { e }
  let ta = arc_end_tangent3(s, m, e, arc_end)
  [plane_distance3(at, origin, normal), ta.dot(normal) * weight((e - s).len())]
}

///|
/// Two directions closer than this to one line, in radians, make no corner.
const NO_CORNER : Double = 1.0e-6

///|
/// The arc that rounds the corner between the segments running to `far_a` and `far_b`,
/// touching both: its end on the first, its middle and its end on the second. None when
/// there is no corner, or a segment is too short for it.
fn corner_round_fit3(
  corner : @values.Vec3,
  far_a : @values.Vec3,
  far_b : @values.Vec3,
  radius : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  let a = far_a - corner
  let b = far_b - corner
  let la = len3(a)
  let lb = len3(b)
  // A shorter segment has no direction, the floor `unit3` divides by.
  guard la > 1.0e-12 &&
    lb > 1.0e-12 &&
    @values.is_finite(la) &&
    @values.is_finite(lb) else {
    return None
  }
  let u = a.scale(1.0 / la)
  let v = b.scale(1.0 / lb)
  let angle = @det.atan2(len3(cross3(u, v)), dot3(u, v))
  if angle > PI - NO_CORNER || angle < NO_CORNER {
    return None
  }
  guard radius > 0.0 && @values.is_finite(radius) else { return None }
  let half = 0.5 * angle
  // At least 1e-6 long after the checks above, so it has a direction.
  let sum = u + v
  let bisector = sum.scale(1.0 / len3(sum))
  let setback = radius / @det.tan(half)
  let centre = corner + bisector.scale(radius / @det.sin(half))
  let on_a = corner + u.scale(setback)
  let middle = centre - bisector.scale(radius)
  let on_b = corner + v.scale(setback)
  guard @values.is_finite(setback) &&
    on_a.is_finite() &&
    middle.is_finite() &&
    on_b.is_finite() &&
    !(setback >= la || setback >= lb) else {
    return None
  }
  Some((on_a, middle, on_b))
}

///|
/// Do two points lie farther apart than `least`.
fn distinct_points3(a : @values.Vec3, b : @values.Vec3, least : Double) -> Bool {
  let d = len3(a - b)
  @values.is_finite(d) && d > least
}

///|
/// Three points a third of a turn apart on a circle with the axes `x` and `y`.
fn circle_points3(
  c : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  radius : Double,
  from : Double,
) -> Array[@values.Vec3] {
  [0.0, 1.0, 2.0].map(k => {
    let t = from + k * @values.TAU / 3.0
    c + x.scale(radius * @det.cos(t)) + y.scale(radius * @det.sin(t))
  })
}

///|
/// A point of the sketch through its plane.
fn plane_point3(plane : @values.Plane, p : @values.Vec2) -> @values.Vec3 {
  plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y)
}

///|
/// Three points on the circle of a planar arc about `c`, the first one `start`.
fn arc_circle_points3(
  c : @values.Vec2,
  start : @values.Vec2,
  plane : @values.Plane,
) -> Array[@values.Vec3] {
  let dx = start.x - c.x
  let dy = start.y - c.y
  let radius = (dx * dx + dy * dy).sqrt()
  circle_points3(
    plane_point3(plane, c),
    plane.x,
    plane.y,
    radius,
    @det.atan2(dy, dx),
  )
}

///|
fn dot3(a : @values.Vec3, b : @values.Vec3) -> Double {
  @geom.Vec3Geom::dot(a, b)
}

///|
fn cross3(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @geom.Vec3Geom::cross(a, b)
}

///|
fn len3(a : @values.Vec3) -> Double {
  @geom.Vec3Geom::len(a)
}

///|
fn dist3(a : @values.Vec3, b : @values.Vec3) -> Double {
  @geom.Vec3Geom::dist(a, b)
}
