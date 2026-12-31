// Standard parts: screws, nuts, washers, pins and bearings of the library, put into the design as
// components of their own.

///|
/// The library as `@parts.library` gives it. The lengths of an inch family have their names beside
/// them, `labels`: `[[25.4, "1 in"], …]`.
#export_name("parts_library")
pub fn parts_library() -> String {
  let all = @parts.library()
  guard all is Object({ "families": Array(families), .. } as out) else {
    return all.stringify()
  }
  out["families"] = Json::array(
    families.map(family => {
      guard family
        is Object({ "family": String(id), "system": String("inch"), .. } as row) else {
        return family
      }
      let lengths = list_of(row.get("lengths"))
      if row.get("sizes") is Some(Array(sizes)) {
        for size in sizes {
          if size is Object(size) {
            lengths.push_iter(list_of(size.get("lengths")).iter())
          }
        }
      }
      let labels = lengths.filter_map(l => {
        guard l is Number(mm, ..) && @parts.length_label(id, mm) is Some(label) else {
          return None
        }
        Some(Json::array([l, Json::string(label)]))
      })
      let row = row.copy()
      row["labels"] = Json::array(labels)
      Json::object(row)
    }),
  )
  Json::object(out).stringify()
}

///|
/// The nearest place to `at` that is on the wall of face `face`, or on edge `edge`: what is drawn
/// runs a little inside what is round.
fn on_wall(
  brep : @brep.Brep,
  face : Int32?,
  edge : Int32?,
  at : @values.Vec3,
) -> @values.Vec3 {
  let round = (frame : @brep.Frame, radius : (Double) -> Double) => {
    let v = at - frame.origin
    let axis = cross(frame.x_axis, frame.y_axis)
    let along = dot(v, axis)
    let off = v - axis.scale(along)
    let l = dot(off, off).sqrt()
    if l > 0.0 {
      frame.origin + axis.scale(along) + off.scale(radius(along) / l)
    } else {
      at
    }
  }
  if edge is Some(i) && brep.edges.get(i) is Some(edge) {
    return match edge.curve {
      Circle(frame~, radius~) => {
        let on = round(frame, _ => radius)
        let axis = cross(frame.x_axis, frame.y_axis)
        on - axis.scale(dot(on - frame.origin, axis))
      }
      Line(..) => {
        let from = brep.vertices[edge.vertices.0].point
        let along = brep.vertices[edge.vertices.1].point - from
        let l = dot(along, along)
        if l > 0.0 {
          from +
          along.scale((dot(at - from, along) / l).clamp(min=0.0, max=1.0))
        } else {
          at
        }
      }
      _ => at
    }
  }
  if face is Some(i) && brep.faces.get(i) is Some(face) {
    return match face.surface {
      Cylinder(frame~, radius~) => round(frame, _ => radius)
      Cone(frame~, radius_at_origin~, half_angle~) =>
        round(frame, z => radius_at_origin + z * @math.tan(half_angle))
      _ => at
    }
  }
  at
}

///|
/// The picks of the page, `{body, face or edge, point}`, as the library takes them.
fn hole_picks(s : Session, asked : Map[String, Json]) -> Json raise Unfit {
  Json::array(
    list_of(asked.get("picks")).map(pick => {
      let (b, brep) = body_of(s, Some(pick))
      let whole = (key : String) => {
        match pick {
          Object(p) if p.get(key) is Some(Number(n, ..)) => Some(n.to_int())
          _ => None
        }
      }
      guard pick is Object(p) && vec(p.get("point")) is Some(at) else {
        raise Unfit("Pick the wall or the rim of a hole.")
      }
      let edge = whole("edge")
      let face = whole("face")
      let (kind, index) = match (edge, face) {
        (Some(i), _) => ("edge", i)
        (_, Some(i)) => ("face", i)
        _ => raise Unfit("Pick the wall or the rim of a hole.")
      }
      {
        "type": kind,
        "body": b.title,
        "index": index.to_double(),
        "point": point(on_wall(brep, face, edge, at)),
      }
    }),
  )
}

///|
/// What was asked with its picks as the library takes them; without picks it goes to `point`, else
/// to the origin, its axis along `direction`, else up.
fn part_asked(s : Session, text : String) -> Map[String, Json] raise {
  guard @json.parse(text) is Object(asked) else {
    raise Unfit("Nothing was asked.")
  }
  let out = asked.copy()
  if asked.get("picks") is Some(Array([_, ..])) {
    out["picks"] = hole_picks(s, asked)
  } else {
    out.remove("picks")
    if asked.contains("family") {
      out["point"] = asked.get("point").unwrap_or([0.0, 0.0, 0.0])
      out["direction"] = asked.get("direction").unwrap_or([0.0, 0.0, 1.0])
    }
  }
  out
}

///|
/// What `standard_part` does, for `{family, size, length, thread, grade, flip, name, picks}`, which
/// puts a part in each of the holes picked, or `{component, size, length, thread}`, which gives one
/// that is there another size. The names are SolidCraft's, lengths in mm.
fn change_parts(s : Session, text : String) -> Json raise {
  let asked = part_asked(s, text)
  let texts = (all : Array[String]) => {
    Json::array(all.map(t => Json::string(t)))
  }
  if asked.contains("component") {
    guard id_of(asked.get("component")) is Some(id) else {
      raise Unfit("Say which part.")
    }
    asked["component"] = Json::number(id.to_double())
    let made = @parts.resize(s.model, asked)
    return {
      "component": made.component.to_double(),
      "name": made.name,
      "dropped": texts(made.dropped),
      "warnings": texts(made.warnings),
    }
  }
  let made = @parts.insert(s.model, s.active, asked)
  {
    "component": made.component.to_double(),
    "name": made.name,
    "places": made.occurrences.length().to_double(),
    "joints": made.joints.length().to_double(),
    "length": match made.length {
      Some(l) => Json::number(l)
      None => Json::null()
    },
    "dropped": [],
    "warnings": texts(made.warnings),
  }
}

///|
/// Puts a standard part in, or changes one: answers `{component, name, places, joints, dropped,
/// warnings}`, or why not.
#export_name("standard_part")
pub fn standard_part(text : String) -> String {
  let mut out = ""
  let why = changed(s => out = change_parts(s, text).stringify())
  if why != "" {
    why
  } else {
    out
  }
}

///|
/// As `standard_part`, only for the page to show it: `untry` takes it back.
#export_name("standard_part_try")
pub fn standard_part_try(text : String) -> String {
  part_tried.val = Json::null()
  tried(s => part_tried.val = change_parts(s, text))
}

///|
let part_tried : Ref[Json] = Ref(Json::null())

///|
/// What the last `standard_part_try` would have answered, or null when it was refused.
#export_name("standard_part_tried")
pub fn standard_part_tried() -> String {
  part_tried.val.stringify()
}

///|
/// What the hole of the first pick was made for: `{diameter, size, thread}`, or `{error}`.
#export_name("part_hole")
pub fn part_hole(text : String) -> String {
  let out : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let hole = @parts.hole_size(s.model, part_asked(s, text))
    let word = (t : String?) => {
      match t {
        Some(t) => Json::string(t)
        None => Json::null()
      }
    }
    {
      "diameter": hole.diameter,
      "size": word(hole.size),
      "thread": word(hole.thread),
    }
  } catch {
    e => { "error": reason(e) }
  }
  out.stringify()
}

///|
/// The standard parts of the design: `[{component, name, family, size, length, thread}]`.
#export_name("standard_parts")
pub fn standard_parts() -> String {
  let out : Array[Json] = []
  try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard s.model.design.root().get("parts") is Some(Object(parts)) else {
      return "[]"
    }
    if @components.listed(s.model).get("components") is Some(Array(all)) {
      for c in all {
        if c is Object({ "name": name, "id": key, .. }) &&
          id_of(Some(key)) is Some(id) &&
          parts.get("\{id}") is Some(Object(part)) {
          let row = part.copy()
          row["component"] = key
          row["name"] = name
          out.push(Json::object(row))
        }
      }
    }
  } catch {
    e => return Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
  Json::array(out).stringify()
}
