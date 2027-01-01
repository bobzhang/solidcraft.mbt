// Checks of moved_sheet.mbt of loft/ through whole designs, each given to SolidCraft 0.70.0.

///|
/// Curves kept parallel, twisted, sized or turned by a direction: the areas, counts and names are its answers.
test "curves swept with options" {
  for
    case in [
      // a line kept parallel along an arc
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [2.32, -0.1018]}, {"fixed": false, "id": "p2", "pos": [-2.32, 0.1018]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-9.7863, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [-7.1685, 9.4297]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}]}
        ),
        43.8407577327,
        (1, 4, 4),
        "F3:side:c1",
      ),
      // three lines along a line and an arc: only the first stretch has the curves' names
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.0, -0.7476]}, {"fixed": false, "id": "p2", "pos": [0.0, -0.3804]}, {"fixed": false, "id": "p3", "pos": [2.0, 1.3223]}, {"fixed": false, "id": "p4", "pos": [4.0, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 4, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 9.0]}, {"fixed": false, "id": "p3", "pos": [7.5012, 9.0]}, {"fixed": false, "id": "p4", "pos": [4.7831, 15.9914]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}]}
        ),
        133.110614749,
        (6, 17, 12),
        "F3:side:c1 F3:side:c2 F3:side:c3",
      ),
      // two lines in a row, one wall along an arc
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.9538, 0.0]}, {"fixed": false, "id": "p3", "pos": [3.0, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 3, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [13.7206, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [10.0503, 13.2205]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}]}
        ),
        79.3231302411,
        (1, 4, 4),
        "F3:side:c1",
      ),
      // a circle drawn off the path's start stays there
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 1.5], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "circle", "c": 1, "r": 1.2708136591191563}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-0.5872, 0.7492]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 4, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 9.0]}, {"fixed": false, "id": "p3", "pos": [10.5833, 9.0]}, {"fixed": false, "id": "p4", "pos": [6.7483, 18.864]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}]}
        ),
        162.676118958,
        (2, 5, 3),
        "F3:side:c1",
      ),
      // a path that turns past the profile's plane
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "circle", "c": 1, "r": 2.515202203496054}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-0.7747, 0.5804]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-9.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [-15.6365, 6.0792]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}]}
        ),
        275.377783629,
        (1, 3, 2),
        "F3:side:c1",
      ),
      // twisted along a line
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [3.6259, -0.8411]}, {"fixed": false, "id": "p2", "pos": [-3.6259, 0.8411]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [1.7232, 15.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "twist": "120 deg"}]}
        ),
        116.484270367,
        (1, 4, 4),
        "F3:side:c1",
      ),
      // sized
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.0, 0.5139]}, {"fixed": false, "id": "p2", "pos": [0.0, -0.1818]}, {"fixed": false, "id": "p3", "pos": [2.0, 2.9292]}, {"fixed": false, "id": "p4", "pos": [4.0, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [2.2048, 15.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "scale": "0.5"}]}
        ),
        117.009074313,
        (3, 10, 8),
        "F3:side:c1 F3:side:c2 F3:side:c3",
      ),
      // its turn kept by a direction
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0271, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.6523, -2.0856]}, {"fixed": false, "id": "p3", "pos": [1.4226, 1.6713]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [1.6188, 15.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": {"direction": [0, 1, 0]}}]}
        ),
        70.6465974786,
        (1, 4, 4),
        "F3:side:c1",
      ),
      // a closed outline twisted and sized
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-1.5702, -1.1119]}, {"fixed": false, "id": "p2", "pos": [1.5702, -1.1119]}, {"fixed": false, "id": "p3", "pos": [1.5702, 1.1119]}, {"fixed": false, "id": "p4", "pos": [-1.5702, 1.1119]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [3.0, 6.0]}, {"fixed": false, "id": "p3", "pos": [6.0, 12.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3", "c4"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "twist": "-50 deg", "scale": "0.7"}]}
        ),
        114.957480873,
        (4, 12, 8),
        "F3:side:c1 F3:side:c2 F3:side:c3 F3:side:c4",
      ),
      // along a spline
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 2, "b": 4}, {"id": "c3", "construction": false, "type": "line", "a": 4, "b": 5}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.0, -1.7408]}, {"fixed": false, "id": "p2", "pos": [0.0, -1.7408]}, {"fixed": false, "id": "p3", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p4", "pos": [0.0, 1.7408]}, {"fixed": false, "id": "p5", "pos": [-3.0, 1.7408]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "spline", "pts": [1, 2, 3, 4]}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.7521, 7.0]}, {"fixed": false, "id": "p3", "pos": [-2.3011, 14.0]}, {"fixed": false, "id": "p4", "pos": [4.1356, 21.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "scale": "0.5"}]}
        ),
        205.383574386,
        (3, 10, 8),
        "F3:side:c1 F3:side:c2 F3:side:c3",
      ),
    ] {
    let model = Model::open(@utf8.encode(case.0))
    let shape = body_named(model, "A").shape
    guard shape.brep is Some(b) else { fail("no body") }
    assert_true((@tess.measure(b).area / case.1 - 1.0).abs() < 1.0e-8)
    assert_eq((b.faces.length(), b.edges.length(), b.vertices.length()), case.2)
    let names = shape.faces.map(f => f.name).filter(n => n.contains(":side:"))
    names.sort()
    assert_eq(names.join(" "), case.3)
  }
}

///|
/// The side the walls face, by the box of what thickening them adds.
test "the side curves swept with options face" {
  for
    case in [
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.6155, 0.0]}, {"fixed": false, "id": "p3", "pos": [3.0, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 4, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 9.0]}, {"fixed": false, "id": "p3", "pos": [8.8747, 9.0]}, {"fixed": false, "id": "p4", "pos": [5.6589, 17.2715]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}, {"type": "thicken", "bodies": ["A"], "thickness": "-0.2", "operation": "new_body", "body_names": ["K"], "id": 4, "suppressed": false, "name": "S4"}]}
        ),
        20.7258234371,
        [-3.000000, 0.000000, -0.000000, 8.658892, 0.200000, 17.271520],
      ),
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-3.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.9538, 0.0]}, {"fixed": false, "id": "p3", "pos": [3.0, 0.0]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 3, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [13.7206, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [10.0503, 13.2205]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "scale": "1.6"}, {"type": "thicken", "bodies": ["A"], "thickness": "0.6", "operation": "new_body", "body_names": ["K"], "id": 4, "suppressed": false, "name": "S4"}]}
        ),
        83.4756981655,
        [-3.056973, 0.000000, 0.000000, 11.334303, 0.600000, 17.845629],
      ),
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [3.6259, -0.8411]}, {"fixed": false, "id": "p2", "pos": [-3.6259, 0.8411]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [1.7232, 15.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "twist": "-50 deg", "scale": "0.7"}, {"type": "thicken", "bodies": ["A"], "thickness": "0.6", "operation": "new_body", "body_names": ["K"], "id": 4, "suppressed": false, "name": "S4"}]}
        ),
        57.5320796742,
        [-3.757610, -2.621098, -0.109939, 3.625900, 2.310070, 15.277610],
      ),
    ] {
    let model = Model::open(@utf8.encode(case.0))
    guard body_named(model, "K").shape.brep is Some(b) else { fail("no body") }
    let m = @tess.measure(b)
    assert_true((m.volume / case.1 - 1.0).abs() < 1.0e-6)
    for i, x in [m.min.x, m.min.y, m.min.z, m.max.x, m.max.y, m.max.z] {
      assert_true((x - case.2[i]).abs() < 2.0e-3)
    }
  }
}

///|
test "what SolidCraft refuses of curves swept with options" {
  for
    case in [
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [1.8458, -2.6721]}, {"fixed": false, "id": "p2", "pos": [-1.8458, 2.6721]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 9.0]}, {"fixed": false, "id": "p3", "pos": [6.0, 17.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}]}
        ),
        "invalid input: no faces",
      ),
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-1.9174, -2.8178]}, {"fixed": false, "id": "p2", "pos": [1.9174, -2.8178]}, {"fixed": false, "id": "p3", "pos": [1.9174, 2.8178]}, {"fixed": false, "id": "p4", "pos": [-1.9174, 2.8178]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 9.0]}, {"fixed": false, "id": "p3", "pos": [6.0, 17.0]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3", "c4"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1", "c2"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel"}]}
        ),
        "invalid input: no faces",
      ),
      (
        (
          #|{"format": "solidcraft/95", "name": "twist-corner", "next_component_color_index": 0, "next_id": 90, "params": [], "sheet": {"active": "AL2", "rules": [{"bend_radius": "2 mm", "corner_relief": "Thickness * 4.0", "corner_relief_shape": "notch", "gap": "2 mm", "hem_gap": "0.01 mm", "k_factor": "0.44", "name": "AL2", "relief_depth": "Thickness * 0.5", "relief_width": "Thickness", "thickness": "2 mm"}]}, "units": "mm", "features": [{"id": 1, "name": "Sk1", "plane": {"name": "XY", "type": "origin"}, "type": "sketch", "suppressed": false, "sketch": {"constraints": [], "counters": {"k": 1, "p": 3}, "curves": [{"id": "k1", "construction": false, "type": "line", "a": 1, "b": 2}], "points": [{"id": "origin", "fixed": true, "pos": [0, 0]}, {"id": "p1", "fixed": false, "pos": [0.0, 0.0]}, {"id": "p2", "fixed": false, "pos": [0.0, 10.0]}]}}, {"id": 2, "name": "Sk2", "plane": {"name": "XZ", "type": "origin"}, "type": "sketch", "suppressed": false, "sketch": {"constraints": [], "counters": {"k": 2, "p": 4}, "curves": [{"id": "k1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "k2", "construction": false, "type": "line", "a": 2, "b": 3}], "points": [{"id": "origin", "fixed": true, "pos": [0, 0]}, {"id": "p1", "fixed": false, "pos": [0.0, 0.0]}, {"id": "p2", "fixed": false, "pos": [0.0, 12.0]}, {"id": "p3", "fixed": false, "pos": [15.0, 12.0]}]}}, {"id": 3, "name": "surface_sweep3", "type": "surface_sweep", "suppressed": false, "sketch": 1, "path_sketch": 2, "path": ["k1", "k2"], "whole_curves": true, "stays_surface": true, "body_names": ["Skin"], "curves": ["k1"], "twist": "40 deg"}]}
        ),
        "not supported yet: SMLib sweep with a twist, an end scale, guide rails or an orientation direction along a path with corners",
      ),
      (
        (
          #|{"format": "solidcraft/99", "name": "e022-swept", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 1.5], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "spline", "pts": [1, 2, 3, 4]}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-4.0, -0.9789]}, {"fixed": false, "id": "p2", "pos": [-1.0, 1.4459]}, {"fixed": false, "id": "p3", "pos": [1.0, -1.3862]}, {"fixed": false, "id": "p4", "pos": [4.0, 0.5617]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 99, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "arc", "c": 1, "a": 2, "b": 3}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-9.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p3", "pos": [-15.6365, 6.0792]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c1"], "body_names": ["A"], "id": 3, "suppressed": false, "name": "S3", "orientation": "parallel", "scale": "0.6"}]}
        ),
        "invalid input: kept parallel, the profile would lie along the sweep path: the path must keep crossing the profile's plane (by 5 deg or more)",
      ),
    ] {
    let model = Model::open(@utf8.encode(case.0))
    guard model.features()[2].outcome is Failed(why) else { fail("built") }
    assert_true(why.contains(case.1))
  }
}

///|
/// Moved along a single line flat walls are planes, along any other path nets: two neighbours in one plane count as
/// one only where they are planes. The counts and kinds are SolidCraft 0.70.0's.
test "the walls of curves that only move are nets but along one line" {
  for
    case in [
      (
        "box_la",
        (8, 0),
        (
          #|{"format":"solidcraft/99","name":"e022-swept","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3},{"id":"c3","construction":false,"type":"line","a":3,"b":4},{"id":"c4","construction":false,"type":"line","a":4,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-1.9065,-1.7991]},{"fixed":false,"id":"p2","pos":[1.9065,-1.7991]},{"fixed":false,"id":"p3","pos":[1.9065,1.7991]},{"fixed":false,"id":"p4","pos":[-1.9065,1.7991]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":4,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,9.0]},{"fixed":false,"id":"p3","pos":[8.5385,9.0]},{"fixed":false,"id":"p4","pos":[5.4445,16.9582]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2","c3","c4"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1","c2"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3","orientation":"parallel"}]}
        ),
      ),
      (
        "slot_la",
        (6, 0),
        (
          #|{"format":"solidcraft/99","name":"e022-swept","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":2,"b":4},{"id":"c3","construction":false,"type":"line","a":4,"b":5}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-3.0,-1.4035]},{"fixed":false,"id":"p2","pos":[0.0,-1.4035]},{"fixed":false,"id":"p3","pos":[0.0,0.0]},{"fixed":false,"id":"p4","pos":[0.0,1.4035]},{"fixed":false,"id":"p5","pos":[-3.0,1.4035]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":4,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,9.0]},{"fixed":false,"id":"p3","pos":[9.8896,9.0]},{"fixed":false,"id":"p4","pos":[6.3061,18.2175]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2","c3"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1","c2"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3","orientation":"parallel"}]}
        ),
      ),
      (
        "row_la",
        (2, 0),
        (
          #|{"format":"solidcraft/99","name":"e022-swept","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-3.0,0.0]},{"fixed":false,"id":"p2","pos":[0.6155,0.0]},{"fixed":false,"id":"p3","pos":[3.0,0.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"arc","c":3,"a":4,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.0,9.0]},{"fixed":false,"id":"p3","pos":[8.8747,9.0]},{"fixed":false,"id":"p4","pos":[5.6589,17.2715]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1","c2"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3","orientation":"parallel"}]}
        ),
      ),
      (
        "box_l",
        (4, 4),
        (
          #|{"format":"solidcraft/99","name":"e022-swept","units":"mm","next_id":5,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,1.5],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2},{"id":"c2","construction":false,"type":"line","a":2,"b":3},{"id":"c3","construction":false,"type":"line","a":3,"b":4},{"id":"c4","construction":false,"type":"line","a":4,"b":1}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-2.608,-2.7899]},{"fixed":false,"id":"p2","pos":[2.608,-2.7899]},{"fixed":false,"id":"p3","pos":[2.608,2.7899]},{"fixed":false,"id":"p4","pos":[-2.608,2.7899]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,0,1]}},"sketch":{"constraints":[],"counters":{"p":99,"c":99,"l":99,"a":99},"curves":[{"id":"c1","construction":false,"type":"line","a":1,"b":2}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[0.0,0.0]},{"fixed":false,"id":"p2","pos":[0.6787,15.0]}]},"id":2,"suppressed":false,"name":"S2"},{"type":"surface_sweep","sketch":1,"curves":["c1","c2","c3","c4"],"stays_surface":true,"whole_curves":true,"path_sketch":2,"path":["c1"],"body_names":["A"],"id":3,"suppressed":false,"name":"S3","orientation":"parallel"}]}
        ),
      ),
    ] {
    let model = Model::open(@utf8.encode(case.2))
    guard body_named(model, "A").shape.brep is Some(brep) else { fail(case.0) }
    let flat = brep.faces.filter(f => {
      f.surface is (Plane(..) | PlaneThrough(..))
    })
    assert_eq((brep.faces.length(), flat.length()), case.1)
  }
}

///|
/// The curves of a path run from the first listed towards the second: listed from the far end (`c2`, then `c1`,
/// which begins at the section) the sheet goes to the section's other side, as in SolidCraft 0.70.0.
test "a sheet kept parallel along a path listed from its far end" {
  let listed =
    #|{"format": "solidcraft/99", "name": "sheet-parallel-arc-21", "units": "mm", "next_id": 5, "params": [], "features": [{"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, -1, 0]}}, "sketch": {"constraints": [], "counters": {"p": 5, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "line", "a": 2, "b": 3}, {"id": "c3", "construction": false, "type": "line", "a": 3, "b": 4}, {"id": "c4", "construction": false, "type": "line", "a": 4, "b": 1}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [-4.313, 3.201]}, {"fixed": false, "id": "p2", "pos": [4.924, 3.201]}, {"fixed": false, "id": "p3", "pos": [4.924, -4.931]}, {"fixed": false, "id": "p4", "pos": [-4.313, -4.931]}]}, "id": 1, "suppressed": false, "name": "S1"}, {"type": "sketch", "plane": {"type": "custom", "plane": {"origin": [0, 0, 0], "x_dir": [1, 0, 0], "y_dir": [0, 0, 1]}}, "sketch": {"constraints": [], "counters": {"p": 5, "c": 99, "l": 99, "a": 99}, "curves": [{"id": "c1", "construction": false, "type": "line", "a": 1, "b": 2}, {"id": "c2", "construction": false, "type": "arc", "c": 3, "a": 2, "b": 4}], "points": [{"fixed": true, "id": "origin", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p1", "pos": [0.0, 0.0]}, {"fixed": false, "id": "p2", "pos": [0.0, 9.0]}, {"fixed": false, "id": "p3", "pos": [-27.549, 9.0]}, {"fixed": false, "id": "p4", "pos": [-5.304891649914, 25.252601167494]}]}, "id": 2, "suppressed": false, "name": "S2"}, {"type": "surface_sweep", "sketch": 1, "curves": ["c1", "c2", "c3", "c4"], "stays_surface": true, "whole_curves": true, "path_sketch": 2, "path": ["c2", "c1"], "body_names": ["A"], "orientation": "parallel", "id": 3, "suppressed": false, "name": "S3"}]}
  for
    case in [
      (listed, (-25.252601167494, 0.0), (-4.313, 10.228891649914)),
      (
        listed.replace(old="[\"c2\", \"c1\"]", new="[\"c1\", \"c2\"]"),
        (0.0, 25.252601167494),
        (-9.617891649914, 4.924),
      ),
    ] {
    let model = Model::open(@utf8.encode(case.0))
    guard body_named(model, "A").shape.brep is Some(brep) else {
      fail("no sheet")
    }
    let reach = (along : (@values.Vec3) -> Double) => {
      let at = brep.vertices.map(v => along(v.point))
      at.sort()
      (at[0], at[at.length() - 1])
    }
    let same = (a : (Double, Double), b : (Double, Double)) => {
      (a.0 - b.0).abs() < 1.0e-9 && (a.1 - b.1).abs() < 1.0e-9
    }
    assert_true(same(reach(p => p.z), case.1))
    assert_true(same(reach(p => p.x), case.2))
  }
}
