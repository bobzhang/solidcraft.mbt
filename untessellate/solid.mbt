// Ported from untessellator-rs v0.4.0 (commit 5934bc11), brep.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// The painted mesh as a solid. Each group on a surface becomes one face on it, with its corners
// and edges where the surfaces meet. Facets without a surface stay flat faces, and so does a
// group whose neighbours' surfaces don't meet it near the mesh, so that the solid is closed when
// the mesh is.

///|
priv struct BrepEdge {
  start : Int32
  end : Int32
  curve : EdgeCurve
}

///|
/// A side of a face: its edge, and whether it runs along that.
type Side = (Int32, Bool)

///|
priv struct BrepFace {
  surface : Surface
  frame : Frame
  /// A cone's radius at its frame's origin.
  radius : Double
  /// Whether the surface's normal points out of the body.
  outward : Bool
  loops : Array[Array[Side]]
  /// Whether it was fitted, or is a facet of the mesh.
  fitted : Bool
}

///|
priv struct Brep {
  tolerance : Double
  bodies : Int32
  vertices : Array[Vec3]
  edges : Array[BrepEdge]
  faces : Array[BrepFace]
  /// Faces on a surface that were left as facets, as their neighbours' don't meet them.
  given_up : Int32
  /// How far the mesh's corners are from their faces at most.
  farthest : Double
  /// How far the middles of its facets and their edges are at most.
  bulge : Double
  /// The volume that the mesh encloses, and what the bulges add to it, all of them taken as
  /// positive in the last.
  mesh_volume : Double
  bulged : Double
  bulged_all : Double
}

///|
/// A face on a surface that it may keep.
priv struct Candidate {
  surface : Surface
  doubtful : Bool
  facets : Array[Int32]
}

///|
/// The faces, corners and edges of one choice of surfaces.
priv struct Layout {
  surfaces : Array[Surface?]
  face_of : FixedArray[Int32]
  points : Array[Vec3]
  /// Each edge's points on both surfaces, those surfaces, and its line or circle if known.
  edges : Array[Array[Vec3]]
  on : Array[Array[Surface]]
  known : Array[Meeting?]
  ends : Array[(Int32, Int32)]
  loops : Array[Array[Array[Side]]]
}

///|
priv enum Laid {
  Fits(Layout)
  /// Faces that don't meet near the mesh; of each set one must become facets.
  Misses(Array[Array[Int32]])
}

///|
/// The solid of a closed mesh.
fn Mesh::brep(self : Mesh, groups : Array[Group]) -> Brep raise Refused {
  let mesh = self
  let w = mesh.weld()
  if w.facets.is_empty() {
    raise Refused("the mesh has no facets with area")
  }
  let at : Array[Array[Int32]] = Array::makei(mesh.count, _ => [])
  for t, m in w.from {
    at[m].push(t)
  }
  let (body, twin) = w.orient()
  let members : Array[Array[Int32]] = []
  for t, b in body {
    if b == members.length() {
      members.push([])
    }
    members[b].push(t)
  }
  for m in members {
    let mut area = 0.0
    for t in m {
      let (a, b, c) = w.corners(t, w.points)
      area += 0.5 * norm(cross(b - a, c - a))
    }
    if !(w.volume(m) / 6.0 > 1.0e-9 * area * area.sqrt()) {
      raise Refused(
        "a body encloses no volume (its facets lie flat on each other)",
      )
    }
  }
  let tol = most(mesh.exact(), 1.0e-9 * mesh.diagonal)
  let candidates = []
  for g in groups {
    guard g.surface() is Some(surface) else { continue }
    let off = g.max_deviation / mesh.diagonal
    if !(off <= doubt_rel(mesh.on_rel)) {
      continue
    }
    for part in mesh.parts(g.tris) {
      let facets = []
      for t in part {
        for f in at[t] {
          facets.push(f)
        }
      }
      if !facets.is_empty() {
        candidates.push({ surface, doubtful: off > mesh.on_rel, facets, })
      }
    }
  }
  let keep = FixedArray::make(candidates.length(), true)
  let mut given_up = 0
  for ;; {
    let face_of = FixedArray::make(w.facets.length(), -1)
    let surfaces = []
    let candidate_of = []
    for c, one in candidates {
      if keep[c] {
        for t in one.facets {
          face_of[t] = surfaces.length()
        }
        surfaces.push(Some(one.surface))
        candidate_of.push(c)
      }
    }
    for t in 0..<face_of.length() {
      if face_of[t] < 0 {
        face_of[t] = surfaces.length()
        surfaces.push(None)
        candidate_of.push(-1)
      }
    }
    match w.lay_out(twin, body, face_of, surfaces, tol) {
      Fits(layout) => break w.assemble(tol, members.length(), layout, given_up)
      Misses(sets) => {
        let before = given_up
        for faces in sets {
          let set = faces.map(f => candidate_of[f]).filter(c => c >= 0)
          if set.any(c => !keep[c]) {
            continue
          }
          // The weakest: a doubtful one, else the one with the fewest facets.
          let mut weakest = -1
          for c in set {
            if weakest < 0 || candidates[c].is_weaker(candidates[weakest]) {
              weakest = c
            }
          }
          if weakest >= 0 {
            keep[weakest] = false
            given_up += 1
          }
        }
        if given_up == before {
          raise Refused("a facet's corner is off its own plane")
        }
      }
    }
  }
}

///|
fn Candidate::is_weaker(self : Candidate, other : Candidate) -> Bool {
  if self.doubtful != other.doubtful {
    self.doubtful
  } else {
    self.facets.length() < other.facets.length()
  }
}

///|
/// The length of a path, and twice the area of the loop it makes.
fn path_size(path : Array[Int32], points : Array[Vec3]) -> (Double, Double) {
  let o = points[path[0]]
  let mut length = 0.0
  let mut area = vec3_zero
  for i in 1..<path.length() {
    let p = points[path[i - 1]]
    let q = points[path[i]]
    length += norm(q - p)
    area = area + cross(p - o, q - o)
  }
  (length, norm(area))
}

///|
fn Welded::lay_out(
  self : Welded,
  twin : FixedArray[Int32],
  body : FixedArray[Int32],
  face_of : FixedArray[Int32],
  surfaces : Array[Surface?],
  tol : Double,
) -> Laid raise Refused {
  let w = self
  let sides = w.facets.length() * 3
  let face = (h : Int32) => face_of[h / 3]
  let is_boundary = (h : Int32) => face(h) != face(twin[h])
  let n = w.points.length()
  let faces_at : Array[Array[Int32]] = Array::makei(n, _ => [])
  for t, v in w.facets {
    for i in v {
      if !faces_at[i].contains(face_of[t]) {
        faces_at[i].push(face_of[t])
      }
    }
  }
  let leaving : Array[Array[Int32]] = Array::makei(n, _ => [])
  for h in 0..<sides {
    if is_boundary(h) {
      leaving[w.start(h)].push(h)
    }
  }
  let body_of = FixedArray::make(surfaces.length(), -1)
  for t, f in face_of {
    body_of[f] = body[t]
  }
  // Corners: where three faces of a body meet, at every facet's corners, and where a boundary
  // forks.
  let corner = FixedArray::makei(n, v => {
    faces_at[v].any(f => {
      if surfaces[f] is None {
        return true
      }
      let b = body_of[f]
      let faces = faces_at[v].filter(g => body_of[g] == b).length()
      let out = leaving[v].filter(h => body_of[face(h)] == b).length()
      faces >= 3 || !(out == 0 || out == 2)
    })
  })
  let points = w.points.copy()
  for v in 0..<n {
    if leaving[v].is_empty() {
      continue
    }
    let on = faces_at[v].filter_map(f => surfaces[f])
    guard snap(w.points[v], on, tol, 100.0 * tol) is Some(p) else {
      return Misses([faces_at[v].copy()])
    }
    points[v] = p
  }
  // A facet's plane goes through its corners where they are now.
  let planes = surfaces.copy()
  for t, f in face_of {
    if surfaces[f] is None {
      let (a, b, c) = w.corners(t, points)
      let normal = cross(b - a, c - a)
      if norm(normal) > 0.0 {
        planes[f] = Some(Plane(origin=a, normal=normalize(normal)))
      }
    }
  }
  // Edges: the sides between two corners, one after another.
  let edge_of = FixedArray::make(sides, -1)
  let chains : Array[Array[Int32]] = []
  let beside : Array[(Int32, Int32)] = []
  let follow = (first : Int32) => {
    let f = face(first)
    let path = [w.start(first)]
    let mut h = first
    for ;; {
      edge_of[h] = chains.length()
      edge_of[twin[h]] = chains.length()
      let v = w.end(h)
      path.push(v)
      if corner[v] {
        break
      }
      guard leaving[v].search_by(g => face(g) == f) is Some(i) &&
        path.length() <= sides else {
        raise Refused("a boundary that does not continue")
      }
      h = leaving[v][i]
    }
    chains.push(path)
    beside.push((f, face(twin[first])))
  }
  for h in 0..<sides {
    if is_boundary(h) && corner[w.start(h)] && edge_of[h] < 0 {
      follow(h)
    }
  }
  for h in 0..<sides {
    if is_boundary(h) && edge_of[h] < 0 {
      // A loop without corners starts at any point.
      corner[w.start(h)] = true
      follow(h)
    }
  }
  // An edge whose surfaces have drawn its ends together, or pressed its loop flat: one of its
  // faces is a sliver, and becomes facets.
  let pressed = []
  for i, path in chains {
    let (fa, fb) = beside[i]
    let a = path[0]
    let b = path[path.length() - 1]
    let gap = norm(points[a] - points[b])
    if gap > tol || (surfaces[fa] is None && surfaces[fb] is None) {
      continue
    }
    if a != b &&
      gap <= 1.0e-4 * tol &&
      gap < 1.0e-3 * norm(w.points[a] - w.points[b]) {
      pressed.push([fa, fb])
      continue
    }
    let (length, area) = path_size(path, points)
    if !(length > tol && area < tol * length) {
      continue
    }
    let (was, area_was) = path_size(path, w.points)
    if length > 2.0 * was || area * was * was < 0.5 * area_was * length * length {
      pressed.push([fa, fb])
    }
  }
  if !pressed.is_empty() {
    return Misses(pressed)
  }
  let known : Array[Meeting?] = []
  let on : Array[Array[Surface]] = []
  for i, path in chains {
    let (fa, fb) = beside[i]
    let a = path[0]
    let b = path[path.length() - 1]
    guard (planes[fa], planes[fb]) is (Some(s), Some(t)) else {
      known.push(None)
      on.push([])
      continue
    }
    on.push([s, t])
    guard meeting(s, t, path.map(v => points[v]), tol) is Some(m) else {
      known.push(None)
      continue
    }
    if a == b && leaving[a].length() == 2 {
      points[a] = m.nearest(points[a])
    }
    known.push(m.through(points[a], points[b], tol))
  }
  let edges : Array[Array[Vec3]] = []
  for i, path in chains {
    let p = path.map(v => points[v])
    if known[i] is Some(m) {
      for k in 1..<(p.length() - 1) {
        p[k] = m.nearest(p[k])
      }
      edges.push(p)
    } else if on[i].is_empty() {
      edges.push(p)
    } else if refine_edge(p, on[i], tol) is Some(q) {
      edges.push(q)
    } else {
      let (fa, fb) = beside[i]
      return Misses([[fa, fb]])
    }
  }
  let ends = chains.map(c => (c[0], c[c.length() - 1]))
  let by_face : Array[Array[Side]] = Array::makei(surfaces.length(), _ => [])
  for e, two in beside {
    by_face[two.0].push((e, true))
    by_face[two.1].push((e, false))
  }
  let loops = []
  for f, mine in by_face {
    loops.push(loops_of(mine, ends, f))
  }
  Fits({ surfaces, face_of, points, edges, on, known, ends, loops, })
}

///|
/// A face's sides joined end to start.
fn loops_of(
  mine : Array[Side],
  ends : Array[(Int32, Int32)],
  f : Int32,
) -> Array[Array[Side]] raise Refused {
  let start = (s : Side) => if s.1 { ends[s.0].0 } else { ends[s.0].1 }
  let end = (s : Side) => if s.1 { ends[s.0].1 } else { ends[s.0].0 }
  // The sides from each point that aren't used yet, the last first.
  let from : Map[Int32, Array[Int32]] = Map([])
  for back in 0..<mine.length() {
    let i = mine.length() - 1 - back
    add_to(from, start(mine[i]), i)
  }
  let used = FixedArray::make(mine.length(), false)
  let loops = []
  for s in 0..<mine.length() {
    if used[s] {
      continue
    }
    used[s] = true
    let sides = [mine[s]]
    let mut at = end(mine[s])
    while at != start(mine[s]) {
      let mut next = -1
      while next < 0 && from.get(at) is Some(list) && list.pop() is Some(i) {
        if !used[i] {
          next = i
        }
      }
      if next < 0 {
        raise Refused("face \{f}: a loop that does not close")
      }
      used[next] = true
      sides.push(mine[next])
      at = end(mine[next])
    }
    loops.push(sides)
  }
  loops
}

///|
fn Welded::assemble(
  self : Welded,
  tol : Double,
  bodies : Int32,
  l : Layout,
  given_up : Int32,
) -> Brep {
  let ids : Map[Int32, Int32] = Map([])
  let vertices = []
  let number = (v : Int32) => {
    match ids.get(v) {
      Some(id) => id
      None => {
        ids[v] = vertices.length()
        vertices.push(l.points[v])
        vertices.length() - 1
      }
    }
  }
  let edges = []
  for i, p in l.edges {
    let start = number(l.ends[i].0)
    let end = number(l.ends[i].1)
    let curve = match l.known[i] {
      Some(m) => m.edge(p)
      None => curve_through(p, l.on[i], tol)
    }
    edges.push({ start, end, curve, })
  }
  let facets_of : Array[Array[Int32]] = Array::makei(l.surfaces.length(), _ => {
    []
  })
  for t, f in l.face_of {
    facets_of[f].push(t)
  }
  let faces = []
  for f, fitted in l.surfaces {
    let loops = l.loops[f]
    match fitted {
      Some(s) => {
        let mut along = 0.0
        for t in facets_of[f] {
          let (a, b, c) = self.corners(t, l.points)
          let middle = (a + b + c).scale(1.0 / 3.0)
          along += dot(cross(b - a, c - a), s.normal(middle))
        }
        let (frame, radius) = match s {
          Plane(origin~, normal~) =>
            (Frame::new(origin, normal, perp(normal)), 0.0)
          Cylinder(axis~, point~, radius~) =>
            (Frame::new(point, axis, perp(axis)), radius)
          Cone(axis~, apex~, half_angle~) => {
            // At the face's mean height above the apex.
            let mut h = 0.0
            for t in facets_of[f] {
              let (a, b, c) = self.corners(t, l.points)
              h += dot(a - apex, axis) +
                dot(b - apex, axis) +
                dot(c - apex, axis)
            }
            h = h / (3 * facets_of[f].length()).to_double()
            (
              Frame::new(apex + axis.scale(h), axis, perp(axis)),
              h * @det.tan(half_angle),
            )
          }
          Sphere(center~, radius~) =>
            (Frame::new(center, vec3_z, vec3_x), radius)
          Torus(axis~, center~, major~, ..) =>
            (Frame::new(center, axis, perp(axis)), major)
        }
        faces.push({
          surface: s,
          frame,
          radius,
          outward: along >= 0.0,
          loops,
          fitted: true,
        })
      }
      None => {
        let (a, b, c) = self.corners(facets_of[f][0], l.points)
        let normal = normalize(cross(b - a, c - a))
        faces.push({
          surface: Plane(origin=a, normal~),
          frame: Frame::new(a, normal, b - a),
          radius: 0.0,
          outward: true,
          loops,
          fitted: false,
        })
      }
    }
  }
  let mut farthest = 0.0
  let mut bulge = 0.0
  let mut bulged = 0.0
  let mut bulged_all = 0.0
  for t, v in self.facets {
    let f = l.face_of[t]
    guard l.surfaces[f] is Some(s) else {
      for i in v {
        farthest = most(farthest, norm(l.points[i] - self.points[i]))
      }
      continue
    }
    let (a, b, c) = self.corners(t, self.points)
    for p in [a, b, c] {
      farthest = most(farthest, s.distance(p).abs())
    }
    let area = 0.5 * norm(cross(b - a, c - a))
    let mut height = 0.0
    for p in [a + b, b + c, c + a] {
      height += s.distance(p.scale(0.5)) / 3.0
      bulge = most(bulge, s.distance(p.scale(0.5)).abs())
    }
    bulge = most(bulge, s.distance((a + b + c).scale(1.0 / 3.0)).abs())
    // The surface is above the facet where the facet is behind it.
    bulged += (if faces[f].outward { -height } else { height }) * area
    bulged_all += height.abs() * area
  }
  let mesh_volume = self.volume(Array::makei(self.facets.length(), t => t)) /
    6.0
  {
    tolerance: tol,
    bodies,
    vertices,
    edges,
    faces,
    given_up,
    farthest,
    bulge,
    mesh_volume,
    bulged,
    bulged_all,
  }
}
