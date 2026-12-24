// What a body passes through as it is moved. Each volume is worked out by hand. The web app
// 0.70.0 gave the same, but for the ring along a line, of which it built only a part; that
// figure is the original's own test's (`a_torus_0_70_0_swept_short_along_a_line_is_whole_when_opened`).

///|
fn swept(motion : String) -> String {
  "{\"id\":9,\"name\":\"Swept9\",\"type\":\"solid_sweep\",\"tool\":\"Body1\",\"operation\":\"new_body\",\"body_names\":[\"Swept\"],\{motion}}"
}

///|
fn swept_by(body_ : String, motion : String) -> Double raise {
  let model = opened([body_, swept(motion)])
  made(model, 1)
  volume(body(model, "Swept"))
}

///|
fn round_body(more : String) -> String {
  "{\"id\":1,\"name\":\"Round1\",\"operation\":\"new_body\",\"body_names\":[\"Body1\"],\{more}}"
}

///|
const SLID : String = "\"motion\":\"slide\",\"axis\":[1,0,0],\"distance\":\"10\""

///|
const TURNED : String = "\"motion\":\"turn\",\"axis\":[0,0,1],\"origin\":[-20,0,0],\"angle\":\"90\""

///|
const UPRIGHT_ROUND : String = "\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"5\""

///|
const RING : String = "\"type\":\"torus\",\"center\":[0,0,0],\"major\":\"3\",\"minor\":\"1\""

///|
test "a box slid" {
  let block = box(1, "0,0,0", "3 4 5", "new_body")
  near(swept_by(block, SLID), 13.0 * 20.0)
  near(
    swept_by(block, "\"motion\":\"slide\",\"axis\":[3,4,0],\"distance\":\"5\""),
    60.0 + 5.0 * (3.0 * 4.0 + 4.0 * 3.0),
  )
  // Along no edge: the three leading faces each pass over a prism.
  near(
    swept_by(block, "\"motion\":\"slide\",\"axis\":[1,2,2],\"distance\":\"3\""),
    60.0 + 1.0 * 20.0 + 2.0 * 15.0 + 2.0 * 12.0,
  )
}

///|
test "round bodies slid and turned" {
  let upright = round_body(UPRIGHT_ROUND)
  near(swept_by(upright, SLID), 5.0 * (9.0 * PI + 60.0))
  near(swept_by(upright, TURNED), 5.0 * (9.0 * PI + 10.0 * PI * 6.0))
  let ball = round_body(
    "\"type\":\"sphere\",\"center\":[0,0,0],\"radius\":\"3\"",
  )
  near(swept_by(ball, SLID), 36.0 * PI + 90.0 * PI)
  near(swept_by(ball, TURNED), 36.0 * PI + 9.0 * PI * 10.0 * PI)
  let cone = round_body(
    "\"type\":\"cone\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"4\",\"top_radius\":\"2\",\"height\":\"5\"",
  )
  near(swept_by(cone, SLID), 5.0 * PI * 28.0 / 3.0 + 300.0)
}

///|
test "a ring carried along a line in its plane fills its hole" {
  let model = opened([
    round_body(RING),
    path_sketch(
      2, "{\"id\":\"s\",\"pos\":[0,0]},{\"id\":\"e\",\"pos\":[9,0]}", "{\"id\":\"a\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false}",
    ),
    swept("\"motion\":\"path\",\"path_sketch\":2,\"path\":[\"a\"]"),
  ])
  made(model, 2)
  near(
    volume(body(model, "Swept")),
    108.0 + 9.0 * PI + PI * (18.0 + 3.0 * PI + 4.0 / 3.0),
  )
  let short = opened([
    round_body(RING),
    swept("\"motion\":\"slide\",\"axis\":[0,1,0],\"distance\":\"0.3\""),
  ])
  assert_true(short.features()[1].outcome is NotCovered(_))
}

///|
test "the hole of a slid tool closes up" {
  let holed = [
    box(1, "0,0,0", "8 8 5", "new_body"),
    box(2, "2,2,-1", "4 4 9", "cut"),
  ]
  let left = (distance : String) => {
    let model = opened(
      [
        ..holed,
        swept(
          "\"motion\":\"slide\",\"axis\":[1,0,0],\"distance\":\"\{distance}\"",
        ),
      ],
    )
    made(model, 2)
    volume(body(model, "Swept"))
  }
  near(left("1"), 5.0 * (72.0 - 12.0))
  near(left("4"), 5.0 * 96.0)
}

///|
test "a cut by a swept tool leaves the tool" {
  let model = opened([
    box(4, "0,-10,0", "30 20 10", "new_body"),
    round_body(
      "\"type\":\"cylinder\",\"base\":[5,0,6],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"8\"",
    ).replace(old="Body1", new="Cutter"),
    swept(SLID)
    .replace(old="new_body", new="cut")
    .replace(old="Body1", new="Cutter"),
  ])
  made(model, 2)
  near(volume(body(model, "Body1")), 6000.0 - 4.0 * (9.0 * PI + 60.0))
  near(volume(body(model, "Cutter")), 72.0 * PI)
}
