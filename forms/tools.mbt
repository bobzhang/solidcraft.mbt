// The tools that change what the cage of a Form is made of. Ported from `topology` of
// `crates/engine/src/cmd/forms_prototype.rs`, from `crates/engine/src/forms_prototype/topology.rs`
// and from `objects.rs` beside it.

///|
pub(all) enum Tool {
  /// Push the faces out by a move given as shown.
  ExtrudeFaces(@values.Vec3)
  /// Pull faces out of the edges of an opening.
  ExtrudeEdges(@values.Vec3)
  DeleteFaces
  /// The edges picked, those at picked points and those between them, and the points.
  DeleteEdges
  FillHole(FillMode)
  /// Close an opening with four sides of a refined Form with a new face.
  NewCap
  /// Delete the faces and fill what they leave.
  EraseAndFill
  /// Join two openings.
  Bridge
  /// Put points together in their middle. On a refined Form: the two ends of a free side.
  Weld
  /// Cut the faces off along their rim.
  Unweld
  /// Give the skin a thickness; whether the rims stay sharp.
  Thicken(Double, Bool)
  /// How sharp the edges and points are, 0 to 10.
  Crease(Double)
  /// Divide the faces into two by two.
  Subdivide
  /// Take edges away from between two faces each without a change of shape.
  Dissolve
}

///|
/// Use a tool on what was picked, as one step. With symmetry on it is used on the images too. A filled
/// opening and a collapsed side of a refined Form are only kept when `fitted` can make its body.
pub fn Form::use_tool(
  self : Form,
  tool : Tool,
  picked : Picked,
  fitted? : (Definition) -> Unit raise FormError,
) -> Unit raise FormError {
  let { cage, symmetry, hierarchy, .. } = self.definition
  let { vertices, edges, faces, } = picked
  if hierarchy is Some(h) &&
    h.has_collapse() &&
    tool
    is (Bridge
    | Thicken(_)
    | Unweld
    | EraseAndFill
    | FillHole(_)
    | NewCap
    | ExtrudeFaces(_)
    | ExtrudeEdges(_)) {
    deny("this topology tool requires an untrimmed Form before Collapse")
  }
  let edges = if tool is DeleteEdges {
    if hierarchy is Some(_) {
      deny(
        "Delete Edges requires a base cage without local refinement or dissolved seams",
      )
    }
    if !faces.is_empty() {
      deny(
        "Delete Edges takes edges and points; delete faces with Delete Faces",
      )
    }
    // Before the images are added: a loop and its image stay apart where they are neighbours.
    cage.with_edges_between(edges, vertices)
  } else {
    edges
  }
  match (tool, hierarchy) {
    (Weld, Some(h)) => {
      guard vertices is [a, b] else {
        deny("select exactly two endpoints of one free side")
      }
      if !edges.is_empty() || !faces.is_empty() {
        deny("select only the two Collapse endpoints")
      }
      if !self.parts.is_empty() {
        deny("finish the staged Form bodies before Collapse")
      }
      if symmetry is Some(_) {
        deny("refined Collapse requires an independent Form without symmetry")
      }
      self.adopt_fitted(h.collapse_side(a, b), fitted)
      return
    }
    (DeleteFaces, Some(h)) if faces.any(id => h.is_quad_cap_face(id)) => {
      if faces.length() != 1 || !edges.is_empty() || !vertices.is_empty() {
        deny("select only the quad cap face to delete it")
      }
      self.adopt_fitted(h.delete_faces(faces), fitted)
      return
    }
    (EraseAndFill, Some(h)) => {
      if !edges.is_empty() || !vertices.is_empty() {
        deny(
          "select only faces of one four-sided interior region to erase and fill",
        )
      }
      if symmetry is Some(_) {
        deny(
          "refined Erase and Fill requires an independent Form without symmetry",
        )
      }
      self.adopt_fitted(h.erase_and_cap(faces), fitted)
      return
    }
    (NewCap, None) => deny("New cap requires a refined Form")
    (NewCap, Some(h)) => {
      if symmetry is Some(_) {
        deny("New cap requires a Form without Match or symmetry")
      }
      if !faces.is_empty() || !all_distinct(edges, vertices) {
        deny(
          "pick distinct edges or points on one four-sided opening for New cap",
        )
      }
      self.adopt_fitted(h.reserve_quad_cap(edges, vertices), fitted)
      return
    }
    _ => ()
  }
  if hierarchy is Some(_) || symmetry is Some(_) {
    match tool {
      ExtrudeFaces(by) => {
        self.extrude(faces, [], by)
        return
      }
      ExtrudeEdges(by) => {
        self.extrude([], edges, by)
        return
      }
      _ => ()
    }
  }
  let picked = match symmetry {
    None => { vertices, edges, faces, }
    Some(s) => {
      match tool {
        Bridge | Weld | Unweld =>
          deny(
            "disable symmetry before changing topology; mirrored topology edits are not implemented yet",
          )
        _ => ()
      }
      with_copies(s, vertices, edges, self.with_images(faces))
    }
  }
  let { vertices, edges, faces, } = picked
  match (tool, hierarchy) {
    (ExtrudeFaces(by), _) => self.extrude(faces, [], by)
    (ExtrudeEdges(by), _) => self.extrude([], edges, by)
    (Bridge, _) => {
      let (bridged, kept) = self.bridged(edges, vertices)
      self.adopt_base(bridged, kept)
    }
    (Subdivide, _) => self.refine(faces, (2, 2))
    (Dissolve, _) =>
      self.adopt_hierarchy(self.hierarchy().dissolve_edges(edges), true)
    (DeleteFaces, Some(h)) => self.adopt_hierarchy(h.delete_faces(faces), true)
    (FillHole(mode), Some(h)) => {
      let single = match mode {
        Automatic => false
        Single => true
        _ => deny("refined Fill Hole supports Automatic, Single and New cap")
      }
      match h.restore_deleted_holes(edges, vertices, single) {
        Some(restored) => self.adopt_fitted(restored, fitted)
        None =>
          deny(
            "this is an original free boundary. Choose New cap for one four-sided opening",
          )
      }
    }
    (Crease(sharpness), Some(h)) =>
      self.crease_refined(h, edges, vertices, sharpness)
    (Crease(sharpness), None) =>
      self.replace_cage(cage.with_creases(edges, vertices, sharpness), None)
    _ => {
      let edited = match tool {
        DeleteFaces => cage.delete_faces(faces)
        DeleteEdges => cage.delete_edges(edges, vertices)
        FillHole(mode) => {
          let seeds = edges.copy()
          if seeds.is_empty() {
            for ring in cage.boundary_loops() {
              if vertices.any(v => ring.contains(v)) {
                seeds.push((ring[0], ring[1]))
              }
            }
          }
          cage.fill_boundaries(seeds, mode)
        }
        EraseAndFill => cage.erase_and_fill(faces)
        Weld => cage.weld(vertices)
        Unweld => cage.unweld(faces)
        Thicken(distance, sharp) => cage.thicken(distance, sharp)
        _ => deny("unknown Form topology tool")
      }
      self.replace_cage(edited.cage, Some(edited.kept))
    }
  }
}

///|
/// Take a refined cage with an opening filled or opened again, or with a side collapsed, once its body
/// could be made.
fn Form::adopt_fitted(
  self : Form,
  hierarchy : Hierarchy,
  fitted : ((Definition) -> Unit raise FormError)?,
) -> Unit raise FormError {
  let cage = hierarchy.evaluate()
  ignore(self.kept_frozen(cage, self.definition.symmetry, None, hierarchy~))
  guard fitted is Some(fitted) else {
    deny("the body of a refined Form must be tried before this is done")
  }
  fitted({ ..self.definition, cage, hierarchy: Some(hierarchy), })
  self.adopt_hierarchy(hierarchy, true)
}

///|
fn all_distinct(edges : Array[(Int32, Int32)], vertices : Array[Int32]) -> Bool {
  if edges.length() > MAX_PICKS || vertices.length() > MAX_PICKS {
    return false
  }
  let seen : Map[Int64, Unit] = Map([])
  for e in edges {
    if e.0 == e.1 || seen.contains(key(e.0, e.1)) {
      return false
    }
    seen[key(e.0, e.1)] = ()
  }
  let points : Map[Int32, Unit] = Map([])
  for v in vertices {
    if points.contains(v) {
      return false
    }
    points[v] = ()
  }
  true
}

///|
/// What was picked with all its copies, in order.
fn with_copies(
  symmetry : Symmetry,
  vertices : Array[Int32],
  edges : Array[(Int32, Int32)],
  faces : Array[Int32],
) -> Picked raise FormError {
  let points : Map[Int32, Unit] = Map([])
  for v in vertices {
    for copy in symmetry.orbit(v) {
      points[copy] = ()
    }
  }
  let sides : Map[Int64, Unit] = Map([])
  for e in edges {
    let mut a = e.0
    let mut b = e.1
    sides[key(a, b)] = ()
    for _ in 1..<symmetry.order() {
      a = symmetry.image(a)
      b = symmetry.image(b)
      sides[key(a, b)] = ()
    }
  }
  let vertices = points.keys().to_array()
  vertices.sort()
  { vertices, edges: sorted_keys(sides).map(ends), faces, }
}

///|
/// The cage with the two openings joined that the edges or points are on, and where its points went
/// when they have other numbers.
fn Form::bridged(
  self : Form,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
) -> (Cage, Array[Int32]?) raise FormError {
  let (cage, kept) = match self.definition.hierarchy {
    Some(h) => {
      if h.has_quad_cap_history() {
        deny("Bridge would replace the reserved or retired quad cap face slots")
      }
      let { cage, kept, } = h.materialize()
      (cage, Some(kept))
    }
    None => (self.definition.cage, None)
  }
  let seeds = if edges.is_empty() {
    if vertices.length() != 2 {
      deny("select one edge on each of two free boundaries")
    }
    vertices
  } else {
    let uses = edge_uses(self.logical.faces)
    if !edges.all(e => uses.get(key(e.0, e.1)) is Some([_])) {
      deny("bridge requires free logical boundary edges")
    }
    edges.map(e => e.0)
  }
  let loops = cage.boundary_loops()
  let selected : Map[Int32, Unit] = Map([])
  for seed in seeds {
    let v = landed(kept, seed, cage.points.length())
    if v < 0 {
      deny("selected boundary did not survive materialization")
    }
    match loops.search_by(l => l.contains(v)) {
      Some(id) => selected[id] = ()
      None => deny("select a free boundary")
    }
  }
  let ids = selected.keys().to_array()
  ids.sort()
  guard ids is [first, second] else {
    deny("select exactly two distinct boundary loops")
  }
  let unequal = self.definition.hierarchy is Some(_)
  (cage.bridge(loops[first][0], loops[second][0], unequal~), kept)
}

///|
fn Form::extrude(
  self : Form,
  faces : Array[Int32],
  edges : Array[(Int32, Int32)],
  by : @values.Vec3,
) -> Unit raise FormError {
  self.drag_extrusion(faces, edges, by)
  self.drag = None
}

///|
/// Extrude faces or the edges of an opening while they are dragged: the first position with
/// `checkpoint`, the others for the same faces or edges without. `by` is the whole move so far, as
/// shown: of the points of the cage or, with `surface`, of the surface over them.
pub fn Form::drag_extrusion(
  self : Form,
  faces : Array[Int32],
  edges : Array[(Int32, Int32)],
  by : @values.Vec3,
  checkpoint~ : Bool = true,
  surface~ : Bool = false,
) -> Unit raise FormError {
  if surface {
    self.drag_surface_extrusion(faces, edges, by, checkpoint)
    return
  }
  let { placement, symmetry, hierarchy, .. } = self.definition
  if hierarchy is Some(h) && h.has_quad_cap() {
    deny("extrusion on a Form with a derived cap is not supported yet")
  }
  let source = if checkpoint {
    match (hierarchy, symmetry) {
      (None, None) => Plain(self.definition.cage)
      _ => Refined(self.hierarchy(), symmetry)
    }
  } else {
    guard self.drag is Some(drag) else {
      deny("start an extrusion gesture first")
    }
    if drag.source is Surface(_) {
      deny("continue the extrusion with its original surface mode")
    }
    if drag.revision != self.revision ||
      drag.faces != faces ||
      drag.edges != edges {
      deny("extrusion gesture is stale")
    }
    drag.source
  }
  let by = placement.local_vector(by)
  let front = match source {
    Plain(source) => self.extrude_plain(source, faces, edges, by, checkpoint)
    Refined(source, symmetry) => {
      let (edited, front) = match (faces.is_empty(), edges.is_empty()) {
        (false, true) => (source.extrude_faces(faces, by, symmetry?), [])
        (true, false) =>
          if symmetry is None {
            source.extend_edges(edges, by)
          } else {
            source.extrude_edges(edges, by, symmetry?)
          }
        _ => deny("select faces or boundary edges to extrude")
      }
      self.adopt_hierarchy(edited, checkpoint)
      front
    }
    Surface(_) => deny("continue the extrusion with its original surface mode")
  }
  self.drag = Some({
    source,
    faces: faces.copy(),
    edges: edges.copy(),
    front,
    revision: self.revision,
  })
}

///|
/// Extrude faces or free edges of a cage that isn't refined. Gives the edges at the front.
fn Form::extrude_plain(
  self : Form,
  source : Cage,
  faces : Array[Int32],
  edges : Array[(Int32, Int32)],
  by : @values.Vec3,
  checkpoint : Bool,
) -> Array[(Int32, Int32)] raise FormError {
  let edited = match (faces.is_empty(), edges.is_empty()) {
    (false, true) => source.extrude_faces(faces, by)
    (true, false) => source.extrude_edges(edges, by)
    _ => deny("select faces or boundary edges to extrude")
  }
  let { cage, kept, } = edited
  if cage.faces.length() <= source.faces.length() {
    deny("extrusion needs a region with a boundary")
  }
  let surface = cage.surface(self.levels)
  let front = []
  if faces.is_empty() {
    for wall in cage.faces[source.faces.length():] {
      if wall.length() > 3 {
        front.push(ends(key(wall[2], wall[3])))
      }
    }
  }
  // The later positions keep the numbers of the first.
  let frozen = self.kept_frozen(
    cage,
    None,
    if checkpoint && !faces.is_empty() {
      Some(kept)
    } else {
      None
    },
  )
  if checkpoint {
    self.checkpoint()
  }
  self.definition = { ..self.definition.sculpted(), cage, frozen, }
  self.surface = surface
  self.logical = cage
  self.changed()
  front
}

///|
/// The edges that the extrusion of edges being dragged has moved.
pub fn Form::extruded_edges(self : Form) -> Array[(Int32, Int32)] {
  match self.drag {
    Some(drag) if drag.revision == self.revision => drag.front.copy()
    _ => []
  }
}

///|
/// Make an edit. A Form with a new face over an opening or with a collapsed side only keeps it when
/// `fitted` can make its body.
pub fn Form::edit_fitted(
  self : Form,
  edit : (Form) -> Unit raise FormError,
  fitted : (Definition) -> Unit raise FormError,
) -> Unit raise FormError {
  guard self.definition.hierarchy is Some(h) &&
    (h.has_quad_cap() || h.has_collapse()) else {
    edit(self)
    return
  }
  let next = self.copy()
  edit(next)
  if next.revision != self.revision {
    fitted(next.definition)
    self.restore(next)
    self.revision = next.revision
  }
}

///|
/// The two Forms that edges take a refined one apart into, each with all of its numbers.
fn Form::split_refined(
  self : Form,
  hierarchy : Hierarchy,
  edges : Array[(Int32, Int32)],
) -> (Definition, Definition) raise FormError {
  if self.definition.symmetry is Some(_) {
    deny("refined Unweld requires an independent Form without symmetry")
  }
  let (a, b, _) = hierarchy.split_seam(edges)
  let cages = (a.evaluate(), b.evaluate())
  let kept = (h : Hierarchy) => {
    self.definition.cage.points.mapi((id, _) => {
      if editable(Some(h), id) {
        id
      } else {
        -1
      }
    })
  }
  let (first, second) = self.split_frozen(
    (cages.0, kept(a)),
    (cages.1, kept(b)),
  )
  (
    { ..self.definition, cage: cages.0, hierarchy: Some(a), frozen: first, },
    { ..self.definition, cage: cages.1, hierarchy: Some(b), frozen: second, },
  )
}

///|
/// Take the Form apart along edges that split it in two. The other half becomes a Form beside it,
/// or, when they don't `separate`, both stay in one. Gives the id of the new Form. A refined Form is
/// only taken apart when `fitted` finds that the two bodies are the parts of its own.
pub fn Form::unweld_parts(
  self : Form,
  edges : Array[(Int32, Int32)],
  separate~ : Bool = true,
  name~ : String = "Unwelded Form",
  fitted? : (Definition, (Definition, Definition)) -> Unit raise FormError,
) -> Int32? raise FormError {
  if self.parts.length() >= MAX_PARTS || !part_name(name) {
    deny("Unweld requires a bounded part count and name")
  }
  if self.definition.hierarchy is Some(hierarchy) {
    if !separate || !self.parts.is_empty() {
      deny(
        "refined Unweld requires two separate Forms and no other staged objects",
      )
    }
    let halves = self.split_refined(hierarchy, edges)
    guard fitted is Some(fitted) else {
      deny("the body of a refined Form must be tried before this is done")
    }
    fitted(self.definition, halves)
    self.adopt(halves.0, true)
    return Some(self.push_part(name, halves.1))
  }
  let (a, b) = self.definition.cage.split_seam(edges)
  if !separate {
    let offset = a.cage.points.length()
    let cage = a.cage.disjoint_union(b.cage)
    let moved = b.kept.map(id => if id < 0 { -1 } else { id + offset })
    let (first, second) = self.split_frozen((cage, a.kept), (cage, moved))
    self.adopt(
      {
        ..self.definition.sculpted(),
        cage,
        symmetry: None,
        frozen: closure([..first, ..second], None),
      },
      true,
    )
    return None
  }
  let (first, second) = self.split_frozen((a.cage, a.kept), (b.cage, b.kept))
  let other = {
    ..self.definition.sculpted(),
    cage: b.cage,
    symmetry: None,
    frozen: second,
  }
  self.adopt({ ..other, cage: a.cage, frozen: first, }, true)
  Some(self.push_part(name, other))
}

///|
fn Form::push_part(
  self : Form,
  name : String,
  definition : Definition,
) -> Int32 {
  let id = self.next_part
  self.parts = [..self.parts, { id, name, definition, }]
  self.next_part += 1
  id
}

///|
fn part_name(name : String) -> Bool {
  !name.is_empty() && name.length() <= 256 && !name.contains("\u{0}")
}

///|
/// The frozen points of the two parts, each with its cage and where the points went. A point on the
/// seam is in both.
fn Form::split_frozen(
  self : Form,
  a : (Cage, Array[Int32]),
  b : (Cage, Array[Int32]),
) -> (Array[Int32], Array[Int32]) raise FormError {
  let kept = [[], []]
  let removed = []
  let moved = []
  for id in self.definition.frozen {
    let mut found = false
    for i, part in [a, b] {
      let (cage, map) = part
      let n = landed(Some(map), id, cage.points.length())
      if n >= 0 {
        found = true
        kept[i].push(n)
        if !(self.definition.cage.points[id].dist(cage.points[n]) <=
          FROZEN_MOVED) {
          moved.push(id)
        }
      }
    }
    if !found {
      removed.push(id)
    }
  }
  refuse_frozen(removed, moved)
  (closure(kept[0], None), closure(kept[1], None))
}

///|
/// Sew another Form on, an edge of an opening of this one to an edge of an opening of the other.
pub fn Form::weld_form(
  self : Form,
  other : Definition,
  first : (Int32, Int32),
  second : (Int32, Int32),
) -> Unit raise FormError {
  if self.definition.hierarchy is Some(_) || other.hierarchy is Some(_) {
    deny("Weld requires standalone base cages without local refinement")
  }
  if !other.frozen.is_empty() {
    deny("the other Form has frozen points; unfreeze them there first")
  }
  other.placement.validate()
  let placement = self.definition.placement
  let points = other.cage.points.map(p => {
    placement.local_point(other.placement.point(p))
  })
  let cage = self.definition.cage.weld_openings(
    { ..other.cage, points, },
    first,
    second,
  )
  let frozen = self.kept_frozen(cage, None, None)
  self.adopt(
    { ..self.definition.sculpted(), cage, symmetry: None, frozen, },
    true,
  )
}

///|
/// As `weld_form` with a Form beside this one, which goes.
pub fn Form::weld_part(
  self : Form,
  part : Int32,
  first : (Int32, Int32),
  second : (Int32, Int32),
) -> Unit raise FormError {
  guard self.parts.iter().find_first(p => p.id == part) is Some(other) else {
    deny("no such staged Form")
  }
  self.weld_form(other.definition, first, second)
  self.parts = self.parts.filter(p => p.id != part)
}
