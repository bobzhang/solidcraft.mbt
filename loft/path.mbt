// Ported from crates/kernel-solidcore/src/point_path.rs (`curve_path`, `spline_spans`) and
// crates/doc/src/eval.rs (the chaining of `path_points`): body edges and curves in space as the
// segments of a path.

///|
/// Most segments one edge's curve may give a path.
const MAX_EDGE_SEGS : Int32 = 1000

///|
/// Most spans one B-spline may give a path.
const MAX_SPLINE_SPANS : Int32 = 16384

///|
/// Most control points a curve given to `curve_path` may have.
const MAX_CURVE_POINTS : Int32 = 100000

///|
/// The record curve `c` over `interval` as the path segments that are it exactly: a line, an
/// arc, the spans of an ellipse, a polyline's lines, a B-spline's spans between its knots. A
/// body's edge is `curve_path(edge.parameters(), edge.interval)`.
pub fn curve_path(
  c : @brep.Curve,
  interval : (Double, Double),
) -> Array[@geom.PathSpan] raise LoftError {
  let bad = (what : String) => {
    LoftError::Invalid("the curve's \{what} does not evaluate")
  }
  let (t0, t1) = interval
  if !(t0.is_finite() &&
    t1.is_finite() &&
    t0 < t1 &&
    t0.abs() < 1.0e9 &&
    t1.abs() < 1.0e9) {
    raise bad("interval")
  }
  let frame_ok = (f : @brep.Frame) => {
    f.origin.is_finite() &&
    (f.x_axis.len() - 1.0).abs() < 1.0e-6 &&
    (f.y_axis.len() - 1.0).abs() < 1.0e-6 &&
    f.x_axis.dot(f.y_axis).abs() < 1.0e-6
  }
  let finite = (points : Array[@values.Vec3]) => {
    points.length() <= MAX_CURVE_POINTS && points.iter().all(p => p.is_finite())
  }
  match c {
    Line(start~, end~) => {
      if !finite([start, end]) {
        raise bad("line")
      }
      let d = end - start
      [Line(a=start + d.scale(t0), b=start + d.scale(t1))]
    }
    Circle(frame~, radius~) => {
      if !(frame_ok(frame) && radius.is_finite() && radius > 0.0) {
        raise bad("circle")
      }
      let { origin: o, x_axis: x, y_axis: y, } = frame
      let out = x.scale(@det.cos(t0)) + y.scale(@det.sin(t0))
      [Arc(a=o + out.scale(radius), center=o, axis=x.cross(y), angle=t1 - t0)]
    }
    Ellipse(frame~, radii~) => {
      if !(frame_ok(frame) &&
        radii.0.is_finite() &&
        radii.0 > 0.0 &&
        radii.1.is_finite() &&
        radii.1 > 0.0) {
        raise bad("ellipse")
      }
      // each span the affine image of a circle's arc of at most a quarter turn
      let o = frame.origin
      let x = frame.x_axis.scale(radii.0)
      let y = frame.y_axis.scale(radii.1)
      let on = (t : Double, r : Double) => {
        o + (x.scale(@det.cos(t)) + y.scale(@det.sin(t))).scale(r)
      }
      let turns = ((t1 - t0) / (PI / 2.0) - 1.0e-9).ceil()
      if turns > MAX_EDGE_SEGS.to_double() {
        raise bad("ellipse")
      }
      let m = fmax(turns, 1.0).to_int()
      let d = (t1 - t0) / m.to_double()
      let out : Array[@geom.PathSpan] = []
      for i in 0..<m {
        let a = t0 + d * i.to_double()
        let w = @det.cos(d / 2.0)
        guard @geom.SpaceBezier::new([
            h_at(on(a, 1.0), 1.0),
            h_at(on(a + d / 2.0, 1.0 / w), w),
            h_at(on(a + d, 1.0), 1.0),
          ])
          is Some(b) else {
          raise bad("ellipse")
        }
        out.push(Bezier(b))
      }
      out
    }
    Polyline(points~) => {
      let last = points.length() - 1
      if !finite(points) || last < 1 || t0 < -1.0 || t1 > (last + 1).to_double() {
        raise bad("polyline")
      }
      let on = (t : Double) => {
        let i = fmin(fmax(t.floor(), 0.0), (last - 1).to_double()).to_int()
        let (a, b) = (points[i], points[i + 1])
        a + (b - a).scale(t - i.to_double())
      }
      let ts = [t0]
      for i in 0..<points.length() {
        let k = i.to_double()
        if k > t0 && k < t1 {
          ts.push(k)
        }
      }
      ts.push(t1)
      if ts.length() > MAX_EDGE_SEGS {
        raise bad("polyline")
      }
      Array::makei(ts.length() - 1, i => Line(a=on(ts[i]), b=on(ts[i + 1])))
    }
    Spline(knots~, points~) => {
      if !finite(points) {
        raise bad("points")
      }
      spline_spans(knots, points.map(p => h_at(p, 1.0)), t0, t1)
    }
    RationalSpline(knots~, homogeneous~) => {
      if homogeneous.length() > MAX_CURVE_POINTS {
        raise bad("points")
      }
      spline_spans(knots, homogeneous, t0, t1)
    }
    SurfaceIntersection(..) =>
      raise Unsupported(
        "a path along an intersection curve (the record holds no exact curve for it)",
      )
  }
}

///|
/// The B-spline on `[t0, t1]` as its Bézier spans, one per knot span.
fn spline_spans(
  knots : Array[Double],
  ctrl : Array[@geom.HPoint],
  t0 : Double,
  t1 : Double,
) -> Array[@geom.PathSpan] raise LoftError {
  let p = knots.length() - ctrl.length() - 1
  if p < 0 {
    raise Invalid("the edge's B-spline does not evaluate")
  }
  if p < 1 || p > @values.MAX_BEZIER_DEGREE {
    raise Unsupported("a path along a B-spline of degree \{p}")
  }
  let cuts = [t0]
  for k in knots {
    if k > t0 && k < t1 && k != cuts[cuts.length() - 1] {
      cuts.push(k)
    }
  }
  cuts.push(t1)
  if cuts.length() > MAX_SPLINE_SPANS + 1 {
    raise Unsupported(
      "a path along an edge of more than \{MAX_SPLINE_SPANS} spans",
    )
  }
  let out : Array[@geom.PathSpan] = []
  for i in 1..<cuts.length() {
    let (_, piece) = @nurbs.segment(p, knots, ctrl, cuts[i - 1], cuts[i]) catch {
      _ => raise Invalid("the edge's B-spline does not evaluate")
    }
    guard @geom.SpaceBezier::new(piece) is Some(b) else {
      raise Invalid("the edge's B-spline does not evaluate")
    }
    out.push(Bezier(b))
  }
  out
}

///|
/// Curves picked for a path, each as its segments, put end to end whatever order they were
/// picked in, from the free end nearest `start`; with a `start` that isn't finite the first one
/// runs towards the second.
pub fn chain_along(
  curves : Array[Array[@geom.PathSpan]],
  start : @values.Vec3,
) -> Array[@geom.PathSpan] raise LoftError {
  if curves.iter().any(c => c.is_empty()) {
    raise Invalid("a curve of the path has no points")
  }
  let order = chain_order(
    curves.map(c => (c[0].start(), c[c.length() - 1].end())),
    start,
  )
  let out : Array[@geom.PathSpan] = []
  for step in order {
    let c = curves[step.0]
    out.append(if step.1 { c.rev().map(s => s.reversed()) } else { c })
  }
  out
}

///|
/// The order `chain_along` puts curves with these ends in: each one's place in the list, and
/// whether it is followed backwards.
pub fn chain_order(
  curves : Array[(@values.Vec3, @values.Vec3)],
  start : @values.Vec3,
) -> Array[(Int32, Bool)] raise LoftError {
  guard curves.length() >= 1 && curves.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 curves")
  }
  let tol = 1.0e-3
  let given = start.is_finite()
  let near_start = (p : @values.Vec3) => {
    if given {
      distance(p, start)
    } else {
      0.0
    }
  }
  let rest = Array::makei(curves.length(), i => i)
  if rest.length() > 1 {
    let touches = (i : Int32, p : @values.Vec3) => {
      for j, c in curves {
        if j != i && (distance(c.0, p) <= tol || distance(c.1, p) <= tol) {
          return true
        }
      }
      false
    }
    let mut best : (Int32, Double)? = None
    for i, c in curves {
      let (a, b) = c
      if touches(i, a) && touches(i, b) {
        continue
      }
      let d = fmin(near_start(a), near_start(b))
      if best is Some((_, least)) && total_cmp(least, d) <= 0 {
        continue
      }
      best = Some((i, d))
    }
    if best is Some((i, _)) {
      rest[i] = 0
      rest[0] = i
    }
  }
  let first = rest.remove(0)
  let (a, b) = curves[first]
  let flip = if given {
    distance(b, start) < distance(a, start)
  } else if rest.get(0) is Some(next) {
    let (na, nb) = curves[next]
    fmin(distance(na, a), distance(nb, a)) <
    fmin(distance(na, b), distance(nb, b))
  } else {
    false
  }
  let out = [(first, flip)]
  let mut last = if flip { a } else { b }
  while !rest.is_empty() {
    let mut best = (0, false, @double.infinity)
    for i, k in rest {
      let (a, b) = curves[k]
      let (da, db) = (distance(a, last), distance(b, last))
      if fmin(da, db) < best.2 {
        best = (i, db < da, fmin(da, db))
      }
    }
    if !(best.2 <= tol) {
      raise Invalid("the path curves are not connected end to end")
    }
    // the last one takes its place, as in the original
    let next = rest[best.0]
    guard rest.pop() is Some(end) else { break }
    if best.0 < rest.length() {
      rest[best.0] = end
    }
    last = if best.1 { curves[next].0 } else { curves[next].1 }
    out.push((next, best.1))
  }
  out
}
