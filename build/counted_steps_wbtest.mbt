// Of which steps' walls the numbers in names are taken for SolidCraft's own (`counted_steps`), and
// of which an edge stays told by the message that several have like names.

///|
fn sheet_of(features : String) -> Body raise {
  let model = Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"n\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"features\":[" +
      (
        #|{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"140","width":"100","height":"2","operation":"new_body"},
        #|{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[70,50,2]},
      ) +
      features +
      "]}",
    ),
  )
  assert_eq(model.features().filter_map(f => f.reason()), [])
  guard! model.own_bodies() is [body]
  body
}

///|
fn steps_told(features : String) -> Array[String] raise {
  guard! sheet_of(features).shape.metal is Some(metal)
  metal.counted_steps
}

///|
fn drilled(id : Int32, x : Double, y : Double, hole : String) -> String {
  "{\"id\":\{id},\"name\":\"H\{id}\",\"suppressed\":false,\"face_names\":[\"F3:+z\"],\"type\":\"hole\",\"position\":[\{x},\{y},2],\"direction\":[0,0,-1],\"diameter\":\"4\",\"hole\":\{hole}}"
}

///|
fn copied_by(features : String, spacing : Double) -> String {
  ",{\"id\":9,\"name\":\"P\",\"suppressed\":false,\"type\":\"pattern\",\"features\":[\{features}],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"3\",\"spacing1\":\"\{spacing}\"}}"
}

///|
let plain : String = "{\"type\":\"simple\"}"

///|
let sunk : String = "{\"type\":\"counterbore\",\"cb_diameter\":\"7\",\"cb_depth\":\"1\"}"

///|
test "the numbers of holes and of their copies are told where no cut touches another" {
  let one = drilled(5, 30.0, 30.0, plain)
  let two = one + "," + drilled(6, 80.0, 30.0, plain)
  assert_eq(steps_told(one + copied_by("5", 12.0)), ["F5", "F9"])
  assert_eq(steps_told(two + copied_by("6,5", 12.0)), ["F5", "F6", "F9"])
}

///|
test "a recess among the copies of several holes leaves those copies doubtful" {
  let sunk_too = drilled(5, 30.0, 30.0, plain) +
    "," +
    drilled(6, 80.0, 30.0, sunk)
  assert_eq(steps_told(sunk_too + copied_by("5,6", 12.0)), ["F5", "F6"])
}

///|
test "copies that touch, a hole across the border and copies of copies leave the sheet doubtful" {
  let one = drilled(5, 30.0, 30.0, plain)
  assert_eq(steps_told(one + copied_by("5", 3.0)), [])
  assert_eq(steps_told(one + "," + drilled(6, 80.0, 1.0, plain)), [])
  let again =
    #|,{"id":10,"name":"PP","suppressed":false,"type":"pattern","features":[9],"pattern":{"type":"rectangular","dir1":[1,0,0],"count1":"2","spacing1":"20"}}
  assert_eq(steps_told(one + copied_by("5", 12.0) + again), [])
}

///|
test "a wall another cut parted is told by its number only where the numbers are SolidCraft's" {
  // As in SolidCraft 0.70.0: `F11:face:30#[F16:+y]` of a sheet whose wall 29 is the parted one
  // there finds the whole of its wall 30.
  let body = sheet_of(
    drilled(5, 30.0, 30.0, plain) +
    "," +
    (
      #|{"id":6,"name":"B","suppressed":false,"body_names":[],"type":"box","corner":[29,20,-5],"length":"2","width":"20","height":"20","operation":"cut"}
    ),
  )
  guard! body.named_edges() is Some(named)
  assert_eq(named.counted, [])
  assert_eq(
    named.without_numbers("F11:face:30#[F16:+y]|F4:bottom:F3:+z"),
    named.without_numbers("F11:face:29|F4:bottom:F3:+z"),
  )
  assert_eq(
    { ..named, sheet: false, }.without_numbers("F2:face:3#[F4:+y]|F2:+z"),
    "F2:face#[F4:+y]|F2:+z",
  )
}
