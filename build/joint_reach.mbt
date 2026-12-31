// Moving a part by a point of it, the joints on its chain following.

///|
/// Brings a point of a part as near as it goes to a target (`joint.reach`). With `carry` it is a
/// frame of a drag.
pub fn Model::reach_point(
  self : Model,
  target : @joints.Target,
  carry? : @joints.Carry,
) -> @joints.Reached raise @joints.JointError {
  self.change_joints(shifts=false, (setting, assembly, _) => {
    let made = setting.reach(assembly, target, carry?)
    (made, made.placed, true, [])
  })
}

///|
/// Takes hold of a part at a point of the world, to drag it; `path` for a copy of it, occurrences
/// from the root down, and `scope` for the joints that move.
pub fn Model::take_hold(
  self : Model,
  occurrence : UInt64,
  at : @values.Vec3,
  path~ : Array[UInt64] = [],
  scope~ : @joints.Scope = Chain,
) -> @joints.Drag raise @joints.JointError {
  let setting = self.joint_setting()
  let component = setting.component_of(occurrence)
  let corners = []
  for body in self.own_bodies() {
    if body.component == component && body.shape.brep is Some(brep) {
      let box = exact_box(brep) catch { _ => continue }
      for x in [box.lo.x, box.hi.x] {
        for y in [box.lo.y, box.hi.y] {
          for z in [box.lo.z, box.hi.z] {
            corners.push(@values.vec3(x, y, z))
          }
        }
      }
    }
  }
  setting.take_hold(self.joints(), occurrence, at, corners~, path~, scope~)
}

///|
/// One frame of a drag: the pointer is at `to`. The model must stand as it did when the drag
/// began.
pub fn Model::drag_frame(
  self : Model,
  drag : @joints.Drag,
  to : @values.Vec3,
) -> @joints.Reached raise @joints.JointError {
  self.change_joints(shifts=false, (setting, assembly, _) => {
    let made = setting.drag_frame(assembly, drag, to)
    (made, made.placed, true, [])
  })
}

///|
/// Ends a drag where its last frame showed the part.
pub fn Model::let_go(
  self : Model,
  drag : @joints.Drag,
) -> @joints.Reached raise @joints.JointError {
  self.change_joints(shifts=false, (setting, assembly, _) => {
    let made = setting.let_go(assembly, drag)
    (made, made.placed, true, [])
  })
}
