// Two pieces of a cut's wall in a sheet, which had each other's numbers up to version 21 of this
// port: a flange on one of them. The centres are SolidCraft 0.70.0's, which goes by the name.

///|
/// The x of the centre of the sheet with a flange on the piece `name`, picked at `at`, and what the
/// flange says.
fn flanged_piece(name : String, at : String) -> (Double, Array[String]) raise {
  let model = @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"halves\",\"units\":\"mm\",\"next_id\":60,\"params\":[],\"features\":[" +
      (
        #|{"id": 3, "name": "Box1", "suppressed": false, "body_names": ["Plate"], "type": "box", "corner": [0, 0, 0], "length": "160", "width": "120", "height": "2", "operation": "new_body"}, {"id": 4, "name": "Conv", "suppressed": false, "body_names": ["Plate"], "face_names": ["F3:+z"], "type": "sheet_convert", "body": "Plate", "face": [80, 10, 2]}, {"id": 5, "name": "S5", "suppressed": false, "type": "sketch", "plane": {"type": "origin", "name": "XY"}, "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "p1", "pos": [40, 30], "fixed": false}, {"id": "p2", "pos": [120, 30], "fixed": false}, {"id": "p3", "pos": [120, 80], "fixed": false}, {"id": "p4", "pos": [40, 80], "fixed": false}], "curves": [{"id": "c1", "type": "line", "a": 1, "b": 2, "construction": false}, {"id": "c2", "type": "line", "a": 2, "b": 3, "construction": false}, {"id": "c3", "type": "line", "a": 3, "b": 4, "construction": false}, {"id": "c4", "type": "line", "a": 4, "b": 1, "construction": false}], "constraints": [], "counters": {"c": 9}}}, {"id": 6, "name": "C6", "suppressed": false, "type": "extrude", "sketch": 5, "profiles": {"type": "all"}, "extent": {"distance": "20", "convention": "total_distance", "direction": "symmetric"}, "operation": "cut"}, {"id": 7, "name": "S7", "suppressed": false, "type": "sketch", "plane": {"type": "origin", "name": "XY"}, "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "p1", "pos": [45, 70], "fixed": false}, {"id": "p2", "pos": [50, 88], "fixed": false}, {"id": "p3", "pos": [60, 70], "fixed": false}, {"id": "p4", "pos": [80, 88], "fixed": false}, {"id": "p5", "pos": [100, 70], "fixed": false}, {"id": "p6", "pos": [110, 88], "fixed": false}, {"id": "p7", "pos": [115, 70], "fixed": false}], "curves": [{"id": "c1", "type": "spline", "degree": 3, "pts": [1, 2, 3, 4, 5, 6, 7], "construction": false}, {"id": "c2", "type": "line", "a": 7, "b": 1, "construction": false}], "constraints": [], "counters": {"c": 9}}}, {"id": 8, "name": "C8", "suppressed": false, "type": "extrude", "sketch": 7, "profiles": {"type": "all"}, "extent": {"distance": "20", "convention": "total_distance", "direction": "symmetric"}, "operation": "cut"}
      ) +
      ",{\"id\":9,\"name\":\"Fl\",\"suppressed\":false,\"type\":\"sheet_flange\",\"edge_names\":[\"F3:+z|F6:side:c3#\{name}\"],\"edges\":[[\{at}]],\"height\":\"10\",\"angle\":\"90 deg\",\"position\":\"inside\"}]}",
    ),
  )
  guard! model.features().last() is Some(last)
  @debug.assert_eq(last.reason(), None)
  guard! model.bodies() is [{ brep: Some(brep), .. }]
  (@tess.measure(brep).centre.x, last.notes)
}

///|
test "a flange on a piece of a cut's wall is where the name and the pick have it" {
  for
    x in [
      ("1", "98,80,2", 80.09534894594267),
      ("2", "62,80,2", 79.90465105405725),
    ] {
    let (centre, notes) = flanged_piece(x.0, x.1)
    assert_true((centre - x.2).abs() < 1.0e-9)
    @debug.assert_eq(notes, [])
  }
}

///|
test "picked on the other piece it goes there, picked on neither by the name, both with a word" {
  for
    x in [
      ("1", "62,80,2", 79.90465105405725),
      ("2", "98,80,2", 80.09534894594267),
    ] {
    let (centre, notes) = flanged_piece(x.0, x.1)
    assert_true((centre - x.2).abs() < 1.0e-9)
    @debug.assert_eq(notes, [
      "edge `F3:+z|F6:side:c3#\{x.0}` was found by geometry, not exact history; check it",
    ])
  }
  // up to version 21 the name was the other piece's, and nothing tells which one was meant
  for
    x in [
      ("1", "0,0,900", 80.09534894594267),
      ("2", "0,0,900", 79.90465105405725),
    ] {
    let (centre, notes) = flanged_piece(x.0, x.1)
    assert_true((centre - x.2).abs() < 1.0e-9)
    @debug.assert_eq(notes, [
      "the place picked no longer fits: edge `F3:+z|F6:side:c3#\{x.0}` may be another edge than before; pick it again",
    ])
  }
}
