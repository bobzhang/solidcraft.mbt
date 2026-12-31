// B-splines in the plane: points, slopes, Bézier pieces and a certified bound of how far two of
// them are apart. Ported from `solidcore-kernel/src/nurbs/{knots, nurbs_crv, crv_nurb, crv_deviation}.rs`,
// `crv_tool/p1.rs`, `iges.rs`, `math.rs` and `solidcore-ops/src/spline.rs`, for curves without
// weights.

///|
/// A point or a direction in the plane.
pub type Point = @values.Vec2

///|
fn pt(x : Double, y : Double) -> Point {
  { x, y, }
}

///|
let nowhere : Point = { x: @double.not_a_number, y: @double.not_a_number, }

///|
/// A B-spline of `control.length() == knots.length() - degree - 1` control points.
priv struct Spline {
  degree : Int32
  knots : Array[Double]
  control : Array[Point]
  /// The triangle of basis functions and knot differences, `degree + 1` rows of as many.
  table : FixedArray[Double]
  left : FixedArray[Double]
  right : FixedArray[Double]
}

///|
/// No point or slope: the curve is not defined there, or its numbers do not work out.
priv suberror Unusable

///|
/// The most a degree may be.
const MOST_DEGREE : Int32 = 17

///|
/// Knots closer than this are one, in the search for a span.
const KNOT_TOLERANCE : Double = 1.0e-12

///|
/// A difference of knots no larger than this divides nothing.
const LEAST_KNOT_GAP : Double = 1.0e-24

///|
fn Spline::new(
  degree : Int32,
  knots : Array[Double],
  control : Array[Point],
) -> Spline {
  let n = degree + 1
  {
    degree,
    knots,
    control,
    table: FixedArray::make(n * n, 0.0),
    left: FixedArray::make(n, 0.0),
    right: FixedArray::make(n, 0.0),
  }
}

///|
/// The span of non-zero length that holds `u`; at a knot, the one after it.
fn knot_span(degree : Int32, knots : Array[Double], u : Double) -> Int32? {
  let m = knots.length() - 1
  let mut high = m - degree
  let mut low = degree
  if high <= 0 || degree + 1 > m {
    return None
  }
  if u >= knots[m - degree] {
    let mut i = m - degree - 1
    while i > degree && knots[i + 1] < knots[i] + KNOT_TOLERANCE {
      i -= 1
    }
    return Some(i)
  }
  if u <= knots[degree] {
    let mut i = degree
    while i < m - degree - 1 && knots[i + 1] < knots[i] + KNOT_TOLERANCE {
      i += 1
    }
    return Some(i)
  }
  let mut mid = (low + high) / 2
  let mut last = mid
  while u < knots[mid] || u >= knots[mid + 1] {
    if u < knots[mid] {
      high = mid
    } else {
      low = mid
    }
    mid = (low + high) / 2
    if mid == last {
      break
    }
    last = mid
  }
  Some(mid)
}

///|
/// The basis functions that are not zero at `u` and the span they belong to: the first is that
/// of control point `span - degree`.
fn basis_functions(
  degree : Int32,
  knots : Array[Double],
  u : Double,
) -> (Int32, Array[Double])? {
  let values = Array::make(degree + 1, 0.0)
  let m = knots.length() - 1
  let end = m - degree
  if end < 0 {
    return None
  }
  if u == knots[degree] && knots[0] == u {
    values[0] = 1.0
    return Some((degree, values))
  }
  if u == knots[end] && knots[m] == u {
    values[degree] = 1.0
    return Some((end - 1, values))
  }
  guard knot_span(degree, knots, u) is Some(span) else { return None }
  values[0] = 1.0
  for k in 1..<=degree {
    let mut saved = 0.0
    for l in 0..<k {
      let right = knots[span + l + 1] - u
      let left = u - knots[span + 1 - (k - l)]
      let delta = right + left
      if delta < LEAST_KNOT_GAP {
        return None
      }
      let kept = values[l]
      values[l] = saved + kept * (right / delta)
      saved = kept * (left / delta)
    }
    values[k] = saved
  }
  Some((span, values))
}

///|
/// The point at `u`, and its derivative if asked for.
fn Spline::at_with_slope(
  self : Spline,
  u : Double,
  slope : Bool,
) -> (Point, Point) raise Unusable {
  let p = self.degree
  let knots = self.knots
  let n = p + 1
  let table = self.table
  guard knot_span(p, knots, u) is Some(span) else { raise Unusable }
  table[0] = 1.0
  for j in 1..<=p {
    self.left[j] = u - knots[span + 1 - j]
    self.right[j] = knots[span + j] - u
    let mut saved = 0.0
    for r in 0..<j {
      let rr = self.right[r + 1]
      let ll = self.left[j - r]
      let gap = rr + ll
      table[j * n + r] = gap
      guard !(gap.abs() <= LEAST_KNOT_GAP) else { raise Unusable }
      let kept = table[r * n + j - 1]
      table[r * n + j] = saved + kept * (rr / gap)
      saved = kept * (ll / gap)
    }
    table[j * n + j] = saved
  }
  let first = span - p
  let mut x = 0.0
  let mut y = 0.0
  for j in 0..<n {
    let b = table[j * n + p]
    let q = self.control[first + j]
    x = x + b * q.x
    y = y + b * q.y
  }
  if !slope {
    return (pt(x, y), @values.vec2_zero)
  }
  let mut dx = 0.0
  let mut dy = 0.0
  for r in 0..<n {
    let mut d = 0.0
    if r >= 1 {
      d = 1.0 / table[p * n + r - 1] * table[(r - 1) * n + p - 1]
    }
    if r <= p - 1 {
      d = d + -1.0 / table[p * n + r] * table[r * n + p - 1]
    }
    let b = d * p.to_double()
    let q = self.control[first + r]
    dx = dx + b * q.x
    dy = dy + b * q.y
  }
  (pt(x, y), pt(dx, dy))
}

///|
/// The point at `u`; nowhere if `u` is not in the range of the knots.
fn Spline::at(self : Spline, u : Double) -> Point {
  let knots = self.knots
  if !(u >= knots[0] && u <= knots[knots.length() - 1]) {
    return nowhere
  }
  guard basis_functions(self.degree, knots, u) is Some((span, values)) else {
    return nowhere
  }
  let first = span - self.degree
  let mut x = 0.0
  let mut y = 0.0
  for i, b in values {
    let q = self.control[first + i]
    x = x + b * q.x
    y = y + b * q.y
  }
  pt(x, y)
}

///|
fn combined(a : Double, p : Point, b : Double, q : Point) -> Point {
  pt(a * p.x + b * q.x, a * p.y + b * q.y)
}

///|
/// The same curve with the knots `added`, in order and inside the ends, put in.
fn Spline::refined(
  self : Spline,
  added : Array[Double],
) -> Spline raise Unusable {
  let p = self.degree
  let up = self.knots
  let pw = self.control
  let n = pw.length() - 1
  let m = up.length() - 1
  let r = added.length() - 1
  guard r >= 0 && added[0] > up[0] && added[r] < up[m] else { raise Unusable }
  guard knot_span(p, up, added[0]) is Some(a) &&
    knot_span(p, up, added[r]) is Some(b) else {
    raise Unusable
  }
  let b = b + 1
  let qw = Array::make(n + r + 2, @values.vec2_zero)
  let uq = Array::make(m + r + 2, 0.0)
  for j in 0..<=a {
    uq[j] = up[j]
  }
  for j in (b + p)..<=m {
    uq[j + r + 1] = up[j]
  }
  for j in 0..<=(a - p) {
    qw[j] = pw[j]
  }
  for j in (b - 1)..<=n {
    qw[j + r + 1] = pw[j]
  }
  let mut i = b + p - 1
  let mut k = b + p + r
  for j = r; j >= 0; j = j - 1 {
    let x = added[j]
    while x <= up[i] && i > a {
      qw[k - p - 1] = pw[i - p - 1]
      uq[k] = up[i]
      k -= 1
      i -= 1
    }
    qw[k - p - 1] = qw[k - p]
    for l in 1..<=p {
      let t = k - p + l
      let share = uq[k + l] - x
      if share.abs() <= 0.0 {
        qw[t - 1] = qw[t]
      } else {
        let share = share / (uq[k + l] - up[i - p + l])
        qw[t - 1] = combined(share, qw[t - 1], 1.0 - share, qw[t])
      }
    }
    uq[k] = x
    k -= 1
  }
  Spline::new(p, uq, qw)
}

///|
/// Its Bézier pieces, one for each span of non-zero length.
fn Spline::bezier_pieces(self : Spline) -> Array[Spline] raise Unusable {
  let p = self.degree
  let up = self.knots
  let pw = self.control
  let m = up.length() - 1
  let shares = Array::make(p + 1, 0.0)
  let out : Array[Spline] = []
  let mut from = p
  let mut to = p + 1
  while to < m && up[to - 1] == up[to] {
    from += 1
    to += 1
  }
  let mut control = Array::makei(p + 1, i => pw[i + from - p])
  while to < m {
    let first = to
    while to < m && up[to] == up[to + 1] {
      to += 1
    }
    let count = to - first + 1
    let missing = @cmp.maximum(p - count, 0)
    let next = Array::make(p + 1, @values.vec2_zero)
    if count < p {
      let across = up[to] - up[from]
      for i = p; i > count; i = i - 1 {
        shares[i - count - 1] = across / (up[from + i] - up[from])
      }
      for i in 1..<=missing {
        let s = count + i
        for j = p; j >= s; j = j - 1 {
          let share = shares[j - s]
          control[j] = combined(share, control[j], 1.0 - share, control[j - 1])
        }
        if to < m {
          next[missing - i] = control[p]
        }
      }
    }
    let (a, b) = (up[from], up[to])
    out.push(
      Spline::new(
        p,
        Array::makei(2 * p + 2, i => if i <= p { a } else { b }),
        control,
      ),
    )
    if to < m {
      for i in missing..<=p {
        next[i] = pw[to - p + i]
      }
      control = next
    }
    from = to
    to += 1
  }
  guard !out.is_empty() else { raise Unusable }
  out
}

///|
/// How many ways to choose `k` of `n`.
fn binomial(n : Int32, k : Int32) -> Double {
  let mut value = 1L
  for i in 1..<=k {
    value = value * (n - k + i).to_int64() / i.to_int64()
  }
  value.to_double()
}

///|
/// The control points of a Bézier curve raised by `more` degrees.
fn raised(control : Array[Point], more : Int32) -> Array[Point] {
  let p = control.length() - 1
  let n = p + more
  let weight = (i, j) => {
    1.0 / binomial(n, i) * binomial(p, j) * binomial(more, i - j)
  }
  Array::makei(n + 1, i => {
    if i == 0 {
      return control[0]
    }
    if i == n {
      return control[p]
    }
    let mut x = 0.0
    let mut y = 0.0
    for j in @cmp.maximum(i - more, 0)..<=@cmp.minimum(i, p) {
      let w = if i <= n / 2 { weight(i, j) } else { weight(n - i, p - j) }
      x = x + w * control[j].x
      y = y + w * control[j].y
    }
    pt(x, y)
  })
}

///|
/// Whether the curve can be bounded: finite, its first and last knots `degree + 1` times.
fn Spline::is_clamped(self : Spline) -> Bool {
  let p = self.degree
  let knots = self.knots
  let n = knots.length()
  p >= 1 &&
  p <= MOST_DEGREE &&
  n == self.control.length() + p + 1 &&
  n >= 2 * p + 2 &&
  self.control.iter().all(c => c.is_finite()) &&
  knots.iter().all(is_finite) &&
  (0)
  .until(p)
  .all(i => knots[i] == knots[i + 1] && knots[n - 1 - i] == knots[n - 2 - i])
}

///|
/// A length no less than that of `(dx, dy)`.
fn length_up(dx : Double, dy : Double) -> Double raise Unusable {
  let s = larger(dx.abs(), dy.abs())
  guard is_finite(s) else { raise Unusable }
  if s == 0.0 {
    return 0.0
  }
  let (x, y) = (dx / s, dy / s)
  let bound = s * (x * x + y * y).sqrt() * (1.0 + @geom.gamma(8)) +
    4.0 * 1UL.reinterpret_as_double()
  guard is_finite(bound) else { raise Unusable }
  bound
}

///|
/// The Bézier pieces of `c` over its own breaks and those of `other`, raised to degree `q`, and
/// how far rounding may have moved their control points.
fn pieces_over(
  c : Spline,
  other : Spline,
  q : Int32,
  size : Double,
) -> (Array[Spline], Double) raise Unusable {
  let own = c.knots
  let (lo, hi) = (own[0], own[own.length() - 1])
  let missing : Array[Double] = []
  let mut at = 0
  for u in other.knots {
    if u > lo && u < hi {
      while own[at] < u {
        at += 1
      }
      if own[at] != u && !(missing.last() is Some(last) && last == u) {
        missing.push(u)
      }
    }
  }
  let refined = if missing.is_empty() { c } else { c.refined(missing) }
  let p = c.degree
  let pieces = refined.bezier_pieces()
  let joined = (pieces.length() - 1) * p + 2 * (p + 1)
  let inserted = @cmp.maximum(joined - own.length(), 0)
  let mut error = @geom.gamma(((inserted + 1) * 12).to_uint64()) * 2.0 * size
  let more = q - p
  if more <= 0 {
    return (pieces, error)
  }
  error = error + @geom.gamma((q * 8).to_uint64()) * (size + error)
  (
    pieces.map(piece => {
      let (a, b) = (piece.knots[0], piece.knots[piece.knots.length() - 1])
      Spline::new(
        q,
        Array::makei(2 * q + 2, i => if i <= q { a } else { b }),
        raised(piece.control, more),
      )
    }),
    error,
  )
}

///|
/// A length that no point of `a` is farther from the point of `b` at the same parameter.
fn distance_bound(a : Spline, b : Spline) -> Double raise Unusable {
  guard a.is_clamped() &&
    b.is_clamped() &&
    a.knots[0] == b.knots[0] &&
    a.knots[a.knots.length() - 1] == b.knots[b.knots.length() - 1] else {
    raise Unusable
  }
  let origin = a.control[0]
  let near = (c : Spline) => {
    Spline::new(c.degree, c.knots, c.control.map(p => p - origin))
  }
  let (a, b) = (near(a), near(b))
  let q = @cmp.maximum(a.degree, b.degree)
  let largest = (c : Spline) => {
    c.control.fold(init=0.0, (m, p) => larger(m, larger(p.x.abs(), p.y.abs())))
  }
  let size = larger(largest(a), largest(b))
  let moved = @geom.gamma(2) * size
  let (pa, ea) = pieces_over(a, b, q, size)
  let (pb, eb) = pieces_over(b, a, q, size)
  let error = 2.0 * (ea + moved + (eb + moved))
  let grow = 1.0 + @geom.gamma(2)
  guard pa.length() == pb.length() else { raise Unusable }
  let mut most = 0.0
  for i, x in pa {
    let y = pb[i]
    let mut gap = 0.0
    for j, p in x.control {
      let r = y.control[j]
      gap = larger(gap, length_up(p.x - r.x, p.y - r.y))
    }
    let bound = (gap + error) * grow
    guard is_finite(bound) else { raise Unusable }
    most = larger(most, bound)
  }
  most
}

///|
/// The same curve with its first and last knots `degree + 1` times, from the start to the end of
/// its range.
fn Spline::clamped(self : Spline) -> Spline raise Unusable {
  let p = self.degree
  let up = self.knots.copy()
  let pw = self.control
  let m = up.length() - 1
  let (b0, b1) = (up[p], up[m - p])
  let mut first = 0
  let mut first_count = 0
  for i in 0..<=m {
    if up[i] == b0 {
      first_count += 1
    }
    if up[i] > b0 {
      first = i - 1
      break
    }
  }
  let mut last = 0
  let mut last_count = 0
  for i = m; i >= 0; i = i - 1 {
    if up[i] == b1 {
      last_count += 1
    }
    if up[i] < b1 {
      last = i + last_count
      break
    }
  }
  if first >= p && first_count == first {
    up[0] = b0
    first_count += 1
  }
  if last == m - 1 && last_count >= p {
    up[m] = b1
    last_count += 1
    last += 1
  }
  if first >= p && first_count == first + 1 && last == m && last_count > p {
    return Spline::new(p, up, pw)
  }
  let start = first - p
  let n = last - last_count - start
  guard n >= 0 && start >= 0 else { raise Unusable }
  let qw = Array::makei(n + 1, i => pw[start + i])
  for i in 1..<=(p - first_count) {
    for j in 0..<=(p - i - first_count) {
      let left = up[start + i + j]
      let share = (b0 - left) / (up[first + j + 1] - left)
      qw[j] = combined(share, qw[j + 1], 1.0 - share, qw[j])
    }
  }
  for i in 1..<=(p - last_count) {
    for j = p - i - last_count; j >= 0; j = j - 1 {
      let k = n - p + last_count + i + j
      let left = larger(up[last - p + i + j], b0)
      let share = (b1 - left) / (up[last + j + 1] - left)
      qw[k] = combined(share, qw[k], 1.0 - share, qw[k - 1])
    }
  }
  let uq = Array::make(p + 1, b0)
  for i in (first + 1)..<=(last - last_count) {
    uq.push(up[i])
  }
  uq.append(Array::make(p + 1, b1))
  guard uq.length() == qw.length() + p + 1 else { raise Unusable }
  Spline::new(p, uq, qw)
}

///|
/// The least pivot of the elimination, on rows brought to its scale.
const LEAST_SCALED_PIVOT : Double = 1.0e-9

///|
/// The solution of a symmetric positive definite system of which only the `band` diagonals on
/// either side are not zero: `rows` holds `2 band + 1` numbers for each unknown. Nothing if a
/// pivot is below `least_pivot` of the largest number on the diagonal.
fn solve_banded(
  size : Int32,
  band : Int32,
  rows : FixedArray[Double],
  right : Array[Double],
  least_pivot : Double,
) -> Array[Double]? {
  let width = 2 * band + 1
  if !(rows.iter().all(is_finite) && right.iter().all(is_finite)) {
    return None
  }
  let mut largest = 0.0
  for i in 0..<size {
    largest = larger(largest, rows[i * width + band].abs())
  }
  let scale = LEAST_SCALED_PIVOT / least_pivot / largest
  if !(largest > 0.0 && is_finite(scale)) {
    return None
  }
  let lu = FixedArray::makei(size * width, k => rows[k] * scale)
  let last = size - 1
  for i in 0..<size {
    let to = @cmp.minimum(last, i + band)
    for j in i..<=to {
      let mut sum = 0.0
      for k in @cmp.maximum(j - band, 0)..<i {
        sum = sum + lu[i * width + k - i + band] * lu[k * width + j - k + band]
      }
      let cell = i * width + j - i + band
      lu[cell] = lu[cell] - sum
    }
    let pivot = lu[i * width + band]
    for j in (i + 1)..<=to {
      let mut sum = 0.0
      for k in @cmp.maximum(j - band, 0)..<i {
        sum = sum + lu[j * width + k - j + band] * lu[k * width + i - k + band]
      }
      if pivot.abs() < LEAST_SCALED_PIVOT {
        return None
      }
      let cell = j * width + i - j + band
      lu[cell] = (lu[cell] - sum) / pivot
    }
  }
  for i in 0..<size {
    if !(lu[i * width + band] >= LEAST_SCALED_PIVOT) {
      return None
    }
  }
  let z = Array::make(size, 0.0)
  let x = Array::make(size, 0.0)
  for i in 0..<size {
    let mut sum = 0.0
    for j in @cmp.maximum(i - band, 0)..<i {
      sum = sum + lu[i * width + j - i + band] * z[j]
    }
    z[i] = right[i] * scale - sum
  }
  for i = last; i >= 0; i = i - 1 {
    let mut sum = 0.0
    for j in (i + 1)..<=@cmp.minimum(last, i + band) {
      sum = sum + lu[i * width + j - i + band] * x[j]
    }
    x[i] = (z[i] - sum) / lu[i * width + band]
  }
  if x.iter().all(is_finite) {
    Some(x)
  } else {
    None
  }
}

///|
/// The larger of two, or the one that is a number.
fn larger(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// The smaller of two, or the one that is a number.
fn smaller(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}
