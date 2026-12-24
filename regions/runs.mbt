// `crates/sketch/src/profiles.rs`: putting exact free-form segments back into a loop
// traced over their polylines (`restore_exact` and `Run`).

///|
/// A piece of an exact free-form segment.
priv struct Piece {
  curve : Int32
  segment : Int32
  piece : Int32
  pieces : Int32
}

///|
/// A piece as a loop runs over it: forward along its curve or back.
priv struct Tag {
  piece : Piece
  forward : Bool
}

///|
/// Whether two pieces of a loop are run along the same segment the same way.
fn same_run(a : Tag?, b : Tag?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(a), Some(b)) =>
      a.piece.curve == b.piece.curve &&
      a.piece.segment == b.piece.segment &&
      a.forward == b.forward
    _ => false
  }
}

///|
/// Put exact free-form segments back. A loop that runs over all the pieces of one, in
/// order, gets the whole segment; one that runs over part of it (cut by a crossing)
/// gets the exact sub-segment, its ends moved to the true crossing with the
/// neighbouring segment. Where that crossing cannot be found the loop keeps the
/// polyline pieces.
fn restore_exact(
  segs : Array[@values.Seg2],
  tags : Array[Tag?],
  exact : Map[Int32, Array[@values.Seg2]],
) -> Array[@values.Seg2] {
  let n = segs.length()
  if n == 0 || tags.length() != n || tags.all(t => t is None) {
    return segs
  }
  let tag = (i : Int32) => tags[i % n]
  // Start where a run begins so no run wraps around.
  let mut r = 0
  for i in 0..<n {
    if !same_run(tag(i), tag(i + n - 1)) {
      r = i
      break
    }
  }
  let runs : Array[Run] = []
  let mut i = 0
  while i < n {
    let t0 = tag(r + i)
    let mut j = i + 1
    while j < n && t0 is Some(_) && same_run(tag(r + j), t0) {
      j += 1
    }
    let first = r + i
    let plain = Array::makei(j - i, x => segs[(first + x) % n])
    let order = Array::makei(j - i, x => tag(first + x))
    runs.push(run_over(plain, order, exact))
    i = j
  }
  // Junctions next to a cut exact run: find the true crossing.
  let m = runs.length()
  for a in 0..<m {
    let b = (a + 1) % m
    let ra = runs[a]
    let rb = runs[b]
    let need = (ra is Exact(x) && !x.end_fixed) ||
      (rb is Exact(x) && !x.start_fixed)
    if !need {
      continue
    }
    let p0 = ra.end()
    // A crossing at a shallow angle moves far for a small error in either curve (a line
    // ending on a curve within the join tolerance, or a chord of the polyline): where
    // the search finds none near the junction, the junction itself is the crossing,
    // moved onto the exact curve.
    let crossing = match refine_crossing(ra, rb, p0) {
      Some((p, _, _)) as found if p.dist(p0) < 1.0e-2 => found
      _ => project_junction(ra, rb, p0)
    }
    match crossing {
      Some((p, ta, tb)) if p.dist(p0) < 1.0e-2 => {
        runs[a].set_end(p, ta)
        runs[b].set_start(p, tb)
      }
      // The chords' crossing isn't the curves': only the piece holding it stays a chord.
      _ => {
        runs[a] = runs[a].give_up_end()
        runs[b] = runs[b].give_up_start()
      }
    }
  }
  let out = []
  for run in runs {
    run.push_segs(out)
  }
  out
}

///|
/// The run over the pieces `plain`, whose tags are `order`.
fn run_over(
  plain : Array[@values.Seg2],
  order : Array[Tag?],
  exact : Map[Int32, Array[@values.Seg2]],
) -> Run {
  guard order.get(0) is Some(Some(tag)) &&
    exact.get(tag.piece.curve) is Some(e) &&
    e.get(tag.piece.segment) is Some(s) &&
    plain is [first, ..] &&
    plain is [.., last] else {
    return Plain(plain)
  }
  let seg = if tag.forward { s } else { s.reversed() }
  let count = tag.piece.pieces
  // A run over every piece in order is the whole segment only from end to end: one that
  // starts or stops at a crossing inside its first or last piece (a split piece keeps
  // its tag) has as many pieces but is a part of it (#17462).
  let mut whole = plain.length() == count
  if whole {
    for i, t in order {
      let want = if tag.forward { i } else { count - 1 - i }
      if !(t is Some(t) && t.piece.piece == want) {
        whole = false
        break
      }
    }
    whole = whole &&
      first.start().dist(seg.start()) < MERGE_TOL &&
      last.end().dist(seg.end()) < MERGE_TOL
  }
  if whole {
    return Exact({
      seg,
      t0: 0.0,
      t1: 1.0,
      start_fixed: true,
      end_fixed: true,
      plain,
      start_chord: false,
      end_chord: false,
    })
  }
  let a = first.start()
  let b = last.end()
  let t0 = seg.closest_param(a)
  let t1 = seg.closest_param(b)
  // Ends that are the segment's own ends need no search.
  let snap = (t : Double, p : @values.Vec2, at : Double) => {
    (t - at).abs() < 1.0e-6 && seg.point_at(at).dist(p) < 1.0e-6
  }
  let start_fixed = snap(t0, a, 0.0)
  let end_fixed = snap(t1, b, 1.0)
  let t0 = if start_fixed { 0.0 } else { t0 }
  let t1 = if end_fixed { 1.0 } else { t1 }
  if t1 - t0 > 1.0e-9 {
    Exact({
      seg,
      t0,
      t1,
      start_fixed,
      end_fixed,
      plain,
      start_chord: false,
      end_chord: false,
    })
  } else {
    Plain(plain)
  }
}

///|
/// A stretch of a profile loop: plain segments, or (part of) an exact free-form
/// segment.
priv enum Run {
  Plain(Array[@values.Seg2])
  Exact(ExactRun)
}

///|
/// `seg` (in loop direction) between parameters `t0` and `t1`; fixed ends are exact;
/// `plain` is the polyline fallback; the chords keep its first or last piece at an end
/// given up.
priv struct ExactRun {
  seg : @values.Seg2
  mut t0 : Double
  mut t1 : Double
  mut start_fixed : Bool
  mut end_fixed : Bool
  plain : Array[@values.Seg2]
  mut start_chord : Bool
  mut end_chord : Bool
}

///|
fn Run::end(self : Run) -> @values.Vec2 {
  match self {
    Plain([.., last]) => last.end()
    Plain(_) => @values.vec2_zero
    Exact(x) => x.seg.point_at(x.t1)
  }
}

///|
/// The segment at the run's end and the parameter of the end on it.
fn Run::end_geom(self : Run) -> (@values.Seg2, Double)? {
  match self {
    Plain([.., last]) => Some((last, 1.0))
    Plain(_) => None
    Exact(x) => Some((x.seg, x.t1))
  }
}

///|
/// The segment at the run's start and the parameter of the start on it.
fn Run::start_geom(self : Run) -> (@values.Seg2, Double)? {
  match self {
    Plain([first, ..]) => Some((first, 0.0))
    Plain(_) => None
    Exact(x) => Some((x.seg, x.t0))
  }
}

///|
fn Run::set_end(self : Run, p : @values.Vec2, t : Double) -> Unit {
  match self {
    Plain(v) => if v is [.., last] { v[v.length() - 1] = with_end(last, p) }
    Exact(x) => x.t1 = t
  }
}

///|
fn Run::set_start(self : Run, p : @values.Vec2, t : Double) -> Unit {
  match self {
    Plain(v) => if v is [first, ..] { v[0] = with_start(first, p) }
    Exact(x) => x.t0 = t
  }
}

///|
/// No exact crossing at the end: the exact curve stops at the last piece's start, a
/// chord after.
fn Run::give_up_end(self : Run) -> Run {
  guard self is Exact(x) && !x.end_fixed else { return self }
  let t = match x.plain {
    [_, .., last] => x.seg.closest_param(last.start())
    _ => x.t0
  }
  if t - x.t0 > 1.0e-9 {
    x.t1 = t
    x.end_fixed = true
    x.end_chord = true
    self
  } else {
    Plain(x.plain)
  }
}

///|
/// No exact crossing at the start: a chord, then the exact curve from the first piece's
/// end.
fn Run::give_up_start(self : Run) -> Run {
  guard self is Exact(x) && !x.start_fixed else { return self }
  let t = match x.plain {
    [first, .., _] => x.seg.closest_param(first.end())
    _ => x.t1
  }
  if x.t1 - t > 1.0e-9 {
    x.t0 = t
    x.start_fixed = true
    x.start_chord = true
    self
  } else {
    Plain(x.plain)
  }
}

///|
fn Run::push_segs(self : Run, out : Array[@values.Seg2]) -> Unit {
  match self {
    Plain(v) => out.append(v)
    Exact(x) => {
      if x.start_chord && x.plain is [first, ..] {
        out.push(first)
      }
      out.push(exact_part(x.seg, x.t0, x.t1))
      if x.end_chord && x.plain is [.., last] {
        out.push(last)
      }
    }
  }
}

///|
/// The part of `seg` between parameters `t0` and `t1`.
fn exact_part(seg : @values.Seg2, t0 : Double, t1 : Double) -> @values.Seg2 {
  if t0 <= 1.0e-12 && t1 >= 1.0 - 1.0e-12 {
    return seg
  }
  let s = if t1 < 1.0 - 1.0e-12 { seg.split_at(t1).0 } else { seg }
  if t0 <= 1.0e-12 {
    return s
  }
  // Conic halves are reparametrised: find t0's point again on the left part.
  let from = if t1 > 1.0e-12 { t0 / t1 } else { 0.0 }
  let u = local_param(s, seg.point_at(t0), from)
  s.split_at(u.fclamp(1.0e-9, 1.0 - 1.0e-9)).1
}

///|
/// Where the end of run `a` meets the start of run `b`, near `p`: the point and the
/// parameters on the two runs' segments (Newton on A(ta) = B(tb); lines and arcs extend
/// past their ends).
fn refine_crossing(
  a : Run,
  b : Run,
  p : @values.Vec2,
) -> (@values.Vec2, Double, Double)? {
  guard a.end_geom() is Some((sa, ta)) && b.start_geom() is Some((sb, tb)) else {
    return None
  }
  // Start from the parameters nearest the polyline crossing.
  let mut ta = local_param(sa, p, ta)
  let mut tb = local_param(sb, p, tb)
  for _ in 0..<50 {
    let f = sa.point_at(ta) - sb.point_at(tb)
    if f.len() < 1.0e-11 {
      let pt = if a is Plain(_) && b is Exact(_) {
        sb.point_at(tb)
      } else {
        sa.point_at(ta)
      }
      return if is_finite(ta) && is_finite(tb) {
        Some((pt, ta, tb))
      } else {
        None
      }
    }
    let da = sa.derivative(ta)
    let db = -sb.derivative(tb)
    let det = da.cross(db)
    if det.abs() < 1.0e-14 * da.len().fmax(1.0e-300) * db.len().fmax(1.0e-300) {
      return None
    }
    // Solve [da db] (dta, dtb)ᵀ = −f.
    ta -= f.cross(db) / det
    tb -= da.cross(f) / det
  }
  None
}

///|
/// The junction of an exact run with a plain one taken as the crossing, when it lies
/// within `JUNCTION_TOL` of the exact curve: the point on the curve nearest `p` and its
/// parameter (the plain run's end moves there). Only a line end moves: an arc's end can
/// only turn along its own circle, which would leave the joint open. Two exact runs have
/// no plain end to move.
fn project_junction(
  a : Run,
  b : Run,
  p : @values.Vec2,
) -> (@values.Vec2, Double, Double)? {
  let (seg, t, within) = match (a, b) {
    (Exact(x), Plain([Line(..), ..])) => {
      let t = local_param(x.seg, p, x.t1)
      (x.seg, t, t > x.t0 && t <= 1.0)
    }
    (Plain([.., Line(..)]), Exact(x)) => {
      let t = local_param(x.seg, p, x.t0)
      (x.seg, t, t >= 0.0 && t < x.t1)
    }
    _ => return None
  }
  let q = seg.point_at(t)
  if within && q.is_finite() && q.dist(p) <= JUNCTION_TOL {
    Some((q, t, t))
  } else {
    None
  }
}

///|
/// Parameter of the point of `s` nearest `p`, by Newton from `from`.
fn local_param(s : @values.Seg2, p : @values.Vec2, from : Double) -> Double {
  let mut t = from
  for _ in 0..<30 {
    let q = s.point_at(t)
    let d = s.derivative(t)
    let dd = d.dot(d)
    if dd < 1.0e-300 {
      break
    }
    let step = (p - q).dot(d) / dd
    t += step
    if step.abs() < 1.0e-15 {
      break
    }
  }
  t
}
