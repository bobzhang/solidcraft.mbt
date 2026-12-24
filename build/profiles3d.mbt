// Loops of 3D sketch curves that lie in a plane of their own. Ported from
// `crates/sketch/src/profiles3d.rs`, on the 3D curves as the sketch saves them.

///|
/// A closed loop of sketch curves in a plane of its own.
priv struct SpaceProfile {
  plane : @values.Plane
  region : @values.Region2
  /// The curves of its loops.
  curves : Array[String]
}

///|
/// End points within this (mm) are one node; planes are told apart by it too.
const MERGE_TOL : Double = 1.0e-5

///|
/// Segments taken, at most (`MAX_PROFILE_EDGES`).
const MAX_SPACE_EDGES : Int32 = @regions.MAX_PROFILE_EDGES

///|
const MAX_SPACE_PLANES : Int32 = 256

///|
/// An arc lies in a plane when its normal is within this (degrees) of the plane's.
const ARC_PLANE_DEG : Double = 5.729577951308232e-8

///|
/// A face smaller than this (mm²) is rounding, no profile.
const MIN_SPACE_AREA : Double = 1.0e-9

///|
priv struct SpaceEdge {
  a : Int32
  b : Int32
  id : String
  from_wire : Bool
}

///|
/// Points merged within `MERGE_TOL`.
priv struct SpaceNodes {
  pts : Array[@values.Vec3]
  cells : Map[(Double, Double, Double), Array[Int32]]
}

///|
fn SpaceNodes::add(self : SpaceNodes, p : @values.Vec3) -> Int32 {
  let cell = (v : Double) => (v / MERGE_TOL).floor()
  let key = (cell(p.x), cell(p.y), cell(p.z))
  for dx in [-1.0, 0.0, 1.0] {
    for dy in [-1.0, 0.0, 1.0] {
      for dz in [-1.0, 0.0, 1.0] {
        // Adding 0.0 keeps -0 and 0 one key.
        let near = (key.0 + dx + 0.0, key.1 + dy + 0.0, key.2 + dz + 0.0)
        for i in self.cells.get(near).unwrap_or([]) {
          if self.pts[i].is_finite() && (p - self.pts[i]).len() <= MERGE_TOL {
            return i
          }
        }
      }
    }
  }
  let key = (key.0 + 0.0, key.1 + 0.0, key.2 + 0.0)
  match self.cells.get(key) {
    Some(ids) => ids.push(self.pts.length())
    None => self.cells[key] = [self.pts.length()]
  }
  self.pts.push(p)
  self.pts.length() - 1
}

///|
/// A plane the points span: its unit normal, `n·p` for its points, and one of them.
priv struct SpacePlane {
  n : @values.Vec3
  off : Double
  anchor : @values.Vec3
}

///|
/// The first largest component of the normal positive.
fn canonical_plane(n : @values.Vec3, off : Double) -> (@values.Vec3, Double) {
  let flip = n.z < -1.0e-12 ||
    (
      n.z.abs() <= 1.0e-12 &&
      (n.y < -1.0e-12 || (n.y.abs() <= 1.0e-12 && n.x < 0.0))
    )
  if flip {
    (-n, -off)
  } else {
    (n, off)
  }
}

///|
/// An arc drawn in space.
priv struct SpaceArc {
  center : @values.Vec3
  normal : @values.Vec3
  radius : Double
  start : @values.Vec3
  end : @values.Vec3
}

///|
fn space_point(json : Json?) -> @values.Vec3? {
  guard json is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
    return None
  }
  Some(@values.vec3(x, y, z))
}

///|
fn space_arc(json : Json?) -> SpaceArc? {
  guard json is Some(Object(arc)) &&
    space_point(arc.get("center")) is Some(center) &&
    space_point(arc.get("normal")) is Some(normal) &&
    arc.get("radius") is Some(Number(radius, ..)) &&
    space_point(arc.get("start")) is Some(start) &&
    space_point(arc.get("end")) is Some(end) else {
    return None
  }
  Some({ center, normal, radius, start, end, })
}

///|
/// An arc between two nodes, and whether it runs clockwise in the plane looked at.
priv struct PlaneArc {
  arc : SpaceArc
  a : Int32
  b : Int32
  against : Bool
}

///|
/// The flat closed loops the 3D curves of a sketch on `plane` take part in
/// (`find_planar_3d_profiles`), or as they were when an arc was `sampled`.
fn space_profiles(
  sk : @sketch.Sketch,
  plane : @values.Plane,
  sampled~ : Bool = false,
) -> Array[SpaceProfile] {
  if sk.wires.is_empty() {
    return []
  }
  guard sk.to_json() is Object(saved) &&
    saved.get("view") is Some(Object(view)) &&
    is_on(view, "three_d") else {
    return []
  }
  // The lines of the sketch in space, and the pieces of its 3D curves.
  let nodes : SpaceNodes = { pts: [], cells: Map([]), }
  let edges : Array[SpaceEdge] = []
  let plane_lines = Set([])
  for c in sk.curves {
    if c.construction || c.centerline || c.infinite {
      continue
    }
    if c.kind is Line(a~, b~) &&
      sk.point(a) is Some(u) &&
      sk.point(b) is Some(v) {
      let lift = (p : @values.Vec2) => {
        plane.origin + plane.x.scale(p.x) + plane.y.scale(p.y)
      }
      let (a, b) = (lift(u), lift(v))
      if (a - b).len() > MERGE_TOL && edges.length() < MAX_SPACE_EDGES {
        let a = nodes.add(a)
        let b = nodes.add(b)
        edges.push({ a, b, id: c.id, from_wire: false, })
        plane_lines.insert(c.id)
      }
    }
  }
  let arcs : Array[(String, SpaceArc, Int32, Int32)] = []
  for item in list_in(saved, "wires") {
    guard item is Object(wire) &&
      wire.get("space") is Some(String("component")) &&
      wire.get("id") is Some(String(id)) else {
      continue
    }
    let pts = list_in(wire, "pts").filter_map(p => space_point(Some(p)))
    if !sampled &&
      space_arc(wire.get("arc")) is Some(arc) &&
      pts is [first, .., last] &&
      pts.all(p => p.is_finite()) &&
      edges.length() + pts.length() <= MAX_SPACE_EDGES &&
      @geom.samples_span_arc(first, last, arc.start, arc.end, MERGE_TOL) {
      let a = nodes.add(first)
      let b = nodes.add(last)
      arcs.push((id, arc, a, b))
    }
    for i in 1..<pts.length() {
      if (pts[i - 1] - pts[i]).len() > MERGE_TOL &&
        edges.length() < MAX_SPACE_EDGES {
        let a = nodes.add(pts[i - 1])
        let b = nodes.add(pts[i])
        edges.push({ a, b, id, from_wire: true, })
      }
    }
  }
  if edges.is_empty() {
    return []
  }
  let candidates : Array[SpacePlane] = []
  add_cycle_planes(edges, nodes.pts, candidates)
  // The order numbers the loops, and designs keep the numbers.
  stable_sort(candidates, (a, b) => {
    for pair in [(a.n.x, b.n.x), (a.n.y, b.n.y), (a.n.z, b.n.z), (a.off, b.off)] {
      let c = total_cmp(pair.0, pair.1)
      if c != 0 {
        return c
      }
    }
    0
  })
  let out = []
  let seen = Set([])
  for cand in candidates {
    let on = (i : Int32) => {
      (cand.n.dot(nodes.pts[i]) - cand.off).abs() <= MERGE_TOL
    }
    let edges_on = edges.filter(e => on(e.a) && on(e.b))
    if edges_on.length() < 3 || !edges_on.any(e => e.from_wire) {
      continue
    }
    guard plane_from_normal(cand.anchor, cand.n) is Some(basis) else {
      continue
    }
    guard flat_sketch(cand, basis, edges_on, arcs, nodes.pts) is Some(flat) else {
      continue
    }
    for p in @regions.find_profiles(flat) {
      if p.area < MIN_SPACE_AREA {
        continue
      }
      let outer = each_once(p.outer_curves)
      let holes = p.hole_curves.map(each_once)
      // One of the sketch's own profiles already.
      if outer.all(id => plane_lines.contains(id)) &&
        holes.all(h => h.all(id => plane_lines.contains(id))) {
        continue
      }
      let curves = sorted([..outer, ..holes.flatten()])
      let ids = curves.join("|")
      let key = "\{(cand.n.x * 1.0e6).round() + 0.0}|\{(cand.n.y * 1.0e6).round() + 0.0}|\{(cand.n.z * 1.0e6).round() + 0.0}|\{(cand.off * 1.0e4).round() + 0.0}|\{ids}"
      if seen.contains(key) {
        continue
      }
      seen.insert(key)
      out.push({ plane: basis, region: p.region, curves, })
    }
  }
  out
}

///|
/// The edges in a plane as a sketch on it; an arc that lies in it as the arc it is.
fn flat_sketch(
  cand : SpacePlane,
  basis : @values.Plane,
  edges_on : Array[SpaceEdge],
  arcs : Array[(String, SpaceArc, Int32, Int32)],
  pts : Array[@values.Vec3],
) -> @sketch.Sketch? {
  let temp = @sketch.Sketch::new()
  let at : Map[Int32, Int32] = Map([])
  let in_plane : Map[String, PlaneArc?] = Map([])
  for entry in arcs {
    let (id, arc, a, b) = entry
    if a != b &&
      edges_on.any(e => e.id == id) &&
      @geom.arc_sense_in_plane(
        arc.center,
        arc.normal,
        arc.radius,
        cand.n,
        cand.off,
        MERGE_TOL,
        ARC_PLANE_DEG,
      )
      is Some(against) {
      in_plane[id] = Some({ arc, a, b, against, })
    }
  }
  let project = (p : @values.Vec3) => {
    let d = p - basis.origin
    @values.vec2(d.dot(basis.x), d.dot(basis.y))
  }
  let point = (p : @values.Vec3) => {
    Some(temp.add_point(project(p))) catch {
      _ => None
    }
  }
  let node = (i : Int32) => {
    match at.get(i) {
      Some(k) => Some(k)
      None => {
        let k = point(pts[i])
        if k is Some(k) {
          at[i] = k
        }
        k
      }
    }
  }
  for e in edges_on {
    if in_plane.get(e.id) is Some(slot) {
      // It stands where the first of its samples stood.
      if slot is Some({ arc, a, b, against, }) {
        in_plane[e.id] = None
        guard node(a) is Some(a) &&
          node(b) is Some(b) &&
          point(arc.center) is Some(c) else {
          return None
        }
        let (a, b) = if against { (b, a) } else { (a, b) }
        temp.curves.push(@sketch.Curve::of(e.id, Arc(c~, a~, b~)))
      }
      continue
    }
    guard node(e.a) is Some(a) && node(e.b) is Some(b) else { return None }
    if a != b {
      temp.curves.push(@sketch.Curve::of(e.id, Line(a~, b~)))
    }
  }
  Some(temp)
}

///|
fn each_once(ids : Array[String]) -> Array[String] {
  let out = []
  let seen = Set([])
  for id in ids {
    if !seen.contains(id) {
      seen.insert(id)
      out.push(id)
    }
  }
  out
}

///|
/// Adds the plane through three points if it is new and there is room.
fn push_plane(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
  candidates : Array[SpacePlane],
) -> Unit {
  if candidates.length() >= MAX_SPACE_PLANES {
    return
  }
  let (ab, ac) = (b - a, c - a)
  let n = ab.cross(ac)
  let len = n.len()
  if len < 1.0e-12 ||
    len < 1.0e-9 * fmax(ab.len(), 1.0e-300) * fmax(ac.len(), 1.0e-300) {
    return
  }
  let (n, off) = canonical_plane(
    @values.vec3(n.x / len, n.y / len, n.z / len),
    n.dot(a) / len,
  )
  if candidates.any(p => {
      (p.n.dot(n) - 1.0).abs() < 1.0e-9 && (p.off - off).abs() < 1.0e-6
    }) {
    return
  }
  candidates.push({ n, off, anchor: a, })
}

///|
/// The last of the points farthest by `far`.
fn farthest(
  ids : Array[Int32],
  pts : Array[@values.Vec3],
  far : (@values.Vec3) -> Double,
) -> @values.Vec3? {
  let mut best = None
  let mut most = 0.0
  for i in ids {
    guard pts.get(i) is Some(p) else { continue }
    let d = far(p)
    if best is None || total_cmp(d, most) >= 0 {
      best = Some(p)
      most = d
    }
  }
  best
}

///|
/// The planes the loops of the edges span: of each connected piece, and at each corner.
fn add_cycle_planes(
  edges : Array[SpaceEdge],
  pts : Array[@values.Vec3],
  candidates : Array[SpacePlane],
) -> Unit {
  let n = pts.length()
  let adj : Array[Array[(Int32, Int32)]] = Array::makei(n, _ => [])
  for i, e in edges {
    if e.a != e.b {
      adj[e.a].push((e.b, i))
      adj[e.b].push((e.a, i))
    }
  }
  let bridge = bridges(adj, edges.length())
  // Neighbours over edges on a loop, and the pieces these connect.
  let near : Array[Array[Int32]] = Array::makei(n, _ => [])
  let parent = Array::makei(n, i => i)
  let root = (i : Int32) => {
    let mut i = i
    while parent[i] != i {
      parent[i] = parent[parent[i]]
      i = parent[i]
    }
    i
  }
  for i, e in edges {
    if e.a == e.b || bridge[i] {
      continue
    }
    near[e.a].push(e.b)
    near[e.b].push(e.a)
    let ra = root(e.a)
    let rb = root(e.b)
    parent[ra] = rb
  }
  let pieces : Map[Int32, Array[Int32]] = Map([])
  for v in 0..<n {
    if !near[v].is_empty() {
      let r = root(v)
      match pieces.get(r) {
        Some(ids) => ids.push(v)
        None => pieces[r] = [v]
      }
    }
  }
  let roots = pieces.keys().collect()
  roots.sort()
  for r in roots {
    let ids = pieces.get(r).unwrap_or([])
    guard ids is [first, ..] else { continue }
    let a = pts[first]
    guard farthest(ids, pts, q => (q - a).len()) is Some(b) else { continue }
    let chord = b - a
    if farthest(ids, pts, q => chord.cross(q - a).len()) is Some(c) {
      push_plane(a, b, c, candidates)
    }
  }
  for v, all in near {
    all.sort()
    all.dedup()
    let c = pts[v]
    for i in 0..<all.length() {
      for j in (i + 1)..<all.length() {
        if candidates.length() >= MAX_SPACE_PLANES {
          return
        }
        let (a, b) = (pts[all[i]], pts[all[j]])
        // A nearly straight corner gives a plane that is mostly rounding.
        let (u, w) = (a - c, b - c)
        if u.cross(w).len() > 1.0e-4 * u.len() * w.len() {
          push_plane(c, a, b, candidates)
        }
      }
    }
  }
}

///|
/// Which edges are on no loop.
fn bridges(
  adj : Array[Array[(Int32, Int32)]],
  edge_count : Int32,
) -> Array[Bool] {
  let n = adj.length()
  let bridge = Array::make(edge_count, false)
  let disc = Array::make(n, -1)
  let low = Array::make(n, 0)
  let mut clock = 0
  for root in 0..<n {
    if disc[root] != -1 {
      continue
    }
    // A node, the edge it was reached by, and its next neighbour to look at.
    let stack : Array[(Int32, Int32, Int32)] = [(root, -1, 0)]
    disc[root] = clock
    low[root] = clock
    clock += 1
    while stack.last() is Some((v, via, k)) {
      if adj[v].get(k) is Some((w, edge)) {
        stack[stack.length() - 1] = (v, via, k + 1)
        if edge == via {
          continue
        }
        if disc[w] == -1 {
          disc[w] = clock
          low[w] = clock
          clock += 1
          stack.push((w, edge, 0))
        } else if disc[w] < low[v] {
          low[v] = disc[w]
        }
      } else {
        stack.pop() |> ignore
        if stack.last() is Some((p, _, _)) {
          if low[v] < low[p] {
            low[p] = low[v]
          }
          if low[v] > disc[p] {
            bridge[via] = true
          }
        }
      }
    }
  }
  bridge
}
