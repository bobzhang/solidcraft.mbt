// Ported from the parts of solidcore/crates/solidcore-step/src/eval.rs that say whether a
// B-spline is closed. For a surface the original asks its kernel for a certified bound on the
// gap between the two boundary curves; here that bound is taken only where the two lines of
// control points have the same weights (the largest distance between their points), and the
// flag is `.U.` where neither that nor a sample decides.

///|
/// Whether knots are clamped with exactly `degree + 1` equal ones at each end.
fn clamped_exactly(knots : Array[Double], degree : Int32) -> Bool {
  let (_, mults) = knots_of(knots)
  mults.length() >= 2 &&
  mults[0] == degree + 1 &&
  mults[mults.length() - 1] == degree + 1
}

///|
/// `.T.` when `d` is at most `tolerance`, `.F.` when it is more, `.U.` when rounding leaves
/// it on either side.
fn decide(d : Double, tolerance : Double) -> String {
  let slack = 1.0e-15 * d
  if d + slack <= tolerance {
    "T"
  } else if d - slack > tolerance {
    "F"
  } else {
    "U"
  }
}

///|
/// Whether the two ends of a curve are one point.
fn curve_closure(
  knots : Array[Double],
  points : Array[Vec3],
  weights : Array[Double]?,
  tolerance : Double,
) -> String {
  let degree = knots.length() - points.length() - 1
  let positive = match weights {
    Some(w) => w.length() == points.length() && w.iter().all(w => w > 0.0)
    None => true
  }
  if degree < 1 ||
    !positive ||
    !points.iter().all(p => p.is_finite()) ||
    !clamped_exactly(knots, degree) {
    return "U"
  }
  decide(points[0].dist(points[points.length() - 1]), tolerance)
}

///|
/// How far apart the two ends of a curve in a surface's parameters may be and still be one
/// point: the rounding of points of their size, but less than the curve's own range.
fn pcurve_tolerance(points : Array[Vec2]) -> Double {
  let mut size = 0.0
  let mut range = 0.0
  for of in [(p : Vec2) => p.x, (p : Vec2) => p.y] {
    let mut lo = inf
    let mut hi = -inf
    for p in points {
      lo = fmin(lo, of(p))
      hi = fmax(hi, of(p))
    }
    size = fmax(size, fmax(lo.abs(), hi.abs()))
    range = fmax(range, hi - lo)
  }
  fmin(1.0e-12 * size, 1.0e-6 * range)
}

///|
/// Whether the surface meets itself along u and along v.
fn SplineSurface::closure(
  self : SplineSurface,
  tolerance : Double,
) -> (String, String) {
  let nu = self.points.length()
  let nv = self.points[0].length()
  let (du, dv) = (
    self.u_knots.length() - nu - 1,
    self.v_knots.length() - nv - 1,
  )
  let weight = (i : Int32, j : Int32) => {
    match self.weights {
      Some(w) => w[i][j]
      None => 1.0
    }
  }
  let (cu, cv) = (
    clamped_exactly(self.u_knots, du),
    clamped_exactly(self.v_knots, dv),
  )
  let flag = (
    clamped : Bool,
    count : Int32,
    across : Array[Double],
    a : (Int32) -> HPoint,
    b : (Int32) -> HPoint,
  ) => {
    if !clamped {
      return "U"
    }
    let mut same_weights = true
    let mut most = 0.0
    for k in 0..<count {
      let (p, q) = (a(k), b(k))
      if p.w != q.w {
        same_weights = false
      }
      most = fmax(most, p.xyz().scale(1.0 / p.w).dist(q.xyz().scale(1.0 / q.w)))
    }
    if cu && cv && same_weights && most * (1.0 + 1.0e-14) <= tolerance {
      return "T"
    }
    let (first, last) = (Array::makei(count, a), Array::makei(count, b))
    let (spans, _) = knots_of(across)
    for i in 1..<spans.length() {
      for t in [spans[i - 1], 0.5 * (spans[i - 1] + spans[i]), spans[i]] {
        if spline_point(across, first, t) is Some(p) &&
          spline_point(across, last, t) is Some(q) &&
          p.dist(q) * (1.0 - 1.0e-9) - 1.0e-12 * p.len() > tolerance {
          return "F"
        }
      }
    }
    "U"
  }
  let h = (i : Int32, j : Int32) => hpoint(self.points[i][j], weight(i, j))
  (
    flag(cu, nv, self.v_knots, j => h(0, j), j => h(nu - 1, j)),
    flag(cv, nu, self.u_knots, i => h(i, 0), i => h(i, nv - 1)),
  )
}
