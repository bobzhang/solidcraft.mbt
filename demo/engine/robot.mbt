// The design as a robot for simulators: see `@robot.robot_of`.

///|
/// The design as a model for a simulator, its parts as links and its joints as the robot's:
/// `{"kind": "urdf" | "mjcf" | "sdf", "name"?, "chord"?: how far the meshes may stand off curved
/// faces in mm, "mimic"?: URDF keeps the motion links, "mesh_prefix"?, "effort"?, "velocity"?: what URDF
/// has for joints without their own, "fixed"?: SDF scenery that never moves}`. A ZIP archive with the
/// model and its STL meshes is put in the memory and its length is `exported`; the answer is
/// `{"file": its name, "holds": the names in it, "links", "joints", "notes"}`, or `{"error"}`.
#export_name("robot_file")
pub fn robot_file(text : String) -> String {
  exported_size.val = 0
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    guard @json.parse(text) is Object(asked) else {
      raise Unfit("The page asked for nothing.")
    }
    let number = (key : String) => {
      match asked.get(key) {
        None | Some(Null) => None
        Some(Number(x, ..)) => Some(x)
        _ => raise Unfit("`\{key}` must be a number")
      }
    }
    let words = (key : String, usual : String) => {
      match asked.get(key) {
        None | Some(Null) => usual
        Some(String(x)) => x
        _ => raise Unfit("`\{key}` must be text")
      }
    }
    let given = words("name", "")
    let name = if given.trim().is_empty() { "robot" } else { given }
    let stem = @robot.file_stem(name)
    let look = (b : @build.Shown) => {
      let (color, opacity) = shown_look(s, b)
      let (r, g, b) = color.unwrap_or(plain)
      let part = (x : Int32) => x.to_double() / 255.0
      Some((part(r), part(g), part(b), opacity))
    }
    let robot = @robot.robot_of(s.model, stem, chord?=number("chord"), look~)
    let kind = words("kind", "")
    let beside = (file : String, made : (String, Array[String])) => {
      ([..robot.meshes, (file, @utf8.encode(made.0))], made.1)
    }
    let (files, notes) = match kind {
      "urdf" =>
        beside(
          "\{stem}.urdf",
          robot.urdf(
            name,
            prefix=words("mesh_prefix", ""),
            effort?=number("effort"),
            velocity?=number("velocity"),
            mimic=asked.get("mimic") is Some(True),
          ),
        )
      "mjcf" => beside("\{stem}.xml", robot.mjcf(name))
      "sdf" => {
        // Gazebo finds a model by the folder it is in.
        let (files, notes) = robot.sdf(
          stem,
          fixed=asked.get("fixed") is Some(True),
        )
        (files.map(f => ("\{stem}/\{f.0}", f.1)), notes)
      }
      _ => raise Unfit("`kind` must be `urdf`, `mjcf` or `sdf`")
    }
    put(@zip.write(files.map(f => (f.0, f.1[:]))))
    {
      "file": Json::string("\{stem}-\{kind}.zip"),
      "holds": Json::array(files.map(f => Json::string(f.0))),
      "links": whole(robot.links.length()),
      "joints": whole(robot.joints.filter(j => !(j.step is Fixed)).length()),
      "notes": Json::array(notes.map(Json::string)),
    }
  } catch {
    e => { "error": Json::string(reason(e)) }
  }
  answer.stringify()
}
