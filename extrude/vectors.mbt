// Ported from solidcore-kernel/src/math.rs, geom/tol.rs, geom/extent1d.rs and
// the parts of geom/vector3d.rs that an extrusion uses.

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
const PI : Double = 3.141592653589793

///|
/// The body tolerance a new body is made with (the zone tolerance).
const BODY_TOL : Double = 1.0e-5

///|
let axis_x : Vec3 = { x: 1.0, y: 0.0, z: 0.0, }

///|
let axis_y : Vec3 = { x: 0.0, y: 1.0, z: 0.0, }

///|
let axis_z : Vec3 = { x: 0.0, y: 0.0, z: 1.0, }

///|
/// The larger of two numbers; the other one where one is not a number.
fn fmax(a : Double, b : Double) -> Double {
  if a.is_nan() || a < b {
    b
  } else {
    a
  }
}

///|
/// The smaller of two numbers; the other one where one is not a number.
fn fmin(a : Double, b : Double) -> Double {
  if a.is_nan() || a > b {
    b
  } else {
    a
  }
}

///|
/// The largest absolute coordinate (`max_dimension`).
fn max_dimension(v : Vec3) -> Double {
  let (x, y, z) = (v.x.abs(), v.y.abs(), v.z.abs())
  let d = if x > y { x } else { y }
  if z > d {
    z
  } else {
    d
  }
}

///|
/// `sqrt((a - b)²)` summed the kernel's way.
fn distance(a : Vec3, b : Vec3) -> Double {
  let s = (a.x - b.x) * (a.x - b.x) +
    (a.y - b.y) * (a.y - b.y) +
    (a.z - b.z) * (a.z - b.z)
  if s <= 0.0 {
    0.0
  } else {
    s.sqrt()
  }
}

///|
/// `p + a * v`.
fn along(p : Vec3, a : Double, v : Vec3) -> Vec3 {
  { x: p.x + a * v.x, y: p.y + a * v.y, z: p.z + a * v.z, }
}

///|
/// `a * p + b * q`.
fn combine(a : Double, p : Vec3, b : Double, q : Vec3) -> Vec3 {
  { x: a * p.x + b * q.x, y: a * p.y + b * q.y, z: a * p.z + b * q.z, }
}

///|
/// The unit vector of the NURBS library, which multiplies by `1 / |v|`.
fn unit_by_product(v : Vec3) -> Vec3 {
  let i = 1.0 / @geom.vector_length(v)
  { x: i * v.x, y: i * v.y, z: i * v.z, }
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
/// The unit vector, `z` for one of no length (`unitize_or_z`).
fn unit_or_z(v : Vec3) -> Vec3 {
  @geom.vector_unit(v).unwrap_or(axis_z)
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
