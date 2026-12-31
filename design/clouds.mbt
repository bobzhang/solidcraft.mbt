// The point clouds a design keeps: `write_container`, `encode_cloud`, `encode_complex` and
// `next_item_id` of `crates/io/src/design.rs` and `crates/doc/src/document.rs`. They are JSON here,
// as the design has them. The numbers are files of the package, named by `points_blob` and
// `complex_blob`; a plain design from before packages has them in its text, in base64.

///|
/// The fields of a cloud that name a file: its points and colours, and what joins its points and
/// their other numbers.
const POINTS_FILE = "points_blob"

///|
const COMPLEX_FILE = "complex_blob"

///|
/// The point clouds, each as it is stored.
pub fn Design::point_clouds(self : Design) -> Array[Json] raise DesignError {
  clouds_in(self.root())
}

///|
fn clouds_in(root : Map[String, Json]) -> Array[Json] raise DesignError {
  match root.get("point_clouds") {
    None | Some(Null) => []
    Some(Array(list)) => list
    Some(_) => raise Invalid("damaged design: `point_clouds` is not a list")
  }
}

///|
/// Give the design other point clouds in place of all it has. `files` are the numbers they name;
/// the design keeps them, and saves those a cloud names then. A plain design with any is saved as a
/// package.
pub fn Design::set_point_clouds(
  self : Design,
  clouds : Array[Json],
  files~ : Array[(String, Bytes)] = [],
) -> Unit raise DesignError {
  // What can't be read isn't replaced: it would be lost.
  let _ = self.point_clouds()
  for file in files {
    if file.1.length() > MAX_DESIGN {
      raise Invalid("the point cloud is too large to be kept in a design")
    }
  }
  self.set_items("point_clouds", clouds)
  self.keep_files(files)
}

///|
/// Give the design another list of things that have ids, such as its point clouds.
fn Design::set_items(
  self : Design,
  name : String,
  items : Array[Json],
) -> Unit raise DesignError {
  self.settle()
  let edits = self.edits()
  if !(items.is_empty() && edits.places.field(edits.places.root(), name) is None) {
    edits.set_field([], name, Json::array(items.copy()))
    self.become(self.with_edits(edits))
  }
}

///|
/// Take a new id and say that it is taken once `add` has added what has it.
fn Design::with_new_id(
  self : Design,
  item : Map[String, Json],
  add : (Json) -> Unit raise DesignError,
) -> UInt64 raise DesignError {
  let id = self.next_item_id()
  // The next id has to be one that a file can hold too.
  if id >= 9007199254740991 {
    raise Invalid("the design has no ids left")
  }
  let made : Map[String, Json] = Map([("id", id_json(id))])
  for key, value in item {
    if key != "id" {
      made[key] = value
    }
  }
  add(Json::object(made))
  let edits = self.edits()
  edits.set_field([], "next_id", id_json(id + 1))
  self.become(self.with_edits(edits))
  id
}

///|
/// Add a point cloud after all others, and give it a new id. `cloud` is one without an id, and
/// `files` are the numbers it names.
pub fn Design::add_point_cloud(
  self : Design,
  cloud : Map[String, Json],
  files : Array[(String, Bytes)],
) -> UInt64 raise DesignError {
  let clouds = self.point_clouds()
  self.with_new_id(cloud, made => {
    self.set_point_clouds([..clouds, made], files~)
  })
}

///|
/// The id that the next thing added to the design gets.
pub fn Design::next_item_id(self : Design) -> UInt64 raise DesignError {
  let mut next = self.history().next_id
  let root = self.root()
  for
    list in [
      "canvases", "point_clouds", "notes", "bend_notes", "welds", "cable_routes",
      "browser_groups",
    ] {
    for item in items_at(root, list) {
      if item is Object(item) && whole(item.get("id")) is Some(id) && id >= next {
        next = id + 1
      }
    }
  }
  next
}

///|
/// The file of a cloud's points: `points` are x, y and z of each in single precision, `colors`
/// three bytes for each or none.
pub fn cloud_points(points : BytesView, colors : BytesView) -> Bytes {
  let out = Buffer(capacity=24 + points.length() + colors.length())
  out.write_bytesview(b"SCPNTS01")
  out.write_uint64_le((points.length() / 12).to_uint64())
  out.write_uint64_le(if colors.is_empty() { 0 } else { 1 })
  out.write_bytesview(points)
  out.write_bytesview(colors)
  out.to_bytes()
}

///|
/// The file of what joins a cloud's points: the ends of its segments, the corners of its triangles
/// and the numbers of each property, four bytes each. `None` when it would hold nothing.
pub fn cloud_complex(
  segments : BytesView,
  triangles : BytesView,
  columns : ArrayView[BytesView],
) -> Bytes? {
  if segments.is_empty() &&
    triangles.is_empty() &&
    columns.iter().all(c => c.is_empty()) {
    return None
  }
  let mut size = 32 + segments.length() + triangles.length()
  for c in columns {
    size += 8 + c.length()
  }
  let out = Buffer(capacity=size)
  out.write_bytesview(b"SCCPLX01")
  let count = (n : Int32) => out.write_uint64_le(n.to_uint64())
  count(segments.length() / 4)
  count(triangles.length() / 4)
  count(columns.length())
  for c in columns {
    count(c.length() / 4)
  }
  out.write_bytesview(segments)
  out.write_bytesview(triangles)
  for c in columns {
    out.write_bytesview(c)
  }
  Some(out.to_bytes())
}

///|
/// The files that point clouds name.
fn cloud_files(clouds : ArrayView[Json]) -> Set[String] {
  let out = Set([])
  for cloud in clouds {
    guard cloud is Object(cloud) else { continue }
    for key in [POINTS_FILE, COMPLEX_FILE] {
      if cloud.get(key) is Some(String(name)) {
        out.insert(name)
      }
    }
  }
  out
}

///|
/// The bytes of a field in base64: none where there is no such field.
fn bytes_at(
  fields : Map[String, Json],
  name : String,
  whole~ : Int32,
) -> Bytes raise DesignError {
  let text = match fields.get(name) {
    None | Some(Null) => return b""
    Some(String(text)) => text
    Some(_) => raise Invalid("damaged design: `\{name}` of a point cloud")
  }
  let bytes = @base64.decode(text) catch {
    _ =>
      raise Invalid("damaged design: `\{name}` of a point cloud is not base64")
  }
  if bytes.length() % whole != 0 {
    raise Invalid("damaged design: `\{name}` of a point cloud is not whole")
  }
  bytes
}

///|
/// A cloud as a package has it: with the names of files for its numbers, which go into `files`. One
/// that names its points already is returned as it is.
pub fn cloud_packed(
  cloud : Json,
  files : Map[String, Bytes],
) -> Json raise DesignError {
  guard cloud is Object(fields) else { return cloud }
  if fields.get(POINTS_FILE) is Some(String(_)) {
    return cloud
  }
  let points = bytes_at(fields, "points", whole=12)
  let colors = bytes_at(fields, "colors", whole=3)
  let out = fields.copy()
  let keep = (bytes : Bytes, extension : String) => {
    let name = part_file(bytes, extension)
    files[name] = bytes
    Json::string(name)
  }
  out["points"] = ""
  out["colors"] = ""
  out[POINTS_FILE] = keep(cloud_points(points, colors), "points")
  if fields.get("complex") is Some(Object(complex)) {
    let segments = bytes_at(complex, "segments", whole=4)
    let triangles = bytes_at(complex, "triangles", whole=4)
    let shape = complex.copy()
    let numbers = []
    if complex.get("columns") is Some(Array(columns)) {
      shape["columns"] = Json::array(
        columns.map(c => {
          guard c is Object(c) else {
            raise Invalid("damaged design: a property of a point cloud")
          }
          numbers.push(bytes_at(c, "values", whole=4))
          let c = c.copy()
          c["values"] = ""
          Json::object(c)
        }),
      )
    }
    if cloud_complex(segments, triangles, numbers.map(n => n[:])) is Some(file) {
      for key in ["segments", "triangles"] {
        if shape.contains(key) {
          shape[key] = ""
        }
      }
      out["complex"] = Json::object(shape)
      out[COMPLEX_FILE] = keep(file, "complex")
    }
  }
  Json::object(out)
}
