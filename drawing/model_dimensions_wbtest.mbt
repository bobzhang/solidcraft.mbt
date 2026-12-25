// The model's own dimensions in a view: the cases of
// crates/engine/src/cmd/drawing_model_dimensions_tests.rs, with their numbers.

///|
/// Sketch 1 on XY: points p0, p1…, curves and constraints as given.
fn driven_sketch(
  points : Array[(Double, Double)],
  curves : Array[String],
  constraints : Array[String],
) -> String {
  let points = points.mapi((i, p) => {
    "{\"id\":\"p\{i}\",\"pos\":[\{p.0},\{p.1}],\"fixed\":false}"
  })
  let constraints = constraints.mapi((i, c) => "{\"id\":\"k\{i}\",\{c}}")
  "{\"id\":1,\"name\":\"S\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"counters\":{},\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[\{constraints.join(",")}]}}"
}

///|
fn side_line(id : String, a : Int32, b : Int32) -> String {
  "{\"id\":\"\{id}\",\"type\":\"line\",\"a\":\{a},\"b\":\{b},\"construction\":false}"
}

///|
/// Extrude 2 of the whole sketch, ten up.
let ten_up =
  #|{"id":2,"name":"E","type":"extrude","suppressed":false,"sketch":1,"profiles":{"type":"drawn_material"},"operation":"new_body","extent":{"convention":"total_distance","direction":"positive","distance":"10"}}

///|
/// A drawing of the design with these views at 1:1, and what each view brings in.
fn brought(
  steps : Array[String],
  directions : Array[NamedView],
) -> (Drawing, Bodies, Array[ModelDimensions]) raise {
  let model = hole_model(steps)
  let bodies = Bodies::of(model)
  let ids = IdSource::seeded(6UL)
  let mut d = Drawing::new("D", a_sheet("a1"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let out = []
  for i, direction in directions {
    let at = vec2(200.0 + 250.0 * i.to_double(), 300.0)
    let (next, view) = d.add_base(
      d.sheets[0].id,
      direction,
      Some(at),
      settings,
      bodies,
      ids,
    )
    let (next, made) = next.add_model_dimensions(
      view,
      model,
      bodies,
      ids,
      lettering=test_letters(),
    )
    d = next
    out.push(made)
  }
  (d, bodies, out)
}

///|
fn ModelDimension::label(self : ModelDimension) -> String {
  match self {
    OfSketch(_, name) | OfFeature(_, name) => name
  }
}

///|
/// What came in: each model dimension's name, and what it reads.
fn read_of(
  d : Drawing,
  bodies : Bodies,
  made : ModelDimensions,
) -> Array[(String, Double)] raise {
  made.added.map(one => {
    let read = d.read_dimension(one.0, bodies)
    let value = if read.is_angle { read.value * 180.0 / PI } else { read.value }
    (one.1.label(), (value * 1.0e6).round() / 1.0e6)
  })
}

///|
fn skipped_of(made : ModelDimensions) -> Array[(String, String)] {
  made.skipped.map(one => (one.0.label(), one.1.name()))
}

///|
test "each model dimension shows in one view only" {
  let plate = driven_sketch(
    [(0.0, 0.0), (100.0, 0.0), (100.0, 60.0), (0.0, 60.0)],
    [
      side_line("bottom", 0, 1),
      side_line("right", 1, 2),
      side_line("top", 2, 3),
      side_line("left", 3, 0),
    ],
    [
      "\"type\":\"length\",\"l\":0,\"value\":100", "\"type\":\"length\",\"l\":1,\"value\":60",
    ],
  )
  let (d, bodies, made) = brought([plate, ten_up], [Top, Front, Top])
  assert_eq(read_of(d, bodies, made[0]), [("k0", 100.0), ("k1", 60.0)])
  assert_eq(skipped_of(made[0]), [("Distance", "unmeasurable")])
  assert_eq(read_of(d, bodies, made[1]), [("Distance", 10.0)])
  assert_eq(skipped_of(made[1]), [
    ("k0", "already_shown"),
    ("k1", "already_shown"),
  ])
  assert_eq(made[1].skipped[0].1, AlreadyShown(made[0].added[0].0))
  assert_true(made[2].added.is_empty())
  assert_eq(skipped_of(made[2]).map(one => one.1), [
    "already_shown", "already_shown", "already_shown",
  ])
  // Taken away, its model dimension is free again.
  assert_eq(d.stored("dimensions").length(), 3)
  let less = d.remove_dimension(made[1].added[0].0)
  assert_true(less.showing(OfFeature(2UL, "Distance")) is None)
}

///|
test "each kind of a sketch's dimension comes in as its drawing dimension" {
  let quad = driven_sketch(
    [
      (0.0, 0.0),
      (100.0, 0.0),
      (80.0, 40.0),
      (0.0, 40.0),
      (150.0, 20.0),
      (150.0, -40.0),
      (160.0, -40.0),
      (140.0, -40.0),
    ],
    [
      side_line("bottom", 0, 1),
      side_line("slant", 1, 2),
      side_line("top", 2, 3),
      side_line("left", 3, 0),
      "{\"id\":\"c\",\"type\":\"circle\",\"c\":4,\"r\":10,\"construction\":false}",
      "{\"id\":\"arc\",\"type\":\"arc\",\"c\":5,\"a\":6,\"b\":7,\"construction\":false}",
      side_line("across", 7, 6),
    ],
    [
      "\"type\":\"length\",\"l\":2,\"value\":80", "\"type\":\"distance_x\",\"p\":0,\"q\":2,\"value\":80",
      "\"type\":\"distance_y\",\"p\":0,\"q\":3,\"value\":40", "\"type\":\"distance\",\"p\":0,\"q\":2,\"value\":89.44271909999159",
      "\"type\":\"angle\",\"a\":0,\"b\":1,\"value\":2.0344439357957027", "\"type\":\"diameter\",\"c\":4,\"value\":20",
      "\"type\":\"radius\",\"c\":5,\"value\":10", "\"type\":\"point_line_distance\",\"p\":2,\"l\":0,\"value\":40",
      "\"type\":\"length\",\"l\":3,\"value\":40,\"driven\":true",
    ],
  )
  let (d, bodies, made) = brought([quad, ten_up], [Top])
  assert_eq(read_of(d, bodies, made[0]), [
    ("k0", 80.0),
    ("k1", 80.0),
    ("k2", 40.0),
    ("k3", 89.442719),
    ("k4", 116.565051),
    ("k5", 20.0),
    ("k6", 10.0),
    ("k7", 40.0),
  ])
  assert_eq(skipped_of(made[0]), [
    ("k8", "driven"),
    ("Distance", "unmeasurable"),
  ])
  // Seen from the side none of them can be read.
  let (_, _, made) = brought([quad, ten_up], [Front])
  assert_eq(made[0].skipped.filter(s => s.1 is NotFaceOn).length(), 8)
}

///|
test "a box's, a hole's and a cylinder's sizes come in" {
  let steps = [
    a_box(1, "0,0,0", (100.0, 60.0, 10.0), "new_body"),
    a_hole("30,30,10", "8 mm", ""),
    "{\"id\":3,\"name\":\"C\",\"type\":\"cylinder\",\"base\":[200,0,0],\"axis\":[0,0,1],\"radius\":\"12 mm\",\"height\":\"30 mm\",\"operation\":\"new_body\"}",
  ]
  let (d, bodies, made) = brought(steps, [Top, Front])
  assert_eq(read_of(d, bodies, made[0]), [
    ("Length", 100.0),
    ("Width", 60.0),
    ("Diameter", 8.0),
    ("Radius", 12.0),
  ])
  assert_eq(read_of(d, bodies, made[1]), [("Height", 10.0), ("Height", 30.0)])
  // From the front alone a hole and a cylinder are read between their outlines.
  let (d, bodies, made) = brought(steps, [Front])
  assert_eq(read_of(d, bodies, made[0]), [
    ("Length", 100.0),
    ("Height", 10.0),
    ("Diameter", 8.0),
    ("Radius", 24.0),
    ("Height", 30.0),
  ])
}

///|
fn drawn_ring(id : String, c : Int32, r : Double) -> String {
  "{\"id\":\"\{id}\",\"type\":\"circle\",\"c\":\{c},\"r\":\{r},\"construction\":false}"
}

///|
/// Which outlines a dimension between two walls takes, whether the far ones.
fn far_sides(d : Drawing, id : UInt64) -> (Bool, Bool) raise {
  guard Dimension::read(d.record_of(Dimension, id)).kind is Outlines(a, b, _) else {
    fail("not between outlines")
  }
  (a.far, b.far)
}

///|
/// The gap 30 - 5 - 8 = 17 and the overall 50 + 5 + 4 = 59 of a plate's holes.
test "a distance between two circles comes in between their walls" {
  let plate = driven_sketch(
    [
      (0.0, 0.0),
      (100.0, 0.0),
      (80.0, 40.0),
      (0.0, 40.0),
      (20.0, 20.0),
      (50.0, 20.0),
      (70.0, 20.0),
    ],
    [
      side_line("bottom", 0, 1),
      side_line("slant", 1, 2),
      side_line("top", 2, 3),
      side_line("left", 3, 0),
      drawn_ring("near_hole", 4, 5.0),
      drawn_ring("next_hole", 5, 8.0),
      drawn_ring("far_hole", 6, 4.0),
    ],
    [
      "\"type\":\"circle_circle_distance\",\"a\":4,\"b\":5,\"value\":17", "\"type\":\"circle_circle_distance\",\"a\":4,\"b\":6,\"value\":59,\"circles\":\"overall\"",
      "\"type\":\"circle_circle_distance\",\"a\":4,\"b\":5,\"value\":17,\"axis\":\"horizontal\"",
    ],
  )
  let (d, bodies, made) = brought([plate, ten_up], [Top, Front])
  assert_true(made[0].added.is_empty())
  assert_true(made[0].skipped[0].2.contains("face on"))
  assert_true(made[0].skipped[2].2.contains("along x or y"))
  assert_eq(read_of(d, bodies, made[1]), [
    ("k0", 17.0),
    ("k1", 59.0),
    ("Distance", 10.0),
  ])
  assert_eq(far_sides(d, made[1].added[0].0), (false, false))
  assert_eq(far_sides(d, made[1].added[1].0), (true, true))
  // Seen along the line of the holes their walls lie one behind the other.
  let (_, _, made) = brought([plate, ten_up], [Right])
  assert_eq(skipped_of(made[0])[:2].to_owned().map(s => s.0), ["k0", "k1"])
  assert_eq(made[0].added.length(), 1)
}

///|
/// A hole of 5 in a disc of 15, 5 off its centre: 15 - 5 - 5 = 5 at the thinnest.
test "a ring's thinnest wall comes in from near to far" {
  let washer = driven_sketch(
    [(200.0, 20.0), (205.0, 20.0)],
    [drawn_ring("outside", 0, 15.0), drawn_ring("inside", 1, 5.0)],
    [
      "\"type\":\"circle_circle_distance\",\"a\":1,\"b\":0,\"value\":5,\"circles\":\"nested\"",
    ],
  )
  let (d, bodies, made) = brought([washer, ten_up], [Front])
  assert_eq(read_of(d, bodies, made[0]), [("k0", 5.0), ("Distance", 10.0)])
  let sides = far_sides(d, made[0].added[0].0)
  assert_true(sides.0 != sides.1)
}

///|
/// Built to both sides of its sketch, a circle has no edge where the sketch drew it.
test "circles built off their sketch's plane and the distance of their centres come in" {
  let discs = driven_sketch(
    [(0.0, 0.0), (50.0, 0.0)],
    [drawn_ring("boss", 0, 15.0), drawn_ring("pin", 1, 7.5)],
    [
      "\"type\":\"diameter\",\"c\":0,\"value\":30", "\"type\":\"radius\",\"c\":1,\"value\":7.5",
      "\"type\":\"distance\",\"p\":0,\"q\":1,\"value\":50", "\"type\":\"diameter\",\"c\":0,\"value\":31",
    ],
  )
  let (d, bodies, made) = brought(
    [discs, ten_up.replace(old="positive", new="symmetric")],
    [Top],
  )
  assert_eq(read_of(d, bodies, made[0]), [
    ("k0", 30.0),
    ("k1", 7.5),
    ("k2", 50.0),
  ])
  // One that reads another value isn't brought in.
  assert_eq(skipped_of(made[0])[0], ("k3", "value_differs"))
}

///|
test "a suppressed sketch's dimensions are named" {
  let discs = driven_sketch([(0.0, 0.0)], [drawn_ring("boss", 0, 15.0)], [
    "\"type\":\"diameter\",\"c\":0,\"value\":30",
  ])
  let box = a_box(3, "0,0,0", (10.0, 10.0, 10.0), "new_body")
  let off = discs.replace(old="\"suppressed\":false", new="\"suppressed\":true")
  let (_, _, made) = brought([off, box], [Top])
  assert_eq(skipped_of(made[0])[0], ("k0", "not_found"))
  assert_true(made[0].skipped[0].2.contains("suppressed"))
}
