// Faces picked by names that no face has any more: the app refuses them, wherever their points lie.

///|
fn last_reason(text : String) -> String? raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard! model.features().last() is Some(last)
  last.reason()
}

///|
test "a dome of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/74","name":"xdome1","units":"mm","params":[],"features":[{"id":1,"name":"box1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"15.5","width":"13.5","height":"15","operation":"new_body","body_names":["Body1"]},{"id":2,"name":"dome2","type":"dome","suppressed":false,"face":[7.75,6.75,15],"height":"9","face_names":["F9001:+x"]}],"next_id":4,"reserved_body_names":["Body1"],"next_component_color_index":0}
      ),
    ),
    Some(
      "dome2: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "a parting draft of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/97","name":"xpartingdraft2","units":"mm","params":[],"features":[{"id":1,"name":"box1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"25","width":"21","height":"16","operation":"new_body","body_names":["Part"]},{"id":2,"name":"parting_draft2","type":"parting_draft","suppressed":false,"plane":{"type":"offset","base":{"type":"origin","name":"XY"},"distance":"0"},"angle":"2 deg","method":"shrink","normal":[0,0,1],"exclude":[[23.25,0,12.32]],"face_names":["F9001:+x"]}],"next_id":3,"reserved_body_names":["Part"],"next_component_color_index":0}
      ),
    ),
    Some(
      "parting_draft2: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "a replaced face of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/99","name":"xreplaceface0","units":"mm","params":[],"features":[{"id":1,"name":"box1","type":"box","suppressed":false,"corner":["0","0","0"],"length":"10","width":"12","height":"14","operation":"new_body","body_names":["A"]},{"id":2,"name":"replace_face2","type":"replace_face","suppressed":false,"faces":[[5,5,14]],"target":{"type":"custom","plane":{"origin":[0,0,19],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"body":"A","face_names":["F9001:+x"]}],"next_id":3,"reserved_body_names":[],"next_component_color_index":0}
      ),
    ),
    Some(
      "replace_face2: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "a conversion to sheet metal of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/99","name":"xsheetconvert0","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"3 mm","k_factor":"0.44","gap":"0.5 mm","relief_width":"Thickness","relief_depth":"Thickness * 0.5","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"S1","type":"box","suppressed":false,"corner":[0,0,0],"length":"74","width":"49","height":"28","operation":"new_body","body_names":["P"]},{"id":9,"name":"S9","type":"sheet_convert","suppressed":false,"body":"P","face":[37.0,24.5,0],"faces":[[37.0,0,14.0]],"bends":[[37.0,0,0]],"face_names":["F9001:+x"]}]}
      ),
    ),
    Some(
      "S9: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "a surface chamfer of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/99","name":"xsurfacechamfer2","units":"mm","next_id":6,"params":[],"features":[{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false},{"type":"line","a":2,"b":3,"id":"c2","construction":false},{"type":"line","a":3,"b":4,"id":"c3","construction":false},{"type":"line","a":4,"b":1,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[8.7,-10.0]},{"fixed":false,"id":"p2","pos":[17.29,-10.0]},{"fixed":false,"id":"p3","pos":[17.29,12.0]},{"fixed":false,"id":"p4","pos":[-10.44,12.0]}]},"id":1,"suppressed":false,"name":"S1"},{"type":"patch","sketch":1,"profiles":{"type":"all"},"body_names":["A"],"id":2,"suppressed":false,"name":"S2"},{"type":"sketch","plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,-0.756310380251,0.654212968936]}},"sketch":{"constraints":[],"counters":{"p":5,"c":99,"l":99,"a":99},"curves":[{"type":"line","a":1,"b":2,"id":"c1","construction":false},{"type":"line","a":2,"b":3,"id":"c2","construction":false},{"type":"line","a":3,"b":4,"id":"c3","construction":false},{"type":"line","a":4,"b":1,"id":"c4","construction":false}],"points":[{"fixed":true,"id":"origin","pos":[0.0,0.0]},{"fixed":false,"id":"p1","pos":[-0.8099999999999999,-9.0]},{"fixed":false,"id":"p2","pos":[23.86,-9.0]},{"fixed":false,"id":"p3","pos":[9.26,11.0]},{"fixed":false,"id":"p4","pos":[0.99,11.0]}]},"id":3,"suppressed":false,"name":"S3"},{"type":"patch","sketch":3,"profiles":{"type":"all"},"body_names":["B"],"id":4,"suppressed":false,"name":"S4"},{"type":"surface_chamfer","a":{"body":"A","point":[11.69,-7,0]},"b":{"body":"B","point":[6.404999999999999,-5.294172661757,4.579490782552]},"distance":"2.79","distance2":"2.69","flip":true,"trim":"both","id":5,"suppressed":false,"name":"S5","face_names":["F9001:+x","F9001:+x"]}]}
      ),
    ),
    Some(
      "S5: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "a surface fillet of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/99","name":"xsurfacefillet0","units":"mm","next_id":24,"params":[],"features":[{"id":1,"name":"box1","type":"box","suppressed":false,"corner":[-12.0,-6.5,-8],"length":"22.0","width":"20.0","height":"8","operation":"new_body","body_names":["A"]},{"id":2,"name":"sketch2","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,6.123233995736766e-17,1.0]}},"sketch":{"constraints":[],"counters":{"l":4,"p":4},"curves":[{"a":1,"b":2,"construction":false,"id":"l1","type":"line"},{"a":2,"b":3,"construction":false,"id":"l2","type":"line"},{"a":3,"b":4,"construction":false,"id":"l3","type":"line"},{"a":4,"b":1,"construction":false,"id":"l4","type":"line"}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[-12.0,-5.0]},{"fixed":false,"id":"p2","pos":[10.0,-5.0]},{"fixed":false,"id":"p3","pos":[10.0,14.0]},{"fixed":false,"id":"p4","pos":[-12.0,14.0]}]}},{"id":3,"name":"patch3","type":"patch","suppressed":false,"sketch":2,"profiles":{"type":"all"},"body_names":["B"]},{"id":4,"name":"surface_fillet4","type":"surface_fillet","suppressed":false,"a":{"body":"B","point":[-1.5,0,7.0]},"b":{"body":"A","point":[-1.0,6.5,0]},"radius":"6","face_names":["F9001:+x","F9001:+x"]}]}
      ),
    ),
    Some(
      "surface_fillet4: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "a surface offset of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/99","name":"xsurfaceoffset1","units":"mm","next_id":23,"params":[],"features":[{"id":1,"name":"sketch1","type":"sketch","suppressed":false,"plane":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"sketch":{"constraints":[],"counters":{"p":3,"s":1},"curves":[{"construction":false,"degree":3,"id":"s1","pts":[1,2,3],"type":"spline"}],"points":[{"fixed":true,"id":"origin","pos":[0,0]},{"fixed":false,"id":"p1","pos":[-9.0,0.0]},{"fixed":false,"id":"p2","pos":[1.0,4.0]},{"fixed":false,"id":"p3","pos":[9.0,8.0]}]}},{"id":2,"name":"surface_extrude2","type":"surface_extrude","suppressed":false,"sketch":1,"curves":["s1"],"whole_curves":true,"extent":{"convention":"total_distance","direction":"positive","distance":"10.5"},"body_names":["S"],"faced":true,"stays_surface":true},{"id":3,"name":"surface_offset3","type":"surface_offset","suppressed":false,"body":"S","faces":[[1.0,4.0,5.25]],"face_names":["F9001:+x"],"distance":"1","stays_surface":true,"body_names":["T"]}]}
      ),
    ),
    Some(
      "surface_offset3: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "a ruled surface off the edges of a face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/98","name":"ruledl","units":"mm","next_id":50,"params":[],"features":[{"id":1,"name":"B1","suppressed":false,"type":"box","corner":["0","0","0"],"length":"40","width":"30","height":"10","operation":"new_body","body_names":["A"]},{"id":9,"name":"Z9","suppressed":false,"type":"surface_ruled","body":"A","face":[20,15,10],"edges":[[20,0,10]],"distance":"5","body_names":["X"],"face_names":["F9001:+x"]}]}
      ),
    ),
    Some(
      "Z9: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}

///|
test "an untrimmed face whose name is gone" {
  assert_eq(
    last_reason(
      (
        #|{"format":"solidcraft/98","name":"untriml","units":"mm","next_id":50,"params":[],"features":[{"id":1,"name":"S1","suppressed":false,"type":"sketch","plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"points":[{"id":"origin","pos":[0,0],"fixed":true},{"id":"p0","pos":[0,0],"fixed":false},{"id":"p1","pos":[20,0],"fixed":false},{"id":"p2","pos":[20,10],"fixed":false},{"id":"p3","pos":[0,10],"fixed":false}],"curves":[{"id":"l1","type":"line","a":1,"b":2,"construction":false},{"id":"l2","type":"line","a":2,"b":3,"construction":false},{"id":"l3","type":"line","a":3,"b":4,"construction":false},{"id":"l4","type":"line","a":4,"b":1,"construction":false}]}},{"id":2,"name":"P2","suppressed":false,"type":"patch","sketch":1,"body_names":["Q"],"stays_surface":true},{"id":9,"name":"Z9","suppressed":false,"type":"surface_untrim","face":{"body":"Q","point":[10,5,0]},"face_names":["F9001:+x"]}]}
      ),
    ),
    Some(
      "Z9: the reference `F9001:+x` no longer exists as it was picked; reselect it",
    ),
  )
}
