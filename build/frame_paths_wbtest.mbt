// Members along arcs and continuous members. The tests are `crates/engine/src/cmd/frame_tests.rs`'s, by
// their names and with their numbers; the designs here hold what its commands store.

///|
/// One bend of radius 100 between a 200 mm and a 300 mm straight, the last drawn backwards.
let chassis : String = "\"curves\":[{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"a1\",\"type\":\"arc\",\"c\":0,\"a\":3,\"b\":4,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":5,\"b\":6,\"construction\":false}],\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true},{\"id\":\"p1\",\"pos\":[100,-200],\"fixed\":false},{\"id\":\"p2\",\"pos\":[100,0],\"fixed\":false},{\"id\":\"p3\",\"pos\":[100,0],\"fixed\":false},{\"id\":\"p4\",\"pos\":[0,100],\"fixed\":false},{\"id\":\"p5\",\"pos\":[-300,100],\"fixed\":false},{\"id\":\"p6\",\"pos\":[0,100],\"fixed\":false}]"

///|
let bent_tube : String = "{\"kind\":\"round_tube\",\"diameter\":20,\"wall\":2}"

///|
let whole_chassis : String = "\"continuous\":true,\"lines\":[\"l1\",\"a1\",\"l2\"]"

///|
fn stock_model(
  curves : String,
  profile : String,
  more : String,
  after~ : String = "",
) -> Model raise {
  Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[{\"id\":1,\"name\":\"Chassis\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":99,\"c\":99,\"l\":99,\"a\":99},\{curves}}},{\"id\":2,\"name\":\"Frame1\",\"type\":\"frame_member\",\"suppressed\":false,\"path_sketch\":1,\"profile\":{\"source\":\"library\",\"profile\":\{profile}},\"section_face_order\":true,\{more}}\{after}]}",
    ),
  )
}

///|
fn stock_outcome(model : Model, step : Int32) -> String {
  match model.features()[step].outcome {
    Made => "made"
    NotCovered(why) => "not covered: \{why}"
    Failed(why) => why
    _ => "not built"
  }
}

///|
fn stock_bodies(model : Model) -> Array[(String, Shape)] raise {
  assert_eq(stock_outcome(model, 1), "made")
  model.own_bodies().to_owned().map(b => (b.name, b.shape))
}

///|
fn chassis_refusal(
  more : String,
  profile~ : String = bent_tube,
) -> String raise {
  stock_outcome(stock_model(chassis, profile, more), 1)
}

///|
test "explicit arcs make round and rectangular members without changing all lines" {
  for
    profile in [
      bent_tube, "{\"kind\":\"rect_tube\",\"width\":20,\"height\":10,\"wall\":2,\"outer_radius\":0}",
    ] {
    let arc = stock_bodies(stock_model(chassis, profile, "\"lines\":[\"a1\"]"))
    assert_eq(arc.length(), 1)
    let all = stock_bodies(stock_model(chassis, profile, "\"mirror\":false"))
    assert_eq(all.length(), 2)
  }
}

///|
test "a continuous round member traversed backwards has its closed form mass properties" {
  // r_o = 10, r_i = 8, R = 100: A = π(r_o² − r_i²) = 36π along L = 200 + Rπ/2 + 300.
  let area = 36.0 * FRAME_PI
  let length = 500.0 + 50.0 * FRAME_PI
  for lines in ["\"l2\",\"a1\",\"l1\"", "\"l1\",\"a1\",\"l2\""] {
    let made = stock_bodies(
      stock_model(
        chassis,
        bent_tube,
        "\"continuous\":true,\"lines\":[\{lines}],\"body_name\":\"Main hoop\"",
      ),
    )
    assert_eq(made.length(), 1)
    frame_is(
      made,
      "Main hoop",
      area * length,
      (-300.0, -200.0, -10.0),
      (110.0, 110.0, 10.0),
      part=1.0e-6,
    )
    let (_, middle) = stock_mass(brep_of(made[0].1))
    assert_true(
      close3(middle, (-15000.0 + 41.0) / length, (20000.0 + 41.0) / length, 0.0),
    )
  }
}

///|
test "a continuous rectangular member is its section area times the developed centreline" {
  let made = stock_bodies(
    stock_model(
      chassis,
      "{\"kind\":\"rect_tube\",\"width\":20,\"height\":10,\"wall\":2,\"outer_radius\":0}",
      "\{whole_chassis},\"body_name\":\"Hoop\"",
    ),
  )
  assert_eq(made.length(), 1)
  let (volume, _) = frame_tube_of(made, "Hoop")
  let wanted = 104.0 * (500.0 + 50.0 * FRAME_PI)
  assert_true((volume - wanted).abs() < 1.0e-6 * wanted)
}

///|
test "two compound spatial bends carry a rectangular section without restarting its up direction" {
  let line = (id : String, a : String, b : String) => {
    "{\"id\":\"\{id}\",\"space\":\"component\",\"fit\":[\{a},\{b}],\"pts\":[\{a},\{b}]}"
  }
  let arc = (id : String, a : String, b : String, c : String, n : String) => {
    "{\"id\":\"\{id}\",\"space\":\"component\",\"fit\":[],\"pts\":[\{a},\{b}],\"arc\":{\"start\":\{a},\"end\":\{b},\"center\":\{c},\"normal\":\{n},\"radius\":100}}"
  }
  let wires = [
    line("w1", "[100,-200,0]", "[100,0,0]"),
    arc("w2", "[100,0,0]", "[0,100,0]", "[0,0,0]", "[0,0,1]"),
    line("w3", "[0,100,0]", "[-200,100,0]"),
    arc("w4", "[-200,100,0]", "[-300,100,100]", "[-200,100,100]", "[0,1,0]"),
    line("w5", "[-300,100,100]", "[-300,100,400]"),
  ].join(",")
  let made = stock_bodies(
    stock_model(
      "\"curves\":[],\"points\":[],\"view\":{\"three_d\":true},\"wires\":[\{wires}]",
      "{\"kind\":\"bar\",\"width\":20,\"height\":10}",
      "\"continuous\":true,\"lines\":[\"w1\",\"w2\",\"w3\",\"w4\",\"w5\"],\"body_name\":\"Hoop\"",
    ),
  )
  // The 10 mm height is carried to X at the vertical end; restarting world up would swap it with the
  // width.
  frame_is(
    made,
    "Hoop",
    200.0 * (700.0 + 100.0 * FRAME_PI),
    (-305.0, -200.0, -5.0),
    (110.0, 110.0, 400.0),
    part=1.0e-6,
  )
}

///|
test "a tube wider than its bend radius is refused" {
  let why = chassis_refusal(
    whole_chassis,
    profile="{\"kind\":\"round_tube\",\"diameter\":250,\"wall\":2}",
  )
  assert_eq(
    why, "arc `a1`: the bend radius is too small for the anchored profile",
  )
}

///|
test "invalid continuous path selection is refused" {
  for
    p in [
      ("\"continuous\":true", "explicit"),
      (
        "\"continuous\":true,\"lines\":[\"l1\",\"l2\"]", "pick the curves in order along the path",
      ),
      (
        "\"continuous\":true,\"lines\":[\"l1\",\"l2\",\"a1\"]", "pick the curves in order along the path",
      ),
      ("\"continuous\":true,\"lines\":[\"l1\",\"a1\",\"a1\"]", "twice"),
    ] {
    let why = chassis_refusal(p.0)
    if !why.contains(p.1) {
      fail("\{p.0}: \{why}")
    }
  }
  let why = frame_run(
    frame_rectangle(),
    frame_tube,
    ",\"continuous\":true,\"lines\":[\"l1\",\"l2\"]",
  )
  assert_true(why is Err(why) && why.contains("tangent"))
}

///|
test "continuous stock refuses unsupported corner and fitting options" {
  let pair = "{\"id\":\"pair1\",\"a\":{\"type\":\"point\",\"p\":[0,0,0]},\"b\":{\"type\":\"point\",\"p\":[0,0,400]}}"
  for
    more in [
      "\"corner\":\"auto\"",
      "\"corner\":\"mitre\"",
      "\"corner\":\"butt\"",
      "\"corners\":[{\"members\":[{\"line\":\"l1\"},{\"line\":\"a1\"}],\"kind\":\"none\"}]",
      "\"fit_ends\":true",
      "\"coped\":true",
      "\"flip\":true",
      "\"gap\":\"0 mm\"",
      "\"pairs\":[\{pair}]",
      "\"up\":\"Y\"",
    ] {
    let why = chassis_refusal("\{whole_chassis},\{more}")
    if !why.contains("not supported yet") {
      fail("\{more}: \{why}")
    }
  }
  assert_eq(chassis_refusal(whole_chassis), "made")
}

///|
test "separate curves and point pairs keep none member identity and analytic volumes" {
  let pair = "{\"id\":\"pair1\",\"a\":{\"type\":\"point\",\"p\":[0,0,0]},\"b\":{\"type\":\"point\",\"p\":[0,0,400]}}"
  let made = stock_bodies(
    stock_model(
      chassis,
      bent_tube,
      "\"lines\":[\"a1\"],\"pairs\":[\{pair}],\"body_name\":\"Stock\"",
    ),
  )
  assert_eq(made.map(b => b.0), ["Stock", "Stock (2)"])
  let area = 36.0 * FRAME_PI
  let (bend, _) = frame_tube_of(made, "Stock")
  assert_true((bend / (area * 50.0 * FRAME_PI) - 1.0).abs() < 1.0e-6)
  let (post, _) = frame_tube_of(made, "Stock (2)")
  assert_true((post / (area * 400.0) - 1.0).abs() < 1.0e-6)
}

///|
test "rotate member refuses a curved path" {
  let turn = (line : String) => {
    ",{\"id\":3,\"name\":\"Rotate\",\"type\":\"frame_member_turn\",\"suppressed\":false,\"member\":{\"feature\":2,\"line\":\"\{line}\"},\"angle\":\"45 deg\"}"
  }
  let bar = "{\"kind\":\"bar\",\"width\":20,\"height\":10}"
  let model = stock_model(chassis, bar, whole_chassis, after=turn("$path"))
  assert_eq(
    stock_outcome(model, 2),
    "not supported yet: rotation on curved frame members",
  )
  let model = stock_model(chassis, bar, whole_chassis, after=turn("l1"))
  assert_eq(stock_outcome(model, 2), "Line `l1` of its frame member is gone")
}

///|
test "a continuous straight member rotates about its profile centre" {
  let post = "\"curves\":[],\"points\":[],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"fit\":[[0,0,0],[0,0,300]],\"pts\":[[0,0,0],[0,0,300]]}]"
  let of = (after : String) => {
    let model = stock_model(
      post,
      frame_square,
      "\"continuous\":true,\"lines\":[\"w1\"],\"anchor\":\"bottom_left\",\"body_name\":\"Post\"",
      after~,
    )
    let made = stock_bodies(model)
    let brep = brep_of(made[0].1)
    let (volume, middle) = stock_mass(brep)
    (volume, middle, exact_box(brep))
  }
  let (flat, c, _) = of("")
  let (turned, d, box) = of(
    ",{\"id\":3,\"name\":\"Rotate\",\"type\":\"frame_member_turn\",\"suppressed\":false,\"member\":{\"feature\":2,\"line\":\"$path\"},\"angle\":\"45 deg\"}",
  )
  assert_true(close3(d, c.x, c.y, c.z))
  assert_true((box.hi.x - box.lo.x - 40.0 * 2.0.sqrt()).abs() < 1.0e-9 * 57.0)
  assert_true((turned / flat - 1.0).abs() < 1.0e-9)
}

///|
test "a nearly straight spline is not accepted as straight tube stock" {
  let model = stock_model(
    "\"curves\":[],\"points\":[],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"fit\":[[0,0,0],[100,1e-5,0],[200,0,0]],\"pts\":[[0,0,0],[200,0,0]]}]",
    frame_round, "\"lines\":[\"w1\"]",
  )
  assert_true(
    stock_outcome(model, 1).contains("straight line or an exact circular arc"),
  )
}
