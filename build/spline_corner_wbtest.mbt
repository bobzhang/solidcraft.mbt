// Checks of spline_corner.mbt of loft/ through whole designs, each given to SolidCraft 0.70.0.

///|
/// Paths with a corner beside a bend drawn as a spline: volume, area and counts are its answers.
test "along a spline with a corner" {
  for
    case in [
      // a bend that ends in a corner, the profile leaning: the flat walls are one across it
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-1.5, -1.0]}, {"fixed": false, "id": "p2", "pos": [1.5, -1.0]}, {"fixed": false, "id": "p3", "pos": [1.5, 1.0]}, {"fixed": false, "id": "p4", "pos": [-1.5, 1.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "spline", "degree": 3, "pts": [1, 2, 3]}, {"id": "c2", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.6, 3.0]}, {"fixed": false, "id": "p3", "pos": [2.0, 6.0]}, {"fixed": false, "id": "p4", "pos": [6.0, 8.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        64.4614749476,
        119.868630088,
        (10, 24, 16),
      ),
      // an arc between, whose end the mitre crosses: a wide ledge
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-1.5, -1.0]}, {"fixed": false, "id": "p2", "pos": [1.5, -1.0]}, {"fixed": false, "id": "p3", "pos": [1.5, 1.0]}, {"fixed": false, "id": "p4", "pos": [-1.5, 1.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 4, "b": 2}, {"id": "c3", "construction": false, "type": "spline", "degree": 3, "pts": [4, 5, 6]}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 3.0]}, {"fixed": false, "id": "p3", "pos": [4.0, 3.0]}, {"fixed": false, "id": "p4", "pos": [0.6986575403612867, 5.258569893580141]}, {"fixed": false, "id": "p5", "pos": [3.5, 8.0]}, {"fixed": false, "id": "p6", "pos": [4.0, 11.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2", "c3"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        74.5520162504,
        136.278825062,
        (17, 39, 24),
      ),
      // two corners
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 5}, {"id": "c5", "construction": false, "type": "line", "a": 5, "b": 6}, {"id": "c6", "construction": false, "type": "line", "a": 6, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-1.0, -1.0]}, {"fixed": false, "id": "p2", "pos": [1.4, -1.0]}, {"fixed": false, "id": "p3", "pos": [1.4, 0.2]}, {"fixed": false, "id": "p4", "pos": [0.3, 0.2]}, {"fixed": false, "id": "p5", "pos": [0.3, 1.5]}, {"fixed": false, "id": "p6", "pos": [-1.0, 1.5]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "spline", "degree": 3, "pts": [2, 3, 4]}, {"id": "c3", "construction": false, "type": "line", "a": 4, "b": 5}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 4.0]}, {"fixed": false, "id": "p3", "pos": [1.0, 7.0]}, {"fixed": false, "id": "p4", "pos": [4.0, 10.0]}, {"fixed": false, "id": "p5", "pos": [9.0, 10.5]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2", "c3"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        75.2894072261,
        169.754757315,
        (18, 48, 32),
      ),
      // two bends meeting
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.5, -1.0]}, {"fixed": false, "id": "p2", "pos": [2.0, -1.0]}, {"fixed": false, "id": "p3", "pos": [2.0, 1.0]}, {"fixed": false, "id": "p4", "pos": [0.5, 1.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "spline", "degree": 3, "pts": [1, 2, 3]}, {"id": "c2", "construction": false, "type": "spline", "degree": 3, "pts": [3, 4, 5]}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [-0.5, 3.0]}, {"fixed": false, "id": "p3", "pos": [0.5, 6.0]}, {"fixed": false, "id": "p4", "pos": [3.0, 8.0]}, {"fixed": false, "id": "p5", "pos": [4.0, 11.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        34.8477513651,
        89.2056297706,
        (10, 24, 16),
      ),
      // a side in two pieces
      (
        (
          #|{"format": "solidcraft/99", "name": "solid-box2-3", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 6, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 5}, {"id": "c5", "construction": false, "type": "line", "a": 5, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.0, -2.0]}, {"fixed": false, "id": "p2", "pos": [0.0, -2.0]}, {"fixed": false, "id": "p3", "pos": [3.0, -2.0]}, {"fixed": false, "id": "p4", "pos": [3.0, 2.0]}, {"fixed": false, "id": "p5", "pos": [-3.0, 2.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 5, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "spline", "degree": 3, "pts": [2, 3, 4]}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 5.0]}, {"fixed": false, "id": "p3", "pos": [1.0, 9.0]}, {"fixed": false, "id": "p4", "pos": [4.0, 12.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        322.126967752,
        316.439273377,
        (11, 27, 18),
      ),
      // a sheet
      (
        (
          #|{"format": "solidcraft/99", "name": "sheet-hh-3", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 4, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}, {"id": "c2", "construction": false, "type": "arc", "c": 1, "a": 3, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [4.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [-4.0, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 5, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "spline", "degree": 3, "pts": [2, 3, 4]}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 5.0]}, {"fixed": false, "id": "p3", "pos": [1.0, 9.0]}, {"fixed": false, "id": "p4", "pos": [4.0, 12.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        0.0,
        337.330410585,
        (4, 11, 7),
      ),
      // an open sheet with two corners
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-1.5, 0.8]}, {"fixed": false, "id": "p2", "pos": [0.4, -0.6]}, {"fixed": false, "id": "p3", "pos": [1.7, 0.5]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "spline", "degree": 3, "pts": [2, 3, 4]}, {"id": "c3", "construction": false, "type": "line", "a": 4, "b": 5}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 4.0]}, {"fixed": false, "id": "p3", "pos": [1.0, 7.0]}, {"fixed": false, "id": "p4", "pos": [4.0, 10.0]}, {"fixed": false, "id": "p5", "pos": [9.0, 10.5]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2", "c3"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        0.0,
        66.1876041368,
        (8, 24, 17),
      ),
      // the walls of the first, as a sheet: it keeps notches
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-1.5, -1.0]}, {"fixed": false, "id": "p2", "pos": [1.5, -1.0]}, {"fixed": false, "id": "p3", "pos": [1.5, 1.0]}, {"fixed": false, "id": "p4", "pos": [-1.5, 1.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "spline", "degree": 3, "pts": [1, 2, 3]}, {"id": "c2", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.6, 3.0]}, {"fixed": false, "id": "p3", "pos": [2.0, 6.0]}, {"fixed": false, "id": "p4", "pos": [6.0, 8.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3", "c4"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        0.0,
        107.758211054,
        (11, 32, 20),
      ),
    ] {
    let model = Model::open(@utf8.encode(case.0))
    let shape = body_named(model, "A").shape
    guard shape.brep is Some(brep) else { fail("no body") }
    let m = @tess.measure(brep)
    if case.1 > 0.0 {
      assert_true((m.volume - case.1).abs() < 1.0e-6 * case.1)
    }
    assert_true((m.area - case.2).abs() < 5.0e-6 * case.2)
    assert_eq(
      (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
      case.3,
    )
  }
}

///|
/// A curved wall across the mitre: SolidCraft splits the edges beside the ledge twice more, where the two runs come
/// nearer to each other than it tells apart. The body is the same.
test "a round profile along a spline with a corner" {
  for
    case in [
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}, {"id": "c2", "construction": false, "type": "arc", "c": 1, "a": 3, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [-1.2, 0.0]}, {"fixed": false, "id": "p3", "pos": [1.2, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 4, "b": 2}, {"id": "c3", "construction": false, "type": "spline", "degree": 3, "pts": [4, 5, 6]}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 3.0]}, {"fixed": false, "id": "p3", "pos": [4.0, 3.0]}, {"fixed": false, "id": "p4", "pos": [0.6986575403612867, 5.258569893580141]}, {"fixed": false, "id": "p5", "pos": [3.5, 8.0]}, {"fixed": false, "id": "p6", "pos": [4.0, 11.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2", "c3"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        56.2120171062,
        102.745842706,
      ),
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}, {"id": "c2", "construction": false, "type": "arc", "c": 1, "a": 3, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [-1.2, 0.0]}, {"fixed": false, "id": "p3", "pos": [1.2, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "spline", "degree": 3, "pts": [1, 2, 3]}, {"id": "c2", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.6, 3.0]}, {"fixed": false, "id": "p3", "pos": [2.0, 6.0]}, {"fixed": false, "id": "p4", "pos": [6.0, 8.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        48.6027116288,
        90.4595432458,
      ),
      (
        (
          #|{"format": "solidcraft/99", "name": "x", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}, {"id": "c2", "construction": false, "type": "arc", "c": 1, "a": 3, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [-1.2, 0.0]}, {"fixed": false, "id": "p3", "pos": [1.2, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "spline", "degree": 3, "pts": [2, 3, 4]}, {"id": "c3", "construction": false, "type": "line", "a": 4, "b": 5}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 4.0]}, {"fixed": false, "id": "p3", "pos": [1.0, 7.0]}, {"fixed": false, "id": "p4", "pos": [4.0, 10.0]}, {"fixed": false, "id": "p5", "pos": [9.0, 10.5]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "sweep", "sketch": 1, "profiles": {"type": "all"}, "path_sketch": 2, "path": ["c1", "c2", "c3"], "operation": "new_body", "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        74.5069904388,
        133.22644657,
      ),
    ] {
    let model = Model::open(@utf8.encode(case.0))
    guard body_named(model, "A").shape.brep is Some(brep) else {
      fail("no body")
    }
    let m = @tess.measure(brep)
    assert_true((m.volume - case.1).abs() < 1.0e-6 * case.1)
    assert_true((m.area - case.2).abs() < 1.0e-6 * case.2)
  }
}
