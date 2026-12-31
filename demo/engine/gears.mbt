///|
/// What `gear` and `gear_try` do, for `{act, component, values}`: `act` is "insert" or "edit" for a
/// gear and "pulley" for a new pulley; `values` are named as SolidCraft names them, in mm and degrees.
fn change_gears(s : Session, text : String) -> Json raise {
  guard @json.parse(text) is Object({ "act": String(act), .. } as asked) else {
    raise Unfit("Nothing was asked.")
  }
  let values = match asked.get("values") {
    Some(Object(values)) => values
    _ => Map([])
  }
  let made = (name : String, component : UInt64) => {
    Json::object({
      "name": Json::string(name),
      "component": Json::number(component.to_double()),
    })
  }
  match act {
    "insert" => {
      let gear = @gears.insert_gear(s.model, s.active, values)
      made(gear.name, gear.component)
    }
    "edit" => {
      guard id_of(asked.get("component")) is Some(component) else {
        raise Unfit("Say which gear.")
      }
      let gear = @gears.edit_gear(s.model, component, values)
      made(gear.name, gear.component)
    }
    "pulley" => {
      let pulley = @gears.insert_pulley(s.model, s.active, values)
      made(pulley.name, pulley.component)
    }
    _ => raise Unfit("Nothing was asked.")
  }
}

///|
/// Puts a gear or a pulley in, or changes a gear. Answers `{name, component}`, or why not.
#export_name("gear")
pub fn gear(text : String) -> String {
  let mut out = ""
  let why = changed(s => out = change_gears(s, text).stringify())
  if why != "" {
    why
  } else {
    out
  }
}

///|
/// As `gear`, only for the page to show it: `untry` takes it back.
#export_name("gear_try")
pub fn gear_try(text : String) -> String {
  tried(s => change_gears(s, text) |> ignore)
}

///|
/// The gears of the design, `[{component, name, values}]`, with what each was made from.
#export_name("gears")
pub fn gears() -> String {
  let out : Array[Json] = []
  try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    if @components.listed(s.model).get("components") is Some(Array(all)) {
      for c in all {
        if c is Object({ "name": String(name), .. } as c) &&
          id_of(c.get("id")) is Some(id) &&
          @gears.saved_values(s.model, id) is Some(values) {
          out.push(
            Json::object({
              "component": Json::number(id.to_double()),
              "name": Json::string(name),
              "values": Json::object(values),
            }),
          )
        }
      }
    }
  } catch {
    e => return Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
  Json::array(out).stringify()
}

///|
/// The pitch, base, tip and root diameter of a gear of these values, in mm, or null where they
/// make none.
#export_name("gear_sizes")
pub fn gear_sizes(text : String) -> String {
  let found : Json = try {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let teeth = number_or(asked, "teeth", 0.0)
    guard teeth == teeth.floor() && teeth > 0.0 && teeth <= 1000.0 else {
      raise Unfit("Teeth are counted.")
    }
    match
      @gears.diameters(
        number_or(asked, "module", 0.0),
        teeth.to_int(),
        number_or(asked, "pressure_angle", 20.0),
        shift=number_or(asked, "profile_shift", 0.0),
        clearance=number_or(asked, "clearance", 0.25),
        internal=flag_in(asked, "internal"),
      ) {
      Some((pitch, base, tip, root)) =>
        Json::array([pitch, base, tip, root].map(x => number(Some(x))))
      None => Json::null()
    }
  } catch {
    _ => Json::null()
  }
  found.stringify()
}

///|
/// The belts a pulley can be for: `[{id, width}]`, the usual width in mm.
#export_name("belts")
pub fn belts() -> String {
  Json::array(
    @gears.belts
    .iter()
    .map(b => {
      Json::object({ "id": Json::string(b.id), "width": number(Some(b.width)) })
    })
    .collect(),
  ).stringify()
}
