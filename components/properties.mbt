// The part properties of a component: its part number, material, finish and what a bill of
// materials makes of it. Ported from `set` and `occurrence_type` of
// `crates/engine/src/cmd/bom.rs` and `Metadata::set` of `crates/doc/src/metadata.rs`.

///|
const MAX_TEXT_BYTES = 4096

///|
const MAX_NAME_BYTES = 128

///|
const MAX_KEYS = 256

///|
const MAX_VALUE_BYTES = 65536

///|
const MAX_TOTAL_BYTES = 262144

///|
const MAX_VALUE_DEPTH = 32

///|
const EXPRESSION = "part_number_expression"

///|
/// The properties that take any text.
let text_keys : Array[String] = [
  "project", "part_number", "revision", "author", "organization", "description",
  "material", "finish", "license",
]

///|
/// Those only a component has.
let part_only : Array[String] = ["bom_type", "bom_quantity", "virtual"]

///|
/// Those `set_properties` takes by themselves, beside `values`.
let own_fields : Array[String] = [
  "part_number",
  "description",
  "revision",
  "material",
  "finish",
  EXPRESSION,
  "bom_type",
  "bom_quantity",
  "virtual",
]

///|
let bom_types : Array[String] = [
  "normal", "phantom", "reference", "purchased", "inseparable",
]

///|
/// The length of a text in the bytes of UTF-8.
fn bytes(text : StringView) -> Int32 {
  let mut n = 0
  for c in text {
    let c = c.to_int()
    n += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
  }
  n
}

///|
/// The start of a text, for showing what was refused.
fn start_of(text : String) -> String {
  String::from_iter(text.iter().take(64))
}

///|
fn is_control(c : Char) -> Bool {
  c is ('\u{0}'..<='\u{1f}' | '\u{7f}'..<='\u{9f}')
}

///|
fn check_words(what : String, text : String) -> Unit raise @timeline.Refused {
  if bytes(text) > MAX_TEXT_BYTES {
    refuse("\{what} is longer than \{MAX_TEXT_BYTES} bytes")
  }
  if text.iter().any(c => is_control(c) && !(c is ('\n' | '\t' | '\r'))) {
    refuse("\{what} has a control character")
  }
}

///|
/// A key another tool keeps its data under, such as `com.example.tool`.
fn is_namespaced(key : String) -> Bool {
  let labels = key.split(".").to_array()
  bytes(key) <= MAX_NAME_BYTES &&
  labels.length() >= 2 &&
  labels.all(l => {
    !l.is_empty() &&
    l.iter().all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_'))
  })
}

///|
/// Whether lists and objects stand in one another more than `left` deep.
fn deeper(value : Json, left : Int32) -> Bool {
  match value {
    Array(items) => left <= 0 || items.any(v => deeper(v, left - 1))
    Object(fields) => left <= 0 || fields.values().any(v => deeper(v, left - 1))
    _ => left <= 0
  }
}

///|
/// `value` as the property `key` keeps it, `None` where it goes.
fn property_value(key : String, value : Json) -> Json? raise @timeline.Refused {
  let words = () => {
    match value {
      Null | String("") => None
      String(text) => {
        check_words("`\{key}`", text)
        Some(value)
      }
      _ => refuse("`\{key}` takes text")
    }
  }
  if key == "bom_type" {
    let word = words()
    if word is Some(String(text)) && !bom_types.contains(text) {
      refuse(
        "`bom_type` is one of \{bom_types.join(", ")}, not `\{start_of(text)}`",
      )
    }
    return word
  }
  if key == "virtual" {
    return match value {
      True => Some(value)
      False | Null => None
      _ => refuse("`virtual` is true or false")
    }
  }
  if key == EXPRESSION || key == "bom_quantity" || text_keys.contains(key) {
    return words()
  }
  if is_namespaced(key) {
    return match value {
      Null => None
      Object(_) => {
        if deeper(value, MAX_VALUE_DEPTH) {
          refuse("`\{key}` is nested more than \{MAX_VALUE_DEPTH} levels deep")
        }
        if bytes(value.stringify()) > MAX_VALUE_BYTES {
          refuse("`\{key}` is larger than \{MAX_VALUE_BYTES / 1024} KiB")
        }
        Some(value)
      }
      _ =>
        refuse(
          "`\{key}` must hold an object (a tool keeps its own data as an object under its reverse-DNS key)",
        )
    }
  }
  refuse(
    "`\{start_of(key)}` is not a part property: SolidCraft's are \{[..text_keys, ..part_only].join(", ")}; another tool's data goes under a reverse-DNS key such as `com.example.tool`",
  )
}

///|
/// Give the properties `kept` a value under `key`. Whether that changed them.
fn put_property(
  kept : Map[String, Json],
  key : String,
  value : Json,
) -> Bool raise @timeline.Refused {
  guard property_value(key, value) is Some(value) else {
    let had = kept.contains(key)
    kept.remove(key)
    return had
  }
  if kept.get(key) == Some(value) {
    return false
  }
  let size = () => bytes(Json::object(kept).stringify())
  let (keys, before) = (kept.length(), size())
  kept[key] = value
  let (more, after) = (kept.length(), size())
  if (more > MAX_KEYS && more > keys) ||
    (after > MAX_TOTAL_BYTES && after > before) {
    refuse(
      "part properties are limited to \{MAX_KEYS} keys and \{MAX_TOTAL_BYTES / 1024} KiB",
    )
  }
  true
}

///|
fn check_property_name(name : String) -> Unit raise @timeline.Refused {
  if name.trim().is_empty() ||
    bytes(name) > MAX_NAME_BYTES ||
    name.iter().any(is_control) {
    refuse(
      "property name `\{start_of(name)}` must be 1…\{MAX_NAME_BYTES} bytes of text without control characters",
    )
  }
}

///|
/// The rule that takes two drawing properties from the component's name.
fn name_split(value : Json) -> Json? raise @timeline.Refused {
  guard !(value is Null) else { return None }
  guard value
    is Object(
      {
        "separator": String(separator),
        "left_property": String(left),
        "right_property": String(right),
        ..
      } as fields,
    ) &&
    fields.length() == 3 else {
    refuse(
      "`name_split` takes separator, left_property and right_property, all text",
    )
  }
  if separator == "" ||
    bytes(separator) > MAX_NAME_BYTES ||
    separator.iter().any(is_control) {
    refuse(
      "`name_split.separator` must be 1…\{MAX_NAME_BYTES} bytes of text without control characters",
    )
  }
  check_property_name(left)
  check_property_name(right)
  if left == right {
    refuse("`name_split` must use two distinct property names")
  }
  Some(value)
}

///|
fn entries(
  given : Map[String, Json],
  name : String,
  wrong~ : String,
  many~ : String,
) -> Array[(String, Json)] raise @timeline.Refused {
  match given.get(name) {
    None => []
    Some(Object(fields)) => {
      if fields.length() > MAX_KEYS {
        refuse("`\{name}` can hold at most \{MAX_KEYS} \{many}")
      }
      let out = fields.to_array()
      out.sort_by((a, b) => a.0.lexical_compare(b.0))
      out
    }
    Some(_) => refuse("`\{name}` must be an object: \{wrong}")
  }
}

///|
/// Change the part properties of a component, all of `given` or none: SolidCraft's own by name or
/// in `values`, other texts in `properties`, and `name_split`. Empty text and null take one away.
/// The names of those that changed.
pub fn set_properties(
  model : @build.Model,
  active : Active,
  id : UInt64,
  given : Map[String, Json],
) -> Array[String] raise @timeline.Refused {
  let words : (String) -> String raise @design.DesignError = text => {
    model.design.words(text)
  }
  edit(model, tree => {
    if id == 0 {
      refuse(
        "the root is the design: its properties are document.metadata.set's",
      )
    }
    tree.need_component(id)
    tree.free_component(id)
    guard tree.component(id) is Some(c) else { refuse("no component `\{id}`") }
    let object = (name : String) => {
      match c.get(name) {
        Some(Object(fields)) => fields.copy()
        _ => Map([])
      }
    }
    let kept = object("metadata")
    let properties = object("properties")
    let values = entries(
      given,
      "values",
      wrong="{key: value, …}",
      many="keys",
    )
    for key in own_fields {
      if given.get(key) is Some(value) {
        values.push((key, value))
      }
    }
    let texts = entries(
      given,
      "properties",
      wrong="{name: text, …}",
      many="names",
    )
    if values.is_empty() && texts.is_empty() && !given.contains("name_split") {
      refuse(
        "give part_number, description, revision, material, finish, \{part_only.join(", ")}, values or properties (\{[..text_keys, ..part_only].join(", ")})",
      )
    }
    let changed = []
    let note = (key : String) => if !changed.contains(key) { changed.push(key) }
    if given.get("name_split") is Some(rule) {
      let rule = name_split(rule)
      if rule != c.get("name_split").filter(v => !(v is Null)) {
        note("name_split")
      }
      match rule {
        Some(rule) => c["name_split"] = rule
        None => c.remove("name_split")
      }
    }
    for entry in values {
      if put_property(kept, entry.0, entry.1) {
        note(entry.0)
      }
    }
    // A part number that is typed ends the one that is built.
    if changed.contains(EXPRESSION) {
      if kept.get(EXPRESSION) is Some(String(text)) {
        let number = words(text) catch {
          e => refuse("`\{EXPRESSION}`: \{reason(e)}")
        }
        if put_property(kept, "part_number", Json::string(number)) {
          note("part_number")
        }
      }
    } else if changed.contains("part_number") && kept.contains(EXPRESSION) {
      kept.remove(EXPRESSION)
      note(EXPRESSION)
    }
    if changed.contains("bom_quantity") &&
      kept.get("bom_quantity") is Some(String(text)) {
      model.design.check_quantity(text) catch {
        e => refuse("`bom_quantity`: \{reason(e)}")
      }
    }
    if kept.get("virtual") == Some(true) {
      if active.component == id {
        refuse(
          "the active component can't be virtual: activate another one first",
        )
      }
      if !is_virtual(c) &&
        (
          tree.features().any(f => id_at(f, "component") == id) ||
          tree.occurrences().any(o => id_at(o, "parent") == id)
        ) {
        refuse(
          "`\{text_at(c, "name")}` is a virtual component: it can't hold bodies, sketches or components",
        )
      }
    }
    for entry in texts {
      let (name, value) = entry
      check_property_name(name)
      let text = match value {
        Null | String("") => None
        String(text) => Some(text)
        Number(_) | True | False => Some(value.stringify())
        _ => refuse("property `\{start_of(name)}` takes text")
      }
      let was = properties.get(name)
      match text {
        Some(text) => {
          check_words("property `\{start_of(name)}`", text)
          properties[name] = Json::string(text)
        }
        None => properties.remove(name)
      }
      if properties.get(name) != was {
        note("properties.\{name}")
      }
    }
    if properties.length() > MAX_KEYS {
      refuse("a component holds at most \{MAX_KEYS} properties")
    }
    for one in [("metadata", kept), ("properties", properties)] {
      if one.1.is_empty() {
        c.remove(one.0)
      } else {
        c[one.0] = Json::object(one.1)
      }
    }
    changed
  })
}

///|
/// What a placement counts as in a bill of materials, `None` for what its component does.
pub fn set_bom_type(
  model : @build.Model,
  id : UInt64,
  kind : String?,
) -> Unit raise @timeline.Refused {
  edit(model, tree => {
    let o = tree.need_occurrence(id)
    match kind {
      None | Some("same_as_component") => o.remove("bom_type")
      Some(kind) => {
        if !bom_types.contains(kind) {
          refuse(
            "`bom_type` is one of \{bom_types.join(", ")}, or same_as_component",
          )
        }
        o["bom_type"] = Json::string(kind)
      }
    }
  })
}

///|
/// Give a component the colour after its own in the row of colours. That colour.
pub fn cycle_color(
  model : @build.Model,
  id : UInt64,
) -> (Int32, Int32, Int32) raise @timeline.Refused {
  edit(model, tree => {
    guard tree.component(id) is Some(c) else {
      refuse("choose a component below the design root")
    }
    let place = tree.components().search_by(c => id_at(c, "id") == id)
    let shown = match c.get("identification_color") {
      Some(Array(_) as own) => own
      _ =>
        automatic_color(
          whole(c.get("identification_color_index")).unwrap_or(
            place.unwrap_or(0).to_uint64(),
          ),
        )
    }
    let next = for i, color in palette {
      if color_json(color) == shown {
        break palette[(i + 1) % palette.length()]
      }
    } nobreak {
      palette[0]
    }
    c["identification_color"] = color_json(next)
    next
  })
}

///|
fn color_json(color : (Int32, Int32, Int32)) -> Json {
  let (r, g, b) = color
  Json::array([r, g, b].map(v => Json::number(v.to_double())))
}

///|
fn reason(error : @design.DesignError) -> String {
  match error {
    Invalid(why) => why
  }
}
