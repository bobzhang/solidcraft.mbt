///|
/// The volume of a design's one body and what its last step says.
fn told_last(text : String) -> (Double, String) raise {
  let model = @build.Model::open(@utf8.encode(text))
  guard model.bodies()[:] is [{ brep: Some(brep), .. }] else {
    fail("not one body")
  }
  let features = model.features()
  let why = features[features.length() - 1].reason().unwrap_or("")
  ((@tess.measure(brep).volume * 10.0).round() / 10.0, why)
}

///|
test "offset_face takes a face within its reach of the pick only" {
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"offset_face","id":3,"name":"offset_face3","suppressed":false,"body":"A","faces":[[60.1,30,16]],"distance":"1.5"}]}
    ),
  )
  @debug.assert_eq(volume, 57155.0)
  @debug.assert_eq(why, "")
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"offset_face","id":3,"name":"offset_face3","suppressed":false,"body":"A","faces":[[60.2,30,16]],"distance":"1.5"}]}
    ),
  )
  @debug.assert_eq(volume, 55715.0)
  assert_true(why.has_suffix("no face at [60.2, 30, 16]"))
}

///|
test "draft takes a face within its reach of the pick only" {
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"draft","id":3,"name":"draft3","suppressed":false,"body":"A","faces":[[60.1,30,16]],"neutral":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"pull":[0,0,1],"angle":"2 deg"}]}
    ),
  )
  @debug.assert_eq(volume, 55312.8)
  @debug.assert_eq(why, "")
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"draft","id":3,"name":"draft3","suppressed":false,"body":"A","faces":[[60.2,30,16]],"neutral":{"type":"custom","plane":{"origin":[0,0,0],"x_dir":[1,0,0],"y_dir":[0,1,0]}},"pull":[0,0,1],"angle":"2 deg"}]}
    ),
  )
  @debug.assert_eq(volume, 55715.0)
  assert_true(why.has_suffix("no face at [60.2, 30, 16]"))
}

///|
test "shell takes a face within its reach of the pick only" {
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"shell","id":3,"name":"shell3","suppressed":false,"body":"A","faces":[[60.1,30,16]],"thickness":"1.5"}]}
    ),
  )
  @debug.assert_eq(volume, 13047.9)
  @debug.assert_eq(why, "")
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"shell","id":3,"name":"shell3","suppressed":false,"body":"A","faces":[[60.2,30,16]],"thickness":"1.5"}]}
    ),
  )
  @debug.assert_eq(volume, 55715.0)
  assert_true(why.has_suffix("no face at [60.2, 30, 16]"))
}

///|
test "transform_face takes a face within its reach of the pick only" {
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"transform_face","id":3,"name":"transform_face3","suppressed":false,"body":"A","face":[60.1,30,16],"translate":["1","0","0"],"rotate_axis":[0,0,1],"rotate_origin":[0,0,0],"rotate_angle":"0"}]}
    ),
  )
  @debug.assert_eq(volume, 56675.0)
  @debug.assert_eq(why, "")
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"transform_face","id":3,"name":"transform_face3","suppressed":false,"body":"A","face":[60.2,30,16],"translate":["1","0","0"],"rotate_axis":[0,0,1],"rotate_origin":[0,0,0],"rotate_angle":"0"}]}
    ),
  )
  @debug.assert_eq(volume, 55715.0)
  assert_true(why.has_suffix("no face at [60.2, 30, 16]"))
}

///|
test "replace_face moves by what lies between its pick and the plane" {
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"replace_face","id":3,"name":"replace_face3","suppressed":false,"body":"A","faces":[[60.1,30,16]],"target":{"type":"custom","plane":{"origin":[70,0,0],"x_dir":[0,1,0],"y_dir":[0,0,1]}}}]}
    ),
  )
  @debug.assert_eq(volume, 65219.0)
  @debug.assert_eq(why, "")
  let (volume, why) = told_last(
    (
      #|{"format":"solidcraft/99","name":"p","units":"mm","next_id":9,"params":[],"features":[{"type":"box","corner":["0","0","0"],"length":"60","width":"40","height":"24","operation":"new_body","body_names":["A"],"id":1,"name":"box1","suppressed":false},{"type":"cylinder","base":[20,20,-1],"axis":[0,0,1],"height":"30","operation":"cut","id":2,"name":"cyl2","suppressed":false,"radius":"5"},{"type":"replace_face","id":3,"name":"replace_face3","suppressed":false,"body":"A","faces":[[60.2,30,16]],"target":{"type":"custom","plane":{"origin":[70,0,0],"x_dir":[0,1,0],"y_dir":[0,0,1]}}}]}
    ),
  )
  @debug.assert_eq(volume, 55715.0)
  assert_true(why.has_suffix("no face at [60.2, 30, 16]"))
}
