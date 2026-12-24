// The writing half of SolidCraft's `crates/io/src/threemf.rs`. (Its welding is
// in `weld.mbt`.)

///|
const CORE_NS : String = "http://schemas.microsoft.com/3dmanufacturing/core/2015/02"

///|
const MODEL_REL : String = "http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"

///|
/// SolidCraft's face-tag namespace, version 1: `ft:face` on triangles,
/// `ft:faces` on objects.
pub const FACE_TAGS_NS : String = "https://github.com/bherbruck/solidcraft/formats/3mf-face-tags/2026/10"

///|
/// How a part (two or more objects that go together) is written.
#derive(Eq, Debug)
pub(all) enum PartsAs {
  /// One object whose `<components>` are the meshes of its objects: a reader that
  /// keeps an object's components together keeps them as parts of one object.
  Components
  /// One object with one mesh that holds the triangles of each of its objects,
  /// each object indexed on its own so it stays a closed shell of its own, and
  /// its triangles keep its colour. Every slicer places such an object as one,
  /// where some split an object with components and drop each part onto the bed.
  /// A part with a face-tagged object is written as components: one mesh has one
  /// face numbering.
  OneMesh
}

///|
/// Whether the triangles carry face tags: the object is then written with exact
/// coordinates.
fn MeshObject::is_tagged(self : MeshObject) -> Bool {
  !self.tri_faces.is_empty()
}

///|
/// No colour, see-through or face look of its own.
fn MeshObject::is_plain(self : MeshObject) -> Bool {
  self.color is None &&
  self.transparency <= (0.0 : Float) &&
  self.looks.is_empty()
}

///|
/// Text for an XML document, without the control characters it can't hold.
fn esc(s : String) -> String {
  let out = StringBuilder()
  for c in s {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\'' => out.write_string("&apos;")
      '\t' | '\n' | '\r' => out.write_char(c)
      _ => if c >= ' ' { out.write_char(c) }
    }
  }
  out.to_string()
}

///|
/// A triangle as written: its vertices, its colour entry (0: the object's own)
/// and its face.
priv struct WrittenTriangle {
  corners : @mesh.Triangle
  look : UInt32
  face : UInt32
}

///|
/// Shared vertices, merged at the precision they are written in (single, or
/// double for tagged objects), and the triangles that keep three of them.
fn indexed(
  object : MeshObject,
) -> (Array[@values.Vec3], Array[WrittenTriangle]) {
  let exact = object.is_tagged()
  let seen : Map[(UInt64, UInt64, UInt64), UInt32] = Map([])
  let vertices = []
  let renamed = object.positions.map(p => {
    let v = if exact {
      p
    } else {
      let (x, y, z) = p.to_floats()
      @values.vec3(x.to_double(), y.to_double(), z.to_double())
    }
    // `+ 0.0` turns -0 into 0, so both merge.
    let v = @values.vec3(v.x + 0.0, v.y + 0.0, v.z + 0.0)
    let key = bits(v)
    match seen.get(key) {
      Some(i) => i
      None => {
        let i = vertices.length().reinterpret_as_uint()
        vertices.push(v)
        seen[key] = i
        i
      }
    }
  })
  let triangles = []
  for k, t in object.triangles {
    guard (item(renamed, t.0), item(renamed, t.1), item(renamed, t.2))
      is (Some(a), Some(b), Some(c)) else {
      continue
    }
    if a != b && b != c && c != a {
      triangles.push({
        corners: (a, b, c),
        look: object.tri_looks.get(k).unwrap_or(0),
        face: object.tri_faces.get(k).unwrap_or(0),
      })
    }
  }
  (vertices, triangles)
}

///|
/// A fraction from 0 to 1 as two hexadecimal digits.
fn hex_channel(v : Float) -> String {
  let v = if v.is_nan() || v <= (0.0 : Float) {
    (0.0 : Float)
  } else if v >= (1.0 : Float) {
    1.0
  } else {
    v
  }
  let byte = @values.round_half_away((v * (255.0 : Float)).to_double()).to_int()
  byte.to_string(radix=16).to_upper().pad_start(2, '0')
}

///|
/// `#RRGGBB`, or `#RRGGBBAA` for a see-through colour.
fn display_color(color : Color, transparency : Float) -> String {
  let alpha = if transparency > (0.0 : Float) {
    let transparency = if transparency > (1.0 : Float) {
      (1.0 : Float)
    } else {
      transparency
    }
    hex_channel((1.0 : Float) - transparency)
  } else {
    ""
  }
  "#\{hex_channel(color.0)}\{hex_channel(color.1)}\{hex_channel(color.2)}\{alpha}"
}

///|
fn write_vertex(out : StringBuilder, v : @values.Vec3, exact : Bool) -> Unit {
  let number = (x : Double) => {
    // The shortest text that reads back as the same number.
    if exact {
      plain(x)
    } else {
      plain_float(Float::from_double(x))
    }
  }
  out.write_string("     <vertex x=\"")
  out.write_string(number(v.x))
  out.write_string("\" y=\"")
  out.write_string(number(v.y))
  out.write_string("\" z=\"")
  out.write_string(number(v.z))
  out.write_string("\"/>\n")
}

///|
/// A part's kept members, in the order given: a member out of range, already in
/// an earlier part or named twice is left out, and so is a part left with fewer
/// than two.
fn kept_parts(
  count : Int32,
  parts : ArrayView[(String, Array[Int32])],
) -> Array[(String, Array[Int32])] {
  let in_part = Array::make(count, false)
  let out = []
  for part in parts {
    let kept = []
    for k in part.1 {
      if k >= 0 && k < count && !in_part[k] && !kept.contains(k) {
        kept.push(k)
      }
    }
    if kept.length() >= 2 {
      for k in kept {
        in_part[k] = true
      }
      out.push((part.0, kept))
    }
  }
  out
}

///|
/// The model part's XML, with model `metadata` after `Application`: the 3MF
/// metadata name, such as `Title` or `Designer`, and its text.
///
/// Each of `parts` is a name and the indices of two or more `objects` written as
/// one object, as `parts_as` says, built once, so a slicer loads them as one
/// object. An index out of range or already in an earlier part is left out of it,
/// and a part left with fewer than two objects is not made: those objects are
/// built on their own, as every object not in a part is.
pub fn model_xml(
  objects : ArrayView[MeshObject],
  parts~ : ArrayView[(String, Array[Int32])] = [],
  metadata~ : ArrayView[(String, String)] = [],
  parts_as~ : PartsAs = Components,
) -> String {
  let out = StringBuilder()
  out.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  let ft = if objects.any(o => o.is_tagged()) {
    " xmlns:ft=\"\{FACE_TAGS_NS}\""
  } else {
    ""
  }
  out.write_string(
    "<model unit=\"millimeter\" xml:lang=\"en-US\" xmlns=\"\{CORE_NS}\"\{ft}>\n",
  )
  out.write_string(" <metadata name=\"Application\">SolidCraft</metadata>\n")
  for entry in metadata {
    out.write_string(
      " <metadata name=\"\{esc(entry.0)}\">\{esc(entry.1)}</metadata>\n",
    )
  }
  out.write_string(" <resources>\n")
  // Base material group 1 (each object's own colour, then its faces' colours);
  // objects from 2.
  let colored = objects.any(o => {
    o.color is Some(_) || o.transparency > (0.0 : Float) || !o.looks.is_empty()
  })
  // The entry of each object's own colour.
  let first = []
  if colored {
    out.write_string("  <basematerials id=\"1\">\n")
    let mut n = 0
    let base = (name : String, color : Color, transparency : Float) => {
      out.write_string(
        "   <base name=\"\{name}\" displaycolor=\"\{display_color(color, transparency)}\"/>\n",
      )
      n += 1
    }
    for o in objects {
      first.push(n)
      let name = esc(o.name)
      base(name, o.color.unwrap_or((0.7, 0.7, 0.7)), o.transparency)
      for i, look in o.looks {
        base("\{name} face \{i + 1}", look.0, look.1)
      }
    }
    out.write_string("  </basematerials>\n")
  }
  let parts = kept_parts(objects.length(), parts)
  let in_part = Array::make(objects.length(), false)
  // Whether an object is written in its part's one mesh only.
  let merged = Array::make(objects.length(), false)
  let one_mesh = (members : Array[Int32]) => {
    parts_as == OneMesh && members.all(k => !objects[k].is_tagged())
  }
  for part in parts {
    let together = one_mesh(part.1)
    for k in part.1 {
      in_part[k] = true
      merged[k] = together
    }
  }
  for k, o in objects {
    if !merged[k] {
      let own = if colored { Some(first[k]) } else { None }
      write_object(out, k + 2, o, own)
    }
  }
  // Each part an object after the meshes it names (a component refers back),
  // built in their place; the meshes in it are not built on their own.
  for i, part in parts {
    let id = objects.length() + 2 + i
    let (name, members) = part
    if one_mesh(members) {
      let painted = colored && members.any(k => !objects[k].is_plain())
      write_one_mesh(out, id, name, objects, members, first, painted)
    } else {
      out.write_string(
        "  <object id=\"\{id}\" type=\"model\" name=\"\{esc(name)}\">\n   <components>\n",
      )
      for k in members {
        out.write_string("    <component objectid=\"\{k + 2}\"/>\n")
      }
      out.write_string("   </components>\n  </object>\n")
    }
  }
  out.write_string(" </resources>\n <build>\n")
  for k in 0..<objects.length() {
    if !in_part[k] {
      out.write_string("  <item objectid=\"\{k + 2}\"/>\n")
    }
  }
  for i in 0..<parts.length() {
    out.write_string("  <item objectid=\"\{objects.length() + 2 + i}\"/>\n")
  }
  out.write_string(" </build>\n</model>\n")
  out.to_string()
}

///|
/// One object and its mesh; `own` is the entry of its own colour in a file with
/// colours.
fn write_object(
  out : StringBuilder,
  id : Int32,
  object : MeshObject,
  own : Int32?,
) -> Unit {
  let tagged = object.is_tagged()
  // An object with no colour of its own takes none, so it reads back as it was.
  let material = match own {
    Some(own) if !object.is_plain() => " pid=\"1\" pindex=\"\{own}\""
    _ => ""
  }
  let faces = if tagged {
    " ft:faces=\"\{if object.faces == 0 { 1U } else { object.faces }}\""
  } else {
    ""
  }
  out.write_string(
    "  <object id=\"\{id}\" type=\"model\" name=\"\{esc(object.name)}\"\{material}\{faces}>\n   <mesh>\n    <vertices>\n",
  )
  let (vertices, triangles) = indexed(object)
  for v in vertices {
    write_vertex(out, v, tagged)
  }
  out.write_string("    </vertices>\n    <triangles>\n")
  let looks = object.looks.length().reinterpret_as_uint()
  for t in triangles {
    let (a, b, c) = t.corners
    out.write_string("     <triangle v1=\"\{a}\" v2=\"\{b}\" v3=\"\{c}\"")
    if own is Some(own) && t.look > 0 && t.look <= looks {
      out.write_string(" pid=\"1\" p1=\"\{own + t.look.reinterpret_as_int()}\"")
    }
    if tagged {
      out.write_string(" ft:face=\"\{t.face}\"")
    }
    out.write_string("/>\n")
  }
  out.write_string("    </triangles>\n   </mesh>\n  </object>\n")
}

///|
/// One object `id` named `name` whose mesh holds the triangles of `members`:
/// each member indexed on its own (its vertices welded among its own only, so two
/// bodies that touch stay two closed shells), after the vertices of the members
/// before it. When it is `painted` the object takes its first member's colour and
/// each triangle its own member's colour or face look.
fn write_one_mesh(
  out : StringBuilder,
  id : Int32,
  name : String,
  objects : ArrayView[MeshObject],
  members : Array[Int32],
  first : Array[Int32],
  painted : Bool,
) -> Unit {
  let material = if painted {
    " pid=\"1\" pindex=\"\{first[members[0]]}\""
  } else {
    ""
  }
  out.write_string(
    "  <object id=\"\{id}\" type=\"model\" name=\"\{esc(name)}\"\{material}>\n   <mesh>\n    <vertices>\n",
  )
  let meshes = members.map(k => indexed(objects[k]))
  for mesh in meshes {
    for v in mesh.0 {
      write_vertex(out, v, false)
    }
  }
  out.write_string("    </vertices>\n    <triangles>\n")
  let mut base = 0U
  for i, mesh in meshes {
    let (vertices, triangles) = mesh
    let looks = objects[members[i]].looks.length().reinterpret_as_uint()
    for t in triangles {
      let (a, b, c) = t.corners
      out.write_string(
        "     <triangle v1=\"\{a + base}\" v2=\"\{b + base}\" v3=\"\{c + base}\"",
      )
      if painted {
        let look = if t.look <= looks { t.look.reinterpret_as_int() } else { 0 }
        out.write_string(" pid=\"1\" p1=\"\{first[members[i]] + look}\"")
      }
      out.write_string("/>\n")
    }
    base += vertices.length().reinterpret_as_uint()
  }
  out.write_string("    </triangles>\n   </mesh>\n  </object>\n")
}

///|
/// A 3MF package of meshes (see `model_xml` for `parts`, `metadata` and
/// `parts_as`), with `thumbnail` (a PNG) as the package thumbnail that file
/// managers and slicers show.
pub fn write_3mf(
  objects : ArrayView[MeshObject],
  parts~ : ArrayView[(String, Array[Int32])] = [],
  metadata~ : ArrayView[(String, String)] = [],
  thumbnail? : BytesView,
  parts_as~ : PartsAs = Components,
) -> Bytes raise IoError {
  if objects.is_empty() {
    raise Invalid("nothing to export: the design has no bodies")
  }
  let (png_type, thumbnail_rel) = match thumbnail {
    Some(_) =>
      (
        " <Default Extension=\"png\" ContentType=\"image/png\"/>\n", " <Relationship Target=\"/Metadata/thumbnail.png\" Id=\"rel1\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/thumbnail\"/>\n",
      )
    None => ("", "")
  }
  let content_types = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">\n <Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>\n <Default Extension=\"model\" ContentType=\"application/vnd.ms-package.3dmanufacturing-3dmodel+xml\"/>\n\{png_type}</Types>\n"
  let rels = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\n <Relationship Target=\"/3D/3dmodel.model\" Id=\"rel0\" Type=\"\{MODEL_REL}\"/>\n\{thumbnail_rel}</Relationships>\n"
  let package_ : Array[(String, BytesView)] = [
    ("[Content_Types].xml", @utf8.encode(content_types)),
    ("_rels/.rels", @utf8.encode(rels)),
    (
      "3D/3dmodel.model",
      @utf8.encode(model_xml(objects, parts~, metadata~, parts_as~)),
    ),
  ]
  if thumbnail is Some(png) {
    package_.push(("Metadata/thumbnail.png", png))
  }
  @zip.write(package_) catch {
    e => raise Invalid("3MF: \{e.to_string()}")
  }
}
