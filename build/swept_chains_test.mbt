// Surfaces swept from open and from several chains of curves. New in this port: each design was
// given to SolidCraft 0.70.0, and the areas, counts and names here are its answers.

///|
/// The last body is an open surface of this area, these faces, edges and corners in its record,
/// and, where given, these names.
fn sweep_gives(
  features : Array[String],
  area : Double,
  count : (Int32, Int32, Int32),
  names : String,
) -> Unit raise {
  let model = @build.Model::open(design(features))
  guard model.bodies().last() is Some(shown) else { fail("no body") }
  assert_eq(shown.not_final, None)
  guard shown.brep is Some(brep) else { fail("no record") }
  let made = @tess.measure(brep).area
  if !((made - area).abs() <= 1.0e-6 * area) {
    fail("\{made} is not \{area}")
  }
  assert_eq(counts(body(model, shown.name)), count)
  if names != "" {
    assert_eq(sorted_faces(body(model, shown.name)).join(" "), names)
  }
}

///|
test "an open chain swept along lines and arcs makes a wall for each piece" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    120.0,
    (1, 4, 4),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    427.079632679,
    (3, 10, 8),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    494.238928183,
    (6, 17, 12),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-6,0]},{\"id\":\"p2\",\"pos\":[0,0]},{\"id\":\"p3\",\"pos\":[0,3]},{\"id\":\"p4\",\"pos\":[3,3]},{\"id\":\"p5\",\"pos\":[3,9]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\",\"k3\"]}",
    ],
    699.614927753,
    (9, 24, 16),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[0,0]},{\"id\":\"p3\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[20,0]},{\"id\":\"p2\",\"pos\":[20,20]},{\"id\":\"p3\",\"pos\":[0,0]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    414.940403715,
    (1, 4, 4),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[7,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    260.471232869,
    (3, 10, 8),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,5]},{\"id\":\"p3\",\"pos\":[0,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    120.0,
    (1, 4, 4),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"circle\",\"c\":1,\"r\":20.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[20,0]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    1344.60165574,
    (2, 4, 3),
    "",
  )
}

///|
test "walls meet in the mitre of a corner of the path" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    270.0,
    (2, 7, 6),
    "F3:side:k1#1 F3:side:k1#2",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[9,20]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    277.305603614,
    (4, 12, 9),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"arc\",\"c\":1,\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,5]},{\"id\":\"p2\",\"pos\":[0,0]},{\"id\":\"p3\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    324.115008235,
    (2, 7, 6),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-6,0]},{\"id\":\"p2\",\"pos\":[0,0]},{\"id\":\"p3\",\"pos\":[0,3]},{\"id\":\"p4\",\"pos\":[3,3]},{\"id\":\"p5\",\"pos\":[3,9]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]},{\"id\":\"p4\",\"pos\":[15,25]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\",\"k3\"]}",
    ],
    668.495559215,
    (9, 24, 16),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[7,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    140.0,
    (2, 7, 6),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,40]},{\"id\":\"p3\",\"pos\":[40,40]},{\"id\":\"p4\",\"pos\":[40,0]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\",\"k4\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    1712.0,
    (8, 20, 12),
    "F3:side:k1#1 F3:side:k1#2 F3:side:k1#3 F3:side:k1#4 F3:side:k2#1 F3:side:k2#2 F3:side:k2#3 F3:side:k2#4",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k4\",\"type\":\"arc\",\"c\":6,\"a\":1,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,20]},{\"id\":\"p3\",\"pos\":[15,20]},{\"id\":\"p4\",\"pos\":[30,20]},{\"id\":\"p5\",\"pos\":[30,0]},{\"id\":\"p6\",\"pos\":[15,0]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\",\"k4\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    1464.77868423,
    (8, 20, 12),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,-10]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    386.0,
    (4, 12, 9),
    "",
  )
}

///|
test "a chain that leans on its path, or lies along it, is moved along it" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[5,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    176.0,
    (2, 7, 6),
    "F3:side:k1 F3:side:k2",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[5,12]},{\"id\":\"p3\",\"pos\":[20,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    299.550295858,
    (4, 12, 9),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XY\",\"type\":\"origin\"},\"distance\":\"12\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[4,4]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":2,\"path_sketch\":2,\"path\":[],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"],\"path_body\":\"Body1\",\"path_edges\":[[10,0,12]]}",
    ],
    80.0,
    (1, 4, 4),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"box1\",\"type\":\"box\",\"corner\":[0.0,0.0,0.0],\"length\":\"20\",\"width\":\"15\",\"height\":\"12\",\"operation\":\"new_body\"}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"type\":\"offset\",\"base\":{\"name\":\"XZ\",\"type\":\"origin\"},\"distance\":\"0\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,12]},{\"id\":\"p2\",\"pos\":[-5,16]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":2,\"path_sketch\":2,\"path\":[],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"],\"path_body\":\"Body1\",\"path_edges\":[[0,7,12],[10,15,12]]}",
    ],
    256.124969497,
    (2, 7, 6),
    "",
  )
}

///|
test "a spline is one wall, and along a spline each curve has its own" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[3,4]},{\"id\":\"p3\",\"pos\":[-1,8]},{\"id\":\"p4\",\"pos\":[4,12]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    723.79347947,
    (3, 10, 8),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[3,4]},{\"id\":\"p3\",\"pos\":[-1,8]},{\"id\":\"p4\",\"pos\":[4,12]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    434.448631823,
    (2, 7, 6),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[3,4]},{\"id\":\"p3\",\"pos\":[-1,8]},{\"id\":\"p4\",\"pos\":[4,12]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":false,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    434.448631795,
    (6, 17, 12),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"ellipse\",\"c\":1,\"m\":2,\"r\":2.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[4,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"profiles\":{\"type\":\"all\"}}",
    ],
    827.547781453,
    (3, 7, 4),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"ellipse\",\"c\":1,\"m\":2,\"r\":2.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[4,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"profiles\":{\"type\":\"all\"}}",
    ],
    523.176203891,
    (2, 5, 3),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":2,\"b\":4},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-6,0]},{\"id\":\"p2\",\"pos\":[0,0]},{\"id\":\"p3\",\"pos\":[0,3]},{\"id\":\"p4\",\"pos\":[3,3]},{\"id\":\"p5\",\"pos\":[3,9]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[2,12]},{\"id\":\"p3\",\"pos\":[-4,24]},{\"id\":\"p4\",\"pos\":[3,36]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\",\"k3\"]}",
    ],
    648.490898485,
    (3, 10, 8),
    "F3:side:k1 F3:side:k2 F3:side:k3",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[3,4]},{\"id\":\"p3\",\"pos\":[-1,8]},{\"id\":\"p4\",\"pos\":[4,12]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[2,12]},{\"id\":\"p3\",\"pos\":[-4,24]},{\"id\":\"p4\",\"pos\":[3,36]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    683.487963428,
    (1, 4, 4),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"ellipse\",\"c\":1,\"m\":2,\"r\":2.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[4,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[2,12]},{\"id\":\"p3\",\"pos\":[-4,24]},{\"id\":\"p4\",\"pos\":[3,36]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"profiles\":{\"type\":\"all\"}}",
    ],
    743.116074865,
    (1, 3, 2),
    "",
  )
}

///|
test "several chains make one surface" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5},{\"id\":\"k4\",\"type\":\"circle\",\"c\":6,\"r\":2.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]},{\"id\":\"p4\",\"pos\":[-3,0]},{\"id\":\"p5\",\"pos\":[-3,6]},{\"id\":\"p6\",\"pos\":[-10,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\",\"k3\",\"k4\"]}",
    ],
    1034.61941887,
    (8, 25, 19),
    "F3:side:k1#1 F3:side:k1#2 F3:side:k2#1 F3:side:k2#2 F3:side:k3#1 F3:side:k3#2 F3:side:k4#1 F3:side:k4#2",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"circle\",\"c\":5,\"r\":2.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-4,-4]},{\"id\":\"p2\",\"pos\":[4,-4]},{\"id\":\"p3\",\"pos\":[4,4]},{\"id\":\"p4\",\"pos\":[-4,4]},{\"id\":\"p5\",\"pos\":[0,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"profiles\":{\"type\":\"all\"}}",
    ],
    864.0,
    (8, 20, 12),
    "F3:side:k1#1 F3:side:k1#2 F3:side:k2#1 F3:side:k2#2 F3:side:k3#1 F3:side:k3#2 F3:side:k4#1 F3:side:k4#2",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"circle\",\"c\":5,\"r\":2.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-4,-4]},{\"id\":\"p2\",\"pos\":[4,-4]},{\"id\":\"p3\",\"pos\":[4,4]},{\"id\":\"p4\",\"pos\":[-4,4]},{\"id\":\"p5\",\"pos\":[0,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"profiles\":{\"type\":\"all\"}}",
    ],
    1366.65482457,
    (12, 28, 16),
    "",
  )
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3},{\"id\":\"k3\",\"type\":\"line\",\"a\":3,\"b\":4},{\"id\":\"k4\",\"type\":\"line\",\"a\":4,\"b\":1},{\"id\":\"k5\",\"type\":\"circle\",\"c\":5,\"r\":2.0}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[-4,-4]},{\"id\":\"p2\",\"pos\":[4,-4]},{\"id\":\"p3\",\"pos\":[4,4]},{\"id\":\"p4\",\"pos\":[-4,4]},{\"id\":\"p5\",\"pos\":[0,0]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[2,12]},{\"id\":\"p3\",\"pos\":[-4,24]},{\"id\":\"p4\",\"pos\":[3,36]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"profiles\":{\"type\":\"all\"}}",
    ],
    1249.0094469,
    (4, 12, 8),
    "",
  )
}

///|
/// The profile lies wholly past the first corner's mitre, in the plane the path sets out in: neither wall is
/// cut, and they don't meet.
test "a profile far from the start of a path with a corner" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[15,12]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[0,0]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
    ],
    538.437060183,
    (2, 8, 8),
    "",
  )
}

///|
test "a short line between two corners in space" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[6,0]},{\"id\":\"p3\",\"pos\":[6,8]}]}}",
      "{\"id\":2,\"name\":\"W2\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"suppressed\":false,\"sketch\":{\"constraints\":[],\"counters\":{\"w\":3},\"curves\":[],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]}],\"view\":{\"three_d\":true},\"wires\":[{\"id\":\"w1\",\"space\":\"component\",\"pts\":[[0,0,0],[0,0,12]],\"fit\":[[0,0,0],[0,0,12]]},{\"id\":\"w2\",\"space\":\"component\",\"pts\":[[0,0,12],[10,0,12]],\"fit\":[[0,0,12],[10,0,12]]},{\"id\":\"w3\",\"space\":\"component\",\"pts\":[[10,0,12],[10,14,12]],\"fit\":[[10,0,12],[10,14,12]]}],\"wires_joined\":true}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"w1\",\"w2\",\"w3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\",\"k2\"]}",
    ],
    316.0,
    (6, 18, 13),
    "",
  )
}

///|
test "what isn't built as SolidCraft builds it is not built" {
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[15,0]}]}}",
          "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"arc\",\"c\":3,\"a\":4,\"b\":2},{\"id\":\"k3\",\"type\":\"line\",\"a\":4,\"b\":5}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[10,12]},{\"id\":\"p4\",\"pos\":[10,22]},{\"id\":\"p5\",\"pos\":[25,22]}]}}",
          "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\",\"k3\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
        ]),
      ),
      2,
    ).contains("the curves cross the revolve axis"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[7,0]}]}}",
          "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"spline\",\"pts\":[1,2,3,4]}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[2,12]},{\"id\":\"p3\",\"pos\":[-4,24]},{\"id\":\"p4\",\"pos\":[3,36]}]}}",
          "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"]}",
        ]),
      ),
      2,
    ).contains("reaches past the centre of a bend"),
  )
  assert_true(
    reason(
      @build.Model::open(
        design([
          "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,10]}]}}",
          "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2},{\"id\":\"k2\",\"type\":\"line\",\"a\":2,\"b\":3}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]},{\"id\":\"p3\",\"pos\":[15,12]}]}}",
          "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\",\"k2\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"],\"twist\":\"40 deg\"}",
        ]),
      ),
      2,
    ).contains(
      "a twist, an end scale, guide rails or an orientation direction along a path with corners",
    ),
  )
}

///|
test "a line twisted along a line" {
  sweep_gives(
    [
      "{\"id\":1,\"name\":\"Sk1\",\"plane\":{\"name\":\"XY\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,10]}]}}",
      "{\"id\":2,\"name\":\"Sk2\",\"plane\":{\"name\":\"XZ\",\"type\":\"origin\"},\"type\":\"sketch\",\"sketch\":{\"constraints\":[],\"curves\":[{\"id\":\"k1\",\"type\":\"line\",\"a\":1,\"b\":2}],\"points\":[{\"id\":\"origin\",\"fixed\":true,\"pos\":[0,0]},{\"id\":\"p1\",\"pos\":[0,0]},{\"id\":\"p2\",\"pos\":[0,12]}]}}",
      "{\"id\":3,\"name\":\"surface_sweep3\",\"type\":\"surface_sweep\",\"sketch\":1,\"path_sketch\":2,\"path\":[\"k1\"],\"whole_curves\":true,\"stays_surface\":true,\"body_names\":[\"Skin\"],\"curves\":[\"k1\"],\"twist\":\"40 deg\"}",
    ],
    126.461404053,
    (1, 4, 4),
    "",
  )
}
