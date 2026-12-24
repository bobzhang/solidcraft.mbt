// Ported from crates/doc/src/frame_corners.rs: where exactly two members of a frame end, and the
// planes their ends are cut on. Pure geometry: the members are built long enough (`extension`) and
// cut by the caller. The records as a design holds them (`CornerOverride`, `MemberRef`) are read in
// build/. The counting probes of the original's tests are left out.
//
// At corner P each member's direction away from P is `w`. Mitre cuts both on the bisecting plane;
// Butt runs one member, T, through, cut flush with the other's outer face, and cuts the other, U,
// at T's near face; Coped Butt cuts T as Butt and leaves U to be coped to T's shape.

///|
/// A straight member: its id and its line's ends.
#derive(Eq, @debug.Debug)
pub(all) struct Member {
  id : String
  a : @values.Vec3
  b : @values.Vec3
}

///|
/// How two members are finished where they meet.
#derive(Eq, @debug.Debug)
pub(all) enum CornerType {
  /// The original's `None`: ends left square.
  Plain
  /// Each corner is finished by its angle.
  Auto
  Mitre
  Butt
  /// Not offered: an older build's Coped, read as Butt with the frame-wide Coped; and inside the
  /// build, a Butt of a Coped frame.
  CopedButt
}

///|
/// Whether the member order means anything: which member runs through.
pub fn CornerType::flips(self : CornerType) -> Bool {
  self is (Auto | Butt | CopedButt)
}

///|
/// How a corner of this type is cut on a frame that copes: a Butt as Coped Butt, any other type
/// as it is.
pub fn CornerType::coped(self : CornerType, coped : Bool) -> CornerType {
  if coped && self == Butt {
    CopedButt
  } else {
    self
  }
}

///|
/// An override as the build reads it: its lines in order, its type, whether its first line is not
/// the one the rules put first, and its weld gap (mm).
#derive(Eq, @debug.Debug)
pub(all) struct Override {
  members : Array[String]
  corner : CornerType
  flip : Bool
  gap : Double
  /// Whether a butt here is coped; none: the frame's Coped.
  coped : Bool?
}

///|
/// The largest weld gap (mm).
pub const MAX_GAP : Double = 1000.0

///|
/// Weld gap `g` (mm) when it is 0…`MAX_GAP`; else why not, `what` naming it.
pub fn checked_gap(g : Double, what : String) -> Double raise FrameError {
  if g >= 0.0 && g <= MAX_GAP {
    g
  } else {
    raise Invalid("\{what} must be 0…1000 mm, not \{plain(g)} mm")
  }
}

///|
/// How close (mm) two line ends must be to meet.
pub const CORNER_TOL : Double = 0.001

///|
/// Members within this length (mm) of each other are equally long.
const EQUAL_LENGTH : Double = 1.0

///|
/// Members within this angle (degrees) of a straight run on are in line: nothing to cut.
pub const IN_LINE_DEG : Double = 0.01

///|
/// The sharpest interior angle (degrees) a corner can be finished at.
pub const MIN_INTERIOR_DEG : Double = 5.0

///|
/// One end of a member: which member, and whether its line starts there.
pub type End = (Int32, Bool)

///|
/// Where exactly two members end.
#derive(Eq, @debug.Debug)
pub(all) struct Corner {
  point : @values.Vec3
  ends : (End, End)
}

///|
/// A cut keeps the side where dot(X - origin, normal) >= 0.
#derive(Eq, @debug.Debug)
pub(all) struct Cut {
  origin : @values.Vec3
  normal : @values.Vec3
}

///|
/// `cut` moved `by` (mm) into the side it keeps: a welded end set back for its weld gap.
fn Cut::set_back(self : Cut, by : Double) -> Cut {
  if by > 0.0 {
    { origin: self.origin + self.normal.scale(by), normal: self.normal, }
  } else {
    self
  }
}

///|
/// The points where exactly two members end and no third member ends or passes, ordered by the
/// lower member index, then the other.
pub fn find_corners(members : Array[Member]) -> Array[Corner] {
  let corners : Array[Corner] = []
  for m in meetings(members) {
    if m.1 is [a, b] {
      corners.push({ point: m.0, ends: (a, b), })
    }
  }
  stable_sort(corners, (p, q) => {
    let ((a, sa), (b, sb)) = p.ends
    let ((c, sc), (d, sd)) = q.ends
    let by = a.compare(c)
    if by != 0 {
      return by
    }
    let by = b.compare(d)
    if by != 0 {
      return by
    }
    let by = sa.compare(sc)
    if by != 0 {
      return by
    }
    sb.compare(sd)
  })
}

///|
/// The points where three or more members end and no other member ends or passes, each with its
/// ends by member index.
pub fn find_crowded(
  members : Array[Member],
) -> Array[(@values.Vec3, Array[End])] {
  meetings(members).filter(m => m.1.length() >= 3)
}

///|
/// Coordinates beyond this (mm), or not finite, are never indexed: they are tested one by one.
const INDEX_LIMIT : Double = 1.0e6

///|
/// A box's slack on every side and a grid cell's size: twice `CORNER_TOL`, so that rounding in a
/// distance test never separates two points the test would join.
const INDEX_SLACK : Double = 0.002

///|
fn indexable(p : @values.Vec3) -> Bool {
  p.x.abs() <= INDEX_LIMIT &&
  p.y.abs() <= INDEX_LIMIT &&
  p.z.abs() <= INDEX_LIMIT
}

///|
pub fn dist_to_seg(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Double {
  @geom.Vec3Geom::dist_to_segment(p, a, b)
}

///|
fn low(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @geom.Vec3Geom::min(a, b)
}

///|
fn high(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @geom.Vec3Geom::max(a, b)
}

///|
/// The members' boxes, sorted by their lowest x with the running highest x, to find the members a
/// point may be within `CORNER_TOL` of without testing them all.
struct SegmentIndex {
  /// (lowest corner, highest corner, member) of the indexable members, by lowest x then member.
  boxes : Array[(@values.Vec3, @values.Vec3, Int32)]
  /// `boxes[..=k]`'s highest x.
  highest : Array[Double]
  /// The members with an end not indexable: always candidates.
  wild : Array[Int32]
  count : Int32
}

///|
pub fn SegmentIndex::of(members : Array[Member]) -> SegmentIndex {
  let boxes = []
  let wild = []
  for m, s in members {
    if indexable(s.a) && indexable(s.b) {
      boxes.push((low(s.a, s.b), high(s.a, s.b), m))
    } else {
      wild.push(m)
    }
  }
  let boxes = stable_sort(boxes, (p, q) => {
    let c = total_cmp(p.0.x, q.0.x)
    if c != 0 {
      c
    } else {
      p.2.compare(q.2)
    }
  })
  let mut top = @double.neg_infinity
  let highest = boxes.map(b => {
    top = fmax(top, b.1.x)
    top
  })
  { boxes, highest, wild, count: members.length(), }
}

///|
/// The members, in index order, whose line may be within `CORNER_TOL` of `p`: every one that is,
/// and some that are not. A point not indexable gets them all.
pub fn SegmentIndex::near(
  self : SegmentIndex,
  p : @values.Vec3,
) -> Array[Int32] {
  guard indexable(p) else { return Array::makei(self.count, i => i) }
  let hi = partition_point(self.boxes, b => b.0.x <= p.x + INDEX_SLACK)
  let lo = partition_point(self.highest, top => top < p.x - INDEX_SLACK)
  let out = []
  for k in lo..<hi {
    let b = self.boxes[k]
    if b.1.x >= p.x - INDEX_SLACK &&
      b.1.y >= p.y - INDEX_SLACK &&
      b.0.y <= p.y + INDEX_SLACK &&
      b.1.z >= p.z - INDEX_SLACK &&
      b.0.z <= p.z + INDEX_SLACK {
      out.push(b.2)
    }
  }
  out.append(self.wild)
  out.sort()
  out
}

///|
/// Points in a grid of cells, to find the ones near another without testing them all.
struct PointGrid {
  cells : Map[(Int64, Int64, Int64), Array[Int32]]
  /// The points not indexable: always candidates.
  wild : Array[Int32]
  count : Int32
}

///|
fn cell_of(p : @values.Vec3, size : Double) -> (Int64, Int64, Int64) {
  (
    (p.x / size).floor().to_int64(),
    (p.y / size).floor().to_int64(),
    (p.z / size).floor().to_int64(),
  )
}

///|
/// The points filed in the cell `c` or one next to it.
fn around_cell(
  cells : Map[(Int64, Int64, Int64), Array[Int32]],
  c : (Int64, Int64, Int64),
) -> Array[Int32] {
  let out = []
  for dx in -1..<2 {
    for dy in -1..<2 {
      for dz in -1..<2 {
        let key = (
          c.0 + dx.to_int64(),
          c.1 + dy.to_int64(),
          c.2 + dz.to_int64(),
        )
        if cells.get(key) is Some(hits) {
          out.append(hits)
        }
      }
    }
  }
  out
}

///|
fn file_in(
  cells : Map[(Int64, Int64, Int64), Array[Int32]],
  c : (Int64, Int64, Int64),
  k : Int32,
) -> Unit {
  match cells.get(c) {
    Some(l) => l.push(k)
    None => cells[c] = [k]
  }
}

///|
pub fn PointGrid::of(points : Array[@values.Vec3]) -> PointGrid {
  let cells = Map([])
  let wild = []
  for k, p in points {
    if indexable(p) {
      file_in(cells, cell_of(p, INDEX_SLACK), k)
    } else {
      wild.push(k)
    }
  }
  { cells, wild, count: points.length(), }
}

///|
/// The points, in index order, that may be within `CORNER_TOL` of `p`.
pub fn PointGrid::near(self : PointGrid, p : @values.Vec3) -> Array[Int32] {
  guard indexable(p) else { return Array::makei(self.count, i => i) }
  let out = self.wild.copy()
  out.append(around_cell(self.cells, cell_of(p, INDEX_SLACK)))
  out.sort()
  out
}

///|
/// The points where two or more ends of different members meet, each end there within
/// `CORNER_TOL` of every other and of no end elsewhere, and no other member passes: each point
/// (the mean of its ends) with its ends by member index.
fn meetings(members : Array[Member]) -> Array[(@values.Vec3, Array[End])] {
  let ends : Array[(Int32, Bool, @values.Vec3)] = []
  for m, s in members {
    if s.a.is_finite() {
      ends.push((m, true, s.a))
    }
    if s.b.is_finite() {
      ends.push((m, false, s.b))
    }
  }
  let grid = Map([])
  for k, e in ends {
    file_in(grid, cell_of(e.2, CORNER_TOL), k)
  }
  // End k and the ends near it, sorted.
  let with_near = (k : Int32, p : @values.Vec3) => {
    let out = [k]
    for j in around_cell(grid, cell_of(p, CORNER_TOL)) {
      if j != k && ends[j].2.dist(p) <= CORNER_TOL {
        out.push(j)
      }
    }
    out.sort()
    out
  }
  let index = SegmentIndex::of(members)
  let out = []
  for i, e in ends {
    let here = with_near(i, e.2)
    // Each point once, from its first end; every end there near exactly the others.
    if here.length() < 2 || here[0] != i {
      continue
    }
    if here.iter().any(j => j != i && with_near(j, ends[j].2) != here) {
      continue
    }
    let at = here.map(j => ends[j])
    // A member with both ends here has no length: no corner.
    let mut twice = false
    let mut sum = at[0].2
    for k in 1..<at.length() {
      if at[k - 1].0 == at[k].0 {
        twice = true
      }
      sum = sum + at[k].2
    }
    if twice {
      continue
    }
    let point = sum.scale(1.0 / at.length().to_double())
    // Only the members whose box holds the point can be within CORNER_TOL of it.
    let crossed = index
      .near(point)
      .iter()
      .any(m => {
        !at.iter().any(e => e.0 == m) &&
        dist_to_seg(point, members[m].a, members[m].b) <= CORNER_TOL
      })
    if !crossed {
      out.push((point, at.map(e => (e.0, e.1))))
    }
  }
  out
}

///|
/// "Corner at (x, y, z) is {what}", each coordinate to 2 decimals without trailing zeros.
pub fn corner_error(p : @values.Vec3, what : String) -> FrameError {
  let r = (c : Double) => {
    plain(@values.round_half_away(c * 100.0) / 100.0 + 0.0)
  }
  Invalid("Corner at (\{r(p.x)}, \{r(p.y)}, \{r(p.z)}) is \{what}")
}

///|
/// A number as Rust's `{}` writes one of ordinary size: no `.0` on a whole one.
pub fn plain(x : Double) -> String {
  let t = x.to_string()
  if t.has_suffix(".0") {
    t.replace(old=".0", new="")
  } else {
    t
  }
}

///|
/// Member `m`'s end at `corner`.
pub fn end_at(corner : Corner, m : Int32) -> End raise FrameError {
  if corner.ends.0.0 == m {
    corner.ends.0
  } else if corner.ends.1.0 == m {
    corner.ends.1
  } else {
    raise Invalid("member \{m} is not at the corner it is coped at")
  }
}

///|
/// A member's unit direction away from the corner at its end.
pub fn away(members : Array[Member], end : End) -> @values.Vec3? {
  match members.get(end.0) {
    Some(s) => (if end.1 { s.b - s.a } else { s.a - s.b }).normalized()
    None => None
  }
}

///|
/// Member m's length as drawn (`first_runs_through`'s `length` for members that are whole lines).
pub fn segment_length(members : Array[Member]) -> (Int32) -> Double {
  m => {
    match members.get(m) {
      Some(s) => s.a.dist(s.b)
      None => 0.0
    }
  }
}

///|
/// The original's `through`: whether the first of `corner.ends` is the member that runs through,
/// unflipped: the longer by `length`, then the one nearer the sketch's X axis, then the one drawn
/// first: `drawn[m]` is member m's place in the sketch's drawing order (a member missing from it
/// ranks by its index), never the pick order.
pub fn first_runs_through(
  members : Array[Member],
  corner : Corner,
  length : (Int32) -> Double,
  sketch_x : @values.Vec3?,
  drawn : Array[Int32],
) -> Bool {
  let (e0, e1) = corner.ends
  let l0 = length(e0.0)
  let l1 = length(e1.0)
  if (l0 - l1).abs() > EQUAL_LENGTH {
    return l0 > l1
  }
  if sketch_x is Some(x) {
    let along = (e : End) => {
      match away(members, e) {
        Some(w) => w.dot(x).abs()
        None => 0.0
      }
    }
    let c0 = along(e0)
    let c1 = along(e1)
    if (c0 - c1).abs() > 1.0e-9 {
      return c0 > c1
    }
  }
  let rank = (m : Int32) => drawn.get(m).unwrap_or(m)
  let c = rank(e0.0).compare(rank(e1.0))
  c < 0 || (c == 0 && e0.0 <= e1.0)
}

///|
/// The interior angle (radians) at a corner: π for in line.
pub fn interior(members : Array[Member], corner : Corner) -> Double {
  match (away(members, corner.ends.0), away(members, corner.ends.1)) {
    (Some(a), Some(b)) => @det.acos(clamp(a.dot(b), -1.0, 1.0))
    _ => PI
  }
}

///|
/// How far a placed section reaches from `point` along unit `dir`: the max over the regions'
/// outer loops (lines' vertices and arcs' extremes).
pub fn reach(
  plane : @values.Plane,
  regions : Array[@values.Region2],
  point : @values.Vec3,
  dir : @values.Vec3,
) -> Double {
  let d = v2(plane.x.dot(dir), plane.y.dot(dir))
  let base = (plane.origin - point).dot(dir)
  let mut best = @double.neg_infinity
  let take = (p : @values.Vec2) => best = fmax(best, base + p.dot2(d))
  for r in regions {
    for seg in r.outer.segs {
      match seg {
        Line(a~, b~) => {
          take(a)
          take(b)
        }
        Arc(center~, radius~, start~, sweep~) => {
          take(seg.start())
          take(seg.end())
          // The arc's furthest point along d, if the arc passes it.
          let (lo, hi) = if sweep >= 0.0 {
            (start, start + sweep)
          } else {
            (start + sweep, start)
          }
          let t = @det.atan2(d.y, d.x)
          let t = t + ((lo - t) / TAU).ceil() * TAU
          if t <= hi {
            take(center + @geom.from_angle(t).scale(radius))
          }
        }
        _ =>
          for p in seg.polyline(0.001) {
            take(p)
          }
      }
    }
  }
  best
}

///|
/// What `corner_cuts` gives: the cuts, and the pair (T, U) of a cope.
pub type CornerCuts = (Array[(Int32, Bool, Cut)], (Int32, Int32)?)

///|
/// The cuts at one corner: (member index, at_start, Cut) for each member it cuts. Coped's U gets
/// no plane cut here; it returns T's cut only, plus the pair (t, u) for coping. `placed(member,
/// at)` is the member's section plane placed square to its line at `at`; `length`, `sketch_x` and
/// `drawn` pick the member that runs through. The weld gap `gap` (mm) sets each mitre cut back
/// half of it, square to the mitre plane, and a butt's U cut all of it; T keeps its cut.
pub fn corner_cuts(
  kind : CornerType,
  flip : Bool,
  gap : Double,
  corner : Corner,
  members : Array[Member],
  length : (Int32) -> Double,
  placed : (Int32, @values.Vec3) -> @values.Plane,
  regions : Array[@values.Region2],
  sketch_x : @values.Vec3?,
  drawn : Array[Int32],
) -> CornerCuts raise FrameError {
  let angle = interior(members, corner)
  // Auto is resolved into a joint by its caller (layout's table); as a kind here it cuts nothing.
  if kind is (Plain | Auto) || angle > PI - to_radians(IN_LINE_DEG) {
    return ([], None)
  }
  let p = corner.point
  if angle < to_radians(MIN_INTERIOR_DEG) {
    raise corner_error(p, "too sharp to finish")
  }
  let (e0, e1) = corner.ends
  let d0 = direction_of(members, e0)
  let d1 = direction_of(members, e1)
  if kind == Mitre {
    guard (d0 - d1).normalized() is Some(n) else {
      raise Invalid("a mitre corner has no bisector")
    }
    let c0 : Cut = { origin: p, normal: n, }
    let c1 : Cut = { origin: p, normal: -n, }
    return (
      [
        (e0.0, e0.1, c0.set_back(gap / 2.0)),
        (e1.0, e1.1, c1.set_back(gap / 2.0)),
      ],
      None,
    )
  }
  let first = first_runs_through(members, corner, length, sketch_x, drawn) !=
    flip
  let (te, ue) = if first { (e0, e1) } else { (e1, e0) }
  let (t, u) = if first { (-d0, d1) } else { (-d1, d0) }
  // T stops at U's outer face, U at T's near face.
  let m = square_side(t, u)
  let t_cut : Cut = {
    origin: p + m.scale(finite_reach(reach(placed(ue.0, p), regions, p, m))),
    normal: -m,
  }
  if kind == CopedButt {
    return ([(te.0, te.1, t_cut)], Some((te.0, ue.0)))
  }
  let n = square_side(u, t)
  let u_cut : Cut = {
    origin: p + n.scale(finite_reach(reach(placed(te.0, p), regions, p, n))),
    normal: n,
  }
  ([(te.0, te.1, t_cut), (ue.0, ue.1, u_cut.set_back(gap))], None)
}

///|
fn direction_of(
  members : Array[Member],
  e : End,
) -> @values.Vec3 raise FrameError {
  match away(members, e) {
    Some(w) => w
    None => raise Invalid("member \{e.0} of a corner has no length")
  }
}

///|
/// `d` made square to `axis`: the normal of a side face of the member along axis.
fn square_side(
  d : @values.Vec3,
  axis : @values.Vec3,
) -> @values.Vec3 raise FrameError {
  match (d - axis.scale(d.dot(axis))).normalized() {
    Some(n) => n
    None => raise Invalid("a butt corner has no side to meet")
  }
}

///|
fn finite_reach(r : Double) -> Double raise FrameError {
  guard @values.is_finite(r) else {
    raise Invalid("the member profile has no area")
  }
  r
}

///|
/// Auto's angled butt at `corner`: the `long` member cut square to its own line at the corner, and
/// the `short` one on that same plane, keeping its own side, so it sits on the long member's
/// square end. Nothing when either is not at the corner or the long one has no length. The weld
/// gap `gap` (mm) sets the short one's cut back.
pub fn angled_butt_cuts(
  corner : Corner,
  long : Int32,
  short : Int32,
  members : Array[Member],
  gap : Double,
) -> Array[(Int32, Bool, Cut)] {
  let l = end_at(corner, long) catch { _ => return [] }
  let s = end_at(corner, short) catch { _ => return [] }
  guard away(members, l) is Some(w) else { return [] }
  let p = corner.point
  let sits : Cut = { origin: p, normal: -w, }
  [(l.0, l.1, { origin: p, normal: w, }), (s.0, s.1, sits.set_back(gap))]
}

///|
/// How far past its corner a member must be built for `cut` to cross its whole section, plus
/// 1 mm (never less than 1 mm): `plane` is the member's section placed at the corner `point`, and
/// `away` its unit direction away from the corner. `None` when the section has no area or the cut
/// runs along the member.
pub fn extension(
  plane : @values.Plane,
  regions : Array[@values.Region2],
  point : @values.Vec3,
  away : @values.Vec3,
  cut : Cut,
) -> Double? {
  let along = away.dot(cut.normal)
  let short_of = (cut.origin - point).dot(cut.normal)
  let back = (reach(plane, regions, point, cut.normal) - short_of) / along
  if along > 1.0e-9 && @values.is_finite(back) {
    Some(fmax(back, 0.0) + 1.0)
  } else {
    None
  }
}
