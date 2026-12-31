// The names version 21 gave the walls of a pocket cut partway into a sheet, the other way round
// than SolidCraft: a step with a point beside such a name finds the wall it was made on, and says
// so; the names of SolidCraft are found without a word.

///|
/// A sheet with a pocket (x 10 to 16, y 12 to 20, 1 deep), and `more`.
fn pocketed_plate(more : String) -> Model raise {
  let steps =
    #|{"id":1,"name":"Box","type":"box","corner":[0,0,0],"length":"40","width":"30","height":"2","operation":"new_body","body_names":["Plate"]},{"id":2,"name":"Convert","type":"sheet_convert","body":"Plate","face":[20,15,2],"face_names":["F1:+z"]},{"id":3,"name":"Pocket","type":"box","corner":[10,12,1],"length":"6","width":"8","height":"5","operation":"cut"}
  Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"p\",\"units\":\"mm\",\"params\":[],\"features\":[\{steps},\{more}],\"next_id\":20}",
    ),
  )
}

///|
/// A step that makes nothing.
let empty_sketch = "{\"id\":4,\"name\":\"S\",\"type\":\"sketch\",\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true}],\"curves\":[]}}"

///|
/// Where the middle of a pin on the wall at `at` is, and what the sketch below it says.
fn pin_on_wall(
  name : String,
  at : String,
) -> (@values.Vec3, Array[String]) raise {
  let model = pocketed_plate(
    "{\"id\":4,\"name\":\"On\",\"type\":\"sketch\",\"plane\":{\"type\":\"face\",\"plane\":{\"origin\":\{at},\"x_dir\":[0,0,1],\"y_dir\":[0,1,0]},\"at\":\{at},\"name\":\"\{name}\",\"body\":\"Plate\"},\"sketch\":{\"constraints\":[],\"counters\":{},\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true}],\"curves\":[{\"id\":\"o\",\"type\":\"circle\",\"c\":0,\"r\":0.2,\"construction\":false}]}},{\"id\":5,\"name\":\"Pin\",\"body_names\":[\"Pin\"],\"type\":\"extrude\",\"sketch\":4,\"profiles\":{\"type\":\"all\"},\"extent\":{\"distance\":\"0.5\",\"convention\":\"total_distance\",\"direction\":\"positive\"},\"operation\":\"new_body\"}",
  )
  for f in model.features() {
    if f.reason() is Some(why) {
      fail(why)
    }
  }
  guard! model.own_bodies().iter().find_first(b => b.name == "Pin")
    is Some({ shape: { brep: Some(pin), .. }, .. })
  (@tess.measure(pin).centre, model.features()[3].notes)
}

///|
test "a sketch on a pocket's wall by its name of version 21" {
  let (now, quiet) = pin_on_wall("F3:-x", "[16,16,1.5]")
  assert_true((now.x - 16.0).abs() < 0.3)
  assert_eq(quiet, [])
  let (then, said) = pin_on_wall("F3:+x", "[16,16,1.5]")
  assert_true((then - now).len() < 1.0e-9)
  assert_eq(said, [
    "face `F3:+x` was found by geometry, not exact history; check it",
  ])
}

///|
test "moving a pocket's wall by its name of version 21" {
  let moved = (name : String) => {
    let model = pocketed_plate(
      "{\"id\":4,\"name\":\"Move\",\"type\":\"offset_face\",\"faces\":[[16,16,1.5]],\"face_names\":[\"\{name}\"],\"distance\":\"0.25\"}",
    )
    assert_true(model.features()[3].reason() is None)
    guard! model.own_bodies() is [{ shape: { brep: Some(body), .. }, .. }]
    (
      @tess.measure(body),
      model.features()[3].notes.filter(n => n.contains("found by geometry")),
    )
  }
  let (now, quiet) = moved("F3:-x")
  let (then, said) = moved("F3:+x")
  assert_eq(quiet, [])
  assert_eq(said, [
    "face `F3:+x` was found by geometry, not exact history; check it",
  ])
  assert_true((then.centre - now.centre).len() < 1.0e-9)
  // 2 mm3 more at x = 15.875, not at the other wall; the sheet is 2.5 thick.
  assert_true((now.volume - 2954.0).abs() < 1.0e-6)
  let x = (3000.0 * 20.0 - 48.0 * 13.0 + 2.0 * 15.875) / 2954.0
  assert_true((now.centre.x - x).abs() < 1.0e-6)
}

///|
test "what version 21 called by a name" {
  guard! pocketed_plate(empty_sketch).own_bodies() is [plate]
  guard! plate.named_edges() is Some(edges)
  let list : Array[(String, Array[String])] = [
    ("F3:+x", ["F3:-x"]),
    ("F3:-y", ["F3:+y"]),
    ("F3:+y|F3:-x", ["F3:+x|F3:-y"]),
    ("F1:+z|F3:+x", ["F1:+z|F3:-x"]),
    ("F1:+z", []),
    ("F9:+x", []),
  ]
  for pair in list {
    assert_eq(edges.named_until_21(pair.0), pair.1)
  }
}

///|
test "the faces of a flange on a converted plate by their names of version 21" {
  assert_eq(without_converted_walls("F9:top:F4:side(F3:+x|F3:+z)"), "F9:top")
  assert_eq(
    without_converted_walls(
      "F12:past1:F9:bend.end1:F4:side(F3:+x|F3:+z)|F9:far:F4:side(F3:+x|F3:+z)",
    ),
    "F12:past1:F9:bend.end1|F9:far",
  )
  // The wall itself, and a name that breaks off.
  for name in ["F4:side(F3:+x|F3:+z)", "F9:top:F4:side(F3:+x|"] {
    assert_eq(without_converted_walls(name), name)
  }
}

///|
test "the names of version 21 on a flange and below a sheet, folded and flat" {
  let steps =
    #|{"id":1,"name":"Plate","type":"box","corner":[0,0,0],"length":"60","width":"40","height":"2","operation":"new_body","body_names":["P"]},{"id":2,"name":"Conv","type":"sheet_convert","body":"P","face":[30,20,2]},{"id":3,"name":"F","type":"sheet_flange","edges":[[60,20,0]],"height":"20","angle":"90 deg","position":"inside"},{"id":6,"name":"B6","type":"box","corner":[35,22,-4],"length":"6","width":"4","height":"5","operation":"cut"},{"id":8,"name":"B8","type":"box","corner":[59.2,8,-14],"length":"5","width":"4","height":"4","operation":"cut"}
  let unfold =
    #|,{"id":20,"name":"U","type":"sheet_unfold","body":"P"}
  // The pocket's wall and where version 21 had it, as folded and as flat.
  let walls = [
    ("F6:+y", @values.vec3(39.0, 26.0, 0.0), @values.vec3(39.0, 26.0, 0.0)),
    ("F6:-x", @values.vec3(35.0, 24.0, 0.0), @values.vec3(35.0, 24.0, 0.0)),
    ("F8:+y", @values.vec3(59.5, 12.0, -12.0), @values.vec3(69.7, 12.0, 1.5)),
    ("F8:-y", @values.vec3(59.5, 8.0, -12.0), @values.vec3(69.7, 8.0, 1.5)),
    (
      "F3:far:F2:side(F1:+x|F1:+z)",
      @values.vec3(59.0, 20.0, -18.0),
      @values.vec3(75.654866776, 20.0, 1.0),
    ),
  ]
  for more in ["", unfold] {
    let model = Model::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"params\":[],\"features\":[\{steps}\{more}],\"next_id\":30}",
      ),
    )
    assert_true(model.features().all(f => f.reason() is None))
    guard! model.own_bodies() is [sheet]
    guard! sheet.named_edges() is Some(names) && sheet.shape.brep is Some(brep)
    for wall in walls {
      let far = face_distances(brep, if more == "" { wall.1 } else { wall.2 })
      let here = []
      for i, d in far {
        if d < 1.0e-6 {
          here.push(sheet.shape.faces[i].name)
        }
      }
      assert_true(here.length() == 1 && here[0] != wall.0)
      assert_eq(names.named_until_21(wall.0), here)
    }
  }
}

///|
test "a joint midway to a pocket's wall by its name of version 21" {
  let seats = pocketed_plate(empty_sketch).seats()
  let wall = (name : String, x : Double) => {
    let patch = seats.wall(0, { pick: @values.vec3(x, 16.0, 1.5), face: name, })
    patch.wall_plane(name).0.x
  }
  assert_eq(wall("F3:-x", 16.0), 16.0)
  assert_eq(wall("F3:+x", 16.0), 16.0)
  assert_eq(wall("F3:+x", 10.0), 10.0)
  // On neither, the name alone doesn't tell.
  let read = try wall("F3:+x", 13.0) catch {
    NotCovered(_) => "refused"
    _ => "failed"
  } noraise {
    _ => "taken"
  }
  assert_eq(read, "refused")
}
