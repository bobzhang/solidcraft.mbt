// Pieces of a wall in a sheet that had each other's numbers up to version 21 of this port: a design
// it saved then names one and was picked on the other.

///|
test "pieces of a cut's wall in a sheet: a saved name goes where it was picked, or says so" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format": "solidcraft/99", "name": "halves", "units": "mm", "next_id": 60, "params": [], "features": [{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"type":"box","corner":[0,0,0],"length":"162.2","width":"123.8","height":"2","operation":"new_body"}, {"id": 4, "name": "ConvertToSheetMetal1", "suppressed": false, "body_names": ["Plate"], "face_names": ["F3:+z"], "type": "sheet_convert", "body": "Plate", "face": [81.1, 61.9, 2]}, {"id": 5, "name": "S0", "suppressed": false, "face_names": ["F3:+z"], "type": "hole", "position": [67.1, 35, 2], "direction": [0, 0, -1], "diameter": "4", "hole": {"type": "countersink", "cs_diameter": "7", "cs_angle": "90"}}, {"id": 6, "name": "PS1", "suppressed": false, "type": "sketch", "plane": {"type": "origin", "name": "XY"}, "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "c1.center", "pos": [135.4, 71.1], "fixed": false}], "curves": [{"id": "c1", "type": "circle", "c": 1, "r": 3, "construction": false}], "constraints": [], "counters": {"c": 1}}}, {"id": 7, "name": "S1", "suppressed": false, "type": "extrude", "sketch": 6, "profiles": {"type": "all"}, "extent": {"distance": "20", "convention": "total_distance", "direction": "symmetric"}, "operation": "cut"}, {"id": 8, "name": "QS1", "suppressed": false, "type": "pattern", "features": [7], "pattern": {"type": "rectangular", "dir1": [-1, 0, 0], "count1": "2", "spacing1": "9.8"}, "blend_copies_together": true}, {"id": 9, "name": "Unfold1", "suppressed": false, "type": "sheet_unfold"}, {"id": 10, "name": "Split", "suppressed": false, "type": "box", "corner": [67.1, 34, -5], "length": "9", "width": "2", "height": "20", "operation": "cut"}, {"id": 11, "name": "PS2", "suppressed": false, "type": "sketch", "plane": {"type": "origin", "name": "XY"}, "sketch": {"points": [{"id": "origin", "pos": [0, 0], "fixed": true}, {"id": "p1", "pos": [83.8, 75.1], "fixed": false}], "curves": [], "constraints": [], "counters": {"p": 1}}}, {"id": 12, "name": "S2", "suppressed": false, "type": "hole", "position": [83.8, 75.1, 0], "direction": [0, 0, -1], "diameter": "5", "hole": {"type": "simple"}, "points": {"sketch": 11, "ids": ["p1"]}}]}
      ),
    ),
  )
  let shape = body_named(model, "Plate").shape
  guard EdgeTable::of(shape, makers=model.run.makers()) is Some(table) &&
    model.run.document.features.last() is Some(last) &&
    model.run.find("Plate") is Some(at) else {
    fail("no body")
  }
  let finder = FaceFinder::new(model.run, last)
  let find = (name : String, p : @values.Vec3) => {
    said_of_picks.val = []
    let found = match (finder.among([at], name, p) catch { _ => Gone }) {
      At(_, k) => Some(k)
      _ => None
    }
    (found, !said_of_picks.val.is_empty())
  }
  let far = @values.vec3(1.0e4, 0.0, 0.0)
  let mut swapped = 0
  for i, face in shape.faces {
    let p = @faces.point_inside(table.brep, i)
    if face.name.contains(":face:") {
      continue
    }
    assert_true(find(face.name, p) == (Some(i), false))
    let before = face.before()
    if before != face.name {
      swapped += 1
      // picked on the other: there; picked nowhere: by the name; both with a word
      assert_true(find(before, p) == (Some(i), true))
      let named = shape.faces.search_by(f => f.name == before)
      assert_true(find(before, far) == (named, true))
    }
  }
  assert_eq(swapped, 2)
  let former = former_edge_names(table.brep, shape.faces)
  let mut edges = 0
  for i, name in table.names {
    for saved in [name, former[i]] {
      said_of_picks.val = []
      guard table.locate(saved, table.middle(i)) is One(hit) else {
        fail("not found: \{saved}")
      }
      assert_eq(hit.edge, i)
      assert_eq(said_of_picks.val.is_empty(), saved == name)
    }
    if former[i] != name {
      edges += 1
      said_of_picks.val = []
      assert_true(table.locate(former[i], far) is One(_))
      assert_false(said_of_picks.val.is_empty())
    }
  }
  assert_eq(edges, 4)
  said_of_picks.val = []
}

///|
test "a pick on the edge two faces share is on both" {
  assert_true(between_both(0.0, [(3, 0.0)], 100.0))
  assert_true(between_both(1.0e-7, [(2, 40.0), (3, 2.0e-7)], 100.0))
  assert_false(between_both(0.0, [(3, 6.0)], 100.0))
}
