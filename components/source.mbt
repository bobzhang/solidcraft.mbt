// What a link reads of the design it links to: its components, their placements and its joints.
// Ported from `SourceTree` of `crates/engine/src/cmd/component_link_tree.rs`.

///|
/// The components and placements of a linked design. Without components there is nothing to keep.
priv struct Source {
  components : Array[Map[String, Json]]
  occurrences : Array[Map[String, Json]]
  /// Components with a suppressed feature.
  suppressing : Array[UInt64]
  /// For each body of the link's feature its component there, and from where the feature has it
  /// into that component.
  bodies : Array[(UInt64, @joints.Mat)]
  mut joints : @joints.Carried?
  poses : Array[@joints.PlacedPose]
  /// Placements the design shows hidden, by their paths.
  hidden : Array[Array[UInt64]]
}

///|
/// The most components and occurrences of a linked design that a link keeps.
const MAX_KEPT_COMPONENTS = 5000

///|
const MAX_KEPT_OCCURRENCES = 20000

///|
/// The longest name a link takes, in bytes.
const MAX_KEPT_NAME = 512

///|
fn Source::none() -> Source {
  {
    components: [],
    occurrences: [],
    suppressing: [],
    bodies: [],
    joints: None,
    poses: [],
    hidden: [],
  }
}

///|
fn Source::is_empty(self : Source) -> Bool {
  self.components.is_empty()
}

///|
fn Source::carried(self : Source) -> Array[@joints.Joint] {
  match self.joints {
    Some(carried) => carried.joints
    None => []
  }
}

///|
fn ids(value : Json?) -> Array[UInt64] {
  if value is Some(Array(items)) {
    items.filter_map(id => whole(Some(id)))
  } else {
    []
  }
}

///|
/// The components the design places, found from the design down, and their placements in the
/// design's order.
fn Source::of(tree : Tree) -> Source raise @timeline.Refused {
  let inside : Map[UInt64, Array[Map[String, Json]]] = Map([])
  for o in tree.occurrences() {
    inside.get_or_init(id_at(o, "parent"), () => []).push(o)
  }
  let by_id : Map[UInt64, Map[String, Json]] = Map([])
  for c in tree.components() {
    by_id[id_at(c, "id")] = c
  }
  let source = Source::none()
  let components = Set([])
  let occurrences = Set([])
  let queue = [0UL]
  for i = 0; i < queue.length(); i = i + 1 {
    for o in inside.get(queue[i]).unwrap_or([]) {
      let id = id_at(o, "component")
      guard id != 0 && by_id.get(id) is Some(c) else { continue }
      // An id used twice stands for one placement.
      if occurrences.contains(id_at(o, "id")) {
        continue
      }
      occurrences.insert(id_at(o, "id"))
      if !components.contains(id) {
        components.insert(id)
        source.components.push(c)
        queue.push(id)
      }
    }
  }
  let listed = Set([])
  for o in tree.occurrences() {
    let id = id_at(o, "id")
    if occurrences.contains(id) && !listed.contains(id) {
      listed.insert(id)
      source.occurrences.push(o)
    }
  }
  let suppressing = Set([])
  for f in tree.features() {
    let id = id_at(f, "component")
    if f.get("suppressed") is Some(True) && components.contains(id) {
      suppressing.insert(id)
    }
  }
  if tree.root.get("links") is Some(Object(links)) {
    for _, link in links {
      if link is Object({ "tree": Object({ "suppressing": of, .. }), .. }) {
        for id in ids(Some(of)) {
          if components.contains(id) {
            suppressing.insert(id)
          }
        }
      }
    }
  }
  source.suppressing.append(sorted(suppressing))
  let (_, poses) = @joints.read_linked(tree.root) catch {
    e => refuse(e.message())
  }
  for p in poses {
    if occurrences.contains(p.occurrence) &&
      occurrences.contains(p.inner) &&
      p.through.all(id => occurrences.contains(id)) {
      source.poses.push(p)
    }
  }
  if tree.root.get("visibility") is Some(Object(shown)) &&
    shown.get("hidden_occurrences") is Some(Array(paths)) {
    for path in paths {
      let path = ids(Some(path))
      if !path.is_empty() && path.all(id => occurrences.contains(id)) {
        source.hidden.push(path)
      }
    }
  }
  source
}

///|
fn sorted(ids : Set[UInt64]) -> Array[UInt64] {
  let out = ids.to_array()
  out.sort()
  out
}

///|
/// Take the design's joints over, for a link with a flexible occurrence.
fn Source::with_joints(
  self : Source,
  model : @build.Model,
) -> Unit raise @timeline.Refused {
  let placed = Set::from_iter(self.occurrences.iter().map(o => id_at(o, "id")))
  self.joints = Some(model.joint_setting().carried(model.joints(), placed)) catch {
    e => refuse(e.message())
  }
}

///|
/// Whether the design's components place each other in a ring.
fn Source::rings(self : Source) -> Bool {
  let inside : Map[UInt64, Array[UInt64]] = Map([])
  for o in self.occurrences {
    inside.get_or_init(id_at(o, "parent"), () => []).push(id_at(o, "component"))
  }
  let done = Set([])
  let open = Set([0UL])
  let stack = [(0UL, 0)]
  while stack.pop() is Some((component, at)) {
    guard inside.get(component).unwrap_or([]).get(at) is Some(next) else {
      open.remove(component)
      done.insert(component)
      continue
    }
    stack.push((component, at + 1))
    if open.contains(next) {
      return true
    }
    if !done.contains(next) {
      open.insert(next)
      stack.push((next, 0))
    }
  }
  false
}

///|
fn Source::too_large(self : Source) -> Bool {
  self.components.length() > MAX_KEPT_COMPONENTS ||
  self.occurrences.length() > MAX_KEPT_OCCURRENCES
}

///|
/// Refuses a design that no link can keep as a subassembly.
fn Source::admit(self : Source, top : String) -> Unit raise @timeline.Refused {
  if self.too_large() {
    refuse(
      "\{top}: the linked design has more components than a link keeps (\{MAX_KEPT_COMPONENTS} components, \{MAX_KEPT_OCCURRENCES} occurrences): link it with `structure: false`",
    )
  }
  let long = (name : String) => @utf8.encode(name).length() > MAX_KEPT_NAME
  if self.components.iter().any(c => long(text_at(c, "name"))) ||
    self.carried().iter().any(j => long(j.name)) {
    refuse(
      "\{top}: a component or a joint of the linked design has a name longer than \{MAX_KEPT_NAME} bytes",
    )
  }
  if self.rings() {
    refuse("\{top}: a component of the linked design contains itself")
  }
  for o in self.occurrences {
    if !place_of(o).is_placement() {
      refuse(
        "\{top}: an occurrence in the linked design is not placed by a rigid motion within 1e9 mm",
      )
    }
  }
}
