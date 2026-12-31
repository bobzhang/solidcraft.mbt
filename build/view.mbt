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
  let face_looks : Map[String, Array[FacePaint]] = Map([])
  for item in list_in(looks, "faces") {
    if item is Object({ "body": String(body), .. } as fields) &&
      FacePaint::read(fields) is Some(paint) {
      match face_looks.get(body) {
        Some(list) => list.push(paint)
        None => face_looks[body] = [paint]
      }
    }
  }
  let places = document.placements(self.run.unplaced_at(self.marker))
  let names = WorldNames::new(document, self.own_bodies())
  let out = []
  for body in self.own_bodies() {
    let look = match Paint::given(body_looks.get(body.name)) {
      Some(look) => Some(look)
      None =>
        match Paint::given(component_looks.get(body.component.to_string())) {
          Some(look) => Some(look)
          None => body.file_look.bind(l => l.body)
        }
    }
    let on_faces : Array[(Int32, Paint)] = []
    let unsure = []
    for paint in face_looks.get(body.name).unwrap_or([]) {
      let (faces, sure) = document.painted(body.shape, paint)
      if !sure {
        unsure.push(paint.name.unwrap_or("a face"))
      }
      // A later colour takes the place of an earlier one.
      on_faces.retain(x => !faces.contains(x.0))
      for i in faces {
        on_faces.push((i, paint.paint))
      }
    }
    // A look given to the body takes the place of all colours from its file, one given to a face
    // that of the face's.
    if body.file_look is Some(from_file) && !body_looks.contains(body.name) {
      let given = Set::from_iter(on_faces.iter().map(x => x.0))
      for entry in from_file.on(body.shape.faces) {
        if !given.contains(entry.0) {
          on_faces.push(entry)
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
      if self.crossing_note(body) is Some(note) {
        why = [..why, note]
      }
      for id in path {
        if self.run.unplaced.get(id) is Some(reason) {
          why = [..why, reason]
          break
        }
      }
      if self.run.astray && !path.is_empty() {
        why = [
          ..why,
          if self.run.wanders is Some(name) {
            "It may stand elsewhere: joints tie \{name} to a part inside it whose position is captured, and SolidCraft moves \{name} again each time it opens the design. Delete or suppress one of these joints."
          } else {
            MAY_STAND_ELSEWHERE
          },
        ]
      }
      for id in path {
        if self.run.behind.get(id) is Some(reason) {
          why = [..why, reason]
          break
        }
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
        metal: body.shape.metal is Some(_),
        holes: match body.shape.metal {
          Some({ holes: Some(h), .. }) => Some(h.at(stands))
          _ => None
        },
        visible: !hidden.contains(body.name) && !outside,
        color: look.map(l => l.color),
        color_name: look.bind(l => l.name),
        opacity: match look {
          Some(l) => l.opacity
          None => 1.0
        },
        face_looks: on_faces.map(x => (x.0, x.1.color, x.1.opacity)),
        face_color_names: on_faces.filter_map(x => {
          x.1.name.map(name => (x.0, name))
        }),
        face_looks_doubt: if unsure.is_empty() {
          None
        } else {
          Some(
            "The colour given to \{unsure.map(n => "`\{elided(n)}`").join(", ")} may belong on another face.",
          )
        },
        features: body.changed,
        not_final: if why.is_empty() {
          None
        } else {
          Some(why.join(" "))
        },
        threads: body.threads.map(t => t.moved(stands).unwrap_or(t)),
        threads_doubt: body.threads_doubt,
        remark: body.shape.metal.bind(m => m.remark),
        name_note: body.name_note,
      })
    }
  }
  out
}
