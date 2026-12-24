// `solidcore-nurbs/src/spline_space.rs`, its last part: `Monotone`, a monotone
// piecewise cubic through increasing data, for reparameterising curves (the
// curve-network surface's, solidcore's `nurbs::network`): Fritsch and Carlson,
// "Monotone piecewise cubic interpolation", SIAM J. Numer. Anal. 17 (1980), with the
// weighted harmonic-mean slopes of Fritsch and Butland (1984).

///|
/// The largest factor on a `Monotone`'s end slope that keeps it increasing for any
/// data: the side of Fritsch and Carlson's square, which bounds the function through
/// two points. Through three points or more any factor below 5 would do (both derived
/// at `Monotone::with_end_factors`).
pub const MAX_END_FACTOR : Double = 3.0

///|
/// A monotone piecewise cubic Hermite function through `(x_k, y_k)`, both strictly
/// increasing (Fritsch and Carlson): slopes are the weighted harmonic means of the
/// neighbouring secants (Fritsch and Butland), the secant at the ends. Its slope is
/// positive everywhere, and through two points it is the straight line. With end
/// factors (`Monotone::with_end_factors`) an end interval through three points or more
/// is its cubic run at another speed.
#derive(Eq, Debug)
struct Monotone {
  x : Array[Double]
  y : Array[Double]
  m : Array[Double]
  /// The factor on each end slope that the end interval's change of speed carries (1:
  /// none).
  ends : (Double, Double)
}

///|
/// The monotone cubic through `(x, y)`.
///
/// Raises `Input` for fewer than two points, counts that differ, or values that are
/// not finite or do not increase strictly; `Numerical` for points so close together
/// that a slope is not a finite number.
pub fn Monotone::new(
  x : ArrayView[Double],
  y : ArrayView[Double],
) -> Monotone raise SpaceRefusal {
  let n = x.length()
  if n < 2 || y.length() != n {
    raise Input
  }
  if !finite_increasing(x) || !finite_increasing(y) {
    raise Input
  }
  let h = Array::makei(n - 1, i => x[i + 1] - x[i])
  let d = Array::makei(n - 1, i => (y[i + 1] - y[i]) / h[i])
  let m = [d[0]]
  for i in 0..<(n - 2) {
    let h0 = h[i]
    let h1 = h[i + 1]
    let w1 = 2.0 * h1 + h0
    let w2 = h1 + 2.0 * h0
    m.push((w1 + w2) / (w1 / d[i] + w2 / d[i + 1]))
  }
  m.push(d[n - 2])
  // Finite points can still give a secant that overflows (a rise over a width below
  // the smallest normal number), and then no slope is a number.
  if [h, d, m].any(v => v.any(c => !c.is_finite())) {
    raise Numerical
  }
  { x: x.to_owned(), y: y.to_owned(), m, ends: (1.0, 1.0), }
}

///|
/// `Monotone::new` with the slope at each end made `factors` times that end's secant (a
/// factor of exactly 1 leaves the end as it is). The values at the points are
/// unchanged, and so is everything but the end intervals.
///
/// Through two points both ends are ends: the cubic's end slopes are scaled. Any
/// factors in `(0, MAX_END_FACTOR]` keep it increasing. Write `α` and `β` for the end
/// slopes in secants. Fritsch and Carlson (1980) show the cubic is monotone when `α` and
/// `β` both lie in `[0, 3]`. Past 3 it is monotone only for some `β` (their region
/// reaches `α = 4` at `β = 1`), so the largest factor would depend on the data. A factor
/// of 0 stops the function at that end.
///
/// In `(0, 3]²` the slope is positive everywhere but at one corner. On an interval the
/// slope is `Δ q(t)` with `q(t) = α + (6 − 4α − 2β) t + 3 (α + β − 2) t²`. Where `α + β >
/// 2` its least value on `[0, 1]` is at `t* = (2α + β − 3) / (3 (α + β − 2))` when that
/// lies inside, and it is `α − (2α + β − 3)² / (3 (α + β − 2))`. Fritsch and Carlson's
/// ellipse is where that value is 0; it meets the square's sides `α = 3` and `β = 3` only
/// at their ends: at `α = 3` the value is `β (3 − β) / (3 (β + 1))`, 0 only for `β = 0` or
/// `β = 3`. Factors are above 0, so the one point left is `α = β = 3`, where `q(t) = 3 (1
/// − 2t)²` touches 0 at the midpoint. So the function stops only where both factors are
/// `MAX_END_FACTOR`.
///
/// Through three points or more an end interval keeps its strength-1 cubic `c` and runs it
/// at another speed (#24168 review). Scaling the cubic's end slope instead would move its
/// second derivative at the inner node: a cubic Hermite's there is `(2 m₀ + 4 m₁ − 6 Δ) /
/// h`, so `m₀ → σ m₀` adds `2 (σ − 1) m₀ / h` on one side only. The function would then be
/// C1 there with a jump the strength-1 function does not have, and a cubic spline with a
/// simple knot there misses a curve placed by it by about that jump times `h² / 8`. On the
/// first interval, with `s = (x − x₀) / h`, the function is `c(x₀ + h τ(s))` with the
/// quartic `τ(s) = s + (σ − 1) s (1 − s)³`: the polynomial of least degree with `τ(0) = 0`,
/// `τ(1) = 1`, `τ'(0) = σ`, `τ'(1) = 1` and `τ''(1) = 0`. Its slope at `x₀` is `σ c'(x₀)`,
/// `σ` secants. At the inner node `τ' = 1` and `τ'' = 0`, so the value, slope and second
/// derivative (`c'' τ'² + c' τ'' / h`) are `c`'s: the function is as smooth there as at
/// strength 1. The last interval takes the mirror image, `1 − τ(1 − s)`.
///
/// It increases for any factor in `(0, 5)`, whatever the data. Its slope is `c' τ'`, and
/// `c' > 0`. `τ'(s) = 1 + (σ − 1) g(s)` with `g(s) = (1 − s)² (1 − 4s)`; `g' = (1 − s) (12 s
/// − 6)` is 0 inside only at `s = ½`, so `g` runs from `g(½) = −¼` to `g(0) = 1`. So `τ' ≥ σ`
/// for `σ < 1` and `τ' ≥ (5 − σ) / 4` for `σ > 1`. `τ` maps `[0, 1]` onto itself, so `c` is
/// read on its own interval only.
///
/// At factor 1 the function is C1 at its nodes as well: Fritsch and Butland's slopes do not
/// match second derivatives. That jump comes from the data, not from a factor. It is 0
/// where the points lie on a line. Through three evenly spaced points with the middle value
/// `e` off the line it is `64 e²` (secants `1 ± 2e`, inner slope `1 − 4e²`); with uneven
/// spacing it is first order in `e`. The change of speed leaves it as it is.
///
/// Raises as `Monotone::new`; `Input` for a factor that is not a number in `(0,
/// MAX_END_FACTOR]`; `Numerical` for an end slope that overflows once scaled (a finite
/// secant near the largest number times the factor).
pub fn Monotone::with_end_factors(
  x : ArrayView[Double],
  y : ArrayView[Double],
  factors : (Double, Double),
) -> Monotone raise SpaceRefusal {
  let taken = (f : Double) => f > 0.0 && f <= MAX_END_FACTOR
  if !taken(factors.0) || !taken(factors.1) {
    raise Input
  }
  let f = Monotone::new(x, y)
  let last = f.m.length() - 1
  // The end slope is the factor times the end secant either way (scaled through two
  // points, the change of speed's `τ'(0) = σ` through more): a finite secant can
  // overflow there, and then the end slope is not a number.
  if !(f.m[0] * factors.0).is_finite() || !(f.m[last] * factors.1).is_finite() {
    raise Numerical
  }
  if f.m.length() > 2 {
    return { ..f, ends: factors, }
  }
  // (a factor of 1 leaves the slope as it is)
  f.m[0] = f.m[0] * factors.0
  f.m[last] = f.m[last] * factors.1
  f
}

///|
/// `τ(s) = s + (σ − 1) s (1 − s)³` and its derivatives, written with σ itself: `τ' = 1 +
/// (σ − 1) g = σ g + (1 − g)` with `g = (1 − s)² (1 − 4s)`, so at the end (`g = 1`) it is σ
/// exactly, where `σ − 1` would round to −1 for σ below 2^-53 and give 0. `τ = σ s r³ + s (1
/// − r³)` the same way. `τ'' = (σ − 1) g'` keeps σ − 1: rounding it moves `τ''` by a part of
/// `τ''` itself.
fn quartic_speed(sigma : Double, s : Double) -> (Double, Double, Double) {
  let r = 1.0 - s
  let r3 = r * r * r
  let g = r * r * (1.0 - 4.0 * s)
  (
    sigma * s * r3 + s * (1.0 - r3),
    sigma * g + (1.0 - g),
    (sigma - 1.0) * r * (12.0 * s - 6.0),
  )
}

///|
/// The change of speed on interval `k` (`Monotone::with_end_factors`): `τ(s)`, `τ'(s)` and
/// `τ''(s)` at `s` in `[0, 1]`, or `None` where the interval keeps its speed.
fn Monotone::speed(
  self : Monotone,
  k : Int32,
  s : Double,
) -> (Double, Double, Double)? {
  let n = self.x.length()
  let (first, last) = self.ends
  if n < 3 {
    None
  } else if k == 0 && first != 1.0 {
    Some(quartic_speed(first, s))
  } else if k + 2 == n && last != 1.0 {
    // the mirror image 1 − τ(1 − s)
    let (t, d1, d2) = quartic_speed(last, 1.0 - s)
    Some((1.0 - t, d1, -d2))
  } else {
    None
  }
}

///|
/// The value and the first two derivatives at `t` (clamped to the points' range).
pub fn Monotone::eval(self : Monotone, t : Double) -> (Double, Double, Double) {
  let n = self.x.length()
  // held to [lo, hi], a NaN left one
  let t = t.held(self.x[0], self.x[n - 1])
  let k = (partition_point(self.x, x => x <= t) - 1).max(0).min(n - 2)
  let x0 = self.x[k]
  let y0 = self.y[k]
  let y1 = self.y[k + 1]
  let m0 = self.m[k]
  let m1 = self.m[k + 1]
  let h = self.x[k + 1] - x0
  let s = (t - x0) / h
  let speed = self.speed(k, s)
  let s = match speed {
    Some((tau, _, _)) => tau
    None => s
  }
  let s2 = s * s
  let s3 = s * s * s
  let value = (2.0 * s3 - 3.0 * s2 + 1.0) * y0 +
    (s3 - 2.0 * s2 + s) * h * m0 +
    (-2.0 * s3 + 3.0 * s2) * y1 +
    (s3 - s2) * h * m1
  let d1 = (
      (6.0 * s2 - 6.0 * s) * y0 +
      (3.0 * s2 - 4.0 * s + 1.0) * h * m0 +
      (-6.0 * s2 + 6.0 * s) * y1 +
      (3.0 * s2 - 2.0 * s) * h * m1
    ) /
    h
  let d2 = (
      (12.0 * s - 6.0) * y0 +
      (6.0 * s - 4.0) * h * m0 +
      (-12.0 * s + 6.0) * y1 +
      (6.0 * s - 2.0) * h * m1
    ) /
    (h * h)
  match speed {
    // the cubic at x₀ + h τ(s): the chain rule
    Some((_, ds, dds)) => (value, d1 * ds, d2 * ds * ds + d1 * dds / h)
    None => (value, d1, d2)
  }
}
