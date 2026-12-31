// Flat pattern views and the dimensions on them. The numbers are those of the tests of
// crates/doc/src/drawing/flat_ref.rs and crates/engine/src/cmd/drawing_dimension_tests.rs.

///|
/// A flat 2 mm thick with round cut-outs 2 mm in radius at `xs` along y = 35, and bend lines along
/// x, each from where to where, its y and the panel it makes.
fn a_flat(
  xs : Array[Double],
  bends~ : Array[(Double, Double, Double, String?)] = [],
) -> FlatFeatures {
  {
    edges: [],
    corners: [],
    holes: xs.map(x => (vec2(x, 35.0), 2.0, [])),
    bends: Array::makei(bends.length(), i => {
      let (from, to, y, made) = bends[i]
      (i + 1, vec2(from, y), vec2(to, y), made)
    }),
    bends_known: bends.all(b => b.3 is Some(_)),
    thickness: 2.0,
  }
}

///|
fn FlatFeatures::saved(
  self : FlatFeatures,
  kind : String,
  n : Int32,
) -> FlatRef {
  self.places().filter(p => p.0 == kind)[n].1
}

///|
fn refused_as(why : String, what : () -> Unit raise) -> Bool {
  try what() catch {
    Invalid(said) | NotYet(said) => said.contains(why)
    _ => false
  } noraise {
    _ => false
  }
}

///|
test "a removed hole of a row is never taken for its neighbour" {
  let end = a_flat([10.0, 18.0, 26.0, 34.0]).saved("circle", 0)
  assert_true(
    end is FlatHole({ x: 10.0, y: 35.0, }, apart=Some(8.0), made=None),
  )
  let without_it = a_flat([18.0, 26.0, 34.0])
  assert_true(refused_as(AMBIGUOUS, () => ignore(without_it.hole(end))))
  // Saved before the spacing was: the neighbour's own says the same.
  assert_true(
    refused_as(AMBIGUOUS, () => {
      ignore(without_it.hole(FlatHole(vec2(10.0, 35.0), apart=None, made=None)))
    }),
  )
  assert_true(
    a_flat([13.0, 21.0, 29.0, 37.0]).hole(end)
    is ({ x: 13.0, y: 35.0, }, 2.0, false),
  )
}

///|
test "a removed bend of a close pair is never taken for the other" {
  let bends = (ys : Array[Double]) => {
    a_flat([], bends=ys.map(y => (0.0, 100.0, y, None)))
  }
  let second = bends([20.0, 26.0]).saved("bend", 1)
  assert_true(second is FlatBendLine(_, _, apart=Some(6.0), made=None))
  assert_true(refused_as(AMBIGUOUS, () => ignore(bends([20.0]).find(second))))
  assert_true(
    bends([21.0, 27.0]).find(second).line
    is Some(({ y: 27.0, .. }, { y: 27.0, .. })),
  )
}

///|
test "a cut-out is found by its cut" {
  let flat = (holes : Array[(Double, String)]) => {
    ..a_flat([]),
    holes: holes.map(h => (vec2(h.0, 35.0), 2.0, ["F\{h.1}:side:c1"])),
  }
  let saved = FlatHole(
    vec2(30.0, 35.0),
    apart=Some(8.0),
    made=Some({ feature: 7UL, drilled: false, what: "c1", }),
  )
  assert_true(
    flat([(38.0, "9"), (130.0, "7")]).hole(saved)
    is ({ x: 130.0, .. }, 2.0, false),
  )
  assert_true(
    refused_as("has none now", () => ignore(flat([(38.0, "9")]).hole(saved))),
  )
  // Told by its place alone, it says so.
  assert_true(flat([(30.0, "9")]).hole(saved) is ({ x: 30.0, .. }, 2.0, true))
  let row = flat([(30.0, "7"), (38.0, "7"), (46.0, "7")])
  assert_true(
    row.hole(
      FlatHole(
        vec2(38.0, 35.0),
        apart=Some(8.0),
        made=Some({ feature: 7UL, drilled: false, what: "c1", }),
      ),
    )
    is ({ x: 38.0, .. }, 2.0, false),
  )
}

///|
test "a bend line is found by the flange it makes" {
  let a = "F3/F2/side.l1"
  let b = "F4/F2/side.l3"
  let saved = a_flat([], bends=[
    (0.0, 100.0, 20.0, Some(a)),
    (0.0, 100.0, 26.0, Some(b)),
  ]).saved("bend", 1)
  assert_true(saved is FlatBendLine(_, _, made=Some("F4/F2/side.l3"), ..))
  let moved = a_flat([], bends=[
    (0.0, 100.0, 20.0, Some(a)),
    (0.0, 100.0, 126.0, Some(b)),
  ])
  assert_true(moved.find(saved).line is Some(({ y: 126.0, .. }, _)))
  assert_true(
    refused_as("no bend making that flange", () => {
      ignore(a_flat([], bends=[(0.0, 100.0, 20.0, Some(a))]).find(saved))
    }),
  )
  let parted = a_flat([], bends=[
    (0.0, 40.0, 26.0, Some(b)),
    (60.0, 100.0, 26.0, Some(b)),
  ])
  assert_true(
    parted.find(saved)
    is { line: Some(({ x: 0.0, .. }, { x: 40.0, .. })), by_place: false, .. },
  )
}

///|
test "a place saved on a flat is checked and written as it was" {
  for apart in [0.0, -1.0, 1.0e300] {
    assert_true(
      fails(() => {
        read_flat_ref({ "hole": { "at": [0, 0], "apart": Json::number(apart) } })
      }),
    )
  }
  assert_true(
    fails(() => read_flat_ref({ "edge": { "at": [0, 0], "away": [5, 0] } })),
  )
  let whole : Array[Json] = [
    {
      "bend": {
        "at": [1, 2],
        "along": [1, 0],
        "apart": 6,
        "made": "F3/F2/side.l3",
      },
    },
    {
      "hole": {
        "at": [1, 2],
        "apart": 6,
        "made": { "Hole": { "feature": 6, "curve": "c1" } },
      },
    },
    {
      "hole": {
        "at": [1, 2],
        "made": { "Drill": { "feature": 6, "role": "bore" } },
      },
    },
    { "corner": { "at": [1, 2], "away": [[1, 0], [0, -1]] } },
    { "edge": { "at": [1, 2], "away": [0, 1] } },
  ]
  for json in whole {
    assert_eq(read_flat_ref(json).to_json().stringify(), json.stringify())
  }
}

///|
/// A 2 mm plate of 100 by 60 with a cut-out 10 across at (30, 35), and flanges on its edges at
/// y = 0, `height` high, and, when `second`, at y = 60.
fn flanged(
  height : Double,
  k : Double,
  first~ : Bool = true,
  second~ : Bool = false,
) -> String {
  let curves = [1, 2, 3, 4].map(i => {
    "{\"id\":\"l\{i}\",\"type\":\"line\",\"a\":\{i},\"b\":\{i % 4 + 1},\"construction\":false}"
  })
  let corners = [(0, 0), (100, 0), (100, 60), (0, 60), (30, 35)]
  let points = Array::makei(5, i => {
    "{\"id\":\"p\{i + 1}\",\"pos\":[\{corners[i].0},\{corners[i].1}],\"fixed\":false}"
  })
  let flange = (id : Int32, line : Int32, y : Int32, height : Double, on : Bool) => {
    "{\"id\":\{id},\"name\":\"flange\{id}\",\"type\":\"sheet_flange\",\"suppressed\":\{!on},\"edges\":[[50,\{y},2]],\"edge_names\":[\"F2:side:l\{line}|F2:top\"],\"height\":\"\{height}\",\"angle\":\"90 deg\",\"position\":\"inside\"}"
  }
  "{\"format\":\"solidcraft/99\",\"name\":\"plate\",\"units\":\"mm\",\"params\":[],\"next_id\":9,\"next_component_color_index\":0,\"sheet\":{\"active\":\"T2\",\"rules\":[{\"name\":\"T2\",\"thickness\":\"2 mm\",\"k_factor\":\"\{k}\",\"bend_radius\":\"1 mm\",\"gap\":\"0.5 mm\",\"relief_width\":\"Thickness\",\"relief_depth\":\"Thickness * 0.5\",\"corner_relief\":\"Thickness * 4.0\",\"corner_relief_shape\":\"notch\",\"hem_gap\":\"0.01 mm\"}]},\"features\":[" +
  "{\"id\":1,\"name\":\"Base\",\"type\":\"sketch\",\"suppressed\":false,\"plane\":{\"type\":\"origin\",\"name\":\"XY\"},\"sketch\":{\"constraints\":[],\"counters\":{\"l\":4,\"p\":5,\"c\":1},\"curves\":[" +
  curves.join(",") +
  ",{\"id\":\"c1\",\"type\":\"circle\",\"c\":5,\"r\":5,\"construction\":false}],\"points\":[{\"id\":\"origin\",\"pos\":[0,0],\"fixed\":true}," +
  points.join(",") +
  "]}},{\"id\":2,\"name\":\"base\",\"type\":\"sheet_base\",\"suppressed\":false,\"sketch\":1,\"profiles\":{\"type\":\"drawn_material\"},\"body_names\":[\"Plate\"],\"flip\":false}," +
  flange(3, 1, 0, height, first) +
  (if second { "," + flange(5, 3, 60, 15.0, true) } else { "" }) +
  "]}"
}

///|
/// The free edge of the flange, the bend line and the far edge of the flat, by their y.
fn heights_of(bodies : Bodies) -> (Double, Double, Double) raise {
  let flat = bodies.flat_features("Plate")
  let bend = flat.bends[0].1.y
  let ys = flat.edges.map(e => e.a.y)
  let low = ys.iter().fold(init=ys[0], fmin)
  let high = ys.iter().fold(init=ys[0], fmax)
  if (low - bend).abs() < (high - bend).abs() {
    (low, bend, high)
  } else {
    (high, bend, low)
  }
}

///|
/// A place on a flat view as it is picked: the point of the flat on the sheet.
fn Drawing::on_flat(
  self : Drawing,
  view : UInt64,
  bodies : Bodies,
  p : Vec2,
) -> Picked raise {
  let frame = bodies.view_frame(self.resolve(view), self.view_centre(view))
  self
  .pick(view, frame.to_paper(vec3(p.x, p.y, 0.0)), bodies)
  .unwrap_or_else(() => fail("nothing is picked"))
}

///|
fn Drawing::reads(
  self : Drawing,
  id : UInt64,
  bodies : Bodies,
) -> Double raise DrawingError {
  for json in self.stored("dimensions") {
    let d = Dimension::read(json)
    if d.id == id {
      return bodies.measured(d, self.resolve(d.view)).value
    }
  }
  raise Invalid("no dimension")
}

///|
test "dimensions on a flat pattern read its flat and follow it" {
  let (_, bodies) = bodies_of(flanged(20.0, 0.5))
  let (free, bend, far) = heights_of(bodies)
  let near = (a : Double, b : Double) => (a - b).abs() < 1.0e-6
  // The bend's middle: an arc of pi / 2 (1 + 0.5 2) laid flat.
  assert_true(near((free - far).abs(), 60.0 + 20.0 - 3.0 - 3.0 + PI))
  assert_true(near((free - bend).abs(), 20.0 - 3.0 + PI / 2.0))
  for one in [("1:1", 0, 1.0), ("1:2", 0, 0.5), ("1:1", 90, 1.0)] {
    let (scale, turn, factor) = one
    let ids = IdSource::seeded(3UL)
    let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
    let (d, view) = d.add_flat(
      d.sheets[0].id,
      "Plate",
      Turned(turn),
      Some(Scale::parse(scale)),
      Some(vec2(200.0, 150.0)),
      bodies,
      ids,
    )
    let pick = (x : Double, y : Double) => d.on_flat(view, bodies, vec2(x, y))
    let add = (d : Drawing, picks : Array[Picked]) => {
      d.add_dimension(view, picks, NewDimension::usual(), bodies, ids)
    }
    let side = if free < far { -1.0 } else { 1.0 }
    let hole = vec2(30.0, if free < far { 35.0 } else { -35.0 })
    let (d, to_bend) = add(d, [pick(50.0, free), pick(50.0, bend)])
    let (d, blank) = add(d, [pick(50.0, free), pick(50.0, far)])
    let (d, across) = add(d, [pick(hole.x + 5.0, hole.y)])
    let (d, from_left) = add(d, [pick(hole.x, hole.y), pick(0.0, hole.y)])
    assert_true(near(d.reads(to_bend, bodies), (free - bend).abs()))
    assert_true(near(d.reads(blank, bodies), (free - far).abs()))
    assert_true(near(d.reads(across, bodies), 10.0))
    assert_true(near(d.reads(from_left, bodies), 30.0))
    // Its line is 10 mm past the outline, on paper.
    for json in d.stored("dimensions") {
      let record = Dimension::read(json)
      if record.id == blank {
        assert_true(near(record.offset.abs(), 50.0 * factor + 10.0))
      }
    }
    // A taller flange, another bend allowance, another flange, and none.
    let (_, taller) = bodies_of(flanged(30.0, 0.5))
    assert_true(near(d.reads(to_bend, taller), (free - bend).abs() + 10.0))
    let (_, other) = bodies_of(flanged(20.0, 0.3))
    let (free, bend, _) = heights_of(other)
    assert_true(near(d.reads(to_bend, other), (free - bend).abs()))
    assert_true(!near(d.reads(to_bend, other), d.reads(to_bend, bodies)))
    let (_, both) = bodies_of(flanged(20.0, 0.5, second=true))
    assert_true(near(d.reads(to_bend, both), d.reads(to_bend, bodies)))
    assert_true(d.reads(blank, both) > d.reads(blank, bodies) + 10.0)
    let (_, without) = bodies_of(flanged(20.0, 0.5, first=false, second=true))
    assert_true(
      refused_as("no bend making that flange", () => {
        ignore(d.reads(to_bend, without))
      }),
    )
    assert_true(near(d.reads(from_left, without), 30.0))
    // What the flat hasn't: an angle of its lines, and a dimension of the model.
    assert_true(
      refused_as("aren't parallel", () => {
        ignore(add(d, [pick(50.0, bend), pick(0.0, hole.y)]))
      }),
    )
    ignore(side)
  }
}

///|
test "a flat pattern view says what it doesn't show and what isn't a sheet" {
  let (_, bodies) = bodies_of(flanged(20.0, 0.5))
  assert_eq(bodies.sheet_metal(), ["Plate"])
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  assert_true(
    fails(() => {
      d.add_flat(d.sheets[0].id, "Other", Turned(0), None, None, bodies, ids)
    }),
  )
  let (d, view) = d.add_flat(
    d.sheets[0].id,
    "Plate",
    Turned(0),
    None,
    None,
    bodies,
    ids,
  )
  // No view is made from it.
  assert_true(
    fails(() => d.add_projected(view, Side(Right), None, bodies, ids)),
  )
}
