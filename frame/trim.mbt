// Straight members trimmed: where a member's middle line is and where its ends cross it, the plane an end
// moves to, and the range its section is extruded over before slanted ends are cut. Ported from
// `crates/feature-frames/src/prism_member.rs`, `ops/frame_trim.rs`, and what they use of `frame_data.rs`
// and `frames_api.rs`.

///|
/// A straight member laid out: its section's plane at the line's start (`x × y` along the line), the line's
/// unit direction and length, and the section's box in the plane's coordinates.
#derive(Eq, @debug.Debug)
pub(all) struct StraightMember {
  frame : @values.Plane
  dir : @values.Vec3
  length : Double
  lo : @values.Vec2
  hi : @values.Vec2
}

///|
/// Which end of a member moves.
#derive(Eq, @debug.Debug)
pub(all) enum MovedEnd {
  Nearer
  Start
  End
}

///|
/// A side of a member's section box, in its plane's x and y (`Right` is +x, `Top` +y).
#derive(Eq, @debug.Debug)
pub(all) enum MemberSide {
  Right
  Left
  Top
  Bottom
}

///|
/// A member's middle line: its point at the line's start, where each end crosses it, and the length between.
#derive(Eq, @debug.Debug)
pub(all) struct MemberAxis {
  centre : @values.Vec3
  t0 : Double
  t1 : Double
  length : Double
}

///|
/// Where an end is cut: a point on its plane and the unit normal, out of the member.
#derive(Eq, @debug.Debug)
pub(all) struct EndPlane {
  origin : @values.Vec3
  normal : @values.Vec3
}

///|
/// The range a member's section is extruded over, and which ends are then cut at a slant.
#derive(Eq, @debug.Debug)
pub(all) struct MemberExtent {
  from : Double
  to : Double
  cut : (Bool, Bool)
}

///|
/// Why a member can't be trimmed.
#derive(Eq, @debug.Debug)
pub(all) enum MemberRefusal {
  Degenerate
  RunsAlong
  WrongWay
  TooFar
  EndsCross
  FacesAway
}

///|
pub(all) suberror MemberRefused {
  MemberRefused(MemberRefusal)
}

///|
/// Why a trim is refused: a member's own reason (`target` none: the trimmed member's), two targets that
/// move one end, or none that meets the member.
#derive(Eq, @debug.Debug)
pub(all) enum TrimRefusal {
  Member(target~ : Int32?, why~ : MemberRefusal)
  SameEnd(first~ : Int32, second~ : Int32, end~ : Int32)
  MeetsNone
}

///|
pub(all) suberror TrimRefused {
  TrimRefused(TrimRefusal)
}

///|
/// The ends (start, end) of a member: the plane each is cut in, its normal out of the member, or square at
/// the line's end.
pub type MemberEnds = (@values.Plane?, @values.Plane?)

///|
/// What a member is trimmed to.
pub(all) enum TrimTarget {
  Side(target~ : StraightMember, ends~ : MemberEnds, side~ : MemberSide?)
  ToPlane(@values.Plane)
  ToPoint(@values.Vec3)
  ToLine(at~ : @values.Vec3, along~ : @values.Vec3)
}

///|
/// Where a member is run on to be coped to a body: the end run on, its cut, a point of the member that is
/// kept and one past the target that isn't.
#derive(Eq, @debug.Debug)
pub(all) struct RunOn {
  which : Int32
  cut : EndPlane
  keep : @values.Vec3
  past : @values.Vec3
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{len2 as sq3, unitized as unit3}

///|
extend @values.Plane with @geom.PlaneGeom::{
  normal as normal_of,
  to_local as local_of,
}

///|
/// A squared length below this is no length.
const ZERO_SQ : Double = 1.0e-24

///|
const ZERO : Double = 1.0e-12

///|
/// A plane meets a member when its normal leans at least this far (the cosine) from square to the member's
/// line.
const MIN_CROSSING : Double = 1.0e-6

///|
/// Farthest (mm) an end may move from its line's start.
pub const MAX_REACH : Double = 1.0e6

///|
/// Shortest (mm) a member may be along any line through its section.
const MIN_LENGTH : Double = 1.0e-6

///|
/// How far a member's frame axes and direction may be from unit length, and its axes from square.
const FRAME_TOLERANCE : Double = 1.0e-9

///|
/// Two lines are alongside each other when the squared sine of the angle between them is at most this.
const ALONGSIDE : Double = 1.0e-12

///|
/// How far along `dir` from `p` the line crosses the plane through `o` with normal `n`.
fn line_plane(
  p : @values.Vec3,
  dir : @values.Vec3,
  o : @values.Vec3,
  n : @values.Vec3,
) -> Double? {
  if !(dir.sq3() >= ZERO_SQ && n.sq3() >= ZERO_SQ) {
    return None
  }
  let plane_d = -n.dot(o)
  let largest = if dir.x.abs() > dir.y.abs() {
    dir.x.abs()
  } else {
    dir.y.abs()
  }
  let largest = if dir.z.abs() > largest { dir.z.abs() } else { largest }
  let tol = ZERO * largest + ZERO_SQ
  let denom = dir.dot(n)
  if denom.abs() < tol {
    return None
  }
  Some(-(plane_d + p.dot(n)) / denom)
}

///|
/// Where the lines `p1 + t1 d1` and `p2 + t2 d2` come closest, as `(t1, t2)`.
fn lines_closest(
  p1 : @values.Vec3,
  d1 : @values.Vec3,
  p2 : @values.Vec3,
  d2 : @values.Vec3,
) -> (Double, Double)? {
  if d1.sq3() < ZERO_SQ || d2.sq3() < ZERO_SQ {
    return None
  }
  let cross = d1.cross(d2)
  if cross.sq3() < ZERO_SQ {
    return None
  }
  guard cross.unit3() is Some(cross) &&
    cross.cross(d1).unit3() is Some(plane1) &&
    cross.cross(d2).unit3() is Some(plane2) &&
    line_plane(p1, d1, p2, plane2) is Some(t1) &&
    line_plane(p2, d2, p1, plane1) is Some(t2) else {
    return None
  }
  Some((t1, t2))
}

///|
fn finite3(v : @values.Vec3) -> Bool {
  v.is_finite()
}

///|
/// The member along the line from `start` to `end`, its section in `frame` with the box `lo`..`hi`.
pub fn StraightMember::along(
  frame : @values.Plane,
  start : @values.Vec3,
  end : @values.Vec3,
  lo : @values.Vec2,
  hi : @values.Vec2,
) -> StraightMember raise MemberRefused {
  guard (end - start).unit3() is Some(dir) else {
    raise MemberRefused(Degenerate)
  }
  StraightMember::from_parts(frame, dir, start.dist(end), lo, hi)
}

///|
/// A member from its fields as given, checked: every number finite, the axes and `dir` unit and square,
/// the length above zero and the box not empty.
pub fn StraightMember::from_parts(
  frame : @values.Plane,
  dir : @values.Vec3,
  length : Double,
  lo : @values.Vec2,
  hi : @values.Vec2,
) -> StraightMember raise MemberRefused {
  let finite = finite3(frame.origin) &&
    finite3(frame.x) &&
    finite3(frame.y) &&
    [length, lo.x, lo.y, hi.x, hi.y].iter().all(x => @values.is_finite(x))
  let unit = (v : @values.Vec3) => (v.len() - 1.0).abs() <= FRAME_TOLERANCE
  let square = frame.x.dot(frame.y).abs() <= FRAME_TOLERANCE
  if !(finite &&
    unit(frame.x) &&
    unit(frame.y) &&
    square &&
    unit(dir) &&
    length > 0.0 &&
    lo.x <= hi.x &&
    lo.y <= hi.y) {
    raise MemberRefused(Degenerate)
  }
  { frame, dir, length, lo, hi, }
}

///|
/// How far along `dir` from `p` the line crosses the plane through `o` with normal `n`.
fn crossing_at(
  dir : @values.Vec3,
  p : @values.Vec3,
  o : @values.Vec3,
  n : @values.Vec3,
) -> Double raise MemberRefused {
  if !(n.dot(dir).abs() >= MIN_CROSSING) {
    raise MemberRefused(RunsAlong)
  }
  match line_plane(p, dir, o, n) {
    Some(t) => t
    None => raise MemberRefused(RunsAlong)
  }
}

///|
/// The middle line of `m` and where its ends cross it.
pub fn StraightMember::axis(
  m : StraightMember,
  ends : MemberEnds,
) -> MemberAxis raise MemberRefused {
  let middle = v2((m.lo.x + m.hi.x) * 0.5, (m.lo.y + m.hi.y) * 0.5)
  let centre = m.frame.to_world(middle)
  let t0 = match ends.0 {
    None => 0.0
    Some(plane) => crossing_at(m.dir, centre, plane.origin, plane.normal_of())
  }
  let t1 = match ends.1 {
    None => m.length
    Some(plane) => crossing_at(m.dir, centre, plane.origin, plane.normal_of())
  }
  { centre, t0, t1, length: t1 - t0, }
}

///|
/// How far along the line an end's plane is at each corner of the section box.
fn StraightMember::reach(
  m : StraightMember,
  end : @values.Plane?,
  default : Double,
  start : Bool,
) -> Array[Double] raise MemberRefused {
  guard end is Some(plane) else { return [default, default, default, default] }
  let o = plane.origin
  let n = plane.normal_of()
  let nd = n.dot(m.dir)
  if !(finite3(n) && finite3(o) && nd.abs() >= MIN_CROSSING) ||
    (nd < 0.0) != start {
    raise MemberRefused(WrongWay)
  }
  let out = []
  for c in [m.lo, v2(m.hi.x, m.lo.y), m.hi, v2(m.lo.x, m.hi.y)] {
    let corner = m.frame.to_world(c)
    guard line_plane(corner, m.dir, o, n) is Some(t) else {
      raise MemberRefused(WrongWay)
    }
    out.push(t)
  }
  out
}

///|
/// The range `m`'s section is extruded over for its ends, and which ends are cut at a slant. The ends must
/// leave the whole section between them.
pub fn StraightMember::extent(
  m : StraightMember,
  ends : MemberEnds,
) -> MemberExtent raise MemberRefused {
  let s = m.reach(ends.0, 0.0, true)
  let e = m.reach(ends.1, m.length, false)
  for t in [..s, ..e] {
    if !(@values.is_finite(t) && t.abs() <= MAX_REACH) {
      raise MemberRefused(TooFar)
    }
  }
  for i, a in s {
    if !(e[i] - a > MIN_LENGTH) {
      raise MemberRefused(EndsCross)
    }
  }
  let span = (ts : Array[Double]) => {
    let mut lo = @double.infinity
    let mut hi = @double.neg_infinity
    for t in ts {
      lo = fmin(lo, t)
      hi = fmax(hi, t)
    }
    if hi - lo > 1.0e-9 * (1.0 + lo.abs()) {
      (lo, hi, true)
    } else {
      (lo, lo, false)
    }
  }
  let (s_lo, s_hi, s_cut) = span(s)
  let (e_lo, e_hi, e_cut) = span(e)
  // A slanted end: the section runs past it, so the cut in its plane meets material everywhere.
  let from = if s_cut { s_lo - (s_hi - s_lo) - 1.0 } else { s_lo }
  let to = if e_cut { e_hi + (e_hi - e_lo) + 1.0 } else { e_hi }
  { from, to, cut: (s_cut, e_cut), }
}

///|
/// The end (0 the start, 1 the end) that moves to a target crossing the member at `t`.
fn which_end(t : Double, axis : MemberAxis, end : MovedEnd) -> Int32 {
  match end {
    Start => 0
    End => 1
    Nearer => if (t - axis.t0).abs() > (t - axis.t1).abs() { 1 } else { 0 }
  }
}

///|
fn StraightMember::cut_at(
  m : StraightMember,
  axis : MemberAxis,
  end : MovedEnd,
  o : @values.Vec3,
  n : @values.Vec3,
  gap : Double,
) -> (Int32, EndPlane)? {
  let t = crossing_at(m.dir, axis.centre, o, n) catch { _ => return None }
  let which = which_end(t, axis, end)
  // The member stays on the side its kept end is: the normal turned towards it.
  let keep = if which == 0 { m.dir } else { -m.dir }
  guard n.unit3() is Some(n) else { return None }
  let n = if n.dot(keep) < 0.0 { -n } else { n }
  Some((which, { origin: o + n.scale(gap), normal: -n, }))
}

///|
/// The end that moves to `plane`, and where it is then cut: `gap` short of it. None when the member runs
/// along it.
pub fn StraightMember::to_plane(
  m : StraightMember,
  axis : MemberAxis,
  end : MovedEnd,
  plane : @values.Plane,
  gap : Double,
) -> (Int32, EndPlane)? {
  m.cut_at(axis, end, plane.origin, plane.normal_of(), gap)
}

///|
/// The end that moves to the plane square to the member through `at`.
pub fn StraightMember::to_point(
  m : StraightMember,
  axis : MemberAxis,
  end : MovedEnd,
  at : @values.Vec3,
  gap : Double,
) -> (Int32, EndPlane)? {
  m.cut_at(axis, end, at, m.dir, gap)
}

///|
/// The end that moves to the plane through a line that comes nearest square to the member.
pub fn StraightMember::to_line(
  m : StraightMember,
  axis : MemberAxis,
  end : MovedEnd,
  at : @values.Vec3,
  along : @values.Vec3,
  gap : Double,
) -> (Int32, EndPlane)? raise MemberRefused {
  guard along.unit3() is Some(along) else { raise MemberRefused(Degenerate) }
  let n = m.dir - along.scale(m.dir.dot(along))
  if !(n.len() >= MIN_CROSSING) {
    raise MemberRefused(RunsAlong)
  }
  m.cut_at(axis, end, at, n, gap)
}

///|
/// How far to move copies of a coping target so that together they stand `gap` off each of its flat faces
/// (unit outward `normals`) and off each corner between two of them.
pub fn cope_gap_moves(
  normals : Array[@values.Vec3],
  gap : Double,
) -> Array[@values.Vec3] {
  let distinct : Array[@values.Vec3] = []
  for n in normals {
    if finite3(n) && !distinct.iter().any(d => d.dot(n) > 1.0 - 1.0e-9) {
      distinct.push(n)
    }
  }
  let moves = distinct.map(n => n.scale(gap))
  for i, a in distinct {
    for j in (i + 1)..<distinct.length() {
      let b = distinct[j]
      let c = a.dot(b)
      if c > -0.5 {
        moves.push((a + b).scale(gap / (1.0 + c)))
      }
    }
  }
  moves
}

///|
/// The end of `m` run on past a body whose box runs `lo` to `hi`, to be coped to it: the end nearer the
/// box's middle, or the one asked for, a section's reach past the box's far corners, never shortened.
/// `inside` is a point in the section's material.
pub fn StraightMember::run_on(
  m : StraightMember,
  ends : MemberEnds,
  end : MovedEnd,
  lo : @values.Vec3,
  hi : @values.Vec3,
  inside : @values.Vec2,
) -> RunOn raise MemberRefused {
  let axis = m.axis(ends)
  let along = (p : @values.Vec3) => (p - axis.centre).dot(m.dir)
  let ts = []
  for z in [lo.z, hi.z] {
    for y in [lo.y, hi.y] {
      for x in [lo.x, hi.x] {
        ts.push(along(v3(x, y, z)))
      }
    }
  }
  let middle = v3((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, (lo.z + hi.z) * 0.5)
  let which = which_end(along(middle), axis, end)
  let reach = v2(m.hi.x - m.lo.x, m.hi.y - m.lo.y).len2()
  let (t, out) = if which == 0 {
    (ts.iter().fold(init=axis.t0, fmin) - reach, -m.dir)
  } else {
    (ts.iter().fold(init=axis.t1, fmax) + reach, m.dir)
  }
  let inward = fmin(reach, axis.length * 0.5)
  let (keep, past) = if which == 0 {
    (axis.t1 - inward, t + reach * 0.5)
  } else {
    (axis.t0 + inward, t - reach * 0.5)
  }
  let at = (level : Double) => {
    m.frame.to_world(inside) + m.frame.normal_of().scale(level)
  }
  {
    which,
    cut: { origin: axis.centre + m.dir.scale(t), normal: out, },
    keep: at(keep),
    past: at(past),
  }
}

///|
/// The end of `m` that butts against a side of `target`, and where it is then cut: `gap` short of that side.
/// No side asked for: the side `m`'s kept end lies beyond. None when `m`'s middle line runs alongside
/// `target`, or misses its section or its length.
pub fn StraightMember::butt(
  m : StraightMember,
  axis : MemberAxis,
  end : MovedEnd,
  target : StraightMember,
  target_axis : MemberAxis,
  side : MemberSide?,
  gap : Double,
) -> (Int32, EndPlane)? raise MemberRefused {
  let d = m.dir
  let td = target.dir
  if !(d.cross(td).sq3() > ALONGSIDE) {
    return None
  }
  guard lines_closest(axis.centre, d, target_axis.centre, td) is Some((t, s)) else {
    return None
  }
  // That point must lie in the target's section and along its length.
  let uv = target.frame.local_of(axis.centre + d.scale(t))
  let size = v2(target.hi.x - target.lo.x, target.hi.y - target.lo.y).len2()
  let tol = 1.0e-6 * (1.0 + size + target.length)
  let inside = uv.x >= target.lo.x - tol &&
    uv.x <= target.hi.x + tol &&
    uv.y >= target.lo.y - tol &&
    uv.y <= target.hi.y + tol &&
    s >= target_axis.t0 - tol &&
    s <= target_axis.t1 + tol
  if !inside {
    return None
  }
  let which = which_end(t, axis, end)
  let keep = if which == 0 { d } else { -d }
  let o = target.frame.origin
  let x = target.frame.x
  let y = target.frame.y
  let sides = [
    (MemberSide::Right, x, o + x.scale(target.hi.x)),
    (MemberSide::Left, -x, o + x.scale(target.lo.x)),
    (MemberSide::Top, y, o + y.scale(target.hi.y)),
    (MemberSide::Bottom, -y, o + y.scale(target.lo.y)),
  ]
  let mut pick = sides[0]
  for i, one in sides {
    match side {
      Some(want) => if one.0 == want { pick = one }
      // Rust's `max_by` keeps the last of equals
      None =>
        if i > 0 && total_cmp(one.1.dot(keep), pick.1.dot(keep)) >= 0 {
          pick = one
        }
    }
  }
  let (_, n, q) = pick
  if !(n.dot(keep) >= MIN_CROSSING) {
    raise MemberRefused(FacesAway)
  }
  // The cut faces out of the member: back towards the target.
  n.unit3().map(n => (which, { origin: q + n.scale(gap), normal: -n, }))
}

///|
/// Where the ends of `m`, now as `ends`, are cut after trimming it to `targets`: none for an end no target
/// moves.
pub fn StraightMember::trim(
  m : StraightMember,
  ends : MemberEnds,
  end : MovedEnd,
  targets : Array[TrimTarget],
  gap : Double,
) -> (EndPlane?, EndPlane?) raise TrimRefused {
  let axis = m.axis(ends) catch {
    MemberRefused(why) => raise TrimRefused(Member(target=None, why~))
  }
  let out : FixedArray[EndPlane?] = [None, None]
  let by : FixedArray[Int32?] = [None, None]
  for k, target in targets {
    let cut = try {
      match target {
        Side(target~, ends=target_ends, side~) =>
          m.butt(axis, end, target, target.axis(target_ends), side, gap)
        ToPlane(plane) => m.to_plane(axis, end, plane, gap)
        ToPoint(at) => m.to_point(axis, end, at, gap)
        ToLine(at~, along~) => m.to_line(axis, end, at, along, gap)
      }
    } catch {
      MemberRefused(why) => raise TrimRefused(Member(target=Some(k), why~))
    }
    guard cut is Some((which, cut)) else { continue }
    if by[which] is Some(first) {
      raise TrimRefused(SameEnd(first~, second=k, end=which))
    }
    by[which] = Some(k)
    out[which] = Some(cut)
  }
  if by[0] is None && by[1] is None {
    raise TrimRefused(MeetsNone)
  }
  (out[0], out[1])
}
