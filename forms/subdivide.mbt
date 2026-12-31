// One Catmull–Clark step and the limit points of the surface. The order of every sum is the
// original's, so that the numbers are too. Ported from
// `solidcore/crates/solidcore-forms/src/form_subdivision.rs`, `crates/feature-forms/src/lib.rs`
// and `fitting.rs`.

///|
/// How sharp a crease is after a step.
pub fn decay_sharpness(sharpness : Double) -> Double {
  if sharpness >= FOR_GOOD {
    FOR_GOOD
  } else if sharpness > 1.0 {
    sharpness - 1.0
  } else {
    0.0
  }
}

///|
/// The middle of some points, summed in their order.
fn centroid(points : Array[@values.Vec3]) -> @values.Vec3 {
  let mut sum = @values.vec3(0, 0, 0)
  for p in points {
    sum = sum + p
  }
  sum.over(points.length().to_double())
}

///|
/// Whether an extrusion goes anywhere.
fn moves(delta : @values.Vec3) -> Bool {
  delta.is_finite() && delta.len() >= 1.0e-9
}

///|
/// How sharp each edge is and each point.
fn Cage::sharpness(self : Cage, t : Topology) -> (Array[Double], Array[Double]) {
  let edges = Array::make(t.edges.length(), 0.0)
  for c in self.edge_creases {
    if t.edge(c.a, c.b) is Some(e) {
      edges[e] = c.sharpness
    }
  }
  let points = Array::make(self.points.length(), 0.0)
  for c in self.vertex_creases {
    points[c.vertex] = c.sharpness
  }
  (edges, points)
}

///|
/// Where the point `v` goes in one step.
fn step_vertex(
  cage : Cage,
  t : Topology,
  centers : Array[@values.Vec3],
  edge_sharp : Array[Double],
  corner : Double,
  v : Int32,
) -> @values.Vec3 raise FormError {
  let p = cage.points[v]
  let boundary = []
  let faces = []
  let mut midpoint = @values.vec3(0, 0, 0)
  let creases : Array[(Double, Int32)] = []
  for ei in t.incident[v] {
    let e = t.edges[ei]
    let q = cage.points[e.other(v)]
    midpoint = midpoint + (p + q).over(2.0)
    for f in e.sides() {
      if !faces.contains(f) {
        faces.push(f)
      }
    }
    let s = if e.second < 0 {
      boundary.push(q)
      FOR_GOOD
    } else {
      edge_sharp[ei]
    }
    if s > 0.0 {
      // The sharpest first, those alike in their order.
      let mut at = creases.length()
      while at > 0 && creases[at - 1].0 < s {
        at -= 1
      }
      creases.insert(at, (s, e.other(v)))
    }
  }
  faces.sort()
  let smooth = match boundary {
    [a, b] => (p.scale(6.0) + a + b).over(8.0)
    [] => {
      let mut average = @values.vec3(0, 0, 0)
      for f in faces {
        average = average + centers[f]
      }
      let n = t.incident[v].length().to_double()
      (average.over(faces.length().to_double()) +
      midpoint.scale(2.0 / n) +
      p.scale(n - 3.0)).over(n)
    }
    _ => refuse("nonmanifold subdivision boundary")
  }
  let surviving = creases.filter(c => c.0 > 1.0)
  // 0 and 1: smooth, 2: along a crease, 3: a corner.
  let rule = (corner : Bool, count : Int32) => {
    if corner || count > 3 {
      3
    } else {
      count
    }
  }
  let parent = rule(corner > 0.0, creases.length())
  let child = rule(corner > 1.0, surviving.length())
  let mask = (rule : Int32, creases : Array[(Double, Int32)]) => {
    match rule {
      0 | 1 => smooth
      2 =>
        (p.scale(6.0) + cage.points[creases[0].1] + cage.points[creases[1].1]).over(
          8.0,
        )
      _ => p
    }
  }
  if parent < 2 {
    return smooth
  }
  if parent == child {
    return mask(parent, creases)
  }
  let ending = creases.filter_map(c => if c.0 <= 1.0 { Some(c.0) } else { None })
  if corner > 0.0 && corner <= 1.0 {
    ending.push(corner)
  }
  if ending.is_empty() {
    refuse("missing crease rule transition")
  }
  let weight = ending.fold(init=0.0, (sum, s) => sum + s) /
    ending.length().to_double()
  mask(parent, creases).scale(weight) +
  mask(child, surviving).scale(1.0 - weight)
}

///|
/// The cage refined once: the old points moved, then a point for each edge, then one for each
/// face; a quad at each corner of each face.
fn Cage::step(self : Cage) -> Cage raise FormError {
  let t = self.topology()
  let n = self.points.length()
  let middles = n + t.edges.length()
  if middles + self.faces.length() > MAX_EVAL_POINTS {
    refuse("Form subdivision: invalid input: step point budget exceeded")
  }
  let (edge_sharp, point_sharp) = self.sharpness(t)
  let centers = self.faces.map(f => centroid(f.map(v => self.points[v])))
  let points = []
  for v in 0..<n {
    points.push(step_vertex(self, t, centers, edge_sharp, point_sharp[v], v))
  }
  for ei, e in t.edges {
    let (a, b) = (self.points[e.a], self.points[e.b])
    let mut p = a + b
    p = if e.second >= 0 {
      (p + centers[e.first] + centers[e.second]).over(4.0)
    } else {
      p.over(2.0)
    }
    let s = if edge_sharp[ei] < 1.0 { edge_sharp[ei] } else { 1.0 }
    points.push(p.scale(1.0 - s) + (a + b).scale(s / 2.0))
  }
  points.append(centers)
  let faces = []
  for fi, face in self.faces {
    let k = face.length()
    for i, v in face {
      let after = t.edge(v, face[(i + 1) % k]).unwrap()
      let before = t.edge(face[(i + k - 1) % k], v).unwrap()
      faces.push([v, n + after, middles + fi, n + before])
    }
  }
  let edge_creases = []
  for c in self.edge_creases {
    let sharpness = decay_sharpness(c.sharpness)
    if sharpness > 0.0 {
      let middle = n + t.edge(c.a, c.b).unwrap()
      edge_creases.push({ a: c.a, b: middle, sharpness, })
      edge_creases.push({ a: c.b, b: middle, sharpness, })
    }
  }
  let vertex_creases = self.vertex_creases.filter_map(c => {
    let sharpness = decay_sharpness(c.sharpness)
    if sharpness > 0.0 {
      Some({ vertex: c.vertex, sharpness, })
    } else {
      None
    }
  })
  { points, faces, edge_creases, vertex_creases, }
}

///|
/// Refuse to refine so often that the cage gets too large.
fn Cage::refined_budget(
  self : Cage,
  levels : Int32,
  limit~ : Int32 = MAX_LEVELS,
  budget~ : Int32 = MAX_FACES,
) -> Unit raise FormError {
  if levels < 0 || levels > limit {
    refuse("subdivision level budget exceeded")
  }
  self.validate()
  let mut faces = 0
  for level in 0..<levels {
    faces = if level == 0 {
      self.faces.fold(init=0, (sum, f) => sum + f.length())
    } else {
      faces * 4
    }
    if faces > budget {
      refuse("mesh budget exceeded")
    }
  }
}

///|
/// The cage refined `levels` times.
pub fn Cage::refined(self : Cage, levels : Int32) -> Cage raise FormError {
  self.refined_budget(levels)
  let mut out = self.copy()
  for _ in 0..<levels {
    out = out.step()
  }
  out
}

///|
/// The finest level up to `preferred` that the cage can be shown at.
pub fn Cage::preview_level(
  self : Cage,
  preferred : Int32,
) -> Int32 raise FormError {
  if preferred > MAX_LEVELS {
    refuse("preview level budget exceeded")
  }
  self.validate()
  for level = preferred; level >= 0; level = level - 1 {
    self.refined_budget(level) catch {
      _ => continue
    }
    return level
  }
  refuse("no supported preview level")
}

///|
/// Where a corner between two sharp edges ends up.
fn crease_limit(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
) -> @values.Vec3 {
  (p.scale(4.0) + a + b).over(6.0)
}

///|
/// Where every point of the cage ends up on the surface.
pub fn Cage::limit_vertices(self : Cage) -> Array[@values.Vec3] raise FormError {
  if self.faces.any(f => f.length() != 4) {
    let all = self.step().limit_vertices()
    return Array::makei(self.points.length(), i => all[i])
  }
  let t = self.topology()
  let (edge_sharp, point_sharp) = self.sharpness(t)
  let out = []
  for v, p in self.points {
    let boundary = []
    let sharp = []
    let faces = []
    let mut neighbors = @values.vec3(0, 0, 0)
    let mut finite = point_sharp[v] > 0.0 && point_sharp[v] < FOR_GOOD
    let mut creased = 0
    for ei in t.incident[v] {
      let e = t.edges[ei]
      let q = self.points[e.other(v)]
      let s = if e.second < 0 { FOR_GOOD } else { edge_sharp[ei] }
      if s > 0.0 {
        creased += 1
        if s < FOR_GOOD {
          finite = true
        }
      }
      neighbors = neighbors + q
      for f in e.sides() {
        if !faces.contains(f) {
          faces.push(f)
        }
      }
      if e.second < 0 {
        boundary.push(q)
      }
      if s >= FOR_GOOD {
        sharp.push(q)
      }
    }
    if finite || creased == 1 {
      out.push(self.corner_limit(v))
      continue
    }
    if sharp.length() > 2 || point_sharp[v] >= FOR_GOOD {
      out.push(p)
      continue
    }
    if sharp is [a, b] {
      out.push(crease_limit(p, a, b))
      continue
    }
    if boundary is [a, b] {
      out.push(crease_limit(p, a, b))
      continue
    }
    faces.sort()
    let mut diagonals = @values.vec3(0, 0, 0)
    for f in faces {
      let face = self.faces[f]
      let corner = face.search(v).unwrap()
      diagonals = diagonals + self.points[face[(corner + 2) % 4]]
    }
    let n = t.incident[v].length().to_double()
    out.push(
      (p.scale(n * n) + neighbors.scale(4.0) + diagonals).over(n * (n + 5.0)),
    )
  }
  out
}

///|
/// The faces round one point as a cage of their own, and the point's place in it.
fn Cage::corner_fan(
  self : Cage,
  vertex : Int32,
) -> (Cage, Int32) raise FormError {
  let faces = self.faces.filter(f => f.contains(vertex))
  let used = faces.flatten()
  used.sort()
  used.dedup()
  if used.length() > 256 || faces.is_empty() {
    refuse("corner fan budget exceeded")
  }
  let ids : Map[Int32, Int32] = Map([])
  for i, v in used {
    ids[v] = i
  }
  let at = ids[vertex]
  (
    {
      points: used.map(v => self.points[v]),
      faces: faces.map(f => f.map(v => ids[v])),
      edge_creases: self.edge_creases.filter_map(c => {
        if c.a == vertex || c.b == vertex {
          Some({ a: ids[c.a], b: ids[c.b], sharpness: c.sharpness, })
        } else {
          None
        }
      }),
      vertex_creases: self.vertex_creases.filter_map(c => {
        if c.vertex == vertex {
          Some({ vertex: at, sharpness: c.sharpness, })
        } else {
          None
        }
      }),
    },
    at,
  )
}

///|
/// The limit of a point with creases that soften: refined, with only the faces round it kept,
/// until it stands still.
fn Cage::corner_limit(
  self : Cage,
  vertex : Int32,
) -> @values.Vec3 raise FormError {
  let first = self.corner_fan(vertex)
  let mut fan = first.0
  let mut index = first.1
  let mut previous = fan.points[index]
  for step in 0..<96 {
    let next = fan.step()
    let point = next.points[index]
    let size = point.length()
    if step > 12 &&
      point.distance(previous) < 1.0e-12 * (if size > 1.0 { size } else { 1.0 }) {
      return point
    }
    let inner = next.corner_fan(index)
    fan = inner.0
    index = inner.1
    previous = point
  }
  refuse("crease corner limit did not converge within its evaluation budget")
}

///|
/// The surface of a cage as it is shown.
pub struct SurfacePreview {
  /// Each triangle has the face of the cage that it belongs to.
  mesh : @mesh.Mesh
  /// Where the points of the cage are on it.
  vertices : Array[@values.Vec3]
  /// Where its edges run.
  boundaries : Array[((Int32, Int32), Array[@values.Vec3])]
}

///|
/// The surface as a mesh of the cage refined `levels` times, its points on the true surface.
pub fn Cage::surface(
  self : Cage,
  levels : Int32,
) -> SurfacePreview raise FormError {
  self.refined_budget(levels)
  let mut smooth = self
  let mut roots = Array::makei(self.faces.length(), i => i)
  let paths = self.edges().map(e => (e, [e.0, e.1]))
  for _ in 0..<levels {
    let t = smooth.topology()
    let n = smooth.points.length()
    for i, entry in paths {
      let path = entry.1
      let next = [path[0]]
      for j in 1..<path.length() {
        next.push(n + t.edge(path[j - 1], path[j]).unwrap())
        next.push(path[j])
      }
      paths[i] = (entry.0, next)
    }
    let below = []
    for f, face in smooth.faces {
      for _ in face {
        below.push(roots[f])
      }
    }
    smooth = smooth.step()
    roots = below
  }
  let limit = smooth.limit_vertices()
  let triangles = []
  let tri_face = []
  for f, face in smooth.faces {
    for corner in 1..<(face.length() - 1) {
      triangles.push(
        (
          face[0].reinterpret_as_uint(),
          face[corner].reinterpret_as_uint(),
          face[corner + 1].reinterpret_as_uint(),
        ),
      )
      tri_face.push(roots[f].reinterpret_as_uint())
    }
  }
  {
    mesh: @mesh.Mesh::{
      positions: limit,
      normals: vertex_normals(limit, triangles),
      triangles,
      tri_face,
      edges: [],
      display_only_edges: false,
      seams: [],
      smooth_edges: [],
      sharp_edges: [],
      edge_faces: [],
    },
    vertices: Array::makei(self.points.length(), i => limit[i]),
    boundaries: paths.map(path => (path.0, path.1.map(i => limit[i]))),
  }
}

///|
/// The normal at each point, the larger triangles counting more; up where there is none.
fn vertex_normals(
  points : Array[@values.Vec3],
  triangles : Array[(UInt32, UInt32, UInt32)],
) -> Array[@values.Vec3] {
  let normals = Array::make(points.length(), @values.vec3(0, 0, 0))
  for t in triangles {
    let ids = [
      t.0.reinterpret_as_int(),
      t.1.reinterpret_as_int(),
      t.2.reinterpret_as_int(),
    ]
    let (a, b, c) = (points[ids[0]], points[ids[1]], points[ids[2]])
    let normal = (b - a).cross(c - a)
    for i in ids {
      normals[i] = normals[i] + normal
    }
  }
  normals.map(n => n.normalized().unwrap_or(@values.vec3(0, 0, 1)))
}
