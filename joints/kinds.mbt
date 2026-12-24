// The kinds of joints, and what moves for their values. Ported from
// `crates/doc/src/joints.rs`.

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
const HALF_PI : Double = 1.5707963267948966

///|
#derive(Eq, Debug)
pub(all) enum Kind {
  Rigid
  Revolute
  Slider
  Cylindrical
  PinSlot
  Planar
  Ball
  /// B's z stays parallel to A's; B moves and turns about z freely.
  Parallel
  /// B's z stays square to A's.
  Perpendicular
  /// B's z stays at the joint's `angle` from mated.
  Angle
  /// B's origin stays on A's xy plane.
  PointOnPlane
  /// B's origin stays on A's z axis.
  PointOnLine
  /// B's z axis lies in A's xy plane.
  LineOnPlane
}

///|
/// A kind as a person or a program writes it.
pub fn Kind::parse(s : String) -> Kind? {
  match plain_word(s) {
    "rigid" => Some(Rigid)
    "revolute" | "rotate" => Some(Revolute)
    "slider" | "slide" => Some(Slider)
    "cylindrical" => Some(Cylindrical)
    "pinslot" => Some(PinSlot)
    "planar" => Some(Planar)
    "ball" => Some(Ball)
    "parallel" => Some(Parallel)
    "perpendicular" | "square" => Some(Perpendicular)
    "angle" => Some(Angle)
    "pointonplane" | "pointonface" => Some(PointOnPlane)
    "pointonline" | "pointonaxis" => Some(PointOnLine)
    "lineonplane" | "lineonface" => Some(LineOnPlane)
    _ => None
  }
}

///|
/// Without case, spaces, `_` and `-`.
fn plain_word(s : String) -> String {
  s
  .to_lower()
  .replace_all(old=" ", new="")
  .replace_all(old="_", new="")
  .replace_all(old="-", new="")
}

///|
/// Its name in a design file.
pub fn Kind::name(self : Kind) -> String {
  match self {
    Rigid => "rigid"
    Revolute => "revolute"
    Slider => "slider"
    Cylindrical => "cylindrical"
    PinSlot => "pin_slot"
    Planar => "planar"
    Ball => "ball"
    Parallel => "parallel"
    Perpendicular => "perpendicular"
    Angle => "angle"
    PointOnPlane => "point_on_plane"
    PointOnLine => "point_on_line"
    LineOnPlane => "line_on_plane"
  }
}

///|
/// The kind a design file names.
fn Kind::saved(s : String) -> Kind? {
  match Kind::parse(s) {
    Some(kind) if kind.name() == s => Some(kind)
    _ => None
  }
}

///|
let kind_values : ReadOnlyArray[ReadOnlyArray[String]] = [
  [],
  ["angle"],
  ["distance"],
  ["angle", "distance"],
  ["angle", "slide"],
  ["x", "y", "angle"],
  ["yaw", "pitch", "roll"],
  ["x", "y", "z", "angle"],
  ["x", "y", "z", "turn", "spin"],
  ["x", "y", "z", "turn", "spin"],
  ["x", "y", "yaw", "pitch", "roll"],
  ["slide", "yaw", "pitch", "roll"],
  ["x", "y", "turn", "spin"],
]

///|
/// The names of its values, in order: angles in radians, distances in mm.
pub fn Kind::dofs(self : Kind) -> ReadOnlyArray[String] {
  let at : Int32 = match self {
    Rigid => 0
    Revolute => 1
    Slider => 2
    Cylindrical => 3
    PinSlot => 4
    Planar => 5
    Ball => 6
    Parallel => 7
    Perpendicular => 8
    Angle => 9
    PointOnPlane => 10
    PointOnLine => 11
    LineOnPlane => 12
  }
  kind_values[at]
}

///|
/// How many values it has.
pub fn Kind::count(self : Kind) -> Int32 {
  self.dofs().length()
}

///|
pub fn Kind::is_angle(self : Kind, i : Int32) -> Bool {
  self.dofs().get(i)
  is Some("angle" | "yaw" | "pitch" | "roll" | "turn" | "spin")
}

///|
/// Whether it only ties some directions or points: its values start as the nearest that
/// meet it.
pub fn Kind::is_relation(self : Kind) -> Bool {
  self
  is (Parallel
  | Perpendicular
  | Angle
  | PointOnPlane
  | PointOnLine
  | LineOnPlane)
}

///|
/// What moves B's frame in A's, before the mate.
fn Kind::motion(self : Kind, q : Array[Double]) -> Mat {
  let v = (i : Int32) => q.get(i).unwrap_or(0.0)
  match self {
    Rigid => Mat::identity()
    Revolute => rot_z(v(0))
    Slider => shift(0, 0, v(0))
    Cylindrical => rot_z(v(0)).times(shift(0, 0, v(1)))
    PinSlot => shift(v(1), 0, 0).times(rot_z(v(0)))
    Planar => shift(v(0), v(1), 0).times(rot_z(v(2)))
    Ball => rot_z(v(0)).times(rot_y(v(1))).times(rot_z(v(2)))
    Parallel | Perpendicular | Angle =>
      shift(v(0), v(1), v(2)).times(rot_z(v(3)))
    // Their turn is about B's origin, after the offset (`tail`).
    PointOnPlane => shift(v(0), v(1), 0)
    PointOnLine => shift(0, 0, v(0))
    LineOnPlane => shift(v(0), v(1), 0).times(rot_z(v(2)))
  }
}

///|
fn turn_zyx(yaw : Double, pitch : Double, roll : Double) -> Mat {
  rot_z(yaw).times(rot_y(pitch)).times(rot_x(roll))
}

///|
/// What follows the mate: a relation's tilt and B's turns about its own frame.
fn Joint::tail(self : Joint, q : Array[Double]) -> Mat {
  let v = (i : Int32) => q.get(i).unwrap_or(0.0)
  match self.kind {
    Perpendicular => rot_x(HALF_PI).times(rot_z(v(4)))
    Angle => rot_x(self.angle).times(rot_z(v(4)))
    LineOnPlane => rot_y(HALF_PI).times(rot_z(v(3)))
    PointOnPlane => turn_zyx(v(2), v(3), v(4))
    PointOnLine => turn_zyx(v(1), v(2), v(3))
    _ => Mat::identity()
  }
}

///|
/// Half a turn about x: B's z against A's.
let half_turn : Mat = Mat::of(1, 0, 0, 0, -1, 0, 0, 0, -1, 0, 0, 0)

///|
/// The turn and offset from A's frame to B's: mated unless flipped. Two datums, a plane or
/// an axis on each side, mate the other way (`flip_of`).
fn Joint::mate(self : Joint) -> Mat {
  let turn = if self.kind is (Angle | Perpendicular) { 0.0 } else { self.angle }
  let m = rot_z(turn).moved_to(0, 0, self.offset)
  let datums = self.a.snap.is_datum() && self.b.snap.is_datum()
  if datums == self.flip {
    m.times(half_turn)
  } else {
    m
  }
}

///|
/// B's joint frame in A's for the values `q`.
fn Joint::link(self : Joint, q : Array[Double]) -> Mat {
  self.kind.motion(q).times(self.mate()).times(self.tail(q))
}
