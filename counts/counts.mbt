// Ported from crates/kernel-solidcore/src/topo.rs (`merged_topology` and what it needs): a
// body's faces, edges and vertices as SolidCraft shows them to people.
//
// A record may hold a surface in several faces (a full cylinder as two half faces, a circle as
// two arcs). Adjacent faces on one surface are merged, edges between merged faces disappear,
// and chains of edges through vertices that only join two pieces of one edge are counted once.

///|
/// Merged counts of a body. The five kinds of face add up to `faces`.
#derive(Eq, @debug.Debug)
pub(all) struct Counts {
  faces : Int32
  edges : Int32
  vertices : Int32
  /// The original's `face_types`: "plane", "cylinder", "cone", "sphere" and, for tori and
  /// free-form faces, "other".
  planes : Int32
  cylinders : Int32
  cones : Int32
  spheres : Int32
  others : Int32
}

///|
/// Why a record has no counts.
#derive(Eq, @debug.Debug)
pub(all) suberror CountError {
  /// Something in the record names a face, edge or vertex it does not have.
  Malformed(String)
}

///|
/// The words of the refusal.
pub fn CountError::message(self : CountError) -> String {
  match self {
    Malformed(m) => "counts: the record can't be read: \{m}"
  }
}

///|
pub impl Show for CountError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// The faces of a body, for telling which lie on one surface.
priv struct Faces {
  brep : @brep.Brep
  /// Whether each face's normal out of the material is its surface's own; `None` where that
  /// cannot be told.
  senses : Array[Bool?]
  /// Each face's analytic surface, `None` for a free-form one.
  surfs : Array[Surf?]
  tol : Double
}

///|
fn Faces::of(brep : @brep.Brep, tol : Double) -> Faces {
  // Its use's `forward` in the first shell that holds a face.
  let forward : Array[Bool?] = Array::make(brep.faces.length(), None)
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for f in faces {
        if forward.get(f.face) is Some(None) {
          forward[f.face] = Some(f.forward)
        }
      }
    }
  }
  // `forward` is about the face's NURBS form, which may run against its surface.
  let senses = brep.faces.mapi((i, face) => {
    match (forward[i], form_turns(face)) {
      (Some(out), Some(turns)) => Some(out != turns)
      _ => None
    }
  })
  let surfs = brep.faces.mapi((i, face) => {
    match senses[i] {
      Some(out) => Surf::from(face.surface, out)
      None => None
    }
  })
  { brep, senses, surfs, tol, }
}

///|
/// Do faces `a` and `b` lie on one surface: the same analytic surface, the same surface of
/// revolution, or the very same free-form surface (pieces cut from one)?
fn Faces::same(self : Faces, a : Int32, b : Int32) -> Bool {
  match (self.surfs[a], self.surfs[b]) {
    (Some(x), Some(y)) => x.same(y, self.tol)
    (None, None) => {
      let x = self.brep.faces[a].surface
      let y = self.brep.faces[b].surface
      if physical_equal(x, y) || x == y {
        return true
      }
      guard x is (PlacedRevolution(..) | RationalSpline(..)) &&
        y is (PlacedRevolution(..) | RationalSpline(..)) &&
        self.senses[a] is Some(sa) &&
        self.senses[b] is Some(sb) else {
        return false
      }
      same_revolution(x, sa, y, sb, self.tol)
    }
    _ => false
  }
}

///|
fn find(p : Array[Int32], i : Int32) -> Int32 {
  let mut i = i
  while p[i] != i {
    i = p[i]
  }
  i
}

///|
fn union(p : Array[Int32], a : Int32, b : Int32) -> Unit {
  p[find(p, a)] = find(p, b)
}

///|
/// Every index the count follows is there.
fn check_indices(b : @brep.Brep) -> Unit raise CountError {
  let (nf, ne, nv) = (b.faces.length(), b.edges.length(), b.vertices.length())
  for i, e in b.edges {
    let (s, t) = e.vertices
    if s < 0 || s >= nv || t < 0 || t >= nv {
      raise Malformed("edge \{i} ends at a vertex past the \{nv} there are")
    }
    for u in e.uses {
      if u.face < 0 || u.face >= nf {
        raise Malformed("edge \{i} bounds a face past the \{nf} there are")
      }
    }
  }
  for i, f in b.faces {
    for lp in f.loops {
      match lp {
        Edges(edges~) =>
          for u in edges {
            if u.edge < 0 || u.edge >= ne {
              raise Malformed("face \{i} uses an edge past the \{ne} there are")
            }
          }
        Vertex(vertex~) =>
          if vertex < 0 || vertex >= nv {
            raise Malformed("face \{i} uses a vertex past the \{nv} there are")
          }
      }
    }
  }
}

///|
/// An edge standing for all that lie on each other.
priv struct Welded {
  /// The first of them.
  edge : Int32
  ends : (Int32, Int32)
  /// The faces they bound, each once.
  faces : Array[Int32]
}

///|
/// An edge left after merging: its ends and the merged faces it separates.
priv struct Remaining {
  ends : (Int32, Int32)
  pair : (Int32, Int32)
}

///|
/// Which merged faces an edge with three or more of them separates: none in particular.
const MANY : Int32 = 0x7fffffff

///|
/// The faces, edges and vertices of `brep` as SolidCraft shows them. Faces of zero area don't
/// count. Tolerances come from the body's own modelling tolerance, never a fraction of its
/// size, so small features on large parts keep their faces, edges and vertices.
///
/// `keep`: the lines faces were split along on purpose (Split Face), as polylines; the pieces
/// on either side of one count apart. The exact record doesn't hold them; a saved body's
/// `metadata.boundaries` does.
pub fn merged(
  brep : @brep.Brep,
  keep~ : ArrayView[Array[@values.Vec3]] = [],
) -> Counts raise CountError {
  check_indices(brep)
  let body_tol = fmax(brep.tolerance, 1.0e-9)
  let faces = Faces::of(brep, body_tol)
  let nf = brep.faces.length()
  let least = fmin(body_tol * 1.0e-3, 1.0e-9)
  let tiny = least * least
  let degenerate = brep.faces.map(f => {
    polygon_area(brep, f) < tiny && face_area(f) < tiny
  })
  let welded = weld(brep, body_tol)
  // Pieces of a face split on purpose count apart.
  let split = (w : Welded) => {
    !keep.is_empty() && on_split_line(edge_points(brep.edges[w.edge]), keep)
  }
  let fp = Array::makei(nf, i => i)
  for w in welded {
    let fs = w.faces
    let n = fs.length()
    if n < 2 || n > 8 || split(w) {
      continue
    }
    if n == 2 {
      if faces.same(fs[0], fs[1]) {
        union(fp, fs[0], fs[1])
      }
      continue
    }
    // Two tangent holes touch along a line that both carry: there four faces meet, two on
    // each hole's surface. Each surface's two pieces are one face.
    for i in 0..<n {
      if faces.surfs[fs[i]] is None {
        continue
      }
      for j in (i + 1)..<n {
        if faces.same(fs[i], fs[j]) {
          union(fp, fs[i], fs[j])
        }
      }
    }
  }
  // The first face of each merged one, at its root.
  let stands : Array[Int32] = Array::make(nf, -1)
  let kinds = [0, 0, 0, 0, 0]
  let mut merged_faces = 0
  for f in 0..<nf {
    if degenerate[f] {
      continue
    }
    let r = find(fp, f)
    if stands[r] < 0 {
      merged_faces += 1
      let kind = match faces.surfs[f] {
        Some(Plane(..)) => 0
        Some(Cylinder(..)) => 1
        Some(Cone(..)) => 2
        Some(Sphere(..)) => 3
        Some(Torus(..)) | None => 4
      }
      kinds[kind] += 1
    }
    // (the last one stands for its surface, as the original keeps it)
    stands[r] = f
  }
  let (remaining, pinches) = remaining_edges(
    faces, welded, degenerate, fp, body_tol,
  )
  let (edges, vertices) = chains(remaining)
  // A cone that reaches its apex has a degenerate edge and a vertex there (as other kernels
  // count them).
  let mut apexes = 0
  for root in 0..<nf {
    if stands[root] >= 0 && faces.surfs[stands[root]] is Some(Cone(v=apex, ..)) {
      for g in 0..<nf {
        if find(fp, g) == root && touches(brep, brep.faces[g], apex, body_tol) {
          apexes += 1
          break
        }
      }
    }
  }
  {
    faces: merged_faces,
    edges: edges + apexes + 2 * pinches,
    vertices: vertices + apexes + pinches,
    planes: kinds[0],
    cylinders: kinds[1],
    cones: kinds[2],
    spheres: kinds[3],
    others: kinds[4],
  }
}

///|
/// Whether one of the face's vertices lies at `p`.
fn touches(b : @brep.Brep, face : @brep.Face, p : Vec3, tol : Double) -> Bool {
  let near = (v : Int32) => b.vertices[v].point.dist(p) < tol
  face.loops
  .iter()
  .any(lp => {
    match lp {
      Edges(edges~) =>
        edges
        .iter()
        .any(u => {
          let (s, t) = b.edges[u.edge].vertices
          near(s) || near(t)
        })
      Vertex(vertex~) => near(vertex)
    }
  })
}

///|
/// The edges, those lying on each other as one (two tangent holes touch along a line that both
/// holes' pieces carry): vertices are welded by position, edges by their ends and their middle
/// point. Never coarser than a quarter of the shortest open edge, on a grid anchored at a
/// vertex, so parts far from the origin keep precision.
fn weld(b : @brep.Brep, body_tol : Double) -> Array[Welded] {
  let mut min_edge = inf
  let mut origin : Vec3? = None
  for e in b.edges {
    let (start, end) = e.vertices
    let ps = b.vertices[start].point
    if origin is None && ps.is_finite() {
      origin = Some(ps)
    }
    if start != end {
      let d = ps.dist(b.vertices[end].point)
      if d.is_finite() && d > 0.0 && d < min_edge {
        min_edge = d
      }
    }
  }
  let origin = origin.unwrap_or(@values.vec3_zero)
  let q = fmax(fmin(body_tol, min_edge * 0.25), 1.0e-9)
  let cell = (p : Vec3) => {
    let d = p - origin
    (
      round(d.x / q).to_int64(),
      round(d.y / q).to_int64(),
      round(d.z / q).to_int64(),
    )
  }
  let vertex_cells : @hashmap.HashMap[(Int64, Int64, Int64), Int32] = @hashmap.HashMap(
    [],
    capacity=2 * b.vertices.length(),
  )
  let vertex_at : Array[Int32] = Array::make(b.vertices.length(), -1)
  let welded_vertex = (v : Int32) => {
    if vertex_at[v] < 0 {
      let key = cell(b.vertices[v].point)
      vertex_at[v] = match vertex_cells.get(key) {
        Some(n) => n
        None => {
          let n = vertex_cells.length()
          vertex_cells.set(key, n)
          n
        }
      }
    }
    vertex_at[v]
  }
  let edge_cells : @hashmap.HashMap[
    (Int32, Int32, (Int64, Int64, Int64)),
    Int32,
  ] = @hashmap.HashMap([], capacity=2 * b.edges.length())
  let out : Array[Welded] = []
  for i, e in b.edges {
    let a = welded_vertex(e.vertices.0)
    let z = welded_vertex(e.vertices.1)
    let key = (a.min(z), a.max(z), cell(edge_middle(e)))
    let at = match edge_cells.get(key) {
      Some(at) => at
      None => {
        let at = out.length()
        edge_cells.set(key, at)
        out.push({ edge: i, ends: (a, z), faces: [], })
        at
      }
    }
    let fs = out[at].faces
    for u in e.uses {
      if !fs.contains(u.face) {
        fs.push(u.face)
      }
    }
  }
  out
}

///|
/// The edges between different merged faces, and how many places a free-form face is pinched
/// to a point.
fn remaining_edges(
  faces : Faces,
  welded : Array[Welded],
  degenerate : Array[Bool],
  fp : Array[Int32],
  body_tol : Double,
) -> (Array[Remaining], Int32) {
  let out : Array[Remaining] = []
  let pinches : Array[Vec3] = []
  for w in welded {
    if w.faces.iter().any(f => degenerate[f]) {
      continue
    }
    let gs = w.faces.map(f => find(fp, f))
    // A free-form face pinched to a point (a horn torus at its axis): a zero-length edge
    // inside one face. A degenerate loop is kept there (two edges and a vertex).
    if gs.get(0) is Some(g) &&
      faces.surfs[g] is None &&
      gs.iter().all(x => x == g) {
      let pts = edge_points(faces.brep.edges[w.edge])
      if pts.get(0) is Some(p0) && pts.iter().all(p => p.dist(p0) < body_tol) {
        if !pinches.iter().any(q => q.dist(p0) < body_tol) {
          pinches.push(p0)
        }
        continue
      }
    }
    let pair = match gs {
      [a, b] if a == b => continue
      [a, b] => (a.min(b), a.max(b))
      [a] => (a, a)
      _ => (MANY, MANY)
    }
    out.push({ ends: w.ends, pair, })
  }
  (out, pinches.length())
}

///|
/// How many edges and vertices there are when the pieces that meet at a vertex nothing else
/// uses, between the same two faces, are one edge. An edge closed on itself has one vertex.
fn chains(remaining : Array[Remaining]) -> (Int32, Int32) {
  let mut count = 0
  for r in remaining {
    count = count.max(r.ends.0 + 1).max(r.ends.1 + 1)
  }
  // Per vertex: how many edges end there, and two of them.
  let degree = Array::make(count, 0)
  let one = Array::make(count, 0)
  let two = Array::make(count, 0)
  let ends_at = (v : Int32, i : Int32) => {
    if degree[v] == 0 {
      one[v] = i
    } else {
      two[v] = i
    }
    degree[v] += 1
  }
  for i, r in remaining {
    let (a, b) = r.ends
    ends_at(a, i)
    if b != a {
      ends_at(b, i)
    }
  }
  let ep = Array::makei(remaining.length(), i => i)
  let passed = Array::make(count, false)
  let mut vertices = 0
  for v in 0..<count {
    if degree[v] == 2 && remaining[one[v]].pair == remaining[two[v]].pair {
      union(ep, one[v], two[v])
      passed[v] = true
    } else if degree[v] > 0 {
      vertices += 1
    }
  }
  // Whether each chain has an end of its own.
  let ended = Array::make(remaining.length(), false)
  for i, r in remaining {
    if !(passed[r.ends.0] && passed[r.ends.1]) {
      ended[find(ep, i)] = true
    }
  }
  let mut edges = 0
  for i in 0..<remaining.length() {
    if find(ep, i) == i {
      edges += 1
      if !ended[i] {
        vertices += 1
      }
    }
  }
  (edges, vertices)
}
