// The reading half of SolidCraft's `crates/io/src/threemf.rs`.
//
// Every build item becomes one mesh (components flattened with their transforms),
// converted to millimetres. Components and build items may name an object in
// another model part of the package (`p:path`, the 3MF Production extension,
// which slicers use for multi-part projects); those parts are read too. Only the
// root model's build counts, and a part that can't be read fails only the
// placements that need it. Bodies are named after their objects; a slicer project
// whose objects have no name in the model names them in its settings, and those
// names are used. Packages are untrusted: sizes, entry counts, model parts, mesh
// sizes and component nesting are capped.

///|
/// Largest 3MF file read, if not told otherwise.
pub const MAX_3MF_BYTES : Int32 = 536870912

///|
/// Largest uncompressed part read (zip bombs stop here), and all model parts
/// together.
pub const MAX_PART : Int32 = 1073741824

///|
const MAX_ENTRIES : Int32 = 10_000

///|
/// Most vertices or triangles in one file.
pub const MAX_ELEMENTS : Int32 = 20_000_000

///|
/// A placement can require an object definition, a component reference and a build
/// item: three times the most placements of a design (100,000). It bounds the
/// model records across all parts before flattening.
const MAX_MODEL_RECORDS : Int32 = 300_000

///|
const MAX_COMPONENT_DEPTH : Int32 = 16

///|
const MAX_XML_DEPTH : Int32 = 256

///|
/// Where Bambu Studio keeps a project's per-object settings, among them the
/// objects' names (its root model's objects have none): `<config><object
/// id="N"><metadata key="name" value="…"/>`, with `N` the root model object a
/// build item places. The `<part>` elements inside describe the object's volumes.
const SLICER_SETTINGS : String = "Metadata/model_settings.config"

///|
fn[T] bad_3mf(message : String) -> T raise IoError {
  raise Invalid("3MF: \{message}")
}

///|
/// The name a part is looked up by: `%XX` escapes decoded, no leading `/`, in
/// lower case (part names are URIs and compare case-insensitively).
fn part_key(name : StringView) -> String {
  let raw = @utf8.encode(name)
  let hex = (i : Int32) => {
    match raw.get(i) {
      Some(b'0'..<=b'9' as b) => Some(b.to_int() - 0x30)
      Some(b'a'..<=b'f' as b) => Some(b.to_int() - 0x61 + 10)
      Some(b'A'..<=b'F' as b) => Some(b.to_int() - 0x41 + 10)
      _ => None
    }
  }
  let out = []
  let mut i = 0
  while i < raw.length() {
    if raw[i] == b'%' && (hex(i + 1), hex(i + 2)) is (Some(high), Some(low)) {
      out.push((high * 16 + low).to_byte())
      i += 3
    } else {
      out.push(if raw[i] == b'\\' { b'/' } else { raw[i] })
      i += 1
    }
  }
  let key = @utf8.decode_lossy(Bytes::from_array(out))
  // `to_lower` changes ASCII letters only.
  key.trim_start(chars="/").to_owned().to_lower()
}

///|
/// An entry unpacked, or `None` when it expands to more than `limit` bytes (zip
/// bombs stop there).
fn read_entry(
  archive : @zip.Archive,
  entry : @zip.Entry,
  name : String,
  limit : Int32,
) -> Bytes? raise IoError {
  if entry.size > limit.to_uint64() {
    return None
  }
  Some(
    archive.read(entry, limit) catch {
      NotAZip(why) => raise Invalid("3MF \{name}: \{why}")
      e => raise Invalid("3MF \{name}: \{e.to_string()}")
    },
  )
}

///|
/// The part called `name`, or `None` when the package has none.
fn read_part(
  archive : @zip.Archive,
  name : String,
  limit : Int32,
) -> Bytes? raise IoError {
  let key = part_key(name)
  for entry in archive.entries {
    if part_key(entry.name) == key {
      guard read_entry(archive, entry, name, limit) is Some(bytes) else {
        bad_3mf("\{name} expands to more than \{describe_size(limit)}")
      }
      return Some(bytes)
    }
  }
  None
}

///|
/// Go through a tag's attributes by their names without prefix, passing over
/// what is broken: of attributes with one whole name the first counts.
fn each_attribute(
  tag : @xml.Tag,
  f : (BytesView, @xml.Attribute) -> Unit,
) -> Unit {
  let attributes = tag.attributes()
  while true {
    let next = attributes.next() catch { _ => continue }
    guard next is Some(attribute) else { break }
    f(attribute.local_name(), attribute)
  }
}

///|
/// A tag's attributes by their names without prefix; of two with one such name
/// the last counts. A value that breaks the rules is taken as written.
fn attrs(tag : @xml.Tag) -> Map[String, String] {
  let out = Map([])
  each_attribute(tag, (name, attribute) => {
    out[@utf8.decode_lossy(name)] = attribute.value() catch {
      _ => @utf8.decode_lossy(attribute.raw)
    }
  })
  out
}

///|
/// The value without white space around it.
fn trimmed(s : StringView) -> StringView {
  trim_end(trim_start(s))
}

///|
/// The finite number an attribute holds.
fn attribute_number(attribute : @xml.Attribute) -> Double? {
  let value = attribute.value() catch { _ => return None }
  match parse_double(trimmed(value)) {
    Some(v) if @values.is_finite(v) => Some(v)
    _ => None
  }
}

///|
/// The index an attribute holds.
fn attribute_index(attribute : @xml.Attribute) -> UInt32? {
  let raw = attribute.raw
  // Most are a few digits.
  if raw.length() is (1..<=9) {
    let mut value = 0U
    let mut plain = true
    for i in 0..<raw.length() {
      if raw[i] is (b'0'..<=b'9') {
        value = value * 10 + (raw[i].to_uint() - 0x30)
      } else {
        plain = false
        break
      }
    }
    if plain {
      return Some(value)
    }
  }
  let value = attribute.value() catch { _ => return None }
  parse_index(trimmed(value))
}

///|
fn vertex_of(tag : @xml.Tag) -> @values.Vec3? {
  let mut x = None
  let mut y = None
  let mut z = None
  each_attribute(tag, (name, attribute) => {
    match name {
      [.. b"x"] => x = attribute_number(attribute)
      [.. b"y"] => y = attribute_number(attribute)
      [.. b"z"] => z = attribute_number(attribute)
      _ => ()
    }
  })
  match (x, y, z) {
    (Some(x), Some(y), Some(z)) => Some(@values.vec3(x, y, z))
    _ => None
  }
}

///|
fn triangle_of(tag : @xml.Tag) -> @mesh.Triangle? {
  let mut a = None
  let mut b = None
  let mut c = None
  each_attribute(tag, (name, attribute) => {
    match name {
      [.. b"v1"] => a = attribute_index(attribute)
      [.. b"v2"] => b = attribute_index(attribute)
      [.. b"v3"] => c = attribute_index(attribute)
      _ => ()
    }
  })
  match (a, b, c) {
    (Some(a), Some(b), Some(c)) => Some((a, b, c))
    _ => None
  }
}

///|
/// The index in attribute `name`.
fn index_in(attributes : Map[String, String], name : String) -> UInt32? {
  match attributes.get(name) {
    Some(v) => parse_index(trimmed(v))
    None => None
  }
}

///|
/// The entry a `pindex` names, 0 when it is missing or no number. The original
/// reads it as a `u64`: one too big for any group stays so.
fn entry_index(text : String?) -> UInt32 {
  guard text is Some(text) else { return 0 }
  let digits = match trimmed(text) {
    ['+', .. rest] => rest
    all => all
  }
  if digits.is_empty() {
    return 0
  }
  let most = 0xFFFF_FFFF_FFFF_FFFFUL
  let mut value = 0UL
  for c in digits {
    guard c is ('0'..<='9') else { return 0 }
    let digit = (c.to_int() - '0'.to_int()).to_int64().reinterpret_as_uint64()
    if value > (most - digit) / 10 {
      return 0
    }
    value = value * 10 + digit
  }
  if value > 0xFFFF_FFFFUL {
    0xFFFF_FFFF
  } else {
    value.to_uint()
  }
}

///|
/// A row-vector affine transform, in the order of 3MF: the images of the axes,
/// then the translation.
priv struct Transform {
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
  t : @values.Vec3
}

///|
let identity : Transform = {
  x: @values.vec3_x,
  y: @values.vec3_y,
  z: @values.vec3_z,
  t: @values.vec3_zero,
}

///|
/// The transform an attribute gives, its translation in millimetres where the
/// model's unit is `unit`.
fn parse_transform(text : String?, unit : Double) -> Transform raise IoError {
  guard text is Some(text) else { return identity }
  let v = []
  for word in words(text) {
    guard parse_double(word) is Some(x) && x.abs() < 1.0e12 else {
      bad_3mf("bad transform `\{text}`")
    }
    v.push(x)
  }
  guard v is [a, b, c, d, e, f, g, h, i, x, y, z] else {
    bad_3mf("transform with \{v.length()} numbers")
  }
  {
    x: { x: a, y: b, z: c, },
    y: { x: d, y: e, z: f, },
    z: { x: g, y: h, z: i, },
    t: { x: x * unit, y: y * unit, z: z * unit, },
  }
}

///|
/// A direction through the transform.
fn Transform::turn(self : Transform, p : @values.Vec3) -> @values.Vec3 {
  {
    x: p.x * self.x.x + p.y * self.y.x + p.z * self.z.x,
    y: p.x * self.x.y + p.y * self.y.y + p.z * self.z.y,
    z: p.x * self.x.z + p.y * self.y.z + p.z * self.z.z,
  }
}

///|
/// A point through the transform.
fn Transform::apply(self : Transform, p : @values.Vec3) -> @values.Vec3 {
  {
    x: p.x * self.x.x + p.y * self.y.x + p.z * self.z.x + self.t.x,
    y: p.x * self.x.y + p.y * self.y.y + p.z * self.z.y + self.t.y,
    z: p.x * self.x.z + p.y * self.y.z + p.z * self.z.z + self.t.z,
  }
}

///|
/// This transform, then `next`.
fn Transform::then(self : Transform, next : Transform) -> Transform {
  {
    x: next.turn(self.x),
    y: next.turn(self.y),
    z: next.turn(self.z),
    t: next.apply(self.t),
  }
}

///|
/// Whether it turns a shape inside out.
fn Transform::mirrors(self : Transform) -> Bool {
  let { x, y, z, .. } = self
  x.x * (y.y * z.z - y.z * z.y) -
  x.y * (y.x * z.z - y.z * z.x) +
  x.z * (y.x * z.y - y.y * z.x) <
  0.0
}

///|
/// A component or build item: object `id` placed by `transform`, in the model
/// part called `path` or, without one, in the part that names it.
priv struct Placement {
  path : String?
  id : UInt32
  transform : Transform
  /// The part `path` names, in `Package::parts`; -1 without a path.
  mut part : Int32
}

///|
fn Placement::new(
  attributes : Map[String, String],
  unit : Double,
  what : String,
) -> Placement raise IoError {
  guard index_in(attributes, "objectid") is Some(id) else {
    bad_3mf("\{what} without objectid")
  }
  {
    path: attributes.get("path"),
    id,
    transform: parse_transform(attributes.get("transform"), unit),
    part: -1,
  }
}

///|
/// An object, its positions in millimetres.
priv struct ModelObject {
  name : String
  positions : Array[@values.Vec3]
  triangles : Array[@mesh.Triangle]
  components : Array[Placement]
  /// A base material group and the entry in it.
  material : (UInt32, UInt32)?
  /// The vertices its triangles use, once it has been placed.
  mut reach : Reach?
}

///|
/// The vertices an object's triangles use, in order, and the triangles by their
/// places among them.
priv struct Reach {
  positions : Array[@values.Vec3]
  triangles : Array[@mesh.Triangle]
}

///|
/// One model part. Positions and translations are in millimetres (converted with
/// the part's unit as it is read), so objects of parts in different units fit
/// together.
priv struct Model {
  objects : Map[UInt32, ModelObject]
  materials : Map[UInt32, Array[Color?]]
  build : Array[Placement]
  /// The slice stacks of the slice extension, which are not read: their `vertex`
  /// elements are 2D points of a layer, not the vertices of a mesh.
  mut slice_stacks : Int32
}

///|
/// A `displaycolor` (`#RRGGBB` or `#RRGGBBAA`, sRGB) as fractions; its alpha
/// isn't read.
fn parse_color(text : String) -> Color? {
  guard trimmed(text) is ['#', .. digits] else { return None }
  let values = []
  for c in digits {
    values.push(
      match c {
        '0'..<='9' => c.to_int() - 0x30
        'a'..<='f' => c.to_int() - 0x61 + 10
        'A'..<='F' => c.to_int() - 0x41 + 10
        _ => return None
      },
    )
  }
  guard values is ([r, s, g, h, b, c] | [r, s, g, h, b, c, _, _]) else {
    return None
  }
  let fraction = (high : Int32, low : Int32) => {
    Float::from_int(high * 16 + low) / (255.0 : Float)
  }
  Some((fraction(r, s), fraction(g, h), fraction(b, c)))
}

///|
/// A model's unit in millimetres.
fn unit_mm(unit : String) -> Double? {
  match unit {
    "micron" => Some(1.0e-3)
    "millimeter" => Some(1.0)
    "centimeter" => Some(10.0)
    "inch" => Some(25.4)
    "foot" => Some(304.8)
    "meter" => Some(1000.0)
    _ => None
  }
}

///|
/// Count an object definition, component or build item. These records take memory
/// even when they carry no triangles, so repeated ids count too.
fn count_record(records : Ref[Int32]) -> Unit raise IoError {
  records.val += 1
  if records.val > MAX_MODEL_RECORDS {
    bad_3mf(
      "too many object definitions, components or build items in model parts",
    )
  }
}

///|
/// Model part `xml`. Only the `root` model's build items are read: the spec has
/// readers ignore the build sections of the other parts (slicers leave them empty
/// or point them anywhere).
fn parse_model(
  xml : BytesView,
  root : Bool,
  records : Ref[Int32],
) -> Model raise IoError {
  let broken = (e : @xml.XmlError) => "3MF model XML: \{e.to_string()}"
  let reader = @xml.Reader::new(xml) catch { e => raise Invalid(broken(e)) }
  let model : Model = {
    objects: Map([]),
    materials: Map([]),
    build: [],
    slice_stacks: 0,
  }
  let mut unit = 1.0
  let mut current : (UInt32, ModelObject)? = None
  let mut material : Array[Color?]? = None
  let mut elements = 0
  let mut seen_model = false
  // Inside a slice stack, whose elements are not read.
  let mut in_slice_stack = false
  while true {
    let event = reader.next() catch { e => raise Invalid(broken(e)) }
    let (tag, empty) = match event {
      Start(tag) => (tag, false)
      Empty(tag) => (tag, true)
      End(name) => {
        match @xml.local_name(name) {
          [.. b"object"] => {
            if current is Some((id, object)) {
              model.objects[id] = object
            }
            current = None
          }
          [.. b"basematerials"] => material = None
          [.. b"slicestack"] => in_slice_stack = false
          _ => ()
        }
        continue
      }
      Eof => break
      _ => continue
    }
    if reader.depth() > MAX_XML_DEPTH {
      bad_3mf("XML nested too deeply")
    }
    elements += 1
    if elements > MAX_ELEMENTS * 2 {
      bad_3mf("model too large")
    }
    if in_slice_stack {
      continue
    }
    match tag.local_name() {
      [.. b"slicestack"] => {
        model.slice_stacks += 1
        in_slice_stack = !empty
      }
      [.. b"vertex"] => {
        guard current is Some((_, object)) else {
          bad_3mf("vertex outside an object")
        }
        if object.positions.length() >= MAX_ELEMENTS {
          bad_3mf("too many vertices")
        }
        guard vertex_of(tag) is Some(p) else {
          bad_3mf("vertex without x, y, z")
        }
        object.positions.push(p.scale(unit))
      }
      [.. b"triangle"] => {
        guard current is Some((_, object)) else {
          bad_3mf("triangle outside an object")
        }
        if object.triangles.length() >= MAX_ELEMENTS {
          bad_3mf("too many triangles")
        }
        guard triangle_of(tag) is Some(t) else {
          bad_3mf("triangle without v1, v2, v3")
        }
        object.triangles.push(t)
      }
      [.. b"model"] => {
        seen_model = true
        if attrs(tag).get("unit") is Some(name) {
          guard unit_mm(name) is Some(mm) else {
            bad_3mf("unknown unit `\{name}`")
          }
          unit = mm
        }
      }
      [.. b"basematerials"] => {
        guard index_in(attrs(tag), "id") is Some(id) else {
          bad_3mf("base materials without id")
        }
        let entries = []
        model.materials[id] = entries
        material = if empty { None } else { Some(entries) }
      }
      [.. b"base"] =>
        if material is Some(entries) {
          entries.push(
            match attrs(tag).get("displaycolor") {
              Some(color) => parse_color(color)
              None => None
            },
          )
        }
      [.. b"object"] => {
        count_record(records)
        let attributes = attrs(tag)
        guard index_in(attributes, "id") is Some(id) else {
          bad_3mf("object without id")
        }
        let object : ModelObject = {
          name: attributes.get("name").unwrap_or(""),
          positions: [],
          triangles: [],
          components: [],
          material: match index_in(attributes, "pid") {
            Some(group) => Some((group, entry_index(attributes.get("pindex"))))
            None => None
          },
          reach: None,
        }
        if empty {
          model.objects[id] = object
        } else {
          current = Some((id, object))
        }
      }
      [.. b"component"] => {
        count_record(records)
        guard current is Some((_, object)) else {
          bad_3mf("component outside an object")
        }
        // The spec allows `p:path` only in the root model's components; a reader
        // can still follow it from any part (loops and depth are checked when
        // placing).
        object.components.push(Placement::new(attrs(tag), unit, "component"))
      }
      [.. b"item"] if root => {
        count_record(records)
        model.build.push(Placement::new(attrs(tag), unit, "build item"))
      }
      _ => ()
    }
  }
  if !seen_model {
    bad_3mf("no <model> element")
  }
  model
}

///|
/// A model part that some object names.
priv struct Part3mf {
  key : String
  /// Its name as first written.
  path : String
  mut model : Model?
  /// Why it could not be read, if it is in the package and could not.
  mut failure : String?
}

///|
/// The model parts of a package: the root model first, then those that objects
/// name.
priv struct Package {
  parts : Array[Part3mf]
  by_key : Map[String, Int32]
  /// Most triangles or placements in all.
  budget : Int32
}

///|
/// Find the parts that `model` names, adding the ones not seen yet, to be read,
/// to `pending`. Objects go in the order of their ids, so the parts are read, and
/// reported, in the same order every time.
fn Package::queue_parts(
  self : Package,
  model : Model,
  pending : Array[Int32],
) -> Unit raise IoError {
  let ids = model.objects.keys().to_array()
  ids.sort()
  let find = (placement : Placement) => {
    guard placement.path is Some(path) else { return }
    let key = part_key(path)
    placement.part = match self.by_key.get(key) {
      Some(i) => i
      None => {
        // A package holds no more parts than it has entries.
        let i = self.parts.length()
        if i >= MAX_ENTRIES {
          bad_3mf("objects name more than \{MAX_ENTRIES} model parts")
        }
        self.parts.push({ key, path, model: None, failure: None, })
        self.by_key[key] = i
        pending.push(i)
        i
      }
    }
  }
  for id in ids {
    if model.objects.get(id) is Some(object) {
      for c in object.components {
        find(c)
      }
    }
  }
  for item in model.build {
    find(item)
  }
}

///|
/// An error reading model part `name`, saying which part it was.
fn in_part(name : String, e : IoError) -> String {
  let Invalid(message) = e
  let rest = match message.strip_prefix("3MF: ") {
    Some(rest) => rest
    None => message.strip_prefix("3MF ").unwrap_or(message)
  }
  "3MF model part `\{name}`: \{rest}"
}

///|
/// The object names in slicer settings `xml` (`SLICER_SETTINGS`), by object id.
/// Only an object's own `name` counts (the first, if there are several); its
/// parts' names and all other settings are left alone.
fn slicer_names(xml : BytesView) -> Map[UInt32, String] raise IoError {
  let broken = (e : @xml.XmlError) => e.to_string()
  let reader = @xml.Reader::new(xml) catch { e => raise Invalid(broken(e)) }
  let names = Map([])
  let mut elements = 0
  // Inside an object, and its id if it has a usable one.
  let mut in_object = false
  let mut object = None
  while true {
    match (reader.next() catch { e => raise Invalid(broken(e)) }) {
      Start(tag) | Empty(tag) as event => {
        let start = event is Start(_)
        // How deep the element is: the root at 1.
        let depth = if start { reader.depth() } else { reader.depth() + 1 }
        if reader.depth() > MAX_XML_DEPTH {
          raise Invalid("XML nested too deeply")
        }
        elements += 1
        if elements > MAX_ELEMENTS {
          raise Invalid("too many elements")
        }
        match tag.local_name() {
          [.. b"object"] if start && depth == 2 => {
            in_object = true
            object = index_in(attrs(tag), "id")
          }
          [.. b"metadata"] if in_object && depth == 3 =>
            if object is Some(id) && !names.contains(id) {
              let attributes = attrs(tag)
              if attributes.get("key") == Some("name") &&
                attributes.get("value") is Some(value) &&
                !trimmed(value).is_empty() {
                names[id] = trimmed(value).to_owned()
              }
            }
          _ => ()
        }
      }
      End(_) =>
        if reader.depth() < 2 {
          in_object = false
          object = None
        }
      Eof => break
      _ => ()
    }
  }
  names
}

///|
/// The mesh of a build item while its objects are placed.
priv struct Placed {
  positions : Array[@values.Vec3]
  triangles : Array[@mesh.Triangle]
  mut color : Color?
}

///|
/// The vertices the triangles of `self` use. One object can be placed by
/// thousands of build items and components, and each placement needs its own
/// transformed copy of the vertices. Copying only those the triangles reach keeps
/// that cost tied to the triangle budget; copying all of them would let an object
/// with many vertices and one triangle multiply into tens of gigabytes. `None` if
/// a triangle names a vertex that is not there.
fn ModelObject::reached(self : ModelObject) -> Reach? {
  if self.reach is Some(_) {
    return self.reach
  }
  let count = self.positions.length()
  // Each vertex's place among the used ones, after a first pass of marks.
  let places = FixedArray::make(count, -1)
  for t in self.triangles {
    for v in [t.0, t.1, t.2] {
      if v >= count.reinterpret_as_uint() {
        return None
      }
      places[v.reinterpret_as_int()] = 0
    }
  }
  // They keep their order, so a mesh whose triangles use all of its vertices is
  // numbered as it was in the file.
  let positions = []
  for i in 0..<count {
    if places[i] == 0 {
      places[i] = positions.length()
      positions.push(self.positions[i])
    }
  }
  let place = (v : UInt32) => {
    places[v.reinterpret_as_int()].reinterpret_as_uint()
  }
  let reach = if positions.length() == count {
    { positions: self.positions, triangles: self.triangles, }
  } else {
    {
      positions,
      triangles: self.triangles.map(t => (place(t.0), place(t.1), place(t.2))),
    }
  }
  self.reach = Some(reach)
  Some(reach)
}

///|
/// Append object `id` of model part `part` (and its components) placed by
/// `transform` to `out`. `stack` holds the objects being placed, and `total` what
/// all placements have used of the budget.
fn Package::place(
  self : Package,
  part : Int32,
  id : UInt32,
  transform : Transform,
  out : Placed,
  stack : Array[(Int32, UInt32)],
  total : Ref[Int32],
) -> Unit raise IoError {
  // Loops are found by part and object: parts number their objects on their own,
  // so object 1 of the root placing object 1 of another part is no loop.
  for placing in stack {
    if placing.0 == part && placing.1 == id {
      bad_3mf("components place each other in a loop")
    }
  }
  if stack.length() > MAX_COMPONENT_DEPTH {
    bad_3mf("components nested more than \{MAX_COMPONENT_DEPTH} deep")
  }
  let entry = self.parts[part]
  guard entry.model is Some(model) else {
    match entry.failure {
      Some(message) => raise Invalid(message)
      None => bad_3mf("no model part `\{entry.path}`")
    }
  }
  guard model.objects.get(id) is Some(object) else {
    if part == 0 {
      bad_3mf("missing object \{id}")
    } else {
      bad_3mf("missing object \{id} in model part `\{entry.path}`")
    }
  }
  // Every placement costs at least one unit of the budget, so objects that only
  // place other objects cannot fan out (hundreds of components per level, nested)
  // into endless visits.
  let count = object.triangles.length()
  total.val += if count > 0 { count } else { 1 }
  if total.val > self.budget {
    // Kept from growing past what a number holds.
    total.val = self.budget
    bad_3mf("too many triangles or placements after placing components")
  }
  if count > 0 {
    guard object.reached() is Some(reach) else {
      bad_3mf("object \{id}: triangle refers to a missing vertex")
    }
    let base = out.positions.length().reinterpret_as_uint()
    for p in reach.positions {
      out.positions.push(transform.apply(p))
    }
    let flip = transform.mirrors()
    for t in reach.triangles {
      let (a, b, c) = (t.0 + base, t.1 + base, t.2 + base)
      out.triangles.push(if flip { (a, c, b) } else { (a, b, c) })
    }
  }
  if out.color is None &&
    object.material is Some((group, i)) &&
    model.materials.get(group) is Some(entries) {
    out.color = item(entries, i).unwrap_or(None)
  }
  if object.components.is_empty() {
    return
  }
  stack.push((part, id))
  for c in object.components {
    // Without `p:path` a component is in the part that names it, not in the root.
    let part = if c.path is None { part } else { c.part }
    self.place(part, c.id, c.transform.then(transform), out, stack, total)
  }
  stack.pop() |> ignore
}

///|
/// A size for a message: `600 MB`, `1.5 GB` (megabytes and gigabytes of 2^20 and
/// 2^30 bytes).
fn describe_size(bytes : Int32) -> String {
  let gb = 1073741824L
  let bytes = bytes.to_int64()
  if bytes >= gb && bytes % gb == 0 {
    "\{bytes / gb} GB"
  } else if bytes >= gb {
    let tenths = bytes * 10 / gb
    let rest = bytes * 10 % gb * 2
    let up = rest > gb || (rest == gb && tenths % 2 == 1)
    let tenths = if up { tenths + 1 } else { tenths }
    "\{tenths / 10}.\{tenths % 10} GB"
  } else {
    "\{(bytes + 1048575) / 1048576} MB"
  }
}

///|
/// The name of the root model part: the one the package's relationships give,
/// else the usual one.
fn root_name(archive : @zip.Archive, limit : Int32) -> String raise IoError {
  let usual = "3D/3dmodel.model"
  guard read_part(archive, "_rels/.rels", limit) is Some(rels) else {
    return usual
  }
  let reader = @xml.Reader::new(rels) catch { _ => return usual }
  while true {
    match (reader.next() catch { _ => break }) {
      Start(tag) | Empty(tag) =>
        if tag.local_name() is [.. b"Relationship"] {
          let attributes = attrs(tag)
          if attributes.get("Type") is Some(kind) &&
            kind.has_suffix("/3dmodel") &&
            attributes.get("Target") is Some(target) {
            return target.trim_start(chars="/").to_owned()
          }
        }
      Eof => break
      _ => ()
    }
  }
  usual
}

///|
/// The meshes of a 3MF package (one per build item, in millimetres) and warnings.
///
/// The limits are the original's, and can only be lowered but for the first: the
/// package has at most `max_bytes`; each of its parts, and the model parts
/// together, at most `max_part` unpacked; and all meshes together at most
/// `max_triangles`, each placement of an object counting as one at least.
///
/// Within them a small file can ask for more memory than a WebAssembly GC or
/// JavaScript heap has, by placing one object often, and running out of it ends
/// the program: lower the last two where files are not trusted.
pub fn read_3mf(
  bytes : BytesView,
  max_bytes~ : Int32 = MAX_3MF_BYTES,
  max_part~ : Int32 = MAX_PART,
  max_triangles~ : Int32 = MAX_ELEMENTS,
) -> (Array[MeshObject], Array[String]) raise IoError {
  if bytes.length() > max_bytes {
    bad_3mf(
      "file too large (\{describe_size(bytes.length())}; the limit for STEP and import files is \{describe_size(max_bytes)}).",
    )
  }
  let limit = if max_part < 0 {
    0
  } else if max_part < MAX_PART {
    max_part
  } else {
    MAX_PART
  }
  let archive = @zip.Archive::open(bytes) catch {
    NotAZip(why) => raise Invalid("3MF is not a zip package: \{why}")
    e => raise Invalid("3MF is not a zip package: \{e.to_string()}")
  }
  if archive.entries.length() > MAX_ENTRIES {
    bad_3mf("\{archive.entries.length()} zip entries")
  }
  let root = root_name(archive, limit)
  guard read_part(archive, root, limit) is Some(xml) else {
    bad_3mf("no model part `\{root}`")
  }
  let records = Ref(0)
  let model = parse_model(xml, true, records)
  // All model parts together may expand to 1 GB; only one is held as XML at a
  // time.
  let mut model_bytes = xml.length()
  // The entries are indexed first, so a package naming thousands of parts costs
  // no scan per name.
  let entries = Map([])
  for entry in archive.entries {
    let key = part_key(entry.name)
    if !entries.contains(key) {
      entries[key] = entry
    }
  }
  // The model parts objects name (production extension), each read once. A name
  // with no entry is left without a model and a part that can't be read is noted:
  // either way only the placements that need it fail, and say why.
  let key = part_key(root)
  let pkg : Package = {
    parts: [{ key, path: root, model: Some(model), failure: None, }],
    by_key: Map([(key, 0)]),
    budget: if max_triangles < MAX_ELEMENTS {
      max_triangles
    } else {
      MAX_ELEMENTS
    },
  }
  let pending = []
  pkg.queue_parts(model, pending)
  while pending.pop() is Some(i) {
    let part = pkg.parts[i]
    guard entries.get(part.key) is Some(entry) else { continue }
    let read = try {
      match read_entry(archive, entry, part.path, limit - model_bytes) {
        Some(xml) => {
          model_bytes += xml.length()
          Ok(Some(parse_model(xml, false, records)))
        }
        None => Ok(None)
      }
    } catch {
      e => Err(e)
    }
    // The package-wide caps refuse the whole package, not just this part.
    if records.val > MAX_MODEL_RECORDS {
      bad_3mf(
        "too many object definitions, components or build items in model parts",
      )
    }
    match read {
      Ok(Some(model)) => {
        pkg.queue_parts(model, pending)
        part.model = Some(model)
      }
      Ok(None) =>
        bad_3mf("model parts expand to more than \{describe_size(limit)}")
      Err(e) => part.failure = Some(in_part(part.path, e))
    }
  }
  let mut slice_stacks = 0
  for part in pkg.parts {
    if part.model is Some(model) {
      slice_stacks += model.slice_stacks
    }
  }
  let warnings = []
  if slice_stacks > 0 {
    warnings.push(
      "\{slice_stacks} slice stack(s) of the 3MF slice extension are not read: a body comes from the meshes of the objects",
    )
  }
  let out = []
  let total = Ref(0)
  // Bodies of root model objects without a name of their own: their places in
  // `out` and object ids.
  let unnamed = []
  for k, item in model.build {
    let part = if item.path is None { 0 } else { item.part }
    let placed : Placed = { positions: [], triangles: [], color: None, }
    pkg.place(part, item.id, item.transform, placed, [], total) catch {
      Invalid(message) => {
        warnings.push("build item \{k + 1}: \{message}")
        continue
      }
    }
    if placed.triangles.is_empty() {
      warnings.push("build item \{k + 1} has no triangles")
      continue
    }
    let name = match pkg.parts[part].model {
      Some({ objects, .. }) if objects.get(item.id) is Some(object) =>
        trimmed(object.name).to_owned()
      _ => ""
    }
    if name.is_empty() && part == 0 {
      unnamed.push((out.length(), item.id))
    }
    out.push(
      MeshObject::new(
        name=if name.is_empty() { "Mesh\{k + 1}" } else { name },
        positions=placed.positions,
        triangles=placed.triangles,
        color?=placed.color,
      ),
    )
  }
  // A slicer project names its objects in its settings. Those are read only when
  // a body needs a name, within what the model parts left of the budget, and
  // settings that can't be read only leave the generic names.
  if !unnamed.is_empty() &&
    entries.get(part_key(SLICER_SETTINGS)) is Some(entry) {
    try {
      guard read_entry(archive, entry, SLICER_SETTINGS, limit - model_bytes)
        is Some(xml) else {
        raise Invalid(
          "it expands past what the model parts left of the \{describe_size(limit)} budget",
        )
      }
      let names = slicer_names(xml)
      for body in unnamed {
        let (i, id) = body
        if names.get(id) is Some(name) {
          out[i] = { ..out[i], name, }
        }
      }
    } catch {
      Invalid(why) =>
        warnings.push("object names in `\{SLICER_SETTINGS}` not read: \{why}")
    }
  }
  if out.is_empty() {
    // The note on slice stacks leads the warnings when there is one; the failure
    // itself comes after it, and both are said.
    bad_3mf(
      match warnings {
        [] => "no meshes to build"
        [note, failure, ..] if slice_stacks > 0 => "\{failure} (\{note})"
        [first, ..] => first
      },
    )
  }
  (out, warnings)
}
