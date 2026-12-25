// Joints in a design whose configuration leaves parts out, against the places SolidCraft 0.70.0
// puts the same parts.

///|
/// P2 turns on P1, and P3 slides along P2. The row "Without P2" leaves P2 out.
fn left_design(active : String, left : String) -> @build.Model raise {
  let design : String =
    #|{"format":"solidcraft/99","name":"left","units":"mm","params":[{"name":"gap","expr":"20 mm","unit":"mm"}],"features":[{"id":1,"name":"Box1","body_names":["Body1"],"component":1,"type":"box","corner":[0,0,0],"length":"10","width":"10","height":"4","operation":"new_body"},{"id":2,"name":"Box2","body_names":["Body2"],"component":2,"type":"box","corner":[0,0,0],"length":"10","width":"10","height":"4","operation":"new_body"},{"id":3,"name":"Box3","body_names":["Body3"],"component":3,"type":"box","corner":[0,0,0],"length":"10","width":"10","height":"4","operation":"new_body"}],"next_id":100,"components":[{"id":1,"name":"P1","parent":0},{"id":2,"name":"P2","parent":0},{"id":3,"name":"P3","parent":0}],"occurrences":[{"id":51,"component":1,"parent":0,"name":"P1:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":true},{"id":52,"component":2,"parent":0,"name":"P2:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":53,"component":3,"parent":0,"name":"P3:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}],"assembly":{"joints":[{"id":60,"name":"Turn","kind":"revolute","a":{"occurrence":52,"snap":{"type":"frame","origin":[0,0,0],"z":[0,0,1],"x":[1,0,0]}},"b":{"occurrence":51,"snap":{"type":"frame","origin":[5,5,4],"z":[0,0,1],"x":[1,0,0]}},"values":[0.5],"limits":[null],"offset":3,"offset_xy":[0,0],"angle":0,"exprs":{"offset":"gap / 4"}},{"id":61,"name":"Slide","kind":"slider","a":{"occurrence":53,"snap":{"type":"frame","origin":[0,0,0],"z":[0,0,1],"x":[1,0,0]}},"b":{"occurrence":52,"snap":{"type":"frame","origin":[10,0,0],"z":[0,0,1],"x":[1,0,0]}},"values":[2],"limits":[null],"offset":20,"offset_xy":[0,0],"angle":0,"exprs":{"offset":"gap"}}]}
  let configs = ",\"configs\":{\"columns\":[{\"suppress_occurrence\":52}],\"rows\":[{\"id\":70,\"name\":\"All\",\"cells\":[\"false\"]},{\"id\":71,\"name\":\"Without P2\",\"cells\":[\"true\"]}],\"active\":\"\{active}\",\"suppressed_occurrences\":[\{left}]}}"
  @build.Model::open(@utf8.encode(design + configs))
}

///|
test "joints on a part that is left out wait, and place their parts again with it" {
  let model = left_design("Without P2", "52")
  let before = part_places(model)
  model.set_parameter("gap", "40 mm") |> ignore
  model.solve_joints() |> ignore
  // Not even P3, which no joint reaches now.
  check_places(model, before)
  let refused = try {
    model.drive_joint(60, Index(0, "10 deg")) |> ignore
    ""
  } catch {
    e => e.message()
  }
  inspect(
    refused,
    content=(
      #|the joint refers to an occurrence that is not placed now (a suppressed or rolled-back pattern's copy, or one the active configuration suppresses)
    ),
  )
  let model = left_design("All", "")
  model.set_parameter("gap", "40 mm") |> ignore
  model.solve_joints() |> ignore
  let (c, s) = (0.8775825618903728, 0.479425538604203)
  check_places(model, [
    [[1, 0, 0], [0, 1, 0], [0, 0, 1], [0, 0, 0]],
    [[c, s, 0], [s, -c, 0], [0, 0, -1], [5.000000000000001, 5, 14]],
    [
      [c, s, 0],
      [-s, c, 0],
      [0, 0, 1],
      [13.775825618903728, 9.79425538604203, -28],
    ],
  ])
}

///|
test "a mirror image whose plane is on a face of a part that is left out stays, and says so" {
  let design : String =
    #|{"format":"solidcraft/99","name":"m","units":"mm","params":[{"name":"w","expr":"7.3 mm","unit":"mm","model":false},{"name":"v","expr":"5.1 mm","unit":"mm","model":false}],"features":[{"id":5,"name":"P0","suppressed":false,"body_names":["P0"],"param_names":["d1","d2","d3"],"component":3,"type":"box","corner":[3.0,0.0,0.0],"length":"w + v","width":"12","height":"7","operation":"new_body"},{"id":8,"name":"P1","suppressed":false,"body_names":["P1"],"param_names":["d4","d5","d6"],"component":6,"type":"box","corner":["-w",0.0,0.0],"length":"w + v","width":"w + v","height":"7","operation":"new_body"},{"id":11,"name":"P2","suppressed":false,"body_names":["P2"],"param_names":["d7","d8","d9"],"component":9,"type":"box","corner":[3.0,0.0,0.0],"length":"12","width":"7","height":"9","operation":"new_body"}],"next_id":901,"components":[{"id":1,"identification_color_index":0,"name":"Sub","parent":0},{"id":3,"identification_color_index":1,"name":"P0","parent":1},{"id":6,"identification_color_index":2,"name":"P1","parent":1},{"id":9,"identification_color_index":3,"name":"P2","parent":0}],"next_component_color_index":4,"occurrences":[{"id":2,"component":1,"parent":0,"name":"Sub:1","transform":[[0.0,1.0,0.0,0.0],[1.0,0.0,0.0,0.0],[0.0,0.0,-1.0,0.0],[-18.0,37.0,16.0,1.0]],"grounded":false},{"id":4,"component":3,"parent":1,"name":"P0:1","transform":[[0.7866025403784439,0.6133974596215561,-0.07071067811865475,0.0],[-0.506217782649107,0.7062177826491071,0.4949747468305832,0.0],[0.3535533905932737,-0.3535533905932737,0.8660254037844387,0.0],[12.183636837069205,58.01636316293079,-1.4980308837560452,1.0]],"grounded":false,"expressed_moves":[{"translate":[null,"2 * v","w"],"at":[0.0,10.2,7.3],"frame":[[0.0,1.0,0.0,0.0],[1.0,0.0,0.0,0.0],[0.0,0.0,-1.0,0.0],[0.0,0.0,0.0,1.0]],"world":true,"origin":[null,"v",null],"origin_at":[0.0,5.1,0.0],"rotation":[[0.9330127018922193,0.06698729810778063,-0.3535533905932737,0.0],[0.06698729810778063,0.9330127018922193,0.3535533905932737,0.0],[0.3535533905932737,-0.3535533905932737,0.8660254037844387,0.0],[0.0,0.0,0.0,1.0]]}]},{"id":7,"component":6,"parent":1,"name":"P1:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[-26.0,-45.0,-15.0,1.0]],"grounded":false},{"id":10,"component":9,"parent":0,"name":"P2:1","transform":[[0.0,1.0,0.0,0.0],[-1.0,0.0,0.0,0.0],[0.0,0.0,1.0,0.0],[-22.0,39.0,10.0,1.0]],"grounded":true},{"id":301,"component":9,"parent":0,"name":"P2:2","transform":[[0.7150000000000004,0.48748711305964254,-0.501130037615762,0.0],[0.0025128869403565623,0.7150000000000004,0.6991199363479953,0.0],[0.6991199363479953,-0.501130037615762,0.5100000000000002,0.0],[20.572987450984503,3.466021101031938,-24.74477351893363,1.0]],"grounded":false}],"assembly":{"joints":[{"id":300,"name":"J300","kind":"rigid","a":{"occurrence":2,"snap":{"type":"frame","origin":[-1.0,-5.0,0.0],"z":[0.0,0.0,1.0],"x":[1.0,0.0,0.0]}},"b":{"occurrence":10,"snap":{"type":"frame","origin":[-3.0,1.0,0.0],"z":[0.0,0.0,1.0],"x":[1.0,0.0,0.0]}},"values":[],"limits":[],"offset":7.3,"offset_xy":[0.0,0.0],"angle":0.0,"exprs":{"offset":"w"}}],"mirrors":[{"occurrence":301,"source":10,"plane":{"type":"face","plane":{"origin":[-18.00960000000001,5.252800000000006,0.0],"x_dir":[0.28000000000000014,0.96,0.0],"y_dir":[0.0,0.0,1.0]},"at":[4.6200000000000045,82.84,-4.5],"name":"F5:-y","anchor":{"target":{"body":"P0","origin_feature":5,"name":"F5:-y","point":[0.0,0.0,0.0],"certificate":{"kind":"box","axis":1,"high":false}},"component":3,"path":[2,4],"author_path":[],"coordinates":[-69.32000000000001,8.0],"x_axis":[1.0,0.0]}},"frame":0,"local":[[1.0,0.0,0.0,0.0],[0.0,-1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,7.0,0.0,1.0]]}]},"configs":{"columns":[{"suppress_occurrence":2}],"rows":[{"id":900,"name":"Out","cells":["true"]}],"active":"Out","suppressed_occurrences":[2]}}
  let model = @build.Model::open(@utf8.encode(design))
  let before = part_places(model)
  model.set_parameter("w", "9 mm") |> ignore
  let after = part_places(model)
  // The images are the last two.
  debug_inspect(
    after[3:].to_owned() == before[3:].to_owned(),
    content=(
      #|true
    ),
  )
  debug_inspect(
    model.bodies().map(b => (b.title, b.not_final)),
    content=(
      #|[
      #|  ("P2", None),
      #|  (
      #|    "P2 (P2:2)",
      #|    Some("It may stand elsewhere: it is the mirror image of another part, and following that after a change can't be done yet"),
      #|  ),
      #|]
    ),
  )
}
