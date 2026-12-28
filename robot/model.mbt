// The robot of a design before a format writes it, ported from crates/io/src/urdf.rs. Lengths are
// in mm.
//
// Frames follow the joints' own `T_B · F_b = T_A · F_a · M(q) · Flip`. Every constant is taken from
// where the parts are now, so `Flip` never appears: with the child on B its link's frame is
// `T_A · F_a · M(q)`; with the child on A it is `T_A · F_a`, the joint's frame on the parent's side is
// `T_A · F_a · M(q)`, and the steps are reversed, each about the opposite axis, so that each value
// still equals the design's.

///|
using @values {type Vec3, vec3, vec3_x, vec3_y, vec3_z, vec3_zero}

///|
using @joints {type Mat}

///|
extend @values.Vec3 with @geom.Vec3Geom::{dot}

///|
/// What can't be written, and why.
#derive(@debug.Debug, Eq)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// One motion between two links.
#derive(@debug.Debug, Eq)
pub(all) enum Step {
  Fixed
  Revolute
  Prismatic
}

///|
/// Mass in kg, its centre in mm and the inertia about that in kg·m², along the frame's axes.
pub struct Inertial {
  mass : Double
  centre : Vec3
  inertia : Array[Array[Double]]
}

///|
/// What a link collides as; each frame is from the link's.
pub(all) enum Collision {
  /// The mesh of this file.
  AsMesh(String, Mat)
  AsBox(Mat, Vec3)
  /// Along its frame's z: radius and length.
  AsCylinder(Mat, Double, Double)
  AsSphere(Mat, Double)
}

///|
pub struct Link {
  name : String
  /// The placement it is, occurrences from the root down; empty for the base link, for a frame
  /// and for the links in between the steps of a joint.
  path : Array[UInt64]
  /// From its component's coordinates, which the meshes are in, to the link's.
  mesh_at : Mat
  visual : String?
  collision : Array[Collision]
  /// Red, green, blue and opacity, from 0 to 1.
  color : (Double, Double, Double, Double)?
  inertial : Inertial?
}

///|
/// What a simulator needs to know of a joint's value: effort in N or N·m, velocity in m/s or
/// rad/s, damping in N·s/m or N·m·s/rad, friction in N or N·m.
#derive(@debug.Debug, Eq)
pub(all) struct Dynamics {
  effort : Double?
  velocity : Double?
  damping : Double?
  friction : Double?
}

///|
/// `value = multiplier · that of the joint + offset`, in m and rad.
#derive(@debug.Debug, Eq)
pub struct Mimic {
  joint : Int32
  multiplier : Double
  offset : Double
}

///|
pub struct RobotJoint {
  name : String
  parent : Int32
  child : Int32
  /// From the parent link's frame to the joint's.
  origin : Mat
  step : Step
  axis : Vec3
  /// The least and the greatest value, in mm or rad; none for one that goes on without end.
  limit : (Double, Double)?
  /// The design's joint it is of, and which of its values it follows; what that is now, in mm
  /// or rad.
  source : (UInt64, Int32)?
  now : Double
  /// A step of a ball joint, of which there are three.
  ball : Bool
  dynamics : Dynamics
}

///|
/// What the design has that a robot can't have as it is; every format words it, or writes it, in
/// its own way.
priv enum Note {
  Text(String)
  /// A joint that would close a loop, so that the tree lacks it: the links of its two sides, and
  /// the frame on A's in that link's frame.
  Loop(String, @joints.Kind, Int32, Int32, Mat)
  /// A relation whose turns follow a fixed step.
  Relation(String, @joints.Kind)
  /// A slide without a limit.
  Unlimited(String)
  /// The link of a copy of a part with joints, which are the first one's.
  JointedCopy(String)
}

///|
/// The links, the first of them the base, and the joints, parents before children.
pub struct Robot {
  links : Array[Link]
  joints : Array[RobotJoint]
  /// The meshes the links name: file names and binary STL in metres.
  meshes : Array[(String, Bytes)]
  /// Something in the design is grounded.
  grounded : Bool
  priv assembly : @joints.Assembly
  priv notes : Array[Note]
}

///|
/// A move by `v`.
fn shift(v : Vec3) -> Mat {
  Mat::from_columns([
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 1.0, 0.0, 0.0],
    [0.0, 0.0, 1.0, 0.0],
    [v.x, v.y, v.z, 1.0],
  ]).unwrap_or(Mat::identity())
}

///|
/// A turn by `angle` about the unit axis `u` through the origin.
fn turn(u : Vec3, angle : Double) -> Mat {
  let (s, c) = @det.sin_cos(angle)
  let t = 1.0 - c
  Mat::from_columns([
    [t * u.x * u.x + c, t * u.x * u.y + s * u.z, t * u.x * u.z - s * u.y, 0.0],
    [t * u.x * u.y - s * u.z, t * u.y * u.y + c, t * u.y * u.z + s * u.x, 0.0],
    [t * u.x * u.z + s * u.y, t * u.y * u.z - s * u.x, t * u.z * u.z + c, 0.0],
    [0.0, 0.0, 0.0, 1.0],
  ]).unwrap_or(Mat::identity())
}

///|
fn Step::motion(self : Step, axis : Vec3, value : Double) -> Mat {
  match self {
    Fixed => Mat::identity()
    Revolute => turn(axis, value)
    Prismatic => shift(axis.scale(value))
  }
}

///|
/// Where every link is in the world when each step has the value given for it.
pub fn Robot::frames(
  self : Robot,
  value : (RobotJoint) -> Double,
) -> Array[Mat] {
  let frames = Array::make(self.links.length(), Mat::identity())
  for j in self.joints {
    frames[j.child] = frames[j.parent]
      .times(j.origin)
      .times(j.step.motion(j.axis, value(j)))
  }
  frames
}

///|
/// A step of a joint's motion with its axis, and which value of the joint it follows.
priv struct Motion {
  step : Step
  axis : Vec3
  value : Int32
}

///|
/// A joint's motion in steps from A's frame; none for a relation, whose turns follow a fixed
/// step that no robot format has.
fn steps_of(kind : @joints.Kind) -> Array[Motion]? {
  let r = (axis, value) => { step: Revolute, axis, value, }
  let p = (axis, value) => { step: Prismatic, axis, value, }
  match kind {
    Rigid => Some([])
    Revolute => Some([r(vec3_z, 0)])
    Slider => Some([p(vec3_z, 0)])
    Cylindrical => Some([r(vec3_z, 0), p(vec3_z, 1)])
    PinSlot => Some([p(vec3_x, 1), r(vec3_z, 0)])
    Planar => Some([p(vec3_x, 0), p(vec3_y, 1), r(vec3_z, 2)])
    Ball => Some([r(vec3_z, 0), r(vec3_y, 1), r(vec3_z, 2)])
    Parallel => Some([p(vec3_x, 0), p(vec3_y, 1), p(vec3_z, 2), r(vec3_z, 3)])
    Perpendicular | Angle | PointOnPlane | PointOnLine | LineOnPlane => None
  }
}

///|
/// The largest value of a joint's dynamics that is read.
const MAX_DYNAMICS : Double = 1.0e9

///|
/// What the design has for a value of a joint, and whether it has numbers that can't be used.
fn dynamics_of(j : @joints.Joint, value : Int32) -> (Dynamics, Bool) {
  let mut bad = false
  let given = match j.rest.get("dynamics") {
    Some(Array(list)) =>
      match list.get(value) {
        Some(Object(given)) => given
        _ => Map([])
      }
    _ => Map([])
  }
  let read = (key : String, zero : Bool) => {
    match given.get(key) {
      None | Some(Null) => None
      Some(Number(x, ..)) if x <= MAX_DYNAMICS &&
        (x > 0.0 || (zero && x == 0.0)) => Some(x)
      _ => {
        bad = true
        None
      }
    }
  }
  let made = {
    effort: read("effort", false),
    velocity: read("velocity", false),
    damping: read("damping", true),
    friction: read("friction", true),
  }
  (made, bad)
}

///|
/// Letters, digits and `_` only, as names in URDF and SDFormat are. The name of a file also keeps
/// `-` and what isn't a sign of the other scripts.
fn clean(raw : String, file~ : Bool) -> String {
  let out = StringBuilder()
  let mut bytes = 0
  for c in raw {
    let kept = match c {
      'a'..<='z' | 'A'..<='Z' | '0'..<='9' | '_' => true
      '-' => file
      '\u{C0}'..<='\u{1FFF}'
      | '\u{2C00}'..<='\u{2DFF}'
      | '\u{3041}'..<='\u{D7FF}'
      | '\u{F900}'..<='\u{FDFF}'
      | '\u{20000}'..<='\u{3FFFF}' => file && c != '\u{D7}' && c != '\u{F7}'
      _ => false
    }
    let c = if kept { c } else { '_' }
    if file {
      let code = c.to_int()
      bytes += if code < 0x80 {
        1
      } else if code < 0x800 {
        2
      } else if code < 0x10000 {
        3
      } else {
        4
      }
      // File systems take 255 bytes: what follows, `_12.stl`, has to fit too.
      if bytes > 200 {
        break
      }
    }
    out.write_char(c)
  }
  if out.is_empty() {
    "part"
  } else {
    out.to_string()
  }
}

///|
/// A design's name as the start of files' names.
pub fn file_stem(name : String) -> String {
  clean(name.trim().to_owned(), file=true)
}

///|
/// The names given so far to links, joints and files.
priv struct Names {
  taken : Set[String]
  /// The number to try next behind a name that was asked for again.
  next : Map[String, Int32]
}

///|
fn Names::new() -> Names {
  { taken: Set([]), next: Map([]), }
}

///|
/// The first of `base`, `base_2`, `base_3` … that is free, compared as `key` has it.
fn Names::free(self : Names, base : String, key : (String) -> String) -> String {
  let first = key(base)
  if self.taken.insert_and_check(first) {
    return base
  }
  let mut k = self.next.get(first).unwrap_or(2)
  while true {
    let name = "\{base}_\{k}"
    k += 1
    if self.taken.insert_and_check(key(name)) {
      self.next[first] = k
      return name
    }
  }
  base
}

///|
fn Names::take(self : Names, raw : String) -> String {
  self.free(clean(raw, file=false), n => n)
}

///|
/// The name of an STL file, compared without regard to case as file systems do.
fn Names::file(self : Names, raw : String) -> String {
  "\{self.free(clean(raw, file=true), n => n.to_lower() + ".stl")}.stl"
}
