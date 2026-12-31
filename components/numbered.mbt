// Faces that a linked design tells apart only by a number, and what here is on one of them.

///|
/// Whether a face's name tells it from others by a number, as in `F4:face:7` or `F2:side#3`.
/// SolidCraft may count such faces in another order: 26 of 55 bodies with such names had others
/// there, some of them on another face. Where a link's design is read again, a joint would then
/// follow the wrong face. Of 44 bodies without such names, none had a name on another face.
/// The names a linked part's faces have from its file (`F7:link:3e…`) are the same in both.
fn is_numbered(name : String) -> Bool {
  let mut after = false
  for c in name.replace_all(old=":link:", new=":link ") {
    if after && c is ('0'..<='9') {
      return true
    }
    after = c is (':' | '#' | '~')
  }
  false
}

///|
/// What to say when a design with such faces is linked. `None` when it has none.
fn Taken::numbered(self : Taken) -> String? {
  let names = self.bodies
    .iter()
    .filter(b => b.faces.iter().any(is_numbered))
    .map(b => b.name)
    .to_array()
  if names.is_empty() {
    return None
  }
  let shown = names.iter().take(5).join(", ")
  let more = if names.length() > 5 {
    " and \{names.length() - 5} more"
  } else {
    ""
  }
  Some(
    "faces of \{shown}\{more} have only numbers for names: after Update Links in SolidCraft, check what is joined to them",
  )
}

///|
/// Such faces of a link's bodies: the names they have in this design, and in the linked one.
fn numbered_faces(
  model : @build.Model,
  feature : UInt64,
  version : Version,
) -> Map[String, String] {
  let out = Map([])
  guard model.features().iter().find_first(f => f.id == feature) is Some(f) else {
    return out
  }
  let bodies = f.after.filter(b => b.feature == feature)
  if bodies.length() != version.faces.length() {
    return out
  }
  for i, b in bodies {
    let names = version.faces[i]
    if names.length() != b.shape.faces.length() {
      continue
    }
    for k, face in b.shape.faces {
      if is_numbered(names[k]) {
        out[face.name] = names[k]
      }
    }
  }
  out
}

///|
/// A face of `faces` that a value names.
fn named_in(value : Json, faces : Map[String, String]) -> String? {
  match value {
    String(text) =>
      match faces.get(text) {
        Some(name) => Some(name)
        None =>
          // An edge is named by its faces.
          if text.contains(":link:") {
            faces.iter().find_first(f => text.contains(f.0)).map(f => f.1)
          } else {
            None
          }
      }
    Array(items) => items.iter().filter_map(v => named_in(v, faces)).head()
    Object(fields) => fields.values().filter_map(v => named_in(v, faces)).head()
    _ => None
  }
}

///|
/// The joints and steps of this design that are on one of `faces`, each in a sentence. Joints that
/// the linked design gives its own parts, `theirs`, follow it.
fn Tree::on_numbered(
  self : Tree,
  feature : UInt64,
  faces : Map[String, String],
  theirs : Set[UInt64],
  part : String,
) -> Array[String] {
  let out = []
  if faces.is_empty() {
    return out
  }
  let say = (what : String, face : String) => {
    out.push(
      "\{what} is on a face of \{part} that has only a number for a name (\{face}): check it, that number may be another face's now",
    )
  }
  for j in self.joint_list() {
    if !theirs.contains(id_at(j, "id")) &&
      named_in(Json::object(j), faces) is Some(face) {
      say("joint \{text_at(j, "name")}", face)
    }
  }
  for f in self.features() {
    if id_at(f, "id") != feature &&
      named_in(Json::object(f), faces) is Some(face) {
      say(text_at(f, "name"), face)
    }
  }
  out
}

///|
/// The ids of the joints that a link's design gives its own parts here.
fn Tree::theirs(self : Tree, component : UInt64) -> Set[UInt64] {
  let out = Set([])
  for _, of in flexible_of(self.kept(component)) {
    for _, joint in of {
      out.insert(joint)
    }
  }
  out
}

///|
/// What to say to whoever puts joint `joint` on a face of a linked part that has only a number for
/// a name, while another face can still be picked: one sentence for each such part.
pub fn numbered_face_notes(
  model : @build.Model,
  joint : UInt64,
) -> Array[String] {
  let tree = read(model) catch { _ => return [] }
  let out = []
  guard tree.joint_list().iter().find_first(j => id_at(j, "id") == joint)
    is Some(j) else {
    return out
  }
  for c in tree.components() {
    let component = id_at(c, "id")
    guard tree.link(component) is Some(link) &&
      tree
      .features()
      .iter()
      .find_first(f => id_at(f, "id") == id_at(link, "feature"))
      is Some(f) &&
      !tree.theirs(component).contains(joint) else {
      continue
    }
    let held = with_records(model, f) catch { _ => f }
    let faces = numbered_faces(
      model,
      id_at(link, "feature"),
      version(link, held),
    )
    if named_in(Json::object(j), faces) is Some(face) {
      out.push(
        "this face of \{tree.name(component)} has only a number for a name (\{face}): after Update Links in SolidCraft the joint may be on another one. Pick another face if you can.",
      )
    }
  }
  out
}
