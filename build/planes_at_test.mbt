// Where a plane saved outside a design's steps lies after the design has changed.

///|
let on_the_top : Json = {
  "type": "face",
  "plane": { "origin": [0, 0, 20], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0] },
  "at": [15, 10, 20],
  "name": "F1:+z",
  "anchor": {
    "author_path": [],
    "component": 0,
    "coordinates": [0, 0],
    "x_axis": [1, 0],
    "path": [],
    "target": {
      "body": "P",
      "certificate": { "kind": "lineage" },
      "name": "F1:+z",
      "origin_feature": 1,
      "point": [15, 10, 20],
    },
  },
}

///|
fn box_of_height(steps : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":9,"params":[{"name":"h","expr":"20 mm","unit":"mm"}],"features":[
        #|{"id":1,"name":"S1","type":"box","corner":[0,0,0],"length":"30","width":"20","height":"h","operation":"new_body","body_names":["P"],"suppressed":false}STEPS]}
      ).replace(old="STEPS", new=steps),
    ),
  )
}

///|
test "a plane on a face goes with it" {
  let model = box_of_height("")
  guard! model.plane_at(on_the_top) is Ok((plane, false))
  assert_true((plane.origin.z - 20.0).abs() < 1.0e-9)
  model.design.set_parameter("h", "26 mm") |> ignore
  model.update()
  guard! model.plane_at(on_the_top) is Ok((plane, false))
  assert_true((plane.origin.z - 26.0).abs() < 1.0e-9)
  assert_true((plane.x.x - 1.0).abs() < 1.0e-9)
  assert_true((plane.y.y - 1.0).abs() < 1.0e-9)
}

///|
test "origin planes, and planes that can't be read" {
  let model = box_of_height("")
  guard! model.plane_at({ "type": "origin", "name": "XY" })
    is Ok((plane, false))
  assert_true(plane.origin.z.abs() < 1.0e-12)
  assert_true(model.plane_at({ "type": "origin" }) is Err(_))
  assert_true(
    model.plane_at({ "type": "construction", "feature": 77 }) is Err(_),
  )
  assert_true(model.plane_at(Json::null()) is Err(_))
  assert_true(model.plane_at("top") is Err(_))
}

///|
test "a plane on a face that is gone stays, and says so" {
  let model = box_of_height(
    ",{\"id\":2,\"name\":\"S2\",\"type\":\"box\",\"corner\":[-1,-1,12],\"length\":\"40\",\"width\":\"40\",\"height\":\"40\",\"operation\":\"cut\",\"suppressed\":false}",
  )
  guard! model.features()[1].reason() is None
  guard! model.plane_at(on_the_top) is Ok((plane, true))
  assert_true((plane.origin.z - 20.0).abs() < 1.0e-9)
}

///|
test "a face saved without an anchor isn't followed" {
  let model = box_of_height("")
  model.design.set_parameter("h", "26 mm") |> ignore
  model.update()
  guard! model.plane_at({
      "type": "face",
      "plane": { "origin": [0, 0, 20], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0] },
      "at": [15, 10, 20],
      "name": "F1:+z",
    })
    is Ok((plane, false))
  assert_true((plane.origin.z - 20.0).abs() < 1.0e-9)
}
