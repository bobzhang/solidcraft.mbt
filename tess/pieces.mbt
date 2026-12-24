// `solidcore-tess/src/mesher/pieces.rs`, and `plan_pieces` and `graded` of `mesher/mod.rs`: a
// trimmed face cut into four-sided patches. The cuts are segments in (u, v): the squares round
// the face's holes (each joined to its hole at four points, so the ring between them is four
// collar patches) and the motorcycle traces that extend the squares' sides. Each cut is sampled
// once and both patches beside it use those nodes (as faces share their edges' nodes), so the
// patches meet exactly. A cut never adds a node to the face's boundary: it ends on a boundary
// node, at a point inside the face (a square's corner, or where two traces met head-on), or on
// another cut (a T-node, which that cut then passes through).

///|
/// Where a cut segment ends.
priv enum CutEnd {
  /// A boundary node.
  Node(Int32)
  /// A point inside the face; points at the same place are one node.
  Point(@values.Vec2)
  /// A point on cut segment `.0` (a T-node: that segment passes through it).
  On(Int32, @values.Vec2)
}

///|
/// A cut from `a` to `b`, straight in (u, v).
priv struct Segment {
  a : CutEnd
  b : CutEnd
  /// Segments to sample it in (spread over its pieces between T-nodes by length), instead
  /// of the seed rule: a butterfly's square side takes the count of the hole arc facing it.
  count : Int32?
}

///|
/// A patch: its outer ring and any holes inside it, as indices into the boundary nodes
/// followed by the cut nodes, counter-clockwise (holes clockwise) in (u, v).
priv struct Patch {
  ring : Array[Int32]
  holes : Array[Array[Int32]]
}

///|
/// Most nodes one cut is sampled at.
const MAX_CUT_NODES : Int32 = 4096

///|
/// Cut the face bounded by `loops` (ranges of `boundary`) along `segments`, measured in
/// the metric `scale`. `seeds(a, b, sa, sb)`: where to put nodes between two nodes of a cut
/// (in (u, v)), as fractions strictly between 0 and 1, given the spacing wanted at each (in
/// the metric): the boundary's own spacing at a boundary node, unbounded inside the face (the
/// seed rule then sets it). The cut nodes (numbered after the boundary) and the patches;
/// `None` when the cuts do not make a planar subdivision (the face is then meshed whole).
fn cut_pieces(
  boundary : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  segments : Array[Segment],
  scale : @values.Vec2,
  seeds : (@values.Vec2, @values.Vec2, Double, Double) -> Array[Double],
) -> (Array[@values.Vec2], Array[Patch])? {
  let n = boundary.length()
  let metric = (q : @values.Vec2) => @values.Vec2::{
    x: q.x * scale.x,
    y: q.y * scale.y,
  }
  let dist = (a : @values.Vec2, b : @values.Vec2) => {
    let a = metric(a)
    let b = metric(b)
    @det.hypot(a.x - b.x, a.y - b.y)
  }
  // The boundary nodes, then the cuts'.
  let all = boundary.copy()
  let points : Map[(Int64, Int64), Int32] = Map([])
  let bits = (x : Double) => {
    if x == 0.0 {
      0L
    } else {
      x.reinterpret_as_int64()
    }
  }
  let point = (q : @values.Vec2) => {
    let key = (bits(q.x), bits(q.y))
    match points.get(key) {
      Some(k) => k
      None => {
        all.push(q)
        points[key] = all.length() - 1
        all.length() - 1
      }
    }
  }
  // Each segment's end nodes, and the T-nodes other segments put on it.
  let ends : Array[(Int32, Int32)] = []
  let along : Array[Array[Int32]] = Array::makei(segments.length(), _ => [])
  let name = (e : CutEnd) => {
    match e {
      Node(k) => if k >= 0 && k < n { Some(k) } else { None }
      Point(q) => Some(point(q))
      On(on, q) => {
        let k = point(q)
        guard on >= 0 && on < along.length() else { return None }
        along[on].push(k)
        Some(k)
      }
    }
  }
  for s in segments {
    guard name(s.a) is Some(a) && name(s.b) is Some(b) else { return None }
    ends.push((a, b))
  }
  // The spacing wanted at a node: at a boundary node the mean of its two boundary
  // segments.
  let spacing = (k : Int32) => {
    for r in loops {
      if k >= r.0 && k < r.1 {
        let m = r.1 - r.0
        let i = k - r.0
        let p = boundary[r.0 + (i + m - 1) % m]
        let x = boundary[r.0 + (i + 1) % m]
        return 0.5 * (dist(p, boundary[k]) + dist(boundary[k], x))
      }
    }
    inf
  }
  // Boundary sides, so a cut that is one of them is left out, and the cuts already made.
  let taken : Map[(Int32, Int32), Unit] = Map([])
  let rims = loop_sides(loops)
  for s in rims {
    taken[in_order(s.0, s.1)] = ()
  }
  let cuts : Array[(Int32, Int32)] = []
  for i, e in ends {
    let (s0, s1) = e
    if s0 == s1 {
      continue
    }
    let p0 = all[s0]
    let nodes = [(0.0, s0)]
    for k in along[i] {
      nodes.push((dist(p0, all[k]), k))
    }
    let total = dist(p0, all[s1])
    nodes.push((total, s1))
    stable_sort(nodes, (a, b) => total_cmp(a.0, b.0))
    for j in 0..<(nodes.length() - 1) {
      let a = nodes[j].1
      let b = nodes[j + 1].1
      // The same cut twice (two segments between the same nodes) is one cut.
      if a == b || taken.contains(in_order(a, b)) {
        continue
      }
      taken[in_order(a, b)] = ()
      let pa = all[a]
      let pb = all[b]
      let fractions = match segments[i].count {
        Some(k) if total > 0.0 => {
          let share = round(k.to_double() * (dist(pa, pb) / total))
          let k = share.fmin(MAX_CUT_NODES.to_double()).to_int().max(1)
          Array::makei(k - 1, j => (j + 1).to_double() / k.to_double())
        }
        _ => seeds(pa, pb, spacing(a), spacing(b))
      }
      let mut prev = a
      for j, f in fractions {
        if j >= MAX_CUT_NODES {
          break
        }
        all.push({ x: pa.x + (pb.x - pa.x) * f, y: pa.y + (pb.y - pa.y) * f, })
        cuts.push((prev, all.length() - 1))
        prev = all.length() - 1
      }
      cuts.push((prev, b))
    }
  }
  if cuts.is_empty() {
    return None
  }
  let pos = all.map(metric)
  // Half-edges: boundary sides with the face on their left, cut sides both ways.
  let inside = (q : @values.Vec2) => {
    let mut odd = false
    for s in rims {
      let a = pos[s.0]
      let b = pos[s.1]
      if (a.y > q.y) != (b.y > q.y) &&
        q.x < a.x + (q.y - a.y) / (b.y - a.y) * (b.x - a.x) {
        odd = !odd
      }
    }
    odd
  }
  let half : Array[(Int32, Int32)] = []
  for r in loops {
    let sides = loop_sides([r])
    if sides.is_empty() {
      return None
    }
    // Which way round the face lies to the left: test beside the loop's longest side.
    let mut longest = sides[0]
    let mut most = -inf
    for s in sides {
      let l = dist(all[s.0], all[s.1])
      if l >= most {
        most = l
        longest = s
      }
    }
    let pa = pos[longest.0]
    let pb = pos[longest.1]
    if !(@det.hypot(pb.x - pa.x, pb.y - pa.y) > 0.0) {
      return None
    }
    let forward = inside({
      x: 0.5 * (pa.x + pb.x) - (pb.y - pa.y) * 1.0e-4,
      y: 0.5 * (pa.y + pb.y) + (pb.x - pa.x) * 1.0e-4,
    })
    for s in sides {
      half.push(if forward { s } else { (s.1, s.0) })
    }
  }
  for c in cuts {
    half.push(c)
    half.push((c.1, c.0))
  }
  guard rings_of(half, pos) is Some(rings) else { return None }
  let area = (ring : Array[Int32]) => signed_area(ring, pos)
  let pieces : Array[Patch] = []
  let holes = []
  for r in rings {
    if area(r) > 0.0 {
      pieces.push({ ring: r, holes: [], })
    } else {
      holes.push(r)
    }
  }
  // A loop no cut reached is a hole of the patch around it.
  for h in holes {
    guard enclosing_piece(pieces, h, pos) is Some(host) else { return None }
    pieces[host].holes.push(h)
  }
  Some((all[n:].to_owned(), pieces))
}

///|
/// The area a ring encloses, positive when it runs counter-clockwise.
fn signed_area(ring : Array[Int32], pos : Array[@values.Vec2]) -> Double {
  let mut sum = 0.0
  let n = ring.length()
  for k in 0..<n {
    let a = pos[ring[k]]
    let b = pos[ring[(k + 1) % n]]
    sum += a.x * b.y - a.y * b.x
  }
  0.5 * sum
}

///|
/// The rings the half-edges make, each with its face on the left. `None` when they do
/// not close.
fn rings_of(
  half : Array[(Int32, Int32)],
  pos : Array[@values.Vec2],
) -> Array[Array[Int32]]? {
  // Outgoing half-edges per node, by angle.
  let angle = (a : Int32, b : Int32) => {
    @det.atan2(pos[b].y - pos[a].y, pos[b].x - pos[a].x)
  }
  let out : Array[Array[(Double, Int32)]] = Array::makei(pos.length(), _ => [])
  for h, e in half {
    out[e.0].push((angle(e.0, e.1), h))
  }
  for v in out {
    stable_sort(v, (x, y) => total_cmp(x.0, y.0))
  }
  // The face on the left of u→v continues at v with the first outgoing side clockwise
  // from v→u.
  let next = (h : Int32) => {
    let (u, v) = half[h]
    let back = angle(v, u)
    let list = out[v]
    let mut last = None
    let mut home = None
    for i = list.length() - 1; i >= 0; i = i - 1 {
      let (a, e) = list[i]
      if half[e].1 == u {
        home = Some(e)
        continue
      }
      if a < back - 1.0e-12 {
        return Some(e)
      }
      if last is None {
        last = Some(e)
      }
    }
    match last {
      Some(_) => last
      None => home
    }
  }
  let seen = Array::make(half.length(), false)
  let rings = []
  for h0 in 0..<half.length() {
    if seen[h0] {
      continue
    }
    let ring = []
    let mut h = h0
    while true {
      seen[h] = true
      ring.push(half[h].0)
      guard next(h) is Some(to) else { return None }
      h = to
      if h == h0 {
        break
      }
      if seen[h] {
        return None
      }
    }
    rings.push(ring)
  }
  Some(rings)
}

///|
/// Find the smallest patch that can enclose the hole. Testing one boundary point alone
/// can mistake a patch that meets the hole near that point for one that contains the whole
/// loop.
fn enclosing_piece(
  pieces : Array[Patch],
  hole : Array[Int32],
  pos : Array[@values.Vec2],
) -> Int32? {
  if hole.is_empty() {
    return None
  }
  let p = pos[hole[0]]
  let hole_area = signed_area(hole, pos).abs()
  let contains = (ring : Array[Int32]) => {
    let mut odd = false
    let n = ring.length()
    for k in 0..<n {
      let a = pos[ring[k]]
      let b = pos[ring[(k + 1) % n]]
      if (a.y > p.y) != (b.y > p.y) &&
        p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) {
        odd = !odd
      }
    }
    odd
  }
  let mut best = None
  let mut least = inf
  for i, pc in pieces {
    if contains(pc.ring) {
      let area = signed_area(pc.ring, pos)
      // An enclosing ring must have more area than its hole. If no such patch exists,
      // fall back to meshing the whole face instead of filling an inverted patch.
      if area > hole_area && area < least {
        least = area
        best = Some(i)
      }
    }
  }
  best
}

///|
/// A face's (u, v) region and what meshing it needs.
priv struct FaceRegion {
  s : EvalSurface
  uvs : Array[@values.Vec2]
  fixed : Array[@values.Vec3]
  ranges : Array[(Int32, Int32)]
  rules : Rules
  h : Double
  speed : @values.Vec2
  division : Division
}

///|
/// A trimmed face cut into patches (squares round its holes or a butterfly in a round
/// face, joined to the outer loop by motorcycle traces), each meshed on its own (a Coons
/// blend on its best four corners; else the trimmed grid; else Delaunay), all sharing the
/// cuts' nodes. The cut nodes and patch interiors follow the boundary nodes. `None` when the
/// cuts do not make patches.
fn plan_pieces(f : FaceRegion) -> Layout? {
  // The face's global seed: one spacing in every direction, the finest its size rules ask
  // for along either parameter (the median gap between the grid lines they give, in mm). On
  // a cylinder that is the spacing round it, which the cuts along its axis then get too.
  let median_gap = (lines : Array[Double], speed : Double) => {
    let gaps = []
    for i in 1..<lines.length() {
      let g = (lines[i] - lines[i - 1]) * speed
      if g > 0.0 {
        gaps.push(g)
      }
    }
    gaps.sort_by(total_cmp)
    if gaps.is_empty() {
      inf
    } else {
      gaps[gaps.length() / 2]
    }
  }
  let seed = median_gap(f.division.along(0), f.speed.x)
    .fmin(median_gap(f.division.along(1), f.speed.y))
    .fmin(f.h)
  let flat = f.s is Plane(_, _, _)
  guard cut_segments(f.uvs, f.ranges, f.speed, seed, flat) is Some(segments) else {
    return None
  }
  let fine = (a : @values.Vec2, b : @values.Vec2) => {
    fine_between(f.s, f.rules, f.h, a, b)
  }
  // A cut's seeds: spaced from the boundary's own spacing at each end, growing
  // geometrically between them, never wider than the global seed, and split further
  // wherever the surface between two seeds fails the size rules.
  let seeds = (a : @values.Vec2, b : @values.Vec2, sa : Double, sb : Double) => {
    graded(a, b, sa, sb, seed, f.speed, fine)
  }
  guard cut_pieces(f.uvs, f.ranges, segments, f.speed, seeds)
    is Some((cut_uv, pieces)) else {
    return None
  }
  let n = f.uvs.length()
  let uv_all = f.uvs.copy()
  uv_all.append(cut_uv)
  let pos = f.fixed.copy()
  for q in cut_uv {
    guard f.s.point(q) is Some(p) else { return None }
    pos.push(p)
  }
  let extra = cut_uv
  let tris : Array[Triangle] = []
  for pc in pieces {
    // The patch's own loops, numbered from zero.
    let ids = pc.ring.copy()
    let ranges = [(0, ids.length())]
    for hole in pc.holes {
      ranges.push((ids.length(), ids.length() + hole.length()))
      ids.append(hole)
    }
    let luv = ids.map(k => uv_all[k])
    let lpos = ids.map(k => pos[k])
    guard plan_patch(f, pc, n, luv, lpos, ranges) is Some((lextra, ltris)) else {
      return None
    }
    let base = n + extra.length()
    let m = ids.length()
    let map = (i : Int32) => if i < m { ids[i] } else { base + (i - m) }
    for t in ltris {
      tris.push((map(t.0), map(t.1), map(t.2)))
    }
    extra.append(lextra)
  }
  Some((extra, tris))
}

///|
/// One patch of `f` meshed: its nodes `luv` at `lpos`, its loops `ranges`. `n`: the
/// face's boundary nodes, which the patch's own indices count before the cuts'.
fn plan_patch(
  f : FaceRegion,
  pc : Patch,
  n : Int32,
  luv : Array[@values.Vec2],
  lpos : Array[@values.Vec3],
  ranges : Array[(Int32, Int32)],
) -> Layout? {
  let bbox = ParamBox::of(luv)
  if pc.holes.is_empty() {
    // Every patch is four-sided by construction: its corners are where its outline turns.
    let blend = (pick : (Int32, Int32, Int32, Int32)) => {
      coons_at(luv, lpos, pick, MAX_FACE_GRID, f.h, None)
    }
    if coons(luv, lpos, f.speed, MAX_FACE_GRID, f.h, None) is Some(r) {
      return Some(r)
    }
    // A patch whose outline changes between boundary and cut at exactly four nodes (a
    // quarter of a ring, a butterfly wing round a hole) takes those as its corners, so each
    // side is all boundary or all cut; any other patch takes the best four of its corners.
    let is_cut = (a : Int32, b : Int32) => {
      if a >= n || b >= n {
        return true
      }
      let apart = (a - b).abs()
      for r in f.ranges {
        if a >= r.0 &&
          a < r.1 &&
          b >= r.0 &&
          b < r.1 &&
          (apart == 1 || apart == r.1 - r.0 - 1) {
          return false
        }
      }
      true
    }
    let ring = pc.ring
    let m = ring.length()
    let switches = []
    for k in 0..<m {
      let p = ring[(k + m - 1) % m]
      let x = ring[(k + 1) % m]
      if is_cut(p, ring[k]) != is_cut(ring[k], x) {
        switches.push(k)
      }
    }
    if switches is [a, b, c, d] && blend((a, b, c, d)) is Some(r) {
      return Some(r)
    }
    // The patch is a rectangle in (u, v) with corners cut by free boundary (Lyon et al.
    // §4; completed virtually in §4.2): its bounding box. A grid needs four real sides, so
    // each corner is the node furthest out towards the box's corner (in the box's own
    // proportions): an uncut corner is the corner itself, and on an arc cutting a corner it
    // is the arc's 45° point, so the arc becomes a rounded corner shared by two sides.
    let scaled = luv.map(q => @values.Vec2::{
      x: q.x * f.speed.x,
      y: q.y * f.speed.y,
    })
    if box_supports(scaled[:]) is Some(pick) {
      // Four distinct corners in the loop's (counter-clockwise) order.
      let rel = (k : Int32) => (k + m - pick.0) % m
      if 0 < rel(pick.1) &&
        rel(pick.1) < rel(pick.2) &&
        rel(pick.2) < rel(pick.3) &&
        blend(pick) is Some(r) {
        return Some(r)
      }
    }
    if coons_best(luv, lpos, f.speed, MAX_FACE_GRID, f.h) is Some(r) {
      return Some(r)
    }
  }
  let clip = (d : Int32) => {
    let (a, b) = bbox.range(d)
    let lines = [a]
    for x in f.division.along(d) {
      if x > a && x < b {
        lines.push(x)
      }
    }
    lines.push(b)
    lines
  }
  match cut_grid(luv, ranges, clip(0), clip(1), [], f.speed) {
    Some(r) => Some(r)
    None => fill_delaunay(f.s, luv, ranges, bbox, f.rules, f.h, f.speed)
  }
}

///|
/// Seeds on the segment `a`-`b` in (u, v) (fractions strictly between 0 and 1): node
/// spacing `sa` at `a` and `sb` at `b` (in the metric `speed`, each at most `h`), growing
/// geometrically between them (sizes `sa · q^k` summing to the length), then each interval
/// split in half while `fine` fails between its ends.
fn graded(
  a : @values.Vec2,
  b : @values.Vec2,
  sa : Double,
  sb : Double,
  h : Double,
  speed : @values.Vec2,
  fine : (@values.Vec2, @values.Vec2) -> Bool,
) -> Array[Double] {
  let len = @det.hypot((b.x - a.x) * speed.x, (b.y - a.y) * speed.y)
  let cap = (x : Double) => {
    if x.is_finite() && x > 0.0 {
      x.fmin(if h > 0.0 { h } else { inf })
    } else if h > 0.0 {
      h
    } else {
      len
    }
  }
  let sa = cap(sa)
  let sb = cap(sb)
  let mut all = [0.0]
  if len.is_finite() && len > sa.fmax(sb) && sa > 0.0 && sb > 0.0 {
    let most = MAX_CUT_NODES.to_double()
    let q = (len - sa) / (len - sb)
    let sizes = if (q - 1.0).abs() < 1.0e-3 || !(q > 0.0) || !q.is_finite() {
      // Even spacing at the mean of the two.
      let k = round(len / (0.5 * (sa + sb))).within(1.0, most).to_int()
      Array::make(k, len / k.to_double())
    } else {
      let k = round(1.0 + @det.ln(sb / sa) / @det.ln(q))
        .within(1.0, most)
        .to_int()
      let raw = Array::makei(k, j => sa * @det.powi(q, j))
      let total = raw.fold(init=0.0, (s, x) => s + x)
      raw.map(x => x * len / total)
    }
    let mut at = 0.0
    for i in 0..<(sizes.length() - 1) {
      at += sizes[i]
      all.push(at / len)
    }
  }
  all.push(1.0)
  // The size rules between seeds (sag, facet angle).
  let point = (t : Double) => @values.Vec2::{
    x: a.x + (b.x - a.x) * t,
    y: a.y + (b.y - a.y) * t,
  }
  for _ in 0..<12 {
    let next = []
    let mut split = false
    for i in 1..<all.length() {
      let x = all[i - 1]
      let y = all[i]
      next.push(x)
      if !fine(point(x), point(y)) {
        next.push(0.5 * (x + y))
        split = true
      }
    }
    next.push(1.0)
    all = next
    if !split || all.length() > MAX_CUT_NODES {
      break
    }
  }
  all.filter(t => t > 0.0 && t < 1.0)
}
