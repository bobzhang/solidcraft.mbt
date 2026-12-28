// Names that bodies keep when a step before them is left out.

///|
/// A cylinder that is cut and offset, its mirror image, and a pattern of it.
fn mirrored_and_repeated() -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"c","units":"mm","next_id":6,"params":[],"features":[
        #|{"id":1,"name":"Cylinder1","suppressed":false,"body_names":["Body1"],"param_names":["d1","d2"],"type":"cylinder","base":[15.0,11.5,0.0],"axis":[0.0,0.0,1.0],"radius":"11.5","height":"9","operation":"new_body"},
        #|{"id":2,"name":"Cone1","suppressed":false,"param_names":["d3","d4","d5"],"name_kept_by":[],"type":"cone","base":[30.0,0.5,4.0],"axis":[0.0,0.0,1.0],"radius":"8","top_radius":"2.5","height":"8.5","operation":"cut"},
        #|{"id":3,"name":"OffsetFace1","suppressed":false,"param_names":["d6"],"face_names":["F1:side"],"piece_face_names":true,"type":"offset_face","faces":[[19.57931645711263,22.0343500773112,3.6215738455454507]],"distance":"2","body":"Body1"},
        #|{"id":4,"name":"Mirror1","suppressed":false,"body_names":["Body1 (2)"],"type":"mirror","features":[],"plane":{"type":"origin","name":"YZ"},"bodies":["Body1"]},
        #|{"id":5,"name":"RectangularPattern1","suppressed":false,"param_names":["d7","d8"],"type":"pattern","features":[],"pattern":{"type":"rectangular","dir1":[1.0,0.0,0.0],"count1":"2","spacing1":"27"},"bodies":["Body1"],"blend_copies_together":true}
        #|]}
      ),
    ),
  )
}

///|
fn body_names_of(model : @build.Model) -> Array[String] {
  model.own_bodies().iter().map(b => b.name).collect()
}

///|
test "a copy keeps its name when the copy before it is left out" {
  let model = mirrored_and_repeated()
  let names = ["Body1", "Body1 (2)", "Body1 (3)"]
  @debug.assert_eq(body_names_of(model), names)
  assert_true(model.keep_names())
  model.update()
  @debug.assert_eq(body_names_of(model), names)
  assert_true(!model.keep_names())
  model.design.suppress_feature(4, true)
  model.update()
  @debug.assert_eq(body_names_of(model), ["Body1", "Body1 (3)"])
  model.design.suppress_feature(4, false)
  model.update()
  @debug.assert_eq(body_names_of(model), names)
}

///|
test "names after a step that can't be rebuilt aren't written down" {
  let model = mirrored_and_repeated()
  let text = @utf8.decode_lossy(model.save())
  let text = text.replace(
    old="\"type\":\"offset_face\"",
    new="\"type\":\"no_such_step\"",
  )
  let model = @build.Model::open(@utf8.encode(text))
  assert_true(model.features()[2].reason() is Some(_))
  assert_true(!model.keep_names())
}

///|
/// The names of the members and that every step is built are as SolidCraft 0.70.0 has them.
test "the members of a frame keep their names while the frame is left out" {
  let text =
    #|{"format":"solidcraft/99","name":"c","units":"mm","params":[],"next_id":5,"next_component_color_index":0,"features":[
    #|{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"custom","plane":{"origin":[0.0,0.0,0.0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,0.0,1.0]}},"sketch":{"points":[{"id":"origin","pos":[0.0,0.0],"fixed":true},{"id":"p1","pos":[0.0,0.0],"fixed":false},{"id":"p2","pos":[0.0,160.0],"fixed":false},{"id":"p3","pos":[140.0,240.0],"fixed":false},{"id":"p4","pos":[280.0,160.0],"fixed":false},{"id":"p5","pos":[280.0,0.0],"fixed":false}],"curves":[{"id":"c1","type":"line","a":1,"b":2,"construction":false},{"id":"c2","type":"line","a":2,"b":3,"construction":false},{"id":"c3","type":"line","a":3,"b":4,"construction":false},{"id":"c4","type":"line","a":4,"b":5,"construction":false}],"constraints":[],"counters":{"a":99,"c":99,"l":99,"p":6}}},
    #|{"id":2,"name":"S2","suppressed":false,"param_names":["d1"],"section_face_order":true,"type":"frame_member","path_sketch":1,"profile":{"source":"library","profile":{"kind":"round_bar","diameter":"32.7"}},"anchor":"centroid","up":"Y"},
    #|{"id":3,"name":"S3","suppressed":false,"body_names":["Plate2"],"param_names":["d2","d3","d4","d5","d6","d7","d8","d9","d10","d11"],"type":"frame_plate","plane":{"type":"face","plane":{"origin":[274.12649930986225,-9.185674227653967,0.0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,-1.0,0.0]},"at":[274.12649930986225,-9.185674227653967,0.0],"name":"F2:c4:face:2","anchor":{"target":{"body":"Round Bar 32.7 (4)","origin_feature":2,"name":"F2:c4:face:2","point":[274.12649930986225,-9.185674227653967,0.0],"certificate":{"kind":"lineage"}},"component":0,"path":[],"author_path":[],"coordinates":[0.0,0.0],"x_axis":[1.0,0.0]}},"member":{"feature":2,"line":"c4"},"shape":{"shape":"rectangle","width":"123.9","height":"50.7"},"holes":{"pattern":"circle","diameter":"5","pitch_diameter":"33.0","count":4,"angle":"15 deg"},"thickness":"6","offset":"0 mm","x_offset":"10","y_offset":"7","angle":"30 deg"},
    #|{"id":4,"name":"S4","suppressed":false,"param_names":["d12","d13","d14"],"type":"frame_end_cap","ends":[{"plane":{"type":"face","plane":{"origin":[274.12649930986225,-9.185674227653967,0.0],"x_dir":[1.0,0.0,0.0],"y_dir":[0.0,-1.0,0.0]},"at":[274.12649930986225,-9.185674227653967,0.0],"name":"F2:c4:face:2","anchor":{"target":{"body":"Round Bar 32.7 (4)","origin_feature":2,"name":"F2:c4:face:2","point":[274.12649930986225,-9.185674227653967,0.0],"certificate":{"kind":"lineage"}},"component":0,"path":[],"author_path":[],"coordinates":[0.0,0.0],"x_axis":[1.0,0.0]}},"member":{"feature":2,"line":"c4"}},{"plane":{"type":"face","plane":{"origin":[141.2816837483096,-4.7213638613880855,237.75705344045815],"x_dir":[1.3237382667425657e-15,1.0,7.564218667100383e-16],"y_dir":[-0.49613893835683415,0.0,0.868243142124459]},"at":[141.2816837483096,-4.7213638613880855,237.75705344045815],"name":"F2:c2:face:2","anchor":{"target":{"body":"Round Bar 32.7 (2)","origin_feature":2,"name":"F2:c2:face:2","point":[141.2816837483096,-4.7213638613880855,237.75705344045815],"certificate":{"kind":"lineage"}},"component":0,"path":[],"author_path":[],"coordinates":[0.0,0.0],"x_axis":[1.0,0.0]}},"member":{"feature":2,"line":"c2"}}],"thickness":"2","ratio":"0","chamfer":"0 mm","direction":"inward"}]}
  let model = @build.Model::open(@utf8.encode(text))
  let names = body_names_of(model)
  assert_true(names.contains("Round Bar 32.7 (4)"))
  assert_true(model.keep_names(leaving=[2]))
  model.design.suppress_feature(2, true)
  model.update()
  model.design.set_parameter("d1", "(32.7) * 1.13") |> ignore
  model.update()
  model.design.suppress_feature(2, false)
  model.update()
  @debug.assert_eq(body_names_of(model), names)
  for f in model.features() {
    assert_true(f.reason() is None)
  }
}
