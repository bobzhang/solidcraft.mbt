// Placements, sketches and features given to another component. Ported from
// `crates/engine/src/cmd/component_reparent.rs`, `component_move_features.rs`,
// `component_sketches_to_parts.rs` and `move_sketches` and `unlock` of `component.rs` beside them.

///|
/// The items of the list `name`, none when it isn't there.
fn items_in(fields : Map[String, Json], name : String) -> Array[Json] {
  if fields.get(name) is Some(Array(items)) {
    items
  } else {
    []
  }
}

///|
fn position(path : Array[Json], id : UInt64) -> Int32? {
  for i, item in path {
    if whole(Some(item)) == Some(id) {
      return Some(i)
    }
  }
  None
}

///|
/// The components `id` is in, itself first, by the placement each has first.
fn Tree::ancestors(self : Tree, id : UInt64) -> Array[UInt64] {
  let out = []
  let mut at = id
  while at != 0 && out.length() < MAX_DEPTH {
    out.push(at)
    guard self.occurrences().iter().find_first(o => id_at(o, "component") == at)
      is Some(o) else {
      break
    }
    at = id_at(o, "parent")
  }
  out
}

///|
/// The lowest component that holds both.
fn Tree::shared(self : Tree, a : UInt64, b : UInt64) -> UInt64 {
  let above = self.ancestors(a)
  self.ancestors(b).iter().find_first(id => above.contains(id)).unwrap_or(0)
}

///|
/// Where `component` stands in `ancestor`, by the placement each has first.
fn Tree::place_in(
  self : Tree,
  component : UInt64,
  ancestor : UInt64,
) -> @joints.Mat raise @timeline.Refused {
  let mut place = @joints.Mat::identity()
  let mut at = component
  for _ in 0..<MAX_DEPTH {
    if at == ancestor {
      break
    }
    guard self.occurrences().iter().find_first(o => id_at(o, "component") == at)
      is Some(o) else {
      break
    }
    place = place_of(o).times(place)
    at = id_at(o, "parent")
  }
  place
}

///|
/// The sketch whose component a feature's `profile_frame` is taken from
/// (`constructor_profile_sketch`).
fn profile_sketch(f : Map[String, Json]) -> UInt64? {
  match text_at(f, "type") {
    "extrude" | "revolve" | "surface_extrude" | "surface_revolve" | "sweep" =>
      whole(f.get("sketch"))
    "pipe" =>
      if f.get("path_body") is (None | Some(Null)) {
        whole(f.get("path_sketch"))
      } else {
        None
      }
    _ => None
  }
}

///|
/// Call `each` on every path of occurrences among the fields of a feature, a joint or a mirror.
fn each_path(value : Json, each : (Array[Json]) -> Unit) -> Unit {
  match value {
    Object(fields) =>
      for name, inner in fields {
        match (name, inner) {
          (
            "path"
            | "author_path"
            | "source"
            | "author",
            Array([Number(_), ..] as path),
          ) => each(path)
          ("placements", Array(paths)) =>
            for path in paths {
              if path is Array(path) {
                each(path)
              } else {
                each_path(path, each)
              }
            }
          _ => each_path(inner, each)
        }
      }
    Array(items) =>
      for item in items {
        each_path(item, each)
      }
    _ => ()
  }
}

///|
/// Build the design, and refuse when a feature that worked no longer does.
fn check_unbroken(
  model : @build.Model,
  worked : Map[UInt64, Bool],
  left_out : Map[UInt64, Array[String]],
  what : String,
) -> Unit raise {
  model.update()
  let (broken, unknown) = @timeline.newly_broken(worked, left_out, model)
  if broken is [first, ..] {
    refuse("\{what} would break \{first.name}: \{first.why}")
  }
  if unknown is [first, ..] {
    refuse(first)
  }
}

///|
/// Put an occurrence into another component, or out into the design, where it stays in the world.
/// The occurrence and the new parent are those of `path` and `parent_path` when they are placed
/// more than once. The path that leads to it now.
pub fn reparent(
  model : @build.Model,
  active : Active,
  id : UInt64,
  parent : UInt64,
  path? : Array[UInt64],
  parent_path? : Array[UInt64],
) -> Array[UInt64] raise @timeline.Refused {
  @timeline.changing(model, () => {
    let tree = { root: model.design.root(), }
    let o = tree.need_occurrence(id)
    tree.need_component(parent)
    let name = text_at(o, "name")
    let component = id_at(o, "component")
    let from = id_at(o, "parent")
    if from == parent {
      return tree.path_to(o, path)
    }
    if tree.inside(parent, component) {
      refuse("\{name} can't go inside itself or a component within it")
    }
    tree.free_component(parent)
    tree.holds_nothing(parent)
    if model.marker() < model.features().length() {
      refuse("finish timeline rollback before moving placements")
    }
    tree.free_occurrence(o)
    if tree.held(o) is Some(_) {
      refuse(
        "\{name} is held by a rigid group: Unlock Contents (component.unlock) first",
      )
    }
    if tree.has_joints() {
      refuse(
        "the design has joints, which may put \{name} back where they hold it: it can't be moved to another component here yet",
      )
    }
    let old = tree.path_to(o, path)
    let above = old[:old.length() - 1].to_owned()
    guard tree.along(above) is Some((_, here)) else {
      refuse("that placement is gone")
    }
    let (to, there) = tree.placed_by(parent, active, parent_path, "parent_path")
    guard there.inverse() is Some(back) else {
      refuse("the new parent's frame is not invertible")
    }
    let reframed = (m : @joints.Mat) => {
      back.times(here.times(m)).exact().filter(m => m.is_placement())
    }
    guard reframed(place_of(o)) is Some(place) else {
      refuse("the move exceeds the supported rigid coordinate range")
    }
    let (worked, left_out) = @timeline.standing(model)
    let before = { root: model.design.root(), }
    if matrix(o, "base_transform") is Some(base) {
      match reframed(base) {
        Some(base) => o["base_transform"] = matrix_json(base)
        None => o.remove("base_transform")
      }
    }
    o["parent"] = id_json(parent)
    o["transform"] = matrix_json(place)
    // A move typed in the axes of the design is taken into those of the new parent.
    let columns = back.columns()
    columns[3] = [0, 0, 0, 1]
    if @joints.Mat::from_columns(columns) is Some(turn) {
      for m in objects(o, "expressed_moves") {
        if m.get("world") == Some(true) {
          m["frame"] = matrix_json(turn)
        }
      }
    }
    // With all its placements there, the component belongs there too.
    if tree
      .occurrences()
      .iter()
      .filter(x => id_at(x, "component") == component)
      .all(x => id_at(x, "parent") == parent) &&
      tree.component(component) is Some(c) {
      c["parent"] = id_json(parent)
    }
    for f in tree.features() {
      guard matrix(f, "profile_frame") is Some(frame) else { continue }
      guard profile_sketch(f) is Some(sketch) else {
        refuse(
          "\{text_at(f, "name")} is made of things of several components: what is in them can't be moved here yet",
        )
      }
      guard tree.features().iter().find_first(f => id_at(f, "id") == sketch)
        is Some(sketch) else {
        continue
      }
      let owner = id_at(sketch, "component")
      let own = id_at(f, "component")
      let (was, now) = (before.shared(own, owner), tree.shared(own, owner))
      if was != now &&
        before.place_in(owner, was).inverse() is Some(undo) &&
        tree.place_in(owner, now).times(undo.times(frame)) is frame &&
        frame.is_placement() {
        f["profile_frame"] = matrix_json(frame)
      }
    }
    // Whatever is named by a path through the occurrence follows it.
    let new = [..to, id]
    let mut deep = false
    let follow = (path : Array[Json]) => {
      guard position(path, id) is Some(at) else { return }
      let rest = path[at + 1:].to_owned()
      path.clear()
      path.append(new.map(id_json))
      path.append(rest)
      deep = deep || path.length() > MAX_DEPTH
    }
    for f in tree.features() {
      each_path(Json::object(f), follow)
    }
    if tree.root.get("assembly") is Some(assembly) {
      each_path(assembly, follow)
    }
    if deep {
      refuse(
        "moving \{name} would nest a face attachment, mirror or pattern placement, or joint origin plane more than 64 placements deep",
      )
    }
    model.design.take_root(tree.root)
    check_unbroken(model, worked, left_out, "moving \{name}")
    new
  })
}

///|
/// Let the parts inside a component move on their own: the rigid group and the rigid joints that
/// hold them together go.
pub fn unlock(
  model : @build.Model,
  id : UInt64,
) -> Unit raise @timeline.Refused {
  edit(model, tree => {
    if id == 0 {
      refuse("pick a component, not the design")
    }
    tree.need_component(id)
    let assembly = match tree.root.get("assembly") {
      Some(Object(assembly)) => assembly
      _ => Map([])
    }
    let occurrences = tree.occurrences()
    let kept = (o : UInt64) => tree.keeper("occurrences", o) is Some(_)
    let inside = (side : Json?) => {
      side is Some(Object(side)) &&
      tree.occurrence(id_at(side, "occurrence")) is Some(o) &&
      (id_at(o, "component") == id || tree.within(id_at(o, "parent"), id))
    }
    let gone = Set([])
    for j in objects(assembly, "joints") {
      if text_at(j, "kind") == "rigid" &&
        inside(j.get("a")) &&
        inside(j.get("b")) &&
        j.get("b") is Some(Object(b)) &&
        !kept(id_at(b, "occurrence")) {
        gone.insert(id_at(j, "id"))
      }
    }
    let groups = objects(assembly, "rigid_groups")
    let own = groups.iter().find_first(g => id_at(g, "component") == id)
    let holding = (o : UInt64) => {
      groups
      .iter()
      .find_first(g => {
        items_in(g, "members").any(m => whole(Some(m)) == Some(o))
      })
    }
    for o in occurrences {
      if id_at(o, "parent") != 0 &&
        tree.within(id_at(o, "parent"), id) &&
        holding(id_at(o, "id")) is Some(outer) &&
        own.map(g => id_at(g, "id")) != Some(id_at(outer, "id")) {
        refuse(
          "the rigid group of `\{text_at(outer, "name")}` holds this component's contents: unlock that one",
        )
      }
    }
    if gone.is_empty() && own is None {
      for o in occurrences {
        if id_at(o, "component") == id &&
          holding(id_at(o, "id")) is Some(holder) {
          refuse(
            "the rigid group of `\{text_at(holder, "name")}` holds this component with the rest of it: unlock that one",
          )
        }
      }
      if tree.keeper("components", id) is Some(_) ||
        occurrences.any(o => {
          tree.within(id_at(o, "component"), id) && kept(id_at(o, "id"))
        }) {
        refuse(
          "its components are where a linked design has them: Break Link (component.break_link) first",
        )
      }
      refuse("nothing holds this component's contents together")
    }
    let of_gone = value => whole(Some(value)) is Some(j) && gone.contains(j)
    if own is Some(own) {
      let group = id_at(own, "id")
      keep_items(assembly, "rigid_groups", g => {
        !(g is Object(g) && id_at(g, "id") == group)
      })
    }
    keep_items(assembly, "joints", j => {
      !(j is Object(j) && gone.contains(id_at(j, "id")))
    })
    keep_items(assembly, "links", l => {
      !(l is Object(l) &&
      (gone.contains(id_at(l, "a")) || gone.contains(id_at(l, "b"))))
    })
    for group in objects(tree.root, "timeline_groups") {
      keep_items(group, "joints", j => !of_gone(j))
    }
    if assembly.is_empty() {
      tree.root.remove("assembly")
    }
    tree.forget_columns(c => {
      whole(c.get("suppress_joint")) is Some(j) && gone.contains(j)
    })
  })
}

///|
/// The face a sketch's plane is built on, beneath an offset, a flip or an angle.
fn face_under(plane : Json?) -> (Map[String, Json], Map[String, Json])? {
  let mut at = plane
  for _ in 0..<MAX_DEPTH {
    guard at is Some(Object(fields)) else { return None }
    match text_at(fields, "type") {
      "offset" | "flipped" | "at_angle" | "through_point" =>
        at = fields.get("base")
      "face" => {
        guard fields.get("anchor") is Some(Object(anchor)) else { return None }
        return Some((fields, anchor))
      }
      _ => return None
    }
  }
  None
}

///|
fn path_at(fields : Map[String, Json], name : String) -> Array[UInt64] {
  items_in(fields, name).filter_map(id => whole(Some(id)))
}

///|
fn moved_vector(
  value : Json?,
  change : (@values.Vec3) -> @values.Vec3,
) -> Json? {
  guard value is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) else {
    return value
  }
  let v = change({ x, y, z, })
  Some(Json::array([v.x, v.y, v.z].map(c => Json::number(c))))
}

///|
/// Give sketches to a component as they are, by their own coordinates; one on a face stays on it.
pub fn move_sketches(
  model : @build.Model,
  sketches : Array[UInt64],
  to : UInt64,
) -> Unit raise @timeline.Refused {
  edit(model, tree => {
    tree.need_component(to)
    if sketches.is_empty() {
      refuse("`sketches` must list sketches")
    }
    for id in sketches {
      guard tree.features().iter().find_first(f => id_at(f, "id") == id)
        is Some(f) &&
        text_at(f, "type") == "sketch" else {
        refuse("no sketch `\{id}`")
      }
      tree.give_sketch(f, to)
    }
  })
}

///|
/// A sketch is `to`'s from now on.
fn Tree::give_sketch(
  tree : Tree,
  f : Map[String, Json],
  to : UInt64,
) -> Unit raise @timeline.Refused {
  let from = id_at(f, "component")
  if from == to {
    return
  }
  if face_under(f.get("plane")) is Some((face, anchor)) {
    let path = if to == id_at(anchor, "component") {
      path_at(anchor, "path")
    } else {
      tree.first_path(to)
    }
    guard tree.along(path) is Some((_, there)) && there.inverse() is Some(back) else {
      refuse("the component's placement can't be inverted")
    }
    if tree.along(path_at(anchor, "author_path")) is Some((author, here)) &&
      author == from {
      let place = back.times(here)
      if place != @joints.Mat::identity() {
        if f.get("plane") is Some(Object({ "type": "at_angle", .. })) {
          refuse(
            "\{text_at(f, "name")} stands at an angle to its face: it can't go to a component that stands elsewhere here yet",
          )
        }
        if moved_vector(face.get("at"), p => place.point(p)) is Some(at) {
          face["at"] = at
        }
        if face.get("plane") is Some(Object(plane)) {
          if moved_vector(plane.get("origin"), p => place.point(p)) is Some(o) {
            plane["origin"] = o
          }
          for axis in ["x_dir", "y_dir"] {
            if moved_vector(plane.get(axis), v => place.vector(v)) is Some(v) {
              plane[axis] = v
            }
          }
        }
      }
    }
    anchor["author_path"] = Json::array(path.map(id_json))
  }
  if to == 0 {
    f.remove("component")
  } else {
    f["component"] = id_json(to)
  }
}

///|
/// Give each of the sketches that is drawn on a face of a component's body to that component, all
/// sketches where none are named. Those that went, and those that stay with the reason.
pub fn sketches_to_parts(
  model : @build.Model,
  sketches : Array[UInt64]?,
) -> (Array[UInt64], Array[(UInt64, String)]) raise @timeline.Refused {
  edit(model, tree => {
    let drawn = tree.features().filter(f => text_at(f, "type") == "sketch")
    for id in sketches.unwrap_or([]) {
      if !drawn.any(f => id_at(f, "id") == id) {
        if tree.features().any(f => id_at(f, "id") == id) {
          refuse("no sketch `\{id}`")
        }
        refuse("no feature `\{id}`")
      }
    }
    let moves = []
    let stay = []
    for f in drawn {
      let id = id_at(f, "id")
      if sketches.map(s => s.contains(id)).unwrap_or(true) {
        match tree.part_under(f) {
          Ok(part) => moves.push((f, part))
          Err(why) => stay.push((id, why))
        }
      }
    }
    for one in moves {
      tree.give_sketch(one.0, one.1)
    }
    (moves.map(one => id_at(one.0, "id")), stay)
  })
}

///|
/// The component whose face a sketch is on, or why it stays where it is.
fn Tree::part_under(
  self : Tree,
  f : Map[String, Json],
) -> Result[UInt64, String] {
  let mut at = f.get("plane")
  while at is Some(Object(fields)) &&
        text_at(fields, "type")
        is ("offset" | "flipped" | "at_angle" | "through_point") {
    at = fields.get("base")
  }
  guard at is Some(Object({ "type": "face", .. } as face)) else {
    return Err("not on a face")
  }
  guard face.get("anchor") is Some(Object(anchor)) else {
    return Err(
      "its face has no exact attachment (a sheet metal panel, or picked before exact attachments)",
    )
  }
  let part = id_at(anchor, "component")
  if part == 0 {
    return Err("on a body of the design itself, not of a part")
  }
  if self.component(part) is None {
    return Err("its face's part is no longer in the design")
  }
  if part == id_at(f, "component") {
    return Err("already in its part")
  }
  Ok(part)
}

///|
/// The names of bodies a feature works on.
fn input_bodies(f : Map[String, Json]) -> Set[String] {
  let out = Set([])
  for name in ["bodies", "tools", "targets", "participants"] {
    for body in items_in(f, name) {
      if body is String(body) {
        out.insert(body)
      }
    }
  }
  for name in ["body", "target", "tool"] {
    if f.get(name) is Some(String(body)) && body != "" {
      out.insert(body)
    }
  }
  out
}

///|
/// Give features, sketches among them, to a component, with the bodies they make. All stays where
/// it is in the world and in the timeline. The names of the bodies that went along.
pub fn move_features(
  model : @build.Model,
  features : Array[UInt64],
  to : UInt64,
) -> Array[String] raise @timeline.Refused {
  @timeline.changing(model, () => {
    let tree = { root: model.design.root(), }
    tree.need_component(to)
    tree.free_component(to)
    tree.holds_nothing(to)
    if features.is_empty() || features.length() > 1000 {
      refuse("`features` must list 1…1000 features")
    }
    if model.marker() < model.features().length() {
      refuse("finish timeline rollback before moving features")
    }
    let all = tree.features()
    for id in features {
      if !all.any(f => id_at(f, "id") == id) {
        refuse("no feature `\{id}`")
      }
    }
    let moved = all.filter(f => {
      features.contains(id_at(f, "id")) && id_at(f, "component") != to
    })
    if moved.is_empty() {
      refuse("already in that component")
    }
    let moving = Set::from_iter(moved.iter().map(f => id_at(f, "id")))
    let there = tree.place_in(to, 0)
    let owners : Map[UInt64, UInt64] = Map([])
    for f in all {
      owners[id_at(f, "id")] = id_at(f, "component")
    }
    for f in moved {
      let from = id_at(f, "component")
      for component in [from, to] {
        if component != 0 && tree.places(component, 2).length() > 1 {
          refuse(
            "a component placed more than once can't take part in this move",
          )
        }
      }
      if text_at(f, "type") == "body_transfer" {
        refuse("a recorded body transfer can't be moved")
      }
      if tree.place_in(from, 0) != there {
        refuse(
          "\{text_at(f, "name")} would go to a component that stands elsewhere than its own: this port can't move a feature there yet, but it can move its bodies",
        )
      }
    }
    let bodies : Set[String] = Set([])
    for result in model.features() {
      if moving.contains(result.id) {
        for body in result.after {
          if body.feature == result.id {
            bodies.insert(body.name)
          }
        }
      }
    }
    for name in ["body_components", "body_offsets"] {
      if tree.root.get(name) is Some(Object(of)) &&
        bodies.iter().any(b => of.contains(b)) {
        refuse(
          "a body that was transferred between components can't be moved with its features",
        )
      }
    }
    for f in all {
      let inputs = input_bodies(f)
      let along = inputs.iter().filter(b => bodies.contains(b)).count()
      if along > 0 && along < inputs.length() {
        refuse(
          "\{text_at(f, "name")} works on bodies that would be split between components",
        )
      }
    }
    let (worked, left_out) = @timeline.standing(model)
    let after = id => {
      if moving.contains(id) {
        to
      } else {
        owners.get(id).unwrap_or(0)
      }
    }
    let path = tree.first_path(to).map(id_json)
    for f in all {
      let id = id_at(f, "id")
      let name = text_at(f, "name")
      let goes = moving.contains(id)
      let own = id_at(f, "component")
      // Paths that name a placement of a body or a sketch would have to follow.
      let mut placed = false
      let (face, rest) = match
        (text_at(f, "type"), face_under(f.get("plane"))) {
        ("sketch" | "construction_plane", Some((_, anchor))) => {
          let others = f.copy()
          others.remove("plane")
          (Some(anchor), others)
        }
        _ => (None, f)
      }
      each_path(Json::object(rest), _ => placed = true)
      if placed && (goes || input_bodies(f).iter().any(b => bodies.contains(b))) {
        refuse(
          "\{name} names a placement of what it works on: it can't take part in this move here yet",
        )
      }
      if crosses(f, after, bodies, moving) {
        refuse(
          "\{name} takes over lines from what would be in another component: it can't take part in this move here yet",
        )
      }
      if face is Some(anchor) {
        if bodies.contains(anchor_body(anchor)) {
          anchor["path"] = Json::array(path)
          anchor["component"] = id_json(to)
        }
        if goes {
          anchor["author_path"] = Json::array(path)
        }
      }
      if matrix(f, "profile_frame") is Some(frame) {
        guard profile_sketch(f) is Some(sketch) else {
          refuse(
            "\{name} is made of things of several components: it can't take part in this move here yet",
          )
        }
        if (goes || moving.contains(sketch)) && owners.get(sketch) is Some(was) {
          let now = after(sketch)
          let mine = if goes { to } else { own }
          let mut next = frame
          if tree.place_in(was, tree.shared(own, was)).inverse() is Some(undo) {
            let made = tree
              .place_in(now, tree.shared(mine, now))
              .times(undo.times(frame))
            if made.is_placement() {
              next = made
            }
          }
          if now == mine && next == @joints.Mat::identity() {
            f.remove("profile_frame")
          } else {
            f["profile_frame"] = matrix_json(next)
          }
        }
      }
      if goes {
        if to == 0 {
          f.remove("component")
        } else {
          f["component"] = id_json(to)
        }
      }
    }
    model.design.take_root(tree.root)
    check_unbroken(model, worked, left_out, "moving")
    bodies.to_array()
  })
}

///|
fn anchor_body(anchor : Map[String, Json]) -> String {
  match anchor.get("target") {
    Some(Object(target)) => text_at(target, "body")
    _ => ""
  }
}

///|
/// Whether a link of the sketch that takes part in the move leads from one component into another
/// after it, or names a placement.
fn crosses(
  f : Map[String, Json],
  after : (UInt64) -> UInt64,
  bodies : Set[String],
  moving : Set[UInt64],
) -> Bool {
  guard f.get("sketch") is Some(Object(sketch)) else { return false }
  let goes = moving.contains(id_at(f, "id"))
  objects(sketch, "links").any(link => {
    let source = match link.get("source") {
      Some(Object(source)) => source
      _ => Map([])
    }
    let (its, apart) = if whole(source.get("sketch")) is Some(id) {
      (moving.contains(id), after(id) != after(id_at(f, "id")))
    } else if source.get("body") is Some(String(body)) {
      (bodies.contains(body), bodies.contains(body) != goes)
    } else {
      (false, true)
    }
    (goes || its) &&
    (
      apart ||
      !items_in(link, "sketch_placements").is_empty() ||
      link.get("placement") is Some(Object(_))
    )
  })
}
