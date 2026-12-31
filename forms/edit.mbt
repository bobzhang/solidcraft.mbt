// Edits of a cage. Each gives a new cage that is a surface, or refuses. Ported from
// `crates/feature-forms/src/edit.rs`.

///|
/// A cage after an edit and where the points went: `kept[old]` is a point's new number, -1 when it
/// is gone.
pub(all) struct Edited {
  cage : Cage
  kept : Array[Int32]
}

///|
/// "points 0, 4 and 7"; a long list is cut after eight.
fn named(points : Array[Int32]) -> String {
  let names = []
  for i in 0..<@cmp.minimum(points.length(), 8) {
    names.push(points[i].to_string())
  }
  if points.length() > 8 {
    names.push("\{points.length() - 8} more")
  }
  match names {
    [.. rest, last] if !rest.is_empty() =>
      "points \{rest.to_owned().join(", ")} and \{last}"
    [one] => "point \{one}"
    _ => "point "
  }
}

///|
/// Points made as copies of others: `new_of[old]`, -1 without one.
priv struct Copies {
  new_of : Array[Int32]
}

///|
fn Copies::new(cage : Cage) -> Copies {
  { new_of: Array::make(cage.points.length(), -1), }
}

///|
/// The copy of the point `v`, made at `v` moved by `delta` when there is none.
fn Copies::of(
  self : Copies,
  out : Cage,
  source : Cage,
  v : Int32,
  delta : @values.Vec3?,
) -> Int32 raise FormError {
  let p = source.point(v)
  if self.new_of[v] < 0 {
    self.new_of[v] = out.points.length()
    out.points.push(
      match delta {
        Some(d) => displaced(p, d)
        None => p
      },
    )
  }
  self.new_of[v]
}

///|
/// The creases of `source` on the copies too.
fn Copies::creases(self : Copies, out : Cage, source : Cage) -> Unit {
  for c in source.edge_creases {
    let a = self.new_of[c.a]
    let b = self.new_of[c.b]
    if a >= 0 && b >= 0 {
      out.edge_creases.push({ a, b, sharpness: c.sharpness, })
    }
  }
  for c in source.vertex_creases {
    let vertex = self.new_of[c.vertex]
    if vertex >= 0 {
      out.vertex_creases.push({ vertex, sharpness: c.sharpness, })
    }
  }
}

///|
/// A point moved, refused when it leaves the room for coordinates.
fn displaced(
  p : @values.Vec3,
  delta : @values.Vec3,
) -> @values.Vec3 raise FormError {
  let q = p + delta
  if !bounded(q) {
    misfit("extrusion coordinates must remain within 100000 mm")
  }
  q
}

///|
/// Which faces are selected; refused when one is there twice or doesn't exist.
fn Cage::selected_faces(
  self : Cage,
  selected : Array[Int32],
) -> Array[Bool] raise FormError {
  let set = Array::make(self.faces.length(), false)
  if selected.is_empty() {
    refuse("select distinct existing faces")
  }
  for f in selected {
    if f < 0 || f >= set.length() || set[f] {
      refuse("select distinct existing faces")
    }
    set[f] = true
  }
  set
}

///|
/// The cage without the points that no face uses and the creases of edges that are gone.
fn Cage::finish_edit(self : Cage) -> Edited raise FormError {
  let kept = Array::make(self.points.length(), -1)
  for f in self.faces {
    for v in f {
      self.point(v) |> ignore
      kept[v] = 0
    }
  }
  let points = []
  for v, used in kept {
    if used == 0 {
      kept[v] = points.length()
      points.push(self.points[v])
    }
  }
  let faces = self.faces.map(f => f.map(v => kept[v]))
  let edges : Map[Int64, Unit] = Map([])
  for f in faces {
    for i, a in f {
      edges[key(a, f[(i + 1) % f.length()])] = ()
    }
  }
  let edge_creases = []
  for c in self.edge_creases {
    let a = kept[c.a]
    let b = kept[c.b]
    if a >= 0 && b >= 0 && edges.contains(key(a, b)) {
      edge_creases.push({ a, b, sharpness: c.sharpness, })
    }
  }
  let vertex_creases = []
  for c in self.vertex_creases {
    if kept[c.vertex] >= 0 {
      vertex_creases.push({ vertex: kept[c.vertex], sharpness: c.sharpness, })
    }
  }
  let cage = { points, faces, edge_creases, vertex_creases, }
  cage.validate()
  { cage, kept, }
}

///|
pub fn Cage::delete_faces(
  self : Cage,
  selected : Array[Int32],
) -> Edited raise FormError {
  let gone = self.selected_faces(selected)
  let faces = []
  for i, f in self.faces {
    if !gone[i] {
      faces.push(f)
    }
  }
  { ..self, faces, }.finish_edit()
}

///|
/// Pull a region of faces, in one piece or several, away by `delta`, with walls round it.
pub fn Cage::extrude_faces(
  self : Cage,
  selected : Array[Int32],
  delta : @values.Vec3,
) -> Edited raise FormError {
  self.validate()
  let selected = self.selected_faces(selected)
  if !moves(delta) {
    refuse("extrusion needs a finite nonzero displacement")
  }
  let out = self.copy()
  let copies = Copies::new(self)
  let rim : Map[Int64, (Int32, Int32)?] = Map([])
  for fi, face in self.faces {
    if selected[fi] {
      out.faces[fi] = face.map(v => copies.of(out, self, v, Some(delta)))
      for i, a in face {
        let b = face[(i + 1) % face.length()]
        let k = key(a, b)
        rim[k] = if rim.contains(k) { None } else { Some((a, b)) }
      }
    }
  }
  for k in sorted_keys(rim) {
    if rim.get(k) is Some(Some((a, b))) {
      out.faces.push([a, b, copies.new_of[b], copies.new_of[a]])
    }
  }
  copies.creases(out, self)
  out.finish_edit()
}

///|
fn[T] sorted_keys(map : Map[Int64, T]) -> Array[Int64] {
  let keys = map.keys().collect()
  keys.sort()
  keys
}

///|
/// Pull free edges away by `delta`, a new face behind each.
pub fn Cage::extrude_edges(
  self : Cage,
  selected : Array[(Int32, Int32)],
  delta : @values.Vec3,
) -> Edited raise FormError {
  let topology = self.topology()
  if selected.is_empty() ||
    selected.length() > self.points.length() ||
    !moves(delta) {
    refuse("select boundary edges and a nonzero extrusion")
  }
  let out = self.copy()
  let copies = Copies::new(self)
  let seen : Map[Int32, Unit] = Map([])
  for picked in selected {
    guard topology.edge(picked.0, picked.1) is Some(ei) else {
      refuse("invalid edge")
    }
    if seen.contains(ei) {
      refuse("duplicate edge")
    }
    seen[ei] = ()
    let edge = topology.edges[ei]
    if edge.second >= 0 {
      refuse("edge extrusion requires a boundary")
    }
    for v in [picked.0, picked.1] {
      copies.of(out, self, v, Some(delta)) |> ignore
    }
    let (a, b) = edge.along(edge.first)
    out.faces.push([b, a, copies.new_of[a], copies.new_of[b]])
  }
  copies.creases(out, self)
  out.finish_edit()
}

///|
/// The ends of the edge in the order that its face `f` has them.
fn Edge::along(self : Edge, f : Int32) -> (Int32, Int32) {
  if self.forward == (f == self.first) {
    (self.a, self.b)
  } else {
    (self.b, self.a)
  }
}

///|
/// The loops of free edges, each the way its faces are wound, from its lowest point.
pub fn Cage::boundary_loops(self : Cage) -> Array[Array[Int32]] raise FormError {
  self.boundary_loops_where(_ => true)
}

///|
/// The loops round the faces that are `active`.
fn Cage::boundary_loops_where(
  self : Cage,
  active : (Int32) -> Bool,
) -> Array[Array[Int32]] raise FormError {
  let next : Map[Int32, Int32] = Map([])
  for e in self.topology().edges {
    let at = e.sides().filter(active)
    guard at is [face] else { continue }
    let (a, b) = e.along(face)
    if next.contains(a) {
      refuse("branching boundary")
    }
    next[a] = b
  }
  let starts = next.keys().collect()
  starts.sort()
  let loops = []
  for start in starts {
    if !next.contains(start) {
      continue
    }
    let path = [start]
    let mut at = start
    while true {
      guard next.get(at) is Some(to) else { refuse("open boundary chain") }
      next.remove(at)
      if to == start {
        break
      }
      path.push(to)
      at = to
    }
    loops.push(path)
  }
  loops
}

///|
/// Close the opening at a point.
pub fn Cage::fill_hole(self : Cage, vertex : Int32) -> Edited raise FormError {
  for ring in self.boundary_loops() {
    if ring.contains(vertex) {
      return self.fill_boundaries([(ring[0], ring[1])], Automatic)
    }
  }
  refuse("pick a hole boundary")
}

///|
/// Join the two faces at an edge into one.
pub fn Cage::dissolve_edge(
  self : Cage,
  a : Int32,
  b : Int32,
) -> Edited raise FormError {
  let t = self.topology()
  guard t.edge(a, b) is Some(ei) else { refuse("invalid edge") }
  let e = t.edges[ei]
  if e.second < 0 {
    refuse("dissolve requires an interior edge")
  }
  let next : Map[Int32, Int32] = Map([])
  let mut start = @int.MAX_VALUE
  for fi in e.sides() {
    let f = self.faces[fi]
    for i, a in f {
      let b = f[(i + 1) % f.length()]
      if key(a, b) != key(e.a, e.b) {
        if next.contains(a) {
          refuse("faces share more than the dissolved edge")
        }
        next[a] = b
        start = @cmp.minimum(start, a)
      }
    }
  }
  let ring = [start]
  let mut at = start
  while true {
    guard next.get(at) is Some(to) else { refuse("invalid dissolved boundary") }
    next.remove(at)
    if to == start {
      break
    }
    ring.push(to)
    at = to
    if ring.length() > 32 {
      refuse("dissolved face exceeds 32 vertices")
    }
  }
  if !next.is_empty() {
    refuse("dissolved boundary has multiple loops")
  }
  let faces = []
  for i, f in self.faces {
    if i != e.first && i != e.second {
      faces.push(f)
    }
  }
  faces.push(ring)
  { ..self, faces, }.finish_edit()
}

///|
/// `edges`, and those between two of `points`: what goes when points are deleted.
pub fn Cage::with_edges_between(
  self : Cage,
  edges : Array[(Int32, Int32)],
  points : Array[Int32],
) -> Array[(Int32, Int32)] raise FormError {
  let at : Map[Int32, Unit] = Map([])
  for v in points {
    at[v] = ()
  }
  let picked : Map[Int64, Unit] = Map([])
  for e in edges {
    picked[key(e.0, e.1)] = ()
  }
  let out = edges.copy()
  for e in self.edges() {
    if at.contains(e.0) && at.contains(e.1) && !picked.contains(key(e.0, e.1)) {
      out.push(e)
    }
  }
  out
}

///|
/// Delete edges and join the faces on both sides. A point left with two edges goes, and its two
/// edges become one with the sharper crease of the two. Each of `points` must be left with no edge
/// or two, and goes. Every face that this changes must end with four sides.
pub fn Cage::delete_edges(
  self : Cage,
  edges : Array[(Int32, Int32)],
  points : Array[Int32],
) -> Edited raise FormError {
  if edges.is_empty() && points.is_empty() {
    refuse("select edges or points to delete")
  }
  let t = self.topology()
  let selected : Map[Int32, Unit] = Map([])
  for v in points {
    if v < 0 || v >= self.points.length() || selected.contains(v) {
      refuse("select distinct existing cage edges and points")
    }
    selected[v] = ()
  }
  let deleted : Map[Int64, Unit] = Map([])
  for e in edges {
    if t.edge(e.0, e.1) is None {
      refuse("select distinct existing cage edges and points")
    }
    deleted[key(e.0, e.1)] = ()
  }
  // How many edges each point keeps.
  let left = Array::make(self.points.length(), 0)
  for e in t.edges {
    if !deleted.contains(key(e.a, e.b)) {
      left[e.a] += 1
      left[e.b] += 1
    }
  }
  self.without_edges(t, edges, deleted, selected, left) catch {
    FormError(why) => {
      // Points on every corner of a face take all its edges, also those between two loops.
      for f in self.faces {
        if f.all(v => selected.contains(v)) && f.any(v => left[v] > 0) {
          let mut all = true
          for i, a in f {
            if !deleted.contains(key(a, f[(i + 1) % f.length()])) {
              all = false
            }
          }
          if all {
            refuse(
              "\{named(f)} are the corners of one face, so all its edges would go while others at these points stay; pick those other edges too, or one loop at a time",
            )
          }
        }
      }
      raise FormError(why)
    }
  }
}

///|
fn Cage::without_edges(
  self : Cage,
  t : Topology,
  edges : Array[(Int32, Int32)],
  deleted : Map[Int64, Unit],
  selected : Map[Int32, Unit],
  left : Array[Int32],
) -> Edited raise FormError {
  let merge = match Merge::across(self.faces, edges) {
    Ok(m) => m
    Err(NotInterior(a, b)) =>
      refuse(
        "edge \{a}-\{b} is on the Form's open boundary and has no second face to merge with; delete its face with Delete Faces",
      )
    Err(Duplicate | Branching(_) | Corners | Open | Hole) =>
      refuse("select distinct existing cage edges and points")
  }
  // The joined face that each face is in, by its lowest one.
  let owner = Array::make(self.faces.length(), -1)
  for group in merge.groups {
    for f in group {
      owner[f] = group[0]
    }
  }
  for e in t.edges {
    if e.second >= 0 &&
      owner[e.first] >= 0 &&
      owner[e.first] == owner[e.second] &&
      !deleted.contains(key(e.a, e.b)) {
      refuse(
        "edge \{e.a}-\{e.b} would be left inside the merged face; delete it as well, or fewer edges",
      )
    }
  }
  let merged : Map[Int32, Array[Int32]] = Map([])
  for group in merge.groups {
    merged[group[0]] = match merge.boundary(group, 1, @int.MAX_VALUE) {
      Ok(ring) => ring
      Err(Branching(v)) =>
        refuse(
          "the faces joined across these edges would meet at point \{v} without a shared edge; delete fewer edges",
        )
      Err(Hole) =>
        refuse(
          "the faces joined across these edges would surround another face or an opening; delete fewer edges",
        )
      Err(Corners) =>
        refuse(
          "deleting every edge of a closed piece would leave its merged face without a boundary",
        )
      Err(Duplicate | NotInterior(_) | Open) =>
        refuse("invalid merged boundary")
    }
  }
  let removed = Array::make(self.points.length(), false)
  for v, k in left {
    if selected.contains(v) {
      if !(k is (0 | 2)) {
        refuse(
          "point \{v} would keep \{k} of its edges; a point can go only when two or none stay",
        )
      }
      removed[v] = true
    }
  }
  for e in edges {
    for v in [e.0, e.1] {
      if left[v] == 2 {
        removed[v] = true
      }
    }
  }
  // A joined edge takes the larger sharpness of its parts; a part without a crease counts 0.
  let sharp : Map[Int64, Double] = Map([])
  for c in self.edge_creases {
    sharp[key(c.a, c.b)] = c.sharpness
  }
  let creases : Map[Int64, Double] = Map([])
  // The lowest part of each edge of the result. Its faces on both sides must find the same one:
  // otherwise two chains of edges would become one, and close a ring or an opening.
  let parts : Map[Int64, Int64] = Map([])
  let mut doubled = None
  let faces = []
  for fi, f in self.faces {
    let polygon = if owner[fi] < 0 {
      f
    } else {
      match merged.get(fi) {
        Some(ring) => ring
        None => continue
      }
    }
    let n = polygon.length()
    let face = polygon.filter(v => !removed[v])
    if (owner[fi] >= 0 || face.length() != n) && face.length() != 4 {
      refuse(
        "this would leave a face with \{face.length()} sides at \{named(if face.is_empty() { polygon } else { face })}; every changed face must end with four sides",
      )
    }
    let mut first = 0
    while removed[polygon[first]] {
      first += 1
    }
    let mut from = polygon[first]
    let mut weight : Double? = None
    let mut part : Int64? = None
    for step in 1..<=n {
      let a = polygon[(first + step - 1) % n]
      let b = polygon[(first + step) % n]
      let k = key(a, b)
      if sharp.get(k) is Some(s) {
        weight = match weight {
          Some(w) if w > s => weight
          _ => Some(s)
        }
      }
      let lowest = match part {
        Some(p) => @cmp.minimum(p, k)
        None => k
      }
      part = Some(lowest)
      if !removed[b] {
        let whole = key(from, b)
        match parts.get(whole) {
          Some(other) => if other != lowest { doubled = Some(whole) }
          None => parts[whole] = lowest
        }
        if weight is Some(s) {
          creases[whole] = s
        }
        weight = None
        from = b
        part = None
      }
    }
    faces.push(face)
  }
  if doubled is Some(k) {
    let (a, b) = ends(k)
    refuse(
      "points \{a} and \{b} would be joined by two separate edges; keep at least one more loop between them",
    )
  }
  { ..self, faces, edge_creases: creases_of(creases), }.finish_edit()
}

///|
/// The two points of an edge from its key.
fn ends(k : Int64) -> (Int32, Int32) {
  ((k >> 32).to_int(), k.to_int())
}

///|
fn creases_of(weights : Map[Int64, Double]) -> Array[EdgeCrease] {
  sorted_keys(weights).map(k => {
    let (a, b) = ends(k)
    { a, b, sharpness: weights.get(k).unwrap_or(0.0), }
  })
}

///|
fn corners_of(weights : Map[Int32, Double]) -> Array[VertexCrease] {
  let at = weights.keys().collect()
  at.sort()
  at.map(vertex => { vertex, sharpness: weights.get(vertex).unwrap_or(0.0), })
}

///|
/// Keep the sharper of two creases that fall together.
fn[K : Hash + Eq] sharpen(
  weights : Map[K, Double],
  at : K,
  sharpness : Double,
) -> Unit {
  if !(weights.get(at) is Some(w) && w >= sharpness) {
    weights[at] = sharpness
  }
}

///|
/// Make some points one, in their middle; it has the lowest one's number.
pub fn Cage::weld(
  self : Cage,
  selected : Array[Int32],
) -> Edited raise FormError {
  self.validate()
  let set = selected.copy()
  set.sort()
  set.dedup()
  if set.length() < 2 || set.length() != selected.length() {
    refuse("weld requires at least two distinct vertices")
  }
  let at = set[0]
  let center = centroid(set.map(id => self.point(id)))
  let one = v => if set.binary_search(v) is Ok(_) { at } else { v }
  let out = self.copy()
  out.points[at] = center
  out.faces.clear()
  for f in self.faces {
    let f = f.map(one)
    f.dedup()
    if f[0] == f[f.length() - 1] {
      f.pop() |> ignore
    }
    if f.length() >= 3 {
      out.faces.push(f)
    }
  }
  let edges : Map[Int64, Double] = Map([])
  for c in self.edge_creases {
    let a = one(c.a)
    let b = one(c.b)
    if a != b {
      sharpen(edges, key(a, b), c.sharpness)
    }
  }
  let corners : Map[Int32, Double] = Map([])
  for c in self.vertex_creases {
    sharpen(corners, one(c.vertex), c.sharpness)
  }
  {
    ..out,
    edge_creases: creases_of(edges),
    vertex_creases: corners_of(corners),
  }.finish_edit()
}

///|
/// Take faces off the rest as a piece of their own, where they are.
pub fn Cage::unweld(
  self : Cage,
  selected : Array[Int32],
) -> Edited raise FormError {
  self.validate()
  let selected = self.selected_faces(selected)
  let out = self.copy()
  let copies = Copies::new(self)
  for fi, f in self.faces {
    if selected[fi] {
      out.faces[fi] = f.map(v => copies.of(out, self, v, None))
    }
  }
  copies.creases(out, self)
  out.finish_edit()
}

///|
/// Each point moved along the normal of the faces round it, the larger faces counting more.
fn offset_controls(
  cage : Cage,
  distance : Double,
) -> Array[@values.Vec3] raise FormError {
  let normals = Array::make(cage.points.length(), @values.vec3(0, 0, 0))
  for f in cage.faces {
    let origin = cage.points[f[0]]
    let mut last = cage.points[f[1]] - origin
    let mut normal = @values.vec3(0, 0, 0)
    for i in 2..<f.length() {
      let next = cage.points[f[i]] - origin
      normal = normal + last.cross(next)
      last = next
    }
    for v in f {
      normals[v] = normals[v] + normal
    }
  }
  let out = []
  for v, p in cage.points {
    match unit(normals[v]) {
      Some(n) => out.push(p + n.scale(distance))
      None => misfit("undefined vertex normal")
    }
  }
  out
}

///|
/// An open sheet made a closed body: the sheet, a copy `distance` away, and walls between them,
/// with their rims sharp when asked for.
pub fn Cage::thicken(
  self : Cage,
  distance : Double,
  sharp : Bool,
) -> Edited raise FormError {
  self.validate()
  if self.faces.any(f => f.length() != 4) {
    refuse("thicken requires a quad control cage")
  }
  if !distance.is_finite() ||
    distance.abs() < 1.0e-6 ||
    distance.abs() > 10000.0 {
    refuse("thickness must be finite, nonzero and within 10000 mm")
  }
  let loops = self.boundary_loops()
  if loops.is_empty() {
    refuse("thicken requires an open sheet")
  }
  let mut walls = 0
  for ring in loops {
    walls += ring.length()
  }
  if self.points.length() * 2 > MAX_POINTS ||
    self.faces.length() * 2 + walls > MAX_FACES {
    refuse("thickened cage exceeds the editing budget")
  }
  let n = self.points.length()
  let out = self.copy()
  out.points.append(offset_controls(self, distance))
  for c in self.vertex_creases {
    out.vertex_creases.push({ vertex: c.vertex + n, sharpness: c.sharpness, })
  }
  for c in self.edge_creases {
    out.edge_creases.push({ a: c.a + n, b: c.b + n, sharpness: c.sharpness, })
  }
  // For a positive thickness the sheet is the lower side.
  let below = distance > 0.0
  if below {
    for f in out.faces {
      f.rev_in_place()
    }
  }
  let add = (f : Array[Int32]) => {
    if !below {
      f.rev_in_place()
    }
    out.faces.push(f)
  }
  for f in self.faces {
    add(f.map(v => v + n))
  }
  let rims : Map[Int64, Unit] = Map([])
  for ring in loops {
    for i, a in ring {
      let b = ring[(i + 1) % ring.length()]
      add([a, b, b + n, a + n])
      rims[key(a, b)] = ()
      rims[key(a + n, b + n)] = ()
    }
  }
  if sharp {
    out.edge_creases.retain(c => !rims.contains(key(c.a, c.b)))
    for k in sorted_keys(rims) {
      let (a, b) = ends(k)
      out.edge_creases.push({ a, b, sharpness: FOR_GOOD, })
    }
  }
  out.finish_edit()
}
