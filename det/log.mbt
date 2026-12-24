// origin: FreeBSD /usr/src/lib/msun/src/: e_log.c, s_log1p.c, e_log2.c,
// e_log10.c and k_log.h, as musl and the Rust libm crate arrange them.
//
// ====================================================
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
//
// Developed at SunPro, a Sun Microsystems, Inc. business.
// Permission to use, copy, modify, and distribute this
// software is freely granted, provided that this notice
// is preserved.
// ====================================================

///|
const LG1 : Double = 6.666666666666735130e-01 // 3FE55555 55555593

///|
const LG2 : Double = 3.999999999940941908e-01 // 3FD99999 9997FA04

///|
const LG3 : Double = 2.857142874366239149e-01 // 3FD24924 94229359

///|
const LG4 : Double = 2.222219843214978396e-01 // 3FCC71C5 1D8E78AF

///|
const LG5 : Double = 1.818357216161805012e-01 // 3FC74664 96CB03DE

///|
const LG6 : Double = 1.531383769920937332e-01 // 3FC39A09 D078C69F

///|
const LG7 : Double = 1.479819860511658591e-01 // 3FC2F112 DF3E5244

///|
/// The even and odd terms of `(log(1+s) - log(1-s)) / s - 2`.
fn log_poly(s : Double) -> Double {
  let z = s * s
  let w = z * z
  let t1 = w * (LG2 + w * (LG4 + w * LG6))
  let t2 = z * (LG1 + w * (LG3 + w * (LG5 + w * LG7)))
  t2 + t1
}

///|
/// The logarithm of an argument that needs no reduction: zeros, negatives,
/// infinity, NaN and 1.
fn log_special(x : Double) -> Double? {
  if x.is_nan() || x < 0.0 {
    Some(@double.not_a_number)
  } else if x == 0.0 {
    Some(@double.neg_infinity)
  } else if x == @double.infinity {
    Some(x)
  } else if x == 1.0 {
    Some(0.0)
  } else {
    None
  }
}

///|
/// A positive finite `x` as `2^k (1 + f)`, `1 + f` in
/// `[sqrt(2)/2, sqrt(2)]`: `(k, f)`.
fn log_reduce(x : Double) -> (Double, Double) {
  let mut x = x
  let mut k = 0
  if high_word(x) < 0x00100000U {
    // subnormal number, scale x up
    k = -54
    x *= 0x1.0p54
  }
  let hx = high_word(x) + (0x3ff00000U - 0x3fe6a09eU)
  k += (hx >> 20).reinterpret_as_int() - 0x3ff
  let x = with_high_word(x, (hx & 0x000fffffU) + 0x3fe6a09eU)
  (k.to_double(), x - 1.0)
}

///|
/// The natural logarithm.
pub fn ln(x : Double) -> Double {
  if log_special(x) is Some(y) {
    return y
  }
  let (dk, f) = log_reduce(x)
  let hfsq = 0.5 * f * f
  let s = f / (2.0 + f)
  let r = log_poly(s)
  s * (hfsq + r) + dk * LN2_LO - hfsq + f + dk * LN2_HI
}

///|
/// `ln(1 + x)`, accurate near 0.
pub fn ln_1p(x : Double) -> Double {
  let hx = high_word(x)
  let mut c = 0.0
  let mut f = 0.0
  let mut dk = 0.0
  let mut reduce = true
  if hx < 0x3fda827aU || hx >> 31 != 0U {
    // 1 + x < sqrt(2)+
    if hx >= 0xbff00000U {
      // x <= -1 or a negative NaN
      return if x == -1.0 { @double.neg_infinity } else { @double.not_a_number }
    }
    if hx << 1 < 0x3ca00000U << 1 {
      return x // |x| < 2^-53
    }
    if hx <= 0xbfd2bec4U {
      // sqrt(2)/2- <= 1 + x < sqrt(2)+
      reduce = false
      f = x
    }
  } else if hx >= 0x7ff00000U {
    return x
  }
  if reduce {
    let u = 1.0 + x
    let hu = high_word(u) + (0x3ff00000U - 0x3fe6a09eU)
    let k = (hu >> 20).reinterpret_as_int() - 0x3ff
    // the correction ~ log(1+x) - log(u), avoiding underflow in c / u
    if k < 54 {
      c = (if k >= 2 { 1.0 - (u - x) } else { x - (u - 1.0) }) / u
    }
    f = with_high_word(u, (hu & 0x000fffffU) + 0x3fe6a09eU) - 1.0
    dk = k.to_double()
  }
  let hfsq = 0.5 * f * f
  let s = f / (2.0 + f)
  let r = log_poly(s)
  s * (hfsq + r) + (dk * LN2_LO + c) - hfsq + f + dk * LN2_HI
}

///|
const IVLN2_HI : Double = 1.44269504072144627571e+00 // 0x3ff71547, 0x65200000

///|
const IVLN2_LO : Double = 1.67517131648865118353e-10 // 0x3de705fc, 0x2eefa200

///|
const IVLN10_HI : Double = 4.34294481878168880939e-01 // 0x3fdbcb7b, 0x15200000

///|
const IVLN10_LO : Double = 2.50829467116452752298e-11 // 0x3dbb9438, 0xca9aadd5

///|
const LOG10_2_HI : Double = 3.01029995663611771306e-01 // 0x3FD34413, 0x509F6000

///|
const LOG10_2_LO : Double = 3.69423907715893078616e-13 // 0x3D59FEF3, 0x11F12B36

///|
/// `log(1 + f)` as `hi + lo`, `hi` short enough to be multiplied exactly by
/// a constant of 32 bits.
fn log_hi_lo(f : Double) -> (Double, Double) {
  let hfsq = 0.5 * f * f
  let s = f / (2.0 + f)
  let r = log_poly(s)
  let hi = clear_low_word(f - hfsq)
  (hi, f - hi - hfsq + s * (hfsq + r))
}

///|
/// The base-2 logarithm.
pub fn log2(x : Double) -> Double {
  if log_special(x) is Some(y) {
    return y
  }
  let (y, f) = log_reduce(x)
  let (hi, lo) = log_hi_lo(f)
  let val_hi = hi * IVLN2_HI
  let val_lo = (lo + hi) * IVLN2_LO + lo * IVLN2_HI
  let w = y + val_hi
  val_lo + (y - w + val_hi) + w
}

///|
/// The base-10 logarithm.
pub fn log10(x : Double) -> Double {
  if log_special(x) is Some(y) {
    return y
  }
  let (dk, f) = log_reduce(x)
  let (hi, lo) = log_hi_lo(f)
  let val_hi = hi * IVLN10_HI
  let y = dk * LOG10_2_HI
  let val_lo = dk * LOG10_2_LO + (lo + hi) * IVLN10_LO + lo * IVLN10_HI
  let w = y + val_hi
  val_lo + (y - w + val_hi) + w
}
