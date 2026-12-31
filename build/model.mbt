// A design with its bodies: every feature of the timeline worked out in order, again after
// a change of a parameter, and the bodies as they stand after any of them. Ported from
// `Model::evaluate` of `crates/doc/src/eval.rs`, `appearance_chain` of
// `crates/doc/src/appearance.rs` and `Visibility` of `crates/doc/src/document.rs`.

///|
/// What came of a feature.
pub enum Outcome {
  /// A sketch, or a construction plane: where it lies, and whether that is only as the
  /// design stored it (a plane on a face, which is not looked up again).
  Sketch(plane~ : @values.Plane, stored~ : Bool)
  /// It did what it does.
  Made
  Suppressed
  /// This package can't do what it does; the bodies it changes are marked so.
  NotCovered(String)
  /// SolidCraft refuses it too, in these words.
  Failed(String)
}

///|
/// A feature, worked out.
pub struct FeatureResult {
  /// Its place in the timeline, from 0.
  index : Int32
  id : UInt64
  name : String
  /// `extrude`, `box`, …
  kind : String
  /// `new_body`, `join`, `cut` or `intersect`, for what has one.
  operation : String?
  component : UInt64
  outcome : Outcome
  /// What SolidCraft says of it as a warning, and what this package leaves out.
  notes : Array[String]
  /// The bodies it made or changed, as they were after it.
  bodies : Array[Body]
  /// All bodies after it: the same list when it changed none.
  after : Array[Body]
}

///|
/// Why it did not do its work, in a sentence.
pub fn FeatureResult::reason(self : FeatureResult) -> String? {
  match self.outcome {
    NotCovered(what) => Some("Not rebuilt: \{what} can't be rebuilt yet.")
    Failed(why) => Some(why)
    _ => None
  }
}

///|
/// A component of the design.
pub struct Component {
  id : UInt64
  name : String
  /// The component it is in: 0 is the design itself.
  parent : UInt64
}

///|
/// A body where the design shows it.
pub struct Shown {
  /// The same for the same body whatever changes.
  key : String
  /// Changes with the record and the placement, and only then.
  revision : Int32
  /// The same for every place of one body: what doesn't depend on where it is (volume,
  /// area, counts) need be worked out once.
  own_revision : Int32
  name : String
  /// Its name as the app lists it: its own at the first place of its component, with the
  /// names of the occurrences it goes through at the others, `Plate (Plate:2)`.
  title : String
  component : UInt64
  /// The occurrences it is placed through, from the outermost.
  path : Array[UInt64]
  /// Where this place puts the body. Two places of one body differ by this only.
  place : Placement
  /// Its record, where it is in the design; `None` when it can't be made.
  brep : @brep.Brep?
  /// The names of its faces, in their order.
  faces : Array[FaceName]
  /// It is a surface: it has an area and no volume.
  sheet : Bool
  /// It is sheet metal.
  metal : Bool
  /// What the perforations of a sheet metal body take from its measure: its record lacks them.
  holes : Holes?
  visible : Bool
  /// Red, green and blue, 0 to 255; `None` where neither the design nor its file gives it one.
  color : (Int32, Int32, Int32)?
  /// What its colour is called in a file.
  color_name : String?
  /// 0 to 1.
  opacity : Double
  /// The looks of single faces: the face, its colour, its opacity.
  face_looks : Array[(Int32, (Int32, Int32, Int32), Double)]
  /// What those colours are called in a file: the face and the name.
  face_color_names : Array[(Int32, String)]
  /// Why one of those colours may belong on another face, or a colour is missing.
  face_looks_doubt : String?
  /// The features that made and changed it, by their places in the timeline.
  features : Array[Int32]
  /// Why it is not as SolidCraft makes it, in plain sentences.
  not_final : String?
  /// What to know of it though SolidCraft makes it so too, in a plain sentence.
  remark : String?
  /// The threads on it, noted and cut, where it is in the design.
  threads : Array[NotedThread]
  /// Why it may have others.
  threads_doubt : String?
  /// Why its name may be another body's, in a plain sentence. Its shape is not in doubt for that.
  name_note : String?
}

///|
/// A design, open, with everything its timeline makes.
pub struct Model {
  design : @design.Design
  priv mut run : Run
  priv mut results : Array[FeatureResult]
  priv mut marker : Int32
  /// What the joints driven since the design was opened were at before, by id.
  priv undriven : Map[UInt64, (Array[Double], Array[String?])]
}

///|
pub fn Model::open(bytes : Bytes) -> Model raise @design.DesignError {
  Model::of(@design.Design::open(bytes))
}

///|
pub fn Model::of(design : @design.Design) -> Model raise @design.DesignError {
  let (run, results) = Run::worked_out(design, None, AsSaved)
  let model = {
    design,
    run,
    results,
    marker: run.document.marker,
    undriven: Map([]),
  }
  model.write_poses()
  if model.settle_captures(opening=true) {
    model.work_out(AsSaved)
  }
  model.stand()
  model
}

///|
/// Every feature of the design, worked out.
pub fn evaluate(
  design : @design.Design,
) -> Array[FeatureResult] raise @design.DesignError {
  Run::worked_out(design, None, AsSaved).1
}

///|
/// The steps worked out; once more where one copied a body at a placement that a pattern of
/// components puts elsewhere now.
fn Run::worked_out(
  design : @design.Design,
  before : Run?,
  placing : Placing,
) -> (Run, Array[FeatureResult]) raise @design.DesignError {
  let run = Run::new(design, before, placing~)
  let results = run.evaluate()
  if run.copied_where_placed() {
    return (run, results)
  }
  let again = Run::new(design, Some(run), placing~)
  again.stand_as(run)
  let results = again.evaluate()
  (again, results)
}

///|
/// Works the design out again after a change made to `design` itself. What was made from
/// the same is kept, the same object.
pub fn Model::update(self : Model) -> Unit raise @design.DesignError {
  // The copies that joints place stand where the last solve put them until the design changes.
  let placing = match self.run.placing {
    ByPatterns(_) as solved if Document::read(self.design).root ==
      self.run.document.root => solved
    _ => Marked
  }
  self.work_out(placing)
  // Once more where a joint went with a copy: what it held follows its pattern again.
  for _ in 0..<3 {
    if !self.write_copies() {
      break
    }
    self.work_out(placing)
  }
  if self.follow_moves() {
    self.work_out(placing)
    if self.write_copies() {
      self.work_out(placing)
    }
  }
  // What captured positions and joints moved, the steps after them see.
  if self.settle_captures() {
    self.work_out(Marked)
  }
  // With joints, once these are solved.
  if self.has_joints() {
    self.run.behind = self.images_to_follow()
  } else {
    self.follow_mirrors(Some(Set([])))
  }
  self.stand()
}

///|
fn Model::work_out(
  self : Model,
  placing : Placing,
) -> Unit raise @design.DesignError {
  let (run, results) = Run::worked_out(self.design, Some(self.run), placing)
  self.results = results
  self.run = run
  if self.marker > self.results.length() {
    self.marker = self.results.length()
  }
  self.write_poses()
  run.take_pose(self.marker)
}

///|
/// The design as it stands just before the step `id` (`state_before`), worked out from what the model
/// keeps; the model itself stays as it is. The run of the whole design when it has no such step.
fn Model::run_before(self : Model, id : UInt64) -> Run {
  let last = self.run
  guard last.document.features.search_by(f => f.id == id) is Some(at) else {
    return last
  }
  // (copied, as working out empties what it was given)
  let run = Run::new(
    self.design,
    Some({
      ..last,
      kept: last.kept.copy(),
      sketches: last.sketches.copy(),
      saved_over: last.saved_over.copy(),
    }),
  ) catch {
    _ => return last
  }
  run.evaluate(upto=at) |> ignore
  run
}

///|
/// Gives a parameter another expression, and works out again what it changes.
pub fn Model::set_parameter(
  self : Model,
  name : String,
  expression : String,
) -> @design.Followed raise @design.DesignError {
  let followed = self.design.set_parameter(name, expression)
  self.update()
  followed
}

///|
/// The design's file. A changed one has the sizes its reduced fillets were saved with by another
/// version, as the original puts them into the design when it opens such a file.
pub fn Model::save(self : Model) -> Bytes raise @design.DesignError {
  let saved = Map([])
  for id, round in self.run.saved_radii {
    if !round.current && round.radii.to_json() is Some(value) {
      saved[id] = value
    }
  }
  self.design.save(saved_radii=saved)
}

///|
/// How many features the bodies are shown after.
pub fn Model::marker(self : Model) -> Int32 {
  self.marker
}

///|
/// Shows the bodies as they stand after the first `n` features. Nothing is worked out
/// again.
pub fn Model::set_marker(self : Model, n : Int32) -> Unit {
  let last = self.results.length()
  self.marker = if n < 0 { 0 } else if n > last { last } else { n }
  self.run.take_pose(self.marker)
  self.stand()
}

///|
pub fn Model::features(self : Model) -> ArrayView[FeatureResult] {
  self.results[:]
}

///|
/// The bodies at the marker, each in its component's own frame.
pub fn Model::own_bodies(self : Model) -> ArrayView[Body] {
  match self.results.get(self.marker - 1) {
    Some(result) => result.after[:]
    None => []
  }
}

///|
pub fn Model::components(self : Model) -> Array[Component] {
  let out = []
  for item in list_in(self.run.document.root, "components") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      continue
    }
    out.push({
      id,
      name: match fields.get("name") {
        Some(String(name)) => name
        _ => "Component\{id}"
      },
      parent: whole(fields.get("parent")).unwrap_or(0),
    })
  }
  out
}

///|
/// How many features use the parameter `name`.
pub fn Model::uses(
  self : Model,
  name : String,
) -> Int32 raise @design.DesignError {
  self.design.parameter_users(name).length()
}

///|
/// The main inputs of feature `index`, each with the value it comes to now.
pub fn Model::inputs(self : Model, index : Int32) -> Array[(String, String)] {
  guard self.run.document.features.get(index) is Some(f) else { return [] }
  let found = @inputs.inputs(Json::object(f.fields)) catch { _ => return [] }
  let out = []
  for input in found {
    if input.role is Placement || input.label.is_empty() {
      continue
    }
    let value = Some(self.run.document.val(input.expr, input.kind)) catch {
      _ => None
    }
    out.push(
      (
        input.label,
        match value {
          Some(v) => shown_value(v, input.kind)
          None => input.expr
        },
      ),
    )
  }
  out
}

///|
fn shown_value(v : Double, kind : @expr.Kind) -> String {
  match kind {
    Length => "\{show_mm(v)} mm"
    Angle => "\{show_mm(v * 360.0 / @values.TAU)}°"
    _ => show_mm(v)
  }
}

///|
fn Run::new(
  design : @design.Design,
  last : Run?,
  placing~ : Placing = Marked,
) -> Run raise @design.DesignError {
  let sketch_index = Map([])
  for i, s in design.sketches {
    sketch_index[s.id] = i
  }
  let document = Document::read(design)
  {
    document,
    again: redefined(document, last),
    design,
    sketch_index,
    sketches: Map([]),
    hole_starts: Map([]),
    before: match last {
      Some(last) => last.kept
      None => Map([])
    },
    kept: Map([]),
    heard: match last {
      Some(last) => last.heard
      None => Map([])
    },
    crossings: match last {
      Some(last) => last.crossings
      None => Map([])
    },
    crossed: [],
    crossing: [],
    sketches_before: match last {
      Some(last) => last.sketches
      None => Map([])
    },
    bodies: [],
    counter: 0,
    feature_bodies: Map([]),
    at: 0,
    depth: 1,
    touched: [],
    notes: [],
    unsure: false,
    saved_over: match last {
      Some(last) => last.saved_over
      None => Map([])
    },
    // (copied, as an older run may be the last of another)
    saved_radii: match last {
      Some(last) => last.saved_radii.copy()
      None => Map([])
    },
    used_radii: match last {
      Some(last) => last.used_radii.copy()
      None => Map([])
    },
    // (a step past the marker may be worked out later, while the design is as it was)
    rounds_in_file: match last {
      None => design.kept_rounds()
      Some(last) if !design.is_edited() => last.rounds_in_file
      _ => Map([])
    },
    stale: Map([]),
    constructs: Map([]),
    frames: Map([]),
    frame_names: Map([]),
    frame_members: [],
    frame_paths: [],
    mating: Map([]),
    on_ends: [],
    coped: [],
    frame_builds: Map([]),
    frames_left: Set([]),
    doubts: [],
    sources: Map([]),
    moves: [],
    carries: [],
    families: [],
    cutters: [],
    extra: 0,
    unplaced: Map([]),
    unsided: [],
    placed_by: Map([]),
    placing,
    held_back: Set([]),
    components_left: Map([]),
    read_at: Map([]),
    poses: [],
    posed_from: 0,
    astray: false,
    reserved: Set::from_iter(document.reserved_body_names.iter()),
    wanders: None,
    behind: Map([]),
    filed: None,
    settled_at: Map([]),
    old_patches: [],
  }
}

///|
/// Works out the steps, or only the first `upto` of them.
fn Run::evaluate(self : Run, upto? : Int32) -> Array[FeatureResult] {
  let results = []
  let mut after : Array[Body] = []
  self.start_poses()
  for i, f in self.document.features {
    if upto is Some(n) && i >= n {
      break
    }
    self.at = i
    self.touched = []
    self.notes = []
    said_of_picks.val = []
    self.crossing.clear()
    self.doubts = []
    self.families = []
    self.extra = 0
    self.bodies = after.copy()
    let counter = self.counter
    let outcome = if f.suppressed {
      for n in f.body_names {
        let n = n.trim().to_owned()
        if !n.is_empty() {
          self.reserved.insert(n)
        }
      }
      Suppressed
    } else {
      self.depth = self.depth_after()
      try {
        self.check_sides(f)
        self.document.looked.clear()
        let (outcome, rims) = @boolean.uncertain_rims(() => {
          self.step(self.renumbered(f))
        })
        self.keep_crossings(f, [..rims, ..self.crossing])
        for note in said_of_picks.val {
          if !self.notes.contains(note) {
            self.notes.push(note)
          }
        }
        if i < self.posed_from {
          self.document.looked.insert(f.component)
          if self.document.looked.length() > 1 {
            self.doubts.push(POSED_ELSEWHERE)
          }
        }
        self.order_pieces(f, after)
        self.keep_file_looks(after)
        self.follow_sheets(f, after)
        self.follow_press_ins(f, after)
        self.follow_sides(f)
        self.follow_threads(f, after)
        self.note_level_names(after)
        outcome
      } catch {
        e => {
          let e = match e {
            Unknown(_) if self.unsure =>
              Failure::NotCovered("what it needs from an earlier step")
            Unknown(what) => Unknown(self.body_choices(f, what, after))
            // It works on a body that isn't as SolidCraft has it.
            Invalid(_) | Kernel(_) if after.any(b => b.differs()) &&
              !leaves_bodies(f.kind) &&
              f.text("operation", "") != "new_body" =>
              Failure::NotCovered("what it needs from an earlier step")
            e => e
          }
          // A step that fails changes nothing.
          self.bodies = after.copy()
          self.counter = counter
          self.touched = []
          if f.kind == "sketch" {
            self.sketches[f.id] = Err(e)
          }
          match e {
            NotCovered(what) => {
              self.leave_out(f, what)
              NotCovered(what)
            }
            e => {
              let why = e.message()
              // The app says so too, but the body isn't as it was meant.
              if why.has_suffix(
                  "no longer exists as it was picked; reselect it",
                ) {
                self.mark_changed(
                  f,
                  "\{f.name} is missing from it: \{LOST_PICK}",
                )
              }
              Failed(why)
            }
          }
        }
      } noraise {
        outcome => {
          self.note_changes(f, after)
          // A doubtful tool that met nothing here may have met what it was meant for.
          if self.touched.is_empty() {
            for why in self.doubts {
              self.mark_changed(f, why)
            }
          }
          for why in self.doubts {
            for name in self.touched.copy() {
              if self.find(name) is Some(i) {
                self.leave(i, why)
              }
            }
          }
          outcome
        }
      }
    }
    if f.kind == "capture_position" && !self.poses.is_empty() {
      self.note_pose(i + 1)
    }
    let bodies = self.bodies
    if !same_bodies(bodies, after) {
      after = bodies
    }
    if !self.touched.is_empty() && !f.makes_envelope() {
      self.feature_bodies[f.id] = self.touched
    }
    results.push({
      index: i,
      id: f.id,
      name: f.name,
      kind: f.kind,
      operation: match f.fields.get("operation") {
        Some(String(operation)) => Some(operation)
        _ => None
      },
      component: f.component,
      outcome,
      notes: self.notes,
      bodies: after.filter(b => self.touched.contains(b.name)),
      after,
    })
  }
  self.take_pose(upto.unwrap_or(self.document.marker))
  self.place_components(results)
  self.before.clear()
  self.sketches_before.clear()
  results
}

///|
fn same_bodies(a : Array[Body], b : Array[Body]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i, x in a {
    if !physical_equal(x, b[i]) {
      return false
    }
  }
  true
}

///|
/// Kinds of features that change no body.
fn leaves_bodies(kind : String) -> Bool {
  kind == "sketch" ||
  kind.has_prefix("construction_") ||
  kind == "capture_position"
}

///|
/// Kinds of features without an operation that make surfaces or bodies of their own and
/// leave every other body as it is, when they say nothing else.
let makers : Array[String] = [
  "patch", "surface_offset", "surface_extrude", "surface_revolve", "surface_sweep",
  "surface_midsurface", "surface_blend", "surface_loft", "surface_ruled", "surface_boundary",
  "surface_tspline", "surface_from_net", "import", "mesh_import", "sheet_base", "sheet_contour",
  "frame_member", "frame_plate", "frame_gusset", "frame_joint_plate", "cable_body",
  "bounding_solid",
]

///|
/// Kinds of features that change only the bodies they name.
let keep_to_their_bodies : Array[String] = [
  "extrude", "revolve", "sweep", "loft", "coil", "pipe", "solid_sweep", "form", "thicken",
  "living_hinge", "cell_grid", "thread", "emboss", "box", "cylinder", "cone", "sphere",
  "torus", "wedge", "hole", "combine", "move", "scale", "align", "remove", "body_transfer",
  "fillet", "chamfer", "vertex_chamfer", "shell", "dome", "draft", "parting_draft",
  "split", "offset_face", "transform_face", "delete_face", "replace_face", "finger_joint",
  "tab_slot", "surface_trim", "surface_fillet", "surface_chamfer", "surface_extend",
  "stitch", "unstitch", "repair", "mesh_convert", "mesh_reduce", "surface_match",
  "surface_network", "reverse_normal", "surface_untrim", "surface_ruled", "surface_rebuild",
  "surface_fair", "edit_face", "frame_member_turn", "frame_trim", "frame_end_cap",
  "frame_cope", "frame_end_plate",
]

///|
/// Marks what a step that can't be done would have made or changed. When the design doesn't
/// say which bodies that is, every body of the step's component is marked.
fn Run::leave_out(self : Run, f : Feature, what : String) -> Unit {
  if leaves_bodies(f.kind) {
    return
  }
  // Its copies are marked where they are placed.
  if (self.document.is_component_pattern(f) catch { _ => false }) {
    return
  }
  let why = "\{f.name} is missing from it: \{what} can't be rebuilt yet."
  let operation = f.text("operation", "")
  let copies = f.kind is ("pattern" | "mirror")
  if (operation == "new_body" && f.kind != "combine") ||
    (operation.is_empty() && (copies || !f.body_names.is_empty())) {
    // The bodies it would make have their names, and nothing to show.
    let n = if f.body_names.is_empty() && !copies {
      1
    } else {
      f.body_names.length()
    }
    let missing = "It is not there: \{what} can't be rebuilt yet."
    for k in 0..<n {
      self.add(f, self.new_name(f, k), nothing, not_final=[missing])
    }
  }
  self.unsure = true
  self.mark_changed(f, why)
}

///|
/// Marks the bodies a step would have changed with `why`.
fn Run::mark_changed(self : Run, f : Feature, why : String) -> Unit {
  let operation = f.text("operation", "")
  if leaves_bodies(f.kind) || (operation == "new_body" && f.kind != "combine") {
    return
  }
  let copies = f.kind is ("pattern" | "mirror")
  let marked = Set([])
  let every = Set([])
  if copies {
    self.changed_by_copies(f, marked, every, 0)
  } else {
    let named = f.bodies_named()
    for name in named {
      marked.insert(name)
    }
    let mut sure = !named.is_empty() && keep_to_their_bodies.contains(f.kind)
    for
      name in [
        "target_features", "tool_features", "body_features", "tool_body_features",
      ] {
      for id in list_in(f.fields, name) {
        match self.feature_bodies.get(whole(Some(id)).unwrap_or(0)) {
          Some(names) =>
            for name in names {
              marked.insert(name)
            }
          None => sure = false
        }
      }
    }
    if named.contains("*") || named.any(name => self.find(name) is None) {
      sure = false
    }
    if !sure && !(makers.contains(f.kind) && operation.is_empty()) {
      every.insert(f.component)
      // Its picks may be on bodies of other components.
      let picked = f.faces_picked()
      for body in self.bodies {
        if body.shape.faces.any(face => picked.contains(face.name)) {
          marked.insert(body.name)
        }
      }
    }
  }
  // A step in a component without bodies may still reach those of another.
  let anywhere = every.iter().any(c => !self.bodies.any(b => b.component == c))
  for i in 0..<self.bodies.length() {
    let body = self.bodies[i]
    if body.shape.brep is Some(_) &&
      (anywhere || every.contains(body.component) || marked.contains(body.name)) {
      self.leave(i, why)
    }
  }
}

///|
/// Every face a feature's picks name.
fn Feature::faces_picked(self : Feature) -> Set[String] {
  let out = Set([])
  for name in ["edge_names", "face_names"] {
    for item in list_in(self.fields, name) {
      if item is String(s) {
        for part in s.split("|") {
          out.insert(part.to_owned())
        }
      }
    }
  }
  out
}

///|
/// The bodies copies of features may change: the ones the copied features worked on, and
/// every body of a component a copied join, cut or blend names no bodies in.
fn Run::changed_by_copies(
  self : Run,
  f : Feature,
  marked : Set[String],
  every : Set[UInt64],
  depth : Int32,
) -> Unit {
  let bodies = f.names("bodies") catch { _ => [] }
  if !bodies.is_empty() {
    // Copies of bodies are bodies of their own, unless they are joined.
    if is_on(f.fields, "join") || is_on(f.fields, "combine") {
      for name in bodies {
        marked.insert(name)
      }
    }
    return
  }
  let ids = self.document.seeds(f) catch { _ => [] }
  if (ids.is_empty() && list_in(f.fields, "components").is_empty()) ||
    depth > 16 {
    every.insert(f.component)
    return
  }
  for id in ids {
    guard self.document.feature(id) is Some(source) else {
      every.insert(f.component)
      continue
    }
    if source.suppressed || leaves_bodies(source.kind) {
      continue
    }
    if source.kind is ("pattern" | "mirror") {
      self.changed_by_copies(source, marked, every, depth + 1)
      continue
    }
    if source.text("operation", "") == "new_body" && source.kind != "combine" {
      continue
    }
    for name in self.feature_bodies.get(id).unwrap_or([]) {
      marked.insert(name)
    }
    let named = source.bodies_named()
    if named.is_empty() || named.contains("*") {
      every.insert(source.component)
      every.insert(f.component)
    }
    for name in named {
      marked.insert(name)
    }
  }
}

///|
/// The bodies a feature names anywhere it names bodies.
fn Feature::bodies_named(self : Feature) -> Array[String] {
  let out = []
  for
    name in [
      "target", "targets", "body", "bodies", "tool", "tools", "participants", "tab_plates",
      "slot_plates", "with", "with_more", "path_body", "faces_body",
    ] {
    // A primitive has only its `participants`: other bodies it names say nothing.
    if name is ("target" | "targets") &&
      self.kind is ("box" | "cylinder" | "cone" | "sphere" | "torus" | "wedge") {
      continue
    }
    match self.fields.get(name) {
      Some(String(s)) => out.push(s)
      Some(Array(items)) =>
        for item in items {
          match item {
            String(s) => out.push(s)
            Object({ "body": String(s), .. }) => out.push(s)
            _ => ()
          }
        }
      _ => ()
    }
  }
  let sides = match self.kind {
    "surface_fillet" | "surface_chamfer" => ["a", "b"]
    "surface_blend" if is_on(self.fields, "stitch") => ["from", "to"]
    _ => []
  }
  for name in sides {
    if self.fields.get(name) is Some(Object({ "body": String(s), .. })) {
      out.push(s)
    }
  }
  // It joins the body of its first curve on one.
  if self.kind == "surface_network" && network_bodies(self) is [first, ..] {
    out.push(first)
  }
  out
}
