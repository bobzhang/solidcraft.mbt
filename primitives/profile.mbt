// Ported from crates/kernel-solidcore/src/build.rs (`revolved`, `canonical_revolve_axis`),
// crates/kernel-solidcore/src/smlib_sweeps.rs (`curve`, `revolution_curves`),
// solidcore/crates/cad-geom/src/{sketch,numbered}.rs, solidcore-kernel/src/curve/arc.rs and
// solidcore-ops/src/sweep.rs (`join_profile_arcs`): a region and an axis in its plane made
// ready to turn.

///|
extend Loop2 with @profile.Loop2Geom::{is_ccw, polyline}

///|
extend Region2 with @profile.Region2Geom::{area, centroid}

///|
extend Seg2 with @profile.Seg2Geom::{start, end, point_at}

///|
extend Vec2 with @geom.Vec2Geom::{cross, dist, dot, len, normalized}

///|
extend Plane with @geom.PlaneGeom::{normal, to_world, dir_to_world}

///|
using @values {type Loop2, type Region2, type Seg2, type Plane}

///|
/// How near the axis, mm, a corner between two lines goes onto it.
const AXIS_SNAP : Double = 1.0e-4

///|
/// How near the axis a point is on it once snapped.
const ON_AXIS : Double = 1.0e-9

///|
/// A segment as it is turned, with the numbers of the drawn segments under it.
priv struct Piece {
  seg : Seg2
  numbers : Array[Int32]
  loop_ : Int32
  /// It carries on the piece before it as one curve.
  joins : Bool
}

///|
/// A profile ready to turn by `angle` radians, more than 0, about the unit axis.
priv struct Turning {
  pieces : Array[Piece]
  base : Vec3
  axis : Vec3
  angle : Double
  /// The turn starts against the plane's normal, about which the outer loop runs
  /// counter-clockwise.
  against : Bool
}

///|
fn region_ok(r : Region2) -> Unit raise PrimitiveError {
  if r.area().abs() < 1.0e-9 {
    raise Invalid("profile has no area")
  }
  for l in r.loops() {
    if !l.segs.all(seg_ok) {
      raise Invalid("non-finite profile")
    }
  }
}

///|
/// A segment with finite, well-formed numbers.
fn seg_ok(s : Seg2) -> Bool {
  match s {
    Line(a~, b~) => a.is_finite() && b.is_finite()
    Arc(center~, radius~, start~, sweep~) =>
      center.is_finite() &&
      finite(radius) &&
      radius > 1.0e-9 &&
      finite(start) &&
      finite(sweep)
    Cubic(p0~, p1~, p2~, p3~) =>
      p0.is_finite() && p1.is_finite() && p2.is_finite() && p3.is_finite()
    Conic(a~, apex~, b~, w~) =>
      a.is_finite() &&
      apex.is_finite() &&
      b.is_finite() &&
      finite(w) &&
      w > 1.0e-9
    Bezier(p) =>
      p.length() >= 5 &&
      p.length() <= @values.MAX_BEZIER_DEGREE + 1 &&
      p.all(q => q.is_finite())
  }
}

///|
/// The unit axis a positive angle turns the region about towards the plane's normal.
pub fn canonical_revolve_axis(
  plane : Plane,
  region : Region2,
  axis_origin : Vec2,
  axis_dir : Vec2,
) -> Vec3 raise PrimitiveError {
  if !(axis_origin.is_finite() &&
    axis_dir.is_finite() &&
    plane.origin.is_finite() &&
    plane.x.is_finite() &&
    plane.y.is_finite()) {
    raise Invalid("non-finite revolve frame")
  }
  if (plane.x.dot(plane.x) - 1.0).abs() > 1.0e-8 ||
    (plane.y.dot(plane.y) - 1.0).abs() > 1.0e-8 ||
    plane.x.dot(plane.y).abs() > 1.0e-8 {
    raise Invalid("revolve frame is not orthonormal")
  }
  region_ok(region)
  guard axis_dir.normalized() is Some(direction) else {
    raise Invalid("revolve axis has no direction")
  }
  guard unit_length(plane.dir_to_world(direction)) is Some(axis) else {
    raise Invalid("revolve frame has no axis")
  }
  let origin = plane.to_world(axis_origin)
  let center = plane.to_world(region.centroid())
  let radial = center - origin - times(axis, (center - origin).dot(axis))
  if axis.cross(radial).dot(plane.normal()) < 0.0 {
    -axis
  } else {
    axis
  }
}

///|
/// `Vec3::normalized`.
fn unit_length(v : Vec3) -> Vec3? {
  let l = v.dot(v).sqrt()
  if l > 1.0e-9 && finite(l) {
    Some(over(v, l))
  } else {
    None
  }
}

///|
/// Where the line through `origin` along the unit `d` meets a circle.
fn line_meets_circle(
  origin : Vec2,
  d : Vec2,
  center : Vec2,
  radius : Double,
) -> (Vec2, Vec2)? {
  let to = center - origin
  let across = (d.x * to.y - d.y * to.x).abs()
  let foot = origin + d.scale(d.x * to.x + d.y * to.y)
  let gap = (radius - across) * (radius + across)
  if !(gap >= 0.0 && finite(gap)) {
    return None
  }
  let half = d.scale(gap.sqrt())
  Some((foot - half, foot + half))
}

///|
/// The segment with its start or its end moved to `q`.
fn with_end_at(s : Seg2, q : Vec2, start : Bool) -> Seg2 {
  let turn = (x : Double) => {
    let r = (x + PI) % TAU
    (if r < 0.0 { r + TAU } else { r }) - PI
  }
  match s {
    Line(a~, b~) => if start { Line(a=q, b~) } else { Line(a~, b=q) }
    Arc(center~, radius~, start=from, sweep~) => {
      let at = @det.atan2(q.y - center.y, q.x - center.x)
      if start {
        let by = turn(at - from)
        Arc(center~, radius~, start=from + by, sweep=sweep - by)
      } else {
        Arc(
          center~,
          radius~,
          start=from,
          sweep=sweep + turn(at - (from + sweep)),
        )
      }
    }
    Cubic(p0~, p1~, p2~, p3~) =>
      if start {
        Cubic(p0=q, p1~, p2~, p3~)
      } else {
        Cubic(p0~, p1~, p2~, p3=q)
      }
    Conic(a~, apex~, b~, w~) =>
      if start {
        Conic(a=q, apex~, b~, w~)
      } else {
        Conic(a~, apex~, b=q, w~)
      }
    Bezier(p) => {
      let n = p.length()
      Bezier(
        p.mapi((i, x) => {
          if i == (if start { 0 } else { n - 1 }) {
            q
          } else {
            x
          }
        }),
      )
    }
  }
}

///|
/// Whether the segment with its ends moved runs the other way or has shrunk to nothing.
fn turns_back(s : Seg2, moved : Seg2, tol : Double) -> Bool {
  if (s, moved) is (Arc(sweep=before, ..), Arc(radius~, sweep~, ..)) {
    return before * sweep <= 0.0 || (sweep * radius).abs() <= tol
  }
  let c = s.end() - s.start()
  let d = moved.end() - moved.start()
  c.dot(d) <= 0.0 || d.len() <= tol
}

///|
/// The closed loop with each end beside a curve that lies a hair past the axis moved onto it
/// (`loop_ends_onto_line`).
fn ends_onto_axis(segs : Array[Seg2], origin : Vec2, d : Vec2) -> Array[Seg2] {
  let across = (p : Vec2) => d.cross(p - origin)
  let mut side = 0.0
  for s in segs {
    for p in [s.start(), s.point_at(0.5)] {
      let a = across(p)
      if a.abs() > side.abs() {
        side = a
      }
    }
  }
  let sign = if side > 0.0 || 1.0 / side > 0.0 { 1.0 } else { -1.0 }
  let n = segs.length()
  let moves : Array[Vec2?] = segs.mapi((i, s) => {
    let t = segs[(i + 1) % n]
    let p = s.end()
    let past = -across(p) * sign
    if n < 2 ||
      (s, t) is (Line(..), Line(..)) ||
      !(past > 0.0 && past < AXIS_SNAP) {
      return None
    }
    let q = match (s, t) {
      (Arc(..), Arc(..)) => return None
      (Arc(center~, radius~, ..), _) | (_, Arc(center~, radius~, ..)) =>
        match line_meets_circle(origin, d, center, radius) {
          Some((a, b)) => if a.dist(p) <= b.dist(p) { a } else { b }
          None => return None
        }
      _ => origin + d.scale(d.dot(p - origin))
    }
    if q.dist(p) < AXIS_SNAP && t.start().dist(q) < AXIS_SNAP {
      Some(q)
    } else {
      None
    }
  })
  // each round takes at least one move back
  for ;; {
    let out = segs.mapi((k, s) => {
      let s = match moves[(k + n - 1) % n] {
        Some(q) => with_end_at(s, q, true)
        None => s
      }
      match moves[k] {
        Some(q) => with_end_at(s, q, false)
        None => s
      }
    })
    let mut kept = true
    for k, s in segs {
      let before = (k + n - 1) % n
      let moved = out[k]
      let off = (m : Vec2?, e : Vec2) => {
        m is Some(_) && across(e).abs() > ON_AXIS
      }
      if off(moves[before], moved.start()) ||
        off(moves[k], moved.end()) ||
        turns_back(s, moved, ON_AXIS) {
        for m in [before, k] {
          if moves[m] is Some(_) {
            moves[m] = None
            kept = false
          }
        }
      }
    }
    if kept {
      break out
    }
  }
}

///|
/// Each run of lines that `joins` says continue one another as one line
/// (`merged_lines`); a loop of nothing but one run stays as it is.
fn merged_lines(
  row : Array[Piece],
  joins : (Seg2, Seg2) -> Bool,
) -> Array[Piece] {
  let n = row.length()
  let joined = (i : Int32) => {
    let (s, t) = (row[(i + n - 1) % n].seg, row[i].seg)
    s is Line(..) && t is Line(..) && joins(s, t)
  }
  guard (0).until(n).find_first(i => !joined(i)) is Some(k) else { return row }
  let out : Array[Piece] = []
  for j in 0..<n {
    let i = (k + j) % n
    let p = row[i]
    if j > 0 &&
      joined(i) &&
      out.last() is Some({ seg: Line(a~, ..), numbers, loop_, .. }) {
      let numbers = numbers + p.numbers
      numbers.sort()
      numbers.dedup()
      let seg : Seg2 = Line(a~, b=p.seg.end())
      out[out.length() - 1] = { seg, numbers, loop_, joins: false, }
    } else {
      out.push(p)
    }
  }
  out
}

///|
/// The checks of a revolution and what it turns, region by region (`revolved`).
fn turning(
  plane : Plane,
  region : Region2,
  axis_origin : Vec2,
  axis_dir : Vec2,
  angle : Double,
  one_curve : (Seg2, Seg2) -> Bool,
) -> Turning raise PrimitiveError {
  let angle = build_parameter(angle, "angle")
  if angle.abs() < 1.0e-6 {
    raise Invalid("revolve angle is zero")
  }
  guard axis_dir.normalized() is Some(d) else {
    raise Invalid("revolve axis has no direction")
  }
  let base = plane.to_world(axis_origin)
  let axis = plane.dir_to_world(d)
  region_ok(region)
  let outer = ends_onto_axis(region.outer.segs, axis_origin, d)
  let loops = [outer]
  for h in region.holes {
    loops.push(h.segs)
  }
  let curved = []
  for l in loops {
    for s in l {
      if !(s is Line(..)) {
        curved.push(s.start())
        curved.push(s.end())
      }
    }
  }
  let snap = (p : Vec2) => {
    let along = (p - axis_origin).dot(d)
    let q = axis_origin + d.scale(along)
    let reach = if curved.iter().any(c => c.dist(p) < 1.0e-9) {
      1.0e-7
    } else {
      AXIS_SNAP
    }
    if p.dist(q) < reach {
      q
    } else {
      p
    }
  }
  let on_axis = (p : Vec2) => d.cross(p - axis_origin).abs() < ON_AXIS
  let axis_run = (s : Seg2, t : Seg2) => {
    let (a, b, c) = (s.start(), s.end(), t.end())
    on_axis(a) && on_axis(b) && on_axis(c) && (b - a).dot(c - b) > 0.0
  }
  let rows = loops.mapi((l, segs) => {
    let row = segs.mapi((i, s) => {
      let seg : Seg2 = match s {
        Line(a~, b~) => Line(a=snap(a), b=snap(b))
        s => s
      }
      ({ seg, numbers: [i], loop_: l, joins: false, } : Piece)
    })
    merged_lines(row, axis_run)
  })
  let across = (p : Vec2) => d.cross(p - axis_origin)
  let mut below = false
  let mut above = false
  let mut far = (0.0, region.centroid())
  let mut low = (0.0, axis_origin)
  let mut high = (0.0, axis_origin)
  for p in ({ segs: rows[0].map(p => p.seg), } : Loop2).polyline(1.0e-3) {
    let s = across(p)
    below = below || s < -1.0e-7
    above = above || s > 1.0e-7
    if s.abs() > far.0 {
      far = (s.abs(), p)
    }
    if s < low.0 {
      low = (s, p)
    }
    if s > high.0 {
      high = (s, p)
    }
  }
  if below && above {
    let across_dir : Vec2 = { x: -d.y, y: d.x, }
    let (lo, hi) = reach_across(rows[0], across_dir)
    let shift = across(@values.vec2_zero)
    let (lo, hi) = (lo + shift, hi + shift)
    if !(finite(lo) && finite(hi) && lo < 0.0 && hi > 0.0) {
      raise Invalid("the profile crosses the revolve axis")
    }
    let (past, near) = if -lo <= hi { (-lo, low.1) } else { (hi, high.1) }
    raise Invalid(crossing_words(past, near))
  }
  let c = plane.to_world(far.1)
  let radial = c - base - times(axis, (c - base).dot(axis))
  let against = angle < 0.0
  let angle = if axis.cross(radial).dot(plane.normal()) < 0.0 {
    -angle
  } else {
    angle
  }
  let pieces = []
  for l, row in rows {
    // the outer loop counter-clockwise, the holes clockwise
    let flip = ({ segs: row.map(p => p.seg), } : Loop2).is_ccw() == (l > 0)
    let row = if flip {
      row.rev().map(p => { ..p, seg: @geom.seg_reversed(p.seg), })
    } else {
      row
    }
    pieces.append(marked_runs(row, loops_drawn(region, l, flip), one_curve))
  }
  guard unit_length(axis) is Some(k) else { raise Invalid("revolve axis") }
  let (axis, angle) = if angle < 0.0 { (-k, -angle) } else { (k, angle) }
  { pieces, base, axis, angle: fmin(angle, TAU), against, }
}

///|
/// The segments of loop `l` of the region as drawn, turned back where the loop is.
fn loops_drawn(region : Region2, l : Int32, flip : Bool) -> Array[Seg2] {
  let segs = if l == 0 {
    region.outer.segs
  } else {
    region.holes.get(l - 1).map_or([], h => h.segs)
  }
  if flip {
    segs.map(s => @geom.seg_reversed(s))
  } else {
    segs
  }
}

///|
/// The degree of a free-form segment (`free_form_degree`).
fn free_form_degree(s : Seg2) -> Int32? {
  match s {
    Conic(..) => Some(2)
    Cubic(..) => Some(3)
    Bezier(p) => Some(p.length() - 1)
    Line(..) | Arc(..) => None
  }
}

///|
/// The loop started where a run of pieces of one curve does, each piece that carries on a run
/// marked. Whether two are one curve is asked of the segments as `drawn`: an end moved onto
/// the axis leaves a span the caller's curves don't hold.
fn marked_runs(
  row : Array[Piece],
  drawn : Array[Seg2],
  one_curve : (Seg2, Seg2) -> Bool,
) -> Array[Piece] {
  let seen = (p : Piece) => {
    guard p.numbers is [n] && drawn.get(n) is Some(s) else { return p.seg }
    s
  }
  let joins = (p : Piece, q : Piece) => {
    let (s, t) = (seen(p), seen(q))
    free_form_degree(s) is Some(d) &&
    free_form_degree(t) == Some(d) &&
    one_curve(s, t)
  }
  let n = row.length()
  let start = (0)
    .until(n)
    .find_first(i => !joins(row[(i + n - 1) % n], row[i]))
    .unwrap_or(0)
  let row = Array::makei(n, i => row[(start + i) % n])
  row.mapi((i, p) => { ..p, joins: i > 0 && joins(row[i - 1], p), })
}

///|
/// How far a loop reaches along a unit direction either way from the origin; free curves are
/// measured on fine chords.
fn reach_across(row : Array[Piece], dir : Vec2) -> (Double, Double) {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let add = (p : Vec2) => {
    let s = p.dot(dir)
    lo = fmin(lo, s)
    hi = fmax(hi, s)
  }
  for p in row {
    match p.seg {
      Line(a~, b~) => {
        add(a)
        add(b)
      }
      Arc(center~, radius~, start~, sweep~) => {
        add(p.seg.start())
        add(p.seg.end())
        let at = @det.atan2(dir.y, dir.x)
        for a in [at, at + PI] {
          // how far round the arc the extreme lies, in the way it turns
          let t = (a - start) * (if sweep < 0.0 { -1.0 } else { 1.0 }) % TAU
          let t = if t < 0.0 { t + TAU } else { t }
          if t <= sweep.abs() {
            add(center + dir.scale(if a == at { radius } else { -radius }))
          }
        }
      }
      s =>
        for q in @geom.seg_polyline(s, 1.0e-6) {
          add(q)
        }
    }
  }
  (lo, hi)
}

///|
/// `crossing_words` in millimetres.
fn crossing_words(past : Double, near : Vec2) -> String {
  let least = 1.0e-6
  let (under, shown) = if past < least { ("under ", least) } else { ("", past) }
  let show = (v : Double) => {
    trimmed(if v.abs() < least / 2.0 { 0.0 } else { v })
  }
  "the profile crosses the revolve axis: it reaches \{under}\{trimmed(shown)} mm past it, near (\{show(near.x)}, \{show(near.y)})"
}

///|
/// A segment as a curve in space (`curve`, `Ellipse::arc`).
fn seg_curve(
  plane : Plane,
  s : Seg2,
) -> (EdgeCurve, ArcOf?) raise PrimitiveError {
  match s {
    Line(a~, b~) => {
      let (a, b) = (plane.to_world(a), plane.to_world(b))
      guard dist(b, a) > 1.0e-9 && LineCurve::segment(a, b) is Some(line) else {
        raise Failed("SMLib revolve: the segment's ends are not proved apart")
      }
      (Straight(line), None)
    }
    Arc(center~, radius~, start~, sweep~) => {
      if !(sweep.abs() <= TAU * (1.0 + 1.0e-9)) {
        raise Invalid("an arc turns more than once")
      }
      let sweep = ({ lo: -TAU, hi: TAU, } : Span).clamp(sweep)
      guard unit_length(plane.x.cross(plane.y)) is Some(n) else {
        raise Invalid("profile plane")
      }
      let (axis, from) = if sweep >= 0.0 { (n, start) } else { (-n, -start) }
      let arc : ArcOf = {
        center: plane.to_world(center),
        axis,
        reference: plane.x,
        radius,
        start: from,
        end: from + sweep.abs(),
      }
      guard arc.ring() is Some(ring) else {
        raise Failed("SMLib revolve: radius or sweep out of range")
      }
      (Round(ring), Some(arc))
    }
    _ => raise Failed("SMLib revolve: a free-form segment without its curve")
  }
}

///|
/// `ArcDefinition`: angles in radians from the reference direction.
priv struct ArcOf {
  center : Vec3
  axis : Vec3
  reference : Vec3
  radius : Double
  start : Double
  end : Double
}

///|
fn ArcOf::ring(self : ArcOf) -> Ring? {
  let sweep = self.end - self.start
  guard self.radius > 1.0e-9 &&
    sweep > 1.0e-9 &&
    sweep <= TAU * (1.0 + 1.0e-12) &&
    self.start.abs() <= 1.0e6 &&
    Placement::about(self.center, self.axis, self.reference)
    is Some({ x, y, .. }) else {
    return None
  }
  let (cos, sin) = (@det.cos(self.start), @det.sin(self.start))
  let frame = Placement::new(
    self.center,
    x.scale(cos) + y.scale(sin),
    y.scale(cos) - x.scale(sin),
  )
  let whole = TAU - sweep <= BODY_TOL / self.radius
  let degrees = if whole { 360.0 } else { fmin(sweep * 180.0 / PI, 360.0) }
  Some(Ring::arc(frame, self.radius, { lo: 0.0, hi: degrees, }))
}

///|
/// `v` with six decimals, the trailing zeros off (`trimmed_mm`).
fn trimmed(v : Double) -> String {
  guard finite(v) && v.abs() < 1.0e15 else { return shown(v) }
  let a = v.abs()
  let whole = a.floor()
  let part = a - whole
  // the fraction's millionths exactly: a product of its top 26 bits and one of the rest
  let top = (part * 67108864.0).floor() / 67108864.0
  let (p, q) = (top * 1.0e6, (part - top) * 1.0e6)
  let k = p.floor()
  let over = p - k - 0.5
  let up = over > -q || (over == -q && k % 2.0 == 1.0)
  let mut millionths = k.to_int64() + (if up { 1L } else { 0L })
  let mut whole = whole.to_int64()
  if millionths >= 1000000L {
    millionths -= 1000000L
    whole += 1L
  }
  let digits = millionths.to_string().pad_start(6, '0')
  let digits = digits.trim_end(chars="0").to_owned()
  let sign = if v < 0.0 || (v == 0.0 && 1.0 / v < 0.0) { "-" } else { "" }
  if digits == "" {
    "\{sign}\{whole}"
  } else {
    "\{sign}\{whole}.\{digits}"
  }
}

///|
/// A curve of the profile with what it was drawn as; an arc keeps its definition.
priv struct Drawn {
  curve : EdgeCurve
  arc : ArcOf?
  loop_ : Int32
  segments : Array[Int32]
}

///|
fn ArcOf::point_at(self : ArcOf, t : Double) -> Vec3? {
  guard Placement::about(self.center, self.axis, self.reference)
    is Some({ x, y, .. }) else {
    return None
  }
  Some(
    self.center +
    times(x, self.radius * @det.cos(t)) +
    times(y, self.radius * @det.sin(t)),
  )
}

///|
/// A run of arcs of one circle, end to end, as the one arc they are (`join_arcs`); `None`
/// where they do not make one.
fn join_run(run : Array[Drawn]) -> Drawn? {
  guard run is [{ arc: Some(first), loop_, .. } as head, ..] &&
    run.last() is Some(tail) else {
    return None
  }
  let mut t = first.start
  let mut size = first.start.abs()
  for d in run {
    guard d.arc is Some(arc) else { return None }
    t += arc.end - arc.start
    size += (arc.end - arc.start).abs()
    guard first.point_at(t) is Some(p) && dist(p, d.curve.ends().1) <= BODY_TOL else {
      return None
    }
  }
  if t - first.start > TAU * (1.0 + 1.0e-12) {
    return None
  }
  let joined = { ..first, end: t, }
  let (s, e) = (head.curve.ends().0, tail.curve.ends().1)
  let n = run.length()
  // how far rounding alone can put the run's ends off the joined arc
  let slack = (angle : Double) => {
    let c = first.center
    let reach = @geom.max_dimension(c) + 2.0 * first.radius
    (
      2.0 * gamma(4) * reach +
      2.0 * gamma(3) * first.radius +
      64.0 * first.radius * gamma(6) +
      first.radius * angle
    ) *
    (1.0 + gamma(2)) +
    gamma(4) * reach
  }
  guard joined.point_at(joined.start) is Some(ps) &&
    joined.point_at(joined.end) is Some(pe) else {
    return None
  }
  let joined = if dist(ps, s) > slack(0.0) ||
    dist(pe, e) > slack(gamma(n + 1) * size) {
    joined.through_ends(s, e).unwrap_or(joined)
  } else {
    joined
  }
  guard joined.ring() is Some(ring) else { return None }
  let segments = []
  for d in run {
    segments.append(d.segments)
  }
  segments.sort()
  segments.dedup()
  Some({ curve: Round(ring), arc: Some(joined), loop_, segments, })
}

///|
/// The arc moved to run from `s` to `e`, its axis and reference kept.
fn ArcOf::through_ends(self : ArcOf, s : Vec3, e : Vec3) -> ArcOf? {
  let chord = e - s
  let length = @geom.vector_length(chord)
  if !(length > BODY_TOL) {
    return None
  }
  let along = chord.scale(1.0 / length)
  let middle = s + chord.scale(0.5)
  let center = self.center + times(along, (middle - self.center).dot(along))
  let radius = @geom.vector_length(s - center)
  guard Placement::about(self.center, self.axis, self.reference)
    is Some({ x, y, .. }) else {
    return None
  }
  let angle = (p : Vec3) => @det.atan2((p - center).dot(y), (p - center).dot(x))
  let start = angle(s)
  let want = self.end - self.start
  let mut sweep = angle(e) - start
  while sweep - want > PI {
    sweep -= TAU
  }
  while want - sweep > PI {
    sweep += TAU
  }
  if !(finite(radius) && sweep > 0.0 && sweep <= TAU) ||
    dist(center, self.center) + (radius - self.radius).abs() > BODY_TOL {
    return None
  }
  Some({ ..self, center, radius, start, end: start + sweep, })
}

///|
/// The profile with each run of arcs of one circle made one arc, also across a loop's start
/// (`join_profile_arcs`).
fn join_profile_arcs(profile : Array[Drawn]) -> Array[Drawn] {
  let meets = (i : Int32, j : Int32) => {
    dist(profile[i].curve.ends().1, profile[j].curve.ends().0) <= BODY_TOL
  }
  let joins = (i : Int32, j : Int32) => {
    (profile[i].arc, profile[j].arc) is (Some(a), Some(b)) &&
    a.center == b.center &&
    a.axis == b.axis &&
    a.reference == b.reference &&
    a.radius == b.radius &&
    meets(i, j)
  }
  let out = []
  let mut first = 0
  while first < profile.length() {
    let mut last = first
    while last + 1 < profile.length() &&
          !meets(last, first) &&
          meets(last, last + 1) {
      last += 1
    }
    let len = last - first + 1
    let at = (i : Int32) => first + i % len
    let mut begin = 0
    if len > 1 && meets(last, first) {
      while begin < len && joins(at(begin + len - 1), at(begin)) {
        begin += 1
      }
      if begin == len {
        begin = 0
      }
    }
    let row = []
    let mut merged = false
    let mut used = 0
    while used < len {
      let mut count = 1
      while used + count < len &&
            joins(at(begin + used + count - 1), at(begin + used + count)) {
        count += 1
      }
      let run = Array::makei(count, j => profile[at(begin + used + j)])
      match (if count > 1 { join_run(run) } else { None }) {
        Some(one) => {
          row.push(one)
          merged = true
        }
        None => row.append(run)
      }
      used += count
    }
    if merged {
      out.append(row)
    } else {
      for i in first..<=last {
        out.push(profile[i])
      }
    }
    first = last + 1
  }
  out
}

///|
/// Turns a region about an axis in its plane, given by a point and a direction of the sketch,
/// by `angle` radians from `start`: a positive angle turns the profile the way the plane's
/// normal points. A whole turn has no caps. Pieces of one circle that follow one another make
/// one face unless `join_arcs` is off, and so do free-form segments of one degree that
/// `one_curve` says are pieces of one curve; by default no two are.
///
/// `Segment(loop_~, segments~)` numbers the outer loop 0 and the holes from 1, and each loop's
/// segments as the region lists them.
pub fn revolve_region(
  plane : Plane,
  region : Region2,
  axis_origin : Vec2,
  axis_dir : Vec2,
  angle : Double,
  start~ : Double = 0.0,
  join_arcs~ : Bool = true,
  one_curve~ : (Seg2, Seg2) -> Bool = (_, _) => false,
  own_sides~ : Bool = false,
) -> Solid raise PrimitiveError {
  let { pieces, base, axis, angle, against, } = turning(
    plane, region, axis_origin, axis_dir, angle, one_curve,
  )
  let drawn = drawn_curves(plane, pieces)
  let drawn = if join_arcs { join_profile_arcs(drawn) } else { drawn }
  let profile = drawn.map(d => {
    (d.curve, Segment(loop_=d.loop_, segments=d.segments))
  })
  if !coord_ok(base) {
    raise Invalid("revolve axis is out of range")
  }
  guard @geom.vector_unit(axis) is Some(axis) else {
    raise Invalid("revolve axis")
  }
  for d in drawn {
    if d.curve is Free(c) && c.touches_axis(base, axis) {
      raise Unsupported(
        "a spline that touches the revolve axis between its ends",
      )
    }
  }
  let degrees = fmin(angle * 180.0 / PI, 360.0)
  let made = if degrees >= 359.99999 {
    turn_whole(profile, base, axis, against, own_sides)
  } else {
    let loops : Array[Array[(EdgeCurve, FaceOrigin)]] = []
    for i, d in drawn {
      let origin : FaceOrigin = Segment(loop_=d.loop_, segments=d.segments)
      let items = d.curve.cut_on_axis(base, axis).map(c => (c, origin))
      if i > 0 && drawn[i - 1].loop_ == d.loop_ && loops.last() is Some(row) {
        row.append(items)
      } else {
        loops.push(items)
      }
    }
    turn_partly(loops, base, axis, degrees, against, own_sides)
  }
  guard made is Some(solid) else {
    raise Failed("SMLib revolve: the profile makes no solid here")
  }
  if start.abs() < 1.0e-12 {
    return solid
  }
  let turn = canonical_revolve_axis(plane, region, axis_origin, axis_dir)
  transform(solid, motion(vec_zero, base, turn, start))
}

///|
/// The largest coordinate and radius of a profile, mm.
const MAX_COORD : Double = 1.0e9

///|
fn coord_ok(p : Vec3) -> Bool {
  finite_vec(p) && @geom.max_dimension(p) <= MAX_COORD
}
