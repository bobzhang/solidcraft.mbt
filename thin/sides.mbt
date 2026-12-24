// A chain's wall from its own two sides. Ported from `chain_wall`, `side_path`, `run_crossing`,
// `piece_crossings`, `refine_crossing`, `carrier_crossing`, `extended`, `with_start`, `arc_from`
// and `with_end` of `crates/sketch/src/thin.rs`.

///|
/// One side of a chain's wall: its pieces in the chain's direction, and for each whether it is
/// part of a segment's offset (not a mitre or a bevel).
priv struct Side {
  pieces : Array[@values.Seg2]
  offset : Array[Bool]
}

///|
/// A chain's wall built from its two sides, or `None` when the union has to build it. `left`
/// and `right` are each segment's offset to that side.
fn chain_wall(
  chain : Chain,
  left : Array[Array[@values.Seg2]],
  right : Array[Array[@values.Seg2]],
  inside : Double,
  outside : Double,
) -> @values.Region2? {
  if !chain.alone {
    return None
  }
  guard side_path(chain, left, inside) is Some(left) &&
    side_path(chain, right, -outside) is Some(right) else {
    return None
  }
  let back = left.pieces.map(s => s.reversed())
  back.rev_in_place()
  let region : @values.Region2 = if chain.closed {
    { outer: { segs: right.pieces.copy(), }, holes: [{ segs: back, }], }
  } else {
    // Square ends where the chain starts and ends.
    guard right.pieces is [r_first, ..] &&
      right.pieces is [.., r_last] &&
      left.pieces is [l_first, ..] &&
      left.pieces is [.., l_last] else {
      return None
    }
    let segs = right.pieces.copy()
    segs.push(Line(a=r_last.end(), b=l_last.end()))
    segs.append(back)
    segs.push(Line(a=l_first.start(), b=r_first.start()))
    { outer: { segs, }, holes: [], }
  }
  if outline_is_clean(chain, region, [(left, inside), (right, outside)]) {
    Some(region)
  } else {
    None
  }
}

///|
/// What a joint makes of a run's end: the parameter its piece there starts (ends) at, the point
/// to start (end) at exactly, and a mitre's leg or a bevel before (after) it.
priv struct Joint {
  mut t : Double
  mut at : @values.Vec2?
  mut leg : @values.Seg2?
}

///|
/// Where two runs that follow each other are cut: piece `ia` of the first at its parameter `u`,
/// piece `ib` of the second at `w`, both at `x`.
priv struct Crossing {
  ia : Int32
  u : Double
  ib : Int32
  w : Double
  x : @values.Vec2
}

///|
/// The side of a chain's wall `d` to its left (to its right when `d` is negative), from each
/// segment's offset `runs`.
///
/// Tangent joints and the outer sides of corners are made first, each run taking its half of the
/// mitre. Then the runs are cut where they cross. A run is left out when the cuts at its two ends
/// leave nothing of it. `None` when the side cannot be made that way.
fn side_path(
  chain : Chain,
  runs : Array[Array[@values.Seg2]],
  d : Double,
) -> Side? {
  let n = runs.length()
  if n == 0 || n != chain.segs.length() {
    return None
  }
  if d == 0.0 {
    if runs.any(r => r.is_empty()) {
      return None
    }
    let pieces = runs.flatten()
    return Some({ pieces, offset: Array::make(pieces.length(), false), })
  }
  let joint_count = if chain.closed { n } else { n - 1 }
  let heads : Array[Joint] = Array::makei(n, _ => {
    t: 0.0,
    at: None,
    leg: None,
  })
  let tails : Array[Joint] = Array::makei(n, _ => {
    t: 1.0,
    at: None,
    leg: None,
  })
  // Whether the run and the next one have to be cut where they cross.
  let cut_after = Array::make(n, false)
  // Whether the run starts with an arc that is turned to start at its head's point.
  let turned = Array::make(n, false)
  for i in 0..<joint_count {
    let j = (i + 1) % n
    guard runs[i] is [.., a] && runs[j] is [b, ..] else {
      cut_after[i] = true
      continue
    }
    let pa = a.end()
    let pb = b.start()
    let tail = tails[i]
    let head = heads[j]
    if pa.dist(pb) <= MERGE_TOL {
      // Tangent: nothing to add. The two ends are moved onto each other.
      if i == j {
        continue
      }
      let at = match (a, b) {
        (Cubic(..), Cubic(..)) | (Line(..), Line(..)) => pa.lerp(pb, 0.5)
        (Cubic(..), _) | (_, Arc(..)) => pb
        _ => pa
      }
      tail.at = Some(at)
      head.at = Some(at)
      if (a, b) is (Arc(..), Arc(..)) {
        // `at` is the second arc's own start: it is turned to start at the first's end.
        head.at = Some(pa)
        turned[j] = pa != pb
      }
      continue
    }
    let ta = a.end_tangent()
    let tb = b.start_tangent()
    let turn = ta.cross(tb)
    if i == j || !(turn.abs() > 1.0e-9) {
      // A curve closing on itself at a corner; ends apart without an angle, or a cusp.
      return None
    }
    if d * turn > 0.0 {
      // The corner's inner side: the offsets overlap.
      cut_after[i] = true
      continue
    }
    // Its outer side: the offsets leave a gap. The mitre point is where their end tangents
    // meet, ahead of `a`'s end and behind `b`'s start.
    let ahead = (pb - pa).cross(tb) / turn
    let behind = (pb - pa).cross(ta) / turn
    if !(ahead >= 0.0 && behind <= 0.0) {
      return None
    }
    let mitre = pa + ta.scale(ahead)
    if mitre.dist(chain.segs[i].end()) > MITRE_LIMIT * d.abs() {
      tail.leg = Some(Line(a=pa, b=pb))
    } else if carrier_crossing(a, b, mitre) is Some((u, w, x)) {
      // The two offsets run on along their own curves to where they meet.
      tail.t = u
      tail.at = Some(x)
      head.t = w
      head.at = Some(x)
    } else {
      // Straight legs to the mitre point; a line runs on to it instead.
      if a is Line(..) {
        tail.at = Some(mitre)
      } else {
        tail.leg = Some(Line(a=pa, b=mitre))
      }
      if b is Line(..) {
        head.at = Some(mitre)
      } else {
        head.leg = Some(Line(a=mitre, b=pb))
      }
    }
  }
  // Each run with those joints made: its pieces, and which of them are offsets.
  let made : Array[Side] = []
  for i, run in runs {
    let head = heads[i]
    let tail = tails[i]
    let pieces = []
    let offset = []
    if head.leg is Some(leg) {
      pieces.push(leg)
      offset.push(false)
    }
    for k, piece in run {
      let last = k + 1 == run.length()
      let t0 = if k == 0 { head.t } else { 0.0 }
      let t1 = if last { tail.t } else { 1.0 }
      let mut piece = piece
      if !(t0 == 0.0 && t1 == 1.0) {
        guard extended(piece, t0, t1) is Some(e) else { return None }
        piece = e
      }
      if k == 0 && head.at is Some(p) {
        // An arc that cannot be turned stays as it is.
        piece = if turned[i] {
          arc_from(piece, p).unwrap_or(piece)
        } else {
          with_start(piece, p)
        }
      }
      if last && tail.at is Some(p) {
        piece = with_end(piece, p)
      }
      pieces.push(piece)
      offset.push(true)
    }
    if tail.leg is Some(leg) {
      pieces.push(leg)
      offset.push(false)
    }
    made.push({ pieces, offset, })
  }
  // The runs still in the side, and where two of them that follow each other are cut.
  let mut alive = []
  for i, run in runs {
    if !run.is_empty() {
      alive.push(i)
    }
  }
  let cuts : Map[(Int32, Int32), Crossing] = Map([])
  let joined = (i : Int32, j : Int32) => {
    j == (i + 1) % n && (chain.closed || j > i) && !cut_after[i]
  }
  let length = (i : Int32) => {
    made[i].pieces.fold(init=0.0, (sum, s) => sum + s.length())
  }
  // Where run `alive[k]` starts and ends: the piece, the parameter on it, the cut's point.
  let extent = (alive : Array[Int32], k : Int32) => {
    let m = alive.length()
    let i = alive[k]
    let before = if chain.closed || k > 0 {
      cuts.get((alive[(k + m - 1) % m], i))
    } else {
      None
    }
    let after = if chain.closed || k + 1 < m {
      cuts.get((i, alive[(k + 1) % m]))
    } else {
      None
    }
    let start = match before {
      Some(c) => (c.ib, c.w, Some(c.x))
      None => (0, 0.0, None)
    }
    let end = match after {
      Some(c) => (c.ia, c.u, Some(c.x))
      None => (made[i].pieces.length() - 1, 1.0, None)
    }
    (start, end)
  }
  for ;; {
    let m = alive.length()
    if m == 0 || (m < n && m < 2) {
      return None
    }
    if !chain.closed && !(alive[0] == 0 && alive[m - 1] == n - 1) {
      return None
    }
    // A run to leave out: one of two that should cross and do not (the shorter), or one whose
    // cut at its start is at or past the cut at its end.
    let mut out : Int32? = None
    for k in 0..<(if chain.closed { m } else { m - 1 }) {
      let i = alive[k]
      let j = alive[(k + 1) % m]
      if joined(i, j) || cuts.contains((i, j)) {
        continue
      }
      if i == j {
        return None
      }
      match run_crossing(made[i].pieces, made[j].pieces) {
        Some(cut) => cuts[(i, j)] = cut
        None => {
          out = Some(if length(i) <= length(j) { i } else { j })
          break
        }
      }
    }
    if out is None {
      for k in 0..<m {
        let ((first, t0, _), (last, t1, _)) = extent(alive, k)
        if first > last || (first == last && !(t0 < t1)) {
          out = Some(alive[k])
          break
        }
      }
    }
    match out {
      Some(i) => alive = alive.filter(k => k != i)
      None => break
    }
  }
  let m = alive.length()
  // What each cut takes away has to be a loop that folds back on itself: one that runs the same
  // way round as the side is a pocket between two parts of the wall.
  for k in 0..<(if chain.closed { m } else { m - 1 }) {
    let i = alive[k]
    let j = alive[(k + 1) % m]
    guard cuts.get((i, j)) is Some(cut) else { continue }
    let gone : Array[@values.Seg2] = []
    let a = made[i].pieces
    let b = made[j].pieces
    if cut.u < 1.0 {
      guard a.get(cut.ia) is Some(piece) &&
        extended(piece, cut.u, 1.0) is Some(rest) else {
        return None
      }
      gone.push(rest)
    }
    for at in (cut.ia + 1)..<a.length() {
      gone.push(a[at])
    }
    let mut between = (i + 1) % n
    while between != j {
      gone.append(made[between].pieces)
      between = (between + 1) % n
    }
    for at in 0..<cut.ib {
      if b.get(at) is Some(piece) {
        gone.push(piece)
      }
    }
    if cut.w > 0.0 {
      guard b.get(cut.ib) is Some(piece) &&
        extended(piece, 0.0, cut.w) is Some(rest) else {
        return None
      }
      gone.push(rest)
    }
    let x = cut.x
    let ring = [x]
    for s in gone {
      ring.append(s.polyline(FIT_TOL))
    }
    let mut area = 0.0
    let mut around = 0.0
    for at, p in ring {
      let q = ring[(at + 1) % ring.length()]
      area += 0.5 * (p - x).cross(q - x)
      around += p.dist(q)
    }
    if !(area * signum(d) <= 2.0 * FIT_TOL * around + 1.0e-12) {
      return None
    }
  }
  let side : Side = { pieces: [], offset: [], }
  for k in 0..<m {
    let run = made[alive[k]]
    let ((first, t0, from), (last, t1, to)) = extent(alive, k)
    let mut kept = []
    for at in first..<=last {
      guard run.pieces.get(at) is Some(piece) &&
        run.offset.get(at) is Some(offset) else {
        break
      }
      let u = if at == first { t0 } else { 0.0 }
      let w = if at == last { t1 } else { 1.0 }
      let part = if u == 0.0 && w == 1.0 {
        piece
      } else {
        guard extended(piece, u, w) is Some(part) else { return None }
        part
      }
      kept.push((part, offset))
    }
    // A cut that lands on the end of a piece leaves no stub of the next one.
    let stub = (s : (@values.Seg2, Bool)) => s.0.length() <= MERGE_TOL
    while kept is [s, _, ..] && stub(s) {
      kept = kept[1:].to_owned()
    }
    while kept is [_, .., s] && stub(s) {
      kept.pop() |> ignore
    }
    if kept.all(stub) {
      return None
    }
    if from is Some(p) && kept is [s, ..] {
      kept[0] = (with_start(s.0, p), s.1)
    }
    if to is Some(p) && kept is [.., s] {
      kept[kept.length() - 1] = (with_end(s.0, p), s.1)
    }
    for s in kept {
      side.pieces.push(s.0)
      side.offset.push(s.1)
    }
  }
  Some(side)
}

///|
/// Where run `a`, followed back from its end, and run `b`, followed on from its start, cross
/// nearest the joint between them (the least length of both cut away).
fn run_crossing(a : Array[@values.Seg2], b : Array[@values.Seg2]) -> Crossing? {
  let mut best : (Double, Crossing)? = None
  let mut walked_a = 0.0
  for back in 0..<a.length() {
    let ia = a.length() - 1 - back
    if best is Some((cost, _)) && cost <= walked_a {
      break
    }
    let pa = a[ia]
    let la = pa.length()
    let mut walked_b = 0.0
    for ib, pb in b {
      if best is Some((cost, _)) && cost <= walked_a + walked_b {
        break
      }
      let lb = pb.length()
      for found in piece_crossings(pa, pb, back == 0 && ib == 0) {
        let (u, w, x) = found
        let cost = walked_a + (1.0 - u) * la + walked_b + w * lb
        if best is Some((c, _)) && !(cost < c) {
          continue
        }
        best = Some((cost, { ia, u, ib, w, x, }))
      }
      walked_b += lb
    }
    walked_a += la
  }
  best.map(b => b.1)
}

///|
/// Where pieces `a` and `b` cross within their extents: the parameter on `a`, on `b`, the point.
/// `joint` also looks from `a`'s end and `b`'s start.
fn piece_crossings(
  a : @values.Seg2,
  b : @values.Seg2,
  joint : Bool,
) -> Array[(Double, Double, @values.Vec2)] {
  let out : Array[(Double, Double, @values.Vec2)] = []
  let look = (u : Double, w : Double) => {
    guard refine_crossing(a, b, u, w) is Some((u, w, x)) else { return }
    let within = (t : Double) => t >= -1.0e-9 && t <= 1.0 + 1.0e-9
    if within(u) &&
      within(w) &&
      out.all(o => (u - o.0).abs() > 1.0e-9 || (w - o.1).abs() > 1.0e-9) {
      out.push((clamp(u, 0.0, 1.0), clamp(w, 0.0, 1.0), x))
    }
  }
  if joint {
    look(1.0, 0.0)
  }
  if !a.bounds().inflated(4.0 * CROSS_TOL).meets(b.bounds()) {
    return out
  }
  let pa = a.polyline(CROSS_TOL)
  let pb = b.polyline(CROSS_TOL)
  let chords = (n : Int32) => (if n < 2 { 1 } else { n - 1 }).to_double()
  let na = chords(pa.length())
  let nb = chords(pb.length())
  for i in 0..<(pa.length() - 1) {
    let p = pa[i]
    let q = pa[i + 1]
    for j in 0..<(pb.length() - 1) {
      let r = pb[j]
      let s = pb[j + 1]
      if chord_distance(p, q, r, s) > 2.0 * CROSS_TOL {
        continue
      }
      // From where the chords' lines meet, or from their middles when they are parallel.
      let dp = q - p
      let dr = s - r
      let den = dp.cross(dr)
      let (tp, tr) = if den.abs() > 1.0e-12 * dp.len() * dr.len() {
        (
          clamp((r - p).cross(dr) / den, 0.0, 1.0),
          clamp((r - p).cross(dp) / den, 0.0, 1.0),
        )
      } else {
        (0.5, 0.5)
      }
      look((i.to_double() + tp) / na, (j.to_double() + tr) / nb)
    }
  }
  out
}

///|
/// Where `a` near its parameter `u` meets `b` near its parameter `w` (either may lie past the
/// piece's ends), by Newton's method on both parameters. `None` where the two run parallel or
/// the search does not settle.
fn refine_crossing(
  a : @values.Seg2,
  b : @values.Seg2,
  u : Double,
  w : Double,
) -> (Double, Double, @values.Vec2)? {
  let mut u = u
  let mut w = w
  for _ in 0..<50 {
    let gap = a.point_at(u) - b.point_at(w)
    let da = a.derivative(u)
    let db = b.derivative(w)
    let det = da.cross(db)
    if !(det.abs() > 1.0e-14 * da.len() * db.len()) {
      return None
    }
    let du = -gap.cross(db) / det
    let dw = da.cross(gap) / det
    u += du
    w += dw
    if !(u.abs() < 1.0e6 && w.abs() < 1.0e6) {
      return None
    }
    if du.abs() + dw.abs() < 1.0e-15 {
      break
    }
  }
  let p = a.point_at(u)
  let q = b.point_at(w)
  if p.dist(q) <= 1.0e-9 * (1.0 + p.len()) {
    Some((u, w, p.lerp(q, 0.5)))
  } else {
    None
  }
}

///|
/// Where `a` run on past its end meets `b` run back past its start, when that is within
/// `FIT_TOL` of the mitre point `mitre` and neither is run on further than twice as far as to
/// that point.
fn carrier_crossing(
  a : @values.Seg2,
  b : @values.Seg2,
  mitre : @values.Vec2,
) -> (Double, Double, @values.Vec2)? {
  let pa = a.end()
  let pb = b.start()
  let la = pa.dist(mitre)
  let lb = pb.dist(mitre)
  let da = a.derivative(1.0).len()
  let db = b.derivative(0.0).len()
  if !(da > 1.0e-300 && db > 1.0e-300) {
    return None
  }
  guard refine_crossing(a, b, 1.0 + la / da, -lb / db) is Some((u, w, x)) else {
    return None
  }
  // How far past its end a piece may be run on: a line as far as it takes, a curve its own
  // length again, an arc less than its whole circle.
  let reach = (s : @values.Seg2) => {
    match s {
      Line(..) => @double.infinity
      Arc(sweep~, ..) =>
        clamp(TAU / fmax(sweep.abs(), 1.0e-300) - 1.0, 0.0, 1.0)
      _ => 1.0
    }
  }
  let slack = 1.0e-12 * (1.0 + la + lb)
  if u >= 1.0 - 1.0e-12 &&
    u - 1.0 <= reach(a) &&
    w <= 1.0e-12 &&
    -w <= reach(b) &&
    x.dist(mitre) <= FIT_TOL &&
    x.dist(pa) <= 2.0 * la + slack &&
    x.dist(pb) <= 2.0 * lb + slack {
    Some((fmax(u, 1.0), fmin(w, 0.0), x))
  } else {
    None
  }
}

///|
/// The part of `s` over the parameters `t0` to `t1`, on the line, circle, or polynomial it is
/// part of: `t0` below 0 or `t1` above 1 runs it on past its ends.
fn extended(s : @values.Seg2, t0 : Double, t1 : Double) -> @values.Seg2? {
  match s {
    Line(a~, b~) => Some(Line(a=a.lerp(b, t0), b=a.lerp(b, t1)))
    Arc(center~, radius~, start~, sweep~) =>
      Some(
        Arc(center~, radius~, start=start + sweep * t0, sweep=sweep * (t1 - t0)),
      )
    Cubic(p0~, p1~, p2~, p3~) => {
      let blossom = (u, v, w) => {
        let q0 = p0.lerp(p1, u)
        let q1 = p1.lerp(p2, u)
        let q2 = p2.lerp(p3, u)
        q0.lerp(q1, v).lerp(q1.lerp(q2, v), w)
      }
      Some(
        Cubic(
          p0=blossom(t0, t0, t0),
          p1=blossom(t0, t0, t1),
          p2=blossom(t0, t1, t1),
          p3=blossom(t1, t1, t1),
        ),
      )
    }
    _ => None
  }
}

///|
/// `s` starting at `p` instead: a line's start, or a cubic's start and its handle together. An
/// arc stays as it is.
fn with_start(s : @values.Seg2, p : @values.Vec2) -> @values.Seg2 {
  match s {
    Line(b~, ..) => Line(a=p, b~)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=p, p1=p1 + (p - p0), p2~, p3~)
    _ => s
  }
}

///|
/// `s` ending at `p` instead.
fn with_end(s : @values.Seg2, p : @values.Vec2) -> @values.Seg2 {
  match s {
    Line(a~, ..) => Line(a~, b=p)
    Cubic(p0~, p1~, p2~, p3~) => Cubic(p0~, p1~, p2=p2 + (p - p3), p3=p)
    _ => s
  }
}

///|
/// The arc `s` turned about its end to start at `p`, a point within `MERGE_TOL` of its start: of
/// the arcs from `p` to where `s` ends, the one whose centre is nearest the old one. `None` when
/// that centre is more than `FIT_TOL` from the old one.
fn arc_from(s : @values.Seg2, p : @values.Vec2) -> @values.Seg2? {
  guard s is Arc(center~, sweep~, ..) else { return None }
  let end = s.end()
  // The centre lies on the chord's bisector: the old centre moved onto it along the chord.
  guard (end - p).normalized() is Some(along) else { return None }
  let centre = center - along.scale((center - p.lerp(end, 0.5)).dot(along))
  let from = (p - centre).angle()
  let to = (end - centre).angle()
  // The same way round, by the turn nearest the old one.
  let turns = ((sweep - (to - from)) / TAU).round()
  let moved : @values.Seg2 = Arc(
    center=centre,
    radius=centre.dist(end),
    start=from,
    sweep=to - from + turns * TAU,
  )
  if moved.start().dist(p) <= 1.0e-9 &&
    moved.end().dist(end) <= 1.0e-9 &&
    centre.dist(center) <= FIT_TOL {
    Some(moved)
  } else {
    None
  }
}
