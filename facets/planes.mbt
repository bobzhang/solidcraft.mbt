// Ported from solidcore-meshfit's mesh_reconstruction/faceted.rs: the flat faces of a closed mesh.

///|
/// How far a corner may be from the plane of a face, in mm.
const COPLANAR : Double = 1.0e-7

///|
/// The triangles that lie together in a plane and hang together by their edges.
priv struct Flats {
  /// The face each triangle belongs to.
  of : Array[Int32]
  normals : Array[Vec3]
}

///|
fn Mesh::flats(
  self : Mesh,
  edges : Map[Int64, Array[Int32]],
) -> Flats raise Refused {
  let of = Array::make(self.triangles.length(), -1)
  let normals = []
  for seed in 0..<self.triangles.length() {
    guard of[seed] < 0 else { continue }
    guard unit(self.cross(self.triangles[seed])) is Some(n) else {
      raise Refused("the mesh has a triangle without area")
    }
    let level = n.dot(self.points[self.triangles[seed].0])
    let face = normals.length()
    normals.push(n)
    of[seed] = face
    let stack = [seed]
    while stack.pop() is Some(i) {
      for s in sides(self.triangles[i]) {
        for j in edges.get_or_default(edge(s.0, s.1), []) {
          guard of[j] < 0 else { continue }
          let t = self.triangles[j]
          let on = (v : Int32) => {
            (n.dot(self.points[v]) - level).abs() <= COPLANAR
          }
          // One that faces the other way is the far side of a fold.
          if on(t.0) && on(t.1) && on(t.2) && self.cross(t).dot(n) > 0.0 {
            of[j] = face
            stack.push(j)
          }
        }
      }
    }
  }
  let flats = { of, normals, }
  self.split_pinched(flats)
  flats
}

///|
/// Splits the faces whose boundary comes back to a corner, since the loops of a face mustn't meet:
/// from the two triangles that leave the corner, each takes what is nearer to it.
fn Mesh::split_pinched(self : Mesh, flats : Flats) -> Unit {
  let faces : Array[Array[Int32]] = Array::makei(flats.normals.length(), _ => [])
  for i, face in flats.of {
    faces[face].push(i)
  }
  for number, list in faces {
    guard self.pinch(list) is Some(seeds) else { continue }
    let pending = [(list, Some(seeds))]
    let finished = []
    let mut next = 0
    while next < pending.length() {
      let (part, known) = pending[next]
      next += 1
      let seeds = if known is Some(_) { known } else { self.pinch(part) }
      guard seeds is Some((a, b)) else {
        finished.push(part)
        continue
      }
      let beside = self.neighbours(part)
      let side_of : Map[Int32, Bool] = Map([(a, false), (b, true)])
      let queue = [a, b]
      let mut at = 0
      while at < queue.length() {
        let i = queue[at]
        at += 1
        let side = side_of.get_or_default(i, false)
        for j in beside.get_or_default(i, []) {
          if !side_of.contains(j) {
            side_of[j] = side
            queue.push(j)
          }
        }
      }
      for side in [false, true] {
        let half = part.filter(i => side_of.get_or_default(i, false) == side)
        for piece in together(half, beside) {
          pending.push((piece, None))
        }
      }
    }
    for k in 1..<finished.length() {
      let face = flats.normals.length()
      flats.normals.push(flats.normals[number])
      for i in finished[k] {
        flats.of[i] = face
      }
    }
  }
}

///|
/// The sides of these triangles that have none of them on the other side, in the order of the
/// edges: from and to a corner, and the triangle.
fn Mesh::rim(self : Mesh, list : Array[Int32]) -> Array[(Int32, Int32, Int32)] {
  let once : Map[Int64, (Int32, Int32, Int32)] = Map([])
  for i in list {
    for s in sides(self.triangles[i]) {
      let number = edge(s.0, s.1)
      if once.contains(number) {
        once.remove(number)
      } else {
        once[number] = (s.0, s.1, i)
      }
    }
  }
  let rim = once.values().to_array()
  rim.sort_by_key(s => edge(s.0, s.1))
  rim
}

///|
/// Two triangles that both have a side of the boundary from the same corner on.
fn Mesh::pinch(self : Mesh, list : Array[Int32]) -> (Int32, Int32)? {
  let leaving : Map[Int32, Int32] = Map([])
  for side in self.rim(list) {
    match leaving.get(side.0) {
      Some(other) => if other != side.2 { return Some((other, side.2)) }
      None => leaving[side.0] = side.2
    }
  }
  None
}

///|
/// The triangles beside each of these, among these.
fn Mesh::neighbours(
  self : Mesh,
  list : Array[Int32],
) -> Map[Int32, Array[Int32]] {
  let on : Map[Int64, Array[Int32]] = Map([])
  for i in list {
    for s in sides(self.triangles[i]) {
      add_to(on, edge(s.0, s.1), i)
    }
  }
  let numbers = on.keys().to_array()
  numbers.sort()
  let beside : Map[Int32, Array[Int32]] = Map([])
  let add = (i : Int32, j : Int32) => {
    match beside.get(i) {
      Some(list) => list.push(j)
      None => beside[i] = [j]
    }
  }
  for number in numbers {
    if on.get(number) is Some([i, j]) {
      add(i, j)
      add(j, i)
    }
  }
  beside
}

///|
/// The parts of a list that hang together.
fn together(
  list : Array[Int32],
  beside : Map[Int32, Array[Int32]],
) -> Array[Array[Int32]] {
  let left : Map[Int32, Bool] = Map([])
  for i in list {
    left[i] = true
  }
  let parts = []
  for seed in list {
    guard left.contains(seed) else { continue }
    left.remove(seed)
    let part = [seed]
    let mut at = 0
    while at < part.length() {
      for j in beside.get_or_default(part[at], []) {
        if left.contains(j) {
          left.remove(j)
          part.push(j)
        }
      }
      at += 1
    }
    parts.push(part)
  }
  parts
}

///|
/// The loops of a face by their corners, the outer one first, all with the face on their left seen
/// from outside. `owner` has the triangle on each side, from corner to corner.
fn Mesh::loops(
  self : Mesh,
  rim : Array[(Int32, Int32, Int32)],
  owner : Map[Int64, Int32],
  normal : Vec3,
) -> Array[Array[Int32]] raise Refused {
  let boundary : Map[Int64, Bool] = Map([])
  for side in rim {
    boundary[pair(side.0, side.1)] = true
  }
  let used : Map[Int64, Bool] = Map([])
  let loops = []
  let broken = Refused("the boundary of a flat face doesn't close")
  for side in rim {
    let start = side.0
    guard !used.contains(pair(start, side.1)) else { continue }
    used[pair(start, side.1)] = true
    let mut before = start
    let mut at = side.1
    let chain = [start]
    while at != start {
      chain.push(at)
      guard chain.length() <= rim.length() else { raise broken }
      // Round the corner, from triangle to triangle, to the next side of the boundary.
      let mut turn = (before, at)
      let mut next = -1
      for _ in 0..<self.triangles.length() {
        guard owner.get(pair(turn.0, turn.1)) is Some(t) else { raise broken }
        let (a, b, c) = self.triangles[t]
        let third = a ^ b ^ c ^ turn.0 ^ turn.1
        if boundary.contains(pair(at, third)) {
          next = third
          break
        }
        turn = (third, at)
      }
      guard next >= 0 else { raise broken }
      used[pair(at, next)] = true
      before = at
      at = next
    }
    guard chain.length() >= 3 else { raise broken }
    loops.push(chain)
  }
  let area = (chain : Array[Int32]) => {
    let origin = self.points[chain[0]]
    let mut sum = @values.vec3(0.0, 0.0, 0.0)
    for i in 1..<(chain.length() - 1) {
      sum = sum +
        (self.points[chain[i]] - origin).cross(
          self.points[chain[i + 1]] - origin,
        )
    }
    sum.dot(normal)
  }
  guard loops.search_by(chain => area(chain) > 0.0) is Some(outer) else {
    raise Refused("the boundary of a flat face doesn't enclose it")
  }
  let first = loops[0]
  loops[0] = loops[outer]
  loops[outer] = first
  loops
}
