///|
/// The distance within which an exported mesh's vertices are welded (STL, 3MF
/// and OBJ alike), for a mesh of characteristic size (bounding box diagonal)
/// `size`.
pub fn weld_distance(size : Double) -> Double {
  larger(size * 1.0e-6, 1.0e-7)
}

///|
/// A welded mesh.
#derive(Eq, Debug)
pub(all) struct Welded {
  positions : Array[@values.Vec3]
  triangles : Array[@mesh.Triangle]
  /// The tag of the triangle each one came from (0 where it had none).
  tags : Array[UInt32]
  /// Each tracked line as the welded vertices along it.
  lines : Array[Array[UInt32]]
}

///|
/// Make a tessellation watertight: merge vertices closer than `eps` (or
/// bit-equal vertices, `-0` and `0` alike, when `eps` is not positive or not
/// finite) and split triangles at vertices lying on their open sides
/// (T-junctions between separately meshed faces, when `eps` is finite and
/// positive).
///
/// `tags` gives a tag per triangle; the pieces of a split triangle keep its tag,
/// and missing tags are 0. Each of `lines` (polylines on the mesh, such as its
/// B-rep edges) comes back as the welded vertices along it, in order, the
/// vertices T-junction splits put on its sides included. A line with a point no
/// vertex is welded to comes back empty.
pub fn weld(
  positions : ArrayView[@values.Vec3],
  triangles : ArrayView[@mesh.Triangle],
  eps : Double,
  tags~ : ArrayView[UInt32] = [],
  lines~ : ArrayView[Array[@values.Vec3]] = [],
) -> Welded {
  let merged = merge(positions, lines, eps)
  let verts = merged.verts
  let paths = merged.paths
  for path in paths {
    path.dedup()
  }
  let tris = []
  let out_tags = []
  for k, t in triangles {
    guard (
        item(merged.remap, t.0),
        item(merged.remap, t.1),
        item(merged.remap, t.2),
      )
      is (Some(a), Some(b), Some(c)) else {
      continue
    }
    if a != b && b != c && c != a {
      tris.push((a, b, c))
      out_tags.push(tags.get(k).unwrap_or(0))
    }
  }
  // Folds first: while one is there its sides look matched, so a surface side
  // running along it would not be split at the vertices on it and would stay
  // open once the fold goes.
  let mut kept = cancel_folds(tris, out_tags)
  if !merged.spatial {
    return { positions: verts, triangles: kept.0, tags: kept.1, lines: paths, }
  }
  // Every split side, with the vertices put on it (from its start).
  let split_sides : Map[(UInt32, UInt32), Array[UInt32]] = Map([])
  for pass in 0..<8 {
    // A split can make a fold too (a piece of a split triangle on the same
    // vertices as another, the other way round): drop it before the next
    // search, for the same reason as above.
    if pass > 0 {
      kept = cancel_folds(kept.0, kept.1)
    }
    let (tris, tags) = kept
    let splits = find_splits(tris, verts, eps)
    if splits.is_empty() {
      break
    }
    for side, on in splits {
      split_sides[side] = on
    }
    let next = []
    let next_tags = []
    for k, t in tris {
      split_triangle(t, splits, piece => {
        next.push(piece)
        next_tags.push(tags[k])
      })
    }
    kept = (next, next_tags)
  }
  let (triangles, tags) = cancel_folds(kept.0, kept.1)
  let lines = if split_sides.is_empty() {
    paths
  } else {
    paths.map(path => expand_splits(path, split_sides))
  }
  { positions: verts, triangles, tags, lines, }
}

///|
/// What merging near vertices gave.
priv struct Merged {
  verts : Array[@values.Vec3]
  /// The vertex each point went to.
  remap : Array[UInt32]
  paths : Array[Array[UInt32]]
  /// Whether points were merged by distance, not only when equal.
  spatial : Bool
}

///|
/// `path` as the vertices `find` gives for its points; empty if one has none.
fn trace(
  path : Array[@values.Vec3],
  find : (@values.Vec3) -> UInt32?,
) -> Array[UInt32] {
  let out = []
  for p in path {
    guard find(p) is Some(i) else { return [] }
    out.push(i)
  }
  out
}

///|
fn merge(
  positions : ArrayView[@values.Vec3],
  lines : ArrayView[Array[@values.Vec3]],
  eps : Double,
) -> Merged {
  // A mesh-local grid of cell `eps`, so large world translations cannot leave
  // the range of its indices.
  let max_cell = 4.5e18
  let mut origin = @values.vec3_zero
  for p in positions {
    if p.is_finite() {
      origin = p
      break
    }
  }
  let scaled = (p : @values.Vec3, limit : Double) => {
    let q = (p - origin).over(eps)
    if q.x.abs() < limit && q.y.abs() < limit && q.z.abs() < limit {
      Some(q)
    } else {
      None
    }
  }
  let spatial = @values.is_finite(eps) &&
    eps > 0.0 &&
    positions.all(p => !p.is_finite() || scaled(p, max_cell) is Some(_))
  let verts : Array[@values.Vec3] = []
  let remap = []
  if !spatial {
    let seen = Map([])
    for p in positions {
      let key = bits(p)
      let i = match seen.get(key) {
        Some(i) => i
        None => {
          let next = verts.length().reinterpret_as_uint()
          seen[key] = next
          verts.push(p)
          next
        }
      }
      remap.push(i)
    }
    let paths = lines.map(l => trace(l, p => seen.get(bits(p))))
    return { verts, remap, paths, spatial, }
  }
  let grid : Map[(Int64, Int64, Int64), Array[UInt32]] = Map([])
  let cell = (q : @values.Vec3) => {
    let index = (v : Double) => @values.round_half_away(v).to_int64()
    (index(q.x), index(q.y), index(q.z))
  }
  // The first vertex within `eps`, in the point's own or a neighbour cell.
  fn near(p : @values.Vec3, c : (Int64, Int64, Int64)) -> UInt32? {
    for dx in -1L..<=1L {
      for dy in -1L..<=1L {
        for dz in -1L..<=1L {
          if grid.get((c.0 + dx, c.1 + dy, c.2 + dz)) is Some(members) {
            for i in members {
              if distance(verts[i.reinterpret_as_int()], p) <= eps {
                return Some(i)
              }
            }
          }
        }
      }
    }
    None
  }

  for p in positions {
    let next = verts.length().reinterpret_as_uint()
    guard scaled(p, max_cell) is Some(q) else {
      verts.push(p)
      remap.push(next)
      continue
    }
    let c = cell(q)
    match near(p, c) {
      Some(i) => remap.push(i)
      None => {
        verts.push(p)
        remap.push(next)
        match grid.get(c) {
          Some(members) => members.push(next)
          None => grid[c] = [next]
        }
      }
    }
  }
  let find = (p : @values.Vec3) => {
    match scaled(p, max_cell + 2.0) {
      Some(q) => near(p, cell(q))
      None => None
    }
  }
  { verts, remap, paths: lines.map(l => trace(l, find)), spatial, }
}

///|
/// The vertices of open sides (sides no triangle runs the other way) that lie
/// on other open sides: for each such side, those on it from its start. Empty
/// when there are none, or too many open sides to look at.
fn find_splits(
  tris : Array[@mesh.Triangle],
  verts : Array[@values.Vec3],
  eps : Double,
) -> Map[(UInt32, UInt32), Array[UInt32]] {
  let splits = Map([])
  // How many triangles run along each side, and the first one's third corner.
  let half : Map[(UInt32, UInt32), (Int32, UInt32)] = Map([])
  for t in tris {
    let (a, b, c) = t
    for use_ in [(a, b, c), (b, c, a), (c, a, b)] {
      let side = (use_.0, use_.1)
      half[side] = match half.get(side) {
        Some((n, opposite)) => (n + 1, opposite)
        None => (1, use_.2)
      }
    }
  }
  let open = []
  for side, _ in half {
    if !half.contains((side.1, side.0)) {
      open.push(side)
    }
  }
  if open.is_empty() || open.length() > 200_000 {
    return splits
  }
  let candidates = []
  for side in open {
    candidates.push(side.0)
    candidates.push(side.1)
  }
  candidates.sort()
  candidates.dedup()
  let grid = SideGrid::new(candidates, verts, open, eps)
  for side in open {
    let (a, b) = side
    let pa = verts[a.reinterpret_as_int()]
    let pb = verts[b.reinterpret_as_int()]
    let d = pb - pa
    let l2 = dot(d, d)
    if !(l2 > 0.0) {
      continue
    }
    // Exclude the owning triangle's opposite corner.
    let opposite = match half.get(side) {
      Some((1, corner)) => Some(corner)
      _ => None
    }
    // The open-side vertices near the side; all of them when the grid cannot
    // narrow it down.
    let looked = match grid {
      Some(g) => g.around(pa, pb, candidates.length()).unwrap_or(candidates)
      None => candidates
    }
    let on = []
    for v in looked {
      if v == a || v == b || Some(v) == opposite {
        continue
      }
      let p = verts[v.reinterpret_as_int()]
      let t = dot(p - pa, d) / l2
      if t > 1.0e-9 &&
        t < 1.0 - 1.0e-9 &&
        distance(pa + d.scale(t), p) <= eps * 4.0 {
        on.push((t, v))
      }
    }
    if !on.is_empty() {
      // By place on the side, then by index: the order a stable sort of the
      // ascending vertices gives.
      on.sort()
      splits[side] = on.map(at => at.1)
    }
  }
  splits
}

///|
/// The pieces of `t` split at the vertices on one of its sides, or `t` itself.
fn split_triangle(
  t : @mesh.Triangle,
  splits : Map[(UInt32, UInt32), Array[UInt32]],
  emit : (@mesh.Triangle) -> Unit,
) -> Unit {
  let (a, b, c) = t
  // Turned so the split side (if any) is the first; one side per pass.
  for turned in [(a, b, c), (b, c, a), (c, a, b)] {
    let (from, to, apex) = turned
    guard splits.get((from, to)) is Some(on) && on.any(v => v != apex) else {
      continue
    }
    let mut prev = from
    for v in on {
      if prev != v && v != apex && apex != prev {
        emit((prev, v, apex))
        prev = v
      }
    }
    if prev != to && to != apex && apex != prev {
      emit((prev, to, apex))
    }
    return
  }
  emit(t)
}

///|
/// `path` with the vertices splits put on its sides (either way round)
/// inserted, splits of splits too (each pass splits a side at most once more).
fn expand_splits(
  path : Array[UInt32],
  splits : Map[(UInt32, UInt32), Array[UInt32]],
) -> Array[UInt32] {
  let mut out = path
  for _ in 0..<8 {
    let next = []
    let mut changed = false
    for k, v in out {
      if k > 0 {
        let prev = out[k - 1]
        if splits.get((prev, v)) is Some(on) {
          next.append(on)
          changed = true
        } else if splits.get((v, prev)) is Some(on) {
          next.append(on.rev())
          changed = true
        }
      }
      next.push(v)
    }
    out = next
    if !changed {
      break
    }
  }
  out
}

///|
/// The same cycle (one way round) whatever corner it starts at.
fn from_least(t : @mesh.Triangle) -> @mesh.Triangle {
  let (a, b, c) = t
  if a <= b && a <= c {
    (a, b, c)
  } else if b <= c {
    (b, c, a)
  } else {
    (c, a, b)
  }
}

///|
/// Drops each pair of triangles on the same three vertices that run opposite
/// ways: a fold of no area, left where welding collapsed a face's sliver
/// triangles onto their neighbours. Each side of the pair is then used once more
/// each way than the surface needs, so the mesh is not manifold there; without
/// the pair every side keeps one use each way. Copies running the same way are
/// kept: dropping one of them could open the mesh.
fn cancel_folds(
  tris : Array[@mesh.Triangle],
  tags : Array[UInt32],
) -> (Array[@mesh.Triangle], Array[UInt32]) {
  let groups : Map[@mesh.Triangle, Array[Int32]] = Map([])
  for i, t in tris {
    let (a, b, c) = from_least(t)
    let key = if b <= c { (a, b, c) } else { (a, c, b) }
    match groups.get(key) {
      Some(group) => group.push(i)
      None => groups[key] = [i]
    }
  }
  let dropped = Array::make(tris.length(), false)
  let mut any = false
  for _, group in groups {
    if group.length() < 2 {
      continue
    }
    let one_way = from_least(tris[group[0]])
    let ahead = []
    let back = []
    for i in group {
      if from_least(tris[i]) == one_way {
        ahead.push(i)
      } else {
        back.push(i)
      }
    }
    // Paired from the last ones, so where a surface triangle and a fold share
    // vertices the first one (the surface's, meshed before) is kept in place.
    while ahead.pop() is Some(i) && back.pop() is Some(j) {
      dropped[i] = true
      dropped[j] = true
      any = true
    }
  }
  if !any {
    return (tris, tags)
  }
  let kept = []
  let kept_tags = []
  for i, gone in dropped {
    if !gone {
      kept.push(tris[i])
      kept_tags.push(tags[i])
    }
  }
  (kept, kept_tags)
}

///|
/// The vertices of open sides binned on a grid, so the search for the vertices
/// lying on a side looks only in the cells around it rather than at every
/// open-side vertex, which took seconds to minutes on a finely meshed body.
///
/// A vertex found is one the full search could find (within `4 * eps` of the
/// side, between its ends), so a side's box widened by more than that and its
/// rounding holds all of them; the vertices come out in ascending order, as the
/// full search goes through them, so the splits are the same, in the same order.
priv struct SideGrid {
  /// The edge of a cell: the mean length of the open sides, so a side spans a
  /// few cells.
  size : Double
  /// The weld distance; a vertex on a side lies within `4 * eps` of it.
  eps : Double
  cells : Map[(Int64, Int64, Int64), Array[UInt32]]
}

///|
/// The grid of `candidates` (ascending vertex indices); `None` when the sides
/// have no usable length (then every side looks at every vertex).
fn SideGrid::new(
  candidates : Array[UInt32],
  verts : Array[@values.Vec3],
  open : Array[(UInt32, UInt32)],
  eps : Double,
) -> SideGrid? {
  let mut sum = 0.0
  let mut count = 0
  for side in open {
    let l = distance(
      verts[side.0.reinterpret_as_int()],
      verts[side.1.reinterpret_as_int()],
    )
    if @values.is_finite(l) {
      sum += l
      count += 1
    }
  }
  let mean = sum / (if count > 1 { count } else { 1 }).to_double()
  let size = larger(mean, eps * 8.0)
  if !(@values.is_finite(size) && size > 0.0) {
    return None
  }
  let grid = { size, eps, cells: Map([]), }
  for v in candidates {
    // A vertex that is not finite never lies on a finite side.
    let p = verts[v.reinterpret_as_int()]
    if p.is_finite() {
      let c = grid.cell(p)
      match grid.cells.get(c) {
        Some(members) => members.push(v)
        None => grid.cells[c] = [v]
      }
    }
  }
  Some(grid)
}

///|
/// The cell of a point. Saturating casts keep the order of the coordinates, so
/// a point inside a box falls in a cell between the cells of the box's corners.
fn SideGrid::cell(self : SideGrid, p : @values.Vec3) -> (Int64, Int64, Int64) {
  let index = (v : Double) => (v / self.size).floor().to_int64()
  (index(p.x), index(p.y), index(p.z))
}

///|
/// The vertices in the cells around the side from `a` to `b`, ascending. `None`
/// when the side is not finite or its box covers more than `most` cells:
/// looking at every vertex is then no slower.
fn SideGrid::around(
  self : SideGrid,
  a : @values.Vec3,
  b : @values.Vec3,
  most : Int32,
) -> Array[UInt32]? {
  let (lo, hi) = span_of(a, b)
  let mut big = 0.0
  for x in [lo.x, lo.y, lo.z, hi.x, hi.y, hi.z] {
    big = larger(big, x.abs())
  }
  // Twice the reach of `4 * eps`, plus far more than the rounding of the
  // coordinates.
  let reach = 8.0 * self.eps + big * 1.0e-9
  if !(@values.is_finite(big) && @values.is_finite(reach)) {
    return None
  }
  let r = @values.vec3(reach, reach, reach)
  let c0 = self.cell(lo - r)
  let c1 = self.cell(hi + r)
  // One less than the cells along an axis: exact even from end to end of the
  // index range, read without a sign.
  let steps = (from : Int64, to : Int64) => (to - from).reinterpret_as_uint64()
  let (nx, ny, nz) = (steps(c0.0, c1.0), steps(c0.1, c1.1), steps(c0.2, c1.2))
  let most = most.to_int64().reinterpret_as_uint64()
  if nx >= most || ny >= most || nz >= most {
    return None
  }
  let layer = (nx + 1) * (ny + 1)
  if layer > most || layer * (nz + 1) > most {
    return None
  }
  let out = []
  for x in 0UL..<=nx {
    for y in 0UL..<=ny {
      for z in 0UL..<=nz {
        let c = (
          c0.0 + x.reinterpret_as_int64(),
          c0.1 + y.reinterpret_as_int64(),
          c0.2 + z.reinterpret_as_int64(),
        )
        if self.cells.get(c) is Some(members) {
          out.append(members)
        }
      }
    }
  }
  out.sort()
  Some(out)
}
