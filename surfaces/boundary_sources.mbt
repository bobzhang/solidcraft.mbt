// The curves of a boundary surface's network. Ported from
// solidcore/crates/solidcore-kernel/src/nurbs/network/sources.rs (`CurveChain`, `Polyline`,
// `resample`, `EdgeFaces`), on this port's records instead of the kernel's curves: a circle or
// an ellipse without a spline form is written as one, in even arcs of a quarter turn at most.
// New in this port: a point is placed on the face beside an edge from the edge's trim there.

///|
/// Most sketch curves of one curve of a network (`MAX_CHAIN_CURVES`).
const BNET_CHAIN_CURVES : Int32 = 1000

///|
/// Most points a curve is drawn through (`MAX_WIRE_POINTS`).
const BNET_WIRE_POINTS : Int32 = 400

///|
/// How near the curves of a sketch chain must meet (`SKETCH_GAP`).
const BNET_SKETCH_GAP : Double = 1.0e-6

///|
/// Chords an edge is measured with, and points it is found by (`EDGE_SAMPLES`).
const BNET_EDGE_SAMPLES : Int32 = 16

///|
/// Why a curve can't be made: `SourceRefusal`.
priv suberror BnetSource {
  Count
  Apart
  NoLength
  NotEvaluated
  NotFinite
  Unreadable(String)
  NotFollowed(String)
}

///|
/// A curve of a chain, run from the first end of its interval to the second.
priv struct BnetPiece {
  curve : @brep.Curve
  interval : (Double, Double)
}

///|
/// The curve as a spline where it is a conic: `conic` of from_parameters.rs.
fn BnetPiece::of(
  curve : @brep.Curve,
  interval : (Double, Double),
) -> BnetPiece raise {
  let (a, z) = interval
  guard a.is_finite() && z.is_finite() else { raise BnetSource::NotEvaluated }
  let (frame, radii) = match curve {
    Circle(frame~, radius~) => (frame, (radius, radius))
    Ellipse(frame~, radii~) => (frame, radii)
    _ => return { curve, interval, }
  }
  { curve: bnet_arc(frame, radii, fmin(a, z), fmax(a, z)), interval, }
}

///|
/// The arc from `lo` to `hi` (radians) of an ellipse, in even pieces of a quarter turn at most.
fn bnet_arc(
  frame : @brep.Frame,
  radii : (Double, Double),
  lo : Double,
  hi : Double,
) -> @brep.Curve raise {
  guard hi > lo && hi - lo <= @values.TAU * (1.0 + 1.0e-9) else {
    raise BnetSource::Unreadable("invalid geometry")
  }
  let m = fmax(((hi - lo) / (PI / 2.0) - 1.0e-9).ceil(), 1.0).to_int()
  let d = (hi - lo) / m.to_double()
  let w = @det.cos(d / 2.0)
  let place = (a : Double, k : Double) => {
    frame.origin +
    frame.x_axis.scale(radii.0 * k * @det.cos(a)) +
    frame.y_axis.scale(radii.1 * k * @det.sin(a))
  }
  let knots = [lo, lo, lo]
  let points = [hp(place(lo, 1.0), 1.0)]
  for j in 0..<m {
    let from = lo + d * j.to_double()
    let to = if j + 1 == m { hi } else { from + d }
    points.push(hp(place(from + d / 2.0, 1.0 / w), w))
    points.push(hp(place(to, 1.0), 1.0))
    knots.push(to)
    knots.push(to)
  }
  knots.push(hi)
  RationalSpline(knots~, homogeneous=points)
}

///|
/// The point at the fraction `f` of the piece `span` of the curve's interval.
fn BnetPiece::span_point(
  self : BnetPiece,
  span : (Double, Double),
  f : Double,
) -> @values.Vec3? {
  let (a, z) = span
  let t = a + (z - a) * f.clamp(min=0.0, max=1.0)
  let (p, _) = curve_at(self.curve, t) catch { _ => return None }
  if p.is_finite() {
    Some(p)
  } else {
    None
  }
}

///|
fn BnetPiece::along(self : BnetPiece, f : Double) -> @values.Vec3? {
  self.span_point(self.interval, f)
}

///|
/// The direction at the start or the end, the way the piece runs. Where that is at a knot
/// inside the curve it is the direction on the piece's own side of the knot.
fn BnetPiece::tangent(self : BnetPiece, at_end : Bool) -> @values.Vec3? {
  let (a, z) = self.interval
  let (here, there) = if at_end { (z, a) } else { (a, z) }
  let inside = match self.curve {
    Spline(knots~, ..) | RationalSpline(knots~, ..) =>
      knots is [first, .., last] &&
      here != first &&
      here != last &&
      knots.contains(here)
    _ => false
  }
  let t = if inside { here + (there - here) * 1.0e-9 } else { here }
  let (_, d) = curve_at(self.curve, t) catch { _ => return None }
  Some(if z < a { -d } else { d })
}

///|
/// The parameters inside the piece where its spline may turn sharply, the way it runs: its knots
/// as often there as the degree says.
fn BnetPiece::breaks(self : BnetPiece) -> Array[Double] {
  let (knots, count) = match self.curve {
    Spline(knots~, points~) => (knots, points.length())
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous.length())
    Polyline(points~) => {
      // as the kernel's line of chords: a corner at every point
      let n = points.length()
      ([0.0, ..Array::makei(n, i => i.to_double()), (n - 1).to_double()], n)
    }
    _ => return []
  }
  let degree = knots.length() - count - 1
  let (a, z) = self.interval
  let (lo, hi) = (fmin(a, z), fmax(a, z))
  let out = []
  let mut i = 0
  while i < knots.length() {
    let k = knots[i]
    let mut n = 0
    while i < knots.length() && knots[i] == k {
      n += 1
      i += 1
    }
    if n >= degree && k > lo && k < hi {
      out.push(k)
    }
  }
  if z < a {
    out.rev_in_place()
  }
  out
}

///|
/// The length of the piece's curve over `span`.
fn BnetPiece::length(
  self : BnetPiece,
  span : (Double, Double),
) -> Double raise SurfacesError {
  let (a, z) = (fmin(span.0, span.1), fmax(span.0, span.1))
  match self.curve {
    Line(start~, end~) => start.dist(end) * (z - a)
    curve => {
      let inner = match curve {
        Spline(knots~, ..) | RationalSpline(knots~, ..) =>
          distinct(knots).filter(k => k > a && k < z)
        _ => []
      }
      let ends = [a, ..inner, z]
      let mut sum = 0.0
      for i in 1..<ends.length() {
        let (from, to) = (at(ends, i - 1), at(ends, i))
        for k in 0..<16 {
          sum += arc_between(
            curve,
            from + (to - from) * (k.to_double() / 16.0),
            from + (to - from) * ((k + 1).to_double() / 16.0),
          )
        }
      }
      sum
    }
  }
}

///|
fn bnet_angle(a : @values.Vec3, b : @values.Vec3) -> Double? {
  let (la, lb) = (a.len(), b.len())
  if la > 0.0 && lb > 0.0 && la.is_finite() && lb.is_finite() {
    Some(@det.atan2(a.cross(b).len(), a.dot(b)))
  } else {
    None
  }
}

///|
/// A chain of curves run by its length: `CurveChain`. A sketch's curves must meet and are
/// measured exactly; a body's edges by their chords.
fn bnet_chain(
  pieces : Array[BnetPiece],
  sketch~ : Bool,
) -> @network.NetCurve raise {
  if pieces.is_empty() || (sketch && pieces.length() > BNET_CHAIN_CURVES) {
    raise BnetSource::Count
  }
  if sketch {
    for i in 1..<pieces.length() {
      guard (pieces[i - 1].along(1.0), pieces[i].along(0.0))
        is (Some(end), Some(start)) else {
        raise BnetSource::NotEvaluated
      }
      if end.dist(start) > BNET_SKETCH_GAP {
        raise BnetSource::Apart
      }
    }
  }
  let spans : Array[(BnetPiece, (Double, Double))] = []
  for p in pieces {
    let mut from = p.interval.0
    for t in [..p.breaks(), p.interval.1] {
      spans.push((p, (from, t)))
      from = t
    }
  }
  let starts = []
  let mut total = 0.0
  for s in spans {
    let (p, span) = s
    starts.push(total)
    if sketch {
      total += p.length(span)
      continue
    }
    let mut length = 0.0
    let mut before : @values.Vec3? = None
    for j in 0..<=BNET_EDGE_SAMPLES {
      guard p.span_point(span, j.to_double() / BNET_EDGE_SAMPLES.to_double())
        is Some(q) else {
        raise BnetSource::NotEvaluated
      }
      if before is Some(b) {
        length += b.dist(q)
      }
      before = Some(q)
    }
    total += length
  }
  if !(total > 0.0 && total.is_finite()) {
    raise BnetSource::NoLength
  }
  let mut sharpest : (@values.Vec3, Double)? = None
  if sketch {
    for i in 1..<pieces.length() {
      let (p, q) = (pieces[i - 1], pieces[i])
      guard (p.tangent(true), q.tangent(false), p.along(1.0))
        is (Some(a), Some(b), Some(at)) else {
        continue
      }
      guard bnet_angle(a, b) is Some(angle) else { continue }
      if !(sharpest is Some((_, most)) && !(angle > most)) {
        sharpest = Some((at, angle))
      }
    }
  }
  let whole = total
  let point = (t : Double) => {
    let at = t.clamp(min=0.0, max=1.0) * whole
    // the last span starting at or before `at`
    let mut lo = 0
    let mut hi = starts.length()
    while lo < hi {
      let m = (lo + hi) / 2
      if starts[m] <= at {
        lo = m + 1
      } else {
        hi = m
      }
    }
    let i = if lo > 0 { lo - 1 } else { 0 }
    let start = starts[i]
    let end = if i + 1 < starts.length() { starts[i + 1] } else { whole }
    let part = if end > start {
      ((at - start) / (end - start)).clamp(min=0.0, max=1.0)
    } else {
      0.0
    }
    let (piece, span) = spans[i]
    piece.span_point(span, part)
  }
  {
    point,
    is_point: false,
    sharpest_joint: sharpest,
    joints: starts[1:].map(s => s / whole),
  }
}

///|
/// A smooth curve through points: `Polyline`.
fn bnet_polyline(points : Array[@values.Vec3]) -> @network.NetCurve raise {
  let clean : Array[@values.Vec3] = []
  for p in points {
    if !p.is_finite() {
      raise BnetSource::NotFinite
    }
    if !(clean.last() is Some(q) && !(q.dist(p) > 1.0e-9)) {
      clean.push(p)
    }
  }
  let points = bnet_resample(clean, BNET_WIRE_POINTS)
  if points.length() < 2 {
    raise BnetSource::NoLength
  }
  let params = [0.0]
  let mut end = 0.0
  for i in 1..<points.length() {
    end += points[i - 1].dist(points[i])
    params.push(end)
  }
  let degree = Int32::min(points.length() - 1, 3)
  let made = @nurbs.CurveN::interpolate(
    params,
    points.map(p => [p.x, p.y, p.z]),
    degree,
  ) catch {
    e => raise BnetSource::NotFollowed(e.to_string())
  }
  let last = end
  @network.NetCurve::plain(t => {
    match made.eval(t.clamp(min=0.0, max=1.0) * last) {
      Some(([x, y, z], _)) => {
        let q = v3(x, y, z)
        if q.is_finite() {
          Some(q)
        } else {
          None
        }
      }
      _ => None
    }
  })
}

///|
/// `max` points evenly along the chords through `points`, where there are more: `resample`.
fn bnet_resample(
  points : Array[@values.Vec3],
  max : Int32,
) -> Array[@values.Vec3] {
  if points.length() <= max || max < 2 {
    return points
  }
  let before = [0.0]
  let mut total = 0.0
  for i in 1..<points.length() {
    total += points[i - 1].dist(points[i])
    before.push(total)
  }
  let mut j = 0
  Array::makei(max, i => {
    let at = total * i.to_double() / (max - 1).to_double()
    while j + 2 < points.length() && before[j + 1] <= at {
      j += 1
    }
    let (c0, c1) = (before[j], before[j + 1])
    let w = if c1 > c0 {
      ((at - c0) / (c1 - c0)).clamp(min=0.0, max=1.0)
    } else {
      0.0
    }
    points[j] + (points[j + 1] - points[j]).scale(w)
  })
}

///|
/// The face beside an edge of a chain: `EdgeSide`. `along`: whether the face's loop runs the
/// edge the way the chain does.
priv struct BnetBeside {
  edge : BnetPiece
  surface : @brep.Surface
  trim : @brep.Curve2
  along : Bool
}

///|
/// The distance from `p` to the chords through `points`, the direction of the nearest and how
/// far along them it is, as a fraction of their number.
fn bnet_nearest(
  points : Array[@values.Vec3],
  p : @values.Vec3,
) -> (Double, @values.Vec3, Double) {
  let mut best = (@double.infinity, v3(0.0, 0.0, 0.0), 0.0)
  let steps = (points.length() - 1).to_double()
  for i in 1..<points.length() {
    let (a, b) = (points[i - 1], points[i])
    let d = @network.dist_to_segment(p, a, b)
    if d < best.0 {
      let ab = b - a
      let ll = ab.dot(ab)
      let w = if ll > 0.0 {
        ((p - a).dot(ab) / ll).clamp(min=0.0, max=1.0)
      } else {
        0.0
      }
      best = (d, ab, ((i - 1).to_double() + w) / steps)
    }
  }
  best
}

///|
/// The frames of the faces beside a chain of edges: `EdgeFaces`.
fn bnet_faces(
  sides : Array[BnetBeside],
) -> ((@values.Vec3, @values.Vec3) -> @network.FaceFrame?) raise {
  let read : Array[(BnetBeside, Array[@values.Vec3], Finder)] = []
  for s in sides {
    let points = []
    for i in 0..<=BNET_EDGE_SAMPLES {
      guard s.edge.along(i.to_double() / BNET_EDGE_SAMPLES.to_double())
        is Some(q) else {
        raise BnetSource::NotEvaluated
      }
      points.push(q)
    }
    read.push((s, points, bnet_finder(s.surface)))
  }
  (at, tangent) => {
    let mut best = (@double.infinity, v3(0.0, 0.0, 0.0), 0.0)
    let mut side = None
    for s in read {
      let near = bnet_nearest(s.1, at)
      if near.0 < best.0 {
        best = near
        side = Some((s.0, s.2))
      }
    }
    guard side is Some((s, finder)) else { return None }
    bnet_frame(s, finder, best.1, best.2, at, tangent) catch {
      _ => None
    }
  }
}

///|
/// The parameters a surface has: a spline's knots' interval, no bound for the others.
fn bnet_box(
  surface : @brep.Surface,
) -> ((Double, Double), (Double, Double)) raise SurfacesError {
  let range = (knots : Array[Double], count : Int32) => {
    (at(knots, knots.length() - count - 1), at(knots, count))
  }
  match surface {
    Spline(u_knots~, v_knots~, points~) =>
      (range(u_knots, points.length()), range(v_knots, at(points, 0).length()))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (
        range(u_knots, homogeneous.length()),
        range(v_knots, at(homogeneous, 0).length()),
      )
    _ => {
      let far = @double.infinity
      ((-far, far), (-far, far))
    }
  }
}

///|
fn bnet_unit(a : @values.Vec3) -> @values.Vec3? {
  let l = a.len()
  if l > 1.0e-9 && l.is_finite() {
    Some(a.scale(1.0 / l))
  } else {
    None
  }
}

///|
fn bnet_frame(
  side : BnetBeside,
  finder : Finder,
  chain_dir : @values.Vec3,
  fraction : Double,
  at : @values.Vec3,
  tangent : @values.Vec3,
) -> @network.FaceFrame? raise SurfacesError {
  let (a, z) = side.edge.interval
  let (start, _) = pcurve_at(side.trim, a + (z - a) * fraction)
  let (uv, _) = finder.refined(at, start)
  let d = fill_partials(side.surface, uv, 2)
  let size = FILL_MAX_ORDER + 1
  let (su, sv) = (d[size], d[1])
  let (suu, suv, svv) = (d[2 * size], d[size + 1], d[2])
  guard bnet_unit(su.cross(sv)) is Some(normal) else { return None }
  // The face lies to the left of its loop: outward is the loop's way × the normal.
  let wire = if side.along { chain_dir } else { -chain_dir }
  guard bnet_unit(wire.cross(normal)) is Some(outward) else { return None }
  guard bnet_unit(tangent - normal.scale(tangent.dot(normal))) is Some(t) else {
    return None
  }
  guard bnet_unit(outward - t.scale(outward.dot(t))) is Some(b) else {
    return None
  }
  let (e, f, g) = (su.dot(su), su.dot(sv), sv.dot(sv))
  let det = e * g - f * f
  guard det.abs() > 1.0e-24 else { return None }
  let (l, m, n) = (suu.dot(normal), suv.dot(normal), svv.dot(normal))
  // the second fundamental form
  let ii = (w : @values.Vec3) => {
    let (p, q) = (w.dot(su), w.dot(sv))
    let alpha = (p * g - q * f) / det
    let beta = (q * e - p * f) / det
    l * alpha * alpha + 2.0 * m * alpha * beta + n * beta * beta
  }
  let (tt, bb) = (ii(t), ii(b))
  let tb = (ii(t + b) - tt - bb) / 2.0
  if tt.is_finite() && tb.is_finite() && bb.is_finite() {
    Some({ normal, outward: b, form: (tt, tb, bb), })
  } else {
    None
  }
}

///|
/// A finder that is only refined from places known already.
fn bnet_finder(surface : @brep.Surface) -> Finder raise SurfacesError {
  let (low, high) = box_of(control_points(surface))
  { surface, box: bnet_box(surface), starts: [], low, high, }
}
