// Ported from solidcore-sweep/src/prism/arc_conversion.rs: numbers known to lie between two, for
// deciding whether an arc survives being written as a bulge.

///|
/// A number known to lie between two.
priv struct Span {
  lo : Double
  hi : Double
}

///|
fn Span::exact(v : Double) -> Span {
  { lo: v, hi: v, }
}

///|
fn Span::equals(self : Span, v : Double) -> Bool {
  self.lo == v && self.hi == v
}

///|
fn Span::checked(lo : Double, hi : Double) -> Span? {
  if finite(lo) && finite(hi) && lo <= hi {
    Some({ lo, hi, })
  } else {
    None
  }
}

///|
fn Span::around(v : Double) -> Span? {
  Span::checked(@numerics.next_down(v), @numerics.next_up(v))
}

///|
fn Span::negated(self : Span) -> Span {
  { lo: -self.hi, hi: -self.lo, }
}

///|
/// `value` with the sign of what its rounding left.
fn Span::rounded(value : Double, left : Double, exact_zero : Bool) -> Span? {
  if !finite(value) || !finite(left) {
    return None
  }
  if left == 0.0 && !exact_zero {
    return Span::around(value)
  }
  Span::checked(
    if left < 0.0 {
      @numerics.next_down(value)
    } else {
      value
    },
    if left > 0.0 {
      @numerics.next_up(value)
    } else {
      value
    },
  )
}

///|
fn sum_span(a : Double, b : Double) -> Span? {
  let sum = a + b
  let virtual_b = sum - a
  let virtual_a = sum - virtual_b
  let left = a - virtual_a + (b - virtual_b)
  if !finite(sum) || !finite(left) {
    return Span::around(sum)
  }
  Span::rounded(sum, left, true)
}

///|
/// Whether a number's size is a normal double's.
fn is_normal(v : Double) -> Bool {
  finite(v) && v.abs() >= 2.2250738585072014e-308
}

///|
fn power_of_two(v : Double) -> Bool {
  is_normal(v) && (v.reinterpret_as_uint64() & 0xfffffffffffffUL) == 0UL
}

///|
fn product_span(a : Double, b : Double) -> Span? {
  let product = a * b
  if !finite(product) {
    return None
  }
  if a == 0.0 ||
    b == 0.0 ||
    a.abs() == 1.0 ||
    b.abs() == 1.0 ||
    (
      is_normal(product) &&
      ((power_of_two(a) && is_normal(b)) || (power_of_two(b) && is_normal(a)))
    ) {
    return Some(Span::exact(product))
  }
  Span::rounded(product, @det.fma(a, b, -product), false)
}

///|
fn quotient_span(a : Double, divisor : Double) -> Span? {
  let quotient = a / divisor
  if !finite(quotient) {
    return None
  }
  if a == 0.0 ||
    divisor == 1.0 ||
    a.abs() == divisor ||
    (power_of_two(divisor) && is_normal(a) && is_normal(quotient)) {
    return Some(Span::exact(quotient))
  }
  Span::rounded(quotient, @det.fma(-quotient, divisor, a), false)
}

///|
priv suberror NoSpan

///|
fn Span::add(self : Span, other : Span) -> Span raise NoSpan {
  if self.equals(0.0) {
    return other
  }
  if other.equals(0.0) {
    return self
  }
  guard sum_span(self.lo, other.lo) is Some(lo) &&
    sum_span(self.hi, other.hi) is Some(hi) &&
    Span::checked(lo.lo, hi.hi) is Some(s) else {
    raise NoSpan
  }
  s
}

///|
fn Span::sub(self : Span, other : Span) -> Span raise NoSpan {
  self.add(other.negated())
}

///|
fn Span::mul(self : Span, other : Span) -> Span raise NoSpan {
  if self.equals(0.0) || other.equals(0.0) {
    return Span::exact(0.0)
  }
  if self.equals(1.0) {
    return other
  }
  if other.equals(1.0) {
    return self
  }
  if self.equals(-1.0) {
    return other.negated()
  }
  if other.equals(-1.0) {
    return self.negated()
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for
    pair in [
      (self.lo, other.lo),
      (self.lo, other.hi),
      (self.hi, other.lo),
      (self.hi, other.hi),
    ] {
    guard product_span(pair.0, pair.1) is Some(p) else { raise NoSpan }
    lo = fmin(lo, p.lo)
    hi = fmax(hi, p.hi)
  }
  guard Span::checked(lo, hi) is Some(s) else { raise NoSpan }
  s
}

///|
fn Span::over(self : Span, divisor : Double) -> Span raise NoSpan {
  guard finite(divisor) &&
    divisor > 0.0 &&
    quotient_span(self.lo, divisor) is Some(lo) &&
    quotient_span(self.hi, divisor) is Some(hi) &&
    Span::checked(lo.lo, hi.hi) is Some(s) else {
    raise NoSpan
  }
  s
}

///|
fn Span::fits(self : Span, bound : Double) -> Bool {
  is_normal(bound) && bound > 0.0 && self.lo >= -bound && self.hi <= bound
}

///|
/// Sums and products of limits, rounded down.
fn lower_add(a : Double, b : Double) -> Double {
  if a == 0.0 {
    b
  } else if b == 0.0 {
    a
  } else {
    @numerics.next_down(a + b)
  }
}

///|
fn lower_mul(a : Double, b : Double) -> Double {
  if a == 0.0 || b == 0.0 {
    0.0
  } else {
    @numerics.next_down(a * b)
  }
}

///|
fn gamma_lower(operations : Double) -> Double {
  let nu = lower_mul(operations, 1.1102230246251565e-16)
  @numerics.next_down(nu / @numerics.next_up(1.0 - nu))
}
