// Ported from crates/kernel-solidcore/src/smlib_sweeps.rs (`sweep_controlled`,
// `cornered_controlled` of a profile that only moves, `straight_axis`, `circle_on_axis`,
// `at_path_start`, `path_samples`, `path_turn`, `path_starts_in`, `smooth_runs`),
// sweep_path.rs (`controlled_stations`, `railed_stations`, `rail_crossing`, `rail_frame`,
// `frames`, `frames_toward`, `crossing_check`, `closing_offset`), solidcore-ops/src/sweep.rs
// (`sweep_stations`) and crates/kernel-api/src/sweep.rs (`SweepOptions`): sweeps whose profile
// keeps its direction, twists, changes its size or follows guide rails.

///|
/// How a swept profile turns along its path.
pub(all) enum Orientation {
  /// With the path.
  Perpendicular
  /// Not at all: it only moves.
  Parallel
  /// With the path, its turn about it kept by this direction.
  Direction(@values.Vec3)
}

///|
/// What a sweep does besides following its path.
pub(all) struct SweepControl {
  orientation : Orientation
  /// The twist over the path's length, in radians, right-handed about the way along.
  twist : Double
  /// The profile's size at the end.
  scale : Double
  /// One or two guide rails, polylines from their ends nearest the path's start.
  rails : Array[Array[@values.Vec3]]
  fit : RailFit
}

///|
pub fn SweepControl::default() -> SweepControl {
  { orientation: Perpendicular, twist: 0.0, scale: 1.0, rails: [], fit: Scale, }
}

///|
/// Refuses options out of range.
fn SweepControl::check(self : SweepControl) -> Unit raise LoftError {
  if !(self.twist.is_finite() && self.twist.abs() <= 4.0 * TAU) {
    raise Invalid("the sweep twist must be within four turns (1440 deg)")
  }
  if !(self.scale >= 0.01 && self.scale <= 100.0) {
    raise Invalid("the sweep end scale must be between 0.01 and 100")
  }
  if self.orientation is Direction(d) &&
    !(d.is_finite() && d.len() > 1.0e-9 && d.len() < 1.0e9) {
    raise Invalid(
      "the sweep orientation direction must be a finite, non-zero vector",
    )
  }
  if self.rails.is_empty() {
    return
  }
  if self.rails.length() > 2 {
    raise Invalid("a sweep takes one or two guide rails")
  }
  for rail in self.rails {
    let whole = rail.length() >= 2 &&
      rail.length() <= 100000 &&
      rail
      .iter()
      .all(p => {
        p.is_finite() &&
        p.x.abs() < 1.0e9 &&
        p.y.abs() < 1.0e9 &&
        p.z.abs() < 1.0e9
      })
    if !whole || !rail.iter().any(p => distance(p, rail[0]) > 1.0e-9) {
      raise Invalid(
        "a guide rail needs 2…100000 finite points along its length",
      )
    }
  }
  if !(self.orientation is Perpendicular) ||
    self.twist != 0.0 ||
    self.scale != 1.0 {
    raise Invalid(
      "guide rails set the profile's turn and size along the path: leave the orientation, twist and end scale at their defaults",
    )
  }
}

///|
/// An affine map: a point goes to its image by the columns `m`, moved by `t`.
priv struct Carry {
  m : (@values.Vec3, @values.Vec3, @values.Vec3)
  t : @values.Vec3
}

///|
fn Carry::still() -> Carry {
  {
    m: (v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), v3(0.0, 0.0, 1.0)),
    t: v3(0.0, 0.0, 0.0),
  }
}

///|
fn Carry::vector(self : Carry, v : @values.Vec3) -> @values.Vec3 {
  self.m.0.scale(v.x) + self.m.1.scale(v.y) + self.m.2.scale(v.z)
}

///|
fn Carry::point(self : Carry, p : @values.Vec3) -> @values.Vec3 {
  self.vector(p) + self.t
}

///|
/// `self` after `b`.
fn Carry::after(self : Carry, b : Carry) -> Carry {
  {
    m: (self.vector(b.m.0), self.vector(b.m.1), self.vector(b.m.2)),
    t: self.point(b.t),
  }
}

///|
fn Carry::curve(self : Carry, c : SectionCurve) -> SectionCurve {
  {
    ..c,
    points: c.points.map(h => {
      let p = self.vector(v3(h.x, h.y, h.z)) + self.t.scale(h.w)
      hp(p.x, p.y, p.z, h.w)
    }),
  }
}

///|
/// A profile's loops as curves in space, each with its segment's number: the outer loop as it
/// is given, the holes run the other way round.
fn profile_runs(
  plane : @values.Plane,
  region : @values.Region2,
) -> Array[Array[Run]] raise LoftError {
  let way = loop_area(region.outer.segs) >= 0.0
  let out : Array[Array[Run]] = []
  for l, given in [region.outer, ..region.holes] {
    let row : Array[Run] = []
    let back = l > 0 && (loop_area(given.segs) >= 0.0) == way
    let n = given.segs.length()
    for i in 0..<n {
      let k = if back { n - 1 - i } else { i }
      let s = if back { seg_reversed(given.segs[k]) } else { given.segs[k] }
      row.push({ curve: segment_curve(plane, s, false), numbers: [k], })
    }
    out.push(row)
  }
  out
}

///|
/// The profile carried by `carry`.
fn section_at(
  runs : Array[Array[Run]],
  plane : @values.Plane,
  carry : Carry,
) -> Section {
  {
    origin: carry.point(plane.origin),
    normal: carry.vector(plane.x).cross(carry.vector(plane.y)),
    loops: runs.map(l => l.map(r => { ..r, curve: carry.curve(r.curve), })),
  }
}

///|
/// A solid's origins for one profile carried along: the walls' segments in the first section.
fn carried_part(solid : Solid) -> Part {
  {
    brep: solid.brep,
    origins: solid.origins.map(o => {
      match o {
        Side(loop_~, segments=[own, ..]) => Side(loop_~, segments=[own])
        o => o
      }
    }),
  }
}

///|
/// The path's pieces in runs along which its direction carries on, within a thousandth of a
/// radian (`smooth_runs`).
fn smooth_runs(
  path : Array[@geom.PathSpan],
) -> Array[Array[@geom.PathSpan]] raise LoftError {
  let out : Array[Array[@geom.PathSpan]] = []
  let mut before : @values.Vec3? = None
  for s in path {
    guard s.tangents() is Some((a, b)) &&
      unit3(a) is Some(a) &&
      unit3(b) is Some(b) else {
      raise Invalid("a path segment has no direction")
    }
    if before is Some(t) && t.dot(a) >= @det.cos(1.0e-3) {
      at(out, out.length() - 1).push(s)
    } else {
      out.push([s])
    }
    before = Some(b)
  }
  out
}

///|
/// The profile of `plane` moved to where the path starts, from where the path crosses its plane
/// nearest the profile or, if it never does, from the path's point nearest it.
fn moved_to_start(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@geom.PathSpan],
) -> @values.Plane raise LoftError {
  let start = at(path, 0).start()
  guard unit3(plane.normal()) is Some(n) else { raise Invalid("sweep frame") }
  let height = (q : @values.Vec3) => (q - plane.origin).dot(n)
  let mut total = 0.0
  for s in path {
    total = total + s.length().unwrap_or(@double.not_a_number)
  }
  if !(total > 0.0 && total.is_finite()) ||
    height(start).abs() <= fmax(total * 1.0e-9, 1.0e-9) {
    return plane
  }
  let mut centre = v3(0.0, 0.0, 0.0)
  let mut count = 0
  for l in [region.outer, ..region.holes] {
    for s in l.segs {
      centre = centre + plane.to_world(seg_point(s, 0.5))
      count = count + 1
    }
  }
  let centre = centre.scale(1.0 / count.to_double())
  let samples = CROSSING_SAMPLES.to_double()
  let mut best : @values.Vec3? = None
  let near = (q : @values.Vec3) => {
    if best is Some(b) && !(distance(q, centre) < distance(b, centre)) {
      return
    }
    best = Some(q)
  }
  for s in path {
    let on = (f : Double) => s.along(f).map(x => x.0)
    for i in 0..<CROSSING_SAMPLES {
      let mut lo = i.to_double() / samples
      let mut hi = (i + 1).to_double() / samples
      guard on(lo) is Some(a) && on(hi) is Some(b) else { continue }
      let (a, b) = (height(a), height(b))
      if a * b > 0.0 || (a == 0.0 && i > 0) {
        continue
      }
      for _ in 0..<60 {
        let mid = 0.5 * (lo + hi)
        guard on(mid) is Some(q) else { break }
        if (height(q) < 0.0) == (a < b) {
          lo = mid
        } else {
          hi = mid
        }
      }
      if on(0.5 * (lo + hi)) is Some(q) {
        near(q)
      }
    }
  }
  guard best is Some(q) else {
    raise Unsupported("a profile kept parallel that its path never crosses")
  }
  { ..plane, origin: plane.origin + (start - q), }
}

///|
/// Refuses a path that a profile kept as drawn would lie along: it has to cross the profile's
/// plane by 5 degrees or more, the same way all along.
fn refuse_lying_along(
  plane : @values.Plane,
  path : Array[@geom.PathSpan],
) -> Unit raise LoftError {
  guard unit3(plane.normal()) is Some(n) else { raise Invalid("sweep frame") }
  let mut axis : @values.Vec3? = None
  for s in path {
    for i in 0..<=CROSSING_SAMPLES {
      guard s.along(i.to_double() / CROSSING_SAMPLES.to_double())
        is Some((_, t)) else {
        raise Invalid("a path segment has no direction")
      }
      let out = match axis {
        Some(a) => a
        None => {
          let a = if n.dot(t) < 0.0 { n.scale(-1.0) } else { n }
          axis = Some(a)
          a
        }
      }
      if !(t.dot(out) >= @det.sin(5.0 * PI / 180.0)) {
        raise Invalid(
          "kept parallel, the profile would lie along the sweep path: the path must keep crossing the profile's plane (by 5 deg or more)",
        )
      }
    }
  }
}

///|
/// The curves a profile that only moves goes along, each with whether it starts at a corner of the path:
/// its lines and arcs, and the splines that run on smoothly as one; and which of them are of a smooth run of
/// several.
fn moving_pieces(
  path : Array[@geom.PathSpan],
) -> (Array[(SectionCurve, Bool)], Array[Bool]) raise LoftError {
  let pieces : Array[(SectionCurve, Bool)] = []
  let free : Array[Bool] = []
  for run in smooth_runs(path) {
    let had = pieces.length()
    let mut corner = had > 0
    let bent : Array[SectionCurve] = []
    let flush = () => {
      if !bent.is_empty() {
        pieces.push((joined_loop(bent), corner))
        corner = false
        bent.clear()
      }
    }
    for s in run {
      let c = span_curve(s)
      if s is (Line(..) | Arc(..)) ||
        as_drawn(s) is Some({ seg: Line(..) | Arc(..), .. }) {
        flush()
        pieces.push((c, corner))
        corner = false
      } else {
        bent.push(c)
      }
    }
    flush()
    // the walls of a run of several pieces are a skin's in the original, flat or not
    let several = pieces.length() - had > 1
    while free.length() < pieces.length() {
      free.push(several)
    }
  }
  (pieces, free)
}

///|
/// The profile moved along `path` as it is drawn. Every wall is the sum of a side of the profile
/// and a piece of the path, exactly; splines that run on smoothly are one piece. The profile's
/// planes stay parallel and the path crosses them one way, so nothing meets itself.
fn moved_along(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@geom.PathSpan],
  from~ : Carry = Carry::still(),
) -> Solid raise LoftError {
  let drawn = profile_runs(plane, region)
  let runs = drawn.map(l => l.map(r => { ..r, curve: from.curve(r.curve), }))
  let start = at(path, 0).start()
  let (pieces, free) = moving_pieces(path)
  let parts : Array[Part] = []
  for piece in pieces {
    let c = piece.0
    let skins = runs.map(l => {
      let across = joined_runs(l)
      let rows = c.points.map(h => {
        let by = v3(h.x, h.y, h.z) - start.scale(h.w)
        across.points.map(p => {
          hp(
            h.w * p.x + p.w * by.x,
            h.w * p.y + p.w * by.y,
            h.w * p.z + p.w * by.z,
            h.w * p.w,
          )
        })
      })
      let skin : Skin = {
        u_degree: c.degree,
        v_degree: across.degree,
        u_knots: c.knots.map(u => u / at(c.knots, c.knots.length() - 1)),
        v_knots: across.knots,
        rows,
      }
      skin
    })
    let to = (p : @values.Vec3) => {
      section_at(drawn, plane, { ..from, t: from.t + (p - start), })
    }
    parts.push(
      carried_part(assembled([to(c.first()), to(c.last())], skins, true)),
    )
  }
  let solid = sewn(parts, false, pieces.map(p => p.1), free~)
  let end = at(path, path.length() - 1).end()
  let mut size = loop_area(region.outer.segs).abs()
  for h in region.holes {
    size = size - loop_area(h.segs).abs()
  }
  let area = from.vector(plane.x).cross(from.vector(plane.y)).scale(size)
  check_volume(solid, area.dot(end - start).abs(), 1.0e-9)
  solid
}

///|
fn check_volume(
  solid : Solid,
  due : Double,
  share : Double,
) -> Unit raise LoftError {
  let m = @tess.measure(solid.brep) catch {
    e => raise Failed("the result can't be measured: \{e}")
  }
  guard (m.volume - due).abs() <= share * due else {
    raise Failed("a sweep of volume \{m.volume} where \{due} is due")
  }
}

///|
/// How far the direction of travel turns along a piece of a path (`path_turn`).
fn turn_along(s : @geom.PathSpan) -> Double {
  match s {
    Line(..) => 0.0
    Arc(angle~, ..) => angle.abs()
    _ => {
      let points = [s.start(), ..s.points_after_start(1.0e-3)]
      let mut sum = 0.0
      for i in 2..<points.length() {
        if unit3(points[i - 1] - points[i - 2]) is Some(u) &&
          unit3(points[i] - points[i - 1]) is Some(v) {
          sum = sum + @det.atan2(u.cross(v).len(), u.dot(v))
        }
      }
      sum
    }
  }
}

///|
/// `n + 1` points evenly spaced along the path and the unit directions there (`path_samples`).
fn path_samples(
  path : Array[@geom.PathSpan],
  n : Int32,
) -> (Array[@values.Vec3], Array[@values.Vec3]) raise LoftError {
  let lengths = path.map(s => s.length().unwrap_or(@double.not_a_number))
  let total = sum_of(lengths)
  if !(total > 1.0e-9 && total.is_finite()) {
    raise Invalid("the sweep path has no length")
  }
  let points : Array[@values.Vec3] = []
  let ways : Array[@values.Vec3] = []
  let mut k = 0
  let mut before = 0.0
  for i in 0..<=n {
    let here = total * i.to_double() / n.to_double()
    while k + 1 < path.length() && before + lengths[k] < here {
      before = before + lengths[k]
      k = k + 1
    }
    let f = if lengths[k] > 0.0 {
      clamp((here - before) / lengths[k], 0.0, 1.0)
    } else {
      0.0
    }
    guard path[k].along(f) is Some((p, t)) && unit3(t) is Some(t) else {
      raise Invalid("a path segment has no direction")
    }
    points.push(p)
    ways.push(t)
  }
  (points, ways)
}

///|
type Triad = (@values.Vec3, @values.Vec3, @values.Vec3)

///|
/// Frames that turn about the path no more than it makes them (double reflection).
fn least_turning(
  points : Array[@values.Vec3],
  ways : Array[@values.Vec3],
) -> Array[Triad] raise LoftError {
  let back = LoftError::Invalid("the sweep path doubles back")
  let t0 = at(ways, 0)
  let helper = if t0.x.abs() < 0.9 {
    v3(1.0, 0.0, 0.0)
  } else {
    v3(0.0, 1.0, 0.0)
  }
  guard unit3(t0.cross(helper)) is Some(first) else { raise back }
  let mut r = first
  let out : Array[Triad] = [(t0, r, t0.cross(r))]
  for i in 1..<points.length() {
    let (ti, tn) = (ways[i - 1], ways[i])
    let v1 = points[i] - points[i - 1]
    let c1 = v1.dot(v1)
    let (rl, tl) = if c1 > 1.0e-24 {
      (r - v1.scale(2.0 / c1 * v1.dot(r)), ti - v1.scale(2.0 / c1 * v1.dot(ti)))
    } else {
      (r, ti)
    }
    let v2 = tn - tl
    let c2 = v2.dot(v2)
    let turned = if c2 > 1.0e-24 {
      rl - v2.scale(2.0 / c2 * v2.dot(rl))
    } else {
      rl
    }
    guard unit3(turned - tn.scale(turned.dot(tn))) is Some(next) else {
      raise back
    }
    r = next
    out.push((tn, r, tn.cross(r)))
  }
  out
}

///|
/// Frames square to the path whose turn about it keeps `d`'s projection.
fn frames_toward(
  ways : Array[@values.Vec3],
  d : @values.Vec3,
) -> Array[Triad] raise LoftError {
  guard unit3(d) is Some(d) else {
    raise Invalid("the sweep orientation direction has no length")
  }
  ways.map(t => {
    let across = d - t.scale(t.dot(d))
    guard across.len() >= 1.0e-3 && unit3(across) is Some(r) else {
      raise LoftError::Invalid(
        "the sweep path runs along the orientation direction",
      )
    }
    (t, r, t.cross(r))
  })
}

///|
/// The maps that place a profile, drawn where the run starts, at the points along it.
fn SweepControl::stations(
  self : SweepControl,
  points : Array[@values.Vec3],
  ways : Array[@values.Vec3],
) -> Array[Carry] raise LoftError {
  if !self.rails.is_empty() {
    return self.railed(points, ways)
  }
  let start = at(points, 0)
  let axis = at(ways, 0)
  let frames : Array[Triad] = match self.orientation {
    Perpendicular => least_turning(points, ways)
    Parallel =>
      points.map(_ => (v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), v3(0.0, 0.0, 1.0)))
    Direction(d) => frames_toward(ways, d)
  }
  let (a, b, c) = at(frames, 0)
  let run = [0.0]
  for i in 1..<points.length() {
    run.push(run[i - 1] + distance(points[i - 1], points[i]))
  }
  let total = run[run.length() - 1]
  if !(total > 1.0e-12) {
    raise Invalid("the sweep path has no length")
  }
  frames.mapi((i, f) => {
    let u = run[i] / total
    let (sin, cos) = (@det.sin(self.twist * u), @det.cos(self.twist * u))
    let k = 1.0 + (self.scale - 1.0) * u
    let column = (e : @values.Vec3) => {
      let along = axis.scale(e.dot(axis))
      let r = (e - along).scale(k)
      let v = along + r.scale(cos) + axis.cross(r).scale(sin)
      f.0.scale(a.dot(v)) + f.1.scale(b.dot(v)) + f.2.scale(c.dot(v))
    }
    let turn : Carry = {
      m: (
        column(v3(1.0, 0.0, 0.0)),
        column(v3(0.0, 1.0, 0.0)),
        column(v3(0.0, 0.0, 1.0)),
      ),
      t: v3(0.0, 0.0, 0.0),
    }
    { ..turn, t: points[i] - turn.vector(start), }
  })
}

///|
/// Where a rail crosses the plane through `p` square to `t`, at or after `from`.
fn rail_meets(
  rail : Array[@values.Vec3],
  p : @values.Vec3,
  t : @values.Vec3,
  from : (Int32, Double),
  tol : Double,
) -> (@values.Vec3, (Int32, Double))? {
  let height = (q : @values.Vec3) => (q - p).dot(t)
  let (k0, u0) = from
  if k0 == 0 && u0 == 0.0 && height(rail[0]).abs() <= tol {
    return Some((rail[0], (0, 0.0)))
  }
  for k in k0..<(rail.length() - 1) {
    let base = if k == k0 { u0 } else { 0.0 }
    let b = rail[k + 1]
    let a = if k == k0 { rail[k] + (b - rail[k]).scale(u0) } else { rail[k] }
    let (fa, fb) = (height(a), height(b))
    if fa == 0.0 && (k != k0 || u0 == 0.0) {
      return Some((a, (k, base)))
    }
    if (fa < 0.0) != (fb < 0.0) || fb == 0.0 {
      let s = fa / (fa - fb)
      return Some((a + (b - a).scale(s), (k, base + (1.0 - base) * s)))
    }
  }
  let last = rail[rail.length() - 1]
  if height(last).abs() <= tol {
    Some((last, (fmax((rail.length() - 2).to_double(), 0.0).to_int(), 1.0)))
  } else {
    None
  }
}

///|
/// `x` with `places` decimals, rounded.
fn fixed(x : Double, places : Int32) -> String {
  let mut scale = 1.0
  for _ in 0..<places {
    scale = scale * 10.0
  }
  let r = (x.abs() * scale).round()
  if !(r < 9.0e15) {
    return x.to_string()
  }
  let whole = (r / scale).floor()
  let rest = (r - whole * scale).to_int().to_string()
  let sign = if x < 0.0 { "-" } else { "" }
  let zeros = "0".repeat(places - rest.length())
  "\{sign}\{whole.to_int64()}.\{zeros}\{rest}"
}

///|
fn near_text(p : @values.Vec3) -> String {
  "(\{fixed(p.x, 3)}, \{fixed(p.y, 3)}, \{fixed(p.z, 3)})"
}

///|
/// The refusal of a rail that does not reach the plane of station `i` (`rail_falls_short`).
fn falls_short(
  rail : Array[@values.Vec3],
  points : Array[@values.Vec3],
  ways : Array[@values.Vec3],
  i : Int32,
) -> LoftError {
  let end = rail[rail.length() - 1]
  let (total, stop, reached) = @geom.polyline_stop_between(points, ways, i, end)
  let tail = "the rail has to run the whole length of the path"
  let percent = (s : Double) => {
    fixed(
      if total > 0.0 {
        clamp(100.0 * s / total, 0.0, 99.9)
      } else {
        0.0
      },
      1,
    )
  }
  match stop {
    Some(s) => {
      let short = fixed(total - s, 3)
        .trim_end(chars="0")
        .trim_end(chars=".")
        .to_owned()
      let short = if short == "0" { "less than 0.001" } else { short }
      Invalid(
        "a guide rail stops \{short} mm short of the path's end (it reaches the path's plane \{percent(s)}% of the way along it): \{tail}",
      )
    }
    None =>
      Invalid(
        "a guide rail reaches the path's plane only \{percent(reached)}% of the way along it: \{tail}",
      )
  }
}

///|
/// The maps guide rails make: each section square to the path, turned about it to follow the
/// rail (or the line between two) and sized by how far that is.
fn SweepControl::railed(
  self : SweepControl,
  points : Array[@values.Vec3],
  ways : Array[@values.Vec3],
) -> Array[Carry] raise LoftError {
  let rails : Array[Array[@values.Vec3]] = []
  for r in self.rails {
    rails.push(cleaned(r))
  }
  let mut length = 0.0
  for i in 1..<points.length() {
    length = length + distance(points[i - 1], points[i])
  }
  let tol = fmax(1.0e-3, 1.0e-6 * length)
  let cursors = Array::make(rails.length(), (0, 0.0))
  let across : Array[(@values.Vec3, @values.Vec3)] = []
  for i, p in points {
    let t = ways[i]
    let hits : Array[@values.Vec3] = []
    for r, rail in rails {
      guard rail_meets(rail, p, t, cursors[r], tol) is Some((q, there)) else {
        raise falls_short(rail, points, ways, i)
      }
      cursors[r] = there
      hits.push(q)
    }
    let (anchor, v) = match hits {
      [r] => (p, r - p)
      [a, b] => (a, b - a)
      _ => raise Invalid("a sweep takes one or two guide rails")
    }
    across.push((anchor, v - t.scale(v.dot(t))))
  }
  let near = (d : @values.Vec3) => d.len() <= 1.0e-6 * (1.0 + length)
  let (a0, d0) = at(across, 0)
  let t0 = at(ways, 0)
  if near(d0) {
    raise Invalid(
      if rails.length() == 1 {
        "the guide rail starts on the path: it has to start away from the path, at the point of the profile it guides"
      } else {
        "the two guide rails start at the same point"
      },
    )
  }
  guard unit3(d0) is Some(u0) else { raise Invalid("guide rail") }
  let out : Array[Carry] = []
  for i, x in across {
    let (anchor, d) = x
    if near(d) {
      raise Invalid(
        if rails.length() == 1 {
          "the guide rail meets the path near \{near_text(anchor)}: the profile would shrink to nothing"
        } else {
          "the guide rails meet near \{near_text(anchor)}: the profile would shrink to nothing"
        },
      )
    }
    guard unit3(d) is Some(u) else { raise Invalid("guide rail") }
    let t = ways[i]
    let k = d.len() / d0.len()
    let other = if self.fit is Stretch { 1.0 } else { k }
    let (w0, w1) = (t0.cross(u0), t.cross(u))
    let column = (v : @values.Vec3) => {
      t.scale(v.dot(t0)) + u.scale(k * v.dot(u0)) + w1.scale(other * v.dot(w0))
    }
    let turn : Carry = {
      m: (
        column(v3(1.0, 0.0, 0.0)),
        column(v3(0.0, 1.0, 0.0)),
        column(v3(0.0, 0.0, 1.0)),
      ),
      t: v3(0.0, 0.0, 0.0),
    }
    out.push({ ..turn, t: anchor - turn.vector(a0), })
  }
  out
}

///|
const MIN_STATIONS : Int32 = 16

///|
const MAX_STATIONS : Int32 = 2048

///|
/// Refuses sections two of which may cut each other: each within a circle of its plane about
/// the path, the two circles both reaching the line their planes share.
fn refuse_cutting_sections(
  sections : Array[Section],
  points : Array[@values.Vec3],
  closed : Bool,
) -> Unit raise LoftError {
  let n = sections.length()
  let discs : Array[(@values.Vec3, @values.Vec3, Double)] = []
  for i, s in sections {
    guard unit3(s.normal) is Some(normal) else {
      raise Invalid("the sweep's end section is degenerate")
    }
    let mut reach = 0.0
    for r in at(s.loops, 0) {
      for h in r.curve.points {
        reach = fmax(reach, distance(h_point(h), points[i]))
      }
    }
    // the sections between two are no larger by more than this
    discs.push((points[i], normal, reach * 1.01 + 2.0 * BODY_TOL))
  }
  for i in 0..<n {
    let (p, a, r) = discs[i]
    for j in (i + 1)..<n {
      if closed && i == 0 && j == n - 1 {
        continue
      }
      let (q, b, s) = discs[j]
      let way = p - q
      if way.len() > r + s {
        continue
      }
      let across = a.cross(b)
      let sine = across.len()
      let apart = if sine <= 1.0e-9 {
        // parallel planes: apart, or one
        if way.dot(a).abs() > BODY_TOL {
          continue
        }
        true
      } else {
        // from each middle to the other plane, along its own
        way.dot(b).abs() / sine <= r && way.dot(a).abs() / sine <= s
      }
      if apart {
        raise Unsupported(
          "a sweep whose profile may meet itself in a bend or where its path comes back",
        )
      }
    }
  }
}

///|
/// The direction of a path of lines running straight on.
fn one_line(path : Array[@geom.PathSpan]) -> @values.Vec3? {
  let mut way : @values.Vec3? = None
  for s in path {
    guard s is Line(a~, b~) && unit3(b - a) is Some(t) else { return None }
    if way is Some(w) && t.dot(w) < 1.0 - 1.0e-12 {
      return None
    }
    way = Some(way.unwrap_or(t))
  }
  way
}

///|
/// The segment by which the last section's `loop_` is turned on from the first's
/// (`closing_offset`): the one it starts on.
fn closing_offset(
  plane : @values.Plane,
  segs : Array[@values.Seg2],
  last : Carry,
) -> Int32 raise LoftError {
  let n = segs.length()
  let tol = clamp(loop_area(segs).abs().sqrt() * 1.0e-7, 1.0e-8, 1.0e-5)
  let lands = (a : @values.Seg2, b : @values.Seg2, t : Double) => {
    distance(
      last.point(plane.to_world(seg_point(a, t))),
      plane.to_world(seg_point(b, t)),
    ) <=
    tol
  }
  for k in 0..<n {
    if !lands(segs[0], segs[k], 0.0) {
      continue
    }
    let mut fits = true
    for j, a in segs {
      for i in 0..<12 {
        if !lands(a, segs[(j + k) % n], i.to_double() / 11.0) {
          fits = false
          break
        }
      }
      if !fits {
        break
      }
    }
    if fits {
      return k
    }
  }
  raise Invalid(
    "a sweep along a closed path must return to its starting profile; adjust the twist, end scale or rails",
  )
}

///|
/// The profile carried by `self`'s laws along the smooth path `run`, on from `from`: the skin
/// through its stations, a station for every degree it turns, and the last station's map.
fn SweepControl::carried(
  self : SweepControl,
  plane : @values.Plane,
  region : @values.Region2,
  run : Array[@geom.PathSpan],
  from : Carry,
) -> (Part, Carry) raise LoftError {
  let mut turn = self.twist.abs()
  let mut most = 0
  for s in run {
    turn = turn + turn_along(s)
  }
  for r in self.rails {
    if r.length() > most {
      most = r.length()
    }
  }
  let steps = (turn / (PI / 180.0)).ceil()
  let steps = fmin(steps, MAX_STATIONS.to_double()).to_int()
  let steps = if steps > most - 1 { steps } else { most - 1 }
  let n = if one_line(run) is Some(_) &&
    self.twist == 0.0 &&
    self.rails.is_empty() {
    // every point runs along a line of its own at an even pace: ruled, exactly
    1
  } else if steps < MIN_STATIONS {
    MIN_STATIONS
  } else if steps > MAX_STATIONS {
    MAX_STATIONS
  } else {
    steps
  }
  let (points, ways) = path_samples(run, n)
  let maps = self.stations(points, ways).map(m => m.after(from))
  let runs = profile_runs(plane, region)
  let sections = maps.map(m => section_at(runs, plane, m))
  let start = points[0]
  let end = points[n]
  let closed = distance(start, end) <=
    1.0e-7 * (1.0 + sum_of(run.map(s => s.length().unwrap_or(0.0))))
  refuse_cutting_sections(sections, points, closed)
  let skins : Array[Skin] = []
  for l in 0..<runs.length() {
    let row : Array[SectionCurve] = []
    for s in sections {
      row.push(joined_runs(s.loops[l]))
    }
    let row = compatible(row)
    skins.push(
      skin_through(row, 3, chord_params(row, false), None, None).refined(),
    )
  }
  let ends = [sections[0], sections[n]]
  let solid = if closed {
    if !from.is_still() {
      raise Failed("a closed run of an open path")
    }
    for l in [region.outer, ..region.holes] {
      ignore(closing_offset(plane, l.segs, maps[n]))
      if l.segs.length() == 1 {
        raise Unsupported(
          "a circle or closed curve twisted round a closed path",
        )
      }
    }
    ringed(ends, skins)
  } else {
    assembled(ends, skins, true)
  }
  let due = if n == 1 {
    swept_volume(plane, region, maps)
  } else {
    let (points, ways) = path_samples(run, 4 * n)
    swept_volume(
      plane,
      region,
      self.stations(points, ways).map(m => m.after(from)),
    )
  }
  // a rail's own corners are rounded between the stations, in the original as here
  check_volume(solid, due, if self.rails.is_empty() { 1.0e-5 } else { 1.0e-3 })
  (carried_part(solid), maps[n])
}

///|
fn Carry::is_still(self : Carry) -> Bool {
  self == Carry::still()
}

///|
impl Eq for Carry with fn equal(self, other) {
  self.m == other.m && self.t == other.t
}

///|
/// The volume the profile sweeps through the stations: its area times how far its middle moves
/// square to it. Between two stations every point runs along a line; more come in pairs, for
/// Simpson's rule.
fn swept_volume(
  plane : @values.Plane,
  region : @values.Region2,
  maps : Array[Carry],
) -> Double {
  let outer = loop_area(region.outer.segs).abs()
  let mut area = outer
  let mut middle = loop_centroid(region.outer.segs).scale(outer)
  for h in region.holes {
    let a = loop_area(h.segs).abs()
    area = area - a
    middle = middle - loop_centroid(h.segs).scale(a)
  }
  let middle = plane.to_world(middle.scale(1.0 / area))
  let places = maps.map(m => {
    (m.point(middle), m.vector(plane.x), m.vector(plane.y))
  })
  let facing = (p : (@values.Vec3, @values.Vec3, @values.Vec3)) => {
    p.1.cross(p.2)
  }
  if places is [p, q] {
    let half = (
      p.0 + (q.0 - p.0).scale(0.5),
      (p.1 + q.1).scale(0.5),
      (p.2 + q.2).scale(0.5),
    )
    let way = facing(p) + facing(half).scale(4.0) + facing(q)
    return (way.dot(q.0 - p.0) * area / 6.0).abs()
  }
  let by = (step : Int32) => {
    let mut sum = 0.0
    for i = step; i < places.length(); i = i + step {
      let (p, q) = (places[i - step], places[i])
      sum = sum + 0.5 * area * (facing(p) + facing(q)).dot(q.0 - p.0)
    }
    sum
  }
  let fine = by(1)
  (fine + (fine - by(2)) / 3.0).abs()
}

///|
/// The skins' body where the last section lands on the first: walls only.
fn ringed(
  sections : Array[Section],
  skins : Array[Skin],
) -> Solid raise LoftError {
  let work = Work::new()
  for j, skin in skins {
    let corners : Array[Double] = []
    let runs = at(at(sections, 0).loops, j)
    for i in 1..<runs.length() {
      if runs[i - 1].curve.is_straight() && runs[i].curve.is_straight() {
        corners.push(i.to_double())
      }
    }
    for piece in skin.pieces(corners) {
      let lo = at(piece.v_knots, 0)
      let hi = at(piece.v_knots, piece.v_knots.length() - 1)
      work.add_wall(
        piece,
        Side(loop_=j, segments=segments_over(sections, j, lo, hi)),
      )
    }
  }
  work.closed()
}

///|
/// Whether every loop of the profile is a circle about the line through `start` along `way`.
fn circles_about(
  plane : @values.Plane,
  region : @values.Region2,
  start : @values.Vec3,
  way : @values.Vec3,
) -> Bool {
  [region.outer, ..region.holes]
  .iter()
  .all(l => {
    guard l.segs.get(0) is Some(Arc(center~, radius~, ..)) else { return false }
    let w = plane.to_world(center) - start
    let tol = 1.0e-9 * (1.0 + radius.abs())
    if (w - way.scale(w.dot(way))).len() > tol {
      return false
    }
    let mut turn = 0.0
    for s in l.segs {
      guard s is Arc(center=c, radius=r, sweep~, ..) &&
        dist(c, center) <= tol &&
        (r - radius).abs() <= tol else {
        return false
      }
      turn = turn + sweep.abs()
    }
    (turn - TAU).abs() <= 1.0e-9 * TAU
  })
}

///|
/// `sweep_along` with the profile kept as drawn, twisted, sized or guided by rails as `control`
/// says. Kept as drawn it follows any path that crosses its plane one way; turning with the
/// path, only a smooth one (at a corner it is `Unsupported`), and the profile has to be drawn
/// where the path starts or along its lines and arcs. A sweep that may meet itself is
/// `Unsupported`.
pub fn sweep_controlled(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@geom.PathSpan],
  control : SweepControl,
) -> Solid raise LoftError {
  region_ok(region)
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  control.check()
  let varies = control.twist != 0.0 ||
    control.scale != 1.0 ||
    !control.rails.is_empty()
  if control.orientation is Perpendicular && !varies {
    return sweep_along(plane, region, path)
  }
  if control.orientation is Parallel {
    let plane = moved_to_start(plane, region, path)
    refuse_lying_along(plane, path)
    if !varies {
      return moved_along(plane, region, path)
    }
    return control.moved(plane, region, path)
  }
  let start = path[0].start()
  guard unit3(plane.normal()) is Some(normal) &&
    path[0].tangents() is Some((first, _)) &&
    unit3(first) is Some(first) else {
    raise Invalid("sweep frame")
  }
  let runs = smooth_runs(path)
  if runs.length() > 1 {
    raise Unsupported(
      "a twist, an end scale, a direction or guide rails along a path with corners",
    )
  }
  let mut total = 0.0
  for s in path {
    total = total + s.length().unwrap_or(0.0)
  }
  let plane = if (start - plane.origin).dot(normal).abs() <=
    fmax(total * 1.0e-9, 1.0e-9) {
    plane
  } else {
    guard all_drawn(path) is Some(pieces) && legs_of(pieces) is Some(legs) else {
      raise Unsupported("a profile away from the start of a spline")
    }
    at_path_start(plane, region, legs)
  }
  guard unit3(plane.normal()) is Some(normal) else {
    raise Invalid("sweep frame")
  }
  if normal.dot(first).abs() < 1.0e-6 {
    raise Unsupported("a profile drawn along its path")
  }
  if one_line(path) is Some(way) &&
    normal.dot(way).abs() >= 1.0 - 1.0e-12 &&
    control.scale == 1.0 &&
    control.rails.is_empty() &&
    circles_about(plane, region, start, way) {
    // turned onto themselves all along
    return sweep_along(plane, region, path)
  }
  let last = path[path.length() - 1]
  if distance(last.end(), start) <= 1.0e-6 {
    guard last.tangents() is Some((_, back)) &&
      unit3(back) is Some(back) &&
      back.dot(first) >= @det.cos(1.0e-3) else {
      raise Unsupported("a closed path with a corner where it starts")
    }
  }
  let (part, _) = control.carried(plane, region, path, Carry::still())
  { brep: part.brep, origins: part.origins, }
}

///|
/// The profile kept at its direction, twisted or sized along the whole path: each smooth run on
/// from the section the one before it ends with.
fn SweepControl::moved(
  self : SweepControl,
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@geom.PathSpan],
) -> Solid raise LoftError {
  guard unit3(plane.normal()) is Some(normal) else {
    raise Invalid("sweep frame")
  }
  let runs = smooth_runs(path)
  let lengths = runs.map(r => sum_of(r.map(s => s.length().unwrap_or(0.0))))
  let total = sum_of(lengths)
  if !(total > 1.0e-9 && total.is_finite()) {
    raise Invalid("the sweep path has no length")
  }
  let law = (u : Double) => 1.0 + (self.scale - 1.0) * u
  let parts : Array[Part] = []
  let mut from = Carry::still()
  let mut before = 0.0
  for i, run in runs {
    if self.twist != 0.0 {
      // a twist about a line aslant to the profile tilts it
      guard run[0].tangents() is Some((t, _)) &&
        unit3(t) is Some(t) &&
        t.dot(normal).abs() >= 1.0 - 1.0e-12 else {
        raise Unsupported("a twist about a path aslant to its parallel profile")
      }
    }
    let (u0, u1) = (before / total, (before + lengths[i]) / total)
    let (part, end) = {
      ..self,
      twist: self.twist * (u1 - u0),
      scale: law(u1) / law(u0),
    }.carried(plane, region, run, from)
    parts.push(part)
    from = end
    before = before + lengths[i]
  }
  sewn(parts, false, runs.mapi((i, _) => i > 0))
}
