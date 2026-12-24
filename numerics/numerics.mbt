///|
/// The next double above `x`. NaN and +infinity are returned as is.
/// (`solidcore-numerics::next_up`.)
pub fn next_up(x : Double) -> Double {
  if x.is_nan() || x == @double.infinity {
    x
  } else if x == 0.0 {
    1UL.reinterpret_as_double()
  } else if x > 0.0 {
    (x.reinterpret_as_uint64() + 1UL).reinterpret_as_double()
  } else {
    (x.reinterpret_as_uint64() - 1UL).reinterpret_as_double()
  }
}

///|
/// The next double below `x`. Both signed zeros step to the negative minimum
/// subnormal; negative infinity and NaN are unchanged.
pub fn next_down(x : Double) -> Double {
  if x.is_nan() {
    x
  } else {
    -next_up(-x)
  }
}

///|
/// `x^n` for an integer `n`, the same bits on every target: binary
/// exponentiation from the low bit of `|n|`, then one reciprocal for a
/// negative `n`.
pub fn powi(x : Double, n : Int32) -> Double {
  let mut base = x
  let mut e = if n < 0 {
    0U - n.reinterpret_as_uint()
  } else {
    n.reinterpret_as_uint()
  }
  let mut acc = 1.0
  while true {
    if (e & 1U) != 0U {
      acc = acc * base
    }
    e = e >> 1
    if e == 0U {
      break
    }
    base = base * base
  }
  if n < 0 {
    1.0 / acc
  } else {
    acc
  }
}
