// A robot as URDF in m, kg and rad, ported from `write_xml` of crates/io/src/urdf.rs.

///|
/// The effort (N or N·m) and velocity (m/s or rad/s) written for a joint without its own.
const USUAL_EFFORT : Double = 1000.0

///|
const USUAL_VELOCITY : Double = 10.0

///|
/// A frame's place in m and its turns in rad about the fixed axes x, y and z, in that order.
fn place_of(m : Mat) -> (Vec3, Vec3) {
  let (x, y, z) = (m.axis(0), m.axis(1), m.axis(2))
  // By atan2, which keeps the pitch exact near a quarter turn, where asin doesn't.
  let level = @det.hypot(x.x, x.y)
  let pitch = @det.atan2(-x.z, level)
  let (roll, yaw) = if level > 1.0e-12 {
    (@det.atan2(y.z, z.z), @det.atan2(x.y, x.x))
  } else {
    // Straight up or down: the yaw has all of the turn about z.
    (0.0, @det.atan2(-y.x, y.y))
  }
  (m.point(vec3_zero).scale(1.0e-3), vec3(roll, pitch, yaw))
}

///|
/// Text in an attribute.
fn escaped(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\'' => out.write_string("&apos;")
      c => out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// The shortest text of a number; 0 for what is none.
fn num(x : Double) -> String {
  if x == 0.0 || !@values.is_finite(x) {
    "0"
  } else {
    x.to_string()
  }
}

///|
fn triple(v : Vec3) -> String {
  "\{num(v.x)} \{num(v.y)} \{num(v.z)}"
}

///|
fn origin_xml(m : Mat) -> String {
  let (at, turns) = place_of(m)
  "<origin xyz=\"\{triple(at)}\" rpy=\"\{triple(turns)}\"/>"
}

///|
/// How far a slide without a limit is said to go each way (mm): URDF needs a number.
const FAR : Double = 1.0e6

///|
fn urdf_limit(j : RobotJoint) -> (Double, Double)? {
  match (j.limit, j.step) {
    (None, Prismatic) => Some((-FAR, FAR))
    (limit, _) => limit
  }
}

///|
fn Note::in_urdf(self : Note) -> String {
  match self {
    Text(text) => text
    Loop(joint, _, _, _, _) =>
      "joint `\{joint}` closes a loop: skipped (URDF is a tree)"
    Relation(joint, kind) =>
      "joint `\{joint}` is a \{kind.name()} relation, which URDF has no joint for: written fixed as it is"
    Unlimited(joint) =>
      "joint `\{joint}` slides without a limit: written as ±1000 m (URDF needs one)"
    JointedCopy(link) =>
      "`\{link}` is a copy of a jointed occurrence: fixed where it is (the URDF moves only the first placement; copies would need <mimic>)"
  }
}

///|
/// The robot as URDF, and what isn't as in the design, in sentences. `mimic`: motion links are
/// kept. `prefix` goes before the name of each mesh file; `effort` and `velocity`
/// are for the joints without their own, which a warning names when they aren't given.
pub fn Robot::urdf(
  self : Robot,
  name : String,
  prefix~ : String = "",
  effort? : Double,
  velocity? : Double,
  mimic~ : Bool = false,
) -> (String, Array[String]) raise Refused {
  if prefix.length() > 4096 {
    raise Refused("`mesh_prefix` is longer than 4096 characters")
  }
  if prefix
    .iter()
    .any(c => c < ' ' || c is ('\u{7F}'..<='\u{9F}' | '\u{FFFE}' | '\u{FFFF}')) {
    raise Refused("`mesh_prefix` has a character XML cannot hold")
  }
  for one in [("effort", effort), ("velocity", velocity)] {
    if one.1 is Some(x) && !(x > 0.0 && @values.is_finite(x)) {
      raise Refused("`\{one.0}` must be a positive number")
    }
  }
  let warnings = self.notes.map(n => n.in_urdf())
  let mimics = if mimic {
    self.mimics("URDF", urdf_limit, text => warnings.push(text))
  } else {
    []
  }
  let usual = self.joints.filter(j => {
    !(j.step is Fixed) &&
    (
      (j.dynamics.effort is None && effort is None) ||
      (j.dynamics.velocity is None && velocity is None)
    )
  })
  if !usual.is_empty() {
    warnings.push(
      "joint effort and velocity limits are not given for \{usual.map(j => j.name).join(", ")}: written as \{num(USUAL_EFFORT)} and \{num(USUAL_VELOCITY)}",
    )
  }
  let out = StringBuilder()
  let line = (text : String) => {
    out.write_string(text)
    out.write_char('\n')
  }
  let mesh = (file : String) => {
    "<mesh filename=\"\{escaped(prefix)}\{escaped(file)}\"/>"
  }
  line("<?xml version=\"1.0\"?>")
  line("<!-- Units: m, kg, rad -->")
  line("<robot name=\"\{clean(name, file=false)}\">")
  for l in self.links {
    line("  <link name=\"\{escaped(l.name)}\">")
    if l.inertial is Some({ mass, centre, inertia: i, }) {
      line("    <inertial>")
      line(
        "      <origin xyz=\"\{triple(centre.scale(1.0e-3))}\" rpy=\"0 0 0\"/>",
      )
      line("      <mass value=\"\{num(mass)}\"/>")
      line(
        "      <inertia ixx=\"\{num(i[0][0])}\" ixy=\"\{num(i[0][1])}\" ixz=\"\{num(i[0][2])}\" iyy=\"\{num(i[1][1])}\" iyz=\"\{num(i[1][2])}\" izz=\"\{num(i[2][2])}\"/>",
      )
      line("    </inertial>")
    }
    if l.visual is Some(file) {
      line("    <visual>")
      line("      \{origin_xml(l.mesh_at)}")
      line("      <geometry>\{mesh(file)}</geometry>")
      if l.color is Some((r, g, b, a)) {
        line(
          "      <material name=\"\{escaped(l.name)}_color\"><color rgba=\"\{num(r)} \{num(g)} \{num(b)} \{num(a)}\"/></material>",
        )
      }
      line("    </visual>")
    }
    for shape in l.collision {
      let (at, geometry) = match shape {
        AsMesh(file, at) => (at, mesh(file))
        AsBox(at, size) => (at, "<box size=\"\{triple(size.scale(1.0e-3))}\"/>")
        AsCylinder(at, radius, length) =>
          (
            at,
            "<cylinder radius=\"\{num(radius * 1.0e-3)}\" length=\"\{num(length * 1.0e-3)}\"/>",
          )
        AsSphere(at, radius) =>
          (at, "<sphere radius=\"\{num(radius * 1.0e-3)}\"/>")
      }
      line("    <collision>")
      line("      \{origin_xml(at)}")
      line("      <geometry>\{geometry}</geometry>")
      line("    </collision>")
    }
    line("  </link>")
  }
  for k, j in self.joints {
    let limit = urdf_limit(j)
    let kind = match (j.step, limit) {
      (Fixed, _) => "fixed"
      (Revolute, None) => "continuous"
      (Revolute, Some(_)) => "revolute"
      (Prismatic, _) => "prismatic"
    }
    line("  <joint name=\"\{escaped(j.name)}\" type=\"\{kind}\">")
    line("    <parent link=\"\{escaped(self.links[j.parent].name)}\"/>")
    line("    <child link=\"\{escaped(self.links[j.child].name)}\"/>")
    line("    \{origin_xml(j.origin)}")
    if !(j.step is Fixed) {
      line("    <axis xyz=\"\{triple(j.axis)}\"/>")
      let range = match limit {
        Some((lo, hi)) =>
          "lower=\"\{num(lo * j.step.unit())}\" upper=\"\{num(hi * j.step.unit())}\" "
        None => ""
      }
      let d = j.dynamics
      let most = d.effort.unwrap_or(effort.unwrap_or(USUAL_EFFORT))
      let fast = d.velocity.unwrap_or(velocity.unwrap_or(USUAL_VELOCITY))
      line(
        "    <limit \{range}effort=\"\{num(most)}\" velocity=\"\{num(fast)}\"/>",
      )
      if mimics.get(k) is Some(Some(m)) {
        line(
          "    <mimic joint=\"\{escaped(self.joints[m.joint].name)}\" multiplier=\"\{num(m.multiplier)}\" offset=\"\{num(m.offset)}\"/>",
        )
      }
      if d.damping is Some(_) || d.friction is Some(_) {
        let damping = d.damping.map_or("", x => " damping=\"\{num(x)}\"")
        let friction = d.friction.map_or("", x => " friction=\"\{num(x)}\"")
        line("    <dynamics\{damping}\{friction}/>")
      }
    }
    line("  </joint>")
  }
  line("</robot>")
  (out.to_string(), warnings)
}
