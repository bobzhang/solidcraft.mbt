// SVG drawings of a sketch.

///|
extend @values.Vec2 with @geom.Vec2Geom::{angle, dist, len}

///|
extend @values.Seg2 with @profile.Seg2Geom::{end, polyline, start}

///|
using @values {type Vec2, type Seg2, type Loop2, vec2}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// Why a drawing can't be read or written, as the original says it.
#derive(Eq, @debug.Debug)
pub(all) suberror SvgError {
  Invalid(String)
}

///|
/// The words of the refusal.
pub fn SvgError::message(self : SvgError) -> String {
  let Invalid(why) = self
  why
}

///|
pub impl Show for SvgError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
fn finite(v : Double) -> Bool {
  !v.is_nan() && !v.is_inf()
}

///|
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b.abs()
  } else {
    r
  }
}

///|
/// The point at `angle` on the unit circle.
fn from_angle(angle : Double) -> Vec2 {
  let (sin, cos) = @det.sin_cos(angle)
  vec2(cos, sin)
}

///|
using @dxf {type Geom}
