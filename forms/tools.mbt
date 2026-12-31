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
  /// Delete the faces and fill what they leave.
  EraseAndFill
  /// Join two openings.
  Bridge
  /// Put points together in their middle.
  Weld
  /// Cut the faces off along their rim.
  Unweld
  /// Give the skin a thickness; whether the rims stay sharp.
  Thicken(Double, Bool)
  /// How sharp the edges and points are, 0 to 10.
  Crease(Double)
}

///|
/// What an edit needs that can't be built yet.
const NEEDS_REFINING : String = "extruding a Form with symmetry isn't built here yet; turn symmetry off first"

///|
/// Use a tool on what was picked, as one step. With symmetry on it is used on the images too.
pub fn Form::use_tool(
  self : Form,
  tool : Tool,
  picked : Picked,
) -> Unit raise FormError {
  let { cage, symmetry, .. } = self.definition
  let { vertices, edges, faces, } = picked
  let edges = if tool is DeleteEdges {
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
  let picked = match symmetry {
    None => { vertices, edges, faces, }
    Some(s) => {
      match tool {
        ExtrudeFaces(_) | ExtrudeEdges(_) => deny(NEEDS_REFINING)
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
  match tool {
    ExtrudeFaces(by) => self.extrude(faces, [], by)
    ExtrudeEdges(by) => self.extrude([], edges, by)
    Bridge => self.replace_cage(self.bridged(edges, vertices), None)
    Crease(sharpness) =>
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
/// The cage with the two openings joined that the edges or points are on.
fn Form::bridged(
  self : Form,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
) -> Cage raise FormError {
  let cage = self.definition.cage
  let seeds = if edges.is_empty() {
    if vertices.length() != 2 {
      deny("select one edge on each of two free boundaries")
    }
    vertices
  } else {
    let uses = edge_uses(cage.faces)
    if !edges.all(e => uses.get(key(e.0, e.1)) is Some([_])) {
      deny("bridge requires free logical boundary edges")
    }
    edges.map(e => e.0)
  }
  let loops = cage.boundary_loops()
  let selected : Map[Int32, Unit] = Map([])
  for v in seeds {
    if v < 0 || v >= cage.points.length() {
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
  cage.bridge(loops[first][0], loops[second][0])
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
/// shown.
pub fn Form::drag_extrusion(
  self : Form,
  faces : Array[Int32],
  edges : Array[(Int32, Int32)],
  by : @values.Vec3,
  checkpoint~ : Bool = true,
) -> Unit raise FormError {
  let { placement, symmetry, .. } = self.definition
  if symmetry is Some(_) {
    deny(NEEDS_REFINING)
  }
  let source = if checkpoint {
    self.definition.cage
  } else {
    guard self.drag is Some(drag) else {
      deny("start an extrusion gesture first")
    }
    if drag.revision != self.revision ||
      drag.faces != faces ||
      drag.edges != edges {
      deny("extrusion gesture is stale")
    }
    drag.source
  }
  let by = placement.local_vector(by)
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
  self.definition = { ..self.definition, cage, frozen, }
  self.surface = surface
  self.changed()
  self.drag = Some({
    source,
    faces: faces.copy(),
    edges: edges.copy(),
    front,
    revision: self.revision,
  })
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
/// Cut a ring of edges across the faces beside `edge`, at `fraction` of it from its lower point.
/// Gives the new edges.
pub fn Form::insert_loop(
  self : Form,
  edge : (Int32, Int32),
  fraction : Double,
) -> Array[(Int32, Int32)] raise FormError {
  let { cage, symmetry, .. } = self.definition
  let (cut, seams) = match symmetry {
    Some(s) => cage.insert_mirrored_edge_ring(edge, fraction, s)
    None => cage.insert_edge_ring(edge, fraction)
  }
  self.replace_cage(cut, None)
  seams.map(s => ends(key(s.0, s.1)))
}

///|
/// Take the Form apart along edges that split it in two. The other half becomes a Form beside it,
/// or, when they don't `separate`, both stay in one. Gives the id of the new Form.
pub fn Form::unweld_parts(
  self : Form,
  edges : Array[(Int32, Int32)],
  separate~ : Bool = true,
  name~ : String = "Unwelded Form",
) -> Int32? raise FormError {
  if self.parts.length() >= MAX_PARTS || !part_name(name) {
    deny("Unweld requires a bounded part count and name")
  }
  let (a, b) = self.definition.cage.split_seam(edges)
  if !separate {
    let offset = a.cage.points.length()
    let cage = a.cage.disjoint_union(b.cage)
    let moved = b.kept.map(id => if id < 0 { -1 } else { id + offset })
    let (first, second) = self.split_frozen((cage, a.kept), (cage, moved))
    self.adopt(
      {
        ..self.definition,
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
    ..self.definition,
    cage: b.cage,
    symmetry: None,
    frozen: second,
  }
  self.adopt({ ..other, cage: a.cage, frozen: first, }, true)
  let id = self.next_part
  self.parts = [..self.parts, { id, name, definition: other, }]
  self.next_part += 1
  Some(id)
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
  self.adopt({ ..self.definition, cage, symmetry: None, frozen, }, true)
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
