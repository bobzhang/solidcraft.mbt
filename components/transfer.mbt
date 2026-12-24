// Bodies and sketches given to another component, where they stay in the world. Ported from
// `crates/engine/src/cmd/component_transfer.rs` and `copy_bodies` of `component.rs` beside it.

///|
fn body_in(
  model : @build.Model,
  name : String,
) -> @build.Body raise @timeline.Refused {
  guard model.own_bodies().iter().find_first(b => b.name == name) is Some(body) else {
    refuse("no body `\{name}`")
  }
  body
}

///|
/// What can be said against moving these bodies before any is.
fn check_bodies(
  model : @build.Model,
  names : Array[String],
) -> Unit raise @timeline.Refused {
  if names.is_empty() ||
    names.length() > 1000 ||
    Set::from_array(names).length() < names.length() {
    refuse("bodies must list 1..1000 distinct existing definition bodies")
  }
  if model.marker() < model.features().length() {
    refuse("finish timeline rollback before transferring bodies")
  }
  for name in names {
    body_in(model, name) |> ignore
  }
}

///|
/// The one placement of a component whose bodies are to stay where they are.
fn Tree::only_place(
  self : Tree,
  component : UInt64,
) -> @joints.Mat raise @timeline.Refused {
  match self.places(component, 2) {
    [(_, place)] => place
    _ =>
      refuse(
        "body transfer requires one source and destination placement; shared instances cannot preserve a unique world pose",
      )
  }
}

///|
/// Add the step that gives the body `name` to the component `to`, which stands at `there`. A
/// body of a component placed more than once moves from `at`, or else from the first placement.
fn transfer(
  model : @build.Model,
  name : String,
  to : UInt64,
  there : @joints.Mat,
  at? : Array[UInt64],
) -> UInt64 raise {
  let body = body_in(model, name)
  let from = body.component
  let tree = { root: model.design.root(), }
  if tree.root.get("body_offsets") is Some(Object(offsets)) &&
    offsets.contains(name) {
    refuse(
      "\{name} has a place of its own from the file it came in: it can't be moved to another component here yet",
    )
  }
  let here = match at {
    Some(path) => {
      guard tree.along(path) is Some((component, place)) && component == from else {
        refuse("`from_path` is no placement")
      }
      place
    }
    None => {
      let path = tree.first_path(from)
      match tree.along(path) {
        Some((component, place)) if component == from => place
        _ => tree.only_place(from)
      }
    }
  }
  guard there.inverse() is Some(back) else {
    refuse("destination frame is not invertible")
  }
  let place = back.times(here)
  if !place.is_placement() {
    refuse("body transfer exceeds supported rigid coordinate range")
  }
  // The look it had from its component goes with it.
  if tree.root.get("appearances") is Some(Object(looks)) &&
    looks.get("components") is Some(Object(of)) &&
    of.get(from.to_string()) is Some(look) {
    let bodies = match looks.get("bodies") {
      Some(Object(bodies)) => bodies
      _ => {
        let bodies = Map([])
        looks["bodies"] = Json::object(bodies)
        bodies
      }
    }
    if !bodies.contains(name) {
      bodies[name] = look
      model.design.take_root(tree.root)
    }
  }
  let fields : Map[String, Json] = {
    "bodies": Json::array([Json::string(name)]),
    "from": id_json(from),
    "to": id_json(to),
    "transform": matrix_json(place),
  }
  if to != 0 {
    fields["component"] = id_json(to)
  }
  model.design.add_feature({
    kind: "body_transfer",
    title: "BodyTransfer",
    fields,
    inputs: 0,
    bodies: 0,
  })
}

///|
/// Show the copy of a body as the body itself: its look, its lines, whether it adds mass, and
/// the shape it is simulated with.
fn copy_look(
  model : @build.Model,
  name : String,
  copy : String,
) -> Unit raise @design.DesignError {
  let root = model.design.root()
  let same = (named : Map[String, Json]) => {
    if named.get(name) is Some(value) {
      named[copy] = value
    }
  }
  if root.get("appearances") is Some(Object({ "bodies": Object(looks), .. })) {
    same(looks)
  }
  if root.get("collision_shapes") is Some(Object(shapes)) {
    same(shapes)
  }
  for list in ["edgeless_bodies", "triangle_edge_bodies", "massless_bodies"] {
    if root.get(list) is Some(Array(names)) &&
      names.contains(Json::string(name)) {
      names.push(Json::string(copy))
    }
  }
  model.design.take_root(root)
}

///|
/// Build the design with the new steps, which must all have done their work.
fn finish(model : @build.Model, steps : Array[UInt64]) -> Unit raise {
  model.update()
  model.set_marker(model.features().length())
  for result in model.features() {
    if steps.contains(result.id) {
      match result.outcome {
        Failed(why) => refuse(why)
        NotCovered(what) =>
          refuse("\{result.name} can't be done here yet: \{what}")
        _ => ()
      }
    }
  }
}

///|
/// One new component for each body, in the active one and named after it; the body goes into it
/// and stays where it is in the world. The components' ids, in the order of the bodies.
pub fn from_bodies(
  model : @build.Model,
  active : Active,
  bodies : Array[String],
) -> Array[UInt64] raise @timeline.Refused {
  @timeline.changing(model, () => {
    check_bodies(model, bodies)
    let tree = { root: model.design.root(), }
    tree.free_component(active.component)
    tree.holds_nothing(active.component)
    let made = bodies.map(name => {
      tree.add_placed(Some(name), active.component).0
    })
    let places = made.map(id => tree.only_place(id))
    model.design.take_root(tree.root)
    let steps = []
    for i, name in bodies {
      steps.push(transfer(model, name, made[i], places[i]))
    }
    finish(model, steps)
    made
  })
}

///|
/// Give bodies to a component; they stay where they are in the world. One placed more than once
/// gets them in all its places, by the one of `path` or the active one.
pub fn move_bodies(
  model : @build.Model,
  active : Active,
  bodies : Array[String],
  to : UInt64,
  path? : Array[UInt64],
  from_path? : Array[UInt64],
) -> Unit raise @timeline.Refused {
  @timeline.changing(model, () => {
    check_bodies(model, bodies)
    let tree = { root: model.design.root(), }
    tree.need_component(to)
    tree.free_component(to)
    tree.holds_nothing(to)
    let (_, there) = tree.placed_by(to, active, path, "component_path")
    let steps = []
    for name in bodies {
      steps.push(transfer(model, name, to, there, at?=from_path))
    }
    finish(model, steps)
  })
}

///|
/// Copies of bodies in a component, each where its body is in the world. `bodies` are named as
/// their components have them, with the placement each is copied at when it isn't the first. The
/// names of the copies.
pub fn copy_bodies(
  model : @build.Model,
  active : Active,
  bodies : Array[(String, Array[UInt64]?)],
  to : UInt64,
  path? : Array[UInt64],
) -> Array[String] raise @timeline.Refused {
  @timeline.changing(model, () => {
    if bodies.is_empty() || bodies.length() > 1000 {
      refuse("`bodies` must list 1…1000 bodies")
    }
    if model.marker() < model.features().length() {
      refuse(
        "roll the history to its end first: bodies can only be copied there yet",
      )
    }
    let tree = { root: model.design.root(), }
    tree.need_component(to)
    tree.free_component(to)
    tree.holds_nothing(to)
    let (_, there) = tree.placed_by(to, active, path, "component_path")
    // By the component they are in and the placement they are copied at.
    let groups = Map([])
    for one in bodies {
      let (name, at) = one
      let from = body_in(model, name).component
      groups.get_or_init((from, at), () => []).push(name)
    }
    let keys = groups.keys().collect()
    keys.sort()
    let copies = []
    let steps = []
    let taken = Set::from_iter(model.own_bodies().iter().map(b => b.name))
    for key in keys {
      let (from, at) = key
      let names = groups[key]
      let made = names.map(name => {
        let copy = @design.copy_name(name, n => taken.contains(n))
        taken.insert(copy)
        copy
      })
      let strings = (list : Array[String]) => {
        Json::array(list.map(n => Json::string(n)))
      }
      let fields : Map[String, Json] = {
        "bodies": strings(names),
        "translate": ["0", "0", "0"],
        "copy_frames": Json::array(
          made.map(_ => matrix_json(@joints.Mat::identity())),
        ),
        "copy": true,
        "body_names": strings(made),
      }
      if from != 0 {
        fields["component"] = id_json(from)
      }
      steps.push(
        model.design.add_feature({
          kind: "move",
          title: "Move",
          fields,
          inputs: 3,
          bodies: made.length(),
        }),
      )
      for i, name in names {
        copy_look(model, name, made[i])
      }
      if from != to {
        model.update()
        model.set_marker(model.features().length())
        for name in made {
          steps.push(transfer(model, name, to, there, at?))
        }
      }
      copies.append(made)
    }
    finish(model, steps)
    copies
  })
}
