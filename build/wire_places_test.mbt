// 3D curves held to planes of the model, after the model has changed.

///|
/// A box as high as `h`, a plane at `h` + 5, and a 3D sketch: 40 along x, and from there to a point
/// 10 along y held to `plane`; with a round pipe 6 across along both.
fn held_pipe(plane : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"t","units":"mm","next_id":5,"params":[{"name":"h","expr":"20 mm","unit":"mm"}],"features":[
        #|{"id":1,"name":"Box1","type":"box","corner":[0,0,0],"length":"70","width":"40","height":"h","operation":"new_body","body_names":["Box"],"suppressed":false},
        #|{"id":2,"name":"Above","type":"construction_plane","plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"h+5"},"suppressed":false},
        #|{"id":3,"name":"Path","type":"sketch","plane":{"type":"origin","name":"XY"},"suppressed":false,"sketch":{"points":[],"curves":[],"constraints":[],"counters":{},"wires_joined":true,
        #|"wires":[{"id":"w1","space":"component","fit":[[0,0,0],[40,0,0]],"pts":[[0,0,0],[40,0,0]]},{"id":"w2","space":"component","fit":[[40,0,0],[40,10,HIGH]],"pts":[[40,0,0],[40,10,HIGH]]}],
        #|"wire_constraints":[{"id":"k1","type":"coincident","a":{"wire":"w1","index":1},"b":{"wire":"w2","index":0}},{"id":"k2","type":"on_plane","p":{"wire":"w2","index":1},"plane":PLANE},{"id":"k3","type":"fix","p":{"wire":"w1","index":1},"at":[40,0,0]}]}},
        #|{"id":4,"name":"Pipe1","type":"pipe","path_sketch":3,"path":["w1","w2"],"diameter":"6","operation":"new_body","body_names":["Pipe"],"suppressed":false}]}
      )
      .replace(old="PLANE", new=plane)
      .replace_all(
        old="HIGH",
        new=if plane.contains("face") { "20" } else { "25" },
      ),
    ),
  )
}

///|
/// The pipe is as long as with its end at this height.
fn pipe_ends_at(model : @build.Model, z : Double) -> Unit raise {
  let volume = kept_volume(model, "Pipe")
  let length = 40.0 + (100.0 + z * z).sqrt()
  assert_true((volume - 9.0 * 3.141592653589793 * length).abs() < 1.0e-5)
}

///|
test "a 3D curve goes with the construction plane it is held to" {
  let model = held_pipe(
    "{\"source\":{\"type\":\"construction_plane\",\"feature\":2}}",
  )
  pipe_ends_at(model, 25)
  model.design.set_parameter("h", "26 mm") |> ignore
  model.update()
  pipe_ends_at(model, 31)
}

///|
test "a 3D curve goes with the face it is held to" {
  let model = held_pipe(
    "{\"source\":{\"type\":\"face\",\"body\":\"Box\",\"at\":[30,10,20]},\"face_name\":\"F1:+z\"}",
  )
  pipe_ends_at(model, 20)
  model.design.set_parameter("h", "26 mm") |> ignore
  model.update()
  pipe_ends_at(model, 26)
}

///|
test "a 3D curve held to a face that is gone stays, and that is told" {
  let model = held_pipe(
    "{\"source\":{\"type\":\"face\",\"body\":\"Box\",\"at\":[30,10,20]},\"face_name\":\"F1:+z\"}",
  )
  model.design.suppress_feature(1, true)
  model.update()
  pipe_ends_at(model, 20)
  guard! model.features().iter().find_first(f => f.name == "Path") is Some(path)
  assert_true(
    path.notes.any(n => n.contains("its 3D curves are drawn as they were saved")),
  )
}
