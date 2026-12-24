// Moving a part by a point of it, the joints on its chain following.

///|
/// Brings a point of a part as near as it goes to a target (`joint.reach`). With `carry` it is a
/// frame of a drag.
pub fn Model::reach_point(
  self : Model,
  target : @joints.Target,
  carry? : @joints.Carry,
) -> @joints.Reached raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let made = setting.reach(assembly, target, carry?)
    (made, made.placed, true, [])
  })
}
