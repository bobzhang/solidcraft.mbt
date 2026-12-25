// Ported from crates/engine/src/mesh_lines/scene.rs: the edges and outlines of placed meshes,
// split where a nearer surface covers them. An instance tree over the bodies' boxes on the view
// and one tree of triangles per shared mesh keep the search short; what is covered already ends it.

///|
const MAX_LINES : Int32 = 1_000_000

///|
const MAX_SEGMENTS : Int32 = 4_000_000

///|
const MAX_SHARED_TRIANGLES : Int32 = 2_000_000

///|
const VIEW_NODES_MIB : Int32 = 256

///|
/// How many boxes of 48 bytes that is.
const MAX_VIEW_NODES : Int32 = 5_592_405

///|
/// The nodes and triangles all the lines' searches may look at, at least.
const WORK : Int32 = 200_000_000

///|
const WORK_PER_SEGMENT : Int32 = 400

///|
/// The cosine toward the view below which a facet, or a normal, is seen edge-on.
const EDGE_ON : Double = 1.0e-3

///|
/// What to do about a view with too much in it.
const SIMPLIFY_VIEW : String = "show fewer parts in the view or use a simpler model"

///|
/// The same where most of it is hidden lines.
const WITHOUT_HIDDEN : String = "set the view's visual style to visible edges only, or show fewer parts in the view"

///|
fn too_much_work() -> DrawingError {
  Invalid("the lines take more work than the limit allows: \{SIMPLIFY_VIEW}")
}

///|
/// A box in space, grown as points are added.
priv struct Box {
  mut x0 : Double
  mut y0 : Double
  mut z0 : Double
  mut x1 : Double
  mut y1 : Double
  mut z1 : Double
}

///|
fn Box::empty() -> Box {
  let (up, down) = (@double.infinity, @double.neg_infinity)
  { x0: up, y0: up, z0: up, x1: down, y1: down, z1: down, }
}

///|
fn Box::add(self : Box, p : Vec3) -> Unit {
  if p.x < self.x0 {
    self.x0 = p.x
  }
  if p.y < self.y0 {
    self.y0 = p.y
  }
  if p.z < self.z0 {
    self.z0 = p.z
  }
  if p.x > self.x1 {
    self.x1 = p.x
  }
  if p.y > self.y1 {
    self.y1 = p.y
  }
  if p.z > self.z1 {
    self.z1 = p.z
  }
}

///|
fn Box::join(self : Box, b : Box) -> Unit {
  if b.x0 <= b.x1 {
    self.add(vec3(b.x0, b.y0, b.z0))
    self.add(vec3(b.x1, b.y1, b.z1))
  }
}

///|
fn Box::diagonal(self : Box) -> Double {
  if self.x0 > self.x1 {
    return 0.0
  }
  vec3(self.x1 - self.x0, self.y1 - self.y0, self.z1 - self.z0).len()
}

///|
fn Box::grown(self : Box, more : Double) -> Box {
  {
    x0: self.x0 - more,
    y0: self.y0 - more,
    z0: self.z0 - more,
    x1: self.x1 + more,
    y1: self.y1 + more,
    z1: self.z1 + more,
  }
}

///|
/// Whether two boxes meet on the view.
fn Box::overlaps(self : Box, b : Box) -> Bool {
  self.x0 <= b.x1 && b.x0 <= self.x1 && self.y0 <= b.y1 && b.y0 <= self.y1
}

///|
priv struct TreeNode {
  bounds : Box
  start : Int32
  end : Int32
  mut children : (Int32, Int32)?
}

///|
/// Boxes halved by their middles until at most eight are left together.
priv struct Tree {
  nodes : Array[TreeNode]
  ids : Array[Int32]
}

///|
/// `flat` leaves depth out of what the boxes are halved along.
fn Tree::new(boxes : Array[Box], flat : Bool) -> Tree {
  let tree : Tree = { nodes: [], ids: Array::makei(boxes.length(), i => i), }
  if !boxes.is_empty() {
    tree.build(boxes, 0, boxes.length(), flat) |> ignore
  }
  tree
}

///|
fn Tree::build(
  self : Tree,
  boxes : Array[Box],
  start : Int32,
  end : Int32,
  flat : Bool,
) -> Int32 {
  let bounds = Box::empty()
  for k in start..<end {
    bounds.join(boxes[self.ids[k]])
  }
  let index = self.nodes.length()
  let node : TreeNode = { bounds, start, end, children: None, }
  self.nodes.push(node)
  if end - start > 8 {
    let (sx, sy, sz) = (
      bounds.x1 - bounds.x0,
      bounds.y1 - bounds.y0,
      bounds.z1 - bounds.z0,
    )
    let axis = if !flat && sz > fmax(sx, sy) {
      2
    } else if sx > sy {
      0
    } else {
      1
    }
    let middle = (i : Int32) => {
      let b = boxes[i]
      match axis {
        0 => (b.x0 + b.x1) * 0.5
        1 => (b.y0 + b.y1) * 0.5
        _ => (b.z0 + b.z1) * 0.5
      }
    }
    let mid = start + (end - start) / 2
    select_nth(self.ids, start, end, mid, (a, b) => {
      let by = order_of(middle(a), middle(b))
      by < 0 || (by == 0 && a < b)
    })
    let left = self.build(boxes, start, mid, flat)
    let right = self.build(boxes, mid, end, flat)
    node.children = Some((left, right))
  }
  index
}

///|
/// Orders `ids` from `start` up to `end` so far that the one at `nth` is the one a full sort puts
/// there, with none before it that comes after.
fn select_nth(
  ids : Array[Int32],
  start : Int32,
  end : Int32,
  nth : Int32,
  before : (Int32, Int32) -> Bool,
) -> Unit {
  let mut lo = start
  let mut hi = end - 1
  while lo < hi {
    let pivot = ids[lo + (hi - lo) / 2]
    let mut i = lo
    let mut j = hi
    while i <= j {
      while before(ids[i], pivot) {
        i += 1
      }
      while before(pivot, ids[j]) {
        j -= 1
      }
      if i <= j {
        let held = ids[i]
        ids[i] = ids[j]
        ids[j] = held
        i += 1
        j -= 1
      }
    }
    if nth <= j {
      hi = j
    } else if nth >= i {
      lo = i
    } else {
      return
    }
  }
}

///|
/// A side of the mesh and the triangles on it, by their places in `MeshPart::incident`.
priv struct MeshSide {
  a : Int32
  b : Int32
  start : Int32
  mut end : Int32
}

///|
/// A mesh made ready for searching, whatever the view.
priv struct MeshPart {
  mesh : @tess.BodyMesh
  tree : Tree
  sides : Array[MeshSide]
  incident : Array[Int32]
}

///|
/// The mesh with its sides, points within `eps` of each other taken as one.
fn MeshPart::new(
  mesh : @tess.BodyMesh,
  eps : Double,
) -> MeshPart raise DrawingError {
  for p in mesh.positions {
    require(
      finite(p.x) && finite(p.y) && finite(p.z),
      "the model contains invalid coordinates",
    )
  }
  let welded = weld(mesh.positions, eps)
  let boxes = []
  // Per side: the two points in order, the triangle and the corners it was first seen at.
  let found : Array[(Int32, Int32, Int32, Int32, Int32)] = []
  for t, corners in mesh.triangles {
    let (i, j, k) = corners
    let b = Box::empty()
    b.add(mesh.positions[i])
    b.add(mesh.positions[j])
    b.add(mesh.positions[k])
    boxes.push(b)
    for side in [(i, j), (j, k), (k, i)] {
      let (a, b) = side
      let (ka, kb) = (welded[a], welded[b])
      if ka < kb {
        found.push((ka, kb, t, a, b))
      } else if kb < ka {
        found.push((kb, ka, t, b, a))
      }
    }
  }
  let tree = Tree::new(boxes, false)
  found.sort_by((a, b) => {
    if a.0 != b.0 {
      a.0.compare(b.0)
    } else if a.1 != b.1 {
      a.1.compare(b.1)
    } else {
      a.2.compare(b.2)
    }
  })
  let sides : Array[MeshSide] = []
  let incident = []
  for i, side in found {
    if i == 0 || found[i - 1].0 != side.0 || found[i - 1].1 != side.1 {
      let start = incident.length()
      sides.push({ a: side.3, b: side.4, start, end: start, })
    }
    incident.push(side.2)
    sides[sides.length() - 1].end = incident.length()
  }
  { mesh, tree, sides, incident, }
}

///|
/// Per point the number of the place it is at, points within `eps` sharing one; the places are
/// numbered by their coordinates in steps of `eps`.
fn weld(positions : Array[Vec3], eps : Double) -> Array[Int32] {
  // A table of the places by their steps; collisions are chained.
  let mut size = 16
  while size < positions.length() * 2 {
    size *= 2
  }
  let heads = FixedArray::make(size, -1)
  let next : Array[Int32] = []
  let cells : Array[(Double, Double, Double)] = []
  let points : Array[Vec3] = []
  let slot = (x : Double, y : Double, z : Double) => {
    let part = (v : Double) => (v % 1073741824.0).to_int()
    let h = (part(x) * 73856093) ^ (part(y) * 19349663) ^ (part(z) * 83492791)
    (h ^ (h >> 15)) & (size - 1)
  }
  let find = (x : Double, y : Double, z : Double) => {
    let mut at = heads[slot(x, y, z)]
    while at >= 0 {
      let c = cells[at]
      if c.0 == x && c.1 == y && c.2 == z {
        break
      }
      at = next[at]
    }
    at
  }
  let near = (x : Double, y : Double, z : Double, p : Vec3) => {
    for dx in -1..<2 {
      for dy in -1..<2 {
        for dz in -1..<2 {
          let at = find(
            x + dx.to_double(),
            y + dy.to_double(),
            z + dz.to_double(),
          )
          if at >= 0 && (points[at] - p).len() <= eps {
            return at
          }
        }
      }
    }
    -1
  }
  let of_point = positions.map(p => {
    let (x, y, z) = (whole(p.x / eps), whole(p.y / eps), whole(p.z / eps))
    let own = find(x, y, z)
    if own >= 0 {
      return own
    }
    let other = near(x, y, z, p)
    if other >= 0 {
      return other
    }
    let at = cells.length()
    let s = slot(x, y, z)
    cells.push((x, y, z))
    points.push(p)
    next.push(heads[s])
    heads[s] = at
    at
  })
  let order = Array::makei(cells.length(), i => i)
  order.sort_by((i, j) => {
    let (a, b) = (cells[i], cells[j])
    let by = order_of(a.0, b.0)
    let by = if by != 0 { by } else { order_of(a.1, b.1) }
    if by != 0 {
      by
    } else {
      order_of(a.2, b.2)
    }
  })
  let rank = Array::make(cells.length(), 0)
  for r, i in order {
    rank[i] = r
  }
  of_point.map(i => rank[i])
}

///|
/// A mesh as the scene places it.
priv struct MeshPlacement {
  /// The body's index among those of the view, by which its lines are owned.
  body : Int32
  /// The index of its mesh among the scene's.
  part : Int32
  rotation : (Vec3, Vec3, Vec3)
  translation : Vec3
  /// Per edge, whether it is drawn.
  drawn : Array[Bool]
  /// Whether every edge between two faces is drawn, for each pair of faces with one.
  joins : Map[(Int32, Int32), Bool]
  steps : StepJoins?
}

///|
/// Where the scene is seen from: a point on its plane, right, up and toward the viewer.
priv struct FlatView {
  origin : Vec3
  right : Vec3
  up : Vec3
  back : Vec3
}

///|
/// The view on a plane, whose coordinates its lines come out in.
fn FlatView::on(basis : Plane) -> FlatView {
  let { origin, x, y, } = basis
  {
    origin,
    right: x,
    up: y,
    back: x.cross(y).normalized().unwrap_or(vec3(0.0, 0.0, 1.0)),
  }
}

///|
/// The point across and up the view, and its depth, which grows toward the viewer.
fn FlatView::project(self : FlatView, p : Vec3) -> Vec3 raise DrawingError {
  let d = p - self.origin
  let q = vec3(d.dot(self.right), d.dot(self.up), d.dot(self.back))
  if !(finite(q.x) && finite(q.y) && finite(q.z)) || q.len() > 1.0e12 {
    raise Invalid("the projected coordinates are past the range a view holds")
  }
  q
}

///|
/// A stretch of an edge or an outline on the view, not yet split.
priv struct FlatSegment {
  a : Vec3
  b : Vec3
  owner : Owner
}

///|
/// A placed mesh on the view.
priv struct Projected {
  /// Per point of the mesh, where the view shows it.
  points : Array[Vec3]
  /// The boxes of the tree's nodes there.
  nodes : Array[Box]
  segments : Array[FlatSegment]
}

///|
fn Projected::new(
  part : MeshPart,
  placed : MeshPlacement,
  view : FlatView,
  eps : Double,
  count : Ref[Int32],
) -> Projected raise DrawingError {
  let (cx, cy, cz) = placed.rotation
  let place = (p : Vec3) => {
    cx.scale(p.x) + cy.scale(p.y) + cz.scale(p.z) + placed.translation
  }
  let mesh = part.mesh
  let points : Array[Vec3] = []
  for p in mesh.positions {
    points.push(view.project(place(p)))
  }
  // Toward the viewer, in the mesh's own axes.
  let back = vec3(cx.dot(view.back), cy.dot(view.back), cz.dot(view.back))
  let edge_on = (t : Int32) => {
    for k in 0..<3 {
      let n = mesh.normals[3 * t + k]
      let size = n.len() * back.len()
      if !(size > 0.0 && n.dot(back).abs() <= EDGE_ON * size) {
        return false
      }
    }
    true
  }
  // Whether each facet faces the viewer. One seen edge-on, or whose surface is edge-on at every
  // corner, does not, whichever way the mesh's own error leans it.
  let faces_viewer = mesh.triangles.mapi((t, corners) => {
    let (p, q, r) = (points[corners.0], points[corners.1], points[corners.2])
    let n = (q - p).cross(r - p)
    n.z > EDGE_ON * n.len() && !edge_on(t)
  })
  let nodes = part.tree.nodes.map(_ => Box::empty())
  for i = nodes.length() - 1; i >= 0; i = i - 1 {
    let node = part.tree.nodes[i]
    match node.children {
      Some((left, right)) => {
        nodes[i].join(nodes[left])
        nodes[i].join(nodes[right])
      }
      None =>
        for k in node.start..<node.end {
          let corners = mesh.triangles[part.tree.ids[k]]
          nodes[i].add(points[corners.0])
          nodes[i].add(points[corners.1])
          nodes[i].add(points[corners.2])
        }
    }
  }
  let segments = []
  let add = (a : Vec3, b : Vec3, silhouette : Bool, number : Int32) => {
    if vec2(a.x, a.y).dist(vec2(b.x, b.y)) > eps {
      count.val += 1
      if count.val > MAX_SEGMENTS {
        raise too_much_work()
      }
      segments.push({
        a,
        b,
        owner: { placement: placed.body, silhouette, index: number, },
      })
    }
  }
  for e, line in mesh.edges {
    if placed.drawn.get(e) is Some(true) {
      if placed.steps is Some(steps) &&
        steps.partial.get(e) is Some(ranges) &&
        line is [a, .., b] {
        // A straight edge drawn in part.
        for r in ranges {
          let at = (t : Double) => view.project(place(a + (b - a).scale(t)))
          add(at(r.0), at(r.1), false, e)
        }
        continue
      }
      for k in 1..<line.length() {
        let shown = match placed.steps {
          Some(steps) => steps.shown_of(e, line[k - 1], line[k])
          None => [(line[k - 1], line[k])]
        }
        for part in shown {
          add(
            view.project(place(part.0)),
            view.project(place(part.1)),
            false,
            e,
          )
        }
      }
    }
  }
  for side in part.sides {
    let mut front = false
    let mut other = false
    // The face of a triangle that faces the view names the outline (the first one's).
    let mut named = part.incident[side.start]
    for k in side.start..<side.end {
      let t = part.incident[k]
      if faces_viewer[t] {
        if !front {
          named = t
        }
        front = true
      } else {
        other = true
      }
    }
    // The outline of the surface that faces the viewer: where one of its triangles meets one
    // that turns away or is seen edge-on. A side between two faces whose edges are all drawn
    // lies on one of them, and the line is that edge's.
    let uses = side.end - side.start
    if !((front && other) || uses == 1) {
      continue
    }
    if uses == 2 {
      let f = mesh.face_of_triangle[part.incident[side.start]]
      let g = mesh.face_of_triangle[part.incident[side.start + 1]]
      let pair = if f < g { (f, g) } else { (g, f) }
      if f != g && placed.joins.get(pair) is Some(true) {
        continue
      }
    }
    let face = mesh.face_of_triangle[named]
    if placed.steps is Some(steps) && !steps.clips.is_empty() {
      let a = mesh.positions[side.a]
      let b = mesh.positions[side.b]
      let ranges = steps.clips.fold(init=[(0.0, 1.0)], (ranges, clip) => {
        clip.remaining(a, b, ranges)
      })
      for r in ranges {
        let at = (t : Double) => view.project(place(a + (b - a).scale(t)))
        add(at(r.0), at(r.1), true, face)
      }
      continue
    }
    add(points[side.a], points[side.b], true, face)
  }
  { points, nodes, segments, }
}

///|
/// The parts of a line that are covered so far, apart and in order.
priv struct Coverage {
  spans : Array[(Double, Double)]
}

///|
fn Coverage::holds(self : Coverage, lo : Double, hi : Double) -> Bool {
  for span in self.spans {
    if span.0 <= lo && span.1 >= hi {
      return true
    }
  }
  false
}

///|
fn Coverage::add(self : Coverage, lo : Double, hi : Double) -> Unit {
  let mut lo = lo
  let mut hi = hi
  let mut first = 0
  while first < self.spans.length() && self.spans[first].1 + 1.0e-9 < lo {
    first += 1
  }
  let mut end = first
  while end < self.spans.length() && self.spans[end].0 <= hi + 1.0e-9 {
    lo = fmin(lo, self.spans[end].0)
    hi = fmax(hi, self.spans[end].1)
    end += 1
  }
  if first == end {
    self.spans.insert(first, (lo, hi))
  } else {
    self.spans[first] = (lo, hi)
    for _ in (first + 1)..<end {
      self.spans.remove(first + 1) |> ignore
    }
  }
}

///|
/// The search for what covers one line.
priv struct Query {
  scene : MeshScene
  projected : Array[Projected]
  instances : Tree
  depth_eps : Double
  a : Vec3
  b : Vec3
  bounds : Box
  covered : Coverage
  /// The nodes and triangles that may still be looked at, over all lines.
  work : Ref[Int32]
}

///|
fn Query::spend(self : Query) -> Unit raise DrawingError {
  self.work.val -= 1
  if self.work.val < 0 {
    raise too_much_work()
  }
}

///|
/// Whether something in the box may cover more of the line.
fn Query::relevant(self : Query, box : Box) -> Bool {
  let (a, b) = (self.a, self.b)
  if !(box.z1 > fmin(a.z, b.z) + self.depth_eps) || !box.overlaps(self.bounds) {
    return false
  }
  let span : Within = { lo: 0.0, hi: 1.0, }
  span.clip(a.x - box.x0, b.x - box.x0) &&
  span.clip(box.x1 - a.x, box.x1 - b.x) &&
  span.clip(a.y - box.y0, b.y - box.y0) &&
  span.clip(box.y1 - a.y, box.y1 - b.y) &&
  !self.covered.holds(span.lo, span.hi)
}

///|
fn Query::instance_node(self : Query, index : Int32) -> Unit raise DrawingError {
  self.spend()
  let node = self.instances.nodes[index]
  if !self.relevant(node.bounds) {
    return
  }
  match node.children {
    Some((left, right)) => {
      let depth = (i : Int32) => self.instances.nodes[i].bounds.z1
      let (near, far) = if depth(left) >= depth(right) {
        (left, right)
      } else {
        (right, left)
      }
      self.instance_node(near)
      if !self.covered.holds(0.0, 1.0) {
        self.instance_node(far)
      }
    }
    None =>
      for k in node.start..<node.end {
        self.mesh_node(self.instances.ids[k], 0)
        if self.covered.holds(0.0, 1.0) {
          break
        }
      }
  }
}

///|
fn Query::mesh_node(
  self : Query,
  instance : Int32,
  index : Int32,
) -> Unit raise DrawingError {
  self.spend()
  let projected = self.projected[instance]
  if index >= projected.nodes.length() || !self.relevant(projected.nodes[index]) {
    return
  }
  let part = self.scene.parts[self.scene.placements[instance].part]
  let node = part.tree.nodes[index]
  match node.children {
    Some((left, right)) => {
      let (near, far) = if projected.nodes[left].z1 >= projected.nodes[right].z1 {
        (left, right)
      } else {
        (right, left)
      }
      self.mesh_node(instance, near)
      if !self.covered.holds(0.0, 1.0) {
        self.mesh_node(instance, far)
      }
    }
    None =>
      for k in node.start..<node.end {
        self.spend()
        let corners = part.mesh.triangles[part.tree.ids[k]]
        let points = projected.points
        if occluded(
            self.a,
            self.b,
            points[corners.0],
            points[corners.1],
            points[corners.2],
            self.depth_eps,
          )
          is Some(span) {
          self.covered.add(span.lo, span.hi)
          if self.covered.holds(0.0, 1.0) {
            break
          }
        }
      }
  }
}

///|
/// Placed meshes ready for a view's lines.
priv struct MeshScene {
  parts : Array[MeshPart]
  placements : Array[MeshPlacement]
  /// Lengths no longer than this are nothing.
  eps : Double
}

///|
/// The tolerance of a scene in this box.
fn scene_eps(all : Box) -> Double raise DrawingError {
  let scale = fmax(all.diagonal(), 1.0)
  require(finite(scale), "the model contains invalid coordinates")
  scale * 1.0e-8
}

///|
/// The scene's edges and outlines as the view shows them, with the covered stretches only when
/// `hidden` asks for them.
fn MeshScene::lines(
  self : MeshScene,
  view : FlatView,
  hidden : Bool,
) -> Array[FlatLine] raise DrawingError {
  let mut triangles = 0
  for part in self.parts {
    triangles += part.mesh.triangles.length()
  }
  require(
    triangles <= MAX_SHARED_TRIANGLES,
    "the meshes contain more than \{MAX_SHARED_TRIANGLES} triangles before placement: \{SIMPLIFY_VIEW}",
  )
  let mut nodes = 0
  for placed in self.placements {
    nodes += self.parts[placed.part].tree.nodes.length()
    require(
      nodes <= MAX_VIEW_NODES,
      "the projected mesh index exceeds the \{VIEW_NODES_MIB} MiB limit: \{SIMPLIFY_VIEW}",
    )
  }
  let eps = self.eps
  let count = Ref(0)
  let projected = []
  for placed in self.placements {
    projected.push(
      Projected::new(self.parts[placed.part], placed, view, eps, count),
    )
  }
  let boxes = projected.map(p => p.nodes.get(0).unwrap_or(Box::empty()))
  let instances = Tree::new(boxes, true)
  // The nearest first in each leaf.
  for node in instances.nodes {
    if node.children is None {
      let ids = Array::makei(node.end - node.start, k => {
        instances.ids[node.start + k]
      })
      ids.sort_by((a, b) => {
        let by = order_of(boxes[b].z1, boxes[a].z1)
        if by != 0 {
          by
        } else {
          a.compare(b)
        }
      })
      for k, id in ids {
        instances.ids[node.start + k] = id
      }
    }
  }
  let work = Ref(WORK.max(count.val * WORK_PER_SEGMENT))
  let lines : Array[FlatLine] = []
  let mut covered_lines = 0
  for one in projected {
    for segment in one.segments {
      let { a, b, owner, } = segment
      let bounds = Box::empty()
      bounds.add(a)
      bounds.add(b)
      let query : Query = {
        scene: self,
        projected,
        instances,
        depth_eps: eps,
        a,
        b,
        bounds,
        covered: { spans: [], },
        work,
      }
      query.instance_node(0)
      let along = b - a
      let emit = (lo : Double, hi : Double, is_hidden : Bool) => {
        let p = vec2(a.x + along.x * lo, a.y + along.y * lo)
        let q = vec2(a.x + along.x * hi, a.y + along.y * hi)
        if p.dist(q) > eps && (hidden || !is_hidden) {
          if lines.length() >= MAX_LINES {
            let what = "the lines are cut into more than \{MAX_LINES} pieces, \{covered_lines} of them hidden"
            raise Invalid(
              if covered_lines > MAX_LINES / 2 {
                "\{what}: \{WITHOUT_HIDDEN}"
              } else {
                "\{what}: \{SIMPLIFY_VIEW}"
              },
            )
          }
          if is_hidden {
            covered_lines += 1
          }
          let depth = a.z + (b.z - a.z) * (lo + hi) / 2.0
          lines.push({
            a: p,
            b: q,
            hidden: is_hidden,
            owner,
            covered: false,
            depth,
          })
        }
      }
      let mut cursor = 0.0
      for span in query.covered.spans {
        emit(cursor, span.0, false)
        emit(span.0, span.1, true)
        cursor = span.1
      }
      emit(cursor, 1.0, false)
    }
  }
  merge_lines(lines, eps)
}
