// A cage with local refinement: faces divided in part, details at each level of subdivision and
// extrusions done on a level, replayed in their order. Ported from
// `crates/feature-forms/src/hierarchy.rs`.

///|
/// How often a face can be halved along each side.
pub const MAX_DEPTH : Int32 = 4

///|
/// The finest grid on a face of the base, in steps along a side.
const GRID : Int32 = 16

///|
const MAX_LEAVES : Int32 = 10000

///|
/// A part of a face of the base cage, or of a wall or cap of an extrusion. Its number never changes;
/// one that is divided or deleted is no longer active.
#derive(Eq)
pub(all) struct Leaf {
  root : Int32
  /// `u0, v0, u1, v1` on the grid of the face.
  domain : (Int32, Int32, Int32, Int32)
  active : Bool
}

///|
/// How far an edit moved a point of a level.
#derive(Eq)
pub(all) struct Detail {
  vertex : Int32
  delta : @values.Vec3
}

///|
/// The creases set at a level; zero takes away one that comes from the level before.
#derive(Eq)
pub(all) struct LevelSharpness {
  level : Int32
  edges : Array[EdgeCrease]
  vertices : Array[VertexCrease]
}

///|
/// Its arrays are never changed in place.
#derive(Eq)
pub(all) struct Hierarchy {
  base : Cage
  depth : Int32
  leaves : Array[Leaf]
  /// The details of each level, the base at first.
  details : Array[Array[Detail]]
  /// The points that can be picked and the level each is edited at, by their numbers in order.
  controls : Array[(Int32, Int32)]
  sharpness : Array[LevelSharpness]
  /// Edges taken away from between two faces without a change of shape.
  dissolved_edges : Array[(Int32, Int32)]
  /// By level, those of a level in their order.
  extrusions : Array[LevelExtrusion]
  /// The faces that close openings, by their numbers.
  quad_caps : Array[QuadCap]
  /// The numbers of those that were taken away, in order.
  retired_quad_caps : Array[Int32]
  /// The leaves that another Form has since this one was taken apart, in order. They still give
  /// their neighbours corners.
  detached_leaves : Array[Int32]
  collapse : Collapse?
  /// A wall on a side of a hole.
  trim_wall : TrimWall?
}

///|
/// The face of the base, wall or cap that a cell of the finest cage lies on and the grid places of
/// its corners there.
priv struct Tag {
  root : Int32
  uv : Array[(Int32, Int32)]
}

///|
/// What can be picked on a refined cage.
priv struct Layout {
  /// Of each leaf its corners; none for one that isn't active.
  faces : Array[Array[Int32]]
  /// The leaf that each cell of the finest cage is of, -1 where it is deleted.
  owners : Array[Int32]
  /// The points of the finest cage along each edge, from its lower end, in the order of the edges.
  paths : Array[(Int64, Array[Int32])]
}

///|
fn Layout::path(self : Layout, a : Int32, b : Int32) -> Array[Int32]? {
  match self.paths.binary_search_by(p => p.0.compare(key(a, b))) {
    Ok(i) => Some(self.paths[i].1)
    Err(_) => None
  }
}

///|
/// Where the points of the finest cage lie on their faces.
priv struct Locations {
  at : Map[Int32, Int32]
  tags : Array[Tag]
  /// How many points each level has.
  counts : Array[Int32]
}

///|
fn grid_key(root : Int32, u : Int32, v : Int32) -> Int32 {
  root * 289 + u * 17 + v
}

///|
fn from_grid_key(key : Int32) -> (Int32, Int32, Int32) {
  (key / 289, key % 289 / 17, key % 17)
}

///|
fn Locations::find(
  self : Locations,
  root : Int32,
  u : Int32,
  v : Int32,
  missing : String,
) -> Int32 raise FormError {
  guard u >= 0 &&
    v >= 0 &&
    u <= GRID &&
    v <= GRID &&
    root >= 0 &&
    root <= MAX_EVAL_FACES &&
    self.at.get(grid_key(root, u, v)) is Some(vertex) else {
    refuse(missing)
  }
  vertex
}

///|
/// The level a point first appears at.
fn Locations::level(
  self : Locations,
  vertex : Int32,
  missing : String,
) -> Int32 raise FormError {
  for level, n in self.counts {
    if vertex < n {
      return level
    }
  }
  refuse(missing)
}

///|
fn Leaf::is_proper(self : Leaf) -> Bool {
  let (u, v, x, y) = self.domain
  u >= 0 && v >= 0 && u < x && v < y && x <= GRID && y <= GRID
}

///|
fn Leaf::corners(self : Leaf) -> Array[(Int32, Int32)] {
  let (u, v, x, y) = self.domain
  [(u, v), (x, v), (x, y), (u, y)]
}

///|
pub fn Hierarchy::new(base : Cage) -> Hierarchy raise FormError {
  base.validate()
  if base.faces.any(f => f.length() != 4) {
    refuse("local refinement requires quad base patches")
  }
  {
    base,
    depth: 0,
    leaves: base.faces.mapi((root, _) => {
      root,
      domain: (0, 0, GRID, GRID),
      active: true,
    }),
    details: [[]],
    controls: base.points.mapi((v, _) => (v, 0)),
    sharpness: [],
    dissolved_edges: [],
    extrusions: [],
    quad_caps: [],
    retired_quad_caps: [],
    detached_leaves: [],
    collapse: None,
    trim_wall: None,
  }
}

///|
/// The level a point is edited at; `None` for one that can't be picked.
pub fn Hierarchy::control(self : Hierarchy, vertex : Int32) -> Int32? {
  match self.controls.binary_search_by(c => c.0.compare(vertex)) {
    Ok(i) => Some(self.controls[i].1)
    Err(_) => None
  }
}

///|
/// The finest cage.
pub fn Hierarchy::evaluate(self : Hierarchy) -> Cage raise FormError {
  self.evaluate_at(self.depth)
}

///|
/// The most faces the cage has at any step, before any is made.
fn Hierarchy::face_bound(self : Hierarchy) -> Int64 {
  let mut faces = self.base.faces.length().to_int64()
  for level in 0..<=self.depth {
    if level != 0 {
      faces = faces * 4
    }
    for operation in self.extrusions {
      if operation.level == level {
        faces = faces + operation.wall_bound()
      }
    }
    if faces > MAX_EVAL_FACES.to_int64() {
      break
    }
  }
  faces
}

///|
/// The levels and sizes are those an edit gives; asked before a level is made.
fn Hierarchy::check(self : Hierarchy) -> Unit raise FormError {
  if self.depth < 0 ||
    self.depth > MAX_DEPTH ||
    self.details.length() != self.depth + 1 ||
    self.leaves.length() > MAX_LEAVES {
    refuse("hierarchical refinement budget exceeded")
  }
  self.check_quad_caps()
  self.check_detached()
  if self.sharpness.length() > self.depth + 1 ||
    self.sharpness.any(s => s.level < 0 || s.level > self.depth) {
    refuse("invalid hierarchical crease levels")
  }
  for i in 1..<self.sharpness.length() {
    if self.sharpness[i - 1].level >= self.sharpness[i].level {
      refuse("invalid hierarchical crease levels")
    }
  }
  if self.extrusions.length() > MAX_EXTRUSIONS ||
    self.extrusions.any(op => {
      op.level < 0 ||
      op.level > self.depth ||
      (op.sharpness is Some(s) && s.level != op.level)
    }) {
    refuse("invalid hierarchical extrusion levels")
  }
  for i in 1..<self.extrusions.length() {
    if self.extrusions[i - 1].level > self.extrusions[i].level {
      refuse("invalid hierarchical extrusion levels")
    }
  }
  if self.face_bound() > MAX_EVAL_FACES.to_int64() {
    refuse("empty cage or mesh budget exceeded")
  }
}

///|
/// The cage at a level, with what was done to it there.
pub fn Hierarchy::evaluate_at(
  self : Hierarchy,
  depth : Int32,
) -> Cage raise FormError {
  self.base.validate()
  if self.base.faces.any(f => f.length() != 4) {
    refuse("hierarchical base patches must be quads")
  }
  self.check()
  if depth < 0 || depth > self.depth {
    refuse("hierarchical refinement budget exceeded")
  }
  let mut cage = self.base
  for level in 0..<=depth {
    cage = cage.with_details(self.details[level])
    cage = cage.with_sharpness(self.sharpness_at(level))
    for operation in self.extrusions {
      if operation.level == level {
        cage = operation.replay(cage, false).cage
        cage = cage.with_details(operation.details)
        cage = cage.with_sharpness(operation.sharpness)
      }
    }
    if level < depth {
      cage = cage.refined(1)
    }
  }
  cage
}

///|
fn Hierarchy::sharpness_at(self : Hierarchy, level : Int32) -> LevelSharpness? {
  self.sharpness.iter().find_first(s => s.level == level)
}

///|
fn Cage::with_details(
  self : Cage,
  details : Array[Detail],
) -> Cage raise FormError {
  if details.is_empty() {
    self.validate()
    return self
  }
  if details.length() > self.points.length() {
    refuse("hierarchical detail budget exceeded")
  }
  let points = self.points.copy()
  let seen : Map[Int32, Unit] = Map([])
  for d in details {
    if seen.contains(d.vertex) || !d.delta.is_finite() {
      refuse("invalid hierarchical detail")
    }
    seen[d.vertex] = ()
    if d.vertex < 0 || d.vertex >= points.length() {
      refuse("invalid hierarchical control")
    }
    points[d.vertex] = points[d.vertex] + d.delta
  }
  let cage = { ..self, points, }
  cage.validate()
  cage
}

///|
/// The edges of the cage by their ends.
fn Cage::edge_set(self : Cage) -> Map[Int64, Unit] {
  let edges : Map[Int64, Unit] = Map([])
  for f in self.faces {
    for i, a in f {
      edges[key(a, f[(i + 1) % f.length()])] = ()
    }
  }
  edges
}

///|
fn Cage::with_sharpness(
  self : Cage,
  sharpness : LevelSharpness?,
) -> Cage raise FormError {
  guard sharpness is Some(sharpness) else { return self }
  let known = self.edge_set()
  let edges : Map[Int64, Double] = Map([])
  let vertices : Map[Int32, Double] = Map([])
  for c in sharpness.edges {
    let k = key(c.a, c.b)
    if !known.contains(k) || !is_sharpness(c.sharpness) || edges.contains(k) {
      refuse("invalid hierarchical edge crease")
    }
    edges[k] = c.sharpness
  }
  for c in sharpness.vertices {
    if c.vertex < 0 ||
      c.vertex >= self.points.length() ||
      !is_sharpness(c.sharpness) ||
      vertices.contains(c.vertex) {
      refuse("invalid hierarchical vertex crease")
    }
    vertices[c.vertex] = c.sharpness
  }
  for c in self.edge_creases {
    let k = key(c.a, c.b)
    if !edges.contains(k) {
      edges[k] = c.sharpness
    }
  }
  for c in self.vertex_creases {
    if !vertices.contains(c.vertex) {
      vertices[c.vertex] = c.sharpness
    }
  }
  {
    ..self,
    edge_creases: edge_creases_of(edges),
    vertex_creases: vertex_creases_of(vertices),
  }
}

///|
/// The creases that aren't zero, in the order of their edges.
fn edge_creases_of(sharp : Map[Int64, Double]) -> Array[EdgeCrease] {
  let out = []
  for k in sorted_keys(sharp) {
    if sharp.get(k) is Some(sharpness) && sharpness > 0.0 {
      let (a, b) = ends(k)
      out.push({ a, b, sharpness, })
    }
  }
  out
}

///|
fn vertex_creases_of(sharp : Map[Int32, Double]) -> Array[VertexCrease] {
  let out = []
  let at = sharp.keys().to_array()
  at.sort()
  for vertex in at {
    if sharp.get(vertex) is Some(sharpness) && sharpness > 0.0 {
      out.push({ vertex, sharpness, })
    }
  }
  out
}

///|
/// Keep the changes of the finest cage: its points as details and its creases, without a change of
/// the levels before.
pub fn Hierarchy::with_evaluator(
  self : Hierarchy,
  cage : Cage,
) -> Hierarchy raise FormError {
  cage.validate()
  let before = self.evaluate()
  if cage.faces != before.faces ||
    cage.points.length() != before.points.length() {
    refuse("hierarchical evaluator topology changed")
  }
  let terminal = self.last_extrusion_at(self.depth)
  let deltas : Map[Int32, @values.Vec3] = Map([])
  let details = match terminal {
    Some(i) => self.extrusions[i].details
    None => self.details[self.depth]
  }
  for d in details {
    deltas[d.vertex] = d.delta
  }
  for vertex, after in cage.points {
    let old = before.points[vertex]
    if after != old {
      deltas[vertex] = deltas.get(vertex).unwrap_or(@values.vec3_zero) +
        (after - old)
    }
  }
  let details = []
  let at = deltas.keys().to_array()
  at.sort()
  for vertex in at {
    if deltas.get(vertex) is Some(delta) && delta != @values.vec3_zero {
      details.push({ vertex, delta, })
    }
  }
  let out = self.with_level(terminal, self.depth, details, None)
  let inherited = out.evaluate()
  let edges : Map[Int64, (Double, Double)] = Map([])
  let vertices : Map[Int32, (Double, Double)] = Map([])
  for c in inherited.edge_creases {
    edges[key(c.a, c.b)] = (c.sharpness, 0.0)
  }
  for c in inherited.vertex_creases {
    vertices[c.vertex] = (c.sharpness, 0.0)
  }
  for c in cage.edge_creases {
    let k = key(c.a, c.b)
    edges[k] = (edges.get(k).unwrap_or((0.0, 0.0)).0, c.sharpness)
  }
  for c in cage.vertex_creases {
    vertices[c.vertex] = (
      vertices.get(c.vertex).unwrap_or((0.0, 0.0)).0,
      c.sharpness,
    )
  }
  let sharp_edges = []
  for k in sorted_keys(edges) {
    if edges.get(k) is Some((old, sharpness)) && old != sharpness {
      let (a, b) = ends(k)
      sharp_edges.push(({ a, b, sharpness, } : EdgeCrease))
    }
  }
  let sharp_vertices = []
  let at = vertices.keys().to_array()
  at.sort()
  for vertex in at {
    if vertices.get(vertex) is Some((old, sharpness)) && old != sharpness {
      sharp_vertices.push(({ vertex, sharpness, } : VertexCrease))
    }
  }
  if sharp_edges.is_empty() && sharp_vertices.is_empty() {
    return out
  }
  out.with_level(
    terminal,
    self.depth,
    details,
    Some({ level: self.depth, edges: sharp_edges, vertices: sharp_vertices, }),
  )
}

///|
fn Hierarchy::last_extrusion_at(self : Hierarchy, level : Int32) -> Int32? {
  let mut last = None
  for i, op in self.extrusions {
    if op.level == level {
      last = Some(i)
    }
  }
  last
}

///|
/// With other details and creases of a level: those after its extrusion `at`, or before any.
fn Hierarchy::with_level(
  self : Hierarchy,
  at : Int32?,
  level : Int32,
  details : Array[Detail],
  sharpness : LevelSharpness?,
) -> Hierarchy {
  match at {
    Some(at) => {
      let extrusions = self.extrusions.copy()
      extrusions[at] = { ..extrusions[at], details, sharpness, }
      { ..self, extrusions, }
    }
    None => {
      let all = self.details.copy()
      all[level] = details
      let sharp = self.sharpness.filter(s => s.level != level)
      if sharpness is Some(s) {
        sharp.push(s)
        sharp.sort_by((a, b) => a.level.compare(b.level))
      }
      { ..self, details: all, sharpness: sharp, }
    }
  }
}

///|
/// How the finest cage answers when a point is moved by one along X at the level it is edited at.
pub fn Hierarchy::basis(
  self : Hierarchy,
  vertex : Int32,
) -> Cage raise FormError {
  guard self.control(vertex) is Some(birth) else {
    refuse("vertex is not a selectable hierarchical control")
  }
  if birth < 0 || birth > self.depth {
    refuse("invalid hierarchical control level")
  }
  self.check()
  let mut cage : Cage = {
    ..self.base,
    points: self.base.points.map(_ => @values.vec3_zero),
  }
  let place = (cage : Cage) => {
    let points = cage.points.copy()
    points[vertex] = { ..points[vertex], x: 1.0, }
    { ..cage, points, }
  }
  for level in 0..<=self.depth {
    let mut placed = false
    if level == birth && vertex < cage.points.length() {
      cage = place(cage)
      placed = true
    }
    cage = cage.with_sharpness(self.sharpness_at(level))
    for operation in self.extrusions {
      if operation.level != level {
        continue
      }
      cage = operation.replay(cage, true).cage
      if level == birth && !placed && vertex < cage.points.length() {
        cage = place(cage)
        placed = true
      }
      cage = cage.with_sharpness(operation.sharpness)
    }
    if level == birth && !placed {
      refuse("invalid hierarchical control birth")
    }
    if level < self.depth {
      cage = cage.refined(1)
    }
  }
  cage
}

///|
/// Move points at the levels they are edited at.
pub fn Hierarchy::add_deltas(
  self : Hierarchy,
  vertices : Array[Int32],
  deltas : Array[@values.Vec3],
) -> Hierarchy raise FormError {
  if vertices.length() != deltas.length() || vertices.length() > 256 {
    refuse("hierarchical edits require at most 256 matching controls")
  }
  let mut out = self
  for i, vertex in vertices {
    if self.is_retired(vertex) {
      refuse("a collapsed endpoint no longer has a selectable control")
    }
    guard self.control(vertex) is Some(birth) else {
      refuse("invalid hierarchical selection")
    }
    let mut at = None
    for k, op in self.extrusions {
      if op.level == birth && op.first_vertex <= vertex {
        at = Some(k)
      }
    }
    let details = match at {
      Some(k) => out.extrusions[k].details.copy()
      None => {
        guard birth >= 0 && birth < out.details.length() else {
          refuse("invalid detail level")
        }
        out.details[birth].copy()
      }
    }
    match details.search_by(d => d.vertex == vertex) {
      Some(k) => {
        let next = details[k].delta + deltas[i]
        if !next.is_finite() {
          refuse("hierarchical detail delta must be finite")
        }
        details[k] = { vertex, delta: next, }
      }
      None => {
        if !deltas[i].is_finite() {
          refuse("hierarchical detail delta must be finite")
        }
        details.push({ vertex, delta: deltas[i], })
      }
    }
    out = match at {
      Some(k) => {
        let extrusions = out.extrusions.copy()
        extrusions[k] = { ..extrusions[k], details, }
        { ..out, extrusions, }
      }
      None => {
        let all = out.details.copy()
        all[birth] = details
        { ..out, details: all, }
      }
    }
  }
  out
}

///|
/// The faces of the cage at `depth`, whose points have no places, and where each cell lies.
fn Hierarchy::tags_at(
  self : Hierarchy,
  depth : Int32,
) -> (Cage, Array[Tag], Array[Int32]) raise FormError {
  self.check()
  let mut cage : Cage = {
    ..self.base,
    points: self.base.points.map(_ => @values.vec3_zero),
  }
  let counts = []
  let mut tags : Array[Tag] = cage.faces.mapi((root, _) => {
    root,
    uv: [(0, 0), (GRID, 0), (GRID, GRID), (0, GRID)],
  })
  let mut charts = tags.length()
  for level in 0..<=depth {
    for operation in self.extrusions {
      if operation.level == level {
        let result = operation.replay(cage, true)
        let (next, count) = operation.rechart(tags, charts, result.walls)
        tags = next
        charts = count
        cage = result.cage
      }
    }
    counts.push(cage.points.length())
    if level == depth {
      break
    }
    let next = []
    for tag in tags {
      let uv = tag.uv
      let middle = (p : (Int32, Int32), q : (Int32, Int32)) => {
        ((p.0 + q.0) / 2, (p.1 + q.1) / 2)
      }
      let center = middle(uv[0], uv[2])
      for i in 0..<4 {
        next.push({
          root: tag.root,
          uv: [
            uv[i],
            middle(uv[i], uv[(i + 1) % 4]),
            center,
            middle(uv[i], uv[(i + 3) % 4]),
          ],
        })
      }
    }
    cage = cage.refined(1)
    tags = next
  }
  (cage, tags, counts)
}

///|
fn Hierarchy::locations(self : Hierarchy) -> Locations raise FormError {
  let (cage, tags, counts) = self.tags_at(self.depth)
  if tags.length() != cage.faces.length() {
    refuse("extrusion wall order disagrees with evaluator")
  }
  let at : Map[Int32, Int32] = Map([])
  for i, face in cage.faces {
    let { root, uv, } = tags[i]
    for k, vertex in face {
      let (u, v) = uv[k]
      let k = grid_key(root, u, v)
      if at.get(k) is Some(previous) && previous != vertex {
        refuse("incompatible evaluator vertices share a chart coordinate")
      }
      at[k] = vertex
    }
  }
  { at, tags, counts, }
}

///|
/// Divide leaves into parts along their sides; the numbers of parts are powers of two.
pub fn Hierarchy::subdivide(
  self : Hierarchy,
  selected : Array[Int32],
  counts : (Int32, Int32),
) -> Hierarchy raise FormError {
  self.check_no_trim_wall()
  self.layout() |> ignore
  if !self.dissolved_edges.is_empty() {
    refuse(
      "subdivision of dissolved logical regions requires a new parameter decomposition",
    )
  }
  let (nu, nv) = counts
  let proper = (n : Int32) => n is (1 | 2 | 4 | 8 | 16)
  if !proper(nu) || !proper(nv) || counts == (1, 1) {
    refuse("local subdivision counts must be powers of two in 1..16")
  }
  let distinct = selected.copy()
  distinct.sort()
  distinct.dedup()
  if selected.is_empty() ||
    distinct.length() != selected.length() ||
    selected.length() > MAX_LEAVES ||
    selected.length() * (nu * nv) + self.leaves.length() > MAX_LEAVES {
    refuse("select distinct active leaves within the refinement budget")
  }
  let leaves = self.leaves.copy()
  for id in selected {
    guard leaves.get(id) is Some(leaf) && leaf.active else {
      refuse("select an active logical face")
    }
    let (u, v, x, y) = leaf.domain
    if x - u < nu || y - v < nv {
      refuse("local refinement depth budget exceeded")
    }
    if (x - u) % nu != 0 || (y - v) % nv != 0 {
      refuse("local subdivision does not divide the parameter extent exactly")
    }
    let du = (x - u) / nu
    let dv = (y - v) / nv
    leaves[id] = { ..leaf, active: false, }
    for j in 0..<nv {
      for i in 0..<nu {
        leaves.push({
          root: leaf.root,
          domain: (u + i * du, v + j * dv, u + (i + 1) * du, v + (j + 1) * dv),
          active: true,
        })
      }
    }
  }
  { ..self, leaves, }.deepened()
}

///|
/// As deep as its leaves need, with the points at their corners to pick.
fn Hierarchy::deepened(self : Hierarchy) -> Hierarchy raise FormError {
  let mut depth = self.depth
  for leaf in self.leaves {
    if !leaf.active {
      continue
    }
    if !leaf.is_proper() {
      refuse("invalid leaf parameter extent")
    }
    let (u, v, x, y) = leaf.domain
    for at in [u, v, x, y] {
      if at != 0 {
        depth = @cmp.maximum(depth, MAX_DEPTH - at.ctz())
      }
    }
  }
  let details = self.details.copy()
  while details.length() < depth + 1 {
    details.push([])
  }
  let out = { ..self, depth, details, }.with_corners("missing inserted control")
  out.layout() |> ignore
  out
}

///|
/// The corners of its active leaves can be picked, those that are new at the level they appear at.
fn Hierarchy::with_corners(
  self : Hierarchy,
  missing : String,
) -> Hierarchy raise FormError {
  let locations = self.locations()
  let controls : Map[Int32, Int32] = Map::from_array(self.controls)
  for leaf in self.leaves {
    if leaf.active {
      for corner in leaf.corners() {
        let vertex = locations.find(leaf.root, corner.0, corner.1, missing)
        if !controls.contains(vertex) {
          controls[vertex] = locations.level(vertex, "missing control level")
        }
      }
    }
  }
  { ..self, controls: controls_of(controls), }
}

///|
fn controls_of(controls : Map[Int32, Int32]) -> Array[(Int32, Int32)] {
  let out = controls.to_array()
  out.sort_by((a, b) => a.0.compare(b.0))
  out
}

///|
/// The faces, edges and points that can be picked.
fn Hierarchy::layout(self : Hierarchy) -> Layout raise FormError {
  let layout = self.skin_layout()
  for cap in self.replay_quad_caps(layout) {
    let { face, sides, } = cap.0
    layout.faces[face] = sides.map(side => side.edge.0)
  }
  let layout = match self.collapse {
    Some(site) => {
      self.check_collapse(layout)
      layout.faces[site.face] = site.boundary
      let gone = (id : Int32) => {
        id == site.endpoints.0 || id == site.endpoints.1
      }
      {
        ..layout,
        paths: layout.paths.filter(p => {
          let (a, b) = ends(p.0)
          !gone(a) && !gone(b)
        }),
      }
    }
    None => layout
  }
  for face in layout.faces {
    for vertex in face {
      if self.control(vertex) is None {
        refuse("logical boundary lost a selectable corner")
      }
    }
  }
  layout
}

///|
/// The layout without the faces that close openings and without a collapsed side.
fn Hierarchy::skin_layout(self : Hierarchy) -> Layout raise FormError {
  self.raw_layout().dissolved(self.dissolved_edges)
}

///|
/// The layout before edges are dissolved.
fn Hierarchy::raw_layout(self : Hierarchy) -> Layout raise FormError {
  if self.depth > MAX_DEPTH ||
    self.leaves.is_empty() ||
    self.leaves.length() > MAX_LEAVES ||
    !self.leaves.any(l => l.active) {
    refuse("invalid hierarchical topology budget")
  }
  let locations = self.locations()
  let { tags, counts, .. } = locations
  for i, c in self.controls {
    if c.0 < 0 ||
      (i > 0 && self.controls[i - 1].0 >= c.0) ||
      c.1 < 0 ||
      c.1 >= counts.length() ||
      c.0 >= counts[c.1] {
      refuse("invalid selectable hierarchical controls")
    }
  }
  let mut charts = 0
  for tag in tags {
    charts = @cmp.maximum(charts, tag.root + 1)
  }
  // The points at corners of leaves, on every face that they lie on.
  let ids : Map[Int32, Unit] = Map([])
  let by_root : Array[Array[Int32]] = Array::makei(charts, _ => [])
  for id, leaf in self.leaves {
    if self.exposes(id) {
      if leaf.root < 0 || leaf.root >= charts || !leaf.is_proper() {
        refuse("invalid leaf parameter domain")
      }
      by_root[leaf.root].push(id)
      for corner in leaf.corners() {
        ids[locations.find(
          leaf.root,
          corner.0,
          corner.1,
          "leaf corner is outside the evaluator grid",
        )] = ()
      }
    }
  }
  let step = GRID >> self.depth
  let faces = []
  let paths : Map[Int64, Array[Int32]] = Map([])
  let lost = "missing logical boundary point"
  for leaf in self.leaves {
    if !leaf.active {
      faces.push([])
      continue
    }
    let face = []
    let corners = leaf.corners()
    for side in 0..<4 {
      let (au, av) = corners[side]
      let (bu, bv) = corners[(side + 1) % 4]
      let du = bu.compare(au) * step
      let dv = bv.compare(av) * step
      let n = @cmp.maximum((bu - au).abs(), (bv - av).abs()) / step
      let mut path = [locations.find(leaf.root, au, av, lost)]
      for i in 1..<=n {
        let vertex = locations.find(leaf.root, au + i * du, av + i * dv, lost)
        path.push(vertex)
        if i == n || ids.contains(vertex) {
          face.push(path[0])
          let k = key(path[0], vertex)
          paths[k] = if path[0] > vertex { path.rev() } else { path }
          path = [vertex]
        }
      }
    }
    if face.length() < 4 {
      refuse("logical leaf lost an evaluator corner")
    }
    faces.push(face)
  }
  let owners = []
  for tag in tags {
    let mut u = 0
    let mut v = 0
    for p in tag.uv {
      u += p.0
      v += p.1
    }
    let mut owner = -1
    for id in by_root[tag.root] {
      let (a, b, c, d) = self.leaves[id].domain
      if u > 4 * a && u < 4 * c && v > 4 * b && v < 4 * d {
        if owner >= 0 {
          refuse("logical leaves overlap")
        }
        owner = id
      }
    }
    if owner >= 0 && !self.leaves[owner].active {
      owner = -1
    }
    owners.push(owner)
  }
  {
    faces,
    owners,
    paths: sorted_keys(paths).map(k => (k, paths.get(k).unwrap_or([]))),
  }
}

///|
/// The faces and edges to pick, with the points of `cage`, its finest cage.
pub fn Hierarchy::logical(
  self : Hierarchy,
  cage : Cage,
) -> Cage raise FormError {
  Cage::new(cage.points, self.layout().faces)
}

///|
/// The surface of `cage`, its finest cage, with the leaves as its faces and their edges.
pub fn Hierarchy::surface(
  self : Hierarchy,
  cage : Cage,
  level : Int32,
) -> (SurfacePreview, Cage) raise FormError {
  let layout = self.layout()
  let surface = cage.surface(level)
  let triangles = []
  let tri_face = []
  for i, face in surface.mesh.tri_face {
    let owner = layout.owners[face.reinterpret_as_int()]
    // A triangle left by a collapsed side is only shown by the body: its new sides are no lines of
    // the mesh.
    if owner >= 0 && !(self.collapse is Some(site) && site.face == owner) {
      triangles.push(surface.mesh.triangles[i])
      tri_face.push(owner.reinterpret_as_uint())
    }
  }
  let curves : Map[Int64, ((Int32, Int32), Array[@values.Vec3])] = Map([])
  for b in surface.boundaries {
    curves[key(b.0.0, b.0.1)] = b
  }
  let boundaries = []
  for p in layout.paths {
    let (edge, path) = p
    let curve = []
    for i in 1..<path.length() {
      guard curves.get(key(path[i - 1], path[i])) is Some((source, points)) else {
        refuse("missing evaluator curve")
      }
      let points = if source.0 == path[i - 1] { points } else { points.rev() }
      for k, q in points {
        if k > 0 || curve.is_empty() {
          curve.push(q)
        }
      }
    }
    boundaries.push((ends(edge), curve))
  }
  if self.collapse is Some(site) {
    for edge in site.diagonals() {
      boundaries.push((edge, []))
    }
  }
  let shown = {
    ..surface,
    mesh: { ..surface.mesh, triangles, tri_face, },
    boundaries,
  }
  let logical = Cage::new(cage.points, layout.faces)
  match self.validated_trim_wall() {
    Some(wall) => wall.shown(shown, logical)
    None => (shown, logical)
  }
}
