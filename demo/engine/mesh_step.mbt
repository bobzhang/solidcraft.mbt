// An STL file written as a STEP file (`file.stl_to_step`), without opening it as a design.

///|
/// The first `length` bytes of the memory are the file, called `name`; `unit` is one of
/// `@trimesh.units`, `tolerance` in millimetres, `mend` closes small gaps first. Answers
/// `{step, name, said, faces}`; an answer that isn't JSON says why there is none.
#export_name("mesh_step")
pub fn mesh_step(
  length : Int32,
  unit : Double,
  tolerance : Double,
  mend : Bool,
  name : String,
) -> String {
  try {
    guard @trimesh.units.iter().find_first(u => u.1 == unit) is Some((unit, _)) else {
      return "The file's unit isn't one of those there are."
    }
    let made = @meshstep.stl_to_step(
      received(length),
      name,
      tolerance~,
      unit~,
      repair=mend,
    )
    Json::object({
      "step": Json::string(made.step),
      "name": Json::string(made.name),
      "said": Json::string(made.said),
      "faces": whole(made.faces),
    }).stringify()
  } catch {
    @meshstep.Refused(why) => sentence(why)
  }
}
