// Which faces the colours given to faces are on: `apply_face_overrides_from`, `near_pieces` and
// `joined` of crates/doc/src/appearance.rs.

///|
/// A colour given to a face: the face's name, where it was picked, and the colour.
priv struct FacePaint {
  name : String?
  point : @values.Vec3?
  strict : Bool
  paint : Paint
}

///|
fn FacePaint::read(fields : Map[String, Json]) -> FacePaint? {
  guard Paint::given(fields.get("look")) is Some(paint) else { return None }
  let point = Some(vector_in(fields, "point")) catch { _ => None }
  Some({
    name: text_in(fields, "name"),
    point,
    strict: is_on(fields, "strict_name"),
    paint,
  })
}

///|
/// The faces of `shape` that `paint` is on: the named one, all pieces it was cut into and those of
/// the same face joined to them; when no face has the name, the face at the point.
///
/// Faces that only have a number are told by the point, as SolidCraft may number them otherwise.
/// The second value says whether these are sure to be the faces SolidCraft colours.
fn Document::painted(
  self : Document,
  shape : Shape,
  paint : FacePaint,
) -> (Array[Int32], Bool) {
  guard shape.brep is Some(brep) && EdgeTable::of(shape) is Some(table) else {
    return ([], false)
  }
  // Faces from the nearest to the point on.
  let mut far : Array[Double]? = None
  let distances = () => {
    if far is None {
      far = match paint.point {
        Some(p) if p.is_finite() =>
          Some(face_distances(brep, p)) catch {
            _ => None
          }
        _ => None
      }
    }
    far
  }
  let on = (faces : Array[Int32], reach : Double) => {
    guard distances() is Some(far) else { return [] }
    faces.filter(i => far.get(i) is Some(d) && d <= reach)
  }
  // The one of `faces` that the point is on. None where it is on several, or on none.
  let seed = (faces : Array[Int32]) => {
    for k in [1.0e-6, 1.0e-4, 1.0e-2, 0.05] {
      let near = on(faces, table.size * k + 1.0e-6 * k)
      if near is [_, ..] {
        return near
      }
    }
    []
  }
  if paint.name is Some(name) {
    let name = face_written_now(name)
    // A band's name of version 21 that no face has now, and that several may answer to.
    if name.contains(":blend(") &&
      !shape.faces.any(face => face.name == name) &&
      shape.faces.filter(face => face.before() == name) is [own] &&
      own.name != name {
      let one = table.former_band(
        name,
        paint.point.unwrap_or(@values.vec3_zero),
      )
      return match one {
        Some(i) if shape.faces[i].before() == name => ([i], true)
        _ => ([], false)
      }
    }
    let all = shape.faces.mapi((i, _) => i)
    let named = all.filter(i => {
      table.level(i, name) is Some(level) && level.exactly()
    })
    // Up to version 21 another face may have had this name: the point tells, and there is a doubt.
    let former = all.filter(i => {
      !named.contains(i) && shape.faces[i].before() == name
    })
    if paint.strict {
      return (named, !named.is_empty() && former.is_empty())
    }
    if !named.is_empty() && !former.is_empty() {
      match seed([..named, ..former]) {
        [one] if named.contains(one) => ()
        [one] =>
          return (
            table.joined(table.with_stem(shape.faces[one].name), [one]),
            false,
          )
        _ => return (named, false)
      }
    }
    if numbered_maker(name) is Some(maker) {
      let alike = all.filter(i => {
        numbered_maker(shape.faces[i].name) == Some(maker)
      })
      if alike.length() > 1 {
        return match seed(alike) {
          [one] =>
            (table.joined(table.with_stem(shape.faces[one].name), [one]), true)
          _ => (named, false)
        }
      }
    }
    let stems = table.with_stem(name)
    let doubtful = named.any(i => shape.faces[i].level)
    let hits = if doubtful || (named.is_empty() && stems.length() > 1) {
      match seed(stems) {
        [] => if doubtful { return (named, false) } else { stems }
        [one] => table.joined(stems, [one])
        [one, ..] as several => {
          let group = table.joined(stems, [one])
          if !several.all(i => group.contains(i)) {
            return (group, false)
          }
          group
        }
      }
    } else if named.is_empty() {
      stems
    } else if table.are_pieces(name, named) {
      named
    } else {
      table.joined(stems, named)
    }
    if !hits.is_empty() {
      return (hits, true)
    }
    if self.maker_gone(name) {
      return ([], true)
    }
  }
  match distances() {
    None => ([], false)
    Some(far) => {
      let least = far.fold(init=@double.infinity, fmin)
      if least > table.size * 0.05 + 1.0e-6 {
        return ([], true)
      }
      // The app asks its mesh, so two as near can't be told apart.
      match
        far
        .mapi((i, d) => (i, d))
        .filter(x => x.1 <= least + table.size * 1.0e-4) {
        [(one, _)] => ([one], true)
        _ => ([], false)
      }
    }
  }
}

///|
/// Whether the step that made the face of this name is deleted or left out (`face_maker_out_of_effect`).
fn Document::maker_gone(self : Document, name : String) -> Bool {
  guard maker_of(name) is Some(id) else { return false }
  match self.feature(id) {
    Some(f) => f.suppressed
    None => true
  }
}

///|
/// `group` with every face of `hits` joined to it by an edge.
fn EdgeTable::joined(
  self : EdgeTable,
  hits : Array[Int32],
  group : Array[Int32],
) -> Array[Int32] {
  let out = group.copy()
  let mut grown = true
  while grown {
    grown = false
    for side in self.sides {
      if side.any(i => out.contains(i)) {
        for i in side {
          if hits.contains(i) && !out.contains(i) {
            out.push(i)
            grown = true
          }
        }
      }
    }
  }
  out.sort()
  out
}

///|
/// Whether `name` is that of a piece a step gave a role to, which stands for itself alone
/// (`is_split_piece_match`).
fn EdgeTable::are_pieces(
  self : EdgeTable,
  name : String,
  named : Array[Int32],
) -> Bool {
  if !piece_roles(name).is_empty() {
    return true
  }
  strip_piece(instance_suffix(name).0) != instance_suffix(name).0 &&
  named.all(i => {
    self.faces.get(i) is Some(face) &&
    !piece_roles(face.name).is_empty() &&
    face.synonyms.contains(name)
  })
}
