// Flat faces of boxes and cylinders moved in past what lies behind them, as SolidCraft's app
// answers (its designs f451900, f451938, f451964, f452117 and f452174): it refuses where its
// search finds no room, which depends on the planes the faces were made on, wider than the faces.
// Built here all the same where the body comes out right, with a word on the step.

///|
fn upright_rod(
  id : Int32,
  base : String,
  radius : String,
  height : String,
  operation : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Cylinder\{id}\",\"type\":\"cylinder\",\"base\":[\{base}],\"axis\":[0,0,1],\"radius\":\"\{radius}\",\"height\":\"\{height}\",\"operation\":\"\{operation}\"}"
}

///|
fn lowered(id : Int32, at : String, by : String) -> String {
  face_step(id, "offset_face", [], [at], ",\"distance\":\"-\{by}\"")
}

///|
const IN_DOUBT : String = "SolidCraft may refuse this move: it can't show that there is room behind the face."

///|
test "a pocket's floor moved past a pocket below it" {
  // there is room beside this one
  near(
    after([
      box(1, "0,0,0", "45 49 16", "new_body"),
      box(2, "28.4,13.9,10.2", "10.2 9.2 30", "cut"),
      box(3, "36.3,16.4,-1", "4.2 3.8 4.9", "cut"),
      lowered(4, "28.8,14.3,10.2", "7.4"),
    ]),
    33988.682,
  )
  near(
    after([
      box(1, "0,0,0", "54 49 20", "new_body"),
      box(2, "9.9,14.6,12.9", "12.9 12 30", "cut"),
      upright_rod(3, "14.8,24.8,-1", "2.2", "3.1", "cut"),
      lowered(4, "10.3,15,12.9", "11.2"),
    ]),
    50061.035805638974,
  )
  // and beside this one none by its search
  let model = opened([
    box(1, "0,0,0", "54 39 23", "new_body"),
    box(2, "26.6,7.6,15.1", "14.7 13.9 30", "cut"),
    box(3, "31.5,9,-1", "12.5 9.8 12.2", "cut"),
    lowered(4, "27,8,15.1", "6.3"),
  ])
  assert_eq(model.features()[3].notes, [IN_DOUBT])
  near(volume(body(model, "Body1")), 44395.01)
}

///|
test "a round post lowered by nearly its height, and a round pocket deepened" {
  let post = opened([
    box(1, "0,0,0", "56 39 18", "new_body"),
    upright_rod(2, "20.5,22.7,17", "2.6", "15.6", "join"),
    lowered(3, "20.5,22.7,32.6", "13.657"),
  ])
  assert_eq(post.features()[2].notes, [IN_DOUBT])
  // the plate and what is left of the post
  near(
    volume(body(post, "Body1")),
    56.0 * 39.0 * 18.0 + PI * 2.6 * 2.6 * (32.6 - 18.0 - 13.657),
  )
  near(
    after([
      box(1, "0,0,0", "49 52 22", "new_body"),
      upright_rod(2, "22.5,36.8,12.2", "6.2", "30", "cut"),
      box(3, "24.4,37.4,-1", "11.3 7.5 5", "cut"),
      lowered(4, "19.4,33.7,12.2", "8.6"),
    ]),
    53501.373518663655,
  )
}
