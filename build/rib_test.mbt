// Ribs from a sketched line to the bodies. Each volume is worked out by hand. The web app
// 0.70.0 gave the same, but for the separate rib, which only the original's newer source has.

///|
fn rib_line(points : String, plane : String) -> String {
  let ends = points.split(" ").map(p => p.to_owned()).to_array()
  let at = ends.mapi((i, p) => {
    "{\"id\":\"p\{i}\",\"pos\":[\{p}],\"fixed\":false}"
  })
  let curves = Array::makei(ends.length() - 1, i => {
    "{\"id\":\"l\{i + 1}\",\"type\":\"line\",\"a\":\{i + 1},\"b\":\{i + 2},\"construction\":false}"
  })
  "{\"id\":3,\"name\":\"Sketch3\",\"type\":\"sketch\",\"plane\":\{plane},\"sketch\":{\"constraints\":[],\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},\{at.join(",")}],\"curves\":[\{curves.join(",")}]}}"
}

///|
/// A plane whose sketches are drawn with x along x and y down along z.
const UPRIGHT : String = "{\"type\":\"origin\",\"name\":\"XZ\"}"

///|
const ABOVE : String = "{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"distance\":\"12\"}"

///|
fn rib(more : String, curves~ : String = "\"l1\"") -> String {
  "{\"id\":4,\"name\":\"Rib4\",\"type\":\"rib\",\"sketch\":3,\"curves\":[\{curves}],\"thickness\":\"2\"\{more}}"
}

///|
let bracket : Array[String] = [
  box(1, "0,-10,0", "40 20 4", "new_body"),
  box(2, "0,-10,4", "4 20 26", "join"),
]

///|
test "a rib fills the corner under its line" {
  let line = rib_line("4,-24 30,-4", UPRIGHT)
  let left = (more : String) => after([..bracket, line, rib(more)])
  let plain = 3200.0 + 2080.0
  near(left(""), plain + 520.0)
  near(left(",\"whole_curves\":true"), plain + 520.0)
  // Leaned by 3° each side from the line on down: the triangle's middle is a third of its
  // height below the line.
  let down = 520.0 / (26.0 * 26.0 + 20.0 * 20.0).sqrt() / 3.0
  near(
    left(",\"draft\":\"3\""),
    plain + 520.0 + 2.0 * 0.05240777928304121 * 260.0 * down,
  )
}

///|
test "a separate rib ends on the faces it meets" {
  let model = opened(
    [
      ..bracket,
      rib_line("8,-20 26,-8", UPRIGHT),
      rib(",\"extend\":true,\"new_body\":true,\"body_names\":[\"Rib\"]"),
    ],
  )
  made(model, 3)
  // The line runs on to x = 4 and to the plate at x = 32.
  let height = 20.0 + 4.0 * 12.0 / 18.0 - 4.0
  near(volume(body(model, "Rib")), 28.0 * height)
  near(volume(body(model, "Body1")), 5280.0)
}

///|
test "a rib along the normal runs down to the plate" {
  let plate = bracket[0]
  let left = (points : String, more : String) => {
    after([plate, rib_line(points, ABOVE), rib(",\"normal\":true\{more}")])
  }
  near(left("8,2 30,2", ""), 3200.0 + 22.0 * 2.0 * 8.0)
  // Past the plate's edge the wall goes as deep as it goes into the plate, by 1.
  near(left("8,2 50,2", ""), 3200.0 + 42.0 * 2.0 * 8.0 + 10.0 * 2.0)
  // Two lines at a right angle meet in a mitre.
  near(
    after([
      plate,
      rib_line("8,2 30,2 30,-6", ABOVE),
      rib(",\"normal\":true", curves="\"l1\",\"l2\""),
    ]),
    3200.0 + 30.0 * 2.0 * 8.0,
  )
}

///|
test "a rib along the normal ends on the walls of a tray" {
  let tray = [
    box(1, "0,-10,0", "40 20 10", "new_body"),
    box(2, "3,-7,2", "34 14 20", "cut"),
  ]
  let above = ABOVE.replace(old="12", new="8")
  // The ends past the walls are left out.
  near(
    after([..tray, rib_line("-4,0 44,0", above), rib(",\"normal\":true")]),
    8000.0 - 34.0 * 14.0 * 8.0 + 34.0 * 2.0 * 6.0,
  )
}

///|
test "a rib that faces no body says so" {
  let model = opened([bracket[0], rib_line("50,-12 60,-12", UPRIGHT), rib("")])
  guard! model.features()[2].outcome is Failed(why)
  assert_eq(why, "the rib curves do not face a body (give a depth)")
}

///|
/// A wall down onto a turned plate, its last ray along the plate's end face: how deep the
/// original takes it to go there is a matter of its last digits, so it is not made.
test "a rib along the normal whose end is flush with the plate's" {
  let model = @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"f414056","units":"mm","next_id":25,"params":[],"components":[{"id":1,"name":"Part","parent":0}],"occurrences":[{"id":10,"name":"Part:1","component":1,"parent":0,"transform":[[0.7071067811865476,0,-0.7071067811865475,0],[0,1,0,0],[0.7071067811865475,0,0.7071067811865476,0],[14,19,-8,1]]}]
        #|,"features":[{"id":1,"name":"box1","type":"box","suppressed":false,"component":1,"corner":["0","0","0"],"length":"43","width":"40","height":"2","operation":"new_body","body_names":["Body1"]},{"id":2,"name":"box2","type":"box","suppressed":false,"component":1,"corner":["0","0","2"],"length":"2","width":"40","height":"18","operation":"join"},{"id":3,"name":"sketch3","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[24.960155108391486,19,2.960155108391488],"x_dir":[0.7071067811865476,0,-0.7071067811865475],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"a":99,"l":99,"c":99,"w":99},"curves":[{"construction":false,"id":"c1","type":"line","a":1,"b":2}],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p1","pos":[3,30],"fixed":false},{"id":"p2","pos":[43,30],"fixed":false}]}},{"id":4,"name":"rib4","type":"rib","suppressed":false,"sketch":3,"curves":["c1"],"thickness":"1","whole_curves":true,"operation":"join","normal":true,"web":true,"extend":true}]}
      ),
    ),
  )
  guard! model.features()[3].outcome is NotCovered(why)
  assert_eq(
    why, "a rib along the normal whose curve runs flush with a face of a body",
  )
}
