// What tells that the linked file under an anchor is still the one it was put on. Ported from
// `crates/doc/src/routes.rs`.

///|
/// A design's links, and the digits of the bodies that they have read, each worked out once.
struct Links {
  root : Map[String, Json]
  payloads : Map[UInt64, (String?, Bool)]
}

///|
/// `root` is the design as it is written.
pub fn Links::of(root : Map[String, Json]) -> Links {
  { root, payloads: Map([]), }
}

///|
/// The links of a design that differs from the first only in where parts are.
pub fn Links::with_root(self : Links, root : Map[String, Json]) -> Links {
  { ..self, root, }
}

///|
fn objects(root : Map[String, Json], key : String) -> Array[Map[String, Json]] {
  guard root.get(key) is Some(Array(list)) else { return [] }
  list.filter_map(item => if item is Object(o) { Some(o) } else { None })
}

///|
/// The linked files that parts on a path come from.
pub fn Links::sources(
  self : Links,
  path : ArrayView[UInt64],
) -> Array[RouteSource] {
  guard self.root.get("links") is Some(Object(links)) else { return [] }
  let occurrences = objects(self.root, "occurrences")
  let out : Array[RouteSource] = []
  for id in path {
    guard occurrences.iter().find_first(o => whole(o.get("id")) == Some(id))
      is Some(o) &&
      whole(o.get("component")) is Some(component) else {
      continue
    }
    // The part may be the linked component itself, or one that a link keeps.
    let mut link = component
    let mut found = links.get(component.to_string())
    if found is None {
      for top, l in links {
        if l is { "tree": { "components": Object(kept), .. }, .. } &&
          kept.values().any(c => whole(Some(c)) == Some(component)) &&
          whole(Some(Json::number(number_of(top)))) is Some(top) {
          link = top
          found = Some(l)
          break
        }
      }
    }
    guard found is Some(Object(fields)) && !out.any(s => s.link == link) else {
      continue
    }
    let (records_sha256, payload_is_file) = self.payload(link, fields)
    let given = (key : String) => {
      match fields.get(key) {
        None | Some(Null) => None
        value => value
      }
    }
    out.push(RouteSource::{
      link,
      fingerprint: if fields.get("file_sha256") is Some(String(s)) {
        Some(s)
      } else {
        None
      },
      configuration: given("configuration"),
      configuration_identity: given("configuration_identity"),
      records_sha256,
      payload_is_file,
    })
  }
  out
}

///|
fn number_of(text : String) -> Double {
  @string.parse_double(text) catch {
    _ => -1.0
  }
}

///|
/// The digits of the bodies that a link has read, or whether they are the STEP file as it was.
fn Links::payload(
  self : Links,
  link : UInt64,
  fields : Map[String, Json],
) -> (String?, Bool) {
  if self.payloads.get(link) is Some(found) {
    return found
  }
  let feature = whole(fields.get("feature"))
  let found = match
    objects(self.root, "features")
    .iter()
    .find_first(f => feature is Some(_) && whole(f.get("id")) == feature) {
    Some({ "type": String("import"), "records": Object(records), .. }) =>
      (Some(@design.sha256(@utf8.encode(records_text(records)))), false)
    Some({ "type": String("import"), "records_blob": String(name), .. }) =>
      // The file is named by its digits.
      match name {
        [.. "blobs/", .. rest] =>
          match rest.find(".") {
            Some(end) => (Some(rest[:end].to_owned()), false)
            None => (None, false)
          }
        _ => (None, false)
      }
    Some({ "type": String("import"), .. } as f) => {
      let has_step = f.get("step") is Some(String([_, ..])) ||
        f.get("step_blob") is Some(String(_))
      let named = fields.get("step_names") is Some(v) && !(v is Null)
      (None, has_step && named)
    }
    _ => (None, false)
  }
  self.payloads[link] = found
  found
}

///|
/// The numbers of kept bodies that are whole by what they are; the others are lengths and the
/// like.
const COUNTED : String = " version shells wires edges edge vertex vertices face faces loop position u_degree v_degree degree u_count v_count order bodies item items source_item copy_of unchecked_faces face_origin triangles "

///|
/// The kept bodies as SolidCraft writes them, without spaces: its digits are of this text.
fn records_text(records : Map[String, Json]) -> String {
  let out = StringBuilder()
  write_record(out, Json::object(records), false)
  out.to_string()
}

///|
fn write_record(out : StringBuilder, value : Json, counted : Bool) -> Unit {
  match value {
    Number(x, ..) =>
      if counted && x.trunc() == x {
        out.write_string(x.to_int64().to_string())
      } else {
        write_real(out, x)
      }
    Array(list) => {
      out.write_char('[')
      for i, item in list {
        if i > 0 {
          out.write_char(',')
        }
        write_record(out, item, counted)
      }
      out.write_char(']')
    }
    Object(fields) => {
      out.write_char('{')
      let mut first = true
      for key, item in fields {
        if !first {
          out.write_char(',')
        }
        first = false
        out.write_string(Json::string(key).stringify())
        out.write_char(':')
        write_record(out, item, COUNTED.contains(" \{key} "))
      }
      out.write_char('}')
    }
    _ => out.write_string(value.stringify())
  }
}

///|
/// A real number: `1.0`, `0.00001`, and with an exponent `1e-6` or `1.5e16`.
fn write_real(out : StringBuilder, x : Double) -> Unit {
  let text = x.to_string()
  let size = x.abs()
  if x == 0.0 {
    out.write_string(
      if x.reinterpret_as_uint64() == 0 {
        "0.0"
      } else {
        "-0.0"
      },
    )
    return
  }
  if size >= 1.0e-5 && size < 1.0e16 {
    out.write_string(text)
    if !text.contains(".") {
      out.write_string(".0")
    }
    return
  }
  // The digits without zeros around them, the point after the first.
  let (text, sign) = if text.strip_prefix("-") is Some(rest) {
    (rest.to_owned(), "-")
  } else {
    (text, "")
  }
  let (mantissa, exponent) = match text.find("e") {
    Some(at) =>
      (
        text[:at].to_owned(),
        @string.parse_int(text[at + 1:].trim_start(chars="+")) catch {
          _ => 0
        },
      )
    None => (text, 0)
  }
  let whole = mantissa.find(".").unwrap_or(mantissa.length())
  let digits = mantissa.replace(old=".", new="")
  let from = digits.length() - digits.trim_start(chars="0").length()
  let digits = digits.trim(chars="0").to_owned()
  out.write_string("\{sign}\{digits[:1]}")
  if digits.length() > 1 {
    out.write_string(".\{digits[1:]}")
  }
  out.write_string("e\{exponent + whole - 1 - from}")
}
