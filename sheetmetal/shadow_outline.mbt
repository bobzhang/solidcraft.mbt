// The outline of a cut's shadow, put together from its pieces: ported from `assemble` of
// crates/doc/src/sheet_surface_shadow.rs, and `close_chains` and `orient_open_chain` of
// solidcore/crates/cad-geom/src/loop_close.rs, which close it along the sheet's outline.

///|
/// A stretch of an outline in the flat: points a curve is put through, or its segments.
priv enum Stroke {
  Through(Array[@values.Vec2], Int32)
  Exact(Array[@values.Seg2], Int32)
}

///|
fn Stroke::ends(self : Stroke) -> (@values.Vec2, @values.Vec2) raise SheetError {
  match self {
    Through(v, _) => (at(v, 0), at(v, v.length() - 1))
    Exact(s, _) => (at(s, 0).start(), at(s, s.length() - 1).end())
  }
}

///|
fn Stroke::extent(self : Stroke) -> Double {
  match self {
    Through(v, _) => v.fold(init=0.0, (d, p) => fmax(d, p.dist2(v[0])))
    Exact(s, _) => s.fold(init=0.0, (d, x) => d + x.length())
  }
}

///|
/// A path of an outline: its segments, the wall behind each, and where its stretches meet.
priv struct Path {
  segs : Array[(@values.Seg2, Int32)]
  joins : Array[@values.Vec2]
}

///|
/// An open path with the hole on its left, and a point of the hole beside it.
priv struct OpenPath {
  segs : Array[(@values.Seg2, Int32)]
  probe : @values.Vec2
}

///|
fn ShadowReader::broken(self : ShadowReader) -> SheetError {
  Refused("the cut's outline on \{self.name} can't be followed round")
}

///|
/// The pieces joined end to end into closed outlines, those that reach the sheet's `outline`
/// closed along it, and the wall behind each segment.
fn ShadowReader::assemble(
  self : ShadowReader,
  pieces : Array[Outlined],
  outline : Array[@values.Region2],
) -> (Array[@values.Loop2], Array[(@values.Seg2, Int32)]) raise SheetError {
  let join = self.tol * 10.0
  let pieces = pieces.filter(p => p.points.any(x => x.dist(p.points[0]) > join))
  let nodes : Array[@values.Vec3] = []
  let node = (x : @values.Vec3) => {
    match nodes.search_by(n => n.dist(x) <= join) {
      Some(i) => i
      None => {
        nodes.push(x)
        nodes.length() - 1
      }
    }
  }
  let ends = pieces.map(p => {
    let first = node(p.points[0])
    (first, node(p.points[p.points.length() - 1]))
  })
  let degree = nodes.map(_ => 0)
  for e in ends {
    degree[e.0] += 1
    degree[e.1] += 1
  }
  guard degree.all(d => d == 2 || (d == 1 && !outline.is_empty())) else {
    raise self.broken()
  }
  let used = pieces.map(_ => false)
  // the pieces from `start`, entered at node `first`, each with whether it is run backwards
  let walk = (start : Int32, first : Int32) => {
    let chain = []
    let mut k = start
    let mut here = first
    while true {
      let (a, b) = ends[k]
      used[k] = true
      let back = a != here
      chain.push((k, back))
      here = if back { a } else { b }
      if here == first {
        break
      }
      let mut next = -1
      for j, e in ends {
        if next < 0 && !used[j] && (e.0 == here || e.1 == here) {
          next = j
        }
      }
      if next < 0 {
        break
      }
      k = next
    }
    (chain, here)
  }
  let loops : Array[@values.Loop2] = []
  let behind : Array[(@values.Seg2, Int32)] = []
  let joins : Array[@values.Vec2] = []
  let open : Array[OpenPath] = []
  for n in 0..<nodes.length() {
    if degree[n] != 1 {
      continue
    }
    let mut start = -1
    for j, e in ends {
      if start < 0 && !used[j] && (e.0 == n || e.1 == n) {
        start = j
      }
    }
    if start < 0 {
      continue
    }
    let (chain, _) = walk(start, n)
    guard self.path_of(pieces, chain, false) is Some(path) else { continue }
    let oriented = self.orient(pieces, chain, path.segs)
    joins.append(path.joins)
    joins.push(oriented.segs[0].0.start())
    joins.push(oriented.segs[oriented.segs.length() - 1].0.end())
    open.push(oriented)
  }
  if !open.is_empty() {
    let max_snap = fmax(self.tol * 100.0, self.sag * 2.0)
    for l in self.close_paths(open, outline, max_snap, joins) {
      loops.push({ segs: l.map(s => s.0), })
      behind.append(l.filter(s => s.1 >= 0))
    }
  }
  for start in 0..<pieces.length() {
    if used[start] {
      continue
    }
    let first = ends[start].0
    let (chain, here) = walk(start, first)
    guard here == first else { raise self.broken() }
    if self.path_of(pieces, chain, true) is Some(path) {
      joins.append(path.joins)
      loops.push({ segs: path.segs.map(s => s.0), })
      behind.append(path.segs)
    }
  }
  if outlines_cross(loops, joins, self.tol) {
    raise self.overlap()
  }
  (loops, behind)
}

///|
/// A chain of pieces as segments in the flat; None for an open one of no length.
fn ShadowReader::path_of(
  self : ShadowReader,
  pieces : Array[Outlined],
  chain : Array[(Int32, Bool)],
  closed : Bool,
) -> Path? raise SheetError {
  let mut runs : Array[Stroke] = []
  for c in chain {
    let piece = at(pieces, c.0)
    if !piece.segs.is_empty() {
      let segs = if c.1 {
        piece.segs.rev().map(s => s.turned_back())
      } else {
        piece.segs
      }
      runs.push(Exact(segs, piece.wall))
      continue
    }
    let in_flat = (p : @values.Vec3) => {
      guard self.sheet.read(p) is Some((_, d)) else { raise self.broken() }
      d.at
    }
    let even = (p : @values.Vec3?) => {
      match p {
        Some(p) => Some(in_flat(p))
        None => None
      }
    }
    let points = even_points(
      piece.points.map(in_flat),
      (even(piece.even.0), even(piece.even.1)),
      self.tol,
    )
    if c.1 {
      points.rev_in_place()
    }
    runs.push(Through(points, piece.wall))
  }
  // a fold straight through the sheet is a point of the flat, and one shorter than points are told
  // apart is too: at the line a bend starts from, the original keeps that and builds a hairline face
  runs = runs.filter(r => {
    r.extent() >
    (match r {
      Through(_, _) => fmax(self.tol, WELD)
      Exact(_, _) => fmax(self.tol * 1.0e-3, WELD)
    })
  })
  if runs.is_empty() {
    if closed {
      raise self.broken()
    }
    return None
  }
  for i in 1..<runs.length() {
    match (runs[i - 1], runs[i]) {
      (Through(before, _), Exact(_, _)) =>
        before[before.length() - 1] = runs[i].ends().0
      (_, Through(after, _)) => after[0] = runs[i - 1].ends().1
      _ => ()
    }
  }
  let first = runs[0].ends().0
  let finish = runs[runs.length() - 1].ends().1
  if closed {
    match (runs[runs.length() - 1], runs[0]) {
      (Through(tail, _), _) => tail[tail.length() - 1] = first
      (_, Through(head, _)) => head[0] = finish
      _ => ()
    }
    // one that is a loop by itself is two
    runs = runs.fold(init=[], (out, r) => {
      match r {
        Through(v, wall) if v.length() > 2 &&
          v[0].dist2(v[v.length() - 1]) <= self.tol * 1.0e-3 => {
          let n = v.length() / 2
          out.push(Through(v[:n + 1].to_owned(), wall))
          out.push(Through(v[n:].to_owned(), wall))
        }
        _ => out.push(r)
      }
      out
    })
  }
  let segs : Array[(@values.Seg2, Int32)] = []
  let mut plain = true
  for r in runs {
    match r {
      Exact(own, wall) => {
        plain = true
        for s in own {
          segs.push((s, wall))
        }
      }
      Through(points, wall) => {
        for s in curve_through(points) {
          // cubics written the other way are another wall than those before a corner
          let s : @values.Seg2 = match s {
            Cubic(p0~, p1~, p2~, p3~) if !plain => Bezier([p0, p1, p2, p3])
            _ => s
          }
          segs.push((s, wall))
        }
        plain = !plain
      }
    }
  }
  guard !segs.is_empty() else { raise self.broken() }
  Some({ segs, joins: runs.map(r => r.ends().0), })
}

///|
/// The points of an outline's piece without a sample so close beside an end that it is the same within
/// `tol`, or that the cubics through them turn back there and cross the next stretch: `even` has the
/// points of its edge to take in place of the first and the last such sample; without one it is left
/// out. The original keeps it.
fn even_points(
  points : Array[@values.Vec2],
  even : (@values.Vec2?, @values.Vec2?),
  tol : Double,
) -> Array[@values.Vec2] raise SheetError {
  let points = points.copy()
  // whether a cubic starts or ends against the way it goes
  let back = (s : @values.Seg2) => {
    match s {
      Cubic(p0~, p1~, p2~, p3~) => {
        let chord = p3 - p0
        (p1 - p0).dot2(chord) < 0.0 || (p3 - p2).dot2(chord) < 0.0
      }
      _ => false
    }
  }
  let mut even = even
  while points.length() >= 4 {
    let segs = curve_through(points)
    let (n, m) = (points.length(), segs.length())
    if m < 3 {
      break
    }
    let close = (a : Int32, b : Int32, c : Int32) => {
      points[a].dist2(points[b]) < 0.25 * points[b].dist2(points[c])
    }
    let same = (a : Int32, b : Int32) => points[a].dist2(points[b]) <= tol
    if (same(0, 1) || back(segs[0]) || back(segs[1])) && close(0, 1, 2) {
      match even.0 {
        Some(p) => points[1] = p
        None => points.remove(1) |> ignore
      }
      even = (None, even.1)
    } else if (same(n - 1, n - 2) || back(segs[m - 1]) || back(segs[m - 2])) &&
      close(n - 1, n - 2, n - 3) {
      match even.1 {
        Some(p) => points[n - 2] = p
        None => points.remove(n - 2) |> ignore
      }
      even = (even.0, None)
    } else {
      break
    }
  }
  if points is [a, b, c] && (a.dist2(b) <= tol || b.dist2(c) <= tol) {
    return [a, c]
  }
  points
}

///|
/// An open chain turned to have the hole on its left, and a point of the hole beside it: a step
/// from one of its walls into the hole, the one farthest clear of the chain.
fn ShadowReader::orient(
  self : ShadowReader,
  pieces : Array[Outlined],
  chain : Array[(Int32, Bool)],
  segs : Array[(@values.Seg2, Int32)],
) -> OpenPath raise SheetError {
  let h = fmin(fmax(self.step * 0.05, self.tol * 100.0), 0.05)
  let (start, end) = (
    at(segs, 0).0.start(),
    at(segs, segs.length() - 1).0.end(),
  )
  let mut best : (Double, @values.Vec2)? = None
  for c in chain {
    let piece = at(pieces, c.0)
    let pts = piece.points
    let n = pts.length()
    let inner = if n >= 3 {
      [n / 2, n / 4, 3 * n / 4].filter(i => i > 0 && i + 1 < n).map(i => pts[i])
    } else if n == 2 {
      [(pts[0] + pts[1]).scale(0.5)]
    } else {
      []
    }
    let reach = if n >= 3 {
      self.tol * 10.0
    } else {
      fmax(self.sag, self.tol * 10.0) * 2.0
    }
    for p in inner {
      guard self.onto(piece.wall, p, reach) is Some((on, way)) &&
        self.sheet.read(on) is Some((_, from)) &&
        self.sheet.read(on + way.scale(h)) is Some((_, to)) else {
        continue
      }
      if !(from.at.dist2(to.at) > h * 1.0e-3) {
        continue
      }
      let clear = segs.fold(init=fmin(start.dist2(to.at), end.dist2(to.at)), (
        d,
        s,
      ) => fmin(d, off_seg(s.0, to.at)))
      if !(best is Some(b) && b.0 >= clear) {
        best = Some((clear, to.at))
      }
    }
  }
  guard best is Some((clear, probe)) && clear > h * 1.0e-3 else {
    raise self.broken()
  }
  let mut nearest = segs[0].0
  for s in segs {
    if off_seg(s.0, probe) < off_seg(nearest, probe) {
      nearest = s.0
    }
  }
  let t = fmin(fmax(nearest.closest_param(probe), 0.0), 1.0)
  let turn = @values.Loop2::polygon([
    nearest.point_at(fmax(t - 1.0e-3, 0.0)),
    nearest.point_at(fmin(t + 1.0e-3, 1.0)),
    probe,
  ]).signed_area()
  guard turn.abs() > clear * 1.0e-12 else { raise self.broken() }
  if turn < 0.0 {
    { segs: segs.rev().map(s => (s.0.turned_back(), s.1)), probe, }
  } else {
    { segs, probe, }
  }
}

///|
/// Where a path's end meets the sheet's outline: the loop, the segment, how far along it.
priv struct Foot {
  ring : Int32
  seg : Int32
  t : Double
  at : @values.Vec2
}

///|
/// How near a segment's end is its end.
const FLUSH : Double = 1.0e-12

///|
fn foot_on(
  rings : Array[Array[@values.Seg2]],
  p : @values.Vec2,
  max_snap : Double,
) -> Foot? {
  let mut best : (Double, Foot)? = None
  for ring, segs in rings {
    for seg, s in segs {
      let t = fmin(fmax(s.closest_param(p), 0.0), 1.0)
      let on = s.point_at(t)
      let d = on.dist2(p)
      if !(best is Some(b) && d >= b.0) {
        let foot : Foot = if t >= 1.0 - FLUSH {
          { ring, seg: (seg + 1) % segs.length(), t: 0.0, at: on, }
        } else {
          { ring, seg, t: if t <= FLUSH { 0.0 } else { t }, at: on, }
        }
        best = Some((d, foot))
      }
    }
  }
  match best {
    Some((d, foot)) if d <= max_snap => Some(foot)
    _ => None
  }
}

///|
/// The outline from one foot on to another of the same loop.
fn between_feet(
  segs : Array[@values.Seg2],
  from : (Int32, Double),
  to : (Int32, Double),
) -> Array[@values.Seg2] {
  let part = (s : @values.Seg2, a : Double, b : Double) => {
    if b - a <= FLUSH {
      return []
    }
    let piece = s.part(a, b)
    if piece.length() > FLUSH {
      [piece]
    } else {
      []
    }
  }
  let ((i, a), (j, b)) = (from, to)
  if i == j && (b - a).abs() <= FLUSH {
    return []
  }
  if i == j && b > a {
    return part(segs[i], a, b)
  }
  let out = part(segs[i], a, 1.0)
  for k in 1..<segs.length() {
    let n = (i + k) % segs.length()
    if n == j {
      break
    }
    out.push(segs[n])
  }
  out.append(part(segs[j], 0.0, b))
  out
}

///|
/// The loops that open paths make with the stretches of the sheet's outline between them; the wall
/// behind a stretch is -1. Adds where the paths end to `joins`.
fn ShadowReader::close_paths(
  self : ShadowReader,
  paths : Array[OpenPath],
  outline : Array[@values.Region2],
  max_snap : Double,
  joins : Array[@values.Vec2],
) -> Array[Array[(@values.Seg2, Int32)]] raise SheetError {
  let rings : Array[Array[@values.Seg2]] = []
  for r in outline {
    rings.push(r.outer.ccw().segs)
    for h in r.holes {
      rings.push(h.ccw().run_back().segs)
    }
  }
  let hits : Array[Array[(Foot, Bool, Int32)]] = rings.map(_ => [])
  let snapped = []
  for i, path in paths {
    guard !path.segs.is_empty() else { raise self.broken() }
    let segs = path.segs.copy()
    let last = segs.length() - 1
    let (p, q) = (at(segs, 0).0.start(), at(segs, last).0.end())
    guard foot_on(rings, p, max_snap) is Some(a) &&
      foot_on(rings, q, max_snap) is Some(b) else {
      raise self.broken()
    }
    if q.dist2(b.at) > FLUSH {
      match segs[last] {
        (Line(a=from, ..), wall) => segs[last] = (Line(a=from, b=b.at), wall)
        (_, wall) => segs.push((Line(a=q, b=b.at), wall))
      }
    }
    if p.dist2(a.at) > FLUSH {
      match segs[0] {
        (Line(b=to, ..), wall) => segs[0] = (Line(a=a.at, b=to), wall)
        (_, wall) => segs.insert(0, (Line(a=a.at, b=p), wall))
      }
    }
    joins.push(a.at)
    joins.push(b.at)
    hits[a.ring].push((a, true, i))
    hits[b.ring].push((b, false, i))
    snapped.push(segs)
  }
  let after : Array[(Int32, Array[@values.Seg2])?] = paths.map(_ => None)
  for ring, list in hits {
    guard list.length() % 2 == 0 else { raise self.broken() }
    stable_sort(list, (a, b) => {
      if a.0.seg != b.0.seg {
        a.0.seg.compare(b.0.seg)
      } else if a.0.t != b.0.t {
        a.0.t.compare(b.0.t)
      } else {
        a.1.compare(b.1)
      }
    })
    for i, hit in list {
      if hit.1 {
        continue
      }
      let next = list[(i + 1) % list.length()]
      guard next.1 else { raise self.broken() }
      after[hit.2] = Some(
        (
          next.2,
          between_feet(
            rings[ring],
            (hit.0.seg, hit.0.t),
            (next.0.seg, next.0.t),
          ),
        ),
      )
    }
  }
  let used = paths.map(_ => false)
  let out = []
  for first in 0..<paths.length() {
    if used[first] {
      continue
    }
    let segs : Array[(@values.Seg2, Int32)] = []
    let members = []
    let mut now = first
    while true {
      guard !used[now] else { raise self.broken() }
      used[now] = true
      members.push(now)
      segs.append(snapped[now])
      guard after[now] is Some((next, along)) else { raise self.broken() }
      for s in along {
        segs.push((s, -1))
      }
      now = next
      if now == first {
        break
      }
    }
    let region : @values.Region2 = {
      outer: { segs: segs.map(s => s.0), },
      holes: [],
    }
    // closed round the material instead of the hole
    guard region.outer.signed_area() > 0.0 &&
      members.all(m => region.holds(paths[m].probe)) else {
      raise self.broken()
    }
    out.push(segs)
  }
  out
}

///|
/// Whether outlines cross themselves or each other away from where their stretches meet: by a few
/// chords of a curve where they cross at a slight angle, as one does that touches the next stretch
/// there. The original leaves out any crossing that near, and counts straight segments as chords.
fn outlines_cross(
  loops : Array[@values.Loop2],
  joins : Array[@values.Vec2],
  tol : Double,
) -> Bool {
  let fine = fmax(tol, 1.0e-6) * 10.0
  let lines = loops.map(l => {
    let out : Array[(@values.Vec2, Double)] = []
    for s in l.segs {
      let points = @geom.seg_polyline(s, fine)
      for i in 0..<(points.length() - 1) {
        let chord = if s is Line(..) {
          0.0
        } else {
          points[i].dist2(points[i + 1])
        }
        out.push((points[i], chord))
      }
    }
    out
  })
  for a, la in lines {
    for b in a..<lines.length() {
      let lb = lines[b]
      for i in 0..<la.length() {
        let (p0, p1) = (la[i].0, la[(i + 1) % la.length()].0)
        for j in 0..<lb.length() {
          if a == b && (j <= i + 1 || (i == 0 && j + 1 == la.length())) {
            continue
          }
          let (q0, q1) = (lb[j].0, lb[(j + 1) % lb.length()].0)
          let (d1, d2) = (p1 - p0, q1 - q0)
          let den = d1.cross2(d2)
          if den.abs() <= 1.0e-15 * d1.len2() * d2.len2() {
            continue
          }
          let s = (q0 - p0).cross2(d2) / den
          let t = (q0 - p0).cross2(d1) / den
          if s >= 0.0 && s <= 1.0 && t >= 0.0 && t <= 1.0 {
            let x = p0 + d1.scale(s)
            let slight = den.abs() <= 0.1 * d1.len2() * d2.len2()
            let reach = if slight {
              4.0 * fmax(fmax(la[i].1, lb[j].1), fine)
            } else {
              4.0 * fine
            }
            if !joins.any(p => p.dist2(x) <= reach) {
              return true
            }
          }
        }
      }
    }
  }
  false
}
