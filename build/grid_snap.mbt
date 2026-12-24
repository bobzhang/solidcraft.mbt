// Snapping a cell grid's field to its lattice: each straight edge moves onto the nearest lattice
// line of its direction on the solid side, so fields shrink and keep-outs grow. Ported from
// `crates/feature-cell-grid/src/snap.rs`.

///|
/// A snapped edge: lattice direction, direction vector, left normal and offset.
priv struct SnapLine {
  k : Int32
  d : @values.Vec2
  nl : @values.Vec2
  c : Double
}

///|
priv suberror SnapRefused {
  SnapRefused(String)
}

///|
let collapsed : String = "collapses when snapped"

///|
fn direction2(a : @values.Vec2, b : @values.Vec2) -> Double {
  @det.atan2(b.y - a.y, b.x - a.x)
}

///|
/// Whether the shared vertex of two consecutive segments can go (`removable`).
fn vertex_can_go(
  first : (@values.Vec2, @values.Vec2),
  second : (@values.Vec2, @values.Vec2),
) -> Bool {
  let (start, vertex, end) = (first.0, second.0, second.1)
  let span = end - start
  let len = length2(span)
  if len <= GRID_EPS || (first.1 - first.0).dot(second.1 - second.0) <= 0.0 {
    return false
  }
  (span.x * (vertex.y - start.y) - span.y * (vertex.x - start.x)).abs() / len <=
  GRID_EPS
}

///|
/// Merges consecutive segments on the same line and drops tiny ones, round the ring.
fn merge_collinear(
  segs : Array[(@values.Vec2, @values.Vec2)],
) -> Array[(@values.Vec2, @values.Vec2)] {
  let out = merge_forward(segs)
  while out.length() > 2 {
    let (last, first) = (out[out.length() - 1], out[0])
    if !vertex_can_go(last, first) {
      break
    }
    ignore(out.pop())
    out[0] = (last.0, first.1)
  }
  out
}

///|
/// The same along an open run.
fn merge_forward(
  segs : Array[(@values.Vec2, @values.Vec2)],
) -> Array[(@values.Vec2, @values.Vec2)] {
  let out : Array[(@values.Vec2, @values.Vec2)] = []
  for seg in segs {
    if !(apart2(seg.0, seg.1) > GRID_EPS) {
      continue
    }
    out.push(seg)
    while out.length() >= 2 {
      let last = out[out.length() - 1]
      let before = out[out.length() - 2]
      if !vertex_can_go(before, last) {
        break
      }
      ignore(out.pop())
      out[out.length() - 1] = (before.0, last.1)
    }
  }
  out
}

///|
/// Whether a fraction lies on a piece, to rounding.
fn in_unit(t : Double) -> Bool {
  t >= -1.0e-12 && t <= 1.0 + 1.0e-12
}

///|
/// The points where two pieces of a loop meet; pieces that overlap give the ends of the stretch
/// (`piece_hits`).
fn piece_hits(p : GridPiece, q : GridPiece) -> Array[@values.Vec2] {
  let hits = []
  match (p, q) {
    (Line(a~, b~, ..), Line(a=c, b=d, ..)) => {
      let (r, s) = (b - a, d - c)
      let den = r.cross(s)
      let len = length2(r) * length2(s)
      if den.abs() > 1.0e-12 * fmax(len, 1.0) {
        let t = (c - a).cross(s) / den
        let u = (c - a).cross(r) / den
        if in_unit(t) && in_unit(u) {
          hits.push(a + r.scale(t))
        }
      } else if (c - a).cross(r).abs() <= GRID_EPS * length2(r) {
        // Parallel on one line: the ends of each lying on the other.
        let on = (x : @values.Vec2, from : @values.Vec2, to : @values.Vec2) => {
          in_unit(
            (x - from).dot(to - from) /
            fmax((to - from).dot(to - from), 1.0e-300),
          )
        }
        hits.append([a, b].filter(x => on(x, c, d)))
        hits.append([c, d].filter(x => on(x, a, b)))
      }
    }
    (Line(a~, b~, ..), Arc(c~, r~, ..)) =>
      hits.append(circle_segment_points(c, r, a, b).filter(x => q.has_on(x)))
    (Arc(c~, r~, ..), Line(a~, b~, ..)) =>
      hits.append(circle_segment_points(c, r, a, b).filter(x => p.has_on(x)))
    (Arc(c=c0, r=r0, ..), Arc(c=c1, r=r1, ..)) => {
      let d = c1 - c0
      let dist = length2(d)
      if dist <= GRID_EPS && (r0 - r1).abs() <= GRID_EPS {
        // The same circle: the ends of each arc that lie on the other.
        hits.append([p.start(), p.end()].filter(x => q.has_on(x)))
        hits.append([q.start(), q.end()].filter(x => p.has_on(x)))
      } else if dist > GRID_EPS &&
        dist <= r0 + r1 + GRID_EPS &&
        dist >= (r0 - r1).abs() - GRID_EPS {
        let along = (dist * dist + r0 * r0 - r1 * r1) / (2.0 * dist)
        let off_sq = r0 * r0 - along * along
        let off = if off_sq > 0.0 { off_sq.sqrt() } else { 0.0 }
        let u = d.over(dist)
        let w = @values.vec2(-d.y, d.x).over(dist)
        let mid = c0 + u.scale(along)
        hits.append(
          [mid + w.scale(off), mid - w.scale(off)].filter(x => {
            p.has_on(x) && q.has_on(x)
          }),
        )
      }
    }
  }
  hits
}

///|
/// Whether `x`, a point of the arc's circle, lies within the arc's sweep (`on_arc`).
fn GridPiece::has_on(self : GridPiece, x : @values.Vec2) -> Bool {
  match self {
    Arc(c~, r~, ..) => {
      let v = x - c
      length2(v) > GRID_EPS &&
      self.contains_angle(@det.atan2(v.y, v.x), GRID_EPS / fmax(r, GRID_EPS))
    }
    Line(..) => false
  }
}

///|
/// Whether two pieces share a stretch of positive length (`overlap`).
fn pieces_overlap(p : GridPiece, q : GridPiece) -> Bool {
  match (p, q) {
    (Line(a~, b~, ..), Line(a=c, b=d, ..)) => {
      guard (b - a).normalized() is Some(u) else { return false }
      let n = @values.vec2(-u.y, u.x)
      if n.dot(c - a).abs() > GRID_EPS || n.dot(d - a).abs() > GRID_EPS {
        return false
      }
      let (sc, sd) = ((c - a).dot(u), (d - a).dot(u))
      let lo = fmax(fmin(sc, sd), 0.0)
      let hi = fmin(fmax(sc, sd), apart2(a, b))
      hi - lo > GRID_EPS
    }
    (Arc(c=c0, r=r0, a0=s0, sweep=w0, ..), Arc(c=c1, r=r1, a0=s1, sweep=w1, ..)) => {
      if apart2(c0, c1) > GRID_EPS || (r0 - r1).abs() > GRID_EPS {
        return false
      }
      // Each arc as a counter-clockwise run: its start angle and length.
      let ccw = (a0 : Double, w : Double) => {
        if w >= 0.0 {
          (a0, w)
        } else {
          (a0 + w, -w)
        }
      }
      let (sp, lp) = ccw(s0, w0)
      let (sq, lq) = ccw(s1, w1)
      let d = rem_euclid(sq - sp, @values.TAU)
      let shared = fmax(fmin(lp, d + lq) - d, 0.0) +
        fmax(fmin(lp, d + lq - @values.TAU), 0.0)
      shared * r0 > GRID_EPS
    }
    _ => false
  }
}

///|
/// True when no two pieces of the closed loop meet except neighbours at their shared joint.
fn is_simple(pieces : Array[GridPiece]) -> Bool {
  match near_pairs(pieces) {
    Some(pairs) => pairs.all(p => pair_simple(pieces, p.0, p.1))
    None => {
      for a in 0..<pieces.length() {
        for b in (a + 1)..<pieces.length() {
          if !pair_simple(pieces, a, b) {
            return false
          }
        }
      }
      true
    }
  }
}

///|
fn pair_simple(pieces : Array[GridPiece], a : Int32, b : Int32) -> Bool {
  let n = pieces.length()
  let (p, q) = (pieces[a], pieces[b])
  if pieces_overlap(p, q) {
    return false
  }
  // A hit at a joint the pair really shares is the loop passing on.
  let joints = if b == a + 1 || (a == 0 && b == n - 1) {
    [(p.end(), q.start()), (q.end(), p.start())]
    .filter(j => apart2(j.0, j.1) <= GRID_EPS)
    .map(j => j.0)
  } else {
    []
  }
  !piece_hits(p, q).any(x => !joints.any(j => apart2(j, x) <= GRID_EPS))
}

///|
/// The pairs that `is_simple` has to test: those whose boxes meet once grown by the tolerances
/// and their rounding, and all pairs of arcs. `None` (every pair) for sizes where the rounding
/// is more than that (`near_pairs`).
fn near_pairs(pieces : Array[GridPiece]) -> Array[(Int32, Int32)]? {
  let boxes = pieces.map(p => {
    match p {
      Line(..) => p.bounds()
      Arc(c~, r~, a0~, sweep~, ..) =>
        p.bounds().union(GridPiece::arc(c, r, a0, sweep).bounds())
    }
  })
  let small = (v : Double) => v.abs() < 1.0e100
  if !boxes.all(b => small(b.x0) && small(b.y0) && small(b.x1) && small(b.y1)) {
    return None
  }
  let mut span = 0.0
  for b in boxes {
    for v in [b.x0, b.y0, b.x1, b.y1] {
      span = fmax(span, v.abs())
    }
  }
  let span = span
  let tame = (p : GridPiece) => {
    match p {
      Line(..) => p.length() > 0.0 && @det.powi(p.length(), 2) >= 1.0e-6 * span
      Arc(c~, r~, a0~, sweep~, ..) =>
        small(c.x) &&
        small(c.y) &&
        small(r) &&
        a0.abs() <= 64.0 &&
        sweep.abs() <= 64.0 &&
        r <= 1.0e4 * fmax(span, 1.0)
    }
  }
  if !pieces.all(p => tame(p)) {
    return None
  }
  let items = pieces.mapi((i, p) => {
    let line = p is Line(..)
    let grow = 3.0 * GRID_EPS +
      1.0e-9 * span +
      (if line { 1.0e-3 * p.length() } else { 0.0 })
    (boxes[i].grown(grow), !line, i)
  })
  stable_sort(items, (x, y) => total_cmp(x.0.x0, y.0.x0))
  let pairs = []
  let pair = (i : Int32, j : Int32) => if i < j { (i, j) } else { (j, i) }
  for k, item in items {
    let (bx, arc, i) = item
    for m in (k + 1)..<items.length() {
      let (by, other, j) = items[m]
      if !(by.x0 <= bx.x1) {
        break
      }
      if !(arc && other) && bx.overlaps(by, 0.0) {
        pairs.push(pair(i, j))
      }
    }
  }
  let arcs = items.filter(it => it.1).map(it => it.2)
  for k, a in arcs {
    for b in arcs[k + 1:] {
      pairs.push(pair(a, b))
    }
  }
  Some(pairs)
}

///|
/// One piece of a loop being snapped: an edge moved onto a lattice line, or a piece kept as
/// drawn. `start` is where the piece began before snapping.
priv struct SnapItem {
  snapped : SnapLine?
  piece : GridPiece
  start : @values.Vec2
}

///|
/// Where the snapped line meets a piece kept as drawn, near `near`.
fn SnapLine::meet_fixed(
  self : SnapLine,
  fixed : GridPiece,
  near : @values.Vec2,
) -> @values.Vec2? {
  match fixed {
    Line(a~, b~, ..) => {
      guard (b - a).normalized() is Some(d) else { return None }
      let n = @values.vec2(-d.y, d.x)
      lines_meet(self.nl, self.c, n, n.dot(a))
    }
    Arc(c~, r~, ..) => {
      let foot = c + self.nl.scale(self.c - self.nl.dot(c))
      let off = length2(foot - c)
      let half_sq = r * r - off * off
      if !(half_sq >= 0.0) {
        return None
      }
      let half = half_sq.sqrt()
      let (p, q) = (foot + self.d.scale(half), foot - self.d.scale(half))
      Some(if apart2(p, near) <= apart2(q, near) { p } else { q })
    }
  }
}

///|
/// The vertex between two neighbouring pieces.
fn snap_joint(prev : SnapItem, next : SnapItem) -> @values.Vec2? {
  let near = next.start
  match (prev.snapped, next.snapped) {
    (Some(a), Some(b)) => lines_meet(a.nl, a.c, b.nl, b.c)
    (Some(a), None) => a.meet_fixed(next.piece, near)
    (None, Some(b)) => b.meet_fixed(prev.piece, near)
    (None, None) => Some(near)
  }
}

///|
/// Runs of neighbouring snapped edges on one line as one, round the ring.
fn merge_same_line(items : Array[SnapItem]) -> Array[SnapItem] {
  let same = (a : SnapItem, b : SnapItem) => {
    match (a.snapped, b.snapped) {
      (Some(x), Some(y)) => x.k == y.k && (x.c - y.c).abs() <= GRID_EPS
      _ => false
    }
  }
  let out : Array[SnapItem] = []
  for item in items {
    if out.last() is Some(last) && same(last, item) {
      continue
    }
    out.push(item)
  }
  while out.length() > 2 && same(out[out.length() - 1], out[0]) {
    ignore(out.pop())
  }
  out
}

///|
/// The vertices of the loop bounded by the snapped pieces: neighbours that landed on one line
/// are merged and edges shrunk to nothing dropped until the loop is stable
/// (`snapped_vertices`).
fn snapped_vertices(
  items : Array[SnapItem],
) -> (Array[SnapItem], Array[@values.Vec2]) raise SnapRefused {
  let mut items = items
  while true {
    items = merge_same_line(items)
    let n = items.length()
    if n < 2 || (n < 3 && items.all(i => i.snapped is Some(_))) {
      break
    }
    let vertices : Array[@values.Vec2] = []
    for k, item in items {
      guard snap_joint(items[ring_prev(k, n)], item) is Some(v) else {
        raise SnapRefused(collapsed)
      }
      vertices.push(v)
    }
    let mut zero : Int32? = None
    for k, item in items {
      guard item.snapped is Some(l) else { continue }
      let len = (vertices[ring_next(k, n)] - vertices[k]).dot(l.d)
      if len < -GRID_EPS {
        raise SnapRefused(collapsed)
      }
      if len <= GRID_EPS && zero is None {
        zero = Some(k)
      }
    }
    match zero {
      None => return (items, vertices)
      // Its neighbours now meet directly; go round again.
      Some(k) => ignore(items.remove(k))
    }
  }
  raise SnapRefused(collapsed)
}

///|
/// A piece kept as drawn, with its ends moved to `a` and `b` (they lie on it).
fn GridPiece::refit(
  self : GridPiece,
  a : @values.Vec2,
  b : @values.Vec2,
) -> GridPiece? {
  match self {
    Line(lattice~, ..) => Some(Line(a~, b~, lattice~))
    Arc(c~, r~, sweep~, p0~, p1~, ..) => {
      if apart2(a, p0) <= GRID_EPS && apart2(b, p1) <= GRID_EPS {
        return Some(self)
      }
      let (s, e) = (direction2(c, a), direction2(c, b))
      let turn = if sweep >= 0.0 {
        rem_euclid(e - s, @values.TAU)
      } else {
        -rem_euclid(s - e, @values.TAU)
      }
      if turn.abs() > GRID_EPS && turn.abs() < @values.TAU - GRID_EPS {
        Some(Arc(c~, r~, a0=s, sweep=turn, p0=a, p1=b))
      } else {
        None
      }
    }
  }
}

///|
/// The loop with each straight edge along a lattice direction moved onto the nearest lattice
/// line on the region's side, then `inset` lines further, and every other piece kept as drawn.
/// The loop must run with the region on its left (`snap_loop`).
fn GridLoop::snapped(
  self : GridLoop,
  lat : Lattice,
  inset : Int32,
) -> GridLoop raise SnapRefused {
  let pieces = merge_straight_runs(self.pieces)
  if pieces.length() < 2 {
    raise SnapRefused("degenerate")
  }
  let items = pieces.map(p => {
    let snapped = match p {
      Line(a~, b~, ..) =>
        lat
        .direction_index(direction2(a, b))
        .map(k => {
          // The left normal points into the region.
          let nl = lat.normal(k)
          let mid = (a + b).scale(0.5)
          let mut c = lat.snap_up(k, nl.dot(mid), GRID_EPS)
          for _ in 0..<inset {
            c = lat.snap_up(k, c, -GRID_EPS)
          }
          ({ k, d: @values.vec2(nl.y, -nl.x), nl, c, } : SnapLine)
        })
      Arc(..) => None
    }
    ({ snapped, piece: p, start: p.start(), } : SnapItem)
  })
  if items.all(i => i.snapped is None) {
    raise SnapRefused(
      if pieces.any(p => p is Arc(..)) {
        "has curves"
      } else {
        "edge off the lattice directions"
      },
    )
  }
  let (items, vertices) = snapped_vertices(items)
  let n = vertices.length()
  let out : Array[GridPiece] = []
  for k, item in items {
    let (a, b) = (vertices[k], vertices[ring_next(k, n)])
    match item.snapped {
      Some(_) => out.push(Line(a~, b~, lattice=true))
      None => {
        guard item.piece.refit(a, b) is Some(p) else {
          raise SnapRefused(collapsed)
        }
        out.push(p)
      }
    }
  }
  if !is_simple(out) {
    raise SnapRefused("self-intersects when snapped")
  }
  guard GridLoop::new(out, false) is Some(ring) &&
    (ring.signed_area() > 0.0) == (self.signed_area() > 0.0) else {
    raise SnapRefused(collapsed)
  }
  ring
}

///|
/// The pieces with neighbouring straight ones on one line merged; arcs stay as they are.
fn merge_straight_runs(pieces : Array[GridPiece]) -> Array[GridPiece] {
  let lines = (segs : Array[(@values.Vec2, @values.Vec2)]) => {
    segs.map(s => GridPiece::line(s.0, s.1))
  }
  guard pieces.search_by(p => p is Arc(..)) is Some(first) else {
    return lines(merge_collinear(pieces.map(p => (p.start(), p.end()))))
  }
  let out = []
  let mut run = []
  // Start at an arc, so a run of straight pieces is never split by the start of the ring.
  for k in 0..<pieces.length() {
    let p = pieces[(first + k) % pieces.length()]
    match p {
      Line(a~, b~, ..) => run.push((a, b))
      Arc(..) => {
        out.append(lines(merge_forward(run)))
        run = []
        out.push(p)
      }
    }
  }
  out.append(lines(merge_forward(run)))
  out
}

///|
/// Flags the straight edges of an unsnapped loop that already lie on lattice lines.
fn GridLoop::marked(self : GridLoop, lat : Lattice) -> GridLoop {
  let pieces = self.pieces.map(p => {
    match p {
      Line(a~, b~, ..) => {
        let on = match lat.direction_index(direction2(a, b)) {
          Some(k) => {
            let nl = lat.normal(k)
            lat.on_line(k, nl.dot(a), GRID_EPS) &&
            lat.on_line(k, nl.dot(b), GRID_EPS)
          }
          None => false
        }
        GridPiece::Line(a~, b~, lattice=on)
      }
      Arc(..) => p
    }
  })
  GridLoop::new(pieces, self.flattened).unwrap_or(self)
}

///|
/// Snaps every loop that can, of the fields and the keep-outs as asked, and says which
/// collapsed (`snap_region`).
fn GridRegion::snapped(
  self : GridRegion,
  lat : Lattice,
  fields : Bool,
  keepouts : Bool,
  inset : Int32,
  warnings : Array[String],
) -> GridRegion {
  let snap = (ring : GridLoop, keepout : Bool) => {
    if !(if keepout { keepouts } else { fields }) || ring.flattened {
      return ring.marked(lat)
    }
    ring.snapped(lat, if keepout { 0 } else { inset }) catch {
      SnapRefused(why) => {
        if why != "has curves" && why != "edge off the lattice directions" {
          warnings.push("a loop \{why}; it is kept as drawn")
        }
        ring.marked(lat)
      }
    }
  }
  let parts = self.parts.map(part => {
    let outer = snap(part.0, false)
    (outer, part.1.map(h => snap(h, true)))
  })
  GridRegion::new(parts, lat.p)
}
