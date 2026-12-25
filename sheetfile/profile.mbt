// Ported from crates/io/src/dxf_out/export_profile.rs: a DXF profile, which says for each role of
// a flat pattern its layer, colour and linetype, and whether it is written at all.

///|
const FORMAT : String = "solidcraft-dxf-profile"

///|
/// The most characters of a layer's name, of the profile's and of its note.
const MAX_LAYER : Int32 = 200

///|
const MAX_NAME : Int32 = 128

///|
const MAX_NOTE : Int32 = 2000

///|
/// How a role is written. A pocket's layer has its side and depth after the name.
pub struct Role {
  key : String
  on : Bool
  layer : String
  color : Int32
  linetype : @dxf.Linetype
}

///|
/// A checked profile, with every role.
pub struct Profile {
  name : String
  note : String
  roles : Array[Role]
}

///|
/// Every role with the layer, colour and linetype it has without a profile.
fn standard() -> Array[Role] {
  let role = (key, layer, color, linetype) => {
    ({ key, on: true, layer, color, linetype, } : Role)
  }
  [
    role("outline", "OUTLINE", 7, Continuous),
    role("cut", "CUT", 4, Continuous),
    role("cut_text", "TEXT", 2, Continuous),
    role("etch", "ETCH", 6, Continuous),
    role("bend_up", "BEND_UP", 1, Dashed),
    role("bend_down", "BEND_DOWN", 5, Dashed),
    role("bend_notes", "BEND_NOTES", 8, Continuous),
    role("pockets", "POCKET", 3, Continuous),
    role("perforation", "PERFORATION", 3, Continuous),
    role("roll", "ROLL", 3, Continuous),
    role("form_up", "FORM_UP", 1, Dashed),
    role("form_down", "FORM_DOWN", 5, Dashed),
  ]
}

///|
/// The standard role of a layer, and what follows the role's own name in the layer's.
fn role_of(layer : String) -> (Role, String)? {
  for role in standard() {
    if role.key == "pockets" {
      if layer.strip_prefix("POCKET_") is Some(rest) {
        return Some((role, "_\{rest}"))
      }
    } else if role.layer == layer {
      return Some((role, ""))
    }
  }
  None
}

///|
fn refused(why : String) -> Refused {
  Refused("DXF profile: \{why}")
}

///|
/// A text of at most `max` characters, trimmed; `lines` allows line breaks.
fn text_of(
  top : Map[String, Json],
  key : String,
  max : Int32,
  lines : Bool,
) -> String raise Refused {
  match top.get(key) {
    None | Some(Null) => ""
    Some(String(s)) if s.iter().count() <= max &&
      !s.iter().any(c => c.is_control() && !(lines && c == '\n')) =>
      s.trim().to_owned()
    _ => {
      let line = if lines { "" } else { " on one line" }
      raise refused("`\{key}` must be text of at most \{max} characters\{line}")
    }
  }
}

///|
/// A name that a DXF file's table can hold as it is.
fn layer_name(key : String, value : Json) -> String raise Refused {
  guard value is String(name) else {
    raise refused("role `\{key}`: `layer` must be text")
  }
  if name.is_empty() || @utf8.encode(name).length() > MAX_LAYER {
    raise refused("role `\{key}`: `layer` must be 1 to \{MAX_LAYER} characters")
  }
  if name == "0" {
    raise refused(
      "role `\{key}`: `layer` cannot be 0; `layers: single` writes everything on layer 0",
    )
  }
  let forbidden = (c : Char) => {
    !c.is_ascii() || c.is_control() || "<>/\\\"':;?*|=,`".contains_char(c)
  }
  if name.iter().any(forbidden) || name.has_prefix(" ") || name.has_suffix(" ") {
    raise refused(
      "role `\{key}`: layer \{Json::string(name).stringify()} cannot be a DXF layer name; use letters, digits, spaces inside the name, and - _ . $ ( ) # + and the like, not < > / \\ \" ' : ; ? * | = , `",
    )
  }
  name
}

///|
fn whole(value : Json) -> Double? {
  match value {
    Number(n, ..) if n == n.floor() && n.abs() < 1.0e15 => Some(n)
    _ => None
  }
}

///|
/// A profile from its JSON. What isn't known in it is refused, not skipped.
pub fn Profile::read(value : Json) -> Profile raise Refused {
  guard value is Object(top) else {
    raise refused("a profile is a JSON object")
  }
  guard top.get("format") is Some(String(FORMAT)) else {
    raise refused("`format` must be \"\{FORMAT}\"")
  }
  match top.get("version") {
    None | Some(Null) => ()
    Some(v) =>
      match whole(v) {
        Some(1.0) => ()
        Some(n) if n > 1.0 =>
          raise refused(
            "the profile is version \{v.stringify()}; this SolidCraft reads version 1",
          )
        _ => raise refused("`version` must be 1, not \{v.stringify()}")
      }
  }
  for key, _ in top {
    if !(key is ("format" | "version" | "name" | "note" | "roles")) {
      raise refused(
        "`\{key}` is not known; a profile has format, version, name, note and roles",
      )
    }
  }
  let name = text_of(top, "name", MAX_NAME, false)
  let note = text_of(top, "note", MAX_NOTE, true)
  let roles = standard()
  let given : Map[String, Json] = match top.get("roles") {
    None | Some(Null) => {}
    Some(Object(given)) => given
    _ => raise refused("`roles` must be an object of roles")
  }
  for key, fields in given {
    guard roles.search_by(role => role.key == key) is Some(i) else {
      let known = roles.map(role => role.key).join(", ")
      raise refused("role `\{key}` is not known; the roles are \{known}")
    }
    guard fields is Object(fields) else {
      raise refused("role `\{key}` must be an object")
    }
    for field, value in fields {
      let role = roles[i]
      roles[i] = match field {
        "on" =>
          match value {
            True => { ..role, on: true, }
            False => { ..role, on: false, }
            _ => raise refused("role `\{key}`: `on` must be true or false")
          }
        "layer" => { ..role, layer: layer_name(key, value), }
        "color" =>
          match whole(value) {
            Some(n) if n >= 1.0 && n <= 255.0 => { ..role, color: n.to_int(), }
            _ =>
              raise refused(
                "role `\{key}`: `color` must be an AutoCAD colour index, a whole number from 1 to 255, not \{value.stringify()}",
              )
          }
        "linetype" => {
          let named = if value is String(word) { word.to_lower() } else { "" }
          let linetype : @dxf.Linetype = match named {
            "continuous" => Continuous
            "dashed" => Dashed
            "hidden" => Hidden
            _ =>
              raise refused(
                "role `\{key}`: `linetype` must be continuous, dashed or hidden, not \{value.stringify()}",
              )
          }
          { ..role, linetype, }
        }
        _ =>
          raise refused(
            "role `\{key}`: `\{field}` is not known; a role has on, layer, color and linetype",
          )
      }
    }
  }
  // A layer that two roles share has one colour and one linetype.
  let on = roles.filter(role => role.on && role.key != "pockets")
  for i, a in on {
    for b in on[i + 1:] {
      if a.layer.to_lower() == b.layer.to_lower() &&
        (a.color != b.color || a.linetype != b.linetype) {
        raise refused(
          "roles `\{a.key}` and `\{b.key}` share layer \"\{a.layer}\" but give it different colours or linetypes",
        )
      }
    }
  }
  { name, note, roles, }
}

///|
/// What a layer of the flat pattern is written as; `None` when its role is off.
fn Profile::written(self : Profile, layer : @dxf.Layer) -> @dxf.Layer? {
  guard role_of(layer.name) is Some((standard, rest)) &&
    self.roles.iter().find_first(role => role.key == standard.key) is Some(role) else {
    return Some(layer)
  }
  if !role.on {
    return None
  }
  Some({
    name: role.layer + rest,
    color: role.color,
    linetype: role.linetype,
    weight: None,
  })
}
