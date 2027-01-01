// A Form while it is edited: what it is made of, how it looks and its own undo history. Ported from
// `crates/engine/src/forms_prototype.rs` and the files beside it, and from
// `crates/doc/src/forms.rs`.

///|
/// The most steps that can be undone.
const MAX_UNDO : Int32 = 64

///|
/// How far an edit may move a frozen point.
const FROZEN_MOVED : Double = 1.0e-6

///|
/// The most Forms that are edited beside the first one.
const MAX_PARTS : Int32 = 16

///|
/// What a Form makes when it is finished.
#derive(Eq)
pub(all) enum FormResult {
  /// A closed solid; a cage with openings is refused.
  Solid
  /// A surface, closed or open.
  Surface
}

///|
/// What a Form is made of. Its parts are never changed in place.
#derive(Eq)
pub(all) struct Definition {
  placement : Placement
  cage : Cage
  parameters : Parameters
  symmetry : Symmetry?
  /// Points that edits leave where they are, in order, with all their copies.
  frozen : Array[Int32]
  /// `None` makes a solid of a closed cage and a surface of an open one.
  result : FormResult?
  /// The file and the object in it that it was read from.
  imported : (String, String)?
  /// What `cage` is refined from in places, or extruded from with symmetry on.
  hierarchy : Hierarchy?
  /// The curves that it was made from.
  pipe : Pipe?
}

///|
pub fn Definition::of(parameters : Parameters) -> Definition raise FormError {
  {
    placement: Placement::new(),
    cage: parameters.build(),
    parameters,
    symmetry: None,
    frozen: [],
    result: None,
    imported: None,
    hierarchy: None,
    pipe: None,
  }
}

///|
/// Refuse a definition that no edit gives, such as one from a damaged file.
pub fn Definition::validate(self : Definition) -> Unit raise FormError {
  if self.imported is Some((file, object)) &&
    (
      file is "" ||
      object is "" ||
      file.length() > 4096 ||
      object.length() > 256 ||
      file.contains("\u{0}") ||
      object.contains("\u{0}")
    ) {
    deny("invalid imported Form provenance")
  }
  if self.pipe is Some(pipe) {
    pipe.validate()
    if pipe.follow_path {
      if self.hierarchy is Some(_) || self.symmetry is Some(_) {
        deny(
          "sculpt a parametric pipe before changing its topology or symmetry",
        )
      }
      if !self.frozen.is_empty() {
        deny(
          "a pipe that follows its path regenerates its points, so none of them can be frozen",
        )
      }
    }
  }
  let count = self.cage.points.length()
  for i, id in self.frozen {
    if id < 0 || id >= count {
      deny("frozen Form point \{id} is not a point of the Form")
    }
    if i > 0 && self.frozen[i - 1] >= id {
      deny("frozen Form points must be distinct and in order")
    }
  }
  for id in closure(self.frozen, self.symmetry) {
    if self.frozen.binary_search(id) is Err(_) {
      let what = if self.symmetry is Some({ circular: Some(_), .. }) {
        "a turned copy"
      } else {
        "the mirror partner"
      }
      deny("Form point \{id} is \{what} of a frozen point but is not frozen")
    }
  }
  self.placement.validate()
  self.parameters.validate()
  if self.symmetry is Some(symmetry) {
    symmetry.validate_record(self.cage)
  }
  if self.hierarchy is Some(hierarchy) {
    if hierarchy.has_trim_wall() && self.symmetry is Some(_) {
      deny("trim walls require a Form without Match or symmetry")
    }
    if hierarchy.has_collapse() && self.symmetry is Some(_) {
      deny("a retained Collapse requires an independent Form without symmetry")
    }
    if hierarchy.has_quad_cap() && self.symmetry is Some(_) {
      deny("a derived quad cap requires an independent Form without symmetry")
    }
    let made = hierarchy.evaluate()
    let cage = self.cage
    let mut same = made.faces == cage.faces &&
      made.points.length() == cage.points.length() &&
      made.edge_creases == cage.edge_creases &&
      made.vertex_creases == cage.vertex_creases
    if same {
      for i, p in made.points {
        if !(p.dist(cage.points[i]) <= 1.0e-8) {
          same = false
        }
      }
    }
    if !same {
      deny("saved Form evaluator disagrees with its hierarchy")
    }
  }
}

///|
/// Its faces as they can be picked, by the points of the cage. One without points is no longer there.
pub fn Definition::faces(
  self : Definition,
) -> Array[Array[Int32]] raise FormError {
  match self.hierarchy {
    Some(hierarchy) => hierarchy.layout().faces
    None => self.cage.faces
  }
}

///|
/// Whether every edge is shared by two faces.
pub fn Definition::is_closed(self : Definition) -> Bool raise FormError {
  edge_uses(self.faces()).values().all(at => at.length() == 2)
}

///|
/// The surface, and the cage with the faces that can be picked.
fn Definition::shown(
  self : Definition,
  levels : Int32,
) -> (SurfacePreview, Cage) raise FormError {
  match self.hierarchy {
    Some(hierarchy) => hierarchy.surface(self.cage, levels)
    None => (self.cage.surface(levels), self.cage)
  }
}

///|
/// Whether an edit can move the point.
fn editable(hierarchy : Hierarchy?, id : Int32) -> Bool {
  match hierarchy {
    Some(hierarchy) =>
      hierarchy.control(id) is Some(_) && !hierarchy.is_retired(id)
    None => true
  }
}

///|
/// Some points with all their copies, in order.
fn closure(ids : Array[Int32], symmetry : Symmetry?) -> Array[Int32] {
  let all : Map[Int32, Unit] = Map([])
  for id in ids {
    all[id] = ()
    if symmetry is Some(s) {
      let mut v = id
      for _ in 1..<@cmp.minimum(s.order(), @geom.MAX_SECTORS) {
        guard v >= 0 && v < s.partners.length() else { break }
        v = s.partners[v]
        all[v] = ()
      }
    }
  }
  let out = all.keys().to_array()
  out.sort()
  out
}

///|
/// Another Form that is edited beside the first one.
pub(all) struct Part {
  id : Int32
  name : String
  definition : Definition
}

///|
priv struct Snapshot {
  definition : Definition
  levels : Int32
  parts : Array[Part]
  next_part : Int32
}

///|
/// How points answer to their controls. Those of a refined Form are followed by the frozen points
/// that they would carry along.
priv struct Response {
  vertices : Array[Int32]
  /// How many of them were asked for.
  asked : Int32
  levels : Int32
  /// Whether for points on the surface or for those of the cage.
  surface : Bool
  matrix : Array[Array[Double]]
}

///|
/// What an extrusion starts from.
priv enum DragSource {
  Plain(Cage)
  Refined(Hierarchy, Symmetry?)
  /// For one that moves the surface.
  Surface(Definition)
}

///|
/// An extrusion that is being dragged.
priv struct Drag {
  source : DragSource
  faces : Array[Int32]
  edges : Array[(Int32, Int32)]
  /// The edges at its front.
  front : Array[(Int32, Int32)]
  revision : Int32
}

///|
struct Form {
  mut definition : Definition
  /// How often the cage is refined to show it.
  mut levels : Int32
  /// Not placed.
  mut surface : SurfacePreview
  /// The cage with the faces that can be picked.
  mut logical : Cage
  mut parts : Array[Part]
  mut next_part : Int32
  undo : Array[Snapshot]
  redo : Array[Snapshot]
  mut revision : Int32
  mut response : Response?
  mut drag : Drag?
  /// The Form as it was when a tool's preview began.
  mut original : Form?
}

///|
pub fn Form::new(
  definition : Definition,
  levels~ : Int32 = 2,
) -> Form raise FormError {
  definition.validate()
  for id in definition.frozen {
    if !editable(definition.hierarchy, id) {
      deny("frozen Form point \{id} is not a control point of the refined Form")
    }
  }
  let (surface, logical) = definition.shown(levels)
  {
    definition,
    levels,
    surface,
    logical,
    parts: [],
    next_part: 1,
    undo: [],
    redo: [],
    revision: 1,
    response: None,
    drag: None,
    original: None,
  }
}

///|
pub fn Form::definition(self : Form) -> Definition {
  self.definition
}

///|
pub fn Form::levels(self : Form) -> Int32 {
  self.levels
}

///|
/// Another number after every change.
pub fn Form::revision(self : Form) -> Int32 {
  self.revision
}

///|
/// The other Forms beside it.
pub fn Form::parts(self : Form) -> Array[Part] {
  self.parts.copy()
}

///|
/// Put another Form beside this one, as it was kept, without a step to take back. Gives its number.
pub fn Form::add_part(
  self : Form,
  name : String,
  definition : Definition,
) -> Int32 raise FormError {
  if self.parts.length() >= MAX_PARTS || !part_name(name) {
    deny("A Form requires a bounded part count and name")
  }
  Form::new(definition, levels=0) |> ignore
  self.revision += 1
  self.push_part(name, definition)
}

///|
/// How many steps can be undone, and how many done again.
pub fn Form::history(self : Form) -> (Int32, Int32) {
  (self.undo.length(), self.redo.length())
}

///|
/// The points of the cage where they are shown.
pub fn Form::points(self : Form) -> Array[@values.Vec3] {
  let placement = self.definition.placement
  self.logical.points.map(p => placement.point(p))
}

///|
/// Its faces as they can be picked, by its points. One without points is no longer there.
pub fn Form::faces(self : Form) -> Array[Array[Int32]] {
  self.logical.faces.map(f => f.copy())
}

///|
/// Whether a point can be picked and moved.
pub fn Form::is_control(self : Form, id : Int32) -> Bool {
  id >= 0 &&
  id < self.logical.points.length() &&
  (
    id >= self.definition.cage.points.length() ||
    editable(self.definition.hierarchy, id)
  )
}

///|
/// The points on the surface that belong to the points of the cage, where they are shown.
pub fn Form::surface_points(self : Form) -> Array[@values.Vec3] {
  let placement = self.definition.placement
  self.surface.vertices.map(p => placement.point(p))
}

///|
/// The surface where it is shown.
pub fn Form::surface(self : Form) -> SurfacePreview {
  let placement = self.definition.placement
  if placement.is_identity() {
    return self.surface
  }
  let point = p => placement.point(p)
  {
    mesh: {
      ..self.surface.mesh,
      positions: self.surface.mesh.positions.map(point),
      normals: self.surface.mesh.normals.map(n => placement.vector(n)),
    },
    vertices: self.surface.vertices.map(point),
    boundaries: self.surface.boundaries.map(b => (b.0, b.1.map(point))),
  }
}

///|
/// The mirror plane as shown: its point nearest the Form's origin and its normal.
pub fn Form::symmetry_plane(self : Form) -> (@values.Vec3, @values.Vec3)? {
  guard self.definition.symmetry is Some(s) else { return None }
  let placement = self.definition.placement
  match map_of(s) {
    Some(Mirror(plane)) =>
      Some(
        (
          placement.point(plane.normal().scale(plane.offset())),
          placement.vector(plane.normal()),
        ),
      )
    _ => None
  }
}

///|
/// The axis that the Form repeats round as shown: its point nearest the Form's origin, its
/// direction and the number of sectors.
pub fn Form::symmetry_axis(self : Form) -> (@values.Vec3, @values.Vec3, Int32)? {
  guard self.definition.symmetry is Some(s) else { return None }
  let placement = self.definition.placement
  match map_of(s) {
    Some(Circular(axis)) =>
      Some(
        (
          placement.point(axis.point()),
          placement.vector(axis.direction()),
          axis.sectors(),
        ),
      )
    _ => None
  }
}

///|
fn map_of(symmetry : Symmetry) -> @geom.SymmetryMap? {
  Some(symmetry.map()) catch {
    FormError(_) => None
  }
}

///|
/// One of the Form's own axes through its origin as shown: 0 X, 1 Y, 2 Z.
pub fn Form::own_axis(
  self : Form,
  axis : Int32,
) -> (@values.Vec3, @values.Vec3) raise FormError {
  let placement = self.definition.placement
  let (x, y, z) = placement.axes
  let direction = match axis {
    0 => x
    1 => y
    2 => z
    _ => deny("axis must be 0, 1 or 2")
  }
  (placement.origin, direction)
}

///|
fn Form::snapshot(self : Form) -> Snapshot {
  {
    definition: self.definition,
    levels: self.levels,
    parts: self.parts,
    next_part: self.next_part,
  }
}

///|
/// Remember the Form as it is for Undo.
fn Form::checkpoint(self : Form) -> Unit {
  if self.undo.length() >= MAX_UNDO {
    self.undo.remove(0) |> ignore
  }
  self.undo.push(self.snapshot())
}

///|
fn Form::changed(self : Form) -> Unit {
  self.response = None
  self.redo.clear()
  self.revision += 1
}

///|
/// Take back the last edit, or do it again.
pub fn Form::step_history(self : Form, redo : Bool) -> Unit raise FormError {
  if self.original is Some(_) {
    deny("apply or cancel the active Form tool first")
  }
  let (from, to) = if redo {
    (self.redo, self.undo)
  } else {
    (self.undo, self.redo)
  }
  guard from.last() is Some(snap) else {
    deny("no Forms history in that direction")
  }
  let (surface, logical) = snap.definition.shown(snap.levels)
  let current = self.snapshot()
  from.pop() |> ignore
  to.push(current)
  self.definition = snap.definition
  self.levels = snap.levels
  self.parts = snap.parts
  self.next_part = snap.next_part
  self.surface = surface
  self.logical = logical
  self.response = None
  self.revision += 1
}

///|
fn Form::copy(self : Form) -> Form {
  { ..self, undo: self.undo.copy(), redo: self.redo.copy(), }
}

///|
fn Form::restore(self : Form, from : Form) -> Unit {
  self.definition = from.definition
  self.levels = from.levels
  self.surface = from.surface
  self.logical = from.logical
  self.parts = from.parts
  self.next_part = from.next_part
  self.undo.clear()
  self.undo.append(from.undo)
  self.redo.clear()
  self.redo.append(from.redo)
  self.response = from.response
  self.drag = None
}

///|
/// Begin a preview: what `preview_tool` does counts as one step, or as none.
pub fn Form::begin_tool(self : Form) -> Unit raise FormError {
  if self.original is Some(_) {
    deny("apply or cancel the active Form tool first")
  }
  self.original = Some(self.copy())
}

///|
/// Do `edit` to the Form as it was when the preview began. When it refuses, the last preview
/// stays.
pub fn Form::preview_tool(
  self : Form,
  edit : (Form) -> Unit raise FormError,
) -> Unit raise FormError {
  guard self.original is Some(source) else {
    deny("start a Form tool preview first")
  }
  let next = source.copy()
  edit(next)
  self.restore(next)
  self.revision += 1
}

///|
/// Keep the preview.
pub fn Form::apply_tool(self : Form) -> Unit raise FormError {
  if self.original is None {
    deny("no Form tool preview is open")
  }
  self.original = None
}

///|
/// Leave the preview; the Form and its history are as before it.
pub fn Form::cancel_tool(self : Form) -> Unit raise FormError {
  guard self.original is Some(source) else {
    deny("no Form tool preview is open")
  }
  self.original = None
  self.restore(source)
  self.revision += 1
}

///|
pub fn Form::has_preview(self : Form) -> Bool {
  self.original is Some(_)
}

///|
/// Show the Form coarser or finer, 0 to 4.
pub fn Form::set_levels(self : Form, levels : Int32) -> Unit raise FormError {
  if levels == self.levels {
    return
  }
  let (surface, _) = self.definition.shown(levels)
  self.checkpoint()
  self.levels = levels
  self.surface = surface
  self.changed()
}

///|
/// What the finished Form is to be.
pub fn Form::set_result(self : Form, result : FormResult?) -> Unit {
  if self.definition.result != result {
    self.definition = { ..self.definition, result, }
    self.revision += 1
  }
}

///|
/// The first points of a refusal, then how many more.
fn listed(ids : Array[Int32]) -> String {
  let names = []
  for id in ids {
    if names.length() == 8 {
      names.push("\{ids.length() - 8} more")
      break
    }
    names.push(id.to_string())
  }
  names.join(", ")
}

///|
/// Refuse an edit that removes or moves these frozen points.
fn refuse_frozen(
  removed : Array[Int32],
  moved : Array[Int32],
) -> Unit raise FormError {
  if !removed.is_empty() {
    deny(
      "this edit would remove frozen points \{listed(removed)}; unfreeze them first",
    )
  }
  if !moved.is_empty() {
    deny(
      "this edit would move frozen points \{listed(moved)}; unfreeze them first",
    )
  }
}

///|
/// Where a point went: `kept` has its new number, -1 for one that is gone.
fn landed(kept : Array[Int32]?, id : Int32, count : Int32) -> Int32 {
  let next = match kept {
    Some(kept) => if id < kept.length() { kept[id] } else { -1 }
    None => id
  }
  if next < count {
    next
  } else {
    -1
  }
}

///|
/// The frozen points when `cage` takes the place of the Form's; refused if one of them goes or
/// moves. Where the numbers stay, a Form that is refined further is compared at the coarser of both
/// levels, where its points stay put.
fn Form::kept_frozen(
  self : Form,
  cage : Cage,
  symmetry : Symmetry?,
  kept : Array[Int32]?,
  hierarchy? : Hierarchy,
) -> Array[Int32] raise FormError {
  if self.definition.frozen.is_empty() {
    return []
  }
  let old = self.definition.hierarchy
  let depth = (h : Hierarchy?) => {
    match h {
      Some(h) => h.depth
      None => 0
    }
  }
  let (from, to) = (depth(old), depth(hierarchy))
  let before = match old {
    Some(h) if to < from && kept is None => h.evaluate_at(to)
    _ => self.definition.cage
  }
  let after = match hierarchy {
    Some(h) if from < to && kept is None => h.evaluate_at(from)
    _ => cage
  }
  let removed = []
  let moved = []
  let out = []
  for id in self.definition.frozen {
    let n = landed(kept, id, cage.points.length())
    if n < 0 || !editable(hierarchy, n) {
      removed.push(id)
    } else {
      out.push(n)
      if id >= before.points.length() ||
        n >= after.points.length() ||
        !(before.points[id].dist(after.points[n]) <= FROZEN_MOVED) {
        moved.push(id)
      }
    }
  }
  refuse_frozen(removed, moved)
  closure(out, symmetry)
}

///|
/// Take another definition, as one step when `checkpoint`.
fn Form::adopt(
  self : Form,
  definition : Definition,
  checkpoint : Bool,
) -> Unit raise FormError {
  let levels = definition.cage.preview_level(self.levels)
  definition.validate()
  let (surface, logical) = definition.shown(levels)
  if checkpoint {
    self.checkpoint()
  }
  self.definition = definition
  self.levels = levels
  self.surface = surface
  self.logical = logical
  self.drag = None
  self.changed()
}

///|
/// Take a new cage as one step. `kept` says where the points went when the edit renumbers them.
fn Form::replace_cage(
  self : Form,
  cage : Cage,
  kept : Array[Int32]?,
) -> Unit raise FormError {
  if self.definition.hierarchy is Some(_) {
    deny("this base topology tool cannot rewrite hierarchical leaves")
  }
  self.adopt_base(cage, kept)
}

///|
/// Take a new cage that isn't refined in places.
fn Form::adopt_base(
  self : Form,
  cage : Cage,
  kept : Array[Int32]?,
) -> Unit raise FormError {
  let symmetry = match self.definition.symmetry {
    Some(s) => Some(s.rederive(cage))
    None => None
  }
  self.install(cage, symmetry, kept)
}

///|
fn Form::install(
  self : Form,
  cage : Cage,
  symmetry : Symmetry?,
  kept : Array[Int32]?,
) -> Unit raise FormError {
  if symmetry is Some(s) {
    s.validate_reflection(cage)
    same_layout(cage.faces, None, s)
  }
  let levels = cage.preview_level(self.levels)
  let surface = cage.surface(levels)
  if cage == self.definition.cage &&
    symmetry == self.definition.symmetry &&
    self.definition.hierarchy is None {
    return
  }
  let frozen = self.kept_frozen(cage, symmetry, kept)
  self.checkpoint()
  self.definition = {
    ..self.definition.sculpted(),
    cage,
    symmetry,
    frozen,
    hierarchy: None,
  }
  self.levels = levels
  self.surface = surface
  self.logical = cage
  self.changed()
}

///|
/// Refuse a symmetry that some face has no image under, or some point an image at another level.
fn same_layout(
  outlines : Array[Array[Int32]],
  hierarchy : Hierarchy?,
  symmetry : Symmetry,
) -> Unit raise FormError {
  let faces : Map[Array[Int32], Unit] = Map([])
  for f in outlines {
    faces[sorted_corners(f)] = ()
  }
  for f in outlines {
    let image = []
    for v in f {
      image.push(symmetry.image(v))
    }
    if !faces.contains(sorted_corners(image)) {
      deny("the local face layout must have the symmetry too")
    }
  }
  if hierarchy is Some(h) {
    for c in h.controls {
      if h.control(symmetry.image(c.0)) != Some(c.1) {
        deny("symmetric controls must share their hierarchical level")
      }
    }
  }
}

///|
/// Begin another primitive in place of the Form, as one step.
pub fn Form::replace(self : Form, next : Form) -> Unit {
  self.checkpoint()
  self.definition = next.definition
  self.surface = next.surface
  self.logical = next.logical
  self.levels = next.levels
  self.changed()
}

///|
/// Mirror every edit about one of the Form's own planes, across X, Y or Z, or no longer.
pub fn Form::set_symmetry(self : Form, axis : Int32?) -> Unit raise FormError {
  let { cage, hierarchy, .. } = self.definition
  if axis is Some(_) && hierarchy is Some(h) && h.has_quad_cap() {
    deny("symmetry on a Form with a derived cap is not supported yet")
  }
  if axis is Some(_) && hierarchy is Some(h) && h.has_trim_wall() {
    deny("remove the derived trim wall before enabling symmetry")
  }
  if axis is Some(_) && hierarchy is Some(h) && h.has_collapse() {
    deny("symmetry requires an untrimmed Form before Collapse")
  }
  let symmetry = match axis {
    Some(axis) => {
      let s = Symmetry::new(cage, axis)
      same_layout(self.logical.faces, self.definition.hierarchy, s)
      s.validate_reflection(cage)
      Some(s)
    }
    None => None
  }
  if symmetry != self.definition.symmetry {
    self.checkpoint()
    self.definition = {
      ..self.definition.sculpted(),
      symmetry,
      frozen: closure(self.definition.frozen, symmetry),
    }
    self.changed()
  }
}

///|
fn Form::check_symmetry_tool(
  self : Form,
  tool : String,
  tolerance : Double,
) -> Unit raise FormError {
  if self.definition.hierarchy is Some(_) {
    deny("\{tool} works on an unrefined Form; use it before refining")
  }
  if !(tolerance >= 0.0 && tolerance <= 10.0) {
    deny("\{tool} tolerance must be 0..10 mm")
  }
}

///|
/// Mirror the Form about a plane given as shown and keep it mirrored.
pub fn Form::make_symmetric(
  self : Form,
  origin : @values.Vec3,
  normal : @values.Vec3,
  keep : MirrorKeep,
  tolerance~ : Double = 0.01,
) -> SymmetryReport raise FormError {
  self.check_symmetry_tool("Make Symmetric", tolerance)
  let placement = self.definition.placement
  guard @geom.MirrorPlane::through(
      placement.local_point(origin),
      placement.local_vector(normal),
    )
    is Some(plane) else {
    deny("the mirror plane needs a finite origin and a normal")
  }
  let made = self.definition.cage.make_mirrored(plane, keep, tolerance)
  self.install(made.cage, Some(made.symmetry), None)
  made.report
}

///|
/// Repeat the Form round an axis given as shown and keep it repeated.
pub fn Form::make_circular(
  self : Form,
  origin : @values.Vec3,
  direction : @values.Vec3,
  sectors : Int32,
  keep : CircularKeep,
  tolerance~ : Double = 0.01,
) -> SymmetryReport raise FormError {
  self.check_symmetry_tool("Make Circular", tolerance)
  let placement = self.definition.placement
  guard @geom.CircularAxis::new(
      placement.local_point(origin),
      placement.local_vector(direction),
      sectors,
    )
    is Some(axis) else {
    deny(
      "the axis needs a finite origin, a direction and 2 to \{@geom.MAX_SECTORS} sectors",
    )
  }
  let made = self.definition.cage.make_repeated(axis, keep, tolerance)
  self.install(made.cage, Some(made.symmetry), None)
  made.report
}

///|
/// Faces with all their images.
pub fn Form::with_images(
  self : Form,
  faces : Array[Int32],
) -> Array[Int32] raise FormError {
  match self.definition.symmetry {
    Some(s) => s.mirror_face_selection(self.logical.faces, faces)
    None => faces
  }
}

///|
/// Points, edges and faces that were picked.
pub(all) struct Picked {
  vertices : Array[Int32]
  edges : Array[(Int32, Int32)]
  faces : Array[Int32]
}

///|
pub fn Picked::new(
  vertices~ : Array[Int32] = [],
  edges~ : Array[(Int32, Int32)] = [],
  faces~ : Array[Int32] = [],
) -> Picked {
  { vertices, edges, faces, }
}

///|
/// Hold points where they are, or no longer: those picked with all their copies, or all.
pub fn Form::freeze(
  self : Form,
  picked : Picked?,
  freeze : Bool,
) -> Unit raise FormError {
  let { symmetry, hierarchy, .. } = self.definition
  let shown = self.logical.faces
  let points = self.logical.points.length()
  let chosen : Array[Int32] = []
  match picked {
    None =>
      for f in shown {
        chosen.append(f)
      }
    Some({ vertices, edges, faces, }) => {
      if vertices.is_empty() && edges.is_empty() && faces.is_empty() {
        deny("select points, edges or faces")
      }
      if vertices.length() > points {
        deny("more points than the Form has")
      }
      if edges.length() > points * 4 {
        deny("more edges than the Form has")
      }
      if faces.length() > shown.length() {
        deny("more faces than the Form has")
      }
      chosen.append(vertices)
      for e in edges {
        chosen.append([e.0, e.1])
      }
      for id in chosen {
        if id < 0 || id >= points || !editable(hierarchy, id) {
          deny("point \{id} is not an editable point of this Form")
        }
      }
      for id in faces {
        if id < 0 || id >= shown.length() || shown[id].is_empty() {
          deny("face \{id} is not a face of this Form")
        }
        chosen.append(shown[id])
      }
    }
  }
  let chosen = closure(chosen, symmetry)
  let before = self.definition.frozen
  let frozen = if freeze {
    closure([..before, ..chosen], symmetry)
  } else {
    before.filter(id => chosen.binary_search(id) is Err(_))
  }
  if frozen == before {
    return
  }
  self.checkpoint()
  self.definition = { ..self.definition.sculpted(), frozen, }
  self.changed()
}

///|
/// Move, turn or scale the Form as a whole, frozen points too.
pub fn Form::transform(
  self : Form,
  matrix : @geom.Matrix,
  checkpoint~ : Bool = true,
) -> Unit raise FormError {
  Placement::of_matrix(matrix) |> ignore
  let before = self.definition.placement
  let placement = Placement::of_matrix(
    before.matrix().then(matrix) catch {
      _ => deny("Form placement must be a finite rigid transform")
    },
  )
  if !self.definition.cage.points.all(p => bounded(placement.point(p))) {
    deny("placed Form controls must remain within 100000 mm")
  }
  let near = (a : @values.Vec3, b : @values.Vec3) => {
    (a.x - b.x).abs() < 1.0e-12 &&
    (a.y - b.y).abs() < 1.0e-12 &&
    (a.z - b.z).abs() < 1.0e-12
  }
  if near(placement.origin, before.origin) &&
    near(placement.axes.0, before.axes.0) &&
    near(placement.axes.1, before.axes.1) &&
    near(placement.axes.2, before.axes.2) {
    return
  }
  if checkpoint {
    self.checkpoint()
  }
  self.definition = { ..self.definition, placement, }
  self.drag = None
  self.redo.clear()
  self.revision += 1
}

///|
/// Stretch the Form as a whole: its frame turns with it, its points take the rest.
fn Form::stretch(
  self : Form,
  matrix : @geom.Matrix,
  checkpoint : Bool,
) -> Unit raise FormError {
  let before = self.definition.placement
  let linear = { ..matrix, t: @geom.row4(0, 0, 0, 1), }
  let (x, y, _) = before.axes
  guard @geom.proper_frame(linear.apply_point(x), linear.apply_point(y))
    is Some(axes) else {
    deny("Form scale collapses an axis or plane")
  }
  let placement = { origin: matrix.apply_point(before.origin), axes, }
  placement.validate()
  let inside = (v : @values.Vec3) => {
    placement.local_vector(linear.apply_point(before.vector(v)))
  }
  let old = self.definition.cage
  let hierarchy = match self.definition.hierarchy {
    Some(h) => Some(h.stretched(inside))
    None => None
  }
  let cage = match hierarchy {
    Some(h) => h.evaluate()
    None => { ..old, points: old.points.map(inside), }
  }
  let symmetry = match self.definition.symmetry {
    None => None
    Some(s) => {
      let skewed = if s.circular is Some(_) {
        "this scale would skew the circular symmetry; disable symmetry before applying it"
      } else {
        "this scale would skew the mirror plane; disable symmetry before applying it"
      }
      let next = if s.normal is Some(_) || s.circular is Some(_) {
        match s.map().mapped(inside) {
          Some(map) => Symmetry::of(map, s.partners)
          None => deny(skewed)
        }
      } else {
        guard own_axis(s.axis) is Some(axis) else {
          deny("invalid symmetry axis")
        }
        { ..s, origin: s.origin * inside(axis).dot(axis), }
      }
      let map = next.map()
      for i, j in next.partners {
        if !(map.point(cage.points[i], 1).dist(cage.points[j]) <= 2.0e-6) {
          deny(skewed)
        }
      }
      Some(next)
    }
  }
  if !old.points.all(p => bounded(matrix.apply_point(before.point(p)))) {
    deny("scaled Form controls must remain within 100000 mm")
  }
  self.adopt(
    { ..self.definition.sculpted(), placement, cage, symmetry, hierarchy, },
    checkpoint,
  )
}

///|
/// Put points of the cage at `positions` as shown. With symmetry on their copies follow, and frozen
/// ones stay. Moving every point moves the Form as a whole where it can. `checkpoint` is false for
/// all but the first position of a drag.
pub fn Form::set_points(
  self : Form,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint~ : Bool = true,
) -> Unit raise FormError {
  if self.as_a_whole(ids, positions, checkpoint, self.points()) {
    return
  }
  let (ids, positions) = self.movable(ids, positions)
  self.set_local(ids, positions, checkpoint)
}

///|
/// As `set_points` for the points on the surface that belong to points of the cage. The controls of
/// the points given move so that these come to lie there.
pub fn Form::set_surface_points(
  self : Form,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint~ : Bool = true,
) -> Unit raise FormError {
  if self.as_a_whole(ids, positions, checkpoint, self.surface_points()) {
    return
  }
  let (ids, positions) = self.movable(ids, positions)
  self.put_surface(ids, positions, checkpoint)
}

///|
/// Put points on the surface at `positions` in the frame of the Form.
fn Form::put_surface(
  self : Form,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint : Bool,
) -> Unit raise FormError {
  if self.definition.hierarchy is Some(hierarchy) {
    self.set_refined(hierarchy, ids, positions, checkpoint, true)
  } else if self.definition.symmetry is Some(symmetry) {
    let targets : Map[Int32, @values.Vec3] = Map([])
    for i, id in ids {
      if targets.contains(id) {
        deny("duplicate surface vertex")
      }
      targets[id] = positions[i]
    }
    symmetry.constrain(self.definition.cage, targets)
    let ids = targets.keys().to_array()
    ids.sort()
    self.solve_surface(ids, ids.map(id => targets[id]), checkpoint)
  } else {
    self.solve_surface(ids, positions, checkpoint)
  }
}

///|
/// The targets in the frame of the Form, without those of frozen points.
fn Form::movable(
  self : Form,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
) -> (Array[Int32], Array[@values.Vec3]) raise FormError {
  if ids.length() != positions.length() {
    deny("select matching vertices and positions")
  }
  let placement = self.definition.placement
  let kept = []
  let targets = []
  for i, id in ids {
    if self.definition.frozen.binary_search(id) is Err(_) {
      kept.push(id)
      targets.push(placement.local_point(positions[i]))
    }
  }
  if kept.is_empty() && !ids.is_empty() {
    deny("the selected points are frozen")
  }
  (kept, targets)
}

///|
/// Whether `ids` are all points and one map takes them from `source` to `positions`; then it is
/// done to the Form.
fn Form::as_a_whole(
  self : Form,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint : Bool,
  source : Array[@values.Vec3],
) -> Bool raise FormError {
  let cage = self.logical
  if ids.is_empty() || ids.length() != positions.length() {
    return false
  }
  let left = Array::make(cage.points.length(), false)
  let mut count = 0
  for f in cage.faces {
    for v in f {
      if !left[v] {
        left[v] = true
        count += 1
      }
    }
  }
  if ids.length() != count {
    return false
  }
  for id in ids {
    if id < 0 || id >= left.length() || !left[id] {
      return false
    }
    left[id] = false
  }
  match fit_between(ids.map(id => source[id]), positions) {
    Some(Rigid(map)) => self.transform(map, checkpoint~)
    Some(Affine(map)) => self.stretch(map, checkpoint)
    None => return false
  }
  true
}

///|
fn Form::set_local(
  self : Form,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint : Bool,
) -> Unit raise FormError {
  if self.definition.hierarchy is Some(hierarchy) {
    self.set_refined(hierarchy, ids, positions, checkpoint, false)
    return
  }
  let old = self.definition.cage
  if ids.is_empty() ||
    ids.length() != positions.length() ||
    ids.length() > old.points.length() {
    deny("select matching vertices and positions")
  }
  let targets : Map[Int32, @values.Vec3] = Map([])
  for i, id in ids {
    if targets.contains(id) {
      deny("duplicate control vertex")
    }
    old.point(id) |> ignore
    let p = positions[i]
    if !p.is_finite() || p.len() > MAX_REACH {
      deny("invalid Form guide position")
    }
    targets[id] = p
  }
  if self.definition.symmetry is Some(symmetry) {
    symmetry.constrain(old, targets)
  }
  let points = old.points.copy()
  for id, p in targets {
    points[id] = p
  }
  if points == old.points {
    return
  }
  let cage = { ..old, points, }
  self.kept_frozen(cage, None, None) |> ignore
  let surface = cage.surface(self.levels)
  if checkpoint {
    self.checkpoint()
  }
  self.definition = { ..self.definition.sculpted(), cage, }
  self.surface = surface
  self.logical = cage
  // How the surface answers to the points doesn't depend on where they are.
  let response = self.response
  self.changed()
  self.response = response
}

///|
/// What `targets` points on the surface would cost to solve for.
fn Form::solve_cost(self : Form, targets : Int32) -> Double {
  let faces = self.definition.cage.faces
  let mut samples = 0.0
  for f in faces {
    let n = f.length().to_double()
    samples += if self.levels == 0 { n - 2.0 } else { n }
  }
  if self.levels > 0 {
    samples *= 2.0
    for _ in 1..<self.levels {
      samples *= 4.0
    }
  }
  samples * targets.to_double()
}

///|
fn Form::solve_surface(
  self : Form,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint : Bool,
) -> Unit raise FormError {
  let n = ids.length()
  let cage = self.definition.cage
  if self.solve_cost(n) > 4.0e6 {
    deny(
      "surface solve budget exceeded; lower preview subdivision or select fewer elements",
    )
  }
  if n < 1 || n > 256 {
    deny("surface edits require 1..256 matching vertices and positions")
  }
  let seen : Map[Int32, Unit] = Map([])
  for id in ids {
    if id < 0 || id >= cage.points.length() || seen.contains(id) {
      deny("surface selection contains duplicate or invalid vertices")
    }
    seen[id] = ()
  }
  let response = match self.response {
    Some(r) if r.vertices == ids && r.levels == self.levels => r
    _ => {
      let matrix = Array::makei(n, _ => Array::make(n, 0.0))
      for column, control in ids {
        let points = Array::make(cage.points.length(), @values.vec3(0, 0, 0))
        points[control] = @values.vec3(1, 0, 0)
        let limit = { ..cage, points, }.refined(self.levels).limit_vertices()
        for row, vertex in ids {
          matrix[row][column] = limit[vertex].x
        }
      }
      {
        vertices: ids.copy(),
        asked: n,
        levels: self.levels,
        surface: true,
        matrix,
      }
    }
  }
  self.response = Some(response)
  let wanted = []
  for i, id in ids {
    if !positions[i].is_finite() {
      deny("surface positions must be finite")
    }
    wanted.push(positions[i] - self.surface.vertices[id])
  }
  let by = solve_response(response.matrix, wanted)
  self.set_local(
    ids,
    Array::makei(n, i => cage.points[ids[i]] + by[i]),
    checkpoint,
  )
}

///|
/// The smallest moves of the controls that move the surface by `wanted`. A cage can have moves that
/// its surface doesn't feel, such as every other corner of a cube the other way.
fn solve_response(
  matrix : Array[Array[Double]],
  wanted : Array[@values.Vec3],
) -> Array[@values.Vec3] raise FormError {
  let n = wanted.length()
  let a = matrix.map(r => r.copy())
  let b = wanted.copy()
  let pivots = []
  for column in 0..<n {
    let row = pivots.length()
    let mut pivot = row
    for i in row..<n {
      if a[i][column].abs() >= a[pivot][column].abs() {
        pivot = i
      }
    }
    let diagonal = a[pivot][column]
    if !diagonal.is_finite() {
      deny("nonfinite surface response")
    }
    if diagonal.abs() < 1.0e-12 {
      continue
    }
    a.swap(row, pivot)
    b.swap(row, pivot)
    for i, v in a[row] {
      a[row][i] = v / diagonal
    }
    b[row] = b[row].over(diagonal)
    for i in 0..<n {
      if i != row {
        let factor = a[i][column]
        for j, s in a[row] {
          a[i][j] -= factor * s
        }
        b[i] = b[i] - b[row].scale(factor)
      }
    }
    pivots.push(column)
  }
  let mut scale = 1.0
  for v in wanted {
    if v.len() > scale {
      scale = v.len()
    }
  }
  for i in pivots.length()..<n {
    if !(b[i].len() <= 1.0e-9 * scale) {
      deny(
        "requested surface positions conflict with the subdivision constraints",
      )
    }
  }
  let out = Array::make(n, @values.vec3(0, 0, 0))
  for row, column in pivots {
    out[column] = b[row]
  }
  let nulls = []
  for column in 0..<n {
    if !pivots.contains(column) {
      let z = Array::make(n, 0.0)
      z[column] = 1.0
      for row, pivot in pivots {
        z[pivot] = -a[row][column]
      }
      nulls.push(z)
    }
  }
  if !nulls.is_empty() {
    let gram = nulls.map(x => {
      nulls.map(y => {
        let mut sum = 0.0
        for i, v in x {
          sum += v * y[i]
        }
        sum
      })
    })
    let shares = solve_square(gram, nulls.map(z => weighted(z, out)))
    for k, z in nulls {
      for i, w in z {
        out[i] = out[i] - shares[k].scale(w)
      }
    }
  }
  for i, row in matrix {
    let actual = weighted(row, out)
    if !(actual.dist(wanted[i]) <= 1.0e-8 * scale) {
      deny("surface response could not meet its positional tolerance")
    }
  }
  out
}

///|
fn weighted(
  weights : Array[Double],
  points : Array[@values.Vec3],
) -> @values.Vec3 {
  let mut sum = @values.vec3(0, 0, 0)
  for i, w in weights {
    sum = sum + points[i].scale(w)
  }
  sum
}

///|
/// Solve `a · x = b`; both are used up.
fn solve_square(
  a : Array[Array[Double]],
  b : Array[@values.Vec3],
) -> Array[@values.Vec3] raise FormError {
  let n = b.length()
  for k in 0..<n {
    let mut pivot = k
    for i in k..<n {
      if a[i][k].abs() >= a[pivot][k].abs() {
        pivot = i
      }
    }
    a.swap(k, pivot)
    b.swap(k, pivot)
    let diagonal = a[k][k]
    if !diagonal.is_finite() || diagonal.abs() < 1.0e-12 {
      deny("surface selection has no independent control response")
    }
    for i in (k + 1)..<n {
      let factor = a[i][k] / diagonal
      for j in k..<n {
        a[i][j] -= factor * a[k][j]
      }
      b[i] = b[i] - b[k].scale(factor)
    }
  }
  for i = n - 1; i >= 0; i = i - 1 {
    for j in (i + 1)..<n {
      b[i] = b[i] - b[j].scale(a[i][j])
    }
    b[i] = b[i].over(a[i][i])
    if !b[i].is_finite() {
      deny("surface control response exceeded its bounds")
    }
  }
  b
}

///|
/// Straighten points onto a line or flatten them onto a plane, given as shown or the one that fits
/// best. `surface` picks the points on the surface.
pub fn Form::project(
  self : Form,
  ids : Array[Int32],
  tool : Projection,
  surface~ : Bool = false,
  direction? : @values.Vec3,
  origin? : @values.Vec3,
) -> Unit raise FormError {
  let source = if surface { self.surface_points() } else { self.points() }
  if ids.length() > source.length() {
    deny("too many selected Form vertices")
  }
  let seen : Map[Int32, Unit] = Map([])
  let points = []
  for id in ids {
    if seen.contains(id) {
      deny("select distinct Form vertices")
    }
    seen[id] = ()
    if id < 0 || id >= source.length() {
      deny("invalid Form vertex")
    }
    points.push(source[id])
  }
  let feet = project(points, tool, direction?, origin?)
  if surface {
    self.set_surface_points(ids, feet)
  } else {
    self.set_points(ids, feet)
  }
}

///|
/// Smooth points, each with a weight from 0 to 1, or all when none are given. The copies of a point
/// move as it does.
pub fn Form::smooth(
  self : Form,
  picked : Array[(Int32, Double)],
  mode : Smoothing,
  surface~ : Bool = false,
  strength~ : Double = 0.5,
  iterations~ : Int32 = 1,
) -> Unit raise FormError {
  let { cage, symmetry, hierarchy, .. } = self.definition
  let source = if surface { self.surface_points() } else { self.points() }
  let moving : Map[Int32, Double] = Map([])
  if picked.is_empty() {
    for f in self.logical.faces {
      for v in f {
        moving[v] = 1.0
      }
    }
  }
  for pair in picked {
    let (id, weight) = pair
    if !(weight >= 0.0 && weight <= 1.0) {
      deny("give one weight from 0 to 1 per point")
    }
    if !self.is_control(id) || moving.contains(id) {
      deny("point \{id} is not a point of this Form, or is listed twice")
    }
    moving[id] = weight
  }
  let ids = moving.keys().to_array()
  ids.sort()
  if symmetry is Some(s) {
    let given = ids.map(id => (id, moving[id]))
    for pair in given {
      let (id, weight) = pair
      let partner = s.partners[id]
      let shared = match moving.get(partner) {
        Some(other) if other > weight => other
        _ => weight
      }
      moving[id] = shared
      moving[partner] = shared
    }
  }
  // The rim of a wall on a side of a hole follows its foot.
  let ids = moving.keys().filter(id => id < cage.points.length()).to_array()
  ids.sort()
  let moving = ids.map(id => (id, moving[id]))
  let moved = match hierarchy {
    Some(h) => h.smooth(cage, source, moving, mode, strength, iterations)
    None => cage.smooth(source, moving, mode, strength, iterations)
  }
  if moved.is_empty() {
    deny(
      "nothing moves: the points are already in place or are held; the corners of a rim, sharp points, crease ends and the rim of a Form Surface always stay",
    )
  }
  let ids = moved.map(m => m.0)
  let to = moved.map(m => m.1)
  // These are solved for, which has a limit.
  let solved = surface || hierarchy is Some(_)
  try {
    if surface {
      self.set_surface_points(ids, to)
    } else {
      self.set_points(ids, to)
    }
  } catch {
    FormError(why) =>
      deny(
        if solved {
          "\{why}; \{ids.length()} points would move"
        } else {
          why
        },
      )
  }
}
