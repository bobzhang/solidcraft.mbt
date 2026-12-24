// `crates/sketch/src/profiles.rs`: how free-form curves take part in the profile graph, as
// polylines of their exact segments.

///|
/// Signed distance of `q` from `shape`: to the left of a line, outside a circle.
fn side_of(shape : Shape, q : @values.Vec2) -> Double {
  match shape {
    Line(a~, b~) => {
      let d = b - a
      let len = d.len()
      if len > 0.0 {
        d.cross(q - a) / len
      } else {
        q.dist(a)
      }
    }
    Round(c~, r~, ..) => q.dist(c) - r
  }
}

///|
/// The part of the free-form segment `seg` from `from` to `to` (two points on it), in that
/// direction; `None` when either point lies further than `tol` from the segment or the two
/// are one point of it.
fn exact_between(
  seg : @values.Seg2,
  from : @values.Vec2,
  to : @values.Vec2,
  tol : Double,
) -> @values.Seg2? {
  let t0 = seg.closest_param(from)
  let t1 = seg.closest_param(to)
  if seg.point_at(t0).dist(from) > tol ||
    seg.point_at(t1).dist(to) > tol ||
    (t1 - t0).abs() < 1.0e-12 {
    return None
  }
  // `part` carries `hi` into the tail, whose parameter a conic's split re-normalises.
  let part = seg.part(t0.fmin(t1), t0.fmax(t1))
  Some(if t0 <= t1 { part } else { part.reversed() })
}

///|
/// Samples of the free-form curve between a chord's ends that a crossing check looks at.
const CHORD_SIDE_SAMPLES : Int32 = 16

///|
/// Whether `chord`, a straight piece sampled from the free-form segment `seg`, crosses
/// `other` only because it is straight: one end of the chord lies on `other` (within `tol`),
/// the other end lies off it, and the segment itself, between the two ends, never gets more
/// than `tol` to the far side of `other`. The chord then cuts across a bulge of `other` the
/// curve only touches (a spline tangent to an arc where both end). Gives the chord's end on
/// `other`: a crossing there is the touch itself, one further along the chord is sampling.
fn chord_crossing_from_sampling(
  chord : Shape,
  seg : @values.Seg2,
  other : Shape,
  tol : Double,
) -> @values.Vec2? {
  guard chord is Line(a~, b~) else { return None }
  let sa = side_of(other, a)
  let sb = side_of(other, b)
  let (on, off, s_off) = match (sa.abs() <= tol, sb.abs() <= tol) {
    (true, false) => (a, b, sb)
    (false, true) => (b, a, sa)
    _ => return None
  }
  if !is_finite(s_off) {
    return None
  }
  let t0 = seg.closest_param(on)
  let t1 = seg.closest_param(off)
  for n in 1..<CHORD_SIDE_SAMPLES {
    let t = t0 + (t1 - t0) * n.to_double() / CHORD_SIDE_SAMPLES.to_double()
    let s = side_of(other, seg.point_at(t))
    if !(is_finite(s) && s * signum(s_off) >= -tol) {
      return None
    }
  }
  Some(on)
}

///|
/// Away from both ends of a segment's parameters.
fn inside(t : Double) -> Bool {
  t >= 1.0e-9 && t < 1.0 - 1.0e-9
}

///|
/// The polyline of a free-form segment, through every point of `ends` (sorted by x) lying on
/// the segment within `tol`, away from its own ends. The chords stray from the curve by up to
/// `SAMPLE_TOL`, far more than `tol`: a curve ending on the segment between two samples, on
/// the side away from the chord, ended short of the polyline and never met it, so the regions
/// it closes were not found (#12324). Each such end is a sample of the polyline instead.
fn polyline_through(
  seg : @values.Seg2,
  ends : Array[@values.Vec2],
  tol : Double,
) -> Array[@values.Vec2] {
  let poly = seg.polyline(SAMPLE_TOL)
  let bounds = hull(poly).inflated(SAMPLE_TOL + tol)
  if !finite_box(bounds) {
    return poly
  }
  let on = []
  for i in partition_point(ends, p => p.x < bounds.min.x)..<ends.length() {
    let e = ends[i]
    if e.x > bounds.max.x {
      break
    }
    if e.y < bounds.min.y || e.y > bounds.max.y {
      continue
    }
    let s = seg.closest_param(e)
    let q = seg.point_at(s)
    if inside(s) &&
      q.dist(e) <= tol &&
      q.dist(seg.start()) > tol &&
      q.dist(seg.end()) > tol {
      on.push((s, e))
    }
  }
  if on.is_empty() {
    return poly
  }
  stable_sort(on, (a, b) => total_cmp(a.0, b.0))
  // Split the segment at each end in turn and sample the pieces; the end itself joins them,
  // so the curve ending there meets the polyline at exactly its end point.
  let out = []
  let mut rest = seg
  let mut last : @values.Vec2? = None
  for entry in on {
    let (s, e) = entry
    // Of ends at one point, the first.
    if last is Some(q) && e.dist(q) <= tol {
      continue
    }
    last = Some(e)
    let u = rest.closest_param(seg.point_at(s))
    if !inside(u) {
      continue
    }
    let (left, right) = rest.split_at(u)
    let piece = left.polyline(SAMPLE_TOL)
    let from = if out.is_empty() { 0 } else { 1 }
    for i in from..<(piece.length() - 1) {
      out.push(piece[i])
    }
    out.push(e)
    rest = right
  }
  let piece = rest.polyline(SAMPLE_TOL)
  let from = if out.is_empty() { 0 } else { 1 }
  for i in from..<piece.length() {
    out.push(piece[i])
  }
  out
}
