// The components of the design and their placements, for the page. Package components does the
// work.

///|
fn id_of(value : Json?) -> UInt64? {
  match value {
    Some(Number(id, ..)) if id >= 0 && id < 9007199254740992 =>
      Some(id.to_uint64())
    _ => None
  }
}

///|
fn places_in(value : Json?) -> Array[UInt64]? {
  guard value is Some(Array(ids)) else { return None }
  Some(ids.iter().filter_map(id => id_of(Some(id))).collect())
}

///|
fn three(
  value : Json?,
  other : (Double, Double, Double),
) -> (Double, Double, Double) {
  if value is Some(Array([Number(x, ..), Number(y, ..), Number(z, ..)])) {
    (x, y, z)
  } else {
    other
  }
}

///|
/// Change the components as `text` says, a JSON object. `act` is one of
/// - `create`: `name`, `parent` (else the active one), `activate` (else true), `grounded`, `virtual`
/// - `from_bodies`: `bodies`, each `{key}` or its name in its component
/// - `move_bodies`, `copy_bodies`: `bodies`, `component` (else the active one); one may be
///   `{name, path}` too
/// - `rename`: `component`, `name`
/// - `delete`: `occurrences` or `bodies`, each placement alone while its component has others;
///   `component`, all of it; answers `{occurrences: [{occurrence, name}], joints, origins,
///   components, features, failing: [{name, why}]}`, what went and which steps fail for it
/// - `color`: `component`, `color` [r, g, b] or none; `history`: `component`, `hidden`
/// - `place`: `occurrence`, `parent`, `by`, `in_place`
/// - `move`: `occurrence`, `by`, `origin`, `axis`, `angle` in degrees, `world`
/// - `align`: `occurrence`, `spots`, two places as `solid.align` picks them, the first on the part;
///   `same`: facing the same way
/// - `capture`: a step that moves parts from there on: `name`, `moves`, each as `move` but with
///   texts for `by`, `origin` and `angle`, which may name parameters, and `path`; `joints`, each
///   with `joint`, `values` in mm and radians, `exprs` in their place
/// - `mirror`: `occurrences` or `bodies`; `plane`: XY, XZ, YZ of the active component, `c:` and the
///   id of a construction plane, or a plane as designs save it, or `face`, a flat one, picked;
///   `opposite`: as new parts of the opposite hand; `along`: X, Y or Z, the part's own axis it is
///   turned over along; `follow` (else true); answers `{mirrored: [{source, occurrence, component,
///   name, axis}]}`
/// - `override`: `component`, and `mass` in kg with `com` [x, y, z] in mm and `inertia` [xx, yy, zz,
///   xy, xz, yz] in kg·m², both optional: what robot exports take for its bodies; without `mass`
///   it is taken away
/// - `paste_new`: an independent copy of a component, as copied.mbt says; the answer is JSON
/// - `count_mass`: `bodies`, `counted` false to leave them out of every mass
/// - `reparent`: `occurrence`, `parent`, `path`, `parent_path`
/// - `move_sketches`, `move_features`: `features`, `component`; `unlock`: `component`
/// - `break_link`: `component`; answers `{notes}`, what to say of it
/// - what `change_links` takes
/// - `sketches_to_parts`: `features`, all sketches when none are given; answers `{moved, stayed}`
/// - `ground`: `occurrence`, `on`
/// - `properties`: `component`, `set` {part_number, description, …} as `@components.set_properties`
///   takes it; `bom_type`: `occurrence`, `bom_type` or none; `next_color`: `component`
///
/// Ids are numbers. The answer is "" or what was made: `{component, occurrence}`,
/// `{components}` or `{bodies}`.
#export_name("component")
pub fn component(text : String) -> String {
  let mut out = ""
  let why = changed(shapes=false, s => out = change_components(s, text))
  if why != "" {
    return why
  }
  out
}

///|
/// As `component`, only for the page to show it: `untry` takes it back.
#export_name("try_component")
pub fn try_component(text : String) -> String {
  guard session.val is Some(s) else { return "No design is open." }
  let active = s.active
  let why = tried(shapes=false, s => change_components(s, text) |> ignore)
  s.active = active
  why
}

///|
/// Bodies as the page names them: by name in their component, `{name, path}` or `{key}`.
fn bodies_asked(
  s : Session,
  value : Json?,
) -> Array[(String, Array[UInt64]?)] raise Unfit {
  let out = []
  for b in list_of(value) {
    match b {
      String(name) => out.push((name, None))
      Object({ "key": String(key), .. }) => {
        guard s.shown.iter().find_first(b => b.key == key) is Some(b) else {
          raise Unfit("That body is not there any more.")
        }
        out.push((b.name, Some(b.path.copy())))
      }
      Object({ "name": String(name), .. } as b) =>
        out.push((name, places_in(b.get("path"))))
      _ => raise Unfit("Say which bodies.")
    }
  }
  out
}

///|
fn features(given : Map[String, Json]) -> Array[UInt64] {
  places_in(given.get("features")).unwrap_or([])
}

///|
fn change_components(s : Session, text : String) -> String raise {
  let mut out = ""
  guard @json.parse(text) is Object({ "act": String(act), .. } as given) else {
    raise Unfit("This is no change of the components.")
  }
  let id = (name : String) => id_of(given.get(name))
  let need = (name : String) => {
    guard id(name) is Some(id) else { raise Unfit("Say which \{name}.") }
    id
  }
  let says = (name : String) => given.get(name) == Some(Json::boolean(true))
  let ids = (list : Array[UInt64]) => {
    Json::array(list.map(id => Json::number(id.to_double())))
  }
  let bodies = bodies_asked(s, given.get("bodies"))
  let names = bodies.map(b => b.0)
  let to = id("component").unwrap_or(s.active.component)
  let model = s.model
  if change_links(s, act, given) is Some(made) {
    return made
  }
  match act {
    "create" => {
      let grounded = match given.get("grounded") {
        Some(True) => Some(true)
        Some(False) => Some(false)
        _ => None
      }
      let (component, occurrence) = @components.create(
        model,
        s.active,
        name=text_of(given.get("name")),
        parent?=id("parent"),
        grounded?,
        virtual_part=says("virtual"),
      )
      if given.get("activate") != Some(Json::boolean(false)) && !says("virtual") {
        s.active = @components.activate(model, component)
      }
      out = Json::object({
        "component": Json::number(component.to_double()),
        "occurrence": Json::number(occurrence.to_double()),
      }).stringify()
    }
    "from_bodies" =>
      out = Json::object({
        "components": ids(@components.from_bodies(model, s.active, names)),
      }).stringify()
    "move_bodies" =>
      @components.move_bodies(
        model,
        s.active,
        names,
        to,
        path?=places_in(given.get("path")),
        from_path?=if bodies is [(_, Some(from)), ..] &&
          bodies.all(b => b.1 == Some(from)) {
          Some(from)
        } else {
          None
        },
      )
    "copy_bodies" => {
      let made = @components.copy_bodies(
        model,
        s.active,
        bodies,
        to,
        path?=places_in(given.get("path")),
      )
      out = Json::object({
        "bodies": Json::array(made.map(n => Json::string(n))),
      }).stringify()
    }
    "rename" =>
      @components.rename(model, need("component"), text_of(given.get("name")))
    "delete" =>
      out = deleted(
        @components.delete_placed(
          model,
          parts_asked(s, given),
          components=if given.contains("component") {
            [need("component")]
          } else {
            []
          },
        ),
      )
    "color" => {
      let color = match given.get("color") {
        Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) =>
          Some((r.to_int(), g.to_int(), b.to_int()))
        _ => None
      }
      @components.set_color(model, need("component"), color)
    }
    "history" =>
      @components.hide_history(model, need("component"), says("hidden"))
    "place" => {
      let made = @components.copy_occurrence(
        model,
        s.active,
        need("occurrence"),
        parent?=id("parent"),
        by=three(given.get("by"), (0, 0, 0)),
        in_place=says("in_place"),
      )
      out = Json::object({ "occurrence": Json::number(made.to_double()) }).stringify()
    }
    "move" => {
      let angle = match given.get("angle") {
        Some(Number(a, ..)) => a / 360.0 * @values.TAU
        _ => 0
      }
      @components.move_occurrence(
        model,
        need("occurrence"),
        {
          by: three(given.get("by"), (0, 0, 0)),
          origin: three(given.get("origin"), (0, 0, 0)),
          axis: three(given.get("axis"), (0, 0, 1)),
          angle,
        },
        world=says("world"),
      )
    }
    "mirror" => out = mirror_parts(s, given).stringify()
    "paste_new" => out = paste_new(s, given).stringify()
    "count_mass" =>
      @components.count_in_mass(
        model,
        names,
        !(given.get("counted") is Some(False)),
      )
    "override" => override_mass(model, need("component"), given)
    "align" => {
      let occurrence = need("occurrence")
      let spots = list_of(given.get("spots"))
      guard spots
        is [Object({ "body": String(key), .. }), Object(_) as onto, ..] &&
        s.shown.iter().find_first(b => b.key == key) is Some(first) else {
        raise Unfit(
          "Click a place on the part that moves, and one to bring it to.",
        )
      }
      guard first.path.search(occurrence) is Some(depth) else {
        raise Unfit("Click the first place on the part that moves.")
      }
      let fields = Map([])
      let turned = says("same")
      align_step(
        s,
        {
          "onto": "body",
          "way": if turned {
            "same"
          } else {
            "opposite"
          },
          "angle": "",
        },
        { "spots": Json::array(spots) },
        fields,
      )
      |> ignore
      let one = (name : String) => {
        vec(fields.get(name)).map(v => (v.x, v.y, v.z))
      }
      guard one("from") is Some(from) && one("to") is Some(to) else {
        raise Unfit("Click a face, an edge or a corner.")
      }
      let flat = fields.contains("to_plane")
      let way = if flat {
        let (_, n, _) = picked_face(s, { "face": onto })
        Some((n.x, n.y, n.z))
      } else {
        one("to_normal")
      }
      @components.align(
        model,
        occurrence,
        { at: from, way: one("from_normal"), },
        { at: to, way, },
        onto=flat,
        coaxial=fields.contains("coaxial"),
        flip=fields.contains("flip"),
        path=first.path[:depth + 1].to_owned(),
      )
    }
    "capture" => {
      let texts : (Json?) -> FixedArray[String] raise Unfit = value => {
        guard value is Some(Array([x, y, z])) else {
          raise Unfit("Give three numbers.")
        }
        [text_of(Some(x)), text_of(Some(y)), text_of(Some(z))]
      }
      let moves = []
      if given.get("moves") is Some(Array(items)) {
        for item in items {
          guard item is Object(item) &&
            id_of(item.get("occurrence")) is Some(occurrence) else {
            raise Unfit("Say which occurrence.")
          }
          moves.push(@components.Captured::{
            occurrence,
            by: match item.get("by") {
              None => ["0", "0", "0"]
              by => texts(by)
            },
            origin: match item.get("origin") {
              None => None
              at => Some(texts(at))
            },
            axis: match item.get("axis") {
              None => None
              axis => Some(three(axis, (0, 0, 1)))
            },
            angle: match item.get("angle") {
              None => None
              angle => Some(text_of(angle))
            },
            world: item.get("world") == Some(true),
            path: places_in(item.get("path")),
          })
        }
      }
      let joints = []
      if given.get("joints") is Some(Array(items)) {
        for item in items {
          guard item is Object(item) && id_of(item.get("joint")) is Some(joint) else {
            raise Unfit("Say which joint.")
          }
          joints.push(@components.CapturedJoint::{
            joint,
            values: match item.get("values") {
              Some(Array(list)) =>
                list.map(v => {
                  guard v is Number(x, ..) else {
                    raise Unfit("Give the joint's values as numbers.")
                  }
                  x
                })
              _ => []
            },
            exprs: match item.get("exprs") {
              Some(Array(list)) =>
                list.map(e => if e is String(e) { Some(e) } else { None })
              _ => []
            },
          })
        }
      }
      let id = @components.capture_position(
        model,
        s.active,
        moves,
        joints~,
        name?=given.get("name").map(name => text_of(Some(name))),
      )
      out = Json::object({ "feature": Json::number(id.to_double()) }).stringify()
    }
    "reparent" =>
      @components.reparent(
        model,
        s.active,
        need("occurrence"),
        id("parent").unwrap_or(0),
        path?=places_in(given.get("path")),
        parent_path?=places_in(given.get("parent_path")),
      )
      |> ignore
    "move_sketches" =>
      @components.move_sketches(model, features(given), need("component"))
    "sketches_to_parts" => {
      let (went, stay) = @components.sketches_to_parts(
        model,
        if given.contains("features") {
          Some(features(given))
        } else {
          None
        },
      )
      out = Json::object({
        "moved": ids(went),
        "stayed": Json::array(
          stay.map(one => {
            Json::object({
              "sketch": Json::number(one.0.to_double()),
              "why": Json::string(one.1),
            })
          }),
        ),
      }).stringify()
    }
    "move_features" =>
      @components.move_features(model, features(given), to) |> ignore
    "properties" => {
      let set = match given.get("set") {
        Some(Object(set)) => set
        _ => Map([])
      }
      @components.set_properties(model, s.active, need("component"), set)
      |> ignore
    }
    "bom_type" => {
      let kind = match given.get("bom_type") {
        None | Some(Null) => None
        Some(kind) => Some(text_of(Some(kind)))
      }
      @components.set_bom_type(model, need("occurrence"), kind)
    }
    "next_color" => @components.cycle_color(model, need("component")) |> ignore
    "unlock" => @components.unlock(model, need("component"))
    "break_link" => {
      let said = @components.break_link(model, need("component"))
      out = Json::object({
        "notes": Json::array(said.map(t => Json::string(t))),
      }).stringify()
    }
    "ground" => @components.ground(model, need("occurrence"), says("on"))
    _ => raise Unfit("There is no such change of the components.")
  }
  out
}

///|
/// Put a new step into the component that is worked on, unless it is for a body of another one.
fn step_in_active(
  s : Session,
  text : String,
  fields : Map[String, Json],
) -> Unit raise {
  guard s.active.component != 0 && @json.parse(text) is Object(asked) else {
    return
  }
  let picked = first_picked(s, asked)
  if picked is Some(body) && body.component != s.active.component {
    return
  }
  @components.place_new(s.model, s.active, fields, own=picked is Some(_))
}

///|
/// The component of a new sketch among its fields.
fn new_in_active(s : Session) -> Map[String, Json] raise {
  let fields = Map([])
  @components.place_new(s.model, s.active, fields)
  fields
}

///|
/// Work on another component: `path` is the JSON list of occurrences that lead to it, empty for
/// the design. New steps, sketches and components go into it. It is no change of the design.
#export_name("activate")
pub fn activate(component : String, path : String) -> String {
  guard session.val is Some(s) else { return "No design is open." }
  try {
    guard id_of(Some(@json.parse(component))) is Some(id) else {
      raise Unfit("Say which component.")
    }
    s.active = @components.activate(
      s.model,
      id,
      path?=if path == "" { None } else { places_in(Some(@json.parse(path))) },
    )
    ""
  } catch {
    e => reason(e)
  }
}

///|
/// The components and their placements as JSON: `active` {component, path}, `components` with
/// `id`, `name`, `parent`, `color`, `hidden`, `virtual`, `steps` (how many) and `kept` (by a linked
/// design), and `occurrences` with `id`, `component`, `parent`, `name`, `grounded`, `at`.
#export_name("components")
pub fn components() -> String {
  guard session.val is Some(s) else { return "{}" }
  try {
    let now = @components.still(s.model, s.active)
    s.active = now
    let out = @components.listed(s.model)
    out["active"] = Json::object({
      "component": Json::number(now.component.to_double()),
      "path": Json::array(now.path.map(id => Json::number(id.to_double()))),
    })
    Json::object(out).stringify()
  } catch {
    _ => "{}"
  }
}

///|
/// The components whose steps the design leaves out of the History bar.
fn components_unlisted(root : Map[String, Json]) -> Set[UInt64] {
  let out = Set([])
  if root.get("components") is Some(Array(components)) {
    for c in components {
      if c is { "id": Number(id, ..), "history_hidden": True, .. } {
        out.insert(id.to_uint64())
      }
    }
  }
  out
}
