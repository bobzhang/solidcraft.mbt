// Surface sweeps whose walls end before a corner's mitre, with the areas and the kernel's faces, edges and
// corners that SolidCraft 0.70.0 gives for the same designs.

///|
test "walls carried on past a corner and cut back" {
  for
    case in [
      // a path that runs in the plane of the profile
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [15.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [15.0, 10.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [15.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [0.0, -12.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        270.0,
        (2, 7, 6),
      ),
      // a path that runs in the plane of the profile
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [15.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [15.0, 10.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [15.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [-8.0, -8.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        263.13708499,
        (2, 7, 6),
      ),
      // a box leaning on a path with a corner
      (
        (
          #|{"format": "solidcraft/99", "name": "sheet-corner-box", "units": "mm", "next_id": 4, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 5, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-2.0, -1.0]}, {"fixed": false, "id": "p2", "pos": [2.0, -1.0]}, {"fixed": false, "id": "p3", "pos": [2.0, 1.0]}, {"fixed": false, "id": "p4", "pos": [-2.0, 1.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 4, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [3.0, 8.0]}, {"fixed": false, "id": "p3", "pos": [3.0, 20.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3", "c4"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        234.243205572,
        (8, 25, 16),
      ),
      // a path begun at its far end
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 6, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 2, "b": 4}, {"id": "c3", "construction": false, "type": "line", "a": 4, "b": 5}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-7.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [-3.916, 0.0]}, {"fixed": false, "id": "p3", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p4", "pos": [3.916, 0.0]}, {"fixed": false, "id": "p5", "pos": [7.0, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 4, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 15.149]}, {"fixed": false, "id": "p3", "pos": [-16.482958190893, 25.038255446052]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c2", "c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        945.81161103,
        (6, 21, 17),
      ),
      // a profile drawn ahead of its path
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, -5.023], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.3251, 0]}, {"fixed": false, "id": "p2", "pos": [0.9975, 2.8932]}, {"fixed": false, "id": "p3", "pos": [3.3251, -1]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0, 0]}, {"fixed": false, "id": "p2", "pos": [0.0, 14.669]}, {"fixed": false, "id": "p3", "pos": [14.3961, 27.2719]}, {"fixed": false, "id": "p4", "pos": [16.8254, 41.4943]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2", "c3"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        424.468723604,
        (6, 21, 18),
      ),
      // a short line between two corners
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [0.9816744429702485, 0, -0.19056570525425687], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-4.300206, 0]}, {"fixed": false, "id": "p2", "pos": [1.705041, 1.0628]}, {"fixed": false, "id": "p3", "pos": [4.300206, -1]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0, 0]}, {"fixed": false, "id": "p2", "pos": [0.0, 16.446779]}, {"fixed": false, "id": "p3", "pos": [-0.430374, 16.667409]}, {"fixed": false, "id": "p4", "pos": [2.167926, 29.690675]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2", "c3"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
        ),
        279.275297221,
        (6, 21, 16),
      ),
    ] {
    let model = Model::open(@utf8.encode(case.0))
    guard body_named(model, "A").shape.brep is Some(b) else { fail("no body") }
    assert_true((@tess.measure(b).area / case.1 - 1.0).abs() < 1.0e-9)
    assert_eq((b.faces.length(), b.edges.length(), b.vertices.length()), case.2)
  }
}

///|
/// The app leaves the middle wall running on past the second corner: 147.324558669 where the walls between the
/// mitres have 139.019762864.
test "mitres that cross within a wall" {
  let text =
    #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-2.2018, 0]}, {"fixed": false, "id": "p2", "pos": [2.2018, 0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0, 0]}, {"fixed": false, "id": "p2", "pos": [0.0, 12.4898]}, {"fixed": false, "id": "p3", "pos": [-2.3431, 13.5043]}, {"fixed": false, "id": "p4", "pos": [-12.2101, 0.2859]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2", "c3"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3"}]}
  let model = Model::open(@utf8.encode(text))
  assert_true(
    model
    .features()
    .iter()
    .any(f => {
      f.outcome is NotCovered(why) &&
      why.contains("a line of the path too short for the mitres at its ends")
    }),
  )
}
