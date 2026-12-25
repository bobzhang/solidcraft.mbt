// Patterns of components: where their copies stand, kept in step with the pattern's counts
// and spacings. Ported from `reconcile_component_patterns`, `pattern_mats_in_parent` and
// `component_in` of `crates/doc/src/eval.rs`, and `classify_pattern_features`,
// `inactive_pattern_occurrences`, `pattern_seed` and `pattern_seed_at` of
// `crates/doc/src/assembly.rs`.

///|
/// Patterns of patterns of components, at most.
const MAX_COMPONENT_PATTERN_DEPTH : Int32 = 16

///|
const MAX_OCCURRENCES : Int32 = 100000

///|
/// Whether `f` copies components: its own, or those of patterns before it.
fn Document::is_component_pattern(
  self : Document,
  f : Feature,
) -> Bool raise Failure {
  guard f.kind == "pattern" else { return false }
  if !list_in(f.fields, "components").is_empty() {
    return true
  }
  if !list_in(f.fields, "bodies").is_empty() {
    return false
  }
  self.copies_components(f, self.index.get(f.id).unwrap_or(0), [f.id], 0)
}

///|
fn Document::copies_components(
  self : Document,
  f : Feature,
  before : Int32,
  visiting : Array[UInt64],
  depth : Int32,
) -> Bool raise Failure {
  let seeds = self.seeds(f)
  if seeds.is_empty() {
    return false
  }
  if depth >= MAX_COMPONENT_PATTERN_DEPTH {
    raise Invalid(
      "component patterns nest at most \{MAX_COMPONENT_PATTERN_DEPTH} deep",
    )
  }
  let mut some = false
  let mut others = false
  for id in seeds {
    if visiting.contains(id) {
      raise Invalid("component patterns cannot reference themselves in a cycle")
    }
    guard self.index.get(id) is Some(at) &&
      self.features.get(at) is Some(source) else {
      others = true
      continue
    }
    let components = if source.kind != "pattern" {
      false
    } else if !list_in(source.fields, "components").is_empty() {
      true
    } else if list_in(source.fields, "bodies").is_empty() {
      visiting.push(id)
      let found = self.copies_components(source, at, visiting, depth + 1)
      ignore(visiting.pop())
      found
    } else {
      false
    }
    if components {
      if at >= before {
        raise Invalid(
          "component pattern must reference earlier pattern features in the timeline",
        )
      }
      some = true
    } else {
      others = true
    }
  }
  if some && others {
    raise Invalid(
      "component pattern features cannot be mixed with solid or body features in `features`",
    )
  }
  some
}

///|
fn numbers_in(fields : Map[String, Json], name : String) -> Array[UInt64] {
  list_in(fields, name).filter_map(id => whole(Some(id)))
}

///|
/// The placement a pattern of `components` copies the one at `index` from.
fn Document::pattern_seed_at(
  self : Document,
  components : Array[UInt64],
  seeds : Array[UInt64],
  index : Int32,
) -> Occurrence? {
  guard components.get(index) is Some(component) else { return None }
  let mut before = 0
  let mut after = false
  for i, c in components {
    if c == component {
      if i < index {
        before += 1
      } else if i > index {
        after = true
      }
    }
  }
  if seeds.is_empty() || (before == 0 && !after) {
    if !seeds.is_empty() {
      for o in self.occurrences {
        if o.component == component && seeds.contains(o.id) {
          return Some(o)
        }
      }
    }
    return self.occurrence_of(component)
  }
  let mut left = before
  for id in seeds {
    if self.occurrences
      .iter()
      .find_first(o => o.id == id && o.component == component)
      is Some(o) {
      if left == 0 {
        return Some(o)
      }
      left -= 1
    }
  }
  if before == 0 {
    self.occurrence_of(component)
  } else {
    None
  }
}

///|
/// The occurrences of a component's first placement, from the outermost.
fn Document::first_path(
  self : Document,
  component : UInt64,
) -> Array[Occurrence]? {
  let path = []
  let mut c = component
  while c != 0 {
    guard path.length() <= MAX_PLACEMENT_DEPTH &&
      self.occurrence_of(c) is Some(o) else {
      return None
    }
    path.push(o)
    c = o.parent
  }
  path.rev_in_place()
  Some(path)
}

///|
/// Component `c`'s frame in that of `own`: `None` when they are one frame. What the two
/// placements share is left out, so that it changes nothing, not even by rounding.
fn Document::component_in(
  self : Document,
  own : UInt64,
  c : UInt64,
) -> Placement? {
  if own == c {
    return None
  }
  self.looked.insert(own)
  self.looked.insert(c)
  let down = (path : ArrayView[Occurrence]) => {
    path.fold(init=Placement::identity(), (m, o) => m.times(o.transform))
  }
  let m = match (self.first_path(own), self.first_path(c)) {
    (Some(a), Some(b)) => {
      let mut shared = 0
      while a.get(shared) is Some(x) && b.get(shared) is Some(y) && x.id == y.id {
        shared += 1
      }
      let to = down(b[shared:])
      if shared == a.length() {
        to
      } else {
        guard down(a[shared:]).inverse() is Some(back) else { return None }
        back.times(to)
      }
    }
    _ => {
      guard self.component_transform(own).inverse() is Some(back) else {
        return None
      }
      back.times(self.component_transform(c))
    }
  }
  if m.columns == Placement::identity().columns {
    None
  } else {
    Some(m)
  }
}

///|
/// The pattern's placements, given in `own`'s frame, as motions in `parent`'s.
fn Document::places_in_parent(
  self : Document,
  own : UInt64,
  parent : UInt64,
  places : Array[Placement],
) -> Array[Placement] raise Failure {
  if own == parent {
    return places
  }
  let singular = "a placement the copies are made through is singular"
  match self.component_in(own, parent) {
    Some(at) => {
      guard at.inverse() is Some(back) else { raise Invalid(singular) }
      places.map(m => back.times(m).times(at))
    }
    None => {
      if self.component_transform(own).inverse() is None ||
        self.component_transform(parent).inverse() is None {
        raise Invalid(singular)
      }
      places
    }
  }
}

///|
/// Whether a copy of `component` in `parent` would hold itself.
fn Document::holds_itself(
  self : Document,
  parent : UInt64,
  component : UInt64,
) -> Bool {
  if parent == 0 {
    return false
  }
  let above = [parent]
  let seen = Set::from_array([parent])
  while above.pop() is Some(c) {
    if c == component {
      return true
    }
    for o in self.occurrences {
      if o.component == c && o.parent != 0 && !seen.contains(o.parent) {
        seen.insert(o.parent)
        above.push(o.parent)
      }
    }
  }
  false
}

///|
/// How new occurrences are called: their component's name and the next free number
/// (`OccurrenceBatch::add`).
priv struct Numbering {
  components : Map[UInt64, String]
  counts : Map[UInt64, Int32]
  names : Set[String]
  /// From where a free number is looked for, once the next one was not.
  free_from : Map[String, Int32]
}

///|
fn Numbering::new(document : Document) -> Numbering {
  let components = Map([])
  for item in list_in(document.root, "components") {
    if item is Object({ "name": String(name), "id": id, .. }) &&
      whole(Some(id)) is Some(id) &&
      !components.contains(id) {
      components[id] = name
    }
  }
  let counts : Map[UInt64, Int32] = Map([])
  let names = Set([])
  for o in document.occurrences {
    counts[o.component] = counts.get(o.component).unwrap_or(0) + 1
    names.insert(o.name)
  }
  { components, counts, names, free_from: Map([]), }
}

///|
fn Numbering::next(self : Numbering, component : UInt64) -> String {
  let base = self.components.get(component).unwrap_or("")
  let next = self.counts.get(component).unwrap_or(0) + 1
  let mut k = next
  if self.names.contains("\{base}:\{k}") {
    k = self.free_from.get(base).unwrap_or(1)
    while self.names.contains("\{base}:\{k}") {
      k += 1
    }
    self.free_from[base] = k + 1
  }
  let name = "\{base}:\{k}"
  self.counts[component] = next
  self.names.insert(name)
  name
}

///|
/// Puts the copies of every pattern of components where its counts and spacings say. One
/// that can't be worked out keeps the copies it has, `unplaced`, as does one that copies it.
fn Run::place_components(self : Run, results : Array[FeatureResult]) -> Unit {
  let (joined, marked) = match self.placing {
    AsSaved => return
    Marked => (self.document.joined(), true)
    ByPatterns(jointed) => (jointed, false)
  }
  let document = self.document
  let occurrences = document.occurrences
  let held : Map[UInt64, Placement] = Map([])
  for o in occurrences {
    if joined.contains(o.id) {
      held[o.id] = o.transform
    }
  }
  // The placements of each pattern, its seeds included.
  let all : Map[UInt64, Array[UInt64]] = Map([])
  let mut next = whole(document.root.get("next_id")).unwrap_or(1)
  for o in occurrences {
    if o.id >= next {
      next = o.id + 1
    }
  }
  for i, f in document.features {
    if f.suppressed || !(document.is_component_pattern(f) catch { _ => false }) {
      continue
    }
    let previous = numbers_in(f.fields, "occurrences")
    let keep = (why : String) => {
      for id in previous {
        self.unplaced[id] = why
      }
    }
    let components = numbers_in(f.fields, "components")
    let sources = if components.is_empty() {
      document.seeds(f) catch {
        _ => []
      }
    } else {
      []
    }
    let failed = sources
      .iter()
      .find_first(id => {
        document.feature(id) is Some(s) && !s.suppressed && !all.contains(id)
      })
    if failed is Some(id) {
      keep(
        "It may stand elsewhere: \{f.name} copies \{document.feature(id).map_or("", s => s.name)}, which can't be placed.",
      )
      continue
    }
    guard results.get(i) is Some(result) && result.outcome is Made else {
      let why = results.get(i).bind(r => r.reason()).unwrap_or("")
      keep("It may stand elsewhere: \{f.name} can't be placed. \{why}")
      continue
    }
    // Where each occurrence is in the list.
    let at : Map[UInt64, Int32] = Map([])
    for k, o in occurrences {
      if !at.contains(o.id) {
        at[o.id] = k
      }
    }
    let changed : Array[(Int32, Occurrence)] = []
    let added : Array[Occurrence] = []
    let made = []
    let full = []
    let seen : Set[UInt64] = Set([])
    let leftover : Set[UInt64] = Set([])
    let first = next
    let called = Numbering::new(document)
    try {
      guard f.fields.get("pattern") is Some(Object(p)) else {
        raise Failure::Invalid("damaged design: the pattern is not whole")
      }
      let places = self.pattern_places(f, p)
      // Each source with the copies it had.
      let blocks : Array[(Occurrence, Array[UInt64])] = []
      if components.is_empty() {
        let old : Map[UInt64, Array[UInt64]] = Map([])
        for id in previous {
          match at.get(id) {
            Some(k) => {
              let component = occurrences[k].component
              match old.get(component) {
                Some(list) => list.push(id)
                None => old[component] = [id]
              }
            }
            None => leftover.insert(id)
          }
        }
        let taken : Map[UInt64, Int32] = Map([])
        let once : Set[UInt64] = Set([])
        for source in sources {
          for id in all.get(source).unwrap_or([]) {
            if once.contains(id) {
              continue
            }
            once.insert(id)
            guard at.get(id) is Some(k) else { continue }
            let o = occurrences[k]
            let list = old.get(o.component).unwrap_or([])
            let from = taken.get(o.component).unwrap_or(0)
            let to = if from + places.length() < list.length() {
              from + places.length()
            } else {
              list.length()
            }
            taken[o.component] = to
            blocks.push((o, list[from:to].to_owned()))
          }
        }
        if blocks.length().to_int64() * places.length().to_int64() >
          MAX_INSTANCES.to_int64() {
          raise Failure::Invalid("too many pattern instances")
        }
        for component, list in old {
          for id in list[taken.get(component).unwrap_or(0):] {
            leftover.insert(id)
          }
        }
      } else {
        let seeds = numbers_in(f.fields, "seeds")
        let per = previous.length() / components.length()
        let left = []
        for c in 0..<components.length() {
          let block = previous[c * per:(c + 1) * per].to_owned()
          match document.pattern_seed_at(components, seeds, c) {
            Some(o) => {
              // It would move on by a spacing each time it is placed.
              if previous.contains(o.id) {
                raise Failure::Invalid(
                  "the placement it copied is gone, and `\{o.name}` is a copy of its own",
                )
              }
              left.push(components[c])
              blocks.push((o, block))
            }
            None =>
              for id in block {
                leftover.insert(id)
              }
          }
        }
        for id in previous[components.length() * per:] {
          leftover.insert(id)
        }
        if !left.is_empty() && left.length() < components.length() {
          self.components_left[f.id] = left
        }
      }
      for block in blocks {
        let (source, old) = block
        if !seen.contains(source.id) {
          seen.insert(source.id)
          full.push(source.id)
        }
        let places = document.places_in_parent(
          f.component,
          source.parent,
          places,
        )
        if old.length() < places.length() &&
          document.holds_itself(source.parent, source.component) {
          raise Failure::Invalid("a component can't contain itself")
        }
        for k, m in places {
          let transform = m.times(source.transform)
          let id = match old.get(k) {
            Some(id) if at.get(id) is Some(place) &&
              occurrences[place].component == source.component => {
              changed.push(
                (
                  place,
                  { ..source, id, name: occurrences[place].name, transform, },
                ),
              )
              id
            }
            kept => {
              if kept is Some(id) {
                leftover.insert(id)
              }
              if occurrences.length() + added.length() >= MAX_OCCURRENCES {
                raise Failure::Invalid("too many occurrences")
              }
              if !transform.is_placement() {
                raise Failure::Invalid(
                  "an occurrence's placement must be a rigid motion (no scaling or mirroring) within 1e9 mm",
                )
              }
              let id = next
              next += 1
              added.push({
                ..source,
                id,
                name: called.next(source.component),
                transform,
              })
              id
            }
          }
          made.push(id)
          if !seen.contains(id) {
            seen.insert(id)
            full.push(id)
          }
        }
        if old.length() > places.length() {
          for id in old[places.length():] {
            leftover.insert(id)
          }
        }
      }
    } catch {
      e => {
        next = first
        let e : Failure = e
        keep(
          "It may stand elsewhere: \{f.name} can't be placed: \{e.message()}",
        )
        continue
      }
    }
    for change in changed {
      occurrences[change.0] = change.1
    }
    occurrences.append(added)
    if !leftover.is_empty() {
      occurrences.retain(o => !leftover.contains(o.id))
    }
    self.placed_by[f.id] = made
    all[f.id] = full
  }
  for i, o in occurrences {
    if held.get(o.id) is Some(transform) && transform != o.transform {
      if marked && transform.moved_to(o.transform) {
        self.held_back.insert(o.id)
        self.unplaced[o.id] = "It may stand elsewhere: a joint or a rigid group holds it, and the joints are not solved."
      }
      occurrences[i] = { ..o, transform, }
    }
  }
}

///|
/// The occurrences that place nothing when only the first `marker` features count: the
/// copies of patterns after them and of suppressed ones, and those the design's active
/// configuration leaves out. What only they hold is not reached either.
fn Run::unplaced_at(self : Run, marker : Int32) -> Set[UInt64] {
  let out = Set([])
  for i, f in self.document.features {
    if f.kind == "pattern" && (i >= marker || f.suppressed) {
      for id in self.copies_of(f) {
        out.insert(id)
      }
    }
  }
  if self.document.root.get("configs") is Some(Object(configs)) {
    let left = numbers_in(configs, "suppressed_occurrences")
    for column in list_in(configs, "columns") {
      if column is Object({ "suppress_occurrence": id, .. }) &&
        whole(Some(id)) is Some(id) &&
        left.contains(id) {
        out.insert(id)
      }
    }
  }
  out
}

///|
/// The occurrences that aren't placed when only the first `marker` features count
/// (`inactive_pattern_occurrences`): with those a configuration leaves out, those that only
/// they hold.
fn Run::inactive_at(self : Run, marker : Int32) -> Set[UInt64] {
  let out = self.unplaced_at(marker)
  let configs = object_in(self.document.root.get("configs"))
  if list_in(configs, "suppressed_occurrences").is_empty() {
    return out
  }
  let reached : Set[UInt64] = Set([])
  let pending = [0UL]
  while pending.pop() is Some(parent) {
    if reached.contains(parent) {
      continue
    }
    reached.insert(parent)
    for o in self.document.occurrences {
      if o.parent == parent && !out.contains(o.id) {
        pending.push(o.component)
      }
    }
  }
  for o in self.document.occurrences {
    if !reached.contains(o.parent) {
      out.insert(o.id)
    }
  }
  out
}
