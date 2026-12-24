// `solidcore-nurbs/src/knot_cut.rs`: Boehm knot insertion and the exact cut of a
// B-spline to a piece of its domain, on homogeneous controls (NURBS Book eq.
// 5.10, §5.3).

///|
/// Most knots a cut takes. A record spline of 131,072 controls has at most degree
/// 16, so at most 131,089 knots; 262,144 covers that.
pub const CUT_MAX_KNOTS : Int32 = 262_144

///|
/// A cut's typed failure.
#derive(Eq, Debug)
pub(all) suberror SegmentError {
  /// Counts or knots the cut does not take.
  Input(String)
  /// A step of the cut that cannot fail did.
  Invariant(String)
  /// More knots than `CUT_MAX_KNOTS`.
  TooManyKnots
  /// `[a, b]` is not a piece of the domain `[lo, hi]`.
  Interval(a~ : Double, b~ : Double, lo~ : Double, hi~ : Double)
  /// A knot to insert outside the domain.
  Knot(Double)
}

///|
pub impl Show for SegmentError with fn output(self, logger) {
  logger.write_string(
    match self {
      Input(reason) | Invariant(reason) => reason
      TooManyKnots => "too many knots"
      Interval(a~, b~, lo~, hi~) =>
        "[\{shown(a)}, \{shown(b)}] is not a piece of the domain [\{shown(lo)}, \{shown(hi)}]"
      Knot(u) => "knot \{shown(u)} is outside the domain"
    },
  )
}

///|
pub extend SegmentError with Show::{to_string}

///|
/// The kind of failure a kernel reports for a cut refusal.
#derive(Eq, Debug)
pub(all) enum CutKind {
  /// Invalid input (`invalid input`).
  InvalidInput
  /// A broken internal step (`port invariant`).
  PortInvariant
  /// Input past a supported bound (`unsupported`).
  Unsupported
}

///|
/// The words a kernel error of this kind shows between its operation and its
/// reason.
pub fn CutKind::words(self : CutKind) -> String {
  match self {
    InvalidInput => "invalid input"
    PortInvariant => "port invariant"
    Unsupported => "unsupported"
  }
}

///|
/// How a kernel reports this refusal: its kind and reason.
pub fn SegmentError::kernel_reason(self : SegmentError) -> (CutKind, String) {
  match self {
    Input(reason) => (InvalidInput, reason)
    Invariant(reason) => (PortInvariant, reason)
    TooManyKnots => (Unsupported, "too many knots")
    Interval(..) => (InvalidInput, "segment interval outside the spline domain")
    Knot(_) => (InvalidInput, "knot outside the spline domain")
  }
}

///|
/// One Boehm insertion of `u` into a B-spline of degree `p` with homogeneous
/// control points (`knot_cut::insert_knot`): the second blend factor is one less
/// the first.
pub fn insert_knot_data(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  u : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise SegmentError {
  insert_knot_with(p, knots, ctrl, u, (lo, u, hi) => {
    let alpha = (u - lo) / (hi - lo)
    (alpha, 1.0 - alpha)
  })
}

///|
/// Boehm insertion with separate knot differences for both blend factors. This
/// retains the small factor beside a large homogeneous weight.
pub fn insert_guide_knot(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  u : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise SegmentError {
  insert_knot_with(p, knots, ctrl, u, guide_factors)
}

///|
fn guide_factors(lo : Double, u : Double, hi : Double) -> (Double, Double) {
  let span = hi - lo
  ((u - lo) / span, (hi - u) / span)
}

///|
/// Boehm insertion with the blend factors `factors(lo, u, hi)` gives: those of
/// the later and the earlier point.
pub fn insert_knot_with(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  u : Double,
  factors : (Double, Double, Double) -> (Double, Double),
) -> (Array[Double], Array[@geom.HPoint]) raise SegmentError {
  let n = ctrl.length()
  if p < 0 || n <= p || knots.length() != n + p + 1 {
    raise Input("knot and control point counts do not match the degree")
  }
  if knots.length() >= CUT_MAX_KNOTS {
    raise TooManyKnots
  }
  if !finite_in_order(knots) {
    raise Input("knots must be finite and not decrease")
  }
  // Every insertion factor divides by a difference of two knots: a vector whose
  // whole span overflows (knots near the largest number) would make one infinite
  // and its factor 0, a wrong curve with finite points. Its span finite, every
  // difference of two of its knots is.
  if !(knots[knots.length() - 1] - knots[0]).is_finite() {
    raise Input("knots must span a range a float holds")
  }
  guard find_span(knots, p, n, u) is Some(k) else { raise Knot(u) }
  let q = Array::makei(n + 1, i => {
    if i + p <= k {
      ctrl[i]
    } else if i > k {
      ctrl[i - 1]
    } else {
      // (`k - p < i <= k`, and `p <= k < n`, so `i` is 1 or more)
      let lo = knots[i]
      let hi = knots[i + p]
      let (alpha, beta) = if hi > lo { factors(lo, u, hi) } else { (1.0, 0.0) }
      ctrl[i].scale(alpha) + ctrl[i - 1].scale(beta)
    }
  })
  let nk = knots.to_owned()
  nk.insert(k + 1, u)
  (nk, q)
}

///|
/// The piece of a B-spline (degree `p`, knots, homogeneous control points) on
/// `[a, b]`, a sub-interval of its domain, as a clamped B-spline whose domain is
/// exactly `[a, b]`: Boehm insertion of `a` and `b` until each has multiplicity
/// `p` (NURBS Book §5.3), then the knots and control points between them.
pub fn segment_data(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  a : Double,
  b : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise SegmentError {
  segment_data_with(p, knots, ctrl, a, b, insert_knot_data)
}

///|
/// Exact tensor-row restriction using separate knot-difference factors
/// (`insert_guide_knot`).
pub fn segment_guide_data(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  a : Double,
  b : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise SegmentError {
  segment_data_with(p, knots, ctrl, a, b, insert_guide_knot)
}

///|
fn segment_data_with(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  a : Double,
  b : Double,
  insert : (Int32, ArrayView[Double], ArrayView[@geom.HPoint], Double) -> (
    Array[Double],
    Array[@geom.HPoint],
  ) raise SegmentError,
) -> (Array[Double], Array[@geom.HPoint]) raise SegmentError {
  let n = ctrl.length()
  if p < 0 || n <= p || knots.length() != n + p + 1 {
    raise Input("knot and control point counts do not match the degree")
  }
  let lo = knots[p]
  let hi = knots[n]
  if !(lo <= a && a < b && b <= hi) {
    raise Interval(a~, b~, lo~, hi~)
  }
  let mut k = knots.to_owned()
  let mut c = ctrl.to_owned()
  for t in [a, b] {
    for _ in 0..<p {
      if k.count(t) >= p {
        break
      }
      let (nk, nc) = insert(p, k, c, t)
      k = nk
      c = nc
    }
  }
  guard last_at(k, a) is Some(j0) && j0 >= p else {
    raise Invariant("segment start")
  }
  guard k.search(b) is Some(j1) && j1 > j0 else {
    raise Invariant("segment end")
  }
  guard c.get_view(start=j0 - p, end=j1) is Some(points) else {
    raise Invariant("segment control points")
  }
  let out = Array::make(p + 1, a)
  out.append(k[j0 + 1:j1])
  out.append(Array::make(p + 1, b))
  if out.length() != points.length() + p + 1 {
    raise Invariant("segment counts")
  }
  (out, points.to_owned())
}

///|
/// The index of the last knot equal to `x`.
fn last_at(knots : ArrayView[Double], x : Double) -> Int32? {
  for i = knots.length() - 1; i >= 0; i = i - 1 {
    if knots[i] == x {
      return Some(i)
    }
  }
  None
}

///|
/// Removes every knot whose basis function has no support (`knots[i] == knots[i
/// + degree + 1]`) together with its control point, which leaves no knot of
/// multiplicity above `degree + 1`.
///
/// The curve is the same at every parameter: such a basis function is zero
/// everywhere, and every other one keeps the knot values of its own `degree + 2`
/// knots, since the knot removed is one of a run of equal values longer than
/// `degree + 1`. No arithmetic is done on a knot or a point. Rows of a surface's
/// net are the points along u; for v pass the column indices.
///
/// Returns whether anything was removed. A vector that does not fit its points
/// (`knots.length() != points.length() + degree + 1`), descends, or has no
/// extent is left alone.
pub fn[T] drop_unsupported_knots(
  degree : Int32,
  knots : Array[Double],
  points : Array[T],
) -> Bool {
  let n = points.length()
  if degree < 0 || knots.length() - n - 1 != degree {
    return false
  }
  if !(knots[0] < knots[knots.length() - 1]) {
    return false
  }
  for i in 1..<knots.length() {
    if knots[i - 1] > knots[i] {
      return false
    }
  }
  // Judged on the knots as given: a run of `degree + 1 + r` equal knots has
  // exactly `r`.
  let keep = Array::makei(n, i => knots[i] != knots[i + degree + 1])
  if keep.all(k => k) {
    return false
  }
  let mut at = 0
  knots.retain(_ => {
    let kept = at >= n || keep[at]
    at += 1
    kept
  })
  at = 0
  points.retain(_ => {
    let kept = at >= n || keep[at]
    at += 1
    kept
  })
  true
}
