// A robot as MJCF, MuJoCo's own format, ported from crates/io/src/mjcf.rs. Unlike URDF it has several
// joints in one body, a ball joint, joints without a limit, and constraints that keep a joint that
// closes a loop. Every body is written where the design has it, and `ref` of each hinge and slide is
// its value there, so that MuJoCo starts with the design as it is.

///|
/// How far apart on its axis the two points are that hold a hinge closing a loop (mm).
const HINGE_SPAN : Double = 10.0

///|
/// The constant of a coupling below this (m or rad) is rounding.
const COUPLING_NOISE : Double = 1.0e-12

///|
/// The parts of the file as they come.
priv struct Mjcf {
  robot : Robot
  /// Where every link is in the world now.
  frames : Array[Mat]
  /// The joints below each link.
  below : Map[Int32, Array[Int32]]
  mimics : Array[Mimic?]
  /// The body of each link.
  bodies : Array[String]
  constraint_names : Names
  equality : StringBuilder
  actuators : StringBuilder
  out : StringBuilder
  warnings : Array[String]
}

///|
/// A frame's place in m and its x and y axes.
fn pose_mjcf(m : Mat) -> String {
  let at = m.point(vec3_zero).scale(1.0e-3)
  "pos=\"\{triple(at)}\" xyaxes=\"\{triple(m.axis(0))} \{triple(m.axis(1))}\""
}

///|
/// The name of a mesh is that of its file.
fn mesh_name(file : String) -> String {
  match file.strip_suffix(".stl") {
    Some(name) => name.to_owned()
    None => file
  }
}

///|
/// Neither a part nor a frame: what is between the steps of a joint.
fn Link::is_between(self : Link) -> Bool {
  self.path.is_empty() && self.inertial is Some(_)
}

///|
fn Link::is_frame(self : Link) -> Bool {
  self.path.is_empty() && self.inertial is None
}

///|
fn Mjcf::constraint(
  self : Mjcf,
  element : String,
  name : String,
  attributes : String,
) -> Unit {
  let name = self.constraint_names.take(name)
  self.equality.write_string(
    "    <\{element} name=\"\{escaped(name)}\" \{attributes}/>\n",
  )
}

///|
fn Mjcf::note(self : Mjcf, note : Note) -> Unit {
  let warn = (text : String) => self.warnings.push(text)
  match note {
    Text(text) => warn(text)
    Unlimited(_) => ()
    Relation(joint, kind) =>
      warn(
        "joint `\{joint}` is a \{kind.name()} relation, which MJCF has no joint for: written fixed as it is",
      )
    JointedCopy(link) =>
      warn(
        "`\{link}` is a copy of a jointed occurrence: fixed where it is (the MJCF moves only the first placement)",
      )
    Loop(joint, kind, a, b, frame) => {
      let both = "body1=\"\{escaped(self.bodies[a])}\" body2=\"\{escaped(self.bodies[b])}\""
      let connect = (name : String, z : Double) => {
        let at = frame.point(vec3(0.0, 0.0, z)).scale(1.0e-3)
        self.constraint("connect", name, "\{both} anchor=\"\{triple(at)}\"")
      }
      match kind {
        Rigid => self.constraint("weld", joint, both)
        Ball => connect(joint, 0.0)
        Revolute => {
          connect("\{joint}_1", 0.0)
          connect("\{joint}_2", HINGE_SPAN)
        }
        _ =>
          warn(
            "joint `\{joint}` closes a loop as a \{kind.name()} joint, which an MJCF equality constraint can't hold: left out",
          )
      }
    }
  }
}

///|
/// Motion links, and joints whose limits leave them one value: a constraint holds
/// `y - y₀ = a₀ + a₁ (x - x₀)`, `x₀` and `y₀` being `ref`. MuJoCo makes one with `a₁` below 1 so soft
/// that the joints come apart, so it is written the other way round.
fn Mjcf::couplings(self : Mjcf) -> Unit {
  for k, f in self.robot.joints {
    let y0 = f.now * f.step.unit()
    if !f.ball && f.limit is Some((lo, hi)) && lo == hi {
      let off = num(lo * f.step.unit() - y0)
      self.constraint(
        "joint",
        "\{f.name}_limit",
        "joint1=\"\{escaped(f.name)}\" polycoef=\"\{off} 0 0 0 0\"",
      )
    }
    guard self.mimics[k] is Some(m) else { continue }
    let d = self.robot.joints[m.joint]
    if f.ball || d.ball {
      self.warnings.push(
        "the motion link to `\{f.name}` is left out: an MJCF ball joint has no values to couple",
      )
      continue
    }
    let a0 = m.multiplier * d.now * d.step.unit() + m.offset - y0
    let a0 = if a0.abs() < COUPLING_NOISE { 0.0 } else { a0 }
    let a1 = m.multiplier
    let (y, x, a0, a1) = if a1 != 0.0 && a1.abs() < 1.0 {
      (d, f, -a0 / a1, 1.0 / a1)
    } else {
      (f, d, a0, a1)
    }
    self.constraint(
      "joint",
      f.name,
      "joint1=\"\{escaped(y.name)}\" joint2=\"\{escaped(x.name)}\" polycoef=\"\{num(a0)} \{num(a1)} 0 0 0\"",
    )
  }
}

///|
/// What is below a link: its frames, and bodies with the steps of the joint each is on.
fn Mjcf::hang(self : Mjcf, parent : Int32, pad : String) -> Unit raise Refused {
  // Deeper than this no reader goes either.
  if pad.length() > 1000 {
    raise Refused("the parts are nested too deep for one file")
  }
  let joints = self.robot.joints
  for first in self.below.get(parent).unwrap_or([]) {
    let link = self.robot.links[joints[first].child]
    if link.is_frame() {
      self.out.write_string(
        "\{pad}<site name=\"\{escaped(link.name)}\" \{pose_mjcf(joints[first].origin)}/>\n",
      )
      continue
    }
    // The links in between belong to the one at the end.
    let chain = [first]
    let mut child = joints[first].child
    while self.robot.links[child].is_between() &&
          self.below.get(child) is Some([next]) {
      chain.push(next)
      child = joints[next].child
    }
    self.body(parent, chain, child, pad)
  }
}

///|
fn Mjcf::body(
  self : Mjcf,
  parent : Int32,
  chain : Array[Int32],
  child : Int32,
  pad : String,
) -> Unit raise Refused {
  guard self.frames[parent].inverse() is Some(back) else { return }
  let link = self.robot.links[child]
  let line = (text : String) => self.out.write_string("\{pad}\{text}\n")
  line(
    "<body name=\"\{escaped(self.bodies[child])}\" \{pose_mjcf(back.times(self.frames[child]))}>",
  )
  if link.inertial is Some({ mass, centre, inertia: i, }) {
    let six = [i[0][0], i[1][1], i[2][2], i[0][1], i[0][2], i[1][2]]
    line(
      "  <inertial pos=\"\{triple(centre.scale(1.0e-3))}\" mass=\"\{num(mass)}\" fullinertia=\"\{six.map(num).join(" ")}\"/>",
    )
  }
  self.steps(chain, pad)
  self.geoms(link, pad + "  ")
  self.hang(child, pad + "  ")
  line("</body>")
}

///|
/// The damping and friction of a joint.
fn passive(d : Dynamics) -> String {
  let damping = d.damping.map_or("", x => " damping=\"\{num(x)}\"")
  damping + d.friction.map_or("", x => " frictionloss=\"\{num(x)}\"")
}

///|
/// The steps of a joint as joints of one body, seen from it where it is now.
fn Mjcf::steps(self : Mjcf, chain : Array[Int32], pad : String) -> Unit {
  let joints = self.robot.joints
  let moving = chain.filter(k => !(joints[k].step is Fixed))
  guard moving is [.., last] else { return }
  let last = joints[last]
  if last.ball {
    if moving.any(k => joints[k].limit is Some(_)) {
      self.warnings.push(
        "ball joint `\{last.name}`: its limits are not written (an MJCF ball joint limits one cone angle)",
      )
    }
    let own = passive(last.dynamics)
    if moving.any(k => passive(joints[k].dynamics) != own) {
      self.warnings.push(
        "ball joint `\{last.name}`: its damping and friction are those of its last value (an MJCF ball joint has one of each)",
      )
    }
    self.out.write_string(
      "\{pad}  <joint name=\"\{escaped(last.name)}\" type=\"ball\"\{own}/>\n",
    )
    return
  }
  // Each step's own frame from the body: back through that step and those after it.
  let mut tail = Mat::identity()
  let seen = []
  for k in moving.rev() {
    let j = joints[k]
    tail = j.step.motion(j.axis, j.now).times(tail)
    guard tail.inverse() is Some(back) else { return }
    seen.push((k, back))
  }
  for step in seen.rev() {
    let (k, back) = step
    let j = joints[k]
    let unit = j.step.unit()
    let at = back.point(vec3_zero)
    let axis = back.point(j.axis) - at
    let kind = if j.step is Prismatic { "slide" } else { "hinge" }
    // MuJoCo takes no range of one value; `couplings` holds the joint there.
    let range = match j.limit {
      Some((lo, hi)) if lo < hi =>
        " range=\"\{num(lo * unit)} \{num(hi * unit)}\""
      _ => ""
    }
    let name = escaped(j.name)
    self.out.write_string(
      "\{pad}  <joint name=\"\{name}\" type=\"\{kind}\" pos=\"\{triple(at.scale(1.0e-3))}\" axis=\"\{triple(axis)}\" ref=\"\{num(j.now * unit)}\"\{range}\{passive(j.dynamics)}/>\n",
    )
    // A motor would fight the constraint of a joint that follows another or is held.
    let follows = self.mimics[k] is Some(m) && !joints[m.joint].ball
    let held = j.limit is Some((lo, hi)) && lo == hi
    if !follows && !held {
      let most = j.dynamics.effort.map_or("", e => {
        " ctrlrange=\"\{num(-e)} \{num(e)}\""
      })
      self.actuators.write_string(
        "    <motor name=\"\{name}\" joint=\"\{name}\"\{most}/>\n",
      )
    }
  }
}

///|
/// A link's mesh, drawn and colliding as one, or drawn only, with what collides beside it.
fn Mjcf::geoms(self : Mjcf, link : Link, pad : String) -> Unit {
  let geom = (text : String) => self.out.write_string("\{pad}<geom \{text}/>\n")
  let same = match (link.visual, link.collision) {
    (Some(drawn), [AsMesh(file, _)]) => drawn == file
    _ => false
  }
  if link.visual is Some(file) {
    let color = match link.color {
      Some((r, g, b, a)) => " rgba=\"\{num(r)} \{num(g)} \{num(b)} \{num(a)}\""
      None => ""
    }
    let only = if same { "" } else { " contype=\"0\" conaffinity=\"0\"" }
    geom(
      "type=\"mesh\" mesh=\"\{escaped(mesh_name(file))}\" \{pose_mjcf(link.mesh_at)}\{color}\{only}",
    )
  }
  if same {
    return
  }
  for shape in link.collision {
    // Boxes and cylinders by half their sizes.
    let text = match shape {
      AsMesh(file, at) =>
        "type=\"mesh\" mesh=\"\{escaped(mesh_name(file))}\" \{pose_mjcf(at)}"
      AsBox(at, size) =>
        "type=\"box\" size=\"\{triple(size.scale(0.5e-3))}\" \{pose_mjcf(at)}"
      AsCylinder(at, radius, length) =>
        "type=\"cylinder\" size=\"\{num(radius * 1.0e-3)} \{num(length * 0.5e-3)}\" \{pose_mjcf(at)}"
      AsSphere(at, radius) =>
        "type=\"sphere\" size=\"\{num(radius * 1.0e-3)}\" \{pose_mjcf(at)}"
    }
    geom("\{text} group=\"3\"")
  }
}

///|
/// The robot as MJCF, and what isn't as in the design, in sentences.
pub fn Robot::mjcf(
  self : Robot,
  name : String,
) -> (String, Array[String]) raise Refused {
  let warnings = []
  let mimics = self.mimics("MJCF", j => j.limit, text => warnings.push(text))
  // `world` is MuJoCo's own body, which the base is.
  let names = Names::new()
  let world = names.take("world")
  for l in self.links {
    if l.name != world {
      ignore(names.take(l.name))
    }
  }
  let bodies = self.links.mapi((i, l) => {
    if i == 0 {
      world
    } else if l.name == world {
      names.take(l.name)
    } else {
      l.name
    }
  })
  let below : Map[Int32, Array[Int32]] = Map([])
  for k, j in self.joints {
    match below.get(j.parent) {
      Some(list) => list.push(k)
      None => below[j.parent] = [k]
    }
  }
  let made : Mjcf = {
    robot: self,
    frames: self.frames(j => j.now),
    below,
    mimics,
    bodies,
    constraint_names: Names::new(),
    equality: StringBuilder(),
    actuators: StringBuilder(),
    out: StringBuilder(),
    warnings,
  }
  for note in self.notes {
    made.note(note)
  }
  let line = (text : String) => made.out.write_string("\{text}\n")
  line("<?xml version=\"1.0\"?>")
  line("<!-- Units: m, kg, rad -->")
  line("<mujoco model=\"\{clean(name, file=false)}\">")
  line("  <compiler angle=\"radian\" autolimits=\"true\"/>")
  line("  <asset>")
  for m in self.meshes {
    line(
      "    <mesh name=\"\{escaped(mesh_name(m.0))}\" file=\"\{escaped(m.0)}\"/>",
    )
  }
  line("  </asset>")
  line("  <worldbody>")
  made.geoms(self.links[0], "    ")
  made.hang(0, "    ")
  line("  </worldbody>")
  made.couplings()
  for part in [("equality", made.equality), ("actuator", made.actuators)] {
    let inside = part.1.to_string()
    if inside != "" {
      made.out.write_string("  <\{part.0}>\n\{inside}  </\{part.0}>\n")
    }
  }
  line("</mujoco>")
  (made.out.to_string(), warnings)
}
