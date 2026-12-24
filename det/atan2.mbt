// `atan2` to within one ulp, the same bits on every platform.
//
// The libm crate's `atan2` (FreeBSD's) rounds `y / x` before taking its
// arctangent, and so is off by up to 1.44 ulps. Here the quotient, the
// reduced argument and the sum with the reduction's angle are carried as two
// doubles (an unevaluated sum `hi + lo`, made with exact transformations),
// and the result is rounded once at the end: within 0.69 ulp on the
// original's 2,000,000 sampled arguments.
//
// Zeros, infinities, NaNs and quotients beyond `2^60` either way go to
// FreeBSD's, which is exact or within half an ulp there.
//
// The polynomial is FreeBSD's `s_atan.c`, and `libm_atan2` its `e_atan2.c`:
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
/// `pi - PI`.
const PI_LO : Double = 1.2246467991473531772E-16 // 0x3CA1A626, 0x33145C07

///|
const PI : Double = 3.1415926535897931160E+00 // 0x400921FB, 0x54442D18

///|
/// The libm crate's `atan2`.
fn libm_atan2(y : Double, x : Double) -> Double {
  if x.is_nan() || y.is_nan() {
    return @double.not_a_number
  }
  if x == 1.0 {
    return atan(y)
  }
  let y_neg = is_negative(y)
  let x_neg = is_negative(x)
  let signed = (v : Double) => if y_neg { -v } else { v }
  if y == 0.0 {
    return if x_neg { signed(PI) } else { y }
  }
  if x == 0.0 {
    return signed(PI / 2.0)
  }
  let ix = high_word(x) & 0x7fffffffU
  let iy = high_word(y) & 0x7fffffffU
  if ix == 0x7ff00000U {
    return if iy == 0x7ff00000U {
      signed(if x_neg { 3.0 * PI / 4.0 } else { PI / 4.0 })
    } else {
      signed(if x_neg { PI } else { 0.0 })
    }
  }
  // |y/x| > 2^64
  if ix + (64U << 20) < iy || iy == 0x7ff00000U {
    return signed(PI / 2.0)
  }
  // z = atan(|y/x|) without spurious underflow
  let z = if x_neg && iy + (64U << 20) < ix { 0.0 } else { atan((y / x).abs()) }
  if x_neg {
    if y_neg {
      z - PI_LO - PI
    } else {
      PI - (z - PI_LO)
    }
  } else {
    signed(z)
  }
}

///|
/// `a + b` exactly, as the rounded sum and its error (Knuth's two-sum).
fn two_sum(a : Double, b : Double) -> (Double, Double) {
  let s = a + b
  let bb = s - a
  (s, a - (s - bb) + (b - bb))
}

///|
/// `n / d` for `n = nh + nl` and `d = dh + dl` (`dh` dominant), as `hi + lo`:
/// `hi` the rounded quotient of the high parts, `lo` the rest from the exact
/// residual `nh - hi dh`.
///
/// The original takes that residual with `fma(-hi, dh, nh)`. It is a double
/// (the remainder of a correctly rounded division is, away from underflow),
/// so the two exact subtractions here, much cheaper than a software `fma`,
/// give the same one; `det_wbtest.mbt` checks that.
fn div2(nh : Double, nl : Double, dh : Double, dl : Double) -> (Double, Double) {
  let hi = nh / dh
  let (p, e) = two_prod(hi, dh)
  let r = nh - p - e + (nl - hi * dl)
  (hi, r / dh)
}

///|
/// `atan(t)` for `t = th + tl` in `[0, 1]`, as `hi + lo`, not yet rounded to
/// one double.
fn atan_unit(th : Double, tl : Double) -> (Double, Double) {
  if th < 0.4375 {
    // atan(th + tl) = atan(th) + tl / (1 + th^2) to first order; tl is below
    // half an ulp
    return (th, atan_tail(th) + tl / (1.0 + th * th))
  }
  // Reduce by c = 1/2 or 1: atan(t) = atan(c) + atan((t - c) / (1 + c t)),
  // the reduced argument as hi + lo. t - c is exact (t within a factor 2 of
  // c), 1 + c t by two-sum.
  let half = th < 0.6875
  let (dh, dl) = two_sum(if half { 2.0 } else { 1.0 }, th)
  let (ch, cl, uh, ul) = if half {
    let (uh, ul) = div2(2.0 * th - 1.0, 2.0 * tl, dh, dl + tl)
    (atan_hi[0], atan_lo[0], uh, ul)
  } else {
    let (uh, ul) = div2(th - 1.0, tl, dh, dl + tl)
    (atan_hi[1], atan_lo[1], uh, ul)
  }
  let (sh, sl) = two_sum(ch, uh)
  (sh, sl + (cl + (atan_tail(uh) + ul / (1.0 + uh * uh))))
}

///|
/// `atan(u) - u` for `|u| <= 7/16`: the polynomial's part, small against `u`.
fn atan_tail(u : Double) -> Double {
  -(u * atan_poly(u))
}

///|
/// The angle of `(x, y)`, in `[-pi, pi]`: `y` first. Within one ulp.
pub fn atan2(y : Double, x : Double) -> Double {
  let ax = x.abs()
  let ay = y.abs()
  if !ax.is_finite() || !ay.is_finite() || ax == 0.0 || ay == 0.0 {
    return libm_atan2(y, x)
  }
  let flat = ay <= ax
  let (small, big) = if flat { (ay, ax) } else { (ax, ay) }
  let eb = exponent(big)
  if eb - exponent(small) > 60 {
    return libm_atan2(y, x)
  }
  // Scale both by the same power of two so the larger is near 1: exact, and
  // the residual in div2 neither overflows nor underflows.
  let k = power_of_two(-eb)
  let (th, tl) = div2(small * k, 0.0, big * k, 0.0)
  let (ah, al) = atan_unit(th, tl)
  // The quadrant: |y| <= |x| gives a (x > 0) or pi - a; |y| > |x| gives
  // pi/2 -+ a.
  let (rh, rl) = if flat {
    if x > 0.0 {
      (ah, al)
    } else {
      add2(PI, PI_LO, -ah, -al)
    }
  } else if x > 0.0 {
    add2(PIO2_HI, PIO2_LO, -ah, -al)
  } else {
    add2(PIO2_HI, PIO2_LO, ah, al)
  }
  let r = rh + rl
  if y < 0.0 {
    -r
  } else {
    r
  }
}

///|
fn add2(ah : Double, al : Double, bh : Double, bl : Double) -> (Double, Double) {
  let (s, e) = two_sum(ah, bh)
  (s, e + (al + bl))
}

///|
/// The binary exponent of a finite nonzero `v`, subnormals counted from their
/// leading bit.
fn exponent(v : Double) -> Int32 {
  let e = exponent_field(v)
  if e == 0 {
    let m = v.reinterpret_as_uint64() & 0x000F_FFFF_FFFF_FFFFUL
    -1074 + (63 - m.clz())
  } else {
    e - 1023
  }
}

///|
/// `2^k`, `k` clamped to the normal exponents `[-1022, 1023]`.
fn power_of_two(k : Int32) -> Double {
  let k = if k < -1022 { -1022 } else if k > 1023 { 1023 } else { k }
  ((k + 1023).to_uint64() << 52).reinterpret_as_double()
}
