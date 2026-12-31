// The edges of a body as the path of a pipe: points on their curves.
// Ported from `solidcore/crates/solidcore-forms/src/form_curves/sampling.rs`, and the forms of circles
// and ellipses in `solidcore/crates/cad-geom/src/forms.rs`; checked with plain numbers.

///|
/// How far a chord of a pipe's path lies from the edge at most.
const EDGE_TOLERANCE : Double = 0.001

///|
const QUARTER : Double = @values.TAU / 4.0

///|
/// How often a span between two stations is halved at most.
const MAX_SPLITS : Int32 = 20

///|
/// Rounding room for an angle at the end of a quarter.
const SLACK : Double = 1.0e-12

///|
/// An edge of a body, as the Form's component has it.
pub(all) struct BodyEdge {
  /// Its lasting name.
  name : String
  /// A point on it, which finds it again beside others of that name.
  pick : @values.Vec3
  curve : @brep.Curve
  interval : (Double, Double)
}

///|
/// The edges of a body as the path of a pipe.
fn edge_path(edges : Array[BodyEdge]) -> Network raise @forms.FormError {
  let mut room = MAX_SOURCE_POINTS
  let out = []
  for edge in edges {
    guard edge_points(edge.curve, edge.interval, EDGE_TOLERANCE, room)
      is Some(points) else {
      refuse_source(
        "could not bound pipe path sampling within the tolerance and work budget",
      )
    }
    room -= points.length()
    out.push({ key: edge.name, points, })
  }
  Network::new(out)
}

///|
/// A spline over homogeneous points.
priv struct Spline {
  degree : Int32
  knots : Array[Double]
  points : Array[@geom.HPoint]
}

///|
/// The quarter an angle lies in.
fn quarter_of(angle : Double) -> Double {
  (angle / QUARTER + SLACK).floor()
}

///|
/// The parameter of an angle on arcs of a quarter turn, one for each.
fn quarter_parameter(angle : Double) -> Double {
  let q = quarter_of(angle)
  let turned = (angle - q * QUARTER).clamp(min=0.0, max=QUARTER)
  let eighth = QUARTER / 2.0
  q +
  0.5 * (1.0 + @det.tan(0.5 * turned - eighth / 2.0) / @det.tan(eighth / 2.0))
}

///|
/// The ellipse of a frame as quarter arcs, and where the angles of `interval` are on them. `None` for
/// more than one turn.
fn quarters(
  frame : @brep.Frame,
  radii : (Double, Double),
  interval : (Double, Double),
) -> (Spline, (Double, Double))? {
  let (from, to) = interval
  if !(from.is_finite() &&
    to.is_finite() &&
    to > from &&
    to - from <= @values.TAU * (1.0 + 1.0e-9)) {
    return None
  }
  guard (frame.x_axis.normalized(), frame.y_axis.normalized())
    is (Some(x), Some(y)) else {
    return None
  }
  let first = quarter_of(from)
  let count = @cmp.maximum((to / QUARTER - SLACK).ceil() - first, 1.0).to_int()
  if count > 5 {
    return None
  }
  let on = (c : Double, s : Double, w : Double) => {
    @geom.HPoint::weighted(
      frame.origin + x.scale(radii.0 * c) + y.scale(radii.1 * s),
      w,
    )
  }
  let knots = [first, first, first]
  let points = []
  for k in 0..<count {
    let q = first + k.to_double()
    let (s0, c0) = @det.sin_cos(q * QUARTER)
    let (s1, c1) = @det.sin_cos((q + 1.0) * QUARTER)
    if k == 0 {
      points.push(on(c0, s0, 1.0))
    }
    points.push(on(c0 + c1, s0 + s1, 0.5.sqrt()))
    points.push(on(c1, s1, 1.0))
    knots.push(q + 1.0)
    knots.push(q + 1.0)
  }
  let last = first + count.to_double()
  knots.push(last)
  let at = (angle : Double) => {
    quarter_parameter(angle).clamp(min=first, max=last)
  }
  Some(({ degree: 2, knots, points, }, (at(from), at(to))))
}

///|
/// The curve as a spline and its interval there. `None` for one that is only known by the surfaces it
/// lies on.
fn spline_of(
  curve : @brep.Curve,
  interval : (Double, Double),
) -> (Spline, (Double, Double))? {
  let plain = (points : Array[@values.Vec3]) => {
    points.map(p => @geom.HPoint::weighted(p, 1.0))
  }
  let clamped = (knots : Array[Double], points : Array[@geom.HPoint]) => {
    let degree = knots.length() - points.length() - 1
    Some(({ degree, knots, points, }, interval))
  }
  match curve {
    Line(start~, end~) => {
      let (a, b) = interval
      let along = end - start
      clamped(
        [a, a, b, b],
        plain([start + along.scale(a), start + along.scale(b)]),
      )
    }
    Circle(frame~, radius~) => quarters(frame, (radius, radius), interval)
    Ellipse(frame~, radii~) => quarters(frame, radii, interval)
    Polyline(points~) => {
      let last = points.length() - 1
      if last < 1 {
        return None
      }
      let knots = Array::makei(last + 1, i => i.to_double())
      clamped([0.0, ..knots, last.to_double()], plain(points))
    }
    Spline(knots~, points~) => clamped(knots, plain(points))
    RationalSpline(knots~, homogeneous~) => clamped(knots, homogeneous)
    SurfaceIntersection(..) => None
  }
}

///|
/// Points on a curve from its start to its end, at the ends of its spans and eighths of its interval,
/// and between them so that every chord lies within `tolerance` of the curve. `None` when that takes
/// more than `limit`, or the curve has no exact form.
fn edge_points(
  curve : @brep.Curve,
  interval : (Double, Double),
  tolerance : Double,
  limit : Int32,
) -> Array[@values.Vec3]? {
  guard spline_of(curve, interval) is Some((spline, (start, end))) else {
    return None
  }
  let { degree, knots, points, } = spline
  let count = points.length()
  if degree < 1 ||
    degree > 16 ||
    count <= degree ||
    count > MAX_SOURCE_POINTS ||
    !knots.all(x => x.is_finite()) ||
    !points.all(h => h.is_finite() && h.w > 0.0) {
    return None
  }
  for i in 1..<knots.length() {
    if knots[i - 1] > knots[i] {
      return None
    }
  }
  if !(knots[degree] <= start && start < end && end <= knots[count]) {
    return None
  }
  let out : Array[@values.Vec3] = []
  for i in degree..<count {
    let from = @cmp.maximum(start, knots[i])
    let to = @cmp.minimum(end, knots[i + 1])
    if from >= to {
      continue
    }
    let stops = []
    for k in 1..<8 {
      let t = start + (end - start) * (k.to_double() / 8.0)
      if from < t && t < to {
        stops.push(t)
      }
    }
    stops.push(to)
    let mut low = from
    for high in stops {
      if high <= low {
        continue
      }
      let piece = spline.piece(i, low, high)
      if out.is_empty() {
        guard piece[0].project() is Some(p) else { return None }
        out.push(p)
      }
      if !chords_of(piece, tolerance, limit, out) {
        return None
      }
      low = high
    }
  }
  if out.length() < 2 {
    None
  } else {
    Some(out)
  }
}

///|
/// The part of the span before knot `i + 1` between two parameters, as a Bezier curve.
fn Spline::piece(
  self : Spline,
  i : Int32,
  from : Double,
  to : Double,
) -> Array[@geom.HPoint] {
  let { degree: p, knots, points, } = self
  Array::makei(p + 1, split => {
    let values = points[i - p:i + 1].to_owned()
    for level in 1..<=p {
      let t = if level <= p - split { from } else { to }
      for j = p; j >= level; j = j - 1 {
        let k = i - p + j
        let (low, high) = (knots[k], knots[k + p - level + 1])
        let share = ((t - low) / (high - low)).clamp(min=0.0, max=1.0)
        values[j] = values[j - 1].scale(1.0 - share) + values[j].scale(share)
      }
    }
    values[p]
  })
}

///|
/// Add the points of a Bezier curve after its first to `out`, whose last that is. `false` when there
/// are more than `limit` then.
fn chords_of(
  piece : Array[@geom.HPoint],
  tolerance : Double,
  limit : Int32,
  out : Array[@values.Vec3],
) -> Bool {
  let waiting = [(piece, 0)]
  while waiting.pop() is Some((piece, splits)) {
    guard out.last() is Some(a) else { return false }
    let hull = piece.filter_map(h => h.project())
    guard hull.length() == piece.length() && hull.last() is Some(b) else {
      return false
    }
    let along = b - a
    let length = along.dot(along)
    let close = hull.all(p => {
      let t = if length > 0.0 {
        ((p - a).dot(along) / length).clamp(min=0.0, max=1.0)
      } else {
        0.0
      }
      let off = p - (a + along.scale(t))
      off.dot(off) <= tolerance * tolerance
    })
    if close {
      if out.length() >= limit {
        return false
      }
      out.push(b)
    } else {
      if splits == MAX_SPLITS || out.length() + waiting.length() + 2 > limit {
        return false
      }
      let (left, right) = @geom.bezier_split(piece, 0.5)
      waiting.push((right, splits + 1))
      waiting.push((left, splits + 1))
    }
  }
  true
}

///|
/// The edges of a body as a profile.
fn body_profile(edges : Array[BodyEdge]) -> Profile raise @forms.FormError {
  edge_profile(
    edges.map(edge => (edge.name, curve_spans(edge.curve, edge.interval))),
  )
}
