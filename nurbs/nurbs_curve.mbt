// `solidcore-nurbs/src/spline/curve.rs`: rational B-spline curves that are valid
// by construction, and their exact Bézier pieces. 2D curves are curves with
// z = 0.
//
// A `NurbsCurve` is only made by `NurbsCurve::from_homogeneous`, which checks
// everything that ties its parts together: the degree, `n + degree + 1` knots for
// `n` control points, knots that never decrease, room to clamp them, no inner
// knot repeated more than the degree, a non-empty domain, finite points no
// further than `MAX_COORDINATE` from the origin, positive weights that can be
// divided by. Arithmetic on a valid curve can still overflow or run out of
// precision, so its operations raise.
//
// Every piece carries intervals that hold its exact control points
// (`HInterval`): the curve's own, then every knot insertion done in intervals,
// each factor from knot differences. So what the pieces stand for is exactly the
// curve as given, whatever rounding happened on the way; their control points in
// floating point are numbers inside those intervals.

///|
/// Furthest a control point may be from the origin along any axis (mm).
const MAX_COORDINATE : Double = 1.0e12

///|
/// A rational B-spline curve of a degree with knots and homogeneous control
/// points, checked when it is made.
#derive(Eq, Debug)
struct NurbsCurve {
  degree : Int32
  knots : Array[Double]
  exact : Array[HInterval]
}

///|
/// The curve over homogeneous control points `(x·w, y·w, z·w, w)`.
pub fn NurbsCurve::from_homogeneous(
  degree : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
) -> NurbsCurve raise SplineError {
  let n = ctrl.length()
  let p = degree
  if p < 1 || p > MAX_SPLINE_DEGREE {
    raise Unsupported("degree \{p} (1 to \{MAX_SPLINE_DEGREE})")
  }
  if n <= p || knots.length() != n + p + 1 {
    raise Invalid(
      "\{n} control points of degree \{p} need \{n + p + 1} knots, not \{knots.length()}",
    )
  }
  check_knots(knots)
  // Clamping inserts each end of the domain up to `p` times more.
  if knots.length() + 2 * p > MAX_KNOTS {
    raise TooLarge(
      "\{knots.length()} knots of degree \{p} (at most \{MAX_KNOTS - 2 * p})",
    )
  }
  let lo = knots[p]
  let hi = knots[n]
  if hi <= lo {
    raise Invalid("the curve's domain is empty")
  }
  for run in knots[p + 1:n].chunk_by((a, b) => a == b) {
    let u = run[0]
    if run.length() > p && lo < u && u < hi {
      raise Invalid("the inner knot \{shown(u)} repeats more than the degree")
    }
  }
  for h in ctrl {
    if !(h.w.is_finite() && h.w > 0.0) {
      raise Invalid("weights must be positive numbers")
    }
    if h.w < MIN_POSITIVE {
      raise Invalid("a weight of \{h.w} is too small to divide by")
    }
    guard h.project() is Some(q) else {
      raise Invalid("a control point is not finite")
    }
    if q.x.abs().fmax(q.y.abs()).fmax(q.z.abs()) > MAX_COORDINATE {
      raise TooLarge(
        "a control point more than \{shown(MAX_COORDINATE)} mm from the origin",
      )
    }
  }
  { degree: p, knots: knots.to_owned(), exact: ctrl.map(HInterval::point), }
}

///|
/// Element `i`, which a decomposition of a valid curve always has.
fn[T] piece_part(list : ArrayView[T], i : Int32) -> T raise SplineError {
  match list.get(i) {
    Some(x) => x
    None => raise Invalid("Bézier decomposition")
  }
}

///|
/// The curve's Bézier pieces: one per span of non-zero length of its domain, in
/// order. The curve is clamped on its domain, then split in one pass (NURBS Book
/// A5.6), in work linear in its length, all in intervals. An inner knot repeated
/// more than the degree (a curve broken there) is refused when the curve is made;
/// this refuses it too.
pub fn NurbsCurve::pieces(
  self : NurbsCurve,
) -> Array[CurvePiece] raise SplineError {
  let p = self.degree
  let (u, pw) = clamp_row(p, self.knots, self.exact)
  let m = u.length() - 1
  let mut piece = Array::makei(p + 1, i => piece_part(pw, i))
  let factors = Array::make(p, (Interval::point(0.0), Interval::point(0.0)))
  let out = []
  // `a` is the last index of the knot that starts the piece, `b` walks to the one
  // that ends it.
  let mut a = p
  let mut b = p + 1
  while b < m {
    let first = b
    while b < m && u[b + 1] == u[b] {
      b += 1
    }
    let mult = b - first + 1
    let end = b >= m
    if !end && mult > p {
      raise Invalid(
        "the inner knot \{shown(u[b])} repeats more than the degree",
      )
    }
    let ua = u[a]
    let ub = u[b]
    let next = Array::make(p + 1, hinterval_zero)
    if mult < p {
      // Insert `ub` until it repeats `p` times; the piece's points become Bézier
      // points, and the next piece's first ones fall out on the way.
      for j = p; j > mult; j = j - 1 {
        factors[j - mult - 1] = interval_factors(ua, ub, piece_part(u, a + j))
      }
      let r = p - mult
      for j in 1..<(r + 1) {
        let s = mult + j
        for k = p; k >= s; k = k - 1 {
          let (alpha, beta) = factors[k - s]
          piece[k] = piece[k].blend(alpha, piece[k - 1], beta)
        }
        if !end {
          next[r - j] = piece[p]
        }
      }
    }
    if !piece.all(h => h.is_sound()) {
      raise Invalid(
        "the curve's points overflow, or its weights lose their precision",
      )
    }
    let last = b
    if !end {
      for i in (p - mult)..<(p + 1) {
        next[i] = piece_part(pw, last - p + i)
      }
      a = b
      b += 1
    }
    out.push({ span: (ua, ub), exact: piece, })
    piece = next
  }
  out
}

///|
/// One Bézier piece of a `NurbsCurve` over a span of its parameter: `degree + 1`
/// intervals that hold its exact homogeneous control points.
#derive(Eq, Debug)
struct CurvePiece {
  span : (Double, Double)
  exact : Array[HInterval]
}

///|
/// The part of the curve's parameter the piece covers.
pub fn CurvePiece::span(self : CurvePiece) -> (Double, Double) {
  self.span
}

///|
/// The homogeneous control points: each a point inside the interval that holds
/// the exact one.
pub fn CurvePiece::ctrl(self : CurvePiece) -> Array[@geom.HPoint] {
  self.exact.map(h => h.mid())
}
