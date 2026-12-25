// What the Inspect commands say of faces and edges, for the page: the analyses of
// crates/engine/src/cmd/surface_analysis.rs and sketch_inspect.rs.

///|
/// The body meant: its number, as `mesh` takes it, or its title.
fn Session::body_meant(
  self : Session,
  body : Json?,
) -> (Int32, @build.Shown, @brep.Brep) raise Unfit {
  let at = match body {
    Some(Number(n, ..)) => n.to_int()
    Some(String(title)) => {
      let mut at = -1
      for i, b in self.shown {
        if at < 0 && b.title == title {
          at = i
        }
      }
      at
    }
    _ => raise Unfit("say which body")
  }
  guard self.shown.get(at) is Some(b) else {
    raise Unfit("there is no such body")
  }
  guard b.brep is Some(brep) else {
    raise Unfit("the shape of \{b.title} isn't known here")
  }
  (at, b, brep)
}

///|
/// The faces or edges of `key`: each its body, and its number in it.
fn Session::parts_meant(
  self : Session,
  fields : Map[String, Json],
  key : String,
  kind : String,
) -> Array[(Int32, @build.Shown, @brep.Brep, Int32)] raise Unfit {
  match fields.get(key) {
    None | Some(Null) => []
    Some(Array(list)) => {
      if list.length() > 1000 {
        raise Unfit("at most 1000 at a time")
      }
      list.map(item => {
        guard item is Object(item) &&
          item.get(kind) is Some(Number(n, ..)) &&
          n >= 0.0 &&
          n == n.floor() else {
          raise Unfit("each of `\{key}` must say its `body` and its `\{kind}`")
        }
        let (at, b, brep) = self.body_meant(item.get("body"))
        let count = if kind == "face" {
          brep.faces.length()
        } else {
          brep.edges.length()
        }
        if n >= count.to_double() {
          raise Unfit("\{b.title} has no \{kind} \{n}")
        }
        (at, b, brep, n.to_int())
      })
    }
    _ => raise Unfit("`\{key}` must be a list")
  }
}

///|
fn whole_or(
  fields : Map[String, Json],
  key : String,
  usual : Int32,
) -> Int32 raise Unfit {
  let x = number_or(fields, key, usual.to_double())
  if x != x.floor() || x.abs() > 1.0e9 {
    raise Unfit("`\{key}` must be a whole number")
  }
  x.to_int()
}

///|
fn line_json(points : Array[@values.Vec3]) -> Json {
  Json::array(points.map(point_json))
}

///|
/// `edges` (none: all of `bodies`, or of the visible bodies), `samples` and the tolerances
/// `gap_tolerance_mm`, `angle_tolerance_deg`, `curvature_tolerance_per_mm`,
/// `curvature_change_tolerance_per_mm2` and `curvature_change_rate_tolerance_per_mm3`.
fn continuity(s : Session, fields : Map[String, Json]) -> Json raise {
  let usual = @inspect.SeamLimits::usual()
  let limits : @inspect.SeamLimits = {
    gap: number_or(fields, "gap_tolerance_mm", usual.gap),
    angle: number_or(fields, "angle_tolerance_deg", usual.angle),
    curvature: number_or(fields, "curvature_tolerance_per_mm", usual.curvature),
    change: number_or(
      fields,
      "curvature_change_tolerance_per_mm2",
      usual.change,
    ),
    rate: number_or(
      fields,
      "curvature_change_rate_tolerance_per_mm3",
      usual.rate,
    ),
  }
  let samples = whole_or(fields, "samples", 33)
  let asked : Array[(@build.Shown, @brep.Brep, Array[Int32])] = []
  let edges = s.parts_meant(fields, "edges", "edge")
  if edges.is_empty() {
    let names = titles(fields, "bodies").unwrap_or([])
    for b in s.shown {
      if (if names.is_empty() { b.visible } else { names.contains(b.title) }) &&
        b.brep is Some(brep) {
        asked.push((b, brep, []))
      }
    }
  } else {
    let known : Map[Int32, Int32] = Map([])
    for e in edges {
      match known.get(e.0) {
        Some(at) => asked[at].2.push(e.3)
        None => {
          known[e.0] = asked.length()
          asked.push((e.1, e.2, [e.3]))
        }
      }
    }
  }
  if asked.is_empty() {
    raise Unfit("There is no visible body to look at.")
  }
  if asked.length() > 64 {
    raise Unfit("At most 64 bodies at a time.")
  }
  let names = [
    "gap_mm", "normal_angle_deg", "curvature_jump_per_mm", "curvature_change_jump_per_mm2",
    "curvature_change_rate_jump_per_mm3",
  ]
  let counts : Map[String, Int32] = {
    "smooth": 0,
    "curvature_jump": 0,
    "sharp": 0,
    "gap": 0,
  }
  let mut skipped = 0
  let mut unmeasured = 0
  let seams = []
  for each in asked {
    let (b, brep, edges) = each
    let found = @inspect.continuity(brep, edges~, samples~, limits~)
    skipped += found.skipped
    unmeasured += found.unmeasured
    for seam in found.seams {
      let verdict = match seam.verdict {
        Smooth => "smooth"
        CurvatureJump => "curvature_jump"
        Sharp => "sharp"
        Gap => "gap"
      }
      counts[verdict] = counts[verdict] + 1
      let item : Map[String, Json] = {
        "body": Json::string(b.title),
        "edge": Json::number(seam.edge.to_double()),
        "length_mm": Json::number(seam.length),
        "verdict": Json::string(verdict),
        "order": match seam.order {
          Some(k) => Json::string("g\{k}")
          None => Json::null()
        },
        "points": line_json(seam.points),
      }
      for i, w in seam.worst {
        item[names[i]] = {
          "value": Json::number(w.value),
          "at": point_json(w.at),
          "edge_fraction": Json::number(w.along),
        }
      }
      seams.push(Json::object(item))
    }
  }
  let answer : Map[String, Json] = {
    "seams": Json::array(seams),
    "skipped": Json::number(skipped.to_double()),
    "unmeasured": Json::number(unmeasured.to_double()),
  }
  for verdict, n in counts {
    answer[verdict] = Json::number(n.to_double())
  }
  Json::object(answer)
}

///|
/// `faces` and `edges` (none: every face of the visible bodies).
fn minimum_radius(s : Session, fields : Map[String, Json]) -> Json raise {
  let items = []
  let mut least : (Double, @values.Vec3)? = None
  let add = (
    title : String,
    kind : String,
    n : Int32,
    read : () -> (Double, @values.Vec3)? raise,
  ) => {
    let item : Map[String, Json] = { "body": Json::string(title) }
    item[kind] = Json::number(n.to_double())
    let found = read() catch {
      e => {
        item["note"] = Json::string(reason(e))
        None
      }
    }
    if found is Some((r, at)) {
      item["min_radius"] = Json::number(r)
      item["at"] = point_json(at)
      if !(least is Some((was, _)) && was <= r) {
        least = found
      }
    }
    items.push(Json::object(item))
  }
  for e in s.parts_meant(fields, "edges", "edge") {
    add(e.1.title, "edge", e.3, () => @inspect.edge_min_radius(e.2, e.3))
  }
  for f in s.parts_meant(fields, "faces", "face") {
    add(f.1.title, "face", f.3, () => @inspect.face_min_radius(f.2, f.3))
  }
  if items.is_empty() {
    for b in s.shown {
      if b.visible && b.brep is Some(brep) {
        for f in 0..<Int32::min(brep.faces.length(), 100000) {
          add(b.title, "face", f, () => @inspect.face_min_radius(brep, f))
        }
      }
    }
  }
  let answer : Map[String, Json] = { "items": Json::array(items) }
  if least is Some((r, at)) {
    answer["min_radius"] = Json::number(r)
    answer["at"] = point_json(at)
  }
  Json::object(answer)
}

///|
/// `faces` and `count`, the curves each way (8).
fn isocurve(s : Session, fields : Map[String, Json]) -> Json raise {
  let faces = s.parts_meant(fields, "faces", "face")
  if faces.is_empty() || faces.length() > 100 {
    raise Unfit("Pick 1 to 100 faces.")
  }
  let count = whole_or(fields, "count", 8)
  let out = []
  for f in faces {
    let lines = @inspect.isocurves(f.2, f.3, count~, spec=quality)
    let along_u = lines.filter(l => l.along_u).length()
    out.push(
      Json::object({
        "body": Json::string(f.1.title),
        "face": Json::number(f.3.to_double()),
        "u_curves": Json::number(along_u.to_double()),
        "v_curves": Json::number((lines.length() - along_u).to_double()),
        "curves": Json::array(lines.map(l => line_json(l.points))),
      }),
    )
  }
  { "faces": Json::array(out) }
}

///|
/// `edges` and `faces` with `count` curves each way across a face (4), `density` teeth to a
/// curve (40), and `scale` or `length` as `drawn_combs` takes them.
fn curvature_comb(s : Session, fields : Map[String, Json]) -> Json raise {
  let density = whole_or(fields, "density", 40)
  let count = whole_or(fields, "count", 4)
  let curves = []
  let names = []
  for e in s.parts_meant(fields, "edges", "edge") {
    curves.push(@inspect.edge_teeth(e.2, e.3, density~))
    names.push((e.1.title, "edge", e.3))
  }
  for f in s.parts_meant(fields, "faces", "face") {
    for teeth in @inspect.face_teeth(f.2, f.3, count~, density~) {
      curves.push(teeth)
      names.push((f.1.title, "face", f.3))
    }
  }
  if curves.is_empty() {
    raise Unfit("Pick edges or faces.")
  }
  let length = number_or(fields, "length", 1.0)
  let (combs, scale) = match fields.get("scale") {
    None | Some(Null) => @inspect.drawn_combs(curves, length~)
    _ =>
      @inspect.drawn_combs(
        curves,
        scale=number_or(fields, "scale", 1.0),
        length~,
      )
  }
  let out = combs.mapi((i, comb) => {
    let (title, kind, n) = names[i]
    let item : Map[String, Json] = {
      "body": Json::string(title),
      "teeth": Json::array(comb.teeth.map(t => line_json([t.0, t.1]))),
      "max_curvature": Json::number(comb.max_curvature),
    }
    item[kind] = Json::number(n.to_double())
    if comb.min_radius is Some(r) {
      item["min_radius"] = Json::number(r)
    }
    Json::object(item)
  })
  { "combs": Json::array(out), "scale": Json::number(scale) }
}

///|
/// Put the curvature at each vertex of `mesh(body)` in the memory, in its order, as 32-bit
/// numbers in 1/mm; −1 where it isn't known. Its length in bytes; 0 when there is no mesh.
#export_name("curvatures")
pub fn curvatures(body : Int32) -> Int32 {
  guard session.val is Some(s) &&
    s.shown.get(body) is Some(b) &&
    b.brep is Some(brep) else {
    return 0
  }
  let mesh = @tess.tessellate(brep, quality) catch { _ => return 0 }
  let (vertices, corners) = drawn(mesh)
  let found = @inspect.curvature_map(brep, mesh)
  let bends = Array::make(vertices.length(), -1.0)
  for corner, v in corners {
    if found[corner] is Some(k) && k > bends[v] {
      bends[v] = k
    }
  }
  let size = bends.length() * 4
  guard reserve(size) else { return 0 }
  let out = Writer::{ at: 0, }
  for k in bends {
    out.float(k)
  }
  size
}

///|
/// Put in the memory how high the visible bodies are seen from (x, y, z), for what a tool from
/// there reaches: as 32-bit numbers the direction, the way across u and u0, the way across v
/// and v0, the pixels to a mm, the pixels to a side; then the heights, along u first, a pixel
/// with nothing in it −1e30. Its length in bytes; 0 when there is nothing to see.
#export_name("height_map")
pub fn height_map(x : Double, y : Double, z : Double) -> Int32 {
  guard session.val is Some(s) else { return 0 }
  let meshes = []
  for b in s.shown {
    if b.visible && b.brep is Some(brep) {
      let mesh = @tess.tessellate(brep, quality) catch { _ => continue }
      meshes.push(mesh)
    }
  }
  let map = @inspect.height_map(meshes, direction=@values.vec3(x, y, z)) catch {
    _ => return 0
  }
  guard map is Some(map) else { return 0 }
  let size = 4 * (13 + map.heights.length())
  guard reserve(size) else { return 0 }
  let out = Writer::{ at: 0, }
  let way = (p : @values.Vec3) => {
    out.float(p.x)
    out.float(p.y)
    out.float(p.z)
  }
  way(map.towards)
  way(map.u)
  out.float(map.u0)
  way(map.v)
  out.float(map.v0)
  out.float(map.scale)
  out.float(map.size.to_double())
  for h in map.heights {
    out.float(h.max(-1.0e30))
  }
  size
}

///|
/// The radius a curvature map shows as sharpest when none is given, in mm.
#export_name("usual_radius")
pub fn usual_radius() -> Double {
  let meshes = []
  if session.val is Some(s) {
    for b in s.shown {
      if b.brep is Some(brep) {
        let mesh = @tess.tessellate(brep, quality) catch { _ => continue }
        meshes.push(mesh)
      }
    }
  }
  @inspect.usual_radius(meshes)
}
