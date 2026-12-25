// A sketch on a flat face, kept on that face: SolidCraft saves which face it is, by its name,
// and where the sketch lies in the face's own frame, so that the sketch goes with the face.
// Ported from `capture_face_anchor` of `crates/doc/src/face_anchor.rs` and `lineage_frame` of
// `config_certificates.rs`.

///|
/// The name of a face before later steps cut it up: `F2:top` of `F2:top#[F4:side:l1]`.
fn whole_name(name : String) -> String {
  let mut depth = 0
  for i, c in name {
    match c {
      '(' | '[' => depth += 1
      ')' | ']' => depth -= 1
      '#' if depth == 0 => return name[:i].to_owned()
      _ => ()
    }
  }
  name
}

///|
/// The feature that made a face, by the face's name.
fn maker(name : String) -> Double? {
  guard name.strip_prefix("F") is Some(rest) else { return None }
  let mut id = 0.0
  let mut digits = 0
  for c in rest {
    match c {
      '0'..<='9' => {
        id = id * 10.0 + (c.to_int() - '0').to_double()
        digits += 1
      }
      ':' if digits > 0 && digits < 16 => return Some(id)
      _ => return None
    }
  }
  None
}

///|
/// The plane of a sketch on the picked face, as a design saves it. A face of a placed body or
/// of a sheet, and one that no name tells for sure, give a plane that stays where it is. With
/// `sure` the caller knows that the name tells: the ends of the members of a frame.
fn face_plane(
  s : Session,
  asked : Map[String, Json],
  sure~ : Bool = false,
) -> (@values.Plane, Json) raise Unfit {
  let (at, normal, _) = picked_face(s, asked)
  guard @geom.plane_from_normal(normal.scale(dot(at, normal)), normal)
    is Some(plane) else {
    raise Unfit("Pick a flat face.")
  }
  let plane : @values.Plane = {
    origin: tidy(plane.origin),
    x: tidy(plane.x),
    y: tidy(plane.y),
  }
  let own : Json = {
    "origin": point(plane.origin),
    "x_dir": point(plane.x),
    "y_dir": point(plane.y),
  }
  let still : Json = { "type": "custom", "plane": own }
  let (b, _) = body_of(s, asked.get("face"))
  guard b.component == 0 &&
    !b.sheet &&
    Inward::of(b) is None &&
    asked.get("face") is Some(Object({ "face": Number(index, ..), .. })) &&
    b.faces.get(index.to_int()) is Some(face) &&
    (face.verified || sure) else {
    return (plane, still)
  }
  let name = whole_name(face.name)
  guard maker(name) is Some(made_by) else { return (plane, still) }
  // A face in pieces is not found again by the build yet.
  guard face.name == name &&
    b.faces.filter(other => whole_name(other.name) == name).length() == 1 else {
    return (plane, still)
  }
  // The frame a face has from its plane alone.
  let axes : Array[@values.Vec3] = [
    { x: 1, y: 0, z: 0, },
    { x: 0, y: 1, z: 0, },
    { x: 0, y: 0, z: 1, },
  ]
  guard axes.iter().find_first(a => dot(a, normal).abs() < 0.6) is Some(axis) else {
    return (plane, still)
  }
  let flat = axis - normal.scale(dot(axis, normal))
  let x = flat.scale(1.0 / flat.len())
  let y = cross(normal, x)
  let from = plane.origin - normal.scale(dot(at, normal))
  let in_frame = (v : @values.Vec3) => {
    let v = tidy({ x: dot(v, x), y: dot(v, y), z: 0, })
    Json::array([Json::number(v.x), Json::number(v.y)])
  }
  (
    plane,
    {
      "type": "face",
      "plane": own,
      "at": point(at),
      "name": Json::string(face.name),
      "anchor": {
        "target": {
          "body": Json::string(b.name),
          "origin_feature": Json::number(made_by),
          "name": Json::string(name),
          "point": point(at),
          "certificate": { "kind": "lineage" },
        },
        "component": 0,
        "path": [],
        "author_path": [],
        "coordinates": in_frame(from),
        "x_axis": in_frame(plane.x),
      },
    },
  )
}
