// The dimensions of a frame member's built-in profile. Ported from `crates/doc/src/frame.rs`
// (`ProfileSpec`, `profile_kinds`, `dimension_label`, `dimension_kind`).

///|
/// A profile's kinds, each with the dimensions it needs and those it may have.
let profile_kinds : ReadOnlyArray[(String, Array[String], Array[String])] = [
  ("bar", ["width", "height"], ["corner_radius"]),
  ("round_bar", ["diameter"], []),
  ("rect_tube", ["width", "height", "wall"], ["outer_radius", "inner_radius"]),
  ("round_tube", ["diameter", "wall"], []),
  ("angle", ["width", "height", "thickness"], ["root_radius", "toe_radius"]),
  (
    "channel",
    ["height", "width", "web", "flange"],
    ["root_radius", "toe_radius", "flange_slope"],
  ),
  ("i_beam", ["height", "width", "web", "flange"], ["root_radius"]),
]

///|
const KINDS : String = "bar, round_bar, rect_tube, round_tube, angle, channel or i_beam"

///|
fn dimension_label(name : String) -> String {
  match name {
    "width" => "Width"
    "height" => "Height"
    "wall" => "Wall"
    "diameter" => "Diameter"
    "thickness" => "Thickness"
    "web" => "Web thickness"
    "flange" => "Flange thickness"
    "corner_radius" => "Corner radius"
    "outer_radius" => "Outer radius"
    "root_radius" => "Root radius"
    "toe_radius" => "Toe radius"
    "inner_radius" => "Inner radius"
    "flange_slope" => "Flange slope"
    _ => "Dimension"
  }
}

///|
/// The longest name of a size, and the longest dimension, in bytes.
const MAX_SIZE_NAME : Int32 = 64

///|
const MAX_DIMENSION : Int32 = 4096

///|
/// A profile's dimensions, in the order of their names. One that gives only the name of a
/// standard size is refused: the table of sizes is not here. SolidCraft always saves the
/// dimensions with the name.
fn Walker::profile(
  self : Walker,
  json : Json,
  at : Array[Step],
) -> Unit raise InputError {
  let profile = object(json, at)
  let size = match profile.get("size") {
    None => None
    Some(String(name)) if !blank(name) &&
      utf8_length(name.trim_by(c => c.is_whitespace())) <= MAX_SIZE_NAME =>
      Some(name)
    Some(_) =>
      refuse(
        at,
        "`size` must be a standard size's name, such as `RSC 203x89` (at most \{MAX_SIZE_NAME} characters)",
      )
  }
  let names = profile
    .keys()
    .filter(key => key != "size" && key != "kind")
    .collect()
  if size is Some(size) && names.is_empty() {
    refuse(
      at,
      "size `\{size}` without its dimensions: the standard sizes are not known here",
    )
  }
  guard profile.get("kind") is Some(String(kind)) else {
    refuse(at, "a profile needs `kind` (\{KINDS}) or `size`")
  }
  guard profile_kinds.iter().find_first(known => known.0 == kind)
    is Some((_, required, optional)) else {
    refuse(at, "unknown profile kind `\{kind}` (\{KINDS})")
  }
  names.sort_by((a, b) => a.lexical_compare(b))
  for name in names {
    if !required.contains(name) && !optional.contains(name) {
      refuse(at, "a \{kind} profile has no dimension `\{name}`")
    }
    let expr = match profile.get(name) {
      Some(Number(value, repr~)) if !value.is_inf() && !value.is_nan() =>
        as_json(value, repr)
      Some(String(text)) if !blank(text) && utf8_length(text) <= MAX_DIMENSION =>
        text
      _ => refuse(at, "profile `\{name}` must be a number or an expression")
    }
    self.found.push({
      label: dimension_label(name),
      path: below(at, Key(name)),
      expr,
      kind: if name == "flange_slope" {
        Angle
      } else {
        Length
      },
      role: Value,
      stored: self.stored,
    })
  }
  for name in required {
    if !names.contains(name) {
      refuse(at, "a \{kind} profile needs `\{name}`")
    }
  }
}
