// `path.rs`: a sweep path's segment as a plain value with its maths (`PathSpan`): a
// line, an arc, a sketch curve on its plane, or a rational Bézier span in space; its
// ends and end directions, length, the point a share of the way along it by length,
// the segment reversed or carried by a placement, and points along it. And the dash
// phase carried along the pieces of a drawn path.

///|
/// Dash phase carried along consecutive pieces of one path. The caller decides when a
/// source or visibility change starts a new run, and whether two endpoints share its
/// canonical grid cell.
#derive(Eq, Debug)
struct DashPhase {
  mut phase : Double
  mut end : @values.Vec2?
}

///|
/// No run begun.
pub fn DashPhase::new() -> DashPhase {
  { phase: 0.0, end: None, }
}

///|
pub impl Default for DashPhase with fn default() {
  DashPhase::new()
}

///|
/// The preceding piece's endpoint, for a caller's canonical grid comparison.
pub fn DashPhase::end(self : DashPhase) -> @values.Vec2? {
  self.end
}

///|
/// Start a new independent run.
pub fn DashPhase::reset(self : DashPhase) -> Unit {
  self.phase = 0.0
  self.end = None
}

///|
/// The phase at this piece's start (it runs from `from` to `to`), then retain its
/// endpoint and advanced phase. Segment lengths are supplied by the caller's existing
/// curve-length evaluator, in path order. Closed pieces begin and end their own run.
/// Invalid numbers reset the run and return `None`.
pub fn DashPhase::advance(
  self : DashPhase,
  from : @values.Vec2,
  to : @values.Vec2,
  closed : Bool,
  lengths : Iter[Double],
  pattern : ArrayView[Double],
  join_tolerance : Double,
  same_cell : Bool,
) -> Double? {
  let previous_phase = self.phase
  let previous_end = self.end
  self.reset()
  let sound = (length : Double) => length.is_finite() && length >= 0.0
  if !from.is_finite() ||
    !to.is_finite() ||
    !sound(join_tolerance) ||
    !pattern.all(sound) {
    return None
  }
  let mut length = 0.0
  for l in lengths {
    if !sound(l) {
      return None
    }
    length += l
  }
  let mut period = 0.0
  for l in pattern {
    period += l
  }
  if !(length.is_finite() && period.is_finite() && period > 0.0) {
    return None
  }
  let connected = !closed &&
    previous_end is Some(end) &&
    (end.dist(from) <= join_tolerance || same_cell)
  let phase = if connected { previous_phase } else { 0.0 }
  let next = rem_euclid(phase + length, period)
  if !next.is_finite() {
    return None
  }
  self.phase = next
  if !closed {
    self.end = Some(to)
  }
  Some(phase)
}

///|
/// A 3D path segment of a sweep.
#derive(Eq, Debug)
pub(all) enum PathSpan {
  /// A line from `a` to `b`.
  Line(a~ : @values.Vec3, b~ : @values.Vec3)
  /// An arc around `center`, turning by `angle` (radians) about `axis` (right hand)
  /// from `a`.
  Arc(
    a~ : @values.Vec3,
    center~ : @values.Vec3,
    axis~ : @values.Vec3,
    angle~ : Double,
  )
  /// A free-form curve of a sketch (a Bézier or conic piece): `seg` on `plane`.
  Curve(plane~ : @values.Plane, seg~ : @values.Seg2)
  /// A rational Bézier span in space: a span of a drawn 3D sketch spline or of an
  /// edge's curve.
  Bezier(SpaceBezier)
}

///|
/// `p` turned by `angle` about the unit axis `k` through `center` (right hand).
pub fn rotate_about(
  p : @values.Vec3,
  center : @values.Vec3,
  k : @values.Vec3,
  angle : Double,
) -> @values.Vec3 {
  let v = p - center
  let (s, c) = @det.sin_cos(angle)
  center + v.scale(c) + k.cross(v).scale(s) + k.scale(k.dot(v) * (1.0 - c))
}

///|
/// Where the segment starts.
pub fn PathSpan::start(self : PathSpan) -> @values.Vec3 {
  match self {
    Line(a~, ..) | Arc(a~, ..) => a
    Curve(plane~, seg~) => plane.to_world(seg_start(seg))
    Bezier(b) => b.start()
  }
}

///|
/// Where the segment ends.
pub fn PathSpan::end(self : PathSpan) -> @values.Vec3 {
  match self {
    Line(b~, ..) => b
    Arc(a~, center~, axis~, angle~) =>
      match axis.normalized() {
        Some(k) => rotate_about(a, center, k, angle)
        None => a
      }
    Curve(plane~, seg~) => plane.to_world(seg_end(seg))
    Bezier(b) => b.end()
  }
}

///|
/// Both unit directions of `first` and `last`.
fn both_units(
  first : @values.Vec3,
  last : @values.Vec3,
) -> (@values.Vec3, @values.Vec3)? {
  match (first.normalized(), last.normalized()) {
    (Some(a), Some(b)) => Some((a, b))
    _ => None
  }
}

///|
/// Unit directions of the path where the segment starts and ends.
pub fn PathSpan::tangents(self : PathSpan) -> (@values.Vec3, @values.Vec3)? {
  match self {
    Line(a~, b~) => both_units(b - a, b - a)
    Arc(a~, center~, axis~, angle~) => {
      guard axis.normalized() is Some(k) else { return None }
      let end = rotate_about(a, center, k, angle)
      // A negative angle runs the other way round the axis.
      let s = if angle < 0.0 { -1.0 } else { 1.0 }
      both_units(k.cross(a - center).scale(s), k.cross(end - center).scale(s))
    }
    Curve(plane~, seg~) =>
      both_units(
        plane.dir_to_world(seg_start_tangent(seg)),
        plane.dir_to_world(seg_end_tangent(seg)),
      )
    Bezier(b) =>
      match (b.derivative(0.0), b.derivative(1.0)) {
        (Some(first), Some(last)) => both_units(first, last)
        _ => None
      }
  }
}

///|
/// The segment as the rational Bézier span in space that is the same curve on the same
/// parameter: a sketch cubic, Bézier or conic carried onto its plane (an affine image
/// keeps the weights). `None` for a line or an arc, which have closed forms of their
/// own, and for a span that does not evaluate.
pub fn PathSpan::space_bezier(self : PathSpan) -> SpaceBezier? {
  match self {
    Bezier(b) => Some(b)
    Curve(plane~, seg~) => {
      let on = (p : @values.Vec2) => plane_to_world_weighted(plane, p, 1.0)
      match seg {
        Cubic(p0~, p1~, p2~, p3~) =>
          SpaceBezier::new([on(p0), on(p1), on(p2), on(p3)])
        Bezier(p) => SpaceBezier::new(p.map(on))
        Conic(a~, apex~, b~, w~) =>
          SpaceBezier::new([
            on(a),
            plane_to_world_weighted(plane, apex, w),
            on(b),
          ])
        Line(..) | Arc(..) => None
      }
    }
    Line(..) | Arc(..) => None
  }
}

///|
/// A Bézier span that lies in one plane as the sketch curve on that plane that is the
/// same curve, the other way from `PathSpan::space_bezier`: its controls within a
/// picometre of the plane, and its weights what a sketch segment holds (all alike, or a
/// conic's three). `None` for any other span (one that leaves every plane, or a
/// straight one, which lies in many) and any other segment.
pub fn PathSpan::flat(self : PathSpan) -> PathSpan? {
  guard self is Bezier(b) && b.weighted_points() is Some(controls) else {
    return None
  }
  let points = controls.map(q => q.0)
  let weights = controls.map(q => q.1)
  guard points.get(0) is Some(a) && weights.get(0) is Some(first) else {
    return None
  }
  // The widest triangle the controls make with the first (of equals, the last), its
  // normal the plane's.
  let mut along = @values.vec3_zero
  let mut normal = @values.vec3_zero
  let mut size = 0.0
  for p in points {
    size = size.fmax((p - a).len())
    for q in points {
      let n = (p - a).cross(q - a)
      if total_cmp(n.len2(), normal.len2()) >= 0 {
        along = p - a
        normal = n
      }
    }
  }
  if normal.len() <= 1.0e-6 * size * size {
    return None
  }
  guard plane_new(a, along, normal.cross(along)) is Some(plane) else {
    return None
  }
  let up = plane.normal()
  if points.any(p => (p - a).dot(up).abs() > 1.0e-9) {
    return None
  }
  let flat = points.map(p => plane.dir_to_local(p - a))
  let alike = weights.all(w => (w - first).abs() <= 1.0e-15 * first)
  let seg : @values.Seg2 = match (flat[:], weights[:]) {
    // (The weights of a conic's ends scaled to one, which only moves its parameter.)
    ([a, apex, b], [w0, w1, w2]) =>
      Conic(a~, apex~, b~, w=w1 / @det.sqrt(w0 * w2))
    ([p0, p1, p2, p3], _) if alike => Cubic(p0~, p1~, p2~, p3~)
    _ if alike => Bezier(flat)
    _ => return None
  }
  Some(Curve(plane~, seg~))
}

///|
/// The segment's length: a line's and an arc's in closed form, a free-form span's by its
/// arc-length integral (`SpaceBezier::length`). `None` for a segment that does not
/// evaluate.
pub fn PathSpan::length(self : PathSpan) -> Double? {
  let l = match self {
    Line(a~, b~) => (a - b).len()
    Arc(a~, center~, angle~, ..) => (a - center).len() * angle.abs()
    Curve(plane~, seg=Line(..) | Arc(..) as seg) =>
      return PathSpan::of_sketch(plane, seg).length()
    Curve(..) | Bezier(_) =>
      match self.space_bezier() {
        Some(b) => return b.length()
        None => return None
      }
  }
  if l.is_finite() {
    Some(l)
  } else {
    None
  }
}

///|
/// The point a fraction `f` (0…1) of the way along the segment by arc length, and the
/// unit direction of travel there: a line's and an arc's in closed form (an arc's length
/// grows with its angle), a free-form span's at the parameter where its arc-length
/// integral reaches that fraction (`SpaceBezier::along`). `None` for a segment that does
/// not evaluate or has no direction.
pub fn PathSpan::along(
  self : PathSpan,
  f : Double,
) -> (@values.Vec3, @values.Vec3)? {
  let f = f.clamp(min=0.0, max=1.0)
  let (p, way) = match self {
    Line(a~, b~) => (a + (b - a).scale(f), b - a)
    Arc(a~, center~, axis~, angle~) => {
      guard axis.normalized() is Some(k) else { return None }
      let p = rotate_about(a, center, k, angle * f)
      (p, k.cross(p - center).scale(signum(angle)))
    }
    Curve(plane~, seg=Line(..) | Arc(..) as seg) =>
      return PathSpan::of_sketch(plane, seg).along(f)
    Curve(..) | Bezier(_) =>
      match self.space_bezier() {
        Some(b) => return b.along(f)
        None => return None
      }
  }
  match way.normalized() {
    Some(way) => Some((p, way))
    None => None
  }
}

///|
/// The segment the other way round.
pub fn PathSpan::reversed(self : PathSpan) -> PathSpan {
  match self {
    Line(a~, b~) => Line(a=b, b=a)
    Arc(center~, axis~, angle~, ..) =>
      Arc(a=self.end(), center~, axis=axis.scale(-1.0), angle~)
    Curve(plane~, seg~) => Curve(plane~, seg=seg_reversed(seg))
    Bezier(b) => Bezier(b.reversed())
  }
}

///|
/// The segment carried by the rigid motion `point` of points and `vector` of directions
/// (a placement); `None` where a carried span no longer evaluates.
pub fn PathSpan::mapped(
  self : PathSpan,
  point : (@values.Vec3) -> @values.Vec3,
  vector : (@values.Vec3) -> @values.Vec3,
) -> PathSpan? {
  match self {
    Line(a~, b~) => Some(Line(a=point(a), b=point(b)))
    Arc(a~, center~, axis~, angle~) =>
      Some(Arc(a=point(a), center=point(center), axis=vector(axis), angle~))
    Curve(plane~, seg~) =>
      match plane_new(point(plane.origin), vector(plane.x), vector(plane.y)) {
        Some(plane) => Some(Curve(plane~, seg~))
        None => None
      }
    Bezier(b) =>
      match b.mapped(point) {
        Some(b) => Some(Bezier(b))
        None => None
      }
  }
}

///|
/// A sketch segment on `plane` as the path segment that is the same curve: a line, an
/// arc about the plane's normal, or the free curve on its plane.
pub fn PathSpan::of_sketch(plane : @values.Plane, s : @values.Seg2) -> PathSpan {
  match s {
    Line(a~, b~) => Line(a=plane.to_world(a), b=plane.to_world(b))
    Arc(center~, sweep~, ..) =>
      Arc(
        a=plane.to_world(seg_start(s)),
        center=plane.to_world(center),
        axis=plane.normal().scale(signum(sweep)),
        angle=sweep.abs(),
      )
    Cubic(..) | Conic(..) | Bezier(_) => Curve(plane~, seg=s)
  }
}

///|
/// The path with each free-form curve as the lines of its polyline within 0.01 mm, as
/// the sheet sweeps follow it.
pub fn PathSpan::flattened(path : ArrayView[PathSpan]) -> Array[PathSpan] {
  let out : Array[PathSpan] = []
  for s in path {
    match s {
      Curve(plane~, seg~) => {
        let line = seg_polyline(seg, 1.0e-2)
        for i in 1..<line.length() {
          out.push(
            Line(a=plane.to_world(line[i - 1]), b=plane.to_world(line[i])),
          )
        }
      }
      _ => out.push(s)
    }
  }
  out
}

///|
/// Points along the segment (an arc within `tol` of its chords), without its start.
pub fn PathSpan::points_after_start(
  self : PathSpan,
  tol : Double,
) -> Array[@values.Vec3] {
  match self {
    Line(b~, ..) => [b]
    Curve(plane~, seg~) => {
      let line = seg_polyline(seg, tol)
      Array::makei(line.length() - 1, i => plane.to_world(line[i + 1]))
    }
    Bezier(b) => b.polyline(tol)
    Arc(a~, center~, axis~, angle~) => {
      guard axis.normalized() is Some(k) else { return [a] }
      let r = (a - center).len()
      let step = if r > tol {
        2.0 * @det.acos(1.0 - tol / r)
      } else {
        angle.abs()
      }
      let n = (angle.abs() / step.fmax(1.0e-6))
        .ceil()
        .to_int()
        .clamp(min=1, max=512)
      Array::makei(n, i => {
        rotate_about(a, center, k, angle * (i + 1).to_double() / n.to_double())
      })
    }
  }
}

///|
/// Whether `path` runs square to `normal` all the way: at `samples + 1` evenly spaced
/// stations of every span (`PathSpan::along`), its direction of travel is within `tol`
/// (the sine of the angle) of square to the normal. `false` for an empty path, a zero
/// normal, or a span that does not evaluate. A profile on a plane with that normal,
/// carried along such a path with the path's turns, stays in its plane.
pub fn runs_square_to(
  path : ArrayView[PathSpan],
  normal : @values.Vec3,
  samples : Int32,
  tol : Double,
) -> Bool {
  guard normal.normalized() is Some(n) && !path.is_empty() else { return false }
  let samples = if samples < 1 { 1 } else { samples }
  for s in path {
    for i in 0..<=samples {
      guard s.along(i.to_double() / samples.to_double()) is Some((_, t)) &&
        n.dot(t).abs() < tol else {
        return false
      }
    }
  }
  true
}
