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
