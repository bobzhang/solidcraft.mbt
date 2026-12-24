// What a design stores of its joints (`Document.assembly`). Ported from
// `crates/doc/src/joints.rs` and `crates/doc/src/joints_rigid_groups.rs`.

///|
/// Why a joint can't be read, made or solved.
#derive(Eq, Debug)
pub(all) suberror JointError {
  Invalid(String)
  Unknown(String)
  Expression(String)
  /// SolidCraft does it; this package does not.
  NotCovered(String)
}

///|
/// In the words of the original's `DocError`.
pub fn JointError::message(self : JointError) -> String {
  match self {
    Invalid(why) => why
    Unknown(what) => "unknown \{what}"
    Expression(why) => "expression: \{why}"
    NotCovered(why) => why
  }
}

///|
/// What turns an origin's frame about its z.
#derive(Eq, Debug)
pub(all) enum XRef {
  /// A direction, in the component's coordinates.
  Direction(@values.Vec3)
  /// A typed reference (an edge, a cylinder, a construction axis…), which must be there.
  Reference(Map[String, Json], reverse~ : Bool)
  /// A planar face, which must be there.
  PlanarFace(String, reverse~ : Bool)
  /// A face by its name.
  Face(String, pick~ : @values.Vec3?)
}

///|
#derive(Eq, Debug)
pub(all) struct FacePick {
  pick : @values.Vec3
  face : String
}

///|
/// The z of an edge origin that isn't its face's normal.
#derive(Eq, Debug)
pub(all) enum EdgeAxis {
  Along(@values.Vec3)
  Fixed(@values.Vec3)
}

///|
/// Where a joint origin sits, in its component's coordinates.
#derive(Eq, Debug)
pub(all) enum Snap {
  Frame(origin~ : @values.Vec3, z~ : @values.Vec3, x~ : @values.Vec3?)
  FaceCenter(pick~ : @values.Vec3, face~ : String?, x~ : XRef?)
  CircleCenter(
    pick~ : @values.Vec3,
    face~ : String?,
    end~ : String?,
    x~ : XRef?,
  )
  Edge(
    pick~ : @values.Vec3,
    edge~ : String?,
    face~ : String?,
    corner~ : String?,
    axis~ : EdgeAxis?,
  )
  Point(point~ : @values.Vec3, z~ : @values.Vec3?, x~ : @values.Vec3?)
  /// A plane as the design's sketches name one.
  Plane(plane~ : Json, pick~ : @values.Vec3?, x~ : XRef?)
  BetweenFaces(a~ : FacePick, b~ : FacePick, snap~ : Snap?)
  Axis(axis~ : Json, pick~ : @values.Vec3?, x~ : XRef?)
  SketchPoint(sketch~ : UInt64, point~ : String, x~ : XRef?)
}

///|
/// Whether it is on a plane or an axis rather than on a part's geometry.
pub fn Snap::is_datum(self : Snap) -> Bool {
  self is (Plane(..) | Axis(..))
}

///|
/// Whether its x must be found exactly as it was named.
pub fn Snap::strict_alignment(self : Snap) -> Bool {
  match self {
    FaceCenter(x~, ..)
    | CircleCenter(x~, ..)
    | Plane(x~, ..)
    | Axis(x~, ..)
    | SketchPoint(x~, ..) => x is Some(Reference(_, ..) | PlanarFace(_, ..))
    BetweenFaces(snap=Some(inner), ..) => inner.strict_alignment()
    _ => false
  }
}

///|
/// A side of a joint: a snap on a placed component, or for occurrence 0 on the design.
#derive(Eq, Debug)
pub(all) struct Origin {
  occurrence : UInt64
  /// The occurrences below it down to the part the snap is on, when the part sits in a
  /// sub-assembly placed more than once.
  inside : Array[UInt64]
  snap : Snap
}

///|
pub fn Origin::new(occurrence : UInt64, snap : Snap) -> Origin {
  { occurrence, inside: [], snap, }
}

///|
/// The occurrence whose component the snap's geometry belongs to.
pub fn Origin::part(self : Origin) -> UInt64 {
  self.inside.last().unwrap_or(self.occurrence)
}

///|
/// The rule an assembly constraint was made as.
#derive(Eq, Debug)
pub(all) enum Constraint {
  Mate
  Flush
  Distance
  Concentric
  Insert
  Parallel
  Perpendicular
  Angle
  Tangent
  PointOnAxis
  Center
}

///|
/// The rules in the order they are offered; `Center` is picked on its own.
let offered_constraints : ReadOnlyArray[Constraint] = [
  Mate,
  Flush,
  Concentric,
  Insert,
  Tangent,
  PointOnAxis,
  Distance,
  Parallel,
  Perpendicular,
  Angle,
]

///|
/// Its name in a design file.
pub fn Constraint::name(self : Constraint) -> String {
  match self {
    Mate => "mate"
    Flush => "flush"
    Distance => "distance"
    Concentric => "concentric"
    Insert => "insert"
    Parallel => "parallel"
    Perpendicular => "perpendicular"
    Angle => "angle"
    Tangent => "tangent"
    PointOnAxis => "point_on_axis"
    Center => "center"
  }
}

///|
/// A rule as a person or a program writes it.
pub fn Constraint::parse(s : String) -> Constraint? {
  match plain_word(s) {
    "coincident" => Some(Mate)
    "axis" => Some(Concentric)
    "center" | "centered" => Some(Center)
    word => {
      for c in offered_constraints {
        if c.name().replace_all(old="_", new="") == word {
          return Some(c)
        }
      }
      None
    }
  }
}

///|
/// The expressions a joint's numbers were typed as.
#derive(Eq, Debug)
pub(all) struct Exprs {
  offset_x : String?
  offset_y : String?
  offset : String?
  angle : String?
  values : Array[String?]
  limits : Array[(String?, String?)]
}

///|
pub fn Exprs::none() -> Exprs {
  {
    offset_x: None,
    offset_y: None,
    offset: None,
    angle: None,
    values: [],
    limits: [],
  }
}

///|
pub fn Exprs::is_empty(self : Exprs) -> Bool {
  self.offset_x is None &&
  self.offset_y is None &&
  self.offset is None &&
  self.angle is None &&
  self.values.all(e => e is None) &&
  self.limits.all(l => l is (None, None))
}

///|
/// The expression value `i` follows.
pub fn Exprs::value(self : Exprs, i : Int32) -> String? {
  self.values.get(i).unwrap_or(None)
}

///|
/// With value `i` following `e`, or nothing.
pub fn Exprs::with_value(self : Exprs, i : Int32, e : String?) -> Exprs {
  let values = self.values.copy()
  if e is Some(_) {
    while values.length() <= i {
      values.push(None)
    }
  }
  if i < values.length() {
    values[i] = e
  }
  while values.last() is Some(None) {
    ignore(values.pop())
  }
  { ..self, values, }
}

///|
/// With value `i`'s limits following `ends`, or nothing.
fn Exprs::with_limit(
  self : Exprs,
  i : Int32,
  ends : (String?, String?),
) -> Exprs {
  let limits = self.limits.copy()
  if !(ends is (None, None)) {
    while limits.length() <= i {
      limits.push((None, None))
    }
  }
  if i < limits.length() {
    limits[i] = ends
  }
  while limits.last() is Some((None, None)) {
    ignore(limits.pop())
  }
  { ..self, limits, }
}

///|
/// A joint between two occurrences. Its lists are not changed in place.
#derive(Eq, Debug)
pub(all) struct Joint {
  id : UInt64
  name : String
  kind : Kind
  a : Origin
  b : Origin
  /// Radians and mm, as `Kind::dofs` names them.
  values : Array[Double]
  limits : Array[(Double, Double)?]
  /// B's z along A's instead of against it.
  flip : Bool
  /// From A's frame to B's along z, and a turn about it.
  offset : Double
  angle : Double
  /// Along A's x and y, before the motion.
  offset_x : Double
  offset_y : Double
  suppressed : Bool
  exprs : Exprs
  constraint : Constraint?
  /// A mate that brings the two faces' centres together.
  center_faces : Bool
  /// What else its file says of it, kept as it is.
  rest : Map[String, Json]
}

///|
/// A joint with nothing set but its sides.
pub fn Joint::new(
  id : UInt64,
  name : String,
  kind : Kind,
  a : Origin,
  b : Origin,
) -> Joint {
  {
    id,
    name,
    kind,
    a,
    b,
    values: Array::make(kind.count(), 0.0),
    limits: Array::make(kind.count(), None),
    flip: false,
    offset: 0.0,
    angle: 0.0,
    offset_x: 0.0,
    offset_y: 0.0,
    suppressed: false,
    exprs: Exprs::none(),
    constraint: None,
    center_faces: false,
    rest: Map([]),
  }
}

///|
/// Value `i`'s limits, the lower first.
fn Joint::limit(self : Joint, i : Int32) -> (Double, Double)? {
  match self.limits.get(i) {
    Some(Some((lo, hi))) => Some((fmin(lo, hi), fmax(hi, lo)))
    _ => None
  }
}

///|
/// Whether its values start where its parts are when it is made or changed.
pub fn Joint::starts_where_it_is(self : Joint) -> Bool {
  self.kind.is_relation() || self.constraint is Some(_)
}

///|
/// The rigid joint that holds `b` at `m` in `a`'s frame.
fn Joint::holding(
  id : UInt64,
  name : String,
  a : UInt64,
  m : Mat,
  b : UInt64,
) -> Joint {
  {
    ..Joint::new(
      id,
      name,
      Rigid,
      Origin::new(a, Frame(origin=m.axis(3), z=m.axis(2), x=Some(m.axis(0)))),
      Origin::new(
        b,
        Frame(
          origin=@values.vec3_zero,
          z=@values.vec3_z,
          x=Some(@values.vec3_x),
        ),
      ),
    ),
    flip: true,
  }
}

///|
/// A length a coupling's ratio comes from.
#derive(Eq, Debug)
pub(all) enum Size {
  Length(Double)
  Expression(String)
  /// The radius of the round face there.
  Circle(Origin)
}

///|
#derive(Eq, Debug)
pub(all) enum Coupling {
  /// Two gears, by their pitch radii.
  Gear(ra~ : Size, rb~ : Size, internal~ : Bool, reverse~ : Bool)
  RackPinion(radius~ : Size, reverse~ : Bool)
  /// The travel of one turn.
  Screw(pitch~ : Size, reverse~ : Bool)
  /// A follower that rides a cam: its values are in `MotionLink::lift`.
  Cam(Cam)
}

///|
/// Value `ib` of joint `b` = `ratio` · value `ia` of joint `a` + `offset`.
#derive(Eq, Debug)
pub(all) struct MotionLink {
  a : UInt64
  ia : Int32
  b : UInt64
  ib : Int32
  ratio : Double
  offset : Double
  offset_expr : String?
  coupling : Coupling?
  /// A cam's follower over one turn of the cam, without the offset.
  lift : Array[Double]
  carried_cam : Bool
}

///|
/// Occurrences that keep their placement in their parent.
#derive(Eq, Debug)
pub(all) struct RigidGroup {
  id : UInt64
  name : String
  component : UInt64
  members : Array[UInt64]
}

///|
#derive(Eq, Debug)
pub(all) struct Assembly {
  joints : Array[Joint]
  links : Array[MotionLink]
  rigid_groups : Array[RigidGroup]
  /// What else its file says, kept as it is.
  rest : Map[String, Json]
}

///|
pub fn Assembly::empty() -> Assembly {
  { joints: [], links: [], rigid_groups: [], rest: Map([]), }
}

///|
pub fn Assembly::joint(self : Assembly, id : UInt64) -> Joint? {
  for j in self.joints {
    if j.id == id {
      return Some(j)
    }
  }
  None
}
