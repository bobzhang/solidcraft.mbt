// The hyperbolic functions and their inverses, as musl (`src/math/sinh.c`,
// `cosh.c`, `tanh.c`, `asinh.c`, `acosh.c`, `atanh.c`, `__expo2.c`) and the
// Rust libm crate compute them, from `exp`, `exp_m1`, `ln` and `ln_1p`. See
// bits.mbt for musl's copyright notice.

///|
const LN2 : Double = 0.693147180559945309417232121458176568 // 0x3fe62e42, 0xfefa39ef

///|
/// `exp(x) / 2` for `x >= log(DBL_MAX)`, where `exp(x)` itself overflows.
fn half_exp(x : Double) -> Double {
  let k_ln2 = 0x1.62066151add8bp+10
  let scale = from_words((0x3ffU + 2043U / 2U) << 20, 0U) // 2^(k/2)
  exp(x - k_ln2) * scale * scale
}

///|
/// `sinh x`.
pub fn sinh(x : Double) -> Double {
  let a = x.abs()
  let w = high_word(a)
  let h = if is_negative(x) { -0.5 } else { 0.5 }
  if w < 0x40862e42U {
    // |x| < log(DBL_MAX)
    let t = exp_m1(a)
    if w < 0x3ff00000U {
      if w < 0x3ff00000U - (26U << 20) {
        return x
      }
      return h * (2.0 * t - t * t / (t + 1.0))
    }
    return h * (t + t / (t + 1.0))
  }
  2.0 * h * half_exp(a)
}

///|
/// `cosh x`.
pub fn cosh(x : Double) -> Double {
  let a = x.abs()
  let w = high_word(a)
  if w < 0x3fe62e42U {
    // |x| < log(2)
    if w < 0x3ff00000U - (26U << 20) {
      return 1.0
    }
    let t = exp_m1(a)
    return 1.0 + t * t / (2.0 * (1.0 + t))
  }
  if w < 0x40862e42U {
    let t = exp(a)
    return 0.5 * (t + 1.0 / t)
  }
  half_exp(a)
}

///|
/// `tanh x`.
pub fn tanh(x : Double) -> Double {
  let a = x.abs()
  let w = high_word(a)
  let t = if w > 0x3fe193eaU {
    // |x| > log(3)/2 ~= 0.5493 or NaN
    if w > 0x40340000U {
      1.0 - 0.0 / a // |x| > 20 or NaN
    } else {
      1.0 - 2.0 / (exp_m1(2.0 * a) + 2.0)
    }
  } else if w > 0x3fd058aeU {
    // |x| > log(5/3)/2 ~= 0.2554
    let t = exp_m1(2.0 * a)
    t / (t + 2.0)
  } else if w >= 0x00100000U {
    let t = exp_m1(-2.0 * a)
    -t / (t + 2.0)
  } else {
    a // subnormal
  }
  if is_negative(x) {
    -t
  } else {
    t
  }
}

///|
/// `asinh x`: `sign(x) log(|x| + sqrt(x^2 + 1))`.
pub fn asinh(x : Double) -> Double {
  let e = exponent_field(x)
  let a = x.abs()
  let y = if e >= 0x3ff + 26 {
    ln(a) + LN2 // |x| >= 2^26, inf or NaN
  } else if e >= 0x3ff + 1 {
    ln(2.0 * a + 1.0 / ((a * a + 1.0).sqrt() + a))
  } else if e >= 0x3ff - 26 {
    ln_1p(a + a * a / ((a * a + 1.0).sqrt() + 1.0))
  } else {
    a // |x| < 2^-26
  }
  if is_negative(x) {
    -y
  } else {
    y
  }
}

///|
/// `acosh x`: `log(x + sqrt(x^2 - 1))`; NaN below 1.
pub fn acosh(x : Double) -> Double {
  if !(x >= 1.0) {
    return @double.not_a_number
  }
  let e = exponent_field(x)
  if e < 0x3ff + 1 {
    // x < 2: up to 2 ulps of error in [1, 1.125]
    let t = x - 1.0
    ln_1p(t + (t * t + 2.0 * t).sqrt())
  } else if e < 0x3ff + 26 {
    ln(2.0 * x - 1.0 / (x + (x * x - 1.0).sqrt()))
  } else {
    ln(x) + LN2
  }
}

///|
/// `atanh x`: `log((1 + x) / (1 - x)) / 2`; NaN outside `[-1, 1]`.
pub fn atanh(x : Double) -> Double {
  let e = exponent_field(x)
  let a = x.abs()
  let y = if e < 0x3ff - 1 {
    if e < 0x3ff - 32 {
      a
    } else {
      // |x| < 0.5: up to 1.7 ulps of error
      0.5 * ln_1p(2.0 * a + 2.0 * a * a / (1.0 - a))
    }
  } else {
    0.5 * ln_1p(2.0 * (a / (1.0 - a)))
  }
  if is_negative(x) {
    -y
  } else {
    y
  }
}
