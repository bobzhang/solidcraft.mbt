// Designs with positions captured in the timeline: where the parts stand, and what is said where
// joints hold them too.

///|
/// A plate in the design and a box in a component made at x 5, which step 6 moved up by `k`, as
/// SolidCraft saves it. `before` that step and after it, `more`, stand others.
fn captured(
  before~ : String = "",
  more~ : String = "",
  up~ : String = "15",
) -> @build.Model raise @design.DesignError {
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":60,\"params\":[{\"name\":\"k\",\"expr\":\"15 mm\",\"unit\":\"mm\"}],\"features\":[" +
      "{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[\"0\",\"0\",\"0\"],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Plate\"]}," +
      "{\"id\":2,\"name\":\"Box2\",\"type\":\"box\",\"component\":20,\"corner\":[\"0\",\"0\",\"0\"],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Part\"]}," +
      "\{before}{\"id\":6,\"name\":\"Up\",\"type\":\"capture_position\",\"moves\":[{\"occurrence\":21,\"translate\":[\"0\",\"0\",\"k\"]}]}\{more}]," +
      "\"components\":[{\"id\":20,\"name\":\"C\",\"parent\":0}],\"occurrences\":[{\"id\":21,\"component\":20,\"parent\":0,\"name\":\"C:1\"," +
      "\"base_transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[5,0,0,1]],\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[5,0,\{up},1]]}]}",
    ),
  )
}

///|
/// How high each body is lifted, with what it says.
fn heights(model : @build.Model) -> String {
  model
  .bodies()
  .map(b => {
    "\{b.name} \{b.place.columns[3][2]}\{b.not_final.map(why => " (\{why})").unwrap_or("")}"
  })
  .join(", ")
}

///|
test "parts stand where the captured positions before the marker put them" {
  let model = captured()
  inspect(
    heights(model),
    content=(
      #|Plate 0, Part 15
    ),
  )
  model.set_marker(2)
  inspect(
    heights(model),
    content=(
      #|Plate 0, Part 0
    ),
  )
  model.set_marker(3)
  inspect(
    heights(model),
    content=(
      #|Plate 0, Part 15
    ),
  )
  model.set_parameter("k", "20 mm") |> ignore
  inspect(
    heights(model),
    content=(
      #|Plate 0, Part 20
    ),
  )
  // The file has them there, and so a design opened again.
  let again = @build.Model::open(model.save())
  inspect(
    heights(again),
    content=(
      #|Plate 0, Part 20
    ),
  )
  model.design.suppress_feature(6, true)
  model.update()
  inspect(
    heights(model),
    content=(
      #|Plate 0, Part 0
    ),
  )
  inspect(
    heights(@build.Model::open(model.save())),
    content=(
      #|Plate 0, Part 0
    ),
  )
}

///|
test "a file that has a captured part elsewhere is put right" {
  inspect(
    heights(captured(up="3")),
    content=(
      #|Plate 0, Part 15
    ),
  )
}

///|
test "a step works on parts where they stood at it" {
  let cut = (id : Int32) => {
    "{\"id\":\{id},\"name\":\"Cut\",\"type\":\"box\",\"corner\":[\"6\",\"2\",\"2\"],\"length\":\"2\",\"width\":\"2\",\"height\":\"5\",\"operation\":\"cut\",\"participants\":[\"Part\"]}"
  }
  let faces = (model : @build.Model) => {
    model.bodies().map(b => "\{b.name} \{b.faces.length()}").join(", ")
  }
  // Before the move the box is inside the part; after it, below.
  inspect(
    faces(captured(before="\{cut(3)},")),
    content=(
      #|Plate 6, Part 12
    ),
  )
  inspect(
    faces(captured(more=",\{cut(7)}")),
    content=(
      #|Plate 6, Part 6
    ),
  )
}

///|
/// Saved by SolidCraft 0.70.0: Body4 turns on Body2 by a joint, which the last step captured at 30
/// degrees; the step before it lifted Body3 by 20.
let jointed_captured : String =
  #|{"format":"solidcraft/99","name":"free2","units":"mm","params":[{"name":"k","expr":"15 mm","unit":"mm","model":false}],"features":[{"id":1,"name":"Box1","suppressed":false,"body_names":["Body1"],"param_names":["e1","e2","e3"],"type":"box","corner":[0,0,0],"length":"10","width":"8","height":"6","operation":"new_body"},{"id":2,"name":"Box2","suppressed":false,"body_names":["Body2"],"param_names":["e4","e5","e6"],"component":20,"type":"box","corner":[50,0,0],"length":"10","width":"8","height":"6","operation":"new_body"},{"id":3,"name":"Box3","suppressed":false,"body_names":["Body3"],"param_names":["e7","e8","e9"],"component":30,"type":"box","corner":[0,0,0],"length":"10","width":"8","height":"6","operation":"new_body"},{"id":4,"name":"Box4","suppressed":false,"body_names":["Body4"],"param_names":["e10","e11","e12"],"component":40,"type":"box","corner":[5,5,5],"length":"10","width":"8","height":"6","operation":"new_body"},{"id":200,"name":"CapturePosition1","suppressed":false,"param_names":["d1","d2","d3"],"type":"capture_position","moves":[{"occurrence":31,"translate":["0","0","20 mm"]}]},{"id":202,"name":"CapturePosition2","suppressed":false,"type":"capture_position","joints":[{"joint":201,"values":[0.5235987755982988]}]}],"next_id":203,"reserved_body_names":["Body1","Body2","Body3","Body4"],"components":[{"id":20,"identification_color_index":0,"name":"Outer","parent":0},{"id":30,"identification_color_index":1,"name":"Inner","parent":0},{"id":40,"identification_color_index":2,"name":"Side","parent":0}],"next_component_color_index":3,"occurrences":[{"id":21,"component":20,"parent":0,"name":"Outer:1","transform":[[0.8775825618903728,0.479425538604203,0,0],[-0.479425538604203,0.8775825618903728,0,0],[0,0,1,0],[100,0,5,1]],"grounded":true},{"id":31,"component":30,"parent":0,"name":"Inner:1","transform":[[0.955336489125606,-0.29552020666133955,0,0],[0.29552020666133955,0.955336489125606,0,0],[0,0,1,0],[0,40,20,1]],"base_transform":[[0.955336489125606,-0.29552020666133955,0,0],[0.29552020666133955,0.955336489125606,0,0],[0,0,1,0],[0,40,0,1]],"grounded":false},{"id":41,"component":40,"parent":0,"name":"Side:1","transform":[[-0.5202960232131906,-0.8539859765994632,0,0],[-0.8539859765994632,0.5202960232131906,0,0],[0,0,-1,0],[159.23817277108077,33.735930427868574,22,1]],"grounded":false}],"assembly":{"joints":[{"id":201,"name":"J","kind":"revolute","a":{"occurrence":41,"snap":{"type":"face_center","pick":[10.000000000000004,9,11],"face":"F4:+z","x":[0,1,0]}},"b":{"occurrence":21,"snap":{"type":"face_center","pick":[55,4.000000000000007,6],"face":"F2:+z","x":[0,1,0]}},"values":[0.5235987755982988],"limits":[null],"offset":0,"offset_xy":[0,0],"angle":0,"captured":[0.5235987755982988],"base_values":[0]}]}}

///|
test "parts that captured positions and joints would put elsewhere say so" {
  let model = @build.Model::open(@utf8.encode(jointed_captured))
  let noted = (model : @build.Model) => {
    model
    .bodies()
    .filter(b => b.not_final is Some(_))
    .map(b => b.name)
    .join(", ")
  }
  assert_eq(noted(model), "")
  // The face the joint is on grows.
  model.set_parameter("e4", "14") |> ignore
  inspect(
    noted(model),
    content=(
      #|Body4
    ),
  )
  inspect(
    noted(@build.Model::open(model.save())),
    content=(
      #|Body4
    ),
  )
  // Without the step that turned the part, and before both.
  let model = @build.Model::open(@utf8.encode(jointed_captured))
  model.design.suppress_feature(202, true)
  model.update()
  inspect(
    noted(model),
    content=(
      #|Body4
    ),
  )
  inspect(
    noted(@build.Model::open(model.save())),
    content=(
      #|Body4
    ),
  )
  let model = @build.Model::open(@utf8.encode(jointed_captured))
  model.set_marker(4)
  inspect(
    noted(model),
    content=(
      #|Body3, Body4
    ),
  )
}
