// `solidcore-nurbs/src/spline.rs`: B-spline machinery for NURBS surfaces: the
// univariate knot insertion (Boehm), Bézier segments, and a tensor NURBS
// surface.
//
// References: Piegl & Tiller, *The NURBS Book* (2nd ed.) — §2.2 (basis
// definition, eq. 2.5), §2.3 (derivatives, eq. 2.9), A2.1 (span search), §5.2
// (knot insertion, eq. 5.10 / A5.1), §1.4 (de Casteljau).
//
// Input is hostile: every constructor checks finiteness and sizes and raises
// `SplineError` instead of stopping; no function here indexes with an unchecked
// number.

///|
/// Most knots accepted in one knot vector.
pub const MAX_KNOTS : Int32 = 0x4000

///|
/// Most control points accepted in one tensor surface.
pub const MAX_SURFACE_POINTS : Int32 = 0x10_0000

///|
/// A homogeneous control point as knot insertion combines it: in floating point
/// (`HPoint`), or enclosed in intervals that hold the exact result
/// (`HInterval`). One implementation of insertion and clamping serves both.
priv trait Blend {
  /// `later` and `earlier` for `u` between `lo < hi`, weighted by
  /// `(u - lo)/(hi - lo)` and `(hi - u)/(hi - lo)`, both from knot differences
  /// (`1 - α` loses α's digits when α is near 1, and a weight of 10¹² beside one
  /// of 1 shows it).
  fn between(later : Self, earlier : Self, Double, Double, Double) -> Self
}

///|
impl Blend for @geom.HPoint with fn between(later, earlier, lo, u, hi) {
  let den = hi - lo
  later.scale((u - lo) / den) + earlier.scale((hi - u) / den)
}

///|
/// A parameter direction: along s (u, the first) or along t (v, the second).
#derive(Eq, Hash, Debug)
pub(all) enum Dir {
  S
  T
}

///|
/// `s` for `S`, `t` for `T`.
pub fn[X] Dir::pick(self : Dir, s : X, t : X) -> X {
  match self {
    S => s
    T => t
  }
}

///|
/// Homogeneous control points from finite points and positive weights, one each
/// (`tspline::weighted_points`).
pub fn weighted_points(
  points : ArrayView[@values.Vec3],
  weights : ArrayView[Double],
) -> Array[@geom.HPoint] raise SplineError {
  if points.length() != weights.length() {
    raise Invalid("one weight per control point")
  }
  if points.any(p => !p.is_finite()) {
    raise Invalid("a control point is not finite")
  }
  if weights.any(w => !(w.is_finite() && w > 0.0)) {
    raise Invalid("weights must be positive numbers")
  }
  points.mapi((i, p) => @geom.HPoint::weighted(p, weights[i]))
}

///|
/// Check a knot vector: finite, non-decreasing, not too long.
pub fn check_knots(knots : ArrayView[Double]) -> Unit raise SplineError {
  if knots.length() > MAX_KNOTS {
    raise TooLarge("\{knots.length()} knots (at most \{MAX_KNOTS})")
  }
  if knots.any(k => !k.is_finite()) {
    raise Invalid("a knot is not a finite number")
  }
  if !finite_in_order(knots) {
    raise Invalid("knots must not decrease")
  }
}

///|
/// Insert the knot `u` once into a B-spline with degree `p`, knots and
/// homogeneous control points (Boehm; NURBS Book eq. 5.10 / A5.1). `u` must lie
/// in the domain `[knots[p], knots[n]]`; the curve is unchanged.
pub fn insert_knot(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  u : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  insert_row(p, knots, ctrl, u)
}

///|
/// `insert_knot` for either kind of point (`Blend`).
fn[P : Blend] insert_row(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[P],
  u : Double,
) -> (Array[Double], Array[P]) raise SplineError {
  let n = ctrl.length()
  if p < 0 || n <= p || knots.length() != n + p + 1 {
    raise Invalid("knot and control point counts do not match the degree")
  }
  if knots.length() >= MAX_KNOTS {
    raise TooLarge("too many knots")
  }
  check_knots(knots)
  guard find_span(knots, p, n, u) is Some(k) else {
    raise Invalid("knot \{shown(u)} is outside the domain")
  }
  // (between the first two, `k - p < i <= k < n`, so `i` is 1 or more)
  let q = Array::makei(n + 1, i => {
    if i + p <= k {
      ctrl[i]
    } else if i > k {
      ctrl[i - 1]
    } else if knots[i + p] > knots[i] {
      Blend::between(ctrl[i], ctrl[i - 1], knots[i], u, knots[i + p])
    } else {
      ctrl[i]
    }
  })
  let nk = knots.to_owned()
  nk.insert(k + 1, u)
  (nk, q)
}

///|
/// Each knot of `us` inserted until it repeats `times` times, in order, into a
/// B-spline with degree `p`, knots and homogeneous control points: the knots and
/// points that calling `insert_knot` once per missing repeat gives (`while` the
/// count of `u` is below `times`, insert `u`), the same arithmetic in the same
/// order, so the same numbers to the last bit. Cutting a curve into its Bézier
/// spans is this with every knot of its domain and `times = p`.
///
/// Calling `insert_knot` that way copies and checks the whole curve once per
/// insertion. An insertion only changes the `p` points before the knot, and with
/// `us` increasing every insertion lands at or after the one before it: the
/// points before that are final, and the knots and points after it are the
/// input's own. Here each is copied once, so the work is the curve's length plus
/// `p` blends per insertion. Input this cannot take that way (`us` not increasing
/// or past the domain, knots not in order) goes through `insert_knot` itself,
/// with its errors.
pub fn insert_to_multiplicity(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  us : ArrayView[Double],
  times : Int32,
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  let n = ctrl.length()
  let mut in_order = p >= 0 &&
    n > p &&
    knots.length() == n + p + 1 &&
    knots.length() <= MAX_KNOTS &&
    finite_in_order(knots)
  if in_order {
    let lo = knots[p]
    let hi = knots[n]
    for i, u in us {
      if !(lo <= u && u <= hi) || (i > 0 && !(us[i - 1] <= u)) {
        in_order = false
        break
      }
    }
  }
  if !in_order {
    let mut k = knots.to_owned()
    let mut c = ctrl.to_owned()
    for u in us {
      while k.count(u) < times {
        let (nk, nc) = insert_knot(p, k, c, u)
        k = nk
        c = nc
      }
    }
    return (k, c)
  }
  // The curve as it stands: `kf` then the input's knots from `kb` on, `cf` then
  // its points from `cb` on. The knots stay in order, each insertion putting `u`
  // after the last knot not above it.
  let kf : Array[Double] = []
  let mut kb = 0
  let cf : Array[@geom.HPoint] = []
  let mut cb = 0
  for u in us {
    while true {
      let len = kf.length() + knots.length() - kb
      let from = kb
      let at = (i : Int32) => {
        if i < kf.length() {
          kf[i]
        } else {
          knots[from + i - kf.length()]
        }
      }
      // The repeats of `u`: a run, the knots being in order.
      let first = partition_read(len, at, x => x < u)
      if partition_read(len, at, x => x <= u) - first >= times {
        break
      }
      if len >= MAX_KNOTS {
        raise TooLarge("too many knots")
      }
      guard span_read(len, at, p, len - p - 1, u) is Some(k) else {
        raise Invalid("knot \{shown(u)} is outside the domain")
      }
      // What the insertion reads: knots up to k + p, points up to k.
      while kf.length() <= k + p && kb < knots.length() {
        kf.push(knots[kb])
        kb += 1
      }
      while cf.length() <= k && cb < n {
        cf.push(ctrl[cb])
        cb += 1
      }
      // Point k moves up one; points k - p + 1 ..= k blend with the one before,
      // the highest first so each reads its neighbour unchanged (`insert_row`).
      // (The points number `len - p - 1` in all, more than `k`.)
      cf.insert(k + 1, cf[k])
      for i = k; i > k - p; i = i - 1 {
        if kf[i + p] > kf[i] {
          cf[i] = Blend::between(cf[i], cf[i - 1], kf[i], u, kf[i + p])
        }
      }
      kf.insert(k + 1, u)
    }
  }
  kf.append(knots[kb:])
  cf.append(ctrl[cb:])
  (kf, cf)
}

///|
/// How many of the first `len` knots `at` gives satisfy `below` (they come first:
/// the knots are in order), by bisection.
fn partition_read(
  len : Int32,
  at : (Int32) -> Double,
  below : (Double) -> Bool,
) -> Int32 {
  let mut lo = 0
  let mut hi = len
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if below(at(mid)) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// `find_span` over knots read through `at` (`len` of them).
fn span_read(
  len : Int32,
  at : (Int32) -> Double,
  p : Int32,
  n : Int32,
  u : Double,
) -> Int32? {
  if p < 0 || n <= p || len != n + p + 1 || !u.is_finite() {
    return None
  }
  let lo = at(p)
  let hi = at(n)
  if !(lo.is_finite() && hi.is_finite() && lo <= hi) {
    return None
  }
  let slack = DOMAIN_ROUNDING * EPSILON * lo.abs().fmax(hi.abs()).fmax(1.0)
  if u < lo - slack || u > hi + slack {
    return None
  }
  let u = u.held(lo, hi)
  let mut k = if u >= hi {
    n - 1
  } else {
    // Knots p..n not above u, as `find_span` counts them.
    let below = partition_read(n, at, x => x <= u).max(p) - p
    if below == 0 {
      return None
    }
    p + below - 1
  }
  while k > p && !(at(k) < at(k + 1)) {
    k -= 1
  }
  Some(k)
}

///|
/// The knots and control points of a B-spline (degree `p`) that shape it on
/// `[a, b]`, a sub-interval of its domain: those of the spans `[a, b]` meets,
/// from the control point `p` before the span of `a` to the last of the span `b`
/// ends. A B-spline of its own, the same curve on `[a, b]`.
fn spans_met(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  a : Double,
  b : Double,
) -> (ArrayView[Double], ArrayView[@geom.HPoint]) {
  let n = ctrl.length()
  let ia = match knots.get_view(end=n) {
    Some(k) => (partition_point(k, x => x <= a) - 1).max(p)
    None => p
  }
  let ib = if p < n && knots.get_view(start=p + 1, end=n + 1) is Some(k) {
    (p + 1 + partition_point(k, x => x < b)).min(n)
  } else {
    n
  }
  if knots.get_view(start=ia - p, end=ib + p + 1) is Some(k) &&
    ctrl.get_view(start=ia - p, end=ib) is Some(c) {
    (k, c)
  } else {
    (knots, ctrl)
  }
}

///|
/// The piece of a B-spline (degree `p`, knots, homogeneous control points) on
/// `[a, b]`, a sub-interval of its domain, as a clamped B-spline of its own whose
/// domain is exactly `[a, b]`: the same points at the same parameters. Exact up
/// to rounding: Boehm insertion of `a` and `b` until each has multiplicity `p`
/// (NURBS Book §5.3, curve splitting), then the knots and control points between
/// them.
pub fn segment(
  p : Int32,
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  a : Double,
  b : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise SplineError {
  let n = ctrl.length()
  if p < 0 || n <= p || knots.length() != n + p + 1 {
    raise Invalid("knot and control point counts do not match the degree")
  }
  let lo = knots[p]
  let hi = knots[n]
  if !(lo <= a && a < b && b <= hi) {
    raise Invalid(
      "[\{shown(a)}, \{shown(b)}] is not a piece of the domain [\{shown(lo)}, \{shown(hi)}]",
    )
  }
  // Only the spans [a, b] meets shape the segment: their control points, from the
  // one p before the span of `a` to the last of the span `b` ends, and the knots
  // between. The insertions run on them alone (knot insertion changes control
  // points only within p spans of the knot), where copying the whole curve for
  // each insertion made cutting a curve into its spans quadratic in them.
  let (lk, lc) = spans_met(p, knots, ctrl, a, b)
  // The knots a cut reads are the window's: a knot equal to `a` or `b` lies in it
  // (the window runs p knots past each end's span), so counting there gives the
  // multiplicity, and no step reads a knot outside it. Every cut checks them,
  // inserting or not; the whole curve's knot count with the insertions still
  // below the most is its length alone. A cut costs O(p) besides the two binary
  // searches, however many spans the curve has; validating the whole knot vector
  // is its constructor's job.
  check_knots(lk)
  let insertions = (p - lk.count(a)).max(0) + (p - lk.count(b)).max(0)
  if insertions > 0 {
    if knots.length() > MAX_KNOTS {
      raise TooLarge("\{knots.length()} knots (at most \{MAX_KNOTS})")
    }
    if knots.length() + insertions > MAX_KNOTS {
      raise TooLarge("too many knots")
    }
  }
  let mut k = lk.to_owned()
  let mut c = lc.to_owned()
  for t in [a, b] {
    // At most p insertions each.
    for _ in 0..<p {
      if k.count(t) >= p {
        break
      }
      let (nk, nc) = insert_knot(p, k, c, t)
      k = nk
      c = nc
    }
  }
  // The curve at a (from the right) is control point j0 - p, j0 the last knot
  // equal to a; at b (from the left) control point j1 - 1, j1 the first knot
  // equal to b.
  guard last_at(k, a) is Some(j0) && j0 >= p else {
    raise Invalid("segment start")
  }
  guard k.search(b) is Some(j1) && j1 > j0 else { raise Invalid("segment end") }
  guard c.get_view(start=j0 - p, end=j1) is Some(points) else {
    raise Invalid("segment control points")
  }
  let out = Array::make(p + 1, a)
  out.append(k[j0 + 1:j1])
  out.append(Array::make(p + 1, b))
  if out.length() != points.length() + p + 1 {
    raise Invalid("segment counts")
  }
  (out, points.to_owned())
}

///|
/// The most times `strays` halves a piece before it stops looking and answers
/// that the curve strays.
const MAX_STRAY_CUTS : Int32 = 256

///|
/// Whether the B-spline (`knots`, homogeneous control points; the degree is what
/// their counts leave) goes farther than `within` from the straight segment
/// `from`-`to` anywhere between the parameters `range` (in either order; a part
/// outside the domain is not looked at): what a polyline's segment is accepted
/// by.
///
/// It is decided for the whole piece, not at sample parameters. A spline with
/// positive weights lies in the hull of its control points, and the distance from
/// a segment is convex, so a piece whose control points are all within `within`
/// is within it. A clamped piece's first and last control points are on the
/// curve, so one of them farther off is a point of the curve farther off.
/// Otherwise the piece is halved; each half's control points lie closer to its
/// curve.
///
/// False where there is no such bound to give: `within` is not a positive finite
/// number, a weight is not positive, or the spline is not valid. True when 256
/// halvings (or the parameters' last bits) leave it open, or a piece meets too
/// many spans to be cut (`MAX_KNOTS`; a shorter one meets fewer), so that false
/// from a bound always holds.
pub fn strays(
  knots : ArrayView[Double],
  ctrl : ArrayView[@geom.HPoint],
  range : (Double, Double),
  from : @values.Vec3,
  to : @values.Vec3,
  within : Double,
) -> Bool {
  let n = ctrl.length()
  let p = knots.length() - n - 1
  if p < 1 || p > MAX_SPLINE_DEGREE {
    return false
  }
  // (`p` and `n` are below the knots' count, `n + p + 1`)
  let lo = knots[p]
  let hi = knots[n]
  let (a, b) = range
  let start = a.fmin(b).fmax(lo)
  let end = a.fmax(b).fmin(hi)
  if !(within > 0.0 && within.is_finite() && start < end) {
    return false
  }
  let off = (q : @values.Vec3) => q.dist_to_segment(from, to)
  // of the spans it meets alone, so that a long curve's knots do not keep a short
  // piece whole
  let (knots, ctrl) = spans_met(p, knots, ctrl, start, end)
  let whole = segment(p, knots, ctrl, start, end) catch {
    e => return e is TooLarge(_)
  }
  let open = [(start, end, whole)]
  let mut cuts = 0
  while open.pop() is Some((u, v, (piece_knots, piece))) {
    let mut inside = true
    for h in piece {
      guard h.project() is Some(q) && h.w > 0.0 else { return false }
      inside = inside && off(q) <= within
    }
    if inside {
      continue
    }
    let far = (h : @geom.HPoint?) => {
      h is Some(h) && h.project() is Some(q) && off(q) > within
    }
    if far(piece.get(0)) || far(piece.last()) {
      return true
    }
    let m = 0.5 * (u + v)
    if cuts >= MAX_STRAY_CUTS || !(u < m && m < v) {
      return true
    }
    cuts += 1
    for half in [(u, m), (m, v)] {
      let cut = segment(p, piece_knots, piece, half.0, half.1) catch {
        e => return e is TooLarge(_)
      }
      open.push((half.0, half.1, cut))
    }
  }
  false
}

///|
/// Bernstein polynomial `B_{i,p}(x)`.
pub fn bernstein(p : Int32, i : Int32, x : Double) -> Double {
  if i > p || i < 0 {
    return 0.0
  }
  binomial(p, i) * @det.powi(x, i) * @det.powi(1.0 - x, p - i)
}

///|
/// One row of a B-spline (degree `p`, knots, homogeneous control points) clamped
/// on its domain `[knots[p], knots[n]]`: each domain end inserted until it repeats
/// `p` times (§5.2), then the basis functions that vanish on the domain dropped (a
/// basis function's last span does not depend on its first knot, so that knot
/// moves to the domain end). The curve on the domain is unchanged.
fn[P : Blend] clamp_row(
  p : Int32,
  knots : ArrayView[Double],
  row : ArrayView[P],
) -> (Array[Double], Array[P]) raise SplineError {
  guard knots.get(p) is Some(a) && knots.get(row.length()) is Some(b) else {
    raise Invalid("too few knots")
  }
  let mut knots = knots.to_owned()
  let mut row = row.to_owned()
  for side in [(false, a), (true, b)] {
    let (at_end, x) = side
    let mut tries = 0
    while knots.count(x) < p {
      tries += 1
      if tries > p + 1 {
        raise Invalid("clamping did not converge")
      }
      let (nk, nr) = insert_row(p, knots, row, x)
      knots = nk
      row = nr
    }
    let n = row.length()
    let (first, last) = if at_end {
      // Functions i with i >= (first index of x) start at or past the end.
      (0, knots.search(x).unwrap_or(n).min(n))
    } else {
      // Functions i with i + p + 1 <= (last index of x) end at or before the
      // start.
      ((last_at(knots, x).unwrap_or(p) - p).max(0), n)
    }
    if last <= first + p {
      raise Invalid("too few control points remain after clamping")
    }
    guard knots.get_view(start=first, end=last + p + 1) is Some(nk) &&
      row.get_view(start=first, end=last) is Some(nr) else {
      raise Invalid("too few knots")
    }
    knots = nk.to_owned()
    row = nr.to_owned()
    knots[if at_end { knots.length() - 1 } else { 0 }] = x
  }
  (knots, row)
}

///|
/// The control points of the piece of a Bézier curve over `[a, b]` within
/// `[0, 1]` (two de Casteljau subdivisions).
pub fn bezier_segment(
  ctrl : ArrayView[@geom.HPoint],
  a : Double,
  b : Double,
) -> Array[@geom.HPoint] raise SplineError {
  if !(a.is_finite() && b.is_finite() && 0.0 <= a && a < b && b <= 1.0) {
    raise Invalid("a Bézier segment must satisfy 0 ≤ a < b ≤ 1")
  }
  // Left part [0, b], then its right part from a/b.
  let (left, _) = @geom.bezier_split(ctrl, b)
  @geom.bezier_split(left, a / b).1
}
