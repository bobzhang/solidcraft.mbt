// A drawing's own properties: crates/doc/src/metadata.rs and crates/engine/src/cmd/metadata.rs.

///|
/// The properties SolidCraft reads, each a text, in the order its panel shows them.
pub let property_names : ReadOnlyArray[String] = [
  "project", "part_number", "revision", "author", "organization", "description",
  "material", "finish", "license",
]

///|
const MAX_PROPERTIES : Int32 = 256

///|
const MAX_PROPERTY_TEXT : Int32 = 4096

///|
const MAX_PROPERTY_VALUE : Int32 = 65536

///|
const MAX_PROPERTY_DEPTH : Int32 = 32

///|
const MAX_PROPERTIES_BYTES : Int32 = 262144

///|
fn property_text(key : String, value : Json) -> Json? raise DrawingError {
  match value {
    Null | String("") => None
    String(text) => {
      require(
        @utf8.encode(text).length() <= MAX_PROPERTY_TEXT,
        "`\{key}` is longer than \{MAX_PROPERTY_TEXT} bytes",
      )
      require(
        !text.iter().any(c => is_control(c) && !(c is ('\n' | '\t' | '\r'))),
        "`\{key}` has a control character",
      )
      Some(value)
    }
    _ => raise Invalid("`\{key}` takes text")
  }
}

///|
/// Whether a key is another tool's, as `com.example.tool`.
fn is_namespaced(key : String) -> Bool {
  let parts = key.split(".").collect()
  @utf8.encode(key).length() <= 128 &&
  parts.length() >= 2 &&
  parts.all(part => {
    !part.is_empty() &&
    part
    .iter()
    .all(c => c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '-' | '_'))
  })
}

///|
/// How deep a value is nested, no further than `most`.
fn json_depth(value : Json, most : Int32) -> Int32 {
  let mut deepest = 0
  let stack = [(value, 1)]
  while stack.pop() is Some((value, depth)) {
    if depth > deepest {
      deepest = depth
    }
    if depth > most {
      break
    }
    match value {
      Array(items) =>
        for item in items {
          stack.push((item, depth + 1))
        }
      Object(fields) =>
        for item in fields.values() {
          stack.push((item, depth + 1))
        }
      _ => ()
    }
  }
  deepest
}

///|
fn json_bytes(value : Json) -> Int32 {
  @utf8.encode(value.stringify()).length()
}

///|
/// A property as it is kept; none takes the key away.
fn checked_property(key : String, value : Json) -> Json? raise DrawingError {
  match key {
    "bom_type" | "bom_quantity" | "virtual" =>
      raise Invalid(
        "`\{key}` is a component's part property: set it with component.metadata.set",
      )
    "part_number_expression" =>
      raise Invalid(
        "a drawing's number is text: part_number_expression is a design's or a component's",
      )
    "cache_level" =>
      match value {
        Null => None
        Number(level, ..) if level >= 1.0 &&
          level <= 9.0 &&
          level.floor() == level => Some(value)
        _ => raise Invalid("`cache_level` is a whole number from 1 to 9")
      }
    "also_export" => {
      let refused = "`also_export` is a list of formats: stl, 3mf, step"
      match value {
        Null => None
        Array(items) => {
          let asked = items.map(item => {
            guard item is String(word) &&
              word.to_lower() is ("stl" | "3mf" | "step" as format) else {
              raise Invalid(refused)
            }
            format
          })
          let kept = ["stl", "3mf", "step"].filter(f => asked.contains(f))
          if kept.is_empty() {
            None
          } else {
            Some(Json::array(kept.map(f => Json::string(f))))
          }
        }
        _ => raise Invalid(refused)
      }
    }
    _ => {
      if property_names.contains(key) {
        return property_text(key, value)
      }
      if !is_namespaced(key) {
        let shown = StringBuilder()
        for i, c in key.to_array() {
          if i < 64 {
            shown.write_char(c)
          }
        }
        raise Invalid(
          "`\{shown.to_string()}` is not a design property: SolidCraft's are \{property_names.join(", ")}, cache_level, also_export; another tool's data goes under a reverse-DNS key such as `com.example.tool`",
        )
      }
      match value {
        Null => None
        Object(_) => {
          require(
            json_depth(value, MAX_PROPERTY_DEPTH) <= MAX_PROPERTY_DEPTH,
            "`\{key}` is nested more than \{MAX_PROPERTY_DEPTH} levels deep",
          )
          require(
            json_bytes(value) <= MAX_PROPERTY_VALUE,
            "`\{key}` is larger than \{MAX_PROPERTY_VALUE / 1024} KiB",
          )
          Some(value)
        }
        _ =>
          raise Invalid(
            "`\{key}` must hold an object (a tool keeps its own data as an object under its reverse-DNS key)",
          )
      }
    }
  }
}

///|
/// The drawing's properties as saved, other tools' keys too.
pub fn Drawing::properties(self : Drawing) -> Map[String, Json] {
  match self.record.get("properties") {
    Some(Object(kept)) => kept.copy()
    _ => Map([])
  }
}

///|
/// The drawing with these properties set, all or none, and the keys that changed, by name. An empty text or
/// null takes a property away.
pub fn Drawing::set_properties(
  self : Drawing,
  values : Map[String, Json],
) -> (Drawing, Array[String]) raise DrawingError {
  require(
    values.length() <= MAX_PROPERTIES,
    "`values` can hold at most \{MAX_PROPERTIES} keys",
  )
  let kept = self.properties()
  let changed = []
  for key, value in values {
    match checked_property(key, value) {
      None =>
        if kept.contains(key) {
          kept.remove(key)
          changed.push(key)
        }
      Some(value) => {
        if kept.get(key) == Some(value) {
          continue
        }
        let (count, bytes) = (kept.length(), json_bytes(Json::object(kept)))
        kept[key] = value
        let (count_now, bytes_now) = (
          kept.length(),
          json_bytes(Json::object(kept)),
        )
        require(
          !((count_now > MAX_PROPERTIES && count_now > count) ||
          (bytes_now > MAX_PROPERTIES_BYTES && bytes_now > bytes)),
          "design properties are limited to \{MAX_PROPERTIES} keys and \{MAX_PROPERTIES_BYTES / 1024} KiB",
        )
        changed.push(key)
      }
    }
  }
  changed.sort_by((a, b) => a.lexical_compare(b))
  if changed.is_empty() {
    return (self, changed)
  }
  (self.with_fields([("properties", Json::object(kept))]), changed)
}

///|
/// The drawing without these properties, and the keys that were there.
pub fn Drawing::remove_properties(
  self : Drawing,
  keys : Array[String],
) -> (Drawing, Array[String]) raise DrawingError {
  require(
    keys.length() <= MAX_PROPERTIES,
    "give `key`, or `keys`: a list of at most \{MAX_PROPERTIES} keys",
  )
  let kept = self.properties()
  let removed = []
  for key in keys {
    if kept.contains(key) {
      kept.remove(key)
      removed.push(key)
    }
  }
  if removed.is_empty() {
    return (self, removed)
  }
  (self.with_fields([("properties", Json::object(kept))]), removed)
}
