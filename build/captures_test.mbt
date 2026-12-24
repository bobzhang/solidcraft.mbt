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
/// Where the parts of Body3 and Body4 stand, and whether anything is said of a body.
fn stood(model : @build.Model) -> String {
  let round = (x : Double) => (x * 1.0e6).round() / 1.0e6
  let out = []
  for b in model.bodies() {
    if b.name is ("Body3" | "Body4") {
      let at = b.place.columns[3]
      out.push("\{b.name} \{round(at[0])},\{round(at[1])},\{round(at[2])}")
    }
    if b.not_final is Some(why) {
      out.push("\{b.name}: \{why}")
    }
  }
  out.join(" ")
}

///|
test "captured positions and joints put the parts where SolidCraft has them" {
  let open = () => @build.Model::open(@utf8.encode(jointed_captured))
  let model = open()
  inspect(
    stood(model),
    content=(
      #|Body3 0,40,20 Body4 159.238173,33.73593,22
    ),
  )
  // The face the joint is on grows.
  model.set_parameter("e4", "14") |> ignore
  inspect(
    stood(model),
    content=(
      #|Body3 0,40,20 Body4 160.993338,34.694782,22
    ),
  )
  inspect(
    stood(@build.Model::open(model.save())),
    content=(
      #|Body3 0,40,20 Body4 160.993338,34.694782,22
    ),
  )
  // Without the step that turned the part.
  let model = open()
  model.design.suppress_feature(202, true)
  model.update()
  inspect(
    stood(model),
    content=(
      #|Body3 0,40,20 Body4 159.439994,26.774747,22
    ),
  )
  inspect(
    stood(@build.Model::open(model.save())),
    content=(
      #|Body3 0,40,20 Body4 159.439994,26.774747,22
    ),
  )
  // Without the one that lifted the other.
  let model = open()
  model.design.delete_feature(200) |> ignore
  model.update()
  inspect(
    stood(model),
    content=(
      #|Body3 0,40,0 Body4 159.238173,33.73593,22
    ),
  )
  // Before both, between them, and after them again.
  let model = open()
  model.set_marker(4)
  inspect(
    stood(model),
    content=(
      #|Body3 0,40,0 Body4 159.439994,26.774747,22
    ),
  )
  model.set_marker(5)
  inspect(
    stood(model),
    content=(
      #|Body3 0,40,20 Body4 159.439994,26.774747,22
    ),
  )
  model.set_marker(6)
  inspect(
    stood(model),
    content=(
      #|Body3 0,40,20 Body4 159.238173,33.73593,22
    ),
  )
}

///|
test "a joint that starts later in the timeline keeps the note" {
  let text = jointed_captured.replace(
    old="\"kind\":\"revolute\"",
    new="\"starts_at\":4,\"kind\":\"revolute\"",
  )
  assert_true(text != jointed_captured)
  let model = @build.Model::open(@utf8.encode(text))
  assert_false(model.parts_known())
  assert_true(
    model.bodies().any(b => b.name == "Body4" && b.not_final is Some(_)),
  )
}

///|
test "a left out joint holds nothing in a captured position" {
  let text = jointed_captured.replace(
    old="\"kind\":\"revolute\"",
    new="\"suppressed\":true,\"kind\":\"revolute\"",
  )
  assert_true(text != jointed_captured)
  let model = @build.Model::open(@utf8.encode(text))
  assert_true(model.parts_known())
  assert_true(model.bodies().all(b => b.not_final is None))
}

///|
/// A subassembly linked twice, flexible in both places: its arm slides on its stand by a joint in
/// each. `steps` capture positions; `more` joints, what the first `joint` is at and `poses` can be
/// put in.
fn flexible(
  steps : String,
  more~ : String = "",
  joint~ : String = "\"values\":[0]},{\"id\":101",
  poses~ : String = "",
) -> @build.Model raise @design.DesignError {
  let text =
    #|{"format":"solidcraft/98","name":"fx","units":"mm","next_id":300,"params":[{"name":"a","expr":"10 mm","unit":"mm"},{"name":"k","expr":"6 mm","unit":"mm"}],"features":[{"id":1,"name":"Box1","type":"box","component":2,"corner":[0,0,0],"length":"10","width":"10","height":"a","operation":"new_body","body_names":["Body1"]},{"id":2,"name":"Box2","type":"box","component":3,"corner":[0,0,0],"length":"10","width":"10","height":"a","operation":"new_body","body_names":["Body2"]}],"components":[{"id":1,"name":"Unit","parent":0},{"id":2,"name":"Stand","parent":1},{"id":3,"name":"Arm","parent":1}],"occurrences":[{"id":10,"component":1,"parent":0,"name":"C1:10","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[100,0,0,1]]},{"id":11,"component":1,"parent":0,"name":"C1:11","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[200,0,0,1]]},{"id":20,"component":2,"parent":1,"name":"C2:20","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]]},{"id":21,"component":3,"parent":1,"name":"C3:21","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[20,0,0,1]]}],"links":{"1":{"path":"unit.solidcraft","feature":90,"tree":{"components":{"1":2,"2":3},"occurrences":{"1":20,"2":21},"fixed":[20],"flexible":{"10":{"1":100},"11":{"1":101}}}}},"assembly":{"joints":[{"id":100,"name":"Slide","kind":"slider","a":{"occurrence":10,"inside":[20],"snap":{"type":"frame","origin":[20,0,0],"z":[0,0,1],"x":[1,0,0]}},"b":{"occurrence":10,"inside":[21],"snap":{"type":"frame","origin":[0,0,0],"z":[0,0,1],"x":[1,0,0]}},"flip":true,"values":[0]},{"id":101,"name":"Slide","kind":"slider","a":{"occurrence":11,"inside":[20],"snap":{"type":"frame","origin":[20,0,0],"z":[0,0,1],"x":[1,0,0]}},"b":{"occurrence":11,"inside":[21],"snap":{"type":"frame","origin":[0,0,0],"z":[0,0,1],"x":[1,0,0]}},"flip":true,"values":[0]}]}}
  @build.Model::open(
    @utf8.encode(
      text
      .replace(
        old="\"body_names\":[\"Body2\"]}]",
        new="\"body_names\":[\"Body2\"]},\{steps}]",
      )
      .replace(
        old="\"joints\":[{\"id\":100",
        new="\{poses}\"joints\":[\{more}{\"id\":100",
      )
      .replace(old="\"values\":[0]},{\"id\":101", new=joint),
    ),
  )
}

///|
/// The place of each body, by the occurrences it is in, and whether something is said of it.
fn places(model : @build.Model) -> String {
  model
  .bodies()
  .map(b => {
    let at = b.place.columns[3]
    "\{b.key} \{at[0]},\{at[1]},\{at[2]}\{b.not_final.map(_ => " noted").unwrap_or("")}"
  })
  .join("\n")
}

///|
let slid : String =
  #|{"id":200,"name":"Slid","type":"capture_position","joints":[{"joint":100,"values":[4]}]}

///|
test "a captured joint moves the part in its flexible place only" {
  let model = flexible(slid)
  assert_true(model.parts_known())
  inspect(
    places(model),
    content=(
      #|Body1 100,0,0
      #|Body1@11/20 200,0,0
      #|Body2 120,0,4
      #|Body2@11/21 220,0,0
    ),
  )
  // What the file keeps is what is shown.
  inspect(
    places(@build.Model::open(model.design.save())),
    content=(
      #|Body1 100,0,0
      #|Body1@11/20 200,0,0
      #|Body2 120,0,4
      #|Body2@11/21 220,0,0
    ),
  )
}

///|
test "a flexible part is back when the step that moved it is" {
  let model = flexible(slid)
  model.set_marker(2)
  inspect(
    places(model),
    content=(
      #|Body1 100,0,0
      #|Body1@11/20 200,0,0
      #|Body2 120,0,0
      #|Body2@11/21 220,0,0
    ),
  )
  model.set_marker(3)
  inspect(
    places(model),
    content=(
      #|Body1 100,0,0
      #|Body1@11/20 200,0,0
      #|Body2 120,0,4
      #|Body2@11/21 220,0,0
    ),
  )
  let model = flexible(
    slid.replace(old="\"name\"", new="\"suppressed\":true,\"name\""),
  )
  inspect(
    places(model),
    content=(
      #|Body1 100,0,0
      #|Body1@11/20 200,0,0
      #|Body2 120,0,0
      #|Body2@11/21 220,0,0
    ),
  )
}

///|
test "a captured move of an inner part leaves flexible places alone" {
  let model = flexible(
    "{\"id\":200,\"name\":\"Up\",\"type\":\"capture_position\",\"moves\":[{\"occurrence\":21,\"translate\":[\"0\",\"0\",\"4\"]}]}",
  )
  inspect(
    places(model),
    content=(
      #|Body1 100,0,0
      #|Body1@11/20 200,0,0
      #|Body2 120,0,0
      #|Body2@11/21 220,0,0
    ),
  )
}

///|
/// Another slide between the same parts.
let second_slide : String =
  #|{"id":102,"name":"Second","kind":"slider","a":{"occurrence":10,"inside":[20],"snap":{"type":"frame","origin":[20,0,0],"z":[0,0,1],"x":[1,0,0]}},"b":{"occurrence":10,"inside":[21],"snap":{"type":"frame","origin":[0,0,0],"z":[0,0,1],"x":[1,0,0]}},"flip":true,"values":[0]},

///|
test "a loop that can't keep its values is not guessed" {
  // Two slides between the same parts can't be at 4 and at 9.
  let model = flexible(
    slid +
    ",{\"id\":201,\"name\":\"Slid2\",\"type\":\"capture_position\",\"joints\":[{\"joint\":102,\"values\":[9]}]}",
    more=second_slide,
  )
  assert_false(model.parts_known())
  assert_true(model.bodies().all(b => b.not_final is Some(_)))
}

///|
test "a joint moved after its capture is shown where the file has it, with a note" {
  // The joint was captured at 4 and is at 9, where the file has the part.
  let model = flexible(
    slid,
    joint="\"values\":[9],\"captured\":[4],\"base_values\":[0]},{\"id\":101",
    poses="\"poses\":[{\"occurrence\":10,\"inner\":21,\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[20,0,9,1]]}],",
  )
  assert_false(model.parts_known())
  inspect(
    places(model),
    content=(
      #|Body1 100,0,0 noted
      #|Body1@11/20 200,0,0 noted
      #|Body2 120,0,9 noted
      #|Body2@11/21 220,0,0 noted
    ),
  )
}
