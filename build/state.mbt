// The bodies as the timeline makes and changes them. Ported from `ModelState`, `new_name`,
// `apply_traced_with`, `boolean_targets` and `BodyNames` of `crates/doc/src/eval.rs`, and
// `depth_after` of `crates/doc/src/naming.rs`.

///|
/// A body, in its component's own frame.
pub struct Body {
  name : String
  /// The component it is in: 0 is the design itself.
  component : UInt64
  /// The feature that made it.
  feature : UInt64
  /// The features that made and changed it, by their places in the timeline.
  changed : Array[Int32]
  shape : Shape
  /// What it was extruded as, while nothing cut it or moved it.
  prism : Prism?
  /// Why it is not the body SolidCraft makes: a sentence for each step missing from it.
  not_final : Array[String]
  /// Why its name may be another body's, its shape being as it should.
  name_note : String?
  /// It is a surface even where it closes.
  sheet : Bool
  /// The threads that are noted on it and not cut, and why these may not be all.
  threads : Array[NotedThread]
  threads_doubt : String?
  /// How many features deep the chain is that names its faces.
  priv depth : Int32
  /// The body it was a piece of.
  priv split_from : String?
  /// The body it was parted from by a join because it only touches it, and that join.
  priv separated_from : (String, UInt64)?
  /// Its colours from the file it came in.
  priv file_look : FileLook?
}

///|
/// Why a body lacks a step that SolidCraft can't do either, its pick being lost.
const LOST_PICK : String = "what it was picked on is not found any more."

///|
/// Whether the body isn't as SolidCraft has it, as far as is known. One that only lacks steps
/// whose picks are lost is.
fn Body::differs(self : Body) -> Bool {
  self.name_note is Some(_) ||
  self.not_final.any(why => !why.has_suffix(LOST_PICK))
}

///|
/// Why what is made of this body, found by its name, isn't final.
fn Body::missing(self : Body) -> Array[String] {
  match self.name_note {
    Some(why) if !self.not_final.contains(why) => [..self.not_final, why]
    _ => self.not_final.copy()
  }
}

///|
/// Deeper chains name faces by their places only (`MAX_DEPTH` of `naming.rs`).
const MAX_NAMED_DEPTH : Int32 = 400

///|
/// Something worked out, kept for the next time the design is.
priv enum Kept {
  Tools(Array[Tool])
  /// Sheets whose crown SolidCraft may shape otherwise (`crowned`).
  Unsure(Array[Tool])
  One(Shape)
  Read(@step.Import)
  Frame(FrameBuilt)
  /// Why it can't be made.
  Not(Failure)
}

///|
/// What is said of a body whose crown hangs on rounding.
const CROWN_IN_DOUBT : String = "SolidCraft may shape the slope of this crown differently: it hangs on rounding here."

///|
/// The sheet `made`, kept with whether its crown hangs on rounding.
fn crowned(made : @surfaces.Made) -> Kept {
  let tools : Array[Tool] = [
    {
      brep: made.body,
      roles: made.faces.mapi((k, _) => ["face:\{k}"]),
      prism: None,
    },
  ]
  if made.notes.contains(@surfaces.CROWN_HANGS_ON_ROUNDING) {
    Unsure(tools)
  } else {
    Tools(tools)
  }
}

///|
/// The radii a fillet was saved with.
priv struct SavedRound {
  radii : @dress.SavedRadii
  /// The version this package follows saved them: it finds them again, so they aren't put into
  /// the design, and nothing is said of them once they are no longer the round's.
  current : Bool
}

///|
/// The design being worked out.
priv struct Run {
  document : Document
  design : @design.Design
  /// Where each sketch is in the design's list.
  sketch_index : Map[UInt64, Int32]
  /// The sketches so far, or why they failed.
  sketches : Map[UInt64, Result[Solved, Failure]]
  /// Where the holes of each Hole step begin, with what the names of their faces have for the
  /// sketch point there, and the way they go.
  hole_starts : Map[UInt64, (Array[(@values.Vec3, String)], @values.Vec3)]
  /// What the last run worked out, by what it was worked out from, and what this one did.
  before : Map[String, Kept]
  kept : Map[String, Kept]
  /// What the lookups said while each of those was worked out, where they said something.
  heard : Map[String, Array[String]]
  /// The rims that each of those crossed, and those of the steps so far (`crossed_rims.mbt`).
  crossings : Map[String, Array[@boolean.CrossedRim]]
  crossed : Array[RimCrossing]
  /// Those of the step being worked out, as far as its parts are kept.
  crossing : Array[@boolean.CrossedRim]
  /// The steps given another definition since the design was opened, each with a number that no
  /// other has: nothing kept from before is theirs (`redefined`).
  again : Map[UInt64, Int32]
  sketches_before : Map[UInt64, Result[Solved, Failure]]
  mut bodies : Array[Body]
  /// The last number given to a `BodyN`.
  mut counter : Int32
  /// The bodies each feature made or changed.
  feature_bodies : Map[UInt64, Array[String]]
  /// Of the step being worked out: its place, how deep names are, its bodies, what it says.
  mut at : Int32
  mut depth : Int32
  mut touched : Array[String]
  mut notes : Array[String]
  /// A step was left out that may have made or taken away bodies.
  mut unsure : Bool
  /// What each sketch on a face, or with outlines of bodies in it, was saved over: the
  /// bodies and sketches it leans on and their revisions when the design was opened.
  saved_over : Map[UInt64, Array[(String, Int32)]]
  /// The radii each fillet that may reduce its own was saved with, on the bodies it had when the
  /// design was opened, and how many picks it had; and, while it is being opened, those of the file.
  saved_radii : Map[UInt64, SavedRound]
  rounds_in_file : Map[UInt64, @design.KeptRound]
  /// The radii a fillet kept of those, by its id and the place of the body.
  used_radii : Map[(UInt64, Int32), Array[Double]]
  /// The sketches whose saved outlines may not be the design's any more, and why.
  stale : Map[UInt64, String]
  /// Why what the step makes is not final, though the step was done.
  mut doubts : Array[String]
  /// What copies of a feature are made from (`copies.mbt`).
  sources : Map[UInt64, Source]
  /// The construction planes, axes and points so far.
  constructs : Map[UInt64, Construct]
  /// The members of the frames so far, by their lines.
  frames : Map[UInt64, Array[String]]
  /// The name each member of a frame was given, whether or not it has a body.
  frame_names : Map[UInt64, Map[String, String]]
  /// Each member's body as its frame or a trim left it (`ModelState::frame_members`).
  frame_members : Array[FrameRecord]
  /// The members that follow paths, as an End Cap takes them.
  frame_paths : Array[PathMember]
  /// What each Endplate Connector found of its mating faces.
  mating : Map[UInt64, MatingReport]
  /// What stands on the ends of members: the member's body, whether at its end, and the part's body.
  on_ends : Array[(String, Bool, String)]
  /// Round tubes with a cope.
  coped : Array[CopedMember]
  /// Each frame as built, a list for one whose groups are built apart; and those that can't be rebuilt.
  frame_builds : Map[UInt64, Array[FrameBuilt]]
  frames_left : Set[UInt64]
  /// What the moves so far moved: their places in the timeline, and how.
  moves : Array[(Int32, Placement, Array[String])]
  /// What the steps so far moved, turned or scaled in place: their places in the timeline, the
  /// body, and how.
  carries : Array[(Int32, String, Placement)]
  /// The bodies the step split, and how many names it has given pieces of them.
  mut families : Array[Family]
  /// What cuts the body changed next, in its own frame (`cut_sheet`).
  mut cutters : Array[Operand]
  mut extra : Int32
  /// Copies of components that could not be placed again, and why.
  unplaced : Map[UInt64, String]
  /// The copies each pattern of components has now.
  placed_by : Map[UInt64, Array[UInt64]]
  placing : Placing
  /// The copies that stay where the file has them because joints may place them, not solved yet.
  held_back : Set[UInt64]
  /// The components a pattern still copies, when some it names are not placed any more.
  components_left : Map[UInt64, Array[UInt64]]
  /// Where the occurrences stood that bodies were copied at.
  read_at : Map[UInt64, Placement]
  /// The patches so far whose edges older versions numbered otherwise (`patch_names.mbt`).
  old_patches : Array[OldPatch]
  /// The sheets whose side isn't known: midsurfaces of bodies whose faces SolidCraft may number
  /// otherwise (`midsurface_step.mbt`).
  unsided : Array[String]
  /// Where the components stand from each step on that captured positions, the first from the
  /// start; none when nothing is captured or joints hold the parts.
  poses : Array[Pose]
  /// In a design with captured positions and joints, the first step made with the parts where they
  /// are now.
  mut posed_from : Int32
  /// Names no body may take: those a rename freed, and those of the steps left out so far.
  reserved : Set[String]
  /// Whether captured positions and joints put the parts where it can't be worked out.
  mut astray : Bool
  /// The component of `Document::wanderer`, when that is why.
  mut wanders : String?
  /// The occurrences that may stand elsewhere after a change, with why.
  mut behind : Map[UInt64, String]
  /// In a design with both, the parts as its file has them, and as they stand at each marker
  /// asked for.
  mut filed : Array[Occurrence]?
  settled_at : Map[Int32, Settled?]
}

///|
/// What `make` gives or fails with, taken from the last run when it was made from the same.
fn Run::keep(
  self : Run,
  key : String,
  make : () -> Kept raise Failure,
) -> Kept raise Failure {
  let key = match self.document.features.get(self.at) {
    Some(f) if self.again.get(f.id) is Some(n) => "\{key}|again \{n}"
    _ => key
  }
  let kept = match self.kept.get(key) {
    Some(kept) => kept
    None =>
      match self.before.get(key) {
        Some(kept) => kept
        None => {
          let outer = self.crossing.copy()
          self.crossing.clear()
          let ((made, said), rims) = @boolean.uncertain_rims(() => {
            overhearing(() => make()) catch {
              why => (Not(why), [])
            }
          })
          // with those of what was kept inside it
          let crossed = [..rims, ..self.crossing]
          self.crossing.clear()
          self.crossing.append(outer)
          if crossed.is_empty() {
            self.crossings.remove(key)
          } else {
            self.crossings[key] = crossed
          }
          if said.is_empty() {
            self.heard.remove(key)
          } else {
            self.heard[key] = said
          }
          made
        }
      }
  }
  self.kept[key] = kept
  if self.heard.get(key) is Some(said) {
    say_again(said)
  }
  if self.crossings.get(key) is Some(crossed) {
    self.crossing.append(crossed)
  }
  if kept is Not(why) {
    raise why
  }
  kept
}

///|
/// The steps whose definition is another than in the last run, in more than its names, and those
/// that copy one: keys have the sizes of a step and the bodies it works on, not all that it is
/// made of. Sketches have a way of their own.
fn redefined(document : Document, last : Run?) -> Map[UInt64, Int32] {
  guard last is Some(last) else { return Map([]) }
  let again = last.again.copy()
  let mut count = 0
  for _, n in again {
    count = Int32::max(count, n)
  }
  let had = Map([])
  for f in last.document.features {
    had[f.id] = f
  }
  let changed : Set[UInt64] = Set([])
  for f in document.features {
    guard had.get(f.id) is Some(old) && !(f.kind is ("sketch" | "import")) else {
      continue
    }
    let copies = match f.fields.get("features") {
      Some(Array(ids)) =>
        ids.any(id => id is Number(id, ..) && changed.contains(id.to_uint64()))
      _ => false
    }
    if copies || !same_definition(old.fields, f.fields) {
      changed.insert(f.id)
      count += 1
      again[f.id] = count
    }
  }
  again
}

///|
fn same_definition(a : Map[String, Json], b : Map[String, Json]) -> Bool {
  let own = name => {
    name is ("name" | "suppressed" | "param_names" | "body_names")
  }
  a.iter().all(e => own(e.0) || b.get(e.0) == Some(e.1)) &&
  b.keys().all(name => own(name) || a.contains(name))
}

///|
fn Run::one(
  self : Run,
  key : String,
  make : () -> Shape raise Failure,
) -> Shape raise Failure {
  match self.keep(key, () => One(make())) {
    One(shape) => shape
    _ => raise Invalid("two results under one key")
  }
}

///|
fn Run::find(self : Run, name : String) -> Int32? {
  self.bodies.search_by(b => b.name == name)
}

///|
fn Run::touch(self : Run, name : String) -> Unit {
  if !self.touched.contains(name) {
    self.touched.push(name)
  }
}

///|
/// How deep the bodies the next feature makes are (`depth_after`).
fn Run::depth_after(self : Run) -> Int32 {
  let mut depth = 0
  for b in self.bodies {
    if b.depth > depth {
      depth = b.depth
    }
  }
  depth + 1
}

///|
/// The names of faces as they are kept: by place once the chain is too deep.
fn Run::names_in(
  self : Run,
  body : String,
  names : Array[FaceName],
) -> Array[FaceName] {
  if self.depth >= MAX_NAMED_DEPTH {
    placed_names(body, names.length())
  } else {
    names
  }
}

///|
/// Which names a key has to tell apart.
fn Run::naming_key(self : Run, body : String) -> String {
  if self.depth >= MAX_NAMED_DEPTH {
    "|" + body
  } else {
    ""
  }
}

///|
fn Run::add(
  self : Run,
  f : Feature,
  name : String,
  shape : Shape,
  prism? : Prism,
  component~ : UInt64 = f.component,
  not_final~ : Array[String] = [],
  name_note~ : String? = None,
  sheet~ : Bool = false,
  file_look~ : FileLook? = None,
) -> Unit {
  self.bodies.push({
    name,
    component,
    feature: f.id,
    changed: [self.at],
    shape,
    prism,
    not_final,
    name_note,
    sheet,
    depth: self.depth,
    split_from: None,
    separated_from: None,
    threads: [],
    threads_doubt: None,
    file_look,
  })
  self.touch(name)
}

///|
/// Body `i` with another shape. Where its name may be another's, so may the step be that
/// one's.
fn Run::change(self : Run, i : Int32, shape : Shape) -> Unit {
  let body = self.bodies[i]
  self.bodies[i] = {
    ..body,
    not_final: body.missing(),
    shape,
    prism: None,
    changed: if body.changed.last() == Some(self.at) {
      body.changed
    } else {
      [..body.changed, self.at]
    },
    depth: self.depth,
  }
  self.touch(body.name)
  // The step may be meant for any of those the name may belong to.
  if body.name_note is Some(why) {
    for k, other in self.bodies {
      if k != i &&
        other.name_note == Some(why) &&
        !other.not_final.contains(why) {
        self.bodies[k] = { ..other, not_final: other.missing(), }
        self.touch(other.name)
      }
    }
  }
}

///|
/// Notes that a step is missing from body `i`.
fn Run::leave(self : Run, i : Int32, why : String) -> Unit {
  let body = self.bodies[i]
  if !body.not_final.contains(why) {
    self.bodies[i] = { ..body, not_final: [..body.not_final, why], }
  }
  self.touch(body.name)
}

///|
/// `base`, or the first free `base (2)`, `base (3)`… (`unique_body_name`).
fn Run::unique_name(self : Run, base : String) -> String {
  unique_among(self.names(), base)
}

///|
fn Run::names(self : Run) -> Set[String] {
  Set::from_iter(self.bodies.iter().map(b => b.name))
}

///|
fn unique_among(taken : Set[String], base : String) -> String {
  let base = if base.trim().is_empty() {
    "Body"
  } else {
    base.trim().to_owned()
  }
  first_free(taken, base, base, 2)
}

///|
/// `name` when it is free, else the first free `base (i)` from `from` on.
fn first_free(
  taken : Set[String],
  name : String,
  base : String,
  from : Int32,
) -> String {
  if !taken.contains(name) {
    return name
  }
  for i = from; ; i = i + 1 {
    let name = "\{base} (\{i})"
    if !taken.contains(name) {
      return name
    }
  }
}

///|
/// Whether `name` is one the counter gives: `Body` and a number.
fn counted_name(name : String) -> Int32? {
  guard name.strip_prefix("Body") is Some(digits) && all_digits(digits) else {
    return None
  }
  Some(@string.parse_int(digits)) catch {
    _ => None
  }
}

///|
/// The name of the `k`th body a feature makes (`new_name`).
fn Run::new_name(self : Run, f : Feature, k : Int32) -> String {
  let names = f.body_names
  if names.get(k) is Some(n) && !n.is_empty() && self.find(n) is None {
    // A stored `BodyN` counts as handed out.
    if counted_name(n) is Some(number) && number > self.counter {
      self.counter = number
    }
    return n
  }
  let reserved = self.reserved
  let newer = self.document.format >= 14
  if newer &&
    f.kind == "extrude" &&
    names.get(k) is Some(n) &&
    !n.trim().is_empty() {
    let n = n.trim().to_owned()
    if self.find(n) is Some(_) {
      // The number skips names stored for later bodies, and names a rename freed.
      let later = names[k + 1:].to_owned().map(l => l.trim().to_owned())
      let tries = self.bodies.length() + reserved.length() + names.length() + 2
      for i in 2..<=tries {
        let c = "\{n} (\{i})"
        if self.find(c) is None && !reserved.contains(c) && !later.contains(c) {
          return c
        }
      }
      return self.unique_name(n)
    }
  }
  if newer &&
    k >= names.length() &&
    names.get(0) is Some(base) &&
    !base.trim().is_empty() {
    let base = base.trim().to_owned()
    return first_free(self.names(), "\{base} (\{k + 1})", base, 2)
  }
  while true {
    self.counter += 1
    let n = "Body\{self.counter}"
    if self.find(n) is None && !reserved.contains(n) {
      return n
    }
  }
  ""
}

///|
/// Where a body stands: its component, and its own offset in that.
fn Run::world(self : Run, body : Body) -> Placement {
  let at = self.document.component_transform(body.component)
  match self.document.offset(body.name) {
    Some(own) => at.times(own)
    None => at
  }
}

///|
/// A body's own place in its component, where the design gives it one (`body_offsets`).
fn Document::offset(self : Document, name : String) -> Placement? {
  guard self.root.get("body_offsets") is Some(Object(offsets)) else {
    return None
  }
  match offsets.get(name) {
    Some(columns) => Placement::read(columns)
    None => None
  }
}

///|
/// The bodies a boolean takes part in (`boolean_targets`), by their places.
fn Run::targets(
  self : Run,
  f : Feature,
  named : Array[String],
) -> Array[Int32] raise Failure {
  if named is ["*"] {
    let out = []
    for i, b in self.bodies {
      if !self.is_envelope(b) {
        out.push(i)
      }
    }
    return out
  }
  if named.is_empty() {
    let out = []
    for i, b in self.bodies {
      if (b.component == f.component && !self.is_envelope(b)) ||
        b.feature == f.id {
        out.push(i)
      }
    }
    return out
  }
  named.map(name => {
    match self.find(name) {
      Some(i) => i
      None => raise Failure::Unknown("body `\{name}`")
    }
  })
}

///|
/// What a feature's operation does with its tools (`apply_traced_with`). `key` tells the
/// tools from any others.
fn Run::apply(
  self : Run,
  f : Feature,
  key : String,
  tools : Array[Tool],
  operation : String,
  named : Array[String],
) -> Unit raise Failure {
  let operands = tools.mapi((k, t) => {
    brep: t.brep,
    names: made_names(t.roles, f.id),
    key: "\{key}|\{k}",
    trace: None,
  })
  self.apply_ready(f, operands, operation, named, tools.map(t => t.prism))
}

///|
/// `apply`, of tools whose faces have their names.
fn Run::apply_ready(
  self : Run,
  f : Feature,
  operands : Array[Operand],
  operation : String,
  named : Array[String],
  prisms : Array[Prism?],
) -> Unit raise Failure {
  if is_on(f.fields, "keep_removed") && operation == "cut" {
    raise NotCovered("a cut that keeps what it removes")
  }
  let had = self.bodies.length()
  let took = self.apply_operands(
    f,
    operands,
    operation,
    named,
    (k : Int32) => self.new_name(f, k),
    prisms~,
  )
  match took {
    Some(took) =>
      if took.all(t => !t) {
        self.note_unchanged(f, if operation == "cut" { Cut } else { Join })
      }
    None => ()
  }
  let made = if took is None {
    self.bodies[had:].to_owned().map(b => b.name)
  } else {
    []
  }
  self.sources[f.id] = Tools(operands, operation, named, made)
}

///|
/// What an operation does with tools ready named. A cut and a join say of each tool whether
/// it changed anything; new bodies, named by `name`, give `None`.
fn Run::apply_operands(
  self : Run,
  f : Feature,
  operands : Array[Operand],
  operation : String,
  named : Array[String],
  name : (Int32) -> String,
  prisms~ : Array[Prism?] = [],
) -> Array[Bool]? raise Failure {
  let kind = match operation {
    "join" => Some(BooleanKind::Join)
    "cut" => Some(Cut)
    "intersect" => Some(Intersect)
    "new_body" => None
    other => raise NotCovered("the operation `\{other}`")
  }
  let mut targets = if kind is None { [] } else { self.targets(f, named) }
  // A join that names no body leaves the surfaces alone.
  if kind is Some(Join) && named is ([] | ["*"]) {
    targets = targets.filter(i => !self.bodies[i].is_surface())
  }
  if targets.is_empty() {
    if kind is Some(Cut | Intersect) {
      if self.unsure {
        raise NotCovered("what it needs from an earlier step")
      }
      raise Invalid("there is no body to cut or intersect")
    }
    for k, tool in operands {
      let name = name(k)
      let shape = self.one("new|\{tool.key}\{self.naming_key(name)}", () => {
        let origins = tool.names.mapi((i, _) => [(0, i)])
        let names = derived_names(
          origins,
          [tool.names],
          adjacent_faces(tool.brep),
          () => face_middles(tool.brep),
          self.document.format >= 29,
          f.id,
        )
        Shape::new(Some(tool.brep), self.names_in(name, names))
      })
      self.add(f, name, shape, prism?=prisms.get(k).unwrap_or(None))
    }
    return None
  }
  guard kind is Some(kind) else { return None }
  targets = self.without_surfaces(f, targets, operands, kind, named)
  let frame = self.document.component_transform(f.component)
  let into = targets.map(i => {
    let target = self.bodies[i]
    let world = self.world(target)
    if world == frame {
      Placement::identity()
    } else {
      guard world.inverse() is Some(inverse) else {
        raise Failure::Invalid(
          "the component of `\{target.name}` has a singular placement",
        )
      }
      inverse.times(frame)
    }
  })
  match kind {
    Join => Some(self.join(f, targets, operands, into))
    Cut | Intersect => {
      let named = !(named is ([] | ["*"]))
      Some(self.carve(f, targets, operands, into, kind, named))
    }
  }
}

///|
/// The bodies a cut or an intersection changes: a surface is no solid to cut, and is left as it
/// is where solids are cut beside it or the tools stay clear of it.
fn Run::without_surfaces(
  self : Run,
  f : Feature,
  targets : Array[Int32],
  tools : Array[Operand],
  kind : BooleanKind,
  named : Array[String],
) -> Array[Int32] raise Failure {
  if kind is Join || !targets.any(i => self.bodies[i].is_surface()) {
    return targets
  }
  let automatic = named is ([] | ["*"])
  let cuts_solids = kind is Cut &&
    automatic &&
    targets.any(i => !self.bodies[i].is_surface())
  let sources = if f.kind == "thicken" {
    self.inputs(f, "bodies", "body_features")
  } else {
    []
  }
  targets.filter(i => {
    let body = self.bodies[i]
    guard body.is_surface() && body.shape.brep is Some(brep) else {
      return true
    }
    if cuts_solids || (automatic && sources.contains(body.name)) {
      return false
    }
    if kind is Cut && automatic {
      let own = outer_box(brep)
      if body.component == f.component &&
        tools.all(t => outer_box(t.brep).apart(own)) {
        return false
      }
      raise Failure::NotCovered("a cut beside the surface `\{body.name}`")
    }
    if @surfaces.boundary_edges(brep) == 0 {
      raise Failure::Invalid(
        "\{body.name} is a surface body: Stitch it into a solid first.",
      )
    }
    let verb = if kind is Cut { "a cut" } else { "an intersect" }
    raise Failure::Invalid(
      "\{body.name} is a surface body, and \{verb} needs a solid: cut it with Surface › Trim, or Thicken it first",
    )
  })
}

///|
/// A body or a tool as a boolean takes it. `key` tells it from any other.
priv struct Operand {
  brep : @brep.Brep
  names : Array[FaceName]
  key : String
  /// The faces of the tools it was united from.
  trace : Trace?
}

///|
/// The operand where `by` puts it.
fn Operand::at(self : Operand, by : Placement) -> Operand raise Failure {
  if by.is_identity() {
    self
  } else {
    { ..self, brep: moved_brep(self.brep, by), key: "\{self.key}@\{by.key()}", }
  }
}

///|
/// `shape` of the body `body` after one boolean; `nothing` when nothing is left.
fn Run::after_boolean(
  self : Run,
  f : Feature,
  body : String,
  shape : Shape,
  tool : Operand,
  kind : BooleanKind,
) -> Shape raise Failure {
  guard shape.brep is Some(brep) else {
    raise NotCovered("`\{body}`, which this step works on,")
  }
  let shape = self.one(
    "\{f.id}|\{debug_kind(kind)}|\{shape.revision}|\{tool.key}\{self.naming_key(body)}",
    () => {
      let (made, origins, said) = boolean_said(brep, tool.brep, kind)
      guard made is Some(made) else { return { ..nothing, said, } }
      let trace = shape.traced_with(f.id, tool, origins)
      let names = derived_names(
        trace.paths,
        trace.sources,
        adjacent_faces(made),
        () => face_middles(made),
        self.document.format >= 29,
        f.id,
      )
      Shape::new(
        Some(made),
        self.names_in(body, names),
        same=!(kind is Intersect) && nothing_changed(brep, made, origins, kind),
        origins~,
        trace~,
        said~,
      )
    },
  )
  self.note_said(shape)
  shape
}

///|
/// What a boolean warns of, once for a step.
fn Run::note_said(self : Run, shape : Shape) -> Unit {
  if shape.said != "" && !self.notes.contains(shape.said) {
    self.notes.push(shape.said)
  }
}

///|
/// What a cut or a join that leaves every body as it was says.
fn Run::note_unchanged(self : Run, f : Feature, kind : BooleanKind) -> Unit {
  // Of bodies a step is missing from, this can't be told.
  if self.unsure || self.bodies.any(b => b.differs()) {
    return
  }
  if f.kind is ("boss" | "snap_fit" | "lip" | "rest") {
    return
  }
  // Raised cells inside a body say nothing.
  if f.kind is "cell_grid" && !(kind is Cut) {
    return
  }
  let by_numbers = f.kind
    is ("box" | "cylinder" | "sphere" | "torus" | "cone" | "wedge")
  let fills = f.kind == "boundary_fill"
  let combines = f.kind == "combine"
  self.notes.push(
    if kind is Cut {
      if combines {
        "the cut removes no material; check that the tool bodies overlap `\{f.text("target", "")}`"
      } else if fills {
        "the cut removes no material; check that the cells overlap a body"
      } else if by_numbers {
        "the cut removes no material; check that the \{f.kind} overlaps a body"
      } else {
        "the cut removes no material; check where its profile lies, the direction and the \{if f.kind is ("cell_grid" | "living_hinge") { "depth" } else { "distance" }}"
      }
    } else {
      let inside = match self.bodies {
        [only] => "`\{only.name}`"
        _ => "the bodies"
      }
      let check = if by_numbers || fills || combines {
        "check where it lies, the direction and the size"
      } else {
        "check where its profile lies, the direction and the distance"
      }
      "the join adds no material: what it builds lies inside \{inside} already; \{check}"
    },
  )
}

///|
/// Cuts the targets with every tool, or keeps what lies in the tools. Says of each tool
/// whether it changed a target.
fn Run::carve(
  self : Run,
  f : Feature,
  targets : Array[Int32],
  tools : Array[Operand],
  into : Array[Placement],
  kind : BooleanKind,
  named : Bool,
) -> Array[Bool] raise Failure {
  // The tools of an intersection act as one body.
  let tools = if kind is Intersect { [self.united(f, tools)] } else { tools }
  let reach = tools.map(t => outer_box(t.brep))
  let took = tools.map(_ => !(kind is Cut))
  let mut said = ""
  // Every result first: a step that fails changes nothing.
  let results = targets.mapi((k, i) => {
    let target = self.bodies[i]
    guard target.shape.brep is Some(brep) else {
      raise Failure::NotCovered("`\{target.name}`, which this step works on,")
    }
    // A body clear of every tool is left as it is.
    if kind is Cut && into[k].is_identity() {
      let own = outer_box(brep)
      if reach.all(box => box.apart(own)) {
        return Some(target.shape)
      }
    }
    let mut shape = target.shape
    let own = outer_box(brep)
    for t, tool in tools {
      if kind is Cut &&
        tools.length() > 1 &&
        into[k].is_identity() &&
        reach[t].apart(own) {
        continue
      }
      shape = self.after_boolean(f, target.name, shape, tool.at(into[k]), kind)
      if shape.brep is None {
        took[t] = true
        said = shape.said
        // One that meets the body and leaves nothing of it is no empty result.
        if kind is Intersect && (named || meets(brep, tool.at(into[k]).brep)) {
          raise empty_intersection(f, [target.name], shape.said)
        }
        return None
      }
      took[t] = took[t] || !shape.same
    }
    Some(shape)
  })
  let gone = []
  for k, i in targets {
    if results[k] is None {
      gone.push(self.bodies[i].name)
    }
  }
  if kind is Intersect && gone.length() == targets.length() {
    raise empty_intersection(f, gone, said)
  }
  self.extra = 0
  let names = targets.map(i => self.bodies[i].name)
  // The names of those that are gone are free for pieces.
  if !gone.is_empty() {
    self.bodies = self.bodies.filter(b => !gone.contains(b.name))
  }
  // In the order of the bodies, each found by its name: pieces move those after them along.
  for body in self.bodies.copy() {
    if names.search(body.name) is Some(k) &&
      results[k] is Some(shape) &&
      !physical_equal(shape, body.shape) &&
      self.find(body.name) is Some(at) {
      self.cutters = if kind is Cut && body.shape.metal is Some(_) {
        tools.map(t => t.at(into[k]))
      } else {
        []
      }
      self.change_cut(f, at, shape)
    }
  }
  took
}

///|
/// Tools as one.
fn Run::united(
  self : Run,
  f : Feature,
  tools : Array[Operand],
) -> Operand raise Failure {
  guard tools is [first, .. rest] else {
    raise Invalid("there is no body to cut or intersect")
  }
  let mut all = first
  for tool in rest {
    let key = "union(\{all.key},\{tool.key})"
    let was = all
    let shape = self.one(key, () => {
      guard boolean_brep(was.brep, tool.brep, Join) is Some((made, origins)) else {
        return nothing
      }
      let trace = {
        let next = tool.start(f.id)
        was.start(f.id).and_tool(next.sources, next.paths, origins)
      }
      let names = derived_names(
        trace.paths,
        trace.sources,
        adjacent_faces(made),
        () => face_middles(made),
        self.document.format >= 29,
        f.id,
      )
      Shape::new(Some(made), names, trace~)
    })
    guard shape.brep is Some(brep) else {
      raise NotCovered("tools that leave nothing together")
    }
    all = { brep, names: shape.faces, key, trace: shape.trace, }
  }
  all
}

///|
/// Joins tools to the targets (`join`): each to the first body it meets, which takes in
/// any others it meets; one that meets none to the first of all. Says of each tool whether it
/// changed anything.
fn Run::join(
  self : Run,
  f : Feature,
  targets : Array[Int32],
  tools : Array[Operand],
  into : Array[Placement],
) -> Array[Bool] raise Failure {
  let live = targets.map(i => (self.bodies[i].name, self.bodies[i].shape))
  // Which faces are of the material each body had.
  let owned : Map[String, Array[Bool]] = Map([])
  for one in live {
    owned[one.0] = one.1.faces.map(_ => true)
  }
  // A join into one piece of a split body leaves nothing loose in that piece.
  let mut apart = false
  for i, body in self.bodies {
    if !targets.contains(i) &&
      body.split_from is Some(parent) &&
      live.any(one => one.0 == parent) {
      apart = true
    }
  }
  let mut had = 0
  for one in live {
    if one.1.brep is None {
      raise NotCovered("`\{one.0}`, which this step works on,")
    }
  }
  if live.length() > 1 && into.any(p => p != into[0]) {
    raise NotCovered("a join of bodies in different components")
  }
  let took = []
  let changed : Array[String] = []
  let absorbed : Array[String] = []
  let regions_before : Map[String, Int32] = Map([])
  for one in live {
    regions_before[one.0] = before_regions(one.1)
  }
  for tool in tools {
    let tool = tool.at(into[0])
    let own = outer_box(tool.brep).grown(1.0e-3)
    let pieces = material_regions(tool.brep)
    let met : Array[Int32] = []
    let made : Array[Shape] = []
    if live.length() > 1 {
      for k, one in live {
        let (name, shape) = one
        guard shape.brep is Some(brep) else { continue }
        let box = outer_box(brep)
        if own.grown(box.size() * 1.0e-3).apart(box) {
          continue
        }
        let union = self.after_boolean(f, name, shape, tool, Join)
        let regions = before_regions(union)
        if regions < before_regions(shape) + pieces {
          met.push(k)
          made.push(union)
        } else if meets(brep, tool.brep) {
          met.push(k)
          made.push(union)
        }
      }
    }
    let keep = met.get(0).unwrap_or(0)
    let (name, shape) = live[keep]
    let mut joined = match made.get(0) {
      Some(union) => union
      None => self.after_boolean(f, name, shape, tool, Join)
    }
    let mut own = joined.own(owned.get(name).unwrap_or([]))
    for k in met[1:] {
      let (other, shape) = live[k]
      guard shape.brep is Some(brep) else { continue }
      let operand = {
        brep,
        names: shape.faces,
        key: "body \{shape.revision}",
        trace: None,
      }
      joined = self.after_boolean(f, name, joined, operand, Join)
      own = joined.own(own)
      absorbed.push(other)
      if self.find(other) is Some(i) {
        for why in self.bodies[i].missing() {
          if !self.doubts.contains(why) {
            self.doubts.push(why)
          }
        }
      }
    }
    took.push(met.length() > 1 || !joined.same)
    live[keep] = (name, joined)
    owned[name] = own
    if !changed.contains(name) {
      changed.push(name)
    }
    live.retain(one => !absorbed.contains(one.0))
  }
  self.extra = 0
  self.bodies = self.bodies.filter(b => !absorbed.contains(b.name))
  let names = self.bodies.map(b => b.name)
  for name in names {
    guard changed.contains(name) &&
      live.search_by(one => one.0 == name) is Some(k) &&
      self.find(name) is Some(i) else {
      continue
    }
    if live[k].1.brep is None {
      raise Kernel("join produced nothing")
    }
    self.part_touching(f, i, live[k].1, owned.get(name).unwrap_or([]), apart)
  }
  let mut have = 0
  let grown = []
  for one in live {
    let name = one.0
    guard changed.contains(name) && self.find(name) is Some(i) else { continue }
    let regions = before_regions(self.bodies[i].shape)
    let was = regions_before.get(name).unwrap_or(0)
    had += was
    have += regions
    // Of a body a step is missing from, this can't be told.
    if regions > was && !self.bodies[i].differs() {
      grown.push((name, regions))
    }
  }
  for name in absorbed {
    had += regions_before.get(name).unwrap_or(0)
  }
  if f.kind == "boundary_fill" && is_on(f.fields, "remove_tools") {
    // The tools are gone by now, and count as bodies the join took in.
    had += f.names("tools").length()
  }
  if have > had {
    // Only a window with an operation to pick has a New Body to point to.
    let hint = if f.kind is ("rib" | "emboss") {
      ""
    } else {
      " (New Body makes it a body of its own)"
    }
    for one in grown {
      let (name, n) = one
      self.notes.push(
        "the joined piece doesn't touch `\{name}`, so `\{name}` is now in \{n} separate pieces\{hint}",
      )
    }
  }
  took
}

///|
fn before_regions(shape : Shape) -> Int32 {
  match shape.brep {
    Some(brep) => material_regions(brep)
    None => 0
  }
}

///|
fn debug_kind(kind : BooleanKind) -> String {
  match kind {
    Join => "join"
    Cut => "cut"
    Intersect => "intersect"
  }
}

///|
/// The refusal of an intersection that leaves nothing (`empty_intersection`). `said`: what the boolean
/// warned of, which SolidCraft's may tell apart.
fn empty_intersection(
  f : Feature,
  bodies : Array[String],
  said : String,
) -> Failure {
  let body = match bodies {
    [one] => "`\{one}`"
    [first, .. rest] => "`\{first}` and \{rest.length()} more"
    [] => "the target body"
  }
  let check = match f.kind {
    "combine" => "check that the tool bodies overlap"
    "box" | "cylinder" | "sphere" | "torus" | "cone" | "wedge" =>
      "check that the \{f.kind} overlaps"
    _ => "check that the profile overlaps"
  }
  let why = "the intersection is empty: nothing of \{body} would remain; \{check} the body"
  Invalid(if said == "" { why } else { "\{why} (\{said})" })
}

///|
/// How many separate pieces of material a body has. The first region is the space around it.
fn material_regions(brep : @brep.Brep) -> Int32 {
  let mut n = 0
  for r, region in brep.regions {
    if r > 0 && !region.void_ {
      n += 1
    }
  }
  n
}
