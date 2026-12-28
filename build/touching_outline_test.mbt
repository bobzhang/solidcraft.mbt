// Holes in a sheet whose outline crosses itself: the hole's pieces meet at a point, where the walls
// part as in SolidCraft 0.70.0. Sizes and counts are the app's.

///|
fn touching_as_app(
  design : String,
  volume : Double,
  area : Double,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  let model = @build.Model::open(@utf8.encode(design))
  for f in model.features() {
    guard! f.reason() is None
  }
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-6 * volume)
  assert_true((m.area - area).abs() < 1.0e-6 * area)
  // the two walls of each pair have an edge and corners of their own
  assert_eq(
    (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
    counts,
  )
}

///|
test "a hole that crosses itself in a flat sheet" {
  touching_as_app(
    (
      #|{"format": "solidcraft/99", "name": "in control", "units": "mm", "next_id": 90, "params": [], "sheet": {"active": "M", "rules": [{"name": "M", "thickness": "1 mm", "bend_radius": "2 mm", "k_factor": "0.33", "gap": "Thickness", "relief_width": "2 mm", "relief_depth": "1 mm", "corner_relief": "Thickness * 4.0", "corner_relief_shape": "notch", "hem_gap": "0.01 mm"}]}, "features": [{"id": 1, "name": "S1", "type": "sketch", "suppressed": false, "plane": {"type": "origin", "name": "XY"}, "sketch": {"constraints": [], "counters": {}, "points": [{"id": "q0", "pos": [0, 0], "fixed": false},
      #|{"id": "q1", "pos": [80, 0], "fixed": false},
      #|{"id": "q2", "pos": [80, 60], "fixed": false},
      #|{"id": "q3", "pos": [0, 60], "fixed": false}], "curves": [{"id": "l0", "type": "line", "a": 0, "b": 1, "construction": false},
      #|{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false},
      #|{"id": "l2", "type": "line", "a": 2, "b": 3, "construction": false},
      #|{"id": "l3", "type": "line", "a": 3, "b": 0, "construction": false}]}},
      #|{"id": 2, "name": "S2", "type": "sheet_base", "suppressed": false, "sketch": 1, "profiles": {"type": "drawn_material"}, "body_names": ["P"], "flip": false},
      #|{"id": 4, "name": "S4", "type": "sketch", "suppressed": false, "plane": {"type": "origin", "name": "XY"}, "sketch": {"constraints": [], "counters": {}, "points": [{"id": "q0", "pos": [18.998553119054307, 18.347743017991416], "fixed": false},
      #|{"id": "q1", "pos": [25.998553119054307, 11.347743017991416], "fixed": false},
      #|{"id": "q2", "pos": [29.498553119054307, 28.847743017991416], "fixed": false},
      #|{"id": "q3", "pos": [32.99855311905431, 18.347743017991416], "fixed": false},
      #|{"id": "q4", "pos": [25.998553119054307, 31.647743017991417], "fixed": false}], "curves": [{"id": "s0", "type": "spline", "pts": [0, 1, 2, 3], "control": true, "degree": 3, "construction": false},
      #|{"id": "l1", "type": "line", "a": 3, "b": 4, "construction": false},
      #|{"id": "l2", "type": "line", "a": 4, "b": 0, "construction": false}]}},
      #|{"id": 5, "name": "S5", "type": "extrude", "suppressed": false, "sketch": 4, "profiles": {"type": "all"}, "operation": "cut", "targets": ["P"], "extent": {"convention": "total_distance", "direction": "symmetric", "distance": "30"}}]}
    ),
    4713.37820917,
    9755.04144265,
    (11, 27, 18),
  )
}

///|
test "a hole that crosses itself in a sheet that is folded" {
  touching_as_app(
    (
      #|{"format": "solidcraft/99", "name": "bend control", "units": "mm", "next_id": 90, "params": [], "sheet": {"active": "M", "rules": [{"name": "M", "thickness": "2 mm", "bend_radius": "1 mm", "k_factor": "0.33", "gap": "Thickness", "relief_width": "2 mm", "relief_depth": "1 mm", "corner_relief": "Thickness * 4.0", "corner_relief_shape": "notch", "hem_gap": "0.01 mm"}]}, "features": [{"id": 1, "name": "S1", "type": "sketch", "suppressed": false, "plane": {"type": "origin", "name": "XY"}, "sketch": {"constraints": [], "counters": {}, "points": [{"id": "q0", "pos": [0, 0], "fixed": false},
      #|{"id": "q1", "pos": [80, 0], "fixed": false},
      #|{"id": "q2", "pos": [80, 60], "fixed": false},
      #|{"id": "q3", "pos": [0, 60], "fixed": false}], "curves": [{"id": "l0", "type": "line", "a": 0, "b": 1, "construction": false},
      #|{"id": "l1", "type": "line", "a": 1, "b": 2, "construction": false},
      #|{"id": "l2", "type": "line", "a": 2, "b": 3, "construction": false},
      #|{"id": "l3", "type": "line", "a": 3, "b": 0, "construction": false}]}},
      #|{"id": 2, "name": "S2", "type": "sheet_base", "suppressed": false, "sketch": 1, "profiles": {"type": "drawn_material"}, "body_names": ["P"], "flip": false},
      #|{"id": 4, "name": "S4", "type": "sketch", "suppressed": false, "plane": {"type": "origin", "name": "XY"}, "sketch": {"constraints": [], "counters": {}, "points": [{"id": "q0", "pos": [36.44600942538267, 19.24230121738156], "fixed": false},
      #|{"id": "q1", "pos": [46.44600942538267, 9.24230121738156], "fixed": false},
      #|{"id": "q2", "pos": [51.44600942538267, 34.24230121738156], "fixed": false},
      #|{"id": "q3", "pos": [56.44600942538267, 19.24230121738156], "fixed": false},
      #|{"id": "q4", "pos": [46.44600942538267, 38.24230121738156], "fixed": false}], "curves": [{"id": "s0", "type": "spline", "pts": [0, 1, 2, 3], "control": true, "degree": 3, "construction": false},
      #|{"id": "l1", "type": "line", "a": 3, "b": 4, "construction": false},
      #|{"id": "l2", "type": "line", "a": 4, "b": 0, "construction": false}]}},
      #|{"id": 5, "name": "S5", "type": "extrude", "suppressed": false, "sketch": 4, "profiles": {"type": "all"}, "operation": "cut", "targets": ["P"], "extent": {"convention": "total_distance", "direction": "symmetric", "distance": "30"}},
      #|{"id": 3, "name": "S3", "type": "sheet_fold", "suppressed": false, "a": [44.0, 1, 0], "b": [44.0, 59, 0], "angle": "60", "position": "centre", "fixed": [10, 30.0, 0]}]}
    ),
    9277.75086424,
    9978.22594138,
    // after a fold the app has one corner for both pairs: 32
    (25, 59, 34),
  )
}
