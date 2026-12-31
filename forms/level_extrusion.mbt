// Extrusions of a cage at a level of its refinement: the faces and points it had keep their numbers.
// Ported from `solidcore/crates/solidcore-forms/src/form_cage/extrusion.rs` and from
// `stable_extrusion.rs`, `hierarchy/extrusion.rs` and `hierarchy/extrusion/mirror.rs` of
// `crates/feature-forms/src`.

///|
const MAX_EXTRUSIONS : Int32 = 32

///|
/// An extrusion of cells of a cage or of free edges.
#derive(Eq)
pub(all) struct LevelExtrusion {
  level : Int32
  /// The number of the first point it adds.
  first_vertex : Int32
  /// The cells of each face that was extruded, in the order of the faces.
  cells : Array[Array[Int32]]
  /// The free edges that were, in their order.
  edges : Array[(Int32, Int32)]
  delta : @values.Vec3
  /// The move of each of `cells` where they differ.
  face_offsets : Array[@values.Vec3]
  /// The move of each of `edges` where they differ.
  edge_offsets : Array[@values.Vec3]
  details : Array[Detail]
  sharpness : LevelSharpness?
}

///|
/// A new face beside the cap and its edge there.
priv struct Wall {
  face : Int32
  cap : (Int32, Int32)
}

///|
priv struct Extruded {
  cage : Cage
  /// The point of the cap that belongs to each point extruded: itself inside a region.
  cap : Map[Int32, Int32]
  walls : Array[Wall]
}

///|
/// The edges of some faces that only one of them has, in the direction it has them.
fn rim_of(faces : Array[Array[Int32]]) -> Array[(Int32, Int32)] {
  let rim : Map[Int64, (Int32, Int32)?] = Map([])
  for face in faces {
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      let k = key(a, b)
      rim[k] = if rim.contains(k) { None } else { Some((a, b)) }
    }
  }
  sorted_keys(rim).filter_map(k => rim.get(k).unwrap_or(None))
}

///|
/// Pull `selected` faces, or else free `edges`, away by `delta`. Without a `delta` the points stay
/// where they are.
fn Cage::extrude(
  self : Cage,
  selected : Array[Int32],
  edges : Array[(Int32, Int32)],
  delta : @values.Vec3?,
) -> Extruded raise FormError {
  self.validate()
  if self.faces.any(f => f.length() != 4) {
    misfit("stable extrusion requires an all-quad evaluator")
  }
  if delta is Some(d) && !moves(d) {
    misfit("extrusion needs a finite nonzero displacement")
  }
  let by_faces = !selected.is_empty()
  let vertices : Map[Int32, Unit] = Map([])
  let chosen : Map[Int32, Unit] = Map([])
  let rim = if by_faces {
    for id in selected {
      if id < 0 || id >= self.faces.length() || chosen.contains(id) {
        misfit("select distinct existing faces")
      }
      chosen[id] = ()
      for v in self.faces[id] {
        vertices[v] = ()
      }
    }
    rim_of(selected.map(id => self.faces[id]))
  } else {
    if edges.is_empty() || edges.length() > self.points.length() {
      misfit("select distinct free evaluator edges to extrude")
    }
    let keys = edges.map(e => key(e.0, e.1))
    keys.sort()
    keys.dedup()
    if keys.length() != edges.length() {
      misfit("duplicate extrusion edge")
    }
    let free : Map[Int64, (Int32, Int32)] = Map([])
    for e in rim_of(self.faces) {
      free[key(e.0, e.1)] = e
    }
    let rim = []
    for k in keys {
      guard free.get(k) is Some(e) else {
        misfit("extrusion requires a true free evaluator edge")
      }
      rim.push(e)
      vertices[e.0] = ()
      vertices[e.1] = ()
    }
    rim
  }
  let at_rim : Map[Int32, Int32] = Map([])
  for e in rim {
    for v in [e.0, e.1] {
      let degree = at_rim.get(v).unwrap_or(0) + 1
      if by_faces && degree > 2 {
        misfit("extrusion selection has disconnected fans at a control")
      }
      at_rim[v] = degree
    }
  }
  if self.points.length() + at_rim.length() > MAX_POINTS ||
    self.faces.length() + rim.length() > MAX_FACES {
    misfit("editable cage budget exceeded")
  }
  if by_faces {
    for id, face in self.faces {
      if !chosen.contains(id) &&
        face.any(v => vertices.contains(v) && !at_rim.contains(v)) {
        misfit("extrusion selection branches at a control")
      }
    }
  }
  let points = self.points.copy()
  let faces = self.faces.copy()
  let cap : Map[Int32, Int32] = Map([])
  let order = vertices.keys().to_array()
  order.sort()
  for v in order {
    let point = match delta {
      Some(d) => displaced(self.points[v], d)
      None => self.points[v]
    }
    if at_rim.contains(v) {
      cap[v] = points.length()
      points.push(point)
    } else {
      cap[v] = v
      points[v] = point
    }
  }
  let capped = (v : Int32) => cap.get(v).unwrap_or(v)
  for id in selected {
    faces[id] = faces[id].map(capped)
  }
  let walls = []
  for e in rim {
    let (a, b) = e
    let (u, v) = (capped(a), capped(b))
    walls.push({ face: faces.length(), cap: (u, v), })
    faces.push(if by_faces { [a, b, v, u] } else { [b, a, u, v] })
  }
  let cage = Cage::new(points, faces)
  let known = cage.edge_set()
  let sharp : Map[Int64, Double] = Map([])
  for c in self.edge_creases {
    if known.contains(key(c.a, c.b)) {
      sharp[key(c.a, c.b)] = c.sharpness
    }
    if cap.get(c.a) is Some(a) &&
      cap.get(c.b) is Some(b) &&
      known.contains(key(a, b)) {
      sharp[key(a, b)] = c.sharpness
    }
  }
  let vertex_creases = self.vertex_creases.copy()
  for c in self.vertex_creases {
    if cap.get(c.vertex) is Some(vertex) && vertex != c.vertex {
      vertex_creases.push({ vertex, sharpness: c.sharpness, })
    }
  }
  vertex_creases.sort_by((a, b) => a.vertex.compare(b.vertex))
  let cage = { ..cage, edge_creases: creases_of(sharp), vertex_creases, }
  cage.validate()
  { cage, cap, walls, }
}

///|
/// The most walls it adds.
fn LevelExtrusion::wall_bound(self : LevelExtrusion) -> Int64 {
  self.cells.fold(init=self.edges.length().to_int64(), (sum, cells) => {
    sum + cells.length().to_int64() * 4
  })
}

///|
/// Do it to the cage of its level; with `influence` its own move is left out.
fn LevelExtrusion::replay(
  self : LevelExtrusion,
  cage : Cage,
  influence : Bool,
) -> Extruded raise FormError {
  let wrong = "invalid hierarchical extrusion topology"
  if self.first_vertex != cage.points.length() ||
    self.cells.is_empty() == self.edges.is_empty() ||
    (
      !self.face_offsets.is_empty() &&
      self.face_offsets.length() != self.cells.length()
    ) ||
    (
      !self.edge_offsets.is_empty() &&
      self.edge_offsets.length() != self.edges.length()
    ) ||
    self.cells.length() > MAX_LEAVES ||
    self.cells.any(c => c.is_empty()) ||
    self.wall_bound() > 4 * MAX_EVAL_FACES.to_int64() {
    refuse(wrong)
  }
  let selected = self.cells.flatten()
  if selected.length() > cage.faces.length() {
    refuse(wrong)
  }
  let several = !self.face_offsets.is_empty() || !self.edge_offsets.is_empty()
  let result = cage.extrude(
    selected,
    self.edges,
    if influence || several {
      None
    } else {
      Some(self.delta)
    },
  )
  if result.walls.is_empty() {
    refuse("extrusion needs a region with a boundary")
  }
  if influence || !several {
    return result
  }
  // Each control of the cap by the move of the region it is in.
  let by_vertex : Map[Int32, @values.Vec3] = Map([])
  let assign = (vertices : Array[Int32], delta : @values.Vec3) => {
    if !moves(delta) {
      refuse("extrusion needs a finite nonzero displacement")
    }
    for v in vertices {
      if by_vertex.get(v) is Some(prior) && prior != delta {
        refuse("connected extrusion regions must agree at shared controls")
      }
      by_vertex[v] = delta
    }
  }
  for i, delta in self.face_offsets {
    for id in self.cells[i] {
      assign(cage.faces[id], delta)
    }
  }
  for i, delta in self.edge_offsets {
    assign([self.edges[i].0, self.edges[i].1], delta)
  }
  let points = result.cage.points.copy()
  for source, at in result.cap {
    guard by_vertex.get(source) is Some(delta) else {
      refuse("missing extrusion control displacement")
    }
    points[at] = displaced(points[at], delta)
  }
  let cage = { ..result.cage, points, }
  cage.validate()
  { ..result, cage, }
}

///|
/// The places of the cells after it: the caps and the walls are faces of their own, numbered on
/// from `charts`.
fn LevelExtrusion::rechart(
  self : LevelExtrusion,
  tags : Array[Tag],
  charts : Int32,
  walls : Array[Wall],
) -> (Array[Tag], Int32) raise FormError {
  let tags = tags.copy()
  let mut charts = charts
  for cells in self.cells {
    let mut source = -1
    for i, cell in cells {
      guard cell >= 0 && tags.get(cell) is Some(tag) else {
        refuse("missing extrusion source cell")
      }
      if i == 0 {
        source = tag.root
      }
      if tag.root != source {
        refuse("extrusion chart crosses distinct source patches")
      }
      tags[cell] = { ..tag, root: charts, }
    }
    charts += 1
  }
  let step = GRID >> self.level
  for wall in walls {
    if wall.face != tags.length() {
      refuse("extrusion wall order disagrees with evaluator")
    }
    tags.push({
      root: charts,
      uv: [(0, 0), (step, 0), (step, step), (0, step)],
    })
    charts += 1
  }
  (tags, charts)
}

///|
/// Pull faces away with walls round them, which start at the present level. With a `symmetry` their
/// images move too: the first face picked of a region says how.
pub fn Hierarchy::extrude_faces(
  self : Hierarchy,
  selected : Array[Int32],
  delta : @values.Vec3,
  symmetry? : Symmetry,
) -> Hierarchy raise FormError {
  self.check_no_trim_wall()
  if self.extrusions.length() >= MAX_EXTRUSIONS ||
    !self.dissolved_edges.is_empty() {
    refuse(
      "hierarchical extrusion requires undissolved faces within the operation budget",
    )
  }
  let wrong = "select distinct active logical faces to extrude"
  let distinct = selected.copy()
  distinct.sort()
  distinct.dedup()
  if selected.is_empty() ||
    selected.length() > self.leaves.length() ||
    distinct.length() != selected.length() {
    refuse(wrong)
  }
  let layout = self.raw_layout()
  let faces = match symmetry {
    Some(s) => {
      let all = s.mirror_face_selection(layout.faces, selected)
      all.sort()
      all
    }
    None => distinct
  }
  let cells : Map[Int32, Array[Int32]] = Map([])
  for id in faces {
    if id < 0 ||
      id >= self.leaves.length() ||
      !self.leaves[id].active ||
      cells.contains(id) {
      refuse(wrong)
    }
    cells[id] = []
  }
  for cell, owner in layout.owners {
    if owner >= 0 && cells.get(owner) is Some(group) {
      group.push(cell)
    }
  }
  let cage = self.evaluate()
  let groups = faces.map(id => cells.get(id).unwrap_or([]))
  let (delta, face_offsets) = match symmetry {
    Some(s) => {
      s.validate_reflection(cage)
      s.offsets(
        groups.map(cells => cells.map(c => cage.faces[c]).flatten()),
        selected.map(id => faces.search(id).unwrap_or(0)),
        delta,
      )
    }
    None => (delta, [])
  }
  self.with_extrusion(
    cage,
    {
      level: self.depth,
      first_vertex: cage.points.length(),
      cells: groups,
      edges: [],
      delta,
      face_offsets,
      edge_offsets: [],
      details: [],
      sharpness: None,
    },
    faces,
  ).0
}

///|
/// Pull free edges away, a wall behind each. Gives the moved edges too.
pub fn Hierarchy::extrude_edges(
  self : Hierarchy,
  selected : Array[(Int32, Int32)],
  delta : @values.Vec3,
  symmetry? : Symmetry,
) -> (Hierarchy, Array[(Int32, Int32)]) raise FormError {
  self.check_no_trim_wall()
  if self.extrusions.length() >= MAX_EXTRUSIONS ||
    selected.is_empty() ||
    selected.length() > MAX_LEAVES {
    refuse("select free logical edges within the extrusion operation budget")
  }
  let layout = self.layout()
  let requested = []
  let unique : Map[Int64, Unit] = Map([])
  let mirrored : Map[Int64, Unit] = Map([])
  for e in selected {
    guard layout.path(e.0, e.1) is Some(path) else {
      refuse("select existing logical boundary edges to extrude")
    }
    for i in 1..<path.length() {
      let k = key(path[i - 1], path[i])
      if unique.contains(k) {
        refuse("duplicate logical edge extrusion")
      }
      unique[k] = ()
      requested.push(k)
    }
    if symmetry is Some(s) {
      let mut image = path
      for _ in 1..<s.order() {
        let next = []
        for v in image {
          next.push(s.image(v))
        }
        image = next
        guard layout.path(image[0], image[image.length() - 1]) is Some(partner) else {
          refuse("the reflected edge is not a logical boundary")
        }
        if partner != image && partner != image.rev() {
          refuse("the reflected path has a different subdivision")
        }
        for i in 1..<image.length() {
          mirrored[key(image[i - 1], image[i])] = ()
        }
      }
    }
  }
  let cage = self.evaluate()
  for k in mirrored.keys() {
    unique[k] = ()
  }
  let keys = sorted_keys(unique)
  let edges = keys.map(ends)
  let (delta, edge_offsets) = match symmetry {
    Some(s) => {
      s.validate_reflection(cage)
      s.offsets(
        edges.map(e => [e.0, e.1]),
        requested.map(k => keys.search(k).unwrap_or(0)),
        delta,
      )
    }
    None => (delta, [])
  }
  self.with_extrusion(
    cage,
    {
      level: self.depth,
      first_vertex: cage.points.length(),
      cells: [],
      edges,
      delta,
      face_offsets: [],
      edge_offsets,
      details: [],
      sharpness: None,
    },
    [],
  )
}

///|
/// With one more extrusion of its finest cage, which `caps` are the leaves of. Gives the edges at
/// its front too.
fn Hierarchy::with_extrusion(
  self : Hierarchy,
  cage : Cage,
  operation : LevelExtrusion,
  caps : Array[Int32],
) -> (Hierarchy, Array[(Int32, Int32)]) raise FormError {
  let (_, tags, _) = self.tags_at(self.depth)
  let mut charts = 0
  for tag in tags {
    charts = @cmp.maximum(charts, tag.root + 1)
  }
  let result = operation.replay(cage, false)
  if self.leaves.length() + result.walls.length() > MAX_LEAVES {
    refuse("hierarchical extrusion leaf budget exceeded")
  }
  let leaves = self.leaves.copy()
  for i, id in caps {
    leaves[id] = { ..leaves[id], root: charts + i, }
  }
  let step = GRID >> self.depth
  for i in 0..<result.walls.length() {
    leaves.push({
      root: charts + caps.length() + i,
      domain: (0, 0, step, step),
      active: true,
    })
  }
  let out = { ..self, leaves, extrusions: [..self.extrusions, operation], }.with_corners(
    "missing extruded logical corner",
  )
  out.layout() |> ignore
  (out, result.walls.map(wall => ends(key(wall.cap.0, wall.cap.1))))
}

///|
/// The move of each region of an extrusion, whose points `regions` has. Regions that share a point
/// move alike; those requested by `delta`, their images by its image. One that meets its own image
/// moves along the mirror plane or the axis. Gives one move, and all where they differ.
fn Symmetry::offsets(
  self : Symmetry,
  regions : Array[Array[Int32]],
  requested : Array[Int32],
  delta : @values.Vec3,
) -> (@values.Vec3, Array[@values.Vec3]) raise FormError {
  let at_vertex : Map[Int32, Array[Int32]] = Map([])
  for i, vertices in regions {
    for v in vertices {
      match at_vertex.get(v) {
        Some(at) => at.push(i)
        None => at_vertex[v] = [i]
      }
    }
  }
  // Each region and point by the first region that it hangs together with.
  let group = Array::make(regions.length(), -1)
  let of_vertex : Map[Int32, Int32] = Map([])
  for start in 0..<regions.length() {
    if group[start] >= 0 {
      continue
    }
    let pending = [start]
    while pending.pop() is Some(i) {
      if group[i] >= 0 {
        continue
      }
      group[i] = start
      for v in regions[i] {
        if !of_vertex.contains(v) {
          of_vertex[v] = start
          pending.append(at_vertex.get(v).unwrap_or([]))
        }
      }
    }
  }
  let map = self.map()
  let moved : Map[Int32, @values.Vec3] = Map([])
  for i in requested {
    let own = group[i]
    if moved.contains(own) {
      continue
    }
    let mut copy = @int.MAX_VALUE
    for v in regions[own] {
      copy = @cmp.minimum(copy, v)
    }
    let images = [own]
    for _ in 1..<self.order() {
      copy = self.image(copy)
      guard of_vertex.get(copy) is Some(image) else {
        refuse("incomplete mirrored extrusion region")
      }
      images.push(image)
    }
    if images[1:].iter().all(image => image != own) {
      for steps, image in images {
        moved[image] = map.vector(delta, steps)
      }
      continue
    }
    guard map.along(delta) is Some(along) else {
      refuse(
        if map is Mirror(_) {
          "an extrusion joined at the mirror plane needs displacement along the plane"
        } else {
          "an extrusion joined around the axis needs displacement along the axis"
        },
      )
    }
    for image in images {
      moved[image] = along
    }
  }
  let out = []
  for own in group {
    guard moved.get(own) is Some(delta) else {
      refuse("missing mirrored extrusion displacement")
    }
    out.push(delta)
  }
  guard out is [first, ..] else { refuse("empty mirrored extrusion") }
  if out.all(d => d == first) {
    (first, [])
  } else {
    (first, out)
  }
}
