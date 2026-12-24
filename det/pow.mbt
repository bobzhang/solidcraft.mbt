// origin: FreeBSD /usr/src/lib/msun/src/e_pow.c, as the Rust libm crate
// arranges it.
//
// ====================================================
// Copyright (C) 2004 by Sun Microsystems, Inc. All rights reserved.
//
// Permission to use, copy, modify, and distribute this
// software is freely granted, provided that this notice
// is preserved.
// ====================================================

///|
const POW_HUGE : Double = 1.0e300

///|
const POW_TINY : Double = 1.0e-300

///|
// poly coefs for (3/2)*(log(x)-2s-2/3*s**3
const L1 : Double = 5.99999999999994648725e-01 // 0x3fe33333, 0x33333303

///|
const L2 : Double = 4.28571428578550184252e-01 // 0x3fdb6db6, 0xdb6fabff

///|
const L3 : Double = 3.33333329818377432918e-01 // 0x3fd55555, 0x518f264d

///|
const L4 : Double = 2.72728123808534006489e-01 // 0x3fd17460, 0xa91d4101

///|
const L5 : Double = 2.30660745775561754067e-01 // 0x3fcd864a, 0x93c9db65

///|
const L6 : Double = 2.06975017800338417784e-01 // 0x3fca7e28, 0x4a454eef

///|
const LG2_H : Double = 6.93147182464599609375e-01 // 0x3fe62e43, 0x00000000

///|
const LG2_L : Double = -1.90465429995776804525e-09 // 0xbe205c61, 0x0ca86c39

///|
/// `-(1024 - log2(ovfl + .5ulp))`
const OVT : Double = 8.0085662595372944372e-17

///|
/// `2/(3 ln 2)`
const CP : Double = 9.61796693925975554329e-01 // 0x3feec709, 0xdc3a03fd

///|
const CP_H : Double = 9.61796700954437255859e-01 // 0x3feec709, 0xe0000000

///|
const CP_L : Double = -7.02846165095275826516e-09 // 0xbe3e2fe0, 0x145b01f5

///|
/// `1/ln 2` in 24 bits.
const IVLN2_H : Double = 1.44269502162933349609e+00 // 0x3ff71547, 0x60000000

///|
const IVLN2_L : Double = 1.92596299112661746887e-08 // 0x3e54ae0b, 0xf85ddf44

///|
/// `log2(1.5)` as a high and a low part.
const DP_H : Double = 5.84962487220764160156e-01 // 0x3fe2b803, 0x40000000

///|
const DP_L : Double = 1.35003920212974897128e-08 // 0x3e4cfdeb, 0x43cfd006

///|
/// 0 if the finite `y` is not an integer, 1 if it is odd, 2 if even.
fn integer_kind(y : Double) -> Int32 {
  let iy = (high_word(y) & 0x7fffffffU).reinterpret_as_int()
  let ly = low_word(y)
  if iy >= 0x43400000 {
    return 2
  }
  if iy >= 0x3ff00000 {
    let k = (iy >> 20) - 0x3ff // exponent
    if k > 20 {
      let j = ly >> (52 - k)
      if j << (52 - k) == ly {
        return 2 - (j & 1U).reinterpret_as_int()
      }
    } else if ly == 0U {
      let j = iy >> (20 - k)
      if j << (20 - k) == iy {
        return 2 - (j & 1)
      }
    }
  }
  0
}

///|
/// `x^y`.
pub fn powf(x : Double, y : Double) -> Double {
  let hx = high_word(x).reinterpret_as_int()
  let lx = low_word(x)
  let hy = high_word(y).reinterpret_as_int()
  let ly = low_word(y)
  let mut ix = hx & 0x7fffffff
  let iy = hy & 0x7fffffff
  // x^0 = 1 and 1^y = 1, even if the other is NaN
  if y == 0.0 || x == 1.0 {
    return 1.0
  }
  if x.is_nan() || y.is_nan() {
    return @double.not_a_number
  }
  let y_kind = if hx < 0 { integer_kind(y) } else { 0 }
  // special values of y
  if ly == 0U {
    if iy == 0x7ff00000 {
      // y is +-inf
      return if x == -1.0 {
        1.0
      } else if ix >= 0x3ff00000 {
        if hy >= 0 {
          y
        } else {
          0.0
        }
      } else if hy >= 0 {
        0.0
      } else {
        -y
      }
    }
    if iy == 0x3ff00000 {
      return if hy >= 0 { x } else { 1.0 / x }
    }
    if hy == 0x40000000 {
      return x * x
    }
    if hy == 0x3fe00000 && hx >= 0 {
      return x.sqrt()
    }
  }
  let mut ax = x.abs()
  // special values of x: +-0, +-inf, +-1
  if lx == 0U && (ix == 0x7ff00000 || ix == 0 || ix == 0x3ff00000) {
    let z = if hy < 0 { 1.0 / ax } else { ax }
    return if hx >= 0 {
      z
    } else if ix == 0x3ff00000 && y_kind == 0 {
      @double.not_a_number // (-1)^non-integer
    } else if y_kind == 1 {
      -z
    } else {
      z
    }
  }
  let mut s = 1.0 // the sign of the result
  if hx < 0 {
    if y_kind == 0 {
      return @double.not_a_number // (x<0)^non-integer
    }
    if y_kind == 1 {
      s = -1.0
    }
  }
  // log2(ax) = t1 + t2
  let mut t1 = 0.0
  let mut t2 = 0.0
  if iy > 0x41e00000 {
    // |y| > 2^31
    if ix < 0x3fefffff || (iy > 0x43f00000 && ix <= 0x3fefffff) {
      return if hy < 0 {
        s * POW_HUGE * POW_HUGE
      } else {
        s * POW_TINY * POW_TINY
      }
    }
    if ix > 0x3ff00000 || (iy > 0x43f00000 && ix >= 0x3ff00000) {
      return if hy > 0 {
        s * POW_HUGE * POW_HUGE
      } else {
        s * POW_TINY * POW_TINY
      }
    }
    // now |1-x| is tiny, <= 2^-20: log(x) by x - x^2/2 + x^3/3 - x^4/4
    let t = ax - 1.0 // t has 20 trailing zeros
    let w = t * t * (0.5 - t * (0.3333333333333333333333 - t * 0.25))
    let u = IVLN2_H * t // IVLN2_H has 21 sig. bits
    let v = t * IVLN2_L - w * INV_LN2
    t1 = clear_low_word(u + v)
    t2 = v - (t1 - u)
  } else {
    let mut n = 0
    if ix < 0x00100000 {
      // subnormal
      ax *= 0x1.0p53
      n -= 53
      ix = high_word(ax).reinterpret_as_int()
    }
    n += (ix >> 20) - 0x3ff
    let j = ix & 0x000fffff
    // determine the interval
    ix = j | 0x3ff00000
    let mut three_halves = false
    if j <= 0x3988E {
      () // |x| < sqrt(3/2)
    } else if j < 0xBB67A {
      three_halves = true // |x| < sqrt(3)
    } else {
      n += 1
      ix -= 0x00100000
    }
    ax = with_high_word(ax, ix.reinterpret_as_uint())
    let (bp, dp_h, dp_l) = if three_halves {
      (1.5, DP_H, DP_L)
    } else {
      (1.0, 0.0, 0.0)
    }
    // ss = s_h + s_l = (x - bp) / (x + bp)
    let u = ax - bp
    let v = 1.0 / (ax + bp)
    let ss = u * v
    let s_h = clear_low_word(ss)
    // t_h = ax + bp, high part
    let t_h = from_words(
      ((ix.reinterpret_as_uint() >> 1) | 0x20000000U) +
      0x00080000U +
      (if three_halves { 1U << 18 } else { 0U }),
      0U,
    )
    let t_l = ax - (t_h - bp)
    let s_l = v * (u - s_h * t_h - s_h * t_l)
    // log(ax)
    let s2 = ss * ss
    let r = s2 *
      s2 *
      (L1 + s2 * (L2 + s2 * (L3 + s2 * (L4 + s2 * (L5 + s2 * L6))))) +
      s_l * (s_h + ss)
    let s2 = s_h * s_h
    let t_h = clear_low_word(3.0 + s2 + r)
    let t_l = r - (t_h - 3.0 - s2)
    // u + v = ss * (1 + ...)
    let u = s_h * t_h
    let v = s_l * t_h + t_l * ss
    // 2/(3 log 2) * (ss + ...)
    let p_h = clear_low_word(u + v)
    let p_l = v - (p_h - u)
    let z_h = CP_H * p_h // CP_H + CP_L = 2/(3 log 2)
    let z_l = CP_L * p_h + p_l * CP + dp_l
    // log2(ax) = (ss + ...) * 2/(3 log 2) = n + dp_h + z_h + z_l
    let t = n.to_double()
    t1 = clear_low_word(z_h + z_l + dp_h + t)
    t2 = z_l - (t1 - t - dp_h - z_h)
  }
  // split y into y1 + y2 and compute (y1 + y2) * (t1 + t2)
  let y1 = clear_low_word(y)
  let p_l = (y - y1) * t1 + y * t2
  let mut p_h = y1 * t1
  let z = p_l + p_h
  let j = high_word(z).reinterpret_as_int()
  let i = low_word(z)
  if j >= 0x40900000 {
    // z >= 1024
    if j != 0x40900000 || i != 0U || p_l + OVT > z - p_h {
      return s * POW_HUGE * POW_HUGE
    }
  } else if (j & 0x7fffffff) >= 0x4090cc00 {
    // z <= -1075
    if (j & 0x7fffffff) != 0x4090cc00 || i != 0U || p_l <= z - p_h {
      return s * POW_TINY * POW_TINY
    }
  }
  // 2^(p_h + p_l)
  let i = j & 0x7fffffff
  let k = (i >> 20) - 0x3ff
  let mut n = 0
  if i > 0x3fe00000 {
    // |z| > 0.5: n = [z + 0.5]
    n = j + (0x00100000 >> (k + 1))
    let k = ((n & 0x7fffffff) >> 20) - 0x3ff // the new k, for n
    let t = from_words((n & (0x000fffff >> k).lnot()).reinterpret_as_uint(), 0U)
    n = ((n & 0x000fffff) | 0x00100000) >> (20 - k)
    if j < 0 {
      n = -n
    }
    p_h -= t
  }
  let t = clear_low_word(p_l + p_h)
  let u = t * LG2_H
  let v = (p_l - (t - p_h)) * LN2 + t * LG2_L
  let z = u + v
  let w = v - (z - u)
  let t = z * z
  let t1 = z - t * (P1 + t * (P2 + t * (P3 + t * (P4 + t * P5))))
  let r = z * t1 / (t1 - 2.0) - (w + z * w)
  let z = 1.0 - (r - z)
  let j = high_word(z).reinterpret_as_int() + (n << 20)
  let z = if j >> 20 <= 0 {
    scalbn(z, n) // subnormal output
  } else {
    with_high_word(z, j.reinterpret_as_uint())
  }
  s * z
}
