// Hole callouts, by the designs and numbers of crates/engine/tests/unit/cmd/hole_callout_tests.rs.

///|
/// A design of these steps.
fn hole_model(
  steps : Array[String],
  units~ : String = "mm",
  params~ : String = "",
) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"\{units}\",\"next_id\":90,\"params\":[\{params}],\"features\":[\{steps.join(",")}]}",
    ),
  )
}

///|
fn a_box(
  id : Int32,
  corner : String,
  size : (Double, Double, Double),
  operation : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{corner}],\"length\":\"\{size.0} mm\",\"width\":\"\{size.1} mm\",\"height\":\"\{size.2} mm\",\"operation\":\"\{operation}\"}"
}

///|
/// Hole 9 straight down.
fn a_hole(at : String, diameter : String, more : String) -> String {
  "{\"id\":9,\"name\":\"H\",\"type\":\"hole\",\"position\":[\{at}],\"direction\":[0,0,-1],\"diameter\":\"\{diameter}\"\{more}}"
}

///|
/// Points q0, q1… on the plane at height `z`, sketch 5.
fn some_points(z : Double, at : Array[String]) -> String {
  let points = at.mapi((i, p) => "{\"id\":\"q\{i}\",\"pos\":[\{p}]}")
  "{\"id\":5,\"name\":\"Pts\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,\{z}],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},\{points.join(",")}],\"curves\":[],\"constraints\":[]}}"
}

///|
fn some_copies(
  id : Int32,
  of : String,
  count : Int32,
  spacing : Double,
) -> String {
  "{\"id\":\{id},\"name\":\"Row\{id}\",\"type\":\"pattern\",\"features\":[\{of}],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"\{count}\",\"spacing1\":\"\{spacing}\"}}"
}

///|
fn a_mirror(id : Int32, of : String) -> String {
  "{\"id\":\{id},\"name\":\"Mirror\{id}\",\"type\":\"mirror\",\"features\":[\{of}],\"plane\":{\"type\":\"origin\",\"name\":\"YZ\"}}"
}

///|
let in_millimetres : CalloutStyle = {
  units: "mm",
  decimals: 2,
  language: "en",
  count_after: false,
}

///|
/// What the callout of hole 9 says, its lines apart by ` | `, or why there is none.
fn called(
  model : @build.Model,
  point? : String,
  style~ : CalloutStyle = in_millimetres,
) -> String {
  try {
    match hole_callout(model, 9, point?) {
      Called(c) =>
        c.lines(style).join(" | ") + c.to_check.map(why => " ! \{why}").join("")
      Suppressed => "suppressed"
      Failed(why) => "failed: \{why}"
      Lost(why) => "lost: \{why}"
    }
  } catch {
    Invalid(why) => "invalid: \{why}"
    NotYet(what) => "not yet: \{what}"
  }
}

///|
/// The original's block of 100 × 60 × 40 with a pocket 5 deep.
let bearing_block : Array[String] = [
  a_box(1, "0,0,0", (100.0, 60.0, 40.0), "new_body"),
  a_box(2, "25,10,35", (50.0, 40.0, 5.0), "cut"),
]

///|
test "through is never read as blind and blind never as through" {
  let of = (at : String, d : String, more : String) => {
    called(hole_model([..bearing_block, a_hole(at, d, more)]))
  }
  assert_eq(of("50,30,35", "35", ""), "Ø35.00 THRU")
  assert_eq(of("90,30,40", "8", ",\"depth\":\"12\""), "Ø8.00 ↧ 12.00")
  assert_eq(of("10,50,40", "5", ",\"depth\":\"50\""), "Ø5.00 THRU")
  assert_eq(
    of(
      "90,10,40", "6", ",\"depth\":\"15\",\"hole\":{\"type\":\"drilled\",\"tip_angle\":\"118 deg\"}",
    ),
    "Ø6.00 ↧ 15.00",
  )
  // From the pocket's floor, and to a point there.
  assert_eq(of("35,20,35", "10", ",\"depth\":\"10\""), "Ø10.00 ↧ 10.00")
  assert_eq(of("10,30,40", "6", ",\"to\":[35,20,35]"), "Ø6.00 ↧ 5.00")
  // Placed in the air: the app has no face to check there.
  assert_eq(
    of("90,30,45", "8", ",\"depth\":\"12\",\"from_position\":true"),
    "failed: could not check the face the hole starts on: it is not just outside the hole's rim",
  )
}

///|
test "what a hole begins with" {
  let bored = hole_model(
    [
      ..bearing_block,
      a_hole(
        "10,30,40", "6.6", ",\"hole\":{\"type\":\"counterbore\",\"cb_diameter\":\"11\",\"cb_depth\":\"6.8\"}",
      ),
    ],
  )
  assert_eq(called(bored), "Ø6.60 THRU | ⌴ Ø11.00 ↧ 6.80")
  assert_eq(
    called(bored, style={ ..in_millimetres, language: "de-DE", }),
    "Ø6.60 DURCH | ⌴ Ø11.00 ↧ 6.80",
  )
  assert_eq(
    called(bored, style={ ..in_millimetres, units: "in", }),
    "Ø0.2598 THRU | ⌴ Ø0.4331 ↧ 0.2677",
  )
  let sunk = (angle : String) => {
    hole_model(
      [
        ..bearing_block,
        a_hole(
          "90,30,40",
          "6.6",
          ",\"depth\":\"15\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"12\",\"cs_angle\":\"\{angle}\"}",
        ),
      ],
    )
  }
  assert_eq(called(sunk("90 deg")), "Ø6.60 ↧ 15.00 | ⌵ Ø12.00 × 90°")
  assert_eq(
    called(sunk("82.5 deg"), style={
      ..in_millimetres,
      decimals: 0,
      units: "in",
    }),
    "Ø0.2598 ↧ 0.5906 | ⌵ Ø0.4724 × 82.5°",
  )
  let tiny = hole_model(
    [..bearing_block, a_hole("90,30,40", "0.05", ",\"depth\":\"0.2\"")],
  )
  assert_eq(
    called(tiny, style={ ..in_millimetres, decimals: 0, }),
    "Ø0.05 ↧ 0.2",
  )
  assert_eq(
    called(tiny, style={ ..in_millimetres, decimals: 3, }),
    "Ø0.050 ↧ 0.200",
  )
}

///|
test "a tapped hole shows its thread" {
  let block = a_box(1, "0,0,0", (60.0, 30.0, 30.0), "new_body")
  let of = (d : String, more : String) => {
    called(hole_model([block, a_hole("15,15,30", d, more)]))
  }
  assert_eq(of("6.8", ",\"thread\":\"M8\",\"depth\":\"12\""), "M8 ↧ 12.00")
  assert_eq(of("5", ",\"thread\":\"M6\""), "M6 THRU")
  assert_eq(
    of("6.8", ",\"thread\":\"M8\",\"depth\":\"15\",\"thread_depth\":\"10\""),
    "M8 ↧ 10.00 | Ø6.80 ↧ 15.00",
  )
  assert_eq(
    of("5", ",\"thread\":\"M6\",\"thread_depth\":\"10\""),
    "M6 ↧ 10.00 | Ø5.00 THRU",
  )
  assert_eq(
    of(
      "6.8", ",\"thread\":\"M8\",\"depth\":\"20\",\"thread_depth\":\"10\",\"hole\":{\"type\":\"counterbore\",\"cb_diameter\":\"14\",\"cb_depth\":\"4\"}",
    ),
    "M8 ↧ 14.00 | Ø6.80 ↧ 20.00 | ⌴ Ø14.00 ↧ 4.00",
  )
  assert_eq(
    of(
      "6.8", ",\"thread\":\"M8\",\"depth\":\"20\",\"thread_depth\":\"10\",\"hole\":{\"type\":\"countersink\",\"cs_diameter\":\"12.75\",\"cs_angle\":\"90 deg\"}",
    ),
    "M8 ↧ 12.98 | Ø6.80 ↧ 20.00 | ⌵ Ø12.75 × 90°",
  )
  assert_eq(
    of(
      "21", ",\"thread\":\"M22x1\",\"thread_class\":\"6H\",\"hand\":\"left\",\"depth\":\"15\"",
    ),
    "M22x1-6H-LH ↧ 15.00",
  )
  assert_eq(
    of(
      "5.1", ",\"thread\":\"1/4-20 UNC\",\"thread_class\":\"2B\",\"depth\":\"15\"",
    ),
    "1/4-20 UNC-2B ↧ 15.00",
  )
  // A coarse thread needs no pitch in its name.
  assert_eq(
    of("6.75", ",\"thread\":\"M8x1.25\",\"depth\":\"15\""),
    "M8 ↧ 15.00",
  )
}

///|
test "holes at sketch points" {
  let plate = a_box(1, "0,0,0", (60.0, 30.0, 8.0), "new_body")
  let at = (ids : String, more : String) => {
    a_hole("0,0,0", "6", ",\"points\":{\"sketch\":5,\"ids\":[\{ids}]\{more}}")
  }
  let pair = hole_model([
    plate,
    some_points(8.0, ["15,15", "45,15"]),
    at("\"q0\",\"q1\"", ""),
  ])
  for id in ["q0", "q1"] {
    assert_eq(called(pair, point=id), "2× Ø6.00 THRU")
  }
  assert_eq(
    called(pair, point="q1", style={
      ..in_millimetres,
      decimals: 0,
      count_after: true,
    }),
    "Ø6 THRU (x2)",
  )
  assert_eq(
    called(pair, point="q7"),
    "lost: feature 9 drills no hole at point `q7`",
  )
  assert_eq(
    called(pair),
    "invalid: feature 9 drills at 2 sketch points: name one with `point`",
  )
  // The sketch lost q1.
  let less = hole_model([
    plate,
    some_points(8.0, ["15,15"]),
    at("\"q0\",\"q1\"", ""),
  ])
  assert_eq(called(less, point="q0"), "Ø6.00 THRU")
  assert_eq(called(less, point="q1"), "lost: point `q1` is gone from sketch 5")
  let single = hole_model([
    plate,
    some_points(8.0, ["15,15", "45,15"]),
    at("\"q0\"", ",\"single\":true").replace(
      old="\"points\"",
      new="\"depth\":\"4\",\"points\"",
    ),
  ])
  assert_eq(called(single), "Ø6.00 ↧ 4.00")
  assert_eq(called(single, point="q0"), "Ø6.00 ↧ 4.00")
}

///|
test "one feature's holes that read otherwise are counted and told" {
  let stepped = hole_model(
    [
      ..bearing_block,
      some_points(40.0, ["10,30", "50,30"]),
      a_hole(
        "0,0,0", "6", ",\"depth\":\"37\",\"points\":{\"sketch\":5,\"ids\":[\"q0\",\"q1\"]}",
      ),
    ],
  )
  let other = " ! 1 of the 2 holes counted read otherwise than this one"
  assert_eq(called(stepped, point="q0"), "2× Ø6.00 ↧ 37.00" + other)
  assert_eq(called(stepped, point="q1"), "2× Ø6.00 THRU" + other)
  // One of the two is filled in, as the original still counts it.
  let filled = hole_model([
    a_box(1, "0,0,0", (60.0, 30.0, 8.0), "new_body"),
    some_points(8.0, ["15,15", "45,15"]),
    a_hole("0,0,0", "6", ",\"points\":{\"sketch\":5,\"ids\":[\"q0\",\"q1\"]}"),
    a_box(10, "10,10,0", (10.0, 10.0, 8.0), "join"),
  ])
  assert_eq(
    called(filled, point="q0"),
    "failed: a later feature removed the hole",
  )
  assert_eq(
    called(filled, point="q1"),
    "2× Ø6.00 THRU ! 1 of the 2 holes counted are gone from the design",
  )
}

///|
/// A plate 100 × 30 × 8 about x = 0 with a hole at x = -40.
fn a_plate(more : Array[String], hole~ : String = "") -> @build.Model raise {
  hole_model(
    [
      a_box(1, "-50,0,0", (100.0, 30.0, 8.0), "new_body"),
      if hole == "" {
        a_hole("-40,15,8", "6", "")
      } else {
        hole
      },
      ..more,
    ],
  )
}

///|
test "copies of a hole" {
  assert_eq(called(a_plate([some_copies(10, "9", 4, 20.0)])), "4× Ø6.00 THRU")
  // The sixth lands past the plate's end.
  assert_eq(called(a_plate([some_copies(10, "9", 6, 20.0)])), "5× Ø6.00 THRU")
  assert_eq(called(a_plate([a_mirror(10, "9")])), "2× Ø6.00 THRU")
  assert_eq(
    called(a_plate([a_mirror(10, "9")], hole=a_hole("0,15,8", "6", ""))),
    "Ø6.00 THRU",
  )
  assert_eq(
    called(a_plate([some_copies(10, "9", 2, 20.0), a_mirror(11, "9,10")])),
    "4× Ø6.00 THRU",
  )
  // Bores nearer than their radii together are one cut.
  assert_true(
    called(a_plate([some_copies(10, "9", 3, 5.0)])).has_prefix(
      "failed: the copies a pattern or mirror makes of the hole could not be read: ",
    ),
  )
  // Two of the four copies start in a pocket and break through.
  let stepped = hole_model([
    a_box(1, "-50,0,0", (100.0, 30.0, 8.0), "new_body"),
    a_box(2, "-10,-5,5", (70.0, 40.0, 3.0), "cut"),
    a_hole("-40,15,8", "6", ",\"depth\":\"6\""),
    some_copies(10, "9", 4, 20.0),
  ])
  assert_eq(
    called(stepped),
    "2× Ø6.00 ↧ 6.00 ! 2 copies of the hole read otherwise and are not counted",
  )
  let body = "{\"id\":10,\"name\":\"Up\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,0,1],\"count1\":\"2\",\"spacing1\":\"20\"}}"
  assert_eq(
    called(a_plate([body])),
    "failed: not supported yet: the copies a pattern or mirror makes of a hole's body are not counted",
  )
}

///|
test "a later feature round a hole" {
  let block = (more : String) => {
    called(
      hole_model([
        a_box(1, "0,0,0", (60.0, 30.0, 20.0), "new_body"),
        a_hole("15,15,20", "6", ",\"depth\":\"10\""),
        more,
      ]),
    )
  }
  let moved = "failed: a later feature moved or covered the face the hole starts on"
  assert_eq(block(a_box(10, "0,0,16", (30.0, 30.0, 4.0), "cut")), moved)
  // A boss on top buries it, its underside being level with the face.
  assert_eq(block(a_box(10, "5,5,20", (20.0, 20.0, 5.0), "join")), moved)
  // A cut through part of the rim.
  assert_true(
    block(a_box(10, "17,0,16", (43.0, 30.0, 4.0), "cut")).has_prefix("not yet"),
  )
  // A step beside a counterbore: its bore is whole, the face round it isn't.
  assert_eq(
    called(
      hole_model([
        a_box(1, "0,0,0", (60.0, 30.0, 20.0), "new_body"),
        a_hole(
          "15,15,20", "6", ",\"depth\":\"10\",\"hole\":{\"type\":\"counterbore\",\"cb_diameter\":\"11\",\"cb_depth\":\"3\"}",
        ),
        a_box(10, "20.5,0,19", (39.5, 30.0, 1.0), "cut"),
      ]),
    ),
    "not yet: the callout of a hole where a later feature cut or covered part of the face it starts on",
  )
  // A cut on the far side of the face, and one from below, leave it.
  assert_eq(
    block(a_box(10, "40,0,16", (20.0, 30.0, 4.0), "cut")),
    "Ø6.00 ↧ 10.00",
  )
  assert_eq(
    block(a_box(10, "0,0,0", (60.0, 30.0, 5.0), "cut")),
    "Ø6.00 ↧ 10.00",
  )
  // One from below that opens it: it goes through now.
  assert_eq(block(a_box(10, "0,0,0", (60.0, 30.0, 12.0), "cut")), "Ø6.00 THRU")
  assert_eq(
    block(a_box(10, "0,0,0", (30.0, 30.0, 20.0), "cut")),
    "failed: a later feature removed the hole",
  )
}

///|
test "a through hole that a later feature closes" {
  let shut = "failed: a later feature closed the hole or put material inside it or in its line"
  // A slab underneath, a boss on top, a bar across it, a pin that touches none of its wall.
  for
    more in [
      a_box(10, "-50,0,-5", (100.0, 30.0, 5.0), "join"),
      a_box(10, "-45,5,8", (20.0, 20.0, 5.0), "join"),
      a_box(10, "-45,14,3", (10.0, 2.0, 2.0), "join"),
    ] {
    assert_eq(called(a_plate([more])), shut)
  }
  let pin = [
    a_box(10, "-50,0,-5", (3.0, 30.0, 5.0), "join"),
    a_box(11, "-50,14,-5", (12.0, 2.0, 3.0), "join"),
    a_box(12, "-41,14,-5", (2.0, 2.0, 9.0), "join"),
  ]
  assert_eq(called(a_plate(pin)), shut)
  // A plate of its own below it is no part of it.
  assert_eq(
    called(a_plate([a_box(10, "-50,0,-20", (100.0, 30.0, 5.0), "new_body")])),
    "Ø6.00 THRU",
  )
  assert_eq(
    called(a_plate([a_box(10, "20,0,8", (20.0, 20.0, 5.0), "join")])),
    "Ø6.00 THRU",
  )
}

///|
test "a hole closed just past its drilled depth is still through" {
  let past = " ! a later feature closes the hole just past its drilled depth: it is written as through, as SolidCraft writes it"
  let drilled = (depth : String, slab : String) => {
    called(
      a_plate(
        [a_box(10, slab, (100.0, 30.0, 5.0), "join")],
        hole=a_hole("-40,15,8", "6", ",\"depth\":\"\{depth}\""),
      ),
    )
  }
  assert_eq(drilled("8", "-50,0,-5"), "Ø6.00 THRU" + past)
  let turned = "{\"id\":12,\"name\":\"M\",\"type\":\"move\",\"bodies\":[\"Body1\"],\"translate\":[\"10\",\"-3\",\"5\"],\"rotation\":{\"axis\":[1,0,0],\"angle\":\"30 deg\"}}"
  assert_eq(
    called(
      a_plate(
        [a_box(10, "-50,0,-5", (100.0, 30.0, 5.0), "join"), turned],
        hole=a_hole("-40,15,8", "6", ",\"depth\":\"8\""),
      ),
    ),
    "Ø6.00 THRU" + past,
  )
  assert_true(
    drilled("9", "-50,0,-5").has_prefix("failed: a later feature closed"),
  )
  assert_true(drilled("8", "-50,0,8").has_prefix("failed: "))
}

///|
test "a hole in a round body, at a corner, through two bodies and in a moved one" {
  let rod = "{\"id\":1,\"name\":\"Rod\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"20\",\"height\":\"50\",\"operation\":\"new_body\"}"
  let radial = a_hole("20,0,25", "6", ",\"depth\":\"8\"").replace(
    old="[0,0,-1]",
    new="[-1,0,0]",
  )
  assert_eq(called(hole_model([rod, radial])), "Ø6.00 ↧ 8.00")
  let plate = a_box(1, "0,0,0", (60.0, 30.0, 8.0), "new_body")
  assert_eq(
    called(hole_model([plate, a_hole("2,2,8", "6", "")])),
    "Ø6.00 THRU",
  )
  let stack = [
    plate,
    a_box(2, "0,0,8", (60.0, 30.0, 8.0), "new_body"),
    a_hole("15,15,16", "6", ",\"depth\":\"12\""),
  ]
  assert_eq(called(hole_model(stack)), "Ø6.00 ↧ 12.00")
  let shifted = (body : String) => {
    "{\"id\":10,\"name\":\"M\",\"type\":\"move\",\"bodies\":[\"\{body}\"],\"translate\":[\"10\",\"-3\",\"5\"],\"rotation\":{\"axis\":[1,0,0],\"angle\":\"30 deg\"}}"
  }
  // Its lower body goes elsewhere: how deep it is can't be told.
  assert_eq(
    called(hole_model([..stack, shifted("Body1")])),
    "not yet: \{HOLE_UNREAD}",
  )
  assert_eq(
    called(
      hole_model([
        plate,
        a_hole("15,15,8", "5", ",\"depth\":\"4\""),
        shifted("Body1"),
      ]),
    ),
    "Ø5.00 ↧ 4.00",
  )
}

///|
test "the inputs of a hole in the design's units, by its parameters" {
  let d = "{\"name\":\"d\",\"expr\":\"0.25\",\"unit\":\"in\"}"
  let model = hole_model(
    [
      a_box(1, "0,0,0", (60.0, 30.0, 20.0), "new_body"),
      a_hole("15,15,20", "d * 2", ",\"depth\":\"d + 0.25\""),
    ],
    units="in",
    params=d,
  )
  assert_eq(
    called(model, style={ ..in_millimetres, units: "in", }),
    "Ø0.500 ↧ 0.500",
  )
  assert_eq(called(model), "Ø12.70 ↧ 12.70")
}

///|
test "copies that run into each other over a step" {
  // Two bores 4 apart whose copies over a step have no mouth of the hole's own name.
  let row = hole_model([
    a_box(1, "0,0,0", (100.0, 60.0, 12.0), "new_body"),
    a_box(2, "40,-5,9", (70.0, 70.0, 5.0), "cut"),
    some_points(12.0, ["80,45", "30,12"]),
    a_hole(
      "25,15,12", "12.7", ",\"depth\":\"6 mm\",\"points\":{\"sketch\":5,\"ids\":[\"q0\",\"q1\"]}",
    ),
    "{\"id\":10,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[9],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"2\",\"spacing1\":\"4 mm\"}}",
  ])
  assert_eq(
    called(row, point="q0"),
    "failed: the copies a pattern or mirror makes of the hole could not be read: two of the feature's bores run into each other, so they are no longer separate holes",
  )
}
