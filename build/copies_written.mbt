// The copies that patterns of components place, in the design's file. A design is shown with
// them where it was saved; a change of it puts them where the patterns say and writes them down
// (`reconcile_component_patterns_if_changed` of `crates/engine/src/lib.rs`).

///|
/// Where the copies of components stand while the design is worked out.
priv enum Placing {
  /// Where the file has them.
  AsSaved
  /// Where their patterns put them. Those that joints name stay where the file has them, marked:
  /// the joints are not solved yet.
  Marked
  /// Where their patterns put them, but these, which joints place, where the file has them.
  ByPatterns(Set[UInt64])
}

///|
/// The occurrences that joints and rigid groups name.
fn Document::joined(self : Document) -> Set[UInt64] {
  let out : Set[UInt64] = Set([])
  let name = (id : Json) => if whole(Some(id)) is Some(id) { out.insert(id) }
  let assembly = object_in(self.root.get("assembly"))
  // Without joints, groups hold nothing.
  if list_in(assembly, "joints").is_empty() {
    return out
  }
  for item in list_in(assembly, "joints") {
    guard item is Object(joint) && !(joint.get("suppressed") is Some(True)) else {
      continue
    }
    for side in ["a", "b"] {
      let side = object_in(joint.get(side))
      if side.get("occurrence") is Some(id) {
        name(id)
      }
      for id in list_in(side, "inside") {
        name(id)
      }
    }
  }
  for item in list_in(assembly, "rigid_groups") {
    if item is Object(group) {
      for id in list_in(group, "members") {
        name(id)
      }
    }
  }
  out
}

///|
/// Writes the copies of components into the design where their patterns put them now, with those
/// a larger count adds and without those a smaller one takes away. Whether that changed it.
fn Model::write_copies(self : Model) -> Bool raise @design.DesignError {
  let run = self.run
  let document = run.document
  // With captured positions the copies stand where those have them.
  if run.placed_by.is_empty() || document.has_captures() {
    return false
  }
  let now : Map[UInt64, Occurrence] = Map([])
  for o in document.occurrences {
    now[o.id] = o
  }
  let saved : Set[UInt64] = Set([])
  let gone : Set[UInt64] = Set([])
  let moved : Set[UInt64] = Set([])
  for item in list_in(document.root, "occurrences") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      continue
    }
    saved.insert(id)
    match now.get(id) {
      Some(o) =>
        if fields.get("transform").bind(at => Placement::read(at)) !=
          Some(o.transform) ||
          whole(fields.get("parent")) != Some(o.parent) {
          moved.insert(id)
        }
      None => gone.insert(id)
    }
  }
  let copies : Set[UInt64] = Set([])
  let mut same = gone.is_empty()
  for f in document.features {
    if run.placed_by.get(f.id) is Some(made) {
      for id in made {
        copies.insert(id)
        same = same && !moved.contains(id)
      }
      same = same &&
        made == numbers_in(f.fields, "occurrences") &&
        !run.components_left.contains(f.id)
    }
  }
  if same {
    return false
  }
  let root = self.design.root()
  @design.remove_occurrences(root, gone) |> ignore
  let number = (id : UInt64) => Json::number(id.to_double())
  let columns = (at : Placement) => {
    Json::array(at.columns.map(c => Json::array(c.map(v => Json::number(v)))))
  }
  let list = list_in(root, "occurrences").copy()
  for item in list {
    if item is Object(fields) &&
      whole(fields.get("id")) is Some(id) &&
      copies.contains(id) &&
      moved.contains(id) &&
      now.get(id) is Some(o) {
      fields["transform"] = columns(o.transform)
      fields["parent"] = number(o.parent)
    }
  }
  let mut next = whole(root.get("next_id")).unwrap_or(1)
  for o in document.occurrences {
    if copies.contains(o.id) && !saved.contains(o.id) {
      list.push(
        Json::object({
          "id": number(o.id),
          "component": number(o.component),
          "parent": number(o.parent),
          "name": Json::string(o.name),
          "transform": columns(o.transform),
          "grounded": false,
        }),
      )
      if o.id >= next {
        next = o.id + 1
      }
    }
  }
  root["occurrences"] = Json::array(list)
  root["next_id"] = number(next)
  for item in list_in(root, "features") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      continue
    }
    if run.placed_by.get(id) is Some(made) {
      if made.is_empty() {
        fields.remove("occurrences")
      } else {
        fields["occurrences"] = Json::array(made.map(number))
      }
    }
    if run.components_left.get(id) is Some(left) {
      fields["components"] = Json::array(left.map(number))
    }
  }
  self.design.take_root(root)
  true
}

///|
/// The copies a pattern of components places: those it has now, or else those of the file.
fn Run::copies_of(self : Run, f : Feature) -> Array[UInt64] {
  match self.placed_by.get(f.id) {
    Some(copies) => copies
    None => numbers_in(f.fields, "occurrences")
  }
}

///|
/// The copies that patterns of components before `marker` place, each with the occurrence it
/// follows (`pattern_occurrence_seeds` of `crates/doc/src/assembly.rs`), as if the occurrences
/// `without` weren't in the design.
fn Run::copies_with_seeds(
  self : Run,
  marker : Int32,
  without~ : Set[UInt64] = Set([]),
) -> Map[UInt64, UInt64] {
  let document = if without.is_empty() {
    self.document
  } else {
    {
      ..self.document,
      occurrences: self.document.occurrences.filter(o => !without.contains(o.id)),
    }
  }
  let out : Map[UInt64, UInt64] = Map([])
  let component_of : Map[UInt64, UInt64] = Map([])
  let first_of : Map[UInt64, UInt64] = Map([])
  for o in document.occurrences {
    component_of[o.id] = o.component
    if !first_of.contains(o.component) {
      first_of[o.component] = o.id
    }
  }
  let follow = (copy : UInt64, seed : UInt64) => {
    if copy != seed && !out.contains(copy) {
      out[copy] = seed
    }
  }
  // Each pattern's occurrences, copied and copies, in the order a pattern of it takes them.
  let placed_by : Map[UInt64, Array[UInt64]] = Map([])
  for i, f in document.features {
    if i >= marker ||
      f.suppressed ||
      !(document.is_component_pattern(f) catch { _ => false }) {
      continue
    }
    let copies = self.copies_of(f)
    let components = numbers_in(f.fields, "components")
    let seeds = numbers_in(f.fields, "seeds")
    let placed = []
    let seen : Set[UInt64] = Set([])
    let place = (id : UInt64) => {
      if !seen.contains(id) {
        seen.insert(id)
        placed.push(id)
      }
    }
    placed_by[f.id] = placed
    if components.is_empty() {
      let sources = []
      let once : Set[UInt64] = Set([])
      for source in (document.seeds(f) catch { _ => [] }) {
        for id in placed_by.get(source).unwrap_or([]) {
          if component_of.contains(id) && !once.contains(id) {
            once.insert(id)
            sources.push(id)
          }
        }
      }
      let each = if sources.is_empty() {
        0
      } else {
        copies.length() / sources.length()
      }
      let mut in_line = each > 0 && each * sources.length() == copies.length()
      if in_line {
        for k, copy in copies {
          in_line = in_line &&
            component_of.contains(copy) &&
            component_of.get(copy) == component_of.get(sources[k / each])
        }
      }
      if in_line {
        for k, copy in copies {
          let source = sources[k / each]
          place(source)
          follow(copy, out.get(source).unwrap_or(source))
          place(copy)
        }
        continue
      }
      for id in sources {
        place(id)
      }
      for id in copies {
        place(id)
      }
    } else {
      let per = copies.length() / components.length()
      let twice = Set::from_array(components).length() < components.length()
      for c in 0..<components.length() {
        guard document.pattern_seed_at(components, seeds, c) is Some(seed) else {
          continue
        }
        place(seed.id)
        for id in copies[c * per:(c + 1) * per] {
          place(id)
          if twice && component_of.get(id) == Some(seed.component) {
            follow(id, seed.id)
          }
        }
      }
      if twice {
        continue
      }
    }
    for copy in copies {
      guard component_of.get(copy) is Some(component) else { continue }
      let named = match
        seeds.iter().find_first(s => component_of.get(s) == Some(component)) {
        None if components.is_empty() =>
          document.chained_seed(f, component, component_of)
        named => named
      }
      let seed = match named {
        None => first_of.get(component)
        named => named
      }
      if seed is Some(seed) {
        follow(copy, seed)
      }
    }
  }
  out
}

///|
/// The occurrence of `component` named by the first pattern to place it among those that `f`
/// repeats (`chained_pattern_seed`).
fn Document::chained_seed(
  self : Document,
  f : Feature,
  component : UInt64,
  component_of : Map[UInt64, UInt64],
) -> UInt64? {
  let sources = (f : Feature) => {
    let ids = (self.seeds(f) catch { _ => [] }).copy()
    ids.rev_in_place()
    ids
  }
  let pending = sources(f)
  let seen : Set[UInt64] = Set([])
  while pending.pop() is Some(id) {
    guard !seen.contains(id) else { continue }
    seen.insert(id)
    guard self.feature(id) is Some(f) && f.kind == "pattern" else { continue }
    let components = numbers_in(f.fields, "components")
    if components.contains(component) {
      return numbers_in(f.fields, "seeds")
        .iter()
        .find_first(s => component_of.get(s) == Some(component))
    }
    if components.is_empty() && list_in(f.fields, "bodies").is_empty() {
      pending.append(sources(f))
    }
  }
  None
}

///|
/// Whether a pattern of components places copies at the marker.
fn Model::copies_components(self : Model) -> Bool {
  let document = self.run.document
  for i, f in document.features {
    if i < self.marker &&
      !f.suppressed &&
      (document.is_component_pattern(f) catch { _ => true }) {
      return true
    }
  }
  false
}

///|
/// Works the design out with its copies where their patterns put them, but the copies `jointed`
/// where the joints did, and writes them down.
fn Model::place_copies(
  self : Model,
  jointed : Set[UInt64],
) -> Unit raise @design.DesignError {
  self.work_out(ByPatterns(jointed))
  if self.write_copies() {
    self.work_out(ByPatterns(jointed))
  }
}

///|
/// Solves the joints of a design with patterns of components, whose copies follow the parts the
/// joints move and may have parts joined to them, until nothing moves, three times at most in each
/// of `rounds` (`Session::refresh_with_joint_report`). A round starts from where the patterns put
/// the copies.
fn Model::solve_with_copies(
  self : Model,
  rounds~ : Int32 = 1,
) -> @joints.Placed raise @joints.JointError {
  let words = (e : @design.DesignError) => {
    @joints.JointError::Invalid(e.to_string())
  }
  if self.run.placing is Marked && !self.run.held_back.is_empty() {
    self.place_copies(Set([])) catch {
      e => raise words(e)
    }
  }
  for k in 0..<(3 * rounds) {
    if k > 0 && k % 3 == 0 {
      self.place_copies(Set([])) catch {
        e => raise words(e)
      }
    }
    let setting = self.joint_setting()
    let assembly = self.joints()
    let placed = setting.resolve(assembly)
    if placed.written.is_empty(assembly) {
      return placed
    }
    self.design.write_joints(
      placed.written.assembly.to_json(),
      placed.written.transforms.map(t => (t.0, t.1.columns())),
    ) catch {
      e => raise words(e)
    }
    let moved = placed.written.transforms.any(t => {
      setting.parts.iter().find_first(p => p.id == t.0) is Some(p) &&
      @joints.placement_moved(p.transform, t.1)
    })
    self.place_copies(Set::from_iter(placed.solution.jointed_copies.iter())) catch {
      e => raise words(e)
    }
    if !moved {
      return placed
    }
  }
  self.joint_setting().resolve(self.joints())
}
