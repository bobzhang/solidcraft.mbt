// The closest point on a spline with weights. The original asks its kernel's
// general closest-point search (`solidcraft_kernel::curves::closest_point`),
// which is not ported; this is written for the port and finds the same place.

///|
/// The product of two polynomials in Bernstein form.
fn bernstein_product(
  a : FixedArray[Double],
  b : FixedArray[Double],
) -> FixedArray[Double] {
  let (m, n) = (a.length() - 1, b.length() - 1)
  let out = FixedArray::make(m + n + 1, 0.0)
  for i in 0..<=m {
    for j in 0..<=n {
      out[i + j] = out[i + j] +
        a[i] * b[j] * (@nurbs.binomial(m, i) * @nurbs.binomial(n, j))
    }
  }
  for k in 0..<=(m + n) {
    out[k] = out[k] / @nurbs.binomial(m + n, k)
  }
  out
}

///|
/// The coefficients of the derivative, one fewer.
fn bernstein_slope(a : FixedArray[Double]) -> FixedArray[Double] {
  let n = a.length() - 1
  FixedArray::makei(n, i => (a[i + 1] - a[i]) * n.to_double())
}

///|
fn bernstein_at(a : FixedArray[Double], t : Double) -> Double {
  let work = a.copy()
  for r in 1..<work.length() {
    for j in 0..<(work.length() - r) {
      work[j] = work[j] * (1.0 - t) + work[j + 1] * t
    }
  }
  work[0]
}

///|
/// One Bézier span about the point asked for.
priv struct RationalSpan {
  x : FixedArray[Double]
  y : FixedArray[Double]
  w : FixedArray[Double]
}

///|
/// The point at `t`, less the one asked for, and the direction of the curve.
fn RationalSpan::at(
  self : RationalSpan,
  t : Double,
) -> (@values.Vec2, @values.Vec2) {
  let w = bernstein_at(self.w, t)
  let p = @values.vec2(bernstein_at(self.x, t), bernstein_at(self.y, t)).over(w)
  let d = @values.vec2(
    bernstein_at(bernstein_slope(self.x), t),
    bernstein_at(bernstein_slope(self.y), t),
  )
  (p, (d - p.scale(bernstein_at(bernstein_slope(self.w), t))).over(w))
}

///|
/// Where the distance to the span turns, as the coefficients of a polynomial
/// with the sign of its derivative.
fn RationalSpan::turning(self : RationalSpan) -> FixedArray[Double] {
  fn sum(a : FixedArray[Double], b : FixedArray[Double], s : Double) {
    FixedArray::makei(a.length(), i => a[i] + s * b[i])
  }

  let { x, y, w, } = self
  let along = sum(
    bernstein_product(x, bernstein_slope(x)),
    bernstein_product(y, bernstein_slope(y)),
    1.0,
  )
  let square = sum(bernstein_product(x, x), bernstein_product(y, y), 1.0)
  sum(
    bernstein_product(along, w),
    bernstein_product(square, bernstein_slope(w)),
    -1.0,
  )
}

///|
/// How often the coefficients change sign: at least as often as the polynomial
/// is zero between 0 and 1, and by an even number more.
fn sign_changes(a : FixedArray[Double]) -> Int32 {
  let mut last = 0.0
  let mut n = 0
  for v in a {
    if v != 0.0 {
      if last * v < 0.0 || (last > 0.0 && v < 0.0) || (last < 0.0 && v > 0.0) {
        n += 1
      }
      last = v
    }
  }
  n
}

///|
/// The point of the spline over `ctrl` nearest `q`, and the direction the curve
/// runs there (not of unit length). `None` when the knots or weights fit no
/// spline.
pub fn rational_closest(
  ctrl : ArrayView[@values.Vec2],
  degree : Int32,
  knots : ArrayView[Double],
  weights : ArrayView[Double],
  q : @values.Vec2,
) -> (@values.Vec2, @values.Vec2)? {
  let n = ctrl.length()
  if !q.finite() {
    return None
  }
  let h = try {
    check_control(n, degree, knots, weights)
    // About `q`, so that nothing is lost where the distance is small.
    homogeneous_controls(ctrl.map(p => p - q), weights)
  } catch {
    _ => return None
  } noraise {
    h => h
  }
  guard bezier_spans(knots, h, degree, knots[degree], knots[n]) is Some(spans) else {
    return None
  }
  let order = spans.mapi((i, span) => {
    let hull = span.map(p => @values.vec2(p.x / p.w, p.y / p.w))
    (points_aabb_dist2(hull, @values.vec2_zero), i)
  })
  order.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      c => c
    }
  })
  let mut best = @double.infinity
  let mut out = None
  for entry in order {
    let (lb2, i) = entry
    if lb2 > best * best {
      break
    }
    let span : RationalSpan = {
      x: FixedArray::makei(degree + 1, k => spans[i][k].x),
      y: FixedArray::makei(degree + 1, k => spans[i][k].y),
      w: FixedArray::makei(degree + 1, k => spans[i][k].w),
    }
    fn offer(t : Double) {
      let (p, d) = span.at(t)
      let dist = @det.hypot(p.x, p.y)
      if dist < best {
        best = dist
        out = Some((p + q, d))
      }
    }

    fn slope(t : Double) {
      let (p, d) = span.at(t)
      p.dot(d)
    }

    offer(0.0)
    offer(1.0)
    let stack = [(span.turning(), 0.0, 1.0, 0)]
    while stack.pop() is Some((a, t0, t1, depth)) {
      let changes = sign_changes(a)
      if changes == 0 {
        continue
      }
      let tm = 0.5 * (t0 + t1)
      if changes > 1 && depth < 40 {
        let (left, right) = bernstein_halves(a)
        // A turn just at the middle.
        if right[0] == 0.0 {
          offer(tm)
        }
        stack.push((right, tm, t1, depth + 1))
        stack.push((left, t0, tm, depth + 1))
        continue
      }
      // One turn between them: a nearest place where the slope rises there.
      let mut lo = t0
      let mut hi = t1
      for _ in 0..<60 {
        let t = 0.5 * (lo + hi)
        if t <= lo || t >= hi {
          break
        }
        if slope(t) < 0.0 {
          lo = t
        } else {
          hi = t
        }
      }
      offer(lo)
      offer(hi)
    }
  }
  out
}

///|
fn bernstein_halves(
  a : FixedArray[Double],
) -> (FixedArray[Double], FixedArray[Double]) {
  let k = a.length() - 1
  let work = a.copy()
  let left = a.copy()
  let right = a.copy()
  for r in 1..<=k {
    for j in 0..<=(k - r) {
      work[j] = 0.5 * work[j] + 0.5 * work[j + 1]
    }
    left[r] = work[0]
    right[k - r] = work[k - r]
  }
  (left, right)
}
