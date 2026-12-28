// Bodies read from STEP files in designs. The files are written here from boxes and rods, so
// their volumes are known by hand; the web app 0.70.0 gave the same bodies, names and warnings.

///|
/// The STEP file of the bodies the steps make.
fn step_file(steps : Array[String], names : Array[String]) -> String raise {
  let bodies = opened(steps).own_bodies()
  @step.write(
    names.mapi((i, name) => {
      guard! bodies[i].shape.brep is Some(brep)
      @step.Part::new(name, brep)
    }),
  )
}

///|
fn import_of(id : Int32, text : String, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Import\{id}\",\"type\":\"import\",\"file\":\"part.step\",\"step\":\{@json.Json::string(text).stringify()}\{more}}"
}

///|
fn two_boxes() -> String raise {
  step_file(
    [
      box(1, "0,0,0", "10 20 30", "new_body"),
      box(2, "50,0,0", "10 10 10", "new_body"),
    ],
    ["Block", "Block"],
  )
}

///|
fn sizes(model : @build.Model) -> Array[(String, Double)] raise {
  model.own_bodies().map(b => (b.name, volume(b).round()))
}

///|
/// The file as it is with surface models for its solids.
fn as_surfaces(text : String) -> String {
  text
  .split("\n")
  .map(line => {
    if line.find("=MANIFOLD_SOLID_BREP(") is Some(_) {
      let cut = line.rev_find("#").unwrap()
      let name = line.find("(").unwrap()
      let id = line.find("=").unwrap()
      "\{line[:id]}=SHELL_BASED_SURFACE_MODEL\{line[name:cut]}(\{line[cut:].to_owned().replace(old=");", new="));")}"
    } else {
      line.to_owned()
    }
  })
  .to_array()
  .join("\n")
  .replace_all(
    old="ADVANCED_BREP_SHAPE_REPRESENTATION",
    new="MANIFOLD_SURFACE_SHAPE_REPRESENTATION",
  )
}

///|
test "the bodies of a STEP file and their names" {
  let text = two_boxes()
  let model = opened([import_of(3, text, "")])
  made(model, 0)
  assert_eq(model.features()[0].notes, [])
  debug_inspect(
    sizes(model),
    content="[(\"Block\", 6000), (\"Block (2)\", 1000)]",
  )
  assert_eq(model.bodies()[0].faces.map(f => f.name), [
    "F3:face:0", "F3:face:1", "F3:face:2", "F3:face:3", "F3:face:4", "F3:face:5",
  ])
  // Names given, one of them empty, beside a body that has the name already.
  let model = opened([
    box(1, "0,90,0", "1 1 1", "new_body"),
    import_of(3, text, ",\"body_names\":[\" \",\"Body1\"]"),
  ])
  debug_inspect(
    sizes(model),
    content="[(\"Body1\", 1), (\"Block\", 6000), (\"Body1 (2)\", 1000)]",
  )
  // The first is left out: the other keeps its place, so its own name.
  let model = opened([
    import_of(3, text, ",\"body_names\":[\"A\",\"B\"],\"skip\":[0]"),
  ])
  debug_inspect(sizes(model), content="[(\"B\", 1000)]")
  // One body of the file.
  let model = opened([import_of(3, text, ",\"body_index\":1")])
  debug_inspect(sizes(model), content="[(\"Block\", 1000)]")
  let model = opened([import_of(3, text, ",\"body_index\":2")])
  inspect(
    reason(model, 0),
    content="invalid input: STEP body_index 2 is out of range: the file has 2 body slots",
  )
  // A name given to a body past the file's last is no other's.
  let model = opened([
    import_of(3, text, ",\"body_names\":[\"\",\"\",\"Block\"]"),
  ])
  debug_inspect(
    sizes(model),
    content="[(\"Block (2)\", 6000), (\"Block (3)\", 1000)]",
  )
}

///|
test "later steps find an imported body's faces and edges" {
  let text = step_file([box(1, "0,0,0", "10 20 30", "new_body")], ["Block"])
  let read = import_of(3, text, ",\"body_names\":[\"Body1\"]")
  let top = {
    let model = opened([read])
    let brep = model.own_bodies()[0].shape.brep.unwrap()
    let at = brep.faces.search_by(f => {
      f.loops.all(l => {
        l is Edges(edges~) &&
        edges.all(u => {
          brep.vertices[brep.edges[u.edge].vertices.0].point.z == 30
        })
      })
    })
    model.bodies()[0].faces[at.unwrap()].name
  }
  // (picked by its name: the point is on no face)
  let raised = face_step(
    4,
    "offset_face",
    [top],
    ["5,5,34"],
    ",\"distance\":\"2\"",
  )
  near(after([read, raised]), 6400.0)
  let hollow = face_step(5, "shell", [top], ["5,5,32"], ",\"thickness\":\"1\"")
  near(after([read, raised, hollow]), 6400.0 - 8.0 * 18.0 * 31.0)
  let rounded = "{\"id\":4,\"name\":\"Fillet\",\"type\":\"fillet\",\"radius\":\"2\",\"edges\":[[5,0,30]]}"
  near(after([read, rounded]), 6000.0 - 10.0 * (4.0 - 3.141592653589793))
}

///|
test "a file in the design's package" {
  let text = step_file([box(1, "0,0,0", "10 20 30", "new_body")], ["Block"])
  let name = "blobs/\{"0a".repeat(32)}.step"
  let step = "{\"id\":3,\"name\":\"I\",\"type\":\"import\",\"file\":\"a.step\",\"step_blob\":\"\{name}\"}"
  let package_ = (blobs : Array[(String, BytesView)]) => {
    let marker : Bytes = b"{\"format\":\"solidcraft-container/1\"}"
    @zip.write(
      [
        ("container.json", marker[:]),
        ("document.json", design([step])[:]),
        ..blobs,
      ],
    )
  }
  let bytes = package_([(name, @utf8.encode(text)[:])])
  let model = @build.Model::open(bytes)
  made(model, 0)
  debug_inspect(sizes(model), content="[(\"Block\", 6000)]")
  assert_eq(model.save(), bytes)
  let missing = "the bodies of the linked file a.step are not in this design: it was saved without them, and they have not been read from the file since; Update Links reads them"
  assert_eq(reason(@build.Model::open(package_([])), 0), missing)
  assert_eq(reason(opened([step]), 0), missing)
}

///|
test "a closed surface model is the solid it was read as, or a surface" {
  let text = as_surfaces(
    step_file([box(1, "0,0,0", "10 20 30", "new_body")], ["Block"]),
  )
  assert_true(text.contains("SHELL_BASED_SURFACE_MODEL"))
  let solid = opened([import_of(3, text, "")])
  made(solid, 0)
  debug_inspect(sizes(solid), content="[(\"Block\", 6000)]")
  assert_false(solid.own_bodies()[0].is_surface())
  let sheet = opened([import_of(3, text, ",\"closed_surface_models\":true")])
  made(sheet, 0)
  assert_true(sheet.own_bodies()[0].is_surface())
}

///|
test "an import that can't be read says why" {
  let why = (text, more) => reason(opened([import_of(3, text, more)]), 0)
  inspect(
    why("hello", ""),
    content="invalid input: not a STEP file (no ISO-10303-21 header)",
  )
  inspect(
    why("ISO-10303-21;\nHEADER;\nENDSEC;\nDATA;\n#1=;\nENDSEC;", ""),
    content="invalid input: STEP syntax error at line 5: expected a keyword",
  )
  inspect(
    why(
      "ISO-10303-21;\nHEADER;\nENDSEC;\nDATA;\nENDSEC;\nEND-ISO-10303-21;", "",
    ),
    content="the operation failed: STEP import: no bodies (the file declares no schema; it is read as far as it goes)",
  )
  inspect(
    why("x", ",\"records\":{\"bodies\":[]}"),
    content="Not rebuilt: an import that is no STEP file can't be rebuilt yet.",
  )
  inspect(
    why("x", ",\"records\":[\"{}\"]"),
    content="damaged design: `records` is no object",
  )
  let text = two_boxes()
  inspect(
    why(text, ",\"link_faces\":[[\"F1:+z\"]]"),
    content="Not rebuilt: the bodies of a linked design can't be rebuilt yet.",
  )
  inspect(
    why(text, ",\"skip\":[\"a\"]"),
    content="damaged design: `skip` is not a list of numbers",
  )
}

///|
test "bodies and faces the file has wrong" {
  // A solid without its shell: the other keeps its name and place.
  let text = two_boxes()
  let at = text.find("=MANIFOLD_SOLID_BREP(").unwrap()
  let shell = text[at:].find("#").unwrap() + at
  let end = text[shell:].find(")").unwrap() + shell
  let lost = "\{text[:shell]}#999999\{text[end:]}"
  let model = opened([import_of(3, lost, "")])
  assert_eq(model.features()[0].notes, [
    "solid 'Block': not imported: missing entity #999999",
  ])
  debug_inspect(sizes(model), content="[(\"Block\", 1000)]")
  // Named by its place among those that were read, as the names a design keeps are.
  let model = opened([import_of(3, lost, ",\"body_names\":[\"B\"]")])
  debug_inspect(sizes(model), content="[(\"B\", 1000)]")
  assert_eq(
    reason(opened([import_of(3, lost, ",\"body_index\":0")]), 0),
    "the operation failed: STEP body_index 0 could not be imported (solid 'Block': not imported: missing entity #999999)",
  )
  // A face without its surface: the rest of the body is a surface.
  let text = step_file([box(1, "0,0,0", "10 20 30", "new_body")], ["Block"])
  let at = text.find("=PLANE(").unwrap()
  let bad = "\{text[:at]}=PLANE('',#999999);\{text[at + text[at:].find("\n").unwrap():]}"
  let model = opened([import_of(3, bad, "")])
  let body = model.own_bodies()[0]
  assert_true(body.is_surface())
  assert_eq(body.not_final, ["Some of its faces can't be read from the file."])
  assert_eq(body.shape.faces.length(), 5)
  assert_true(
    model.features()[0].notes[0].has_prefix("solid 'Block': face #") &&
    model.features()[0].notes[0].contains(
      " not imported: excluded while recovering the remaining faces; solid 'Block': imported as surfaces: face #",
    ),
  )
}
