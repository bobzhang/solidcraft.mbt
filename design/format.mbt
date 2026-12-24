// The number of a design's format. Ported from `crates/doc/src/format.rs` and
// `crates/format/src/lib.rs`.
//
// The original brings an older design up to date in steps, one for each change of the
// format, before anything else reads it, and saves it in its own format. Here a design
// keeps the format it has, so the original still takes all those steps when it opens
// the file. What a sketch says by itself is brought up to date where it is read:
// `wire_spaces` below, and `format/v69/equation-curve-degrees.rs` by
// `@sketch.Sketch::open`. The steps that change what features make, or what their
// references name, are in `steps.mbt`: whoever builds the design's bodies takes them on
// what it read of the file (`Design::take_steps`).

///|
/// The format of the version this was ported from. No release had this number yet, so
/// a design of it lists the changes it has.
const CURRENT : UInt32 = 100U

///|
/// The changes of that format, `format/pending/`.
let pending_changes : Array[String] = [
  "bend-keeps-overhang", "chamfer-overflow", "rib-new-body", "surface-loft-centerline",
]

///|
const DRAWING_NOT_A_DESIGN : String = "this file is a SolidCraft drawing, not a design: give it a .scdwg name and open that (the design it draws opens with it)"

///|
/// How deep the JSON of a design nests.
const MAX_DEPTH : Int32 = 127

///|
/// A design's timeline has no more features.
const MAX_FEATURES : Int32 = 10000

///|
fn parse(text : String) -> Json raise DesignError {
  if @jsontext.depth(text) > MAX_DEPTH {
    raise Invalid("nested too deeply")
  }
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true) catch {
    e => raise Invalid(e.to_string())
  }
}

///|
/// The number that is all of `text`, when it fits 32 bits.
fn version_number(text : StringView) -> UInt32? {
  guard !text.is_empty() else { return None }
  let mut n = 0UL
  for c in text {
    guard c is ('0'..<='9') else { return None }
    n = n * 10 + (c.to_int() - '0').to_uint64()
    guard n <= 0xFFFF_FFFFUL else { return None }
  }
  Some(n.to_uint())
}

///|
/// The format of a design and the changes it lists, checked.
fn read_format(
  fields : Map[String, Json],
) -> (UInt32, Array[String]) raise DesignError {
  let not_ours = why => Invalid("not a SolidCraft design (\{why})")
  let version = match fields.get("format") {
    // The first designs did not say.
    None => 1U
    Some(String(format)) => {
      if format.has_prefix("solidcraft-drawing/") {
        raise Invalid(DRAWING_NOT_A_DESIGN)
      }
      let n = match format.strip_prefix("solidcraft/") {
        Some(n) => Some(n)
        None => format.strip_prefix("solvecraft/")
      }
      guard n is Some(n) && version_number(n) is Some(n) else {
        raise not_ours("format `\{format}`")
      }
      n
    }
    Some(_) => raise not_ours("format is not a string")
  }
  if version == 0 {
    raise not_ours("format 0")
  }
  let bad_list = Invalid(
    "damaged design: `format_pending` is not a short list of names",
  )
  let changes = []
  match fields.get("format_pending") {
    None => ()
    Some(Array(names)) if names.length() <= 1000 =>
      for name in names {
        guard name is String(name) && @utf8.encode(name).length() <= 128 else {
          raise bad_list
        }
        changes.push(name)
      }
    Some(_) => raise bad_list
  }
  (version, changes)
}

///|
/// Did a later version save the design.
fn is_newer(version : UInt32, changes : Array[String]) -> Bool {
  version > CURRENT ||
  (version == CURRENT && !changes.all(c => pending_changes.contains(c)))
}

///|
/// The JSON of a sketch from before format 10, whose 3D curves did not say where their
/// coordinates are: the kind of link that made a curve tells. Ported from
/// `legacy_wire_spaces` and `finish_decode`, and `WireSpace::from_legacy_link` in
/// `crates/sketch/src/wire.rs`.
fn wire_spaces(sketch : Json) -> Json {
  guard sketch is Object(fields) && fields.get("wires") is Some(Array(wires)) else {
    return sketch
  }
  let in_component = Map([])
  if fields.get("links") is Some(Array(links)) {
    for link in links {
      if link is Object(link) &&
        link.get("id") is Some(String(id)) &&
        !in_component.contains(id) {
        let source = match link.get("source") {
          Some(Object({ "type": String(source), .. })) => source
          _ => ""
        }
        in_component[id] = link.get("kind") is Some(String("include")) ||
          source
          is ("on_surface" | "intersection" | "iso" | "helix" | "face_offset")
      }
    }
  }
  let wires = wires.map(wire => {
    guard wire is Object(wire) && !wire.contains("space") else { return wire }
    let component = wire.get("link") is Some(String(id)) &&
      in_component.get(id) is Some(true)
    let wire = wire.copy()
    wire["space"] = Json::string(if component { "component" } else { "world" })
    Json::object(wire)
  })
  let fields = fields.copy()
  fields["wires"] = Json::array(wires)
  Json::object(fields)
}
