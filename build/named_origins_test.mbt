///|
/// Two boxes side by side, each in a part.
fn two_parts() -> @build.Model raise {
  let block = (id : Int32) => {
    "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"component\":\{id + 10},\"corner\":[0,0,0],\"length\":\"10\",\"width\":\"10\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Body\{id}\"]}"
  }
  @build.Model::open(
    @utf8.encode(
      "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":50,\"params\":[],\"features\":[\{block(1)},\{block(2)}],\"components\":[{\"id\":11,\"name\":\"A\",\"parent\":0},{\"id\":12,\"name\":\"B\",\"parent\":0}],\"occurrences\":[{\"id\":21,\"component\":11,\"parent\":0,\"name\":\"A:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],\"grounded\":true},{\"id\":22,\"component\":12,\"parent\":0,\"name\":\"B:1\",\"transform\":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[40,0,0,1]]}]}",
    ),
  )
}

///|
test "a named origin is kept, used by a joint and deleted" {
  let model = two_parts()
  let top = (o : UInt64, x : Double) => {
    model.joint_side(Geometry(o, OnFace(@values.vec3(x, 5, 10), x=None)))
  }
  let names = () => model.joint_origins().map(o => (o.name, o.export_frame))
  assert_eq(model.name_joint_origin(top(21, 5)), "Joint Origin1")
  assert_eq(
    model.name_joint_origin(top(22, 45), name=" Tool ", export_frame=true),
    "Tool",
  )
  assert_eq(names(), [("Joint Origin1", false), ("Tool", true)])
  let words = try {
    model.name_joint_origin(top(21, 5), name="Tool") |> ignore
    ""
  } catch {
    @joints.JointError::Invalid(why) => why
    _ => "?"
  }
  assert_eq(words, "there is already a joint origin `Tool`")
  model.frame_joint_origin("Tool", false)
  model.frame_joint_origin("Joint Origin1", true)
  assert_eq(names(), [("Joint Origin1", true), ("Tool", false)])
  // A joint takes the sides, and keeps them without the names.
  let assembly = model.joints()
  let made = model.create_joint(
    @joints.NewJoint::new(
      Rigid,
      assembly.named_origin("Joint Origin1"),
      assembly.named_origin("Tool"),
    ),
  )
  ignore(made)
  let again = @build.Model::open(model.save())
  assert_eq(again.joint_origins().map(o => o.name), ["Joint Origin1", "Tool"])
  again.delete_joint_origins(["Tool", "Joint Origin1"])
  assert_true(again.joint_origins().is_empty())
  assert_eq(again.joints().joints.length(), 1)
  assert_eq(
    again.joints().joints[0].a.to_json(),
    model.joints().joints[0].a.to_json(),
  )
  let words = try {
    again.delete_joint_origins(["Tool"])
    ""
  } catch {
    @joints.JointError::Invalid(why) => why
    _ => "?"
  }
  assert_eq(words, "no joint origin `Tool`")
}
