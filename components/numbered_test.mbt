///|
/// A sheet in the middle of a box: its face is `F2:face:0`.
fn Files::sheet(self : Files, path : String, length : Int32) -> Unit raise {
  let model = opened(
    "\"features\":[{\"id\":1,\"name\":\"Box1\",\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"\{length}\",\"width\":\"20\",\"height\":\"4\",\"operation\":\"new_body\",\"component\":0,\"body_names\":[\"Slab\"]},{\"id\":2,\"name\":\"Middle\",\"type\":\"surface_midsurface\",\"component\":0,\"body\":\"Slab\",\"faces\":[[5,5,0],[5,5,4]],\"max_thickness\":\"20\",\"body_names\":[\"Mid\"],\"stitch\":false}]",
  )
  self.0[path] = model.save()
}

///|
test "faces of a linked part that have only numbers for names are told" {
  let files = Files(Map([]))
  files.sheet("sheet.sc", 30)
  files.part("plate.sc", (40, 20, 5), "Plate", "PL-1")
  let model = empty()
  let part = files.insert(model, "sheet.sc", at=(0.0, 0.0, 50.0))
  debug_inspect(
    part.said,
    content=(
      #|["faces of Mid have only numbers for names: after Update Links in SolidCraft, check what is joined to them"]
    ),
  )
  let plate = files.insert(model, "plate.sc")
  assert_eq(plate.said, [])
  @components.ground(model, part.occurrence, false)
  let on = (o : UInt64, x : Double, y : Double, z : Double) => {
    model.joint_side(Geometry(o, OnFace(@values.vec3(x, y, z), x=None)))
  }
  let joint = model.create_joint(
    @joints.NewJoint::new(
      Rigid,
      on(plate.occurrence, 20, 10, 5),
      on(part.occurrence, 15, 10, 52),
    ),
  )
  debug_inspect(
    @components.numbered_face_notes(model, joint.joint),
    content=(
      #|["this face of sheet has only a number for a name (F2:face:0): after Update Links in SolidCraft the joint may be on another one. Pick another face if you can."]
    ),
  )
  assert_eq(@components.numbered_face_notes(model, 999), [])
  files.sheet("sheet.sc", 36)
  let now = @components.update_link(
    model,
    part.component,
    files.read("sheet.sc"),
  )
  debug_inspect(
    now.said,
    content=(
      #|[
      #|  "the linked geometry changed; check this component's joints, even when the solver reports no error",
      #|  "joint Rigid Joint1 is on a face of sheet that has only a number for a name (F2:face:0): check it, that number may be another face's now",
      #|]
    ),
  )
}
