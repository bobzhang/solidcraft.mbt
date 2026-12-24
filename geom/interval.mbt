// `interval.rs`: certified intervals. An outward enclosure of a real quantity,
// its arithmetic rounded outward by one ulp at each step, and the ray-box test a
// mesh pick uses to skip triangles a ray cannot meet. `Ivl` (ivl.mbt) is the other
// certified interval: its arithmetic widens each end by twice the rounding error
// of the operation, and it is the one the kernel's proofs compute with.

///|
/// An outward enclosure of a scalar quantity.
#derive(Eq, Debug)
pub(all) struct Interval {
  /// Lower enclosure endpoint.
  lo : Double
  /// Upper enclosure endpoint.
  hi : Double
}

///|
/// Exactly zero.
pub let interval_zero : Interval = { lo: 0.0, hi: 0.0, }

///|
/// The whole line: the enclosure of a value nothing bounds.
pub let interval_whole : Interval = {
  lo: @double.neg_infinity,
  hi: @double.infinity,
}

///|
/// The closed unit interval.
pub let interval_unit : Interval = { lo: 0.0, hi: 1.0, }

///|
/// The interval of half-widths about a midpoint, `[-0.5, 0.5]`.
pub let interval_centered : Interval = { lo: -0.5, hi: 0.5, }

///|
pub impl Default for Interval with fn default() {
  interval_zero
}

///|
/// A singleton with the supplied value as both endpoints.
pub fn Interval::point(value : Double) -> Interval {
  { lo: value, hi: value, }
}

///|
fn Interval::rounded(lo : Double, hi : Double) -> Interval {
  if lo.is_finite() && hi.is_finite() && lo <= hi {
    { lo: -@numerics.next_up(-lo), hi: @numerics.next_up(hi), }
  } else {
    interval_whole
  }
}

///|
/// Whether both endpoints are finite and ordered.
pub fn Interval::is_finite(self : Interval) -> Bool {
  self.lo.is_finite() && self.hi.is_finite() && self.lo <= self.hi
}

///|
/// The range of the square, retaining its zero lower bound across the origin.
pub fn Interval::square(self : Interval) -> Interval {
  if !self.is_finite() {
    return interval_whole
  }
  let low = if self.lo <= 0.0 && self.hi >= 0.0 {
    0.0
  } else {
    self.lo.abs().fmin(self.hi.abs())
  }
  let high = self.lo.abs().fmax(self.hi.abs())
  {
    lo: @numerics.next_down(low * low).fmax(0.0),
    hi: @numerics.next_up(high * high),
  }
}

///|
/// The positive square root of a nonnegative finite interval.
pub fn Interval::sqrt(self : Interval) -> Interval {
  if !self.is_finite() || self.lo < 0.0 {
    interval_whole
  } else {
    {
      lo: @numerics.next_down(self.lo.sqrt()).fmax(0.0),
      hi: @numerics.next_up(self.hi.sqrt()),
    }
  }
}

///|
/// Whether both endpoints are exactly zero.
pub fn Interval::is_zero(self : Interval) -> Bool {
  self.lo == 0.0 && self.hi == 0.0
}

///|
/// Whether zero lies within the closed interval.
pub fn Interval::contains_zero(self : Interval) -> Bool {
  self.lo <= 0.0 && self.hi >= 0.0
}

///|
/// An enclosure of all sums.
pub fn Interval::add(self : Interval, other : Interval) -> Interval {
  if self.is_zero() {
    other
  } else if other.is_zero() {
    self
  } else {
    Interval::rounded(self.lo + other.lo, self.hi + other.hi)
  }
}

///|
fn Interval::neg(self : Interval) -> Interval {
  { lo: -self.hi, hi: -self.lo, }
}

///|
/// An enclosure of all differences.
pub fn Interval::sub(self : Interval, other : Interval) -> Interval {
  if self.is_finite() &&
    self.lo == self.hi &&
    self.lo == other.lo &&
    self.lo == other.hi {
    interval_zero
  } else {
    self.add(other.neg())
  }
}

///|
fn Interval::products(
  a : Double,
  b : Double,
  c : Double,
  d : Double,
) -> Interval {
  if !(a.is_finite() && b.is_finite() && c.is_finite() && d.is_finite()) {
    return interval_whole
  }
  Interval::rounded(least_of_4(a, b, c, d), greatest_of_4(a, b, c, d))
}

///|
/// `fold(f64::INFINITY, f64::min)` over the four.
fn least_of_4(a : Double, b : Double, c : Double, d : Double) -> Double {
  @double.infinity.fmin(a).fmin(b).fmin(c).fmin(d)
}

///|
/// `fold(f64::NEG_INFINITY, f64::max)` over the four.
fn greatest_of_4(a : Double, b : Double, c : Double, d : Double) -> Double {
  @double.neg_infinity.fmax(a).fmax(b).fmax(c).fmax(d)
}

///|
/// An enclosure of all products.
pub fn Interval::mul(self : Interval, other : Interval) -> Interval {
  if !self.is_finite() || !other.is_finite() {
    interval_whole
  } else if self.is_zero() || other.is_zero() {
    interval_zero
  } else {
    Interval::products(
      self.lo * other.lo,
      self.lo * other.hi,
      self.hi * other.lo,
      self.hi * other.hi,
    )
  }
}

///|
/// An enclosure after multiplication by a scalar.
pub fn Interval::scale(self : Interval, factor : Double) -> Interval {
  if factor == 1.0 {
    self
  } else if factor == -1.0 {
    self.neg()
  } else {
    self.mul(Interval::point(factor))
  }
}

///|
/// An enclosure of all quotients, unbounded when the divisor contains zero.
pub fn Interval::div(self : Interval, other : Interval) -> Interval {
  if !self.is_finite() || !other.is_finite() || other.contains_zero() {
    interval_whole
  } else if other.lo == 1.0 && other.hi == 1.0 {
    self
  } else if other.lo == -1.0 && other.hi == -1.0 {
    self.neg()
  } else if self.is_zero() {
    interval_zero
  } else {
    Interval::products(
      self.lo / other.lo,
      self.lo / other.hi,
      self.hi / other.lo,
      self.hi / other.hi,
    )
  }
}

///|
/// The smallest interval covering both enclosures.
pub fn Interval::hull(self : Interval, other : Interval) -> Interval {
  { lo: self.lo.fmin(other.lo), hi: self.hi.fmax(other.hi), }
}

///|
/// The overlap, when the intervals have a point in common.
pub fn Interval::intersect(self : Interval, other : Interval) -> Interval? {
  let lo = self.lo.fmax(other.lo)
  let hi = self.hi.fmin(other.hi)
  if lo <= hi {
    Some({ lo, hi, })
  } else {
    None
  }
}

///|
/// The midpoint, calculated without overflow for finite endpoints.
pub fn Interval::midpoint(self : Interval) -> Double {
  self.lo * 0.5 + self.hi * 0.5
}

///|
/// The endpoints, from low to high.
pub fn Interval::pair(self : Interval) -> (Double, Double) {
  (self.lo, self.hi)
}

///|
/// Intersect an enclosed box (its x, y and z ranges) with a ray's parameter
/// range using outward intervals.
pub fn ray_bounds(
  bounds : (Interval, Interval, Interval),
  origin : @values.Vec3,
  direction : @values.Vec3,
  depth : Interval,
) -> Interval? {
  fn slab(
    bound : Interval,
    origin : Double,
    direction : Double,
    depth : Interval,
  ) {
    if direction == 0.0 {
      if origin < bound.lo || bound.hi < origin {
        None
      } else {
        Some(depth)
      }
    } else {
      depth.intersect(
        bound.sub(Interval::point(origin)).div(Interval::point(direction)),
      )
    }
  }

  let (x, y, z) = bounds
  guard slab(x, origin.x, direction.x, depth) is Some(depth) else {
    return None
  }
  guard slab(y, origin.y, direction.y, depth) is Some(depth) else {
    return None
  }
  slab(z, origin.z, direction.z, depth)
}

///|
/// Whether the forward ray can meet the coordinate bounds of a triangle.
pub fn ray_meets_triangle_bounds(
  triangle : (@values.Vec3, @values.Vec3, @values.Vec3),
  origin : @values.Vec3,
  direction : @values.Vec3,
) -> Bool {
  let (a, b, c) = triangle
  fn range(a : Double, b : Double, c : Double) -> Interval {
    { lo: a.fmin(b).fmin(c), hi: a.fmax(b).fmax(c), }
  }

  ray_bounds(
    (range(a.x, b.x, c.x), range(a.y, b.y, c.y), range(a.z, b.z, c.z)),
    origin,
    direction,
    { lo: 0.0, hi: @double.infinity, },
  )
  is Some(_)
}
