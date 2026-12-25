// Joint plates: the flat layout of a steel plate laid over the members meeting at a frame joint, in the
// plate's frame with the joint point J at the origin: its outline, its holes, the levels of the plates and the
// packers under the members that stop short of one. Ported from `crates/feature-frames/src/joint_plate.rs` and
// `crates/feature-frames/src/ops/frame_joint_plate.rs`; the geometry is in plate_layout.mbt.
//
// A member's frame at J is a plane here, not the matrix into it. The pieces of one member's packer are left
// for the caller to unite and to cut the holes out of.

///|
/// Most boundary segments a plate outline may carry.
const MAX_PLATE_SEGMENTS : Int32 = 8192

///|
/// Fewest members a plate joins.
pub const MIN_JOINT_MEMBERS : Int32 = 2

///|
/// Most members a plate joins.
pub const MAX_JOINT_MEMBERS : Int32 = 6

///|
/// Farthest (mm) a plate corner may be from J.
pub const MAX_JOINT_REACH : Double = 1500.0

///|
/// Farthest (mm) a corner may sit off the circle that arc edges follow.
const ARC_TOLERANCE : Double = 0.5

///|
/// Closest (radians, 1°) two member ends may point around J.
const MIN_RAY_GAP : Double = 0.017453292519943295

///|
/// A gap between neighbouring member ends at least this wide (just under 180°) is open.
const OPEN_GAP : Double = 3.141591653589793

///|
/// How far from 1 a member direction's length may be.
const UNIT_DIRECTION : Double = 1.0e-9

///|
/// Closest (mm) two pieces of an outline that aren't neighbours may come.
const SIMPLE_LOOP : Double = 1.0e-6

///|
/// Widest interior angle (radians, 170°) a corner cut-back cuts.
let cut_angle : Double = 170.0 * PI / 180.0

///|
/// The most of the outline to the next cut corner either way that one cut takes.
const CUT_SHARE : Double = 0.45

///|
/// One member at the joint, in the plate frame with J at the origin: its unit direction away from J, the
/// signed offset of its real axis along the left normal, its width across the plate and the flat of its face,
/// whether it runs past J on both sides, where a branch's body begins, where the body begins and ends, and the
/// plate corner's distance from J along it.
priv struct PlateMember {
  dir : @values.Vec2
  side : Double
  width : Double
  flat : Double
  through : Bool
  start : Double
  ends : (Double, Double)?
  reach : Double
}

///|
/// The member's body in the plate's plane.
fn PlateMember::strip(self : PlateMember) -> Strip {
  {
    dir: self.dir,
    side: self.side,
    width: self.width,
    start: if self.through {
      None
    } else {
      Some(self.start)
    },
  }
}

///|
/// How the outline is drawn: covered corners on one circle or straight, the set-back of the outside edges, the
/// corner cut-back.
priv struct OutlineSpec {
  arc : Bool
  setback : Double
  cutback : Double
}

///|
/// Something the outline changed from what was asked: the corners don't sit on one circle, or the cut-back was
/// limited by a short edge.
#derive(Eq, @debug.Debug)
pub(all) enum JointNote {
  ArcRefused
  CutbackLimited
}

///|
/// A plate's boundary, counter-clockwise, and what changed on the way.
priv struct Outline {
  boundary : @values.Loop2
  notes : Array[JointNote]
}

///|
fn all_finite(numbers : Array[Double]) -> Bool {
  numbers.all(@values.is_finite)
}

///|
/// Refuses a member count outside 2 to 6 and any member with a number that is not finite or out of range.
fn validate_members(members : Array[PlateMember]) -> Unit raise FrameError {
  if members.length() < MIN_JOINT_MEMBERS ||
    members.length() > MAX_JOINT_MEMBERS {
    raise Invalid("a plate joins 2 to 6 members")
  }
  for m in members {
    if !all_finite([m.dir.x, m.dir.y, m.side, m.width, m.flat, m.start, m.reach]) {
      raise Invalid("a member number that is not finite")
    }
    if m.width <= 0.0 {
      raise Invalid("a member width that is not positive")
    }
    if m.flat < 0.0 || m.flat > m.width {
      raise Invalid("a flat width outside 0 to the member width")
    }
    if (m.dir.len2() - 1.0).abs() >= UNIT_DIRECTION {
      raise Invalid("a member direction that is not a unit vector")
    }
    if m.reach < m.width || m.reach > MAX_JOINT_REACH {
      raise Invalid("a reach outside the member width to 1500 mm")
    }
    if m.side.abs() > MAX_JOINT_REACH || m.start.abs() > MAX_JOINT_REACH {
      raise Invalid("a side or start past 1500 mm from J")
    }
  }
}

///|
/// The plate's outline round the members at a joint (`outline`).
fn joint_outline(
  members : Array[PlateMember],
  spec : OutlineSpec,
) -> Outline raise FrameError {
  validate_members(members)
  let setback = spec.setback
  if !(setback >= 0.0 &&
    @values.is_finite(setback) &&
    spec.cutback >= 0.0 &&
    @values.is_finite(spec.cutback)) {
    raise Invalid("a set-back or cut-back that is negative or not finite")
  }
  // A cut-back under the self-crossing tolerance would leave a cut line shorter than it: no cut instead.
  let cutback = if spec.cutback < SIMPLE_LOOP { 0.0 } else { spec.cutback }
  let narrowest = members.fold(init=@double.infinity, (w, m) => fmin(w, m.width))
  if setback >= 0.5 * narrowest {
    raise Invalid("a set-back of half the narrowest member's width or more")
  }
  let arms = members.map(m => ({ strip: m.strip(), reach: m.reach, } : Arm))
  let o = match
    plate_outline(
      arms,
      {
        arc: spec.arc,
        setback,
        cut: { cutback, max_angle: cut_angle, share: CUT_SHARE, },
      },
      {
        max_reach: MAX_JOINT_REACH,
        arc_tolerance: ARC_TOLERANCE,
        open: OPEN_GAP,
        min_gap: MIN_RAY_GAP,
      },
    ) {
    Ok(o) => o
    Err(MembersTooClose) =>
      raise Invalid("two members pointing within 1° of each other")
    Err(NoPlate) => raise Invalid("members that leave no plate")
  }
  // Corners shifted far sideways can leave the ray-angle order: refuse rather than cross.
  if loop_crosses(o.boundary.segs, SIMPLE_LOOP) {
    raise Invalid("members offset so far from J that the plate crosses itself")
  }
  let notes : Array[JointNote] = []
  if o.arc_refused {
    notes.push(ArcRefused)
  }
  if o.cutback_limited {
    notes.push(CutbackLimited)
  }
  { boundary: o.boundary, notes, }
}

///|
/// `clip_half_plane`, after checking its input.
fn clip_checked(
  boundary : @values.Loop2,
  origin : @values.Vec2,
  normal : @values.Vec2,
) -> @values.Loop2 raise FrameError {
  let n = normal.len2()
  if !(@values.is_finite(origin.x) &&
    @values.is_finite(origin.y) &&
    @values.is_finite(n) &&
    n > 0.0) {
    raise Invalid("a clipping line that is not finite or has no normal")
  }
  check_boundary(boundary)
  clip_half_plane(boundary, origin, normal)
}

///|
/// Most holes one run of a hole line takes.
pub const MAX_HOLES_PER_RUN : Int32 = 60

///|
/// Step (mm) hole lines are sampled in along a member.
const HOLE_STEP : Double = 0.5

///|
/// Smallest hole diameter (mm).
const MIN_HOLE : Double = 1.0

///|
/// The hole lines along each member: one on the axis, or two `gauge` apart, staggered or opposite.
#derive(@debug.Debug)
pub(all) enum HoleLines {
  One
  Two(gauge~ : Double, staggered~ : Bool)
}

///|
/// How holes are laid out within each member's flat face: the hole diameter, the least distance from a centre
/// to the plate edge, the distance between holes along a line, the least distance from a centre to another
/// member, and the hole lines.
#derive(@debug.Debug)
pub(all) struct JointHoles {
  d0 : Double
  edge : Double
  pitch : Double
  end_clear : Double
  lines : HoleLines
}

///|
/// One hole centre: where it is, the member it's on, its distance from J along the member and its offset
/// across from the member's real axis.
#warnings("-unused_field")
priv struct JointHole {
  at : @values.Vec2
  on : Int32
  along : Double
  across : Double
}

///|
/// Up to `MAX_HOLES_PER_RUN` holes `pitch` apart centred in `[lo, hi]`.
fn centred_run(run : (Double, Double), pitch : Double) -> Array[Double] {
  let (lo, hi) = run
  // Capped first, so a capped run stays centred too.
  let k = fmin(
    ((hi - lo) / pitch + PLATE_EPS).floor() + 1.0,
    MAX_HOLES_PER_RUN.to_double(),
  )
  let s0 = 0.5 * (lo + hi) - 0.5 * (k - 1.0) * pitch
  let out = []
  for i in 0..<MAX_HOLES_PER_RUN {
    let i = i.to_double()
    if !(i < k) {
      break
    }
    out.push(s0 + i * pitch)
  }
  out
}

///|
/// Up to `MAX_HOLES_PER_RUN` holes `pitch` apart from `hi` down to `lo`.
fn down_run(lo : Double, hi : Double, pitch : Double) -> Array[Double] {
  let out = []
  for i in 0..<MAX_HOLES_PER_RUN {
    let x = hi - i.to_double() * pitch
    if !(x >= lo - PLATE_EPS) {
      break
    }
    out.push(x)
  }
  out
}

///|
/// Up to `MAX_HOLES_PER_RUN` holes `pitch` apart in `[lo, hi]`, half a pitch along from the lowest of
/// `placed`, ascending.
fn staggered_run(
  run : (Double, Double),
  placed : Array[Double],
  pitch : Double,
) -> Array[Double] {
  let (lo, hi) = run
  let b = placed.fold(init=@double.infinity, fmin) + 0.5 * pitch
  // The lowest of b + i·pitch (any whole i) at or past lo.
  let first = b + pitch * ((lo - PLATE_EPS - b) / pitch).ceil()
  let out = []
  for i in 0..<MAX_HOLES_PER_RUN {
    let x = first + i.to_double() * pitch
    if !(x <= hi + PLATE_EPS) {
      break
    }
    out.push(x)
  }
  out
}

///|
/// Refuses hole numbers that are not finite or out of range.
fn validate_holes(spec : JointHoles) -> Unit raise FrameError {
  let gauge = match spec.lines {
    One => 1.0
    Two(gauge~, ..) => gauge
  }
  if ![spec.d0, spec.pitch, gauge].all(v => v > 0.0 && @values.is_finite(v)) ||
    ![spec.edge, spec.end_clear].all(v => v >= 0.0 && @values.is_finite(v)) {
    raise Invalid("a hole number that is not finite or out of range")
  }
  // Holes may not overlap, and 1 mm is below any real fastener.
  if !(spec.d0 >= MIN_HOLE && spec.pitch >= spec.d0) {
    raise Invalid("a hole under 1 mm or a pitch under the hole diameter")
  }
}

///|
/// The hole centres along each member inside `boundary` (`holes`): at least `edge` from the boundary and
/// `end_clear` from every other member's body (a through member ignores branches). Lines are sampled every
/// 0.5 mm and consecutive valid samples join into runs; a branch keeps only its farthest. A through member's
/// holes are centred in each run, a branch's step down from the run's far end; opposite lines share their
/// holes where their runs overlap, staggered ones fill the shorter line first and the other half a pitch along.
/// Every centre placed is tested again. With `only`, that member's holes alone: no member's depend on another's.
fn joint_holes(
  members : Array[PlateMember],
  boundary : @values.Loop2,
  spec : JointHoles,
  only? : Int32,
) -> Array[JointHole] raise FrameError {
  validate_members(members)
  validate_holes(spec)
  check_boundary(boundary)
  let { d0, edge, pitch, end_clear, lines, } = spec
  let (offs, staggered_lines) = match lines {
    One => ([0.0], false)
    Two(gauge~, staggered~) => ([0.5 * gauge, -0.5 * gauge], staggered)
  }
  let out = []
  let within = tested(boundary)
  for mi, m in members {
    if only is Some(only) && only != mi {
      continue
    }
    let strip = m.strip()
    let band = 0.5 * (m.flat - d0)
    // A through member ignores branches.
    let others = []
    for qi, q in members {
      if qi != mi && (q.through || !m.through) {
        others.push(q.strip())
      }
    }
    // Centres keep `edge` from the body's own far ends, as from any edge.
    let (first, last) = match m.ends {
      None => (@double.neg_infinity, @double.infinity)
      Some((a, b)) => (a + edge, b - edge)
    }
    let r = fmin(m.reach + m.width, last)
    // A branch's centres keep `edge` from its own end and never sit before J.
    let lo = if m.through {
      fmax(-m.reach - m.width, first)
    } else {
      fmax(m.start + edge, 0.0)
    }
    let samples = if lo > r {
      0
    } else {
      ((r - lo) / HOLE_STEP + PLATE_EPS).floor().to_int() + 1
    }
    let runs = offs.map(o => {
      if o.abs() > band + PLATE_EPS {
        return []
      }
      let runs = hole_runs(
        strip,
        o,
        lo,
        HOLE_STEP,
        samples,
        boundary,
        edge,
        others,
        end_clear,
      )
      // Runs ascend, so the last reaches farthest.
      if !m.through && runs.last() is Some(last) {
        [last]
      } else {
        runs
      }
    })
    let fill = (run : (Double, Double)) => {
      if m.through {
        centred_run(run, pitch)
      } else {
        down_run(run.0, run.1, pitch)
      }
    }
    // A centre between two valid samples may still be in a notch narrower than the grid.
    let place = (o : Double, alongs : Array[Double]) => {
      for along in alongs {
        let at = strip_point(strip, along, o)
        if hole_point_valid(at, boundary, within, edge, others, end_clear) {
          out.push({ at, on: mi, along, across: o, })
        }
      }
    }
    if offs.length() == 1 {
      for run in runs[0] {
        place(offs[0], fill(run))
      }
    } else if !staggered_lines && m.through {
      for a in runs[0] {
        for b in runs[1] {
          let lo = fmax(a.0, b.0)
          let hi = fmin(a.1, b.1)
          if hi >= lo {
            let alongs = centred_run((lo, hi), pitch)
            place(offs[0], alongs)
            place(offs[1], alongs)
          }
        }
      }
    } else if !staggered_lines {
      if runs[0].get(0) is Some(a) && runs[1].get(0) is Some(b) {
        let start = fmin(a.1, b.1)
        place(offs[0], down_run(a.0, start, pitch))
        place(offs[1], down_run(b.0, start, pitch))
      } else {
        for k in 0..<2 {
          for run in runs[k] {
            place(offs[k], down_run(run.0, run.1, pitch))
          }
        }
      }
    } else {
      let total = (k : Int32) => {
        runs[k].fold(init=0.0, (s, r) => s + (r.1 - r.0))
      }
      let (sk, lk) = if total(0) <= total(1) { (0, 1) } else { (1, 0) }
      let sources = runs[sk].map(run => (run, fill(run)))
      for s in sources {
        place(offs[sk], s.1)
      }
      for run in runs[lk] {
        // One phase per run: from the source run overlapping it most, or else the nearest, ties to the lower.
        let mut best : (Double, Array[Double])? = None
        for s in sources {
          if s.1.is_empty() {
            continue
          }
          let overlap = fmin(s.0.1, run.1) - fmax(s.0.0, run.0)
          if best is None || (best is Some((o, _)) && overlap > o) {
            best = Some((overlap, s.1))
          }
        }
        match best {
          Some((_, alongs)) => {
            // What comes within half a pitch of a hole of another source run is dropped.
            let kept = staggered_run(run, alongs, pitch).filter(x => {
              sources.all(s => {
                s.1.all(p => (x - p).abs() >= 0.5 * pitch - PLATE_EPS)
              })
            })
            place(offs[lk], kept)
          }
          None => place(offs[lk], fill(run))
        }
      }
    }
  }
  out
}

///|
/// Step (mm) a reach climbs by while it looks for its holes.
const FIT_UP : Double = 20.0

///|
/// Step (mm) a reach comes back down by, and the multiple each reach starts on.
const FIT_DOWN : Double = 5.0

///|
/// Most climbs: the smallest start, 5 mm, reaches `MAX_JOINT_REACH` in 75.
const FIT_UPS : Int32 = 75

///|
/// Most steps back: the reach 20 mm down already fell short.
const FIT_DOWNS : Int32 = 4

///|
/// How many holes member `i` gets with the members as they are; none where the plate is refused.
fn hole_count(
  members : Array[PlateMember],
  i : Int32,
  outline_spec : OutlineSpec,
  hole_spec : JointHoles,
) -> Int32 {
  let holes = joint_holes(
    members,
    joint_outline(members, outline_spec).boundary,
    hole_spec,
    only=i,
  ) catch {
    _ => return 0
  }
  holes.length()
}

///|
/// The shortest reaches (5 mm steps) that give each member at least `counts[i]` holes, and the members that
/// can't get them (`fit_reaches`).
fn fit_reaches(
  members : Array[PlateMember],
  outline_spec : OutlineSpec,
  hole_spec : JointHoles,
  counts : Array[Int32],
) -> (Array[Double], Array[Int32]) raise FrameError {
  joint_holes(members, joint_outline(members, outline_spec).boundary, hole_spec)
  |> ignore
  if counts.length() != members.length() {
    raise Invalid("not one hole count per member")
  }
  if counts.any(n => n > MAX_HOLES_PER_RUN) {
    raise Invalid("a hole count over 60")
  }
  let ms = members.copy()
  let count = (i : Int32) => hole_count(ms, i, outline_spec, hole_spec)
  let set = (i : Int32, reach : Double) => ms[i] = { ..ms[i], reach, }
  let climb = (i : Int32, n : Int32) => {
    let width = ms[i].width
    let up = (x : Double) => {
      fmin((x / FIT_DOWN).ceil() * FIT_DOWN, MAX_JOINT_REACH)
    }
    let mut reach = up(width)
    // Past its body's end a member gains no holes, only bare plate.
    let most = match ms[i].ends {
      None => MAX_JOINT_REACH
      Some((a, b)) => fmax(up(fmax(b, -a)), reach)
    }
    set(i, reach)
    for _ in 0..<FIT_UPS {
      if reach >= most || count(i) >= n {
        break
      }
      reach = fmin(reach + FIT_UP, most)
      set(i, reach)
    }
    if count(i) < n {
      return
    }
    for _ in 0..<FIT_DOWNS {
      if reach - FIT_DOWN < width {
        break
      }
      set(i, reach - FIT_DOWN)
      if count(i) < n {
        set(i, reach)
        break
      }
      reach = reach - FIT_DOWN
    }
  }
  for _ in 0..<2 {
    for i, n in counts {
      climb(i, n)
    }
  }
  // A later member's climb can take an earlier member's holes: refit, once, each member short on the reaches
  // as they stand, then count every member on the reaches returned.
  for i, n in counts {
    if count(i) < n {
      climb(i, n)
    }
  }
  let short = []
  for i, n in counts {
    if count(i) < n {
      short.push(i)
    }
  }
  (ms.map(m => m.reach), short)
}

///|
/// Refuses a boundary of too many segments, of segments other than lines and arcs, or with a number that is not
/// finite or out of range.
fn check_boundary(boundary : @values.Loop2) -> Unit raise FrameError {
  if boundary.segs.length() > MAX_PLATE_SEGMENTS {
    raise Invalid("a boundary of too many segments")
  }
  if !boundary.segs.all(s => s is (Line(..) | Arc(..))) {
    raise Invalid(
      "not supported yet: a boundary of segments other than lines and arcs",
    )
  }
  let ok = (s : @values.Seg2) => {
    match s {
      Line(a~, b~) => all_finite([a.x, a.y, b.x, b.y])
      Arc(center~, radius~, start~, sweep~) =>
        all_finite([center.x, center.y, radius, start]) &&
        radius > 0.0 &&
        sweep.abs() <= TAU + PLATE_EPS
      _ => false
    }
  }
  if !boundary.segs.all(ok) {
    raise Invalid("a boundary number that is not finite or out of range")
  }
}

///|
/// Thinnest gap (mm) under the plate that takes a packer.
const MIN_PACKER : Double = 0.5

///|
/// The packer under the plate on member `i`: its band inside the plate, less the footprint of every member
/// whose face is nearer the plate or as near and earlier in member order (`packer_region`).
fn packer_region(
  members : Array[PlateMember],
  i : Int32,
  gaps : Array[Double],
  boundary : @values.Loop2,
) -> Array[@values.Loop2] raise FrameError {
  validate_members(members)
  check_boundary(boundary)
  if gaps.length() != members.length() {
    raise Invalid("a gap count other than the member count")
  }
  if !gaps.all(g => @values.is_finite(g) && g >= 0.0) {
    raise Invalid("a gap that is negative or not finite")
  }
  guard members.get(i) is Some(m) && gaps.get(i) is Some(gap) else {
    raise Invalid("a member index past the last member")
  }
  if gap < MIN_PACKER {
    return []
  }
  let nearer = []
  for j, q in members {
    if gaps[j] < gap || (gaps[j] == gap && j < i) {
      nearer.push(q.strip())
    }
  }
  packer_pieces(boundary, m.strip(), nearer)
}

///|
/// A `packer_region` piece cut back to where its member's body is; `None` when nothing is left
/// (`trim_packer`).
fn trim_packer(
  piece : @values.Loop2,
  laid : LaidMember,
) -> @values.Loop2? raise FrameError {
  let dir = laid.on.dir
  let (lo, hi) = laid.along
  let mut piece = clip_checked(piece, dir.scale(hi), dir)
  // A branch's start is its strip's already; a through member's body ends either way.
  if laid.on.through && !piece.segs.is_empty() {
    piece = clip_checked(piece, dir.scale(lo), -dir)
  }
  if piece.segs.is_empty() {
    return None
  }
  if loop_crosses(piece.segs, SIMPLE_LOOP) {
    raise Invalid("not supported yet: a packer in two parts")
  }
  Some(piece)
}

///|
/// The hole circles of diameter `d0`, clockwise.
fn hole_loops(
  holes : Array[JointHole],
  d0 : Double,
) -> Array[@values.Loop2] raise FrameError {
  if !(d0 >= MIN_HOLE && d0 <= MAX_JOINT_COORD) {
    raise Invalid("a hole under 1 mm, past 1e6 mm or not finite")
  }
  if !holes.all(h => {
      h.at.x.abs() <= MAX_JOINT_COORD && h.at.y.abs() <= MAX_JOINT_COORD
    }) {
    raise Invalid("a hole centre past 1e6 mm or not finite")
  }
  circle_loops(holes.map(h => h.at), 0.5 * d0)
}

///|
/// Least distance (mm) a hole circle keeps from the plate edge, and from another hole circle.
const HOLE_CLEAR : Double = 1.0e-6

///|
/// The plate: `boundary` less the circle of diameter `d0` at each hole, every circle strictly inside and clear
/// of the others.
fn drilled_plate(
  boundary : @values.Loop2,
  holes : Array[JointHole],
  d0 : Double,
) -> @values.Region2 raise FrameError {
  check_boundary(boundary)
  if !(boundary.signed_area() > 0.0) {
    raise Invalid("the plate outline must run counter-clockwise")
  }
  let loops = hole_loops(holes, d0)
  for h in holes {
    if !@profile.Loop2Geom::contains(boundary, h.at) {
      raise Invalid("a hole centre outside the plate")
    }
    if boundary.segs.any(s => seg_distance(s, h.at) <= 0.5 * d0 + HOLE_CLEAR) {
      raise Invalid("edge distance must be more than half the hole")
    }
  }
  if any_pair_within(holes.map(h => h.at), d0 + HOLE_CLEAR) {
    raise Invalid("holes that overlap or touch")
  }
  { outer: boundary, holes: loops, }
}

///|
/// Farthest (mm) the members' lines may pass from J, and a branch's end may be from it.
const MEET_TOLERANCE : Double = 0.5

///|
/// The refusal of lines that don't all pass near one point.
const NO_MEETING : String = "not supported yet: members must meet at one point"

///|
/// The refusal of a line that neither runs through J nor ends there.
const NO_REACH : String = "a member doesn't reach the joint"

///|
/// The refusal of bounds other than the section's sides.
pub const OFF_SQUARE : String = "not supported yet: a member turned off square to the plate"

///|
/// Whether a refusal says that the lines don't meet at one point.
pub fn is_unmet(reason : String) -> Bool {
  reason == NO_MEETING || reason == NO_REACH
}

///|
/// Most a member line's unit direction may rise out of the plate's plane.
const FLAT_LINE : Double = 1.0e-6

///|
/// Farthest (mm) from the world origin a member line's end, or a body bound, may be.
const MAX_JOINT_COORD : Double = 1.0e6

///|
/// One member line at the joint: its unit direction away from J in the joint frame, whether it runs past J on
/// both sides, and its own frame at J: x along it, y its left normal in the plate plane, z the plate normal.
pub struct JointAxes {
  dir : @values.Vec2
  through : Bool
  frame : @values.Plane
}

///|
/// A member measured: the layout member, where its body begins and ends along it, and the heights of its top and
/// bottom above the plate plane.
priv struct LaidMember {
  on : PlateMember
  along : (Double, Double)
  top : Double
  bottom : Double
}

///|
/// A line in the frame's plane: its two ends and its unit direction there.
fn in_joint_plane(
  frame : @values.Plane,
  line : (@values.Vec3, @values.Vec3),
) -> (@values.Vec2, @values.Vec2, @values.Vec2) raise FrameError {
  let (a, b) = line
  if ![a.x, a.y, a.z, b.x, b.y, b.z].all(v => {
      @values.is_finite(v) && v.abs() <= MAX_JOINT_COORD
    }) {
    raise Invalid("a member line not finite or past 1e6 mm")
  }
  match line_in_plane(frame, a, b, FLAT_LINE) {
    Ok(flat) => flat
    Err(NoLength) => raise Invalid("a member line of no length")
    Err(NotParallel) =>
      raise Invalid(
        "not supported yet: a member must lie parallel to the plate",
      )
  }
}

///|
/// The plate's frame at a joint: J, the mean of the pairwise meets of the members' lines, on the picked face's
/// plane, with the face's axes (`joint_frame`).
pub fn joint_frame(
  face : @values.Plane,
  lines : Array[(@values.Vec3, @values.Vec3)],
) -> @values.Plane raise FrameError {
  if !plane_is_orthonormal(face) {
    raise Invalid("a face frame that is not orthonormal")
  }
  if lines.length() < MIN_JOINT_MEMBERS || lines.length() > MAX_JOINT_MEMBERS {
    raise Invalid("a plate joins 2 to 6 members")
  }
  let flat = []
  for l in lines {
    flat.push(in_joint_plane(face, l))
  }
  // No meets at all (every pair parallel) refuses too.
  guard meets_mean(flat) is Some(j) && lines_pass_near(flat, j, MEET_TOLERANCE) else {
    raise Invalid(NO_MEETING)
  }
  { ..face, origin: plane_point(face, j, 0.0), }
}

///|
/// A line's axes at J: through when J lies on the line and inside it, a branch when one end is at J (`axes`).
pub fn joint_axes(
  joint : @values.Plane,
  line : (@values.Vec3, @values.Vec3),
) -> JointAxes raise FrameError {
  if !plane_is_orthonormal(joint) {
    raise Invalid("a joint frame that is not orthonormal")
  }
  let (a, b, u) = in_joint_plane(joint, line)
  guard line_at_origin(a, b, u, MEET_TOLERANCE) is Some((dir, through)) else {
    raise Invalid(NO_REACH)
  }
  { dir, through, frame: member_frame(joint, dir), }
}

///|
/// How far (relative) a body's spans may differ from its section's sides and still be square to the plate.
const SQUARE_SPANS : Double = 1.0e-6

///|
/// The layout member from its body's exact bounds in its own frame at J (`laid`).
fn laid_member(
  axes : JointAxes,
  body : JointBody,
) -> LaidMember raise FrameError {
  let { lo, hi, width: w, height: h, outer_radius, reach, } = body
  if ![lo.x, lo.y, lo.z, hi.x, hi.y, hi.z, w, h, outer_radius, reach].all(v => {
      @values.is_finite(v) && v.abs() <= MAX_JOINT_COORD
    }) {
    raise Invalid(
      "a body bound, section, radius or reach not finite or past 1e6 mm",
    )
  }
  if !(w > 0.0 && h > 0.0) {
    raise Invalid("a section side not positive")
  }
  if !(lo.x <= hi.x && lo.y < hi.y && lo.z <= hi.z) {
    raise Invalid("body bounds with a low end past the high end")
  }
  let width = hi.y - lo.y
  let depth = hi.z - lo.z
  let same = (a : Double, b : Double) => {
    (a - b).abs() <= SQUARE_SPANS * fmax(a, b)
  }
  if !((same(width, w) && same(depth, h)) || (same(width, h) && same(depth, w))) {
    raise Invalid(OFF_SQUARE)
  }
  let flat = width - 2.0 * outer_radius
  if outer_radius < 0.0 || flat < 0.0 {
    raise Invalid(
      "an outer corner radius negative or over half the member width",
    )
  }
  {
    on: {
      dir: axes.dir,
      side: (lo.y + hi.y) * 0.5,
      width,
      flat,
      through: axes.through,
      start: if axes.through {
        0.0
      } else {
        lo.x
      },
      ends: Some((lo.x, hi.x)),
      reach,
    },
    along: (lo.x, hi.x),
    top: hi.z,
    bottom: lo.z,
  }
}

///|
/// Where a joint's plates sit and how far each member's faces stop short of them, in the joint frame's z.
priv struct JointLevels {
  top : Double
  bottom : Double
  near_gaps : Array[Double]
  far_gaps : Array[Double]
}

///|
/// The plates' levels over the members for a plate `thickness` thick (`levels`).
fn joint_levels(
  laid : Array[LaidMember],
  thickness : Double,
) -> JointLevels raise FrameError {
  if laid.length() < MIN_JOINT_MEMBERS || laid.length() > MAX_JOINT_MEMBERS {
    raise Invalid("a plate joins 2 to 6 members")
  }
  if !laid.all(l => {
      [l.top, l.bottom].all(v => {
        @values.is_finite(v) && v.abs() <= MAX_JOINT_COORD
      })
    }) {
    raise Invalid("a member top or bottom not finite or past 1e6 mm")
  }
  if !(@values.is_finite(thickness) &&
    thickness > 0.0 &&
    thickness <= MAX_JOINT_COORD) {
    raise Invalid("a plate thickness not positive, finite and within 1e6 mm")
  }
  let top = laid.fold(init=@double.neg_infinity, (t, l) => fmax(t, l.top))
  let bottom = laid.fold(init=@double.infinity, (t, l) => fmin(t, l.bottom))
  {
    top,
    bottom,
    near_gaps: laid.map(l => top - l.top),
    far_gaps: laid.map(l => l.bottom - bottom),
  }
}

///|
/// Gaps (mm) this small are none: the faces are flush.
const FLUSH_GAP : Double = 1.0e-6

///|
/// The gaps too thin for a packer, as (member index, gap).
fn thin_gaps(gaps : Array[Double]) -> Array[(Int32, Double)] {
  let out = []
  for i, g in gaps {
    if FLUSH_GAP < g && g < MIN_PACKER {
      out.push((i, g))
    }
  }
  out
}

///|
/// What is known of a member's body: its exact bounds in its own frame at J (`JointAxes::local`), its section's
/// stored width, height and outer corner radius, and the reach asked for.
pub(all) struct JointBody {
  lo : @values.Vec3
  hi : @values.Vec3
  width : Double
  height : Double
  outer_radius : Double
  reach : Double
}

///|
/// How the plates are laid out: arc or straight edges, the set-back of the outside edges, the corner cut-back,
/// the thickness, whether both sides are plated, the holes, and how many holes each member's reach is fitted to.
pub(all) struct JointSettings {
  arc : Bool
  setback : Double
  cutback : Double
  thickness : Double
  both : Bool
  holes : JointHoles?
  fit_holes : Int32?
}

///|
/// A plate to extrude between two levels of a plane.
pub struct JointSlab {
  plane : @values.Plane
  region : @values.Region2
  from : Double
  to : Double
}

///|
/// One member's packer on one side: the member, its pieces in the joint frame before they are united and the
/// plate's holes cut out of them, and the levels it lies between.
pub struct JointPacker {
  on : Int32
  pieces : Array[@values.Region2]
  from : Double
  to : Double
}

///|
/// A joint's plates (the near one, then the far one) and packers, the plate's hole circles, and what the layout
/// says: the gaps too thin for a packer, what the outline changed, the members that couldn't get the holes asked
/// for, those with none on them, and the reaches used.
pub struct JointLayout {
  frame : @values.Plane
  plates : Array[JointSlab]
  circles : Array[@values.Region2]
  packers : Array[JointPacker]
  far_packers : Array[JointPacker]
  thin : Array[(Int32, Double)]
  far_thin : Array[(Int32, Double)]
  notes : Array[JointNote]
  short : Array[Int32]
  bare : Array[Int32]
  reaches : Array[Double]
}

///|
/// The plates and packers at a joint for its members' bodies, one per line in line order (`layout`).
pub fn joint_layout(
  frame : @values.Plane,
  axes : Array[JointAxes],
  bodies : Array[JointBody],
  settings : JointSettings,
) -> JointLayout raise FrameError {
  if bodies.length() != axes.length() {
    raise Invalid("one measured body per member line")
  }
  let laid = []
  for i, a in axes {
    laid.push(laid_member(a, bodies[i]))
  }
  let levels = joint_levels(laid, settings.thickness)
  let mut members = laid.map(l => l.on)
  let outline_spec : OutlineSpec = {
    arc: settings.arc,
    setback: settings.setback,
    cutback: settings.cutback,
  }
  let short = match (settings.fit_holes, settings.holes) {
    (None, _) => []
    (Some(0), _) => raise Invalid("a hole count to fit of at least 1")
    (Some(n), Some(spec)) => {
      let (reaches, short) = fit_reaches(
        members,
        outline_spec,
        spec,
        members.map(_ => n),
      )
      members = members.mapi((i, m) => { ..m, reach: reaches[i], })
      short
    }
    (Some(_), None) => raise Invalid("a hole count to fit without holes")
  }
  let outline = joint_outline(members, outline_spec)
  let boundary = outline.boundary
  let bare = []
  let region : @values.Region2 = match settings.holes {
    Some(spec) => {
      let holes = joint_holes(members, boundary, spec)
      for i in 0..<members.length() {
        if !holes.any(h => h.on == i) {
          bare.push(i)
        }
      }
      drilled_plate(boundary, holes, spec.d0)
    }
    None => { outer: boundary, holes: [], }
  }
  let plate = (at : Double, from : Double, to : Double) => {
    ({ plane: lifted_plane(frame, at), region, from, to, } : JointSlab)
  }
  if !plane_is_orthonormal(frame) {
    raise Invalid("a frame that is not orthonormal")
  }
  let t = settings.thickness
  let plates = [plate(levels.top, 0.0, t)]
  let packers = side_packers(
    members,
    laid,
    boundary,
    levels.near_gaps,
    laid.map(l => (l.top, levels.top)),
  )
  let mut far_packers = []
  let mut far_thin = []
  if settings.both {
    plates.push(plate(levels.bottom, -t, 0.0))
    far_packers = side_packers(
      members,
      laid,
      boundary,
      levels.far_gaps,
      laid.map(l => (levels.bottom, l.bottom)),
    )
    far_thin = thin_gaps(levels.far_gaps)
  }
  {
    frame,
    plates,
    circles: region.holes.map(l => ({ outer: l, holes: [], } : @values.Region2)),
    packers,
    far_packers,
    thin: thin_gaps(levels.near_gaps),
    far_thin,
    notes: outline.notes,
    short,
    bare,
    reaches: members.map(m => m.reach),
  }
}

///|
/// One side's packers: each member's `packer_region` pieces for `gaps`, cut back to its body, over its range.
fn side_packers(
  members : Array[PlateMember],
  laid : Array[LaidMember],
  boundary : @values.Loop2,
  gaps : Array[Double],
  ranges : Array[(Double, Double)],
) -> Array[JointPacker] raise FrameError {
  let out = []
  for i, l in laid {
    let pieces = []
    for piece in packer_region(members, i, gaps, boundary) {
      if trim_packer(piece, l) is Some(outer) {
        pieces.push(({ outer, holes: [], } : @values.Region2))
      }
    }
    if !pieces.is_empty() {
      out.push({ on: i, pieces, from: ranges[i].0, to: ranges[i].1, })
    }
  }
  out
}

///|
/// Regions in the order in which the original's planar booleans give them: every arc starts at an angle in
/// (-π, π], each loop at its smallest start point, and the holes of a region and the regions are sorted by that
/// point, the larger first where two share it; points compare on a grid of `tol` first. From `canonical` of
/// `solidcore/crates/solidcore-kernel/src/prism/sheet.rs`.
pub fn canonical_regions(
  regions : Array[@values.Region2],
  tol : Double,
) -> Array[@values.Region2] {
  let keyed = []
  for r in regions {
    guard starting_least(r.outer, tol) is Some((key, outer)) else { continue }
    let holes = []
    for h in r.holes {
      if starting_least(h, tol) is Some(h) {
        holes.push(h)
      }
    }
    let holes = stable_sort(holes, (a, b) => by_loop_key(a.0, b.0)).map(h => h.1)
    keyed.push((key, ({ outer, holes, } : @values.Region2)))
  }
  stable_sort(keyed, (a, b) => by_loop_key(a.0, b.0)).map(k => k.1)
}

///|
/// A loop's place in the order: its first start point's cells and coordinates, and the size of its area.
priv struct LoopKey {
  point : Array[Double]
  area : Double
}

///|
fn by_loop_key(a : LoopKey, b : LoopKey) -> Int32 {
  let c = by_point_key(a.point, b.point)
  if c != 0 {
    c
  } else {
    total_cmp(b.area, a.area)
  }
}

///|
fn by_point_key(a : Array[Double], b : Array[Double]) -> Int32 {
  for i, x in a {
    let c = total_cmp(x, b[i])
    if c != 0 {
      return c
    }
  }
  0
}

///|
/// A loop turned to start at its smallest start point, with its key; `None` for one with no pieces.
fn starting_least(l : @values.Loop2, tol : Double) -> (LoopKey, @values.Loop2)? {
  let segs = l.segs.map(s => {
    match s {
      Arc(center~, radius~, start~, sweep~) => {
        let start = if start > -PI && start <= PI {
          start
        } else {
          let r = rem_euclid(start, TAU)
          if r > PI {
            r - TAU
          } else {
            r
          }
        }
        (Arc(center~, radius~, start~, sweep~) : @values.Seg2)
      }
      s => s
    }
  })
  let cell = (c : Double) => @values.round_half_away(c / tol) + 0.0
  let mut best : (Int32, Array[Double])? = None
  for i, s in segs {
    let p = s.start()
    let k = [cell(p.x), cell(p.y), p.x, p.y]
    if best is None || (best is Some((_, q)) && by_point_key(k, q) < 0) {
      best = Some((i, k))
    }
  }
  guard best is Some((i, point)) else { return None }
  let n = segs.length()
  let turned : @values.Loop2 = {
    segs: Array::makei(n, k => segs[(i + k) % n]),
  }
  Some(({ point, area: turned.signed_area().abs(), }, turned))
}

///|
/// A length of the plate's edge that lies on members' faces: a weld.
#warnings("-unused_field")
priv struct EdgeRun {
  /// Its pieces, in the outline's order, each ending within 1e-9 mm of where the next starts.
  segs : Array[@values.Seg2]
  length : Double
  /// Whether it is the whole outline.
  closed : Bool
}

///|
/// A length of a member's side edge that lies on the plate.
#warnings("-unused_field")
priv struct OverhangRun {
  seg : @values.Seg2
  length : Double
  on : Int32
}

///|
/// How far inside the plate an overhanging side edge lies, in mm.
const OVERHANG_CLEAR : Double = 0.5

///|
/// The lengths of the plate's edge on the members, from the first piece of edge on none, and how much of it
/// lies on each member (`edge_runs`). Only the app's check command asks for this and the two below.
#warnings("-unused_value")
fn edge_runs(
  members : Array[PlateMember],
  boundary : @values.Loop2,
) -> (Array[EdgeRun], Array[Double]) raise FrameError {
  validate_members(members)
  check_boundary(boundary)
  let per_member = Array::make(members.length(), 0.0)
  let pieces = []
  for piece in boundary_runs(members.map(m => m.strip()), boundary) {
    let (p, on) = piece
    if on is Some(i) && per_member.get(i) is Some(len) {
      per_member[i] = len + seg_length(p)
    }
    pieces.push((p, on is Some(_)))
  }
  let run = (segs : Array[@values.Seg2], closed : Bool) => {
    (
      {
        segs,
        closed,
        length: segs.fold(init=0.0, (l, s) => l + seg_length(s)),
      } : EdgeRun)
  }
  // Starting at a piece on no member, no run wraps past the end.
  let first_off = pieces.search_by(p => !p.1)
  let runs = []
  let mut cur = []
  let n = pieces.length()
  for k in 0..<n {
    let (p, on) = pieces[(first_off.unwrap_or(0) + k) % n]
    if on {
      cur.push(p)
    } else if !cur.is_empty() {
      runs.push(run(cur, false))
      cur = []
    }
  }
  if !cur.is_empty() {
    runs.push(run(cur, first_off is None))
  }
  (runs, per_member)
}

///|
/// The members' side edges over the plate, more than `OVERHANG_CLEAR` from its edge and off the other members
/// (`overhang_runs`).
#warnings("-unused_value")
fn overhang_runs(
  members : Array[PlateMember],
  boundary : @values.Loop2,
) -> Array[OverhangRun] raise FrameError {
  validate_members(members)
  check_boundary(boundary)
  overhang_pieces(
    members.map(m => m.strip()),
    members.map(m => m.reach),
    boundary,
    OVERHANG_CLEAR,
  ).map(r => { on: r.0, seg: r.1, length: r.2, })
}

///|
/// The area of member `i`'s face the plate covers (`contact_area`).
#warnings("-unused_value")
fn contact_area(
  members : Array[PlateMember],
  i : Int32,
  boundary : @values.Loop2,
) -> Double raise FrameError {
  validate_members(members)
  check_boundary(boundary)
  guard members.get(i) is Some(m) else {
    raise Invalid("a member index past the last member")
  }
  strip_contact(boundary, m.strip()).signed_area().abs()
}
