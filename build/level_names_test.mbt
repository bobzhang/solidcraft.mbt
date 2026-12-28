// Steps that pick one of the pieces of a face whose order hangs on rounding.

///|
/// What is said of a step that moves the piece `name`, picked at `at`, of a round plate's top. A
/// groove along `axis` parts the top in two.
fn said_of_piece(
  axis : String,
  name : String,
  at : String,
) -> Array[String] raise {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/98","name":"r","units":"mm","next_id":20,"params":[],"features":[
        #|{"type":"cylinder","base":["0","0","0"],"axis":[0,0,1],"radius":"20","height":"10","operation":"new_body","body_names":["A"],"id":1,"name":"c1","suppressed":false},
        #|{"type":"cylinder","base":["-30*AX","-30*AY","10"],"axis":[AX,AY,0],"radius":"3","height":"90","operation":"cut","participants":["A"],"id":2,"name":"c2","suppressed":false},
        #|{"id":9,"name":"Offset9","type":"offset_face","body":"A","faces":[AT],"face_names":["NAME"],"distance":"1","suppressed":false}]}
      )
      .replace_all(old="AX", new="1")
      .replace_all(old="AY", new=axis)
      .replace(old="AT", new=at)
      .replace(old="NAME", new=name),
    ),
  )
  let step = model.features()[2]
  assert_true(step.reason() is None)
  step.notes
}

///|
test "a pick by a number that hangs on rounding says so" {
  @debug.assert_eq(said_of_piece("1", "F1:top#1", "[-10,10,10]"), [
    "face `F1:top#1` was found by geometry, not exact history; check it", "rounding decides which piece of a face is `F1:top#1`: in SolidCraft it may be another one",
  ])
}

///|
test "it says nothing when the place that was picked tells the piece" {
  @debug.assert_eq(said_of_piece("1", "F1:top#2", "[-10,10,10]"), [])
}

///|
test "nor when the pieces' order is plain" {
  @debug.assert_eq(said_of_piece("0.5", "F1:top#1", "[-10,10,10]"), [
    "face `F1:top#1` was found by geometry, not exact history; check it",
  ])
}
