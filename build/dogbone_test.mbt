// Inside corners relieved for a round bit. Each volume is worked out by hand: the circle through
// a square corner takes r^2 (pi/2 - 1) beyond its walls, one centred on a wall half a circle.
// The web app 0.70.0 gave the same.

///|
fn bones(more : String) -> String {
  "{\"id\":3,\"name\":\"Dogbone3\",\"type\":\"dogbone\",\"diameter\":\"3\"\{more}}"
}

///|
let plate_30 : String = box(1, "0,0,0", "40 30 10", "new_body")

///|
let pocket_6 : String = box(2, "10,8,4", "20 12 9", "cut")

///|
const FLOOR : String = ",\"faces\":[[20,15,4]]"

///|
test "the corners of a pocket are relieved" {
  let left = (more : String) => after([plate_30, pocket_6, bones(more)])
  let pocket = 12000.0 - 20.0 * 12.0 * 6.0
  let bite = 2.25 * (PI / 2.0 - 1.0)
  near(left(FLOOR), pocket - 4.0 * 6.0 * bite)
  near(left(",\"edges\":[[10,8,7]]"), pocket - 6.0 * bite)
  // A T-bone takes half a circle of one wall.
  near(left(FLOOR + ",\"style\":\"t_bone\""), pocket - 4.0 * 6.0 * 1.125 * PI)
  let model = opened([
    plate_30,
    pocket_6,
    bones(FLOOR + ",\"style\":\"t_bone\",\"side\":\"shorter\""),
  ])
  made(model, 2)
  // The shorter walls are those along y: the bites stay between the longer ones.
  let (lo, hi) = {
    guard! body(model, "Body1").shape.brep is Some(brep)
    let ys = brep.vertices
      .filter(v => v.point.z == 4.0)
      .map(v => (v.point.y * 1.0e6).round() / 1.0e6)
    ys.sort()
    (ys[0], ys[ys.length() - 1])
  }
  assert_eq((lo, hi), (8.0, 20.0))
}

///|
test "corners that get no relief are named" {
  let model = opened([
    plate_30,
    pocket_6,
    bones(",\"edges\":[[10,8,7],[0,0,5]]"),
  ])
  made(model, 2)
  assert_eq(model.features()[2].notes, [
    "skipped 1 edge: [0.000, 0.000, 5.000] convex",
  ])
  let why = (more : String) => {
    reason(opened([plate_30, pocket_6, bones(more)]), 2)
  }
  assert_eq(
    why(",\"edges\":[[0,0,5]]"),
    "no inside corner to relieve (skipped 1 edge: [0.000, 0.000, 5.000] convex)",
  )
  assert_eq(
    why(""),
    "pick the inside corner edges, or the faces whose inside corners to relieve",
  )
}
