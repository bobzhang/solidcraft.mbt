// Ported from crates/doc/src/eval_frame.rs: how each end of a frame's members is finished, worked out
// from the lines alone, before any body is made: which ends make corners and how they are cut, which
// are cut to fit others, which members the crossings make of the lines, how the sections are turned.
// `closest_on_segments` is crates/geom/src/mesh_distance.rs's. The bodies are made in build/.

///|
/// Which types leave a corner as it is: `CornerType::is_none`.
pub fn CornerType::is_none(self : CornerType) -> Bool {
  self is Plain
}

///|
/// The type a design names so (`none`, `auto`, `mitre`, `butt`, `coped_butt`).
pub fn CornerType::named(name : String) -> CornerType? {
  match name {
    "none" => Some(Plain)
    "auto" => Some(Auto)
    "mitre" => Some(Mitre)
    "butt" => Some(Butt)
    "coped_butt" => Some(CopedButt)
    _ => None
  }
}

///|
/// A member's cut end.
pub(all) struct CutEnd {
  /// Its plane cut; none: a coped or fitted end, built out but not cut by a plane.
  cut : Cut?
  /// How far past the end it is built.
  ext : Double
  /// Whether an End Cap may go on it: a through member's end of a butt, cut square to its own line.
  cap : Bool
  /// Whether the member as built keeps that length (a coped end is trimmed back to the tube it meets).
  keeps : Bool
}

///|
/// A Coped corner: `u` loses `t`'s shape, on the side of `point` that `n` points to.
pub(all) struct Cope {
  t : Int32
  u : Int32
  point : @values.Vec3
  n : @values.Vec3
  gap : Double
}

///|
/// Each member's cut at its [start, end], and each Coped corner.
pub(all) struct CornerEnds {
  ends : Array[Array[CutEnd?]]
  copes : Array[Cope]
}

///|
/// Member m's section plane, square to its line, placed at a point on it.
pub type Placer = (Int32, @values.Vec3) -> @values.Plane

///|
fn CornerEnds::none(n : Int32) -> CornerEnds {
  { ends: Array::makei(n, _ => [None, None]), copes: [], }
}

///|
fn side(at_start : Bool) -> Int32 {
  if at_start {
    0
  } else {
    1
  }
}

///|
/// The end of member m at its start or its end, and the way out of the member there.
fn end_of(
  members : Array[Member],
  m : Int32,
  at_start : Bool,
) -> (@values.Vec3, @values.Vec3)? {
  guard members.get(m) is Some(s) else { return None }
  Some(if at_start { (s.a, s.a - s.b) } else { (s.b, s.b - s.a) })
}

///|
/// The nearest points of segments `p0`–`p1` and `q0`–`q1` (Ericson, Real-Time Collision Detection,
/// 5.1.9).
pub fn closest_on_segments(
  p0 : @values.Vec3,
  p1 : @values.Vec3,
  q0 : @values.Vec3,
  q1 : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  let d1 = p1 - p0
  let d2 = q1 - q0
  let r = p0 - q0
  let a = d1.dot(d1)
  let e = d2.dot(d2)
  let f = d2.dot(r)
  let tiny = 1.0e-300
  let (s, t) = if a <= tiny && e <= tiny {
    (0.0, 0.0)
  } else if a <= tiny {
    (0.0, clamp(f / e, 0.0, 1.0))
  } else {
    let c = d1.dot(r)
    if e <= tiny {
      (clamp(-c / a, 0.0, 1.0), 0.0)
    } else {
      let b = d1.dot(d2)
      let den = a * e - b * b
      let s = if den > tiny * fmax(a * e, 1.0) {
        clamp((b * f - c * e) / den, 0.0, 1.0)
      } else {
        0.0
      }
      let t = (b * s + f) / e
      if t < 0.0 {
        (clamp(-c / a, 0.0, 1.0), 0.0)
      } else if t > 1.0 {
        (clamp((b - c) / a, 0.0, 1.0), 1.0)
      } else {
        (s, t)
      }
    }
  }
  (p0 + d1.scale(s), q0 + d2.scale(t))
}

///|
/// How a frame, and each corner an override names, is finished.
pub(all) struct Finish {
  kind : CornerType
  flip : Bool
  gap : Double
}

///|
/// What breaks ties: each member's sketch plane, the sketch's X axis (none: a 3D sketch) and each
/// member's place in the drawing order.
pub(all) struct DrawnLines {
  planes : Array[MemberPlane]
  sketch_x : @values.Vec3?
  drawn : Array[Int32]
}

///|
/// Each member's place in the laying order, that of its line under `crossing`.
fn laid_places(
  members : Array[Member],
  tie : DrawnLines,
  crossing : Plan?,
) -> Array[Int32] {
  let ranked = match crossing {
    Some(p) => p.ranks
    None => ranks(members, tie.planes, tie.drawn)
  }
  let laid = Array::make(members.length(), LAST)
  for i, r in ranked {
    if r.who >= 0 && r.who < laid.length() {
      laid[r.who] = i
    }
  }
  laid
}

///|
fn first_by_place(laid : Array[Int32]) -> (Int32, Int32) -> Int32 {
  (a, b) => {
    let c = laid.get(a).unwrap_or(LAST).compare(laid.get(b).unwrap_or(LAST))
    if c != 0 {
      c
    } else {
      a.compare(b)
    }
  }
}

///|
/// The corners stage 1 makes ([find_corners], each finished as the frame or its override says), and
/// under Mitre, Butt and Coped those at each point where three or more members end, every other end
/// there fitted, with each end on another member's middle fitted to it; the fits are in laying order.
/// `crossing`: the frame's crossings, whose pieces `members` are: a piece ranks by its whole line, a
/// corner is named by its two lines, and a crossing's override names no corner. Nor does an overlap's
/// (`overlaps`). Under `coped` every Butt is cut as Coped Butt.
pub fn corner_ends(
  members : Array[Member],
  regions : Array[@values.Region2],
  placed : Placer,
  finish : Finish,
  overrides : Array[Override],
  overlaps : Array[Int32],
  tie : DrawnLines,
  crossing : Plan?,
  coped : Bool,
) -> (CornerEnds, Array[Fit]) raise FrameError {
  // The frame's type as chosen, and as it cuts.
  let chosen = finish.kind
  let finish = { ..finish, kind: finish.kind.coped(coped), }
  if overrides.length() > MAX_MEMBERS {
    raise Invalid("at most \{MAX_MEMBERS} corner overrides in one feature")
  }
  // Member m's line: under `crossing`, the id of its line's first piece, which is the line's own.
  let line = (m : Int32) => {
    let own = members.get(m).map(s => s.id).unwrap_or("")
    guard crossing is Some(p) && p.pieces.get(m) is Some(piece) else {
      return own
    }
    p.pieces
    .iter()
    .find_first(q => q.parent == piece.parent)
    .map(q => q.id)
    .unwrap_or(own)
  }
  let corners = find_corners(members)
  let finishes = corners.map(_ => finish)
  let length = (m : Int32) => line_length(members, crossing, m)
  let none = "A corner override is not at a corner of the frame"
  for k, o in overrides {
    // A crossing's override (its Flip used by the crossing plan) names no corner.
    if overlaps.contains(k) ||
      (crossing is Some(p) && p.crossing_overrides.contains(k)) {
      continue
    }
    // Two members: the corner they meet at. Three or more are an Auto frame's alone.
    guard o.members is [a, b] else {
      raise Invalid(
        if o.members.length() < 2 {
          "A corner override names at least two members"
        } else {
          none
        },
      )
    }
    let mut at : Int32? = None
    for i, c in corners {
      let x = line(c.ends.0.0)
      let y = line(c.ends.1.0)
      if (x == a && y == b) || (x == b && y == a) {
        at = Some(i)
      }
    }
    guard at is Some(at) else { raise Invalid(none) }
    // An Auto override on a frame that isn't Auto is the frame's own type, with its own Flip.
    let kind = if o.corner == Auto { chosen } else { o.corner }
    finishes[at] = {
      kind: kind.coped(o.coped.unwrap_or(coped)),
      flip: o.flip,
      gap: o.gap,
    }
  }
  let out = CornerEnds::none(members.length())
  let cut = (c : Corner, how : Finish) => {
    let cuts = corner_cuts(
      how.kind,
      how.flip,
      how.gap,
      c,
      members,
      length,
      placed,
      regions,
      tie.sketch_x,
      tie.drawn,
    )
    add_corner(
      out,
      c,
      how.kind.flips(),
      cuts,
      members,
      regions,
      placed,
      how.gap,
    )
  }
  for i, c in corners {
    cut(c, finishes[i])
  }
  // None leaves every point as it is. No override names a point of three or more ends.
  let (crowded, fits) = if finish.kind.is_none() {
    ([], [])
  } else {
    stage_fits(members, tie, crossing)
  }
  for c in crowded {
    cut(c, finish)
  }
  reach_out(out, members, regions, placed, fits)
  (out, fits)
}

///|
/// Each fitted end that no corner cuts, built out as far as `fit_reach` says.
fn reach_out(
  out : CornerEnds,
  members : Array[Member],
  regions : Array[@values.Region2],
  placed : Placer,
  fits : Array[Fit],
) -> Unit {
  for f in fits {
    if out.ends.get(f.who) is Some(e) && e[side(f.at_start)] is None {
      e[side(f.at_start)] = Some({
        cut: None,
        ext: fit_reach(members, regions, placed, f),
        cap: false,
        keeps: true,
      })
    }
  }
}

///|
/// Under Mitre, Butt and Coped, each point where three or more members end and none passes through:
/// the two laid first make its corner, and each other end there is cut to fit the tubes laid before it
/// there. The corners, and the fits in laying order.
fn crowded(
  members : Array[Member],
  tie : DrawnLines,
  crossing : Plan?,
) -> (Array[Corner], Array[Fit]) {
  let points = find_crowded(members)
  if points.is_empty() {
    return ([], [])
  }
  let by_place = first_by_place(laid_places(members, tie, crossing))
  let corners = []
  let fits = []
  for one in points {
    let (point, ends) = one
    let ends = stable_sort(ends, (p, q) => by_place(p.0, q.0))
    guard ends.length() >= 2 else { continue }
    let (a, b) = (ends[0], ends[1])
    // Lower member first, its end before its start.
    let first = if a.0 != b.0 { a.0 < b.0 } else { !a.1 }
    corners.push(Corner::{ point, ends: if first { (a, b) } else { (b, a) }, })
    for j in 2..<ends.length() {
      fits.push(Fit::{
        who: ends[j].0,
        at_start: ends[j].1,
        against: ends[:j].to_owned().map(e => e.0),
        gap: None,
        coped: None,
      })
    }
  }
  (corners, stable_sort(fits, (p, q) => by_place(p.who, q.who)))
}

///|
/// Under Mitre, Butt and Coped: the corners where three or more members end, and every end cut to fit:
/// there, where a crossing cuts a line, and at a T-junction.
pub fn stage_fits(
  members : Array[Member],
  tie : DrawnLines,
  crossing : Plan?,
) -> (Array[Corner], Array[Fit]) {
  let (corners, fits) = crowded(members, tie, crossing)
  if crossing is Some(p) {
    fits.append(crossing_fits(p, members))
  }
  // An end at a corner is finished there, never fitted again as a tee.
  let fitted : Set[End] = Set([])
  for f in fits {
    fitted.insert((f.who, f.at_start))
  }
  for list in [find_corners(members), corners] {
    for c in list {
      fitted.insert(c.ends.0)
      fitted.insert(c.ends.1)
    }
  }
  fits.append(tees(members, tie, crossing, fitted))
  (corners, fits)
}

///|
/// Each end of a member lying on another member's middle that nothing else fits: a T-junction. The
/// member ending there gives way: its end is cut to fit the members passing there and the ends there
/// laid before it.
pub fn tees(
  members : Array[Member],
  tie : DrawnLines,
  crossing : Plan?,
  fitted : Set[End],
) -> Array[Fit] {
  let ends : Array[(Int32, Bool, @values.Vec3)] = []
  for m, s in members {
    ends.push((m, true, s.a))
    ends.push((m, false, s.b))
  }
  // Only the members whose box holds the end can be near it.
  let index = SegmentIndex::of(members)
  let found = []
  for e in ends {
    let (m, at_start, p) = e
    if fitted.contains((m, at_start)) {
      continue
    }
    let passing = index
      .near(p)
      .filter(k => {
        members.get(k) is Some(s) &&
        k != m &&
        dist_to_seg(p, s.a, s.b) <= CORNER_TOL &&
        p.dist(s.a) > CORNER_TOL &&
        p.dist(s.b) > CORNER_TOL
      })
    if !passing.is_empty() {
      found.push((m, at_start, p, passing))
    }
  }
  if found.is_empty() {
    return []
  }
  let by_place = first_by_place(laid_places(members, tie, crossing))
  let near_ends = PointGrid::of(ends.map(e => e.2))
  found.map(one => {
    let (m, at_start, p, against) = one
    for j in near_ends.near(p) {
      if ends.get(j) is Some(e) &&
        e.0 != m &&
        e.2.dist(p) <= CORNER_TOL &&
        by_place(e.0, m) < 0 {
        against.push(e.0)
      }
    }
    Fit::{
      who: m,
      at_start,
      against: dedup(stable_sort(against, by_place)),
      gap: None,
      coped: None,
    }
  })
}

///|
/// The pairs of members (lower index first) a corner, chain corner, crossing or fit joins: under Auto
/// (`plan`), its own, and every pair where an end of one lies on the other's line.
pub fn joints(
  members : Array[Member],
  tie : DrawnLines,
  plan : Plan?,
  crossing : Plan?,
) -> Set[(Int32, Int32)] {
  let out : Set[(Int32, Int32)] = Set([])
  let pair = (a : Int32, b : Int32) => {
    out.insert(if a <= b { (a, b) } else { (b, a) })
  }
  let fitted = (fits : Array[Fit]) => {
    for f in fits {
      for k in f.against {
        pair(f.who, k)
      }
    }
  }
  match plan {
    Some(p) => {
      for c in p.corners {
        pair(c.long.0, c.short.0)
      }
      for c in p.chained {
        pair(c.a.0, c.b.0)
      }
      fitted(p.fits)
      for i in 0..<members.length() {
        for j in (i + 1)..<members.length() {
          if ends_meet(members, i, j) {
            pair(i, j)
          }
        }
      }
    }
    None => {
      let (crowded, fits) = stage_fits(members, tie, crossing)
      for list in [find_corners(members), crowded] {
        for c in list {
          pair(c.ends.0.0, c.ends.1.0)
        }
      }
      fitted(fits)
    }
  }
  out
}

///|
/// A corner's cuts put into `out`, each cut end with how far past its line's end it is built. `butt`:
/// the first cut is a butt's T's, square to its line, which must not run back past U's far end.
fn add_corner(
  out : CornerEnds,
  c : Corner,
  butt : Bool,
  cuts : CornerCuts,
  members : Array[Member],
  regions : Array[@values.Region2],
  placed : Placer,
  gap : Double,
) -> Unit raise FrameError {
  let id = (m : Int32) => members.get(m).map(s => s.id).unwrap_or("")
  let (cuts, cope) = cuts
  for k, one in cuts {
    let (m, at_start, cut) = one
    let out_way = away(members, (m, at_start))
    let ext = match out_way {
      Some(w) => extension(placed(m, c.point), regions, c.point, w, cut)
      None => None
    }
    guard ext is Some(ext) else {
      raise Invalid(
        "the member on line `\{id(m)}` can't be built out to its corner cut",
      )
    }
    let first = k == 0 && butt
    // T must not run back past the far end of U, the corner's other member.
    if first {
      let u = if c.ends.0.0 == m { c.ends.1.0 } else { c.ends.0.0 }
      let u_len = members.get(u).map(s => s.a.dist(s.b)).unwrap_or(0.0)
      let u_reach = match out_way {
        Some(w) => reach(placed(u, c.point), regions, c.point, -w)
        None => 0.0
      }
      if ext - 1.0 > u_len + u_reach {
        raise corner_error(c.point, "too flat to butt")
      }
    }
    if out.ends.get(m) is Some(e) {
      e[side(at_start)] = Some({ cut: Some(cut), ext, cap: first, keeps: true, })
    }
  }
  guard cope is Some((t, u)) else { return }
  // U is built out across the whole of T, to past T's far side: the cope trims it back.
  let te = end_at(c, t)
  let ue = end_at(c, u)
  // n: square to T, towards U's side of it; T's near face lies `near` along it.
  let reached = match (away(members, te), away(members, ue)) {
    (Some(wt), Some(wu)) =>
      match (wu - wt.scale(wu.dot(wt))).normalized() {
        Some(n) => {
          let back = reach(placed(t, c.point), regions, c.point, -n)
          let far : Cut = { origin: c.point - n.scale(back), normal: n, }
          let near = reach(placed(t, c.point), regions, c.point, n)
          extension(placed(u, c.point), regions, c.point, wu, far).map(ext => {
            (n, near, ext)
          })
        }
        None => None
      }
    _ => None
  }
  guard reached is Some((n, near, ext)) else {
    raise Invalid(
      "the member on line `\{id(u)}` can't be built out to its corner",
    )
  }
  // U wholly inside T (its far end short of T's near face) keeps nothing of its own.
  guard members.get(u) is Some(s) &&
    !(((if ue.1 { s.b } else { s.a }) - c.point).dot(n) <= near) else {
    raise Invalid("the member on line `\{id(u)}` was cut away completely")
  }
  if out.ends.get(u) is Some(e) {
    e[side(ue.1)] = Some({ cut: None, ext, cap: false, keeps: false, })
  }
  out.copes.push({ t, u, point: c.point, n, gap, })
}

///|
/// A frame's plans: an Auto frame's, and a Mitre, Butt or Coped frame's crossings, cut as Auto cuts
/// them: the same plan, of which only its pieces, their ranks, the fits at its crossings and its
/// crossing overrides are used; none for a frame with no crossing, and under None, which leaves
/// crossings overlapping.
pub fn plans(
  corner : CornerType,
  members : Array[Member],
  tie : DrawnLines,
  overrides : Array[Override],
) -> (Plan?, Plan?) raise FrameError {
  if corner.is_none() {
    return (None, None)
  }
  if overrides.length() > MAX_MEMBERS ||
    overrides.iter().any(o => o.members.length() > MAX_MEMBERS) {
    raise Invalid(
      "at most \{MAX_MEMBERS} corner overrides of at most \{MAX_MEMBERS} members in one feature",
    )
  }
  if corner != Auto {
    // Every override but a crossing's names a corner, which corner_ends checks.
    let (plan, _) = planned(
      members,
      tie.planes,
      tie.drawn,
      (_, _) => true,
      overrides,
    )
    return (None, if plan.crossings.is_empty() { None } else { Some(plan) })
  }
  if overrides.iter().any(o => o.members.length() < 2) {
    raise Invalid("A corner override names at least two members")
  }
  // An overlap's override names no point of the plan.
  let overrides = overrides.filter(o => {
    !overlap_override(members, tie.planes, o)
  })
  // One feature's members share one section.
  (Some(plan(members, tie.planes, tie.drawn, (_, _) => true, overrides)), None)
}

///|
/// Whether an end of member i or j lies on the other's line.
fn ends_meet(members : Array[Member], i : Int32, j : Int32) -> Bool {
  guard members.get(i) is Some(p) && members.get(j) is Some(q) else {
    return false
  }
  dist_to_seg(p.a, q.a, q.b) <= CORNER_TOL ||
  dist_to_seg(p.b, q.a, q.b) <= CORNER_TOL ||
  dist_to_seg(q.a, p.a, p.b) <= CORNER_TOL ||
  dist_to_seg(q.b, p.a, p.b) <= CORNER_TOL
}

///|
/// Whether override `o` names two members that no end joins and that don't cross in one sketch plane:
/// an overlap's, saying which of the two gives way where their tubes overlap.
fn overlap_override(
  members : Array[Member],
  planes : Array[MemberPlane],
  o : Override,
) -> Bool {
  guard o.members is [a, b] &&
    members.search_by(s => s.id == a) is Some(i) &&
    members.search_by(s => s.id == b) is Some(j) else {
    return false
  }
  if i == j || ends_meet(members, i, j) {
    return false
  }
  let planar = planes.get(i) is Some(Some(_)) && planes.get(j) is Some(Some(_))
  let cross = () => {
    let (p, q) = closest_on_segments(
      members[i].a,
      members[i].b,
      members[j].a,
      members[j].b,
    )
    p.dist(q) <= CORNER_TOL
  }
  !(planar && cross())
}

///|
/// Which of `overrides` name an overlap, by index, worked out on the frame's whole lines before
/// crossings cut them. None under None, which resolves no overlap.
pub fn overlap_overrides(
  corner : CornerType,
  members : Array[Member],
  planes : Array[MemberPlane],
  overrides : Array[Override],
) -> Array[Int32] {
  let out = []
  if !corner.is_none() {
    for k, o in overrides {
      if overlap_override(members, planes, o) {
        out.push(k)
      }
    }
  }
  out
}

///|
/// A corner override as a design holds it: its lines, type, own gap and Coped.
pub(all) struct CornerRecord {
  lines : Array[String]
  kind : CornerType
  gap : Double?
  coped : Bool?
}

///|
/// Each record's lines in the order today's rules lay them with no Flip: [0] runs through (a butt's
/// through member, Auto's long tube, the line a crossing keeps whole, the tube an overlap leaves
/// whole), [1] is the other of the pair the record's first two name, then the rest in laying order.
/// None for a record that names no corner, crossing or overlap of the frame or fewer than two members.
fn orders(
  corner : CornerType,
  members : Array[Member],
  tie : DrawnLines,
  records : Array[CornerRecord],
) -> Array[Array[String]?] {
  let out : Array[Array[String]?] = records.map(_ => None)
  // Past the caps the build says so.
  if records.length() > MAX_MEMBERS ||
    records.iter().any(r => r.lines.length() > MAX_MEMBERS) {
    return out
  }
  let place : Map[String, Int32] = Map([])
  for i, r in ranks(members, tie.planes, tie.drawn) {
    if members.get(r.who) is Some(s) {
      place[s.id] = i
    }
  }
  let laid = (lines : Array[String]) => {
    stable_sort(lines, (a, b) => {
      place.get(a).unwrap_or(LAST).compare(place.get(b).unwrap_or(LAST))
    })
  }
  let unflipped : Array[Override] = records.map(r => {
    members: r.lines,
    corner: r.kind,
    flip: false,
    gap: 0.0,
    coped: r.coped,
  })
  let (plan, matched) = if corner.is_none() {
    (None, [])
  } else {
    let (plan, matched) = planned(
      members,
      tie.planes,
      tie.drawn,
      (_, _) => true,
      unflipped,
    )
    (Some(plan), matched)
  }
  // The plan that cuts the lines into pieces, as `plans` keeps it.
  let cutting = match plan {
    Some(p) if corner == Auto || !p.crossings.is_empty() => Some(p)
    _ => None
  }
  let overlaps = overlap_overrides(corner, members, tie.planes, unflipped)
  // A member's line, a piece's its line's.
  let line = (m : Int32) => {
    let at = match cutting {
      Some(p) => p.pieces.get(m).map(piece => piece.parent)
      None => Some(m)
    }
    match at {
      Some(at) => members.get(at).map(s => s.id).unwrap_or("")
      None => ""
    }
  }
  let pieces : (Array[Member], DrawnLines)? = Some(
    pieced(members, tie, cutting),
  ) catch {
    _ => None
  }
  let stage1 = match pieces {
    Some((segs, _)) if corner != Auto => find_corners(segs)
    _ => []
  }
  // Which member of corner c runs through, as `corner_cuts` picks it with `length`.
  let through = (c : Corner, length : (Int32) -> Double) => {
    guard pieces is Some((segs, t)) else { return None }
    let first = first_runs_through(segs, c, length, t.sketch_x, t.drawn)
    Some(if first { c.ends.0.0 } else { c.ends.1.0 })
  }
  for k, o in unflipped {
    guard o.members.length() >= 2 else { continue }
    let a = o.members[0]
    let b = o.members[1]
    let rest = laid(o.members[2:].to_owned())
    let is_pair = (x : Int32, y : Int32) => {
      let (x, y) = (line(x), line(y))
      (x == a && y == b) || (x == b && y == a)
    }
    // The pair with member `first`'s line first, then the rest.
    let ordered = (first : Int32) => {
      let first = line(first)
      [first, if first == a { b } else { a }, ..rest]
    }
    let crossing = match cutting {
      Some(p) => p.crossing_overrides.contains(k)
      None => false
    }
    out[k] = if overlaps.contains(k) || crossing {
      // The one laid first stays whole.
      Some([..laid([a, b]), ..rest])
    } else if corner == Auto && plan is Some(plan) {
      let chain = () => {
        guard plan.chained
          .iter()
          .find_first(c => c.overridden && is_pair(c.a.0, c.b.0))
          is Some(ch) else {
          return None
        }
        // A chained corner's pieces are whole lines: their own lengths rank them.
        guard pieces is Some((segs, _)) else { return None }
        through(
          { point: v3(0.0, 0.0, 0.0), ends: (ch.a, ch.b), },
          segment_length(segs),
        )
      }
      if plan.corners
        .iter()
        .find_first(c => c.overridden && is_pair(c.long.0, c.short.0))
        is Some(c) {
        Some(ordered(c.long.0))
      } else if chain() is Some(m) {
        Some(ordered(m))
      } else if matched.get(k) == Some(true) {
        // Matched where no corner is made (one group end alone): nothing runs through.
        Some(laid(o.members))
      } else {
        None
      }
    } else if o.members.length() == 2 {
      let length = (m : Int32) => {
        match pieces {
          Some((segs, _)) => line_length(segs, cutting, m)
          None => 0.0
        }
      }
      match stage1.iter().find_first(c => is_pair(c.ends.0.0, c.ends.1.0)) {
        Some(c) => through(c, length).map(ordered)
        None => None
      }
    } else {
      None
    }
  }
  out
}

///|
/// `records` as the build reads them: each its lines in order, its type, Flip where its first line is
/// not the one `orders` puts first of its first two, and its weld gap, else the frame's.
pub fn overrides(
  corner : CornerType,
  members : Array[Member],
  tie : DrawnLines,
  records : Array[CornerRecord],
  gap : Double,
) -> Array[Override] {
  let orders = orders(corner, members, tie, records)
  records.mapi((k, r) => {
    let flip = match orders[k] {
      Some([x, y, ..]) => !(r.lines is [a, b, ..] && a == x && b == y)
      Some(short) => short != r.lines
      None => false
    }
    {
      members: r.lines,
      corner: r.kind,
      flip,
      gap: r.gap.unwrap_or(gap),
      coped: r.coped,
    }
  })
}

///|
/// The fits of `plan` where its crossings cut a line, exactly as Auto fits them. `members`: the plan's
/// pieces.
fn crossing_fits(plan : Plan, members : Array[Member]) -> Array[Fit] {
  let at_crossing = (p : @values.Vec3) => {
    plan.crossings.iter().any(c => c.dist(p) <= CORNER_TOL)
  }
  plan.fits.filter(f => {
    let cut = match plan.pieces.get(f.who) {
      Some(p) => if f.at_start { p.from > 0.0 } else { p.to < 1.0 }
      None => false
    }
    cut ||
    (end_of(members, f.who, f.at_start) is Some((p, _)) && at_crossing(p))
  })
}

///|
/// Member m's length as Auto ranks it: under `plan` (whose pieces `members` are) its whole line's,
/// from its line's first piece's start to its last piece's end; else its own.
fn line_length(members : Array[Member], plan : Plan?, m : Int32) -> Double {
  let own = segment_length(members)(m)
  guard plan is Some(plan) && plan.pieces.get(m) is Some(piece) else {
    return own
  }
  let mut start : @values.Vec3? = None
  let mut end : @values.Vec3? = None
  for k, p in plan.pieces {
    guard p.parent == piece.parent && members.get(k) is Some(s) else {
      continue
    }
    if start is None && p.from <= 0.0 {
      start = Some(s.a)
    }
    if end is None && p.to >= 1.0 {
      end = Some(s.b)
    }
  }
  match (start, end) {
    (Some(a), Some(b)) => a.dist(b)
    _ => own
  }
}

///|
/// More pieces than a feature may have members: crossings cut a line in as many pieces as cross it.
pub let too_many_pieces : String = "at most \{MAX_MEMBERS} members in one feature, counting the pieces crossings make"

///|
/// The members a frame builds from its lines: under a plan the plan's pieces, each its line's stretch,
/// keeping its line's plane and drawing place; any other frame's members are its lines, as they are.
pub fn pieced(
  members : Array[Member],
  tie : DrawnLines,
  plan : Plan?,
) -> (Array[Member], DrawnLines) raise FrameError {
  guard plan is Some(plan) else { return (members, tie) }
  if plan.pieces.length() > MAX_MEMBERS {
    raise Invalid(too_many_pieces)
  }
  // A sketch id may hold `>` itself: a line `a>b` and the piece of a cut by b can't both be members.
  let seen : Set[String] = Set([])
  let out = []
  let planes = []
  let drawn = []
  for p in plan.pieces {
    if seen.contains(p.id) {
      raise Invalid(
        "member id `\{p.id}` is used twice (a line's, and a piece's where a tube crosses)",
      )
    }
    seen.insert(p.id)
    guard members.get(p.parent) is Some(s) else {
      raise Invalid("no member \{p.parent}")
    }
    // A line's own ends exactly, so a line left whole is built exactly as it was.
    let at = (t : Double) => {
      if t <= 0.0 {
        s.a
      } else if t >= 1.0 {
        s.b
      } else {
        s.a + (s.b - s.a).scale(t)
      }
    }
    out.push(Member::{ id: p.id, a: at(p.from), b: at(p.to), })
    planes.push(tie.planes.get(p.parent).unwrap_or(None))
    if tie.drawn.get(p.parent) is Some(d) {
      drawn.push(d)
    }
  }
  (out, { planes, sketch_x: tie.sketch_x, drawn, })
}

///|
/// For each of `plan`'s pieces, whether it was cut where tubes cross, at either end.
pub fn cut_pieces(plan : Plan) -> Array[Bool] {
  plan.pieces.map(p => p.from > 0.0 || p.to < 1.0)
}

///|
/// For each piece of `members`, whether it is a later piece of a cut line, and then the index of its
/// line's first piece and of the crossing line's, whose names name it.
pub fn later_pieces(
  pieces : Array[Piece],
  members : Array[Member],
) -> Array[(Int32, Int32)?] {
  // Each line's first piece, which has the line's own id.
  let first : Map[Int32, Int32] = Map([])
  for k, p in pieces {
    if !first.contains(p.parent) {
      first[p.parent] = k
    }
  }
  pieces.mapi((k, p) => {
    guard first.get(p.parent) is Some(at) &&
      at != k &&
      members.get(p.parent) is Some(line) &&
      // X follows L's own id and `>`: L's id may hold `>` too.
      p.id.strip_prefix(line.id) is Some(rest) &&
      rest.strip_prefix(">") is Some(x) else {
      return None
    }
    let mut cutter : Int32? = None
    for m, s in members {
      if x == s.id {
        cutter = Some(m)
      }
    }
    match cutter {
      Some(m) => first.get(m).map(c => (at, c))
      None => None
    }
  })
}

///|
/// Each member's line id: a piece's, the line it was cut from, else its own.
pub fn member_lines(members : Array[Member], cutting : Plan?) -> Array[String] {
  match cutting {
    Some(p) =>
      p.pieces.map(piece => {
        members.get(piece.parent).map(s => s.id).unwrap_or(piece.id)
      })
    None => members.map(s => s.id)
  }
}

///|
/// A section's (x, y) in the world.
pub type Axes = (@values.Vec3, @values.Vec3)

///|
/// Each member's section axes. Under Auto (`plan`) sections line up: a member in a sketch plane takes
/// the sketch's normal as up and runs the way its group lays it; members in no sketch plane chained in
/// one plane take that plane's normal, pointing up. Any other member keeps `member_axes`. `turn` is
/// each member's group's turn, `own` what Rotate steps turn it further. Also, for each member Auto runs
/// against its line, its axes running the way the line is drawn, to name its faces by.
pub fn section_axes(
  members : Array[Member],
  planes : Array[MemberPlane],
  plan : Plan?,
  turn : Array[Double],
  own : Array[Double],
  frame_up : UpAxis,
) -> (Array[Axes], Array[Axes?]) raise FrameError {
  let n = members.length()
  let mut ups : Array[@values.Vec3?] = Array::make(n, None)
  let reverse = Array::make(n, false)
  if plan is Some(plan) {
    ups = chain_ups(members, plan.chained)
    for m in 0..<n {
      if planes.get(m) is Some(Some((normal, _))) {
        ups[m] = Some(normal)
      }
    }
    for r in plan.ranks {
      if r.who >= 0 && r.who < n {
        reverse[r.who] = r.reverse
      }
    }
  }
  let axes = []
  let plain : Array[Axes?] = []
  for m, s in members {
    let turn = turn.get(m).unwrap_or(0.0) +
      rem_euclid(own.get(m).unwrap_or(0.0), TAU)
    let lined = match ups[m] {
      Some(up) =>
        group_axes(if reverse[m] { s.a - s.b } else { s.b - s.a }, up, turn)
      None => None
    }
    plain.push(
      match ups[m] {
        Some(up) if reverse[m] && lined is Some(_) =>
          group_axes(s.b - s.a, up, turn)
        _ => None
      },
    )
    let xy = match lined {
      Some(xy) => Some(xy)
      None => member_axes(s.b - s.a, turn, frame_up)
    }
    guard xy is Some(xy) else { raise Invalid("line `\{s.id}` has no length") }
    axes.push(xy)
  }
  (axes, plain)
}

///|
/// Each member's up when it is in a chain of members in no sketch plane that lies in one plane: that
/// plane's normal, pointing up.
fn chain_ups(
  members : Array[Member],
  chained : Array[ChainCorner],
) -> Array[@values.Vec3?] {
  // Each member's chain, as the lowest member in it.
  let chain = Array::makei(members.length(), m => m)
  let root = (m : Int32) => {
    let mut m = m
    while chain.get(m) is Some(p) && p < m {
      m = p
    }
    m
  }
  for c in chained {
    let ra = root(c.a.0)
    let rb = root(c.b.0)
    let hi = if ra > rb { ra } else { rb }
    if hi >= 0 && hi < chain.length() {
      chain[hi] = if ra < rb { ra } else { rb }
    }
  }
  let chains : Map[Int32, Array[Int32]] = Map([])
  for m in 0..<members.length() {
    let r = root(m)
    match chains.get(r) {
      Some(list) => list.push(m)
      None => chains[r] = [m]
    }
  }
  let out : Array[@values.Vec3?] = Array::make(members.length(), None)
  for _, ms in chains {
    if ms.length() < 2 {
      continue
    }
    let points = []
    for m in ms {
      points.push(members[m].a)
      points.push(members[m].b)
    }
    let up = plane_up(points)
    for m in ms {
      out[m] = up
    }
  }
  out
}

///|
/// The unit normal of the one plane `points` lie in, pointing up: +Z, else +Y, else +X. None when they
/// lie along one line, or in no one plane.
fn plane_up(points : Array[@values.Vec3]) -> @values.Vec3? {
  guard points.get(0) is Some(p0) &&
    points.iter().map(p => p - p0).find_first(v => v.len() > CORNER_TOL)
    is Some(v1) &&
    points
    .iter()
    .map(p => v1.cross(p - p0))
    .find_first(c => c.len() > CORNER_TOL * v1.len())
    is Some(n) &&
    n.normalized() is Some(n) else {
    return None
  }
  // `!(… <= tol)`, so a point that isn't finite is in no plane.
  if points.iter().any(p => !((p - p0).dot(n).abs() <= CORNER_TOL)) {
    return None
  }
  let first = [n.z, n.y, n.x]
    .iter()
    .find_first(c => c.abs() > 1.0e-9)
    .unwrap_or(1.0)
  Some(if first < 0.0 { -n } else { n })
}

///|
/// Member m's section plane, square to its line, placed at `p` on it: `at` the profile point that sits
/// on the line.
pub fn placer(axes : Array[Axes], ats : Array[@values.Vec2]) -> Placer {
  (m, p) => {
    section_plane(
      axes.get(m).unwrap_or((axis_x, axis_y)),
      ats.get(m).unwrap_or(zero2),
      p,
    )
  }
}

///|
/// The section plane of axes (x, y) whose profile point `at` sits at `p`.
pub fn section_plane(
  axes : Axes,
  at : @values.Vec2,
  p : @values.Vec3,
) -> @values.Plane {
  let (x, y) = axes
  let origin = p - x.scale(at.x) - y.scale(at.y)
  match @geom.plane_new(origin, x, y) {
    Some(plane) => plane
    None => { origin, x, y, }
  }
}

///|
/// A member's section `plane` and `regions` to build along its line `d`. A member Auto runs against
/// its line is placed with x × y against the line: here its x is turned round and its regions
/// mirrored, the same section in a plane whose x × y runs along the line. The Bool: whether it was.
pub fn along(
  plane : @values.Plane,
  regions : Array[@values.Region2],
  d : @values.Vec3,
) -> (@values.Plane, Array[@values.Region2], Bool) {
  if plane.x.cross(plane.y).dot(d) >= 0.0 {
    (plane, regions, false)
  } else {
    ({ ..plane, x: -plane.x, }, regions.map(mirrored), true)
  }
}

///|
/// How far past its line's end fitted end `f` is built: on an open section out to the far side of the
/// members it fits against, so the fit leaves the end reaching across their open side to the face
/// beyond. A tube's or a bar's ends stay as they were.
fn fit_reach(
  members : Array[Member],
  regions : Array[@values.Region2],
  placed : Placer,
  f : Fit,
) -> Double {
  guard is_open(regions) &&
    members.get(f.who) is Some(s) &&
    end_of(members, f.who, f.at_start) is Some((end, toward)) else {
    return 0.0
  }
  let corners = box_corners(regions)
  // The end is square to the member, so at an angle one side of it trails the line's end.
  let own = placed(f.who, end)
  let sections = corners.map(r => r.map(q => own.to_world(q)))
  let mut reach = 0.0
  for t in f.against {
    guard members.get(t) is Some(other) else { continue }
    let at = closest_on_segments(end, end, other.a, other.b).1
    let plane = placed(t, at)
    for r in corners {
      if reach_through_box(end, toward, sections, r.map(q => plane.to_world(q)))
        is Some(d) {
        reach = fmax(reach, d)
      }
    }
  }
  // Never more than the member's own length: a far side that far off is no joint this end makes.
  if @values.is_finite(reach) {
    clamp(reach, 0.0, s.a.dist(s.b))
  } else {
    0.0
  }
}

///|
/// Auto's ends, as `corner_ends` gives stage 1's, and the ends cut to fit, in laying order: its
/// corners jointed by the table or by their override; its chained corners as stage 1 finishes them;
/// its fits.
pub fn auto_ends(
  members : Array[Member],
  regions : Array[@values.Region2],
  placed : Placer,
  plan : Plan,
  tie : DrawnLines,
  coped : Bool,
  gap : Double,
) -> (CornerEnds, Array[Fit]) raise FrameError {
  let out = CornerEnds::none(members.length())
  let fits = plan.fits.copy()
  // The longer member only works out the Flip that keeps `long` through: any length does.
  let length = segment_length(members)
  let cuts = (c : Corner, kind : CornerType, flip : Bool, g : Double) => {
    corner_cuts(
      kind,
      flip,
      g,
      c,
      members,
      length,
      placed,
      regions,
      tie.sketch_x,
      tie.drawn,
    )
  }
  for ac in plan.corners {
    let c : Corner = { point: ac.point, ends: (ac.long, ac.short), }
    let inside = interior(members, c)
    // In line: both left square, whatever the joint. A Free corner is not jointed here either.
    if inside > PI - to_radians(IN_LINE_DEG) ||
      (ac.kind == Auto && ac.joint == Free) {
      continue
    }
    if !ac.kind.is_none() && inside < to_radians(MIN_INTERIOR_DEG) {
      raise corner_error(c.point, "too sharp to finish")
    }
    // corner_cuts runs a butt's longer member through, then Flip swaps it; `long` already is the one to
    // run through, so ask for whichever Flip keeps it.
    let flip = !first_runs_through(members, c, length, tie.sketch_x, tie.drawn)
    let g = ac.gap.unwrap_or(gap)
    let (butt, made) = match (ac.kind, ac.joint) {
      (Auto, AngledButt) =>
        (false, (angled_butt_cuts(c, ac.long.0, ac.short.0, members, g), None))
      (Auto, Mitred) => (false, cuts(c, Mitre, flip, g))
      (Auto, _) =>
        if ac.coped.unwrap_or(coped) {
          (true, cuts(c, CopedButt, flip, g))
        } else {
          // A butt: the long tube runs through, cut as stage 1's T; the short one is cut to fit it.
          let (through, _) = cuts(c, Butt, flip, g)
          fits.push({
            who: ac.short.0,
            at_start: ac.short.1,
            against: [ac.long.0],
            gap: ac.gap,
            coped: ac.coped,
          })
          (true, (through[:@cmp.minimum(1, through.length())].to_owned(), None))
        }
      (kind, _) =>
        (kind.flips(), cuts(c, kind.coped(ac.coped.unwrap_or(coped)), flip, g))
    }
    add_corner(out, c, butt, made, members, regions, placed, g)
  }
  // Members in no group plane, chained: mitred, or as their override says, by stage 1's rules.
  for ch in plan.chained {
    guard end_of(members, ch.a.0, ch.a.1) is Some((pa, _)) &&
      end_of(members, ch.b.0, ch.b.1) is Some((pb, _)) else {
      continue
    }
    let c : Corner = { point: (pa + pb).scale(0.5), ends: (ch.a, ch.b), }
    let g = ch.gap.unwrap_or(gap)
    let made = cuts(c, ch.kind.coped(ch.coped.unwrap_or(coped)), ch.flip, g)
    add_corner(out, c, ch.kind.flips(), made, members, regions, placed, g)
  }
  let place = laid_places(members, tie, Some(plan))
  let fits = stable_sort(fits, (p, q) => {
    place.get(p.who).unwrap_or(LAST).compare(place.get(q.who).unwrap_or(LAST))
  })
  reach_out(out, members, regions, placed, fits)
  (out, fits)
}

///|
/// The ends a frame doesn't joint within itself, which Fit Ends fits to tubes laid before: (member, at
/// its start, whether it is a free end, fitted to this frame's own members too). Under Auto (`plan`):
/// every end but those of a jointed corner or a chained one; the ends its plan fits are not free. Under
/// Mitre, Butt and Coped: the ends at no corner, free, and those fitted, not free. Under None: none.
pub fn unjointed_ends(
  corner : CornerType,
  members : Array[Member],
  plan : Plan?,
  tie : DrawnLines,
) -> Array[(Int32, Bool, Bool)] {
  if corner.is_none() {
    return []
  }
  let jointed : Set[End] = Set([])
  let fitted : Set[End] = Set([])
  let fits = match plan {
    Some(plan) if corner == Auto => {
      for c in plan.corners {
        if c.joint != Free || c.kind != Auto {
          jointed.insert(c.long)
          jointed.insert(c.short)
        }
      }
      for c in plan.chained {
        jointed.insert(c.a)
        jointed.insert(c.b)
      }
      plan.fits
    }
    crossing => {
      let (crowded, fits) = stage_fits(members, tie, crossing)
      for list in [find_corners(members), crowded] {
        for c in list {
          jointed.insert(c.ends.0)
          jointed.insert(c.ends.1)
        }
      }
      fits
    }
  }
  for f in fits {
    fitted.insert((f.who, f.at_start))
  }
  let out = []
  for m in 0..<members.length() {
    for at_start in [true, false] {
      if !jointed.contains((m, at_start)) {
        out.push((m, at_start, !fitted.contains((m, at_start))))
      }
    }
  }
  out
}

///|
/// How far the section `regions` reaches from the point `at` that lies on a member's line, at most:
/// its outlines' line ends, arcs' centres plus radii and curves' control points. Infinite when a number
/// isn't finite.
pub fn section_reach(
  regions : Array[@values.Region2],
  at : @values.Vec2,
) -> Double {
  let far = (pts : Array[@values.Vec2]) => {
    pts.fold(init=0.0, (d, p) => fmax(d, p.dist2(at)))
  }
  let mut most = 0.0
  for region in regions {
    for g in region.outer.segs {
      let r = match g {
        Line(a~, b~) => far([a, b])
        Arc(center~, radius~, ..) => center.dist2(at) + radius.abs()
        Cubic(p0~, p1~, p2~, p3~) => far([p0, p1, p2, p3])
        // A rational quadratic of positive weight lies in its control points' hull.
        Conic(a~, apex~, b~, w~) =>
          if w > 0.0 {
            far([a, apex, b])
          } else {
            @double.infinity
          }
        Bezier(p) => far(p)
      }
      most = if @values.is_finite(r) { fmax(most, r) } else { @double.infinity }
    }
  }
  most
}
