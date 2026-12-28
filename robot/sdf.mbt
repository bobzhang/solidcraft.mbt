// A robot as a Gazebo model (SDFormat 1.9), ported from `sdf_robot` of crates/io/src/sdf.rs. Every
// link is written where the design has it, and that is every joint's zero: its limits are those of
// the design less the value it has now.

///|
fn Note::in_sdf(self : Note) -> String {
  match self {
    Text(text) => text
    Loop(joint, _, _, _, _) =>
      "joint `\{joint}` closes a loop: skipped (the model's joints are a tree)"
    Relation(joint, kind) =>
      "joint `\{joint}` is a \{kind.name()} relation, which SDF has no joint for: written fixed as it is"
    Unlimited(joint) =>
      "joint `\{joint}` slides without a limit: written without one"
    JointedCopy(link) =>
      "`\{link}` is a copy of a jointed occurrence: fixed where it is (the model moves only the first placement)"
  }
}

///|
/// A name that SDFormat keeps for itself: the world, and those like `__model__`.
fn is_reserved(name : String) -> Bool {
  name == "world" ||
  (name.length() >= 4 && name.has_prefix("__") && name.has_suffix("__"))
}

///|
/// What links and joints are called in a model, where no two of either kind may be alike.
priv struct ModelNames {
  links : Array[String]
  joints : Array[String]
  taken : Set[String]
}

///|
fn model_names(
  links : Array[String],
  joints : Array[String],
  warn : (String) -> Unit,
) -> ModelNames {
  let taken = Set::from_iter([..links, ..joints].iter())
  let write = (kind : String, name : String) => {
    if !is_reserved(name) {
      return name
    }
    let mut renamed = "\{name.trim(chars="_")}_\{kind}"
    while !taken.insert_and_check(renamed) {
      renamed += "_"
    }
    warn(
      "\{kind} `\{name}` is written as `\{renamed}`: SDFormat reserves that name",
    )
    renamed
  }
  {
    links: links.map(n => write("link", n)),
    joints: joints.map(n => write("joint", n)),
    taken,
  }
}

///|
/// The files of a Gazebo model: `model.sdf`, `model.config` and the meshes in `meshes/`, and what
/// isn't as in the design, in sentences. `fixed`: scenery that never moves, without weights.
pub fn Robot::sdf(
  self : Robot,
  name : String,
  fixed~ : Bool = false,
  description~ : String = "",
) -> (Array[(String, Bytes)], Array[String]) raise Refused {
  let name = name.trim().to_owned()
  if name == "" ||
    name.length() > 255 ||
    name
    .iter()
    .any(c => c < ' ' || c is ('/' | '\\' | ':' | '\u{7F}'..<='\u{9F}')) {
    raise Refused("model name `\{name}`: give a name with no `/`, `\\` or `:`")
  }
  let warnings = self.notes.map(n => n.in_sdf())
  if !self.assembly.links.is_empty() {
    warnings.push(
      "SDFormat 1.9 has no motion link element: the followers are left free",
    )
  }
  let names = model_names(
    self.links.map(l => l.name),
    self.joints.map(j => j.name),
    text => warnings.push(text),
  )
  let frames = self.frames(j => j.now)
  let pose = (m : Mat) => {
    let (at, turns) = place_of(m)
    "<pose>\{triple(at)} \{triple(turns)}</pose>"
  }
  let mesh = (file : String) => {
    "<mesh><uri>meshes/\{escaped(file)}</uri></mesh>"
  }
  let out = StringBuilder()
  let line = (text : String) => {
    out.write_string(text)
    out.write_char('\n')
  }
  line("<?xml version=\"1.0\"?>")
  line("<!-- Units: m, kg, rad -->")
  line("<sdf version=\"1.9\">")
  line("  <model name=\"\{escaped(name)}\">")
  line("    <static>\{fixed}</static>")
  for i, l in self.links {
    let own = escaped(names.links[i])
    line("    <link name=\"\{own}\">")
    line("      \{pose(frames[i])}")
    if !fixed {
      // Without this a link would weigh 1 kg.
      let { mass, centre, inertia, } = l.inertial.unwrap_or(token())
      line("      <inertial>")
      line("        <pose>\{triple(centre.scale(1.0e-3))} 0 0 0</pose>")
      line("        <mass>\{num(mass)}</mass>")
      line("        <inertia>")
      for
        cell in [
          ("ixx", 0, 0),
          ("ixy", 0, 1),
          ("ixz", 0, 2),
          ("iyy", 1, 1),
          ("iyz", 1, 2),
          ("izz", 2, 2),
        ] {
        line("          <\{cell.0}>\{num(inertia[cell.1][cell.2])}</\{cell.0}>")
      }
      line("        </inertia>")
      line("      </inertial>")
    }
    if l.visual is Some(file) {
      line("      <visual name=\"\{own}_visual\">")
      line("        \{pose(l.mesh_at)}")
      line("        <geometry>\{mesh(file)}</geometry>")
      if l.color is Some((r, g, b, a)) {
        let color = "\{num(r)} \{num(g)} \{num(b)} 1"
        line("        <material>")
        line("          <ambient>\{color}</ambient>")
        line("          <diffuse>\{color}</diffuse>")
        line("          <specular>0 0 0 1</specular>")
        line("        </material>")
        if a < 1.0 {
          line("        <transparency>\{num(1.0 - a)}</transparency>")
        }
      }
      line("      </visual>")
    }
    for k, shape in l.collision {
      let (at, geometry) = match shape {
        AsMesh(file, at) => (at, mesh(file))
        AsBox(at, size) =>
          (at, "<box><size>\{triple(size.scale(1.0e-3))}</size></box>")
        AsCylinder(at, radius, length) =>
          (
            at,
            "<cylinder><radius>\{num(radius * 1.0e-3)}</radius><length>\{num(length * 1.0e-3)}</length></cylinder>",
          )
        AsSphere(at, radius) =>
          (at, "<sphere><radius>\{num(radius * 1.0e-3)}</radius></sphere>")
      }
      line("      <collision name=\"\{own}_collision_\{k + 1}\">")
      line("        \{pose(at)}")
      line("        <geometry>\{geometry}</geometry>")
      line("      </collision>")
    }
    line("    </link>")
  }
  // What is grounded would fall if the base weren't held to the world. A design with nothing
  // grounded, such as a drone, stays free.
  if !fixed && self.grounded {
    let mut held = "world_to_\{names.links[0]}"
    while names.taken.contains(held) {
      held += "_"
    }
    line("    <joint name=\"\{escaped(held)}\" type=\"fixed\">")
    line("      <parent>world</parent>")
    line("      <child>\{escaped(names.links[0])}</child>")
    line("    </joint>")
  }
  for k, j in self.joints {
    // A turn without a limit isn't `continuous`, which Gazebo's physics takes for a fixed joint.
    let kind = match j.step {
      Fixed => "fixed"
      Revolute => "revolute"
      Prismatic => "prismatic"
    }
    line("    <joint name=\"\{escaped(names.joints[k])}\" type=\"\{kind}\">")
    line("      <parent>\{escaped(names.links[j.parent])}</parent>")
    line("      <child>\{escaped(names.links[j.child])}</child>")
    if !(j.step is Fixed) {
      let list = (element : String, rows : Array[(String, Double?)]) => {
        let given = rows.filter(row => row.1 is Some(_))
        if !given.is_empty() {
          line("        <\{element}>")
          for row in given {
            line("          <\{row.0}>\{num(row.1.unwrap_or(0.0))}</\{row.0}>")
          }
          line("        </\{element}>")
        }
      }
      line("      <axis>")
      line("        <xyz>\{triple(j.axis)}</xyz>")
      let unit = j.step.unit()
      list("limit", [
        ("lower", j.limit.map(l => (l.0 - j.now) * unit)),
        ("upper", j.limit.map(l => (l.1 - j.now) * unit)),
        ("effort", j.dynamics.effort),
        ("velocity", j.dynamics.velocity),
      ])
      list("dynamics", [
        ("damping", j.dynamics.damping),
        ("friction", j.dynamics.friction),
      ])
      line("      </axis>")
    }
    line("    </joint>")
  }
  line("  </model>")
  line("</sdf>")
  let config = [
    "<?xml version=\"1.0\"?>",
    "<model>",
    "  <name>\{escaped(name)}</name>",
    "  <version>1.0</version>",
    "  <sdf version=\"1.9\">model.sdf</sdf>",
    "  <description>\{escaped(plain(description))}</description>",
    "</model>",
    "",
  ]
  let files = self.meshes.map(m => ("meshes/\{m.0}", m.1))
  files.push(("model.config", @utf8.encode(config.join("\n"))))
  files.push(("model.sdf", @utf8.encode(out.to_string())))
  (files, warnings)
}

///|
/// Text without what XML can't hold.
fn plain(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    out.write_char(
      if c < ' ' || c is ('\u{7F}'..<='\u{9F}' | '\u{FFFE}' | '\u{FFFF}') {
        ' '
      } else {
        c
      },
    )
  }
  out.to_string()
}
