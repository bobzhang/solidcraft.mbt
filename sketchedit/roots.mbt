// Exact crossings of a curve piece with an infinite line or a whole circle: rational pieces
// are met in homogeneous coordinates, without sampled chords. Ported from
// `crates/engine/src/cmd/sketch_support.rs`.

///|
/// A round support squares the piece in homogeneous form.
const MAX_COEFFICIENTS : Int32 = 2 * @values.MAX_BEZIER_DEGREE + 1

///|
/// How much work a search for crossings may still do.
priv struct Work {
  mut left : Int32
}

///|
fn choose(n : Int32, k : Int32) -> Double {
  let k = if k < n - k { k } else { n - k }
  let mut value = 1.0
  for i in 0..<k {
    value = value * (n - i).to_double() / (i + 1).to_double()
  }
  value
}

///|
fn product(a : Array[Double], b : Array[Double]) -> Array[Double] {
  let (n, m) = (a.length() - 1, b.length() - 1)
  Array::makei(n + m + 1, k => {
    // Rust's `sum` of floats starts from -0.
    let mut sum = -0.0
    for i in (if k > m { k - m } else { 0 })..<=(if k < n { k } else { n }) {
      sum += a[i] *
        b[k - i] *
        choose(n, i) *
        choose(m, k - i) /
        choose(n + m, k)
    }
    sum
  })
}

///|
fn evaluate(c : Array[Double], t : Double) -> Double {
  let values = c.copy()
  for n = c.length() - 1; n > 0; n = n - 1 {
    for i in 0..<n {
      values[i] = values[i] * (1.0 - t) + values[i + 1] * t
    }
  }
  values[0]
}

///|
/// `list` without the ones `same` as the one kept before them.
fn dedup_by(
  list : Array[Double],
  same : (Double, Double) -> Bool,
) -> Array[Double] {
  let out = []
  for x in list {
    if out.last() is Some(y) && same(x, y) {
      continue
    }
    out.push(x)
  }
  out
}

///|
/// The roots on 0..1 of a polynomial in Bernstein form. Derivative roots partition it into
/// monotone intervals; testing its critical points keeps repeated (tangent) roots that a
/// search for changes of sign alone would miss.
fn roots(c : Array[Double], budget : Work) -> Array[Double] raise Refused {
  let len = c.length()
  if len == 0 || len > MAX_COEFFICIENTS || c.any(v => v.is_nan() || v.is_inf()) {
    raise Refused("invalid intersection polynomial")
  }
  let scale = c.fold(init=0.0, (m, v) => fmax(m, v.abs()))
  if scale < 1.0e-28 {
    return []
  }
  let eps = scale * 2.0e-13
  if len == 1 {
    return []
  }
  // Each value on 0..1 is a weighted mean of the coefficients: all well clear of zero on
  // one side, it has no root there, tangent or not, and spends no work looking.
  if c.all(v => v > 2.0 * eps) || c.all(v => v < -2.0 * eps) {
    return []
  }
  let d = Array::makei(len - 1, i => (c[i + 1] - c[i]) * (len - 1).to_double())
  let knots = roots(d, budget)
  knots.append([0.0, 1.0])
  sort_by_number(knots, x => x)
  let knots = dedup_by(knots, (a, b) => (a - b).abs() < 1.0e-13)
  let found = knots.filter(t => evaluate(c, t).abs() <= eps)
  for i in 1..<knots.length() {
    let mut lo = knots[i - 1]
    let mut hi = knots[i]
    let mut fl = evaluate(c, lo)
    let fh = evaluate(c, hi)
    if fl.abs() <= eps || fh.abs() <= eps || signum(fl) == signum(fh) {
      continue
    }
    for _ in 0..<64 {
      if budget.left == 0 {
        raise Refused("intersection work limit exceeded")
      }
      budget.left -= 1
      let mid = (lo + hi) * 0.5
      let f = evaluate(c, mid)
      if hi - lo < 2.0e-14 {
        break
      }
      if signum(f) == signum(fl) {
        lo = mid
        fl = f
      } else {
        hi = mid
      }
    }
    found.push((lo + hi) * 0.5)
  }
  sort_by_number(found, x => x)
  dedup_by(found, (a, b) => (a - b).abs() < 1.0e-10)
}

///|
/// Where the piece `seg` meets the whole line or circle `support`.
fn hits(
  support : @sketch.Shape,
  seg : @values.Seg2,
  budget : Work,
) -> Array[@values.Vec2] raise Refused {
  let (points, weights) = match seg {
    Line(a~, b~) => {
      if support is Line(a=pa, b=pb) &&
        (pb - pa).normalized() is Some(d) &&
        d.cross(a - pa).abs() < 1.0e-9 &&
        d.cross(b - pa).abs() < 1.0e-9 {
        // A collinear line is passed over (no hits), so extend can find the next target on
        // its way instead of failing.
        return []
      }
      return @sketch.intersections(support, Line(a~, b~)).filter(p => {
        let d = b - a
        let t = (p - a).dot(d) / fmax(d.len2(), 1.0e-30)
        t >= -1.0e-10 && t <= 1.0 + 1.0e-10
      })
    }
    Arc(center~, radius~, start~, sweep~) => {
      if support is Round(c~, r~, ..) &&
        c.dist(center) < 1.0e-9 &&
        (r - radius).abs() < 1.0e-9 {
        // The same circle is passed over, so extend can find the next target.
        return []
      }
      return @sketch.intersections(
        support,
        Round(c=center, r=radius, start~, sweep~),
      ).filter(p => {
        let t = rem_euclid(((p - center).angle() - start) * signum(sweep), TAU)
        t <= sweep.abs() + 1.0e-10
      })
    }
    Cubic(p0~, p1~, p2~, p3~) => ([p0, p1, p2, p3], [1.0, 1.0, 1.0, 1.0])
    Conic(a~, apex~, b~, w~) if w > 0.0 && !w.is_inf() =>
      ([a, apex, b], [1.0, w, 1.0])
    Bezier(p) if p.length() >= 2 && p.length() <= @values.MAX_BEZIER_DEGREE + 1 =>
      (p, Array::make(p.length(), 1.0))
    _ => raise Refused("invalid exact curve piece")
  }
  if points.any(p => !p.is_finite()) {
    raise Refused("nonfinite intersection geometry")
  }
  let weight_scale = weights.fold(init=1.0, fmax)
  let weights = weights.map(w => w / weight_scale)
  let origin = match support {
    Line(a~, ..) => a
    Round(c~, ..) => c
  }
  let scale = points.fold(init=1.0, (m, p) => fmax(m, p.dist(origin)))
  let x = points.mapi((i, p) => (p.x - origin.x) * weights[i] / scale)
  let y = points.mapi((i, p) => (p.y - origin.y) * weights[i] / scale)
  let c = match support {
    Line(a~, b~) => {
      guard (b - a).normalized() is Some(d) else {
        raise Refused("zero-length support")
      }
      x.mapi((i, x) => d.x * y[i] - d.y * x)
    }
    Round(r~, ..) => {
      let xx = product(x, x)
      let yy = product(y, y)
      let dd = product(weights, weights)
      let q = r / scale
      xx.mapi((i, x) => x + yy[i] - q * q * dd[i])
    }
  }
  if c.all(v => v.abs() < 1.0e-28) {
    // A zero polynomial: the curve lies on the support. Pass it over.
    return []
  }
  let out : Array[@values.Vec2] = []
  for t in roots(c, budget) {
    let p = seg.point_at(t)
    if !p.is_finite() || support.project(p).dist(p) > 1.0e-7 {
      raise Refused("the intersection could not be resolved accurately")
    }
    if !out.any(q => q.dist(p) < 1.0e-7) {
      out.push(p)
    }
  }
  out
}

///|
/// How far an infinite line reaches each way as a boundary: well past any sketch geometry.
const ENDLESS : Double = 1.0e7

///|
/// An infinite line's piece as a boundary: the line through it, reaching `ENDLESS` each way
/// from the point of the line nearest `near`. Other pieces stay as they are.
fn endless(seg : @values.Seg2, near : @values.Vec2) -> @values.Seg2 {
  guard seg is Line(a~, b~) && (b - a).normalized() is Some(dir) else {
    return seg
  }
  let mid = a + dir.scale((near - a).dot(dir))
  Line(a=mid - dir.scale(ENDLESS), b=mid + dir.scale(ENDLESS))
}

///|
/// The exact pieces of a curve another may stop at. A free-form curve that has none is
/// refused: the original meets its record in the kernel, which is not ported.
fn pieces_of(
  sk : @sketch.Sketch,
  ci : Int32,
) -> Array[@values.Seg2] raise Refused {
  guard sk.curves.get(ci) is Some(c) else { return [] }
  let exact = match c.kind {
    Ellipse(c~, m~, ..) =>
      (sk.point(c), sk.point(m)) is (Some(c), Some(m)) &&
      (m - c).normalized() is Some(_)
    Spline(control=true, degree~, ..) => degree <= @values.MAX_BEZIER_DEGREE
    _ => true
  }
  let pieces = if exact { sk.exact_pieces(ci) } else { [] }
  if pieces.is_empty() && c.kind.is_freeform() {
    raise Refused("`\{c.id}` is a spline this cannot cut with yet")
  }
  pieces
}
