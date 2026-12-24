// Patterns along a path: the rows of `pattern_on_path_spacing_extent_and_flip`,
// `path_pattern_orientation_follows_the_path` and
// `path_pattern_start_point_measures_the_copies_from_the_original` of
// `crates/engine/src/cmd/patterns_tests.rs`.

///|
fn path_sketch(id : Int32, points : String, curves : String) -> String {
  "{\"id\":\{id},\"name\":\"Path\",\"type\":\"sketch\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"sketch\":{\"points\":[{\"fixed\":true,\"id\":\"origin\",\"pos\":[0,0]},\{points}],\"curves\":[\{curves}],\"constraints\":[]}}"
}

///|
fn along(sources : String, pattern : String) -> String {
  "{\"id\":9,\"name\":\"Along\",\"type\":\"pattern\",\{sources},\"pattern\":{\"type\":\"path\",\"path_sketch\":2,\{pattern}}}"
}

///|
/// A plate of 100 by 50 by 5 with a hole of radius 2 at the start of a path from (10, 10) to
/// (90, 10), and the hole's pattern.
fn holed(pattern : String) -> @build.Model raise {
  @build.Model::open(
    design([
      box(1, "0,0,0", "100 50 5", "new_body"),
      path_sketch(
        2, "{\"id\":\"a\",\"pos\":[10,10]},{\"id\":\"b\",\"pos\":[90,10]}", "{\"id\":\"l1\",\"type\":\"line\",\"a\":1,\"b\":2,\"construction\":false},{\"id\":\"c1\",\"type\":\"circle\",\"c\":1,\"r\":2.0,\"construction\":false}",
      ),
      "{\"id\":3,\"name\":\"Hole1\",\"type\":\"extrude\",\"sketch\":2,\"profiles\":{\"type\":\"all\"},\"extent\":{\"distance\":\"0\",\"direction\":\"positive\",\"through_all\":true},\"operation\":\"cut\"}",
      along("\"features\":[3]", "\"path\":[\"l1\"],\{pattern}"),
    ]),
  )
}

///|
test "holes along a path are measured from the first" {
  for
    row in [
      ("\"count\":\"5\",\"spacing\":\"20\"", 5.0),
      ("\"count\":\"3\",\"spacing\":\"20\"", 3.0),
      // The sixth runs on straight past the path, and off the plate.
      ("\"count\":\"6\",\"spacing\":\"20\"", 5.0),
      ("\"count\":\"3\",\"spacing\":\"80\",\"extent\":true", 3.0),
      ("\"count\":\"2\",\"spacing\":\"30\",\"flip\":true", 1.0),
    ] {
    let model = holed(row.0)
    made(model, 3)
    let got = volume(body(model, "Body1"))
    let want = 25000.0 - row.1 * PI * 20.0
    if (got - want).abs() > 1.0e-6 {
      fail("\{row.0}: \{got} for \{want}")
    }
  }
  let past = holed("\"count\":\"6\",\"spacing\":\"20\",\"start\":\"0\"")
  assert_eq(
    past.features()[3].reason(),
    Some("the instances run past the end of the path (80.000 mm long)"),
  )
  let off = holed("\"count\":\"2\",\"spacing\":\"20\",\"start_fraction\":\"2\"")
  assert_true(
    off.features()[3].reason() is Some(why) &&
    why.contains("the start point must be 0…1 of the path's length"),
  )
}

///|
/// The box of a body's corners.
fn box_of(body : @build.Body) -> (@values.Vec3, @values.Vec3) raise {
  guard body.shape.brep is Some(brep) && brep.vertices.get(0) is Some(first) else {
    fail("no body")
  }
  let mut lo = first.point
  let mut hi = first.point
  for v in brep.vertices {
    let p = v.point
    lo = @values.vec3(
      Double::min(lo.x, p.x),
      Double::min(lo.y, p.y),
      Double::min(lo.z, p.z),
    )
    hi = @values.vec3(
      Double::max(hi.x, p.x),
      Double::max(hi.y, p.y),
      Double::max(hi.z, p.z),
    )
  }
  (lo, hi)
}

///|
test "copies along an arc keep their orientation or turn with it" {
  let arc = path_sketch(
    2, "{\"id\":\"c\",\"pos\":[0,0]},{\"id\":\"a\",\"pos\":[20,0]},{\"id\":\"b\",\"pos\":[0,20]}",
    "{\"id\":\"a1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3,\"construction\":false}",
  )
  for
    row in [
      ("", 2.0),
      (",\"orient\":true", 4.0),
      (",\"orient\":true,\"follow_frame\":true", 4.0),
      (",\"orient\":true,\"follow_frame\":true,\"from_seed\":true", 4.0),
    ] {
    let model = @build.Model::open(
      design([
        box(1, "19,-2,0", "2 4 2", "new_body"),
        arc,
        along(
          "\"features\":[],\"bodies\":[\"Body1\"]",
          "\"path\":[\"a1\"],\"count\":\"2\",\"spacing\":\"pi * 10\",\"extent\":true\{row.0}",
        ),
      ]),
    )
    made(model, 2)
    let (lo, hi) = box_of(body(model, "Body1 (2)"))
    if ((lo.y + hi.y) / 2.0 - 20.0).abs() > 1.0e-6 ||
      (hi.x - lo.x - row.1).abs() > 1.0e-6 {
      fail("\{row.0}: \{lo} to \{hi}")
    }
  }
}

///|
test "a start point tells where along the path the original is" {
  let arc = path_sketch(
    2, "{\"id\":\"c\",\"pos\":[0,0]},{\"id\":\"a\",\"pos\":[20,0]},{\"id\":\"b\",\"pos\":[-20,0]}",
    "{\"id\":\"a1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3,\"construction\":false}",
  )
  let r = 20.0 * 0.5.sqrt()
  let centres = (more : String) => {
    let model = @build.Model::open(
      design([
        "{\"id\":1,\"name\":\"Ball\",\"type\":\"sphere\",\"center\":[\"20 * cos(45 deg)\",\"20 * sin(45 deg)\",\"0\"],\"radius\":\"1\",\"operation\":\"new_body\",\"body_names\":[\"Ball\"]}",
        arc,
        along(
          "\"features\":[],\"bodies\":[\"Ball\"]",
          "\"path\":[\"a1\"],\"count\":\"3\",\"spacing\":\"5 * pi\"\{more}",
        ),
      ]),
    )
    made(model, 2)
    ["Ball (2)", "Ball (3)"].map(name => {
      guard body(model, name).shape.brep is Some(brep) &&
        brep.faces.get(0) is Some({ surface: Sphere(frame~, ..), .. }) else {
        raise Failure("no ball")
      }
      (frame.origin.x, frame.origin.y)
    })
  }
  let on = [(0.0, 20.0), (-r, r)]
  // Older patterns measure bodies from the path's start, and leave the circle.
  let off = [(r + r - 20.0, r + r), (r - 20.0, r + 20.0)]
  for
    row in [
      (",\"start\":\"5 * pi\"", on),
      (",\"start_fraction\":\"0.25\"", on),
      (",\"from_seed\":true", on),
      ("", off),
    ] {
    for i, got in centres(row.0) {
      let want = row.1[i]
      if (got.0 - want.0).abs() > 1.0e-6 || (got.1 - want.1).abs() > 1.0e-6 {
        fail("\{row.0} \{i}: \{got.0}, \{got.1} for \{want.0}, \{want.1}")
      }
    }
  }
}
