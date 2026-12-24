// Ported from solidcore-kernel/src/geom/vector3d.rs, geom/axis2_placement.rs,
// geom/tol.rs and math.rs: the parts the primitives use.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot}

///|
using @values {type Vec2, type Vec3}

///|
using @geom {type HPoint}

///|
/// `SM_EFF_ZERO`: the kernel's numeric zero.
const EFF_ZERO : Double = 1.0e-12

///|
const EFF_ZERO_DEG : Double = 1.0e-4

///|
const EFF_ZERO_SQRT : Double = 1.0e-6

///|
const PI : Double = 3.141592653589793

///|
const EPSILON : Double = 2.220446049250313e-16

///|
const TAU : Double = 6.283185307179586

///|
/// The tolerance a new body is made with.
const BODY_TOL : Double = 1.0e-5

///|
let vec_zero : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }

///|
let vec_x : Vec3 = { x: 1.0, y: 0.0, z: 0.0, }

///|
let vec_y : Vec3 = { x: 0.0, y: 1.0, z: 0.0, }

///|
let vec_z : Vec3 = { x: 0.0, y: 0.0, z: 1.0, }

///|
fn vec(x : Double, y : Double, z : Double) -> Vec3 {
  { x, y, z, }
}

///|
/// Rust's `f64::max`: the other number where one is not a number.
fn fmax(a : Double, b : Double) -> Double {
  if a.is_nan() || a < b {
    b
  } else {
    a
  }
}

///|
/// Rust's `f64::min`.
fn fmin(a : Double, b : Double) -> Double {
  if a.is_nan() || a > b {
    b
  } else {
    a
  }
}

///|
/// `v * d`.
fn times(v : Vec3, d : Double) -> Vec3 {
  { x: v.x * d, y: v.y * d, z: v.z * d, }
}

///|
/// `v / d`.
fn over(v : Vec3, d : Double) -> Vec3 {
  { x: v.x / d, y: v.y / d, z: v.z / d, }
}

///|
fn finite_vec(v : Vec3) -> Bool {
  finite(v.x) && finite(v.y) && finite(v.z)
}

///|
fn finite(x : Double) -> Bool {
  !(x.is_nan() || x.is_inf())
}

///|
/// The distance between two points, summed as `N_DistPtPt` does.
fn dist(a : Vec3, b : Vec3) -> Double {
  @geom.vector_length(a - b)
}

///|
/// `alpha * a + beta * b`.
fn combine(alpha : Double, a : Vec3, beta : Double, b : Vec3) -> Vec3 {
  {
    x: alpha * a.x + beta * b.x,
    y: alpha * a.y + beta * b.y,
    z: alpha * a.z + beta * b.z,
  }
}

///|
/// `p + alpha * v`.
fn along(p : Vec3, alpha : Double, v : Vec3) -> Vec3 {
  { x: p.x + alpha * v.x, y: p.y + alpha * v.y, z: p.z + alpha * v.z, }
}

///|
/// The NURBS library's `normalize`: a product with `1 / |a|`.
fn normalize(a : Vec3) -> Vec3 {
  let i = 1.0 / @geom.vector_length(a)
  { x: i * a.x, y: i * a.y, z: i * a.z, }
}

///|
/// `ccw_angle_between`: the signed angle from `start` to `end` about `axis`.
fn ccw_angle(axis : Vec3, start : Vec3, end : Vec3) -> Double {
  let a = axis.cross(start).cross(axis)
  if @geom.vector_length_squared(a) < 100.0 * 1.0e-24 {
    return 0.0
  }
  let b = axis.cross(end).cross(axis)
  if @geom.vector_length_squared(b) < 100.0 * 1.0e-24 {
    return 0.0
  }
  let angle = @geom.vector_angle_between(a, b, 1.0e-24).unwrap_or(0.0)
  if a.cross(b).dot(axis) < 0.0 {
    -angle
  } else {
    angle
  }
}

///|
/// `line_closest_point`: how far along the axis `p` is, `axis` a unit vector.
fn axial_of(base : Vec3, axis : Vec3, p : Vec3) -> Double {
  (p - base).dot(axis) / axis.dot(axis)
}

///|
/// A right-handed frame, `Axis2Placement`.
priv struct Placement {
  origin : Vec3
  x : Vec3
  y : Vec3
}

///|
/// `set_canonical`: the axes made unit and square where they are not already.
fn Placement::new(origin : Vec3, x_axis : Vec3, y_axis : Vec3) -> Placement {
  let unit = (a : Vec3) => {
    if (a.dot(a) - 1.0).abs() > EFF_ZERO / 100.0 {
      @geom.unit_or_z(a)
    } else {
      a
    }
  }
  let x = unit(x_axis)
  let y = unit(y_axis)
  if x.dot(y).abs() > EFF_ZERO {
    let square = Some(@geom.unit_ortho_vectors(x_axis, Some(y_axis))) catch {
      _ => None
    }
    if square is Some((x, y, _)) {
      return { origin, x, y, }
    }
  }
  { origin, x, y, }
}

///|
/// `set_step_canonical`: from the z axis and the direction x is nearest.
fn Placement::about(origin : Vec3, z : Vec3, reference : Vec3) -> Placement? {
  let (_, x, y) = @geom.unit_ortho_vectors(z, Some(reference)) catch {
    _ => return None
  }
  Some({ origin, x, y, })
}

///|
fn Placement::z(self : Placement) -> Vec3 {
  @geom.unit_or_z(self.x.cross(self.y))
}

///|
/// `transform_axis2_placement`: `inner` carried by `self`'s place in `outer`.
fn Placement::carried(self : Placement, outer : Placement) -> Placement {
  let z = outer.z()
  let { x: ix, y: iy, origin: io, } = outer
  let move_ = (m : Vec3) => {
    vec(
      m.x * ix.x + m.y * iy.x + m.z * z.x,
      m.x * ix.y + m.y * iy.y + m.z * z.y,
      m.x * ix.z + m.y * iy.z + m.z * z.z,
    )
  }
  { origin: move_(self.origin) + io, x: move_(self.x), y: move_(self.y), }
}

///|
/// `rotate_about_axis_at_point`.
fn Placement::turned(
  self : Placement,
  angle : Double,
  center : Vec3,
  axis : Vec3,
) -> Placement {
  let a = @geom.vector_unit(axis).unwrap_or(vec_x)
  let s = @det.sin(angle)
  let c = @det.cos(angle)
  let t = 1.0 - c
  let x = @geom.unit_or_z(
    vec(t * a.x * a.x + c, t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y),
  )
  let y = @geom.unit_or_z(
    vec(t * a.y * a.x - s * a.z, t * a.y * a.y + c, t * a.y * a.z + s * a.x),
  )
  let y = @geom.unit_or_z(x.cross(y).cross(x))
  let turn = Placement::new(vec_zero, x, y)
  let moved = { ..self, origin: self.origin + -center, }
  let moved = moved.carried(turn)
  { ..moved, origin: moved.origin + center, }
}

///|
/// The point at a local `(x, y, z)`.
fn Placement::point(self : Placement, p : Vec3) -> Vec3 {
  let (x, y, z) = (self.x, self.y, self.z())
  let o = self.origin
  {
    x: o.x + p.x * x.x + p.y * y.x + p.z * z.x,
    y: o.y + p.x * x.y + p.y * y.y + p.z * z.y,
    z: o.z + p.x * x.z + p.y * y.z + p.z * z.z,
  }
}

///|
/// The point at a local `(x, y, z)`, summed as a matrix product (`CPoint::transform`).
fn Placement::matrix_point(self : Placement, p : Vec3) -> Vec3 {
  let (x, y, z) = (self.x, self.y, self.z())
  let o = self.origin
  {
    x: p.x * x.x + p.y * y.x + p.z * z.x + o.x,
    y: p.x * x.y + p.y * y.y + p.z * z.y + o.y,
    z: p.x * x.z + p.y * y.z + p.z * z.z + o.z,
  }
}

///|
/// The numeric zero scaled to a number's size (`GetScaledZero`).
fn scaled_zero(a : Double) -> Double {
  EFF_ZERO * (1.0 + a.abs())
}

///|
fn scaled_zero2(a : Double, b : Double) -> Double {
  let (x, y) = (scaled_zero(a), scaled_zero(b))
  if x > y {
    x
  } else {
    y
  }
}

///|
/// `n` roundings' relative error bound (`gamma`).
fn gamma(n : Int32) -> Double {
  let nu = n.to_double() * @geom.UNIT_ROUNDOFF
  nu / (1.0 - nu)
}

///|
/// `SM_ARE_SAME`: equal to the zero of the larger of the two.
fn are_same(a : Double, b : Double) -> Bool {
  (a - b).abs() <= scaled_zero2(a, b)
}

///|
#derive(Eq)
priv struct Span {
  lo : Double
  hi : Double
}

///|
fn Span::length(self : Span) -> Double {
  self.hi - self.lo
}

///|
fn Span::mid(self : Span) -> Double {
  (self.hi + self.lo) / 2.0
}

///|
/// The value a fraction `t` along, the ends exact.
fn Span::at(self : Span, t : Double) -> Double {
  if t == 0.0 {
    self.lo
  } else if t == 1.0 {
    self.hi
  } else {
    self.lo + t * (self.hi - self.lo)
  }
}

///|
fn Span::clamp(self : Span, v : Double) -> Double {
  if v < self.lo {
    self.lo
  } else if v > self.hi {
    self.hi
  } else {
    v
  }
}

///|
fn Span::same(self : Span, o : Span) -> Bool {
  are_same(self.lo, o.lo) && are_same(self.hi, o.hi)
}

///|
/// The frame moved by `t`, summed as `transform_axis2_placement` sums it: the zeros of its
/// axes lose their signs.
fn Placement::moved(self : Placement, t : Vec3) -> Placement {
  self.carried({ origin: t, x: vec_x, y: { x: 0.0, y: 1.0, z: 0.0, }, })
}

///|
/// A number as Rust's `{}` writes it: the shortest decimal that reads back, written out
/// in full, a whole value without `.0`.
fn shown(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  let sign = if x.reinterpret_as_int64() < 0L { "-" } else { "" }
  if x.is_inf() {
    return sign + "inf"
  }
  let s = x.abs().to_string()
  guard s.split_once("e") is Some((mantissa, power)) else {
    return match s.strip_suffix(".0") {
      Some(whole) => "\{sign}\{whole}"
      None => sign + s
    }
  }
  let power = @string.parse_int(power) catch { _ => return sign + s }
  let (whole, fraction) = mantissa.split_once(".").unwrap_or((mantissa, ""))
  let fraction = if fraction == "0" { "" } else { fraction.to_owned() }
  let digits = "\{whole}\{fraction}"
  // Where the point goes in `digits`.
  let point = whole.length() + power
  if point <= 0 {
    "\{sign}0.\{"0".repeat(-point)}\{digits}"
  } else if point >= digits.length() {
    "\{sign}\{digits}\{"0".repeat(point - digits.length())}"
  } else {
    "\{sign}\{digits[:point]}.\{digits[point:]}"
  }
}
