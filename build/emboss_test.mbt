// Profiles raised and sunk. Each volume is worked out by hand: over a round wall a wrapped
// profile of area A stands for A (R² - r²) / 2r. The web app 0.70.0 gave the same, and refused
// the same.

///|
fn badge_sketch(points : String, plane : String) -> String {
  let ps = points.split(" ").to_array()
  let n = ps.length()
  let points = ps.mapi((i, p) => "{\"id\":\"p\{i}\",\"pos\":[\{p}]}").join(",")
  let curves = Array::makei(n, i => {
    "{\"id\":\"l\{i}\",\"type\":\"line\",\"a\":\{i + 1},\"b\":\{(i + 1) % n + 1},\"construction\":false}"
  }).join(",")
  "{\"id\":3,\"name\":\"Badge\",\"type\":\"sketch\",\"plane\":\{plane},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},\{points}],\"curves\":[\{curves}],\"constraints\":[]}}"
}

///|
fn plane_beside(plane : String, distance : String) -> String {
  "{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"\{plane}\"},\"distance\":\"\{distance}\"}"
}

///|
fn emboss_of(more : String) -> String {
  "{\"id\":4,\"name\":\"Emboss4\",\"type\":\"emboss\",\"sketch\":3,\"profiles\":{\"type\":\"all\"},\"depth\":\"1\"\{more}}"
}

///|
fn onto_face(name : String, at : String) -> String {
  ",\"face\":{\"body\":\"Body1\",\"at\":[\{at}]},\"face_names\":[\"\{name}\"]"
}

///|
const SUNK : String = ",\"deboss\":true"

///|
/// A rod of radius 10 along z, 20 tall.
fn rod() -> String {
  round_body(
    "\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"10\",\"height\":\"20\"",
  )
}

///|
const ROUND : String = "F1:side"

///|
test "straight from the sketch and onto a flat face" {
  let plate = box(1, "0,0,0", "40 30 10", "new_body")
  let near_ = badge_sketch("5,5 15,5 15,12 5,12", plane_beside("XY", "10"))
  let above = badge_sketch("5,5 15,5 15,12 5,12", plane_beside("XY", "30"))
  let top = onto_face("F1:+z", "20,20,10")
  near(after([plate, near_, emboss_of("")]), 12070.0)
  near(after([plate, near_, emboss_of(SUNK)]), 11930.0)
  near(after([plate, above, emboss_of(top)]), 12070.0)
  near(after([plate, above, emboss_of(top + SUNK)]), 11930.0)
  // Half of it turned off the plate.
  near(
    after([
      plate,
      badge_sketch("30,5 40,5 40,10 30,10", plane_beside("XY", "10")),
      emboss_of(",\"offset_x\":\"5\",\"angle\":\"90\"\{SUNK}"),
    ]),
    12000.0 - 25.0,
  )
  let off = opened([
    plate,
    badge_sketch("35,5 45,5 45,12 35,12", plane_beside("XY", "10")),
    emboss_of(top),
  ])
  assert_true(off.features()[2].outcome is Failed(_))
}

///|
test "wrapped round a rod" {
  let whole = 2000.0 * PI
  let badge = badge_sketch("-3,-12 7,-12 7,-6 -3,-6", plane_beside("XZ", "10"))
  let at = onto_face(ROUND, "0,10,8")
  near(after([rod(), badge, emboss_of(at)]), whole + 60.0 * 21.0 / 20.0)
  near(after([rod(), badge, emboss_of(at + SUNK)]), whole - 60.0 * 19.0 / 20.0)
  // Of its 10 along the wall, 3 are where x is less than 0.
  let half = [
    rod(),
    badge,
    emboss_of(at),
    box(5, "0,-30,-5", "40 60 40", "cut"),
  ]
  near(after(half), whole / 2.0 + 18.0 * 21.0 / 20.0)
  let bent = badge_sketch(
    "-3,-12 8,-12 8,-8 2,-8 2,-4 -3,-4",
    plane_beside("XZ", "10"),
  )
  near(after([rod(), bent, emboss_of(at)]), whole + 64.0 * 21.0 / 20.0)
  // Over the end of the rod nothing is raised, but a groove runs out.
  let over = badge_sketch("-3,-22 4,-22 4,-6 -3,-6", plane_beside("XZ", "10"))
  assert_true(
    opened([rod(), over, emboss_of(at)]).features()[2].outcome is Failed(_),
  )
  near(after([rod(), over, emboss_of(at + SUNK)]), whole - 98.0 * 19.0 / 20.0)
}

///|
test "what a wrap can't take is said" {
  let slanted = badge_sketch("-3,-12 7,-12 3,-6", plane_beside("XZ", "10"))
  let model = opened([rod(), slanted, emboss_of(onto_face(ROUND, "0,10,8"))])
  assert_true(model.features()[2].outcome is NotCovered(_))
  // From inside, the sketch looks the wrong way.
  let badge = badge_sketch("-3,-12 7,-12 7,-6 -3,-6", plane_beside("XZ", "-10"))
  let model = opened([rod(), badge, emboss_of(onto_face(ROUND, "0,-10,8"))])
  assert_true(model.features()[2].outcome is Failed(_))
}

///|
/// The volumes SolidCraft 0.70.0 gives; the first two also by integrating the depth over the
/// turned rectangle.
test "a profile turned on a round wall" {
  let post = round_body(
    "\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"15\",\"height\":\"35\"",
  )
  let badge = badge_sketch(
    "-6,-22 6,-22 6,-12 -6,-12",
    plane_beside("XZ", "30"),
  )
  let side = onto_face("F1:side", "7.383027481610895,-13.057141,13.136727")
  let made = more => {
    let emboss = emboss_of("\{side}\{more}").replace(
      old="\"depth\":\"1\"",
      new="\"depth\":\"1.5\"",
    )
    after([post, badge, emboss])
  }
  near(made(",\"angle\":\"30 deg\"\{SUNK}"), 24554.6071665)
  near(made(",\"angle\":\"45 deg\"\{SUNK}"), 24555.0513989)
  near(made(",\"angle\":\"30 deg\""), 24924.4031449)
  near(made(",\"angle\":\"90 deg\""), 24923.2195927)
}
