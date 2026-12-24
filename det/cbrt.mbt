// The correctly rounded cube root.
//
// The original's is CORE-MATH's (`libm::cbrt`), which rounds correctly, so
// every correct rounding has its bits. This one takes FreeBSD's `s_cbrt.c`
// first approximation to 23 bits (its notice is below), refines it to a
// double and a correction good to about 2^-100, and where the sum is too near
// halfway between two doubles for that to decide, compares exact cubes.
//
// ====================================================
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
//
// Developed at SunPro, a Sun Microsystems, Inc. business.
// Permission to use, copy, modify, and distribute this
// software is freely granted, provided that this notice
// is preserved.
// ====================================================
// Optimized by Bruce D. Evans.

///|
/// `|1/cbrt(r) - p(r)| < 2^-23.5` for `r` the ratio of the cubes.
fn cbrt_estimate(m : Double) -> Double {
  let t = from_words(high_word(m) / 3U + 715094163U, 0U) // to 5 bits
  let r = t * t * (t / m)
  t *
  (
    1.87595182427177009643 +
    r * (-1.88497979543377169875 + r * 1.621429720105354466140) +
    r * r * r * (-0.758397934778766047437 + r * 0.145996192886612446982)
  )
}

///|
/// The cube root, correctly rounded.
pub fn cbrt(x : Double) -> Double {
  if !x.is_finite() || x == 0.0 {
    return x
  }
  // |x| = m 2^(3q), m in [1, 8)
  let mut a = x.abs()
  let mut e = exponent_field(a) - 0x3ff
  if e == -0x3ff {
    a *= 0x1.0p54
    e = exponent_field(a) - 0x3ff - 54
  }
  let q = (e + 3072) / 3 - 1024
  let bits = (a.reinterpret_as_uint64() & 0x000F_FFFF_FFFF_FFFFUL) |
    ((0x3ff + e - 3 * q).to_uint64() << 52)
  let r = cbrt_unit(bits.reinterpret_as_double())
  let r = r * ((0x3ff + q).to_uint64() << 52).reinterpret_as_double()
  if x < 0.0 {
    -r
  } else {
    r
  }
}

///|
/// `cbrt(m)` for `m` in `[1, 8)`.
fn cbrt_unit(m : Double) -> Double {
  let t = cbrt_estimate(m)
  let t = t - (t * t * t - m) / (3.0 * t * t)
  let t = t - (t * t * t - m) / (3.0 * t * t)
  // the residual m - t^3 to twice the precision, and Newton's step from it
  let (s, se) = two_prod(t, t)
  let (c, ce) = two_prod(s, t)
  let step = (m - c - ce - se * t) / (3.0 * s)
  let hi = t + step
  let lo = step - (hi - t)
  // the result is in [1, 2], where half an ulp is 2^-53
  if (lo.abs() - 0x1.0p-53).abs() < 0x1.0p-90 {
    cbrt_break_tie(m, hi, lo > 0.0)
  } else {
    hi
  }
}

///|
/// The nearer to `cbrt(m)` of `hi` and its neighbour, above it if `above`:
/// the cube of the point halfway between them, 54 bits times 2^-53, against
/// `m`, exactly. (It is never equal: that cube has 160 significant bits.)
fn cbrt_break_tie(m : Double, hi : Double, above : Bool) -> Double {
  let ulp = 0x1.0p-52
  let doubled = (hi * 0x1.0p53).to_uint64()
  let half = if above { doubled + 1UL } else { doubled - 1UL }
  let (lower, upper) = if above { (hi, hi + ulp) } else { (hi - ulp, hi) }
  // half^3 in three words
  let (h, l) = mul_wide(half, half)
  let (c1, w0) = mul_wide(l, half)
  let (c2, t) = mul_wide(h, half)
  let w1 = t + c1
  let w2 = c2 + (if w1 < t { 1UL } else { 0UL })
  // m 2^159 = (m 2^52) 2^107
  let mi = (m * 0x1.0p52).to_uint64()
  let m1 = mi << 43
  let m2 = mi >> 21
  let root_is_above = m2 > w2 ||
    (m2 == w2 && (m1 > w1 || (m1 == w1 && w0 == 0UL)))
  if root_is_above {
    upper
  } else {
    lower
  }
}
