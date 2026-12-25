// Ported from crates/doc/src/saved_sections.rs and crates/engine/src/cmd/section.rs
// (`inspect.section.save`, `rename`, `delete`): the cuts through the model a design keeps by name.

///|
/// The most planes a cut has; a slice counts as two.
const MOST_PLANES : Int32 = 6

///|
/// A plane of a cut: what lies on the side its normal points to is hidden.
#derive(Eq, @debug.Debug)
pub(all) struct SectionPlane {
  /// 1 to 6.
  id : UInt64
  origin : @values.Vec3
  normal : @values.Vec3
  /// Kept, but cutting nothing.
  hidden : Bool
  /// Both sides are hidden but for a slab this thick about the plane.
  slice : Double?
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct SavedSection {
  name : String
  planes : Array[SectionPlane]
  /// Whether the cut faces are hatched.
  hatch : Bool
}

///|
/// The cuts the design keeps, in the order they were made.
pub fn Design::saved_sections(
  self : Design,
) -> Array[SavedSection] raise DesignError {
  let root = self.root()
  match root.get("saved_sections") {
    None => []
    Some(Array(list)) => list.map(read_section)
    _ => raise Invalid("the design's saved sections can't be read")
  }
}

///|
fn read_section(item : Json) -> SavedSection raise DesignError {
  let bad = Invalid("the design's saved sections can't be read")
  guard item is Object(item) && item.get("name") is Some(String(name)) else {
    raise bad
  }
  let planes = match item.get("planes") {
    None => []
    Some(Array(planes)) => planes
    _ => raise bad
  }
  let flag = (of : Map[String, Json], key : String, usual : Bool) => {
    match of.get(key) {
      None => usual
      Some(True) => true
      Some(False) => false
      _ => raise bad
    }
  }
  {
    name,
    planes: planes.map(plane => {
      guard plane is Object(plane) &&
        whole(plane.get("id")) is Some(id) &&
        point(plane.get("origin")) is Some(origin) &&
        point(plane.get("normal")) is Some(normal) else {
        raise bad
      }
      let slice = match plane.get("slice") {
        None | Some(Null) => None
        Some(Number(t, ..)) => Some(t)
        _ => raise bad
      }
      { id, origin, normal, hidden: flag(plane, "hidden", false), slice, }
    }),
    hatch: flag(item, "hatch", true),
  }
}

///|
fn point(json : Json?) -> @values.Vec3? {
  guard json is Some([Number(x, ..), Number(y, ..), Number(z, ..)]) else {
    return None
  }
  Some(@values.vec3(x, y, z))
}

///|
/// Why the cut can't be shown, for one from a file, which can hold anything.
pub fn SavedSection::fault(self : SavedSection) -> String? {
  if self.planes.length() > MOST_PLANES {
    return Some(
      "the saved section \"\{self.name}\" has more than \{MOST_PLANES} planes",
    )
  }
  for i, p in self.planes {
    let n = p.normal
    let length = (n.x * n.x + n.y * n.y + n.z * n.z).sqrt()
    if p.id < 1UL ||
      p.id > MOST_PLANES.to_uint64() ||
      self.planes[:i].iter().any(o => o.id == p.id) ||
      !(p.origin.x + p.origin.y + p.origin.z).is_finite() ||
      !((length - 1.0).abs() <= 1.0e-6) ||
      (p.slice is Some(t) && !(t.is_finite() && t >= 0.0)) {
      return Some(
        "the saved section \"\{self.name}\" holds a plane that can't be shown",
      )
    }
  }
  None
}

///|
fn section_name(name : String) -> String raise DesignError {
  let name = name.trim().to_owned()
  if name == "" || name.iter().count() > 128 {
    raise Invalid("a name must be 1…128 characters")
  }
  name
}

///|
/// Keeps a cut under its name, in place of one of that name.
pub fn Design::save_section(
  self : Design,
  section : SavedSection,
) -> Unit raise DesignError {
  let section = { ..section, name: section_name(section.name), }
  if section.planes.is_empty() {
    raise Invalid("there is no section to save: make one first")
  }
  if section.fault() is Some(why) {
    raise Invalid(why)
  }
  let cuts = section.planes
    .iter()
    .fold(init=0, (n, p) => n + (if p.slice is Some(_) { 2 } else { 1 }))
  if cuts > MOST_PLANES {
    raise Invalid(
      "a section cuts with at most \{MOST_PLANES} planes, a slice counting as two",
    )
  }
  let all = self.saved_sections()
  match all.search_by(s => s.name == section.name) {
    Some(i) => all[i] = section
    None => {
      if all.length() >= 100 {
        raise Invalid("too many saved sections")
      }
      all.push(section)
    }
  }
  self.keep_sections(all)
}

///|
pub fn Design::rename_section(
  self : Design,
  from : String,
  to : String,
) -> Unit raise DesignError {
  let all = self.saved_sections()
  guard all.search_by(s => s.name == from) is Some(i) else {
    raise Invalid("no saved section \"\{from}\"")
  }
  let to = section_name(to)
  if all.search_by(s => s.name == to) is Some(j) && j != i {
    raise Invalid("another saved section is called \"\{to}\"")
  }
  all[i] = { ..all[i], name: to, }
  self.keep_sections(all)
}

///|
pub fn Design::delete_section(
  self : Design,
  name : String,
) -> Unit raise DesignError {
  let all = self.saved_sections()
  guard all.search_by(s => s.name == name) is Some(i) else {
    raise Invalid("no saved section \"\{name}\"")
  }
  all.remove(i) |> ignore
  self.keep_sections(all)
}

///|
fn Design::keep_sections(
  self : Design,
  all : Array[SavedSection],
) -> Unit raise DesignError {
  let text = Json::array(
    all.map(s => {
      Json::object({
        "name": Json::string(s.name),
        "planes": Json::array(
          s.planes.map(p => {
            let plane : Map[String, Json] = {
              "id": Json::number(p.id.to_double()),
              "origin": p.origin.to_json(),
              "normal": p.normal.to_json(),
            }
            if p.hidden {
              plane["hidden"] = Json::boolean(true)
            }
            if p.slice is Some(t) {
              plane["slice"] = Json::number(t)
            }
            Json::object(plane)
          }),
        ),
        "hatch": Json::boolean(s.hatch),
      })
    }),
  )
  let edits = self.edits()
  let root = edits.places.root()
  match edits.places.field(root, "saved_sections") {
    Some(at) => edits.put(at, text)
    None => edits.add_fields(root, [("saved_sections", text)])
  }
  self.become(self.with_edits(edits))
}
