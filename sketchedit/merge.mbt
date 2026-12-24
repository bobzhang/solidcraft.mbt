// Merge Lines, from `crates/engine/src/cmd/sketch_merge_lines.rs`.

///|
/// Most lines one merge takes.
const MAX_MERGED : Int32 = 1000

///|
/// How far a line's end may sit off the run's line and still be on it (mm).
const ON_LINE : Double = 1.0e-6

///|
/// One piece of the run: where it starts and ends along the run's direction, and the points
/// there.
priv struct Part {
  lo : Double
  hi : Double
  p_lo : Int32
  p_hi : Int32
}

///|
/// Merge lines joined end to end on one straight line into the first of them, which keeps its
/// id and direction: its id and the ids of the lines that went. Direction relations of the
/// pieces move onto it, their lengths go, and a point between pieces that something else uses
/// stays on it.
pub fn merge_lines(
  sk : @sketch.Sketch,
  ids : Array[String],
) -> (String, Array[String]) raise Refused {
  if ids.length() > MAX_MERGED {
    raise Refused("at most \{MAX_MERGED} lines at once")
  }
  for id in ids {
    if sk.group_refusal(id) is Some(why) {
      raise Refused(why)
    }
  }
  let run : Array[Int32] = []
  for id in ids {
    guard sk.curve_index(id) is Some(c) else {
      raise Refused("unknown curve `\{id}`")
    }
    let curve = sk.curves[c]
    if !(curve.kind is Line(..)) {
      raise Refused("`\{id}` is not a line: only straight lines merge")
    }
    if curve.infinite {
      raise Refused("`\{id}` is an infinite line: it has no ends to merge")
    }
    if curve.link is Some(_) {
      raise Refused(
        "`\{id}` is projected from other geometry, which sets its ends: break its link first",
      )
    }
    if sk.offset_distance(id) is Some(_) {
      raise Refused(
        "`\{id}` is an offset, and its ends follow its source curves: break the offset association first",
      )
    }
    if !run.contains(c) {
      run.push(c)
    }
  }
  if run.length() < 2 {
    raise Refused("`curves` must name at least two lines to merge")
  }
  let kept = run[0]
  let kept_id = sk.curves[kept].id
  if run.any(c => sk.curves[c].construction != sk.curves[kept].construction) {
    raise Refused(
      "some of these lines are construction lines and some are not: make them one kind first",
    )
  }
  let line_ends = (c : Int32) => {
    match sk.curves[c].kind {
      Line(a~, b~) => (a, b)
      _ => (0, 0)
    }
  }
  let origin = at_point(sk, line_ends(kept).0)
  let whole = at_point(sk, line_ends(kept).1) - origin
  let length = whole.len()
  if length <= ON_LINE {
    raise Refused("`\{kept_id}` has no length")
  }
  let dir = whole.scale(1.0 / length)
  let across = @values.vec2(-dir.y, dir.x)
  let pieces = []
  // The pieces drawn against the kept line's direction.
  let reversed = []
  for c in run {
    let (a, b) = line_ends(c)
    let (qa, qb) = (at_point(sk, a) - origin, at_point(sk, b) - origin)
    if across.dot(qa).abs() > ON_LINE || across.dot(qb).abs() > ON_LINE {
      raise Refused("these lines don't lie on one straight line")
    }
    let (ta, tb) = (dir.dot(qa), dir.dot(qb))
    pieces.push(
      if ta <= tb {
        Part::{ lo: ta, hi: tb, p_lo: a, p_hi: b, }
      } else {
        reversed.push(c)
        { lo: tb, hi: ta, p_lo: b, p_hi: a, }
      },
    )
  }
  pieces.sort_by((x, y) => x.lo.compare(y.lo))
  // Each piece must start where the one before it ends: at one point, or points held together.
  let groups = coincident_points(sk)
  let joints : Array[(Int32, Int32)] = []
  for i in 1..<pieces.length() {
    let (prev, next) = (pieces[i - 1], pieces[i])
    if groups[prev.p_hi] != groups[next.p_lo] ||
      next.hi <= prev.hi ||
      (next.lo - prev.hi).abs() > ON_LINE {
      raise Refused(
        "these lines don't join end to end: each must start where another ends, with nothing overlapping",
      )
    }
    joints.push((prev.p_hi, next.p_lo))
  }
  let lo = pieces[0].p_lo
  let hi = pieces[pieces.length() - 1].p_hi
  let gone = run.filter(c => c != kept)
  let gone_ids = ids_of(sk, gone)
  // Every point where two pieces meet, by id: indices change when points go.
  let joint_ids = []
  for joint in joints {
    joint_ids.push(sk.points[joint.0].id)
    joint_ids.push(sk.points[joint.1].id)
  }
  // The pieces' constraints, onto the kept line. Its index stays until the others go.
  let in_run = (c : Int32) => run.contains(c)
  let pmap = (p : Int32) => {
    for joint in joints {
      if joint.1 == p {
        return Some(joint.0)
      }
    }
    Some(p)
  }
  let cmap = (c : Int32) => Some(if in_run(c) { kept } else { c })
  let distinct = (list : Array[Int32]) => {
    for i, x in list {
      for j in 0..<i {
        if list[j] == x {
          return false
        }
      }
    }
    true
  }
  keep_constraints(sk, k => {
    match k.kind {
      Midpoint(p~, l=c) | PointAlong(p~, c~, ..) if in_run(c) =>
        k.kind = PointOnCurve(p~, c=kept)
      Length(l~, ..) if in_run(l) => return false
      // An angle measured along a piece drawn the other way is half a turn off on the kept line.
      Angle(a~, b~, value~, flip~) if reversed.contains(a) !=
        reversed.contains(b) => k.kind = Angle(a~, b~, value~, flip=!flip)
      LineAngle(l~, value~) if reversed.contains(l) => {
        if k.param is Some(_) {
          return false
        }
        let turned = (value + 2.0 * PI) % (2.0 * PI)
        k.kind = LineAngle(
          l~,
          value=(if turned < 0.0 { turned + 2.0 * PI } else { turned }) - PI,
        )
      }
      Equal(a~, b~) | SlotOverallLength(a~, b~, ..) if in_run(a) || in_run(b) =>
        return false
      _ => ()
    }
    guard k.kind.remap(pmap, cmap) is Some(kind) else { return false }
    k.kind = kind
    if kind is PointOnCurve(p~, c~) && c == kept && (p == lo || p == hi) {
      return false
    }
    let (ps, cs) = kind.indices()
    distinct(ps) && distinct(cs)
  })
  // What every piece had is now said of the kept line more than once.
  let seen = []
  keep_constraints(sk, k => {
    if !k.kind.indices().1.contains(kept) {
      return true
    }
    if seen.contains(k.kind) {
      return false
    }
    seen.push(k.kind)
    true
  })
  sk.curves[kept].kind = Line(a=lo, b=hi)
  for joint in joints {
    let (rep, other) = joint
    if rep != other {
      for i in 0..<sk.curves.length() {
        if !in_run(i) {
          swap_point(sk, i, other, rep)
        }
      }
    }
  }
  // A point between pieces stays when another curve or a constraint still uses it. The pieces
  // about to go let go of it first, or it would go with them.
  let stay = []
  for joint in joints {
    let p = joint.0
    let mut used = sk.constraints.any(k => k.kind.indices().0.contains(p))
    for i, c in sk.curves {
      if !in_run(i) && c.kind.point_ids().contains(p) {
        used = true
      }
    }
    if used {
      stay.push(p)
    }
  }
  for p in stay {
    if !sk.constraints.any(k => k.kind == PointOnCurve(p~, c=kept)) {
      put_c(sk, PointOnCurve(p~, c=kept))
    }
    for c in gone {
      swap_point(sk, c, p, lo)
    }
  }
  sk.remove_curves(gone)
  // The kept line's own old ends between pieces, when nothing uses them now.
  let loose = []
  for id in joint_ids {
    if sk.point_index(id) is Some(p) &&
      !loose.contains(p) &&
      !sk.curves.any(c => c.kind.point_ids().contains(p)) &&
      !sk.constraints.any(k => k.kind.indices().0.contains(p)) {
      loose.push(p)
    }
  }
  sk.remove_points(loose)
  (kept_id, gone_ids)
}
