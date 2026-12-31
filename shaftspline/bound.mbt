// Numbers held between two ends, for lengths that are proved: sines, arc tangents, and how far a
// curve can be from its chord. Ported from `crates/feature-shaft-spline/src/bound.rs`.

///|
type Ivl = @geom.Ivl

///|
fn exact(x : Double) -> Ivl {
  if is_finite(x) {
    Ivl::point(x)
  } else {
    Ivl::whole()
  }
}

///|
fn between(lo : Double, hi : Double) -> Ivl {
  Ivl::new(lo, hi)
}

///|
fn opposite(x : Ivl) -> Ivl {
  between(-x.hi, -x.lo)
}

///|
fn squared(x : Ivl) -> Ivl {
  if !(is_finite(x.lo) && is_finite(x.hi) && x.lo <= x.hi) {
    return Ivl::whole()
  }
  let a = smaller(x.lo.abs(), x.hi.abs())
  let b = larger(x.lo.abs(), x.hi.abs())
  let lo = if x.lo <= 0.0 && x.hi >= 0.0 {
    0.0
  } else {
    larger(@geom.round_down(a * a), 0.0)
  }
  between(lo, @geom.round_up(b * b))
}

///|
const TAU : Double = 6.283185307179586

///|
const PI : Double = 3.141592653589793

///|
const HALF_PI : Double = 1.5707963267948966

///|
/// The largest angle whose sine is worked out (rad).
const MOST_ANGLE : Double = 1048576.0

///|
const SINE_TERMS : Int32 = 10

///|
const SINE_REST : Double = 1.0e-21

///|
const ATAN_TERMS : Int32 = 13

///|
const ATAN_REST : Double = 1.5e-19

///|
fn pi() -> Ivl {
  between(PI, @numerics.next_up(PI))
}

///|
/// The sine and the cosine of `x`.
fn sin_cos_at(x : Double) -> (Ivl, Ivl) {
  let any = between(-1.0, 1.0)
  if !(x.abs() <= MOST_ANGLE) {
    return (any, any)
  }
  let quarters = rounded(x / HALF_PI)
  let t = exact(x) - exact(quarters) * (pi() * exact(0.5))
  if !(t.mag() <= 1.0) {
    return (any, any)
  }
  let one = exact(1.0)
  let y = squared(t)
  let mut sine = one
  let mut cosine = one
  for k = SINE_TERMS; k >= 1; k = k - 1 {
    let k = k.to_double()
    sine = one - y / exact(2.0 * k * (2.0 * k + 1.0)) * sine
    cosine = one - y / exact((2.0 * k - 1.0) * 2.0 * k) * cosine
  }
  let rest = between(-SINE_REST, SINE_REST)
  let (s, c) = (t * sine + rest, cosine + rest)
  let (s, c) = match quarters.to_int64() & 3L {
    0 => (s, c)
    1 => (c, opposite(s))
    2 => (opposite(s), opposite(c))
    _ => (opposite(c), s)
  }
  (cut_to_one(s), cut_to_one(c))
}

///|
/// The nearest whole number, halves away from zero.
fn rounded(x : Double) -> Double {
  let whole = x.trunc()
  if (x - whole).abs() >= 0.5 {
    whole + (if x < 0.0 { -1.0 } else { 1.0 })
  } else {
    whole
  }
}

///|
fn atan_at(x : Double) -> Ivl {
  if x.is_nan() {
    return Ivl::whole()
  }
  let one = exact(1.0)
  let quarter_turn = pi() * exact(0.5)
  if x.is_inf() {
    return if x > 0.0 { quarter_turn } else { opposite(quarter_turn) }
  }
  let turned = x.abs() > 1.0
  let t = if turned { one / exact(x) } else { exact(x) }
  let halved = (t : Ivl) => t / (one + (one + squared(t)).sqrt())
  let u = halved(halved(t))
  if !(u.mag() <= 0.25) {
    return Ivl::whole()
  }
  let y = squared(u)
  let mut series = one / exact((2 * ATAN_TERMS + 1).to_double())
  for k = ATAN_TERMS - 1; k >= 0; k = k - 1 {
    series = one / exact((2 * k + 1).to_double()) - y * series
  }
  let inner = exact(4.0) * (u * series + between(-ATAN_REST, ATAN_REST))
  if !turned {
    inner
  } else if x > 0.0 {
    quarter_turn - inner
  } else {
    opposite(quarter_turn) - inner
  }
}

///|
/// How far `p` can be from a point held in a box.
fn off(p : Point, held : (Ivl, Ivl)) -> Double {
  magnitude((exact(p.x) - held.0, exact(p.y) - held.1))
}

///|
/// A length no less than the distance of two points.
fn apart(a : Point, b : Point) -> Double {
  off(a, (exact(b.x), exact(b.y)))
}

///|
/// The middle of `[lo, hi]` and a length that reaches both ends from it.
fn half_width(lo : Double, hi : Double) -> (Double, Double) {
  let m = 0.5 * (lo + hi)
  let below = m - lo
  let above = hi - m
  let r = if below.is_nan() || above.is_nan() {
    @double.infinity
  } else {
    @numerics.next_up(larger(below, above))
  }
  (m, r)
}

///|
fn sin_cos_over(angle : Ivl) -> (Ivl, Ivl) {
  let any = between(-1.0, 1.0)
  if !angle.is_finite() {
    return (any, any)
  }
  let (m, r) = half_width(angle.lo, angle.hi)
  if !is_finite(r) {
    return (any, any)
  }
  let (s, c) = sin_cos_at(m)
  let spread = between(-r, r)
  let q = (exact(r) * exact(r) * exact(0.5)).hi
  let rest = between(-q, q)
  let sine = s + c * spread + rest
  let cosine = c + s * spread + rest
  (cut_to_one(sine), cut_to_one(cosine))
}

///|
fn cut_to_one(x : Ivl) -> Ivl {
  let lo = if x.lo > -1.0 { x.lo } else { -1.0 }
  let hi = if x.hi < 1.0 { x.hi } else { 1.0 }
  between(lo, hi)
}

///|
fn atan_over(x : Ivl) -> Ivl {
  if has_nan(x) {
    return Ivl::whole()
  }
  let (lo, hi) = (atan_at(x.lo).lo, atan_at(x.hi).hi)
  if lo <= hi {
    between(lo, hi)
  } else {
    Ivl::whole()
  }
}

///|
fn turned_box(angle : Ivl, v : (Ivl, Ivl)) -> (Ivl, Ivl) {
  let (s, c) = sin_cos_over(angle)
  (c * v.0 - s * v.1, s * v.0 + c * v.1)
}

///|
/// The largest length of a vector in the box.
fn magnitude(v : (Ivl, Ivl)) -> Double {
  if has_nan(v.0) || has_nan(v.1) {
    return @double.infinity
  }
  let size = (squared(exact(v.0.mag())) + squared(exact(v.1.mag()))).sqrt().hi
  if is_finite(size) {
    size
  } else {
    @double.infinity
  }
}

///|
fn has_nan(x : Ivl) -> Bool {
  x.lo.is_nan() || x.hi.is_nan()
}

///|
/// The values within `r` of a place where a function has this value and slope, for a second
/// derivative held in `curvature` all the way.
fn taylor(value : Ivl, slope : Ivl, curvature : Ivl, r : Double) -> Ivl {
  let q = (exact(r) * exact(r) * exact(0.5)).hi
  value + slope * between(-r, r) + curvature * between(0.0, q)
}

///|
/// The same on one side only.
fn taylor_from_end(
  value : Ivl,
  slope : Ivl,
  curvature : Ivl,
  h : Double,
  forward : Bool,
) -> Ivl {
  let q = (exact(h) * exact(h) * exact(0.5)).hi
  let step = if forward { between(0.0, h) } else { between(-h, 0.0) }
  value + slope * step + curvature * between(0.0, q)
}

///|
/// Where the first and the second derivative of a stretch of a curve lie.
priv struct Bend {
  first : (Ivl, Ivl)
  second : (Ivl, Ivl)
  second_size : Double
}

///|
fn Bend::unknown() -> Bend {
  let any = (Ivl::whole(), Ivl::whole())
  { first: any, second: any, second_size: @double.infinity, }
}

///|
/// How far a stretch of a curve over a parameter range `h` long can be from the chord `p0 p1`,
/// whose ends are within `e` of it.
fn chord_bound(
  h : Double,
  p0 : Point,
  p1 : Point,
  e : Double,
  bend : Bend,
) -> Double {
  if !(e >= 0.0) || !(p0.is_finite() && p1.is_finite()) {
    return @double.infinity
  }
  let hh = exact(h) * exact(h) * exact(0.125)
  let plain = (hh * exact(bend.second_size)).hi
  let across = across_bound(hh, e, p0, p1, bend)
  let best = if across < plain { across } else { plain }
  let result = (exact(best) + exact(e)).hi
  if result.is_nan() {
    @double.infinity
  } else {
    result
  }
}

///|
/// The part of the bend across the chord, where the curve runs along it all the way.
fn across_bound(
  hh : Ivl,
  e : Double,
  p0 : Point,
  p1 : Point,
  bend : Bend,
) -> Double {
  let wide = 2.0 * e
  let slack = between(-wide, wide)
  let c0 = exact(p1.x) - exact(p0.x) + slack
  let c1 = exact(p1.y) - exact(p0.y) + slack
  let len = (squared(c0) + squared(c1)).sqrt()
  if !(len.lo > 0.0) {
    return @double.infinity
  }
  let along = c0 * bend.first.0 + c1 * bend.first.1
  if !(along.lo > 0.0 || along.hi < 0.0) {
    return @double.infinity
  }
  let cross = (c0 * bend.second.1 - c1 * bend.second.0) / len
  if has_nan(cross) {
    return @double.infinity
  }
  let bound = (hh * exact(cross.mag())).hi
  if bound.is_nan() {
    @double.infinity
  } else {
    bound
  }
}
