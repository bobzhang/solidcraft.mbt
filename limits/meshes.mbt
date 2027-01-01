// How near two meshes come (`mesh_gap` of `crates/engine/src/cmd/contact_sweep.rs`) and the
// tree of boxes it looks through (`crates/geom/src/bvh.rs`).

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, normalized}

///|
fn fmin(a : Double, b : Double) -> Double {
  if b < a || a.is_nan() {
    b
  } else {
    a
  }
}

///|
fn fmax(a : Double, b : Double) -> Double {
  if b > a || a.is_nan() {
    b
  } else {
    a
  }
}

///|
priv struct Triangle {
  a : @values.Vec3
  b : @values.Vec3
  c : @values.Vec3
}

///|
fn Triangle::corner(self : Triangle, i : Int32) -> @values.Vec3 {
  match i {
    0 => self.a
    1 => self.b
    _ => self.c
  }
}

///|
fn Triangle::box(self : Triangle) -> @geom.Aabb3 {
  @geom.Aabb3::from_iter([self.a, self.b, self.c].iter())
}

///|
/// Most boxes in a leaf.
const LEAF = 4

///|
priv struct Node {
  bounds : @geom.Aabb3
  /// A leaf: the first of its `count` items in `order`. Otherwise its children are `first` and
  /// the next.
  first : Int32
  count : Int32
}

///|
priv struct Tree {
  nodes : Array[Node]
  order : Array[Int32]
}

///|
fn Tree::new(boxes : Array[@geom.Aabb3]) -> Tree {
  let mut order : Array[Int32] = Array::makei(boxes.length(), i => i)
  order = order.filter(i => {
    let b = boxes[i]
    !b.is_empty() && b.min.is_finite() && b.max.is_finite()
  })
  let none = @geom.Aabb3::from_iter(Iter::empty())
  let nodes : Array[Node] = []
  if order.is_empty() {
    return { nodes, order, }
  }
  nodes.push({ bounds: none, first: 0, count: 0, })
  let todo : Array[(Int32, Int32, Int32)] = [(0, 0, order.length())]
  while todo.pop() is Some((n, start, end)) {
    let mut bounds = none
    let mut centres = none
    for k in start..<end {
      let b = boxes[order[k]]
      bounds = bounds.union(b)
      centres = centres.add(b.center())
    }
    let size = centres.size()
    let (along, extent) : ((@values.Vec3) -> Double, Double) = if size.x >=
      size.y &&
      size.x >= size.z {
      (p => p.x, size.x)
    } else if size.y >= size.z {
      (p => p.y, size.y)
    } else {
      (p => p.z, size.z)
    }
    let count = end - start
    if count <= LEAF || !(extent > 0.0) {
      nodes[n] = { bounds, first: start, count, }
      continue
    }
    let span = Array::makei(count, k => order[start + k])
    span.sort_by((a, b) => {
      along(boxes[a].center()).compare(along(boxes[b].center()))
    })
    for k, i in span {
      order[start + k] = i
    }
    let mid = count / 2
    let left = nodes.length()
    nodes.push({ bounds: none, first: 0, count: 0, })
    nodes.push({ bounds: none, first: 0, count: 0, })
    nodes[n] = { bounds, first: left, count: 0, }
    todo.push((left, start, start + mid))
    todo.push((left + 1, start + mid, end))
  }
  { nodes, order, }
}

///|
/// Every item under the boxes `into` lets through.
fn Tree::visit(
  self : Tree,
  into : (@geom.Aabb3) -> Bool,
  item : (Int32) -> Unit,
) -> Unit {
  if self.nodes.is_empty() {
    return
  }
  let todo : Array[Int32] = [0]
  while todo.pop() is Some(n) {
    let node = self.nodes[n]
    if !into(node.bounds) {
      continue
    }
    if node.count == 0 {
      todo.push(node.first + 1)
      todo.push(node.first)
    } else {
      for k in node.first..<(node.first + node.count) {
        item(self.order[k])
      }
    }
  }
}

///|
/// A mesh where it stands.
priv struct PlacedMesh {
  triangles : Array[Triangle]
  bounds : @geom.Aabb3
  mut tree : Tree?
}

///|
fn PlacedMesh::boxes(self : PlacedMesh, work : Work) -> Tree {
  match self.tree {
    Some(tree) => tree
    None => {
      work.add(self.triangles.length())
      let tree = Tree::new(self.triangles.map(t => t.box()))
      self.tree = Some(tree)
      tree
    }
  }
}

///|
/// What a search has looked at so far.
priv struct Work {
  mut spent : Double
}

///|
fn Work::add(self : Work, n : Int32) -> Unit {
  self.spent += n.to_double()
}

///|
/// How near two meshes come and where, when within `limit`: 0 where they cross, and where one
/// lies inside the other if both are `closed`.
fn mesh_gap(
  a : PlacedMesh,
  b : PlacedMesh,
  limit : Double,
  work : Work,
  closed~ : Bool = true,
) -> (Double, @values.Vec3, @values.Vec3)? {
  let mut best : (Double, @values.Vec3, @values.Vec3)? = None
  let mut bound = limit
  if !@values.is_finite(bound) {
    let near = (list : Array[Triangle], to : @values.Vec3) => {
      let mut found : (Double, @values.Vec3)? = None
      for t in list {
        let d = (t.a - to).len()
        if !(found is Some((least, _)) && least <= d) {
          found = Some((d, t.a))
        }
      }
      found
    }
    if near(a.triangles, b.bounds.center()) is Some((_, pa)) &&
      near(b.triangles, pa) is Some((_, pb)) {
      bound = (pa - pb).len()
      best = Some((bound, pa, pb))
    }
  }
  let tree = b.boxes(work)
  for ta in a.triangles {
    let box = ta.box()
    if box.distance_to_box(b.bounds) > bound {
      continue
    }
    tree.visit(
      node => {
        work.add(1)
        node.distance_to_box(box) <= bound
      },
      j => {
        work.add(8)
        let (d, pa, pb) = ta.nearest(b.triangles[j])
        if d <= bound && !(best is Some((least, _, _)) && least <= d) {
          bound = d
          best = Some((d, pa, pb))
        }
      },
    )
    if bound <= 0.0 {
      return best
    }
  }
  if closed && a.bounds.meets(b.bounds) {
    work.add(a.triangles.length() + b.triangles.length())
    for pair in [(a, b), (b, a)] {
      if pair.0.triangles.get(0) is Some(t) && inside(t.a, pair.1.triangles) {
        return Some((0.0, t.a, t.a))
      }
    }
  }
  if best is Some((d, _, _)) && d <= limit {
    best
  } else {
    None
  }
}

///|
/// How near two triangles come and where: 0 where they cross (`tri_distance`).
fn Triangle::nearest(
  self : Triangle,
  other : Triangle,
) -> (Double, @values.Vec3, @values.Vec3) {
  for pair in [(self, other), (other, self)] {
    for i in 0..<3 {
      if pair.1.hit(pair.0.corner(i), pair.0.corner((i + 1) % 3)) is Some(p) {
        return (0.0, p, p)
      }
    }
  }
  let mut best = (@double.infinity, self.a, other.a)
  let keep = (p : @values.Vec3, q : @values.Vec3) => {
    let d = (p - q).len()
    if d < best.0 {
      best = (d, p, q)
    }
  }
  for i in 0..<3 {
    let p = self.corner(i)
    keep(p, other.closest(p))
  }
  for i in 0..<3 {
    let q = other.corner(i)
    keep(self.closest(q), q)
  }
  for i in 0..<3 {
    for j in 0..<3 {
      let (p, q) = segments_nearest(
        self.corner(i),
        self.corner((i + 1) % 3),
        other.corner(j),
        other.corner((j + 1) % 3),
      )
      keep(p, q)
    }
  }
  best
}

///|
/// Where the segment from `p` to `q` hits the triangle (`segment_hits_triangle`).
fn Triangle::hit(
  self : Triangle,
  p : @values.Vec3,
  q : @values.Vec3,
) -> @values.Vec3? {
  let d = q - p
  let (e1, e2) = (self.b - self.a, self.c - self.a)
  let h = d.cross(e2)
  let det = e1.dot(h)
  let least = 1.0e-300
  if det.abs() <
    1.0e-12 *
    fmax(e1.len(), least) *
    fmax(e2.len(), least) *
    fmax(d.len(), least) {
    return None
  }
  let f = 1.0 / det
  let s = p - self.a
  let u = f * s.dot(h)
  if !(u >= 0.0 && u <= 1.0) {
    return None
  }
  let k = s.cross(e1)
  let v = f * d.dot(k)
  if v < 0.0 || u + v > 1.0 {
    return None
  }
  let along = f * e2.dot(k)
  if along >= 0.0 && along <= 1.0 {
    Some(p + d.scale(along))
  } else {
    None
  }
}

///|
/// The point of the triangle nearest `p` (`closest` of `motion.rs`).
fn Triangle::closest(self : Triangle, p : @values.Vec3) -> @values.Vec3 {
  let (a, b, c) = (self.a, self.b, self.c)
  let (ab, ac, ap) = (b - a, c - a, p - a)
  let (d1, d2) = (ab.dot(ap), ac.dot(ap))
  if d1 <= 0.0 && d2 <= 0.0 {
    return a
  }
  let bp = p - b
  let (d3, d4) = (ab.dot(bp), ac.dot(bp))
  if d3 >= 0.0 && d4 <= d3 {
    return b
  }
  let vc = d1 * d4 - d3 * d2
  if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 {
    return a + ab.scale(d1 / (d1 - d3))
  }
  let cp = p - c
  let (d5, d6) = (ab.dot(cp), ac.dot(cp))
  if d6 >= 0.0 && d5 <= d6 {
    return c
  }
  let vb = d5 * d2 - d1 * d6
  if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 {
    return a + ac.scale(d2 / (d2 - d6))
  }
  let va = d3 * d6 - d5 * d4
  if va <= 0.0 && d4 - d3 >= 0.0 && d5 - d6 >= 0.0 {
    return b + (c - b).scale((d4 - d3) / (d4 - d3 + (d5 - d6)))
  }
  let den = va + vb + vc
  if den.abs() < 1.0e-300 {
    return a
  }
  a + ab.scale(vb / den) + ac.scale(vc / den)
}

///|
fn unit_range(x : Double) -> Double {
  if x < 0.0 {
    0.0
  } else if x > 1.0 {
    1.0
  } else {
    x
  }
}

///|
/// The nearest points of two segments (`segment_closest`).
fn segments_nearest(
  p1 : @values.Vec3,
  q1 : @values.Vec3,
  p2 : @values.Vec3,
  q2 : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  let (d1, d2, r) = (q1 - p1, q2 - p2, p1 - p2)
  let (a, e, f) = (d1.dot(d1), d2.dot(d2), d2.dot(r))
  let eps = 1.0e-24
  let (s, t) = if a <= eps && e <= eps {
    (0.0, 0.0)
  } else if a <= eps {
    (0.0, unit_range(f / e))
  } else {
    let c = d1.dot(r)
    if e <= eps {
      (unit_range(-c / a), 0.0)
    } else {
      let b = d1.dot(d2)
      let denom = a * e - b * b
      let s = if denom > eps * a * e {
        unit_range((b * f - c * e) / denom)
      } else {
        0.0
      }
      let t = (b * s + f) / e
      if t < 0.0 {
        (unit_range(-c / a), 0.0)
      } else if t > 1.0 {
        (unit_range((b - c) / a), 1.0)
      } else {
        (s, t)
      }
    }
  }
  (p1 + d1.scale(s), p2 + d2.scale(t))
}

///|
let ray : @values.Vec3 = @values.vec3(0.5772156649, 0.3271184419, 0.7518914387)

///|
/// Whether `p` is inside a closed mesh.
fn inside(p : @values.Vec3, triangles : Array[Triangle]) -> Bool {
  let mut odd = false
  for t in triangles {
    let (e1, e2) = (t.b - t.a, t.c - t.a)
    let h = ray.cross(e2)
    let det = e1.dot(h)
    if det.abs() < 1.0e-14 {
      continue
    }
    let f = 1.0 / det
    let s = p - t.a
    let u = f * s.dot(h)
    if !(u >= 0.0 && u <= 1.0) {
      continue
    }
    let q = s.cross(e1)
    let v = f * ray.dot(q)
    if v < 0.0 || u + v > 1.0 {
      continue
    }
    if f * e2.dot(q) > 0.0 {
      odd = !odd
    }
  }
  odd
}
