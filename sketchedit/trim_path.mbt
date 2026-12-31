// A trim along a path drawn across the sketch, `trim_along` of `crates/engine/src/cmd/sketch_modify.rs`,
// and the curves joined end to end, `Sketch::chain` of `crates/sketch/src/model.rs`.

///|
/// Most pieces one path takes away.
const MAX_PATH_TRIMS : Int32 = 4096

///|
/// What a trim along a path did.
#derive(Eq, Debug)
pub(all) struct PathTrims {
  trimmed : Array[Trimmed]
  /// Each piece that went, as a polyline.
  removed : Array[Array[@values.Vec2]]
  /// Why crossings were passed over, each reason once.
  skipped : Array[String]
}

///|
/// Trim each piece the path crosses, in the order it crosses them. Refused when none can be.
pub fn trim_path(
  sk : @sketch.Sketch,
  path : Array[@values.Vec2],
) -> PathTrims raise Refused {
  if path.length() < 2 {
    raise Refused("a path needs at least two places")
  }
  let out : PathTrims = { trimmed: [], removed: [], skipped: [], }
  let mut after = (0, @double.neg_infinity)
  for _ in 0..<MAX_PATH_TRIMS {
    guard next_crossing(sk, path, after) is Some((segment, t, ci, at)) else {
      break
    }
    after = (segment, t)
    let work = sk.copy()
    try {
      let gone = trim_piece(work, ci, at).unwrap_or([])
      let done = trim(work, ci, at)
      sk.become(work)
      out.trimmed.push(done)
      out.removed.push(gone)
    } catch {
      Refused(why) => if !out.skipped.contains(why) { out.skipped.push(why) }
    }
  }
  if out.trimmed.is_empty() {
    raise Refused(
      out.skipped
      .get(0)
      .unwrap_or("the path crosses no curve that can be trimmed"),
    )
  }
  out
}

///|
/// The first place along `path` past `after` (its segment, and how far along that) where it crosses a
/// curve that can be trimmed: segment, how far along, curve, place.
fn next_crossing(
  sk : @sketch.Sketch,
  path : Array[@values.Vec2],
  after : (Int32, Double),
) -> (Int32, Double, Int32, @values.Vec2)? {
  let lines = []
  for ci in 0..<sk.curves.length() {
    if can_trim(sk, ci) {
      lines.push((ci, line_of(sk, ci)))
    }
  }
  for segment in after.0..<(path.length() - 1) {
    let (a, b) = (path[segment], path[segment + 1])
    let from = if segment == after.0 { after.1 } else { @double.neg_infinity }
    let mut best : (Double, Int32, @values.Vec2)? = None
    for line in lines {
      let (ci, line) = line
      for i in 1..<line.length() {
        if crossing(a, b, line[i - 1], line[i]) is Some((t, at)) &&
          t > from + 1.0e-9 &&
          (best is None || (best is Some(found) && t < found.0)) {
          best = Some((t, ci, at))
        }
      }
    }
    if best is Some((t, ci, at)) {
      return Some((segment, t, ci, at))
    }
  }
  None
}

///|
fn can_trim(sk : @sketch.Sketch, ci : Int32) -> Bool {
  let c = sk.curves[ci]
  if c.infinite || sk.is_freeform_offset_output(c.id) {
    return false
  }
  if sk.is_linked_curve(ci) {
    refuse_unlive(sk, ci) catch {
      Refused(_) => return false
    }
  }
  true
}

///|
/// Points along a curve, close enough that a crossing of the line through them is one of the curve.
fn line_of(sk : @sketch.Sketch, ci : Int32) -> Array[@values.Vec2] {
  guard @sketch.shape_of(sk, ci) is Some(shape) else { return sk.polyline(ci) }
  let (from, to) = shape.range()
  let steps = if sk.curves[ci].kind is Line(..) { 1 } else { 256 }
  Array::makei(steps + 1, i => {
    shape.point(from + (to - from) * i.to_double() / steps.to_double())
  })
}

///|
/// Where the segment from `a` to `b` crosses the one from `c` to `d`: how far along the first, and the
/// place.
fn crossing(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> (Double, @values.Vec2)? {
  let (r, s) = (b - a, d - c)
  let den = r.cross(s)
  if den.abs() <=
    1.0e-15 * Double::max(Double::max(r.len2(), s.len2()), 1.0e-30) {
    return None
  }
  let t = (c - a).cross(s) / den
  let u = (c - a).cross(r) / den
  if t >= 0.0 && t <= 1.0 && u >= 0.0 && u <= 1.0 {
    Some((t, a + r.scale(t)))
  } else {
    None
  }
}

///|
/// The curves joined end to end with curve `ci`, through shared or coincident points: `ci` first, then
/// the others as the sketch has them. An ellipse and its axes count as joined.
pub fn chain(sk : @sketch.Sketch, ci : Int32) -> Array[Int32] {
  let count = sk.curves.length()
  if ci < 0 || ci >= count {
    return []
  }
  let root = Array::makei(sk.points.length(), i => i)
  fn top(i : Int32) -> Int32 {
    let mut i = i
    while root[i] != i {
      i = root[i]
    }
    i
  }

  for c in sk.constraints {
    if c.kind is Coincident(p~, q~) {
      root[top(p)] = top(q)
    }
  }
  let at : Map[Int32, Array[Int32]] = Map([])
  let ends = sk.curves.mapi((i, c) => {
    guard c.kind.ends() is Some((a, b)) else { return [] }
    let own = if top(a) == top(b) { [top(a)] } else { [top(a), top(b)] }
    for p in own {
      at.get_or_init(p, () => []).push(i)
    }
    own
  })
  let groups = []
  for e in 0..<count {
    if sk.ellipse_axis_lines(e) is Some((major, minor)) {
      let group = [e]
      if major is Some((line, _)) {
        group.push(line)
      }
      if minor is Some((line, _, _)) {
        group.push(line)
      }
      groups.push(group)
    }
  }
  let seen = Array::make(count, false)
  let stack = [ci]
  while stack.pop() is Some(i) {
    if seen[i] {
      continue
    }
    seen[i] = true
    for p in ends[i] {
      for j in at.get(p).unwrap_or([]) {
        stack.push(j)
      }
    }
    for group in groups {
      if group.contains(i) {
        stack.append(group)
      }
    }
  }
  let out = [ci]
  for i in 0..<count {
    if seen[i] && i != ci {
      out.push(i)
    }
  }
  out
}
