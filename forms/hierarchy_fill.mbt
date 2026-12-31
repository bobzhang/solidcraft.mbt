// Deleted faces of a refined cage put back where they were, and an opening closed by a new face with
// four sides. Ported from `crates/feature-forms/src/hierarchy/fill.rs`.

///|
const MAX_PICKS : Int32 = 256

///|
const MAX_HOLES : Int32 = 32

///|
const MAX_QUAD_CAPS : Int32 = 8

///|
const MAX_FILL_CELLS : Int32 = 4096

///|
/// A side of an opening the way round that a face closing it has, against the faces that are there.
#derive(Eq)
pub(all) struct RimSide {
  edge : (Int32, Int32)
  /// The face that the opening is beside.
  owner : Int32
}

///|
/// A face that closes an opening. It has the number of a leaf that is never a part of the cage.
#derive(Eq)
pub(all) struct QuadCap {
  face : Int32
  /// Four, from the lowest point on.
  sides : Array[RimSide]
}

///|
/// The number that a face over an opening takes.
let cap_slot : Leaf = { root: 0, domain: (0, 0, 0, 0), active: false, }

///|
pub fn Hierarchy::has_quad_cap(self : Hierarchy) -> Bool {
  !self.quad_caps.is_empty()
}

///|
/// Whether a face closes or closed an opening; its number would be lost in a new base.
pub fn Hierarchy::has_quad_cap_history(self : Hierarchy) -> Bool {
  self.has_quad_cap() || !self.retired_quad_caps.is_empty()
}

///|
pub fn Hierarchy::is_quad_cap_face(self : Hierarchy, face : Int32) -> Bool {
  self.quad_caps.any(cap => cap.face == face)
}

///|
fn Hierarchy::was_quad_cap_face(self : Hierarchy, face : Int32) -> Bool {
  self.is_quad_cap_face(face) || self.retired_quad_caps.contains(face)
}

///|
fn Hierarchy::check_quad_caps(self : Hierarchy) -> Unit raise FormError {
  if !self.has_quad_cap_history() {
    return
  }
  let numbers = [
    ..self.quad_caps.map(cap => cap.face),
    ..self.retired_quad_caps,
  ]
  let mut good = self.quad_caps.length() <= MAX_QUAD_CAPS &&
    self.quad_caps.all(cap => cap.sides.length() == 4)
  for i in 1..<self.quad_caps.length() {
    good = good && self.quad_caps[i - 1].face < self.quad_caps[i].face
  }
  for i in 1..<self.retired_quad_caps.length() {
    good = good && self.retired_quad_caps[i - 1] < self.retired_quad_caps[i]
  }
  good = good &&
    self.leaves.iter().filter(leaf => leaf == cap_slot).count() ==
    numbers.length()
  for id in numbers {
    good = good &&
      id >= self.base.faces.length() &&
      id < self.leaves.length() &&
      self.leaves[id] == cap_slot
  }
  if good {
    numbers.sort()
    for i in 1..<numbers.length() {
      good = good && numbers[i - 1] < numbers[i]
    }
  }
  if !good {
    refuse("invalid active or retired quad cap face slots")
  }
}

///|
/// Take a face away that closes an opening; its number isn't used again.
fn Hierarchy::retire_quad_cap(
  self : Hierarchy,
  face : Int32,
) -> Hierarchy raise FormError {
  ignore(self.replay_quad_caps(self.skin_layout()))
  let retired = [..self.retired_quad_caps, face]
  retired.sort()
  let out = {
    ..self,
    quad_caps: self.quad_caps.filter(cap => cap.face != face),
    retired_quad_caps: retired,
  }
  out.check_quad_caps()
  out
}

///|
fn Hierarchy::check_quad_cap_slot(self : Hierarchy) -> Unit raise FormError {
  self.check_quad_caps()
  if self.quad_caps.length() >= MAX_QUAD_CAPS ||
    self.leaves.length() >= MAX_LEAVES ||
    (!self.has_quad_cap_history() && self.leaves.contains(cap_slot)) {
    refuse("this Form cannot allocate another quad cap face")
  }
}

///|
fn Hierarchy::with_quad_cap(
  self : Hierarchy,
  sides : Array[RimSide],
) -> Hierarchy {
  {
    ..self,
    quad_caps: [..self.quad_caps, { face: self.leaves.length(), sides, }],
    leaves: [..self.leaves, cap_slot],
  }
}

///|
/// Close the opening with four sides that the edges and points are on with a new face. Whether a
/// solid can be made with it must be tried before it is kept.
pub fn Hierarchy::reserve_quad_cap(
  self : Hierarchy,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
) -> Hierarchy raise FormError {
  self.check_quad_cap_slot()
  self.with_quad_cap(self.quad_cap_rim(edges, vertices).0)
}

///|
/// Take faces away that make one region with four sides, inside of others, and close what they leave
/// with one new face.
pub fn Hierarchy::erase_and_cap(
  self : Hierarchy,
  faces : Array[Int32],
) -> Hierarchy raise FormError {
  self.check_quad_cap_slot()
  if !self.supports_hole_restoration() {
    refuse(
      "refined Erase and Fill needs original leaf charts without extrusion or trim walls",
    )
  }
  if faces.is_empty() || faces.length() > MAX_PICKS {
    refuse("select 1..256 faces of one four-sided interior region")
  }
  let source = self.skin_layout()
  let selected : Map[Int32, Unit] = Map([])
  for id in faces {
    if selected.contains(id) ||
      id < 0 ||
      id >= source.faces.length() ||
      source.faces[id].is_empty() {
      refuse("select distinct active faces to erase and fill")
    }
    selected[id] = ()
  }
  let cells : Map[Int32, Unit] = Map([])
  for cell, owner in source.owners {
    if selected.contains(owner) {
      cells[cell] = ()
    }
  }
  if cells.is_empty() || cells.length() > MAX_FILL_CELLS {
    refuse(
      "the selected Erase and Fill region exceeds its evaluator cell budget",
    )
  }
  let (cage, _, _) = self.tags_at(self.depth)
  let topology = cage.topology()
  // The edges between the region and the others, the way round of the region.
  let interface : Map[(Int32, Int32), Unit] = Map([])
  for cell, _ in cells {
    let face = cage.faces[cell]
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      guard topology.edge(a, b) is Some(edge) &&
        topology.edges[edge].sides() is [first, second] else {
        refuse("the erased region must stay clear of existing openings")
      }
      let other = if first == cell { second } else { first }
      if source.owners[other] < 0 {
        refuse("the erased region must stay clear of existing openings")
      }
      if !cells.contains(other) {
        if interface.contains((a, b)) {
          refuse("ambiguous Erase and Fill interface")
        }
        interface[(a, b)] = ()
      }
    }
  }
  if interface.is_empty() {
    refuse("the erased region must border retained faces")
  }
  let out = self.delete_faces(faces)
  let skin = out.skin_layout()
  for cell, owner in skin.owners {
    if owner != (if cells.contains(cell) { -1 } else { source.owners[cell] }) {
      refuse("Erase and Fill changed unrelated evaluator ownership")
    }
  }
  let rims = cage.boundary_loops_where(cell => skin.owners[cell] >= 0)
  let matching = rims.filter(rim => {
    rim.length() == interface.length() &&
    Array::makei(rim.length(), i => i).all(i => {
      interface.contains((rim[(i + 1) % rim.length()], rim[i]))
    })
  })
  guard matching is [rim] else {
    refuse("the erased region must expose exactly one new complete rim")
  }
  let disk = missing_disk(cage, topology, skin.owners, rim, Ref(MAX_FILL_CELLS))
  if disk.length() != cells.length() ||
    !cells.keys().all(cell => disk.contains(cell)) {
    refuse("the erased faces must form one complete material disk")
  }
  let out = out.with_quad_cap(quad_cap_sides(topology, skin, rim))
  ignore(out.layout())
  out
}

///|
/// Of each face over an opening its sides, and whether all openings are closed. Refused when one no
/// longer fits what is there.
fn Hierarchy::replay_quad_caps(
  self : Hierarchy,
  skin : Layout,
) -> Array[(QuadCap, Bool)] raise FormError {
  if !self.has_quad_cap() {
    return []
  }
  if !self.supports_hole_restoration() {
    refuse("invalid quad cap source charts")
  }
  let (cage, _, _) = self.tags_at(self.depth)
  let topology = cage.topology()
  let rims = cage.boundary_loops_where(cell => skin.owners[cell] >= 0)
  let openings : Map[Int32, Int32] = Map([])
  for i, rim in rims {
    for v in rim {
      openings[v] = i
    }
  }
  let closes = rims.length() == self.quad_caps.length()
  let occupied : Map[Int32, Unit] = Map([])
  self.quad_caps.map(cap => {
    guard openings.get(cap.sides[0].edge.0) is Some(opening) else {
      refuse("saved quad cap rim is no longer free")
    }
    if occupied.contains(opening) {
      refuse("quad caps must occupy distinct openings")
    }
    occupied[opening] = ()
    let sides = quad_cap_sides(topology, skin, rims[opening]) catch {
      FormError(why) => refuse("saved quad cap rim cannot be replayed (\{why})")
    }
    if sides != cap.sides {
      refuse("topology change alters the saved quad cap side ownership")
    }
    (cap, closes)
  })
}

///|
/// The faces over openings, and of each whether every opening is closed.
pub fn Hierarchy::validated_quad_caps(
  self : Hierarchy,
) -> Array[(QuadCap, Bool)] raise FormError {
  if self.has_quad_cap() {
    self.replay_quad_caps(self.skin_layout())
  } else {
    []
  }
}

///|
/// Whether every cell of the cage is a part of a face of the base.
pub fn Hierarchy::supports_hole_restoration(self : Hierarchy) -> Bool {
  self.extrusions.is_empty() && !self.has_collapse() && !self.has_trim_wall()
}

///|
/// The four sides of the opening that the edges and points are on, and whether it is the last one.
pub fn Hierarchy::quad_cap_rim(
  self : Hierarchy,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
) -> (Array[RimSide], Bool) raise FormError {
  if !self.supports_hole_restoration() {
    refuse(
      "a quad cap needs original leaf charts without an extrusion or trim wall",
    )
  }
  check_picks(edges, vertices)
  let layout = self.skin_layout()
  let (cage, _, _) = self.tags_at(self.depth)
  let (selected, others) = picked_rims(cage, layout, edges, vertices)
  guard selected is [rim] else {
    refuse("select exactly one opening for a quad cap")
  }
  let caps = self.replay_quad_caps(layout)
  if caps.any(cap => rim.contains(cap.0.sides[0].edge.0)) {
    refuse("the selected rim already belongs to a quad cap")
  }
  (quad_cap_sides(cage.topology(), layout, rim), others == caps.length())
}

///|
/// Put back what was deleted under the openings that the edges and points are on. With `single` each
/// opening must be one face with four sides. Whether a solid can be made of the Form must be tried
/// before it is kept. `None` when the openings were there from the beginning.
pub fn Hierarchy::restore_deleted_holes(
  self : Hierarchy,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
  single : Bool,
) -> Hierarchy? raise FormError {
  if !self.supports_hole_restoration() {
    refuse(
      "refined Fill Hole requires original leaf charts without an extrusion or trim wall",
    )
  }
  check_picks(edges, vertices)
  self.base.validate()
  let raw = self.raw_layout()
  let locations = self.locations()
  let { tags, counts, .. } = locations
  for level, details in self.details {
    if details.length() > counts[level] {
      refuse("invalid retained detail or crease budget")
    }
  }
  let (cage, _, _) = self.tags_at(self.depth)
  let (terminal, sizes) = self.retained_partition(tags, raw.owners)
  let layout = raw.dissolved(self.dissolved_edges)
  let (rims, _) = picked_rims(cage, layout, edges, vertices)
  if self
    .replay_quad_caps(layout)
    .any(cap => rims.any(rim => rim.contains(cap.0.sides[0].edge.0))) {
    refuse("the selected rim already belongs to a quad cap")
  }
  let topology = cage.topology()
  let mut original = false
  let mut retained = false
  for rim in rims {
    for i, a in rim {
      guard topology.edge(a, rim[(i + 1) % rim.length()]) is Some(edge) else {
        refuse("missing exact Fill Hole rim edge")
      }
      if topology.edges[edge].sides() is [_] {
        original = true
      } else {
        retained = true
      }
    }
  }
  if original {
    if retained {
      refuse(
        "the selected openings mix original free edges and deleted material",
      )
    }
    return None
  }
  let restored : Map[Int32, Unit] = Map([])
  let remaining = Ref(MAX_FILL_CELLS)
  for rim in rims {
    let found : Map[Int32, Int32] = Map([])
    for cell, _ in missing_disk(cage, topology, layout.owners, rim, remaining) {
      let leaf = terminal[cell]
      if self.detached_leaves.binary_search(leaf) is Ok(_) {
        refuse("the selected material was detached by Unweld")
      }
      found[leaf] = found.get(leaf).unwrap_or(0) + 1
    }
    if single && found.length() != 1 {
      refuse("single-face filling requires one deleted quadrilateral leaf")
    }
    for leaf, count in found {
      if sizes[leaf] != count || restored.contains(leaf) {
        refuse("the rim does not enclose complete, distinct deleted leaves")
      }
      restored[leaf] = ()
    }
  }
  let leaves = self.leaves.copy()
  let controls : Map[Int32, Int32] = Map([])
  for c in self.controls {
    controls[c.0] = c.1
  }
  for id, _ in restored {
    let leaf = leaves[id]
    if leaf.active {
      refuse("missing deleted logical leaf")
    }
    leaves[id] = { ..leaf, active: true, }
    for corner in leaf.corners() {
      let vertex = locations.find(
        leaf.root,
        corner.0,
        corner.1,
        "missing restored leaf corner",
      )
      if !controls.contains(vertex) {
        controls[vertex] = locations.level(
          vertex, "missing restored control level",
        )
      }
    }
  }
  let out = { ..self, leaves, controls: controls_of(controls), }
  let filled = out.layout()
  if single && restored.keys().any(id => filled.faces[id].length() != 4) {
    refuse("single-face filling requires four logical rim edges")
  }
  Some(out)
}

///|
/// Of each cell the last leaf that it was a part of, and how many cells each leaf has that way. The
/// leaves of a saved Form must be a complete history of divisions, so that one that isn't active is
/// known to be deleted.
fn Hierarchy::retained_partition(
  self : Hierarchy,
  tags : Array[Tag],
  active_owners : Array[Int32],
) -> (Array[Int32], Array[Int32]) raise FormError {
  let side = 1 << self.depth
  let step = GRID / side
  let roots = self.base.faces.length()
  let per_root = side * side
  if roots.to_int64() * per_root.to_int64() != tags.length().to_int64() ||
    active_owners.length() != tags.length() {
    refuse("original leaf charts do not cover the evaluator")
  }
  let tiles = Array::make(tags.length(), -1)
  let sizes = Array::make(self.leaves.length(), 0)
  let tile = (root : Int32, u : Int32, v : Int32) => {
    root * per_root + v / step * side + u / step
  }
  for id, leaf in self.leaves {
    if leaf == cap_slot && self.was_quad_cap_face(id) {
      continue
    }
    let (u, v, x, y) = leaf.domain
    if leaf.root < 0 ||
      leaf.root >= roots ||
      !leaf.is_proper() ||
      (u | v | x | y) % step != 0 {
      refuse("invalid retained leaf domain")
    }
    if id < roots && (leaf.root != id || leaf.domain != (0, 0, GRID, GRID)) {
      refuse("missing original root leaf")
    }
    let mut parent = -1
    for t = v; t < y; t = t + step {
      for s = u; s < x; s = s + step {
        let slot = tile(leaf.root, s, t)
        if id >= roots {
          let previous = tiles[slot]
          if previous < 0 {
            refuse("a child leaf has no original parent")
          }
          let old = self.leaves[previous]
          let (a, b, c, d) = old.domain
          if old.active ||
            old.domain == leaf.domain ||
            a > u ||
            b > v ||
            c < x ||
            d < y ||
            (parent >= 0 && parent != previous) {
            refuse(
              "retained leaves do not describe a complete subdivision history",
            )
          }
          parent = previous
        }
        tiles[slot] = id
      }
    }
  }
  let owners = []
  for cell, tag in tags {
    let mut u = GRID
    let mut v = GRID
    for p in tag.uv {
      u = @cmp.minimum(u, p.0)
      v = @cmp.minimum(v, p.1)
    }
    if tag.root >= roots ||
      u < 0 ||
      v < 0 ||
      u >= GRID ||
      v >= GRID ||
      (u | v) % step != 0 {
      refuse("invalid original evaluator chart")
    }
    let slot = tile(tag.root, u, v)
    let owner = tiles[slot]
    if owner < 0 {
      refuse("missing terminal leaf for evaluator cell")
    }
    tiles[slot] = -1
    if (if self.leaves[owner].active { owner } else { -1 }) !=
      active_owners[cell] {
      refuse("terminal leaves disagree with active material")
    }
    sizes[owner] += 1
    owners.push(owner)
  }
  for id, leaf in self.leaves {
    let (u, v, x, y) = leaf.domain
    if sizes[id] != 0 && sizes[id] != (x - u) / step * ((y - v) / step) {
      refuse("a retired parent is only partially covered by its children")
    }
  }
  (owners, sizes)
}

///|
fn check_picks(
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
) -> Unit raise FormError {
  if edges.length() > MAX_PICKS ||
    vertices.length() > MAX_PICKS ||
    (edges.is_empty() && vertices.is_empty()) {
    refuse("select 1..256 logical rim edges or points to fill")
  }
}

///|
/// The openings that the edges and points are on, and how many others there are.
fn picked_rims(
  cage : Cage,
  layout : Layout,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
) -> (Array[Array[Int32]], Int32) raise FormError {
  let segments : Map[Int64, Unit] = Map([])
  let points : Map[Int32, Unit] = Map([])
  for v in vertices {
    if !layout.faces.any(face => face.contains(v)) {
      refuse("pick visible logical rim points")
    }
    points[v] = ()
  }
  for e in edges {
    guard layout.path(e.0, e.1) is Some(path) && path.length() >= 2 else {
      refuse("pick a visible logical rim edge")
    }
    for i in 1..<path.length() {
      segments[key(path[i - 1], path[i])] = ()
    }
  }
  let picked = []
  let mut others = 0
  for rim in cage.boundary_loops_where(cell => layout.owners[cell] >= 0) {
    let mut selected = false
    for i, a in rim {
      let k = key(a, rim[(i + 1) % rim.length()])
      if segments.contains(k) {
        segments.remove(k)
        selected = true
      }
      if points.contains(a) {
        points.remove(a)
        selected = true
      }
    }
    if selected {
      if rim.length() > MAX_FILL_CELLS || picked.length() >= MAX_HOLES {
        refuse("refined hole rim budget exceeded")
      }
      picked.push(rim)
    } else {
      others += 1
    }
  }
  if picked.is_empty() || !segments.is_empty() || !points.is_empty() {
    refuse("select edges or points on complete free rims")
  }
  (picked, others)
}

///|
/// The four sides of an opening as a face that closes it has them, from its lowest corner.
fn quad_cap_sides(
  topology : Topology,
  layout : Layout,
  rim : Array[Int32],
) -> Array[RimSide] raise FormError {
  if rim.length() > MAX_FILL_CELLS {
    refuse("refined hole rim budget exceeded")
  }
  let next : Map[Int32, Int32] = Map([])
  for i, a in rim {
    next[a] = rim[(i + 1) % rim.length()]
  }
  let covered : Map[Int32, Unit] = Map([])
  let sides : Map[Int32, RimSide] = Map([])
  for p in layout.paths {
    let (edge, path) = p
    if path.length() < 2 {
      continue
    }
    let path = if next.get(path[0]) == Some(path[1]) {
      path
    } else if next.get(path[1]) == Some(path[0]) {
      path.rev()
    } else {
      continue
    }
    if sides.length() >= 4 {
      refuse("opening exceeds its logical rim side budget")
    }
    let (low, high) = ends(edge)
    let (a, b) = if path[0] == low { (low, high) } else { (high, low) }
    let mut owner = -1
    for i in 1..<path.length() {
      let (from, to) = (path[i - 1], path[i])
      if next.get(from) != Some(to) {
        refuse("logical side only partly follows the selected opening")
      }
      guard topology.edge(from, to) is Some(at) else {
        refuse("missing evaluator rim edge")
      }
      guard topology.edges[at]
        .sides()
        .map(cell => layout.owners[cell])
        .filter(id => id >= 0)
        is [active] else {
        refuse("rim side must be free")
      }
      if covered.contains(from) || (owner >= 0 && owner != active) {
        refuse("rim side has ambiguous retained ownership")
      }
      covered[from] = ()
      owner = active
    }
    let face = layout.faces[owner]
    let at = face.search(a).unwrap_or(-1)
    if at < 0 || face[(at + 1) % face.length()] != b {
      refuse("rim winding disagrees with the retained skin")
    }
    if path[0] != a || path[path.length() - 1] != b || sides.contains(a) {
      refuse("logical side has ambiguous rim endpoints")
    }
    sides[a] = { edge: (a, b), owner, }
  }
  if covered.length() != next.length() {
    refuse("opening does not have complete logical rim sides")
  }
  let mut start = -1
  for a, _ in sides {
    if start < 0 || a < start {
      start = a
    }
  }
  let ordered = []
  let mut at = start
  while !sides.is_empty() {
    guard sides.get(at) is Some(side) else {
      refuse("logical rim does not form one cycle")
    }
    sides.remove(at)
    at = side.edge.1
    ordered.push(side)
  }
  if ordered.is_empty() || at != start {
    refuse("logical rim is open")
  }
  if ordered.length() != 4 {
    refuse("quad cap requires four complete logical rim sides")
  }
  ordered.rev().map(side => { ..side, edge: (side.edge.1, side.edge.0), })
}

///|
/// The deleted cells that fill an opening without a gap.
fn missing_disk(
  cage : Cage,
  topology : Topology,
  owners : Array[Int32],
  rim : Array[Int32],
  remaining : Ref[Int32],
) -> Map[Int32, Unit] raise FormError {
  let sides_at = (a : Int32, b : Int32) => {
    guard topology.edge(a, b) is Some(edge) else {
      refuse("missing evaluator rim edge")
    }
    topology.edges[edge].sides()
  }
  guard sides_at(rim[0], rim[1]).filter(id => owners[id] < 0) is [start, ..] else {
    refuse("this free rim has no retained material to fill")
  }
  let boundary : Map[(Int32, Int32), Unit] = Map([])
  for i, a in rim {
    boundary[(rim[(i + 1) % rim.length()], a)] = ()
  }
  let pending = [start]
  let cells : Map[Int32, Unit] = Map([])
  let vertices : Map[Int32, Unit] = Map([])
  let mut inner_edges = 0
  while pending.pop() is Some(cell) {
    if cells.contains(cell) {
      continue
    }
    cells[cell] = ()
    if remaining.val == 0 {
      refuse("refined hole material budget exceeded")
    }
    remaining.val -= 1
    let face = cage.faces[cell]
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      vertices[a] = ()
      guard sides_at(a, b) is [first, second] else {
        refuse("deleted material meets a pre-existing free boundary")
      }
      let other = if first == cell { second } else { first }
      if owners[other] < 0 {
        if cell < other {
          inner_edges += 1
        }
        if !cells.contains(other) {
          pending.push(other)
        }
      } else if boundary.contains((a, b)) {
        boundary.remove((a, b))
      } else {
        refuse("deleted material has another rim or incompatible winding")
      }
    }
  }
  if !boundary.is_empty() ||
    vertices.length() + cells.length() != inner_edges + rim.length() + 1 {
    refuse("the selected rim does not enclose one deleted material disk")
  }
  cells
}
