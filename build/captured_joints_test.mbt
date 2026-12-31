// Joints in a design whose parts were dragged freely: a captured position keeps their move.

///|
/// Four blocks, the first grounded and the last dragged after it was made.
let dragged : String =
  #|{"format":"solidcraft/99","name":"Dragged","units":"mm","params":[],"features":[{"id":3,"name":"Box1","body_names":["Body1"],"component":1,"type":"box","corner":[-22,27,19],"length":"17","width":"20","height":"19","operation":"new_body"},{"id":6,"name":"Box2","body_names":["Body2"],"component":4,"type":"box","corner":[1,-18,14],"length":"25","width":"13","height":"9","operation":"new_body"},{"id":9,"name":"Box3","body_names":["Body3"],"component":7,"type":"box","corner":[-16,0,12],"length":"26","width":"20","height":"28","operation":"new_body"},{"id":12,"name":"Box4","body_names":["Body4"],"component":10,"type":"box","corner":[-17,20,6],"length":"16","width":"8","height":"17","operation":"new_body"},{"id":13,"name":"CapturePosition1","type":"capture_position","moves":[{"occurrence":11,"translate":["-47.5 mm","59.7 mm","-20 mm"]}]}],"next_id":14,"components":[{"id":1,"name":"P0","parent":0},{"id":4,"name":"P1","parent":0},{"id":7,"name":"P2","parent":0},{"id":10,"name":"P3","parent":0}],"occurrences":[{"id":2,"component":1,"parent":0,"name":"P0:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":true},{"id":5,"component":4,"parent":0,"name":"P1:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":8,"component":7,"parent":0,"name":"P2:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false},{"id":11,"component":10,"parent":0,"name":"P3:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[-47.5,59.7,-20,1]],"base_transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":false}]}

///|
/// Where the parts stand in the file, and, for the dragged one, before it was dragged.
fn dragged_places(model : @build.Model) -> Array[Array[Array[Double]]] raise {
  let columns = (at : Json?) => {
    guard at is Some(Array(columns)) else { fail("no place") }
    columns.map(c => {
      guard c is Array(c) else { fail("no column") }
      c.map(v => if v is Number(v, ..) { v } else { @double.not_a_number })
    })
  }
  guard @json.parse(@utf8.decode(model.save()))
    is Object({ "occurrences": Array(list), .. }) else {
    fail("no parts")
  }
  let out = []
  for o in list {
    guard o is Object(o) else { fail("no part") }
    out.push(columns(o.get("transform")))
    if o.get("base_transform") is Some(base) {
      out.push(columns(Some(base)))
    }
  }
  out
}

///|
/// The design stands so, and so again when it is opened, or as `opened` has it.
fn dragged_stands(
  model : @build.Model,
  wanted : Array[Array[Array[Double]]],
  by~ : Double = 1.0e-9,
  opened? : Array[Array[Array[Double]]],
) -> Unit raise {
  let both = [
    (model, wanted),
    (@build.Model::open(model.save()), opened.unwrap_or(wanted)),
  ]
  for one in both {
    let (model, wanted) = one
    assert_true(model.parts_known())
    let found = dragged_places(model)
    assert_eq(found.length(), wanted.length())
    for i, m in wanted {
      for c in 0..<4 {
        for r in 0..<4 {
          if (found[i][c][r] - m[c][r]).abs() > by {
            fail("place \{i}: \{found[i][c][r]} is not \{m[c][r]}")
          }
        }
      }
    }
  }
}

///|
/// A joint picked at a point of each part, with the way its axis goes.
fn at_points(
  model : @build.Model,
  kind : @joints.Kind,
  a : (UInt64, @values.Vec3, @values.Vec3),
  b : (UInt64, @values.Vec3, @values.Vec3),
  flip~ : Bool = false,
) -> UInt64 raise {
  let side = (s : (UInt64, @values.Vec3, @values.Vec3)) => {
    model.joint_side(Elsewhere(s.0, AtPoint(point=s.1, z=Some(s.2), x=None)))
  }
  model.create_joint({ ..@joints.NewJoint::new(kind, side(a), side(b)), flip, }).joint
}

///|
test "joints made, changed and driven after a free drag put the parts where SolidCraft does" {
  let still : Array[Array[Double]] = [
    [1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
    [0, 0, 0, 1],
  ]
  let up = (x : Double, y : Double, z : Double) => {
    [still[0], still[1], still[2], [x, y, z, 1.0]]
  }
  let model = @build.Model::open(@utf8.encode(dragged))
  let ball = model.create_joint_as_built(Ball, 5, 11, name="J0").joint
  dragged_stands(model, [still, still, still, up(-47.5, 59.7, -20), still])
  // The part moves, and so does the place it was dragged from.
  model.edit_joint(ball, { ..@joints.Change::none(), offset: Some("2"), })
  |> ignore
  dragged_stands(model, [still, still, still, up(-47.5, 59.7, -18), up(0, 0, 2)])
  at_points(
    model,
    Revolute,
    (11, @values.vec3(-1, 28, 23), @values.vec3_z),
    (2, @values.vec3(-5, 47, 38), @values.vec3_x),
  )
  |> ignore
  let turned = (x : Double, y : Double, z : Double) => {
    [[0.0, -1, 0, 0], [0.0, 0, 1, 0], [-1.0, 0, 0, 0], [x, y, z, 1.0]]
  }
  let last = [turned(36, 93.5, 69.7), turned(83.5, 33.8, 89.7)]
  dragged_stands(model, [still, turned(18, 46, 10), still, ..last])
  let before = model.save()
  // A drive moves the part alone.
  model.drive_joint(ball, Values(["-0.999"])) |> ignore
  let driven : Array[Array[Double]] = [
    [0, -0.9998479996060604, 0.017434955800327293, 0],
    [0, 0.017434955800327293, 0.9998479996060604, 0],
    [-1, 0, 0, 0],
    [18, 44.966353157432586, 10.837234824033729, 1],
  ]
  dragged_stands(model, [still, driven, still, ..last])
  at_points(
    model,
    Cylindrical,
    (8, @values.vec3(-16, 0, 40), @values.vec3_y),
    (11, @values.vec3(-1, 20, 23), @values.vec3_y),
    flip=true,
  )
  |> ignore
  dragged_stands(
    model,
    [
      still,
      driven,
      [[0, 0, 1, 0], [0, 1, 0, 0], [-1, 0, 0, 0], [39, 20, 39, 1]],
      ..last,
    ],
  )
  assert_true(model.save() != before)
}

///|
test "a part is dragged along its joint after a free drag" {
  let model = @build.Model::open(@utf8.encode(dragged))
  let y = @values.vec3_y
  at_points(
    model,
    Slider,
    (2, @values.vec3(-5, 47, 38), y),
    (11, @values.vec3(-1, 28, 23), y),
    flip=true,
  )
  |> ignore
  let start = dragged_places(model)
  let from = @values.vec3(
    start[3][3][0] - 1.0,
    start[3][3][1] + 28.0,
    start[3][3][2] + 23.0,
  )
  let hold = model.take_hold(11, from)
  let kept = model.design.copy()
  model.drag_frame(hold, from + y.scale(6.0)) |> ignore
  model.design.restore(kept)
  model.update()
  let end = model.let_go(hold)
  assert_true(end.moved)
  let wanted = start.copy()
  wanted[3] = [
    start[3][0],
    start[3][1],
    start[3][2],
    [start[3][3][0], start[3][3][1] + 6.0, start[3][3][2], 1.0],
  ]
  dragged_stands(model, wanted, by=1.0e-7, opened=start)
}

///|
test "a captured part goes back from where a joint was driven when the design is opened" {
  let model = @build.Model::open(@utf8.encode(dragged))
  let y = @values.vec3_y
  let slider = at_points(
    model,
    Slider,
    (2, @values.vec3(-5, 47, 38), y),
    (11, @values.vec3(-1, 28, 23), y),
    flip=true,
  )
  let start = dragged_places(model)
  debug_inspect(model.uncaptured_joints(), content="[]")
  model.drive_joint(slider, Values(["6"])) |> ignore
  assert_eq(model.uncaptured_joints(), [slider])
  let driven = start.copy()
  driven[3] = [
    start[3][0],
    start[3][1],
    start[3][2],
    [start[3][3][0], start[3][3][1] + 6.0, start[3][3][2], 1.0],
  ]
  dragged_stands(model, driven, opened=start)
  // The joint keeps its value, and the next change of joints puts the part there for good.
  let opened = @build.Model::open(model.save())
  assert_eq(opened.uncaptured_joints(), [slider])
  opened.create_joint_as_built(Rigid, 5, 8) |> ignore
  driven[4] = [
    start[4][0],
    start[4][1],
    start[4][2],
    [start[4][3][0], start[4][3][1] + 6.0, start[4][3][2], 1.0],
  ]
  dragged_stands(opened, driven)
  debug_inspect(opened.uncaptured_joints(), content="[]")
}

///|
test "a change after which the captured position would put a part elsewhere is refused" {
  let model = @build.Model::open(@utf8.encode(dragged))
  let refused = (act : () -> Unit raise) => {
    let before = model.save()
    let why = try {
      act()
      "done"
    } catch {
      @joints.NotCovered(why) => why
      e => fail("other words: \{e}")
    }
    assert_eq(model.save(), before)
    why
  }
  let ball = model.create_joint_as_built(Ball, 5, 11).joint
  model.drive_joint(ball, Values(["10"])) |> ignore
  // Nothing in the timeline has the drive, so the part would go back without the joint.
  let elsewhere = "a change of joints after which the captured positions put P3:1 elsewhere: capture its position first"
  inspect(
    refused(() => model.delete_joints([ball]) |> ignore),
    content=elsewhere,
  )
  model.drive_joint(ball, Values(["0"])) |> ignore
  model.delete_joints([ball]) |> ignore
  // Before the captured position, joints aren't changed.
  model.set_marker(4)
  inspect(
    refused(() => model.create_joint_as_built(Ball, 5, 11) |> ignore),
    content="a change of joints where a position is captured later in the timeline",
  )
}

///|
test "a component isn't joined to a captured part inside it" {
  // Box4 inside the third component, dragged there. SolidCraft moves P2 by the drag again each time
  // the design is opened, so there is no place to follow.
  let nested = dragged.replace_all(
    old=(
      #|"component":10,"parent":0
    ),
    new=(
      #|"component":10,"parent":7
    ),
  )
  let model = @build.Model::open(@utf8.encode(nested))
  let before = model.save()
  let said = try {
    model.create_joint_as_built(Cylindrical, 11, 8, name="J0") |> ignore
    ""
  } catch {
    NotCovered(said) => said
    _ => ""
  }
  assert_true(said.contains("SolidCraft moves P2:1 again each time"))
  assert_eq(model.save(), before)
  // With another part it is joined as before.
  model.create_joint_as_built(Cylindrical, 11, 5) |> ignore
  assert_true(model.parts_known())
}

///|
/// The dragged design with Box4 inside the third component, and joints as a file has them.
fn nested_file(joints : String) -> Bytes {
  let text = dragged.replace_all(
    old=(
      #|"component":10,"parent":0
    ),
    new=(
      #|"component":10,"parent":7
    ),
  )
  let end = text.length() - 1
  @utf8.encode("\{text[:end]},\"assembly\":{\"joints\":[\{joints}]}}")
}

///|
test "a file with such a joint opens as it was saved, and deleting or suppressing the joint ends it" {
  let side = (id : Int32, x : Double) => {
    let snap = "{\"type\":\"point\",\"point\":[\{x},0,0],\"z\":[0,0,1]}"
    "{\"occurrence\":\{id},\"snap\":\{snap}}"
  }
  let joint = (id : Int32, name : String, a : String, b : String) => {
    "{\"id\":\{id},\"name\":\"\{name}\",\"kind\":\"ball\",\"a\":\{a},\"b\":\{b},\"values\":[0,0,0],\"limits\":[null,null,null],\"flip\":true,\"offset\":0,\"offset_xy\":[0,0],\"angle\":0}"
  }
  let bytes = nested_file(
    joint(20, "Closing", side(11, 0), side(8, 1)) +
    "," +
    joint(21, "Other", side(5, 0), side(2, 0)),
  )
  for way in 0..<2 {
    let model = @build.Model::open(bytes)
    assert_false(model.parts_known())
    let places = dragged_places(model)
    // Another change doesn't end it.
    let said = try {
      model.edit_joint(21, { ..@joints.Change::none(), offset: Some("2"), })
      |> ignore
      ""
    } catch {
      NotCovered(said) => said
      _ => ""
    }
    assert_true(said.contains("delete or suppress one of these joints first"))
    if way == 0 {
      model.delete_joints([20]) |> ignore
    } else {
      model.edit_joint(20, { ..@joints.Change::none(), suppressed: Some(true), })
      |> ignore
    }
    assert_true(model.parts_known())
    dragged_stands(model, places)
  }
  // With two of them the first leaves the parts where they are, and the second ends it.
  let model = @build.Model::open(
    nested_file(
      joint(20, "Closing", side(11, 0), side(8, 1)) +
      "," +
      joint(21, "Closing2", side(11, 0), side(8, 1)),
    ),
  )
  let places = dragged_places(model)
  model.edit_joint(20, { ..@joints.Change::none(), suppressed: Some(true), })
  |> ignore
  assert_false(model.parts_known())
  assert_eq(dragged_places(model), places)
  model.delete_joints([21]) |> ignore
  dragged_stands(model, places)
}
