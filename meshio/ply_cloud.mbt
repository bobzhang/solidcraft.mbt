// Ported from SolidCraft's `crates/io/src/ply_complex.rs`, with the types it
// fills from `crates/doc/src/point_cloud_complex.rs`.

///|
/// Most segments or triangles in one cloud.
const MAX_CELLS : Int32 = 20_000_000

///|
/// Most named numbers per point, segment and triangle together.
const MAX_COLUMNS : Int32 = 64

///|
/// Most named values of one label.
const MAX_NAMES : Int32 = 256

///|
/// The elements a column of numbers is on.
#derive(Eq, Debug)
pub(all) enum On {
  Point
  Segment
  Triangle
}

///|
fn On::name(self : On) -> String {
  match self {
    Point => "point"
    Segment => "segment"
    Triangle => "triangle"
  }
}

///|
/// One named number on every element of a kind.
#derive(Eq, Debug)
pub(all) struct Column {
  name : String
  on : On
  /// Whole numbers (labels, counts): coloured by a palette rather than a ramp.
  integer : Bool
  values : Array[Float]
}

///|
/// The names of a label's values.
#derive(Eq, Debug)
pub(all) struct Names {
  property : String
  values : Array[(Int32, String)]
}

///|
/// The complex a cloud's points span: segments and triangles over them, and
/// named numbers on all three.
#derive(Eq, Debug)
pub(all) struct Complex {
  /// Point indices, two per segment.
  segments : Array[UInt32]
  /// Point indices, three per triangle, counter-clockwise seen from its front.
  triangles : Array[UInt32]
  columns : Array[Column]
  names : Array[Names]
}

///|
/// What a PLY file holds, positions in the file's units.
#derive(Eq, Debug)
pub(all) struct PlyCloud {
  positions : Array[@values.Vec3]
  colors : Array[(Byte, Byte, Byte)]?
  complex : Complex
  /// Vertices in the file.
  vertices : UInt64
  /// Faces whose indices could not be read.
  bad_faces : Int32
  /// Edges and faces in the file, left out because its vertices were thinned.
  cells_left_out : UInt64
}

///|
/// `property: 0 name, 1 another name, -1 none`, or `None` for any other text.
pub fn Names::parse(text : StringView) -> Names? {
  guard text.split_once(":") is Some((property, rest)) else { return None }
  let property = trim_end(trim_start(property))
  if property.is_empty() || words(property).length() != 1 {
    return None
  }
  let values = []
  for entry in rest.split(",") {
    guard trim_end(trim_start(entry)).split_once(" ") is Some((value, name)) else {
      return None
    }
    let name = trim_end(trim_start(name))
    guard !name.is_empty() &&
      parse_integer(value) is Some(value) &&
      value >= -0x8000_0000L &&
      value <= 0x7FFF_FFFFL else {
      return None
    }
    values.push((value.to_int(), name.to_owned()))
  }
  if values.length() <= MAX_NAMES {
    Some({ property: property.to_owned(), values, })
  } else {
    None
  }
}

///|
/// The name of a value.
pub fn Names::name(self : Names, value : Int32) -> String? {
  for entry in self.values {
    if entry.0 == value {
      return Some(entry.1)
    }
  }
  None
}

///|
pub fn Complex::segment_count(self : Complex) -> Int32 {
  self.segments.length() / 2
}

///|
pub fn Complex::triangle_count(self : Complex) -> Int32 {
  self.triangles.length() / 3
}

///|
/// The column named `name` on elements of kind `on`: a name may be on several
/// kinds.
pub fn Complex::column(self : Complex, name : String, on : On) -> Column? {
  for c in self.columns {
    if c.name == name && c.on == on {
      return Some(c)
    }
  }
  None
}

///|
/// Whether the values named `name` are whole numbers wherever they are.
pub fn Complex::integer(self : Complex, name : String) -> Bool {
  let named = self.columns.filter(c => c.name == name)
  !named.is_empty() && named.all(c => c.integer)
}

///|
/// The names of `property`'s values, when it is a label.
pub fn Complex::names(self : Complex, property : String) -> Names? {
  for n in self.names {
    if n.property == property {
      return if self.integer(property) { Some(n) } else { None }
    }
  }
  None
}

///|
/// How many elements of a kind there are, the cloud having `points` points.
pub fn Complex::count(self : Complex, on : On, points : Int32) -> Int32 {
  match on {
    Point => points
    Segment => self.segment_count()
    Triangle => self.triangle_count()
  }
}

///|
/// Every index names a point, and every column has one number per element.
pub fn Complex::check(self : Complex, points : Int32) -> Unit raise IoError {
  fn bad(what : String) -> Unit raise IoError {
    raise Invalid("point cloud complex: \{what}")
  }

  if self.segments.length() % 2 != 0 || self.triangles.length() % 3 != 0 {
    bad("segments are not pairs or triangles not triples")
  }
  if self.segment_count() > MAX_CELLS ||
    self.triangle_count() > MAX_CELLS ||
    self.columns.length() > MAX_COLUMNS {
    bad("too many segments, triangles or properties")
  }
  let missing = (i : UInt32) => i.to_int64() >= points.to_int64()
  if self.segments.any(missing) || self.triangles.any(missing) {
    bad("an index names a missing point")
  }
  for c in self.columns {
    if c.values.length() != self.count(c.on, points) {
      bad("property `\{c.name}` does not have one number per \{c.on.name()}")
    }
  }
  if self.names.length() > MAX_COLUMNS ||
    self.names.any(n => n.values.is_empty() || n.values.length() > MAX_NAMES) {
    bad("too many named values")
  }
}

///|
/// What an element's rows give to a cloud.
priv enum Role {
  Vertices(xyz~ : (Int32, Int32, Int32), rgb~ : (Int32, Int32, Int32)?)
  Edges(Int32, Int32)
  Faces(Int32)
  Nothing
}

///|
/// The role of `element`, and the kind of element its other properties are on.
fn role_of(element : Element, whole : Bool) -> (Role, On?) raise IoError {
  match element.name {
    "vertex" => {
      guard element.xyz() is Some(xyz) else {
        bad_ply("the vertices have no `x`, `y` and `z`")
      }
      let red = element.find(["red", "r", "diffuse_red"])
      let green = element.find(["green", "g", "diffuse_green"])
      let blue = element.find(["blue", "b", "diffuse_blue"])
      let rgb = match (red, green, blue) {
        (Some(r), Some(g), Some(b)) => Some((r, g, b))
        _ => None
      }
      (Vertices(xyz~, rgb~), Some(Point))
    }
    "edge" if whole => {
      guard element.find(["vertex1"]) is Some(a) &&
        element.find(["vertex2"]) is Some(b) else {
        bad_ply("the edges have no `vertex1` and `vertex2`")
      }
      (Edges(a, b), Some(Segment))
    }
    "face" if whole =>
      match element.face_list() {
        Some(list) => (Faces(list), Some(Triangle))
        None => (Nothing, None)
      }
    _ => (Nothing, None)
  }
}

///|
/// Whether the property at `i` is a position, a colour or an end, which gets no
/// column.
fn Role::takes(self : Role, i : Int32) -> Bool {
  let among = (t : (Int32, Int32, Int32)) => i == t.0 || i == t.1 || i == t.2
  match self {
    Vertices(xyz~, rgb~) => among(xyz) || (rgb is Some(rgb) && among(rgb))
    Edges(a, b) => i == a || i == b
    Faces(_) | Nothing => false
  }
}

///|
/// Read a PLY file with everything a point cloud can hold: every vertex with the
/// edges and faces (a face as a fan) when the vertices fit in `max_points`, else
/// every so many vertices alone, since thinning would cut the rest. Every other
/// scalar property becomes a column named as in the file, whole-numbered when its
/// type is an integer. A comment `property: 0 name, 1 name` names the values of a
/// whole-numbered property.
pub fn read_ply_cloud(
  bytes : BytesView,
  max_points : Int32,
) -> PlyCloud raise IoError {
  let header = ply_header(bytes)
  guard header.element("vertex") is Some(vertex) else {
    bad_ply("no `vertex` element")
  }
  let most = if max_points < 1 { 1UL } else { max_points.to_uint64() }
  let whole = vertex.count <= most
  let stride = if whole {
    1UL
  } else {
    vertex.count / most + (if vertex.count % most == 0 { 0 } else { 1 })
  }
  let rows = Rows::new(header, bytes)
  let positions = []
  let mut colors = None
  let mut bad_faces = 0
  let mut cells_left_out = 0UL
  let columns : Array[Column] = []
  let segments = []
  let triangles = []
  let row = Array::make(MAX_PLY_PROPERTIES, 0.0)
  let list = []
  for e in header.elements {
    if e.count > rows.bytes.length().to_uint64() {
      too_short(e)
    }
    if !whole && e.name is ("edge" | "face") {
      cells_left_out += e.count
    }
    let (role, on) = role_of(e, whole)
    // The columns this element's other scalar properties fill, by property.
    let slots : Array[(Int32, Array[Float])] = []
    if on is Some(on) {
      for i, p in e.properties {
        if p.kind is Scalar(scalar) && !role.takes(i) {
          let values = []
          slots.push((i, values))
          columns.push({
            name: p.name,
            on,
            integer: scalar.is_integer(),
            values,
          })
        }
      }
    }
    if columns.length() > MAX_COLUMNS {
      bad_ply("more than \{MAX_COLUMNS} properties")
    }
    let paint = if role is Vertices(rgb=Some(_), ..) {
      let paint = []
      colors = Some(paint)
      paint
    } else {
      []
    }
    for r in 0..<e.count.to_int() {
      list.clear()
      for i, p in e.properties {
        match p.kind {
          Scalar(scalar) => row[i] = rows.value(scalar)
          List(count, item) => {
            let n = rows.count(count)
            if role is Faces(at) && at == i {
              for _ in 0..<n {
                list.push(rows.value(item))
              }
            } else {
              rows.skip(item, n)
            }
          }
        }
      }
      // How many elements this row stands for: a vertex kept, a segment, a fan's
      // triangles.
      let copies = match role {
        Vertices(xyz=(x, y, z), rgb~) => {
          if r.to_uint64() % stride != 0 {
            continue
          }
          positions.push(@values.vec3(row[x], row[y], row[z]))
          if rgb is Some((r, g, b)) {
            let channel = (i : Int32) => {
              match e.properties[i].kind {
                Scalar(scalar) => scalar.channel(row[i])
                List(_) => 0
              }
            }
            paint.push((channel(r), channel(g), channel(b)))
          }
          1
        }
        Edges(a, b) => {
          guard vertex_index(row[a], vertex.count) is Some(a) &&
            vertex_index(row[b], vertex.count) is Some(b) else {
            bad_ply("an edge names a missing vertex")
          }
          segments.push(a)
          segments.push(b)
          1
        }
        Faces(_) =>
          match face_polygon(list, vertex.count) {
            Some(p) => {
              for k in 1..<(p.length() - 1) {
                triangles.push(p[0])
                triangles.push(p[k])
                triangles.push(p[k + 1])
              }
              p.length() - 2
            }
            None => {
              bad_faces += 1
              0
            }
          }
        Nothing => 0
      }
      for slot in slots {
        let v = Float::from_double(row[slot.0])
        for _ in 0..<copies {
          slot.1.push(v)
        }
      }
      if segments.length() / 2 > MAX_CELLS || triangles.length() / 3 > MAX_CELLS {
        bad_ply("more than \{MAX_CELLS} edges or triangles")
      }
    }
  }
  let complex : Complex = { segments, triangles, columns, names: [], }
  // Names only for whole-numbered properties the file has, the first comment for
  // each.
  for comment in header.comments {
    if Names::parse(comment) is Some(n) &&
      complex.integer(n.property) &&
      !complex.names.any(m => m.property == n.property) &&
      complex.names.length() < MAX_COLUMNS {
      complex.names.push(n)
    }
  }
  {
    positions,
    colors,
    complex,
    vertices: vertex.count,
    bad_faces,
    cells_left_out,
  }
}
