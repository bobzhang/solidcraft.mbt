// Arcs, ellipses and conics made from other data. Ported from
// `crates/sketch/src/curves.rs`.

///|
/// The half axes of the ellipse `c + u cos t + v sin t`: the major one on the
/// side of `u`, and the minor one on that of `toward`.
pub fn ellipse_axes(
  u : @values.Vec2,
  v : @values.Vec2,
  toward : @values.Vec2,
) -> (@values.Vec2, @values.Vec2) {
  let p = u.x * u.x + v.x * v.x
  let s = u.y * u.y + v.y * v.y
  let q = u.x * u.y + v.x * v.y
  let spread = (@det.powi((p - s) / 2.0, 2) + q * q).sqrt()
  let big = (p + s) / 2.0 + spread
  // From the product of the two, which does not cancel as their difference does.
  let det = u.x * v.y - u.y * v.x
  let small = if big > 0.0 { det * det / big } else { 0.0 }
  let phi = 0.5 * @det.atan2(2.0 * q, p - s)
  let mut major = @values.vec2(@det.cos(phi), @det.sin(phi)).scale(big.sqrt())
  if major.dot(u) < 0.0 {
    major = major.scale(-1.0)
  }
  let mut minor = major.perp().scale(small.sqrt() / fmax(major.len(), 1.0e-12))
  if toward.dot(minor) < 0.0 {
    minor = minor.scale(-1.0)
  }
  (major, minor)
}

///|
/// The counter-clockwise arc about `o` from `from` to the angle of `to` (a full
/// turn when they meet) as a weighted quadratic spline, exactly: its points, and
/// its knots and weights.
pub fn arc_nurbs(
  o : @values.Vec2,
  from : @values.Vec2,
  to : @values.Vec2,
) -> (Array[@values.Vec2], Nurbs) {
  let r = (from - o).len()
  let start = @det.atan2(from.y - o.y, from.x - o.x)
  let mut sweep = rem_euclid(
    @det.atan2(to.y - o.y, to.x - o.x) - start,
    @values.TAU,
  )
  if sweep < 1.0e-12 {
    sweep = @values.TAU
  }
  let count = fmin(fmax((sweep / (@values.TAU / 4.0)).ceil(), 1.0), 4.0)
  let half = sweep / count / 2.0
  fn at(angle : Double, radius : Double) {
    o + @values.vec2(@det.cos(angle), @det.sin(angle)).scale(radius)
  }

  let pts = [from]
  let weights = [1.0]
  let knots = [0.0, 0.0, 0.0]
  let spans = count.to_int()
  for n in 0..<spans {
    let k = (2 * n + 1).to_double()
    pts.push(at(start + half * k, r / @det.cos(half)))
    pts.push(at(start + half * (k + 1.0), r))
    weights.append([@det.cos(half), 1.0])
    for _ in 0..<(if n + 1 == spans { 3 } else { 2 }) {
      knots.push((n + 1).to_double())
    }
  }
  (pts, { knots, weights, })
}

///|
/// The middle of the counter-clockwise arc about `o` from `start` to `end`, as
/// far out as `start`; `None` for an arc of no radius.
pub fn arc_middle(
  o : @values.Vec2,
  start : @values.Vec2,
  end : @values.Vec2,
) -> @values.Vec2? {
  let (u, v) = (start - o, end - o)
  let r = @det.hypot(u.x, u.y)
  if r <= 2.220446049250313e-16 || !@values.is_finite(r) {
    return None
  }
  let a0 = @det.atan2(u.y, u.x)
  let mut sweep = @det.atan2(v.y, v.x) - a0
  if !@values.is_finite(sweep) {
    return None
  }
  while sweep <= 1.0e-12 {
    sweep += @values.TAU
  }
  let half = a0 + sweep / 2.0
  Some(@values.vec2(o.x + r * @det.cos(half), o.y + r * @det.sin(half)))
}

///|
/// The `rho` that puts the middle of the conic nearest to `p`, always one a conic
/// can have.
pub fn conic_rho_from_point(
  a : @values.Vec2,
  apex : @values.Vec2,
  b : @values.Vec2,
  p : @values.Vec2,
) -> Double {
  let mid = (a + b).scale(0.5)
  let d = apex - mid
  let len2 = d.dot(d)
  if !@values.is_finite(len2) || len2 < 1.0e-12 {
    return 0.5
  }
  let t = (p - mid).dot(d) / len2
  if @values.is_finite(t) {
    fmin(fmax(t, 1.0e-3), 1.0 - 1.0e-3)
  } else {
    0.5
  }
}
