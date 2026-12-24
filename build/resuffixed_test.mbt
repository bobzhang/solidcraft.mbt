// Names that tell a piece by faces no longer around it, and walls no history names. The first is
// the design of `crates/engine/src/tests/copied_hole_wall_piece_saved.rs`; the loft's names are
// the web app 0.70.0's.

///|
fn plate_with_holes(name : String, pick : String) -> Bytes {
  design([
    box(1, "-30,-10,0", "60 20 10", "new_body"),
    "{\"id\":2,\"name\":\"Hole\",\"type\":\"cylinder\",\"base\":[-15,0,0],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"10\",\"operation\":\"cut\"}",
    "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[2],\"blend_copies_together\":true,\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"30\"}}",
    "{\"id\":4,\"name\":\"Chamfer1\",\"type\":\"chamfer\",\"edges\":[[\{pick}]],\"edge_names\":[\"\{name}\"],\"distance\":\"1\",\"measure\":\"exact\"}",
  ])
}

///|
test "a copied hole's wall named as a piece is the whole wall now" {
  let model = @build.Model::open(
    plate_with_holes("F1:-z|F2:side@F3.1#[F9:blend(F2:side|F1:+z)]", "15,5,0"),
  )
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  let volume = @boolean.measure(brep).0
  let pi = @values.TAU / 2.0
  assert_true(
    (volume - (12000.0 - 500.0 * pi - 16.0 * pi / 3.0)).abs() < 1.0e-6,
    msg="\{volume}",
  )
  assert_eq(brep.faces.length(), 9)
}

///|
/// What the design's body has after its chamfer, as the web app 0.70.0 has it.
fn chamfered(name : String, pick : String) -> (Double, Int32) raise {
  let model = @build.Model::open(plate_with_holes(name, pick))
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no record") }
  (@boolean.measure(brep).0, brep.faces.length())
}

///|
test "a name with a lost face takes the edge its pick is on, of the face it still finds" {
  let name = "F1:-z|F2:side@F3.1#[F9:blend(F2:side|F1:+z)]"
  let (volume, faces) = chamfered(name, "0,10,0")
  assert_true((volume - 10399.2036732).abs() < 1.0e-6, msg="\{volume}")
  assert_eq(faces, 9)
  // The other hole's rim, and no edge at all.
  for pick in ["-15,5,0", "0,0,5"] {
    assert_eq(chamfered(name, pick).1, 8)
  }
}

///|
test "a whole wall once in pieces is found wherever the pick was, a copy's only on it" {
  let own = "F1:-z|F2:side#[F1:-z,F9:side]"
  for pick in ["-15,5,0", "15,5,0", "0,10,0", "0,0,5", "-15,0,0"] {
    let (volume, faces) = chamfered(own, pick)
    assert_true((volume - 10412.4485129).abs() < 1.0e-3, msg="\{volume}")
    assert_eq(faces, 9)
  }
  let copy = "F1:-z|F2:side#[F1:+z,F9:side]@F3.1"
  assert_eq(chamfered(copy, "15,5,0").1, 9)
  for pick in ["-15,5,0", "0,10,0", "0,0,5", "15,0,0"] {
    assert_eq(chamfered(copy, pick).1, 8)
  }
}

///|
test "a loft's free-form wall is named by the curve it starts on" {
  let outline = (id : Int32, z : Int32, k : Double) => {
    let at = (x : Double, y : Double) => "[\{x * k},\{y * k}]"
    let points = [
      at(-8.0, 10.0),
      at(-4.0, 14.0),
      at(3.0, 12.0),
      at(8.0, 8.0),
      at(8.0, 0.0),
      at(-8.0, 0.0),
    ].mapi((i, p) => "{\"id\":\"p\{i + 1}\",\"pos\":\{p}}")
    "{\"id\":\{id},\"name\":\"Sketch\{id}\",\"type\":\"sketch\",\"plane\":{\"type\":\"offset\",\"base\":{\"type\":\"origin\",\"name\":\"XY\"},\"distance\":\"\{z}\"},\"sketch\":{\"points\":[\{points.join(",")}],\"curves\":[{\"id\":\"s1\",\"type\":\"spline\",\"control\":true,\"degree\":3,\"pts\":[0,1,2,3],\"construction\":false},{\"id\":\"l1\",\"type\":\"line\",\"a\":3,\"b\":4,\"construction\":false},{\"id\":\"l2\",\"type\":\"line\",\"a\":4,\"b\":5,\"construction\":false},{\"id\":\"l3\",\"type\":\"line\",\"a\":5,\"b\":0,\"construction\":false}],\"constraints\":[]}}"
  }
  for k in [0.6, 1.0, 2.5] {
    let model = @build.Model::open(
      design([
        outline(1, 0, 1.0),
        outline(2, 30, k),
        "{\"id\":3,\"name\":\"Loft1\",\"type\":\"loft\",\"operation\":\"new_body\",\"sections\":[{\"sketch\":1,\"profiles\":{\"type\":\"all\"}},{\"sketch\":2,\"profiles\":{\"type\":\"all\"}}]}",
      ]),
    )
    let names = body(model, "Body1").shape.faces.map(f => f.name)
    names.sort_by((a, b) => {
      let (a, b) = (a.to_array(), b.to_array())
      a.lexical_compare(b)
    })
    assert_eq(names, [
      "F3:end", "F3:side:l1", "F3:side:l2", "F3:side:l3", "F3:side:s1", "F3:start",
    ])
  }
}
