// The components, placements and joints a link keeps of the design it links to, made and made to
// follow that design. Ported from `sync_doc_inner` of
// `crates/engine/src/cmd/component_link_tree.rs`.

///|
/// How a link is to keep its design.
priv struct Keep {
  /// The design's components are components inside the linked one.
  structure : Bool
  /// Whether `occurrence`, or every occurrence, is to be flexible; `None`: as it is.
  flexible : Bool?
  occurrence : UInt64?
}

///|
/// What a link keeps now.
priv struct Kept {
  components : Int32
  /// The joints each flexible occurrence has.
  joints : Int32
}

///|
/// The record of a link, `None` for a component that has none.
fn Tree::link(self : Tree, component : UInt64) -> Map[String, Json]? {
  guard self.root.get("links") is Some(Object(links)) &&
    links.get(component.to_string()) is Some(Object(link)) else {
    return None
  }
  Some(link)
}

///|
/// What the link's record says of its design's items: their ids there and here.
fn pairs(fields : Map[String, Json], name : String) -> Map[UInt64, UInt64] {
  let out = Map([])
  if fields.get(name) is Some(Object(map)) {
    for there, here in map {
      if number(there) is Some(there) && whole(Some(here)) is Some(here) {
        out[there] = here
      }
    }
  }
  out
}

///|
fn pairs_json(map : Map[UInt64, UInt64]) -> Json {
  let ids = map.keys().collect()
  ids.sort()
  Json::object(
    Map::from_iter(ids.iter().map(id => (id.to_string(), id_json(map[id])))),
  )
}

///|
fn ids_json(ids : Array[UInt64]) -> Json {
  Json::array(ids.map(id_json))
}

///|
/// The joints each flexible occurrence of the link has, by their ids in its design.
fn flexible_of(tree : Map[String, Json]) -> Map[UInt64, Map[UInt64, UInt64]] {
  let out = Map([])
  if tree.get("flexible") is Some(Object(all)) {
    for o, joints in all {
      if number(o) is Some(id) && joints is Object(_) {
        out[id] = pairs(all, o)
      }
    }
  }
  out
}

///|
/// The record of what the link keeps, empty when it keeps nothing.
fn Tree::kept(self : Tree, top : UInt64) -> Map[String, Json] {
  if self.link(top) is Some({ "tree": Object(tree), .. }) {
    tree
  } else {
    Map([])
  }
}

///|
/// The occurrences of component `top` that are flexible once `self` is done, in the order of
/// their ids.
fn Keep::flexible_in(self : Keep, tree : Tree, top : UInt64) -> Array[UInt64] {
  if !self.structure {
    return []
  }
  let all = tree
    .occurrences()
    .filter(o => id_at(o, "component") == top)
    .map(o => id_at(o, "id"))
  let now = flexible_of(tree.kept(top))
  let out = Set([])
  for o in all {
    let on = match self {
      { flexible: Some(on), occurrence: None, .. } => on
      { flexible: Some(on), occurrence: Some(one), .. } if one == o => on
      _ => now.contains(o)
    }
    if on {
      out.insert(o)
    }
  }
  sorted(out)
}

///|
/// Names for things made one after the other: `next` tells a free one.
priv struct Names {
  taken : Set[String]
  next : Map[String, Int32]
}

///|
/// A name for one more occurrence of the component named `component`, that has `placed` already.
fn Names::occurrence(
  self : Names,
  component : String,
  placed : Int32,
) -> String {
  let mut k = Int32::max(self.next.get(component).unwrap_or(1), placed + 1)
  for _ in 0..<=self.taken.length() {
    let name = "\{component}:\{k}"
    k += 1
    if !self.taken.contains(name) {
      self.taken.insert(name)
      self.next[component] = k
      return name
    }
  }
  "\{component}:\{k}"
}

///|
/// A name for a joint carried for the occurrence `top`: its own where that is free.
fn Names::joint(self : Names, top : String, name : String) -> String {
  if !self.taken.contains(name) {
    self.taken.insert(name)
    return name
  }
  let base = "\{top}: \{name}"
  if !self.taken.contains(base) {
    self.taken.insert(base)
    return base
  }
  let mut k = self.next.get(base).unwrap_or(2)
  for _ in 0..<=self.taken.length() {
    let name = "\{base} (\{k})"
    k += 1
    if !self.taken.contains(name) {
      self.taken.insert(name)
      self.next[base] = k
      return name
    }
  }
  base
}

///|
/// Another name for a component the link keeps; placements still named after it follow.
fn Tree::rename_kept(self : Tree, c : Map[String, Json], name : String) -> Unit {
  let old = text_at(c, "name")
  c["name"] = Json::string(name)
  let taken = Set::from_iter(
    self.occurrences().iter().map(o => text_at(o, "name")),
  )
  let mut free = 1
  for o in self.occurrences() {
    if id_at(o, "component") != id_at(c, "id") {
      continue
    }
    let was = text_at(o, "name")
    guard was.strip_prefix("\{old}:") is Some(k) &&
      !k.is_empty() &&
      k.iter().all(c => c is ('0'..<='9')) else {
      continue
    }
    let mut new = "\{name}:\{k}"
    while taken.contains(new) {
      new = "\{name}:\{free}"
      free += 1
    }
    taken.remove(was)
    taken.insert(new)
    o["name"] = Json::string(new)
  }
}

///|
/// Refuses what the design has no room for, or what would take work done here with it.
fn Tree::fits(
  self : Tree,
  top : UInt64,
  source : Source,
  keep : Keep,
) -> Unit raise @timeline.Refused {
  let name = self.name(top)
  source.admit(name)
  let kept = self.kept(top)
  let joints = self.joint_list()
  let carried = source.carried().length()
  let flexible = if carried == 0 {
    0
  } else {
    keep.flexible_in(self, top).length()
  }
  let own = Set([])
  for _, of in flexible_of(kept) {
    for _, id in of {
      own.insert(id)
    }
  }
  let others = joints.filter(j => !own.contains(id_at(j, "id"))).length()
  if others + flexible * carried > MAX_JOINTS {
    refuse(
      "\{name}: \{flexible} flexible occurrences with the \{carried} joints of the linked design each are more joints than a design holds (\{MAX_JOINTS}): make fewer occurrences flexible",
    )
  }
  let still = Set::from_iter(source.components.iter().map(c => id_at(c, "id")))
  let lost = Set([])
  let had = pairs(kept, "components")
  for there, here in had {
    if !still.contains(there) {
      for id in self.tree_of(here) {
        lost.insert(id)
      }
    }
  }
  if !lost.is_empty() {
    let made = self
      .features()
      .filter(f => lost.contains(id_at(f, "component")))
      .map(f => "`\{text_at(f, "name")}`")
    if !made.is_empty() {
      let more = if made.length() > 3 { " and more" } else { "" }
      let named = made[:Int32::min(made.length(), 3)].to_owned().join(", ")
      refuse(
        "\{name}: the linked design no longer has a component that holds features made in this design (\{named}\{more}): move or delete them, then update again",
      )
    }
    for f in self.features() {
      if text_at(f, "type") == "body_transfer" &&
        (lost.contains(id_at(f, "from")) || lost.contains(id_at(f, "to"))) {
        refuse(
          "\{name}: the linked design no longer has a component that `\{text_at(f, "name")}` moved a body out of or into: delete that step from the timeline, then update again",
        )
      }
    }
  }
  let more = (now : Int32, had : Int32) => Int32::max(now - had, 0)
  if self.components().length() + more(source.components.length(), had.length()) >
    10000 ||
    self.occurrences().length() +
    more(source.occurrences.length(), pairs(kept, "occurrences").length()) >
    100000 {
    refuse(
      "\{name}: this design has no room for the linked design's components (10000 components, 100000 occurrences)",
    )
  }
}

///|
/// The most joints in a design.
const MAX_JOINTS = 10000

///|
fn Tree::joint_list(self : Tree) -> Array[Map[String, Json]] {
  if self.root.get("assembly") is Some(Object(assembly)) {
    objects(assembly, "joints")
  } else {
    []
  }
}

///|
/// Make the components, placements and joints that the link of `top` keeps those of `source`,
/// whose bodies its feature builds under `names`. What the design still has keeps its ids here,
/// so that what refers to it stays.
fn Tree::follow(
  self : Tree,
  top : UInt64,
  names : Array[String],
  source : Source,
  keep : Keep,
  said : Array[String],
) -> Kept raise @timeline.Refused {
  self.fits(top, source, keep)
  let top_name = self.name(top)
  let kept = self.kept(top)
  let flexible = if source.carried().is_empty() {
    []
  } else {
    keep.flexible_in(self, top)
  }
  let had_joints = flexible_of(kept)
  let recorded = Set([])
  for _, of in had_joints {
    for _, id in of {
      recorded.insert(id)
    }
  }
  // The record is trusted only where it still is what the link made.
  let had = pairs(kept, "components")
  let was = Set([])
  for _, id in had {
    if id != top &&
      self.link(id) is None &&
      self.component(id) is Some(_) &&
      self.within(id, top) {
      was.insert(id)
    }
  }
  let had_places = pairs(kept, "occurrences")
  let was_placed = Set([])
  for _, id in had_places {
    if self.occurrence(id) is Some(o) &&
      was.contains(id_at(o, "component")) &&
      (id_at(o, "parent") == top || was.contains(id_at(o, "parent"))) {
      was_placed.insert(id)
    }
  }
  // The components: the ones kept, and new ones.
  let components : Map[UInt64, UInt64] = Map([])
  let taken = Set([])
  for c in source.components {
    let there = id_at(c, "id")
    let id = match had.get(there) {
      Some(id) if was.contains(id) && !taken.contains(id) => id
      _ => self.add_component(Some(text_at(c, "name")), top)
    }
    taken.insert(id)
    components[there] = id
  }
  for c in source.components {
    let id = components[id_at(c, "id")]
    guard self.component(id) is Some(here) else { continue }
    let name = text_at(c, "name").trim().to_owned()
    if name != "" && text_at(here, "name") != name {
      self.rename_kept(here, name)
    }
    for field in ["metadata", "properties"] {
      match c.get(field) {
        Some(value) => here[field] = value
        None => here.remove(field)
      }
    }
    let parent = components.get(id_at(c, "parent")).unwrap_or(top)
    here["parent"] = id_json(if parent == id { top } else { parent })
  }
  for _, id in components {
    if !self.within(id, top) && self.component(id) is Some(here) {
      here["parent"] = id_json(top)
    }
  }
  // The placements, each where the design has it.
  let occurrences : Map[UInt64, UInt64] = Map([])
  let placed = Set([])
  let shifted = Set([])
  let before = self.ways()
  let given : Names = {
    taken: Set::from_iter(
      self.occurrences().iter().map(o => text_at(o, "name")),
    ),
    next: Map([]),
  }
  let counts : Map[UInt64, Int32] = Map([])
  let by_id : Map[UInt64, Map[String, Json]] = Map([])
  for o in self.occurrences() {
    let component = id_at(o, "component")
    counts[component] = counts.get(component).unwrap_or(0) + 1
    if !by_id.contains(id_at(o, "id")) {
      by_id[id_at(o, "id")] = o
    }
  }
  for o in source.occurrences {
    let there = id_at(o, "id")
    let parent = match id_at(o, "parent") {
      0 => Some(top)
      parent => components.get(parent)
    }
    guard parent is Some(parent) &&
      components.get(id_at(o, "component")) is Some(component) else {
      continue
    }
    let place = matrix_json(place_of(o))
    let bom = (here : Map[String, Json]) => {
      match o.get("bom_type") {
        Some(value) => here["bom_type"] = value
        None => here.remove("bom_type")
      }
    }
    let here = match had_places.get(there) {
      Some(id) if was_placed.contains(id) && !placed.contains(id) =>
        by_id.get(id).filter(here => id_at(here, "component") == component)
      _ => None
    }
    let id = match here {
      Some(here) => {
        let id = id_at(here, "id")
        if id_at(here, "parent") != parent {
          here["parent"] = id_json(parent)
          shifted.insert(id)
        }
        here["transform"] = place
        // Grounded, it would hold the whole subassembly to the world.
        here["grounded"] = false
        bom(here)
        id
      }
      None => {
        let id = self.take_id()
        let count = counts.get(component).unwrap_or(0)
        counts[component] = count + 1
        let here : Map[String, Json] = {
          "id": id_json(id),
          "component": id_json(component),
          "parent": id_json(parent),
          "name": Json::string(given.occurrence(self.name(component), count)),
          "transform": place,
          "grounded": false,
        }
        bom(here)
        list_of(self.root, "occurrences").push(Json::object(here))
        by_id[id] = here
        id
      }
    }
    placed.insert(id)
    occurrences[there] = id
  }
  if !shifted.is_empty() {
    self.reroute(top, before, placed, shifted)
  }
  // What the design no longer has goes, with what referred to it.
  let lost = Set([])
  for id in was {
    if !taken.contains(id) {
      for inner in self.tree_of(id) {
        lost.insert(inner)
      }
    }
  }
  let gone = Set([])
  for id in was_placed {
    if !placed.contains(id) {
      gone.insert(id)
    }
  }
  if !lost.is_empty() || !gone.is_empty() {
    let own = self.joint_list().filter(j => !recorded.contains(id_at(j, "id")))
    @design.remove_occurrences(self.root, gone) |> ignore
    if !lost.is_empty() {
      self.remove_components(lost, lost)
    }
    let after = Set::from_iter(
      self.joint_list().iter().map(j => id_at(j, "id")),
    )
    for j in own {
      if !after.contains(id_at(j, "id")) {
        said.push(
          "joint \{text_at(j, "name")} went with the component it was on, which \{top_name}'s linked design no longer has",
        )
      }
    }
  }
  self.assign(names, source, components)
  let (joints, fixed, nested) = self.follow_joints(
    top, source, flexible, had_joints, recorded, occurrences, said,
  )
  self.follow_poses(top, source, joints, fixed, nested, occurrences, shifted)
  // The record of what stands for what.
  if self.link(top) is Some(link) {
    if keep.structure {
      let tree : Map[String, Json] = Map([])
      if !components.is_empty() {
        tree["components"] = pairs_json(components)
        tree["suppressing"] = ids_json(source.suppressing)
      }
      if !occurrences.is_empty() {
        tree["occurrences"] = pairs_json(occurrences)
      }
      if !joints.is_empty() {
        tree["flexible"] = Json::object(
          Map::from_iter(
            flexible.iter().map(o => (o.to_string(), pairs_json(joints[o]))),
          ),
        )
      }
      if !fixed.is_empty() {
        tree["fixed"] = ids_json(sorted(fixed))
      }
      if !nested.is_empty() {
        tree["nested"] = ids_json(sorted(nested))
      }
      link["tree"] = Json::object(tree)
    } else {
      link.remove("tree")
    }
  }
  let mut most = 0
  for _, of in joints {
    most = Int32::max(most, of.length())
  }
  { components: components.length(), joints: most, }
}

///|
/// Which placement is in which component, at one moment.
priv struct Ways {
  /// The component and the parent of each placement.
  at : Map[UInt64, (UInt64, UInt64)]
  /// The first placement of each component.
  first : Map[UInt64, UInt64]
  /// The components that keep a linked design's placements.
  structured : Set[UInt64]
}

///|
fn Tree::ways(self : Tree, only? : Set[UInt64]) -> Ways {
  let at = Map([])
  let first = Map([])
  for o in self.occurrences() {
    let id = id_at(o, "id")
    if only is Some(only) && !only.contains(id) {
      continue
    }
    let component = id_at(o, "component")
    if !at.contains(id) {
      at[id] = (component, id_at(o, "parent"))
    }
    if !first.contains(component) {
      first[component] = id
    }
  }
  let structured = Set([])
  if self.root.get("links") is Some(Object(links)) {
    for id, link in links {
      if number(id) is Some(id) &&
        link
        is Object({ "tree": Object({ "occurrences": Object(all), .. }), .. }) &&
        !all.is_empty() {
        structured.insert(id)
      }
    }
  }
  { at, first, structured, }
}

///|
/// A side that names a placement inside a linked subassembly alone, as the placement of that and
/// the way down; `None` for any other.
fn Ways::through(
  self : Ways,
  occurrence : UInt64,
  inside : Array[UInt64],
) -> (UInt64, Array[UInt64])? {
  let chain = []
  let mut cur = occurrence
  for _ in 0..<=MAX_DEPTH {
    guard self.at.get(cur) is Some((component, parent)) else { break }
    chain.push((cur, component))
    guard parent != 0 && self.first.get(parent) is Some(above) else { break }
    cur = above
  }
  chain.rev_in_place()
  guard chain.search_by(p => self.structured.contains(p.1)) is Some(i) else {
    return None
  }
  let below = chain[i + 1:].iter().map(p => p.0).to_array()
  if below.is_empty() || below.length() + inside.length() > MAX_DEPTH {
    None
  } else {
    Some((chain[i].0, [..below, ..inside]))
  }
}

///|
/// The way from component `top` down to placement `inner`: through the placements in `named`
/// where they still lead there, else through the first one of each component on the way.
fn Ways::down(
  self : Ways,
  top : UInt64,
  named : Array[UInt64],
  inner : UInt64,
) -> Array[UInt64]? {
  let way = []
  let mut cur = inner
  for _ in 0..<=MAX_DEPTH {
    guard self.at.get(cur) is Some((_, parent)) else { return None }
    way.push(cur)
    if parent == top {
      way.rev_in_place()
      return Some(way)
    }
    let through = named
      .iter()
      .find_first(id => {
        self.at.get(id) is Some((component, _)) && component == parent
      })
    match through {
      Some(id) => cur = id
      None => {
        guard parent != 0 && self.first.get(parent) is Some(id) else {
          return None
        }
        cur = id
      }
    }
  }
  None
}

///|
/// The sides here that reach a part through a placement the linked design has moved are given
/// the way there is now, so that each joint stays on the part it was made to. `before` is how
/// the placements were, `placed` are the ones the design still has.
fn Tree::reroute(
  self : Tree,
  top : UInt64,
  before : Ways,
  placed : Set[UInt64],
  moved : Set[UInt64],
) -> Unit {
  let now = self.ways(only=placed)
  let of_top = Set([])
  for o in self.occurrences() {
    if id_at(o, "component") == top {
      of_top.insert(id_at(o, "id"))
    }
  }
  let ids = (value : Json?) => {
    if value is Some(Array(items)) {
      items.filter_map(id => whole(Some(id)))
    } else {
      []
    }
  }
  let again = (path : Array[UInt64], on_top : Bool) => {
    let mut last = -1
    for i, id in path {
      if moved.contains(id) {
        last = i
      }
    }
    if last < 0 {
      return path
    }
    let mut from = if on_top { 0 } else { -1 }
    if !on_top {
      for i in 0..<last {
        if of_top.contains(path[i]) {
          from = i + 1
        }
      }
    }
    if from < 0 {
      return path
    }
    guard now.down(top, path[from:last].to_owned(), path[last]) is Some(way) else {
      return path
    }
    let out = [..path[:from].to_owned(), ..way, ..path[last + 1:].to_owned()]
    if out.length() <= MAX_DEPTH {
      out
    } else {
      path
    }
  }
  fn datums(value : Json) -> Unit {
    match value {
      Object(fields) =>
        for name, inner in fields {
          if name == "datum" && inner is Object(datum) {
            if datum.get("path") is Some(path) {
              datum["path"] = ids_json(again(ids(Some(path)), false))
            }
          } else {
            datums(inner)
          }
        }
      Array(items) => items.each(datums)
      _ => ()
    }
  }

  fn sides(value : Json) -> Unit {
    match value {
      Object(side) if side.contains("occurrence") && side.contains("snap") => {
        let inside = ids(side.get("inside"))
        let mut occurrence = id_at(side, "occurrence")
        let mut way = inside
        if !of_top.contains(occurrence) &&
          inside.any(id => moved.contains(id)) &&
          before.through(occurrence, inside) is Some((above, down)) {
          occurrence = above
          way = down
        }
        way = again(way, of_top.contains(occurrence))
        if way != inside {
          side["occurrence"] = id_json(occurrence)
          side["inside"] = ids_json(way)
        }
        datums(side["snap"])
      }
      Object(fields) => fields.each((_, inner) => sides(inner))
      Array(items) => items.each(sides)
      _ => ()
    }
  }

  if self.root.get("assembly") is Some(Object(assembly)) {
    for list in ["joints", "origins", "links"] {
      if assembly.get(list) is Some(items) {
        sides(items)
      }
    }
  }
}

///|
/// Each body of the link belongs to the component that stands for its own in the design, and
/// stands there where it stood in that.
fn Tree::assign(
  self : Tree,
  names : Array[String],
  source : Source,
  components : Map[UInt64, UInt64],
) -> Unit {
  let map = (name : String) => {
    if self.root.get(name) is Some(Object(map)) {
      map
    } else {
      Map([])
    }
  }
  let of = map("body_components")
  let offsets = map("body_offsets")
  for name in names {
    of.remove(name)
    offsets.remove(name)
  }
  for i, body in source.bodies {
    guard names.get(i) is Some(name) &&
      components.get(body.0) is Some(component) else {
      continue
    }
    of[name] = id_json(component)
    if body.1 != @joints.Mat::identity() {
      offsets[name] = matrix_json(body.1)
    }
  }
  for
    name, map in (
      { "body_components": of, "body_offsets": offsets } :
      Map[String, Map[String, Json]]) {
    if map.is_empty() {
      self.root.remove(name)
    } else {
      self.root[name] = Json::object(map)
    }
  }
}
