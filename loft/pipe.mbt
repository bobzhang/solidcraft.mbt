// New in this port for what sweeps of the original build exactly piece by piece: after
// solidcore-sweep/src/sweep/segments.rs (`sweep_along_segments`, `sweep_round_closed_segments`,
// `walls_along`, `frame_comes_back`), crates/kernel-solidcore/src/smlib_sweeps.rs (`sweep`,
// `sweep_failed`) and crates/doc/src/eval.rs (`FeatureKind::Pipe`, `pipe_region`). The walls
// along a line are the extrusion's, those round an arc the revolution's. A path of splines is
// the dress package's sweep.

///|
/// One line or arc of a path in space.
priv struct Leg {
  start : @values.Vec3
  finish : @values.Vec3
  leaving : @values.Vec3
  arriving : @values.Vec3
  length : Double
  /// Centre, axis (the turn about it is positive), radius and turn of an arc.
  arc : (@values.Vec3, @values.Vec3, Double, Double)?
}

///|
fn turned_about(
  v : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> @values.Vec3 {
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  v.scale(c) + axis.cross(v).scale(s) + axis.scale(axis.dot(v) * (1.0 - c))
}

///|
/// The path's lines and arcs, or `None` where it has another curve.
fn legs_of(path : Array[@dress.PathPiece]) -> Array[Leg]? raise LoftError {
  let out : Array[Leg] = []
  for p in path {
    match p.seg {
      Line(a~, b~) => {
        let (start, finish) = (p.plane.to_world(a), p.plane.to_world(b))
        guard @geom.vector_unit(finish - start) is Some(d) else {
          raise Invalid("a path segment has no direction")
        }
        out.push({
          start,
          finish,
          leaving: d,
          arriving: d,
          length: distance(start, finish),
          arc: None,
        })
      }
      Arc(center~, radius~, start~, sweep~) => {
        let o = p.plane.to_world(center)
        let up = p.plane.x.cross(p.plane.y)
        guard @geom.vector_unit(if sweep >= 0.0 { up } else { -up })
          is Some(axis) &&
          radius.is_finite() &&
          radius > 1.0e-9 &&
          sweep.is_finite() &&
          sweep != 0.0 &&
          sweep.abs() <= TAU * (1.0 + 1.0e-9) else {
          raise Invalid("a path segment has no direction")
        }
        let turn = fmin(sweep.abs(), TAU)
        let from = p.plane.to_world(center + from_angle(start).scale(radius))
        let arm = from - o
        let end = turned_about(arm, axis, turn)
        let along = (r : @values.Vec3) => axis.cross(r).scale(1.0 / radius)
        out.push({
          start: from,
          finish: o + end,
          leaving: along(arm),
          arriving: along(end),
          length: radius * turn,
          arc: Some((o, axis, radius, turn)),
        })
      }
      _ => return None
    }
  }
  Some(out)
}

///|
/// The plane carried along the leg to its end.
fn Leg::carried(self : Leg, plane : @values.Plane) -> @values.Plane {
  match self.arc {
    None => { ..plane, origin: plane.origin + (self.finish - self.start), }
    Some(_) => self.carried_by(plane, self.length)
  }
}

///|
/// The plane carried the length `s` along the leg, or back.
fn Leg::carried_by(
  self : Leg,
  plane : @values.Plane,
  s : Double,
) -> @values.Plane {
  match self.arc {
    None => { ..plane, origin: plane.origin + self.leaving.scale(s), }
    Some((o, axis, radius, _)) => {
      let turn = s / radius
      {
        origin: o + turned_about(plane.origin - o, axis, turn),
        x: turned_about(plane.x, axis, turn),
        y: turned_about(plane.y, axis, turn),
      }
    }
  }
}

///|
fn Leg::at(self : Leg, s : Double) -> @values.Vec3 {
  match self.arc {
    None => self.start + self.leaving.scale(s)
    Some((o, axis, radius, _)) =>
      o + turned_about(self.start - o, axis, s / radius)
  }
}

///|
/// Where one leg of a path runs into the next: the plane both of their walls end in.
priv struct Passing {
  place : @values.Vec3
  /// The plane's unit normal, the way the path goes on through it.
  normal : @values.Vec3
  /// The path turns sharply there: the plane is the corner's mitre.
  corner : Bool
}

///|
/// The joint where `b` follows `a` (`mitre_of`; `segments_join` for one that isn't a corner).
fn joint_of(a : Leg, b : Leg) -> Passing raise LoftError {
  let gap = distance(a.finish, b.start)
  if !(gap <= 1.0e-5) {
    raise Invalid("the path curves are not connected end to end")
  }
  let (s, t) = (a.arriving, b.leaving)
  let cosine = clamp(s.dot(t), -1.0, 1.0)
  if cosine < @det.cos(1.0e-3) {
    if @det.acos(cosine) > PI - 1.0e-3 {
      raise Invalid("the path turns back on itself at a corner")
    }
    if a.arc is Some(_) || b.arc is Some(_) {
      raise Unsupported("a path with a corner at the end of a bend")
    }
    if gap > 1.0e-7 {
      raise Unsupported("a path whose lines don't quite meet at a corner")
    }
    guard unit3(s + t) is Some(normal) else { raise Invalid("path corner") }
    return { place: a.finish, normal, corner: true, }
  }
  // the original's own limit is `1 - cos` at most 1e-12: beyond it a surface is fitted
  if gap > 1.0e-7 || s.cross(t).len() > 1.414e-6 {
    raise Unsupported("a path whose lines and arcs only nearly run on smoothly")
  }
  let normal = match (a.arc, b.arc) {
    (Some(_), _) => s
    (None, Some(_)) => t
    _ => unit3(s + t).unwrap_or(s)
  }
  { place: a.finish, normal, corner: false, }
}

///|
/// The plane turned as the unit direction `s` turns to `t`, about `from`, and moved to `to`.
fn led_round(
  plane : @values.Plane,
  s : @values.Vec3,
  t : @values.Vec3,
  from : @values.Vec3,
  to : @values.Vec3,
) -> @values.Plane {
  let k = s.cross(t)
  let bend = 1.0 / (1.0 + s.dot(t))
  let turn = (v : @values.Vec3) => {
    let w = k.cross(v)
    v + w + k.cross(w).scale(bend)
  }
  {
    origin: to + turn(plane.origin - from),
    x: turn(plane.x),
    y: turn(plane.y),
  }
}

///|
/// The walk along a path: its legs, the profile's plane where each starts, and the joint
/// before each and after the last (`None` at a free end).
priv struct Route {
  legs : Array[Leg]
  planes : Array[@values.Plane]
  joints : Array[Passing?]
  closed : Bool
}

///|
/// The same closed path begun at the corner after leg `k`, the profile carried on to there; a
/// line the path started part way along is one leg.
fn from_corner(
  plane : @values.Plane,
  legs : Array[Leg],
  k : Int32,
) -> (@values.Plane, Array[Leg]) raise LoftError {
  let mut plane = plane
  for i in 0..<(k + 1) {
    let (a, b) = (at(legs, i), at(legs, i + 1))
    plane = led_round(
      a.carried(plane),
      a.arriving,
      b.leaving,
      a.finish,
      b.start,
    )
  }
  let (first, last) = (at(legs, 0), at(legs, legs.length() - 1))
  let whole = first.arc is None && last.arc is None
  let moved = []
  for i in (k + 1)..<legs.length() {
    moved.push(legs[i])
  }
  if whole {
    ignore(moved.pop())
    moved.push({
      ..last,
      finish: first.finish,
      arriving: first.arriving,
      length: distance(last.start, first.finish),
    })
  }
  for i in (if whole { 1 } else { 0 })..<(k + 1) {
    moved.push(legs[i])
  }
  (plane, moved)
}

///|
/// The route along `legs` of a profile on `plane` where the first starts.
fn route_of(plane : @values.Plane, legs : Array[Leg]) -> Route raise LoftError {
  let mut plane = plane
  let mut legs = legs
  let ends = (legs : Array[Leg]) => (at(legs, 0), at(legs, legs.length() - 1))
  let (first, last) = ends(legs)
  let gap = distance(first.start, last.finish)
  let closed = gap <= 1.0e-6
  if !closed && gap <= 1.0e-4 {
    raise Unsupported("a path whose ends almost meet")
  }
  if closed && !joint_of(last, first).corner {
    for i in 1..<legs.length() {
      if joint_of(legs[i - 1], legs[i]).corner {
        let (p, l) = from_corner(plane, legs, i - 1)
        plane = p
        legs = l
        break
      }
    }
  }
  let (first, last) = ends(legs)
  let seam = if closed { Some(joint_of(last, first)) } else { None }
  let joints : Array[Passing?] = [seam]
  let planes = [plane]
  let mut here = at(legs, 0).carried(plane)
  for i in 1..<legs.length() {
    let (a, b) = (legs[i - 1], legs[i])
    joints.push(Some(joint_of(a, b)))
    here = led_round(here, a.arriving, b.leaving, a.finish, b.start)
    planes.push(here)
    here = b.carried(here)
  }
  joints.push(seam)
  if closed {
    let here = led_round(
      here,
      last.arriving,
      first.leaving,
      last.finish,
      first.start,
    )
    if !(distance(here.origin, plane.origin) <= 1.0e-6 &&
      distance(here.x, plane.x) <= 1.0e-8 &&
      distance(here.y, plane.y) <= 1.0e-8) {
      raise Unsupported(
        "a sweep round a closed path that brings the profile back turned",
      )
    }
  }
  { legs, planes, joints, closed, }
}

///|
/// How far from `p` along the unit direction `d` the joint's plane is; 0 for a free end.
fn ahead(joint : Passing?, p : @values.Vec3, d : @values.Vec3) -> Double {
  match joint {
    None => 0.0
    Some(j) => (j.place - p).dot(j.normal) / d.dot(j.normal)
  }
}

///|
const CROSSING_SAMPLES : Int32 = 32

///|
/// The profile's plane where the path starts, for one drawn part way along the path or beside
/// it: carried back from where the path crosses its plane nearest the profile, or from the
/// path's nearest point (`at_path_start`).
fn at_path_start(
  plane : @values.Plane,
  region : @values.Region2,
  legs : Array[Leg],
) -> @values.Plane raise LoftError {
  let start = at(legs, 0).start
  guard unit3(plane.normal()) is Some(n) else { raise Invalid("sweep frame") }
  let height = (q : @values.Vec3) => (q - plane.origin).dot(n)
  let mut total = 0.0
  for g in legs {
    total = total + g.length
  }
  if height(start).abs() <= fmax(total * 1.0e-9, 1.0e-9) {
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
  let mut best : (Int32, Double)? = None
  let mut least = @double.infinity
  for k, g in legs {
    for i in 0..<CROSSING_SAMPLES {
      let mut lo = i.to_double() / samples
      let mut hi = (i + 1).to_double() / samples
      let (a, b) = (height(g.at(lo * g.length)), height(g.at(hi * g.length)))
      if a * b > 0.0 || (a == 0.0 && i > 0) {
        continue
      }
      let rising = a < b
      for _ in 0..<60 {
        let mid = 0.5 * (lo + hi)
        if (height(g.at(mid * g.length)) < 0.0) == rising {
          lo = mid
        } else {
          hi = mid
        }
      }
      let s = 0.5 * (lo + hi) * g.length
      let d = distance(g.at(s), centre)
      if d < least {
        least = d
        best = Some((k, s))
      }
    }
  }
  if best is None {
    for k, g in legs {
      let far = (f : Double) => distance(g.at(f * g.length), centre)
      let mut i = 0
      for j in 1..<=CROSSING_SAMPLES {
        if far(j.to_double() / samples) < far(i.to_double() / samples) {
          i = j
        }
      }
      let mut lo = fmax(i.to_double() - 1.0, 0.0) / samples
      let mut hi = fmin(i.to_double() + 1.0, samples) / samples
      for _ in 0..<60 {
        let (a, b) = (lo + (hi - lo) / 3.0, hi - (hi - lo) / 3.0)
        if far(a) < far(b) {
          hi = b
        } else {
          lo = a
        }
      }
      let f = 0.5 * (lo + hi)
      if far(f) < least {
        least = far(f)
        best = Some((k, f * g.length))
      }
    }
  }
  guard best is Some((k, s)) else { return plane }
  // back along the leg it lies on, then along each before it
  let mut here = at(legs, k).carried_by(plane, -s)
  for i = k; i > 0; i = i - 1 {
    let (a, b) = (legs[i - 1], legs[i])
    here = led_round(here, b.leaving, a.arriving, b.start, a.finish)
    here = a.carried_by(here, -a.length)
  }
  here
}

///|
/// The profile `region` on `plane`, square or aslant to the path, swept along `path` (segments end to
/// end, as `@dress.chain_path` gives them), turning with it. Lines and arcs that run on from
/// each other smoothly make exact walls, one for each segment of the profile along each of the
/// path; where two lines meet at a corner their walls end in its mitre, and flat ones that lie
/// in one plane on both sides of it are one. A path with a spline is `@dress.sweep`'s. A
/// profile drawn part way along the path is taken back to its start. Walls are `Side`s with the
/// profile's segments, whichever of the path's they run along; a sweep round a closed path has
/// no caps.
pub fn sweep(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@dress.PathPiece],
) -> Solid raise LoftError {
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 curves")
  }
  region_ok(region)
  let legs = match legs_of(path) {
    // one arc too: `@dress.sweep` turns it against the profile's normal whichever way it runs
    Some(legs) if legs.length() > 1 || legs[0].arc is Some(_) => legs
    Some(legs) => return straight_sweep(plane, region, path, legs)
    None => return dressed(plane, region, path)
  }
  let first = at(legs, 0)
  // a mistake in the path is told before one in where the profile lies
  for i in 1..<legs.length() {
    ignore(joint_of(legs[i - 1], legs[i]))
  }
  if legs
    .iter()
    .all(g => {
      g.arc is None &&
      g.leaving.cross(first.leaving).len() <= 1.0e-12 &&
      g.leaving.dot(first.leaving) > 0.0
    }) {
    return straight_sweep(plane, region, path, legs)
  }
  let plane = at_path_start(plane, region, legs)
  let normal = plane.normal()
  guard unit3(normal) is Some(facing) else { raise Invalid("sweep frame") }
  let aslant = facing.cross(first.leaving).len() > 1.0e-9
  if facing.dot(first.leaving).abs() < 1.0e-3 {
    raise Unsupported("a profile drawn along its path")
  }
  if (first.start - plane.origin).dot(facing).abs() > 1.0e-7 {
    raise Unsupported("a profile drawn ahead of its path or behind it")
  }
  let route = route_of(plane, legs)
  if aslant && route.closed {
    raise Unsupported("a profile aslant to a closed path")
  }
  refuse_past_centre(region, route)
  if aslant {
    refuse_folding(region, route)
  }
  refuse_near_itself(region, route)
  // the profile's area and its middle
  let mut area = loop_area(region.outer.segs).abs()
  let mut middle = loop_centroid(region.outer.segs).scale(area)
  for h in region.holes {
    let a = loop_area(h.segs).abs()
    area = area - a
    middle = middle - loop_centroid(h.segs).scale(a)
  }
  let middle = middle.scale(1.0 / area)
  let parts : Array[Part] = []
  let mut due = 0.0
  for i, g in route.legs {
    let here = route.planes[i]
    let part = if aslant {
      g.aslant_walls(here, region)
    } else {
      g.walls(here, region)
    }
    // the profile's area as each stretch meets it, and how fast its middle moves through it
    let way = if aslant { facing_of(here, g.leaving) } else { g.leaving }
    let m = here.to_world(middle)
    match g.arc {
      None => {
        let (before, after) = (route.joints[i], route.joints[i + 1])
        let d = g.leaving
        let along = g.length +
          ahead(after, m + d.scale(g.length), d) -
          ahead(before, m, d)
        due = due + area * along * way.dot(d)
        parts.push(part.mitred(g, before, after))
      }
      Some((o, axis, radius, turn)) => {
        due = due +
          (if aslant {
            area * turn * way.dot(axis.cross(m - o))
          } else {
            area * turn * (m - o).dot((g.start - o).scale(1.0 / radius))
          })
        parts.push(part)
      }
    }
  }
  let corners = route.joints.map(j => j is Some({ corner: true, .. }))
  let solid = sewn(parts, route.closed, corners)
  let m = @tess.measure(solid.brep) catch {
    e => raise Failed("the result can't be measured: \{e}")
  }
  guard (m.volume - due).abs() <= 1.0e-9 * due else {
    raise Failed("a sweep of volume \{m.volume} where \{due} is due")
  }
  solid
}

///|
/// The plane's unit normal on the side of `way`.
fn facing_of(plane : @values.Plane, way : @values.Vec3) -> @values.Vec3 {
  let n = unit3(plane.normal()).unwrap_or(way)
  if n.dot(way) < 0.0 {
    -n
  } else {
    n
  }
}

///|
/// The sweep along lines in line with each other. The profile keeps its plane all along, as it
/// does in the original's linear sweep, so aslant to the path its walls lean with it.
fn straight_sweep(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@dress.PathPiece],
  legs : Array[Leg],
) -> Solid raise LoftError {
  let first = at(legs, 0)
  let d = first.leaving
  let normal = plane.normal()
  let along = normal.dot(d)
  // square to the path or in its plane
  if !(along.abs() < 1.0 - 1.0e-12 && along.abs() >= 1.0e-6) {
    return dressed(plane, region, path)
  }
  let mut length = 0.0
  for g in legs {
    length = length + g.length
  }
  if (first.start - plane.origin).dot(normal).abs() >
    fmax(length * 1.0e-9, 1.0e-9) {
    raise Unsupported("a profile aslant to its path and away from its start")
  }
  let end = { ..plane, origin: plane.origin + d.scale(length), }
  let solid = loft(
    [Profile::new(plane, region), Profile::new(end, region)],
    by_segment=true,
  )
  let origins = solid.origins.map(o => {
    match o {
      Side(loop_~, segments=[[a], [b]]) if a == b =>
        Side(loop_~, segments=[[a]])
      Side(loop_~, ..) => Side(loop_~, segments=[])
      cap => cap
    }
  })
  let mut sides = 0
  let mut area = loop_area(region.outer.segs).abs()
  for h in region.holes {
    area = area - loop_area(h.segs).abs()
    sides = sides + h.segs.length()
  }
  sides = sides + region.outer.segs.length()
  if origins.length() != sides + 2 ||
    origins.iter().any(o => o is Side(segments=[], ..)) {
    raise Unsupported(
      "an aslant sweep whose walls don't follow the profile's sides",
    )
  }
  let m = @tess.measure(solid.brep) catch {
    e => raise Failed("the result can't be measured: \{e}")
  }
  let due = area * length * along.abs()
  guard (m.volume - due).abs() <= 1.0e-9 * due else {
    raise Failed("a sweep of volume \{m.volume} where \{due} is due")
  }
  { ..solid, origins, }
}

///|
/// Refuses a profile that reaches the axis of one of the path's arcs.
fn refuse_past_centre(
  region : @values.Region2,
  route : Route,
) -> Unit raise LoftError {
  for i, g in route.legs {
    guard g.arc is Some((o, _, radius, _)) else { continue }
    let here = route.planes[i]
    let arm = (g.start - o).scale(1.0 / radius)
    let out = (q : @values.Vec2) => (here.to_world(q) - o).dot(arm)
    let mut least = @double.infinity
    for s in region.outer.segs {
      match s {
        Arc(center~, radius=r, ..) => least = fmin(least, out(center) - r)
        _ =>
          for q in controls(s) {
            least = fmin(least, out(q))
          }
      }
    }
    if least > 1.0e-9 * radius {
      continue
    }
    for s in region.outer.segs {
      for j in 0..<64 {
        if out(seg_point(s, j.to_double() / 64.0)) < -1.0e-6 {
          raise Invalid(
            "the profile reaches past the centre of a bend in the path: it must stay inside the radius of every bend it turns towards",
          )
        }
      }
    }
    raise Unsupported("a profile that reaches the centre of a bend")
  }
}

///|
/// A body of the walls along one leg with the numbers of the faces to leave out.
priv struct Part {
  brep : @brep.Brep
  origins : Array[FaceOrigin]
}

///|
/// The extrusion or revolution along the leg.
fn Leg::walls(
  self : Leg,
  plane : @values.Plane,
  region : @values.Region2,
) -> Part raise LoftError {
  let along = plane.normal().dot(self.leaving) > 0.0
  match self.arc {
    None => {
      let (from, to) = if along {
        (0.0, self.length)
      } else {
        (-self.length, 0.0)
      }
      let made = @extrude.extrude_region(plane, region, from, to) catch {
        Invalid(m) | Failed(m) => raise Unsupported("a straight stretch: \{m}")
      }
      {
        brep: made.brep,
        origins: made.origins.map(o => {
          match o {
            StartCap => if along { StartCap } else { EndCap }
            EndCap => if along { EndCap } else { StartCap }
            Side(loop_~, segments~) => Side(loop_~, segments=[segments])
          }
        }),
      }
    }
    Some((o, axis, _, turn)) => {
      let c = o - plane.origin
      let about = v2(c.dot(plane.x), c.dot(plane.y))
      let way = v2(axis.dot(plane.x), axis.dot(plane.y))
      // a positive angle turns towards the plane's normal
      let angle = if along { turn } else { -turn }
      let made = @primitives.revolve_region(plane, region, about, way, angle) catch {
        e => raise Unsupported("a bend: \{e.message()}")
      }
      let origins : Array[FaceOrigin] = []
      for o in made.origins {
        origins.push(
          match o {
            StartCap => StartCap
            EndCap => EndCap
            Segment(loop_~, segments~) => Side(loop_~, segments=[segments])
            Named(_) => raise Failed("a bend's face without an origin")
          },
        )
      }
      { brep: made.brep, origins, }
    }
  }
}

///|
/// The sweep along a path with a spline, or along one line or arc.
fn dressed(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@dress.PathPiece],
) -> Solid raise LoftError {
  let on = if path.iter().any(p => !(p.seg is (Line(..) | Arc(..)))) {
    runs_on([region.outer, ..region.holes])
  } else {
    []
  }
  let made = @dress.sweep(plane, region, path, parted=k => {
    !on.get(k).unwrap_or(false)
  }) catch {
    Refused(m) => raise Invalid(m)
    NotCovered(m) => raise Unsupported(m)
    Broken(m) => raise Failed(m)
  }
  let counts = [region.outer, ..region.holes].map(l => l.segs.length())
  let origins : Array[FaceOrigin] = []
  for f in made.faces {
    origins.push(
      match f {
        Cap(end~) => if end { EndCap } else { StartCap }
        Side(segment~, ..) => {
          let mut l = 0
          let mut s = segment
          while l < counts.length() && s >= counts[l] {
            s = s - counts[l]
            l = l + 1
          }
          // a wall is known by every piece it was swept from
          let own = [s]
          for k = segment; on.get(k).unwrap_or(false); k = k + 1 {
            own.push(s + (k + 1 - segment))
          }
          Side(loop_=l, segments=[own])
        }
        _ => raise Failed("a sweep's face without an origin")
      },
    )
  }
  { brep: made.body, origins, }
}

///|
/// The circles of a pipe: its outside, and with a wall its bore.
fn pipe_region(
  diameter : Double,
  wall : Double?,
) -> @values.Region2 raise LoftError {
  let r = diameter / 2.0
  guard r > 1.0e-6 && r.is_finite() else {
    raise Invalid("pipe diameter must be positive")
  }
  let circle = (radius : Double, sweep : Double) => {
    let l : @values.Loop2 = {
      segs: [Arc(center=v2(0.0, 0.0), radius~, start=0.0, sweep~)],
    }
    l
  }
  let holes = match wall {
    None => []
    Some(w) => {
      if !(w > 0.0) {
        raise Invalid(
          "the wall must be a positive thickness (leave `wall` out for a solid pipe)",
        )
      }
      if w >= r {
        raise Invalid("the wall must be thinner than the radius")
      }
      if r - w <= 1.000001e-6 {
        raise Invalid(
          "the wall must be thinner than the radius by more than 0.000001 mm: the bore it leaves is too small to build along this path",
        )
      }
      [circle(r - w, -TAU)]
    }
  }
  { outer: circle(r, TAU), holes, }
}

///|
/// A pipe of outside `diameter` along `path`, hollow with a wall of thickness `wall`: its end
/// faces are the caps, its outside is `Side(loop_=0, ..)`, its bore `Side(loop_=1, ..)`.
pub fn pipe(
  path : Array[@dress.PathPiece],
  diameter : Double,
  wall? : Double,
) -> Solid raise LoftError {
  let region = pipe_region(diameter, wall)
  guard path.get(0) is Some(first) else { raise Invalid("empty path") }
  let (start, tangent) = match legs_of([first]) {
    Some([g]) => (g.start, g.leaving)
    _ => {
      let d = seg_tangent(first.seg, 0.0)
      (
        first.plane.to_world(seg_start(first.seg)),
        first.plane.x.scale(d.x) + first.plane.y.scale(d.y),
      )
    }
  }
  guard @geom.vector_unit(tangent) is Some(n) else {
    raise Invalid("path direction")
  }
  sweep(square_to(start, n), region, path)
}

///|
/// The path's curve as a piece of a sketch's: a line or an arc in space, or a sketch's own.
fn as_drawn(s : @geom.PathSpan) -> @dress.PathPiece? raise LoftError {
  match s {
    Curve(plane~, seg~) => Some({ plane, seg, })
    Line(a~, b~) => {
      guard unit3(b - a) is Some(x) else {
        raise Invalid("a path segment has no length")
      }
      let plane = square_to(a, x)
      // x along the line, y across it
      Some({
        plane: { origin: a, x, y: plane.x, },
        seg: Line(a=v2(0.0, 0.0), b=v2(distance(a, b), 0.0)),
      })
    }
    Arc(a~, center~, axis~, angle~) => {
      guard unit3(axis) is Some(n) &&
        unit3(a - center - n.scale((a - center).dot(n))) is Some(x) else {
        raise Invalid("a path arc has no radius")
      }
      if (a - center).dot(n).abs() > 1.0e-9 * distance(a, center) {
        raise Invalid("a path arc starts off its circle's plane")
      }
      Some({
        plane: { origin: center, x, y: n.cross(x), },
        seg: Arc(
          center=v2(0.0, 0.0),
          radius=distance(a, center),
          start=0.0,
          sweep=angle,
        ),
      })
    }
    Bezier(b) =>
      if b.weighted_points() is Some(points) &&
        runs_straight(points.map(p => p.0)) {
        as_drawn(Line(a=b.start(), b=b.end()))
      } else {
        None
      }
  }
}

///|
/// The pipe along curves in space, as `@geom.PathSpan`s end to end: a drawn 3D curve's, a body
/// edge's. Lines, arcs and an open path of sketch curves are `pipe`'s; a path of splines in
/// space, and a closed one of any splines, is one wall all along, closed on itself where the
/// path is.
pub fn pipe_along(
  path : Array[@geom.PathSpan],
  diameter : Double,
  wall? : Double,
) -> Solid raise LoftError {
  let region = pipe_region(diameter, wall)
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  if all_drawn(path) is Some(pieces) {
    return pipe(pieces, diameter, wall?)
  }
  guard path[0].tangents() is Some((tangent, _)) &&
    @geom.vector_unit(tangent) is Some(n) else {
    raise Invalid("path direction")
  }
  let radii = []
  for l in [region.outer, ..region.holes] {
    if l.segs is [Arc(radius~, ..)] {
      radii.push(radius)
    }
  }
  tube(path, radii, square_to(path[0].start(), n).x)
}

///|
/// The whole path as sketches' pieces, where `sweep` can follow them: a closed one with splines
/// it can't.
fn all_drawn(
  path : Array[@geom.PathSpan],
) -> Array[@dress.PathPiece]? raise LoftError {
  let pieces : Array[@dress.PathPiece] = []
  for s in path {
    guard as_drawn(s) is Some(p) else { return None }
    pieces.push(p)
  }
  guard path.get(0) is Some(first) && path.last() is Some(last) else {
    return None
  }
  let around = distance(last.end(), first.start()) <= 1.0e-4
  if around && !pieces.iter().all(p => p.seg is (Line(..) | Arc(..))) {
    return None
  }
  Some(pieces)
}

///|
/// `sweep` along curves in space, as `pipe_along` takes them. Along splines in space the profile
/// must be a circle about the path, square to it, hollow or not.
pub fn sweep_along(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@geom.PathSpan],
) -> Solid raise LoftError {
  region_ok(region)
  guard path.length() >= 1 && path.length() <= 1000 else {
    raise Invalid("the path needs 1…1000 segments")
  }
  if all_drawn(path) is Some(pieces) {
    return sweep(plane, region, pieces)
  }
  guard path[0].tangents() is Some((tangent, _)) && unit3(tangent) is Some(n) else {
    raise Invalid("path direction")
  }
  let start = path[0].start()
  let radii = []
  let mut from = 0.0
  let about = (l : @values.Loop2) => {
    if l.segs is [Arc(center~, radius~, start=angle, ..)] &&
      is_circle(l.segs) &&
      distance(plane.to_world(center), start) <= 1.0e-7 {
      if radii.is_empty() {
        from = angle
      }
      radii.push(radius)
      true
    } else {
      false
    }
  }
  guard about(region.outer) &&
    region.holes.length() <= 1 &&
    region.holes.iter().all(about) &&
    plane.normal().cross(n).len() <= 1.0e-9 else {
    raise Unsupported(
      "a profile other than a circle about its path along a spline in space",
    )
  }
  let axis = from_angle(from)
  tube(path, radii, plane.x.scale(axis.x) + plane.y.scale(axis.y))
}

///|
/// The plane through `origin` square to the unit `n`: x is the world's where the plane lies
/// nearly flat, else the horizontal direction in it.
fn square_to(origin : @values.Vec3, n : @values.Vec3) -> @values.Plane {
  let candidate = if n.z.abs() > 0.9 {
    v3(1.0, 0.0, 0.0)
  } else {
    v3(0.0, 0.0, 1.0).cross(n)
  }
  let x = unit3(candidate - n.scale(candidate.dot(n))).unwrap_or(candidate)
  { origin, x, y: n.cross(x), }
}
