// The tests of SolidCraft's `crates/io/src/threemf.rs` (its welding tests are in
// `weld_wbtest.mbt`), and the 3MF one of `mutate.rs`.

///|
fn tetra(name : String, color? : Color) -> MeshObject {
  MeshObject::new(
    name~,
    positions=[
      @values.vec3_zero,
      @values.vec3(10.0, 0.0, 0.0),
      @values.vec3(0.0, 10.0, 0.0),
      @values.vec3(0.0, 0.0, 10.0),
    ],
    triangles=[(0, 2, 1), (0, 1, 3), (1, 2, 3), (0, 3, 2)],
    color?,
  )
}

///|
/// How often `piece` is in `text`.
fn times(text : String, piece : String) -> Int32 {
  text.split(piece).count() - 1
}

///|
/// What follows the first `piece` in `text`; empty if it is not there.
fn after(text : String, piece : String) -> String {
  match text.find(piece) {
    Some(i) => text[i + piece.length():].to_owned()
    None => ""
  }
}

///|
/// What comes before the first `piece` in `text`.
fn before(text : String, piece : String) -> String {
  match text.find(piece) {
    Some(i) => text[:i].to_owned()
    None => text
  }
}

///|
fn part_text(package_ : Bytes, name : String) -> String raise {
  guard! read_part(@zip.Archive::open(package_), name, MAX_PART) is Some(data)
  @utf8.decode(data)
}

///|
fn names_of(objects : Array[MeshObject]) -> Array[String] {
  objects.map(o => o.name)
}

///|
/// The message reading a package fails with; empty if it is read.
fn refusal(package_ : BytesView) -> String {
  message_of(() => read_3mf(package_) |> ignore)
}

///|
let png_start : Bytes = b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"

///|
/// A thumbnail is the package's standard thumbnail part, so file managers show
/// it; without one the package has only the model.
test "3mf: a thumbnail is the package thumbnail" {
  let bytes = write_3mf([tetra("Cube")], thumbnail=png_start)
  let archive = @zip.Archive::open(bytes)
  assert_eq(
    read_part(archive, "Metadata/thumbnail.png", MAX_PART),
    Some(png_start),
  )
  let rels = part_text(bytes, "_rels/.rels")
  assert_true(
    rels.contains(
      (
        #|Target="/Metadata/thumbnail.png" Id="rel1" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/thumbnail"
      ),
    ),
  )
  let types = part_text(bytes, "[Content_Types].xml")
  assert_true(
    types.contains(
      (
        #|<Default Extension="png" ContentType="image/png"/>
      ),
    ),
  )
  let (read, warnings) = read_3mf(bytes)
  assert_true(warnings.is_empty() && read.length() == 1)
  let plain = write_3mf([tetra("Cube")])
  assert_eq(@zip.Archive::open(plain).entries.length(), 3)
}

///|
/// Objects in a part are written once as meshes and built once, as one object
/// whose components are those meshes; the others are built on their own. Read
/// back, the part is one object named after it, with every triangle of its
/// meshes.
test "3mf: a part is one object whose components are its meshes" {
  let objects = [tetra("Cube"), tetra("Dome"), tetra("Loose")]
  let x = model_xml(objects, parts=[("Bracket:1", [0, 1])])
  assert_eq(times(x, "<mesh>"), 3)
  assert_true(x.contains("<object id=\"5\" type=\"model\" name=\"Bracket:1\">"))
  assert_true(
    x.contains("<component objectid=\"2\"/>") &&
    x.contains("<component objectid=\"3\"/>"),
  )
  let build = after(x, "<build>")
  assert_eq(times(build, "<item "), 2)
  assert_true(
    build.contains("objectid=\"4\"") && build.contains("objectid=\"5\""),
  )
  let (read, warnings) = read_3mf(
    write_3mf(objects, parts=[("Bracket:1", [0, 1])]),
  )
  assert_true(warnings.is_empty())
  assert_eq(names_of(read), ["Loose", "Bracket:1"])
  assert_eq(read[1].triangles.length(), 8)
  // Without parts: one built object per mesh.
  assert_eq(times(after(model_xml(objects), "<build>"), "<item "), 3)
  // A part of one object, an index out of range, or one already in a part makes
  // nothing new.
  for part in [("One", [2]), ("Out", [0, 7]), ("Below", [0, -1])] {
    assert_eq(model_xml(objects, parts=[part]), model_xml(objects))
  }
  let x = model_xml(objects, parts=[("A", [0, 1]), ("B", [1, 2])])
  assert_true(x.contains("name=\"A\"") && !x.contains("name=\"B\""))
}

///|
/// A part written as one mesh is one object with no components, whose mesh holds
/// the triangles of every member, each member indexed on its own: two members on
/// the same points (bodies that touch) keep their own vertices, so each stays a
/// closed shell. Each triangle keeps its member's colour, the object takes the
/// first member's. An object not in the part is built on its own, and a part with
/// a face-tagged member stays components.
test "3mf: a part written as one mesh keeps each member a shell of its own" {
  let objects = [
    tetra("Cube", color=(1.0, 0.0, 0.0)),
    tetra("Dome", color=(0.0, 0.0, 1.0)),
    tetra("Loose"),
  ]
  let parts = [("Bracket:1", [0, 1])]
  let x = model_xml(objects, parts~, parts_as=OneMesh)
  assert_true(!x.contains("<components>"))
  // The part's mesh and Loose's.
  assert_eq(times(x, "<mesh>"), 2)
  // Base materials: Cube 0, Dome 1, Loose 2; Loose is id 4, the part id 5.
  assert_true(
    x.contains(
      "<object id=\"5\" type=\"model\" name=\"Bracket:1\" pid=\"1\" pindex=\"0\">",
    ),
  )
  let part = before(after(x, "name=\"Bracket:1\""), "</object>")
  // Both members' vertices, not welded together.
  assert_eq(times(part, "<vertex "), 8)
  assert_eq(times(part, "<triangle "), 8)
  // Cube's triangles in its colour, Dome's in its own.
  assert_eq(times(part, "p1=\"0\""), 4)
  assert_eq(times(part, "p1=\"1\""), 4)
  // Dome's first triangle after Cube's vertices.
  assert_true(part.contains("<triangle v1=\"4\" v2=\"6\" v3=\"5\""))
  let build = after(x, "<build>")
  assert_eq(times(build, "<item "), 2)
  assert_true(
    build.contains("objectid=\"4\"") && build.contains("objectid=\"5\""),
  )
  // Read back: Loose, then the part with every triangle of its members.
  let bytes = write_3mf(objects, parts~, parts_as=OneMesh)
  let (read, warnings) = read_3mf(bytes)
  assert_true(warnings.is_empty())
  assert_eq(names_of(read), ["Loose", "Bracket:1"])
  assert_eq(read[1].triangles.length(), 8)
  // Loose has no colour of its own and takes none from the file's base materials.
  assert_eq(read[0].color, None)
  assert_eq(read[1].color, Some((1.0, 0.0, 0.0)))
  // A part of plain members in a coloured file points at no material, nor do its
  // triangles.
  let plain = [
    tetra("Cube"),
    tetra("Dome"),
    tetra("Red", color=(1.0, 0.0, 0.0)),
  ]
  let x = model_xml(plain, parts~, parts_as=OneMesh)
  let part = before(after(x, "name=\"Bracket:1\""), "</object>")
  assert_true(part.has_prefix(">") && !part.contains("pid="))
  // Components stay the default, and a part with a tagged member stays
  // components.
  assert_eq(
    model_xml(objects, parts~, parts_as=Components),
    model_xml(objects, parts~),
  )
  let tagged = objects.copy()
  tagged[0] = { ..tagged[0], tri_faces: [1, 1, 1, 1], faces: 1, }
  assert_eq(
    model_xml(tagged, parts~, parts_as=OneMesh),
    model_xml(tagged, parts~),
  )
}

///|
/// A see-through object writes its alpha; triangles of faces with colours of
/// their own point at their entries.
test "3mf: face colours and alpha" {
  let t = {
    ..tetra("T", color=(0.125, 0.25, 0.75)),
    transparency: 0.5,
    looks: [((1.0, 0.0, 0.0), 0.0)],
    tri_looks: [0, 1, 0, 0],
  }
  let model = model_xml([t])
  assert_true(model.contains("displaycolor=\"#2040BF80\""))
  assert_true(model.contains("displaycolor=\"#FF0000\""))
  assert_eq(times(model, "p1=\"1\""), 1)
}

///|
/// The mesh-level part of the original's `tagged_threemf_carries_faces_exactly`
/// (`lib.rs`): face tags are written, with coordinates that read back exactly.
test "3mf: a tagged object is written with its faces and exactly" {
  let third = 10.0 / 3.0
  let t = tetra("T")
  let tagged = {
    ..t,
    positions: t.positions.map(p => p + @values.vec3(third, 1.0e-17, -0.1)),
    tri_faces: [1, 1, 2, 3],
    faces: 3,
  }
  let model = model_xml([tagged])
  assert_true(model.contains(" xmlns:ft=\"\{FACE_TAGS_NS}\">"))
  assert_true(model.contains(" ft:faces=\"3\">"))
  assert_eq(times(model, "ft:face=\"1\""), 2)
  assert_eq(times(model, "ft:face=\"3\""), 1)
  assert_true(
    model.contains("x=\"3.3333333333333335\" y=\"0.00000000000000001\""),
  )
  let (read, _) = read_3mf(write_3mf([tagged]))
  assert_eq(read[0].positions, tagged.positions)
  // Without tags, in single precision and with no trace of them.
  let model = model_xml([{ ..tagged, tri_faces: [], }])
  assert_true(
    model.contains("x=\"3.3333333\" y=\"0.00000000000000001\" z=\"-0.1\""),
  )
  assert_true(!model.contains("ft:"))
}

///|
test "3mf: metadata is escaped, and there must be an object" {
  let metadata = [("Title", "Cup & <saucer>\u{7}"), ("Designer", "Zoë")]
  let model = part_text(
    write_3mf([tetra("Cube")], metadata~),
    "3D/3dmodel.model",
  )
  assert_true(
    model.contains(
      " <metadata name=\"Application\">SolidCraft</metadata>\n <metadata name=\"Title\">Cup &amp; &lt;saucer&gt;</metadata>\n <metadata name=\"Designer\">Zoë</metadata>\n",
    ),
  )
  assert_eq(
    message_of(() => write_3mf([]) |> ignore),
    "nothing to export: the design has no bodies",
  )
}

///|
/// A display colour reads as `#RRGGBB` or `#RRGGBBAA` with spaces around it, and
/// nothing else does.
test "3mf: display colours read only hex digits" {
  assert_eq(parse_color(" #FF000080 "), Some((1.0, 0.0, 0.0)))
  assert_eq(parse_color("#00ff00"), Some((0.0, 1.0, 0.0)))
  for bad in ["#+F0000", "#0000+F", "FF0000", "#FF00", "#FF0000F"] {
    assert_eq(parse_color(bad), None)
  }
}

///|
/// A package of these parts (name, contents).
fn package_bytes(parts : Array[(String, Bytes)]) -> Bytes raise {
  let views : Array[(String, BytesView)] = parts.map(p => (p.0, p.1[:]))
  @zip.write(views)
}

///|
/// A package of these text parts (name, contents).
fn package_parts(parts : Array[(String, String)]) -> Bytes raise {
  package_bytes(parts.map(p => (p.0, @utf8.encode(p.1))))
}

///|
fn package_of(model : String, rels? : String) -> Bytes raise {
  let parts = []
  if rels is Some(rels) {
    parts.push(("_rels/.rels", rels))
  }
  parts.push(("3D/3dmodel.model", model))
  package_parts(parts)
}

///|
let production : String =
  #|xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06" requiredextensions="p"

///|
const OBJECTS_PART : String = "3D/Objects/object_1.model"

///|
/// Object `id`: a tetrahedron with legs of `s` along the axes (volume s³/6).
fn tet_object(id : Int32, name : String, s : Double) -> String {
  let s = plain(s)
  (
    $|<object id="\{id}" type="model" name="\{name}"><mesh><vertices><vertex x="0" y="0" z="0"/><vertex x="\{s}" y="0" z="0"/><vertex x="0" y="\{s}" z="0"/><vertex x="0" y="0" z="\{s}"/></vertices><triangles><triangle v1="0" v2="2" v3="1"/><triangle v1="0" v2="1" v3="3"/><triangle v1="1" v2="2" v3="3"/><triangle v1="0" v2="3" v3="2"/></triangles></mesh></object>
  )
}

///|
/// A model part holding `objects`, in `unit`, with no build items of its own.
fn model_part(unit : String, objects : String) -> String {
  (
    $|<?xml version="1.0"?><model unit="\{unit}" \{production}><resources>\{objects}</resources><build/></model>
  )
}

///|
fn volume(o : MeshObject) -> Double {
  let p = (i : UInt32) => o.positions[i.reinterpret_as_int()]
  let mut sum = 0.0
  for t in o.triangles {
    sum += dot(p(t.0), cross(p(t.1), p(t.2)))
  }
  sum / 6.0
}

///|
/// The least and the greatest x of an object.
fn x_range(o : MeshObject) -> (Double, Double) {
  let mut least = @double.infinity
  let mut greatest = @double.neg_infinity
  for p in o.positions {
    if p.x < least {
      least = p.x
    }
    if p.x > greatest {
      greatest = p.x
    }
  }
  (least, greatest)
}

///|
/// The model parts (name, XML) of a multi-part project as slicers save it: the
/// root model's object is two components in another model part, which holds the
/// meshes.
fn production_parts() -> Array[(String, String)] {
  let root =
    $|<?xml version="1.0"?><model unit="millimeter" \{production}><resources><object id="10" type="model" name="Pair"><components>
    $|<component p:path="/3D/Objects/object_1.model" objectid="1"/>
    $|<component p:path="/3D/Objects/object_1.model" objectid="2" transform="1 0 0 0 1 0 0 0 1 5 0 0"/>
    $|</components></object></resources><build><item objectid="10" transform="1 0 0 0 1 0 0 0 1 0 0 2"/></build></model>
  let objects = model_part(
    "millimeter",
    tet_object(1, "A", 1.0) + tet_object(2, "B", 2.0),
  )
  [("3D/3dmodel.model", root), (OBJECTS_PART, objects)]
}

///|
/// Objects kept in a model part of their own (3MF Production extension) come in
/// with their components' and the build item's transforms.
test "3mf: components in other model parts" {
  let (objects, warnings) = read_3mf(package_parts(production_parts()))
  assert_true(warnings.is_empty())
  assert_eq(objects.length(), 1)
  let o = objects[0]
  assert_eq(o.name, "Pair")
  assert_eq(o.triangles.length(), 8)
  assert_true(near(volume(o), (1.0 + 8.0) / 6.0, 1.0e-9))
  // B moved 5 along x by its component, both 2 up by the build item.
  assert_true(near(x_range(o).1, 7.0, 1.0e-9))
  assert_true(o.positions.all(p => p.z >= 2.0 - 1.0e-9 && p.z <= 4.0 + 1.0e-9))
}

///|
/// Build items can name another part too, part names compare without regard to
/// case, and each part has its own unit: positions come out in millimetres,
/// translations in the unit of the part that names them.
test "3mf: build items in other model parts and their units" {
  let root =
    $|<model unit="millimeter" \{production}><resources/><build>
    $|<item p:path="/3D/Objects/object_1.model" objectid="1" transform="1 0 0 0 1 0 0 0 1 5 0 0"/>
    $|<item p:path="/3d/objects/OBJECT_1.model" objectid="2"/></build></model>
  let objects = model_part(
    "centimeter",
    tet_object(1, "A", 1.0) + tet_object(2, "B", 2.0),
  )
  let (objects, warnings) = read_3mf(
    package_parts([("3D/3dmodel.model", root), (OBJECTS_PART, objects)]),
  )
  assert_true(warnings.is_empty())
  assert_eq(names_of(objects), ["A", "B"])
  // A: legs of 1 cm, moved 5 mm; B: legs of 2 cm.
  assert_true(
    near(volume(objects[0]), 1000.0 / 6.0, 1.0e-6) &&
    near(volume(objects[1]), 8000.0 / 6.0, 1.0e-6),
  )
  assert_eq(x_range(objects[0]), (5.0, 15.0))
  assert_eq(x_range(objects[1]), (0.0, 20.0))
}

///|
/// The tag of a document that is one empty element.
fn only_tag(document : String) -> @xml.Tag raise {
  guard! @xml.Reader::new(@utf8.encode(document)).next() is Empty(tag)
  tag
}

///|
test "3mf: attributes skip repeated qualified names" {
  let text = StringBuilder()
  text.write_string(
    (
      #|<object id="1" xmlns:a="urn:a" xmlns:b="urn:b"
    ),
  )
  for i in 0..<256 {
    text.write_string(" extra\{i}=\"\{i}\"")
  }
  text.write_string(
    (
      #| id="ignored" a:label="first" b:label="second" a:label="ignored" />
    ),
  )
  let a = attrs(only_tag(text.to_string()))
  assert_eq(a.get("id"), Some("1"))
  // Of distinct qualified names the last with a local name counts.
  assert_eq(a.get("label"), Some("second"))
  for i in 0..<256 {
    assert_eq(a.get("extra\{i}"), Some(i.to_string()))
  }
}

///|
test "3mf: a malformed attribute does not make a later duplicate valid" {
  let a = attrs(only_tag("<vertex x=12 x=\"5\" y=\"0\" z=\"0\"/>"))
  assert_eq(a.get("x"), None)
  assert_eq(a.get("y"), Some("0"))
  assert_eq(a.get("z"), Some("0"))
}

///|
test "3mf: model records share one budget across parts" {
  let root = b"<model><resources><object id=\"1\"><components><component objectid=\"2\"/></components></object></resources><build><item objectid=\"1\"/></build></model>"
  let part = b"<model><resources><object id=\"2\"/></resources><build><item objectid=\"2\"/></build></model>"
  let records = Ref(MAX_MODEL_RECORDS - 4)
  let model = parse_model(root, true, records)
  assert_eq(model.objects.length(), 1)
  assert_eq(model.build.length(), 1)
  assert_eq(records.val, MAX_MODEL_RECORDS - 1)
  let model = parse_model(part, false, records)
  assert_eq(model.objects.length(), 1)
  assert_true(model.build.is_empty())
  assert_eq(records.val, MAX_MODEL_RECORDS)
  let error = message_of(() => parse_model(part, false, records) |> ignore)
  assert_true(error.contains("too many object definitions"))
  assert_eq(records.val, MAX_MODEL_RECORDS + 1)
}

///|
test "3mf: the record budget counts repeated object ids and build items" {
  for
    model in [
      b"<model><resources><object id=\"1\"/><object id=\"1\"/></resources></model>",
      b"<model><build><item objectid=\"1\"/><item objectid=\"1\"/></build></model>",
    ] {
    let records = Ref(MAX_MODEL_RECORDS - 1)
    assert_true(
      message_of(() => parse_model(model, true, records) |> ignore) != "",
    )
  }
}

///|
test "3mf: hostile model parts are errors" {
  let root = (components : String) => {
    (
      $|<model unit="millimeter" \{production}><resources><object id="10" type="model"><components>\{components}</components></object></resources><build><item objectid="10"/></build></model>
    )
  }
  let component = (path : String, id : Int32) => {
    "<component p:path=\"\{path}\" objectid=\"\{id}\"/>"
  }
  let to_objects = component("/3D/Objects/object_1.model", 1)
  let tet = model_part("millimeter", tet_object(1, "A", 1.0))
  let looped = model_part(
    "millimeter",
    (
      #|<object id="1" type="model"><components><component p:path="/3D/3dmodel.model" objectid="10"/></components></object>
    ),
  )
  let many = StringBuilder()
  for i in 0..<=MAX_ENTRIES {
    many.write_string(component("/p\{i}.model", 1))
  }
  let cases = [
    // A part that isn't in the package (named as written), one outside it and an
    // empty name.
    (
      [("3D/3dmodel.model", root(component("/3D/Objects/Missing.model", 1)))],
      "no model part `/3D/Objects/Missing.model`",
    ),
    (
      [
        ("3D/3dmodel.model", root(component("/../../etc/passwd", 1))),
        (OBJECTS_PART, tet),
      ],
      "no model part `/../../etc/passwd`",
    ),
    (
      [("3D/3dmodel.model", root(component("", 1))), (OBJECTS_PART, tet)],
      "no model part ``",
    ),
    // An object the part doesn't have.
    (
      [
        ("3D/3dmodel.model", root(component("/3D/Objects/object_1.model", 7))),
        (OBJECTS_PART, tet),
      ],
      "missing object 7 in model part `/3D/Objects/object_1.model`",
    ),
    // A part that is no model.
    (
      [("3D/3dmodel.model", root(to_objects)), (OBJECTS_PART, "not xml")],
      "model part `/3D/Objects/object_1.model`: no <model> element",
    ),
    // Parts that place each other in a loop.
    (
      [("3D/3dmodel.model", root(to_objects)), (OBJECTS_PART, looped)],
      "components place each other in a loop",
    ),
    // More part names than a package can hold.
    (
      [("3D/3dmodel.model", root(many.to_string()))],
      "objects name more than 10000 model parts",
    ),
  ]
  for entry in cases {
    let error = refusal(package_parts(entry.0))
    assert_true(error.contains(entry.1), msg="\{entry.1}: \{error}")
  }
  // A placement whose part is missing is reported; the others still come in.
  let two =
    $|<model unit="millimeter" \{production}><resources/><build><item p:path="/3D/Objects/object_1.model" objectid="1"/><item p:path="/gone.model" objectid="1"/></build></model>
  let (objects, warnings) = read_3mf(
    package_parts([("3D/3dmodel.model", two), (OBJECTS_PART, tet)]),
  )
  assert_eq(objects.length(), 1)
  assert_true(
    warnings.any(w => w.contains("build item 2") && w.contains("gone.model")),
  )
}

///|
/// The root model: `objects`, and a build of `items`.
fn root_model(objects : String, items : String) -> String {
  (
    $|<?xml version="1.0"?><model unit="millimeter" \{production}><resources>\{objects}</resources><build>\{items}</build></model>
  )
}

///|
/// Object `id` made of components: (`p:path`, or "" for none, and object id).
fn assembly(id : Int32, components : Array[(String, Int32)]) -> String {
  let inner = components.map(c => {
    if c.0 == "" {
      "<component objectid=\"\{c.1}\"/>"
    } else {
      "<component p:path=\"\{c.0}\" objectid=\"\{c.1}\"/>"
    }
  })
  "<object id=\"\{id}\" type=\"model\"><components>\{inner.join("")}</components></object>"
}

///|
/// A component without `p:path` in another part is in that part, not in the
/// root, which has an object of the same id too.
test "3mf: components without a path stay in their part" {
  let root = root_model(
    tet_object(2, "Root", 5.0) +
    assembly(10, [("/3D/Objects/object_1.model", 1)]),
    "<item objectid=\"10\"/>",
  )
  let objects = model_part(
    "millimeter",
    assembly(1, [("", 2)]) + tet_object(2, "Child", 2.0),
  )
  let (objects, warnings) = read_3mf(
    package_parts([("3D/3dmodel.model", root), (OBJECTS_PART, objects)]),
  )
  assert_true(warnings.is_empty())
  assert_eq(objects.length(), 1)
  // The child's object 2, not the root's.
  assert_true(near(volume(objects[0]), 8.0 / 6.0, 1.0e-9))
}

///|
/// Parts number their objects on their own, so root object 1 placing object 1 of
/// another part is no loop.
test "3mf: the same id in two parts is no loop" {
  let root = root_model(
    assembly(1, [("/3D/Objects/object_1.model", 1)]),
    "<item objectid=\"1\"/>",
  )
  let objects = model_part("millimeter", tet_object(1, "A", 1.0))
  let (objects, warnings) = read_3mf(
    package_parts([("3D/3dmodel.model", root), (OBJECTS_PART, objects)]),
  )
  assert_true(warnings.is_empty())
  assert_true(
    objects.length() == 1 && near(volume(objects[0]), 1.0 / 6.0, 1.0e-9),
  )
}

///|
/// A package shaped like a slicer project (Bambu Studio, OrcaSlicer): object
/// UUIDs, printable build items, thumbnails, slicer configs, and the meshes in a
/// part of their own with an empty build. Each object on the plate is one body
/// with all its volumes, named as in the slicer's config. The rest of the config
/// (which volumes are modifiers) isn't read, so the modifier comes in as solid.
test "3mf: a slicer project package" {
  let ns =
    #|xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:BambuStudio="http://schemas.bambulab.com/package/2021" xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06" requiredextensions="p"
  let uuid = (n : Int32) => {
    n.to_string(radix=16).pad_start(8, '0') + "-61cb-4c03-9d28-80fed5dfa1dc"
  }
  let component = (id : Int32) => {
    (
      $|<component p:path="/3D/Objects/object_1.model" objectid="\{id}" p:UUID="\{uuid(100 + id)}" transform="1 0 0 0 1 0 0 0 1 0 0 0"/>
    )
  }
  let root =
    $|<?xml version="1.0" encoding="UTF-8"?>
    $|<model unit="millimeter" xml:lang="en-US" \{ns}>
    $| <metadata name="Application">BambuStudio-02.03.00.70</metadata>
    $| <metadata name="BambuStudio:3mfVersion">1</metadata>
    $| <resources>
    $|  <object id="2" p:UUID="\{uuid(2)}" type="model"><components>\{component(1)}</components></object>
    $|  <object id="4" p:UUID="\{uuid(4)}" type="model"><components>\{component(3)}\{component(5)}</components></object>
    $| </resources>
    $| <build p:UUID="\{uuid(200)}">
    $|  <item objectid="2" p:UUID="\{uuid(201)}" transform="1 0 0 0 1 0 0 0 1 128 128 0" printable="1"/>
    $|  <item objectid="4" p:UUID="\{uuid(202)}" transform="1 0 0 0 1 0 0 0 1 90 128 0" printable="1"/>
    $| </build>
    $|</model>
  let mesh = (id : Int32, s : Double) => {
    tet_object(id, "", s).replace(
      old=" name=\"\"",
      new=" p:UUID=\"\{uuid(300 + id)}\"",
    )
  }
  let objects =
    $|<?xml version="1.0" encoding="UTF-8"?>
    $|<model unit="millimeter" xml:lang="en-US" \{ns}>
    $| <metadata name="BambuStudio:3mfVersion">1</metadata>
    $| <resources>\{mesh(1, 10.0)}\{mesh(3, 20.0)}\{mesh(5, 4.0)}</resources>
    $| <build/>
    $|</model>
  let settings =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<config>
    #|  <object id="2"><metadata key="name" value="Cube"/><part id="1" subtype="normal_part"><metadata key="name" value="Cube"/></part></object>
    #|  <object id="4"><metadata key="name" value="Bracket"/><part id="3" subtype="normal_part"/><part id="5" subtype="modifier_part"/></object>
    #|  <plate><metadata key="plater_id" value="1"/><metadata key="thumbnail_file" value="Metadata/plate_1.png"/></plate>
    #|</config>
  let content_types =
    #|<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/><Default Extension="png" ContentType="image/png"/></Types>
  let rels =
    $|<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel-1" Type="\{MODEL_REL}"/><Relationship Target="/Metadata/plate_1.png" Id="rel-2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/thumbnail"/></Relationships>
  let model_rels =
    $|<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/Objects/object_1.model" Id="rel-1" Type="\{MODEL_REL}"/></Relationships>
  let package_ = package_bytes([
    ("[Content_Types].xml", @utf8.encode(content_types)),
    ("_rels/.rels", @utf8.encode(rels)),
    ("3D/3dmodel.model", @utf8.encode(root)),
    ("3D/_rels/3dmodel.model.rels", @utf8.encode(model_rels)),
    (OBJECTS_PART, @utf8.encode(objects)),
    ("Metadata/model_settings.config", @utf8.encode(settings)),
    ("Metadata/project_settings.config", b"{\"layer_height\": \"0.2\"}"),
    ("Metadata/plate_1.png", png_start),
    ("Metadata/plate_1_small.png", png_start),
  ])
  let (objects, warnings) = read_3mf(package_)
  assert_true(warnings.is_empty())
  assert_eq(names_of(objects), ["Cube", "Bracket"])
  assert_eq(objects[0].triangles.length(), 4)
  assert_eq(objects[1].triangles.length(), 8)
  assert_true(near(volume(objects[0]), 1000.0 / 6.0, 1.0e-6))
  assert_true(near(volume(objects[1]), (8000.0 + 64.0) / 6.0, 1.0e-6))
  assert_true(
    objects[0].positions.all(p => p.x >= 128.0 - 1.0e-9 && p.y >= 128.0 - 1.0e-9),
  )
}

///|
/// The body names and warnings of a package with slicer settings `settings` (or
/// none): root objects 2 and 6 without a name and 4 named `Own`, each placing the
/// tetrahedron of the objects part, one build item each, and a fourth build item
/// placing that tetrahedron itself.
fn named_by_settings(
  settings : String?,
) -> (Array[String], Array[String]) raise {
  let path = "/3D/Objects/object_1.model"
  let own = assembly(4, [(path, 1)]).replace(
    old="type=\"model\"",
    new="type=\"model\" name=\"Own\"",
  )
  let root = root_model(
    assembly(2, [(path, 1)]) + own + assembly(6, [(path, 1)]),
    (
      $|<item objectid="2"/><item objectid="4"/><item objectid="6"/><item p:path="\{path}" objectid="1"/>
    ),
  )
  let parts = [
    ("3D/3dmodel.model", root),
    (OBJECTS_PART, model_part("millimeter", tet_object(1, "", 1.0))),
  ]
  if settings is Some(settings) {
    parts.push((SLICER_SETTINGS, settings))
  }
  let (objects, warnings) = read_3mf(package_parts(parts))
  (names_of(objects), warnings)
}

///|
/// Slicer settings name the root objects that have no name of their own, by
/// object id, with the object's first name, trimmed. A name in the model comes
/// first; the names of an object's parts, settings outside an object, objects the
/// build doesn't place and objects of other model parts change nothing.
test "3mf: slicer settings name unnamed objects" {
  let settings =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<config>
    #|  <metadata key="name" value="Stray"/>
    #|  <object id="2"><metadata key="name" value=" Left wall "/><metadata key="extruder" value="1"/><metadata key="name" value="Second"/>
    #|    <part id="1" subtype="normal_part"><metadata key="name" value="Volume"/></part></object>
    #|  <object id="4"><metadata key="name" value="From settings"/></object>
    #|  <object id="6"><metadata key="name" value=""/><part id="1" subtype="normal_part"><metadata key="name" value="Volume only"/></part></object>
    #|  <object id="1"><metadata key="name" value="Not a root object"/></object>
    #|  <object id="9"><metadata key="name" value="Not placed"/></object>
    #|  <object><metadata key="name" value="No id"/></object>
    #|</config>
  let (names, warnings) = named_by_settings(Some(settings))
  assert_true(warnings.is_empty())
  assert_eq(names, ["Left wall", "Own", "Mesh3", "Mesh4"])
  // Without settings, the generic names.
  let (names, warnings) = named_by_settings(None)
  assert_true(warnings.is_empty())
  assert_eq(names, ["Mesh1", "Own", "Mesh3", "Mesh4"])
}

///|
/// Settings that can't be read never fail the import: the bodies keep the generic
/// names, with a warning saying why. They are read only when a body needs a name,
/// so a package whose objects all have one opens without a word about them.
test "3mf: broken slicer settings only warn" {
  let deep = "<config>" + "<object>".repeat(MAX_XML_DEPTH + 1)
  for
    entry in [
      (
        "<config><object id=\"2\"><metadata key=\"name\" value=\"A\"/></config>",
        "config",
      ),
      (deep, "nested too deeply"),
    ] {
    let (names, warnings) = named_by_settings(Some(entry.0))
    assert_eq(names, ["Mesh1", "Own", "Mesh3", "Mesh4"])
    guard! warnings is [warning]
    assert_true(
      warning.has_prefix(
        "object names in `Metadata/model_settings.config` not read: ",
      ),
    )
    // The original looks for `config` in the whole warning, where the part's name
    // has it; here in the reason.
    assert_true(after(warning, " not read: ").contains(entry.1))
  }
  let parts = production_parts()
  parts.push((SLICER_SETTINGS, "<config><object>"))
  let (objects, warnings) = read_3mf(package_parts(parts))
  assert_true(warnings.is_empty())
  assert_eq(objects[0].name, "Pair")
}

///|
/// Placements in every part draw on one budget: three parts fanning out 300 ways
/// each (27 million placements of an empty object) stop at it, and only the build
/// item that went over fails.
test "3mf: parts share the placement budget" {
  let fan = (id : Int32, path : String) => {
    assembly(id, Array::make(300, (path, 1)))
  }
  let root = root_model(
    fan(10, "/3D/Objects/a.model"),
    (
      #|<item p:path="/3D/Objects/a.model" objectid="9"/><item objectid="10"/>
    ),
  )
  let a = model_part(
    "millimeter",
    fan(1, "/3D/Objects/b.model") + tet_object(9, "Tet", 1.0),
  )
  let b = model_part("millimeter", fan(1, "/3D/Objects/c.model"))
  let c = model_part("millimeter", "<object id=\"1\" type=\"model\"/>")
  let (objects, warnings) = read_3mf(
    package_parts([
      ("3D/3dmodel.model", root),
      ("3D/Objects/a.model", a),
      ("3D/Objects/b.model", b),
      ("3D/Objects/c.model", c),
    ]),
  )
  assert_eq(objects.length(), 1)
  guard! warnings is [warning]
  assert_true(
    warning.has_prefix("build item 2") && warning.contains("placements"),
  )
}

///|
/// A loop through three parts with different object ids is found, and a chain of
/// parts deeper than the cap stops there while one level less still comes in.
test "3mf: loops and deep chains across parts" {
  let looped = [
    (
      "3D/3dmodel.model",
      root_model(
        "",
        (
          #|<item p:path="/3D/Objects/a.model" objectid="1"/>
        ),
      ),
    ),
    (
      "3D/Objects/a.model",
      model_part("millimeter", assembly(1, [("/3D/Objects/b.model", 2)])),
    ),
    (
      "3D/Objects/b.model",
      model_part("millimeter", assembly(2, [("/3D/Objects/c.model", 3)])),
    ),
    (
      "3D/Objects/c.model",
      model_part("millimeter", assembly(3, [("/3D/Objects/a.model", 1)])),
    ),
  ]
  assert_true(
    refusal(package_parts(looped)).contains(
      "components place each other in a loop",
    ),
  )
  // Object k of part k places object k + 1 of part k + 1; the last one is a mesh.
  let chain = (n : Int32) => {
    let name = (k : Int32) => "3D/Objects/c\{k}.model"
    let parts = [
      (
        "3D/3dmodel.model",
        root_model(
          "",
          (
            $|<item p:path="/\{name(1)}" objectid="1"/>
          ),
        ),
      ),
    ]
    for k in 1..<=n {
      let object = if k == n {
        tet_object(k, "End", 1.0)
      } else {
        assembly(k, [("/" + name(k + 1), k + 1)])
      }
      parts.push((name(k), model_part("millimeter", object)))
    }
    parts
  }
  let deepest = MAX_COMPONENT_DEPTH + 1
  let (objects, warnings) = read_3mf(package_parts(chain(deepest)))
  assert_true(objects.length() == 1 && warnings.is_empty())
  assert_true(
    refusal(package_parts(chain(deepest + 1))).contains(
      "components nested more than \{MAX_COMPONENT_DEPTH} deep",
    ),
  )
}

///|
/// A part that can't be read fails only the placements that need it, and none
/// when only objects nobody places name it. The build sections of other parts are
/// ignored, even ones pointing at a thumbnail or missing their object id.
test "3mf: broken parts and the builds of other parts" {
  let root = root_model(
    assembly(20, [("/3D/Objects/unused.model", 1)]),
    (
      #|<item p:path="/3D/Objects/object_1.model" objectid="1"/><item p:path="/3D/Objects/Broken.model" objectid="1"/>
    ),
  )
  let objects =
    $|<?xml version="1.0"?><model unit="millimeter" \{production}><resources>\{tet_object(1, "A", 1.0)}</resources><build><item p:path="/Metadata/plate_1.png" objectid="1"/><item/></build></model>
  let (objects, warnings) = read_3mf(
    package_parts([
      ("3D/3dmodel.model", root),
      (OBJECTS_PART, objects),
      ("3D/Objects/broken.model", "not xml"),
      ("3D/Objects/unused.model", "<model><resources><object id="),
      ("Metadata/plate_1.png", "\u{89}PNG"),
    ]),
  )
  assert_eq(objects.length(), 1)
  guard! warnings is [warning]
  assert_true(
    warning.has_prefix("build item 2") &&
    warning.contains(
      "model part `/3D/Objects/Broken.model`: no <model> element",
    ),
  )
}

///|
/// Part names are URIs: a `%XX` escape matches the character it stands for,
/// either way round.
test "3mf: escaped part names" {
  let root = root_model(
    "",
    (
      #|<item p:path="/3D/Objects/my%20part.model" objectid="1"/><item p:path="/3D/Objects/café.model" objectid="1"/>
    ),
  )
  let tet = model_part("millimeter", tet_object(1, "A", 1.0))
  let (objects, warnings) = read_3mf(
    package_parts([
      ("3D/3dmodel.model", root),
      ("3D/Objects/my part.model", tet),
      ("3D/Objects/caf%C3%A9.model", tet),
    ]),
  )
  assert_true(warnings.is_empty() && objects.length() == 2)
  // Only ASCII letters lose their case, and a `%` that escapes nothing stays.
  assert_eq(part_key("//3D\\\u{C9}%2fA%zZ%4"), "3d/\u{C9}/a%zz%4")
}

///|
test "3mf: a written package is well formed" {
  let bytes = write_3mf([
    tetra("A <&> \"b\"", color=(1.0, 0.5, 0.0)),
    tetra("B"),
  ])
  for name in ["[Content_Types].xml", "_rels/.rels", "3D/3dmodel.model"] {
    // Every part parses as XML to the end.
    let reader = @xml.Reader::new(@utf8.encode(part_text(bytes, name)))
    while !(reader.next() is Eof) {

    }
    assert_eq(reader.depth(), 0)
  }
  let model = part_text(bytes, "3D/3dmodel.model")
  assert_true(model.contains("unit=\"millimeter\"") && model.contains(CORE_NS))
  assert_true(
    model.contains("displaycolor=\"#FF8000\"") &&
    model.contains("pid=\"1\" pindex=\"0\""),
  )
  assert_true(model.contains("name=\"A &lt;&amp;&gt; &quot;b&quot;\""))
  assert_eq(times(model, "<item "), 2)
  let (objects, warnings) = read_3mf(bytes)
  assert_true(warnings.is_empty())
  assert_eq(objects.length(), 2)
  assert_eq(objects[0].name, "A <&> \"b\"")
  assert_eq(objects[0].color, Some((1.0, (128.0 : Float) / 255.0, 0.0)))
  assert_eq(objects[0].triangles, tetra("").triangles)
}

///|
test "3mf: components, transforms and units" {
  let model =
    #|<?xml version="1.0"?>
    #|<model unit="centimeter" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><resources>
    #|<object id="1" type="model" name="Tet"><mesh><vertices><vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/><vertex x="0" y="1" z="0"/><vertex x="0" y="0" z="1"/></vertices>
    #|<triangles><triangle v1="0" v2="2" v3="1"/><triangle v1="0" v2="1" v3="3"/><triangle v1="1" v2="2" v3="3"/><triangle v1="0" v2="3" v3="2"/></triangles></mesh></object>
    #|<object id="2" type="model" name="Pair"><components><component objectid="1"/><component objectid="1" transform="1 0 0 0 1 0 0 0 1 5 0 0"/></components></object>
    #|</resources><build><item objectid="2" transform="-1 0 0 0 1 0 0 0 1 0 0 2"/></build></model>
  let (objects, _) = read_3mf(package_of(model))
  assert_eq(objects.length(), 1)
  let o = objects[0]
  assert_eq(o.name, "Pair")
  assert_eq(o.triangles.length(), 8)
  // Mirrored by the item, in mm: x in [-60, 0], z in [20, 30]; winding flipped
  // back.
  assert_true(
    o.positions.any(p => near(p.x, -60.0, 1.0e-9)) &&
    o.positions.all(p => p.x <= 1.0e-9),
  )
  assert_true(
    o.positions.all(p => p.z >= 20.0 - 1.0e-9 && p.z <= 30.0 + 1.0e-9),
  )
  assert_true(near(volume(o), 2.0 * 1000.0 / 6.0, 1.0e-6))
}

///|
/// The slice extension's stacks hold 2D `vertex` elements, one set a layer: they
/// are not the vertices of a mesh. A package with a stack beside a mesh gives the
/// mesh and says the stack was left out.
test "3mf: a slice stack is left out and said" {
  let stack =
    #|<s:slicestack id="7" zbottom="0"><s:slice ztop="0.5"><s:vertices><s:vertex x="0" y="0"/><s:vertex x="1" y="0"/><s:vertex x="1" y="1"/></s:vertices><s:polygon startv="0"><s:segment v2="1"/><s:segment v2="2"/><s:segment v2="0"/></s:polygon></s:slice></s:slicestack>
  let model = (extensions : String, resources : String) => {
    (
      $|<model unit="millimeter" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:s="http://schemas.microsoft.com/3dmanufacturing/slice/2015/07"\{extensions}><resources>\{resources}</resources><build><item objectid="1"/></build></model>
    )
  }
  let note = "1 slice stack(s) of the 3MF slice extension are not read"
  let tet = tet_object(1, "Tet", 1.0)
  for
    extensions in [
      "", " requiredextensions=\"s\"", " recommendedextensions=\"s\"",
    ] {
    let (objects, warnings) = read_3mf(
      package_of(model(extensions, stack + tet)),
    )
    assert_eq(objects.length(), 1)
    assert_eq(objects[0].triangles.length(), 4)
    assert_true(near(volume(objects[0]), 1.0 / 6.0, 1.0e-12))
    guard! warnings is [warning]
    assert_true(warning.has_prefix(note))
  }
  // A stack after the object, and one with nothing in it, count too.
  let (objects, warnings) = read_3mf(
    package_of(model("", tet + stack + "<s:slicestack id=\"8\"/>")),
  )
  assert_eq(objects.length(), 1)
  assert_true(
    warnings[0].has_prefix("2 slice stack(s) of the 3MF slice extension"),
  )
  // An object that is only a stack gives no mesh, and the error says what was
  // left out.
  let error = refusal(
    package_of(
      model(
        " requiredextensions=\"s\"",
        stack + "<object id=\"1\" slicestackid=\"7\"/>",
      ),
    ),
  )
  assert_true(error.contains(note))
  // A build item that names an object the package does not have keeps its own
  // cause in the error.
  let error = refusal(
    package_of(
      model("", "<s:slicestack id=\"8\"/>").replace(
        old="objectid=\"1\"",
        new="objectid=\"9\"",
      ),
    ),
  )
  assert_true(error.contains("missing object 9") && error.contains(note))
  // A vertex that is no part of a stack is still one outside an object.
  let error = refusal(
    package_of(model("", "<vertex x=\"0\" y=\"0\" z=\"0\"/>")),
  )
  assert_true(error.contains("vertex outside an object"))
}

///|
test "3mf: hostile packages are errors" {
  let head =
    #|<model unit="millimeter" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><resources>
  for
    model in [
      "\{head}<object id=\"1\"><components><component objectid=\"1\"/></components></object></resources><build><item objectid=\"1\"/></build></model>",
      "\{head}<object id=\"1\"><mesh><vertices><vertex x=\"0\" y=\"0\" z=\"0\"/></vertices><triangles><triangle v1=\"0\" v2=\"7\" v3=\"9\"/></triangles></mesh></object></resources><build><item objectid=\"1\"/></build></model>",
      "\{head}<object id=\"1\"><mesh><vertices><vertex x=\"NaN\" y=\"0\" z=\"0\"/></vertices></mesh></object></resources></model>",
      "\{head}</resources><build><item objectid=\"9\"/></build></model>",
      "\{head}<object id=\"1\"><components><component objectid=\"1\" transform=\"1 2\"/></components></object></resources></model>",
      "<model unit=\"parsec\"/>",
      "<model><resources><object",
      "<a>".repeat(1000) + "</a>".repeat(1000),
      "not xml at all",
    ] {
    assert_true(refusal(package_of(model)) != "")
  }
  assert_true(refusal(b"") != "")
  assert_true(refusal(b"PK\x03\x04garbage") != "")
  assert_true(
    refusal(
      package_of(
        "<model/>",
        rels="<Relationships><Relationship Type=\"x/3dmodel\" Target=\"/missing.model\"/></Relationships>",
      ),
    ) !=
    "",
  )
  // The size of the file itself.
  assert_eq(
    message_of(() => {
      read_3mf(Bytes::make(1048577, b'\x00'), max_bytes=1048576) |> ignore
    }),
    "3MF: file too large (2 MB; the limit for STEP and import files is 1 MB).",
  )
  // A part that expands past its limit, and model parts that do so together.
  let megabyte = 1048576
  let bomb = package_of(" ".repeat(megabyte + 1))
  assert_true(bomb.length() < 2000)
  assert_eq(
    message_of(() => read_3mf(bomb, max_part=megabyte) |> ignore),
    "3MF: 3D/3dmodel.model expands to more than 1 MB",
  )
  let parts = production_parts().map(p => (p.0, p.1 + " ".repeat(700_000)))
  let both = package_parts(parts)
  assert_eq(refusal(both), "")
  assert_eq(
    message_of(() => read_3mf(both, max_part=megabyte) |> ignore),
    "3MF: model parts expand to more than 1 MB",
  )
}

///|
/// Every placement needs its own transformed copy of the vertices, so an object
/// with many vertices and one triangle must not cost its whole vertex array per
/// build item.
test "3mf: many placements of a big object stay bounded" {
  let model = StringBuilder()
  model.write_string(
    (
      #|<model unit="millimeter" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><resources><object id="1" type="model"><mesh><vertices>
    ),
  )
  for i in 0..<100_000 {
    model.write_string("<vertex x=\"\{i % 100}\" y=\"\{i / 100}\" z=\"0\"/>")
  }
  model.write_string(
    (
      #|</vertices><triangles><triangle v1="0" v2="1" v3="2"/></triangles></mesh></object></resources><build>
    ),
  )
  model.write_string("<item objectid=\"1\"/>".repeat(10_000))
  model.write_string("</build></model>")
  let (objects, _) = read_3mf(package_of(model.to_string()))
  assert_eq(objects.length(), 10_000)
  // Only the three vertices the one triangle reaches are copied per placement.
  assert_true(
    objects.all(o => o.positions.length() == 3 && o.triangles.length() == 1),
  )
}

///|
/// Objects that only place other objects count toward the budget too: six levels
/// of 300 components over an empty object (300^6 placements, and no triangles to
/// count) stop at the budget.
test "3mf: nested fan-out of empty objects is bounded" {
  let objects = StringBuilder()
  objects.write_string("<object id=\"1\" type=\"model\"/>")
  for id in 2..<=7 {
    objects.write_string(assembly(id, Array::make(300, ("", id - 1))))
  }
  let model = root_model(objects.to_string(), "<item objectid=\"7\"/>")
  assert_true(refusal(package_of(model)).contains("placements"))
}

///|
/// Triangles are budgeted across every placement, so fan-out cannot outrun the
/// cap. The original runs this at the full budget of 20 million triangles, whose
/// 60 million vertices do not fit a WebAssembly heap: here it is a tenth, with a
/// tenth of the items.
test "3mf: placements share the triangle budget" {
  let model = StringBuilder()
  model.write_string(
    (
      #|<model unit="millimeter" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02"><resources><object id="1" type="model"><mesh><vertices>
    ),
  )
  for i in 0..<30_000 {
    model.write_string("<vertex x=\"\{i % 100}\" y=\"0\" z=\"0\"/>")
  }
  model.write_string("</vertices><triangles>")
  for i in 0..<10_000 {
    model.write_string(
      "<triangle v1=\"\{3 * i}\" v2=\"\{3 * i + 1}\" v3=\"\{3 * i + 2}\"/>",
    )
  }
  model.write_string("</triangles></mesh></object></resources><build>")
  model.write_string("<item objectid=\"1\"/>".repeat(400))
  model.write_string("</build></model>")
  let (objects, warnings) = read_3mf(
    package_of(model.to_string()),
    max_triangles=MAX_ELEMENTS / 10,
  )
  // The shared budget must stop the later items.
  assert_eq(objects.length(), 200)
  assert_eq(warnings.length(), 200)
  assert_true(warnings.any(w => w.contains("too many triangles")))
}

///|
/// `<vertex>` and `<triangle>` are read without a map of their attributes; the
/// result is the same: plain numbers, character references, white space, repeated
/// attributes (of identical whole names the first counts, of names with the same
/// local name the last), wide tags, unknown references, bad UTF-8, and missing or
/// malformed attributes.
test "3mf: vertices and triangles are read as other attributes are" {
  let model = StringBuilder()
  for
    piece in [
      "<?xml version=\"1.0\" encoding=\"UTF-8\"?>", "<model unit=\"centimeter\" xmlns=\"http://schemas.microsoft.com/3dmanufacturing/core/2015/02\" xmlns:a=\"urn:a\" xmlns:b=\"urn:b\">",
      "<resources><object id=\"1\" type=\"model\" name=\"EdgeCases\"><mesh><vertices>",
      // Plain negative and scientific notation.
       "<vertex x=\"-1.25e-1\" y=\"0.5\" z=\"2.0\"/>",
      // Numeric character references.
       "<vertex x=\"&#49;&#46;&#53;\" y=\"&#x32;\" z=\"&#x20;0&#x09;\"/>",
      // Tabs, line ends and spaces around values.
       "<vertex x=\" \t\r\n 3.25 \n\t \" y=\"\r\n-4.5\t\" z=\" 0.75 \"/>",
      // Repeated attributes.
       "<vertex x=\"6.5\" x=\"999\" a:y=\"10\" b:y=\"7.25\" a0=\"0\" a1=\"1\" a2=\"2\" a3=\"3\" a4=\"4\" a5=\"5\" a6=\"6\" z=\"8.0\"/>",
      "</vertices><triangles>", "<triangle v1=\"0\" v2=\"1\" v3=\"2\" pid=\"1\" p1=\"0\"/>",
      "<triangle v1=\"&#48;\" v1=\"9\" a:v2=\"9\" b:v2=\"\t1\r\n\" v3=\" \n3\t \"/>",
      "</triangles></mesh></object></resources>", "<build><item objectid=\"1\"/></build></model>",
    ] {
    model.write_string(piece)
  }
  let (objects, warnings) = read_3mf(package_of(model.to_string()))
  assert_true(warnings.is_empty())
  assert_eq(objects.length(), 1)
  let o = objects[0]
  assert_eq(o.name, "EdgeCases")
  // A model in centimetres: every coordinate times 10, bit for bit.
  let expected = [
    @values.vec3(-1.25e-1, 0.5, 2.0),
    @values.vec3(1.5, 2.0, 0.0),
    @values.vec3(3.25, -4.5, 0.75),
    @values.vec3(6.5, 7.25, 8.0),
  ].map(p => p.scale(10.0))
  assert_eq(o.positions.map(bits), expected.map(bits))
  assert_eq(o.triangles, [(0, 1, 2), (0, 1, 3)])
  // Against the map of attributes.
  for
    text in [
      "<vertex x=\"1.5\" y=\"-2.25\" z=\"0\"/>", "<vertex x=\"&#49;\" y=\"1&amp;2\" z=\"0\"/>",
      "<vertex x=12 x=\"5\" y=\"0\" z=\"0\"/>", "<vertex a:x=\"1\" b:x=\"bad\" y=\"0\" z=\"0\"/>",
      "<vertex a:x=\"1\" b:x=\"2\" y=\"0\" z=\"0\"/>", "<vertex a0=\"0\" a1=\"1\" a2=\"2\" a3=\"3\" a4=\"4\" a5=\"5\" a6=\"6\" a7=\"7\" x=\"3\" y=\"4\" z=\"5\"/>",
    ] {
    let tag = only_tag(text)
    let a = attrs(tag)
    let number = (name : String) => {
      match a.get(name) {
        Some(v) =>
          match parse_double(trimmed(v)) {
            Some(v) if @values.is_finite(v) => Some(v)
            _ => None
          }
        None => None
      }
    }
    let expected = match (number("x"), number("y"), number("z")) {
      (Some(x), Some(y), Some(z)) => Some(bits(@values.vec3(x, y, z)))
      _ => None
    }
    assert_eq(vertex_of(tag).map(bits), expected)
  }
  // Missing, malformed, repeated and invalid ones.
  let wrap = (inner : String) => {
    "<model unit=\"millimeter\"><resources><object id=\"1\"><mesh>\{inner}</mesh></object></resources></model>"
  }
  let no_vertex = "vertex without x, y, z"
  let no_triangle = "triangle without v1, v2, v3"
  for
    entry in [
      (wrap("<vertices><vertex x=\"1\" y=\"2\"/></vertices>"), no_vertex),
      (
        wrap("<vertices><vertex x=\"1&amp;2\" y=\"0\" z=\"0\"/></vertices>"),
        no_vertex,
      ),
      (
        wrap("<vertices><vertex x=\"1&unknown;\" y=\"0\" z=\"0\"/></vertices>"),
        no_vertex,
      ),
      (
        wrap("<vertices><vertex x=\"1\t2\" y=\"0\" z=\"0\"/></vertices>"),
        no_vertex,
      ),
      (
        wrap("<vertices><vertex x=\"NaN\" y=\"0\" z=\"0\"/></vertices>"),
        no_vertex,
      ),
      (
        wrap("<vertices><vertex x=\"inf\" y=\"0\" z=\"0\"/></vertices>"),
        no_vertex,
      ),
      (
        wrap("<vertices><vertex x=12 x=\"5\" y=\"0\" z=\"0\"/></vertices>"),
        no_vertex,
      ),
      (
        wrap(
          "<vertices><vertex a:x=\"1\" b:x=\"bad\" y=\"0\" z=\"0\"/></vertices>",
        ),
        no_vertex,
      ),
      (
        wrap("<triangles><triangle v1=\"0\" v2=\"1\"/></triangles>"),
        no_triangle,
      ),
      (
        wrap(
          "<triangles><triangle v1=\"0&amp;1\" v2=\"1\" v3=\"2\"/></triangles>",
        ),
        no_triangle,
      ),
      (
        wrap("<triangles><triangle v1=\"-1\" v2=\"1\" v3=\"2\"/></triangles>"),
        no_triangle,
      ),
      (
        wrap(
          "<triangles><triangle v1=0 v1=\"0\" v2=\"1\" v3=\"2\"/></triangles>",
        ),
        no_triangle,
      ),
      (
        wrap(
          "<triangles><triangle a:v1=\"0\" b:v1=\"bad\" v2=\"1\" v3=\"2\"/></triangles>",
        ),
        no_triangle,
      ),
      (
        "<model><resources><vertex x=\"0\" y=\"0\" z=\"0\"/></resources></model>",
        "vertex outside an object",
      ),
      (
        "<model><resources><triangle v1=\"0\" v2=\"1\" v3=\"2\"/></resources></model>",
        "triangle outside an object",
      ),
    ] {
    let error = refusal(package_of(entry.0))
    assert_true(error.contains(entry.1), msg="\{entry.0}: \{error}")
  }
  // A byte that is not UTF-8 in a value.
  let bad = b"<model unit=\"millimeter\"><resources><object id=\"1\"><mesh><vertices><vertex x=\"1\xff\" y=\"0\" z=\"0\"/></vertices></mesh></object></resources></model>"
  assert_true(
    message_of(() => parse_model(bad, true, Ref(0)) |> ignore).contains(
      no_vertex,
    ),
  )
}

///|
test "3mf: colours come from the entry an object names" {
  let model = (pindex : String) => {
    (
      $|<model><resources><basematerials id="3"><base name="a" displaycolor="#FF0000"/><base name="b"/><base name="c" displaycolor="#0000FF80"/></basematerials>\{tet_object(1, "T", 1.0).replace(old=" name=", new=" pid=\"3\"\{pindex} name=")}</resources><build><item objectid="1"/></build></model>
    )
  }
  let red : Color = (1.0, 0.0, 0.0)
  for
    entry in [
      ("", Some(red)),
      (" pindex=\"0\"", Some(red)),
      (" pindex=\"x\"", Some(red)),
      (" pindex=\"-1\"", Some(red)),
      (" pindex=\"1\"", None),
      (" pindex=\" +2 \"", Some((0.0, 0.0, 1.0))),
      (" pindex=\"3\"", None),
      (" pindex=\"4294967296\"", None),
      (" pindex=\"18446744073709551615\"", None),
      (" pindex=\"18446744073709551616\"", Some(red)),
    ] {
    let (objects, _) = read_3mf(package_of(model(entry.0)))
    assert_eq(objects[0].color, entry.1)
  }
}

///|
test "3mf: mutated packages give an error or a mesh" {
  let mut count = 0
  let read = (package_ : Bytes) => {
    try {
      read_3mf(package_) |> ignore
      count += 1
    } catch {
      _ => ()
    }
  }
  let good = write_3mf([tetra("Cube", color=(0.8, 0.2, 0.1))])
  assert_eq(refusal(good), "")
  for bad in mutations(good, false, 0x3f) {
    read(bad)
  }
  // Objects in another model part (production extension), as slicers save
  // projects.
  let parts = production_parts()
  let good = package_parts(parts)
  assert_eq(refusal(good), "")
  for bad in mutations(good, false, 0x2089) {
    read(bad)
  }
  // Its model parts' XML mutated and zipped again: mutations of the zip mostly
  // stop at its checksums, these reach the `p:path` and `objectid` handling.
  let files = parts.map(p => (p.0, @utf8.encode(p.1)))
  count = 0
  for k in 0..<files.length() {
    for bad in mutations(files[k].1, true, 0x2089UL + k.to_uint64()) {
      let entries = files.copy()
      entries[k] = (files[k].0, bad)
      read(package_bytes(entries))
    }
  }
  assert_true(count > 100)
}
