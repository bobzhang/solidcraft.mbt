// New in this port: the names this package uses on other packages' types.

///|
using @values {type Vec2, type Vec3, vec3, vec3_zero}

///|
extend Vec3 with @geom.Vec3Geom::{cross, dot, len, normalized}

///|
const PI : Double = 3.141592653589793

///|
fn clamp1(x : Double) -> Double {
  x.max(-1.0).min(1.0)
}

///|
/// How far `p` is from the stretch from `a` to `b`.
fn off_stretch(p : Vec3, a : Vec3, b : Vec3) -> Double {
  let d = b - a
  let l = d.dot(d)
  let t = if l > 0.0 { ((p - a).dot(d) / l).max(0.0).min(1.0) } else { 0.0 }
  (p - (a + d.scale(t))).len()
}
