// The pictures a design has on planes, its canvases and decals: `crates/doc/src/canvas.rs`, and how
// `crates/io/src/design.rs` keeps them. They are JSON here, as the design has them. The picture is a
// file of the package, named by `image_blob`; a plain design from before packages has it in `data`,
// in base64.

///|
/// The largest picture of a canvas.
const MAX_CANVAS : Int32 = 16 << 20

///|
/// The canvases, each as it is stored.
pub fn Design::canvases(self : Design) -> Array[Json] raise DesignError {
  canvases_in(self.root())
}

///|
fn canvases_in(root : Map[String, Json]) -> Array[Json] raise DesignError {
  match root.get("canvases") {
    None | Some(Null) => []
    Some(Array(list)) => list
    Some(_) => raise Invalid("damaged design: `canvases` is not a list")
  }
}

///|
/// The file of the canvas's picture. `None` when the design hasn't got it.
pub fn Design::canvas_picture(
  self : Design,
  canvas : Json,
) -> Bytes? raise DesignError {
  match canvas {
    Object({ "image_blob": String(name), .. }) =>
      self.blob(name, limit=MAX_CANVAS)
    Object({ "data": String(text), .. }) if text != "" => picture_in(text)
    _ => None
  }
}

///|
fn picture_in(text : String) -> Bytes? {
  Some(@base64.decode(text, ignore_whitespace=true)) catch {
    _ => None
  }
}

///|
/// What a canvas names a picture by: its digits, and `format` is `png` or `jpeg`.
pub fn canvas_file(picture : BytesView, format : String) -> String {
  "blobs/\{sha256(picture)}.\{format}"
}

///|
/// Give the design other canvases in place of all it has. `files` are the pictures they name; the
/// design keeps them, and saves those a canvas names then. A plain design with any is saved as a
/// package.
pub fn Design::set_canvases(
  self : Design,
  canvases : Array[Json],
  files~ : Array[(String, Bytes)] = [],
) -> Unit raise DesignError {
  // What can't be read isn't replaced: it would be lost.
  let _ = self.canvases()
  for file in files {
    if file.1.length() > MAX_CANVAS {
      raise Invalid("the picture is too large")
    }
  }
  // A package has no pictures as text.
  let own : Map[String, Bytes] = Map([])
  let canvases = if self.archive is Some(_) {
    canvases.map(c => canvas_packed(c, own))
  } else {
    canvases
  }
  self.settle()
  let edits = self.edits()
  if !(canvases.is_empty() &&
    edits.places.field(edits.places.root(), "canvases") is None) {
    edits.set_field([], "canvases", Json::array(canvases.copy()))
    self.become(self.with_edits(edits))
  }
  for name, bytes in own {
    self.files[name] = bytes
  }
  for file in files {
    self.files[file.0] = file.1
  }
}

///|
/// Add a canvas with the file of its picture, and give it a new id, after all others. `canvas` is
/// one without an id and without `image_blob`; its `format` is that of the picture.
pub fn Design::add_canvas(
  self : Design,
  canvas : Map[String, Json],
  picture : Bytes,
) -> UInt64 raise DesignError {
  guard canvas.get("format") is Some(String("png" | "jpeg" as format)) else {
    raise Invalid("the picture must be a PNG or JPEG")
  }
  let canvases = self.canvases()
  let mut id = self.history().next_id
  for other in canvases {
    if other is Object(other) &&
      whole(other.get("id")) is Some(taken) &&
      taken >= id {
      id = taken + 1
    }
  }
  // The next id has to be one that a file can hold too.
  if id >= 9007199254740991 {
    raise Invalid("the design has no ids left")
  }
  let file = canvas_file(picture, format)
  let made = canvas.copy()
  made["id"] = id_json(id)
  made["data"] = ""
  made["image_blob"] = Json::string(file)
  self.set_canvases([..canvases, Json::object(made)], files=[(file, picture)])
  let edits = self.edits()
  edits.set_field([], "next_id", id_json(id + 1))
  self.become(self.with_edits(edits))
  id
}

///|
/// The files that canvases name.
fn canvas_files(canvases : ArrayView[Json]) -> Set[String] {
  let out = Set([])
  for canvas in canvases {
    if canvas is Object({ "image_blob": String(name), .. }) {
      out.insert(name)
    }
  }
  out
}

///|
/// A canvas as a package has it: with the name of its picture's file for the picture itself, which
/// goes into `files`. As in the original, one whose text can't be read has an empty picture, `data`
/// stays as an empty text for older releases, and a picture no package may have is refused.
fn canvas_packed(
  canvas : Json,
  files : Map[String, Bytes],
) -> Json raise DesignError {
  guard canvas is Object(fields) else { return canvas }
  let text = match fields.get("data") {
    Some(String(text)) => text
    _ => ""
  }
  if text == "" && fields.get("image_blob") is Some(String(_)) {
    return canvas
  }
  let picture = picture_in(text).unwrap_or(b"")
  guard fields.get("format") is Some(String("png" | "jpeg" as format)) &&
    picture.length() <= MAX_CANVAS else {
    let name = match fields.get("name") {
      Some(String(name)) => "`\{name}`"
      _ => "a canvas"
    }
    raise Invalid(
      "the picture of \{name} must be a PNG or JPEG of at most 16 MB to be saved in a package",
    )
  }
  let name = canvas_file(picture, format)
  files[name] = picture
  let out = fields.copy()
  out["data"] = ""
  out["image_blob"] = Json::string(name)
  Json::object(out)
}
