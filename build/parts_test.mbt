// Holes, revolves, coils, spheres and edges found again: what the web app 0.70.0 gave for
// the same steps.

///|
fn design(features : Array[String], params~ : String = "") -> Bytes {
  @utf8.encode(
    "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":90,\"params\":[\{params}],\"features\":[\{features.join(",")}]}",
  )
}

///|
fn box(
  id : Int32,
  corner : String,
  size : String,
  operation : String,
) -> String {
  let sides = size.split(" ").map(s => s.to_owned()).to_array()
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{corner}],\"length\":\"\{sides[0]}\",\"width\":\"\{sides[1]}\",\"height\":\"\{sides[2]}\",\"operation\":\"\{operation}\"}"
}

///|
fn hole(id : Int32, at : String, face : String, more : String) -> String {
  "{\"id\":\{id},\"name\":\"Hole\{id}\",\"type\":\"hole\",\"at\":[\{at}],\"position\":[0,0,0],\"direction\":[0,0,-1],\"diameter\":\"4\",\"face_names\":[\"\{face}\"],\{more}}"
}

///|
fn made(model : @build.Model, i : Int32) -> Unit raise {
  if !(model.features()[i].outcome is Made) {
    fail("step \{i}: \{model.features()[i].reason().unwrap_or("")}")
  }
}

///|
fn counts(body : @build.Body) -> (Int32, Int32, Int32) raise {
  guard body.shape.brep is Some(brep) else { fail("no record") }
  (brep.faces.length(), brep.edges.length(), brep.vertices.length())
}

///|
test "holes are drilled from their face and named by their tools" {
  let simple = "\"hole\":{\"type\":\"simple\"}"
  let model = @build.Model::open(
    design(
      [
        box(1, "0,0,0", "40 30 10", "new_body"),
        hole(2, "\"left\",\"8\",\"10\"", "F1:+z", simple),
        hole(3, "\"30\",\"8\",\"10\"", "F1:+z", "\"depth\":\"6\"," + simple),
        hole(
          4, "\"20\",\"20\",\"10\"", "F1:+z", "\"hole\":{\"type\":\"counterbore\",\"cb_diameter\":\"8\",\"cb_depth\":\"3\"}",
        ),
      ],
      params="{\"name\":\"left\",\"expr\":\"7\",\"unit\":\"mm\"}",
    ),
  )
  for i in 1..<4 {
    made(model, i)
    assert_eq(model.features()[i].notes, [])
  }
  let plate = body(model, "Body1")
  // The box has 6, 12 and 8; each round wall adds itself, two circles and a seam, and each
  // floor or shoulder itself.
  assert_eq(counts(plate), (12, 24, 16))
  let names = plate.shape.faces.map(f => f.name)
  for
    name in [
      "F1:+z", "F2:bore:side:0", "F3:bore:base", "F3:bore:side:0", "F4:cbore:base",
      "F4:cbore:side:0", "F4:bore:side:0",
    ] {
    assert_true(names.contains(name), msg="\{name} in \{names.join(" ")}")
  }
  // The hole goes where its parameter says.
  ignore(model.set_parameter("left", "9"))
  let plate = body(model, "Body1")
  let k = plate.shape.faces.search_by(f => f.name == "F2:bore:side:0").unwrap()
  guard plate.shape.brep.unwrap().faces[k].surface is Cylinder(frame~, radius~) else {
    fail("a hole is round")
  }
  assert_eq((frame.origin.x, frame.origin.y, radius), (9.0, 8.0, 2.0))
}

///|
test "a hole whose face went away stays where it was placed and says so" {
  let hole = hole(
    3, "\"5\",\"5\",\"15\"", "F1:+z", "\"depth\":\"4\",\"hole\":{\"type\":\"simple\"}",
  )
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 30 10", "new_body"),
      box(2, "0,0,10", "12 12 5", "join"),
      hole,
    ]),
  )
  made(model, 2)
  assert_eq(model.features()[2].notes, [
    "the hole's position [5, 5, 15] is no longer on face `F1:+z`: it stays where it was placed",
  ])
}

///|
test "an edge that is gone is refused and leaves the body as it was" {
  let fillet = (id : Int32, edge : String) => {
    "{\"id\":\{id},\"name\":\"Fillet\{id}\",\"type\":\"fillet\",\"edges\":[[0,0,5]],\"edge_names\":[\"\{edge}\"],\"radius\":\"2\"}"
  }
  let model = @build.Model::open(
    design([
      box(1, "0,0,0", "40 30 10", "new_body"),
      fillet(2, "F1:-x|F1:-y"),
      fillet(3, "F1:-x|F1:+x"),
    ]),
  )
  made(model, 1)
  assert_eq(
    model.features()[2].reason(),
    Some(
      "Fillet3: the reference `F1:-x|F1:+x` no longer exists as it was picked; reselect it",
    ),
  )
  assert_true(model.features()[2].outcome is Failed(_))
  let block = body(model, "Body1")
  assert_eq(counts(block), (7, 15, 10))
  // The app shows it as it is; here it is also said not to be as it was meant.
  assert_eq(block.not_final, [
    "Fillet3 is missing from it: what it was picked on is not found any more.",
  ])
}

///|
test "a whole turn makes one face of each line off the axis" {
  let sketch = "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[5,0]},{\"id\":\"p2\",\"pos\":[12,0]},{\"id\":\"p3\",\"pos\":[12,9]},{\"id\":\"p4\",\"pos\":[5,9]}],\"curves\":[{\"a\":1,\"b\":2,\"id\":\"l1\",\"type\":\"line\"},{\"a\":2,\"b\":3,\"id\":\"l2\",\"type\":\"line\"},{\"a\":3,\"b\":4,\"id\":\"l3\",\"type\":\"line\"},{\"a\":4,\"b\":1,\"id\":\"l4\",\"type\":\"line\"}],\"constraints\":[]}}"
  let revolve = (angle : String, axis : String) => {
    "{\"id\":2,\"name\":\"Revolve1\",\"type\":\"revolve\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"angle\":\"\{angle}\",\"axis\":\{axis},\"convention\":\"sketch_normal\",\"join_profile_arcs\":true,\"join_profile_curves\":true,\"operation\":\"new_body\"}"
  }
  for
    axis in [
      "{\"type\":\"sketch_axis\",\"axis\":\"y\"}", "{\"type\":\"world\",\"axis\":\"Z\"}",
      "{\"type\":\"line\",\"origin\":[\"0\",\"0\",\"3\"],\"dir\":[0,0,2]}",
    ] {
    let model = @build.Model::open(design([sketch, revolve("360 deg", axis)]))
    made(model, 1)
    let ring = body(model, "Body1")
    // Four circles and a seam on each of the two round walls.
    assert_eq(counts(ring), (4, 6, 4))
    let names = ring.shape.faces.map(f => f.name)
    names.sort()
    assert_eq(names, ["F2:side:l1", "F2:side:l2", "F2:side:l3", "F2:side:l4"])
  }
  let reason = (angle : String, axis : String) => {
    @build.Model::open(design([sketch, revolve(angle, axis)])).features()[1].reason()
  }
  let y = "{\"type\":\"sketch_axis\",\"axis\":\"y\"}"
  assert_eq(
    reason("400 deg", y),
    Some(
      "the size of the revolve angle must be more than 0 and at most 360°; a negative angle turns the other way",
    ),
  )
  assert_eq(
    reason("360 deg", "{\"type\":\"world\",\"axis\":\"Y\"}"),
    Some("the Y axis does not lie in the sketch plane"),
  )
}

///|
test "a coil and a sphere are moved whole" {
  let model = @build.Model::open(
    design([
      "{\"id\":1,\"name\":\"Coil1\",\"type\":\"coil\",\"base\":[-79,-60,95],\"axis\":[0,0,-1],\"diameter\":\"10\",\"pitch\":\"2.8\",\"turns\":\"5\",\"section\":\"circular\",\"section_size\":\"1.2\",\"operation\":\"new_body\",\"body_names\":[\"Spring\"]}",
      "{\"id\":2,\"name\":\"Sphere1\",\"type\":\"sphere\",\"center\":[330,60,9],\"radius\":\"9\",\"operation\":\"new_body\",\"body_names\":[\"Ball\"]}",
      "{\"id\":3,\"name\":\"Move1\",\"type\":\"move\",\"bodies\":[\"Spring\",\"Ball\"],\"translate\":[\"5\",\"0\",\"1\"]}",
    ]),
  )
  made(model, 0)
  made(model, 1)
  let was = body(model, "Spring")
  made(model, 2)
  let spring = body(model, "Spring")
  assert_eq(spring.not_final, [])
  assert_eq(face_names(spring), "F1:face:0 F1:face:1 F1:face:2")
  assert_eq(face_names(body(model, "Ball")), "F2:side")
  assert_eq(counts(spring), counts(was))
  guard body(model, "Ball").shape.brep.unwrap().faces[0].surface
    is Sphere(frame~, radius~) else {
    fail("a ball is a sphere")
  }
  assert_eq((frame.origin.x, frame.origin.z, radius), (335.0, 10.0, 9.0))
}

///|
fn volume(body : @build.Body) -> Double raise {
  guard body.shape.brep is Some(brep) else { fail("no record") }
  @boolean.measure(brep).0
}

///|
fn near(a : Double, b : Double) -> Unit raise {
  assert_true((a - b).abs() <= 1.0e-9 * b.abs(), msg="\{a} is not \{b}")
}

///|
/// A sketch of one closed outline of straight sides, `l1` first.
fn outline(
  id : Int32,
  plane : String,
  corners : Array[(Double, Double)],
) -> String {
  let n = corners.length()
  let points = corners.mapi((i, p) => {
    "{\"id\":\"p\{i}\",\"pos\":[\{p.0},\{p.1}]}"
  })
  let curves = Array::makei(n, i => {
    "{\"a\":\{i},\"b\":\{(i + 1) % n},\"id\":\"l\{i + 1}\",\"type\":\"line\"}"
  })
  "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"plane\":{\"name\":\"\{plane}\",\"type\":\"origin\"},\"sketch\":{\"points\":[\{points.join(",")}],\"curves\":[\{curves.join(",")}],\"constraints\":[]}}"
}

///|
test "a dish is turned with a point on its axis" {
  // SELENE's reflector: two rows of cones, the innermost ones ending in points.
  let corners = [
    (0.0, -1.5),
    (7.0, -1.0625),
    (14.0, 0.25),
    (21.0, 2.4375),
    (28.0, 5.5),
    (35.0, 9.4375),
    (42.0, 14.25),
    (42.0, 15.75),
    (35.0, 10.9375),
    (28.0, 7.0),
    (21.0, 3.9375),
    (14.0, 1.75),
    (7.0, 0.4375),
    (0.0, 0.0),
  ]
  let model = @build.Model::open(
    design([
      outline(1, "XZ", corners),
      "{\"id\":2,\"name\":\"Revolve1\",\"type\":\"revolve\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"angle\":\"360 deg\",\"axis\":{\"type\":\"sketch_axis\",\"axis\":\"y\"},\"convention\":\"sketch_normal\",\"operation\":\"new_body\"}",
    ]),
  )
  made(model, 1)
  let dish = body(model, "Body1")
  assert_eq(counts(dish), (13, 25, 14))
  near(volume(dish), 8312.65416139858)
}

///|
test "copies, mirror images and scaled bodies stay round" {
  // The app gives 2102.654824574366 for each copy and 1.5 cubed of it for the scaled block.
  let post = "{\"id\":2,\"name\":\"Cylinder1\",\"type\":\"cylinder\",\"base\":[25,15,0],\"axis\":[0,0,1],\"radius\":\"4\",\"height\":\"12\",\"operation\":\"join\"}"
  let copy = (frames : String) => {
    "{\"id\":3,\"name\":\"Move1\",\"type\":\"move\",\"bodies\":[\"Body1\"],\"body_names\":[\"Copy\"],\"copy\":true,\"copy_frames\":\{frames},\"angle\":\"15 deg\",\"rotate_axis\":[0,0,1],\"translate\":[\"9\",\"0\",\"5\"]}"
  }
  let frame = "[1,0,0,0],[0,1,0,0],[0,0,1,0]"
  let model = @build.Model::open(
    design([
      box(1, "5,5,0", "20 10 8", "new_body"),
      post,
      copy("[[\{frame},[0,0,0,1]]]"),
      "{\"id\":4,\"name\":\"Mirror1\",\"type\":\"mirror\",\"bodies\":[\"Body1\"],\"body_names\":[\"Image\"],\"features\":[],\"plane\":{\"name\":\"YZ\",\"type\":\"origin\"}}",
      "{\"id\":5,\"name\":\"Scale1\",\"type\":\"scale\",\"bodies\":[\"Body1\"],\"factor\":\"1.5\",\"origin\":[0,0,0]}",
    ]),
  )
  for i in 1..<5 {
    made(model, i)
  }
  for name in ["Body1", "Copy", "Image"] {
    let part = body(model, name)
    assert_eq(counts(part), (8, 18, 12))
    assert_eq(part.not_final, [])
    let round = part.shape.brep.unwrap().faces
      .iter()
      .filter(f => f.surface is Cylinder(..))
    assert_eq(round.count(), 1)
    near(
      volume(part),
      if name == "Body1" {
        2102.654824574366 * 3.375
      } else {
        2102.654824574366
      },
    )
  }
  assert_eq(body(model, "Image").shape.faces[6].name, "F2:side@F4.1")
  // A frame that isn't one is refused, in the app's words.
  let bad = @build.Model::open(
    design([
      box(1, "5,5,0", "20 10 8", "new_body"),
      post,
      copy("[[\{frame},[0,0,0,2]]]"),
    ]),
  )
  assert_eq(bad.features()[2].reason(), Some("invalid Move copy placements"))
  // One from another component carries the copy there.
  let far = @build.Model::open(
    design([
      box(1, "5,5,0", "20 10 8", "new_body"),
      post,
      copy("[[\{frame},[0,0,100,1]]]"),
    ]),
  )
  made(far, 2)
  let low = body(far, "Copy").shape.brep.unwrap().vertices.fold(init=1.0e9, (
    z,
    v,
  ) => if v.point.z < z { v.point.z } else { z })
  assert_eq(low, 105.0)
}

///|
test "a box given a negative length goes the other way" {
  let model = @build.Model::open(
    design([box(1, "0,0,0", "-5 4 2", "new_body")]),
  )
  made(model, 0)
  let part = body(model, "Body1")
  near(volume(part), 40.0)
  assert_true(
    part.shape.brep.unwrap().vertices.all(v => {
      v.point.x >= -5.0 && v.point.x <= 0.0
    }),
  )
}

///|
test "a cut beside every body says so, whatever their shapes" {
  let model = @build.Model::open(
    design([
      "{\"id\":1,\"name\":\"Torus1\",\"type\":\"torus\",\"center\":[80,0,5],\"major\":\"15\",\"minor\":\"5\",\"operation\":\"new_body\"}",
      box(2, "500,0,0", "5 4 2", "cut"),
    ]),
  )
  made(model, 1)
  assert_eq(model.features()[1].notes, [
    "the cut removes no material; check that the box overlaps a body",
  ])
}

///|
test "arcs of one circle on either side of a split make one wall" {
  // A half disc drawn as two quarters.
  let sketch = "{\"id\":1,\"name\":\"Sketch1\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"points\":[{\"id\":\"c\",\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[10,0]},{\"id\":\"p2\",\"pos\":[0,10]},{\"id\":\"p3\",\"pos\":[-10,0]}],\"curves\":[{\"c\":0,\"a\":1,\"b\":2,\"id\":\"a1\",\"type\":\"arc\"},{\"c\":0,\"a\":2,\"b\":3,\"id\":\"a2\",\"type\":\"arc\"},{\"a\":3,\"b\":1,\"id\":\"l1\",\"type\":\"line\"}],\"constraints\":[]}}"
  let model = @build.Model::open(
    design([
      sketch, "{\"id\":2,\"name\":\"Extrude1\",\"type\":\"extrude\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"extent\":{\"direction\":\"positive\",\"distance\":\"3\"},\"operation\":\"new_body\"}",
    ]),
  )
  made(model, 1)
  let half = body(model, "Body1")
  assert_eq(counts(half), (4, 6, 4))
  near(volume(half), 150.0 * 3.141592653589793)
}

///|
test "a square swept along a line is a prism with a start and an end" {
  let path = "{\"id\":2,\"name\":\"Sketch2\",\"type\":\"sketch\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"sketch\":{\"points\":[{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,7]}],\"curves\":[{\"a\":0,\"b\":1,\"id\":\"l1\",\"type\":\"line\"}],\"constraints\":[]}}"
  let sweep = (more : String) => {
    "{\"id\":3,\"name\":\"Sweep1\",\"type\":\"sweep\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"path_sketch\":2,\"path\":[\"l1\"],\"operation\":\"new_body\"\{more}}"
  }
  let square = outline(1, "XY", [(0.0, 0.0), (4.0, 0.0), (4.0, 4.0), (0.0, 4.0)])
  let model = @build.Model::open(design([square, path, sweep("")]))
  made(model, 2)
  let bar = body(model, "Body1")
  near(volume(bar), 112.0)
  let names = bar.shape.faces.map(f => f.name)
  names.sort()
  assert_eq(names, [
    "F3:end", "F3:start", "F3:side:l1", "F3:side:l2", "F3:side:l3", "F3:side:l4",
  ])
  // Twisted about its corner it keeps its size.
  let twisted = @build.Model::open(
    design([square, path, sweep(",\"twist\":\"30 deg\"")]),
  )
  made(twisted, 2)
  let bar = body(twisted, "Body1")
  assert_eq(counts(bar), (6, 12, 8))
  assert_true((volume(bar) - 112.0).abs() <= 1.0e-6)
}

///|
/// The app's `cut_that_leaves_a_closed_cavity_says_so`, a cavity of 3.1² * 2 * pi mm³.
test "a cut that opens on no face says so" {
  let notes = (cutter : String) => {
    let model = @build.Model::open(
      design([box(1, "-10,-20,0", "20 20 10", "new_body"), cutter]),
    )
    made(model, 1)
    model.features()[1].notes
  }
  let magnet = (height : String) => {
    "{\"id\":2,\"name\":\"Logement\",\"type\":\"cylinder\",\"base\":[0,\"-2.2\",5],\"axis\":[0,1,0],\"radius\":\"3.1\",\"height\":\"\{height}\",\"operation\":\"cut\"}"
  }
  assert_eq(notes(magnet("2.3")), [])
  assert_eq(notes(magnet("2.0")), [
    "the cut leaves a closed cavity inside `Body1` that opens on no face, taking 60.38 mm³ (extend the tool through the face to open it)",
  ])
  assert_eq(notes(box(2, "-8,-18,1", "16 16 10", "cut")), [])
}

///|
test "what a combine or a cut leaves of the bodies is said" {
  let combine = (operation : String) => {
    "{\"id\":3,\"name\":\"Combine1\",\"type\":\"combine\",\"target\":\"Body1\",\"tools\":[\"Body2\"],\"operation\":\"\{operation}\",\"keep_tools\":true}"
  }
  let notes = (second : String, step : String) => {
    let model = @build.Model::open(
      design([box(1, "0,0,0", "10 10 10", "new_body"), second, step]),
    )
    made(model, 2)
    model.features()[2].notes
  }
  assert_eq(notes(box(2, "2,2,2", "6 6 6", "new_body"), combine("cut")), [
    "the cut leaves a closed cavity inside `Body1` that opens on no face, taking 216 mm³ (extend the tool through the face to open it)",
  ])
  assert_eq(notes(box(2, "20,0,0", "6 6 6", "new_body"), combine("join")), [
    "Combine Join keeps the 2 separate pieces of `Body1` in one body",
  ])
  assert_eq(notes(box(2, "-1,-1,-1", "12 12 12", "new_body"), combine("cut")), [
    "the cut removes all of `Body1`",
  ])
  assert_eq(
    notes(
      box(2, "50,0,0", "6 6 6", "new_body"),
      box(3, "-1,-1,-1", "12 12 12", "cut"),
    ),
    ["the cut removes all of `Body1`"],
  )
}

///|
test "holes at sketch points are named by them and go into the material" {
  let sketch = (more : String) => {
    "{\"id\":2,\"name\":\"P\",\"type\":\"sketch\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,5],\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]}},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},{\"id\":\"q0\",\"pos\":[10,10]},{\"id\":\"q1\",\"pos\":[\{more}]}],\"curves\":[],\"constraints\":[]}}"
  }
  let holes = (ids : String) => {
    "{\"id\":3,\"name\":\"Holes\",\"type\":\"hole\",\"position\":[10,10,5],\"direction\":[0,0,-1],\"diameter\":\"4\",\"depth\":\"3\",\"hole\":{\"type\":\"simple\"},\"points\":{\"sketch\":2,\"ids\":[\{ids}]}}"
  }
  // A second plate under the first is past the holes' end.
  let plates = [
    box(1, "0,0,0", "40 30 5", "new_body"),
    box(4, "0,0,-20", "40 30 5", "new_body"),
  ]
  let model = @build.Model::open(
    design([..plates, sketch("30,20"), holes("\"q0\",\"q1\"")]),
  )
  made(model, 3)
  let plate = body(model, "Body1")
  guard plate.shape.brep is Some(brep) else { fail("no plate") }
  let (volume, _) = @boolean.measure(brep)
  let pi = 3.141592653589793
  assert_true((volume - (6000.0 - 2.0 * 4.0 * 3.0 * pi)).abs() < 1.0e-9)
  let names = plate.shape.faces.map(n => n.name)
  for id in ["q0", "q1"] {
    assert_true(names.contains("F3:point:\{id}:bore:side:0"))
    assert_true(names.contains("F3:point:\{id}:bore:base"))
  }
  // Off the plate, into each other, or gone from the sketch. SolidCraft 0.70.0 gives the same.
  let one = 4.0 * 3.0 * pi
  // Two circles of radius 2, their centres 2 apart.
  let lens = 8.0 * pi / 3.0 - 2.0 * 3.0.sqrt()
  for
    case in [
      (
        "60,20",
        "\"q0\",\"q1\"",
        6000.0 - one,
        Some("1 of 2 holes remove no material"),
      ),
      ("12,10", "\"q0\",\"q1\"", 6000.0 - 2.0 * one + 3.0 * lens, None),
      (
        "30,20",
        "\"q0\",\"q7\"",
        6000.0 - one,
        Some(
          "sketch point(s) `q7` no longer in the sketch: not drilled there (edit the Hole to drop them)",
        ),
      ),
    ] {
    let model = @build.Model::open(
      design([..plates, sketch(case.0), holes(case.1)]),
    )
    made(model, 3)
    guard body(model, "Body1").shape.brep is Some(brep) else {
      fail("no plate")
    }
    let (volume, _) = @boolean.measure(brep)
    assert_true((volume - case.2).abs() < 1.0e-6)
    assert_eq(model.features()[3].notes.get(0), case.3)
  }
}
