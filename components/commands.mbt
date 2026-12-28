// Components made, named, marked and placed. Ported from `new_component`, `rename`, `set_color`,
// `set_history_hidden`, `copy_occurrence`, `move_occurrence` and `ground` of
// `crates/engine/src/cmd/component.rs` and from `component_placing.rs` beside it.

///|
/// The component that new sketches, features and components go into, and the placement it is
/// worked on at. The design itself at first.
pub(all) struct Active {
  component : UInt64
  path : Array[UInt64]
}

///|
pub fn Active::design() -> Active {
  { component: 0, path: [], }
}

///|
fn[T] edit(
  model : @build.Model,
  change : (Tree) -> T raise,
) -> T raise @timeline.Refused {
  @timeline.changing(model, () => {
    let tree = { root: model.design.root(), }
    let out = change(tree)
    model.design.take_root(tree.root)
    model.update()
    out
  })
}

///|
fn read(model : @build.Model) -> Tree raise @timeline.Refused {
  let root = model.design.copy().root() catch { e => refuse(@timeline.said(e)) }
  { root, }
}

///|
/// The occurrence paths `component` is shown at, at most 1000 of them, each with the names along
/// it.
pub fn paths(
  model : @build.Model,
  component : UInt64,
) -> Array[(Array[UInt64], Array[String])] raise @timeline.Refused {
  let tree = read(model)
  tree
  .places(component, 1000)
  .map(place => {
    (
      place.0,
      place.0.map(id => tree.occurrence(id).map_or("", o => text_at(o, "name"))),
    )
  })
}

///|
/// Make a component the active one, at `path` when it is given and else at its first placement.
pub fn activate(
  model : @build.Model,
  component : UInt64,
  path? : Array[UInt64],
) -> Active raise @timeline.Refused {
  let tree = read(model)
  tree.need_component(component)
  if tree.component(component) is Some(c) && is_virtual(c) {
    refuse(
      "a virtual component can't be the active component: it holds no geometry",
    )
  }
  tree.free_component(component)
  match path {
    Some(path) => {
      guard tree.along(path) is Some((there, _)) && there == component else {
        refuse("path belongs to another component")
      }
      { component, path, }
    }
    None => { component, path: tree.first_path(component), }
  }
}

///|
/// The active component's parent, where the active placement sits.
pub fn activate_parent(
  model : @build.Model,
  active : Active,
) -> Active raise @timeline.Refused {
  if active.component == 0 {
    refuse("the design is active: it has no parent to return to")
  }
  let path = active.path.copy()
  path.pop() |> ignore
  match read(model).along(path) {
    Some((component, _)) => { component, path, }
    None => Active::design()
  }
}

///|
/// A new component, empty, in the active one; its id and that of its placement.
pub fn create(
  model : @build.Model,
  active : Active,
  name? : String,
  parent? : UInt64,
  grounded? : Bool,
  virtual_part~ : Bool = false,
) -> (UInt64, UInt64) raise @timeline.Refused {
  let parent = parent.unwrap_or(active.component)
  edit(model, tree => {
    tree.need_component(parent)
    tree.free_component(parent)
    tree.holds_nothing(parent)
    let (id, o) = tree.add_placed(name, parent)
    if grounded is Some(on) {
      o["grounded"] = Json::boolean(on)
    }
    if virtual_part && tree.component(id) is Some(c) {
      c["metadata"] = { "virtual": true }
    }
    (id, id_at(o, "id"))
  })
}

///|
/// Another name for a component, or for the design. Placements still named after it follow, and
/// what names a body in one of them (`Body2 (Bolt:1)`); with `free_numbers` a placement that would
/// get the name of another takes the next free number.
pub fn rename(
  model : @build.Model,
  id : UInt64,
  name : String,
  free_numbers~ : Bool = false,
) -> Unit raise @timeline.Refused {
  @timeline.changing(model, () => {
    let tree = { root: model.design.root(), }
    tree.need_component(id)
    tree.free_component(id)
    let name = name.trim().to_owned()
    if name == "" || name.iter().count() > 128 {
      refuse("`name` must be 1…128 characters")
    }
    guard tree.component(id) is Some(c) else {
      tree.root["name"] = Json::string(name)
      model.design.take_root(tree.root)
      model.update()
      return
    }
    let old = text_at(c, "name")
    let shown = CopyNames::of(model, "\{old}:")
    c["name"] = Json::string(name)
    for o in tree.occurrences() {
      if id_at(o, "component") == id &&
        text_at(o, "name").strip_prefix("\{old}:") is Some(k) &&
        !k.is_empty() &&
        k.iter().all(c => c is ('0'..<='9')) {
        o["name"] = Json::string("\{name}:\{k}")
      }
    }
    if free_numbers {
      number_freely(tree, id, name)
    }
    model.design.take_root(tree.root)
    model.update()
    shown.follow(model)
  })
}

///|
/// What placed bodies are called before the steps that name one of them, and at the marker.
priv struct CopyNames {
  marker : Int32
  /// How many steps are done, and the bodies then: name, placement and what they are called.
  looks : Array[(Int32, Array[(String, Array[UInt64], String)])]
}

///|
fn placed_bodies(
  model : @build.Model,
  after : Int32,
) -> Array[(String, Array[UInt64], String)] {
  model.set_marker(after)
  model
  .bodies()
  .filter(b => b.title != b.name)
  .map(b => (b.name, b.path.copy(), b.title))
}

///|
/// `mark` is in the names of the placements whose names will change.
fn CopyNames::of(model : @build.Model, mark : String) -> CopyNames raise {
  let marker = model.marker()
  let looks = []
  for i, f in model.features() {
    if f.kind is ("sketch" | "combine" | "split") &&
      mentions(Json::object(model.design.feature_fields(f.id)), mark) {
      looks.push((i, placed_bodies(model, i)))
    }
  }
  looks.push((marker, placed_bodies(model, marker)))
  model.set_marker(marker)
  { marker, looks, }
}

///|
fn mentions(value : Json, text : String) -> Bool {
  match value {
    String(s) => s.contains(text)
    Array(items) => items.any(item => mentions(item, text))
    Object(fields) => fields.values().any(item => mentions(item, text))
    _ => false
  }
}

///|
/// Steps that name placed bodies name them as they are called now. A step can only be done again
/// when those before it are, so this goes from the first to the last.
fn CopyNames::follow(self : CopyNames, model : @build.Model) -> Unit raise {
  let done : Map[String, String] = Map([])
  for look in self.looks {
    let (after, was) = look
    let now = placed_bodies(model, after)
    let names = Map([])
    for body in was {
      let (name, path, title) = body
      if !done.contains(title) &&
        now.iter().find_first(b => b.0 == name && b.1 == path) is Some(b) &&
        b.2 != title {
        names[title] = b.2
        done[title] = b.2
      }
    }
    if model.design.rename_placed_bodies(names) {
      model.update()
    }
  }
  model.set_marker(self.marker)
}

///|
fn number_freely(tree : Tree, id : UInt64, name : String) -> Unit {
  let taken = Set([])
  for o in tree.occurrences() {
    if id_at(o, "component") != id {
      taken.insert(text_at(o, "name"))
    }
  }
  for o in tree.occurrences() {
    let now = text_at(o, "name")
    guard id_at(o, "component") == id &&
      now.strip_prefix("\{name}:") is Some(k) &&
      !k.is_empty() &&
      k.iter().all(c => c is ('0'..<='9')) else {
      continue
    }
    let mut free = now
    let mut n = 0
    while taken.contains(free) {
      n += 1
      free = "\{name}:\{n}"
    }
    taken.insert(free)
    o["name"] = Json::string(free)
  }
}

///|
/// A colour of its own to tell the component by, or the one it gets by its number.
pub fn set_color(
  model : @build.Model,
  id : UInt64,
  color : (Int32, Int32, Int32)?,
) -> Unit raise @timeline.Refused {
  edit(model, tree => {
    guard tree.component(id) is Some(c) else {
      refuse("choose a component below the design root")
    }
    match color {
      Some((r, g, b)) =>
        c["identification_color"] = Json::array(
          [r, g, b].map(v => Json::number(v.to_double())),
        )
      None => c.remove("identification_color")
    }
  })
}

///|
/// Leave the component's features out of the History bar, or show them again.
pub fn hide_history(
  model : @build.Model,
  id : UInt64,
  hidden : Bool,
) -> Unit raise @timeline.Refused {
  edit(model, tree => {
    guard tree.component(id) is Some(c) else {
      refuse("choose a component below the design root")
    }
    if hidden {
      c["history_hidden"] = true
    } else {
      c.remove("history_hidden")
    }
  })
}

///|
fn shift(by : (Double, Double, Double)) -> @joints.Mat raise @timeline.Refused {
  let (x, y, z) = by
  for v in [x, y, z] {
    if !(v.abs() <= 1.0e9) {
      refuse("translate must contain three finite numbers")
    }
  }
  guard @joints.Mat::from_columns([
      [1, 0, 0, 0],
      [0, 1, 0, 0],
      [0, 0, 1, 0],
      [x, y, z, 1],
    ])
    is Some(m) else {
    refuse("translate must contain three finite numbers")
  }
  m
}

///|
/// The placement of `component` that something goes in by: `path` when it is given, else its only
/// one, else the active one. In its other places it then has the same place within them.
fn Tree::placed_by(
  self : Tree,
  component : UInt64,
  active : Active,
  path : Array[UInt64]?,
  key : String,
) -> (Array[UInt64], @joints.Mat) raise @timeline.Refused {
  if path is Some(path) {
    guard self.along(path) is Some((there, place)) && there == component else {
      refuse("that path is not a placement of \{self.name(component)}")
    }
    return (path, place)
  }
  match self.places(component, 2) {
    [] => refuse("that component is not placed in the design")
    [only] => only
    _ => {
      guard active.component == component &&
        self.along(active.path) is Some((there, place)) &&
        there == component else {
        refuse(
          "\{self.name(component)} is placed more than once: activate the placement to work in, or give it as `\{key}`",
        )
      }
      (active.path, place)
    }
  }
}

///|
/// The path to the occurrence. What it sits in must be placed once, or `given` say which.
fn Tree::path_to(
  self : Tree,
  o : Map[String, Json],
  given : Array[UInt64]?,
) -> Array[UInt64] raise @timeline.Refused {
  let id = id_at(o, "id")
  if given is Some(path) {
    if path.last() != Some(id) {
      let last = path.last().map_or("", last => " (here \{last})")
      refuse(
        "path and occurrence disagree: `occurrence` is the last entry of `path`\{last}",
      )
    }
    if self.along(path) is None {
      refuse("that placement is gone")
    }
    return path
  }
  let path = self.first_path(id_at(o, "parent"))
  let occurrences = self.occurrences()
  for up in path {
    if self.occurrence(up) is Some(a) &&
      occurrences
      .iter()
      .filter(x => id_at(x, "component") == id_at(a, "component"))
      .count() >
      1 {
      refuse("occurrence has multiple placements; supply its `path`")
    }
  }
  [..path, id]
}

///|
/// Place the component of an occurrence once more, in the same parent or in `parent`: moved by
/// `by` from where that occurrence stands in its own parent, or with `in_place` from where it
/// stands in the world.
pub fn copy_occurrence(
  model : @build.Model,
  active : Active,
  id : UInt64,
  parent? : UInt64,
  by~ : (Double, Double, Double) = (0, 0, 0),
  in_place~ : Bool = false,
  path? : Array[UInt64],
  parent_path? : Array[UInt64],
) -> UInt64 raise @timeline.Refused {
  edit(model, tree => {
    let o = tree.need_occurrence(id)
    let parent = parent.unwrap_or(id_at(o, "parent"))
    tree.need_component(parent)
    tree.free_occurrence(o)
    tree.free_component(parent)
    tree.holds_nothing(parent)
    let place = if in_place {
      let path = tree.path_to(o, path)
      guard tree.along(path) is Some((_, world)) else {
        refuse("that placement is gone")
      }
      let (_, frame) = tree.placed_by(
        parent, active, parent_path, "parent_path",
      )
      guard frame.inverse() is Some(back) else {
        refuse("the parent's frame is not invertible")
      }
      back.times(shift(by).times(world))
    } else {
      shift(by).times(place_of(o))
    }
    let made = tree.add_occurrence(id_at(o, "component"), parent, place)
    id_at(made, "id")
  })
}

///|
/// The component whose rigid group holds the occurrence in place.
fn Tree::held(self : Tree, o : Map[String, Json]) -> UInt64? {
  guard self.root.get("assembly") is Some(Object(assembly)) else { return None }
  let mut at = o
  let mut held = None
  for _ in 0..<MAX_DEPTH {
    let id = id_at(at, "id")
    guard objects(assembly, "rigid_groups")
      .iter()
      .find_first(g => {
        g.get("members") is Some(Array(members)) &&
        members.any(m => whole(Some(m)) == Some(id)) &&
        id_at(g, "component") != 0
      })
      is Some(group) else {
      break
    }
    let top = id_at(group, "component")
    held = Some(top)
    guard self
      .occurrences()
      .iter()
      .find_first(x => id_at(x, "component") == top)
      is Some(up) else {
      break
    }
    at = up
  }
  held
}

///|
/// Whether the design's joints may put a part back that is moved.
fn Tree::has_joints(self : Tree) -> Bool {
  self.root.get("assembly") is Some(Object(assembly)) &&
  objects(assembly, "joints").any(j => j.get("suppressed") != Some(true))
}

///|
/// A move: a turn by `angle` round `axis` at `origin`, then `by`.
pub(all) struct Motion {
  by : (Double, Double, Double)
  origin : (Double, Double, Double)
  axis : (Double, Double, Double)
  /// In radians.
  angle : Double
}

///|
fn Motion::matrix(self : Motion) -> @joints.Mat raise @timeline.Refused {
  let (x, y, z) = self.axis
  let length = (x * x + y * y + z * z).sqrt()
  if !(self.angle.abs() <= 1.0e9) {
    refuse("non-finite move")
  }
  if self.angle == 0 {
    return shift(self.by)
  }
  if !(length > 0 && length < 1.0e150) {
    refuse("rotation axis must have a finite nonzero length")
  }
  let (x, y, z) = (x / length, y / length, z / length)
  let (s, c) = (@det.sin(self.angle), @det.cos(self.angle))
  let t = 1.0 - c
  guard @joints.Mat::from_columns([
      [t * x * x + c, t * x * y + s * z, t * x * z - s * y, 0],
      [t * x * y - s * z, t * y * y + c, t * y * z + s * x, 0],
      [t * x * z + s * y, t * y * z - s * x, t * z * z + c, 0],
      [0, 0, 0, 1],
    ])
    is Some(turn) else {
    refuse("non-finite move")
  }
  let (a, b, c) = self.origin
  shift(self.by).times(shift((a, b, c)).times(turn.times(shift((-a, -b, -c)))))
}

///|
/// Where the occurrence would be after a move, in the axes of its parent or with `world` in those of
/// the design, if it may be moved.
fn Tree::moved(
  self : Tree,
  id : UInt64,
  delta : @joints.Mat,
  world : Bool,
  path : Array[UInt64]?,
  move_grounded : Bool,
) -> @joints.Mat raise @timeline.Refused {
  let tree = self
  let o = tree.need_occurrence(id)
  let name = text_at(o, "name")
  if o.get("grounded") == Some(true) && !move_grounded {
    refuse(
      "\{name} is grounded: unground it first (occurrence.ground; a design's first part is grounded when it is made)",
    )
  }
  if tree.held(o) is Some(top) {
    let top = tree.name(top)
    if tree.keeper("occurrences", id) is Some(_) {
      refuse(
        "\{name} is inside the linked subassembly \{top}, which places it: move \{top}, or drive the joints of a flexible occurrence of it (joint.drive)",
      )
    }
    refuse(
      "\{name} is held in \{top} by a rigid group: move \{top}, or Unlock Contents (component.unlock) first",
    )
  }
  tree.free_of_mirror(id)
  let delta = if world {
    let path = tree.path_to(o, path)
    guard tree.along(path[:path.length() - 1]) is Some((_, frame)) else {
      refuse("that placement is gone")
    }
    guard frame.inverse() is Some(back) else {
      refuse("parent frame is singular")
    }
    back.times(delta).times(frame)
  } else {
    delta
  }
  let next = delta.times(place_of(o))
  if !next.is_placement() {
    refuse("move transform exceeds supported numeric range")
  }
  next
}

///|
/// Move an occurrence, in the axes of its parent or with `world` in those of the design.
pub fn move_occurrence(
  model : @build.Model,
  id : UInt64,
  motion : Motion,
  world~ : Bool = false,
  path? : Array[UInt64],
  move_grounded~ : Bool = false,
) -> Unit raise @timeline.Refused {
  @timeline.changing(model, () => {
    let (name, to) = edit(model, tree => {
      let next = tree.moved(id, motion.matrix(), world, path, move_grounded)
      let o = tree.need_occurrence(id)
      put(o, next)
      (text_at(o, "name"), next)
    })
    stay_moved(model, id, name, to)
  })
}

///|
/// Solves the joints after a move, which must hold: `after_joints` puts the part back otherwise.
fn stay_moved(
  model : @build.Model,
  id : UInt64,
  name : String,
  to : @joints.Mat,
) -> Unit raise @timeline.Refused {
  if !read(model).has_joints() {
    return
  }
  let held = try {
    model.solve_joints() |> ignore
    model.parts_known()
  } catch {
    e => {
      ignore(e)
      false
    }
  } noraise {
    known => known
  }
  if !held {
    refuse(
      "the design has joints that can't be worked out here, which may put \{name} back where they hold it: it can't be moved here yet",
    )
  }
  let tree = read(model)
  let now = place_of(tree.need_occurrence(id))
  let (now, to) = (now.columns(), to.columns())
  if now
    .mapi((i, c) => c.mapi((j, v) => (v - to[i][j]).abs()).all(d => d <= 1.0e-6))
    .all(x => x) {
    return
  }
  let on = match tree.root.get("assembly") {
    Some(Object(assembly)) =>
      objects(assembly, "joints")
      .filter(j => {
        !(j.get("suppressed") == Some(true)) &&
        ["a", "b"]
        .iter()
        .any(side => {
          j.get(side) is Some(Object(side)) && id_at(side, "occurrence") == id
        })
      })
      .map(j => text_at(j, "name"))
    _ => []
  }
  let on = if on.is_empty() {
    ""
  } else {
    "Joints on \{name}: \{on.join(", ")}. "
  }
  refuse(
    "\{on}The joints put \{name} back where they hold it. To move it, change the joint or its value, or move what it is held to",
  )
}

///|
/// Ground an occurrence, so that joints and drags leave it where it is, or free it.
pub fn ground(
  model : @build.Model,
  id : UInt64,
  on : Bool,
) -> Unit raise @timeline.Refused {
  edit(model, tree => {
    let o = tree.need_occurrence(id)
    tree.free_occurrence(o)
    o["grounded"] = Json::boolean(on)
  })
}

///|
/// `active` as long as it is there, and the design when it went, by undo or with its component.
pub fn still(
  model : @build.Model,
  active : Active,
) -> Active raise @timeline.Refused {
  match read(model).along(active.path) {
    Some((component, _)) if component == active.component => active
    _ => Active::design()
  }
}

///|
/// The components and their placements as JSON, for showing them.
pub fn listed(
  model : @build.Model,
) -> Map[String, Json] raise @timeline.Refused {
  let tree = read(model)
  let steps : Map[UInt64, Int32] = Map([])
  for f in tree.features() {
    let id = id_at(f, "component")
    steps[id] = steps.get(id).unwrap_or(0) + 1
  }
  let components = []
  for i, c in tree.components() {
    let id = id_at(c, "id")
    let color = match c.get("identification_color") {
      Some(Array(_) as own) => own
      _ =>
        automatic_color(
          whole(c.get("identification_color_index")).unwrap_or(i.to_uint64()),
        )
    }
    let object = (name : String) => {
      match c.get(name) {
        Some(Object(_) as fields) => fields
        _ => {}
      }
    }
    components.push(
      Json::object({
        "id": id_json(id),
        "metadata": object("metadata"),
        "properties": object("properties"),
        "name": Json::string(text_at(c, "name")),
        "parent": id_json(id_at(c, "parent")),
        "color": color,
        "own_color": Json::boolean(c.contains("identification_color")),
        "hidden": Json::boolean(c.get("history_hidden") == Some(true)),
        "virtual": Json::boolean(is_virtual(c)),
        "steps": Json::number(steps.get(id).unwrap_or(0).to_double()),
        "kept": Json::boolean(tree.keeper("components", id) is Some(_)),
        "linked": tree
        .linked(id)
        .map_or(Json::null(), path => Json::string(path)),
      }),
    )
  }
  let occurrences = tree
    .occurrences()
    .map(o => {
      let at = match matrix(o, "transform") {
        Some(m) => m.columns()[3]
        None => [0, 0, 0, 1]
      }
      Json::object({
        "id": id_json(id_at(o, "id")),
        "component": id_json(id_at(o, "component")),
        "parent": id_json(id_at(o, "parent")),
        "name": Json::string(text_at(o, "name")),
        "grounded": Json::boolean(o.get("grounded") == Some(true)),
        "bom_type": Json::string(text_at(o, "bom_type")),
        "at": Json::array([at[0], at[1], at[2]].map(v => Json::number(v))),
      })
    })
  {
    "components": Json::array(components),
    "occurrences": Json::array(occurrences),
  }
}

///|
/// Put a new step into the active component. Its places are those of the design, so the component
/// must stand where it was made, unless all of them come from what the component has itself
/// (`own`, or a sketch of the component).
pub fn place_new(
  model : @build.Model,
  active : Active,
  fields : Map[String, Json],
  own~ : Bool = false,
) -> Unit raise @timeline.Refused {
  if active.component == 0 {
    return
  }
  let tree = read(model)
  // It went, by undo or with what it was in: the design is active.
  guard tree.along(active.path) is Some((component, place)) &&
    component == active.component else {
    return
  }
  let sketch = whole(fields.get("sketch"))
  let owner = if sketch is Some(id) {
    tree
    .features()
    .iter()
    .find_first(f => id_at(f, "id") == id)
    .map(f => id_at(f, "component"))
  } else {
    None
  }
  if !own && owner != Some(component) && place != @joints.Mat::identity() {
    refuse(
      "\{tree.name(component)} doesn't stand where it was made. This port can't add to it there yet: activate the design, and move the bodies into it.",
    )
  }
  fields["component"] = id_json(component)
  guard owner is Some(owner) && owner != component else { return }
  // Where the component stands in the nearest one that also holds the sketch, so that the step
  // goes with its component later.
  let mut above = active.path.length()
  let mut holder = component
  while above > 0 && !tree.within(owner, holder) {
    above -= 1
    holder = match tree.along(active.path[:above]) {
      Some((holder, _)) => holder
      None => 0
    }
  }
  if holder != component &&
    tree.along(active.path[:above]) is Some((_, there)) &&
    there.inverse() is Some(back) {
    fields["profile_frame"] = matrix_json(back.times(place))
  }
}
