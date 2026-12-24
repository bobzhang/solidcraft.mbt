// The shapes of ellipses, conics and splines: their points, polylines and exact
// pieces. Ported from `crates/sketch/src/curves.rs`.
//
// A spline is open here, and either runs through its points as a natural cubic
// or has them as control points with clamped uniform knots. `spline.mbt` has the
// others.

///|
/// Samples of a polyline in each span.
const SPAN_SAMPLES : Int32 = 24

///|
/// Chords the length of a curved piece is measured by.
const ALONG_SAMPLES : Int32 = 64

///|
/// The most points a spline may have.
pub const MAX_SPLINE_POINTS : Int32 = 500

///|
/// The point at the share `at` of the length of `segs`, from their start.
fn point_along(segs : Array[@values.Seg2], at : Double) -> @values.Vec2? {
  if segs.is_empty() || !@values.is_finite(at) {
    return None
  }
  // The lengths of each piece up to equal steps of its parameter.
  let tables = segs.map(s => {
    match s {
      Line(a~, b~) => [0.0, a.dist(b)]
      Arc(radius~, sweep~, ..) => [0.0, (radius * sweep).abs()]
      _ => {
        let mut length = 0.0
        let mut last = s.point_at(0.0)
        let table = [0.0]
        for i in 1..<=ALONG_SAMPLES {
          let q = s.point_at(i.to_double() / ALONG_SAMPLES.to_double())
          length += last.dist(q)
          last = q
          table.push(length)
        }
        table
      }
    }
  })
  let mut total = 0.0
  for t in tables {
    total += t[t.length() - 1]
  }
  if !(@values.is_finite(total) && total > 1.0e-12) {
    return Some(segs[0].start())
  }
  let mut left = fmin(fmax(at, 0.0), 1.0) * total
  for k, seg in segs {
    let table = tables[k]
    let n = table.length() - 1
    let len = table[n]
    if left > len && k + 1 < segs.length() {
      left -= len
      continue
    }
    let mut i = 0
    while i < n - 1 && !(left <= table[i + 1]) {
      i += 1
    }
    let (lo, hi) = (table[i], table[i + 1])
    let share = if hi - lo > 1.0e-300 {
      fmin(fmax((left - lo) / (hi - lo), 0.0), 1.0)
    } else {
      0.0
    }
    return Some(seg.point_at((i.to_double() + share) / n.to_double()))
  }
  None
}

///|
/// The point of an ellipse at the angle `t` from its major axis: centre `c`, end
/// of the major axis `m`, minor radius `r`.
fn ellipse_point(
  c : @values.Vec2,
  m : @values.Vec2,
  r : Double,
  t : Double,
) -> @values.Vec2 {
  let u = m - c
  let a = fmax(u.len(), 1.0e-12)
  let v = u.perp().over(a).scale(r)
  c + u.scale(@det.cos(t)) + v.scale(@det.sin(t))
}

///|
fn ellipse_polyline(
  c : @values.Vec2,
  m : @values.Vec2,
  r : Double,
) -> Array[@values.Vec2] {
  let n = SPAN_SAMPLES * 4
  Array::makei(n + 1, i => {
    ellipse_point(c, m, r, @values.TAU * i.to_double() / n.to_double())
  })
}

///|
/// The weight of the middle control point of a conic with the ratio `rho`.
fn conic_weight(rho : Double) -> Double {
  rho / fmax(1.0 - rho, 1.0e-9)
}

///|
fn conic_point(
  a : @values.Vec2,
  apex : @values.Vec2,
  b : @values.Vec2,
  rho : Double,
  t : Double,
) -> @values.Vec2 {
  let w = conic_weight(rho)
  let b0 = (1.0 - t) * (1.0 - t)
  let b1 = 2.0 * t * (1.0 - t) * w
  let b2 = t * t
  let den = b0 + b1 + b2
  (a.scale(b0) + apex.scale(b1) + b.scale(b2)).over(fmax(den, 1.0e-12))
}

///|
/// With the more samples the further the conic bows from its chord.
fn conic_polyline(
  a : @values.Vec2,
  apex : @values.Vec2,
  b : @values.Vec2,
  rho : Double,
) -> Array[@values.Vec2] {
  let chord = b - a
  let bow = chord.cross(apex - a).abs() / fmax(chord.len(), 1.0e-12)
  let most = (SPAN_SAMPLES * 2).to_double()
  let n = fmin(fmax((bow / 2.0e-3).sqrt().ceil(), 2.0), most).to_int()
  Array::makei(n + 1, i => {
    conic_point(a, apex, b, rho, i.to_double() / n.to_double())
  })
}

///|
/// The spans of the natural spline through `p`; none for points that make none.
fn fit_spans(p : Array[@values.Vec2]) -> Array[@fit.Span] {
  try @fit.natural_spans(p) catch {
    _ => []
  } noraise {
    spans => spans
  }
}

///|
fn hermite(span : @fit.Span, s : Double) -> @values.Vec2 {
  let s2 = s * s
  let s3 = s * s * s
  span.a.scale(2.0 * s3 - 3.0 * s2 + 1.0) +
  span.da.scale(s3 - 2.0 * s2 + s) +
  span.b.scale(-2.0 * s3 + 3.0 * s2) +
  span.db.scale(s3 - s2)
}

///|
/// The degree a control spline over `n` points really has.
fn real_degree(n : Int32, degree : Int32) -> Int32 {
  let most = if n - 1 < @values.MAX_BEZIER_DEGREE {
    n - 1
  } else {
    @values.MAX_BEZIER_DEGREE
  }
  let k = if degree < most { degree } else { most }
  if k < 1 {
    1
  } else {
    k
  }
}

///|
/// Clamped uniform knots for `spans` spans of degree `k`.
fn clamped_knots(k : Int32, spans : Int32) -> Array[Double] {
  let knots = Array::make(k + 1, 0.0)
  for i in 1..<spans {
    knots.push(i.to_double() / spans.to_double())
  }
  for _ in 0..<(k + 1) {
    knots.push(1.0)
  }
  knots
}

///|
/// A point of a control spline over at least two points, by de Boor's algorithm.
fn bspline_at(
  p : Array[@values.Vec2],
  knots : Array[Double],
  k : Int32,
  t : Double,
) -> @values.Vec2 {
  let n = p.length()
  let mut s = k
  while s + 1 < n && knots[s + 1] <= t {
    s += 1
  }
  let d = Array::makei(k + 1, j => p[j + s - k])
  for r in 1..<=k {
    for j = k; j >= r; j = j - 1 {
      let i = j + s - k
      let (lo, hi) = (knots[i], knots[i + k + 1 - r])
      let a = if hi - lo > 1.0e-15 { (t - lo) / (hi - lo) } else { 0.0 }
      d[j] = d[j - 1].scale(1.0 - a) + d[j].scale(a)
    }
  }
  d[k]
}

///|
/// The point of a spline at `t` from 0 to 1.
fn spline_point(
  p : Array[@values.Vec2],
  control : Bool,
  degree : Int32,
  t : Double,
) -> @values.Vec2 {
  let t = fmin(fmax(t, 0.0), 1.0)
  let n = p.length()
  if n < 2 {
    return p.get(0).unwrap_or(@values.vec2_zero)
  }
  if control {
    let k = real_degree(n, degree)
    return bspline_at(p, clamped_knots(k, n - k), k, t)
  }
  let spans = fit_spans(p)
  if spans.is_empty() {
    return p[0]
  }
  let x = t * spans.length().to_double()
  let i = x.floor().to_int()
  let i = if i < spans.length() - 1 { i } else { spans.length() - 1 }
  hermite(spans[i], x - i.to_double())
}

///|
fn spline_polyline(
  p : Array[@values.Vec2],
  control : Bool,
  degree : Int32,
) -> Array[@values.Vec2] {
  let n = p.length()
  if n < 2 {
    return p.copy()
  }
  if control {
    let k = real_degree(n, degree)
    let knots = clamped_knots(k, n - k)
    let total = SPAN_SAMPLES * (n - k)
    return Array::makei(total + 1, i => {
      bspline_at(p, knots, k, i.to_double() / total.to_double())
    })
  }
  let out = []
  for span in fit_spans(p) {
    for i in 0..<SPAN_SAMPLES {
      out.push(hermite(span, i.to_double() / SPAN_SAMPLES.to_double()))
    }
  }
  out.push(p[n - 1])
  out
}

///|
/// The Bézier control points of each span of a control spline, by inserting its
/// knots until each is there `degree` times.
fn bspline_beziers(
  ctrl : Array[@values.Vec2],
  degree : Int32,
) -> Array[ArrayView[@values.Vec2]] {
  let n = ctrl.length()
  if n < 2 {
    return []
  }
  let k = real_degree(n, degree)
  let spans = n - k
  let knots = clamped_knots(k, spans)
  let mut pts = ctrl
  for s in 1..<spans {
    let u = s.to_double() / spans.to_double()
    for _ in 1..<k {
      // The span holding `u`.
      let mut span = knots.length() - 1
      while span > 0 && !(knots[span] <= u + 1.0e-15) {
        span -= 1
      }
      let from = pts
      pts = Array::makei(from.length() + 1, i => {
        if i + k <= span {
          from[i]
        } else if i > span {
          from[i - 1]
        } else {
          let (lo, hi) = (knots[i], knots[i + k])
          let a = if hi - lo > 1.0e-15 { (u - lo) / (hi - lo) } else { 0.0 }
          from[i - 1].scale(1.0 - a) + from[i].scale(a)
        }
      })
      knots.insert(span + 1, u)
    }
  }
  Array::makei(spans, i => pts[i * k:i * k + k + 1])
}

///|
/// The exact pieces of a spline.
fn spline_segs(
  p : Array[@values.Vec2],
  control : Bool,
  degree : Int32,
) -> Array[@values.Seg2] {
  if control {
    bspline_beziers(p, degree).filter_map(b => @profile.bezier(b))
  } else {
    try @fit.fit_beziers(p) catch {
      _ => []
    } noraise {
      segs => segs
    }
  }
}

///|
/// The unit tangent of a spline at its start or end, along the curve.
fn spline_end_tangent(
  p : Array[@values.Vec2],
  control : Bool,
  at_end : Bool,
) -> @values.Vec2? {
  let n = p.length()
  if n < 2 {
    return None
  }
  if control {
    return if at_end {
      (p[n - 1] - p[n - 2]).normalized()
    } else {
      (p[1] - p[0]).normalized()
    }
  }
  match fit_spans(p) {
    [] => None
    [.., last] if at_end => last.db.normalized()
    [first, ..] => first.da.normalized()
  }
}

///|
/// The curvature vector of `f` (over 0 to 1) at its start or end, from points a
/// little way in.
fn end_curvature(f : (Double) -> @values.Vec2, at_end : Bool) -> @values.Vec2 {
  let h = 1.0e-3
  let (t0, sign) = if at_end { (1.0, -1.0) } else { (0.0, 1.0) }
  let f0 = f(t0)
  let f1 = f(t0 + sign * h)
  let f2 = f(t0 + sign * 2.0 * h)
  let f3 = f(t0 + sign * 3.0 * h)
  let d1 = (f0.scale(-3.0) + f1.scale(4.0) - f2).over(2.0 * h).scale(sign)
  let d2 = (f0.scale(2.0) - f1.scale(5.0) + f2.scale(4.0) - f3).over(h * h)
  let l2 = d1.dot(d1)
  if l2 < 1.0e-24 {
    return @values.vec2_zero
  }
  let t = d1.over(l2.sqrt())
  (d2 - t.scale(t.dot(d2))).over(l2)
}

///|
/// The distance from a polyline, positive left of its nearest segment.
fn polyline_signed_dist(poly : Array[@values.Vec2], q : @values.Vec2) -> Double {
  let mut best = @double.infinity
  let mut side = 1.0
  for i in 1..<poly.length() {
    let (a, b) = (poly[i - 1], poly[i])
    let d = b - a
    let l2 = d.dot(d)
    let t = if l2 > 0.0 {
      fmin(fmax((q - a).dot(d) / l2, 0.0), 1.0)
    } else {
      0.0
    }
    let dist = q.dist(a + d.scale(t))
    if dist < best {
      best = dist
      side = if d.cross(q - a) >= 0.0 { 1.0 } else { -1.0 }
    }
  }
  best * side
}

///|
/// The squared distance from the box of a piece's control points: at most that
/// from the piece.
fn seg_ctrl_aabb_dist2(seg : @values.Seg2, q : @values.Vec2) -> Double {
  match seg {
    Line(a~, b~) => @fit.points_aabb_dist2([a, b], q)
    Cubic(p0~, p1~, p2~, p3~) => @fit.points_aabb_dist2([p0, p1, p2, p3], q)
    Bezier(p) => @fit.points_aabb_dist2(p, q)
    Conic(a~, apex~, b~, w~) if w > 0.0 =>
      @fit.points_aabb_dist2([a, apex, b], q)
    _ => 0.0
  }
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  closest_param,
  derivative,
  derivatives,
  length,
  point_at,
  polyline,
  reversed,
  split_at,
  start,
}
