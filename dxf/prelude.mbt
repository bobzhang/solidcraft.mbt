// DXF files: the AutoCAD 2000 writer, the plain R12 one, and how paths become their shapes.

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  normalized,
  perp,
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, normalized}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  derivative,
  distance_to,
  end,
  point_at,
  reversed,
  start,
}

///|
using @values {type Vec2, type Vec3, type Seg2, vec2}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// Why a file can't be written, as the original says it.
#derive(Eq, @debug.Debug)
pub(all) suberror DxfError {
  Invalid(String)
}

///|
/// The words of the refusal.
pub fn DxfError::message(self : DxfError) -> String {
  let Invalid(why) = self
  why
}

///|
pub impl Show for DxfError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
fn fmin(a : Double, b : Double) -> Double {
  if a.is_nan() || b < a {
    b
  } else {
    a
  }
}

///|
fn fmax(a : Double, b : Double) -> Double {
  if a.is_nan() || b > a {
    b
  } else {
    a
  }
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
/// ±1 by the sign, 1 for 0 (Rust's `signum`).
fn signum(v : Double) -> Double {
  if v < 0.0 {
    -1.0
  } else {
    1.0
  }
}

///|
fn sum(values : Array[Double]) -> Double {
  values.fold(init=0.0, (a, b) => a + b)
}

///|
/// The point at `angle` on the unit circle.
fn from_angle(angle : Double) -> Vec2 {
  let (sin, cos) = @det.sin_cos(angle)
  vec2(cos, sin)
}

///|
/// A finite number with `decimals` decimals, as Rust's `{:.*}` writes it: rounded from its exact
/// value, a tie to the even digit, the minus sign kept on a zero.
pub fn fixed(x : Double, decimals : Int32) -> String {
  let bits = x.abs().reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  let fraction = bits & 0xFFFFFFFFFFFFFUL
  // `x` is `mantissa` × 2^`power`, exactly.
  let (mantissa, power) = if exponent == 0 {
    (fraction, -1074)
  } else {
    (fraction | 0x10000000000000UL, exponent - 1075)
  }
  let scaled = @bigint.BigInt::from_uint64(mantissa) *
    10N.pow(@bigint.BigInt::from_int(decimals))
  let whole = if power >= 0 {
    scaled << power
  } else {
    let down = scaled >> -power
    let rest = scaled - (down << -power)
    let order = rest.compare(1N << (-power - 1))
    if order > 0 || (order == 0 && !(down % 2N).is_zero()) {
      down + 1N
    } else {
      down
    }
  }
  let sign = if x.reinterpret_as_int64() < 0L { "-" } else { "" }
  let digits = whole.to_string()
  if decimals == 0 {
    return sign + digits
  }
  let digits = digits.pad_start(decimals + 1, '0')
  let point = digits.length() - decimals
  "\{sign}\{digits[:point]}.\{digits[point:]}"
}
