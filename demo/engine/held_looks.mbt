// A body's look taken for others, whole: its name, colour, opacity and shine, as `appearance.copy`
// and `appearance.paste` of SolidCraft carry it. Not the note of the library entry it came from.

///|
/// A look as the design keeps it, checked, without its `origin`; `None` when it isn't one.
fn carried_look(from : Json?) -> Json? {
  guard from
    is Some(
      Object(
        {
          "name": String(name),
          "color": [Number(r, ..), Number(g, ..), Number(b, ..)],
          ..
        } as look,
      ),
    ) &&
    [r, g, b].iter().all(c => c >= 0.0 && c <= 255.0 && c == c.floor()) else {
    return None
  }
  let opacity = match look.get("opacity") {
    None => 1.0
    Some(Number(x, ..)) if x >= 0.0 && x <= 1.0 => x
    _ => return None
  }
  let out : Map[String, Json] = {
    "name": Json::string(name),
    "color": [Json::number(r), Json::number(g), Json::number(b)],
    "opacity": Json::number(opacity),
  }
  match look.get("pbr") {
    None | Some(Null) => ()
    Some(
      Object(
        {
          "metallic": Number(metallic, ..),
          "roughness": Number(roughness, ..),
          "dielectric_ior": Number(ior, ..),
          ..
        },
      ) as pbr,
    ) => {
      guard opacity == 1.0 &&
        metallic >= 0.0 &&
        metallic <= 1.0 &&
        roughness >= 0.045 &&
        roughness <= 1.0 &&
        ior >= 1.0 &&
        ior <= 3.0 else {
        return None
      }
      out["pbr"] = pbr
    }
    _ => return None
  }
  Some(Json::object(out))
}

///|
/// The look of a body by its name, to be given to others: its own, its component's, its material's,
/// else its colour. `{"look"}` or `{"error"}`.
#export_name("look_of")
pub fn look_of(name : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let name = own_name(s, name)
    guard s.shown.iter().find_first(b => b.name == name) is Some(b) else {
      raise Unfit("The body is not there any more.")
    }
    let looks = fields_of(s.model.setting("appearances"))
    let own = carried_look(fields_of(looks.get("bodies")).get(name))
    let look = match own {
      Some(_) => own
      None =>
        carried_look(
          fields_of(looks.get("components")).get(b.component.to_string()),
        )
    }
    let look = match look {
      Some(look) => look
      None => {
        let kept = if b.color is None && s.made_looks.contains(name) {
          let made = @inspect.Materials::of(s.model)
          let (material, _) = made.body(name)
          list_of(s.model.setting("user_materials"))
          .iter()
          .find_first(m => {
            m is Object({ "name": String(n), .. }) && same_material(n, material)
          })
          .bind(m => {
            match m {
              Object(m) => carried_look(m.get("appearance"))
              _ => None
            }
          })
        } else {
          None
        }
        match kept {
          Some(look) => look
          None => {
            let (color, opacity) = shown_look(s, b)
            // A body without any look: SolidCraft's own colour for those, by its name.
            let (r, g, blue) = color.unwrap_or((176, 186, 198))
            {
              "name": if color is None {
                "Default"
              } else {
                "Custom"
              },
              "color": [whole(r), whole(g), whole(blue)],
              "opacity": Json::number(opacity),
            }
          }
        }
      }
    }
    { "look": look }
  } catch {
    Unfit(why) => { "error": why }
    e => { "error": reason(e) }
  }
  answer.stringify()
}

///|
/// Give a body a look that `look_of` answered: `{"body", "look"}`.
#export_name("give_look")
pub fn give_look(text : String) -> String {
  changed(solve=false, s => {
    guard @json.parse(text) is Object({ "body": String(listed), .. } as asked) else {
      raise Unfit("Click a body first.")
    }
    let name = own_name(s, listed)
    guard carried_look(asked.get("look")) is Some(look) else {
      raise Unfit("That is not a look a design can keep.")
    }
    let root = s.model.design.root()
    let table = fields_of(root.get("appearances")).copy()
    let bodies = fields_of(table.get("bodies")).copy()
    bodies[name] = look
    table["bodies"] = Json::object(bodies)
    keep_table(root, "appearances", table)
    s.model.design.take_root(root)
  })
}
