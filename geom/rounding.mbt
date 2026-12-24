// The rounding helpers of `interval/rounded.rs`: how far a computed end is
// moved outward past its rounding error.

///|
/// The unit roundoff of a double, `2^-53`, for rounding to nearest
/// (`interval::UNIT`).
pub const UNIT_ROUNDOFF : Double = 1.1102230246251565e-16

///|
/// `f64::EPSILON`, `2^-52`.
const EPSILON : Double = 2.220446049250313e-16

///|
/// `gamma_n = n u / (1 - n u)` with `u` = `UNIT_ROUNDOFF`: the relative error
/// bound of a chain of `n` correctly rounded floating operations.
pub fn gamma(n : UInt64) -> Double {
  let nu = n.to_double() * UNIT_ROUNDOFF
  nu / (1.0 - nu)
}

///|
/// `(b < a) ? b : a` (a NaN `a` is kept).
pub fn cmin(a : Double, b : Double) -> Double {
  if b < a {
    b
  } else {
    a
  }
}

///|
/// `(a < b) ? b : a` (a NaN `a` is kept).
pub fn cmax(a : Double, b : Double) -> Double {
  if a < b {
    b
  } else {
    a
  }
}

///|
/// Moved down by twice the rounding error of an operation that gave `x`
/// (`|x| 2^-53`, or `2^-1075` below the normal range).
pub fn round_down(x : Double) -> Double {
  x - widening(x)
}

///|
/// Moved up by twice the rounding error of an operation that gave `x`.
pub fn round_up(x : Double) -> Double {
  x + widening(x)
}

///|
/// The relative part of `widening`.
const WIDEN_REL : Double = 2.3e-16

///|
/// The absolute part of `widening`.
const WIDEN_ABS : Double = 1.0e-300

///|
/// Below this, `|x| WIDEN_REL` is under the normal range.
const WIDEN_TINY : Double = 9.0e-293

///|
/// `|x| * 2.3e-16 + 1.0e-300`, bit for bit. For `0 < |x| < WIDEN_TINY` the
/// product is subnormal, which costs an Intel core a microcode assist; there it
/// is computed on numbers scaled into the normal range, as the floating
/// operations round it (`widening_tiny`).
fn widening(x : Double) -> Double {
  let a = x.abs()
  if a > 0.0 && a < WIDEN_TINY {
    return widening_tiny(a)
  }
  a * WIDEN_REL + WIDEN_ABS
}

///|
/// `2^n` for `-1022 <= n <= 1023`, exactly.
fn pow2(n : Int32) -> Double {
  ((1023 + n).to_uint64() << 52).reinterpret_as_double()
}

///|
/// Veltkamp's splitter for doubles, `2^27 + 1`.
const SPLITTER : Double = 134217729.0

///|
/// `x` as a high part of 26 bits and the rest, `x = hi + lo` exactly
/// (Veltkamp), for `|x|` under `2^995`.
fn split(x : Double) -> (Double, Double) {
  let t = SPLITTER * x
  let hi = t - (t - x)
  (hi, x - hi)
}

///|
/// `x y` as its rounded product and that product's error, `x y = p + e`
/// exactly (Dekker), for `|x|`, `|y|` under `2^995` with `|x y|` at least
/// `2^-900`.
fn two_product(x : Double, y : Double) -> (Double, Double) {
  let p = x * y
  let (xh, xl) = split(x)
  let (yh, yl) = split(y)
  (p, xh * yh - p + xh * yl + xl * yh + xl * yl)
}

///|
/// `a * b`, bit for bit. Where the product is subnormal it is the product of
/// the factors scaled into the normal range, rounded once to the subnormal grid
/// (`product_subnormal`); every other product is the floating one.
fn product(a : Double, b : Double) -> Double {
  let ba = a.reinterpret_as_uint64()
  let bb = b.reinterpret_as_uint64()
  let ea = ((ba >> 52) & 0x7ffUL).to_int()
  let eb = ((bb >> 52) & 0x7ffUL).to_int()
  // |a b| < 2^(ea + eb - 2044): under 2^-1075 (rounds to 0, no assist) for
  // ea + eb <= 969; at least 2^-1022 (normal) for ea + eb >= 1024; subnormal
  // inputs (e = 0) and infinities or NaNs (e = 0x7ff) take the floating product.
  let sum = ea + eb
  if sum < 970 || sum >= 1024 || ea == 0 || eb == 0 {
    return a * b
  }
  match product_subnormal(a, b) {
    Some(p) => p
    None => a * b
  }
}

///|
/// `x y`, positive, whose exact value is under `2^52` units of the grid it is
/// scaled to, rounded to that grid's nearest integer, ties to even: `p` is the
/// rounded product scaled to the grid and `e` the sign of the product's error.
/// The grid's half units are doubles where `p` lies, so the two roundings agree
/// except where `p` is a half unit itself and the exact product lies off it, to
/// the side `e` says.
fn grid_rounded(p : Double, e : Double) -> Double {
  // 2^52: adding it rounds a number in [0, 2^52) to an integer, ties to even
  let integer = 4503599627370496.0
  let n = p + integer - integer
  if e != 0.0 && (p - n).abs() == 0.5 {
    if e > 0.0 {
      p + 0.5
    } else {
      p - 0.5
    }
  } else {
    n
  }
}

///|
/// `product` where it may be subnormal, for normal `a`, `b` with
/// `969 < ea + eb < 1024`; `None` where the product is not under the normal
/// range after all. Both factors are scaled by `2^300`, so the product, its
/// error and the grid `2^-1074` (now `2^-474`) are normal numbers.
fn product_subnormal(a : Double, b : Double) -> Double? {
  let (p, e) = two_product(a.abs() * pow2(300), b.abs() * pow2(300))
  let units = p * pow2(474)
  if units >= pow2(52) {
    return None
  }
  let n = grid_rounded(units, e).to_uint64()
  let sign = (a.reinterpret_as_uint64() ^ b.reinterpret_as_uint64()) &
    (1UL << 63)
  Some((sign | n).reinterpret_as_double())
}

///|
/// `widening` for a positive finite `a` under `WIDEN_TINY`: `a WIDEN_REL`
/// rounded once to the subnormal grid `2^-1074` (ties to even), then its sum
/// with `WIDEN_ABS` rounded. Everything is scaled by `2^600`, so no operation
/// meets a subnormal number.
fn widening_tiny(a : Double) -> Double {
  let (p, e) = two_product(a * pow2(600), WIDEN_REL)
  let t = grid_rounded(p * pow2(474), e) * pow2(-474)
  (t + WIDEN_ABS * pow2(600)) * pow2(-600)
}
