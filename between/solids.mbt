// The nearest points of two whole bodies: found on their meshes, then on the exact curves and
// surfaces there. New in this port; the original asks its kernel (`body_distance`).

///|
/// Most pieces in a leaf.
const LEAF : Int32 = 4

///|
/// Most pairs of faces the nearest points are looked for on exactly.
pub const MAX_NEAR : Int32 = 256

///|
/// A box, and what is in it: `count` pieces of the order from `first`, or with none the nodes
/// `first` and the next.
priv struct Node {
  box : Piece
  first : Int32
  count : Int32
}

///|
/// A body to measure from, its mesh made once.
struct Solid {
  brep : @brep.Brep
  mesh : @tess.BodyMesh
  pieces : Array[Piece]
  nodes : Array[Node]
  order : Array[Int32]
  items : Map[Int32, Item]
  chord : Double
  size : Double
}

///|
pub fn Solid::of(brep : @brep.Brep) -> Solid raise MeasureError {
  let size = @tess.body_size(brep)
  let chord = most(size * CHORD, 1.0e-9)
  let mesh = display(brep, chord)
  guard !mesh.triangles.is_empty() else {
    raise MeasureError("it has no mesh to measure from")
  }
  let pieces = Array::makei(mesh.triangles.length(), t => triangle(mesh, t))
  let (nodes, order) = tree(pieces)
  { brep, mesh, pieces, nodes, order, items: Map([]), chord, size, }
}

///|
/// How many triangles its mesh has, for what it takes to keep it.
pub fn Solid::weight(self : Solid) -> Int32 {
  self.mesh.triangles.length()
}

///|
/// The body moved without being meshed again: `brep` is it where `to` puts its points.
pub fn Solid::moved(
  self : Solid,
  brep : @brep.Brep,
  to : (@values.Vec3) -> @values.Vec3,
) -> Solid {
  let mesh : @tess.BodyMesh = {
    ..self.mesh,
    positions: self.mesh.positions.map(to),
    // Nothing is measured from them.
    normals: [],
    edges: self.mesh.edges.map(e => e.map(to)),
  }
  let pieces = Array::makei(mesh.triangles.length(), t => triangle(mesh, t))
  let nodes = self.nodes.copy()
  // The parts of a node come after it.
  for n in nodes.length()>..0 {
    let { first, count, .. } = nodes[n]
    let boxes = if count > 0 {
      Array::makei(count, k => pieces[self.order[first + k]])
    } else {
      [nodes[first].box, nodes[first + 1].box]
    }
    nodes[n] = { box: around(boxes), first, count, }
  }
  { ..self, brep, mesh, pieces, nodes, items: Map([]), }
}

///|
/// The box around boxes.
fn around(boxes : Array[Piece]) -> Piece {
  let corners = []
  for box in boxes {
    corners.push(box.lo)
    corners.push(box.hi)
  }
  { ..Piece::of(corners), at: [], }
}

///|
/// Pieces in boxes, halved along the longest side of each.
fn tree(pieces : Array[Piece]) -> (Array[Node], Array[Int32]) {
  let order = Array::makei(pieces.length(), i => i)
  let nodes : Array[Node] = []
  let around = (from : Int32, end : Int32) => {
    around(Array::makei(end - from, k => pieces[order[from + k]]))
  }
  nodes.push({ box: around(0, order.length()), first: 0, count: 0, })
  let todo = [(0, 0, order.length())]
  while todo.pop() is Some((n, from, end)) {
    let box = nodes[n].box
    let count = end - from
    let side = box.hi - box.lo
    if count <= LEAF {
      nodes[n] = { box, first: from, count, }
      continue
    }
    let along = (p : Piece) => {
      if side.x >= side.y && side.x >= side.z {
        p.lo.x + p.hi.x
      } else if side.y >= side.z {
        p.lo.y + p.hi.y
      } else {
        p.lo.z + p.hi.z
      }
    }
    let span = Array::makei(count, k => order[from + k])
    span.sort_by_key(i => along(pieces[i]))
    for k, i in span {
      order[from + k] = i
    }
    let middle = from + count / 2
    let first = nodes.length()
    nodes.push({ box: around(from, middle), first: 0, count: 0, })
    nodes.push({ box: around(middle, end), first: 0, count: 0, })
    nodes[n] = { box, first, count: 0, }
    todo.push((first, from, middle))
    todo.push((first + 1, middle, end))
  }
  (nodes, order)
}

///|
/// Every two pieces of two bodies whose boxes, and the boxes those are in, are within the
/// reach, the square of a distance, asked anew each time; not all that are further apart.
fn Solid::pairs(
  self : Solid,
  other : Solid,
  reach : () -> Double,
  each : (Int32, Int32) -> Unit,
) -> Unit {
  let todo = [(0, 0)]
  while todo.pop() is Some((m, n)) {
    let (a, b) = (self.nodes[m], other.nodes[n])
    if apart(a.box, b.box) > reach() {
      continue
    }
    if a.count > 0 && b.count > 0 {
      for i in a.first..<(a.first + a.count) {
        let i = self.order[i]
        for j in b.first..<(b.first + b.count) {
          let j = other.order[j]
          let (p, q) = (self.pieces[i], other.pieces[j])
          let within = reach()
          if apart(p, q) <= within && !surely_beyond(p, q, within) {
            each(i, j)
          }
        }
      }
      continue
    }
    let extent = (p : Piece) => dot(p.hi - p.lo, p.hi - p.lo)
    let parts = if b.count > 0 ||
      (a.count == 0 && extent(a.box) >= extent(b.box)) {
      [(a.first, n), (a.first + 1, n)]
    } else {
      [(m, b.first), (m, b.first + 1)]
    }
    let far = (p : (Int32, Int32)) => {
      apart(self.nodes[p.0].box, other.nodes[p.1].box)
    }
    // The nearer is looked at first.
    if far(parts[0]) <= far(parts[1]) {
      todo.push(parts[1])
      todo.push(parts[0])
    } else {
      todo.push(parts[0])
      todo.push(parts[1])
    }
  }
}

///|
/// How far the distance of two meshes may be off that of the bodies.
pub fn Solid::slack(self : Solid, other : Solid) -> Double {
  2.0 * (self.chord + other.chord)
}

///|
/// How near the meshes come: 0 where they cross. None for further than `within`. One inside
/// the other is as near as its surface.
pub fn Solid::mesh_gap(self : Solid, other : Solid, within : Double) -> Double? {
  let mut least = within * within
  let mut found = false
  self.pairs(other, () => if found && least <= 0.0 { -1.0 } else { least }, (
    i,
    j,
  ) => {
    let d = pieces(self.pieces[i], other.pieces[j]).d
    if d <= least {
      least = d
      found = true
    }
  })
  if found {
    Some(least.sqrt())
  } else {
    None
  }
}

///|
fn Solid::face(self : Solid, i : Int32) -> Item {
  match self.items.get(i) {
    Some(item) => item
    None => {
      let item = face_item(self.brep, self.mesh, i, self.chord, self.size)
      self.items[i] = item
      item
    }
  }
}

///|
/// Two faces the nearest points of two bodies can be on, and the nearest points of their meshes.
pub struct NearFaces {
  faces : (Int32, Int32)
  distance : Double
  from : @values.Vec3
  to : @values.Vec3
}

///|
/// The faces the nearest points of two bodies can be on, the nearest first by their meshes; at
/// most `MAX_NEAR + 1` of them. None are nearer than `within`: an empty list.
pub fn Solid::near_faces(
  self : Solid,
  other : Solid,
  within : Double,
) -> Array[NearFaces] {
  let slack = self.slack(other)
  guard self.mesh_gap(other, within + slack) is Some(gap) else { return [] }
  let reach = (gap + slack) * (gap + slack)
  let near : Map[(Int32, Int32), Pair] = Map([])
  self.pairs(other, () => reach, (i, j) => {
    let found = pieces(self.pieces[i], other.pieces[j])
    let faces = (self.mesh.face_of_triangle[i], other.mesh.face_of_triangle[j])
    if found.d <= reach && !(near.get(faces) is Some(old) && old.d <= found.d) {
      near[faces] = found
    }
  })
  let near = near.to_array()
  near.sort_by_key(n => n.1.d)
  near.truncate(MAX_NEAR + 1)
  near.map(n => { faces: n.0, distance: n.1.d.sqrt(), from: n.1.p, to: n.1.q, })
}

///|
/// How near two bodies come, for those that don't overlap: the distance, the nearest points
/// and whether they are exact, not from the meshes. None for further than `within`.
pub fn Solid::nearest(
  self : Solid,
  other : Solid,
  within : Double,
) -> (Double, @values.Vec3, @values.Vec3, Bool)? {
  let slack = self.slack(other)
  let near = self.near_faces(other, within)
  let mut best : Pair? = None
  let mut exact = false
  let mut unsettled = 1.0 / 0.0
  for k, n in near {
    if k == MAX_NEAR {
      unsettled = least(unsettled, n.distance)
      break
    }
    let (pair, sure) = settled(
      self.face(n.faces.0),
      other.face(n.faces.1),
      Pair::of(n.from, n.to),
    )
    if !sure {
      unsettled = least(unsettled, pair.d.sqrt())
    }
    if !(best is Some(old) &&
      (old.d < pair.d || (old.d == pair.d && (exact || !sure)))) {
      best = Some(pair)
      exact = sure
    }
  }
  guard best is Some(best) && best.d.sqrt() <= within else { return None }
  let distance = best.d.sqrt()
  // A pair of faces known by their meshes only may be the nearer.
  if unsettled - slack * 0.5 < distance {
    exact = false
  }
  Some((distance, best.p, best.q, exact))
}

///|
/// The box around the mesh; the body is within `slack` of it.
pub fn Solid::box(self : Solid) -> (@values.Vec3, @values.Vec3) {
  let box = self.nodes[0].box
  (box.lo, box.hi)
}

///|
/// The box of the body moved to where `to` puts its points.
pub fn Solid::box_at(
  self : Solid,
  to : (@values.Vec3) -> @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  let used = FixedArray::make(self.mesh.positions.length(), false)
  for t in self.mesh.triangles {
    used[t.0] = true
    used[t.1] = true
    used[t.2] = true
  }
  let first = to(self.mesh.positions[self.mesh.triangles[0].0])
  let lo = [first.x, first.y, first.z]
  let hi = lo.copy()
  for i, p in self.mesh.positions {
    if used[i] {
      let q = to(p)
      for k, x in [q.x, q.y, q.z] {
        lo[k] = least(lo[k], x)
        hi[k] = most(hi[k], x)
      }
    }
  }
  (@values.vec3(lo[0], lo[1], lo[2]), @values.vec3(hi[0], hi[1], hi[2]))
}

///|
/// Whether a body whose mesh doesn't come near this one's, or a piece of it, is inside it.
pub fn Solid::holds(self : Solid, other : Solid) -> Bool {
  for shell in other.starts() {
    if self.has(other.pieces[shell].at[0]) {
      return true
    }
  }
  false
}

///|
/// A piece of the mesh of each shell.
fn Solid::starts(self : Solid) -> Array[Int32] {
  let of_face = Array::make(self.brep.faces.length(), -1)
  for t, f in self.mesh.face_of_triangle {
    if of_face[f] < 0 {
      of_face[f] = t
    }
  }
  let out = []
  for shell in self.brep.shells {
    guard shell is Faces(faces~, ..) else { continue }
    for side in faces {
      if of_face[side.face] is t && t >= 0 {
        out.push(t)
        break
      }
    }
  }
  out
}

///|
/// Whether the point, not near the mesh, is inside it.
pub fn Solid::has(self : Solid, from : @values.Vec3) -> Bool {
  // How often a line from it, along no likely face or edge, comes through the mesh.
  let way = @values.vec3(0.5772156649, 0.3271184419, 0.7518914387)
  let comes_to = (box : Piece) => {
    // Where the line is between the two sides of the box, in each direction.
    let x = ((box.lo.x - from.x) / way.x, (box.hi.x - from.x) / way.x)
    let y = ((box.lo.y - from.y) / way.y, (box.hi.y - from.y) / way.y)
    let z = ((box.lo.z - from.z) / way.z, (box.hi.z - from.z) / way.z)
    let end = least(least(x.1, y.1), z.1)
    let slack = 1.0e-9 * (1.0 + self.size + end.abs())
    end + slack >= most(most(most(x.0, y.0), z.0), 0.0)
  }
  let mut inside = false
  let todo = [0]
  while todo.pop() is Some(n) {
    let node = self.nodes[n]
    if !comes_to(node.box) {
      continue
    }
    if node.count == 0 {
      todo.push(node.first)
      todo.push(node.first + 1)
      continue
    }
    for k in node.first..<(node.first + node.count) {
      let at = self.pieces[self.order[k]].at
      let (e, f) = (at[1] - at[0], at[2] - at[0])
      let h = cross(way, f)
      let det = dot(e, h)
      if det == 0.0 {
        continue
      }
      let s = from - at[0]
      let u = dot(s, h) / det
      let k = cross(s, e)
      let v = dot(way, k) / det
      if u >= 0.0 && v >= 0.0 && u + v <= 1.0 && dot(f, k) / det > 0.0 {
        inside = !inside
      }
    }
  }
  inside
}
