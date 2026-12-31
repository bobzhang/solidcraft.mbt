// Patterns and mirrors of features: what each copied feature did, done again at each place.
// Ported from `copy_order`, `copy_plan`, `moves_since`, `motion_of`, `instance_targets`,
// `refilled_cut_tools`, `replay_planned` and `warn_unlisted_pattern_sources` of
// `crates/doc/src/eval.rs`.
//
// The original builds a copied feature's tools again and moves them; here the tools it was made
// with are kept (`Source`) and moved. Copies across components, of ribs, threads, face edits,
// Combines, and of copies of bodies are `NotCovered`.

///|
/// What a feature did, for the features that copy it.
priv enum Source {
  /// Its tools, operation, the bodies it was given and the bodies it made.
  Tools(Array[Operand], String, Array[String], Array[String])
  Hole(Drilled)
  Blend(Blended)
  Faces(FaceEdit)
  /// The sheets of a surface loft, the bodies they were, and whether they stay surfaces.
  Sheets(Array[Operand], Array[String], Bool)
  Sewn(Sewn)
}

///|
/// A fillet or chamfer, for copies of it.
priv struct Blended {
  points : () -> Array[@values.Vec3] raise Failure
  size : Double
  side : @dress.ChamferSide
  flip : Bool
  chain : Bool
}

///|
/// The deepest patterns of patterns go (`MAX_NESTING`).
const MAX_NESTING : Int32 = 8

///|
/// One copy: where it goes, and its number in the names of its faces.
priv struct Copy {
  place : Placement
  instance : Int32
}

///|
/// How the copies of a pattern's sources are numbered (the outermost `PatternScope`): a
/// nested source has a block of its own after those before it.
priv struct Numbers {
  mut first : Int32
  mut width : Int32
  mut next : Int32
}

///|
/// The features a pattern or mirror copies, in timeline order (`copy_order`).
fn Run::copied_features(
  self : Run,
  f : Feature,
) -> Array[Feature] raise Failure {
  let found : Array[(Int32, Feature)] = []
  for id in self.document.seeds(f) {
    guard self.document.index.get(id) is Some(at) &&
      self.document.features.get(at) is Some(source) else {
      raise Unknown("feature `\{id}`")
    }
    if !found.any(g => g.0 == at) {
      found.push((at, source))
    }
  }
  found.sort_by((a, b) => a.0.compare(b.0))
  let features = found.map(g => g.1)
  if features is [first, ..] && features.all(g => g.kind == "sketch") {
    raise Invalid(
      "\{first.name} is a sketch, which a mirror or pattern cannot copy: pick the features built from it (such as its extrude), or repeat its curves with the sketch's own Mirror or Pattern",
    )
  }
  features.filter(g => g.kind != "sketch")
}

///|
/// The copies each source makes, nested patterns and mirrors followed to theirs (`copy_plan`).
fn Run::copy_plan(
  self : Run,
  f : Feature,
  sources : Array[Feature],
  places : Array[Placement?],
  numbers : Numbers,
  depth : Int32,
  within : Int32,
  out : Array[(Feature, Array[Copy], Int32)],
  nested : Map[UInt64, Int32],
) -> Unit raise Failure {
  for source in sources {
    if source.suppressed {
      continue
    }
    guard self.document.index.get(source.id) is Some(at) && at < self.at else {
      raise NotCovered("copies of a feature after them")
    }
    if source.component != f.component {
      raise NotCovered("copies of a feature of another component")
    }
    if self.document.is_component_pattern(source) {
      raise NotCovered("copies of a pattern of components")
    }
    if source.copies_its_bodies() && source.kind != "pattern" {
      out.push(
        (
          source,
          places
          .mapi((k, place) => (k, place))
          .filter_map(one => {
            guard one.1 is Some(place) else { return None }
            let copy : Copy = {
              place,
              instance: numbers.first + one.0 % numbers.width + 1,
            }
            Some(copy)
          }),
          places.length(),
        ),
      )
      if depth > 0 {
        nested[source.id] = within
      }
      continue
    }
    if !(source.kind is ("pattern" | "mirror")) {
      let carried = self.motion_after(source, at, within)
      out.push(
        (
          source,
          places
          .mapi((k, place) => (k, place))
          .filter_map(one => {
            guard one.1 is Some(place) else { return None }
            let copy : Copy = {
              place: match carried {
                Some(c) => place.times(c)
                None => place
              },
              instance: numbers.first + one.0 % numbers.width + 1,
            }
            Some(copy)
          }),
          places.length(),
        ),
      )
      continue
    }
    if !source.names("bodies").is_empty() {
      if source.kind == "mirror" {
        raise Invalid("\{source.name} cannot be patterned or mirrored yet")
      }
      out.push(
        (
          source,
          places
          .mapi((k, place) => (k, place))
          .filter_map(one => {
            guard one.1 is Some(place) else { return None }
            let copy : Copy = {
              place,
              instance: numbers.first + one.0 % numbers.width + 1,
            }
            Some(copy)
          }),
          places.length(),
        ),
      )
      if depth > 0 {
        nested[source.id] = within
      }
      continue
    }
    if !list_in(source.fields, "faces").is_empty() {
      raise NotCovered("copies of a pattern of faces")
    }
    if is_on(source.fields, "join") {
      raise NotCovered("copies of a pattern that joins its copies")
    }
    let inner = if source.kind == "mirror" {
      let at = self.plane(source, source.fields.get("plane"), 0, any_frame=true)
      [Some(Placement::reflection(at.plane))]
    } else {
      guard source.fields.get("pattern") is Some(Object(p)) else {
        raise Invalid("damaged design: the pattern is not whole")
      }
      self.pattern_slots(source, p)
    }
    if depth >= MAX_NESTING {
      raise Invalid(
        "patterns and mirrors of patterns and mirrors nest at most \{MAX_NESTING} deep",
      )
    }
    if inner.is_empty() || places.is_empty() {
      continue
    }
    if places.length() > MAX_INSTANCES / inner.length() ||
      numbers.next + places.length() * inner.length() >
      MAX_INSTANCES * MAX_NESTING {
      raise Invalid("too many pattern instances")
    }
    let parts = self.copied_features(source)
    let carried = parts.map(part => {
      self.motion_of(source, at, within, self.part_scope(source, part))
    })
    let (first, width) = (numbers.first, numbers.width)
    numbers.first = numbers.next
    numbers.width *= inner.length()
    numbers.next += numbers.width
    for k, part in parts {
      let moved = []
      for place in places {
        for own in inner {
          moved.push(
            match (place, own) {
              (Some(place), Some(own)) =>
                Some(
                  (match carried[k] {
                    Some(c) => place.times(c)
                    None => place
                  }).times(own),
                )
              _ => None
            },
          )
        }
      }
      self.copy_plan(f, [part], moved, numbers, depth + 1, at, out, nested)
    }
    numbers.first = first
    numbers.width = width
  }
}

///|
/// The bodies feature `source`'s copies are carried along with (the scope of `motion_after`).
fn Run::source_scope(self : Run, source : Feature) -> Array[String] {
  match self.sources.get(source.id) {
    Some(Tools(_, "new_body", _, _) | Sheets(_, _, _)) =>
      self.bodies.filter(b => b.feature == source.id).map(b => b.name)
    Some(Sewn(sewn)) => [sewn.into]
    Some(Tools(_, _, named, _)) => named
    Some(Hole(hole)) => hole.participants
    Some(Blend(_)) =>
      if source.fields.get("body") is Some(String(name)) {
        [name]
      } else {
        []
      }
    Some(Faces(edit)) =>
      match edit.owner {
        Some(name) => [name]
        None => []
      }
    None => []
  }
}

///|
/// The bodies the copies of `part` by `copier` act on (`copy_part_scope`).
fn Run::part_scope(
  self : Run,
  copier : Feature,
  part : Feature,
) -> Array[String] {
  match self.sources.get(part.id) {
    Some(Tools(_, "new_body", _, _)) =>
      self.bodies.filter(b => b.feature == copier.id).map(b => b.name)
    _ => self.source_scope(part)
  }
}

///|
/// The motion the moves since `source` gave the bodies it acts on (`motion_after`).
fn Run::motion_after(
  self : Run,
  source : Feature,
  from : Int32,
  within : Int32,
) -> Placement? raise Failure {
  if self.moves.is_empty() {
    return None
  }
  self.motion_of(source, from, within, self.source_scope(source))
}

///|
/// The one motion the moves between two places in the timeline gave the bodies `scope` names,
/// none being every body of the feature's component there was: `None` where they moved
/// differently, or not at all (`motion_of`).
fn Run::motion_of(
  self : Run,
  source : Feature,
  from : Int32,
  within : Int32,
  scope : Array[String],
) -> Placement? raise Failure {
  let moves = self.moves.filter(m => m.0 > from && m.0 < within)
  if moves.is_empty() {
    return None
  }
  let names = if scope.is_empty() || scope.contains("*") {
    self.bodies
    .filter(b => {
      b.component == source.component &&
      (match self.document.index.get(b.feature) {
        Some(i) => i <= from
        None => true
      })
    })
    .map(b => b.name)
  } else {
    scope
  }
  for at in (from + 1)..<within {
    if self.document.features.get(at) is Some(g) &&
      g.kind == "body_transfer" &&
      !g.suppressed &&
      g.names("bodies").any(n => names.contains(n)) {
      return None
    }
  }
  let here = self.document.component_transform(source.component)
  let bodies = names.map(n => self.find(n).map(i => self.bodies[i]))
  guard bodies is [Some(_), ..] else { return None }
  if bodies.any(b => !(b is Some(b) && self.world(b) == here)) {
    raise NotCovered(
      "copies of a feature whose bodies moved in other components",
    )
  }
  let mut motion : Placement? = None
  for one in moves {
    let (_, by, moved) = one
    let hit = names.filter(n => moved.contains(n)).length()
    if hit == 0 {
      continue
    }
    if hit != names.length() {
      return None
    }
    motion = Some(
      match motion {
        Some(m) => by.times(m)
        None => by
      },
    )
  }
  motion
}

///|
/// The copies a pattern or mirror makes of features, at `places` (`replay_planned`).
fn Run::feature_copies(
  self : Run,
  f : Feature,
  places : Array[Placement?],
) -> Copying raise Failure {
  if list_in(f.fields, "features").is_empty() {
    raise Invalid("no features selected")
  }
  let sources = self.copied_features(f)
  let plan = []
  // The step a pattern of bodies copied through another copier was last seen by.
  let nested : Map[UInt64, Int32] = Map([])
  let count = places.length()
  self.copy_plan(
    f,
    sources,
    places,
    { first: 0, width: if count == 0 { 1 } else { count }, next: count, },
    0,
    self.at,
    plan,
    nested,
  )
  let left_out = sources.filter(g => g.suppressed)
  if !left_out.is_empty() {
    let list = left_out.map(g => "`\{g.name}`").join(", ")
    self.notes.push(
      if left_out.length() == sources.length() {
        "nothing to copy: \{list} suppressed"
      } else {
        "\{list} suppressed and not copied"
      },
    )
  }
  let copying : Copying = { made: Map([]), joined: [], missed: 0, total: 0, }
  for one in plan {
    let (source, copies, total) = one
    if copies.is_empty() {
      continue
    }
    if source.copies_its_bodies() {
      if copies.length() < total ||
        (plan.length() > 1 && plan.any(p => p.1.length() < p.2)) {
        raise NotCovered("copies of new bodies with some left out")
      }
      self.copy_bodies(f, source, copies, nested.get(source.id), copying)
      continue
    }
    match self.sources.get(source.id) {
      Some(Tools(_, "new_body", _, _)) if copies.length() < total =>
        raise NotCovered("copies of new bodies with some left out")
      Some(Tools(tools, operation, named, made)) =>
        self.copy_tools(
          f,
          tools,
          operation,
          if operation == "join" {
            self.with_parted(f, source, named)
          } else {
            named
          },
          made,
          copies,
          copying,
        )
      Some(Hole(hole)) => self.copy_hole(f, source, hole, copies, copying)
      Some(Blend(blend)) => self.copy_blend(f, source, blend, copies, copying)
      Some(Faces(edit)) => self.copy_faces(f, source, edit, copies, copying)
      Some(Sheets(_, _, _)) if copies.length() < total =>
        raise NotCovered("copies of new bodies with some left out")
      Some(Sheets(sheets, made, stay)) => {
        let had = self.bodies.length()
        self.copy_tools(f, sheets, "new_body", [], made, copies, copying)
        if stay {
          for i in had..<self.bodies.length() {
            self.bodies[i] = { ..self.bodies[i], sheet: true, }
          }
        }
      }
      Some(Sewn(sewn)) => self.copy_stitch(f, source, sewn, copies, copying)
      None => raise NotCovered("copies of `\{source.name}`")
    }
  }
  if copying.missed > 0 && self.bodies.all(b => !b.differs()) {
    self.notes.push(
      "\{copying.missed} of \{copying.total} cut copies remove no material",
    )
  }
  self.note_unlisted(f, sources)
  copying
}

///|
/// Whether copies of the step are copies of its bodies as they are (`copies_bodies_per_body`).
fn Feature::copies_its_bodies(self : Feature) -> Bool {
  match self.kind {
    "frame_member" => true
    "move" => is_on(self.fields, "copy")
    "pattern" => true
    _ => false
  }
}

///|
/// Copies the bodies the pattern `source` copied, and the copies it made of them; of a frame or a moved
/// copy, the bodies it made.
fn Run::copy_bodies(
  self : Run,
  f : Feature,
  source : Feature,
  copies : Array[Copy],
  seen_by : Int32?,
  copying : Copying,
) -> Unit raise Failure {
  // Each with its frame in the copying feature's, where that is another.
  let seeds : Array[(Body, Placement?)] = if source.kind == "pattern" {
    let paths = list_in(source.fields, "placements").map(ids_of)
    let out = []
    for i, name in source.names("bodies") {
      guard self.find(name) is Some(at) else { continue }
      match paths.get(i) {
        None => out.push((self.bodies[at], self.frame_in(f, self.bodies[at])))
        Some(path) =>
          match self.placed_source(f, name, path, false) {
            Some(copied) => out.push((copied.body, copied.from))
            None =>
              raise Invalid(
                "the placement `\{name}` was copied from no longer shows it",
              )
          }
      }
    }
    out
  } else {
    []
  }
  let own = self.bodies
    .filter(b => b.feature == source.id)
    .map(b => (b, self.frame_in(f, b)))
  let named = Set([])
  let bodies = [..seeds, ..own].filter(b => {
    let new = !named.contains(b.0.name)
    named.insert(b.0.name)
    new
  })
  if bodies.is_empty() {
    let what = match source.kind {
      "frame_member" => "member"
      "pattern" => "body"
      _ => "copy"
    }
    raise Invalid("\{source.name} made no \{what} to repeat")
  }
  for k, copy in copies {
    for m, one in bodies {
      let (body, frame) = one
      // Back to where the copier in between found it.
      let place = match seen_by {
        Some(from) =>
          match self.motion_of(source, from, self.at, [body.name]) {
            Some(motion) => {
              if frame is Some(_) {
                raise NotCovered(
                  "copies of a feature whose bodies moved in other components",
                )
              }
              guard motion.inverse() is Some(back) else {
                raise Kernel("non-finite transform")
              }
              copy.place.times(back)
            }
            None => copy.place
          }
        None => copy.place
      }
      let place = match frame {
        Some(frame) => place.times(frame)
        None => place
      }
      let name = match f.body_names.get(k * bodies.length() + m) {
        Some(n) if !n.trim().is_empty() => self.unique_name(n)
        _ => self.unique_name(body.name)
      }
      self.add_copy(f, body, name, place, copy.instance, f.component)
      copying.made.get_or_init(body.name, () => []).push((copy.instance, name))
    }
  }
}

///|
/// What the copies of one pattern or mirror have come to so far.
priv struct Copying {
  /// The copies of each new body, by its name: the instance and its copy's name.
  made : Map[String, Array[(Int32, String)]]
  /// The tools copies of joins have joined.
  joined : Array[Operand]
  mut missed : Int32
  mut total : Int32
}

///|
/// The bodies one copy changes: for a named body copied too, its copy of the same instance
/// (`instance_targets`). `None` when no named body was copied.
fn Run::instance_targets(
  self : Run,
  named : Array[String],
  instance : Int32,
  copying : Copying,
) -> Array[String]? {
  // One that is gone has none.
  let copies = (name : String) => {
    if self.find(name) is None {
      return []
    }
    copying.made.get(name).unwrap_or([]).filter(c => self.find(c.1) is Some(_))
  }
  if named.all(n => copies(n).is_empty()) {
    return None
  }
  let out = []
  for name in named {
    let own = copies(name).filter(c => c.0 == instance).map(c => c.1)
    for n in (if own.is_empty() { [name] } else { own }) {
      if !out.contains(n) {
        out.push(n)
      }
    }
  }
  Some(out)
}

///|
/// The bodies copies of the join `source` go into: those `named`, and the pieces it or a later
/// join parted from them because they only touch (part of `copy_targets`).
fn Run::with_parted(
  self : Run,
  f : Feature,
  source : Feature,
  named : Array[String],
) -> Array[String] {
  if named.is_empty() {
    return named
  }
  let place = (id : UInt64) => self.document.index.get(id)
  let all = named.copy()
  while true {
    let had = all.length()
    for body in self.bodies {
      if body.separated_from is Some((parent, join)) &&
        all.contains(parent) &&
        !all.contains(body.name) &&
        place(join) is Some(at) &&
        place(source.id) is Some(from) &&
        place(f.id) is Some(to) &&
        from <= at &&
        at < to {
        all.push(body.name)
      }
    }
    if all.length() == had {
      break
    }
  }
  let ordered = self.bodies.map(b => b.name).filter(n => all.contains(n))
  for name in named {
    if !ordered.contains(name) {
      ordered.push(name)
    }
  }
  ordered
}

///|
fn Run::copy_tools(
  self : Run,
  f : Feature,
  tools : Array[Operand],
  operation : String,
  named : Array[String],
  made : Array[String],
  copies : Array[Copy],
  copying : Copying,
) -> Unit raise Failure {
  let copied = (copy : Copy) => {
    tools.map(tool => {
      let tool = tool.at(copy.place)
      {
        ..tool,
        names: copied_names(tool.names, f.id, copy.instance),
        key: "\{tool.key}#\{f.id}.\{copy.instance}",
        trace: None,
      }
    })
  }
  if operation == "new_body" {
    // Where they go depends on the moves of the bodies they are copies of.
    for body in self.bodies {
      if made.contains(body.name) {
        for why in body.missing() {
          if !self.doubts.contains(why) {
            self.doubts.push(why)
          }
        }
      }
    }
    let had = self.bodies.length()
    let start = if f.body_names.is_empty() {
      0
    } else {
      self.bodies.filter(b => b.feature == f.id).length()
    }
    let naming = {
      ..f,
      body_names: if start >= f.body_names.length() {
        []
      } else {
        f.body_names[start:].to_owned()
      },
    }
    let requested = f
      .names("requested_body_names")
      .any(n => !n.trim().is_empty())
    let all = []
    for copy in copies {
      all.append(copied(copy))
    }
    ignore(
      self.apply_operands(f, all, "new_body", [], k => {
        let seed = match made.get(k % tools.length()) {
          Some(n) if f.kind == "pattern" &&
            self.find(n) is Some(_) &&
            !n.trim().is_empty() &&
            counted_name(n.trim().to_owned()) is None =>
            Some(n.trim().to_owned())
          _ => None
        }
        match seed {
          Some(seed) if highest_copy(naming, seed) is Some(_) || !requested =>
            self.copy_name(naming, Some(k), seed)
          _ => self.new_name(naming, k)
        }
      }),
    )
    for k in had..<self.bodies.length() {
      let at = k - had
      if made.get(at % tools.length()) is Some(of) {
        copying.made
        .get_or_init(of, () => [])
        .push((copies[at / tools.length()].instance, self.bodies[k].name))
      }
    }
    return
  }
  let there = named.filter(n => n == "*" || self.find(n) is Some(_))
  let named = if named.is_empty() {
    f.names("participants")
  } else if there.is_empty() {
    named
  } else {
    there
  }
  if operation == "cut" {
    self.refill(f, tools, named, copying)
  }
  let before = self.bodies.copy()
  let count = (tools : Array[Operand], took : ArrayView[Bool]) => {
    self.count_copy(f, copying, tools, took, before, named)
  }
  let own = copies.map(copy => {
    self.instance_targets(named, copy.instance, copying)
  })
  if own.all(o => o is None) {
    // All at once, as one step would: the pieces a body falls into are told apart at the end.
    let each = copies.map(copied)
    let took = self.apply_operands(f, each.flatten(), operation, named, k => {
      self.new_name(f, k)
    })
    if operation == "join" {
      copying.joined.append(each.flatten())
    }
    if operation == "cut" && took is Some(took) {
      for k, tools in each {
        let from = k * tools.length()
        count(tools, took[from:from + tools.length()])
      }
    }
    return
  }
  for at, copy in copies {
    let tools = copied(copy)
    let took = self.apply_operands(
      f,
      tools,
      operation,
      own[at].unwrap_or(named),
      k => self.new_name(f, k),
    )
    match operation {
      "join" => copying.joined.append(tools)
      "cut" => if took is Some(took) { count(tools, took[:]) }
      _ => ()
    }
  }
}

///|
/// Counts one copy, and whether none of its tools took anything of the bodies there were `before`.
fn Run::count_copy(
  self : Run,
  f : Feature,
  copying : Copying,
  tools : Array[Operand],
  took : ArrayView[Bool],
  before : Array[Body],
  named : Array[String],
) -> Unit raise Failure {
  copying.total += 1
  // Beside a mesh that a cut of no named body leaves alone, a copy never counts as missed.
  let beside_mesh = named is ([] | ["*"]) &&
    self.targets(f, named).any(i => self.bodies[i].is_mesh())
  if took.iter().all(t => !t) &&
    !beside_mesh &&
    !tools.any(tool => self.takes_from(f, tool, before)) {
    copying.missed += 1
  }
}

///|
/// Whether a tool shares material with one of the bodies.
fn Run::takes_from(
  self : Run,
  f : Feature,
  tool : Operand,
  bodies : Array[Body],
) -> Bool raise Failure {
  let frame = self.document.component_transform(f.component)
  let reach = outer_box(tool.brep)
  for body in bodies {
    if body.shape.brep is Some(brep) &&
      self.world(body) == frame &&
      !outer_box(brep).apart(reach) &&
      boolean_brep(brep, tool.brep, Intersect) is Some(_) {
      return true
    }
  }
  false
}

///|
/// Cuts again what copied joins have filled of the cut that is copied next
/// (`refilled_cut_tools`).
fn Run::refill(
  self : Run,
  f : Feature,
  tools : Array[Operand],
  named : Array[String],
  copying : Copying,
) -> Unit raise Failure {
  let parts = []
  for tool in tools {
    let box = outer_box(tool.brep)
    for joined in copying.joined {
      if box.apart(outer_box(joined.brep)) {
        continue
      }
      let key = "part(\{tool.key},\{joined.key})"
      let shape = self.one(key, () => {
        guard boolean_brep(tool.brep, joined.brep, Intersect)
          is Some((made, origins)) else {
          return nothing
        }
        let names = derived_names(
          origins,
          [tool.names, joined.names],
          adjacent_faces(made),
          () => face_middles(made),
          self.document.format >= 29,
          f.id,
        )
        Shape::new(Some(made), names)
      })
      if shape.brep is Some(brep) {
        parts.push({ brep, names: shape.faces, key, trace: None, })
      }
    }
  }
  if !parts.is_empty() {
    ignore(
      self.apply_operands(f, parts, "cut", named, k => self.new_name(f, k)),
    )
  }
}

///|
/// Drills a hole again at each place, in the surface there. Every place is looked at before any
/// is cut.
fn Run::copy_hole(
  self : Run,
  f : Feature,
  source : Feature,
  hole : Drilled,
  copies : Array[Copy],
  copying : Copying,
) -> Unit raise Failure {
  if hole.only_here is Some(why) {
    raise NotCovered(why)
  }
  let there = hole.participants.filter(n => n == "*" || self.find(n) is Some(_))
  let named = if hole.participants.is_empty() {
    f.names("participants")
  } else if there.is_empty() {
    hole.participants
  } else {
    there
  }
  let cut = self.drilled(f, named)
  let scope = hole.scope()
  // Tools for the same bodies are used at once.
  let groups : Array[(Array[String], Array[Array[Operand]])] = []
  let before = self.bodies.copy()
  let drilled = []
  for copy in copies {
    let drills = []
    let own = self
      .instance_targets(named, copy.instance, copying)
      .unwrap_or(named)
    let spots = hole.spots.map(s => (copy.place.point(s.0), s.1))
    let direction = match hole.side {
      Some((normal, flip)) => {
        guard copy.place.vector(normal).normalized() is Some(normal) else {
          raise Invalid("hole direction")
        }
        let side = self.sketch_side(f, spots.map(s => s.0), normal, scope)
        if flip {
          -side
        } else {
          side
        }
      }
      None => {
        guard copy.place.vector(hole.direction).normalized() is Some(d) else {
          raise Invalid("hole direction")
        }
        d
      }
    }
    for spot in spots {
      let (start, _) = self.on_surface(
        f,
        spot.0,
        direction,
        scope,
        hole.from_inside,
      )
      drilled.push((start, direction))
      let tools = self.hole_tools(
        start,
        direction,
        hole.drill,
        cut,
        if hole.from_inside {
          OnFace
        } else {
          Within
        },
        roles => {
          copied_names(
            made_names(
              roles.map(own => own.map(r => "\{spot.1}\{r}")),
              source.id,
            ),
            f.id,
            copy.instance,
          )
        },
        "hole|\{f.id}|\{source.id}.\{copy.instance}|\{spot.1}",
      )
      drills.append(tools)
    }
    if drills.is_empty() {
      continue
    }
    match groups.search_by(g => g.0 == own) {
      Some(at) => groups[at].1.push(drills)
      None => groups.push((own, [drills]))
    }
  }
  for group in groups {
    let took = self
      .apply_operands(f, group.1.flatten(), "cut", group.0, k => {
        self.new_name(f, k)
      })
      .unwrap_or([])
    // A copy counts once, however many tools it has.
    let mut from = 0
    for tools in group.1 {
      let to = from + tools.length()
      if to <= took.length() {
        self.count_copy(f, copying, tools, took[from:to], before, group.0)
      }
      from = to
    }
  }
  let notes = self.note_hole_threads(
    source,
    drilled,
    hole.drill,
    true,
    before,
    copied=true,
  )
  self.notes.append(notes)
}

///|
/// Rounds or chamfers the copies of the edges a blend took.
fn Run::copy_blend(
  self : Run,
  f : Feature,
  source : Feature,
  blend : Blended,
  copies : Array[Copy],
  copying : Copying,
) -> Unit raise Failure {
  let points = (blend.points)()
  let preferred = match field(source.fields, "body") {
    Some(String(name)) => Some(name)
    _ => None
  }
  // An older pattern names the rounds by their places, which isn't done here.
  let named = is_on(f.fields, "blend_copies_together")
  // A copy has the radius its original kept, whatever is near it.
  let kept : Array[Double] = []
  for key, radii in self.used_radii {
    if key.0 == source.id {
      kept.append(radii)
    }
  }
  if kept.any(r => r != kept[0]) {
    raise NotCovered("copies of a round saved with several radii")
  }
  let fields = source.fields.copy()
  let size = match kept.get(0) {
    Some(r) => {
      fields["fit"] = "exact"
      fields["overflow"] = "roll_past"
      r
    }
    None => blend.size
  }
  let as_copy = { ..source, id: f.id, component: f.component, fields, }
  for copy in copies {
    let moved = points.map(p => copy.place.point(p))
    let own = match preferred {
      Some(name) => self.instance_targets([name], copy.instance, copying)
      None => None
    }
    let on = match own {
      Some([name]) =>
        match self.find(name) {
          Some(i) => moved.map(_ => i)
          None => raise Unknown("body `\{name}`")
        }
      Some(_) => raise NotCovered("copies of a blend on several bodies")
      None => {
        let mut on = None
        if preferred is Some(name) &&
          self.find(name) is Some(i) &&
          self.bodies[i].shape.brep is Some(brep) &&
          moved.all(p => {
            brep.edges.any(e => {
              edge_distance(e, p) <= exact_size(brep) * 1.0e-6 + 1.0e-6
            })
          }) {
          on = Some(moved.map(_ => i))
        }
        match on {
          Some(on) => on
          None => self.bodies_under(moved).0
        }
      }
    }
    let done : Array[Int32] = []
    for i in on {
      if done.contains(i) {
        continue
      }
      done.push(i)
      let target = self.bodies[i]
      guard target.shape.brep is Some(brep) else {
        raise NotCovered("`\{target.name}`, which this step works on,")
      }
      let mine = []
      for k, p in moved {
        if on[k] == i {
          mine.push(p)
        }
      }
      let shape = self.one(
        "blend|\{f.id}|\{source.id}.\{copy.instance}|\{i}|\{target.shape.revision}|\{mine.map(vec_key).join(";")}|\{bits(size)}|\{debug_side(blend.side)}|\{blend.flip}|\{blend.chain}\{self.naming_key(target.name)}",
        () => {
          let shape = self.blended(
            as_copy,
            target,
            brep,
            @dress.EdgePicks::at(mine),
            [],
            size,
            blend.side,
            blend.flip,
            blend.chain,
            false,
            mine.length() == moved.length(),
            None,
            as_kept=!kept.is_empty(),
          )
          if named {
            shape
          } else {
            let mark = "F\{f.id}:"
            {
              ..shape,
              trace: None,
              faces: shape.faces.map(n => {
                if n.name.has_prefix(mark) {
                  { ..n, verified: false, }
                } else {
                  n
                }
              }),
            }
          }
        },
      )
      self.change(i, shape)
    }
  }
}

///|
/// Says that copies of a pattern are copied without the feature it repeats
/// (`warn_unlisted_pattern_sources`).
fn Run::note_unlisted(
  self : Run,
  f : Feature,
  sources : Array[Feature],
) -> Unit raise Failure {
  let listed = (list : Array[String]) => {
    let named = list.iter().take(3).map(n => "`\{n}`").collect()
    if list.length() > 3 {
      named.push("\{list.length() - 3} more")
    }
    match named {
      [.. rest, last] if !rest.is_empty() =>
        "\{rest.to_owned().join(", ")} and \{last}"
      _ => named.join("")
    }
  }
  let patterns = []
  let missing : Array[Feature] = []
  for g in sources {
    if g.suppressed ||
      g.kind != "pattern" ||
      !g.names("bodies").is_empty() ||
      !list_in(g.fields, "components").is_empty() {
      continue
    }
    let mut omits = false
    for id in self.document.seeds(g) {
      guard self.document.feature(id) is Some(source) &&
        !source.suppressed &&
        source.kind != "sketch" &&
        !sources.any(s => s.id == id) else {
        continue
      }
      omits = true
      if !missing.any(m => m.id == id) {
        missing.push(source)
      }
    }
    if omits && !patterns.contains(g.name) {
      patterns.push(g.name)
    }
  }
  if missing.is_empty() {
    return
  }
  let place = (g : Feature) => self.document.index.get(g.id).unwrap_or(0)
  missing.sort_by((a, b) => place(a).compare(place(b)))
  let verb = if f.kind == "mirror" { "mirror" } else { "repeat" }
  let made = listed(patterns)
  self.notes.push(
    match missing {
      [one] =>
        "copies only the copies \{made} made, not `\{one.name}` itself: add `\{one.name}` to \{verb} it too"
      _ =>
        "copies only the copies \{made} made, not \{listed(missing.map(g => g.name))} themselves: add them to \{verb} them too"
    },
  )
}
