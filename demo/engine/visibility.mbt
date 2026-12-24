// What the page hides, read from the design and written to it when it is saved.

///|
/// The fields of the design's `visibility`.
fn visibility_of(root : Map[String, Json]) -> Map[String, Json] {
  match root.get("visibility") {
    Some(Object(fields)) => fields.copy()
    _ =>
      {
        "hidden_bodies": [],
        "hidden_occurrences": [],
        "hidden_origin": [],
        "hidden_sketches": [],
        "shown_sketches": [],
      }
  }
}

///|
fn listed(fields : Map[String, Json], name : String) -> Array[Json] {
  match fields.get(name) {
    Some(Array(list)) => list.copy()
    _ => []
  }
}

///|
/// The construction planes, axes and points hidden in the design, by their features' ids.
#export_name("hidden_constructions")
pub fn hidden_constructions() -> String {
  guard session.val is Some(s) && !s.model.constructions().is_empty() else {
    return "[]"
  }
  let names = listed(
    visibility_of(s.model.design.root() catch { _ => return "[]" }),
    "hidden_origin",
  )
  let out = []
  for f in s.model.features() {
    if names.contains(Json::string(f.name)) {
      out.push(Json::number(f.id.to_double()))
    }
  }
  Json::array(out).stringify()
}

///|
/// Whether a placement is at `path` or below it.
fn below(path : Array[UInt64], place : Array[UInt64]) -> Bool {
  !path.is_empty() &&
  place.length() >= path.length() &&
  place[:path.length()] == path[:]
}

///|
/// Keep in the design what is hidden: `{"bodies": {key: shown}, "constructions": [ids]}`, the
/// bodies being those the page shows otherwise than the design. A body is hidden by its name when
/// it is hidden in every place, else by its place. The answer names what could not be kept.
#export_name("keep_view")
pub fn keep_view(text : String) -> String {
  guard session.val is Some(s) else { return "" }
  try {
    guard @json.parse(text)
      is Object(
        { "bodies": Object(changed), "constructions": Array(hidden), .. },
      ) else {
      return ""
    }
    let root = s.model.design.root()
    let before = visibility_of(root)
    let fields = before.copy()
    let seen = (b : @build.Shown) => {
      match changed.get(b.key) {
        Some(True) => true
        Some(False) => false
        _ => b.visible
      }
    }
    let bodies = s.model.bodies()
    let lost = []
    if bodies.any(b => seen(b) != b.visible) {
      let all_hidden = (name : String) => {
        bodies.all(b => b.name != name || !seen(b))
      }
      let paths = []
      let hidden_paths = []
      for path in listed(fields, "hidden_occurrences") {
        let ids = match path {
          Array(ids) => ids.map(id => file_id(id))
          _ => []
        }
        if bodies.all(b => !below(ids, b.path) || !seen(b)) {
          paths.push(ids)
          hidden_paths.push(path)
        }
      }
      let names = listed(fields, "hidden_bodies").filter(name => {
        name is String(name) && all_hidden(name)
      })
      for b in bodies {
        if seen(b) ||
          names.contains(Json::string(b.name)) ||
          paths.any(path => below(path, b.path)) {
          continue
        }
        if all_hidden(b.name) {
          names.push(Json::string(b.name))
        } else if !b.path.is_empty() &&
          bodies.all(o => !below(b.path, o.path) || !seen(o)) {
          paths.push(b.path)
          hidden_paths.push(
            Json::array(
              b.path.map(id => Json::number(id.to_double(), repr="\{id}")),
            ),
          )
        } else {
          lost.push(b.title)
        }
      }
      fields["hidden_bodies"] = Json::array(names)
      fields["hidden_occurrences"] = Json::array(hidden_paths)
    }
    let origin = listed(fields, "hidden_origin")
    for c in s.model.constructions() {
      guard s.model.features().iter().find_first(f => f.id == c.0) is Some(f) else {
        continue
      }
      let name = Json::string(f.name)
      let off = hidden.any(id => file_id(id) == c.0)
      if off && !origin.contains(name) {
        origin.push(name)
      } else if !off {
        origin.retain(n => n != name)
      }
    }
    fields["hidden_origin"] = Json::array(origin)
    if fields != before {
      root["visibility"] = Json::object(fields)
      s.model.design.take_root(root)
    }
    if lost.is_empty() {
      ""
    } else {
      "These are hidden in one place only, which the file can't say: \{lost.join(", ")}."
    }
  } catch {
    e => reason(e)
  }
}

///|
/// The id a number of the design's file stands for; no id is 0.
fn file_id(value : Json) -> UInt64 {
  match value {
    Number(_, repr=Some(text)) => @string.parse_uint64(text) catch { _ => 0UL }
    Number(n, ..) if n >= 1.0 => n.to_uint64()
    _ => 0UL
  }
}
