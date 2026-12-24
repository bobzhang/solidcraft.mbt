// `solidcore-nurbs/src/spline/interval.rs`: intervals that hold the exact result
// of every operation on what they hold: each bound is the nearest number to its
// exact value, moved one step outward, and a nearest number is never more than
// half a step from the exact one (normal, subnormal or underflowed to zero
// alike). This is what the bounds of `NurbsCurve` are computed in, so they are
// proven, not estimated.

///|
/// The numbers from `lo` to `hi`.
#derive(Eq, Debug)
priv struct Interval {
  lo : Double
  hi : Double
}

///|
let interval_entire : Interval = {
  lo: -@double.infinity,
  hi: @double.infinity,
}

///|
/// Exactly `x`.
fn Interval::point(x : Double) -> Interval {
  { lo: x, hi: x, }
}

///|
/// The rounded `lo` and `hi` moved one step outward.
fn Interval::out(lo : Double, hi : Double) -> Interval {
  if lo.is_nan() || hi.is_nan() {
    interval_entire
  } else {
    { lo: @numerics.next_down(lo), hi: @numerics.next_up(hi), }
  }
}

///|
/// The four rounded products or quotients of the bounds, moved outward.
fn Interval::hull(a : Double, b : Double, c : Double, d : Double) -> Interval {
  if a.is_nan() || b.is_nan() || c.is_nan() || d.is_nan() {
    return interval_entire
  }
  Interval::out(a.fmin(b).fmin(c).fmin(d), a.fmax(b).fmax(c).fmax(d))
}

///|
fn Interval::plus(self : Interval, o : Interval) -> Interval {
  Interval::out(self.lo + o.lo, self.hi + o.hi)
}

///|
fn Interval::less(self : Interval, o : Interval) -> Interval {
  Interval::out(self.lo - o.hi, self.hi - o.lo)
}

///|
fn Interval::times(self : Interval, o : Interval) -> Interval {
  Interval::hull(self.lo * o.lo, self.lo * o.hi, self.hi * o.lo, self.hi * o.hi)
}

///|
/// Anything, when `o` holds zero.
fn Interval::over(self : Interval, o : Interval) -> Interval {
  if !(o.lo > 0.0 || o.hi < 0.0) {
    return interval_entire
  }
  Interval::hull(self.lo / o.lo, self.lo / o.hi, self.hi / o.lo, self.hi / o.hi)
}

///|
fn Interval::is_finite(self : Interval) -> Bool {
  self.lo.is_finite() && self.hi.is_finite()
}

///|
/// A number held: the midpoint, correctly rounded, so between the bounds even in
/// the subnormal range (Rust's `f64::midpoint`).
fn Interval::mid(self : Interval) -> Double {
  let { lo: a, hi: b, } = self
  let half_most = @double.max_value / 2.0
  if a.abs() <= half_most && b.abs() <= half_most {
    (a + b) / 2.0
  } else if a.abs() < MIN_POSITIVE * 2.0 {
    a + b / 2.0
  } else if b.abs() < MIN_POSITIVE * 2.0 {
    a / 2.0 + b
  } else {
    a / 2.0 + b / 2.0
  }
}

///|
/// A homogeneous point each of whose coordinates is held by an interval.
#derive(Eq, Debug)
priv struct HInterval {
  x : Interval
  y : Interval
  z : Interval
  w : Interval
}

///|
let hinterval_zero : HInterval = HInterval::point(@geom.hpoint_zero)

///|
/// Exactly `h`.
fn HInterval::point(h : @geom.HPoint) -> HInterval {
  {
    x: Interval::point(h.x),
    y: Interval::point(h.y),
    z: Interval::point(h.z),
    w: Interval::point(h.w),
  }
}

///|
/// Finite, with a weight that is surely positive.
fn HInterval::is_sound(self : HInterval) -> Bool {
  self.x.is_finite() &&
  self.y.is_finite() &&
  self.z.is_finite() &&
  self.w.is_finite() &&
  self.w.lo > 0.0
}

///|
/// A point held by it.
fn HInterval::mid(self : HInterval) -> @geom.HPoint {
  { x: self.x.mid(), y: self.y.mid(), z: self.z.mid(), w: self.w.mid(), }
}

///|
/// The factors of the later and the earlier point for `u` between `lo < hi`.
fn interval_factors(
  lo : Double,
  u : Double,
  hi : Double,
) -> (Interval, Interval) {
  let lo = Interval::point(lo)
  let u = Interval::point(u)
  let hi = Interval::point(hi)
  let den = hi.less(lo)
  (u.less(lo).over(den), hi.less(u).over(den))
}

///|
/// `self·a + other·b`.
fn HInterval::blend(
  self : HInterval,
  a : Interval,
  other : HInterval,
  b : Interval,
) -> HInterval {
  let f = (p : Interval, q : Interval) => p.times(a).plus(q.times(b))
  {
    x: f(self.x, other.x),
    y: f(self.y, other.y),
    z: f(self.z, other.z),
    w: f(self.w, other.w),
  }
}

///|
impl Blend for HInterval with fn between(later, earlier, lo, u, hi) {
  let (a, b) = interval_factors(lo, u, hi)
  later.blend(a, earlier, b)
}
