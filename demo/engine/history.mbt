// A step of the history given another definition: other faces, edges, bodies or another sketch,
// not only other sizes. The page opens the tool that makes such a step, filled as the step is,
// with the model as it was before it. Only what is then changed in the tool changes in the
// step, so that what the tool has no field for stays.

///|
/// A step as the page's tool for its kind would have been filled in to make it.
priv struct Form {
  values : Map[String, Json]
  /// `edges`, `face`, `bodies` or `spots`, as `add` takes them.
  picks : Map[String, Json]
  /// What the step was made on and is not there: to be picked again.
  lost : Array[String]
  /// Choices the step has that the tool can't show: they stay until another is made.
  other : Array[String]
}

///|
/// What the tool can't be opened for, and why.
fn not_here(why : String) -> Unfit {
  Unfit("\{why} Its sizes can still be changed.")
}

///|
fn text_of(value : Json?) -> String {
  match value {
    Some(String(s)) => s
    Some(Number(x, ..)) => "\{x}"
    _ => ""
  }
}

///|
fn text_or(value : Json?, fallback : String) -> String {
  if value is None {
    fallback
  } else {
    text_of(value)
  }
}

///|
fn object_of(value : Json?) -> Map[String, Json] {
  match value {
    Some(Object(o)) => o
    _ => Map([])
  }
}

///|
fn list_of(value : Json?) -> Array[Json] {
  match value {
    Some(Array(items)) => items
    _ => []
  }
}

///|
/// The square of how far a point is from a triangle.
fn far_from(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> Double {
  let (u, v, w) = (b - a, c - a, p - a)
  let n = cross(u, v)
  let size = dot(n, n)
  if size > 0.0 {
    let s = dot(cross(w, v), n) / size
    let t = dot(cross(u, w), n) / size
    if s >= 0.0 && t >= 0.0 && s + t <= 1.0 {
      let h = dot(w, n)
      return h * h / size
    }
  }
  Double::min(
    from_piece(p, a, b),
    Double::min(from_piece(p, b, c), from_piece(p, c, a)),
  )
}

///|
/// The square of how far a point is from a straight piece.
fn from_piece(p : @values.Vec3, a : @values.Vec3, b : @values.Vec3) -> Double {
  let along = b - a
  let size = dot(along, along)
  let t = if size > 0.0 {
    (dot(p - a, along) / size).clamp(min=0.0, max=1.0)
  } else {
    0.0
  }
  let off = p - (a + along.scale(t))
  dot(off, off)
}

///|
/// A face or an edge has a name when it is this one, or was called so before.
fn called(face : @build.FaceName, name : String) -> Bool {
  face.name == name ||
  face.synonyms.contains(name) ||
  face.aliases.contains(name) ||
  (name != "" && whole_name(face.name) == whole_name(name))
}

///|
/// What the step whose tool is filled says of picks that were not found by their names alone.
let found_by_place : Ref[Array[String]] = Ref([])

///|
/// Why it was refused, where the place picked can't tell which edge or face it is.
let found_unsure : Ref[Array[String]] = Ref([])

///|
/// Whether the step went by the place picked, not by this name: of names that differ only in a
/// number, another edge or face can have it now.
fn by_place(name : String) -> Bool {
  told_in(found_by_place.val, name)
}

///|
/// Whether one of these texts tells of the name. A long one is shortened there.
fn told_in(texts : Array[String], name : String) -> Bool {
  name != "" &&
  texts.any(note => {
    guard note.split("`").to_array() is [_, told, ..] else { return false }
    match told.split_once("…") {
      Some((start, end)) => name.has_prefix(start) && name.has_suffix(end)
      None => told == name
    }
  })
}

///|
/// The name without the numbers that only an order gives: `~2`, and those of faces without a role.
fn unnumbered(name : String) -> String {
  let out = StringBuilder()
  let mut dropped = false
  for i, c in name {
    if c is ('0'..<='9') {
      let before = name[:i]
      dropped = dropped || before.has_suffix("~") || before.has_suffix(":face:")
      if dropped {
        continue
      }
    }
    dropped = false
    out.write_char(c)
  }
  out.to_string()
}

///|
/// `kept` with the present names of what the step went by the place for. `now` is the step as its
/// tool makes it, on the same picks but where `kept` was changed.
fn renamed(kept : Json, now : Json) -> Json {
  match (kept, now) {
    (Object(own), Object(new)) => {
      let out = own.copy()
      for key, value in own {
        guard new.get(key) is Some(other) else { continue }
        match key {
          "edge_names" | "face_names" =>
            if value != other &&
              list_of(Some(value)).any(n => by_place(text_of(Some(n)))) {
              out[key] = other
              let places = if key == "edge_names" { "edges" } else { "faces" }
              if own.contains(places) && new.get(places) is Some(at) {
                out[places] = at
              }
            }
          "name" =>
            if own.get("type") is Some(String("edge" | "face")) &&
              own.get("type") == new.get("type") &&
              by_place(text_of(Some(value))) {
              out[key] = other
            }
          _ =>
            if !(key is ("edges" | "faces")) {
              out[key] = renamed(value, other)
            }
        }
      }
      Json::object(out)
    }
    (Array(own), Array(new)) if own.length() == new.length() =>
      Json::array(own.mapi((i, one) => renamed(one, new[i])))
    _ => kept
  }
}

///|
/// How far beside a face or an edge a saved point may be, as a part of the body's size, when no
/// name says that it is this one.
const BESIDE : Double = 0.0001

///|
/// The face a step names, by the name and the point it saved, on the bodies there are now. A
/// flat one may have to face a way. Points are saved where the body is in its component, but for
/// those that are not `placed`.
fn face_again(
  s : Session,
  body : String,
  at : Json?,
  name : String,
  flat~ : Bool = false,
  facing? : @values.Vec3,
  placed~ : Bool = true,
) -> Json? {
  guard vec(at) is Some(saved) && !told_in(found_unsure.val, name) else {
    return None
  }
  let mut best : (Double, Json)? = None
  // As the step finds it: by the place where it says so, else by the name, else what is there.
  let like = if by_place(name) { Some(unnumbered(name)) } else { None }
  for way in 0..<3 {
    let named = way == 1
    for b in s.shown {
      guard (body == "" || b.name == body || b.title == body) &&
        b.brep is Some(brep) &&
        (Some(@tess.tessellate(brep, quality)) catch { _ => None })
        is Some(mesh) else {
        continue
      }
      let p = if placed { b.place.point(saved) } else { saved }
      let near = BESIDE * @tess.body_size(brep)
      for t, triangle in mesh.triangles {
        let face = mesh.face_of_triangle[t]
        guard b.faces.get(face) is Some(own) &&
          (match way {
            0 => like == Some(unnumbered(own.name))
            1 => name != "" && called(own, name)
            _ => true
          }) &&
          (!flat || brep.faces[face].surface is (Plane(..) | PlaneThrough(..))) else {
          continue
        }
        if facing is Some(way) {
          let a = mesh.positions[triangle.0]
          let n = cross(
            mesh.positions[triangle.1] - a,
            mesh.positions[triangle.2] - a,
          )
          let way = b.place.vector(way)
          if dot(n, way) < 0.999 * n.len() * way.len() {
            continue
          }
        }
        let far = far_from(
          p,
          mesh.positions[triangle.0],
          mesh.positions[triangle.1],
          mesh.positions[triangle.2],
        )
        // A mesh lies a little inside a round face.
        if (named || far <= near * near * 100.0) &&
          (best is None || (best is Some((least, _)) && far < least)) {
          best = Some(
            (
              far,
              {
                "body": Json::string(b.key),
                "face": whole(face),
                "point": point(p),
              },
            ),
          )
        }
      }
    }
    if best is Some((_, found)) {
      return Some(found)
    }
  }
  None
}

///|
/// The edge a step names, by the names of its two faces and the point saved.
fn edge_again(s : Session, at : Json?, name : String) -> Json? {
  guard vec(at) is Some(saved) && !told_in(found_unsure.val, name) else {
    return None
  }
  let mut best : (Double, Json)? = None
  // As the step finds it: by the place where it says so, else by the name, else what is there.
  let like = if by_place(name) { Some(unnumbered(name)) } else { None }
  for way in 0..<3 {
    let named = way == 1
    for b in s.shown {
      guard b.brep is Some(brep) &&
        (Some(@tess.tessellate(brep, quality)) catch { _ => None })
        is Some(mesh) else {
        continue
      }
      let names = b.edge_names()
      let p = b.place.point(saved)
      let near = BESIDE * @tess.body_size(brep)
      let called = if name != "" &&
        (if named { names.search(name) is None } else { like is Some(_) }) {
        // A number in the name may be another one than here, and the pick no longer on its edge.
        match b.locate_edge(name, p).0 {
          At(e, ..) => Some(e)
          _ => None
        }
      } else {
        None
      }
      for e, line in mesh.edges {
        guard (match way {
          0 =>
            like is Some(_) &&
            (match called {
              Some(found) => found == e
              None => names.get(e).map(unnumbered) == like
            })
          1 => name != "" && (names.get(e) == Some(name) || called == Some(e))
          _ => true
        }) else {
          continue
        }
        for i in 1..<line.length() {
          let far = from_piece(p, line[i - 1], line[i])
          if (named || far <= near * near * 100.0) &&
            (best is None || (best is Some((least, _)) && far < least)) {
            best = Some(
              (
                far,
                {
                  "body": Json::string(b.key),
                  "edge": whole(e),
                  "point": point(p),
                },
              ),
            )
          }
        }
      }
    }
    if best is Some((_, found)) {
      return Some(found)
    }
  }
  None
}

///|
/// The body of a name, at the place `path` leads to when the step says which.
fn body_again(s : Session, name : String, path? : Json) -> Json? {
  let named = s.shown.filter(b => b.title == name || b.name == name)
  let found = named
    .iter()
    .find_first(b => {
      match path {
        Some(path) =>
          Json::array(b.path.map(id => Json::number(id.to_double()))) == path
        None => b.title == name
      }
    })
  match (found, named) {
    (Some(b), _) => Some(Json::string(b.key))
    (_, [b, ..]) => Some(Json::string(b.key))
    _ => None
  }
}

///|
/// Twice a radius, as somebody would type it.
fn twice(radius : String) -> String {
  let text = radius.trim().to_owned()
  if text.strip_prefix("(") is Some(rest) &&
    rest.strip_suffix(") / 2") is Some(inner) &&
    !inner.contains_char('(') &&
    !inner.contains_char(')') {
    return inner.to_owned()
  }
  if @expr.is_bare_number(text) &&
    (Some(@expr.eval_with(text, _ => raise @expr.ExprError("")).v) catch {
      _ => None
    })
    is Some(value) {
    return "\{value * 2.0} mm"
  }
  "2 * (\{text})"
}

///|
/// The axis X, Y or Z a direction is; "" for another.
fn axis_name(way : Json?) -> String {
  match vec(way) {
    Some({ x: 1, y: 0, z: 0, }) => "X"
    Some({ x: 0, y: 1, z: 0, }) => "Y"
    Some({ x: 0, y: 0, z: 1, }) => "Z"
    _ => ""
  }
}

///|
/// The plane as `plane_choice` takes it; "" for one that is neither the design's nor a
/// construction.
fn plane_name(plane : Json?) -> String {
  match plane {
    Some(Object({ "type": String("origin"), "name": String(name), .. })) => name
    Some(
      Object({ "type": String("construction"), "feature": Number(id, ..), .. }),
    ) => "c:\{id.to_uint64()}"
    _ => ""
  }
}

///|
/// The regions of the sketch a step takes, each by a point in it; `None` when it takes them in a
/// way the tool has not.
fn regions_again(s : Session, fields : Map[String, Json]) -> Array[Json]? {
  let profiles = object_of(fields.get("profiles"))
  match profiles.get("type") {
    None | Some(String("all" | "drawn_material")) => return Some([])
    Some(String("points")) => return Some(list_of(profiles.get("points")))
    _ => ()
  }
  let index = s.model.design.sketches.search_by(k => {
    k.id.to_string() == id_said(fields.get("sketch"))
  })
  guard index is Some(index) &&
    (Some(s.model.design.sketch(index).sketch) catch { _ => None })
    is Some(drawn) else {
    return None
  }
  let all = @regions.find_profiles(drawn)
  let wanted = list_of(profiles.get("profiles"))
  let points = []
  for i, p in all {
    guard kept_by_curves(drawn, all, [i]) is Some(Object(one)) &&
      one.get("type") == profiles.get("type") &&
      list_of(one.get("profiles")) is [own] &&
      wanted.contains(own) else {
      continue
    }
    let at = @profile.Region2Geom::interior_point(p.region)
    points.push(Json::array([Json::number(at.x), Json::number(at.y)]))
  }
  if points.length() == wanted.length() && !points.is_empty() {
    Some(points)
  } else {
    None
  }
}

///|
/// An id as the page has it.
fn id_said(id : Json?) -> String {
  match id {
    Some(Number(x, ..)) => x.to_uint64().to_string()
    _ => ""
  }
}

///|
/// A place saved in a construction, as the page picks it.
fn ref_again(s : Session, kept : Json?) -> Json? {
  match kept {
    Some(Object({ "type": String("origin"), "name": String(name), .. })) =>
      Some({ "name": Json::string(name) })
    Some(Object({ "type": String("origin"), .. })) => Some({ "name": "O" })
    Some(Object({ "type": String("world"), "axis": axis, .. })) =>
      Some({ "name": axis })
    Some(Object({ "type": String("plane"), "plane": plane, .. })) =>
      ref_again(s, Some(plane))
    Some(
      Object(
        {
          "type": String("construction" | "axis" | "construct_point"),
          "feature": id,
          ..
        },
      ),
    ) => Some({ "construct": id })
    Some(Object({ "type": String("face"), .. } as face)) =>
      face_again(
        s,
        text_of(face.get("body")),
        face.get("at"),
        text_of(face.get("name")),
      )
    Some(Object({ "type": String("edge"), .. } as edge)) =>
      edge_again(s, edge.get("at"), text_of(edge.get("name")))
    Some(Object({ "type": String("vertex"), "at": at, .. })) =>
      corner_again(s, at)
    _ => None
  }
}

///|
/// The corner of a body at a point.
fn corner_again(s : Session, at : Json) -> Json? {
  guard vec(Some(at)) is Some(saved) else { return None }
  let mut best : (Double, Json)? = None
  for b in s.shown {
    guard b.brep is Some(brep) else { continue }
    let p = b.place.point(saved)
    let near = BESIDE * @tess.body_size(brep)
    for v in brep.vertices {
      let off = v.point - p
      let far = dot(off, off)
      if far <= near * near &&
        (best is None || (best is Some((least, _)) && far < least)) {
        best = Some(
          (far, { "body": Json::string(b.key), "corner": point(v.point) }),
        )
      }
    }
  }
  best.map(b => b.1)
}

///|
/// The step at `index`, as a filled tool. The bodies shown are those before it.
fn form_of(s : Session, index : Int32) -> (String, Form) raise {
  let fields = s.model.design.feature_fields(step_at(s, index))
  found_unsure.val = match s.model.features()[index].outcome {
    NotCovered(what) if what.has_prefix("finding the edge `") ||
      what.has_prefix("finding the face `") => [what]
    _ => []
  }
  found_by_place.val = s.model.features()[index].notes.filter(n => {
    n.contains("was found by geometry")
  })
  let kind = text_of(fields.get("type"))
  let form = { values: Map([]), picks: Map([]), lost: [], other: [], }
  let values = form.values
  let put = (name : String, value : String) => {
    values[name] = Json::string(value)
  }
  // What may be left empty in the tool is; of the rest, the step has the tool's own start.
  let take = (names : Array[String]) => {
    for name in names {
      if fields.contains(name) ||
        name
        is ("wall"
        | "designation"
        | "distance2"
        | "distance3"
        | "depth"
        | "gap"
        | "count"
        | "tab_width"
        | "edge_offset") {
        put(name, text_of(fields.get(name)))
      }
    }
  }
  let is_set = (name : String) => fields.get(name) == Some(Json::boolean(true))
  let choice = (name : String, value : String) => {
    put(name, value)
    if value == "" {
      form.other.push(name)
    }
  }
  let place = (name : String) => {
    values[name] = Json::array(
      list_of(fields.get(name)).map(x => Json::string(text_of(Some(x)))),
    )
  }
  let face_names = list_of(fields.get("face_names"))
  let face = (at : Json?, flat : Bool) => {
    let body = match (fields.get("body"), fields.get("participants")) {
      (Some(String(name)), _) => name
      (_, Some(Array([String(name)]))) if name != "*" => name
      _ => ""
    }
    match face_again(s, body, at, text_of(face_names.get(0)), flat~) {
      Some(found) => form.picks["face"] = found
      None => form.lost.push("face")
    }
  }
  let faces = (flat : Bool) => {
    let all = list_of(fields.get("faces"))
    face(all.get(0), flat)
    let more = []
    for i in 1..<all.length() {
      match
        face_again(
          s,
          text_of(fields.get("body")),
          Some(all[i]),
          text_of(face_names.get(i)),
          flat~,
        ) {
        Some(found) => more.push(found)
        None => form.lost.push("face")
      }
    }
    if !more.is_empty() {
      form.picks["more"] = Json::array(more)
    }
  }
  let edges = () => {
    let names = list_of(fields.get("edge_names"))
    let found = []
    for i, at in list_of(fields.get("edges")) {
      match edge_again(s, Some(at), text_of(names.get(i))) {
        Some(edge) => if !found.contains(edge) { found.push(edge) }
        None => form.lost.push("edges")
      }
    }
    if found.is_empty() {
      form.lost.push("edges")
    }
    form.picks["edges"] = Json::array(found)
  }
  let bodies = (names : Array[Json]) => {
    let paths = list_of(fields.get("placements"))
    let found = []
    for i, name in names {
      match body_again(s, text_of(Some(name)), path?=paths.get(i)) {
        Some(key) => found.push(key)
        None => form.lost.push("bodies")
      }
    }
    form.picks["bodies"] = Json::array(found)
  }
  let regions = () => {
    put("sketch", id_said(fields.get("sketch")))
    match regions_again(s, fields) {
      Some([]) => ()
      Some(points) => values["points"] = Json::array(points)
      None => form.other.push("points")
    }
  }
  let turned = (name : String) => {
    match object_of(fields.get(name)) {
      { "type": String("world"), "axis": String(axis), .. } => put("axis", axis)
      { "type": String("sketch_axis"), "axis": String(axis), .. } =>
        put("axis", axis.to_lower())
      { "type": String("construction"), "feature": id, .. } =>
        put("axis", "c:\{id_said(Some(id))}")
      { "type": String("sketch_line"), "curve": curve, .. } if kind == "revolve" => {
        put("axis", "line")
        values["line"] = curve
      }
      _ => choice("axis", "")
    }
  }
  let extent = object_of(fields.get("extent"))
  let options = (name : String, words : Array[(String, String)]) => {
    let value = text_of(fields.get(name))
    choice(
      name,
      words.iter().find_first(w => w.0 == value).map_or("", w => w.1),
    )
  }
  match kind {
    "box" => {
      take(["length", "width", "height"])
      place("corner")
    }
    "cylinder" | "cone" | "sphere" => {
      put("diameter", twice(text_of(fields.get("radius"))))
      if kind == "cone" {
        put("top_diameter", twice(text_of(fields.get("top_radius"))))
      }
      if kind == "sphere" {
        place("center")
      } else {
        take(["height"])
        choice("axis", axis_name(fields.get("axis")))
        place("base")
      }
    }
    "torus" => {
      take(["major", "minor"])
      place("center")
    }
    "extrude" | "surface_extrude" => {
      regions()
      let through = extent.get("through_all") == Some(Json::boolean(true))
      if !through {
        put("distance", text_of(extent.get("distance")))
      }
      let two = extent.contains("distance2")
      if two && kind == "surface_extrude" {
        raise not_here("This surface goes both ways, which the tool can't yet.")
      }
      put(
        "direction",
        if two {
          "two_sides"
        } else {
          text_of(extent.get("direction"))
        },
      )
      if extent.get("to") is Some(at) &&
        kind == "extrude" &&
        !["to2", "to_ref", "from", "from_ref", "through_all2"]
        .iter()
        .any(name => extent.contains(name)) {
        put("extent", "to")
        let named = list_of(fields.get("face_names")).get(0)
        match face_again(s, "", Some(at), text_of(named)) {
          Some(found) => values["up_to"] = found
          None => {
            values["up_to"] = Json::null()
            form.lost.push("up_to")
          }
        }
        put("to_offset", text_or(extent.get("to_offset"), "0 mm"))
        put(
          "beyond",
          if extent.get("extend_to_face") is Some(True) {
            "yes"
          } else {
            "no"
          },
        )
      } else if ["to", "to2", "to_next", "through_all2"]
        .iter()
        .any(name => extent.contains(name)) {
        choice("extent", "")
      } else {
        put("extent", if through { "through_all" } else { "distance" })
      }
      if two && !through {
        put("distance2", text_of(extent.get("distance2")))
        put("taper2", text_or(extent.get("taper2"), "0 deg"))
      }
      if !through {
        put("taper", text_or(extent.get("taper"), "0 deg"))
      }
      let thin = object_of(fields.get("thin"))
      put(
        "wall",
        if thin.is_empty() {
          "solid"
        } else {
          match text_of(thin.get("side")) {
            "" => "center"
            side => side
          }
        },
      )
      if !thin.is_empty() {
        put("thickness", text_of(thin.get("thickness")))
      }
    }
    "revolve" | "surface_revolve" => {
      regions()
      turned("axis")
      take(["angle"])
    }
    "coil" => {
      take(["diameter", "turns", "pitch", "section_size", "section"])
      choice("axis", axis_name(fields.get("axis")))
      place("base")
    }
    "sweep" => {
      regions()
      put("path_sketch", id_said(fields.get("path_sketch")))
      put(
        "orientation",
        if fields.get("orientation") == Some("parallel") {
          "parallel"
        } else {
          "perpendicular"
        },
      )
      put("twist", text_or(fields.get("twist"), "0 deg"))
      put("scale", text_or(fields.get("scale"), "1"))
    }
    "pipe" => {
      put("path_sketch", id_said(fields.get("path_sketch")))
      take(["diameter", "wall"])
    }
    "loft" => {
      let ids = list_of(fields.get("sections")).map(section => {
        Json::string(id_said(object_of(Some(section)).get("sketch")))
      })
      if ids.contains("") {
        raise not_here(
          "This loft starts or ends at a face, which the tool can't yet.",
        )
      }
      values["sections"] = Json::array(ids)
    }
    "rib" => {
      put("path_sketch", id_said(fields.get("sketch")))
      take(["thickness", "depth"])
      put("way", if is_set("flip") { "other" } else { "one" })
      put("stands", if is_set("normal") { "normal" } else { "plane" })
      put("ends", if is_set("extend") { "extend" } else { "stop" })
    }
    "emboss" => {
      regions()
      put("way", if is_set("deboss") { "sunk" } else { "raised" })
      take(["depth"])
      put("angle", text_or(fields.get("angle"), "0 deg"))
      let onto = object_of(fields.get("face"))
      put("onto", if onto.is_empty() { "plane" } else { "face" })
      if !onto.is_empty() {
        let find = (placed : Bool) => {
          face_again(
            s,
            text_of(onto.get("body")),
            onto.get("at"),
            text_of(face_names.get(0)),
            placed~,
          )
        }
        match (find(false), find(true)) {
          (Some(found), _) | (_, Some(found)) => form.picks["face"] = found
          _ => form.lost.push("face")
        }
      }
    }
    "hole" => {
      let at_points = object_of(fields.get("points"))
      if at_points.get("single") is Some(True) {
        raise not_here(
          "This hole follows one point of a sketch into a face, which the tool can't yet.",
        )
      }
      if at_points.is_empty() {
        put("where", "face")
        let facing = vec(fields.get("direction")).map(way => way.scale(-1.0))
        match
          face_again(
            s,
            match fields.get("participants") {
              Some(Array([String(name)])) if name != "*" => name
              _ => ""
            },
            fields.get("position"),
            text_of(face_names.get(0)),
            flat=true,
            facing?,
          ) {
          Some(found) => form.picks["face"] = found
          None => form.lost.push("face")
        }
      } else {
        put("where", "points")
        put("path_sketch", id_said(at_points.get("sketch")))
        values["sites"] = Json::array(list_of(at_points.get("ids")))
        put(
          "way",
          if at_points.get("flip") is Some(True) {
            "other"
          } else {
            "one"
          },
        )
      }
      take(["diameter", "depth"])
      let shape = object_of(fields.get("hole"))
      let named = text_of(shape.get("type"))
      if named is ("simple" | "drilled" | "counterbore" | "countersink") {
        put("shape", named)
      } else {
        choice("shape", "")
      }
      for
        name in [
          "tip_angle", "cb_diameter", "cb_depth", "cs_diameter", "cs_angle",
        ] {
        if shape.contains(name) {
          put(name, text_of(shape.get(name)))
        }
      }
      screw_again(fields, values)
    }
    "thread" => {
      if fields.contains("faces") {
        raise not_here(
          "This thread is on several walls, which the tool can't yet.",
        )
      }
      face(fields.get("face"), false)
      take(["designation"])
      put("groove", if is_set("modeled") { "cut" } else { "noted" })
      put(
        "hand",
        if fields.get("hand") == Some("left") {
          "left"
        } else {
          "right"
        },
      )
      put(
        "tip",
        match text_of(fields.get("tip")) {
          "" => "none"
          tip => tip
        },
      )
    }
    "fillet" | "chamfer" => {
      if list_of(fields.get("faces")) is [_, ..] ||
        list_of(fields.get("between_faces")) is [_, ..] {
        raise not_here(
          "This step takes the edges of whole faces, which the tool can't yet.",
        )
      }
      edges()
      take([if kind == "fillet" { "radius" } else { "distance" }])
    }
    "vertex_chamfer" => {
      let spots = []
      for at in list_of(fields.get("vertices")) {
        match corner_again(s, at) {
          Some(spot) => spots.push(spot)
          None => form.lost.push("spots")
        }
      }
      form.picks["spots"] = Json::array(spots)
      take(["distance", "distance2", "distance3"])
    }
    "replace_face" => {
      face(list_of(fields.get("faces")).get(0), true)
      let target = object_of(fields.get("target"))
      let ground = plane_name(fields.get("target"))
      let spots = match form.picks.get("face") {
        Some(found) => [found]
        None => []
      }
      form.picks.remove("face")
      if ground is ("XY" | "XZ" | "YZ") {
        put("onto", ground)
      } else {
        put("onto", "pick")
        match
          face_again(
            s,
            "",
            object_of(target.get("plane")).get("origin"),
            "",
            flat=true,
          ) {
          Some(found) if !spots.contains(found) => spots.push(found)
          _ => form.lost.push("spots")
        }
      }
      if form.lost.contains("face") {
        form.lost.push("spots")
      }
      form.picks["spots"] = Json::array(spots)
    }
    "shell" => {
      faces(true)
      take(["thickness"])
    }
    "offset_face" => {
      faces(false)
      take(["distance"])
    }
    "delete_face" => faces(false)
    "draft" => {
      faces(true)
      take(["angle"])
      choice("plane", plane_name(fields.get("neutral")))
    }
    "dome" => {
      face(fields.get("face"), true)
      take(["height"])
      put(
        "shape",
        if fields.get("shape") == Some("spherical") {
          "spherical"
        } else {
          "elliptical"
        },
      )
      put("way", if is_set("reverse") { "in" } else { "out" })
    }
    "lip" => {
      face(fields.get("face"), true)
      take(["width", "height", "gap"])
      put("what", if is_set("groove") { "groove" } else { "lip" })
      put("side", if is_set("outside") { "outside" } else { "inside" })
    }
    "surface_offset" => {
      faces(false)
      take(["distance"])
    }
    "tab_slot" => {
      let named = (name : String) => {
        list_of(fields.get(name)).map(plate => {
          object_of(Some(plate)).get("body").unwrap_or(Json::null())
        })
      }
      let tabs = named("tab_plates")
      if tabs.length() != 1 {
        raise not_here(
          "Several plates have tabs in this step, which the tool can't yet.",
        )
      }
      bodies([..tabs, ..named("slot_plates")])
      take(["count", "tab_width", "clearance"])
    }
    "finger_joint" => {
      bodies(list_of(fields.get("bodies")))
      take(["count", "clearance", "edge_offset"])
      put("starts", if is_set("inverted") { "second" } else { "first" })
    }
    "living_hinge" => {
      regions()
      match list_of(fields.get("targets")) {
        [String(name)] if body_again(s, name) is Some(String(key)) =>
          put("plate", key)
        _ => choice("plate", "")
      }
      put("angle", text_or(fields.get("angle"), "0 deg"))
      put("axis", "angle")
      take([
        "slot_length", "bridge", "row_spacing", "slot_width", "clip", "margin",
      ])
    }
    "cell_grid" => {
      regions()
      take(["mode", "shape", "size", "web", "angle", "clip", "direction"])
      for
        name in [
          "sides", "seed", "irregularity", "corner_radius", "dot_grid", "margin",
          "depth",
        ] {
        if fields.contains(name) {
          take([name])
        }
      }
      put(
        "extent",
        if is_set("through_all") {
          "through_all"
        } else {
          "distance"
        },
      )
    }
    "thicken" | "stitch" => {
      bodies(list_of(fields.get("bodies")))
      if kind == "thicken" {
        take(["thickness"])
        put("sides", if is_set("symmetric") { "both" } else { "one" })
      } else {
        put(
          "tolerance",
          match text_of(fields.get("tolerance")) {
            "0" => ""
            tolerance => tolerance
          },
        )
      }
    }
    "sheet_base" | "sheet_convert" => {
      if kind == "sheet_base" {
        regions()
      } else {
        face(fields.get("face"), true)
      }
      guard s.model.design.sheet_rule_sizes(text_of(fields.get("rule")))
        is Some((thickness, bend)) else {
        raise not_here("The rule of this sheet is not in the design.")
      }
      put("thickness", thickness)
      put("bend_radius", bend)
    }
    "sheet_tab" => regions()
    "sheet_flange" | "sheet_hem" => {
      edges()
      put("side", if is_set("flip") { "other" } else { "one" })
      if kind == "sheet_flange" {
        take(["height", "angle"])
        options("position", [
          ("inside", "inside"),
          ("material_outside", "material_outside"),
          ("outside", "outside"),
          ("", "inside"),
        ])
      } else {
        take(["length"])
      }
    }
    "sheet_unfold" => {
      bodies([fields.get("body").unwrap_or(Json::null())])
      put("way", if is_set("refold") { "fold" } else { "flat" })
    }
    "combine" => {
      bodies(
        [
          fields.get("target").unwrap_or(Json::null()),
          ..list_of(fields.get("tools")),
        ],
      )
      take(["operation"])
      put("keep", if is_set("keep_tools") { "yes" } else { "no" })
    }
    "split" => {
      bodies([fields.get("body").unwrap_or(Json::null())])
      for more in ["plane_trim", "tool_plane", "tool_sheet", "curves", "extend"] {
        if fields.contains(more) {
          raise not_here("It is split in a way the tool lacks.")
        }
      }
      if fields.get("tool") is Some(tool) {
        put("along", "face")
        let tool = object_of(Some(tool))
        match
          face_again(
            s,
            text_of(tool.get("body")),
            tool.get("point"),
            text_of(list_of(fields.get("face_names")).get(0)),
          ) {
          Some(found) => values["tool"] = found
          None => {
            values["tool"] = Json::null()
            form.lost.push("tool")
          }
        }
      } else if fields.get("sketch") is Some(id) {
        put("along", "line")
        put("path_sketch", id_said(Some(id)))
      } else {
        put("along", "plane")
      }
      match fields.get("plane") {
        Some(Object({ "type": String("offset"), "base": base, .. } as plane)) => {
          choice("plane", plane_name(Some(base)))
          put("offset", text_of(plane.get("distance")))
        }
        plane => {
          choice("plane", plane_name(plane))
          put("offset", "0 mm")
        }
      }
    }
    "scale" => {
      bodies(list_of(fields.get("bodies")))
      take(["factor"])
      if !fields.contains("factor") || text_of(fields.get("factor")) == "" {
        raise not_here("This step scales each way by a factor of its own.")
      }
      choice(
        "about",
        if object_of(fields.get("about")).get("type") == Some("centre") {
          "centre"
        } else if vec(fields.get("origin")) is Some({ x: 0, y: 0, z: 0, }) &&
          !fields.contains("about") {
          "origin"
        } else {
          ""
        },
      )
    }
    "remove" | "bounding_solid" => {
      bodies(list_of(fields.get("bodies")))
      if kind == "bounding_solid" {
        take(["margin"])
      }
    }
    "mirror" | "pattern" => {
      let steps = list_of(fields.get("features"))
      if list_of(fields.get("faces")) is [_, ..] ||
        (steps is [] && list_of(fields.get("bodies")) is []) {
        raise not_here("This step copies faces or components.")
      }
      if steps is [_, ..] {
        put("what", "steps")
        values["steps"] = Json::array(
          steps.map(id => Json::string(id_said(Some(id)))),
        )
      } else {
        put("what", "bodies")
        bodies(list_of(fields.get("bodies")))
      }
      if kind == "mirror" {
        choice("plane", plane_name(fields.get("plane")))
      } else {
        let pattern = object_of(fields.get("pattern"))
        let own = (name : String) => text_of(pattern.get(name))
        if !list_of(pattern.get("skip_members")).is_empty() {
          raise not_here("Parts of its copies are left out.")
        }
        let sided = (name : String, alignment : String, reversed : String) => {
          choice(
            name,
            match (own(alignment), pattern.get(reversed) is Some(True)) {
              ("" | "right", false) | ("left", true) => "one"
              ("left", false) | ("right" | "", true) => "other"
              ("center", false) => "both"
              _ => ""
            },
          )
        }
        match own("type") {
          "circular" => {
            put("shape", "circular")
            match pattern.get("axis_feature") {
              Some(Number(_) as id) => put("axis", "c:\{id_said(Some(id))}")
              _ if pattern.contains("axis_ref") => choice("axis", "")
              _ => choice("axis", axis_name(pattern.get("axis")))
            }
            put("count", own("count"))
            put("angle", own("angle"))
            sided("side", "alignment", "reversed")
            put("without", copies_said(pattern.get("skip"), 1))
          }
          "rectangular" => {
            put("shape", "rectangular")
            let row = (n : String, last : String) => {
              choice("axis\{last}", axis_name(pattern.get("dir\{n}")))
              let set = (key : String) => {
                put("\{key}\{last}", own("\{key}\{n}"))
              }
              set("count")
              set("spacing")
              match own("distance\{n}") {
                "" | "count_spacing" => put("by\{last}", "each")
                "count_extent" => {
                  put("by\{last}", "whole")
                  set("extent")
                }
                "spacing_extent" => {
                  put("by\{last}", "fill")
                  set("extent")
                }
                "count_list" => {
                  put("by\{last}", "gaps")
                  put(
                    "gaps\{last}",
                    list_of(pattern.get("spacing_list\{n}"))
                    .map(gap => text_of(Some(gap)))
                    .join(", "),
                  )
                }
                _ =>
                  raise not_here(
                    "The tool has no row measured over its whole length yet.",
                  )
              }
            }
            if pattern.contains("reference1") || pattern.contains("reference2") {
              raise not_here("The tool has no row up to an object yet.")
            }
            row("1", "")
            sided("side", "alignment", "reversed")
            if pattern.contains("count2") {
              row("2", "2")
              sided("side2", "alignment2", "reversed2")
            } else {
              put("count2", "1")
            }
            let across = if pattern.contains("count2") {
              let n = value_as(s, own("count2"), Unitless) catch { _ => 1.0 }
              n.to_int()
            } else {
              1
            }
            put("without", copies_said(pattern.get("skip"), across))
          }
          "path" => {
            if pattern.contains("path_body") ||
              pattern.contains("start") ||
              pattern.contains("start_fraction") ||
              pattern.get("straight_spacing") is Some(True) {
              raise not_here("It follows edges, or starts along the path.")
            }
            let on = (name : String) => pattern.get(name) is Some(True)
            put("shape", "path")
            put("path_sketch", id_said(pattern.get("path_sketch")))
            put("count", own("count"))
            put("spacing", own("spacing"))
            put("over", if on("extent") { "whole" } else { "each" })
            put("way", if on("flip") { "other" } else { "one" })
            put("turning", if on("orient") { "path" } else { "same" })
          }
          _ => raise not_here("The tool has no pattern of this shape yet.")
        }
      }
    }
    "move" => {
      bodies(list_of(fields.get("bodies")))
      if form.picks.get("bodies") is Some(Array([String(key), ..])) &&
        s.shown.iter().find_first(b => b.key == key) is Some(b) &&
        Inward::of(b) is Some(_) {
        raise not_here("The body moved is in a placed component.")
      }
      let by = list_of(fields.get("translate"))
      values["by"] = if by.is_empty() {
        ["0 mm", "0 mm", "0 mm"]
      } else {
        Json::array(by.map(x => Json::string(text_of(Some(x)))))
      }
      choice(
        "axis",
        match fields.get("rotate_axis") {
          None => "Z"
          way => axis_name(way)
        },
      )
      put("angle", text_or(fields.get("angle"), "0 deg"))
      put("copy", if is_set("copy") { "yes" } else { "no" })
    }
    "construction_plane" => plane_form(s, fields, form)
    "construction_axis" | "construction_point" =>
      def_form(s, kind, fields, form)
    "sketch" => raise Unfit("Open the sketch to change it.")
    "shaft_spline" => spline_form(s, fields, form)
    _ =>
      if !shaping_form(s, kind, fields, form) &&
        !surface_form(s, kind, fields, form) &&
        !fitting_form(s, kind, fields, form) &&
        !frame_form(s, kind, fields, form) {
        raise not_here("There is no tool for this kind of step yet.")
      }
  }
  if kind
    is ("box"
    | "wedge"
    | "solid_sweep"
    | "cylinder"
    | "cone"
    | "sphere"
    | "torus"
    | "extrude"
    | "revolve"
    | "coil"
    | "sweep"
    | "pipe"
    | "loft"
    | "boundary_fill") {
    options("operation", [
      ("new_body", "new_body"),
      ("join", "join"),
      ("cut", "cut"),
      ("intersect", "intersect"),
    ])
  }
  (kind, form)
}

///|
/// What a construction was made on; a place that is not found is to be picked again.
fn refs_form(
  s : Session,
  form : Form,
  way : String,
  refs : Array[(String, Json?)],
) -> Unit {
  form.values["way"] = Json::string(way)
  for one in refs {
    match ref_again(s, one.1) {
      Some(found) => form.values[one.0] = found
      None => {
        form.values[one.0] = Json::null()
        form.lost.push(one.0)
      }
    }
  }
}

///|
fn plane_form(
  s : Session,
  fields : Map[String, Json],
  form : Form,
) -> Unit raise Unfit {
  let plane = object_of(fields.get("plane"))
  let part = (name : String) => plane.get(name)
  let set = (way, refs) => refs_form(s, form, way, refs)
  match text_of(part("type")) {
    "offset" => {
      set("offset", [("base", part("base"))])
      form.values["offset"] = Json::string(text_of(part("distance")))
    }
    "at_angle" => {
      let line = match part("line") {
        Some(line) => Some(line)
        None =>
          match (vec(part("axis_origin")), axis_name(part("axis_dir"))) {
            (Some({ x: 0, y: 0, z: 0, }), "X" | "Y" | "Z" as axis) =>
              Some({ "type": "world", "axis": Json::string(axis) })
            _ => None
          }
      }
      set("angle", [("axis", line), ("base", part("base"))])
      form.values["angle"] = Json::string(text_of(part("angle")))
    }
    "through_point" =>
      set("through", [("base", part("base")), ("point", part("point"))])
    "midplane" => set("midplane", [("a", part("a")), ("b", part("b"))])
    "three_points" =>
      set("points", [("p1", part("a")), ("p2", part("b")), ("p3", part("c"))])
    "tangent" => set("tangent", [("face", part("face"))])
    "axis_point" =>
      set("axispoint", [("axis", part("axis")), ("point", part("point"))])
    "two_edges" => set("edges", [("e1", part("a")), ("e2", part("b"))])
    "perpendicular" =>
      set("upright", [("axis", part("line")), ("base", part("plane"))])
    "square_to_line" =>
      set("square", [("axis", part("line")), ("point", part("point"))])
    _ => raise not_here("The tool has no plane made like this yet.")
  }
}

///|
fn def_form(
  s : Session,
  kind : String,
  fields : Map[String, Json],
  form : Form,
) -> Unit raise Unfit {
  let def = object_of(fields.get("def"))
  let part = (name : String) => def.get(name)
  let set = (way, refs) => refs_form(s, form, way, refs)
  match (kind, text_of(part("type"))) {
    ("construction_axis", "through_face") =>
      set("round", [("face", part("face"))])
    ("construction_axis", "two_points") =>
      set("points", [("p1", part("a")), ("p2", part("b"))])
    ("construction_axis", "two_planes") =>
      set("planes", [("a", part("a")), ("b", part("b"))])
    ("construction_axis", "edge") => set("edge", [("edge", part("edge"))])
    ("construction_axis", "normal_to_face") =>
      set("square", [("face", part("face")), ("point", part("point"))])
    ("construction_point", "at") => set("corner", [("point", part("point"))])
    ("construction_point", "center") => set("centre", [("round", part("of"))])
    ("construction_point", "two_edges") =>
      set("lines", [("e1", part("a")), ("e2", part("b"))])
    ("construction_point", "edge_and_plane") =>
      set("crossing", [("e1", part("edge")), ("a", part("plane"))])
    ("construction_point", "along_path") => {
      set("along", [("edge", part("path"))])
      form.values["t"] = Json::string(text_of(part("t")))
    }
    ("construction_point", "three_planes") =>
      set("planes", [("a", part("a")), ("b", part("b")), ("c", part("c"))])
    ("construction_point", "average") if list_of(part("points"))
      is ([_, _] | [_, _, _] as points) =>
      set("average", points.mapi((i, p) => (["p1", "p2", "p3"][i], Some(p))))
    _ => raise not_here("The tool has none made like this yet.")
  }
}

///|
/// The fields a choice of the tool ends up in, for the choices that may be one the tool lacks.
fn fields_of_choice(kind : String, name : String) -> Array[Array[String]] {
  match (kind, name) {
    ("move", "axis") => [["rotate_axis"]]
    ("pattern", "axis") => [["pattern", "axis"], ["pattern", "dir1"]]
    ("pattern", "axis2") => [["pattern", "dir2"]]
    ("pattern", "side") => [["pattern", "alignment"], ["pattern", "reversed"]]
    ("pattern", "side2") =>
      [["pattern", "alignment2"], ["pattern", "reversed2"]]
    ("draft", "plane") => [["neutral"], ["pull"]]
    ("split", "plane") => [["plane"]]
    ("scale", "about") => [["about"], ["origin"]]
    ("hole", "shape") => [["hole"]]
    ("living_hinge", "plate") => [["targets"]]
    (_, "extent") => [["extent"]]
    _ => [[name]]
  }
}

///|
/// What stands for a choice the tool has no word for.
let as_it_is : Json = { "as it is": true }

///|
fn mark(fields : Map[String, Json], path : ArrayView[String]) -> Unit {
  match path {
    [name] => fields[name] = as_it_is
    [name, .. rest] =>
      if fields.get(name) is Some(Object(inner)) {
        let inner = inner.copy()
        mark(inner, rest)
        fields[name] = Json::object(inner)
      }
    _ => ()
  }
}

///|
/// The lists of places the tool sends as numbers, or as numbers with the design's unit.
fn number_with_unit(s : Session, value : Json) -> Json {
  match value {
    String(text) => {
      let text = text.trim().to_owned()
      if !@expr.is_bare_number(text) {
        Json::string(text)
      } else if s.units() != "mm" {
        Json::string("\{text} \{s.units()}")
      } else {
        @json.parse(text) catch {
          _ => Json::string(text)
        }
      }
    }
    _ => value
  }
}

///|
/// The fields of the step that a filled tool describes.
fn made_of(
  s : Session,
  kind : String,
  values : Map[String, Json],
  picks : Map[String, Json],
) -> Map[String, Json] raise {
  let given = values.copy()
  let marks = []
  for name, value in values {
    if value is String(typed) {
      given[name] = Json::string(typed.trim().to_owned())
    }
    if value is String("") {
      let instead = match (kind, name) {
        ("living_hinge", "plate") =>
          match s.shown {
            [b, ..] => b.key
            _ => ""
          }
        (_, "axis") if given.get("axis2") == Some("Z") => "X"
        (_, "axis" | "axis2") => "Z"
        ("draft" | "split" | "mirror", "plane") => "XY"
        ("scale", "about") => "origin"
        ("hole", "shape") => "simple"
        (_, "operation") => "join"
        (_, "extent") => "distance"
        ("sheet_flange", "position") => "inside"
        _ => continue
      }
      given[name] = Json::string(instead)
      marks.append(fields_of_choice(kind, name))
    }
  }
  for name in ["corner", "base", "center"] {
    if given.get(name) is Some(Array(all)) {
      given[name] = Json::array(all.map(x => number_with_unit(s, x)))
    }
  }
  let step = (picks : Map[String, Json]) => {
    let asked = picks.copy()
    asked["kind"] = Json::string(kind)
    asked["title"] = ""
    asked["fields"] = Json::object(given)
    step_for(s, Json::object(asked).stringify()).fields
  }
  let fields = step(picks)
  // The further faces, each as a step on it alone would have it.
  if picks.get("more") is Some(Array(more)) {
    for one in more {
      let picks = picks.copy()
      picks["face"] = one
      let other = step(picks)
      for name in ["faces", "face_names"] {
        fields[name] = Json::array(
          [..list_of(fields.get(name)), ..list_of(other.get(name))],
        )
      }
      if other.get("body") != fields.get("body") {
        raise Unfit("Pick faces of one body.")
      }
    }
  }
  for path in marks {
    mark(fields, path)
  }
  fields
}

///|
/// What a lost pick is saved as.
fn fields_of_pick(name : String) -> Array[String] {
  match name {
    "face" | "spots" =>
      [
        "face", "faces", "face_names", "body", "position", "direction", "vertices",
        "target", "participants",
      ]
    "edges" => ["edges", "edge_names"]
    "bodies" =>
      [
        "bodies", "body", "target", "tools", "tab_plates", "slot_plates", "placements",
      ]
    "on_edges" => ["edges", "edge_names", "body", "target"]
    "on_faces" | "surface" => ["faces", "body"]
    "keep" => ["keep", "body"]
    "keep_with" => ["keep_with", "with"]
    "tool" => ["tool", "plane", "face_names"]
    "cutter" => ["tool_body"]
    "from" | "to" | "edge" => [name]
    "over" => ["covering", "body"]
    "up_to" => ["extent", "face_names"]
    "under" => ["covered"]
    "members" => ["members"]
    "others" | "cut_at" | "until" => ["to"]
    "cap_ends" => ["ends"]
    "coped" => ["member"]
    "mates" => ["tools"]
    "a" | "b" => [name, "face_names"]
    "spline_shaft" | "spline_shaft_start" =>
      ["shaft", "shaft_start", "face_names"]
    "spline_bore" | "spline_bore_start" => ["bore", "bore_start", "face_names"]
    _ => ["plane", "def"]
  }
}

///|
/// What follows from the picks of a step and is not made with it: it goes when they change.
let of_picks : Array[String] = [
  "edge_refs", "plain_face_names", "piece_face_names",
]

///|
/// `kept` with what is different in `now` from `before` changed in it.
fn take_changes(
  kept : Map[String, Json],
  before : Map[String, Json],
  now : Map[String, Json],
) -> Map[String, Json] {
  let out = kept.copy()
  for name, value in now {
    let was = before.get(name)
    if was == Some(value) {
      continue
    }
    match (kept.get(name), was, value) {
      (Some(Object(own)), Some(Object(old)), Object(new)) if old.get("type") ==
        new.get("type") => out[name] = Json::object(take_changes(own, old, new))
      _ => out[name] = value
    }
  }
  for name, _ in before {
    if !now.contains(name) {
      out.remove(name)
    }
  }
  out
}

///|
/// Read a filled tool as the page sends it: its kind, fields and picks.
fn asked_of(
  text : String,
) -> (String, Map[String, Json], Map[String, Json]) raise {
  guard @json.parse(text)
    is Object({ "kind": String(kind), "fields": Object(fields), .. } as asked) else {
    raise Unfit("The tool gave no feature.")
  }
  let picks = Map([])
  for name in ["edges", "face", "more", "bodies", "spots"] {
    if asked.get(name) is Some(Object(_) | Array(_) as pick) {
      picks[name] = pick
    }
  }
  (kind, fields, picks)
}

///|
/// Give the step at `index` the definition `text` describes, where that differs from what it has.
fn remake(s : Session, index : Int32, text : String) -> Unit raise {
  let id = step_at(s, index)
  let had = s.model.features()[index].outcome
  s.model.set_marker(index)
  s.shown = s.model.bodies()
  let (kind, form) = form_of(s, index)
  let (asked, values, picks) = asked_of(text)
  guard kind == asked else { raise Unfit("That is another kind of step.") }
  let now = made_of(s, kind, values, picks)
  // What was lost was picked again: the step as it was is then on that too.
  let old_picks = form.picks.copy()
  let old_values = form.values.copy()
  // What the tool starts with where the step says nothing says nothing either.
  if @json.parse(text) is Object({ "untouched": Object(own), .. }) {
    for name, value in own {
      if values.contains(name) && !old_values.contains(name) {
        old_values[name] = value
      }
    }
  }
  for name in form.lost {
    match name {
      "face" => {
        keep_pick(picks, old_picks, "face")
        keep_pick(picks, old_picks, "more")
      }
      "edges" | "bodies" | "spots" => keep_pick(picks, old_picks, name)
      _ => keep_pick(values, old_values, name)
    }
  }
  let before = made_of(s, kind, old_values, old_picks)
  let kept = s.model.design.feature_fields(id)
  let fields = take_changes(kept, before, now)
  for name in form.lost {
    for field in fields_of_pick(name) {
      if now.get(field) is Some(value) {
        fields[field] = value
      }
    }
  }
  let fields = match renamed(Json::object(fields), Json::object(now)) {
    Object(fields) => fields
    _ => fields
  }
  if fields == kept {
    return
  }
  let mut picked = false
  for name in ["edges", "faces", "face", "body", "position"] {
    if fields.get(name) != kept.get(name) {
      picked = true
    }
  }
  if picked {
    for name in of_picks {
      fields.remove(name)
    }
  }
  let give = []
  if before.get("participants") != now.get("participants") {
    give.push("participants")
  }
  let bodies_after = () => {
    let results = s.model.features()
    let known = if index > 0 { results[index - 1].after } else { [] }
    results[index].bodies
    .filter(b => !known.any(o => o.name == b.name && o.component == b.component))
    .map(b => b.name)
  }
  let design = s.model.design
  fields.remove("body_names")
  design.redefine_feature(
    id,
    { kind, title: "", fields, inputs: 0, bodies: 0, },
    give~,
  )
  s.model.update()
  match s.model.features()[index].outcome {
    Failed(why) => raise Unfit(why)
    NotCovered(what) =>
      // As before: only the original can tell what it makes.
      if !(had is NotCovered(_)) {
        raise Unfit("This port can't do that yet: \{what}.")
      }
    _ => ()
  }
  if kind == "frame_member" {
    name_members(s, id, { kind, title: "", fields, inputs: 0, bodies: 0, })
  }
  // It names all the bodies it makes, as when it was added; a name it had keeps its place.
  let made = bodies_after()
  let names = list_of(design.feature_fields(id).get("body_names"))
  let named = names.filter(n => n != Json::string(""))
  if made.length() > named.length() &&
    (
      kind
      is ("pattern"
      | "mirror"
      | "move"
      | "split"
      | "thicken"
      | "cell_grid"
      | "stitch") ||
      fields.get("operation") == Some("new_body") ||
      fields.get("new_body") is Some(True)
    ) {
    let names = names.copy()
    let slots = if kind == "pattern" {
      in_slots(made, values, picks)
    } else {
      made
    }
    for i, name in slots {
      if i < names.length() {
        names[i] = Json::string(name)
      } else {
        names.push(Json::string(name))
      }
    }
    fields["body_names"] = Json::array(names)
    give.push("body_names")
    design.redefine_feature(
      id,
      { kind, title: "", fields, inputs: 0, bodies: 0, },
      give~,
    )
  }
}

///|
fn keep_pick(
  from : Map[String, Json],
  to : Map[String, Json],
  name : String,
) -> Unit {
  match from.get(name) {
    Some(pick) => to[name] = pick
    None => to.remove(name)
  }
}

///|
/// The step at `index` as its tool would have been filled in to make it, as JSON for the page:
/// `kind`, `fields`, its picks, what is `lost` or `other`, and `renames` when a pick was not found
/// by its name alone, so that the step gets its present name. The model is then as it was before
/// the step. `error` says why the tool can't be opened for it.
#export_name("step_form")
pub fn step_form(index : Int32) -> String {
  guard session.val is Some(s) else {
    return Json::object({ "error": "No design is open." }).stringify()
  }
  untry()
  let marker = s.model.marker()
  s.model.set_marker(index.clamp(min=0, max=s.model.features().length()))
  s.shown = s.model.bodies()
  try {
    let (kind, form) = form_of(s, index)
    let words = (names : Array[String]) => {
      Json::array(names.map(name => Json::string(name)))
    }
    let out = form.picks.copy()
    out["kind"] = Json::string(kind)
    out["fields"] = Json::object(form.values)
    out["lost"] = words(form.lost)
    out["other"] = words(form.other)
    if !found_by_place.val.is_empty() {
      out["renames"] = Json::boolean(true)
    }
    Json::object(out).stringify()
  } catch {
    e => {
      s.model.set_marker(marker)
      s.shown = s.model.bodies()
      Json::object({ "error": Json::string(reason(e)) }).stringify()
    }
  }
}

///|
/// Change what the step at `index` is made on and with to what `text` describes, which is as for
/// `add`. The history is then at `marker`.
#export_name("redefine")
pub fn redefine(index : Int32, text : String, marker : Int32) -> String {
  let why = changed(s => remake(s, index, text))
  if why == "" && session.val is Some(s) {
    s.model.set_marker(marker.clamp(min=0, max=s.model.features().length()))
  }
  why
}

///|
/// As `redefine`, for the page to show it: `untry` takes it back.
#export_name("try_redefine")
pub fn try_redefine(index : Int32, text : String) -> String {
  tried(s => remake(s, index, text), to=index + 1)
}
