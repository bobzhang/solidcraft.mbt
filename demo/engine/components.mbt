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
/// - `rename`: `component`, `name`; `delete`: `component`
/// - `color`: `component`, `color` [r, g, b] or none; `history`: `component`, `hidden`
/// - `place`: `occurrence`, `parent`, `by`, `in_place`
/// - `move`: `occurrence`, `by`, `origin`, `axis`, `angle` in degrees, `world`
/// - `ground`: `occurrence`, `on`
///
/// Ids are numbers. The answer is "" or what was made: `{component, occurrence}`,
/// `{components}` or `{bodies}`.
#export_name("component")
pub fn component(text : String) -> String {
  let mut out = ""
  let why = changed(s => out = change_components(s, text))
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
  let why = tried(s => change_components(s, text) |> ignore)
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
    "delete" => @components.delete(model, need("component")) |> ignore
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
