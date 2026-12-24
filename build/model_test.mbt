// What the web app 0.70.0 gave for the same designs, and
// `extrude_start_offset_caps_are_named_consistently_across_rotations` of
// `crates/doc/src/tests.rs`.

///|
/// A plate of 40 by 30, with a hole or two islands' worth of curves given in `more`.
fn plate(
  extent : String,
  plane~ : String = "XY",
  more~ : String = "",
  features~ : String = "",
  params~ : String = "",
  body_names~ : String = "\"Body1\"",
  format~ : Int32 = 99,
) -> Bytes {
  @utf8.encode(
    (
      $|{"format":"solidcraft/\{format}","name":"t","units":"mm","next_id":90,"params":[\{params}],
      $|"features":[{"id":1,"name":"Sketch1","type":"sketch","plane":{"name":"\{plane}","type":"origin"},
      $|"sketch":{"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"id":"p1","pos":[0.0,0.0]},
      $|{"id":"p2","pos":[40.0,0.0]},{"id":"p3","pos":[40.0,30.0]},{"id":"p4","pos":[0.0,30.0]}],
      $|"curves":[{"a":1,"b":2,"id":"l1","type":"line"},{"a":2,"b":3,"id":"l2","type":"line"},
      $|{"a":3,"b":4,"id":"l3","type":"line"},{"a":4,"b":1,"id":"l4","type":"line"}\{more}],
      $|"constraints":[],"counters":{"l":4,"p":4}}},
      $|{"id":2,"name":"Extrude1","type":"extrude","sketch":1,"operation":"new_body","body_names":[\{body_names}],
      $|"profiles":{"type":"all"},"extent":\{extent}}\{features}]}
    ),
  )
}

///|
fn extent(more : String) -> String {
  "{\"convention\":\"total_distance\",\"distance\":\"10\",\{more}}"
}

///|
fn body(model : @build.Model, name : String) -> @build.Body raise {
  guard model.own_bodies().iter().find_first(b => b.name == name) is Some(b) else {
    fail("no body \{name}")
  }
  b
}

///|
fn face_names(body : @build.Body) -> String {
  body.shape.faces.map(f => f.name).join(" ")
}

///|
fn levels(body : @build.Body) -> (Double, Double) raise {
  guard body.prism is Some(p) else { fail("no prism") }
  (p.lo, p.hi)
}

///|
test "each kind of extent has its levels and names its caps" {
  let sides = "F2:side:l1 F2:side:l2 F2:side:l3 F2:side:l4"
  for
    row in [
      ("\"direction\":\"positive\"", 0.0, 10.0, "F2:top", "F2:start"),
      ("\"direction\":\"negative\"", -10.0, 0.0, "F2:start", "F2:bottom"),
      ("\"direction\":\"symmetric\"", -5.0, 5.0, "F2:top", "F2:bottom"),
      (
        "\"direction\":\"positive\",\"start_offset\":\"7.3\"", 7.3, 17.3, "F2:top#2",
        "F2:top#1",
      ),
      (
        "\"direction\":\"positive\",\"start_offset\":\"-50\"", -50.0, -40.0, "F2:bottom#2",
        "F2:bottom#1",
      ),
      (
        "\"direction\":\"positive\",\"distance2\":\"4\"", -4.0, 10.0, "F2:top", "F2:bottom",
      ),
    ] {
    let (more, lo, hi, high, low) = row
    let model = @build.Model::open(plate(extent(more)))
    let made = body(model, "Body1")
    assert_eq(levels(made), (lo, hi))
    let names = made.shape.faces.map(f => f.name)
    assert_eq(names.length(), 6)
    for name in [high, low, ..sides.split(" ").map(s => s.to_owned())] {
      assert_true(names.contains(name), msg="\{name} in \{names.join(" ")}")
    }
    // The names lie where they say: the high cap's face is at `hi`.
    let brep = made.shape.brep.unwrap()
    guard brep.faces[names.search(high).unwrap()].surface is Plane(origin~, ..) else {
      fail("a cap is flat")
    }
    assert_eq(origin.z, hi)
  }
}

///|
test "a distance follows its parameters" {
  let params =
    #|{"name":"high","expr":"12","unit":"mm"}
  let bytes = plate(
    "{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"high / 2 + 1\"}",
    params~,
    features=",{\"id\":3,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[100,0,0],\"length\":\"5\",\"width\":\"6\",\"height\":\"7\",\"operation\":\"new_body\",\"body_names\":[\"Other\"]}",
  )
  let model = @build.Model::open(bytes)
  assert_eq(levels(body(model, "Body1")), (0.0, 7.0))
  assert_eq(model.uses("high"), 1)
  let before = body(model, "Other").shape.revision
  let was = body(model, "Body1").shape.revision
  ignore(model.set_parameter("high", "20"))
  assert_eq(levels(body(model, "Body1")), (0.0, 11.0))
  // Only what reads the parameter is made again.
  assert_eq(body(model, "Other").shape.revision, before)
  assert_true(body(model, "Body1").shape.revision != was)
  // And the file holds the change.
  let again = @build.Model::open(model.save())
  assert_eq(levels(body(again, "Body1")), (0.0, 11.0))
}

///|
test "the marker shows the bodies after any step without making them again" {
  let model = @build.Model::open(
    plate(
      extent("\"direction\":\"positive\""),
      features=",{\"id\":3,\"name\":\"Move1\",\"type\":\"move\",\"bodies\":[\"Body1\"],\"translate\":[\"5\",\"0\",\"0\"]},{\"id\":4,\"name\":\"Remove1\",\"type\":\"remove\",\"bodies\":[\"Body1\"]}",
    ),
  )
  assert_eq(model.marker(), 4)
  assert_eq(model.bodies().length(), 0)
  model.set_marker(3)
  let moved = model.bodies()[0]
  assert_eq(moved.features, [1, 2])
  model.set_marker(2)
  let first = model.bodies()[0]
  assert_true(moved.revision != first.revision)
  assert_eq(
    moved.brep.unwrap().vertices[0].point.x - 5.0,
    first.brep.unwrap().vertices[0].point.x,
  )
  // A move keeps the names.
  assert_eq(moved.faces, first.faces)
  model.set_marker(0)
  assert_eq(model.bodies().length(), 0)
  model.set_marker(3)
  assert_eq(model.bodies()[0].revision, moved.revision)
  model.set_marker(99)
  assert_eq(model.marker(), 4)
}

///|
test "what can't be rebuilt is said and marks the bodies" {
  let model = @build.Model::open(
    plate(
      extent("\"direction\":\"positive\""),
      features=",{\"id\":3,\"name\":\"Mystery1\",\"type\":\"mystery\",\"body\":\"Body1\"},{\"id\":4,\"name\":\"Coil9\",\"type\":\"mystery_coil\",\"operation\":\"new_body\",\"body_names\":[\"Spring\"]}",
    ),
  )
  let results = model.features()
  assert_true(results[2].outcome is NotCovered(_))
  assert_eq(
    results[2].reason(),
    Some("Not rebuilt: the feature type `mystery` can't be rebuilt yet."),
  )
  let shown = model.bodies()
  assert_eq(shown.map(b => b.name), ["Body1", "Spring"])
  assert_true(shown[0].brep is Some(_))
  assert_eq(
    shown[0].not_final,
    Some(
      "Mystery1 is missing from it: the feature type `mystery` can't be rebuilt yet.",
    ),
  )
  assert_true(shown[1].brep is None && shown[1].not_final is Some(_))
}

///|
test "refusals say what the app says" {
  let reason = (bytes : Bytes, i : Int32) => {
    @build.Model::open(bytes).features()[i].reason()
  }
  assert_eq(
    reason(
      plate(
        "{\"convention\":\"total_distance\",\"direction\":\"positive\",\"distance\":\"0\"}",
      ),
      1,
    ),
    Some("invalid input: extrude distance is zero"),
  )
  let positive = extent("\"direction\":\"positive\"")
  let removed = plate(
    positive,
    features=",{\"id\":3,\"name\":\"Remove1\",\"type\":\"remove\",\"bodies\":[\"Nope\"]}",
  )
  assert_eq(reason(removed, 2), Some("unknown body `Nope`"))
  let early = plate(
    positive,
    features=",{\"id\":3,\"name\":\"Extrude2\",\"type\":\"extrude\",\"sketch\":77,\"operation\":\"new_body\",\"profiles\":{\"type\":\"all\"},\"extent\":\{positive}}",
  )
  assert_eq(
    reason(early, 2),
    Some("unknown sketch `77` (it must come earlier in the timeline)"),
  )
}

///|
test "bodies share out names" {
  let positive = extent("\"direction\":\"positive\"")
  let again = (id : Int32, names : String) => {
    ",{\"id\":\{id},\"name\":\"E\",\"type\":\"extrude\",\"sketch\":1,\"operation\":\"new_body\",\"body_names\":[\{names}],\"profiles\":{\"type\":\"all\"},\"extent\":\{positive}}"
  }
  let model = @build.Model::open(
    plate(
      positive,
      body_names="\"Plate\"",
      features=again(3, "\"Plate\"") + again(4, "") + again(5, ""),
    ),
  )
  assert_eq(model.own_bodies().map(b => b.name), [
    "Plate", "Plate (2)", "Body1", "Body2",
  ])
}

///|
test "a start offset names its caps by height whichever point comes first" {
  let pts = [
    (25.0, 0.0),
    (0.0, 5.0),
    (0.0, 20.0),
    (15.0, 35.0),
    (25.0, 5.0),
    (30.0, 20.0),
    (20.0, 30.0),
    (25.0, 45.0),
    (40.0, 40.0),
    (30.0, 40.0),
    (30.0, 30.0),
    (40.0, 20.0),
  ]
  for rot in 0..<12 {
    let points = Array::makei(12, i => {
      let (x, y) = pts[(i + rot) % 12]
      "{\"id\":\"p\{i}\",\"pos\":[\{x},\{y}]}"
    })
    let curves = Array::makei(12, i => {
      "{\"a\":\{i + 1},\"b\":\{(i + 1) % 12 + 1},\"id\":\"l\{i}\",\"type\":\"line\"}"
    })
    let text = "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":9,\"params\":[],\"features\":[{\"id\":1,\"name\":\"S\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}},{\"id\":2,\"name\":\"Plate\",\"type\":\"extrude\",\"sketch\":1,\"operation\":\"new_body\",\"profiles\":{\"type\":\"all\"},\"extent\":{\"convention\":\"total_distance\",\"distance\":\"1\",\"direction\":\"positive\",\"start_offset\":\"4\"}}]}"
    let model = @build.Model::open(@utf8.encode(text))
    guard model.own_bodies() is [body, ..] else {
      fail("rot \{rot}: \{@debug.to_string(model.features()[1].reason())}")
    }
    let brep = body.shape.brep.unwrap()
    let at = (name : String) => {
      let i = body.shape.faces.search_by(f => f.name == name).unwrap()
      guard brep.faces[i].surface is Plane(origin~, ..) else {
        fail("a cap is flat")
      }
      origin.z
    }
    assert_true((at("F2:top#1") - 4.0).abs() < 1.0e-4)
    assert_true((at("F2:top#2") - 5.0).abs() < 1.0e-4)
  }
}

///|
test "damaged designs are refused or reported, never a crash" {
  let good = plate(extent("\"direction\":\"positive\""))
  let text = @utf8.decode(good)
  for
    swap in [
      ("\"sketch\":1", "\"sketch\":null"),
      ("\"distance\":\"10\"", "\"distance\":[]"),
      ("\"distance\":\"10\"", "\"distance\":\"1e999\""),
      ("\"distance\":\"10\"", "\"distance\":\"nope\""),
      ("\"direction\":\"positive\"", "\"direction\":\"up\""),
      ("{\"type\":\"all\"}", "{\"type\":\"loops\"}"),
      ("{\"type\":\"all\"}", "[1]"),
      ("\"a\":1,\"b\":2", "\"a\":1,\"b\":200"),
      ("[40.0,30.0]", "[1e308,-1e308]"),
      ("\"type\":\"origin\"", "\"type\":\"construction\",\"feature\":2"),
      ("\"extent\":", "\"extents\":"),
      ("\"body_names\":[\"Body1\"]", "\"body_names\":3"),
    ] {
    let text = text.replace(old=swap.0, new=swap.1)
    let model = @build.Model::open(@utf8.encode(text)) catch { _ => continue }
    ignore(model.bodies())
    for i in -1..<4 {
      ignore(model.inputs(i))
    }
  }
}
