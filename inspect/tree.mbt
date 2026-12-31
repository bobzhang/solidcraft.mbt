// Ported from crates/geom/src/compare.rs: a tree of boxes over a mesh's triangles, for the point
// of a surface nearest another and for what a line crosses.

///|
/// The most triangles in a leaf.
const LEAF : Int32 = 4

///|
priv struct Box3 {
  lo : @values.Vec3
  hi : @values.Vec3
}

///|
let no_box : Box3 = {
  lo: @values.vec3(1.0 / 0.0, 1.0 / 0.0, 1.0 / 0.0),
  hi: @values.vec3(-1.0 / 0.0, -1.0 / 0.0, -1.0 / 0.0),
}

///|
fn Box3::join(self : Box3, lo : @values.Vec3, hi : @values.Vec3) -> Box3 {
  let less = (a : Double, b : Double) => if a < b { a } else { b }
  let more = (a : Double, b : Double) => if a > b { a } else { b }
  {
    lo: @values.vec3(
      less(self.lo.x, lo.x),
      less(self.lo.y, lo.y),
      less(self.lo.z, lo.z),
    ),
    hi: @values.vec3(
      more(self.hi.x, hi.x),
      more(self.hi.y, hi.y),
      more(self.hi.z, hi.z),
    ),
  }
}

///|
fn Box3::grown(self : Box3, by : Double) -> Box3 {
  let d = @values.vec3(by, by, by)
  { lo: self.lo - d, hi: self.hi + d, }
}

///|
/// The square of how far the point is from the box, nought inside it.
fn Box3::away(self : Box3, p : @values.Vec3) -> Double {
  let past = (lo : Double, hi : Double, x : Double) => {
    if x < lo {
      lo - x
    } else if x > hi {
      x - hi
    } else {
      0.0
    }
  }
  let x = past(self.lo.x, self.hi.x, p.x)
  let y = past(self.lo.y, self.hi.y, p.y)
  let z = past(self.lo.z, self.hi.z, p.z)
  x * x + y * y + z * z
}

///|
/// Whether the boxes share a place, seen along the axis `but` when that is 0, 1 or 2.
fn Box3::meets(self : Box3, other : Box3, but : Int32) -> Bool {
  for k in 0..<3 {
    if k != but &&
      !(part(self.lo, k) <= part(other.hi, k) &&
      part(other.lo, k) <= part(self.hi, k)) {
      return false
    }
  }
  true
}

///|
/// The coordinate along x, y or z.
fn part(p : @values.Vec3, k : Int32) -> Double {
  match k {
    0 => p.x
    1 => p.y
    _ => p.z
  }
}

///|
/// The point with `along` on the axis `k`, and `u` and `v` on the next two in turn.
fn from_parts(
  k : Int32,
  u : Double,
  v : Double,
  along : Double,
) -> @values.Vec3 {
  match k {
    0 => @values.vec3(along, u, v)
    1 => @values.vec3(v, along, u)
    _ => @values.vec3(u, v, along)
  }
}

///|
priv struct Tri {
  a : @values.Vec3
  b : @values.Vec3
  c : @values.Vec3
}

///|
fn Tri::box(self : Tri) -> Box3 {
  no_box.join(self.a, self.a).join(self.b, self.b).join(self.c, self.c)
}

///|
/// The point of the triangle nearest `p` (Ericson, Real-Time Collision Detection, 5.1.5).
fn Tri::closest(self : Tri, p : @values.Vec3) -> @values.Vec3 {
  let { a, b, c, } = self
  let ab = b - a
  let ac = c - a
  let ap = p - a
  let d1 = ab.dot(ap)
  let d2 = ac.dot(ap)
  if d1 <= 0.0 && d2 <= 0.0 {
    return a
  }
  let bp = p - b
  let d3 = ab.dot(bp)
  let d4 = ac.dot(bp)
  if d3 >= 0.0 && d4 <= d3 {
    return b
  }
  let along = (from : @values.Vec3, way : @values.Vec3, n : Double, d : Double) => {
    if d > 0.0 {
      from + way.scale(n / d)
    } else {
      from
    }
  }
  let vc = d1 * d4 - d3 * d2
  if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 {
    return along(a, ab, d1, d1 - d3)
  }
  let cp = p - c
  let d5 = ab.dot(cp)
  let d6 = ac.dot(cp)
  if d6 >= 0.0 && d5 <= d6 {
    return c
  }
  let vb = d5 * d2 - d1 * d6
  if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 {
    return along(a, ac, d2, d2 - d6)
  }
  let va = d3 * d6 - d5 * d4
  if va <= 0.0 && d4 - d3 >= 0.0 && d5 - d6 >= 0.0 {
    return along(b, c - b, d4 - d3, d4 - d3 + (d5 - d6))
  }
  let all = va + vb + vc
  if all.abs() < 1.0e-300 {
    return a
  }
  a + ab.scale(vb / all) + ac.scale(vc / all)
}

///|
/// Where the line along the axis `k` through (`u`, `v`) of the next two axes crosses the
/// triangle, its outline included. Two triangles get exactly opposite numbers on the edge they
/// share (Woop, Benthin and Wald, JCGT 2013), so a line never slips between them.
fn Tri::crossed(self : Tri, k : Int32, u : Double, v : Double) -> Double? {
  let ku = (k + 1) % 3
  let kv = (k + 2) % 3
  let ax = part(self.a, ku) - u
  let ay = part(self.a, kv) - v
  let bx = part(self.b, ku) - u
  let by = part(self.b, kv) - v
  let cx = part(self.c, ku) - u
  let cy = part(self.c, kv) - v
  let p = cx * by - cy * bx
  let q = ax * cy - ay * cx
  let r = bx * ay - by * ax
  if (p < 0.0 || q < 0.0 || r < 0.0) && (p > 0.0 || q > 0.0 || r > 0.0) {
    return None
  }
  let sum = p + q + r
  if sum == 0.0 {
    return None
  }
  let along = (p * part(self.a, k) + q * part(self.b, k) + r * part(self.c, k)) /
    sum
  if along.is_finite() {
    Some(along)
  } else {
    None
  }
}

///|
/// 1 where a line along the axis enters the body through the triangle, -1 where it leaves, 0
/// for one that lies along the axis.
fn Tri::way(self : Tri, k : Int32) -> Int32 {
  let n = part((self.b - self.a).cross(self.c - self.a), k)
  if n < 0.0 {
    1
  } else if n > 0.0 {
    -1
  } else {
    0
  }
}

///|
priv struct Branch {
  box : Box3
  /// The triangles from `a` up to `b` of a leaf, or the two branches it has.
  a : Int32
  b : Int32
  leaf : Bool
}

///|
priv struct Tree {
  tris : Array[Tri]
  /// The face each triangle is of.
  faces : Array[Int32]
  branches : Array[Branch]
}

///|
fn Tree::of(mesh : @tess.BodyMesh) -> Tree {
  let (own, faces) = triangles(mesh)
  let middles = own.map(t => (t.a + t.b + t.c).scale(1.0 / 3.0))
  let order = Array::makei(own.length(), i => i)
  let empty : Branch = { box: no_box, a: 0, b: 0, leaf: true, }
  let branches = [empty]
  let work = [(0, 0, own.length())]
  while work.pop() is Some((at, lo, hi)) {
    let mut box = no_box
    let mut spread = no_box
    for i in lo..<hi {
      let t = own[order[i]].box()
      box = box.join(t.lo, t.hi)
      let m = middles[order[i]]
      spread = spread.join(m, m)
    }
    let size = spread.hi - spread.lo
    let axis = if size.x >= size.y && size.x >= size.z {
      0
    } else if size.y >= size.z {
      1
    } else {
      2
    }
    if hi - lo <= LEAF || !(part(size, axis) > 0.0) {
      branches[at] = { box, a: lo, b: hi, leaf: true, }
      continue
    }
    let range = Array::makei(hi - lo, i => {
      let id = order[lo + i]
      (part(middles[id], axis), id)
    })
    range.sort_by((a, b) => {
      match a.0.compare(b.0) {
        0 => a.1.compare(b.1)
        c => c
      }
    })
    for i, r in range {
      order[lo + i] = r.1
    }
    let half = lo + (hi - lo) / 2
    let next = branches.length()
    branches.push(empty)
    branches.push(empty)
    branches[at] = { box, a: next, b: next + 1, leaf: false, }
    work.push((next, lo, half))
    work.push((next + 1, half, hi))
  }
  { tris: order.map(i => own[i]), faces: order.map(i => faces[i]), branches, }
}

///|
/// The mesh's triangles and their faces, but for any with a corner that isn't a place.
fn triangles(mesh : @tess.BodyMesh) -> (Array[Tri], Array[Int32]) {
  let out = []
  let faces = []
  for i, t in mesh.triangles {
    let a = mesh.positions[t.0]
    let b = mesh.positions[t.1]
    let c = mesh.positions[t.2]
    if a.is_finite() && b.is_finite() && c.is_finite() {
      out.push({ a, b, c, })
      faces.push(mesh.face_of_triangle[i])
    }
  }
  (out, faces)
}

///|
/// How far `p` is from the surface, or `most` when it is further. `stack` is room to work in.
fn Tree::distance(
  self : Tree,
  p : @values.Vec3,
  most : Double,
  stack : Array[Int32],
) -> Double {
  let mut best = most * most
  stack.clear()
  stack.push(0)
  while stack.pop() is Some(at) {
    let node = self.branches[at]
    if node.box.away(p) >= best {
      continue
    }
    if node.leaf {
      for i in node.a..<node.b {
        let d = self.tris[i].closest(p) - p
        let d = d.dot(d)
        if d < best {
          best = d
        }
      }
      continue
    }
    // The nearer branch first.
    let a = self.branches[node.a].box.away(p)
    let b = self.branches[node.b].box.away(p)
    if a <= b {
      if b < best {
        stack.push(node.b)
      }
      if a < best {
        stack.push(node.a)
      }
    } else {
      if a < best {
        stack.push(node.a)
      }
      if b < best {
        stack.push(node.b)
      }
    }
  }
  best.sqrt()
}

///|
/// The faces whose triangles come within `slack` of the nearest to `p`, in order: how far each is
/// and its point nearest `p`.
fn Tree::near(
  self : Tree,
  p : @values.Vec3,
  slack : Double,
) -> Array[(Int32, Double, @values.Vec3)] {
  let stack = []
  let most = self.distance(p, 1.0 / 0.0, stack) + slack
  let found : Map[Int32, (Double, @values.Vec3)] = Map([])
  stack.clear()
  stack.push(0)
  while stack.pop() is Some(at) {
    let node = self.branches[at]
    if node.box.away(p).sqrt() > most {
      continue
    }
    if !node.leaf {
      stack.push(node.b)
      stack.push(node.a)
      continue
    }
    for i in node.a..<node.b {
      let q = self.tris[i].closest(p)
      let d = (q - p).len()
      if d <= most &&
        !(found.get(self.faces[i]) is Some((old, _)) && old <= d) {
        found[self.faces[i]] = (d, q)
      }
    }
  }
  let out = []
  for f, place in found {
    out.push((f, place.0, place.1))
  }
  out.sort_by((a, b) => a.0.compare(b.0))
  out
}

///|
/// The triangles a line along `axis` through the box can cross.
fn Tree::column(self : Tree, box : Box3, axis : Int32) -> Array[Tri] {
  let out = []
  let stack = [0]
  while stack.pop() is Some(at) {
    let node = self.branches[at]
    if !node.box.meets(box, axis) {
      continue
    }
    if node.leaf {
      for i in node.a..<node.b {
        if self.tris[i].box().meets(box, axis) {
          out.push(self.tris[i])
        }
      }
    } else {
      stack.push(node.a)
      stack.push(node.b)
    }
  }
  out
}

///|
/// Where the line from `o` along `d` is in the box grown by `reach`, ahead of `o` only.
fn Box3::along(
  self : Box3,
  o : @values.Vec3,
  d : @values.Vec3,
  reach : Double,
) -> (Double, Double)? {
  let mut from = 0.0
  let mut to = 1.0 / 0.0
  for k in 0..<3 {
    let (at, way) = (part(o, k), part(d, k))
    let (lo, hi) = (part(self.lo, k) - reach, part(self.hi, k) + reach)
    if way.abs() < 1.0e-14 {
      if at < lo || at > hi {
        return None
      }
      continue
    }
    let (a, b) = ((lo - at) / way, (hi - at) / way)
    from = from.fmax(a.fmin(b))
    to = to.fmin(a.fmax(b))
  }
  if from <= to {
    Some((from, to))
  } else {
    None
  }
}

///|
/// The triangles whose boxes, grown by `reach`, the line from `o` along `d` runs through, with
/// the stretch of it in the box.
fn Tree::ahead(
  self : Tree,
  o : @values.Vec3,
  d : @values.Vec3,
  reach : Double,
) -> Array[(Int32, (Double, Double))] {
  let out = []
  let stack = [0]
  while stack.pop() is Some(at) {
    let node = self.branches[at]
    if node.box.along(o, d, reach) is None {
      continue
    }
    if node.leaf {
      for i in node.a..<node.b {
        if self.tris[i].box().along(o, d, reach) is Some(span) {
          out.push((i, span))
        }
      }
    } else {
      stack.push(node.a)
      stack.push(node.b)
    }
  }
  out
}

///|
/// Whether the closed surface holds the point: by a line through it, another when that one runs
/// through a gap.
fn Tree::holds(self : Tree, p : @values.Vec3) -> Bool {
  for k in [2, 0, 1] {
    let u = part(p, (k + 1) % 3)
    let v = part(p, (k + 2) % 3)
    let hits = []
    for t in self.column({ lo: p, hi: p, }, k) {
      let way = t.way(k)
      if way != 0 && t.crossed(k, u, v) is Some(at) {
        hits.push((at, way))
      }
    }
    let mut before = 0
    let mut all = 0
    for hit in crossings(hits) {
      all += hit.1
      if hit.0 < part(p, k) {
        before += hit.1
      }
    }
    if all == 0 {
      return before > 0
    }
  }
  false
}

///|
/// The crossings in order, one where a line runs through an edge or corner that several
/// triangles share.
fn crossings(hits : Array[(Double, Int32)]) -> Array[(Double, Int32)] {
  hits.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      c => c
    }
  })
  let out : Array[(Double, Int32)] = []
  for hit in hits {
    let same = out.last() is Some(last) &&
      last.1 == hit.1 &&
      hit.0 - last.0 <= 1.0e-9 * (1.0 + hit.0.abs())
    if !same {
      out.push(hit)
    }
  }
  out
}
