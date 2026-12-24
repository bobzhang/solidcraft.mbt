// The closest point on a planar B-spline, exactly. Ported from `bspline_closest`
// in `solidcore/crates/solidcore-kernel/src/curve/fit_projection.rs` (upstream:
// none; SolidCraft's own). Basis functions: Piegl & Tiller, *The NURBS Book*,
// Algorithm A2.3.

///|
/// Where a point is nearest a spline.
#derive(Debug)
pub(all) struct Closest {
  /// The distance, positive left of the curve.
  signed_dist : Double
  /// The unit left normal there, zero without a tangent.
  normal : @values.Vec2
  /// The degree the spline really has.
  degree : Int32
  /// The `degree + 1` control points the place depends on, and their shares.
  cp_indices : FixedArray[Int32]
  basis : FixedArray[Double]
  /// Whether the distance changes there as the normal and the shares say: the
  /// place is inside the curve, smooth and the only one.
  analytic_grad_ok : Bool
}

///|
/// The squared distance from `q` to the bounding box of `pts`: at most that to
/// anything in their convex hull.
pub fn points_aabb_dist2(
  pts : ArrayView[@values.Vec2],
  q : @values.Vec2,
) -> Double {
  guard pts is [first, ..] else { return 0.0 }
  let mut min_x = first.x
  let mut max_x = first.x
  let mut min_y = first.y
  let mut max_y = first.y
  for p in pts {
    min_x = fmin(min_x, p.x)
    max_x = fmax(max_x, p.x)
    min_y = fmin(min_y, p.y)
    max_y = fmax(max_y, p.y)
  }
  let dx = if q.x < min_x {
    min_x - q.x
  } else if q.x > max_x {
    q.x - max_x
  } else {
    0.0
  }
  let dy = if q.y < min_y {
    min_y - q.y
  } else if q.y > max_y {
    q.y - max_y
  } else {
    0.0
  }
  dx * dx + dy * dy
}

///|
/// The basis functions of degree `k` and their first two derivatives at `u` in
/// the span from knot `s`.
fn basis_ders2(
  s : Int32,
  k : Int32,
  u : Double,
  knot : (Int32) -> Double,
) -> (FixedArray[Double], FixedArray[Double], FixedArray[Double])? {
  if k <= 0 || k > MAX_DEGREE || !@values.is_finite(u) {
    return None
  }
  let w = k + 1
  // The functions of each lower degree above the diagonal, the knot differences
  // below it.
  let ndu = FixedArray::make(w * w, 0.0)
  let left = FixedArray::make(w, 0.0)
  let right = FixedArray::make(w, 0.0)
  ndu[0] = 1.0
  for j in 1..<=k {
    left[j] = u - knot(s + 1 - j)
    right[j] = knot(s + j) - u
    let mut saved = 0.0
    for r in 0..<j {
      let denom = right[r + 1] + left[j - r]
      if denom == 0.0 || !@values.is_finite(denom) {
        return None
      }
      ndu[j * w + r] = denom
      let temp = ndu[r * w + j - 1] / denom
      if !@values.is_finite(temp) {
        return None
      }
      ndu[r * w + j] = saved + right[r + 1] * temp
      saved = left[j - r] * temp
    }
    ndu[j * w + j] = saved
  }
  let n0 = FixedArray::makei(w, j => ndu[j * w + k])
  let n1 = FixedArray::make(w, 0.0)
  let n2 = FixedArray::make(w, 0.0)
  let max_d = if k < 2 { k } else { 2 }
  let mut from = FixedArray::make(w, 0.0)
  let mut to = FixedArray::make(w, 0.0)
  for r in 0..<=k {
    from[0] = 1.0
    for d in 1..<=max_d {
      let mut sum = 0.0
      let rk = r - d
      let pk = k - d
      if r >= d {
        let denom = ndu[(pk + 1) * w + rk]
        if denom == 0.0 || !@values.is_finite(denom) {
          return None
        }
        let val = from[0] / denom
        if !@values.is_finite(val) {
          return None
        }
        to[0] = val
        sum = val * ndu[rk * w + pk]
      }
      let j1 = if rk >= -1 { 1 } else { -rk }
      let j2 = if r - 1 <= pk { d - 1 } else { k - r }
      for j in j1..<=j2 {
        let denom = ndu[(pk + 1) * w + rk + j]
        if denom == 0.0 || !@values.is_finite(denom) {
          return None
        }
        let val = (from[j] - from[j - 1]) / denom
        if !@values.is_finite(val) {
          return None
        }
        to[j] = val
        sum += val * ndu[(rk + j) * w + pk]
      }
      if r <= pk {
        let denom = ndu[(pk + 1) * w + r]
        if denom == 0.0 || !@values.is_finite(denom) {
          return None
        }
        let val = -from[d - 1] / denom
        if !@values.is_finite(val) {
          return None
        }
        to[d] = val
        sum += val * ndu[r * w + pk]
      }
      (if d == 1 { n1 } else { n2 })[r] = sum
      let last = from
      from = to
      to = last
    }
  }
  let f1 = k.to_double()
  let f2 = (k * (k - 1)).to_double()
  for j in 0..<=k {
    n1[j] *= f1
    n2[j] *= f2
  }
  Some((n0, n1, n2))
}

///|
/// The Bézier control points of the span from knot `s`.
fn span_bezier(
  s : Int32,
  k : Int32,
  ctrl : FixedArray[@values.Vec2],
  knot : (Int32) -> Double,
) -> FixedArray[@values.Vec2]? {
  let (lo, hi) = (knot(s), knot(s + 1))
  let out = FixedArray::make(k + 1, @values.vec2_zero)
  for i in 0..<=k {
    let d = ctrl.copy()
    for r in 1..<=k {
      let u = if r <= k - i { lo } else { hi }
      for j = k; j >= r; j = j - 1 {
        let left = knot(s - k + j)
        let denom = knot(s + j + 1 - r) - left
        if denom == 0.0 || !@values.is_finite(denom) {
          return None
        }
        let alpha = (u - left) / denom
        if !@values.is_finite(alpha) {
          return None
        }
        d[j] = d[j - 1].scale(1.0 - alpha) + d[j].scale(alpha)
      }
    }
    out[i] = d[k]
  }
  Some(out)
}

///|
/// Both halves of a Bézier curve.
fn halves(
  b : FixedArray[@values.Vec2],
) -> (FixedArray[@values.Vec2], FixedArray[@values.Vec2]) {
  let k = b.length() - 1
  let work = b.copy()
  let left = b.copy()
  let right = b.copy()
  for r in 1..<=k {
    for j in 0..<=(k - r) {
      work[j] = (work[j] + work[j + 1]).scale(0.5)
    }
    left[r] = work[0]
    right[k - r] = work[k - r]
  }
  (left, right)
}

///|
/// A place on the curve: its parameter, point, derivative and basis.
priv struct Foot {
  span : Int32
  u : Double
  pt : @values.Vec2
  d1 : @values.Vec2
  basis : FixedArray[Double]
}

///|
/// The nearest place found so far.
priv struct Best {
  mut d : Double
  mut foot : Foot
  /// Another place is as near, or almost.
  mut near_tie : Bool
}

///|
/// The point of the spline over `ctrl` nearest `q`: a clamped one with uniform
/// knots, or with its own `knots`, or a closed (`periodic`) uniform one. `None`
/// for a spline that is none, and for unequal weights.
///
/// Spans that cannot be nearer are skipped by their control points' box. A span
/// is halved until it has at most one place where the distance turns, which
/// Newton's method then finds.
pub fn bspline_closest(
  ctrl : ArrayView[@values.Vec2],
  degree : Int32,
  q : @values.Vec2,
  periodic~ : Bool = false,
  knots? : ArrayView[Double],
  weights? : ArrayView[Double],
) -> Closest? {
  let n = ctrl.length()
  if n < 2 || !q.finite() || ctrl.any(p => !p.finite()) {
    return None
  }
  let mut k = degree
  let mut end = n
  let (knot, u_min, u_max) : ((Int32) -> Double, Double, Double) = match knots {
    Some(own) => {
      let w = weights.unwrap_or([][:])
      if periodic || w.any(x => x != w[0]) {
        return None
      }
      let ok = try check_control(n, k, own, w) catch {
        _ => false
      } noraise {
        _ => true
      }
      if !ok {
        return None
      }
      let last = own[n]
      (
        j => if j >= 0 && j < own.length() { own[j] } else { last },
        own[k],
        last,
      )
    }
    None if periodic => {
      if k <= 0 || k > MAX_DEGREE || n < k + 1 {
        return None
      }
      end = n + k
      (j => j.to_double(), k.to_double(), end.to_double())
    }
    None => {
      if k > MAX_DEGREE {
        k = MAX_DEGREE
      }
      if k > n - 1 {
        k = n - 1
      }
      if k < 1 {
        k = 1
      }
      let first = k
      let spans = (n - k).to_double()
      (
        j => {
          if j <= first {
            0.0
          } else if j >= n {
            1.0
          } else {
            (j - first).to_double() / spans
          }
        },
        0.0,
        1.0,
      )
    }
  }
  let k = k
  let domain = u_max - u_min
  if !@values.is_finite(domain) || domain <= 0.0 {
    return None
  }
  fn points_of(s : Int32) -> FixedArray[Int32] {
    FixedArray::makei(k + 1, r => {
      let i = s - k + r
      if i >= n {
        i - n
      } else {
        i
      }
    })
  }

  let candidates : Array[(Double, Int32)] = []
  for s in k..<end {
    let (lo, hi) = (knot(s), knot(s + 1))
    if @values.is_finite(lo) && @values.is_finite(hi) && hi > lo {
      let pts = points_of(s).map(i => ctrl[i])
      candidates.push((points_aabb_dist2(pts, q), s))
    }
  }
  if candidates.is_empty() {
    return None
  }
  candidates.sort_by((a, b) => {
    if a.0 < b.0 {
      -1
    } else if a.0 > b.0 {
      1
    } else {
      a.1.compare(b.1)
    }
  })
  let best : Best = {
    d: @double.infinity,
    foot: {
      span: 0,
      u: u_min,
      pt: @values.vec2_zero,
      d1: @values.vec2_zero,
      basis: [],
    },
    near_tie: false,
  }
  fn consider(foot : Foot) {
    let d = distance(foot.pt, q)
    if !@values.is_finite(d) {
      return
    }
    let found = @values.is_finite(best.d)
    let tie = 1.0e-5 * (1.0 + fmin(best.d, d))
    let apart = (foot.u - best.foot.u).abs()
    let apart = if periodic {
      fmin(apart, (domain - apart).abs())
    } else {
      apart
    }
    if found &&
      apart > 1.0e-4 * domain &&
      distance(foot.pt, best.foot.pt) > tie &&
      (d - best.d).abs() <= tie {
      best.near_tie = true
    }
    let close = 1.0e-12 * (1.0 + d)
    if !found ||
      d + close < best.d ||
      ((d - best.d).abs() <= close && foot.u < best.foot.u) {
      if !found || d + tie < best.d {
        best.near_tie = false
      }
      best.d = d
      best.foot = foot
    }
  }

  // Nothing at this squared distance matters any more, ties included.
  fn too_far(d2 : Double) -> Bool {
    let guard_ = best.d + 1.0e-4 * (1.0 + best.d)
    @values.is_finite(best.d) && d2 > guard_ * guard_
  }

  for candidate in candidates {
    let (lb2, s) = candidate
    if too_far(lb2) {
      break
    }
    let (u_lo, u_hi) = (knot(s), knot(s + 1))
    let len = u_hi - u_lo
    let pts = points_of(s).map(i => ctrl[i])
    fn sum(basis : FixedArray[Double]) -> @values.Vec2 {
      let mut out = @values.vec2_zero
      for r, p in pts {
        out = out + p.scale(basis[r])
      }
      out
    }

    fn place(u : Double) -> Foot? {
      guard basis_ders2(s, k, u, knot) is Some((basis, n1, _)) else {
        return None
      }
      Some({ span: s, u, pt: sum(basis), d1: sum(n1), basis, })
    }

    fn try_at(u : Double) {
      if place(u) is Some(foot) {
        consider(foot)
      }
    }

    // Where the distance turns between `lo` and `hi`.
    fn refine(lo : Double, hi : Double) -> Foot? {
      let mut lo = lo
      let mut hi = hi
      let mut u = 0.5 * (lo + hi)
      let tol = 1.0e-14 * len
      for _ in 0..<28 {
        guard basis_ders2(s, k, u, knot) is Some((basis, n1, n2)) else {
          return None
        }
        let (pt, d1, d2) = (sum(basis), sum(n1), sum(n2))
        let h = pt - q
        let f = h.dot(d1)
        let df = d1.dot(d1) + h.dot(d2)
        if f < 0.0 {
          lo = u
        } else if f > 0.0 {
          hi = u
        } else {
          return Some({ span: s, u, pt, d1, basis, })
        }
        let mut next = 0.5 * (lo + hi)
        if @values.is_finite(df) && df > 1.0e-300 {
          let step = u - f / df
          if @values.is_finite(step) &&
            (step - u).abs() <= tol &&
            step >= lo &&
            step <= hi {
            return Some({ span: s, u, pt, d1, basis, })
          }
          if step > lo && step < hi {
            next = step
          }
        }
        let done = next == u || hi - lo <= tol
        u = next
        if done {
          break
        }
      }
      place(u)
    }

    try_at(u_lo)
    try_at(u_hi)
    guard span_bezier(s, k, pts, knot) is Some(whole) else { return None }
    let stack = [(whole, 0.0, 1.0, 0)]
    while stack.pop() is Some((sub, t0, t1, depth)) {
      if too_far(points_aabb_dist2(sub, q)) {
        continue
      }
      // All of a piece this small is equally near. (The original goes on halving:
      // 2^24 times where the control points of a span are one.)
      let small = 1.0e-12 * (1.0 + best.d)
      if @values.is_finite(best.d) &&
        sub.iter().all(p => distance(p, sub[0]) <= small) {
        try_at(u_lo + t0 * len)
        try_at(u_lo + t1 * len)
        continue
      }
      let d1 = FixedArray::makei(k, j => {
        (sub[j + 1] - sub[j]).scale(k.to_double())
      })
      // The half derivative of the squared distance is between these.
      let mut min_f = @double.infinity
      let mut max_f = @double.neg_infinity
      for p in sub {
        let h = p - q
        for d in d1 {
          let v = h.dot(d)
          min_f = fmin(min_f, v)
          max_f = fmax(max_f, v)
        }
      }
      if min_f > 0.0 {
        try_at(u_lo + t0 * len)
        continue
      }
      if max_f < 0.0 {
        try_at(u_lo + t1 * len)
        continue
      }
      // And its own derivative is at least this.
      let mut min_dd = @double.infinity
      for a in d1 {
        for b in d1 {
          min_dd = fmin(min_dd, a.dot(b))
        }
      }
      let mut min_hd = 0.0
      if k >= 2 {
        min_hd = @double.infinity
        for m in 0..<(k - 1) {
          let dd = (d1[m + 1] - d1[m]).scale((k - 1).to_double())
          for p in sub {
            min_hd = fmin(min_hd, (p - q).dot(dd))
          }
        }
      }
      let convex = @values.is_finite(min_dd) &&
        @values.is_finite(min_hd) &&
        min_dd + min_hd > 0.0
      if convex || depth >= 24 || t1 - t0 <= 1.0e-12 {
        let (ua, ub) = (u_lo + t0 * len, u_lo + t1 * len)
        if refine(ua, ub) is Some(foot) {
          consider(foot)
        }
        if !convex {
          try_at(ua)
          try_at(ub)
        }
        continue
      }
      let (left, right) = halves(sub)
      let tm = 0.5 * (t0 + t1)
      // The nearer half is looked at first.
      if points_aabb_dist2(left, q) <= points_aabb_dist2(right, q) {
        stack.push((right, tm, t1, depth + 1))
        stack.push((left, t0, tm, depth + 1))
      } else {
        stack.push((left, t0, tm, depth + 1))
        stack.push((right, tm, t1, depth + 1))
      }
    }
  }
  if !@values.is_finite(best.d) {
    return None
  }
  let foot = best.foot
  let delta = q - foot.pt
  let d = @det.hypot(delta.x, delta.y)
  let t_len = @det.hypot(foot.d1.x, foot.d1.y)
  let interior = periodic ||
    (foot.u > u_min + 1.0e-7 * domain && foot.u < u_max - 1.0e-7 * domain)
  let (lo, hi) = (knot(foot.span), knot(foot.span + 1))
  let eps = 1.0e-7 * (hi - lo)
  let before = if foot.span > k - 1 { foot.span - (k - 1) } else { 0 }
  let at_left = (foot.u - lo).abs() <= eps &&
    (lo - knot(before)).abs() <= 1.0e-12
  let at_right = (hi - foot.u).abs() <= eps &&
    (knot(foot.span + k) - hi).abs() <= 1.0e-12
  // The tangent of a span at its end or start.
  fn tangent(s : Int32, at_end : Bool) -> @values.Vec2? {
    guard basis_ders2(s, k, knot(if at_end { s + 1 } else { s }), knot)
      is Some((_, n1, _)) else {
      return None
    }
    let mut out = @values.vec2_zero
    for r, i in points_of(s) {
      out = out + ctrl[i].scale(n1[r])
    }
    Some(out)
  }

  // The nearest span of some length before or after `foot`'s; a closed spline's
  // first follows its last.
  fn neighbour(back : Bool) -> Int32? {
    let mut s = foot.span
    for _ in k..<end {
      s += if back { -1 } else { 1 }
      if s < k || s >= end {
        if !periodic {
          return None
        }
        s = if back { end - 1 } else { k }
      }
      if s == foot.span {
        return None
      }
      if knot(s + 1) > knot(s) {
        return Some(s)
      }
    }
    None
  }

  // The tangents arriving at a corner and leaving it.
  let corner = if at_left {
    match neighbour(true) {
      Some(s) => tangent(s, true).map(t => (t, foot.d1))
      None => None
    }
  } else if at_right {
    match neighbour(false) {
      Some(s) => tangent(s, false).map(t => (foot.d1, t))
      None => None
    }
  } else {
    None
  }
  // A point nearest the corner itself is outside the bend.
  let on_left = match corner {
    Some((arriving, leaving)) if arriving.dot(delta) >= 0.0 &&
      leaving.dot(delta) <= 0.0 &&
      arriving.cross(leaving) != 0.0 => arriving.cross(leaving) < 0.0
    _ => foot.d1.cross(delta) >= 0.0
  }
  let signed_dist = if on_left { d } else { -d }
  let square = t_len > 1.0e-12 &&
    delta.dot(foot.d1).abs() <= 1.0e-6 * t_len * (1.0 + d)
  let normal = if t_len > 1.0e-12 {
    @values.vec2(-foot.d1.y / t_len, foot.d1.x / t_len)
  } else {
    @values.vec2_zero
  }
  Some({
    signed_dist,
    normal,
    degree: k,
    cp_indices: points_of(foot.span),
    basis: foot.basis,
    analytic_grad_ok: interior &&
    !at_left &&
    !at_right &&
    square &&
    !best.near_tie &&
    @values.is_finite(signed_dist) &&
    normal.finite(),
  })
}
