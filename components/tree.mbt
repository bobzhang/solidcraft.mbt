// The components of a design and their placements, as records of its file. Ported from
// `add_component` and `resolve_component` of `crates/doc/src/document.rs`, `add_occurrence` and
// `placements` of `crates/doc/src/assembly.rs`, `crates/doc/src/component_color.rs` and
// `crates/doc/src/component_removal.rs`.

///|
/// A design's file as JSON, with what its components need of it.
priv struct Tree {
  root : Map[String, Json]
}

///|
const MAX_DEPTH = 64

///|
fn[T] refuse(why : String) -> T raise @timeline.Refused {
  raise @timeline.Refused(why)
}

///|
fn whole(value : Json?) -> UInt64? {
  if value is Some(Number(n, ..)) && n >= 0 && n < 9007199254740992 {
    let id = n.to_uint64()
    if id.to_double() == n {
      return Some(id)
    }
  }
  None
}

///|
/// The id that is all of `text`.
fn number(text : String) -> UInt64? {
  if text.is_empty() ||
    text.length() > 15 ||
    !text.iter().all(c => c is ('0'..<='9')) {
    return None
  }
  Some(
    text
    .iter()
    .fold(init=0UL, (n, c) => n * 10 + (c.to_int() - '0').to_uint64()),
  )
}

///|
fn id_json(id : UInt64) -> Json {
  Json::number(id.to_double())
}

///|
/// The objects of the list `name`; what is something else is left where it is.
fn objects(
  fields : Map[String, Json],
  name : String,
) -> Array[Map[String, Json]] {
  if fields.get(name) is Some(Array(items)) {
    items
    .iter()
    .filter_map(item => if item is Object(item) { Some(item) } else { None })
    .collect()
  } else {
    []
  }
}

///|
fn id_at(fields : Map[String, Json], name : String) -> UInt64 {
  whole(fields.get(name)).unwrap_or(0)
}

///|
fn text_at(fields : Map[String, Json], name : String) -> String {
  if fields.get(name) is Some(String(text)) {
    text
  } else {
    ""
  }
}

///|
/// The list `name`, made when it isn't there.
fn list_of(fields : Map[String, Json], name : String) -> Array[Json] {
  if fields.get(name) is Some(Array(items)) {
    items
  } else {
    let items = []
    fields[name] = Json::array(items)
    items
  }
}

///|
/// Keep the items of the list `name` that `keep` takes; a list left empty goes.
fn keep_items(
  fields : Map[String, Json],
  name : String,
  keep : (Json) -> Bool,
) -> Unit {
  guard fields.get(name) is Some(Array(items)) else { return }
  let kept = items.filter(keep)
  if kept.length() == items.length() {
    return
  }
  if kept.is_empty() {
    fields.remove(name)
  } else {
    fields[name] = Json::array(kept)
  }
}

///|
fn Tree::components(self : Tree) -> Array[Map[String, Json]] {
  objects(self.root, "components")
}

///|
fn Tree::occurrences(self : Tree) -> Array[Map[String, Json]] {
  objects(self.root, "occurrences")
}

///|
fn Tree::features(self : Tree) -> Array[Map[String, Json]] {
  objects(self.root, "features")
}

///|
fn Tree::component(self : Tree, id : UInt64) -> Map[String, Json]? {
  self.components().iter().find_first(c => id_at(c, "id") == id)
}

///|
fn Tree::occurrence(self : Tree, id : UInt64) -> Map[String, Json]? {
  self.occurrences().iter().find_first(o => id_at(o, "id") == id)
}

///|
/// The design itself is component 0.
fn Tree::need_component(
  self : Tree,
  id : UInt64,
) -> Unit raise @timeline.Refused {
  if id != 0 && self.component(id) is None {
    refuse("no component `\{id}`")
  }
}

///|
fn Tree::need_occurrence(
  self : Tree,
  id : UInt64,
) -> Map[String, Json] raise @timeline.Refused {
  guard self.occurrence(id) is Some(o) else { refuse("no occurrence `\{id}`") }
  o
}

///|
fn Tree::name(self : Tree, id : UInt64) -> String {
  if id == 0 {
    text_at(self.root, "name")
  } else {
    self.component(id).map_or("", c => text_at(c, "name"))
  }
}

///|
/// An id that nothing has yet: they are never used again, so the file counts them.
fn Tree::take_id(self : Tree) -> UInt64 raise @timeline.Refused {
  let mut id = UInt64::max(id_at(self.root, "next_id"), 1)
  for list in ["features", "components", "occurrences"] {
    for item in objects(self.root, list) {
      id = UInt64::max(id, id_at(item, "id") + 1)
    }
  }
  if id >= 9007199254740991 {
    refuse("too many items in the design")
  }
  self.root["next_id"] = id_json(id + 1)
  id
}

///|
fn matrix(fields : Map[String, Json], name : String) -> @joints.Mat? {
  guard fields.get(name) is Some(Array(columns)) else { return None }
  let out = []
  for column in columns {
    guard column is Array(cells) else { return None }
    let numbers = []
    for cell in cells {
      guard cell is Number(n, ..) else { return None }
      numbers.push(n)
    }
    out.push(numbers)
  }
  @joints.Mat::from_columns(out)
}

///|
fn matrix_json(m : @joints.Mat) -> Json {
  Json::array(m.columns().map(c => Json::array(c.map(v => Json::number(v)))))
}

///|
/// Where the occurrence stands in its parent.
fn place_of(o : Map[String, Json]) -> @joints.Mat raise @timeline.Refused {
  if !o.contains("transform") {
    return @joints.Mat::identity()
  }
  guard matrix(o, "transform") is Some(m) else {
    refuse("the placement of `\{text_at(o, "name")}` is damaged")
  }
  m
}

///|
/// Every place `component` is shown at: the occurrences that lead to it and where it stands. At
/// most `limit` of them.
fn Tree::places(
  self : Tree,
  component : UInt64,
  limit : Int32,
) -> Array[(Array[UInt64], @joints.Mat)] raise @timeline.Refused {
  if component == 0 {
    return [([], @joints.Mat::identity())]
  }
  let holders : Map[UInt64, Array[Map[String, Json]]] = Map([])
  for o in self.occurrences() {
    holders.get_or_init(id_at(o, "component"), () => []).push(o)
  }
  let out = []
  let mut work = 0
  // Upwards from the component: each step in front of the steps so far.
  let todo = [(component, [], @joints.Mat::identity())]
  while todo.pop() is Some((at, path, place)) {
    if at == 0 {
      out.push((path, place))
      if out.length() >= limit {
        break
      }
      continue
    }
    work += 1
    if path.length() >= MAX_DEPTH || work > 100000 {
      refuse("transfer assembly exceeds 64 levels or 100000 placements")
    }
    let up = holders.get(at).unwrap_or([])
    for i = up.length() - 1; i >= 0; i = i - 1 {
      let o = up[i]
      todo.push(
        (id_at(o, "parent"), [id_at(o, "id"), ..path], place_of(o).times(place)),
      )
    }
  }
  out
}

///|
/// The occurrences that lead to the first place of `component`.
fn Tree::first_path(self : Tree, component : UInt64) -> Array[UInt64] {
  let path = []
  let mut at = component
  while at != 0 && path.length() < 1000 {
    guard self.occurrences().iter().find_first(o => id_at(o, "component") == at)
      is Some(o) else {
      break
    }
    path.push(id_at(o, "id"))
    at = id_at(o, "parent")
  }
  path.rev()
}

///|
/// Where the path of occurrences leads: the component and its place in the world.
fn Tree::along(
  self : Tree,
  path : ArrayView[UInt64],
) -> (UInt64, @joints.Mat)? raise @timeline.Refused {
  let mut at = 0UL
  let mut place = @joints.Mat::identity()
  if path.length() > MAX_DEPTH {
    return None
  }
  for id in path {
    guard self.occurrence(id) is Some(o) && id_at(o, "parent") == at else {
      return None
    }
    place = place.times(place_of(o))
    at = id_at(o, "component")
  }
  Some((at, place))
}

///|
/// Whether `inner` is `outer`, or was made in it at any depth.
fn Tree::within(self : Tree, inner : UInt64, outer : UInt64) -> Bool {
  let mut at = inner
  for _ in 0..<1000 {
    if at == outer {
      return true
    }
    guard at != 0 && self.component(at) is Some(c) else { return false }
    at = id_at(c, "parent")
  }
  false
}

///|
/// Whether a placement of `component` in `parent` would hold itself: placements can be apart from
/// where their component was made, so both are followed.
fn Tree::inside(self : Tree, parent : UInt64, component : UInt64) -> Bool {
  if self.within(parent, component) {
    return true
  }
  let seen = Set([component])
  let todo = [component]
  let occurrences = self.occurrences()
  while todo.pop() is Some(at) {
    if at == parent {
      return true
    }
    for o in occurrences {
      let held = id_at(o, "component")
      if id_at(o, "parent") == at && !seen.contains(held) {
        seen.insert(held)
        todo.push(held)
      }
    }
  }
  false
}

///|
/// The linked design that keeps `id` among its `list`, "components" or "occurrences".
fn Tree::keeper(self : Tree, list : String, id : UInt64) -> UInt64? {
  guard self.root.get("links") is Some(Object(links)) else { return None }
  for top, link in links {
    if link is Object({ "tree": Object(tree), .. }) &&
      tree.get(list) is Some(Object(kept)) &&
      kept.values().any(k => whole(Some(k)) == Some(id)) {
      return number(top)
    }
  }
  None
}

///|
fn Tree::free_component(
  self : Tree,
  id : UInt64,
) -> Unit raise @timeline.Refused {
  if self.keeper("components", id) is Some(top) {
    refuse(
      "\{self.name(id)} is a component of the linked subassembly \{self.name(top)}: change it in that design (Open Linked Design), or use Break Link (component.break_link) first",
    )
  }
}

///|
fn Tree::free_occurrence(
  self : Tree,
  o : Map[String, Json],
) -> Unit raise @timeline.Refused {
  if self.keeper("occurrences", id_at(o, "id")) is Some(top) {
    refuse(
      "\{text_at(o, "name")} is inside the linked subassembly \{self.name(top)}, which places it: change it in that design (Open Linked Design), or use Break Link (component.break_link) first",
    )
  }
}

///|
/// A virtual component stands for grease or a label and holds nothing.
fn is_virtual(c : Map[String, Json]) -> Bool {
  c.get("metadata") is Some(Object({ "virtual": True, .. }))
}

///|
fn Tree::holds_nothing(
  self : Tree,
  id : UInt64,
) -> Unit raise @timeline.Refused {
  if self.component(id) is Some(c) && is_virtual(c) {
    refuse(
      "`\{text_at(c, "name")}` is a virtual component: it can't hold bodies, sketches or components",
    )
  }
}

///|
/// Give every component its number in the order of colours, and the number for the next one.
fn Tree::next_color(self : Tree) -> UInt64 {
  let components = self.components()
  let mut next = id_at(self.root, "next_component_color_index")
  for c in components {
    if whole(c.get("identification_color_index")) is Some(i) {
      next = UInt64::max(next, i + 1)
    }
  }
  for c in components {
    if whole(c.get("identification_color_index")) is None {
      c["identification_color_index"] = id_json(next)
      next += 1
    }
  }
  next
}

///|
/// A new component in `parent`, not placed yet.
fn Tree::add_component(
  self : Tree,
  name : String?,
  parent : UInt64,
) -> UInt64 raise @timeline.Refused {
  self.need_component(parent)
  let components = self.components()
  if components.length() >= 10000 {
    refuse("too many components")
  }
  let color = self.next_color()
  let id = self.take_id()
  let name = match name.map(n => n.trim().to_owned()) {
    Some(name) if name != "" => name
    _ => {
      let mut k = components.length() + 1
      while components.any(c => text_at(c, "name") == "Component\{k}") {
        k += 1
      }
      "Component\{k}"
    }
  }
  let made : Map[String, Json] = {
    "id": id_json(id),
    "identification_color_index": id_json(color),
    "name": Json::string(name),
    "parent": id_json(parent),
  }
  list_of(self.root, "components").push(Json::object(made))
  self.root["next_component_color_index"] = id_json(color + 1)
  id
}

///|
/// One more placement of `component`, in `parent`.
fn Tree::add_occurrence(
  self : Tree,
  component : UInt64,
  parent : UInt64,
  place : @joints.Mat,
) -> Map[String, Json] raise @timeline.Refused {
  self.need_component(component)
  self.need_component(parent)
  if component == 0 || self.inside(parent, component) {
    refuse("a component can't contain itself")
  }
  let occurrences = self.occurrences()
  if occurrences.length() >= 100000 {
    refuse("too many occurrences")
  }
  if !place.is_placement() {
    refuse(
      "an occurrence's placement must be a rigid motion (no scaling or mirroring) within 1e9 mm",
    )
  }
  let id = self.take_id()
  let name = self.name(component)
  let taken = Set::from_iter(occurrences.iter().map(o => text_at(o, "name")))
  let mut k = occurrences
    .iter()
    .filter(o => id_at(o, "component") == component)
    .count() +
    1
  while taken.contains("\{name}:\{k}") {
    k += 1
  }
  let made : Map[String, Json] = {
    "id": id_json(id),
    "component": id_json(component),
    "parent": id_json(parent),
    "name": Json::string("\{name}:\{k}"),
    "transform": matrix_json(place),
    "grounded": false,
  }
  list_of(self.root, "occurrences").push(Json::object(made))
  made
}

///|
/// A new component with its first placement. The first part of the design is grounded, so that
/// joints have something fixed to work from.
fn Tree::add_placed(
  self : Tree,
  name : String?,
  parent : UInt64,
) -> (UInt64, Map[String, Json]) raise @timeline.Refused {
  let first = parent == 0 &&
    !self.occurrences().any(o => id_at(o, "parent") == 0)
  let id = self.add_component(name, parent)
  let o = self.add_occurrence(id, parent, @joints.Mat::identity())
  if first {
    o["grounded"] = true
  }
  (id, o)
}

///|
/// Put the occurrence somewhere else, with where it began in the timeline
/// (`adjust_base_for_direct_move`).
fn put(
  o : Map[String, Json],
  place : @joints.Mat,
) -> Unit raise @timeline.Refused {
  if matrix(o, "base_transform") is Some(base) {
    let moved = place_of(o)
      .inverse()
      .map(back => base.times(back.times(place)))
      .filter(m => m.is_placement())
      .unwrap_or(place)
    o["base_transform"] = matrix_json(moved)
  }
  o["transform"] = matrix_json(place)
}

///|
/// Take the columns of configurations out that `gone` takes, with their cells.
fn Tree::forget_columns(
  self : Tree,
  gone : (Map[String, Json]) -> Bool,
) -> Unit {
  guard self.root.get("configs") is Some(Object(configs)) &&
    configs.get("columns") is Some(Array(columns)) else {
    return
  }
  let keep = columns.map(c => !(c is Object(c) && gone(c)))
  if !keep.contains(false) {
    return
  }
  let kept = (items : Array[Json]) => {
    let out = []
    for i, item in items {
      if keep.get(i).unwrap_or(true) {
        out.push(item)
      }
    }
    Json::array(out)
  }
  configs["columns"] = kept(columns)
  for row in objects(configs, "rows") {
    if row.get("cells") is Some(Array(cells)) {
      row["cells"] = kept(cells)
    }
  }
}

///|
/// The colours that tell components apart, in the order components take them
/// (`crates/color/src/identification.rs`).
let palette : Array[(Int32, Int32, Int32)] = [
  (230, 161, 92),
  (92, 230, 161),
  (161, 92, 230),
  (161, 230, 92),
  (92, 161, 230),
  (230, 92, 161),
  (230, 230, 92),
  (92, 230, 92),
  (92, 230, 230),
  (92, 92, 230),
  (230, 92, 230),
  (230, 92, 92),
  (230, 195, 92),
  (195, 230, 92),
  (126, 230, 92),
  (92, 230, 126),
  (92, 230, 195),
  (92, 195, 230),
  (92, 126, 230),
  (126, 92, 230),
  (195, 92, 230),
  (230, 92, 195),
  (230, 92, 126),
  (230, 126, 92),
]

///|
fn automatic_color(index : UInt64) -> Json {
  let (r, g, b) = palette[(index % palette.length().to_uint64()).to_int()]
  Json::array([r, g, b].map(v => Json::number(v.to_double())))
}
