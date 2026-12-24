// `crates/sketch/src/shape.rs`, the part on sketches: crossings to snap to, tangency, and the
// directions a new line takes from the lines already drawn.

///|
/// How close a computed crossing must lie to both bounded curves to count as on them.
const ON_CURVE : Double = 1.0e-4

///|
/// Curves considered for a snap, so a hostile sketch cannot stall the pointer.
const MAX_INTERSECTION_CANDIDATES : Int32 = 256

///|
/// How close a segment's start must be to a line to count as drawn off it.
const ON_LINE : Double = 1.0e-6

///|
/// Infinite construction lines use their full support; all other curves keep their bounds.
fn snap_distance(shape : Shape, infinite : Bool, p : @values.Vec2) -> Double {
  if infinite && shape is Line(..) {
    p.dist(shape.project(p))
  } else {
    shape.dist(p)
  }
}

///|
/// The crossing of `x` and `y` nearest `near` that lies on both bounded curves.
pub fn nearest_crossing(
  x : Shape,
  y : Shape,
  near : @values.Vec2,
) -> @values.Vec2? {
  crossing_with_extents(x, y, near, false, false)
}

///|
fn crossing_with_extents(
  x : Shape,
  y : Shape,
  near : @values.Vec2,
  infinite_x : Bool,
  infinite_y : Bool,
) -> @values.Vec2? {
  if !near.is_finite() {
    return None
  }
  let mut best : @values.Vec2? = None
  for q in intersections_within(x, y, 1.0e-6) {
    if q.is_finite() &&
      snap_distance(x, infinite_x, q) <= ON_CURVE &&
      snap_distance(y, infinite_y, q) <= ON_CURVE &&
      (best is None || (best is Some(b) && q.dist(near) < b.dist(near))) {
      best = Some(q)
    }
  }
  best
}

///|
/// The nearest crossing of the curves `a` and `b` of `sk`, lines, circles or arcs, respecting
/// infinite construction lines (`Sketch::nearest_crossing` in the original).
pub fn nearest_crossing_of(
  sk : @sketch.Sketch,
  a : Int32,
  b : Int32,
  near : @values.Vec2,
) -> @values.Vec2? {
  guard sk.curves.get(a) is Some(ca) &&
    sk.curves.get(b) is Some(cb) &&
    shape_of(sk, a) is Some(x) &&
    shape_of(sk, b) is Some(y) else {
    return None
  }
  crossing_with_extents(x, y, near, ca.infinite, cb.infinite)
}

///|
/// The nearest crossing of two lines, circles or arcs of `sk` to `p` within `tol`, with the two
/// curves.
///
/// Skips a crossing that already has a sketch point. Curves farther than `tol` from `p` cannot
/// meet near the cursor and are ignored. Infinite lines use their full support; ordinary
/// segments and arcs keep their bounds.
pub fn nearest_curve_intersection(
  sk : @sketch.Sketch,
  p : @values.Vec2,
  tol : Double,
) -> (@values.Vec2, Int32, Int32)? {
  if !p.is_finite() || !is_finite(tol) || tol <= 0.0 {
    return None
  }
  let candidates = []
  for i, curve in sk.curves {
    if candidates.length() >= MAX_INTERSECTION_CANDIDATES {
      break
    }
    if shape_of(sk, i) is Some(sh) &&
      snap_distance(sh, curve.infinite, p) <= tol {
      candidates.push((i, sh, curve.infinite))
    }
  }
  let mut best : (@values.Vec2, Int32, Int32)? = None
  let mut least = 0.0
  for m, a in candidates {
    for n in (m + 1)..<candidates.length() {
      let b = candidates[n]
      guard crossing_with_extents(a.1, b.1, p, a.2, b.2) is Some(q) else {
        continue
      }
      let d = q.dist(p)
      if d > tol || sk.points.any(pt => pt.pos.dist(q) <= ON_CURVE) {
        continue
      }
      if best is None || d < least {
        best = Some((q, a.0, b.0))
        least = d
      }
    }
  }
  best
}

///|
/// Dominant axis (`"horizontal"` or `"vertical"`) of the segment from `a` to `b`.
pub fn axis_mode_between(a : @values.Vec2, b : @values.Vec2) -> String {
  let d = b - a
  if d.x.abs() >= d.y.abs() {
    "horizontal"
  } else {
    "vertical"
  }
}

///|
/// The ends of the segment from `a` to `b` turned to horizontal (`horizontal`) or vertical,
/// keeping its length and the way it ran along that axis: about its middle when both ends may
/// move, about the end that may not when one may not (`a_moves`, `b_moves`). `None` when neither
/// may move, or the segment has no length or is not finite.
pub fn turned_to_axis(
  a : @values.Vec2,
  b : @values.Vec2,
  horizontal~ : Bool,
  a_moves~ : Bool,
  b_moves~ : Bool,
) -> (@values.Vec2, @values.Vec2)? {
  let d = b - a
  let length = d.len()
  if !(a.is_finite() && b.is_finite() && is_finite(length) && length > 0.0) {
    return None
  }
  let sign = (v : Double) => if v < 0.0 { -1.0 } else { 1.0 }
  let along = if horizontal {
    @values.vec2(length * sign(d.x), 0.0)
  } else {
    @values.vec2(0.0, length * sign(d.y))
  }
  match (a_moves, b_moves) {
    (true, true) => {
      let mid = (a + b).scale(0.5)
      Some((mid - along.scale(0.5), mid + along.scale(0.5)))
    }
    (false, true) => Some((a, a + along))
    (true, false) => Some((b - along, b))
    (false, false) => None
  }
}

///|
/// Unit direction from `from` toward `to`, or `None` when points coincide or are non-finite.
pub fn unit_direction(from : @values.Vec2, to : @values.Vec2) -> @values.Vec2? {
  if from.is_finite() && to.is_finite() {
    (to - from).normalized()
  } else {
    None
  }
}

///|
/// Intersection between two infinite 2D lines `(p0, d0)` and `(p1, d1)`.
pub fn intersect_infinite_lines(
  p0 : @values.Vec2,
  d0 : @values.Vec2,
  p1 : @values.Vec2,
  d1 : @values.Vec2,
) -> @values.Vec2? {
  guard p0.is_finite() &&
    d0.is_finite() &&
    p1.is_finite() &&
    d1.is_finite() &&
    d0.normalized() is Some(u0) &&
    d1.normalized() is Some(u1) else {
    return None
  }
  match intersections(Line(a=p0, b=p0 + u0), Line(a=p1, b=p1 + u1)) {
    [q, ..] if q.is_finite() => Some(q)
    _ => None
  }
}

///|
/// Where extension ray `(ext_origin, ext_dir)` meets infinite line `(origin, dir)` ahead of
/// `ext_origin` within `max_dist` of `near`.
pub fn intersect_extension_ray(
  origin : @values.Vec2,
  dir : @values.Vec2,
  ext_origin : @values.Vec2,
  ext_dir : @values.Vec2,
  near : @values.Vec2,
  max_dist : Double,
) -> @values.Vec2? {
  guard near.is_finite() &&
    is_finite(max_dist) &&
    max_dist >= 0.0 &&
    ext_dir.normalized() is Some(ext_u) &&
    intersect_infinite_lines(origin, dir, ext_origin, ext_u) is Some(q) else {
    return None
  }
  if (q - ext_origin).dot(ext_u) > 1.0e-6 && q.dist(near) <= max_dist {
    Some(q)
  } else {
    None
  }
}

///|
/// Closest intersection between curve `ci` of `sk` and infinite line `(origin, dir)` near `near`
/// within `max_dist`.
pub fn intersect_curve_with_line(
  sk : @sketch.Sketch,
  ci : Int32,
  origin : @values.Vec2,
  dir : @values.Vec2,
  near : @values.Vec2,
  max_dist : Double,
) -> @values.Vec2? {
  guard origin.is_finite() &&
    dir.is_finite() &&
    near.is_finite() &&
    is_finite(max_dist) &&
    max_dist >= 0.0 &&
    dir.normalized() is Some(u) &&
    sk.curves.get(ci) is Some(curve) else {
    return None
  }
  let line = Shape::Line(a=origin, b=origin + u)
  let mut best : @values.Vec2? = None
  let mut least = 0.0
  let offer = (q : @values.Vec2) => {
    if q.is_finite() {
      let d = q.dist(near)
      if d <= max_dist && (best is None || d < least) {
        best = Some(q)
        least = d
      }
    }
  }
  match shape_of(sk, ci) {
    Some(sh) =>
      for q in intersections_within(line, sh, 1.0e-6) {
        if snap_distance(sh, curve.infinite, q) <= ON_CURVE {
          offer(q)
        }
      }
    None =>
      if whole_free_form(sk, curve) {
        let poly = sk.polyline(ci)
        for i in 1..<poly.length() {
          let seg = Shape::Line(a=poly[i - 1], b=poly[i])
          for q in intersections(line, seg) {
            if seg.dist(q) <= ON_CURVE {
              offer(q)
            }
          }
        }
      }
  }
  best
}

///|
/// The index of the curve `id`.
fn curve_index(sk : @sketch.Sketch, id : String) -> Int32? {
  sk.curves.search_by(c => c.id == id)
}

///|
/// The centre and the radius of a circle or arc.
fn circle_of(sk : @sketch.Sketch, ci : Int32) -> (@values.Vec2, Double)? {
  if (sk.center(ci), sk.radius(ci)) is (Some(o), Some(r)) {
    Some((o, r))
  } else {
    None
  }
}

///|
/// The two ends of a line.
fn line_ends(sk : @sketch.Sketch, ci : Int32) -> (@values.Vec2, @values.Vec2)? {
  if sk.curves.get(ci) is Some({ kind: Line(a~, b~), .. }) &&
    (sk.point(a), sk.point(b)) is (Some(a), Some(b)) {
    Some((a, b))
  } else {
    None
  }
}

///|
/// Whether `pt` lies on the rim of circle or arc `curve_id` in `sk`.
pub fn is_on_circle_rim(
  sk : @sketch.Sketch,
  curve_id : String,
  pt : @values.Vec2,
) -> Bool {
  guard pt.is_finite() &&
    curve_index(sk, curve_id) is Some(ci) &&
    circle_of(sk, ci) is Some((o, r)) else {
    return false
  }
  (pt.dist(o) - r).abs() <= 1.0e-6 * r.fmax(1.0)
}

///|
/// Whether `p` projects onto segment `a..b` within `margin` past either endpoint.
pub fn point_on_segment_within(
  a : @values.Vec2,
  b : @values.Vec2,
  p : @values.Vec2,
  margin : Double,
) -> Bool {
  guard a.is_finite() &&
    b.is_finite() &&
    p.is_finite() &&
    is_finite(margin) &&
    (b - a).normalized() is Some(dir) else {
    return false
  }
  let len = a.dist(b)
  let s = (p - a).dot(dir)
  s >= -margin && s <= len + margin
}

///|
fn already_tangent(sk : @sketch.Sketch, c1 : Int32, c2 : Int32) -> Bool {
  c1 == c2 ||
  sk.constraints.any(c => {
    !c.driven &&
    c.kind is Tangent(a~, b~) &&
    ((a == c1 && b == c2) || (a == c2 && b == c1))
  })
}

///|
/// Closest curve-to-curve tangent drag snap for a dragged line or resized circle/arc.
#derive(Eq, Debug)
pub(all) struct TangentDragHit {
  target : String
  at : @values.Vec2
  offset : @values.Vec2
  gap : Double
}

///|
/// Whether the point `p` of the circle of `ci` is on the drawn part of it.
fn on_drawn_part(sk : @sketch.Sketch, ci : Int32, p : @values.Vec2) -> Bool {
  match shape_of(sk, ci) {
    Some(sh) => sh.dist(p) < 1.0e-4
    None => true
  }
}

///|
/// Find the nearest curve-to-curve tangent snap for dragging `dragged_entity` (a line moved by
/// `delta`, or a circle/arc resized toward `cursor`), within `curve_tol` of tangency and
/// `cursor_tol` of `cursor`. Curves using any point in `exclude` or already tangent to
/// `dragged_entity` are skipped.
pub fn find_tangent_drag(
  sk : @sketch.Sketch,
  dragged_entity : String,
  cursor : @values.Vec2,
  delta : @values.Vec2,
  exclude : Array[Int32],
  curve_tol~ : Double,
  cursor_tol~ : Double,
) -> TangentDragHit? {
  guard cursor.is_finite() &&
    delta.is_finite() &&
    is_finite(curve_tol) &&
    curve_tol > 0.0 &&
    is_finite(cursor_tol) &&
    cursor_tol > 0.0 &&
    curve_index(sk, dragged_entity) is Some(dragged) else {
    return None
  }
  let mut best : TangentDragHit? = None
  let offer = (hit : TangentDragHit) => {
    if best is None || (best is Some(b) && hit.gap < b.gap) {
      best = Some(hit)
    }
  }
  let skipped = (ci : Int32, kind : @sketch.CurveKind) => {
    ci == dragged ||
    exclude.any(p => kind.uses(p)) ||
    already_tangent(sk, dragged, ci)
  }
  if line_ends(sk, dragged) is Some((pa, pb)) {
    let a_m = pa + delta
    let b_m = pb + delta
    guard (b_m - a_m).normalized() is Some(dir) else { return None }
    let n = dir.perp()
    for ci, cu in sk.curves {
      if !(cu.kind is (Circle(..) | Arc(..))) || skipped(ci, cu.kind) {
        continue
      }
      guard circle_of(sk, ci) is Some((o, r)) && !(r <= 1.0e-6) else {
        continue
      }
      let sd = (o - a_m).dot(n)
      if sd.abs() <= 1.0e-6 {
        continue
      }
      let gap = (sd.abs() - r).abs()
      if gap >= curve_tol {
        continue
      }
      let at = o - n.scale(signum(sd) * r)
      let foot = o - n.scale(sd)
      if !on_drawn_part(sk, ci, at) || at.dist(cursor) > cursor_tol {
        continue
      }
      let offset = at - foot
      if point_on_segment_within(a_m + offset, b_m + offset, at, curve_tol) {
        offer({ target: cu.id, at, offset, gap, })
      }
    }
    return best
  }
  guard sk.curves.get(dragged) is Some({ kind: Circle(..) | Arc(..), .. }) &&
    sk.center(dragged) is Some(o) &&
    (cursor - o).normalized() is Some(radial) else {
    return None
  }
  let r_new = cursor.dist(o)
  for ci, cu in sk.curves {
    if skipped(ci, cu.kind) {
      continue
    }
    if line_ends(sk, ci) is Some((pa, pb)) {
      guard (pb - pa).normalized() is Some(dir) else { continue }
      let n = dir.perp()
      let sd = (o - pa).dot(n)
      let r_tan = sd.abs()
      let gap = (r_new - r_tan).abs()
      if r_tan <= 1.0e-6 || gap >= curve_tol {
        continue
      }
      let foot = o - n.scale(sd)
      if point_on_segment_within(pa, pb, foot, curve_tol) &&
        !(foot.dist(cursor) > cursor_tol) {
        offer({
          target: cu.id,
          at: foot,
          offset: radial.scale(r_tan - r_new),
          gap,
        })
      }
    } else if cu.kind is (Circle(..) | Arc(..)) &&
      circle_of(sk, ci) is Some((o2, r2)) {
      let d_c = o.dist(o2)
      if r2 <= 1.0e-6 || d_c <= 1.0e-6 {
        continue
      }
      let u = (o2 - o).over(d_c)
      for
        touch in [
          (d_c - r2, o2 - u.scale(r2)),
          (d_c + r2, o2 + u.scale(r2)),
          (r2 - d_c, o2 - u.scale(r2)),
        ] {
        let (r_tan, at) = touch
        let gap = (r_new - r_tan).abs()
        if r_tan <= 1.0e-6 ||
          gap >= curve_tol ||
          at.dist(cursor) > cursor_tol ||
          !on_drawn_part(sk, ci, at) {
          continue
        }
        offer({ target: cu.id, at, offset: radial.scale(r_tan - r_new), gap, })
      }
    }
  }
  best
}

///|
/// Whether two curves in `sk` (line–circle/arc or circle/arc–circle/arc) are geometrically
/// tangent within `tol`.
pub fn curves_tangent_within(
  sk : @sketch.Sketch,
  first : String,
  second : String,
  tol : Double,
) -> Bool {
  if (curve_index(sk, first), curve_index(sk, second)) is (Some(c1), Some(c2)) {
    curves_tangent_at(sk, c1, c2, tol)
  } else {
    false
  }
}

///|
/// `curves_tangent_within` for the curves at indices `c1` and `c2` of `sk.curves`, for a caller
/// that already holds them (no search by id).
fn curves_tangent_at(
  sk : @sketch.Sketch,
  c1 : Int32,
  c2 : Int32,
  tol : Double,
) -> Bool {
  if !is_finite(tol) || tol < 0.0 {
    return false
  }
  let line_circle = (ends : (@values.Vec2, @values.Vec2), circle : Int32) => {
    guard circle_of(sk, circle) is Some((o, r)) &&
      (ends.1 - ends.0).normalized() is Some(dir) else {
      return false
    }
    let sd = (o - ends.0).dot(dir.perp()).abs()
    (sd - r).abs() <= tol
  }
  match (line_ends(sk, c1), line_ends(sk, c2)) {
    (Some(ends), None) => line_circle(ends, c2)
    (None, Some(ends)) => line_circle(ends, c1)
    (Some(_), Some(_)) => false
    (None, None) => {
      guard (circle_of(sk, c1), circle_of(sk, c2))
        is (Some((o1, r1)), Some((o2, r2))) else {
        return false
      }
      let d = o1.dist(o2)
      (d - (r1 + r2)).abs() <= tol || (d - (r1 - r2).abs()).abs() <= tol
    }
  }
}

///|
/// Kind of line-based drawing inference computed from existing sketch lines.
#derive(Eq, Debug)
pub(all) enum LineInferenceKind {
  Parallel
  Perpendicular
  Extension
}

///|
/// Geometric result of a line direction or extension inference.
#derive(Eq, Debug)
pub(all) struct LineInference {
  kind : LineInferenceKind
  curve : String
  at : @values.Vec2
  dist : Double
  guide : (@values.Vec2, @values.Vec2)
}

///|
/// Parallel or perpendicular direction inferred from existing non-axis lines in `sk`, starting at
/// `prev` with cursor `lp` within `tol`. A construction line gives only the perpendicular, and
/// only to a segment that starts on it, unless it is projected from the model.
pub fn infer_line_direction(
  sk : @sketch.Sketch,
  prev : @values.Vec2,
  lp : @values.Vec2,
  tol : Double,
) -> LineInference? {
  if !(prev.is_finite() && lp.is_finite() && is_finite(tol) && tol > 0.0) {
    return None
  }
  let v = lp - prev
  if v.len() < tol * 2.0 {
    return None
  }
  let mut best : LineInference? = None
  for i, c in sk.curves {
    guard line_ends(sk, i) is Some((a, b)) && (b - a).normalized() is Some(dir) else {
      continue
    }
    let guide_line = c.construction && c.link is None
    if guide_line && snap_distance(Line(a~, b~), c.infinite, prev) > ON_LINE {
      continue
    }
    // Axis-aligned directions are the H/V snaps' business.
    if dir.x.abs() < 1.0e-9 || dir.y.abs() < 1.0e-9 {
      continue
    }
    let touches = a.dist(prev) < 1.0e-9 || b.dist(prev) < 1.0e-9
    for way in [(LineInferenceKind::Parallel, dir), (Perpendicular, dir.perp())] {
      let (kind, d) = way
      if kind == Parallel && (touches || guide_line) {
        continue
      }
      let t = v.dot(d)
      let at = prev + d.scale(t)
      let dist = at.dist(lp)
      if dist < tol && (best is None || (best is Some(b) && dist < b.dist)) {
        let past = d.scale(signum(t) * tol * 6.0)
        best = Some({
          kind,
          curve: c.id,
          at,
          dist,
          guide: (prev - past, at + past),
        })
      }
    }
  }
  best
}

///|
/// Point locus along the infinite extension of an existing line in `sk` beyond its ends, when
/// drawing from `prev` toward `lp` within `tol`.
pub fn infer_line_extension(
  sk : @sketch.Sketch,
  prev : @values.Vec2,
  lp : @values.Vec2,
  tol : Double,
) -> LineInference? {
  if !(prev.is_finite() && lp.is_finite() && is_finite(tol) && tol > 0.0) {
    return None
  }
  let v = lp - prev
  if v.len() < tol * 2.0 {
    return None
  }
  let mut best : LineInference? = None
  for i, c in sk.curves {
    if c.construction && c.link is None {
      continue
    }
    guard line_ends(sk, i) is Some((a, b)) && (b - a).normalized() is Some(dir) else {
      continue
    }
    let touches = a.dist(prev) < 1.0e-9 || b.dist(prev) < 1.0e-9
    let s = (lp - a).dot(dir)
    let len = a.dist(b)
    if s >= -tol && s <= len + tol {
      continue
    }
    let at = a + dir.scale(s)
    let e = at.dist(lp)
    let dist = e * 0.9
    if e < tol * 0.8 &&
      !touches &&
      (best is None || (best is Some(b) && dist < b.dist)) {
      let from = if s < 0.0 { a } else { b }
      best = Some({ kind: Extension, curve: c.id, at, dist, guide: (from, at), })
    }
  }
  best
}
