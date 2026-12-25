// The original's tests of Mirror Components (`crates/engine/src/cmd/occurrence_tests.rs`), with
// its numbers.

///|
/// A plate 40 × 20 × 5, symmetric about its own mid-planes, and an L bracket with a gusset at one
/// end, symmetric about none, placed off centre (`mirror_parts`).
fn plate_and_bracket() -> @build.Model raise {
  let block = (
    id : Int32,
    component : Int32,
    size : String,
    corner : String,
    more : String,
  ) => {
    "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"component\":\{component},\"corner\":[\{corner}],\{size},\{more}}"
  }
  let place = (id : Int32, component : Int32, name : String, at : String) => {
    "{\"id\":\{id},\"component\":\{component},\"parent\":0,\"name\":\"\{name}:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[\{at},1]],\"grounded\":false}"
  }
  let bracket = "\"operation\":\"join\",\"targets\":[\"Bracket\"]"
  let text = "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[{\"name\":\"reach\",\"expr\":\"40 mm\",\"unit\":\"mm\",\"model\":false},{\"name\":\"gap\",\"expr\":\"5 mm\",\"unit\":\"mm\",\"model\":false}]," +
    "\"components\":[{\"id\":10,\"name\":\"Plate\",\"parent\":0,\"identification_color_index\":0},{\"id\":20,\"name\":\"Bracket\",\"parent\":0,\"identification_color_index\":1}]," +
    "\"occurrences\":[\{place(11, 10, "Plate", "30,10,0")},\{place(21, 20, "Bracket", "30,-60,0")}]," +
    "\"features\":[" +
    block(
      1, 10, "\"length\":\"40\",\"width\":\"20\",\"height\":\"5\"", "0,0,0", "\"operation\":\"new_body\",\"body_names\":[\"Plate\"]",
    ) +
    "," +
    block(
      2, 20, "\"length\":\"reach\",\"width\":\"30\",\"height\":\"5\"", "0,0,0", "\"operation\":\"new_body\",\"body_names\":[\"Bracket\"]",
    ) +
    "," +
    block(
      3, 20, "\"length\":\"5\",\"width\":\"30\",\"height\":\"35\"", "0,0,0", bracket,
    ) +
    "," +
    block(
      4, 20, "\"length\":\"15\",\"width\":\"5\",\"height\":\"15\"", "5,0,5", bracket,
    ) +
    "],\"next_component_color_index\":2}"
  @build.Model::of(@design.Design::open(@utf8.encode(text)))
}

///|
/// The box around what one occurrence shows, in thousandths.
fn box_at(model : @build.Model, occurrence : UInt64) -> Array[Double] raise {
  let lo = [1.0e9, 1.0e9, 1.0e9]
  let hi = [-1.0e9, -1.0e9, -1.0e9]
  for b in model.bodies() {
    guard b.path.last() == Some(occurrence) && b.brep is Some(brep) else {
      continue
    }
    assert_eq(b.not_final, None)
    for v in brep.vertices {
      for i, x in [v.point.x, v.point.y, v.point.z] {
        lo[i] = Double::min(lo[i], x)
        hi[i] = Double::max(hi[i], x)
      }
    }
  }
  [..lo, ..hi].map(x => (x * 1000.0).round() / 1000.0 + 0.0)
}

///|
fn origin_plane(name : String) -> Json {
  { "type": "origin", "name": Json::string(name) }
}

///|
fn moved(model : @build.Model, id : UInt64, by : Array[Double]) -> Unit raise {
  @components.move_occurrence(model, id, {
    by: (by[0], by[1], by[2]),
    origin: (0, 0, 0),
    axis: (0, 0, 1),
    angle: 0,
  })
}

///|
test "a symmetric part is mirrored as another placement of itself" {
  let model = plate_and_bracket()
  let made = @components.mirror(model, [11], origin_plane("YZ"))
  assert_eq(made.map(m => (m.source, m.name, m.component, m.axis, m.feature)), [
    (11, "Plate:2", 10, 0, None),
  ])
  let image = made[0].occurrence
  // The plate spans x 30…70: its mirror image across YZ spans x −70…−30.
  assert_eq(box_at(model, image), [-70, 10, 0, -30, 30, 5])
  // It follows the plate when the plate moves.
  moved(model, 11, [10, 5, 0])
  assert_eq(box_at(model, image), [-80, 15, 0, -40, 35, 5])
  // It is placed by its source only.
  assert_eq(
    refused(() => {
      moved(model, image, [1, 0, 0]) catch {
        e => raise @timeline.Refused(@timeline.said(e))
      }
    }),
    "Plate:2 is placed as the mirror image of Plate:1: move Plate:1 instead",
  )
}

///|
test "a part that isn't symmetric is mirrored as an opposite hand" {
  let model = plate_and_bracket()
  let before = @utf8.decode(model.design.save())
  assert_eq(
    refused(() => ignore(@components.mirror(model, [21], origin_plane("YZ")))),
    "Bracket is not symmetric about its own X, Y or Z mid-plane, so another placement of it cannot show its mirror image: choose Opposite Hand (as: opposite_hand) for a new opposite-hand part, or give symmetry: X, Y or Z to place it anyway",
  )
  assert_eq(@utf8.decode(model.design.save()), before)
  let made = @components.mirror(model, [21], origin_plane("YZ"), opposite=true)
  assert_eq(made[0].name, "Bracket (mirror):1")
  let image = made[0].occurrence
  assert_eq(box_at(model, 21), [30, -60, 0, 70, -30, 35])
  assert_eq(box_at(model, image), [-70, -60, 0, -30, -30, 35])
  let step = model
    .features()
    .iter()
    .find_first(f => Some(f.id) == made[0].feature)
    .unwrap()
  assert_eq(step.component, made[0].component)
  // The source's features carry over; it follows the source when it moves.
  ignore(model.set_parameter("reach", "60 mm"))
  moved(model, 21, [0, 0, 10])
  assert_eq(box_at(model, image), [-90, -60, 10, -30, -30, 45])
  // Placed once, it no longer follows.
  let once = @components.mirror(
    model,
    [21],
    origin_plane("XZ"),
    opposite=true,
    follow=false,
  )
  assert_eq(once[0].name, "Bracket (mirror 2):1")
  moved(model, 21, [0, 0, 5])
  assert_eq(box_at(model, once[0].occurrence), [30, 30, 10, 90, 60, 45])
  assert_eq(box_at(model, image), [-90, -60, 15, -30, -30, 50])
}

///|
test "a part is mirrored across a picked face and follows it" {
  let model = plate_and_bracket()
  let plate = model.bodies().iter().find_first(b => b.path == [11]).unwrap()
  let end = plate.faces.search_by(f => f.name == "F1:+x").unwrap()
  let plane = model.plane_of_face(plate, end)
  let made = @components.mirror(model, [11], plane)
  let image = made[0].occurrence
  // Mirrored across its own end face the plate spans 70…110.
  assert_eq(box_at(model, image), [70, 10, 0, 110, 30, 5])
  moved(model, 11, [10, 0, 0])
  assert_eq(box_at(model, image), [80, 10, 0, 120, 30, 5])
}

///|
test "a mirror across a face finds it with a component active" {
  let model = plate_and_bracket()
  let plate = model.bodies().iter().find_first(b => b.path == [11]).unwrap()
  let end = plate.faces.search_by(f => f.name == "F1:+x").unwrap()
  // In the plate's own component it follows the plate.
  let own = model.plane_of_face(plate, end, frame=10, path=[11])
  let first = @components.mirror(model, [11], own, frame=10)[0].occurrence
  // Seen from the bracket's it keeps its place there.
  let beside = model.plane_of_face(plate, end, frame=20, path=[21])
  let second = @components.mirror(model, [11], beside, frame=20)[0].occurrence
  assert_eq(box_at(model, first), [70, 10, 0, 110, 30, 5])
  assert_eq(box_at(model, second), [70, 10, 0, 110, 30, 5])
  moved(model, 11, [10, 0, 0])
  assert_eq(box_at(model, first), [80, 10, 0, 120, 30, 5])
  assert_eq(box_at(model, second), [60, 10, 0, 100, 30, 5])
}

///|
test "a mirror plane follows a renamed parameter" {
  let model = plate_and_bracket()
  let plane : Json = {
    "type": "placed",
    "origin": ["gap", "0", "0"],
    "x_dir": [0, 1, 0],
    "y_dir": [0, 0, 1],
  }
  let made = @components.mirror(model, [11], plane)
  let image = made[0].occurrence
  assert_eq(box_at(model, image), [-60, 10, 0, -20, 30, 5])
  debug_inspect(
    model.design.parameter_users("gap"),
    content=(
      #|["mirror plane of Plate:2 (X)"]
    ),
  )
  ignore(model.design.rename_parameter("gap", "offset"))
  model.update()
  ignore(model.set_parameter("offset", "10 mm"))
  assert_eq(box_at(model, image), [-50, 10, 0, -10, 30, 5])
}

///|
test "a mirror of a mirror follows in one step" {
  let model = plate_and_bracket()
  let first = @components.mirror(model, [11], origin_plane("YZ"))
  let second = @components.mirror(
    model,
    [first[0].occurrence],
    origin_plane("XZ"),
  )
  moved(model, 11, [10, 5, 0])
  assert_eq(box_at(model, second[0].occurrence), [-80, -35, 0, -40, -15, 5])
}

///|
test "what can't be mirrored is refused, and nothing changes" {
  let model = plate_and_bracket()
  let before = @utf8.decode(model.design.save())
  let said = []
  for ask in [([] : Array[UInt64]), [99]] {
    said.push(
      refused(() => ignore(@components.mirror(model, ask, origin_plane("YZ")))),
    )
  }
  said.push(
    refused(() => {
      ignore(@components.mirror(model, [11], origin_plane("Nowhere")))
    }),
  )
  debug_inspect(
    said,
    content=(
      #|[
      #|  "`components` must list 1…1000 component or occurrence names",
      #|  "no component or occurrence `99`",
      #|  "unknown plane `Nowhere`",
      #|]
    ),
  )
  assert_eq(@utf8.decode(model.design.save()), before)
  // Told which axis, a part that isn't symmetric is placed all the same.
  let forced = @components.mirror(model, [21], origin_plane("YZ"), along=0)
  assert_eq((forced[0].name, forced[0].axis), ("Bracket:2", 0))
}

///|
test "a part inside a component placed twice isn't mirrored by guesswork" {
  let model = nested()
  ignore(@components.copy_occurrence(model, @components.Active::design(), 21))
  assert_eq(
    refused(() => ignore(@components.mirror(model, [31], origin_plane("YZ")))),
    "Inner:1 is inside a component placed more than once: mirror that component instead",
  )
}
