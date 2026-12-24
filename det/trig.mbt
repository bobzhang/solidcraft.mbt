// origin: FreeBSD /usr/src/lib/msun/src/: s_sin.c, s_cos.c, s_tan.c,
// k_sin.c, k_cos.c, k_tan.c, e_rem_pio2.c, k_rem_pio2.c, e_asin.c, e_acos.c,
// s_atan.c, as musl and the Rust libm crate arrange them.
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
// k_tan.c: Copyright 2004 Sun Microsystems, Inc.  All Rights Reserved.
// Permission to use, copy, modify, and distribute this software is freely
// granted, provided that this notice is preserved.
//
// e_rem_pio2.c: Optimized by Bruce D. Evans.

///|
/// `sin x`.
pub fn sin(x : Double) -> Double {
  let ix = high_word(x) & 0x7fffffffU
  if ix <= 0x3fe921fbU {
    // |x| <~ pi/4
    if ix < 0x3e500000U {
      return x // |x| < 2^-26
    }
    return k_sin(x, 0.0, false)
  }
  if ix >= 0x7ff00000U {
    return @double.not_a_number
  }
  let (n, y0, y1) = rem_pio2(x)
  match n & 3 {
    0 => k_sin(y0, y1, true)
    1 => k_cos(y0, y1)
    2 => -k_sin(y0, y1, true)
    _ => -k_cos(y0, y1)
  }
}

///|
/// `cos x`.
pub fn cos(x : Double) -> Double {
  let ix = high_word(x) & 0x7fffffffU
  if ix <= 0x3fe921fbU {
    if ix < 0x3e46a09eU {
      return 1.0 // |x| < 2^-27 sqrt(2)
    }
    return k_cos(x, 0.0)
  }
  if ix >= 0x7ff00000U {
    return @double.not_a_number
  }
  let (n, y0, y1) = rem_pio2(x)
  match n & 3 {
    0 => k_cos(y0, y1)
    1 => -k_sin(y0, y1, true)
    2 => -k_cos(y0, y1)
    _ => k_sin(y0, y1, true)
  }
}

///|
/// `(sin x, cos x)`, with one argument reduction.
pub fn sin_cos(x : Double) -> (Double, Double) {
  let ix = high_word(x) & 0x7fffffffU
  if ix <= 0x3fe921fbU {
    if ix < 0x3e46a09eU {
      return (x, 1.0)
    }
    return (k_sin(x, 0.0, false), k_cos(x, 0.0))
  }
  if ix >= 0x7ff00000U {
    return (@double.not_a_number, @double.not_a_number)
  }
  let (n, y0, y1) = rem_pio2(x)
  let s = k_sin(y0, y1, true)
  let c = k_cos(y0, y1)
  match n & 3 {
    0 => (s, c)
    1 => (c, -s)
    2 => (-s, -c)
    _ => (-c, s)
  }
}

///|
/// `tan x`.
pub fn tan(x : Double) -> Double {
  let ix = high_word(x) & 0x7fffffffU
  if ix <= 0x3fe921fbU {
    if ix < 0x3e400000U {
      return x // |x| < 2^-27
    }
    return k_tan(x, 0.0, false)
  }
  if ix >= 0x7ff00000U {
    return @double.not_a_number
  }
  let (n, y0, y1) = rem_pio2(x)
  k_tan(y0, y1, (n & 1) != 0)
}

///|
const S1 : Double = -1.66666666666666324348e-01 // 0xBFC55555, 0x55555549

///|
const S2 : Double = 8.33333333332248946124e-03 // 0x3F811111, 0x1110F8A6

///|
const S3 : Double = -1.98412698298579493134e-04 // 0xBF2A01A0, 0x19C161D5

///|
const S4 : Double = 2.75573137070700676789e-06 // 0x3EC71DE3, 0x57B1FE7D

///|
const S5 : Double = -2.50507602534068634195e-08 // 0xBE5AE5E6, 0x8A2B9CEB

///|
const S6 : Double = 1.58969099521155010221e-10 // 0x3DE5D93A, 0x5ACFD57C

///|
/// `sin(x + y)` on `[-pi/4, pi/4]`, `y` the tail of `x`, used if `has_tail`.
fn k_sin(x : Double, y : Double, has_tail : Bool) -> Double {
  let z = x * x
  let w = z * z
  let r = S2 + z * (S3 + z * S4) + z * w * (S5 + z * S6)
  let v = z * x
  if has_tail {
    x - (z * (0.5 * y - v * r) - y - v * S1)
  } else {
    x + v * (S1 + z * r)
  }
}

///|
const C1 : Double = 4.16666666666666019037e-02 // 0x3FA55555, 0x5555554C

///|
const C2 : Double = -1.38888888888741095749e-03 // 0xBF56C16C, 0x16C15177

///|
const C3 : Double = 2.48015872894767294178e-05 // 0x3EFA01A0, 0x19CB1590

///|
const C4 : Double = -2.75573143513906633035e-07 // 0xBE927E4F, 0x809C52AD

///|
const C5 : Double = 2.08757232129817482790e-09 // 0x3E21EE9E, 0xBDB4B1C4

///|
const C6 : Double = -1.13596475577881948265e-11 // 0xBDA8FAE9, 0xBE8838D4

///|
/// `cos(x + y)` on `[-pi/4, pi/4]`, `y` the tail of `x`.
fn k_cos(x : Double, y : Double) -> Double {
  let z = x * x
  let w = z * z
  let r = z * (C1 + z * (C2 + z * C3)) + w * w * (C4 + z * (C5 + z * C6))
  let hz = 0.5 * z
  let w = 1.0 - hz
  w + (1.0 - w - hz + (z * r - x * y))
}

///|
const T0 : Double = 3.33333333333334091986e-01 // 3FD55555, 55555563

///|
const T1 : Double = 1.33333333333201242699e-01 // 3FC11111, 1110FE7A

///|
const T2 : Double = 5.39682539762260521377e-02 // 3FABA1BA, 1BB341FE

///|
const T3 : Double = 2.18694882948595424599e-02 // 3F9664F4, 8406D637

///|
const T4 : Double = 8.86323982359930005737e-03 // 3F8226E3, E96E8493

///|
const T5 : Double = 3.59207910759131235356e-03 // 3F6D6D22, C9560328

///|
const T6 : Double = 1.45620945432529025516e-03 // 3F57DBC8, FEE08315

///|
const T7 : Double = 5.88041240820264096874e-04 // 3F4344D8, F2F26501

///|
const T8 : Double = 2.46463134818469906812e-04 // 3F3026F7, 1A8D1068

///|
const T9 : Double = 7.81794442939557092300e-05 // 3F147E88, A03792A6

///|
const T10 : Double = 7.14072491382608190305e-05 // 3F12B80F, 32F0A7E9

///|
const T11 : Double = -1.85586374855275456654e-05 // BEF375CB, DB605373

///|
const T12 : Double = 2.59073051863633712884e-05 // 3EFB2A70, 74BF7AD4

///|
const PIO4 : Double = 7.85398163397448278999e-01 // 3FE921FB, 54442D18

///|
const PIO4_LO : Double = 3.06161699786838301793e-17 // 3C81A626, 33145C07

///|
/// `tan(x + y)`, or `-1/tan(x + y)` if `odd`, on `[-pi/4, pi/4]`.
fn k_tan(x : Double, y : Double, odd : Bool) -> Double {
  let hx = high_word(x)
  let big = (hx & 0x7fffffffU) >= 0x3FE59428U // |x| >= 0.6744
  let negative = hx >> 31 != 0U
  let mut x = x
  let mut y = y
  if big {
    if negative {
      x = -x
      y = -y
    }
    x = PIO4 - x + (PIO4_LO - y)
    y = 0.0
  }
  let z = x * x
  let w = z * z
  // x^5 (T1 + x^2 T2 + ...) in odd and even powers
  let r = T1 + w * (T3 + w * (T5 + w * (T7 + w * (T9 + w * T11))))
  let v = z * (T2 + w * (T4 + w * (T6 + w * (T8 + w * (T10 + w * T12)))))
  let s = z * x
  let r = y + z * (s * (r + v) + y) + s * T0
  let w = x + r
  if big {
    let s = if odd { -1.0 } else { 1.0 }
    let v = s - 2.0 * (x + (r - w * w / (w + s)))
    return if negative { -v } else { v }
  }
  if !odd {
    return w
  }
  // -1/(x + r) has up to 2 ulps of error, so compute it accurately
  let w0 = clear_low_word(w)
  let v = r - (w0 - x) // w0 + v = r + x
  let a = -1.0 / w
  let a0 = clear_low_word(a)
  a0 + a * (1.0 + a0 * w0 + a0 * v)
}

///|
const TO_INT : Double = 0x1.8p52

///|
const INV_PIO2 : Double = 6.36619772367581382433e-01 // 0x3FE45F30, 0x6DC9C883

///|
/// The first 33 bits of pi/2.
const PIO2_1 : Double = 1.57079632673412561417e+00 // 0x3FF921FB, 0x54400000

///|
/// `pi/2 - PIO2_1`.
const PIO2_1T : Double = 6.07710050650619224932e-11 // 0x3DD0B461, 0x1A626331

///|
/// The second 33 bits of pi/2.
const PIO2_2 : Double = 6.07710050630396597660e-11 // 0x3DD0B461, 0x1A600000

///|
/// `pi/2 - (PIO2_1 + PIO2_2)`.
const PIO2_2T : Double = 2.02226624879595063154e-21 // 0x3BA3198A, 0x2E037073

///|
/// The third 33 bits of pi/2.
const PIO2_3 : Double = 2.02226624871116645580e-21 // 0x3BA3198A, 0x2E000000

///|
/// `pi/2 - (PIO2_1 + PIO2_2 + PIO2_3)`.
const PIO2_3T : Double = 8.47842766036889956997e-32 // 0x397B839A, 0x252049C1

///|
/// `x` less the nearest multiple `n` of pi/2, as `(n, hi, lo)`: `n` only
/// modulo 8 for large arguments.
fn rem_pio2(x : Double) -> (Int32, Double, Double) {
  let negative = is_negative(x)
  let ix = high_word(x) & 0x7fffffffU
  if ix <= 0x401c463bU {
    // |x| <~ 9pi/4: a small multiple, one round good to 85 bits
    let k = if ix <= 0x4002d97cU {
      1.0
    } else if ix <= 0x400f6a7aU {
      2.0
    } else if ix <= 0x4015fdbcU {
      3.0
    } else {
      4.0
    }
    let cancels = if ix <= 0x400f6a7aU {
      (ix & 0xfffffU) == 0x921fbU // |x| ~= pi/2 or pi
    } else {
      ix == 0x4012d97cU || ix == 0x401921fbU // 3pi/2 or 2pi
    }
    if !cancels {
      let n = k.to_int()
      return if negative {
        let z = x + k * PIO2_1
        let y0 = z + k * PIO2_1T
        (-n, y0, z - y0 + k * PIO2_1T)
      } else {
        let z = x - k * PIO2_1
        let y0 = z - k * PIO2_1T
        (n, y0, z - y0 - k * PIO2_1T)
      }
    }
    return rem_pio2_medium(x, ix)
  }
  if ix < 0x413921fbU {
    return rem_pio2_medium(x, ix) // |x| <~ 2^20 pi/2
  }
  // z = |x| scaled to have exponent 23, cut into 24-bit pieces
  let bits = (x.reinterpret_as_uint64() & 0x000F_FFFF_FFFF_FFFFUL) |
    ((0x3ffUL + 23UL) << 52)
  let mut z = bits.reinterpret_as_double()
  let tx : FixedArray[Double] = [0.0, 0.0, 0.0]
  for i in 0..<2 {
    tx[i] = z.to_int().to_double()
    z = (z - tx[i]) * 0x1.0p24
  }
  tx[2] = z
  let mut nx = 3
  while nx > 1 && tx[nx - 1] == 0.0 {
    nx -= 1
  }
  let e0 = (ix >> 20).reinterpret_as_int() - (0x3ff + 23)
  let (n, y0, y1) = rem_pio2_large(tx, nx, e0)
  if negative {
    (-n, -y0, -y1)
  } else {
    (n, y0, y1)
  }
}

///|
/// Cody and Waite's reduction in up to three rounds.
fn rem_pio2_medium(x : Double, ix : UInt32) -> (Int32, Double, Double) {
  let f_n = x * INV_PIO2 + TO_INT - TO_INT // rint(x / (pi/2))
  let n = f_n.to_int()
  let mut r = x - f_n * PIO2_1
  let mut w = f_n * PIO2_1T // first round, good to 85 bits
  let mut y0 = r - w
  let ex = (ix >> 20).reinterpret_as_int()
  if ex - exponent_field(y0) > 16 {
    // second round, good to 118 bits
    let t = r
    w = f_n * PIO2_2
    r = t - w
    w = f_n * PIO2_2T - (t - r - w)
    y0 = r - w
    if ex - exponent_field(y0) > 49 {
      // third round, good to 151 bits, covers all cases
      let t = r
      w = f_n * PIO2_3
      r = t - w
      w = f_n * PIO2_3T - (t - r - w)
      y0 = r - w
    }
  }
  (n, y0, r - y0 - w)
}

///|
/// The bits of 2/pi after the binary point, 24 to a piece: enough for every
/// double.
let ipio2 : FixedArray[Int32] = [
  0xA2F983, 0x6E4E44, 0x1529FC, 0x2757D1, 0xF534DD, 0xC0DB62, 0x95993C, 0x439041,
  0xFE5163, 0xABDEBB, 0xC561B7, 0x246E3A, 0x424DD2, 0xE00649, 0x2EEA09, 0xD1921C,
  0xFE1DEB, 0x1CB129, 0xA73EE8, 0x8235F5, 0x2EBB44, 0x84E99C, 0x7026B4, 0x5F7E41,
  0x3991D6, 0x398353, 0x39F49C, 0x845F8B, 0xBDF928, 0x3B1FF8, 0x97FFDE, 0x05980F,
  0xEF2F11, 0x8B5A0A, 0x6D1F6D, 0x367ECF, 0x27CB09, 0xB74F46, 0x3F669E, 0x5FEA2D,
  0x7527BA, 0xC7EBE5, 0xF17B3D, 0x0739F7, 0x8A5292, 0xEA6BFB, 0x5FB11F, 0x8D5D08,
  0x560330, 0x46FC7B, 0x6BABF0, 0xCFBC20, 0x9AF436, 0x1DA9E3, 0x91615E, 0xE61B08,
  0x659985, 0x5F14A0, 0x68408D, 0xFFD880, 0x4D7327, 0x310606, 0x1556CA, 0x73A8C9,
  0x60E27B, 0xC08C6B,
]

///|
/// pi/2 in pieces of 24 bits, from the top: 0x3FF921FB40000000,
/// 0x3E74442D00000000, 0x3CF8469880000000, 0x3B78CC5160000000,
/// 0x39F01B8380000000 (the original's last three are not reached).
let pio2_pieces : FixedArray[Double] = [
  1.57079625129699707031e+00, 7.54978941586159635335e-08, 5.39030252995776476554e-15,
  3.28200341580791294123e-22, 1.27065575308067607349e-29,
]

///|
/// Payne and Hanek's reduction (`__kernel_rem_pio2` with `prec` 1): the
/// argument is `x[0] + x[1] 2^-24 + x[2] 2^-48`, times `2^e0`, its first `nx`
/// pieces not all zero.
fn rem_pio2_large(
  x : FixedArray[Double],
  nx : Int32,
  e0 : Int32,
) -> (Int32, Double, Double) {
  let jk = 4
  let jp = jk
  let jx = nx - 1
  let mut jv = (e0 - 3) / 24
  if jv < 0 {
    jv = 0
  }
  let mut q0 = e0 - 24 * (jv + 1)
  let iq : FixedArray[Int32] = FixedArray::make(20, 0)
  let f : FixedArray[Double] = FixedArray::make(20, 0.0)
  let fq : FixedArray[Double] = FixedArray::make(20, 0.0)
  let q : FixedArray[Double] = FixedArray::make(20, 0.0)
  // f[0..=jx+jk], with f[jx+jk] = ipio2[jv+jk]
  for i in 0..<(jx + jk + 1) {
    let j = jv - jx + i
    f[i] = if j < 0 { 0.0 } else { ipio2[j].to_double() }
  }
  for i in 0..<(jk + 1) {
    let mut fw = 0.0
    for j in 0..<nx {
      fw += x[j] * f[jx + i - j]
    }
    q[i] = fw
  }
  let mut jz = jk
  let mut n = 0
  let mut ih = 0
  let mut z = 0.0
  while true {
    // distill q[] into iq[] reversingly
    z = q[jz]
    let mut i = 0
    let mut j = jz
    while j > 0 {
      let fw = (0x1.0p-24 * z).to_int().to_double()
      iq[i] = (z - 0x1.0p24 * fw).to_int()
      z = q[j - 1] + fw
      i += 1
      j -= 1
    }
    // n
    z = scalbn(z, q0)
    z -= 8.0 * (z * 0.125).floor() // trim off integers >= 8
    n = z.to_int()
    z -= n.to_double()
    ih = 0
    if q0 > 0 {
      // iq[jz-1] is needed to determine n
      let i = iq[jz - 1] >> (24 - q0)
      n += i
      iq[jz - 1] -= i << (24 - q0)
      ih = iq[jz - 1] >> (23 - q0)
    } else if q0 == 0 {
      ih = iq[jz - 1] >> 23
    } else if z >= 0.5 {
      ih = 2
    }
    if ih > 0 {
      // q > 0.5: 1 - q
      n += 1
      let mut carry = false
      for i in 0..<jz {
        let j = iq[i]
        if carry {
          iq[i] = 0xffffff - j
        } else if j != 0 {
          carry = true
          iq[i] = 0x1000000 - j
        }
      }
      // rare case: chance is 1 in 12
      if q0 == 1 {
        iq[jz - 1] = iq[jz - 1] & 0x7fffff
      } else if q0 == 2 {
        iq[jz - 1] = iq[jz - 1] & 0x3fffff
      }
      if ih == 2 {
        z = 1.0 - z
        if carry {
          z -= scalbn(1.0, q0)
        }
      }
    }
    // is recomputation needed?
    if z != 0.0 {
      break
    }
    let mut any = 0
    for i in jk..<jz {
      any = any | iq[i]
    }
    if any != 0 {
      break
    }
    let mut k = 1 // the number of terms needed
    while iq[jk - k] == 0 {
      k += 1
    }
    for i in (jz + 1)..<(jz + k + 1) {
      f[jx + i] = ipio2[jv + i].to_double()
      let mut fw = 0.0
      for j in 0..<nx {
        fw += x[j] * f[jx + i - j]
      }
      q[i] = fw
    }
    jz += k
  }
  // chop off zero terms
  if z == 0.0 {
    jz -= 1
    q0 -= 24
    while iq[jz] == 0 {
      jz -= 1
      q0 -= 24
    }
  } else {
    // break z into 24-bit pieces if necessary
    z = scalbn(z, -q0)
    if z >= 0x1.0p24 {
      let fw = (0x1.0p-24 * z).to_int().to_double()
      iq[jz] = (z - 0x1.0p24 * fw).to_int()
      jz += 1
      q0 += 24
      iq[jz] = fw.to_int()
    } else {
      iq[jz] = z.to_int()
    }
  }
  // the integer pieces as doubles
  let mut fw = scalbn(1.0, q0)
  let mut i = jz
  while i >= 0 {
    q[i] = fw * iq[i].to_double()
    fw *= 0x1.0p-24
    i -= 1
  }
  // pi/2 [0..=jp] * q[jz..=0]
  i = jz
  while i >= 0 {
    let mut fw = 0.0
    let mut k = 0
    while k <= jp && k <= jz - i {
      fw += pio2_pieces[k] * q[i + k]
      k += 1
    }
    fq[jz - i] = fw
    i -= 1
  }
  // compress fq[] into two doubles
  fw = 0.0
  i = jz
  while i >= 0 {
    fw += fq[i]
    i -= 1
  }
  let y0 = if ih == 0 { fw } else { -fw }
  fw = fq[0] - fw
  for i in 1..<(jz + 1) {
    fw += fq[i]
  }
  let y1 = if ih == 0 { fw } else { -fw }
  (n & 7, y0, y1)
}

///|
const PIO2_HI : Double = 1.57079632679489655800e+00 // 0x3FF921FB, 0x54442D18

///|
const PIO2_LO : Double = 6.12323399573676603587e-17 // 0x3C91A626, 0x33145C07

///|
const PS0 : Double = 1.66666666666666657415e-01 // 0x3FC55555, 0x55555555

///|
const PS1 : Double = -3.25565818622400915405e-01 // 0xBFD4D612, 0x03EB6F7D

///|
const PS2 : Double = 2.01212532134862925881e-01 // 0x3FC9C155, 0x0E884455

///|
const PS3 : Double = -4.00555345006794114027e-02 // 0xBFA48228, 0xB5688F3B

///|
const PS4 : Double = 7.91534994289814532176e-04 // 0x3F49EFE0, 0x7501B288

///|
const PS5 : Double = 3.47933107596021167570e-05 // 0x3F023DE1, 0x0DFDF709

///|
const QS1 : Double = -2.40339491173441421878e+00 // 0xC0033A27, 0x1C8A2D4B

///|
const QS2 : Double = 2.02094576023350569471e+00 // 0x40002AE5, 0x9C598AC8

///|
const QS3 : Double = -6.88283971605453293030e-01 // 0xBFE6066C, 0x1B8D0159

///|
const QS4 : Double = 7.70381505559019352791e-02 // 0x3FB3B8C5, 0xB12E9282

///|
/// `(asin(sqrt z) - sqrt z) / sqrt z` as a rational function.
fn asin_ratio(z : Double) -> Double {
  let p = z * (PS0 + z * (PS1 + z * (PS2 + z * (PS3 + z * (PS4 + z * PS5)))))
  let q = 1.0 + z * (QS1 + z * (QS2 + z * (QS3 + z * QS4)))
  p / q
}

///|
/// `asin x`, in `[-pi/2, pi/2]`; NaN outside `[-1, 1]`.
pub fn asin(x : Double) -> Double {
  let hx = high_word(x)
  let ix = hx & 0x7fffffffU
  if ix >= 0x3ff00000U {
    // |x| >= 1 or NaN
    if ((ix - 0x3ff00000U) | low_word(x)) == 0U {
      return x * PIO2_HI + 0x1.0p-120
    }
    return @double.not_a_number
  }
  if ix < 0x3fe00000U {
    // |x| < 0.5
    if ix < 0x3e500000U && ix >= 0x00100000U {
      return x
    }
    return x + x * asin_ratio(x * x)
  }
  let z = (1.0 - x.abs()) * 0.5
  let s = z.sqrt()
  let r = asin_ratio(z)
  let y = if ix >= 0x3fef3333U {
    // |x| > 0.975
    PIO2_HI - (2.0 * (s + s * r) - PIO2_LO)
  } else {
    let f = clear_low_word(s) // f + c = sqrt(z)
    let c = (z - f * f) / (s + f)
    0.5 * PIO2_HI -
    (2.0 * s * r - (PIO2_LO - 2.0 * c) - (0.5 * PIO2_HI - 2.0 * f))
  }
  if hx >> 31 != 0U {
    -y
  } else {
    y
  }
}

///|
/// `acos x`, in `[0, pi]`; NaN outside `[-1, 1]`.
pub fn acos(x : Double) -> Double {
  let hx = high_word(x)
  let ix = hx & 0x7fffffffU
  if ix >= 0x3ff00000U {
    if ((ix - 0x3ff00000U) | low_word(x)) == 0U {
      return if hx >> 31 != 0U { 2.0 * PIO2_HI + 0x1.0p-120 } else { 0.0 }
    }
    return @double.not_a_number
  }
  if ix < 0x3fe00000U {
    if ix <= 0x3c600000U {
      return PIO2_HI + 0x1.0p-120 // |x| < 2^-57
    }
    return PIO2_HI - (x - (PIO2_LO - x * asin_ratio(x * x)))
  }
  if hx >> 31 != 0U {
    // x <= -0.5
    let z = (1.0 + x) * 0.5
    let s = z.sqrt()
    let w = asin_ratio(z) * s - PIO2_LO
    return 2.0 * (PIO2_HI - (s + w))
  }
  // x >= 0.5
  let z = (1.0 - x) * 0.5
  let s = z.sqrt()
  let df = clear_low_word(s)
  let c = (z - df * df) / (s + df)
  let w = asin_ratio(z) * s + c
  2.0 * (df + w)
}

///|
/// atan(0.5), atan(1), atan(1.5), atan(inf), the high parts:
/// 0x3FDDAC670561BB4F, 0x3FE921FB54442D18, 0x3FEF730BD281F69B,
/// 0x3FF921FB54442D18.
let atan_hi : FixedArray[Double] = [
  4.63647609000806093515e-01, 7.85398163397448278999e-01, 9.82793723247329054082e-01,
  1.57079632679489655800e+00,
]

///|
/// Their low parts: 0x3C7A2B7F222F65E2, 0x3C81A62633145C07,
/// 0x3C7007887AF0CBBD, 0x3C91A62633145C07.
let atan_lo : FixedArray[Double] = [
  2.26987774529616870924e-17, 3.06161699786838301793e-17, 1.39033110312309984516e-17,
  6.12323399573676603587e-17,
]

///|
const AT0 : Double = 3.33333333333329318027e-01 // 0x3FD55555, 0x5555550D

///|
const AT1 : Double = -1.99999999998764832476e-01 // 0xBFC99999, 0x9998EBC4

///|
const AT2 : Double = 1.42857142725034663711e-01 // 0x3FC24924, 0x920083FF

///|
const AT3 : Double = -1.11111104054623557880e-01 // 0xBFBC71C6, 0xFE231671

///|
const AT4 : Double = 9.09088713343650656196e-02 // 0x3FB745CD, 0xC54C206E

///|
const AT5 : Double = -7.69187620504482999495e-02 // 0xBFB3B0F2, 0xAF749A6D

///|
const AT6 : Double = 6.66107313738753120669e-02 // 0x3FB10D66, 0xA0D03D51

///|
const AT7 : Double = -5.83357013379057348645e-02 // 0xBFADDE2D, 0x52DEFD9A

///|
const AT8 : Double = 4.97687799461593236017e-02 // 0x3FA97B4B, 0x24760DEB

///|
const AT9 : Double = -3.65315727442169155270e-02 // 0xBFA2B444, 0x2C6A6C2F

///|
const AT10 : Double = 1.62858201153657823623e-02 // 0x3F90AD3A, 0xE322DA11

///|
/// `1 - atan(x) / x` for `|x| <= 7/16`.
fn atan_poly(x : Double) -> Double {
  let z = x * x
  let w = z * z
  let s1 = z * (AT0 + w * (AT2 + w * (AT4 + w * (AT6 + w * (AT8 + w * AT10)))))
  let s2 = w * (AT1 + w * (AT3 + w * (AT5 + w * (AT7 + w * AT9))))
  s1 + s2
}

///|
/// `atan x`, in `[-pi/2, pi/2]`.
pub fn atan(x : Double) -> Double {
  let ix = high_word(x) & 0x7fffffffU
  let negative = is_negative(x)
  if ix >= 0x44100000U {
    // |x| >= 2^66 or NaN
    if x.is_nan() {
      return x
    }
    let z = atan_hi[3] + 0x1.0p-120
    return if negative { -z } else { z }
  }
  if ix < 0x3fdc0000U {
    // |x| < 0.4375
    if ix < 0x3e400000U {
      return x // |x| < 2^-27
    }
    return x - x * atan_poly(x)
  }
  let a = x.abs()
  let (id, t) = if ix < 0x3ff30000U {
    if ix < 0x3fe60000U {
      (0, (2.0 * a - 1.0) / (2.0 + a)) // 7/16 <= |x| < 11/16
    } else {
      (1, (a - 1.0) / (a + 1.0)) // 11/16 <= |x| < 19/16
    }
  } else if ix < 0x40038000U {
    (2, (a - 1.5) / (1.0 + 1.5 * a)) // |x| < 2.4375
  } else {
    (3, -1.0 / a)
  }
  let z = atan_hi[id] - (t * atan_poly(t) - atan_lo[id] - t)
  if negative {
    -z
  } else {
    z
  }
}
