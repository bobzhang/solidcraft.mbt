// Mesh files as a design takes them in. Ported from `mesh_import_feature_in` of
// `crates/io/src/lib.rs`, the readers in `crates/io/src/formats` and `mesh_units` of
// `crates/engine/src/cmd/file.rs`.
//
// Refused: glTF and OpenUSD files.

///|
/// The largest mesh file.
pub const MAX_FILE : Int32 = 256 << 20

///|
/// The units an STL, OBJ or PLY file may be in, with their millimetres.
pub let units : ReadOnlyArray[(String, Double)] = [
  ("mm", 1.0),
  ("cm", 10.0),
  ("m", 1000.0),
  ("in", 25.4),
  ("ft", 304.8),
]

///|
/// The meshes of a file.
pub struct Read {
  /// What the file is called, without its folders.
  file : String
  /// The only mesh's name, else the file's without its extension.
  name : String
  meshes : Array[Source]
  said : Array[String]
}

///|
/// The end of a file's name, without its folders.
fn last_part(path : String) -> String {
  let path = path.replace_all(old="\\", new="/")
  match path.rev_find("/") {
    Some(at) => path[at + 1:].to_owned()
    None => path
  }
}

///|
/// A file's name without its folders and its extension.
pub fn stem(path : String) -> String {
  let file = last_part(path)
  let name = match file.rev_find(".") {
    Some(at) if at > 0 => file[:at].to_owned()
    _ => file
  }
  if name.trim() == "" {
    "Mesh"
  } else {
    name
  }
}

///|
/// The lower-case extension of a file's name.
fn extension(path : String) -> String {
  let file = last_part(path)
  match file.rev_find(".") {
    Some(at) if at > 0 => file[at + 1:].to_owned().to_lower()
    _ => ""
  }
}

///|
/// The meshes of an STL, OBJ, PLY or 3MF file. `unit` is one of `units`, for the first three; a 3MF
/// file says its own. `crease` smooths the shading over sides that turn by no more than so many
/// degrees; 0 leaves out what shading the file has.
pub fn read(
  bytes : BytesView,
  path : String,
  unit? : String,
  crease? : Double,
) -> Read raise Refused {
  let ending = extension(path)
  match ending {
    "stl" | "obj" | "ply" | "3mf" => ()
    "glb" | "gltf" | "usd" | "usda" | "usdc" | "usdz" =>
      refuse(
        "this version can't read .\{ending} files yet: save the mesh as STL, OBJ, PLY or 3MF",
      )
    _ =>
      refuse(
        "only 3MF, STL, OBJ and PLY files (.3mf, .stl, .obj, .ply) can be inserted as meshes",
      )
  }
  if crease is Some(angle) && !(angle >= 0 && angle <= 180) {
    refuse("crease_angle_degrees must be between 0 and 180 degrees")
  }
  if bytes.length() > MAX_FILE {
    refuse(
      "the file is too large (\{bytes.length()} bytes; the limit is \{MAX_FILE} bytes)",
    )
  }
  let (unit, scale) = match unit {
    None => ("mm", 1.0)
    Some(name) => {
      guard units.iter().find_first(u => u.0 == name.to_lower()) is Some(unit) else {
        let names = units.iter().map(u => u.0).join(", ")
        refuse("`units` must be one of \{names} (not `\{name}`)")
      }
      if ending == "3mf" {
        refuse(
          "`units` applies to STL, OBJ and PLY files only: a 3MF, glTF or OpenUSD file states its own",
        )
      }
      unit
    }
  }
  let name = stem(path)
  let said = []
  let meshes = match ending {
    "stl" => [read_stl(bytes, name)]
    _ => {
      let (objects, notes) = read_objects(bytes, ending, name) catch {
        e => refuse(e.to_string())
      }
      said.append(notes)
      objects.map(of_object)
    }
  }
  if meshes.is_empty() {
    refuse("the file has no meshes")
  }
  let count = meshes
    .iter()
    .fold(init=0L, (sum, m) => sum + m.triangles.length().to_int64())
  if count > MAX_TRIANGLES.to_int64() {
    refuse("mesh with \{count} triangles (limit \{MAX_TRIANGLES})")
  }
  let meshes = meshes.map(m => {
    let m = m.scaled(scale, unit)
    let m = if ending == "stl" { m.shared() } else { m }
    match crease {
      None => m
      Some(angle) => m.creased(angle)
    }
  })
  // What a design can't hold is refused here, and not when its steps are done.
  for m in meshes {
    ignore(m.body())
  }
  let name = match meshes {
    [only] if only.name.trim() != "" => only.name
    _ => name
  }
  { file: last_part(path), name, meshes, said, }
}

///|
/// The objects of an OBJ, PLY or 3MF file, and what is to be said of them.
fn read_objects(
  bytes : BytesView,
  ending : String,
  name : String,
) -> (Array[@meshio.MeshObject], Array[String]) raise @meshio.IoError {
  match ending {
    "obj" => @meshio.read_obj(bytes, name)
    "ply" => @meshio.read_ply_mesh(bytes, name)
    _ => @meshio.read_3mf(bytes, max_triangles=MAX_TRIANGLES)
  }
}

///|
/// An STL file's triangles, each with corners of its own.
fn read_stl(bytes : BytesView, name : String) -> Source raise Refused {
  let facets = @meshio.read_stl(bytes) catch { e => refuse(e.to_string()) }
  if facets.is_empty() {
    refuse("STL has no triangles")
  }
  if facets.length() > MAX_TRIANGLES {
    refuse("mesh with \{facets.length()} triangles (limit \{MAX_TRIANGLES})")
  }
  let points = Array(capacity=facets.length() * 3)
  let corner = (p : (Float, Float, Float)) => {
    points.push(@values.vec3(p.0.to_double(), p.1.to_double(), p.2.to_double()))
  }
  for t in facets {
    corner(t.0)
    corner(t.1)
    corner(t.2)
  }
  Source::new(
    name,
    points,
    Array::makei(facets.length(), i => (3 * i, 3 * i + 1, 3 * i + 2)),
  )
}

///|
/// The mesh with each point once, where every triangle had its own.
fn Source::shared(self : Source) -> Source raise Refused {
  self.welded() catch {
    Refused(why) => refuse("mesh `\{self.name}`: \{why}")
  }
}

///|
fn of_object(o : @meshio.MeshObject) -> Source {
  let at = (i : UInt32) => i.reinterpret_as_int()
  Source::new(
    o.name,
    o.positions,
    o.triangles.map(t => (at(t.0), at(t.1), at(t.2))),
    shades=o.corner_normals,
    diagonals=o.fan_diagonals.map(d => (at(d.0), at(d.1))),
    color?=o.color,
  )
}

///|
/// The mesh in millimetres, of which the file's unit has `scale`.
fn Source::scaled(
  self : Source,
  scale : Double,
  unit : String,
) -> Source raise Refused {
  if scale == 1 {
    return self
  }
  // How far the mesh reaches, in the file's own numbers.
  let mut reach = 0.0
  for p in self.points {
    if !p.is_finite() {
      refuse("mesh `\{self.name}` has a coordinate that is not a finite number")
    }
    reach = Double::max(
      reach,
      Double::max(p.x.abs(), Double::max(p.y.abs(), p.z.abs())),
    )
  }
  if reach * scale > MAX_COORD {
    let fits = units.iter().filter(u => reach * u.1 <= MAX_COORD).map(u => u.0)
    let fits = fits.join(", ")
    let way = if fits == "" {
      "no unit brings it within the limit; move it nearer the origin in the file"
    } else {
      "units that fit: \{fits}"
    }
    refuse(
      "mesh `\{self.name}` reaches \{reach} from the origin, which at \{unit} is \{past(reach * scale)}, past the limit of 1000000000 mm; \{way}",
    )
  }
  { ..self, points: self.points.map(p => p.scale(scale)), }
}

///|
/// A length beyond the limit, with the fewest decimals that show it to be so.
fn past(reach : Double) -> String {
  if !@values.is_finite(reach) {
    return "beyond any number"
  }
  for decimals in 0..<10 {
    let text = @dxf.fixed(reach, decimals)
    let shown = @string.parse_double(text) catch { _ => break }
    if shown > MAX_COORD {
      return "\{text} mm"
    }
  }
  "\{reach} mm"
}

///|
/// The mesh shaded over sides that turn by no more than `degrees`; flat for 0.
fn Source::creased(self : Source, degrees : Double) -> Source raise Refused {
  if degrees == 0 {
    return { ..self, shades: [], }
  }
  let shades = self
    .display()
    .crease_corner_normals(degrees * (3.141592653589793 / 180)) catch {
      e => refuse(e.to_string())
    }
  { ..self, shades, }
}

///|
fn Source::display(self : Source) -> @mesh.Mesh {
  @mesh.Mesh::new(
    positions=self.points,
    triangles=self.triangles.map(t => {
      (
        t.0.reinterpret_as_uint(),
        t.1.reinterpret_as_uint(),
        t.2.reinterpret_as_uint(),
      )
    }),
  )
}
