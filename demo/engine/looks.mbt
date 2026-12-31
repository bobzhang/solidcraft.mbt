// The looks a design gives its bodies, faces and components, told together, and one changed for
// another wherever it is (`appearance.list` and `appearance.replace` of SolidCraft).

///|
/// One look with what has it.
priv struct Given {
  look : Json
  bodies : Array[String]
  mut faces : Int32
  /// Their ids as texts.
  components : Array[String]
}

///|
/// Everything that has a look of its own, by the look; of the entries of a saved table that are
/// no looks nothing is told.
fn looks_given(table : Map[String, Json]) -> Array[Given] {
  let out : Array[Given] = []
  let of = (look : Json) => {
    guard carried_look(Some(look)) is Some(look) else { return None }
    match out.iter().find_first(g => g.look == look) {
      Some(there) => Some(there)
      None => {
        let made : Given = { look, bodies: [], faces: 0, components: [], }
        out.push(made)
        Some(made)
      }
    }
  }
  for name, look in fields_of(table.get("bodies")) {
    if of(look) is Some(g) {
      g.bodies.push(name)
    }
  }
  for face in list_of(table.get("faces")) {
    if face is Object(face) &&
      face.get("look") is Some(look) &&
      of(look) is Some(g) {
      g.faces += 1
      if face.get("body") is Some(String(name)) && !g.bodies.contains(name) {
        g.bodies.push(name)
      }
    }
  }
  for id, look in fields_of(table.get("components")) {
    if of(look) is Some(g) {
      g.components.push(id)
    }
  }
  out
}

///|
/// `{"looks": [{"look", "bodies": [indices shown], "faces": how many, "components": how many}]}`.
#export_name("looks_used")
pub fn looks_used() -> String {
  guard session.val is Some(s) else { return "{\"looks\":[]}" }
  let given = looks_given(fields_of(s.model.setting("appearances")))
  let looks = given.map(g => {
    let bodies = []
    for i, b in s.shown {
      if g.bodies.contains(b.name) ||
        g.components.contains(b.component.to_string()) {
        bodies.push(whole(i))
      }
    }
    Json::object({
      "look": g.look,
      "bodies": Json::array(bodies),
      "faces": whole(g.faces),
      "components": whole(g.components.length()),
    })
  })
  Json::object({ "looks": Json::array(looks) }).stringify()
}

///|
/// `{"from": look, "to": look}`: whatever has the first look has the second.
#export_name("replace_look")
pub fn replace_look(text : String) -> String {
  changed(solve=false, shapes=false, s => {
    guard @json.parse(text) is Object(asked) &&
      carried_look(asked.get("from")) is Some(from) &&
      carried_look(asked.get("to")) is Some(to) else {
      raise Unfit("That is not a look a design can keep.")
    }
    let root = s.model.design.root()
    let table = fields_of(root.get("appearances")).copy()
    let mut count = 0
    let other = (look : Json) => {
      if carried_look(Some(look)) == Some(from) {
        count += 1
        to
      } else {
        look
      }
    }
    for part in ["bodies", "components"] {
      if table.get(part) is Some(Object(all)) {
        table[part] = Json::object(all.map((_, look) => other(look)))
      }
    }
    if table.get("faces") is Some(Array(all)) {
      table["faces"] = Json::array(
        all.map(face => {
          if face is Object(face) && face.get("look") is Some(look) {
            let face = face.copy()
            face["look"] = other(look)
            Json::object(face)
          } else {
            face
          }
        }),
      )
    }
    if count == 0 {
      raise Unfit("Nothing has that look any more.")
    }
    keep_table(root, "appearances", table)
    s.model.design.take_root(root)
  })
}

///|
/// What an expression comes to with the design's parameters: `{"value", "unit"}` or `{"error"}`.
/// Nothing is changed.
#export_name("work_out")
pub fn work_out(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let design = s.model.design.copy()
    let mut name = "worked_out"
    let taken = design.parameters().map(p => p.name)
    while taken.contains(name) {
      name = name + "_"
    }
    // A plain number stays one; without this it is a length.
    let plain = try {
      design.copy().set_parameter(name, text, unit="") |> ignore
      true
    } catch {
      _ => false
    }
    if plain {
      design.set_parameter(name, text, unit="") |> ignore
    } else {
      design.set_parameter(name, text) |> ignore
    }
    match design.parameters().iter().find_first(p => p.name == name) {
      Some({ text: Some(text), .. }) => { "text": Json::string(text) }
      Some({ display_value: Some(value), unit, .. }) =>
        { "value": Json::number(value), "unit": Json::string(unit) }
      _ => raise Unfit("That has no value.")
    }
  } catch {
    Unfit(why) => { "error": Json::string(why) }
    e => {
      let why = reason(e)
      let own = "Parameter `worked_out`: "
      {
        "error": Json::string(
          match why.strip_prefix(own) {
            Some(rest) => rest.to_owned()
            None => why
          },
        ),
      }
    }
  }
  answer.stringify()
}

///|
/// The words a formula may have besides the parameters: `{"functions": [[name, how it is written]…],
/// "units": [[name, what it measures]…]}`.
#export_name("formula_words")
pub fn formula_words() -> String {
  Json::object({
    "functions": Json::array(
      @expr.functions
      .iter()
      .map(f => Json::array([Json::string(f.0), Json::string(f.1)]))
      .collect(),
    ),
    "units": Json::array(
      @expr.units
      .iter()
      .map(u => {
        Json::array([
          Json::string(u.0),
          Json::string(
            match u.1 {
              Length => "length"
              Angle => "angle"
              _ => ""
            },
          ),
        ])
      })
      .collect(),
    ),
  }).stringify()
}
