// The word access and scaling the ports below share, and an exact `fma`.
//
// `scalbn` and `fma` follow musl's `src/math/scalbn.c` and `src/math/fma.c`:
//
// Copyright (c) 2005-2020 Rich Felker, et al.
//
// Permission is hereby granted, free of charge, to any person obtaining
// a copy of this software and associated documentation files (the
// "Software"), to deal in the Software without restriction, including
// without limitation the rights to use, copy, modify, merge, publish,
// distribute, sublicense, and/or sell copies of the Software, and to
// permit persons to whom the Software is furnished to do so, subject to
// the following conditions:
//
// The above copyright notice and this permission notice shall be
// included in all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
// MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
// IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
// CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
// TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
// SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

///|
/// The high 32 bits of `x`: sign, exponent and the top of the significand.
fn high_word(x : Double) -> UInt32 {
  (x.reinterpret_as_uint64() >> 32).to_uint()
}

///|
fn low_word(x : Double) -> UInt32 {
  x.reinterpret_as_uint64().to_uint()
}

///|
fn from_words(high : UInt32, low : UInt32) -> Double {
  ((high.to_uint64() << 32) | low.to_uint64()).reinterpret_as_double()
}

///|
/// `x` with the low 32 bits cleared, so that a product of two such is exact.
fn clear_low_word(x : Double) -> Double {
  (x.reinterpret_as_uint64() & 0xFFFF_FFFF_0000_0000UL).reinterpret_as_double()
}

///|
fn with_high_word(x : Double, high : UInt32) -> Double {
  from_words(high, low_word(x))
}

///|
fn is_negative(x : Double) -> Bool {
  x.reinterpret_as_uint64() >> 63 != 0UL
}

///|
/// The biased exponent field of `x`.
fn exponent_field(x : Double) -> Int32 {
  ((x.reinterpret_as_uint64() >> 52) & 0x7ffUL).to_int()
}

///|
/// `x * 2^n`, rounded once.
fn scalbn(x : Double, n : Int32) -> Double {
  let mut n = n
  let mut y = x
  if n > 1023 {
    y *= 0x1.0p1023
    n -= 1023
    if n > 1023 {
      y *= 0x1.0p1023
      n -= 1023
      if n > 1023 {
        n = 1023
      }
    }
  } else if n < -1022 {
    // keep n < -53 for the last step, so a subnormal result is rounded once
    y *= 0x1.0p-969
    n += 969
    if n < -1022 {
      y *= 0x1.0p-969
      n += 969
      if n < -1022 {
        n = -1022
      }
    }
  }
  y * ((0x3ff + n).to_uint64() << 52).reinterpret_as_double()
}

///|
/// `a * b` as the high and low halves of the 128-bit product.
fn mul_wide(a : UInt64, b : UInt64) -> (UInt64, UInt64) {
  let mask = 0xFFFF_FFFFUL
  let (ah, al) = (a >> 32, a & mask)
  let (bh, bl) = (b >> 32, b & mask)
  let ll = al * bl
  let lh = al * bh
  let hl = ah * bl
  let mid = (ll >> 32) + (lh & mask) + (hl & mask)
  (ah * bh + (lh >> 32) + (hl >> 32) + (mid >> 32), (mid << 32) | (ll & mask))
}

///|
/// `v` shifted right by `d > 0`, any bit lost kept as a sticky last bit.
fn shift_right_sticky(v : UInt64, d : Int32) -> UInt64 {
  if d >= 64 {
    sticky(v)
  } else {
    (v >> d) | sticky(v << (64 - d))
  }
}

///|
/// 1 if any bit of `v` is set.
fn sticky(v : UInt64) -> UInt64 {
  if v == 0UL {
    0UL
  } else {
    1UL
  }
}

///|
/// A finite nonzero `|x|` as `m * 2^e`, `m` in `[2^53, 2^54)`.
fn fma_parts(x : Double) -> (UInt64, Int32) {
  let mut bits = x.reinterpret_as_uint64()
  let mut e = ((bits >> 52) & 0x7ffUL).to_int()
  if e == 0 {
    bits = (x * 0x1.0p63).reinterpret_as_uint64()
    e = ((bits >> 52) & 0x7ffUL).to_int() - 63
  }
  let m = (bits & 0x000F_FFFF_FFFF_FFFFUL) | 0x0010_0000_0000_0000UL
  (m << 1, e - 0x3ff - 53)
}

///|
/// `x * y + z` rounded once (Rust's `f64::mul_add`), in integer arithmetic:
/// the same bits on every target, whether or not it has the instruction.
pub fn fma(x : Double, y : Double, z : Double) -> Double {
  if !x.is_finite() || !y.is_finite() || x == 0.0 || y == 0.0 {
    return x * y + z
  }
  if !z.is_finite() {
    return z
  }
  if z == 0.0 {
    return x * y // one rounding, and the product's sign if it underflows
  }
  let (mx, ex) = fma_parts(x)
  let (my, ey) = fma_parts(y)
  let (mz, ez) = fma_parts(z)
  let mut sign = is_negative(x) != is_negative(y)
  let same_sign = sign == is_negative(z)
  let (hi, lo) = mul_wide(mx, my)
  let mut rhi = hi
  let mut rlo = lo
  let mut zhi = 0UL
  let mut zlo = 0UL
  // align the exponents
  let mut e = ex + ey
  let d = ez - e
  if d >= 64 {
    zhi = mz
    e = ez - 64
    let d = d - 64
    if d >= 64 {
      rlo = 1UL
      rhi = 0UL
    } else if d > 0 {
      rlo = (rhi << (64 - d)) | shift_right_sticky(rlo, d)
      rhi = rhi >> d
    }
  } else if d > 0 {
    zlo = mz << d
    zhi = mz >> (64 - d)
  } else if d == 0 {
    zlo = mz
  } else {
    zlo = shift_right_sticky(mz, -d)
  }
  // add
  if same_sign {
    rlo += zlo
    rhi += zhi + (if rlo < zlo { 1UL } else { 0UL })
  } else {
    let t = rlo
    rlo -= zlo
    rhi = rhi - zhi - (if t < rlo { 1UL } else { 0UL })
    if rhi >> 63 != 0UL {
      rlo = 0UL - rlo
      rhi = 0UL - rhi - sticky(rlo)
      sign = !sign
    }
  }
  // normalize to 63 bits with a sticky last one: the value is m * 2^e
  let m = if rhi != 0UL {
    let d = rhi.clz() - 1
    e += 64 - d
    if d == 0 {
      rhi | sticky(rlo)
    } else {
      (rhi << d) | (rlo >> (64 - d)) | sticky(rlo << d)
    }
  } else if rlo != 0UL {
    let d = rlo.clz() - 1
    e -= d
    if d < 0 {
      (rlo >> 1) | (rlo & 1UL)
    } else {
      rlo << d
    }
  } else {
    return 0.0 // the exact zero sum of nonzero terms is +0
  }
  pack(sign, m, e)
}

///|
/// `m * 2^e` for `m` in `[2^62, 2^63)`, its last bit sticky, rounded to
/// nearest even, with gradual underflow.
fn pack(sign : Bool, m : UInt64, e : Int32) -> Double {
  let s = if sign { 0x8000_0000_0000_0000UL } else { 0UL }
  let biased = e + 62 + 0x3ff
  let magnitude = if biased >= 0x7ff {
    0x7FF0_0000_0000_0000UL
  } else {
    let (m, field) = if biased > 0 {
      (m, (biased - 1).to_uint64() << 52)
    } else {
      (shift_right_sticky(m, 1 - biased), 0UL)
    }
    let rest = m & 0x3ffUL
    let kept = m >> 10
    let up = rest > 0x200UL || (rest == 0x200UL && (kept & 1UL) != 0UL)
    // the leading bit, or a carry out of the significand, adds one to the
    // exponent field, which is right, infinity included
    field + kept + (if up { 1UL } else { 0UL })
  }
  (s | magnitude).reinterpret_as_double()
}

///|
/// `a * b` as the rounded product and its exact error (Dekker), for operands
/// whose product and its low part neither overflow nor underflow.
fn two_prod(a : Double, b : Double) -> (Double, Double) {
  let p = a * b
  let (ah, al) = split(a)
  let (bh, bl) = split(b)
  (p, ah * bh - p + ah * bl + al * bh + al * bl)
}

///|
/// `a` as a sum of two halves of at most 26 bits (Veltkamp).
fn split(a : Double) -> (Double, Double) {
  let c = a * 134217729.0
  let h = c - (c - a)
  (h, a - h)
}
