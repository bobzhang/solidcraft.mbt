// What a design's package keeps in files of its own beside the design's text: the STEP text and
// the records of imports, and meshes. Ported from `write_container` and `RecordsParts` of
// `crates/io/src/design.rs`. A plain design has them in its text; SolidCraft opens no package that
// has.

///|
/// The fields of a feature that name a file, and of a mesh.
const STEP_FILE = "step_blob"

///|
const RECORDS_FILE = "records_blob"

///|
const MESH_FILE = "mesh_blob"

///|
/// What a feature names a file of these bytes by: its digits and the extension, `step`, `records`
/// or `mesh`.
pub fn part_file(bytes : BytesView, extension : String) -> String {
  "blobs/\{sha256(bytes)}.\{extension}"
}

///|
/// Files for the design to keep, by the names that a field such as `mesh_blob` gives them. Those
/// that a feature names are saved with it, and a plain design is saved as a package then.
pub fn Design::keep_files(
  self : Design,
  files : ArrayView[(String, Bytes)],
) -> Unit {
  for file in files {
    self.files[file.0] = file.1
  }
}

///|
/// The records of the bodies that an import holds, `None` when it holds none. Raises for those the
/// design has lost and for damaged ones.
pub fn Design::import_records(
  self : Design,
  fields : Map[String, Json],
) -> Map[String, Json]? raise DesignError {
  match fields.get("records") {
    None | Some(Null) => ()
    Some(Object(records)) => return Some(records)
    Some(_) => raise Invalid("damaged design: `records` is no object")
  }
  let name = match fields.get(RECORDS_FILE) {
    None => return None
    Some(String(name)) => name
    Some(_) => raise Invalid("missing `records_blob` reference")
  }
  guard self.blob(name) is Some(bytes) else {
    raise Invalid("the design has lost the file `\{name}` of an import")
  }
  let text = @utf8.decode(bytes) catch {
    _ => raise Invalid("damaged import records")
  }
  guard parse(text) is Object(records) else {
    raise Invalid("damaged import records")
  }
  Some(records)
}

///|
/// The files that the design's features and point clouds name.
fn feature_files(root : Map[String, Json]) -> Set[String] {
  let out = Set([])
  let add = (fields : Map[String, Json], key : String) => {
    if fields.get(key) is Some(String(name)) {
      out.insert(name)
    }
  }
  for name in cloud_files(items_at(root, "point_clouds")) {
    out.insert(name)
  }
  guard root.get("features") is Some(Array(features)) else { return out }
  for f in features {
    match f {
      Object({ "type": "import", .. } as f) => {
        add(f, STEP_FILE)
        add(f, RECORDS_FILE)
      }
      Object({ "type": "mesh_import", "meshes": Array(meshes), .. }) =>
        for mesh in meshes {
          if mesh is Object(mesh) {
            add(mesh, MESH_FILE)
          }
        }
      _ => ()
    }
  }
  out
}

///|
/// A list of a mesh in the design's text.
fn numbers_in(
  mesh : Map[String, Json],
  name : String,
) -> Array[Double] raise DesignError {
  match mesh.get(name) {
    None | Some(Null) => []
    Some(Array(list)) =>
      list.map(n => {
        guard n is Number(n, ..) else {
          raise Invalid(
            "damaged design: `\{name}` of a mesh is no list of numbers",
          )
        }
        n
      })
    Some(_) =>
      raise Invalid("damaged design: `\{name}` of a mesh is no list of numbers")
  }
}

///|
fn threes(
  numbers : Array[Double],
  name : String,
) -> Array[@values.Vec3] raise DesignError {
  if numbers.length() % 3 != 0 {
    raise Invalid("damaged design: `\{name}` of a mesh is no list of threes")
  }
  Array::makei(numbers.length() / 3, i => {
    @values.vec3(numbers[i * 3], numbers[i * 3 + 1], numbers[i * 3 + 2])
  })
}

///|
/// The mesh that the design's text holds. `None`: it holds none, its file does. A corner that is no
/// point of the mesh is -1.
pub fn mesh_in(mesh : Map[String, Json]) -> @trimesh.Source? raise DesignError {
  let points = threes(numbers_in(mesh, "positions"), "positions")
  let corners = threes(numbers_in(mesh, "triangles"), "triangles")
  if points.is_empty() && corners.is_empty() {
    return None
  }
  let index = (n : Double) => {
    if n >= 0 && n < points.length().to_double() && n == n.floor() {
      n.to_int()
    } else {
      -1
    }
  }
  let triangles = corners.map(t => (index(t.x), index(t.y), index(t.z)))
  let normals = threes(numbers_in(mesh, "corner_normals"), "corner_normals")
  if !normals.is_empty() && normals.length() != corners.length() * 3 {
    raise Invalid(
      "damaged design: `corner_normals` of a mesh do not fit its triangles",
    )
  }
  let shades = Array::makei(normals.length() / 3, i => {
    (normals[i * 3], normals[i * 3 + 1], normals[i * 3 + 2])
  })
  Some(
    @trimesh.Source::new(
      text_at(mesh, "name"),
      points,
      triangles,
      shades~,
      diagonals=mesh_diagonals(mesh),
    ),
  )
}

///|
/// The sides inside the faces of a mesh, by their corners. They are in the design's text whether or
/// not the mesh is in a file.
pub fn mesh_diagonals(
  mesh : Map[String, Json],
) -> Array[(Int32, Int32)] raise DesignError {
  let ends = numbers_in(mesh, "fan_diagonals")
  for n in ends {
    if !(n >= 0 && n < 2147483647 && n == n.floor()) {
      raise Invalid("damaged design: a side of a mesh has no such point")
    }
  }
  Array::makei(ends.length() / 2, i => {
    (ends[i * 2].to_int(), ends[i * 2 + 1].to_int())
  })
}

///|
/// Give the object at `path` these fields, whether it has them or not.
fn Edits::set_fields(
  self : Edits,
  path : ArrayView[@inputs.Step],
  fields : ArrayView[(String, Json)],
) -> Unit raise DesignError {
  let object = self.find(path)
  let more = []
  for field in fields {
    match self.places.field(object, field.0) {
      Some(place) => self.put(place, field.1)
      None => more.push(field)
    }
  }
  self.add_fields(object, more)
}

///|
/// The design's text as a package has it: what imports and meshes hold is in `files`, by name.
/// What the text holds itself counts before a file it names.
fn Design::parted(
  self : Design,
  text : String,
  files : Map[String, Bytes],
) -> String raise DesignError {
  if !text.contains("\"import\"") &&
    !text.contains("\"mesh_import\"") &&
    !text.contains("\"point_clouds\"") {
    return text
  }
  guard parse(text) is Object({ "features": Array(features), .. } as root) else {
    return text
  }
  let edits = self.with_text(text).edits()
  let keep = (bytes : Bytes, extension : String) => {
    if bytes.length() > MAX_STEP {
      raise Invalid("an import is too large to be saved in a package")
    }
    let name = part_file(bytes, extension)
    files[name] = bytes
    Json::string(name)
  }
  for i, f in features {
    let path : Array[@inputs.Step] = [Key("features"), At(i)]
    match f {
      Object({ "type": "import", .. } as f) => {
        let fields = []
        let step = text_at(f, "step")
        if step != "" || !(f.get(STEP_FILE) is Some(String(_))) {
          fields.push(("step", Json::string("")))
          fields.push((STEP_FILE, keep(@utf8.encode(step), "step")))
        }
        if f.get("records") is Some(Object(_) as records) {
          fields.push(("records", Json::null()))
          fields.push(
            (RECORDS_FILE, keep(@utf8.encode(records.stringify()), "records")),
          )
        }
        edits.set_fields(path, fields)
      }
      Object({ "type": "mesh_import", "meshes": Array(meshes), .. }) =>
        for k, mesh in meshes {
          guard mesh is Object(mesh) && mesh_in(mesh) is Some(source) else {
            continue
          }
          if source.triangles.any(t => t.0 < 0 || t.1 < 0 || t.2 < 0) {
            raise Invalid(
              "damaged design: a triangle of a mesh has no such point",
            )
          }
          edits.set_fields([..path, Key("meshes"), At(k)], [
            ("positions", []),
            ("triangles", []),
            ("corner_normals", []),
            (MESH_FILE, keep(source.pack(), "mesh")),
          ])
        }
      _ => ()
    }
  }
  for i, cloud in clouds_in(root) {
    let packed = cloud_packed(cloud, files)
    if cloud is Object(had) && packed is Object(fields) {
      edits.set_fields([Key("point_clouds"), At(i)], [
        for name, value in fields if had.get(name) != Some(value) => (name, value)
      ])
    }
  }
  if edits.changes.is_empty() {
    text
  } else {
    spliced(text, edits.changes)
  }
}
