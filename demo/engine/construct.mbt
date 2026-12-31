// Construction planes, axes and points, and the references they are built on, as SolidCraft's
// commands save them (`crates/engine/src/cmd/construct.rs`, `plane_offset` and `plane_angle` of
// `cmd/features.rs`, `GeoRef::name_picks_on` of `crates/doc/src/construct.rs`).

///|
/// The construction `picked` names, where the design has it.
fn constructed(
  s : Session,
  picked : Json?,
) -> (UInt64, @build.Constructed)? raise Unfit {
  guard picked is Some(Object({ "construct": Number(id, ..), .. })) else {
    return None
  }
  let id = id.to_uint64()
  match s.model.constructions().iter().find_first(c => c.0 == id) {
    Some(found) => Some(found)
    None => raise Unfit("That construction is not there any more.")
  }
}

///|
/// The body a pick is on: constructions are built on the design's own bodies.
fn built_on(
  s : Session,
  picked : Json?,
) -> (@build.Shown, @brep.Brep) raise Unfit {
  let (b, brep) = body_of(s, picked)
  if b.component != 0 || Inward::of(b) is Some(_) {
    raise Unfit(
      "This port can't do that yet: a construction on a body of a component.",
    )
  }
  (b, brep)
}

///|
/// A pick as a design saves it: a plane, axis or point by its name, or a face, an edge or a
/// corner by the names it has and the place it was picked at.
fn geo_ref(s : Session, picked : Json?, what : String) -> Json raise Unfit {
  match picked {
    Some(Object({ "name": String("O"), .. })) => { "type": "origin" }
    Some(Object({ "name": String("X" | "Y" | "Z" as axis), .. })) =>
      { "type": "world", "axis": Json::string(axis) }
    Some(Object({ "name": String(name), .. })) =>
      {
        "type": "plane",
        "plane": { "type": "origin", "name": Json::string(name) },
      }
    Some(Object({ "construct": id, .. })) =>
      match constructed(s, picked) {
        Some((_, Plane(_))) =>
          {
            "type": "plane",
            "plane": { "type": "construction", "feature": id },
          }
        Some((_, Axis(_, _))) => { "type": "axis", "feature": id }
        _ => { "type": "construct_point", "feature": id }
      }
    Some(Object({ "corner": _, .. } as spot)) => {
      let (b, brep) = built_on(s, picked)
      let at = corner_at(brep, Json::object(spot))
      let names = b.edge_names()
      let meet = []
      for i, edge in brep.edges {
        let ends = [edge.vertices.0, edge.vertices.1]
        if ends.any(v => (brep.vertices[v].point - at).len() <= 1.0e-6) &&
          names[i] != "" &&
          !meet.contains(names[i]) {
          meet.push(names[i])
        }
      }
      meet.sort()
      let out : Map[String, Json] = {
        "type": Json::string("vertex"),
        "at": point(at),
      }
      if meet.length() >= 2 && meet.length() <= MOST_AT_A_CORNER {
        out["edges"] = Json::array(meet.map(n => Json::string(n)))
      }
      Json::object(out)
    }
    Some(Object({ "edge": Number(index, ..), "point": at, .. })) => {
      let (b, brep) = built_on(s, picked)
      guard brep.edges.get(index.to_int()) is Some(edge) &&
        vec(Some(at)) is Some(at) else {
        raise Unfit("The picked edge is not there any more.")
      }
      let at = match edge.curve {
        Line(..) =>
          (brep.vertices[edge.vertices.0].point +
          brep.vertices[edge.vertices.1].point).scale(0.5)
        _ => at
      }
      {
        "type": "edge",
        "at": point(at),
        "name": Json::string(b.edge_names()[index.to_int()]),
      }
    }
    Some(Object({ "face": Number(index, ..), "point": at, .. })) => {
      let (b, brep) = built_on(s, picked)
      guard brep.faces.get(index.to_int()) is Some(face) &&
        b.faces.get(index.to_int()) is Some(named) &&
        vec(Some(at)) is Some(at) else {
        raise Unfit("The picked face is not there any more.")
      }
      let at = match face.surface {
        Plane(..) | PlaneThrough(..) =>
          picked_face(s, { "face": picked.unwrap_or(Json::null()) }).0
        _ => at
      }
      let out : Map[String, Json] = {
        "type": Json::string("face"),
        "at": point(at),
        "name": Json::string(named.name),
      }
      // Which of several bodies with a face of the name.
      if s.shown.any(o => {
          o.key != b.key && o.faces.any(f => f.name == named.name)
        }) {
        out["body"] = Json::string(b.name)
      }
      Json::object(out)
    }
    _ => raise Unfit("Pick \{what}.")
  }
}

///|
/// The most edges of a corner a design names.
const MOST_AT_A_CORNER : Int32 = 16

///|
/// A pick as the plane something else is measured from. A flat face is followed as a sketch on
/// it is; `centred`, the plane lies about the middle of the face; `sure` as `face_plane` has it.
fn plane_ref(
  s : Session,
  picked : Json?,
  centred~ : Bool,
  sure~ : Bool = false,
) -> Json raise Unfit {
  match picked {
    Some(Object({ "face": Number(index, ..), .. })) => {
      let (b, _) = built_on(s, picked)
      let (plane, kept) = face_plane(
        s,
        { "face": picked.unwrap_or(Json::null()) },
        sure~,
      )
      guard centred && b.face_middle(index.to_int()) is Some(middle) else {
        return kept
      }
      let away = middle - plane.origin
      let (u, v) = (dot(away, plane.x), dot(away, plane.y))
      let origin = tidy(plane.origin + plane.x.scale(u) + plane.y.scale(v))
      guard kept is Object({ "plane": Object(own), .. } as fields) else {
        return kept
      }
      let own = own.copy()
      own["origin"] = point(origin)
      let fields = fields.copy()
      fields["plane"] = Json::object(own)
      if fields.get("anchor") is Some(Object(anchor)) &&
        anchor.get("coordinates") is Some(Array([Number(a, ..), Number(b, ..)])) &&
        anchor.get("x_axis") is Some(Array([Number(c, ..), Number(d, ..)])) {
        fields["centred"] = true
        let anchor = anchor.copy()
        // The plane's x axis is `(c, d)` in the face's frame, and its y axis square to it.
        let at = tidy({ x: a + u * c - v * d, y: b + u * d + v * c, z: 0, })
        anchor["coordinates"] = [Json::number(at.x), Json::number(at.y)]
        fields["anchor"] = Json::object(anchor)
      }
      Json::object(fields)
    }
    _ => {
      guard geo_ref(s, picked, "a plane or a flat face")
        is Object({ "plane": plane, .. }) else {
        raise Unfit("Pick a plane or a flat face.")
      }
      plane
    }
  }
}

///|
/// Where the line a pick means runs now: an axis, a straight edge, or the axis of a round edge or
/// wall. On a body it runs so that its largest part is positive.
fn line_now(
  s : Session,
  picked : Json?,
) -> (@values.Vec3, @values.Vec3) raise Unfit {
  let zero : @values.Vec3 = { x: 0, y: 0, z: 0, }
  match picked {
    Some(Object({ "name": String("X"), .. })) =>
      return (zero, { x: 1, y: 0, z: 0, })
    Some(Object({ "name": String("Y"), .. })) =>
      return (zero, { x: 0, y: 1, z: 0, })
    Some(Object({ "name": String("Z"), .. })) =>
      return (zero, { x: 0, y: 0, z: 1, })
    Some(Object({ "construct": _, .. })) => {
      guard constructed(s, picked) is Some((_, Axis(at, along))) else {
        raise Unfit("Pick an axis or an edge.")
      }
      return (at, along)
    }
    _ => ()
  }
  let (_, brep) = built_on(s, picked)
  let of_frame = (frame : @brep.Frame) => {
    (frame.origin, cross(frame.x_axis, frame.y_axis))
  }
  let (at, along) = match picked {
    Some(Object({ "edge": Number(index, ..), .. })) =>
      match brep.edges.get(index.to_int()).map(e => e.curve) {
        Some(Line(start~, end~)) => (start, end - start)
        Some(Circle(frame~, ..)) => of_frame(frame)
        _ => raise Unfit("Pick a straight or a round edge.")
      }
    Some(Object({ "face": Number(index, ..), .. })) =>
      match brep.faces.get(index.to_int()).map(f => f.surface) {
        Some(Cylinder(frame~, ..))
        | Some(Cone(frame~, ..))
        | Some(Torus(frame~, ..)) => of_frame(frame)
        _ => raise Unfit("Pick a round face: it has an axis.")
      }
    _ => raise Unfit("Pick an axis or an edge.")
  }
  guard along.len() > 0.0 else { raise Unfit("The picked edge has no length.") }
  let along = along.scale(1.0 / along.len())
  let largest = if along.x.abs() >= along.y.abs() &&
    along.x.abs() >= along.z.abs() {
    along.x
  } else if along.y.abs() >= along.z.abs() {
    along.y
  } else {
    along.z
  }
  (at, if largest < 0.0 { along.scale(-1.0) } else { along })
}

///|
/// The fields of a new construction, from what the page's tool gathered.
fn construction_fields(
  s : Session,
  kind : String,
  given : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let text = name => Json::string(typed(given, name))
  let on = (name, what) => geo_ref(s, given.get(name), what)
  let flat = "a plane or a flat face"
  let spot = "a corner or a point"
  match kind {
    "construction_plane" =>
      fields["plane"] = match typed(given, "way") {
        "offset" =>
          {
            "type": "offset",
            "base": plane_ref(s, given.get("base"), centred=true),
            "distance": text("offset"),
          }
        "through" =>
          {
            "type": "through_point",
            "base": plane_ref(s, given.get("base"), centred=true),
            "point": on("point", spot),
          }
        "angle" => {
          let (at, along) = line_now(s, given.get("axis"))
          let plane : Map[String, Json] = {
            "type": Json::string("at_angle"),
            "base": plane_ref(s, given.get("base"), centred=false),
            "axis_origin": point(tidy(at)),
            "axis_dir": point(tidy(along)),
            "angle": text("angle"),
            "through_axis": true,
          }
          if !(given.get("axis") is Some(Object({ "name": _, .. }))) {
            plane["line"] = on("axis", "an axis or an edge")
          }
          Json::object(plane)
        }
        "midplane" =>
          { "type": "midplane", "a": on("a", flat), "b": on("b", flat) }
        "points" =>
          {
            "type": "three_points",
            "a": on("p1", spot),
            "b": on("p2", spot),
            "c": on("p3", spot),
          }
        "tangent" => {
          let face = on("face", "a round face")
          guard face is Object({ "at": at, .. }) else {
            raise Unfit("Pick a round face.")
          }
          { "type": "tangent", "face": face, "at": at }
        }
        "axispoint" =>
          {
            "type": "axis_point",
            "axis": on("axis", "an axis or an edge"),
            "point": on("point", spot),
          }
        "edges" =>
          {
            "type": "two_edges",
            "a": on("e1", "an edge"),
            "b": on("e2", "an edge"),
          }
        "upright" =>
          {
            "type": "perpendicular",
            "plane": on("base", flat),
            "line": on("axis", "an axis or an edge"),
          }
        _ =>
          {
            "type": "square_to_line",
            "line": on("axis", "an axis or an edge"),
            "point": on("point", spot),
          }
      }
    "construction_axis" =>
      fields["def"] = match typed(given, "way") {
        "round" =>
          { "type": "through_face", "face": on("face", "a round face") }
        "points" =>
          { "type": "two_points", "a": on("p1", spot), "b": on("p2", spot) }
        "planes" =>
          { "type": "two_planes", "a": on("a", flat), "b": on("b", flat) }
        "edge" => { "type": "edge", "edge": on("edge", "a straight edge") }
        _ =>
          {
            "type": "normal_to_face",
            "face": on("face", "a face"),
            "point": on("point", spot),
          }
      }
    _ =>
      fields["def"] = match typed(given, "way") {
        "corner" => { "type": "at", "point": on("point", "a corner") }
        "centre" =>
          { "type": "center", "of": on("round", "a round edge or a ball") }
        "lines" =>
          {
            "type": "two_edges",
            "a": on("e1", "an edge"),
            "b": on("e2", "an edge"),
          }
        "crossing" =>
          {
            "type": "edge_and_plane",
            "edge": on("e1", "an edge"),
            "plane": on("a", flat),
          }
        "along" =>
          {
            "type": "along_path",
            "path": on("edge", "an edge"),
            "t": text("t"),
          }
        "average" => {
          let points = [on("p1", spot), on("p2", spot)]
          if given.contains("p3") {
            points.push(on("p3", spot))
          }
          { "type": "average", "points": Json::array(points) }
        }
        _ =>
          {
            "type": "three_planes",
            "a": on("a", flat),
            "b": on("b", flat),
            "c": on("c", flat),
          }
      }
  }
}

///|
/// The number a construction made this way takes; empty for none.
fn construction_input(kind : String, given : Map[String, Json]) -> String {
  match (kind, typed(given, "way")) {
    ("construction_plane", "offset") => "offset"
    ("construction_plane", "angle") => "angle"
    ("construction_point", "along") => "t"
    _ => ""
  }
}

///|
/// The design's construction planes, axes and points, as the page draws them.
fn constructions(s : Session) -> Json {
  let sizes = match s.model.setting("plane_extents") {
    Some(Object(sizes)) => sizes
    _ => Map([])
  }
  Json::array(
    s.model
    .constructions()
    .map(c => {
      let out : Map[String, Json] = { "id": Json::number(c.0.to_double()) }
      if s.model.construction_spot(c.0) is Some(spot) {
        out["near"] = point(spot)
      }
      match c.1 {
        Plane(plane) => {
          out["kind"] = "plane"
          out["at"] = point(plane.origin)
          out["x"] = point(plane.x)
          out["y"] = point(plane.y)
          if sizes.get(c.0.to_string()) is Some(extent) {
            out["extent"] = extent
          }
        }
        Axis(at, along) => {
          out["kind"] = "axis"
          out["at"] = point(at)
          out["along"] = point(along)
        }
        Point(at) => {
          out["kind"] = "point"
          out["at"] = point(at)
        }
      }
      Json::object(out)
    }),
  )
}

///|
/// A plane chosen from a list: one of the design's three, or `c:` and the id of a construction.
fn plane_choice(s : Session, name : String) -> Json raise Unfit {
  guard name.strip_prefix("c:") is Some(id) else {
    return { "type": "origin", "name": Json::string(name) }
  }
  guard s.model
    .constructions()
    .iter()
    .find_first(c => c.0.to_string() == id.to_owned())
    is Some((id, Plane(_))) else {
    raise Unfit("That plane is not there any more.")
  }
  { "type": "construction", "feature": Json::number(id.to_double()) }
}

///|
/// The construction a saved plane names.
fn id_in(plane : Json) -> Json {
  match plane {
    Object({ "feature": id, .. }) => id
    _ => Json::null()
  }
}
