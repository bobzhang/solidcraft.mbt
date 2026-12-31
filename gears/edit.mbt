// A gear with other values: its teeth are built again, its component, placement and joints stay.
// Ported from `edit` of `crates/engine/src/cmd/gears.rs`.

///|
/// The values `gear.edit` may be given.
let values : ReadOnlyArray[String] = [
  "module", "teeth", "pressure_angle", "face_width", "profile_shift", "backlash",
  "flank_points", "internal", "rim_thickness", "bore_diameter", "bore_offset", "helix_angle",
  "double_helical", "clearance", "backlash_direction",
]

///|
/// The values of the gear `component` is, with the names `gear.insert` has for them: what a form
/// starts from. None for a component that isn't a gear.
pub fn saved_values(
  model : @build.Model,
  component : UInt64,
) -> Map[String, Json]? raise @timeline.Refused {
  guard root_of(model).get("gears") is Some(Object(gears)) &&
    gears.get(component.to_string()) is Some(Object(was)) else {
    return None
  }
  let asked : Map[String, Json] = Map([])
  for name in values {
    asked[name] = match name {
      "backlash_direction" =>
        if was.get("backlash_thicker") is Some(True) {
          "thicker"
        } else {
          "thinner"
        }
      "internal" | "double_helical" => was.get(name).unwrap_or(false)
      "clearance" => was.get(name).unwrap_or(0.25)
      _ => was.get(name).unwrap_or(0)
    }
  }
  Some(asked)
}

///|
/// Give a gear other values. `asked` has those that change, named as for `insert_gear`; the others
/// stay. Steps made on the gear after it was inserted are kept when they are holes drilled at a
/// position in a straight external gear without an axle hole; under others the edit is refused.
pub fn edit_gear(
  model : @build.Model,
  component : UInt64,
  asked : Map[String, Json],
) -> Gear raise @timeline.Refused {
  guard saved_values(model, component) is Some(was) else {
    refuse("that component is not a gear")
  }
  let merged = was.copy()
  let absent = (name : String) => asked.get(name) is (None | Some(Null))
  for name in values {
    if !absent(name) {
      merged[name] = asked[name]
    }
  }
  // Turned inside out, a gear loses what only the other kind has, unless that is given too.
  if merged["internal"] is True {
    if absent("profile_shift") {
      merged["profile_shift"] = 0
    }
    if absent("double_helical") {
      merged["double_helical"] = false
    }
    if absent("bore_diameter") {
      merged["bore_diameter"] = 0
    }
  } else if absent("rim_thickness") {
    merged["rim_thickness"] = 0
  }
  let (teeth, extent) = gear_of(merged)
  teeth.outline() |> ignore
  let occurrence = occurrence_of(model, component)
  let (was_teeth, was_extent) = gear_of(was)
  if same_record((teeth, extent), (was_teeth, was_extent)) {
    return Gear::new(teeth, component, occurrence, name_of(model, component))
  }
  @timeline.changing(model, () => {
    model.update()
    let before = troubles(model)
    let own = steps_of(model, component)
    let first = if own is [first, ..] { first.id } else { 0 }
    let expected = recipe(was_teeth, was_extent, first)
    if own.length() < expected.length() {
      refuse("one of this gear's original features is missing")
    }
    let ids = []
    for i, step in expected {
      if own[i].kind != step.kind {
        refuse("expected the gear's \{step.kind} in place of `\{own[i].name}`")
      }
      ids.push(own[i].id)
    }
    let extra = own[ids.length():].to_owned()
    for step in steps(model) {
      if step.component != component && ids.any(id => step.is_on(id)) {
        refuse(
          "`\{step.name}` is built on this gear's sketches; edit it by hand, or insert a new gear",
        )
      }
    }
    if extra.is_empty() {
      rebuild(
        model,
        component,
        own,
        (teeth, extent),
        teeth.internal == was_teeth.internal,
      )
    } else {
      keep_holes(
        model,
        own[:ids.length()].to_owned(),
        extra,
        expected,
        (teeth, extent),
      )
    }
    let root = model.design.root()
    record(root, component, teeth, extent)
    // A name the user chose stays; the default one follows the values.
    if root.get("components") is Some(Array(components)) {
      root["components"] = Json::array(
        components.map(c => {
          if c is Object({ "id": id, "name": String(name), .. } as c) &&
            whole64(id) == Some(component) &&
            name == gear_name(was_teeth) {
            let c = c.copy()
            c["name"] = Json::string(gear_name(teeth))
            Json::object(c)
          } else {
            c
          }
        }),
      )
    }
    model.design.take_root(root)
    build_up(model)
    for step in extra {
      match model.features().iter().find_first(f => f.id == step.id) {
        None => refuse("`\{step.name}` is past the timeline marker")
        Some({ outcome: Failed(why), .. }) =>
          refuse("cannot keep `\{step.name}`: \{why}")
        Some({ outcome: NotCovered(what), .. }) =>
          refuse("This port can't do that yet: \{what}.")
        Some({ outcome: Suppressed, .. }) =>
          refuse("cannot check the cut from `\{step.name}`")
        // A hole that misses the gear is no error, but it isn't kept either.
        Some({ notes: [_, ..] as notes, .. }) =>
          refuse("cannot keep `\{step.name}`: \{notes.join("; ")}")
        _ => ()
      }
    }
    for id, trouble in troubles(model) {
      if before.get(id) != Some(trouble) {
        refuse(trouble)
      }
    }
    Gear::new(teeth, component, occurrence, name_of(model, component))
  })
}

///|
fn same_record(a : (Teeth, Extent), b : (Teeth, Extent)) -> Bool {
  let text = (g : (Teeth, Extent)) => {
    let root : Map[String, Json] = Map([])
    record(root, 0, g.0, g.1)
    Json::object(root).stringify()
  }
  text(a) == text(b)
}

///|
/// Why steps of the design don't work, by step.
fn troubles(model : @build.Model) -> Map[UInt64, String] {
  let out = Map([])
  for f in model.features() {
    match f.outcome {
      Failed(why) => out[f.id] = "\{f.name}: \{why}"
      NotCovered(what) => out[f.id] = "This port can't do that yet: \{what}."
      _ => ()
    }
  }
  out
}

///|
fn root_of(model : @build.Model) -> Map[String, Json] raise @timeline.Refused {
  model.design.root() catch {
    e => refuse(@timeline.said(e))
  }
}

///|
fn occurrence_of(
  model : @build.Model,
  component : UInt64,
) -> UInt64 raise @timeline.Refused {
  for o in items(root_of(model), "occurrences") {
    if o is Object({ "component": of, "id": id, .. }) &&
      whole64(of) == Some(component) {
      return whole64(id).unwrap_or(0)
    }
  }
  0
}

///|
fn items(of : Map[String, Json], name : String) -> Array[Json] {
  if of.get(name) is Some(Array(items)) {
    items
  } else {
    []
  }
}

///|
fn whole64(value : Json) -> UInt64? {
  match value {
    Number(x, ..) if x >= 0.0 && x < 9.0e15 && x.floor() == x =>
      Some(x.to_uint64())
    _ => None
  }
}

///|
/// A step of the timeline as it is saved.
priv struct Step {
  id : UInt64
  kind : String
  name : String
  component : UInt64
  fields : Map[String, Json]
}

///|
/// The steps of the design, in order.
fn steps(model : @build.Model) -> Array[Step] raise @timeline.Refused {
  items(root_of(model), "features").filter_map(f => {
    guard f is Object(fields) else { return None }
    let id = name => fields.get(name).bind(whole64).unwrap_or(0)
    let text = name => {
      if fields.get(name) is Some(String(text)) {
        text
      } else {
        ""
      }
    }
    Some({
      id: id("id"),
      kind: text("type"),
      name: text("name"),
      component: id("component"),
      fields,
    })
  })
}

///|
fn steps_of(
  model : @build.Model,
  component : UInt64,
) -> Array[Step] raise @timeline.Refused {
  steps(model).filter(step => step.component == component)
}

///|
/// The fields of a step that name sketches it is made from.
let sketch_fields : ReadOnlyArray[String] = [
  "sketch", "path_sketch", "guide_sketch", "rail_sketch", "profile", "sketches",
  "sections", "points", "path", "guides", "rails", "profiles", "line", "centerline",
  "axis",
]

///|
/// Whether it is made from the sketch `id`.
fn Step::is_on(self : Step, id : UInt64) -> Bool {
  if self.kind == "sketch" {
    return false
  }
  fn names(value : Json) -> Bool {
    match value {
      Object(fields) =>
        fields
        .iter()
        .any(entry => {
          (entry.0.has_suffix("sketch") && whole64(entry.1) == Some(id)) ||
          names(entry.1)
        })
      Array(items) => items.any(names)
      _ => false
    }
  }

  sketch_fields
  .iter()
  .any(name => {
    match self.fields.get(name) {
      Some(Number(_) as n) =>
        name.has_suffix("sketch") && whole64(n) == Some(id)
      Some(Array(items)) if name == "sketches" =>
        items.any(n => whole64(n) == Some(id) || names(n))
      Some(value) => names(value)
      None => false
    }
  })
}

///|
/// The fields of a step that aren't of its kind (`Feature` of `crates/doc/src/document.rs`).
let of_any_kind : ReadOnlyArray[String] = [
  "id", "name", "suppressed", "body_names", "requested_body_names", "param_names",
  "component", "started_component", "edge_refs", "edge_names", "face_names", "plain_face_names",
  "piece_face_names", "participants", "shell_piece_order", "kernel_piece_order",
  "least_face_piece_order", "name_kept_by", "section_face_order", "plate_face_history",
  "closed_surface_models", "pattern_names_in_order", "made_component", "link_faces",
  "link_threads", "touching", "keep_removed", "kept_names", "requested_kept_names",
  "split_names", "profile_frame",
]

///|
/// The steps a gear is made of, as a design would save them. A gear that is one sketch and one
/// extrusion has its extrusion on the sketch `profile`.
fn recipe(
  teeth : Teeth,
  extent : Extent,
  profile : UInt64,
) -> Array[Step] raise {
  let blank =
    #|{"format":"solidcraft/99","name":"Gear","units":"mm","next_id":1,"params":[],"components":[],"occurrences":[],"features":[]}
  let model = @build.Model::open(@utf8.encode(blank))
  let work : Work = { model, component: 0, made: [], }
  work.gear(teeth, extent)
  let made = steps(model)
  if made is [{ kind: "sketch", .. }, { kind: "extrude", fields, .. }] {
    fields["sketch"] = id_json(profile)
  }
  made
}

///|
fn Step::definition(self : Step) -> Map[String, Json] {
  let out = Map([])
  for name, value in self.fields {
    if !of_any_kind.contains(name) {
      out[name] = value
    }
  }
  out
}

///|
/// Take the old steps out and build the gear with new ones in their place.
fn rebuild(
  model : @build.Model,
  component : UInt64,
  own : Array[Step],
  gear : (Teeth, Extent),
  same_side : Bool,
) -> Unit raise {
  let ids = own.map(step => step.id)
  let held = Held::of(model, ids)
  let names = counted_names(model, own)
  let drawn = drawings(model, own)
  for step in own.rev_iter() {
    // A sketch may have gone with its extrusion.
    if !steps(model).any(s => s.id == step.id) {
      continue
    }
    for gone in model.design.delete_feature(step.id) {
      if !ids.contains(gone) {
        refuse(
          "removing the old teeth would also remove feature \{gone}, which is not the gear's own",
        )
      }
    }
  }
  // The new body takes a name no body had, as one made after a deletion does.
  if !names.is_empty() {
    let root = model.design.root()
    root["reserved_body_names"] = Json::array(names.map(n => Json::string(n)))
    model.design.take_root(root)
  }
  // A projection of an edge or a face of the old teeth has lost it.
  for step in steps(model) {
    if step.fields.get("sketch") is Some(Object(sketch)) &&
      items(sketch, "links").any(link => projects(link, ids)) {
      refuse(
        "`\{step.name}` projects an edge or a face of this gear, which is made anew: delete the projection, and project it again after the edit",
      )
    }
  }
  let work : Work = { model, component, made: [], }
  work.gear(gear.0, gear.1)
  let made = steps_of(model, component)
  let into = same_kinds(own, made)
  held.put_back(model, into)
  if same_side && own.iter().zip(made.iter()).all(p => p.0.kind == p.1.kind) {
    follow(model, into, drawn, drawings(model, made))
  }
}

///|
/// Whether a sketch's link holds a name of a face or an edge that one of the steps made.
fn projects(link : Json, ids : Array[UInt64]) -> Bool {
  guard link is Object(link) else { return false }
  fn holds(value : Json) -> Bool {
    match value {
      String(name) => ids.any(id => name.contains("F\{id}:"))
      Array(items) => items.any(holds)
      _ => false
    }
  }

  ["face_name", "edge_name", "vertex_name", "curve_edges", "omit_edges"].any(name => {
    link.get(name) is Some(value) && holds(value)
  })
}

///|
/// The names no new body takes: those kept already and those like `Body1` of the steps' bodies.
fn counted_names(
  model : @build.Model,
  own : Array[Step],
) -> Array[String] raise @timeline.Refused {
  let out = Set([])
  let texts = (list : Array[Json], keep : (String) -> Bool) => {
    for item in list {
      if item is String(name) && keep(name) {
        out.insert(name)
      }
    }
  }
  texts(items(root_of(model), "reserved_body_names"), _ => true)
  for step in own {
    texts(items(step.fields, "body_names"), name => {
      name.strip_prefix("Body") is Some(digits) &&
      !digits.is_empty() &&
      digits.iter().all(c => c is ('0'..<='9'))
    })
  }
  let out = out.to_array()
  out.sort_by((a, b) => a.lexical_compare(b))
  out
}

///|
/// Which of `new` stands for each of `old`: the n-th step of a kind for the n-th of that kind.
fn same_kinds(old : Array[Step], new : Array[Step]) -> Map[UInt64, UInt64] {
  let out = Map([])
  let taken : Map[String, Int32] = Map([])
  for step in old {
    let n = taken.get(step.kind).unwrap_or(0)
    if new.filter(s => s.kind == step.kind).get(n) is Some(made) {
      out[step.id] = made.id
    }
    taken[step.kind] = n + 1
  }
  out
}

///|
/// What one of the steps' sketches draws: how many points, which curves in which order, and the
/// steps made from it. Faces have the names of the curves, so a name means the same face of two
/// builds only when these are equal.
priv struct Drawing {
  sketch : UInt64
  points : Int32
  curves : Array[(String, String)]
  users : Array[UInt64]
}

///|
fn drawings(
  model : @build.Model,
  own : Array[Step],
) -> Array[Drawing] raise @timeline.Refused {
  let all = steps(model)
  own.filter_map(step => {
    guard step.kind == "sketch" &&
      step.fields.get("sketch") is Some(Object(sketch)) else {
      return None
    }
    let text = (c : Map[String, Json], name : String) => {
      if c.get(name) is Some(String(text)) {
        text
      } else {
        ""
      }
    }
    Some({
      sketch: step.id,
      points: items(sketch, "points").length(),
      curves: items(sketch, "curves").map(c => {
        if c is Object(c) {
          (text(c, "id"), text(c, "type"))
        } else {
          ("", "")
        }
      }),
      users: all.filter(s => s.is_on(step.id)).map(s => s.id),
    })
  })
}

///|
/// Change only the outline and the length of the extrusion, for the holes drilled into the gear.
fn keep_holes(
  model : @build.Model,
  own : Array[Step],
  extra : Array[Step],
  expected : Array[Step],
  gear : (Teeth, Extent),
) -> Unit raise {
  for step in extra {
    if step.kind != "hole" || step.fields.contains("points") {
      refuse(
        "cannot rebuild the gear under `\{step.name}`: only holes drilled at a position are supported",
      )
    }
  }
  let (teeth, extent) = gear
  guard own is [profile, solid] &&
    !teeth.internal &&
    extent.bore == 0.0 &&
    extent.helix == 0.0 else {
    refuse(
      "keeping `\{extra[0].name}` needs a straight external gear without a built-in bore before and after the edit",
    )
  }
  for i, step in own {
    if !same(
        Json::object(step.definition()),
        Json::object(expected[i].definition()),
      ) {
      refuse(
        "`\{step.name}` no longer matches the saved gear; rebuilding it would overwrite an edit",
      )
    }
  }
  check_picks(model, profile.id, solid.id)
  let made = recipe(teeth, extent, profile.id)
  let root = model.design.root()
  root["features"] = Json::array(
    items(root, "features").map(f => {
      guard f is Object({ "id": id, .. } as fields) &&
        own.search_by(s => whole64(id) == Some(s.id)) is Some(i) else {
        return f
      }
      let fields = fields.copy()
      let definition = made[i].definition()
      for name in own[i].definition().keys() {
        if !definition.contains(name) {
          fields.remove(name)
        }
      }
      for name, value in definition {
        fields[name] = value
      }
      Json::object(fields)
    }),
  )
  model.design.take_root(root)
}

///|
/// Whether two saved values are equal, numbers by their value.
fn same(a : Json, b : Json) -> Bool {
  match (a, b) {
    (Number(a, ..), Number(b, ..)) => a == b
    (Array(a), Array(b)) =>
      a.length() == b.length() &&
      a.iter().zip(b.iter()).all(p => same(p.0, p.1))
    (Object(a), Object(b)) =>
      a.length() == b.length() &&
      a.iter().all(e => b.get(e.0) is Some(other) && same(e.1, other))
    (a, b) => a == b
  }
}
