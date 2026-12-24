// origin: FreeBSD /usr/src/lib/msun/src/: e_exp.c, s_expm1.c, as musl and
// the Rust libm crate arrange them.
//
// ====================================================
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
//
// Developed at SunPro, a Sun Microsystems, Inc. business.
// Permission to use, copy, modify, and distribute this
// software is freely granted, provided that this notice
// is preserved.
// ====================================================
//
// e_exp.c: Copyright (C) 2004 by Sun Microsystems, Inc. All rights reserved.
// Permission to use, copy, modify, and distribute this software is freely
// granted, provided that this notice is preserved.

///|
const LN2_HI : Double = 6.93147180369123816490e-01 // 0x3fe62e42, 0xfee00000

///|
const LN2_LO : Double = 1.90821492927058770002e-10 // 0x3dea39ef, 0x35793c76

///|
const INV_LN2 : Double = 1.44269504088896338700e+00 // 0x3ff71547, 0x652b82fe

///|
const P1 : Double = 1.66666666666666019037e-01 // 0x3FC55555, 0x5555553E

///|
const P2 : Double = -2.77777777770155933842e-03 // 0xBF66C16C, 0x16BEBD93

///|
const P3 : Double = 6.61375632143793436117e-05 // 0x3F11566A, 0xAF25DE2C

///|
const P4 : Double = -1.65339022054652515390e-06 // 0xBEBBBD41, 0xC5D26BF1

///|
const P5 : Double = 4.13813679705723846039e-08 // 0x3E663769, 0x72BEA4D0

///|
/// `e^x`.
pub fn exp(x : Double) -> Double {
  let hx = high_word(x) & 0x7fffffffU
  let negative = is_negative(x)
  if hx >= 0x4086232bU {
    // |x| >= 708.39 or NaN
    if x.is_nan() {
      return x
    }
    if x > 709.782712893383973096 {
      return @double.infinity
    }
    if x < -745.13321910194110842 {
      return 0.0
    }
  }
  // x = hi - lo + k ln 2, |hi - lo| <= 0.5 ln 2
  let (k, hi, lo) = if hx > 0x3fd62e42U {
    // |x| > 0.5 ln 2
    let k = if hx >= 0x3ff0a2b2U {
      // |x| >= 1.5 ln 2
      (INV_LN2 * x + (if negative { -0.5 } else { 0.5 })).to_int()
    } else if negative {
      -1
    } else {
      1
    }
    let dk = k.to_double()
    (k, x - dk * LN2_HI, dk * LN2_LO)
  } else if hx > 0x3e300000U {
    (0, x, 0.0) // |x| > 2^-28
  } else {
    return 1.0 + x
  }
  let x = if k == 0 { x } else { hi - lo }
  let xx = x * x
  let c = x - xx * (P1 + xx * (P2 + xx * (P3 + xx * (P4 + xx * P5))))
  let y = 1.0 + (x * c / (2.0 - c) - lo + hi)
  if k == 0 {
    y
  } else {
    scalbn(y, k)
  }
}

///|
const Q1 : Double = -3.33333333333331316428e-02 // 0xBFA11111, 0x111110F4

///|
const Q2 : Double = 1.58730158725481460165e-03 // 0x3F5A01A0, 0x19FE5585

///|
const Q3 : Double = -7.93650757867487942473e-05 // 0xBF14CE19, 0x9EAADBB7

///|
const Q4 : Double = 4.00821782732936239552e-06 // 0x3ED0CFCA, 0x86E65239

///|
const Q5 : Double = -2.01099218183624371326e-07 // 0xBE8AFDB7, 0x6E09C32D

///|
/// `e^x - 1`, accurate near 0.
pub fn exp_m1(x : Double) -> Double {
  let hx = high_word(x) & 0x7fffffffU
  let negative = is_negative(x)
  if hx >= 0x4043687AU {
    // |x| >= 56 ln 2 or NaN
    if x.is_nan() {
      return x
    }
    if negative {
      return -1.0
    }
    if x > 7.09782712893383973096e+02 {
      return @double.infinity
    }
  }
  let mut x = x
  let mut k = 0
  let mut c = 0.0
  if hx > 0x3fd62e42U {
    // |x| > 0.5 ln 2
    let (hi, lo) = if hx < 0x3FF0A2B2U {
      // |x| < 1.5 ln 2
      if negative {
        k = -1
        (x + LN2_HI, -LN2_LO)
      } else {
        k = 1
        (x - LN2_HI, LN2_LO)
      }
    } else {
      k = (INV_LN2 * x + (if negative { -0.5 } else { 0.5 })).to_int()
      let t = k.to_double()
      (x - t * LN2_HI, t * LN2_LO)
    }
    x = hi - lo
    c = hi - x - lo
  } else if hx < 0x3c900000U {
    return x // |x| < 2^-54
  }
  // x is now in the primary range
  let hfx = 0.5 * x
  let hxs = x * hfx
  let r1 = 1.0 + hxs * (Q1 + hxs * (Q2 + hxs * (Q3 + hxs * (Q4 + hxs * Q5))))
  let t = 3.0 - r1 * hfx
  let e = hxs * ((r1 - t) / (6.0 - x * t))
  if k == 0 {
    return x - (x * e - hxs)
  }
  let e = x * (e - c) - c - hxs
  // exp(x) ~ 2^k (x - e + 1)
  if k == -1 {
    return 0.5 * (x - e) - 0.5
  }
  if k == 1 {
    return if x < -0.25 { -2.0 * (e - (x + 0.5)) } else { 1.0 + 2.0 * (x - e) }
  }
  let two_pow_k = ((0x3ff + k).to_uint64() << 52).reinterpret_as_double()
  if k < 0 || k > 56 {
    // suffices to return exp(x) - 1
    let y = x - e + 1.0
    let y = if k == 1024 { y * 2.0 * 0x1.0p1023 } else { y * two_pow_k }
    return y - 1.0
  }
  let two_pow_neg_k = ((0x3ff - k).to_uint64() << 52).reinterpret_as_double()
  if k < 20 {
    (x - e + (1.0 - two_pow_neg_k)) * two_pow_k
  } else {
    (x - (e + two_pow_neg_k) + 1.0) * two_pow_k
  }
}
