// The curves of a profile, sampled.
// Ported from solidcore/crates/cad-geom/src/cage_profile.rs.

///|
/// The most points of the curves of a profile or a path.
const MAX_SOURCE_POINTS : Int32 = 32768

///|
/// The largest gap between two curves that still join, and the least distance between two
/// neighbouring stations.
const JOIN_TOLERANCE : Double = 1.0e-7

///|
/// How far from the origin a point lies at most.
const REACH : Double = 100000.0

///|
/// Two samples of a curve no further apart than this are one.
const REPEAT : Double = 1.0e-10

///|
/// How often a span is halved at the most to bring it close to its chords.
const HALVINGS : Int32 = 30

///|
/// One smooth piece of a curve.
#derive(Eq, @debug.Debug)
pub(all) struct Piece {
  /// Which of the curve's samples is its last. It starts on the last one of the piece before it,
  /// or on the curve's first.
  last : Int32
  /// The directions in which the curve leaves the piece's first sample and arrives at its last,
  /// of any length.
  leaves : @values.Vec3
  arrives : @values.Vec3
}

///|
/// A curve as it is sampled: no two neighbouring samples are one, and every piece has length.
priv struct Sampled {
  /// From the curve's start to its end.
  points : Array[@values.Vec3]
  /// In order. None of a polyline, whose every chord is a piece.
  pieces : Array[Piece]
  /// How far the chords between the samples lie from the curve at the most: 0 for straight pieces.
  mut tolerance : Double
}

///|
/// The polyline through `points`.
fn Sampled::polyline(points : Array[@values.Vec3]) -> Sampled {
  { points, pieces: [], tolerance: 0.0, }
}

///|
/// Add a smooth piece: its samples, of which the first is the last one added before, and the
/// directions in which it leaves its first sample and arrives at its last. A piece without length
/// adds nothing.
fn Sampled::push(
  self : Sampled,
  samples : Array[@values.Vec3],
  leaves : @values.Vec3,
  arrives : @values.Vec3,
) -> Unit {
  let before = @cmp.maximum(self.points.length(), 1)
  for sample in samples {
    if !(self.points.last() is Some(last) && last.dist(sample) <= REPEAT) {
      self.points.push(sample)
    }
  }
  if self.points.length() > before {
    self.pieces.push({ last: self.points.length() - 1, leaves, arrives, })
  }
}

///|
/// The curve `segs`, which lie end to end in a sketch on `plane`: a piece for each, every chord
/// within `tolerance` of it. `None` when that takes more than `limit` points.
fn Sampled::on_plane(
  segs : Array[@values.Seg2],
  plane : @values.Plane,
  tolerance : Double,
  limit : Int32,
) -> Sampled? {
  let out = Sampled::polyline([])
  for seg in segs {
    if !out.sketched(seg, plane, tolerance, limit) {
      return None
    }
  }
  Some(out)
}

///|
/// The curve `spans`, which lie end to end in space (an edge's curve, a curve of a 3D sketch): a
/// piece for each, every chord within `tolerance` of it. `None` when that takes more than `limit`
/// points, or a span does not evaluate.
fn Sampled::along(
  spans : Array[@geom.PathSpan],
  tolerance : Double,
  limit : Int32,
) -> Sampled? {
  let out = Sampled::polyline([])
  for span in spans {
    let room = limit - out.points.length()
    if room < 0 {
      return None
    }
    let samples = [span.start()]
    let mut bent = true
    match span {
      Curve(plane~, seg~) => {
        if !out.sketched(seg, plane, tolerance, limit) {
          return None
        }
        continue
      }
      Line(b~, ..) => {
        samples.push(b)
        bent = false
      }
      Arc(a~, center~, axis~, angle~) => {
        // A chord that spans the angle 2 acos(1 - tolerance / radius) bulges by the tolerance. An
        // arc no larger than the tolerance is within it of the chords of its halves.
        let radius = a.dist(center)
        guard axis.normalized() is Some(axis) else { return None }
        let step = if radius > tolerance {
          2.0 * @det.acos(1.0 - tolerance / radius)
        } else {
          @values.TAU / 2.0
        }
        let chords = (angle.abs() / step).ceil()
        if chords.is_nan() || chords > room.to_double() {
          return None
        }
        let count = @cmp.maximum(chords.to_int(), 1)
        for chord in 1..<=count {
          samples.push(
            @geom.rotate_about(
              a,
              center,
              axis,
              angle * (chord.to_double() / count.to_double()),
            ),
          )
        }
      }
      Bezier(span) =>
        if !halved(span.ctrl(), tolerance, room, samples) {
          return None
        }
    }
    if samples.iter().any(p => !p.is_finite()) {
      return None
    }
    // A span whose derivative vanishes at an end takes its chord's direction there.
    let (leaves, arrives) = span
      .tangents()
      .unwrap_or((@values.vec3(0, 0, 0), @values.vec3(0, 0, 0)))
    out.push(samples, leaves, arrives)
    if bent {
      out.tolerance = @cmp.maximum(out.tolerance, tolerance)
    }
  }
  if out.points.length() <= limit {
    Some(out)
  } else {
    None
  }
}

///|
/// Whether its chords add up to less than `JOIN_TOLERANCE`: a curve that short is none.
fn Sampled::is_short(self : Sampled) -> Bool {
  length(self.points) < JOIN_TOLERANCE
}

///|
/// Add the sketch segment `seg` on `plane` as a piece, in equal steps of its parameter. `false`
/// when that takes more than `limit` points.
fn Sampled::sketched(
  self : Sampled,
  seg : @values.Seg2,
  plane : @values.Plane,
  tolerance : Double,
  limit : Int32,
) -> Bool {
  let room = limit - self.points.length()
  let chords = @geom.seg_chords(seg, tolerance).ceil()
  if room < 0 || chords.is_nan() || chords > room.to_double() {
    return false
  }
  let count = @cmp.maximum(chords.to_int(), 1)
  let samples = Array::makei(count + 1, step => {
    plane.to_world(
      @geom.seg_point_at(seg, step.to_double() / count.to_double()),
    )
  })
  self.push(
    samples,
    plane.dir_to_world(@geom.seg_start_tangent(seg)),
    plane.dir_to_world(@geom.seg_end_tangent(seg)),
  )
  if !(seg is Line(..)) {
    self.tolerance = @cmp.maximum(self.tolerance, tolerance)
  }
  true
}

///|
/// Whether one of `points` is no point, or lies further than `REACH` from the origin.
fn out_of_reach(points : Array[@values.Vec3]) -> Bool {
  points.iter().any(p => !p.is_finite() || p.len() > REACH)
}

///|
/// How many ends of `curves` meet where the most of them do: the ends within `JOIN_TOLERANCE` of one
/// of them, itself among them. Curves that join into loops have 2, and 0 is no curve at all.
fn ends_meeting(curves : Array[Sampled]) -> Int32 {
  let ends = []
  for curve in curves {
    if (curve.points.get(0), curve.points.last()) is (Some(a), Some(b)) {
      ends.push(a)
      ends.push(b)
    }
  }
  let mut most = 0
  for end in ends {
    let near = ends
      .iter()
      .filter(other => other.dist(end) <= JOIN_TOLERANCE)
      .count()
    most = @cmp.maximum(most, near)
  }
  most
}

///|
/// Add to `out` the points of the Bezier span over `ctrl` after its first, every chord within
/// `tolerance` of the span. A span lies among its control points, so it is halved until those lie
/// that close to its chord. `false` when that takes more than `room` points.
fn halved(
  ctrl : ArrayView[@geom.HPoint],
  tolerance : Double,
  room : Int32,
  out : Array[@values.Vec3],
) -> Bool {
  let before = out.length()
  let waiting = [(ctrl.to_owned(), 0)]
  while waiting.pop() is Some((span, halvings)) {
    let hull = []
    for point in span {
      guard point.project() is Some(p) else { return false }
      hull.push(p)
    }
    guard (hull.get(0), hull.last()) is (Some(first), Some(last)) else {
      return false
    }
    // How far a point lies from the chord, whose nearest point is an end or between them.
    let chord = last - first
    let length = chord.dot(chord)
    let mut worst = 0.0
    for point in hull {
      let along = (point - first).dot(chord)
      let off = if along >= length {
        point.dist(last)
      } else if along > 0.0 {
        point.dist(first + chord.scale(along / length))
      } else {
        point.dist(first)
      }
      worst = @cmp.maximum(worst, off)
    }
    if worst <= tolerance {
      if out.length() - before >= room {
        return false
      }
      out.push(last)
    } else if halvings < HALVINGS {
      let (left, right) = @geom.bezier_split(span, 0.5)
      waiting.push((right, halvings + 1))
      waiting.push((left, halvings + 1))
    } else {
      return false
    }
  }
  true
}

///|
/// The length of a polyline.
fn length(points : Array[@values.Vec3]) -> Double {
  let mut total = 0.0
  for i in 1..<points.length() {
    total += (points[i] - points[i - 1]).len()
  }
  total
}
