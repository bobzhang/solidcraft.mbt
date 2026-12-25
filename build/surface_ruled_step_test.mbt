// Ruled Surface: the tests of crates/engine/src/cmd/surface.rs and surface_boundary_tests.rs, the designs its
// commands would make. Left out: undo and redo, and what the commands themselves refuse.

///|
fn ten_box_step() -> String {
  "{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"corner\":[0,0,0],\"operation\":\"new_body\",\"body_names\":[\"Box\"]}"
}

///|
fn ruled_step(
  id : Int32,
  body : String,
  edges : String,
  more : String,
) -> String {
  "{\"id\":\{id},\"name\":\"Ruled\{id}\",\"type\":\"surface_ruled\",\"body\":\"\{body}\",\"edges\":[\{edges}]\{more},\"stays_surface\":true}"
}

///|
fn failures(model : @build.Model) -> Array[String] {
  model
  .features()
  .filter_map(s => {
    match s.outcome {
      Failed(why) | NotCovered(why) => Some(why)
      _ => None
    }
  })
}

///|
test "ruled_surface_round_a_box_top" {
  let rim = "[5,0,10],[10,5,10],[5,10,10],[0,5,10]"
  let top = "\"face\":[5,5,10]"
  let model = @build.Model::open(
    design([
      ten_box_step(),
      ruled_step(
        2,
        "Box",
        rim,
        ",\"distance\":\"2 mm\",\"mode\":\"tangent\",\{top},\"body_names\":[\"Flange\"]",
      ),
      ruled_step(
        3,
        "Box",
        rim,
        ",\"distance\":\"2\",\{top},\"body_names\":[\"Wall\"]",
      ),
      ruled_step(
        4,
        "Box",
        rim,
        ",\"distance\":\"2\",\"mode\":\"angle\",\"angle\":\"45 deg\",\"corners\":\"round\",\{top},\"body_names\":[\"Draft\"]",
      ),
      ruled_step(
        5, "Box", "[5,0,10]", ",\"distance\":\"2\",\"mode\":\"direction\",\"direction\":[0,-1,0],\"body_names\":[\"Lip\"]",
      ),
      ruled_step(6, "Box", rim, ",\"distance\":\"0\""),
      ruled_step(7, "Box", rim, ",\"distance\":\"2\",\"mode\":\"direction\""),
      ruled_step(8, "Box", rim, ",\"distance\":\"2\",\"mode\":\"angle\""),
      ruled_step(9, "Nope", rim, ",\"distance\":\"2\""),
      ruled_step(
        10,
        "Box",
        rim,
        ",\"distance\":\"2\",\{top},\"flip\":true,\"far\":[null,null,null,null],\"body_names\":[\"Down\"]",
      ),
    ]),
  )
  about(skin_area(model, "Flange"), 96.0, 1.0e-9)
  assert_true(body(model, "Flange").is_surface())
  about(skin_area(model, "Wall"), 80.0, 1.0e-9)
  about(
    skin_area(model, "Draft"),
    80.0 + PI * (2.0 : Double).sqrt() * 2.0,
    2.0e-3,
  )
  about(skin_area(model, "Lip"), 20.0, 1.0e-9)
  about(skin_area(model, "Down"), 80.0, 1.0e-9)
  let names = body(model, "Flange").shape.faces.map(f => f.name)
  assert_eq(names.length(), 4)
  assert_true(names.all(n => n != ""))
  assert_eq(failures(model), [
    "invalid input: the ruled surface distance must be positive and finite", "a ruled surface along a direction needs `direction`",
    "a ruled surface at an angle needs `angle`", "unknown body `Nope`",
  ])
}

///|
/// The original draws the disc as a surface of its own from four arcs; here a cylinder's top, copied.
test "a_strip_up_a_disc_s_rim_stitches_to_it" {
  let model = @build.Model::open(
    design([
      drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [], arcs=[
        (0.0, 0.0, 50.0, 0.0, -50.0, 0.0),
        (0.0, 0.0, -50.0, 0.0, 50.0, 0.0),
      ]),
      "{\"id\":2,\"name\":\"P\",\"type\":\"patch\",\"sketch\":1,\"profiles\":{\"type\":\"all\"},\"body_names\":[\"Disc\"]}",
      ruled_step(
        3, "Disc", "[35.355339,35.355339,0]", ",\"distance\":\"20\",\"mode\":\"direction\",\"direction\":[0,0,1],\"body_names\":[\"Strip\"]",
      ),
      "{\"id\":4,\"name\":\"S\",\"type\":\"stitch\",\"bodies\":[\"Disc\",\"Strip\"],\"allow_open\":true,\"tolerance\":\"0\"}",
    ]),
  )
  assert_eq(failures(model), [])
  assert_eq(counts(body(model, "Disc")).0, 2)
}

///|
/// A strip along a direction in its edge's plane folds back where the edge runs along it: what counts is the
/// loop's own area. Not a port; the answers are SolidCraft 0.70.0's.
test "a flat strip that folds back over itself is refused where its loop runs backwards" {
  let strip = (
    from : (Double, Double),
    to : (Double, Double),
    on : (Double, Double),
  ) => {
    let model = @build.Model::open(
      design([
        drawn_on(1, "0,0,0", "1,0,0", "0,1,0", [], arcs=[
          (0.0, 0.0, from.0, from.1, to.0, to.1),
        ]),
        "{\"id\":2,\"name\":\"W\",\"type\":\"surface_extrude\",\"sketch\":1,\"curves\":[\"a1\"],\"extent\":{\"type\":\"distance\",\"distance\":\"5\"},\"body_names\":[\"A\"]}",
        ruled_step(
          3,
          "A",
          "[\{on.0},\{on.1},5]",
          ",\"distance\":\"4\",\"mode\":\"direction\",\"direction\":[1,0,0],\"body_names\":[\"T\"]",
        ),
      ]),
    )
    let failed = failures(model)
    if failed.is_empty() {
      Ok(skin_area(model, "T"))
    } else {
      Err(failed)
    }
  }
  // from 0° to 90° and on to about 127°: more goes one way than back
  guard strip((10.0, 0.0), (-6.0, 8.0), (6.0, 8.0)) is Ok(area) else {
    fail("refused")
  }
  about(area, 32.0, 1.0e-9)
  // from about 37° round to 180°: as much and more goes back
  guard strip((8.0, 6.0), (-10.0, 0.0), (0.0, 10.0)) is Err([why]) else {
    fail("built")
  }
  assert_eq(
    why, "SMLib stitch: SMLib's check refuses the result: 1 failed tests:\nSmTrimmingTools::Test #3 Loop Orientation: Face Loop has bad orientation [owner SmFace]\nAssertValid skipped: ValidatePointers failed\n",
  )
  // from about 37° to about 143°: just as much
  guard strip((8.0, 6.0), (-8.0, 6.0), (0.0, 10.0)) is Err([why]) else {
    fail("built")
  }
  assert_true(why.contains("2 failed tests") && why.contains("zero area"))
}
