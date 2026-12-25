// Named joint origins of the design.

///|
/// The named joint origins, in their order.
pub fn Model::joint_origins(
  self : Model,
) -> Array[@joints.NamedOrigin] raise @joints.JointError {
  self.joints().origins()
}

///|
/// Keeps a side under a name (`joint.origin`), and gives the name it has.
pub fn Model::name_joint_origin(
  self : Model,
  origin : @joints.Origin,
  name? : String,
  export_frame~ : Bool = false,
) -> String raise @joints.JointError {
  self.change_origins(assembly => {
    assembly.name_origin(origin, name?, export_frame~)
  })
}

///|
/// Whether robot exports write a named origin as a frame of its own (`joint.origin_frame`).
pub fn Model::frame_joint_origin(
  self : Model,
  name : String,
  frame : Bool,
) -> Unit raise @joints.JointError {
  self.change_origins(assembly => (assembly.frame_origin(name, frame), ()))
}

///|
/// Deletes named origins. Joints made from them stay as they are.
pub fn Model::delete_joint_origins(
  self : Model,
  names : Array[String],
) -> Unit raise @joints.JointError {
  self.change_origins(assembly => (assembly.forget_origins(names), ()))
}

///|
fn[T] Model::change_origins(
  self : Model,
  act : (@joints.Assembly) -> (@joints.Assembly, T) raise @joints.JointError,
) -> T raise @joints.JointError {
  self.change_joints((setting, assembly, _) => {
    let (assembly, out) = act(assembly)
    (out, setting.resolve(assembly), true, [])
  })
}
