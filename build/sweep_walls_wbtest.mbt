// Which pieces of a profile are one wall of a sweep along a spline: the counts and areas are the original's
// app's (0.70.0) for the same designs.

///|
fn along_a_spline(profile : (String, String), solid : Bool) -> Model raise {
  let sketch = (id : Int32, plane : String, s : (String, String)) => {
    "{\"type\":\"sketch\",\"id\":\{id},\"name\":\"S\{id}\",\"plane\":{\"type\":\"custom\",\"plane\":{\"origin\":[0,0,0],\{plane}}},\"sketch\":{\"constraints\":[],\"counters\":{\"p\":99,\"c\":99,\"l\":99,\"a\":99},\"points\":[\{s.0}],\"curves\":[\{s.1}]}}"
  }
  let names = profile.1
    .split("},{")
    .to_array()
    .mapi((i, _) => "\"c\{i + 1}\"")
    .join(",")
  let path = (
    "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[1.0,6.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[4.0,12.0]}",
    "{\"id\":\"c1\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[1,2,3]}",
  )
  let what = if solid {
    "\"type\":\"sweep\",\"profiles\":{\"type\":\"all\"},\"operation\":\"new_body\""
  } else {
    "\"type\":\"surface_sweep\",\"curves\":[\{names}],\"stays_surface\":true,\"whole_curves\":true"
  }
  trim_model([
    sketch(1, "\"x_dir\":[1,0,0],\"y_dir\":[0,1,0]", profile),
    sketch(2, "\"x_dir\":[1,0,0],\"y_dir\":[0,0,1]", path),
    "{\{what},\"sketch\":1,\"path_sketch\":2,\"path\":[\"c1\"],\"body_names\":[\"A\"],\"id\":3,\"name\":\"S3\"}",
  ])
}

///|
/// Pieces that go on with one curvature are one wall, but not over a closed outline's seam; a line and an arc,
/// or two circles, are two however smoothly they meet.
test "the walls of a sweep along a spline" {
  let cases = [
    // solid-stad-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[2.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[2.0,-3.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[2.0,3.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[-2.0,3.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-2.0,0.0]},{\"fixed\":false,\"id\":\"p6\",\"pos\":[-2.0,-3.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c3\",\"construction\":false,\"type\":\"arc\",\"c\":5,\"a\":4,\"b\":6},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":6,\"b\":2}",
      ),
      true,
      (6, 12, 8),
      447.722300971,
    ),
    // solid-hh-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[-4.0,0.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":3,\"b\":2}",
      ),
      true,
      (3, 3, 2),
      421.978865378,
    ),
    // sheet-hh-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[-4.0,0.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":3,\"b\":2}",
      ),
      false,
      (1, 3, 2),
      321.447900464,
    ),
    // sheet-ll-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[1.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[-3.0,0.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3}",
      ),
      false,
      (1, 4, 4),
      87.7660475095,
    ),
    // sheet-la-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[4.0,-3.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[0.0,4.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4}",
      ),
      false,
      (2, 7, 6),
      106.448933772,
    ),
    // sheet-qa-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[0.0,4.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[0.0,2.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-2.0,2.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":3,\"b\":5}",
      ),
      false,
      (2, 7, 6),
      115.234529103,
    ),
    // solid-box2-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-3.0,-2.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.0,-2.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[3.0,-2.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[3.0,2.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-3.0,2.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"c5\",\"construction\":false,\"type\":\"line\",\"a\":5,\"b\":1}",
      ),
      true,
      (6, 12, 8),
      303.676719637,
    ),
    // solid-oval-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[5.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[3.0,4.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[1.5,2.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-1.0,2.0]},{\"fixed\":false,\"id\":\"p6\",\"pos\":[0.0,2.0]},{\"fixed\":false,\"id\":\"p7\",\"pos\":[0.0,1.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":3,\"b\":5},{\"id\":\"c3\",\"construction\":false,\"type\":\"arc\",\"c\":6,\"a\":5,\"b\":7},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":7,\"b\":2}",
      ),
      true,
      (6, 12, 8),
      236.37734133,
    ),
    // sheet-seg2-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[0.0,4.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[-4.0,0.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":3,\"b\":4},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":2}",
      ),
      false,
      (2, 6, 4),
      262.802657412,
    ),
    // solid-k19c-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-3.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[4.0,-6.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-3.0,-6.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"c5\",\"construction\":false,\"type\":\"line\",\"a\":5,\"b\":1}",
      ),
      true,
      (7, 15, 10),
      410.72577722,
    ),
    // sheet-k14-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-3.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[4.0,0.0004]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"line\",\"a\":2,\"b\":3}",
      ),
      false,
      (1, 4, 4),
      87.766046602,
    ),
    // sheet-r16-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[0.0,4.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[0.0,-4e-06]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-4.000004,-4e-06]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":3,\"b\":5}",
      ),
      false,
      (1, 4, 4),
      160.724045296,
    ),
    // sheet-r15-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[4.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[0.0,4.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[0.0,-4e-05]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[-4.00004,-4e-05]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3},{\"id\":\"c2\",\"construction\":false,\"type\":\"arc\",\"c\":4,\"a\":3,\"b\":5}",
      ),
      false,
      (2, 7, 6),
      160.724896009,
    ),
    // solid-wac-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-2.0,-1.5]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[-0.75,-1.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[-0.0,-0.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[1.5,2.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[4.0,3.0]},{\"fixed\":false,\"id\":\"p6\",\"pos\":[4.0,-6.0]},{\"fixed\":false,\"id\":\"p7\",\"pos\":[-2.0,-6.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[1,2,3]},{\"id\":\"c2\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[3,4,5]},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":6,\"b\":7},{\"id\":\"c5\",\"construction\":false,\"type\":\"line\",\"a\":7,\"b\":1}",
      ),
      true,
      (6, 12, 8),
      416.55725556,
    ),
    // solid-lac-1
    (
      (
        "{\"fixed\":true,\"id\":\"origin\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p1\",\"pos\":[-0.499623,-0.866243]},{\"fixed\":false,\"id\":\"p2\",\"pos\":[0.0,0.0]},{\"fixed\":false,\"id\":\"p3\",\"pos\":[1.5,2.0]},{\"fixed\":false,\"id\":\"p4\",\"pos\":[4.0,3.0]},{\"fixed\":false,\"id\":\"p5\",\"pos\":[4.0,-6.0]},{\"fixed\":false,\"id\":\"p6\",\"pos\":[-0.499623,-6.0]}",
        "{\"id\":\"c1\",\"construction\":false,\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"c2\",\"construction\":false,\"type\":\"spline\",\"degree\":3,\"pts\":[2,3,4]},{\"id\":\"c3\",\"construction\":false,\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"c4\",\"construction\":false,\"type\":\"line\",\"a\":5,\"b\":6},{\"id\":\"c5\",\"construction\":false,\"type\":\"line\",\"a\":6,\"b\":1}",
      ),
      true,
      (7, 15, 10),
      366.010245335,
    ),
  ]
  for case in cases {
    let (profile, solid, counts, area) = case
    let model = along_a_spline(profile, solid)
    all_made(model)
    guard body_named(model, "A").shape.brep is Some(brep) else { fail("no A") }
    assert_eq(
      (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
      counts,
    )
    assert_true((@tess.measure(brep).area - area).abs() < 1.0e-4)
  }
}
