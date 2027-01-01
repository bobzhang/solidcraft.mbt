// Names of a sheet's faces with a number in them that version 21 of this port gave to another face:
// the pick decides, or a note says to check it. New in this port, not ported.

///|
test "a pick on the wall past a rip that has another number now is said" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format": "solidcraft/99", "name": "f146029", "units": "mm", "next_id": 90, "params": [], "sheet": {"active": "M", "rules": [{"name": "M", "thickness": "1.5 mm", "bend_radius": "2 mm", "k_factor": "0.5", "gap": "Thickness", "relief_width": "Thickness", "relief_depth": "Thickness * 0.5", "corner_relief": "Thickness * 4.0", "corner_relief_shape": "rectangular", "hem_gap": "0.01 mm", "bend_relief_shape": "rectangular"}]}, "features": [{"id": 1, "name": "S1", "type": "box", "suppressed": false, "corner": [0, 0, 0], "length": "86", "width": "46", "height": "16", "operation": "new_body", "body_names": ["P"]}, {"id": 2, "name": "S2", "type": "box", "suppressed": false, "corner": [74, 29, -5], "length": "17", "width": "22", "height": "26", "operation": "new_body", "body_names": ["C"]}, {"id": 3, "name": "S3", "type": "combine", "suppressed": false, "target": "P", "tools": ["C"], "keep_tools": false, "operation": "cut"}, {"id": 9, "name": "S9", "type": "sheet_surface_convert", "suppressed": false, "body": "P", "bends": [[0, 23.0, 0], [43.0, 0, 0]], "skip": [[28.666666666666668, 15.333333333333334, 16]]}]}
      ),
    ),
  )
  guard! model.own_bodies() is [body]
  guard! EdgeTable::of(body.shape, makers=model.run.makers()) is Some(table)
  let at = @values.vec3(71.43933982831403, 36.219669914, 0.0)
  let (found, said) = overhearing(() => table.locate("F1:-z|F9:past1:F1:-z", at))
  guard! found is One(hit)
  assert_true(table.distance(hit.edge, at) > 1.0e-3)
  assert_false(said.is_empty())
  // and a pick on the edge that has the name now says nothing
  let brep = table.brep
  let on = edge_middle(brep, hit.edge)
  let (again, said) = overhearing(() => table.locate("F1:-z|F9:past1:F1:-z", on))
  guard! again is One(same)
  assert_eq(same.edge, hit.edge)
  assert_true(said.is_empty())
}

///|
test "a pick on a face of a sheet that has another number now is said" {
  let model = Model::open(
    @utf8.encode(
      (
        #|{"format": "solidcraft/95", "name": "f156802", "units": "mm", "next_id": 60, "params": [], "features": [{"id": 1, "name": "Box1", "type": "box", "suppressed": false, "corner": [0, 0, 0], "length": "100", "width": "60", "height": "3", "operation": "new_body", "body_names": ["P"]}, {"id": 3, "name": "H3", "type": "hole", "suppressed": false, "position": [45.0, 27.0, 3], "direction": [0, 0, -1], "diameter": "5", "hole": {"type": "counterbore", "cb_diameter": "10", "cb_depth": "1.8"}}, {"id": 9, "name": "E9", "type": "sheet_recognize", "suppressed": false, "body": "P", "face": [94, 54, 0]}]}
      ),
    ),
  )
  guard! model.own_bodies() is [body]
  guard! body.shape.faces.search_by(n => n.name == "F9:face:8") is Some(i)
  guard! body.shape.brep is Some(brep)
  let far = face_distances(brep, @values.vec3(40.0, 27.0, 2.0))
  assert_true(far[i] > 1.0e-3)
  let picked = (x : Double, y : Double, z : Double) => {
    Map([
      ("name", Json::string("F9:face:8")),
      ("at", Json::array([Json::number(x), Json::number(y), Json::number(z)])),
    ])
  }
  let (_, said) = overhearing(() => {
    model.run.found_faces(frame_of(0), picked(40.0, 27.0, 2.0))
  })
  assert_false(said.is_empty())
}
