// Joints on the copies that a pattern of components places. The design is one SolidCraft 0.70.0
// saved: three lids in a row and a grounded pin, whose slider joint holds the second lid. The
// places are those it shows after the same changes.

///|
/// The design, its lines put together.
let lids : String =
  #|{"format":"solidcraft/99","name":"kept","units":"mm","params":[{"name":"gap","expr":"40","unit":"mm","model":f
  #|alse}],"features":[{"id":2,"name":"Lid","suppressed":false,"body_names":["Lid"],"param_names":["d1","d2","d3"]
  #|,"component":3,"type":"box","corner":[0.0,0.0,0.0],"length":"4","width":"6","height":"8","operation":"new_body
  #|"},{"id":5,"name":"Pin","suppressed":false,"body_names":["Pin"],"param_names":["d4","d5","d6"],"component":4,"
  #|type":"box","corner":[0.0,0.0,0.0],"length":"10","width":"12","height":"14","operation":"new_body"},{"id":6,"n
  #|ame":"Lids","suppressed":false,"param_names":["d7","d8"],"type":"pattern","features":[],"pattern":{"type":"rec
  #|tangular","dir1":[1.0,0.0,0.0],"count1":"3","spacing1":"gap"},"components":[3],"occurrences":[31,32],"seeds":[
  #|30]}],"next_id":301,"components":[{"id":3,"name":"Lid","parent":0},{"id":4,"name":"Pin","parent":0}],"occurren
  #|ces":[{"id":30,"component":3,"parent":0,"name":"Lid:1","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0
  #|.0,1.0,0.0],[0.0,0.0,50.0,1.0]],"grounded":true},{"id":31,"component":3,"parent":0,"name":"Lid:2","transform":
  #|[[-1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,-1.0,0.0],[0.0,90.0,14.0,1.0]],"grounded":false},{"id":32,"comp
  #|onent":3,"parent":0,"name":"Lid:3","transform":[[1.0,0.0,0.0,0.0],[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[80.0,0.
  #|0,50.0,1.0]],"grounded":false},{"id":40,"component":4,"parent":0,"name":"Pin:1","transform":[[1.0,0.0,0.0,0.0]
  #|,[0.0,1.0,0.0,0.0],[0.0,0.0,1.0,0.0],[0.0,90.0,0.0,1.0]],"grounded":true}],"assembly":{"joints":[{"id":300,"na
  #|me":"Slider Joint1","kind":"slider","a":{"occurrence":40,"snap":{"type":"frame","origin":[0.0,0.0,14.0],"z":[0
  #|.0,0.0,1.0]}},"b":{"occurrence":31,"snap":{"type":"frame","origin":[0.0,0.0,0.0],"z":[0.0,0.0,1.0]}},"values":
  #|[0.0],"limits":[null],"offset":0.0,"offset_xy":[0.0,0.0],"angle":0.0}]}}

///|
/// Where the first point of each lid's box is, by the occurrences.
fn lids_at(model : @build.Model) -> Array[(Double, Double, Double)] {
  model
  .bodies()
  .filter(b => b.title.has_prefix("Lid"))
  .map(b => {
    guard b.brep is Some(brep) else { return (0.0, 0.0, 0.0) }
    let n = brep.vertices.length().to_double()
    let sum = brep.vertices.fold(init=@values.vec3_zero, (s, v) => s + v.point)
    let round = (x : Double) => (x / n * 1.0e9).round() / 1.0e9
    (round(sum.x), round(sum.y), round(sum.z))
  })
}

///|
test "a copy that a joint holds leaves its row, and the others follow the row" {
  let model = @build.Model::open(
    @utf8.encode(lids.replace_all(old="\n", new="")),
  )
  let first = (2.0, 3.0, 54.0)
  assert_eq(lids_at(model), [first, (-2.0, 93.0, 10.0), (82.0, 3.0, 54.0)])
  model.drive_joint(300, Index(0, "7 mm")) |> ignore
  assert_eq(lids_at(model), [first, (-2.0, 93.0, 17.0), (82.0, 3.0, 54.0)])
  model.design.set_parameter("gap", "60") |> ignore
  model.update()
  // Marked until the joints are solved.
  assert_true(model.bodies().any(b => b.not_final is Some(_)))
  model.solve_joints() |> ignore
  assert_true(model.bodies().all(b => b.not_final is None))
  assert_eq(lids_at(model), [first, (-2.0, 93.0, 17.0), (122.0, 3.0, 54.0)])
  // The file has them there.
  let again = @build.Model::open(model.save())
  assert_eq(lids_at(again), lids_at(model))
  // Without its joint it stands in the row again.
  model.delete_joints([300]) |> ignore
  assert_eq(lids_at(model), [first, (62.0, 3.0, 54.0), (122.0, 3.0, 54.0)])
}

///|
test "a joint goes with the copy it holds" {
  let model = @build.Model::open(
    @utf8.encode(
      lids
      .replace_all(old="\n", new="")
      .replace(
        old="\"params\":[",
        new="\"params\":[{\"name\":\"n\",\"expr\":\"3\",\"unit\":\"\"},",
      )
      .replace(old="\"count1\":\"3\"", new="\"count1\":\"n\""),
    ),
  )
  model.design.set_parameter("n", "1") |> ignore
  model.update()
  assert_eq(lids_at(model).length(), 1)
  assert_true(model.joints().joints.is_empty())
  assert_true(model.solve_joints() is None)
}
