// Holes against SolidCraft 0.70.0: the volume, area and counts it gives for the same designs.

///|
fn drilled(
  features : Array[String],
  name : String,
  volume : Double,
  area : Double,
  counts_ : (Int32, Int32, Int32),
) -> Unit raise {
  let model = @build.Model::open(design(features))
  for i in 0..<features.length() {
    made(model, i)
  }
  let found = body(model, name)
  guard found.shape.brep is Some(brep) else { fail("no record") }
  let (v, a) = @boolean.measure(brep)
  if (v - volume).abs() > 1.0e-7 * volume || (a - area).abs() > 1.0e-7 * area {
    fail("\{name}: \{v} \{a}, not \{volume} \{area}")
  }
  assert_eq(counts(found), counts_)
}

///|
fn bore(more : String) -> String {
  "{\"id\":3,\"name\":\"Hole\",\"type\":\"hole\",\"diameter\":\"4\",\"direction\":[0,0,-1],\{more}}"
}

///|
test "a hole goes through every body in its way" {
  let two = [
    box(1, "0,0,0", "20 20 5", "new_body"),
    box(2, "0,0,10", "20 20 5", "new_body"),
  ]
  let through = [..two, bore("\"position\":[10,10,15]")]
  drilled(through, "Body1", 1937.16814693, 1237.69911184, (7, 15, 10))
  drilled(through, "Body2", 1937.16814693, 1237.69911184, (7, 15, 10))
  let blind = [..two, bore("\"position\":[10,10,15],\"depth\":\"12\"")]
  drilled(blind, "Body1", 1974.86725877, 1225.13274123, (8, 15, 10))
  drilled(blind, "Body2", 1937.16814693, 1237.69911184, (7, 15, 10))
  let stacked = [two[0], box(2, "0,0,5", "20 20 5", "new_body")]
  let sunk = [
    ..stacked,
    bore(
      "\"position\":[10,10,10],\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"18\",\"cs_angle\":\"90 deg\"}",
    ),
  ]
  drilled(sunk, "Body1", 1903.65782529, 1228.18185403, (8, 17, 11))
  drilled(sunk, "Body2", 1303.61362845, 1184.05290358, (7, 15, 10))
}

///|
test "a hole placed in the material starts on the face it is drilled from" {
  let plate = box(1, "0,0,0", "40 20 5", "new_body")
  for z in ["3", "8"] {
    drilled(
      [plate, bore("\"position\":[10,10,\{z}]")],
      "Body1",
      3937.16814693,
      2237.69911184,
      (7, 15, 10),
    )
  }
  // From where it was placed, in the air.
  drilled(
    [
      plate,
      bore("\"position\":[10,10,8],\"from_position\":true,\"depth\":\"5\""),
    ],
    "Body1",
    3974.86725877,
    2225.13274123,
    (8, 15, 10),
  )
  // To a point on the far face.
  drilled(
    [plate, bore("\"position\":[10,10,5],\"to\":[10,10,0]")],
    "Body1",
    3937.16814693,
    2237.69911184,
    (7, 15, 10),
  )
  // A thread that is only noted leaves the drilled wall.
  drilled(
    [
      plate,
      bore("\"position\":[10,10,5],\"thread\":\"M5\"").replace(
        old="\"diameter\":\"4\"",
        new="\"diameter\":\"4.2\"",
      ),
    ],
    "Body1",
    3930.72788199,
    2238.26459852,
    (7, 15, 10),
  )
}

///|
test "a hole into the side of a cylinder" {
  let rod = "{\"id\":1,\"name\":\"Rod\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"20\",\"operation\":\"new_body\"}"
  let side = (more : String) => {
    bore("\"position\":[10,0,10]\{more}").replace(
      old="\"direction\":[0,0,-1]",
      new="\"direction\":[-1,0,0]",
    )
  }
  drilled([rod, side("")], "Body1", 6033.12089508, 2108.4902591, (4, 6, 4))
  drilled(
    [rod, side(",\"depth\":\"6\"")],
    "Body1",
    6208.41858359,
    1959.0238138,
    (5, 6, 4),
  )
}

///|
test "a hole on a wedge's slope, known by its number" {
  let model = @build.Model::open(
    design([
      "{\"id\":1,\"name\":\"Wedge1\",\"type\":\"wedge\",\"operation\":\"new_body\",\"corner\":[-20,-20,-20],\"length\":\"40\",\"width\":\"40\",\"height\":\"30\",\"top_x_min\":\"0\",\"top_x_max\":\"40\",\"top_z_min\":\"0\",\"top_z_max\":\"10\"}",
      "{\"id\":2,\"name\":\"Hole\",\"type\":\"hole\",\"position\":[0,0,0],\"direction\":[0,0,-1],\"diameter\":\"4.2\",\"depth\":\"15\",\"face_names\":[\"F1:face:4\"],\"participants\":[\"Body1\"],\"hole\":{\"type\":\"simple\"}}",
    ]),
  )
  made(model, 1)
  // What the web app 0.70.0 gave.
  near(volume(body(model, "Body1")), 31792.18364596504)
  assert_eq(counts(body(model, "Body1")), (8, 16, 11))
}

///|
test "a hole that starts on one body inside another" {
  // Its drill starts a little above the face it was placed on, in both bodies alike.
  let features = [
    "{\"id\":1,\"name\":\"Drum\",\"type\":\"cylinder\",\"base\":[60,31,0],\"axis\":[0,0,1],\"radius\":\"31\",\"height\":\"58\",\"operation\":\"new_body\"}",
    box(2, "0,0,0", "52 32 11", "new_body"),
    "{\"id\":3,\"name\":\"Hole\",\"type\":\"hole\",\"position\":[52,10.5,3.5],\"direction\":[-1,0,0],\"hole\":{\"type\":\"simple\"},\"diameter\":\"5\"}",
  ]
  drilled(features, "Body1", 174789.65034, 17580.8404825, (5, 6, 4))
  drilled(features, "Body2", 17282.9823876, 5953.54418176, (7, 15, 10))
}
