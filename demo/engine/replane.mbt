// The plane a sketch is asked for on, and a sketch of the design put on another one
// (`sketch.redefine`): what is drawn stays, and what is made from it goes along.

///|
/// The plane `asked` names, and as a design has it: `{"plane": "XY"}`, `{"construct": id}` or a flat
/// `face`.
fn plane_asked(
  s : Session,
  asked : Map[String, Json],
) -> (@values.Plane, Json) raise Unfit {
  match asked {
    { "plane": String(name), .. } => {
      guard @values.Plane::named(name) is Some(plane) else {
        raise Unfit("There is no plane \{name}.")
      }
      (plane, { "type": "origin", "name": Json::string(name) })
    }
    { "construct": id, .. } => {
      guard constructed(s, Some(Json::object(asked))) is Some((_, Plane(plane))) else {
        raise Unfit("A sketch needs a plane.")
      }
      (plane, { "type": "construction", "feature": id })
    }
    { "face": Object(_), .. } => face_plane(s, asked)
    _ => raise Unfit("No plane was given.")
  }
}

///|
/// The plane `offset` away from `base`.
fn beside(s : Session, base : Json, offset : String) -> Json {
  {
    "type": "offset",
    "base": base,
    "distance": Json::string(in_units(s, offset.trim().to_owned())),
  }
}

///|
/// Put a sketch on another plane: `sketch`, its id, the plane as `sketch_begin` takes it, and `flip`:
/// "x" or "y" turns it over about that axis of the plane, "no" leaves it, and without one it is turned
/// when it would face the other way than now.
#export_name("replane")
pub fn replane(text : String) -> String {
  let why = changed(s => put_on(s, text))
  if session.val is Some(s) {
    s.shown = s.model.bodies()
  }
  why
}

///|
/// As `replane`, for the page to show it: `untry` takes it back.
#export_name("try_replane")
pub fn try_replane(text : String) -> String {
  tried(s => put_on(s, text))
}

///|
fn put_on(s : Session, text : String) -> Unit raise {
  guard @json.parse(text) is Object({ "sketch": String(sketch), .. } as asked) else {
    raise Unfit("No sketch was given.")
  }
  let index_of = () => {
    s.model.features().search_by(f => f.id.to_string() == sketch)
  }
  guard index_of() is Some(index) else {
    raise Unfit("The step is not there any more.")
  }
  let { id, name, outcome, .. } = s.model.features()[index]
  let was = match outcome {
    Sketch(plane~, ..) => Some(plane)
    _ => None
  }
  let own = s.model.design.feature_fields(id)
  let home = own.get("component").map_or(0UL, file_id)
  // What comes after the sketch can't carry it.
  s.model.set_marker(index)
  let made_before = s.model.bodies()
  let asked = asked.copy()
  if asked.get("face") is Some(Object(picked)) {
    if home != 0 {
      raise Unfit(
        "This port can't do that yet: a sketch of a component on a face.",
      )
    }
    asked["face"] = Json::object(face_before(s, picked, made_before))
  }
  s.shown = made_before
  let later = match asked.get("construct") {
    Some(Number(at, ..)) => {
      let at = at.to_uint64()
      guard s.model.features().search_by(f => f.id == at) is Some(place) else {
        raise Unfit("That construction is not there any more.")
      }
      let of = s.model.design
        .feature_fields(at)
        .get("component")
        .map_or(0UL, file_id)
      if home != 0 && of != home {
        raise Unfit(
          "This port can't do that yet: a sketch of a component on a plane of another one.",
        )
      }
      if place > index {
        Some((at, place, s.model.features()[place].name))
      } else {
        None
      }
    }
    _ => None
  }
  s.model.set_marker(s.model.features().length())
  let (_, base) = plane_asked(s, asked)
  let base = match asked.get("offset") {
    Some(String(offset)) if !no_length(s, offset) => beside(s, base, offset)
    _ => base
  }
  let failed = () => {
    let out : Map[UInt64, String] = Map([])
    for f in s.model.features() {
      if f.outcome is Failed(why) {
        out[f.id] = why
      }
    }
    out
  }
  let had = failed()
  leave_face(s, id, own.get("plane"), base)
  let put = (plane : Json) => {
    let fields = s.model.design.feature_fields(id)
    fields["plane"] = plane
    if fields.get("sketch") is Some(Object(sketch)) &&
      sketch.get("view") is Some(Object(view)) {
      let view = view.copy()
      view.remove("no_plane_chosen")
      let sketch = sketch.copy()
      if view.is_empty() {
        sketch.remove("view")
      } else {
        sketch["view"] = Json::object(view)
      }
      fields["sketch"] = Json::object(sketch)
    }
    let inputs = if plane is Object({ "type": "offset", .. }) ||
      plane is Object({ "base": Object({ "type": "offset", .. }), .. }) {
      1
    } else {
      0
    }
    s.model.design.redefine_feature(id, {
      kind: "sketch",
      title: "",
      fields,
      inputs,
      bodies: 0,
    })
    s.model.update()
    guard index_of() is Some(at) else {
      raise Unfit("The step is not there any more.")
    }
    match s.model.features()[at].outcome {
      Sketch(plane~, ..) => plane
      Failed(why) if had.contains(id) => {
        ignore(why)
        raise Unfit("The sketch does not work: \{had.get_or_default(id, why)}")
      }
      Failed(why) => raise Unfit(why)
      NotCovered(what) => raise Unfit("This port can't do that yet: \{what}.")
      _ => raise Unfit("The sketch can't lie there.")
    }
  }
  // Where it is, when the plane needs nothing that comes later.
  let stays = later is None ||
    ({
      let before = s.model.design.copy()
      try {
        put(base) |> ignore
        true
      } catch {
        _ => {
          s.model.design.restore(before)
          s.model.update()
          false
        }
      }
    })
  if !stays && later is Some((after, place, called)) {
    // The sketch goes to just after the plane.
    if s.model.design.rolled_to() is Some(n) && index < n && place >= n {
      raise Unfit(
        "\{called} comes after \{name} in the timeline and after the history marker: move the marker past \{called} first.",
      )
    }
    let history = s.model.design.history()
    history.order.remove(index) |> ignore
    history.order.insert(place, id)
    s.model.design.take_history(history)
    s.model.update()
    let broken = failed()
    for f, why in broken {
      if f == id || had.contains(f) {
        continue
      }
      if f == after {
        raise Unfit(
          "\{called} uses \{name}, directly or through a step made from it, so \{name} can't go on \{called}.",
        )
      }
      let hurt = s.model
        .features()
        .iter()
        .find_first(k => k.id == f)
        .map_or("", k => k.name)
      raise Unfit(
        "\{called} comes after \{name} in the timeline, so \{name} would have to move after \{called}, and that breaks \{hurt} (\{why}). Move that step after \{called} first.",
      )
    }
  }
  let turned = (about_y : Bool) => {
    let out : Map[String, Json] = { "type": "flipped", "base": base }
    if about_y {
      out["about_y"] = true
    }
    Json::object(out)
  }
  match asked.get("flip") {
    Some(String("x")) => put(turned(false)) |> ignore
    Some(String("y")) => put(turned(true)) |> ignore
    Some(String("no")) => put(base) |> ignore
    _ => {
      let now = put(base)
      if was is Some(was) &&
        !asked.contains("face") &&
        dot(cross(was.x, was.y), cross(now.x, now.y)) < -1.0e-9 {
        put(turned(dot(now.y, was.y) > dot(now.x, was.x))) |> ignore
      }
    }
  }
}

///|
/// A face picked on a body as it is now, on that body as `made_before` has it.
fn face_before(
  s : Session,
  picked : Map[String, Json],
  made_before : Array[@build.Shown],
) -> Map[String, Json] raise Unfit {
  let (b, _) = body_of(s, Some(Json::object(picked)))
  guard picked.get("face") is Some(Number(index, ..)) &&
    b.faces.get(index.to_int()) is Some(face) else {
    raise Unfit("The picked face is not there any more.")
  }
  let late = "That face is made after the sketch in the timeline: pick one of a step before it."
  for body in made_before {
    if body.component == b.component &&
      body.path == b.path &&
      body.brep is Some(_) {
      for i, other in body.faces {
        if other.name == face.name {
          let out = picked.copy()
          out["body"] = Json::string(body.key)
          out["face"] = Json::number(i.to_double())
          return out
        }
      }
    }
  }
  raise Unfit(late)
}

///|
/// The outlines a sketch took from the face it lay on by itself stay where they are when it goes
/// to another plane.
fn leave_face(s : Session, id : UInt64, had : Json?, next : Json) -> Unit raise {
  guard anchor_of(had) is Some({ "target": Object(target), .. } as anchor) else {
    return
  }
  if anchor_of(Some(next)) is Some(other) &&
    other.get("target") is Some(Object(there)) &&
    ["body", "name", "origin_feature"]
    .iter()
    .all(k => there.get(k) == target.get(k)) &&
    other.get("component") == anchor.get("component") &&
    other.get("path") == anchor.get("path") {
    return
  }
  guard s.model.design.sketches.search_by(k => k.id == id) is Some(index) &&
    s.model.design.feature_fields(id).get("sketch") is Some(Object(saved)) else {
    return
  }
  let links = list_of(saved.get("links"))
  if links.is_empty() {
    return
  }
  let sketch = sketch_now(s, index)
  for link in links {
    if link
      is Object(
        {
          "auto_face": True,
          "id": String(link),
          "face_name": face,
          "source": source,
          ..
        },
      ) &&
      Some(face) == target.get("name") &&
      names_body(source, target.get("body")) {
      sketch.break_link(link) |> ignore
    }
  }
  s.model.design.write_sketch(index, sketch, Map([])) |> ignore
}

///|
fn names_body(source : Json, body : Json?) -> Bool {
  match source {
    Object({ "body": own, .. }) => Some(own) == body
    Object({ "face": Object({ "body": own, .. }), .. }) => Some(own) == body
    _ => false
  }
}

///|
/// The face a saved plane goes with.
fn anchor_of(plane : Json?) -> Map[String, Json]? {
  match plane {
    Some(Object({ "anchor": Object(anchor), .. })) => Some(anchor)
    Some(Object({ "type": "offset" | "flipped", "base": base, .. })) =>
      anchor_of(Some(base))
    _ => None
  }
}
