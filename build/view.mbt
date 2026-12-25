// The bodies as a viewer draws them: placed, coloured, hidden or not. Ported from
// `body_look` and `appearance_chain` of `crates/doc/src/appearance.rs`, `Visibility` and
// the occurrence paths of `crates/doc/src/document.rs`.

///|
/// A colour and an opacity.
fn look_in(json : Json?) -> ((Int32, Int32, Int32), Double)? {
  guard json is Some(Object(look)) &&
    look.get("color")
    is Some(Array([Number(r, ..), Number(g, ..), Number(b, ..)])) else {
    return None
  }
  let opacity = match look.get("opacity") {
    Some(Number(o, ..)) if o >= 0.0 && o <= 1.0 => o
    _ => 1.0
  }
  Some(((r.to_int(), g.to_int(), b.to_int()), opacity))
}

///|
fn object_in(json : Json?) -> Map[String, Json] {
  match json {
    Some(Object(fields)) => fields
    _ => Map([])
  }
}

///|
/// Every place a component is shown at: the occurrences it goes through, and where that
/// puts it. A part inside a flexible occurrence stands where that has its copy.
fn Document::placements(
  self : Document,
  left_out : Set[UInt64],
) -> Map[UInt64, Array[(Array[UInt64], Placement)]] {
  let inside : Map[UInt64, Array[Occurrence]] = Map([])
  for o in self.occurrences {
    if !left_out.contains(o.id) {
      match inside.get(o.parent) {
        Some(list) => list.push(o)
        None => inside[o.parent] = [o]
      }
    }
  }
  let (_, saved) = self.linked() catch { _ => ([], []) }
  let poses = @joints.Poses::of(saved)
  let posed = (path : Array[UInt64], own : Placement) => {
    if saved.is_empty() {
      return own
    }
    guard @joints.Mat::from_columns(own.columns) is Some(m) else { return own }
    Placement::{ columns: poses.in_parent(path, m).columns(), }
  }
  let out : Map[UInt64, Array[(Array[UInt64], Placement)]] = Map([])
  out[0] = [([], Placement::identity())]
  let mut level : Array[(UInt64, Array[UInt64], Placement)] = [
    (0, [], Placement::identity()),
  ]
  let mut total = 0
  for _ in 0..<MAX_PLACEMENT_DEPTH {
    let next = []
    for parent in level {
      let (component, path, at) = parent
      for o in inside.get(component).unwrap_or([]) {
        if total < MAX_SHOWN {
          total += 1
          let path = [..path, o.id]
          let at = at.times(posed(path, o.transform))
          match out.get(o.component) {
            Some(places) => places.push((path, at))
            None => out[o.component] = [(path, at)]
          }
          next.push((o.component, path, at))
        }
      }
    }
    if next.is_empty() {
      break
    }
    level = next
  }
  out
}

///|
/// Where every occurrence stands at the marker, by the path of occurrences down to it, those
/// further out first.
pub fn Model::standings(self : Model) -> Array[(Array[UInt64], Placement)] {
  let document = self.run.document
  let out = []
  for _, places in document.placements(self.run.unplaced_at(self.marker)) {
    for place in places {
      if !place.0.is_empty() {
        out.push(place)
      }
    }
  }
  out.sort_by_key(place => place.0.length())
  out
}

///|
/// The box of the body where it is shown, as tight as it is: its least and greatest corner.
pub fn Shown::bounds(self : Shown) -> (@values.Vec3, @values.Vec3)? {
  guard self.brep is Some(brep) else { return None }
  let box = exact_box(brep) catch { _ => return None }
  if box.lo.x <= box.hi.x {
    Some((box.lo, box.hi))
  } else {
    None
  }
}

///|
/// The most placements shown.
const MAX_SHOWN : Int32 = 100000

///|
/// A part of the design's file at the top, such as its `materials`, as the model was built from it.
pub fn Model::setting(self : Model, name : String) -> Json? {
  self.run.document.root.get(name)
}

///|
/// The bodies at the marker as the design shows them, in the model's order, a component
/// placed several times once for each place.
pub fn Model::bodies(self : Model) -> Array[Shown] {
  let document = self.run.document
  let looks = object_in(document.root.get("appearances"))
  let body_looks = object_in(looks.get("bodies"))
  let component_looks = object_in(looks.get("components"))
  let visibility = object_in(document.root.get("visibility"))
  let hidden = Set::from_array(
    texts(visibility.get("hidden_bodies").unwrap_or(Json::null())).unwrap_or([]),
  )
  let hidden_paths = list_in(visibility, "hidden_occurrences").map(path => {
    match path {
      Array(ids) => ids.map(id => whole(Some(id)).unwrap_or(0))
      _ => []
    }
  })
  let face_looks : Map[String, Array[(String, (Int32, Int32, Int32), Double)]] = Map([],
  )
  for item in list_in(looks, "faces") {
    if item
      is Object(
        { "body": String(body), "name": String(name), "look": look, .. },
      ) &&
      look_in(Some(look)) is Some((color, opacity)) {
      match face_looks.get(body) {
        Some(list) => list.push((name, color, opacity))
        None => face_looks[body] = [(name, color, opacity)]
      }
    }
  }
  let places = document.placements(self.run.unplaced_at(self.marker))
  let names = WorldNames::new(document, self.own_bodies())
  let images = document.mirror_images()
  let shifted = document.expressed_moves()
  let out = []
  for body in self.own_bodies() {
    let look = match look_in(body_looks.get(body.name)) {
      Some(look) => Some(look)
      None => look_in(component_looks.get(body.component.to_string()))
    }
    let on_faces = []
    if face_looks.get(body.name) is Some(list) {
      for i, face in body.shape.faces {
        for entry in list {
          if entry.0 == face.name || face.synonyms.contains(entry.0) {
            on_faces.push((i, entry.1, entry.2))
          }
        }
      }
    }
    let own = document.offset(body.name)
    for k, place in places.get(body.component).unwrap_or([]) {
      let (path, at) = place
      let at = match own {
        Some(own) => at.times(own)
        None => at
      }
      let mut why = body.not_final
      for id in path {
        if self.run.unplaced.get(id) is Some(reason) {
          why = [..why, reason]
          break
        }
      }
      if self.run.astray && !path.is_empty() {
        why = [..why, MAY_STAND_ELSEWHERE]
      }
      if self.run.edited && path.any(id => images.contains(id)) {
        why = [..why, IMAGE_NOT_FOLLOWED]
      }
      if self.run.edited && path.any(id => shifted.contains(id)) {
        why = [..why, MOVE_NOT_FOLLOWED]
      }
      let mut stands = at
      let shape = body.shape.at(at) catch {
        _ => {
          stands = Placement::identity()
          why = [
            ..why, "It is not where its component is: moving a finished body can't be done yet.",
          ]
          body.shape
        }
      }
      let outside = hidden_paths.any(h => {
        !h.is_empty() &&
        h.length() <= path.length() &&
        path[:h.length()].to_owned() == h
      })
      out.push({
        key: if k == 0 {
          body.name
        } else {
          "\{body.name}@\{path.map(id => id.to_string()).join("/")}"
        },
        revision: shape.revision,
        own_revision: body.shape.revision,
        place: stands,
        name: body.name,
        title: names.name(body.name, body.component, path),
        component: body.component,
        path,
        brep: shape.brep,
        faces: shape.faces,
        sheet: body.is_surface(),
        holes: match body.shape.metal {
          Some({ holes: Some(h), .. }) => Some(h.at(stands))
          _ => None
        },
        visible: !hidden.contains(body.name) && !outside,
        color: match look {
          Some((color, _)) => Some(color)
          None => None
        },
        opacity: match look {
          Some((_, opacity)) => opacity
          None => 1.0
        },
        face_looks: on_faces,
        features: body.changed,
        not_final: if why.is_empty() {
          None
        } else {
          Some(why.join(" "))
        },
        name_note: body.name_note,
      })
    }
  }
  out
}

///|
/// The occurrences placed as mirror images of others (`assembly.mirrors`).
fn Document::mirror_images(self : Document) -> Set[UInt64] {
  let out : Set[UInt64] = Set([])
  for item in list_in(object_in(self.root.get("assembly")), "mirrors") {
    if item is Object(mirror) && whole(mirror.get("occurrence")) is Some(id) {
      out.insert(id)
    }
  }
  out
}

///|
const IMAGE_NOT_FOLLOWED : String = "It may stand elsewhere: it is the mirror image of another part, and following that after a change can't be done yet."

///|
/// The occurrences moved by expressions (`expressed_moves`).
fn Document::expressed_moves(self : Document) -> Set[UInt64] {
  let out : Set[UInt64] = Set([])
  for item in list_in(self.root, "occurrences") {
    if item is Object(o) &&
      !list_in(o, "expressed_moves").is_empty() &&
      whole(o.get("id")) is Some(id) {
      out.insert(id)
    }
  }
  out
}

///|
const MOVE_NOT_FOLLOWED : String = "It may stand elsewhere: it was moved by an expression, and following that after a change can't be done yet."
