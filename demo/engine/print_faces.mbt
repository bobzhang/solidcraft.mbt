// The face each body is printed on (`body.print_face`): kept in the design, and turned down onto the
// plate at Z = 0, the centre of mass over the origin, in a file made for printing.

///|
/// `{"body", "face", "point"}` marks a flat face of a body, `{"body"}` alone takes the mark away.
#export_name("print_face")
pub fn print_face(text : String) -> String {
  changed(shapes=false, solve=false, s => {
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let (b, _) = body_of(s, Some(Json::object(asked)))
    let root = s.model.design.root()
    let marks = print_marks(s)
    if asked.contains("face") {
      let (at, _, _) = picked_face(s, { "face": Json::object(asked) })
      guard asked.get("face") is Some(Number(index, ..)) &&
        b.faces.get(index.to_int()) is Some(face) else {
        raise Unfit("The picked face is not there any more.")
      }
      let name = whole_name(face.name)
      guard face.verified && maker(name) is Some(made_by) else {
        raise Unfit(
          "This face can't be the print face: it has no name of its own that lasts.",
        )
      }
      let to = match Inward::of(b) {
        Some(inward) => inward.apply(at, 1.0)
        None => at
      }
      marks[b.name] = {
        "body": Json::string(b.name),
        "origin_feature": Json::number(made_by),
        "name": Json::string(name),
        "point": point(to),
        "certificate": { "kind": "lineage" },
      }
    } else {
      marks.remove(b.name)
    }
    keep_table(root, "print_faces", marks)
    s.model.design.take_root(root)
  })
}

///|
fn print_marks(s : Session) -> Map[String, Json] {
  match s.model.setting("print_faces") {
    Some(Object(marks)) => marks.copy()
    _ => Map([])
  }
}

///|
/// The index of the face a body is printed on; -1 when the marked one is not there or not flat.
fn printed_on(
  s : Session,
  marks : Map[String, Json],
  b : @build.Shown,
) -> Int32? {
  guard marks.get(b.name) is Some(Object({ "name": String(name), .. } as mark)) else {
    return None
  }
  // An earlier version may have given this name to the wall across, so its place decides.
  let by_name = () => b.faces.search_by(f => whole_name(f.name) == name)
  let index = match vec(mark.get("point")) {
    Some(near) =>
      match s.model.locate_face(b, name, b.place.point(near)) {
        At(index, ..) => Some(index)
        Several(_) => by_name()
        Gone | Unsure => None
      }
    None => by_name()
  }
  guard index is Some(index) &&
    b.brep is Some(brep) &&
    brep.faces.get(index) is Some({ surface: Plane(..) | PlaneThrough(..), .. }) else {
    return Some(-1)
  }
  Some(index)
}

///|
/// The points of a body's mesh with its print face on the plate; as they are, with why, when it has
/// a print face that can't be used.
fn laid_down(
  s : Session,
  b : @build.Shown,
  positions : Array[@values.Vec3],
) -> (Array[@values.Vec3], String?) {
  guard printed_on(s, print_marks(s), b) is Some(index) else {
    return (positions, None)
  }
  let as_it_lies = why => {
    (positions, Some("\{b.title} is in the file as it lies: \{why}."))
  }
  guard index >= 0 &&
    b.brep is Some(brep) &&
    brep.faces[index].surface
    is (Plane(origin=at, ..) | PlaneThrough(origin=at, ..)) else {
    return as_it_lies("its print face is not there any more")
  }
  let normal = try {
    let (_, normal, _) = picked_face(s, {
      "face": {
        "body": Json::string(b.key),
        "face": Json::number(index.to_double()),
        "point": point(at),
      },
    })
    normal
  } catch {
    _ => return as_it_lies("its print face is not flat")
  }
  let centre = @tess.measure(brep).centre catch {
      _ => return as_it_lies("it has no centre of mass")
    }
  // The turn that takes the normal to −Z; half a turn about X when it points straight up.
  let v : @values.Vec3 = { x: -normal.y, y: normal.x, z: 0, }
  let c = -normal.z
  let long = dot(v, v)
  let turned = (p : @values.Vec3) => {
    if long <= 1.0e-24 {
      if c > 0 {
        p
      } else {
        { x: p.x, y: -p.y, z: -p.z, }
      }
    } else {
      p + cross(v, p) + cross(v, cross(v, p)).scale((1.0 - c) / long)
    }
  }
  let middle = turned(centre)
  let to : @values.Vec3 = { x: -middle.x, y: -middle.y, z: -turned(at).z, }
  (positions.map(p => turned(p) + to), None)
}
