// How deep two bodies are in each other: the farthest any point of either's boundary inside the
// other is from that one's boundary (`penetration` of solidcore's `query/contact.rs`). Found on
// the bodies' trees of triangles, with distances to the exact surfaces.

///|
/// Most places looked at in a row without finding a deeper one.
const MOST_PLACES : Int32 = 1500

///|
/// How many places are followed to deeper ones although deeper are known.
const TRIES : Int32 = 24

///|
/// Most directions of flat faces.
const MOST_NORMALS : Int32 = 64

///|
/// Part of a boundary: a node of the tree, or with corners a triangle or a part of one. No point
/// of it is deeper than `bound`.
priv struct Part {
  node : Int32
  at : Array[@values.Vec3]
  face : Int32
  bound : Double
}

///|
impl Eq for Part with fn equal(self, other) {
  self.bound == other.bound
}

///|
impl Compare for Part with fn compare(self, other) {
  self.bound.compare(other.bound)
}

///|
/// Between which numbers a body is along a direction.
priv struct Slab {
  normal : @values.Vec3
  lo : Double
  hi : Double
}

///|
/// No ball inside the body is larger than what the slabs around it leave at any of the points.
fn deepest(slabs : Array[Slab], points : Array[@values.Vec3]) -> Double {
  let mut bound = 1.0 / 0.0
  for s in slabs {
    let mut lo = dot(points[0], s.normal)
    let mut hi = lo
    for p in points {
      let at = dot(p, s.normal)
      lo = least(lo, at)
      hi = most(hi, at)
    }
    bound = least(bound, least(s.hi - lo, hi - s.lo))
    bound = least(bound, (s.hi - s.lo) * 0.5)
  }
  bound
}

///|
/// The body along each direction, widened by how far its mesh may be inside it.
fn Solid::slabs(self : Solid, normals : Array[@values.Vec3]) -> Array[Slab] {
  let wide = if self.brep.faces.all(f => face_shape(f.surface) is Flat(..)) {
    0.0
  } else {
    self.chord
  }
  normals.map(normal => {
    let mut lo = 1.0 / 0.0
    let mut hi = -lo
    for p in self.mesh.positions {
      let at = dot(p, normal)
      lo = least(lo, at)
      hi = most(hi, at)
    }
    { normal, lo: lo - wide, hi: hi + wide, }
  })
}

///|
/// The directions the flat faces of two bodies look in, and the axes, each with its opposite once.
fn directions(a : Solid, b : Solid) -> Array[@values.Vec3] {
  let out = [
    @values.vec3(1.0, 0.0, 0.0),
    @values.vec3(0.0, 1.0, 0.0),
    @values.vec3(0.0, 0.0, 1.0),
  ]
  for body in [a, b] {
    for face in body.brep.faces {
      if out.length() < MOST_NORMALS &&
        face_shape(face.surface) is Flat(normal~, ..) &&
        out.all(n => dot(n, normal).abs() < 1.0 - 1.0e-12) {
        out.push(normal)
      }
    }
  }
  out
}

///|
/// A face to measure from.
priv struct Wall {
  shape : Shape
  /// The box round its mesh.
  box : Piece
  /// The edges round it, each with its mesh; none round a whole ball or ring.
  rims : Array[(Shape, Array[Piece])]
}

///|
/// The faces of the body.
fn Solid::walls(self : Solid) -> Array[Wall] {
  let brep = self.brep
  let far = 1.0 / 0.0
  let lo = Array::make(brep.faces.length(), @values.vec3(far, far, far))
  let hi = Array::make(brep.faces.length(), @values.vec3(-far, -far, -far))
  for t, face in self.mesh.face_of_triangle {
    let box = self.pieces[t]
    let (l, h) = (lo[face], hi[face])
    lo[face] = @values.vec3(
      least(l.x, box.lo.x),
      least(l.y, box.lo.y),
      least(l.z, box.lo.z),
    )
    hi[face] = @values.vec3(
      most(h.x, box.hi.x),
      most(h.y, box.hi.y),
      most(h.z, box.hi.z),
    )
  }
  let walls = brep.faces.mapi((i, f) => Wall::{
    shape: face_shape(f.surface),
    box: Piece::of([lo[i], hi[i]]),
    rims: [],
  })
  for e, edge in brep.edges {
    for i in 0..<walls.length() {
      // A seam has the face on both its sides.
      if edge.uses.filter(used => used.face == i).length() == 1 {
        walls[i].rims.push(
          (
            edge_shape(brep, e, self.mesh.edges[e]),
            line_pieces(self.mesh.edges[e]),
          ),
        )
      }
    }
  }
  walls
}

///|
/// The point of a face's mesh nearest to `p`, nearer than the root of `reach`, and the square of
/// how far it is.
fn Solid::on_mesh(
  self : Solid,
  face : Int32,
  p : @values.Vec3,
  reach : Double,
) -> (Double, @values.Vec3)? {
  let point = Piece::of([p, p])
  let mut reach = reach
  let mut found = None
  let todo = [(0, apart(point, self.nodes[0].box))]
  while todo.pop() is Some((n, far)) {
    if far >= reach {
      continue
    }
    let node = self.nodes[n]
    if node.count == 0 {
      let a = (node.first, apart(point, self.nodes[node.first].box))
      let b = (node.first + 1, apart(point, self.nodes[node.first + 1].box))
      if a.1 <= b.1 {
        todo.push(b)
        todo.push(a)
      } else {
        todo.push(a)
        todo.push(b)
      }
      continue
    }
    for k in node.first..<(node.first + node.count) {
      let t = self.order[k]
      if self.mesh.face_of_triangle[t] == face &&
        apart(point, self.pieces[t]) < reach {
        let pair = pieces(point, self.pieces[t])
        if pair.d < reach {
          reach = pair.d
          found = Some((pair.d, pair.q))
        }
      }
    }
  }
  found
}

///|
/// How far the point is from a face, and the point there, where that is less than `best`: on its
/// surface, else on its rim. As the mesh has it on a spline.
fn Solid::from_wall(
  self : Solid,
  face : Int32,
  wall : Wall,
  p : @values.Vec3,
  best : Double,
) -> (Double, @values.Vec3)? {
  // On the axis of a round face every way out is as good.
  let q = match wall.shape {
    Free => None
    shape => {
      let aside = self.size * 1.0e-13
      match shape.nearest(p) {
        None => shape.nearest(p + @values.vec3(aside, aside * 0.7, aside * 0.4))
        found => found
      }
    }
  }
  guard q is Some(q) else {
    return self
      .on_mesh(face, p, best * best)
      .map(found => (found.0.sqrt(), found.1))
  }
  let d = length(p - q)
  if d >= best {
    // Nor is any other point of the surface nearer.
    return None
  }
  if wall.rims.is_empty() {
    return Some((d, q))
  }
  let near = 4.0 * self.chord
  if self.on_mesh(face, q, near * near) is Some((_, on)) &&
    wall.rims.iter().all(rim => off(on, rim.1) > 1.0e-9 * self.size) {
    return Some((d, q))
  }
  let mut found = None
  let mut best = best
  for rim in wall.rims {
    let q = match rim.0.nearest(p) {
      Some(q) => q
      None => meshes([Piece::of([p, p])], rim.1).q
    }
    let d = length(p - q)
    if d < best {
      best = d
      found = Some((d, q))
    }
  }
  found
}

///|
/// How far the point is from the boundary, and the point there.
fn Solid::from_boundary(
  self : Solid,
  walls : Array[Wall],
  p : @values.Vec3,
) -> (Double, @values.Vec3) {
  let point = Piece::of([p, p])
  // Those whose boxes are nearest first; a face may stand out of its mesh's box a little.
  let order = walls.mapi((i, wall) => (apart(point, wall.box).sqrt(), i))
  order.sort()
  let mut best = (1.0 / 0.0, p)
  for one in order {
    if one.0 - self.chord >= best.0 {
      break
    }
    if self.from_wall(one.1, walls[one.1], p, best.0) is Some(found) {
      best = found
    }
  }
  best
}

///|
/// A triangle near the middle of a node's box.
fn Solid::middle(self : Solid, node : Int32) -> Int32 {
  let { lo, hi, .. } = self.nodes[node].box
  let middle = (lo + hi).scale(0.5)
  let point = Piece::of([middle, middle])
  let mut n = node
  while self.nodes[n].count == 0 {
    let first = self.nodes[n].first
    n = if apart(point, self.nodes[first].box) <=
      apart(point, self.nodes[first + 1].box) {
      first
    } else {
      first + 1
    }
  }
  self.order[self.nodes[n].first]
}

///|
/// The deepest a point of this body's boundary is inside `target`, where that is more than
/// `over`; else `over`. And whether the search came to its end.
fn Solid::deepest_in(
  self : Solid,
  target : Solid,
  own : Array[Wall],
  walls : Array[Wall],
  normals : Array[@values.Vec3],
  width : Double,
  over : Double,
) -> (Double, Bool) {
  let slabs = target.slabs(normals)
  let mut best = over
  let parts : @priority_queue.PriorityQueue[Part] = @priority_queue.PriorityQueue([],
  )
  let add = (part : Part, points) => {
    let bound = least(part.bound, deepest(slabs, points))
    if bound > best + width {
      parts.push({ ..part, bound, })
    }
  }
  let add_node = (n : Int32, bound) => {
    let { lo, hi, .. } = self.nodes[n].box
    let points = Array::makei(8, i => {
      @values.vec3(
        if (i & 1) == 0 {
          lo.x
        } else {
          hi.x
        },
        if (i & 2) == 0 {
          lo.y
        } else {
          hi.y
        },
        if (i & 4) == 0 {
          lo.z
        } else {
          hi.z
        },
      )
    })
    add({ node: n, at: [], face: -1, bound, }, points)
  }
  // How deep the point is, below 0 outside; as far as that matters within `radius` of it.
  let depth = (p : @values.Vec3, radius : Double) => {
    let (d, _) = target.from_boundary(walls, p)
    if d + radius <= best {
      d
    } else if target.has(p) {
      d
    } else {
      -d
    }
  }
  let own_face = (face : Int32, q) => {
    let near = 4.0 * self.chord
    let rims = own[face].rims
    rims.is_empty() ||
    (
      self.on_mesh(face, q, near * near) is Some((_, on)) &&
      rims.iter().all(rim => off(on, rim.1) > 1.0e-9 * self.size)
    )
  }
  // From a point `d` deep along the boundary to deeper ones, away from what is nearest.
  let climb = (p : @values.Vec3, d : Double) => {
    let mut p = p
    let mut d = d
    let mut step = self.size * 0.25
    while step > width * 0.5 {
      let (off, wall) = target.from_boundary(walls, p)
      if off <= 0.0 {
        break
      }
      let (_, next) = self.from_boundary(own, p + (p - wall).scale(step / off))
      let deeper = if length(next - p) > width * 0.01 {
        depth(next, 1.0 / 0.0)
      } else {
        d
      }
      if deeper > d {
        p = next
        d = deeper
      } else {
        step *= 0.5
      }
    }
    d
  }
  add_node(0, 1.0 / 0.0)
  let mut places = 0
  let mut tries = 0
  let mut sure = true
  while parts.pop() is Some(part) {
    if part.bound <= best + width {
      break
    }
    if places >= MOST_PLACES {
      sure = false
      break
    }
    places += 1
    let look = (p : @values.Vec3, radius : Double) => {
      let d = depth(p, radius)
      if d > best + width || (d > 0.0 && tries < TRIES) {
        tries += 1
        let top = climb(p, d)
        if top > best + width {
          places = 0
        }
        best = most(best, top)
      }
      best = most(best, d)
      least(part.bound, d + radius)
    }
    if part.node >= 0 {
      let node = self.nodes[part.node]
      let { lo, hi, .. } = node.box
      // A corner of the mesh near the middle, a point of the boundary.
      let p = self.pieces[self.middle(part.node)].at[0]
      let far = (lo : Double, hi : Double, at : Double) => {
        most(hi - at, at - lo)
      }
      let radius = length(
          @values.vec3(
            far(lo.x, hi.x, p.x),
            far(lo.y, hi.y, p.y),
            far(lo.z, hi.z, p.z),
          ),
        ) +
        self.chord
      let bound = look(p, radius)
      if node.count == 0 {
        add_node(node.first, bound)
        add_node(node.first + 1, bound)
      } else {
        for k in node.first..<(node.first + node.count) {
          let t = self.order[k]
          let at = self.pieces[t].at
          add({ node: -1, at, face: self.mesh.face_of_triangle[t], bound, }, at)
        }
      }
      continue
    }
    let at = part.at
    let shape = own[part.face].shape
    let mut middle = (at[0] + at[1] + at[2]).scale(1.0 / 3.0)
    let flat = shape is Flat(..)
    if !flat && shape.nearest(middle) is Some(q) && own_face(part.face, q) {
      middle = q
    }
    let radius = most(
        length(at[0] - middle),
        most(length(at[1] - middle), length(at[2] - middle)),
      ) +
      (if flat { 0.0 } else { self.chord })
    let bound = look(middle, radius)
    if bound <= best + width {
      continue
    }
    let half = (i : Int32) => (at[i] + at[(i + 1) % 3]).scale(0.5)
    let (a, b, c) = (half(0), half(1), half(2))
    for at in [[at[0], a, c], [a, at[1], b], [c, b, at[2]], [a, b, c]] {
      add({ ..part, at, bound, }, at)
    }
  }
  (best, sure)
}

///|
/// How deep the two bodies are in each other, to an eighth of `tolerance`, where that is more
/// than `over`; else `over`. And whether that is sure: else they may be deeper.
pub fn Solid::depth(
  self : Solid,
  other : Solid,
  tolerance : Double,
  over~ : Double = 0.0,
) -> (Double, Bool) {
  let normals = directions(self, other)
  let width = tolerance * 0.125
  let (own, others) = (self.walls(), other.walls())
  let (one, sure) = self.deepest_in(other, own, others, normals, width, over)
  let (most, too) = other.deepest_in(self, others, own, normals, width, one)
  if sure || most <= one {
    return (most, sure && too)
  }
  // Less is left to look at with the deeper place known.
  let (most, sure) = self.deepest_in(other, own, others, normals, width, most)
  (most, sure && too)
}
