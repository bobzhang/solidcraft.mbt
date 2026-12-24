// Ported from solidcore-sweep: sweep/loft_sections.rs (`Traced`, "Circles", "Matching"): the
// sections of a loft wound alike, cut to the vertices they share and started alike. Without
// connectors, which this port refuses; what rails do to it is in guides.mbt.

///|
/// The smallest arc a circle is split into (radians).
const MIN_SWEEP : Double = 1.0e-9

///|
/// A closed loft section: its plane and its loop in the plane's coordinates, end to end.
priv struct LoftSection {
  origin : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  segs : Array[@values.Seg2]
}

///|
/// A section as the walls are built through it.
priv struct MatchedSection {
  segs : Array[@values.Seg2]
  /// For each segment, the given segments it runs over (increasing).
  from : Array[Array[Int32]]
  /// For each segment, whether it goes on the run of one curve of the segment before it: the
  /// same in every section, never at 0.
  joins : Array[Bool]
}

///|
/// A loop as the matching carries it: its segments, the given segments each runs over, and
/// whether the vertex each starts at is a feature the other sections' vertices pair with (a
/// missing entry is hard).
priv struct Traced {
  segs : Array[@values.Seg2]
  from : Array[Array[Int32]]
  hard : Array[Bool]
}

///|
fn Traced::is_hard(self : Traced, i : Int32) -> Bool {
  self.hard.get(i).unwrap_or(true)
}

///|
fn Traced::reversed(self : Traced) -> Traced {
  let n = self.segs.length()
  {
    segs: self.segs.rev().map(seg_reversed),
    from: self.from.rev(),
    // segment j of the reversed loop starts where segment n - 1 - j ended
    hard: Array::makei(n, j => self.is_hard((n - j) % n)),
  }
}

///|
/// Counter-clockwise; clockwise when `back`.
fn Traced::oriented(self : Traced, back : Bool) -> Traced {
  if (loop_area(self.segs) >= 0.0) == back {
    self.reversed()
  } else {
    self
  }
}

///|
fn Traced::rotate_left(self : Traced, k : Int32) -> Traced {
  let n = self.segs.length()
  if k >= n {
    return self
  }
  {
    segs: rotated(self.segs, k),
    from: rotated(self.from, k),
    hard: Array::makei(n, i => self.is_hard((i + k) % n)),
  }
}

///|
/// Each segment `i` split at the parameters `cuts[i]` (increasing, inside (0, 1)); the vertex of
/// cut `j` of segment `i` hard as `hard[i][j]` says (a missing entry is hard).
fn Traced::cut(
  self : Traced,
  cuts : Array[Array[Double]],
  hard : Array[Array[Bool]],
) -> Traced raise LoftError {
  let out : Traced = { segs: [], from: [], hard: [], }
  for i, s in self.segs {
    let from = at(self.from, i)
    out.hard.push(self.is_hard(i))
    let mut rest = s
    let mut done = 0.0
    // a conic's remaining piece as homogeneous control points, whose parameter is the
    // segment's own
    let mut rest_h = match s {
      Conic(..) => Some(span_of(s))
      _ => None
    }
    for j, t in cuts.get(i).unwrap_or([]) {
      if !(t > done && t < 1.0) {
        unpaired()
      }
      let u = (t - done) / (1.0 - done)
      let (piece, after) = match rest_h {
        Some(h) => {
          let (l, r) = split_plane_span(h, u)
          rest_h = Some(r)
          guard conic_of(l) is Some(a) && conic_of(r) is Some(b) else {
            unpaired()
          }
          (a, b)
        }
        None => {
          guard seg_split(rest, u) is Some(x) else { unpaired() }
          x
        }
      }
      out.segs.push(piece)
      out.from.push(from)
      out.hard.push(
        match hard.get(i) {
          Some(h) => h.get(j).unwrap_or(true)
          None => true
        },
      )
      rest = after
      done = t
    }
    out.segs.push(rest)
    out.from.push(from)
  }
  out
}

///|
/// The loop without its segments of no length: the piece before each runs over it too.
fn Traced::without_points(self : Traced) -> Traced raise LoftError {
  let lengths = self.segs.map(seg_length)
  if !lengths.iter().all(l => l.is_finite()) ||
    !self.segs.iter().all(s => finite2(seg_start(s)) && finite2(seg_end(s))) {
    no_length()
  }
  let n = self.segs.length()
  let mut first = 0
  while first < n && !(lengths[first] > 0.0) {
    first = first + 1
  }
  if first == n {
    no_length()
  }
  let out : Traced = { segs: [], from: [], hard: [], }
  let mut pending = false
  for step in 0..<n {
    let i = (first + step) % n
    let from = at(self.from, i)
    if lengths[i] > 0.0 {
      out.segs.push(self.segs[i])
      out.from.push(from)
      out.hard.push(self.is_hard(i) || pending)
      pending = false
    } else {
      pending = pending || self.is_hard(i)
      let last = out.from.length() - 1
      out.from[last] = united([at(out.from, last), from])
    }
  }
  if pending {
    out.hard[0] = true
  }
  out
}

///|
/// The numbers of all lists, each once, increasing.
fn united(lists : Array[Array[Int32]]) -> Array[Int32] {
  let out : Array[Int32] = []
  for l in lists {
    for x in l {
      if !out.contains(x) {
        out.push(x)
      }
    }
  }
  out.sort()
  out
}

///|
/// `n` increasing break angles of one turn round a circle following a lead loop: `angles` (the
/// lead's vertex directions) when they go round once in order in the lead's direction, otherwise
/// from the first of them at the lead's perimeter `fractions`, or evenly.
fn circle_breaks(
  n : Int32,
  angles : Array[Double],
  fractions : Array[Double],
  clockwise : Bool,
) -> Array[Double] {
  let sign = if clockwise { -1.0 } else { 1.0 }
  let along = angles.map(a => sign * a)
  let run = match (if along.length() == n { one_turn(along) } else { None }) {
    Some(run) => run
    None => {
      let start = match along.get(0) {
        Some(a) if a.is_finite() => a
        _ => 0.0
      }
      let f = if usable_fractions(n, fractions) {
        fractions
      } else {
        Array::makei(n, i => i.to_double() / n.to_double())
      }
      f.map(f => start + TAU * f)
    }
  }
  let breaks = run.map(a => sign * a)
  if clockwise {
    breaks.rev_in_place()
  }
  breaks
}

///|
/// `along` unwrapped into one increasing turn, or `None` when they do not go round once in
/// order.
fn one_turn(along : Array[Double]) -> Array[Double]? {
  let out : Array[Double] = []
  for i, x in along {
    if !x.is_finite() {
      return None
    }
    if i == 0 {
      out.push(x)
      continue
    }
    let prev = out[i - 1]
    let step = rem_euclid(x - prev, TAU)
    if step <= MIN_SWEEP {
      return None
    }
    out.push(prev + step)
  }
  guard out.get(0) is Some(first) && out.last() is Some(last) else {
    return None
  }
  if last - first < TAU - MIN_SWEEP {
    Some(out)
  } else {
    None
  }
}

///|
/// `fractions` are `n` finite, strictly increasing shares of a turn from 0, all under one.
fn usable_fractions(n : Int32, fractions : Array[Double]) -> Bool {
  guard fractions.length() == n &&
    fractions.get(0) is Some(first) &&
    fractions.last() is Some(last) else {
    return false
  }
  if !(first.abs() < MIN_SWEEP && last.is_finite() && last < 1.0 - MIN_SWEEP) {
    return false
  }
  for i in 1..<n {
    if !(fractions[i] - fractions[i - 1] > MIN_SWEEP) {
      return false
    }
  }
  true
}

///|
/// An arc as its counter-clockwise start angle and (positive) sweep.
fn arc_span(s : @values.Seg2) -> (Double, Double)? {
  match s {
    Arc(start~, sweep~, ..) =>
      Some(if sweep < 0.0 { (start + sweep, -sweep) } else { (start, sweep) })
    _ => None
  }
}

///|
/// Which arcs of `originals` each arc of `pieces` (arcs of the same circle) runs over.
fn arc_overlaps(
  pieces : Array[@values.Seg2],
  originals : Array[@values.Seg2],
) -> Array[Array[Int32]] {
  let eps = 1.0e-9
  pieces.map(p => {
    let out : Array[Int32] = []
    if arc_span(p) is Some((p0, pw)) {
      for j, o in originals {
        if arc_span(o) is Some((o0, ow)) {
          let d = rem_euclid(o0 - p0, TAU)
          if d < pw - eps || d + ow > TAU + eps || ow >= TAU - eps {
            out.push(j)
          }
        }
      }
    }
    out
  })
}

///|
/// The full circle `l` re-split into `n` arcs to follow a loop of `n` vertices whose directions
/// from its centre, seen in this loop's plane, are `angles`, counter-clockwise.
fn circle_resampled(
  l : Traced,
  n : Int32,
  angles : Array[Double],
  fractions : Array[Double],
  clockwise : Bool,
) -> Traced raise LoftError {
  guard is_circle(l.segs) &&
    n > 0 &&
    l.segs.get(0) is Some(Arc(center~, radius~, ..)) else {
    unpaired()
  }
  let a = circle_breaks(n, angles, fractions, clockwise)
  let segs : Array[@values.Seg2] = Array::makei(a.length(), i => {
    let s = a[i]
    let e = if i + 1 < a.length() { a[i + 1] } else { a[0] + TAU }
    Arc(center~, radius~, start=s, sweep=e - s)
  })
  let from = arc_overlaps(segs, l.segs).map(js => {
    united(js.map(j => l.from.get(j).unwrap_or([])))
  })
  { segs, from, hard: [], }
}

///|
/// A unit vector perpendicular to `n`.
fn any_perp(n : @values.Vec3) -> @values.Vec3 {
  let other = if n.x.abs() < 0.9 {
    v3(1.0, 0.0, 0.0)
  } else {
    v3(0.0, 1.0, 0.0)
  }
  unit3(n.cross(other)).unwrap_or(v3(1.0, 0.0, 0.0))
}

///|
fn unit3(a : @values.Vec3) -> @values.Vec3? {
  let l = a.dot(a).sqrt()
  if l > 1.0e-300 && l.is_finite() {
    Some(a.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// `axis` (perpendicular to the unit normal `from`) carried onto the plane of the unit normal
/// `to` by the least rotation taking `from` onto `to`.
fn carried(
  axis : @values.Vec3,
  from : @values.Vec3,
  to : @values.Vec3,
) -> @values.Vec3 {
  let k = from.cross(to)
  let sin = k.dot(k).sqrt()
  let cos = from.dot(to)
  let turned = match unit3(k) {
    Some(k) if sin > 1.0e-12 =>
      axis.scale(cos) +
      k.cross(axis).scale(sin) +
      k.scale(k.dot(axis) * (1.0 - cos))
    _ => axis
  }
  unit3(turned - to.scale(to.dot(turned))).unwrap_or_else(() => any_perp(to))
}

///|
/// `cuts` (parameters of the segments `from`) carried to the segments `to` that run beside
/// them: each cut at the same share of its segment's length.
fn carried_cuts(
  cuts : Array[Array[Double]],
  from : Array[@values.Seg2],
  to : Array[@values.Seg2],
) -> Array[Array[Double]] {
  cuts.mapi((i, ts) => {
    match (from.get(i), to.get(i)) {
      (Some(f), Some(g)) if !(is_plain(f) && is_plain(g)) => {
        let (lf, lg) = (seg_length(f), seg_length(g))
        ts.map(t => {
          let share = if lf > 0.0 { length_to(f, t) / lf } else { t }
          param_at(g, share * lg, lg)
        })
      }
      _ => ts
    }
  })
}

///|
/// The farthest a section's curve reaches from its plane's origin; not a number where a point
/// is not finite.
fn extent(segs : Array[@values.Seg2]) -> Double {
  let mut most = 0.0
  let add = (e : Double) => {
    most = if most.is_nan() || e.is_nan() {
      @double.not_a_number
    } else {
      fmax(most, e)
    }
  }
  for s in segs {
    match s {
      Arc(center~, radius~, ..) => add(len_of(center) + radius.abs())
      _ =>
        for q in controls(s) {
          add(len_of(q))
        }
    }
  }
  most
}

///|
/// A section's plane axes are a frame its points can be placed through: finite, of skew under
/// one, and moving no point of the section by more than the zone tolerance.
fn axes_fit(s : LoftSection) -> Bool {
  let (lx, ly) = (s.x.dot(s.x).sqrt(), s.y.dot(s.y).sqrt())
  let a = s.x.dot(s.y).abs()
  if a.is_nan() || lx.is_nan() || ly.is_nan() {
    return false
  }
  let skew = fmax(fmax(a, (lx - 1.0).abs()), (ly - 1.0).abs())
  skew < 1.0 && skew * extent(s.segs) <= MIN_EDGE
}

///|
/// The segment and parameter of the closed loop `l` nearest the plane point `q`: the first of
/// equal nearest points along it from its own start.
fn nearest_place(l : Traced, q : @values.Vec2) -> (Int32, Double) {
  let size = fmax(extent(l.segs), 1.0)
  let mut best = (0, 0.0)
  let mut least = @double.infinity
  for e, s in l.segs {
    let (t, d) = nearest_closely(s, q)
    if e == 0 || d < least - 1.0e-9 * size {
      best = (e, t)
      least = d
    }
  }
  best
}

///|
/// The closed loop `l` started at the parameter `t` of its segment `e`: cut there unless it is
/// a vertex (or within `MIN_EDGE` of one along the loop); the start is a feature of its own.
fn started_at(l : Traced, e : Int32, t : Double) -> Traced raise LoftError {
  let n = l.segs.length()
  let seg = at(l.segs, e)
  let along = length_to(seg, t)
  let whole = seg_length(seg)
  let t = if along < MIN_EDGE {
    0.0
  } else if whole - along < MIN_EDGE {
    1.0
  } else {
    t
  }
  let out = if t <= CUT_GAP {
    l.rotate_left(e)
  } else if t >= 1.0 - CUT_GAP {
    l.rotate_left(wrap(e + 1, n))
  } else {
    l
    .cut(Array::makei(n, i => if i == e { [t] } else { [] }), [])
    .rotate_left(e + 1)
  }
  let hard = Array::makei(out.segs.length(), i => i == 0 || out.is_hard(i))
  { ..out, hard, }
}

///|
/// A section wound for the matching: its loop, whether its plane faces back from the one
/// before, and its frame for the pairing.
priv struct Wound {
  l : Traced
  back : Bool
  frame : Frame
}

///|
/// The share of a loop's perimeter before each of its vertices.
fn shares_of(l : Traced) -> Array[Double] {
  let lengths = l.segs.map(seg_length)
  let total = sum_of(lengths)
  let mut before = 0.0
  lengths.map(x => {
    let f = before / total
    before = before + x
    f
  })
}

///|
/// The loft's closed sections, given in loft order, matched as its walls are built through them:
/// each wound the way the one before it is, cut to the vertices it shares with the others, and
/// started at the segment that joins the first segment of the section before it.
/// `joins[s][i]` says that segment `i` of section `s` comes from the drawn curve of the segment
/// before it (segment 0 from that of the last); empty, no segment does and all vertices are
/// features. A section that would get more than `max_segments` segments is refused.
fn match_runs(
  sections : Array[LoftSection],
  joins : Array[Array[Bool]],
  max_segments : Int32,
  guides~ : Array[Array[SectionPoint]] = [],
) -> Array[MatchedSection] raise LoftError {
  let joined = !joins.is_empty()
  guard sections.get(0) is Some(first) else {
    raise Invalid("a loft needs sections")
  }
  for s in sections {
    if s.segs.is_empty() {
      raise Invalid("empty section")
    }
    if !(axes_fit(s) && s.origin.is_finite()) {
      no_length()
    }
    if is_circle(s.segs) {
      for a in s.segs {
        guard a is Arc(center~, radius~, start~, sweep~) &&
          finite2(center) &&
          radius.is_finite() &&
          radius > 0.0 &&
          start.is_finite() &&
          sweep.is_finite() else {
          no_length()
        }
      }
    }
  }
  let check_count = (n : Int32) => {
    if n > max_segments {
      raise Unsupported("matched loft sections of \{n} segments")
    }
  }
  // Each section wound as the one before it, and the frame the pairing compares sections in:
  // the first plane's axes, carried from each plane to the next by the least rotation that
  // takes one normal onto the other.
  let first_normal = first.x.cross(first.y)
  let mut normal = first_normal
  let mut axis = first.x
  let wound : Array[Wound] = []
  let mut before : @values.Vec3? = None
  let planes : Array[Placed] = sections.map(s => {
    origin: s.origin,
    x: s.x,
    y: s.y,
  })
  for si, s in sections {
    let pn = s.x.cross(s.y)
    let middle = planes[si].point(loop_centroid(s.segs))
    let back = match before {
      Some(c) => {
        let step = middle - c
        let (a, b) = (normal.dot(step), pn.dot(step))
        (a < 0.0 && b > 0.0) || (a > 0.0 && b < 0.0)
      }
      None => false
    }
    before = Some(middle)
    let n = if back { pn.scale(-1.0) } else { pn }
    axis = carried(axis, normal, n)
    normal = n
    let side = n.cross(axis)
    // A vertex is soft where its segment comes from the curve of the one before and carries it
    // on without a corner.
    let count = s.segs.length()
    let hard = if joined {
      Array::makei(count, i => {
        let same = match joins.get(si) {
          Some(j) => j.get(i).unwrap_or(false)
          None => false
        }
        let u = seg_tangent(s.segs[(i + count - 1) % count], 1.0)
        let v = seg_tangent(s.segs[i], 0.0)
        !(same && smooth(v3(u.x, u.y, 0.0), v3(v.x, v.y, 0.0)))
      })
    } else {
      []
    }
    let given : Traced = {
      segs: s.segs,
      from: Array::makei(count, i => [i]),
      hard,
    }
    let l = given.oriented(back)
    let frame = Frame::new(
      v2(axis.dot(s.x), axis.dot(s.y)),
      v2(side.dot(s.x), side.dot(s.y)),
      l.segs,
    )
    wound.push({ l, back, frame, })
  }
  // A rail's point on section `si`, in its plane.
  let guide_point = (g : Int32, si : Int32) => {
    let p = at(at(guides, g), si)
    seg_point(at(sections[si].segs, p.piece), p.fraction)
  }
  // The sections that are not circles, paired one after the other; each pairing cuts every
  // section paired before it the same way. With runs, the pairing starts at the first section
  // with a feature and goes on from it both ways.
  let others : Array[Int32] = []
  for k, w in wound {
    if !is_circle(w.l.segs) {
      others.push(k)
    }
  }
  let mut origin = 0
  if joined {
    for i, k in others {
      let l = wound[k].l
      if Array::makei(l.segs.length(), i => l.is_hard(i)).contains(true) {
        origin = i
        break
      }
    }
  }
  // positions in `others`, each with its neighbour's
  let order : Array[(Int32, Int32)] = []
  for i in origin..<others.length() {
    order.push((i, if i == origin { -1 } else { i - 1 }))
  }
  for i in 0..<origin {
    order.push((origin - 1 - i, origin - i))
  }
  let done : Array[Traced?] = Array::make(wound.length(), None)
  let paired : Array[Int32] = []
  for x in order {
    let k = at(others, x.0)
    let w = at(wound, k)
    let mut l = w.l.without_points()
    let neighbour = if x.1 < 0 {
      None
    } else {
      let q = at(others, x.1)
      guard done[q] is Some(r) else { unpaired() }
      Some((q, r))
    }
    // Whether this is a smooth section started beside its neighbour's start: the two starts
    // are then one pair.
    let mut pair_starts = false
    if joined {
      // started at a feature: its first, or for one smooth run the start rule's point
      let mut feature = -1
      for i in 0..<l.segs.length() {
        if l.is_hard(i) {
          feature = i
          break
        }
      }
      if feature >= 0 {
        l = l.rotate_left(feature)
      } else if neighbour is Some((q, other)) && !guides.is_empty() {
        // where the first rail's point pairs by its share of the length
        l = started_by_share(l, guide_point(0, k), other, guide_point(0, q))
        pair_starts = true
      } else if neighbour is Some((q, other)) {
        let start = wound[q].frame.point(seg_start(at(other.segs, 0)))
        let near = nearest_place(l, w.frame.plane_point(start))
        let mut smooth_run = true
        for i in 1..<other.segs.length() {
          smooth_run = smooth_run && !other.is_hard(i)
        }
        let (e, t) = if smooth_run && planes[q].parallel(planes[k]) {
          unfolded_start(other.segs, planes[q], l.segs, planes[k], near).unwrap_or(
            near,
          )
        } else {
          near
        }
        l = started_at(l, e, t)
        pair_starts = true
      }
      l = {
        ..l,
        hard: Array::makei(l.segs.length(), i => i == 0 || l.is_hard(i)),
      }
    }
    guard neighbour is Some((last, prev)) else {
      check_count(l.segs.length())
      done[k] = Some(l)
      paired.push(k)
      continue
    }
    let c = correspond(prev, wound[last].frame, l, w.frame, pair_starts)
    if c.a_cuts.iter().any(v => !v.is_empty()) {
      for q in paired {
        if done[q] is Some(r) {
          let cuts = if q == last {
            c.a_cuts
          } else {
            carried_cuts(c.a_cuts, prev.segs, r.segs)
          }
          done[q] = Some(r.cut(cuts, c.a_hard))
        }
      }
    }
    let next = l.cut(c.b_cuts, c.b_hard).rotate_left(c.b_start)
    check_count(next.segs.length())
    done[k] = Some(next)
    paired.push(k)
  }
  // What the first section follows when it is a circle: the section the pairing started at, or
  // with circles only, the one with the most segments, wound as the first.
  let lead : (Int32, Traced) = match paired.get(0) {
    Some(f) => {
      guard done[f] is Some(t) else { unpaired() }
      (f, t)
    }
    None => {
      let mut f = 0
      for k, w in wound {
        if w.l.segs.length() >= wound[f].l.segs.length() {
          f = k
        }
      }
      let n = sections[f].x.cross(sections[f].y)
      (f, wound[f].l.oriented(n.dot(first_normal) < 0.0))
    }
  }
  let out : Array[Traced] = []
  let mut followed = lead
  for k, w in wound {
    if done[k] is Some(r) {
      out.push(r)
      followed = (k, r)
      continue
    }
    let (fi, fl) = followed
    // Break directions: the followed vertices' directions from its centroid, carried through
    // the frame the sections share into this plane's axes.
    let fc = loop_centroid(fl.segs)
    let there = fl.segs.map(s => {
      w.frame.undir(wound[fi].frame.dir(seg_start(s) - fc))
    })
    let mut r = if guides.is_empty() {
      let made = circle_resampled(
        w.l,
        fl.segs.length(),
        there.map(angle2),
        shares_of(fl),
        w.back,
      ).oriented(w.back)
      // Start where every vertex lines up best with the followed one of the same number.
      let c = loop_centroid(made.segs)
      let m = made.segs.length()
      let mut turn = 0
      let mut most = 0.0
      for k in 0..<m {
        let mut fit = 0.0
        for i, d in there {
          fit = fit + dot2(seg_start(made.segs[(i + k) % m]) - c, d)
        }
        if k == 0 || total_cmp(fit, most) > 0 {
          most = fit
          turn = k
        }
      }
      made.rotate_left(turn)
    } else {
      guard w.l.segs.get(0) is Some(Arc(center~, ..)) else { unpaired() }
      let pins : Array[Pin] = []
      for g in 0..<guides.length() {
        // where the rail meets the followed loop: its segment and that segment's parameter
        let (e, t) = nearest_segment(fl, guide_point(g, fi))
        pins.push({
          x: rem_euclid(e.to_double() + t, fl.segs.length().to_double()),
          angle: angle2(guide_point(g, k) - center),
        })
      }
      circle_pinned(w.l, w.back, fl, there.map(angle2), shares_of(fl), pins)
    }
    let m = r.segs.length()
    check_count(m)
    // A circle has no features of its own: its vertices are those it follows.
    if joined && fl.segs.length() == m {
      r = { ..r, hard: Array::makei(m, i => fl.is_hard(i)), }
    }
    out.push(r)
    followed = (k, r)
  }
  // A joint goes on a run where no section has a feature there; every section starts at one.
  let count = at(out, 0).segs.length()
  if !out.iter().all(t => t.segs.length() == count) {
    unpaired()
  }
  let boundary = Array::makei(count, i => {
    !joined || out.iter().any(t => t.is_hard(i))
  })
  let mut start = 0
  while start < count && !boundary[start] {
    start = start + 1
  }
  if start == count {
    start = 0
  }
  let joins = rotated(boundary, start).mapi((i, b) => i > 0 && !b)
  let out = out.map(t => t.rotate_left(start))
  // Two sections in parallel planes are skinned as matched, by ruled walls: walls that would
  // fold through themselves are refused.
  if guides.is_empty() &&
    out is [a, b] &&
    planes is [pa, pb] &&
    pa.parallel(pb) &&
    walls_fold(a.segs, pa, b.segs, pb, joins) {
    raise Invalid(
      "the loft's walls would fold through themselves between sections 1 and 2: the outlines run opposite ways at points the loft pairs. Add connectors between points that should meet, a section between them, or make the outlines more alike",
    )
  }
  out.map(t => { segs: t.segs, from: t.from, joins, })
}
