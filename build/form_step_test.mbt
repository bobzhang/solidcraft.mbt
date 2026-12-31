// Finished Forms in designs. Ported from the tests of `crates/engine/src/cmd/forms_prototype.rs`.

///|
fn stock(id : Int32, name : String, corner : String, height : String) -> String {
  step_of(
    id,
    "box",
    "\"corner\":\{corner},\"length\":\"1\",\"width\":\"1\",\"height\":\"\{height}\",\"operation\":\"new_body\",\"body_names\":[\"\{name}\"]",
  )
}

///|
/// A Form as Finish saves it.
fn form_step(
  id : Int32,
  parameters : @forms.Parameters,
  operation : String,
  targets : Array[String],
) -> String raise {
  let form = @forms.Form::new(@forms.Definition::of(parameters))
  let fields = @formsteps.step_fields(
    @formsteps.finish(form)[0].definition,
    operation~,
    targets~,
  )
  let text = Json::object(fields).stringify()
  step_of(id, "form", text[1:text.length() - 1].to_owned())
}

///|
fn cube_form(size : Double, n : Int32) -> @forms.Parameters {
  @forms.Parameters::new(
    "box",
    dimensions=(size, size, size),
    segments=(n, n, n),
  )
}

///|
test "a finished Form is a body of its own" {
  let model = opened([form_step(1, cube_form(10, 1), "new_body", [])])
  made(model, 0)
  guard model.own_bodies() is [body] && body.shape.brep is Some(brep) else {
    fail("no body")
  }
  assert_eq(brep.faces.length(), 6)
  assert_true(@tess.measure(brep).volume > 0)
}

///|
test "a Form that misses what it cuts stays a body of its own" {
  let model = opened([
    stock(1, "Stock", "[40,40,40]", "10"),
    form_step(2, cube_form(8, 1), "cut", ["Stock"]),
  ])
  made(model, 1)
  assert_eq(model.own_bodies().length(), 2)
  assert_eq(model.own_bodies()[0].name, "Stock")
  let notes = model.features()[1].notes
  assert_true(notes.any(n => n.contains("Form kept separately")))
}

///|
test "a Form can cut the whole of its target away" {
  let model = opened([
    stock(1, "Stock", "[-0.5,-0.5,-0.5]", "1"),
    form_step(2, cube_form(20, 1), "cut", ["Stock"]),
  ])
  made(model, 1)
  assert_eq(model.own_bodies().length(), 0)
  assert_eq(model.features()[1].notes, ["the cut removes all of `Stock`"])
}

///|
test "a Form cuts several solids" {
  let model = opened([
    stock(1, "Left", "[-3,0.6,-12]", "10"),
    stock(2, "Right", "[2,0.6,-12]", "10"),
    form_step(3, cube_form(12, 2), "cut", ["Left", "Right"]),
  ])
  made(model, 2)
  assert_eq(model.features()[2].notes, [])
  assert_eq(model.own_bodies().map(b => b.name), ["Left", "Right"])
  for body in model.own_bodies() {
    guard body.shape.brep is Some(brep) else { fail("no body") }
    let volume = @tess.measure(brep).volume
    assert_true(volume > 0 && volume < 10)
  }
}

///|
test "an open Form joins nothing" {
  let sheet = @forms.Parameters::new(
    "plane",
    dimensions=(8, 8, 8),
    segments=(1, 1, 1),
  )
  let model = opened([
    stock(1, "Stock", "[0,0,0]", "10"),
    form_step(2, sheet, "join", ["Stock"]),
  ])
  made(model, 1)
  assert_eq(model.own_bodies().length(), 2)
  assert_eq(model.features()[1].notes, [
    "Open Form kept separately; match a face or thicken it before combining",
  ])
}

///|
/// A bar bent into a loop that runs through itself at (0, 50, 0).
fn looped_bar() -> @forms.Definition raise {
  let bar = @forms.Parameters::new(
    "box",
    dimensions=(2, 8, 8),
    segments=(16, 1, 1),
  )
  let definition = @forms.Definition::of(bar)
  let points = definition.cage.points.map(p => {
    let s = p.x
    let along = @values.vec3(3 * s * s - 0.5, 2 * s, 0)
    let length = @det.hypot(along.x, along.y)
    @values.vec3(
      100 * s * (s * s - 0.5) - along.y / length * p.y,
      100 * s * s + along.x / length * p.y,
      p.z,
    )
  })
  { ..definition, cage: { ..definition.cage, points, }, }
}

///|
test "a Form that crosses itself is not cut from what it crosses itself in" {
  let steps = (corner : String) => {
    let fields = @formsteps.step_fields(looped_bar(), operation="cut", targets=[
      "Stock",
    ])
    let text = Json::object(fields).stringify()
    opened([
      step_of(
        1,
        "box",
        "\"corner\":\{corner},\"length\":\"30\",\"width\":\"30\",\"height\":\"30\",\"operation\":\"new_body\",\"body_names\":[\"Stock\"]",
      ),
      step_of(2, "form", text[1:text.length() - 1].to_owned()),
    ])
  }
  let model = steps("[-15,35,-15]")
  made(model, 1)
  assert_eq(model.own_bodies().map(b => b.name), ["Stock", "Body1"])
  assert_true(
    model.features()[1].notes[0].has_prefix(
      "Form kept separately: the Form crosses itself: its faces ",
    ),
  )
  // Away from there it cuts as any other.
  let model = steps("[-15,-20,-15]")
  made(model, 1)
  guard model.features()[1].notes is [note] else { fail("one note") }
  assert_true(note.has_prefix("the Form crosses itself: its faces "))
  assert_eq(model.own_bodies().map(b => b.name), ["Stock"])
}

///|
/// A bar cut by a Form (recorded from SolidCraft), whose patches are cut into pieces that lie almost
/// level; a face of one, picked by its name and its place there, is offset.
let picked_piece : String =
  #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 10, "params": [], "features": [{"id": 1, "name": "B1", "type": "box", "suppressed": false, "corner": [-9.92, 15.68, 19.23], "length": "28.23", "width": "10.28", "height": "9.35", "operation": "new_body", "body_names": ["Stock"]}, {"id": 2, "name": "F2", "type": "form", "suppressed": false, "definition": {"cage": {"points": [[-19.09, 10.440000000000001, 16.61], [0.9100000000000001, 10.440000000000001, 16.61], [0.9100000000000001, 20.44, 16.61], [-19.09, 20.44, 16.61], [20.91, 10.440000000000001, 16.61], [20.91, 20.44, 16.61], [0.9100000000000001, 30.44, 16.61], [-19.09, 30.44, 16.61], [20.91, 30.44, 16.61], [-20.050000000000004, 19.885, 32.51], [-0.050000000000004485, 19.885, 32.51], [-0.050000000000004485, 29.885, 32.51], [-20.050000000000004, 29.885, 32.51], [19.949999999999996, 19.885, 32.51], [19.949999999999996, 29.885, 32.51], [0.22839999999999694, 20.04595, 27.898999999999997], [-19.771600000000003, 20.04595, 27.898999999999997], [20.228399999999997, 20.04595, 27.898999999999997], [0.22839999999999694, 30.04595, 27.898999999999997], [-19.771600000000003, 30.04595, 27.898999999999997], [20.228399999999997, 30.04595, 27.898999999999997]], "faces": [[0, 1, 2, 3], [1, 4, 5, 2], [9, 10, 11, 12], [10, 13, 14, 11], [2, 15, 16, 3], [15, 10, 9, 16], [5, 17, 15, 2], [17, 13, 10, 15], [3, 16, 19, 7], [16, 9, 12, 19], [8, 20, 17, 5], [20, 14, 13, 17], [7, 19, 18, 6], [19, 12, 11, 18], [6, 18, 20, 8], [18, 11, 14, 20]], "edge_creases": [{"edge": [3, 7], "sharpness": 1}, {"edge": [6, 7], "sharpness": 1}], "vertex_creases": [{"sharpness": 1, "vertex": 11}, {"sharpness": 0.71, "vertex": 18}]}, "parameters": {"kind": "box", "dimensions": [20, 20, 20], "segments": [2, 2, 2], "radii": [20, 5], "path": []}}, "tolerance": "0.05 mm", "operation": "cut", "targets": ["Stock"]}, {"id": 3, "name": "O3", "type": "surface_offset", "suppressed": false, "faces": [[-13.410766347455434, 17.687330692938822, 17.12941433869007]], "distance": "1", "face_names": ["F2:FormPatch1#29"], "body": "Body1", "stays_surface": true, "body_names": ["T"]}]}

///|
test "a piece of a Form's patch is the one picked, though its number is another's" {
  let model = @build.Model::open(@utf8.encode(picked_piece))
  let offset = model.features()[2]
  assert_true(offset.reason() is None)
  assert_true(
    offset.notes.any(n => n.contains("was found by geometry")) &&
    offset.notes.any(n => n.contains("in SolidCraft it may be another one")),
  )
  guard model.own_bodies().filter(b => b.name == "T") is [made] &&
    made.shape.brep is Some(brep) else {
    fail("an offset face")
  }
  // As SolidCraft measures it; that of the piece with the other number is 0.7918.
  assert_true((@tess.measure(brep).area - 1.1625).abs() < 1.0e-3)
}

///|
/// Half a ring cut off by a flat Form through its axis (recorded from SolidCraft): two round pieces
/// of one patch, as far apart along X as along Y, the rim of one picked and filleted.
let picked_rim : String =
  #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 20, "params": [], "features": [{"id": 1, "name": "S1", "suppressed": false, "type": "sketch", "plane": {"type": "origin", "name": "XZ"}, "sketch": {"constraints": [], "counters": {}, "points": [{"id": "c", "pos": [20, 0], "fixed": false}], "curves": [{"id": "c1", "type": "circle", "c": 0, "r": 5, "construction": false}]}}, {"id": 5, "name": "R3", "type": "revolve", "suppressed": false, "sketch": 1, "profiles": {"type": "all"}, "axis": {"type": "sketch_axis", "axis": "Y"}, "angle": "360", "operation": "new_body", "body_names": ["Stock"]}, {"id": 2, "name": "F2", "type": "form", "suppressed": false, "definition": {"cage": {"points": [[-42.42640687119285, 42.42640687119285, -20], [0.0, 84.8528137423857, -20], [84.8528137423857, 0.0, -20], [42.42640687119285, -42.42640687119285, -20], [-42.42640687119285, 42.42640687119285, 20], [0.0, 84.8528137423857, 20], [84.8528137423857, 0.0, 20], [42.42640687119285, -42.42640687119285, 20]], "faces": [[0, 1, 2, 3], [7, 6, 5, 4], [1, 0, 4, 5], [2, 1, 5, 6], [3, 2, 6, 7], [0, 3, 7, 4]], "edge_creases": [{"edge": [0, 1], "sharpness": 10.0}, {"edge": [0, 3], "sharpness": 10.0}, {"edge": [0, 4], "sharpness": 10.0}, {"edge": [1, 2], "sharpness": 10.0}, {"edge": [1, 5], "sharpness": 10.0}, {"edge": [2, 3], "sharpness": 10.0}, {"edge": [2, 6], "sharpness": 10.0}, {"edge": [3, 7], "sharpness": 10.0}, {"edge": [4, 5], "sharpness": 10.0}, {"edge": [4, 7], "sharpness": 10.0}, {"edge": [5, 6], "sharpness": 10.0}, {"edge": [6, 7], "sharpness": 10.0}], "vertex_creases": [{"vertex": 0, "sharpness": 10.0}, {"vertex": 1, "sharpness": 10.0}, {"vertex": 2, "sharpness": 10.0}, {"vertex": 3, "sharpness": 10.0}, {"vertex": 4, "sharpness": 10.0}, {"vertex": 5, "sharpness": 10.0}, {"vertex": 6, "sharpness": 10.0}, {"vertex": 7, "sharpness": 10.0}]}, "parameters": {"kind": "box", "dimensions": [60, 60, 40], "segments": [1, 1, 1]}}, "tolerance": "0.05 mm", "operation": "intersect", "targets": ["Stock"]}, {"id": 7, "name": "C3", "type": "fillet", "suppressed": false, "edges": [[10.606601717798211, -10.60660171779821, 3.9937129123714484e-09]], "edge_names": ["F2:FormPatch6#1|F5:side:c1#1"], "tangent_chain": false, "radius": "0.5"}]}

///|
test "an edge of a Form's piece is the one picked, though its number is another's" {
  let model = @build.Model::open(@utf8.encode(picked_rim))
  let fillet = model.features()[3]
  assert_true(fillet.reason() is None)
  assert_true(fillet.notes.any(n => n.contains("was found by geometry")))
  guard model.own_bodies() is [body] && body.shape.brep is Some(brep) else {
    fail("one body")
  }
  let size = @tess.measure(brep)
  // As SolidCraft measures it, which rounds the rim at the right too.
  assert_true((size.volume - 4933.161323777704).abs() < 1.0e-6)
  assert_true((size.area - 2124.1698862398903).abs() < 1.0e-4)
  guard body.shape.faces.search_by(n => n.name.contains("blend")) is Some(i) else {
    fail("a fillet")
  }
  assert_true(@tess.face_centre(brep, i).1.x > 0)
}
