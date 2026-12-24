// Assembly constraints: a rule between a reference on each of two parts, kept as a joint of the
// kind it needs. Ported from `crates/engine/src/cmd/assembly_constraint.rs`.

///|
/// What a reference is, for the rules that need one kind.
#derive(Eq)
priv enum RefShape {
  Plane
  Round
  Point
  Axis
  Edge
}

///|
/// How a rule is kept: the joint's kind, whether b faces along a (`None` keeps how the parts face
/// now), and whether the two references change sides.
priv struct Fit {
  kind : Kind
  flip : Bool?
  swap : Bool
}

///|
/// A constraint to make. `b` moves; `offset` and `angle` are entries as typed.
pub(all) struct NewConstraint {
  rule : Constraint
  a : Origin
  b : Origin
  name : String?
  offset : String?
  angle : String?
  /// Turn b over.
  flip : Bool
  /// Only for a mate between two flat faces: whether their centres meet too.
  center_faces : Bool?
}

///|
pub fn NewConstraint::new(
  rule : Constraint,
  a : Origin,
  b : Origin,
) -> NewConstraint {
  {
    rule,
    a,
    b,
    name: None,
    offset: None,
    angle: None,
    flip: false,
    center_faces: None,
  }
}

///|
/// What to change of a constraint; what isn't given stays.
pub(all) struct ConstraintChange {
  rule : Constraint?
  name : String?
  offset : String?
  angle : String?
  /// Turn b over: from how the new rule has it, or from how it faces now.
  flip : Bool
  suppressed : Bool?
  center_faces : Bool?
}

///|
pub fn ConstraintChange::none() -> ConstraintChange {
  {
    rule: None,
    name: None,
    offset: None,
    angle: None,
    flip: false,
    suppressed: None,
    center_faces: None,
  }
}

///|
/// The shape of an origin's snap. A round edge's axis counts as `Round` in the original, which
/// takes the model to tell.
fn Snap::shape(self : Snap) -> RefShape raise JointError {
  match self {
    FaceCenter(..) | Frame(..) | Plane(..) | BetweenFaces(..) => Plane
    Axis(axis={ "type": "geo", .. }, pick=Some(_), ..) =>
      raise NotCovered("a constraint on the axis of an edge")
    Axis(..) => Axis
    CircleCenter(..) => Round
    Edge(..) => Edge
    Point(..) | SketchPoint(..) => Point
  }
}

///|
/// How the rule is kept between references of these shapes; `None` when they don't fit it.
fn Constraint::fit(self : Constraint, a : RefShape, b : RefShape) -> Fit? {
  let fixed = (kind : Kind, flip : Bool) => {
    Some(Fit::{ kind, flip: Some(flip), swap: false, })
  }
  let facing = (kind : Kind) => Some(Fit::{ kind, flip: None, swap: false, })
  let axial = (s : RefShape) => s is (Round | Axis)
  let spot = (s : RefShape) => s is (Point | Edge)
  // A point has no direction.
  let directed = a != Point && b != Point
  // The plane or the axis goes to side a.
  let onto = (
    kind : Kind,
    want : (RefShape) -> Bool,
    other : (RefShape) -> Bool,
  ) => {
    if want(a) && other(b) {
      Some(Fit::{ kind, flip: Some(false), swap: false, })
    } else if want(b) && other(a) {
      Some(Fit::{ kind, flip: Some(false), swap: true, })
    } else {
      None
    }
  }
  let plane = (s : RefShape) => s is Plane
  let planes = a is Plane && b is Plane
  match self {
    Mate if planes => fixed(Planar, false)
    Center if planes => facing(Planar)
    Flush if planes => fixed(Planar, true)
    Distance if planes => facing(Planar)
    Distance => onto(PointOnPlane, plane, s => s is Round || spot(s))
    Concentric if axial(a) && axial(b) => facing(Cylindrical)
    Insert if a is Round && b is Round => facing(Revolute)
    Parallel if directed => facing(Parallel)
    Perpendicular if directed => fixed(Perpendicular, false)
    Angle if directed => fixed(Angle, false)
    Tangent => onto(LineOnPlane, plane, s => s is Round)
    PointOnAxis => onto(PointOnLine, axial, spot)
    _ => None
  }
}

///|
/// The references a rule takes, for its refusal.
fn Constraint::needs(self : Constraint) -> String {
  match self {
    Mate | Flush => "two planar faces"
    Distance => "two planar faces, or a planar face and a point"
    Concentric => "two round faces, round edges or axes"
    Insert => "two round edges"
    Parallel | Perpendicular | Angle =>
      "two faces, edges or axes (a point has no direction)"
    Tangent => "a planar face and a round face"
    PointOnAxis => "a round face or edge (its axis) or an axis, and a point"
    Center =>
      "a between-faces reference (two faces of one part, as `faces`) and a plane"
  }
}

///|
/// How the rule is kept between two origins, or why it is refused.
fn Constraint::kept(
  self : Constraint,
  a : Origin,
  b : Origin,
) -> Fit raise JointError {
  if self is Center &&
    !(a.snap is BetweenFaces(..) || b.snap is BetweenFaces(..)) {
    raise Invalid(
      "center takes a between-faces reference: two faces of one part, as `faces`",
    )
  }
  match self.fit(a.snap.shape(), b.snap.shape()) {
    Some(fit) => fit
    None => raise Invalid("\{self.name()} needs \{self.needs()}")
  }
}

///|
/// The rules two origins fit, the likeliest first, as SolidCraft's dialog offers them.
pub fn constraints_fitting(
  a : Origin,
  b : Origin,
) -> Array[Constraint] raise JointError {
  let (sa, sb) = (a.snap.shape(), b.snap.shape())
  let out = offered_constraints
    .iter()
    .filter(c => c.fit(sa, sb) is Some(_))
    .collect()
  if (a.snap is BetweenFaces(..) || b.snap is BetweenFaces(..)) &&
    Constraint::Center.fit(sa, sb) is Some(_) {
    out.push(Center)
  }
  out
}

///|
/// The joint's `flip` for a rule, turned over by `turn`.
fn Setting::facing(
  self : Setting,
  rule : Fit,
  a : Origin,
  b : Origin,
  turn : Bool,
) -> Bool raise JointError {
  let flip = match rule.flip {
    Some(flip) => flip
    None => {
      let z = (o : Origin) => {
        self.world(o.occurrence).times(self.origin_frame(o)).axis(2)
      }
      z(a).dot(z(b)) > 0.0
    }
  }
  flip != turn
}

///|
/// Whether the option that brings two faces' centres together may be given.
fn check_center_faces(
  given : Bool?,
  rule : Constraint,
  a : Origin,
  b : Origin,
) -> Unit raise JointError {
  if given is Some(_) &&
    !(rule is Mate && a.snap is FaceCenter(..) && b.snap is FaceCenter(..)) {
    raise Invalid("`center_faces` takes a mate between two planar faces")
  }
}

///|
/// The rule's own name, `Mate1` or `Point on axis2`.
fn Assembly::constraint_name(self : Assembly, rule : Constraint) -> String {
  let label = match rule {
    Mate => "Mate"
    Flush => "Flush"
    Distance => "Distance"
    Concentric => "Concentric"
    Insert => "Insert"
    Parallel => "Parallel"
    Perpendicular => "Perpendicular"
    Angle => "Angle"
    Tangent => "Tangent"
    PointOnAxis => "Point on axis"
    Center => "Center"
  }
  for n in 1..<=(self.joints.length() + 1) {
    let name = "\{label}\{n}"
    if !self.joints.any(j => j.name == name) {
      return name
    }
  }
  "\{label}1"
}

///|
/// Makes a constraint and moves b no further than it needs (`assembly.constraint.create`).
pub fn Setting::constrain(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  given : NewConstraint,
) -> Edited raise JointError {
  let rule = given.rule
  if given.offset is Some(e) {
    ignore(self.entry(e, false))
  }
  if given.angle is Some(e) {
    ignore(self.entry(e, true))
  }
  let fit = rule.kept(given.a, given.b)
  let (a, b) = if fit.swap { (given.b, given.a) } else { (given.a, given.b) }
  if rule is Distance && given.offset is None {
    raise Invalid("distance needs `offset`")
  }
  if rule is Angle && given.angle is None {
    raise Invalid("angle needs `angle`")
  }
  let flip = self.facing(fit, a, b, given.flip)
  if rule is Tangent {
    ignore((self.radius)(b))
  }
  check_center_faces(given.center_faces, rule, a, b)
  let j = self.new_joint(assembly, id, {
    ..NewJoint::new(fit.kind, a, b),
    name: match filled(given.name) {
      Some(name) => Some(name)
      None => Some(assembly.constraint_name(rule))
    },
    offset: given.offset,
    angle: given.angle,
    flip,
  })
  // A tangent keeps its gap as an expression: the radius is added when the joints are solved.
  let exprs = if rule is Tangent && j.exprs.offset is None {
    { ..j.exprs, offset: Some("\{shown(j.offset)} mm"), }
  } else {
    j.exprs
  }
  self.add(
    assembly,
    {
      ..j,
      exprs,
      constraint: Some(rule),
      center_faces: given.center_faces == Some(true),
    },
    false,
  )
}

///|
/// Changes a constraint (`assembly.constraint.edit`).
pub fn Setting::edit_constraint(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  change : ConstraintChange,
) -> Edited raise JointError {
  let j = assembly.find_joint(id)
  guard j.constraint is Some(was) else {
    raise Invalid(
      "\{j.name} was made as a joint, not as a constraint: change it with joint.edit",
    )
  }
  if change.offset is Some(e) {
    ignore(self.entry(e, false))
  }
  if change.angle is Some(e) {
    ignore(self.entry(e, true))
  }
  check_center_faces(change.center_faces, change.rule.unwrap_or(was), j.a, j.b)
  let gap = j.exprs.offset.unwrap_or("\{shown(j.offset)}")
  let mut edit = {
    ..Change::none(),
    name: change.name,
    offset: change.offset,
    angle: change.angle,
    suppressed: change.suppressed,
  }
  let mut j = {
    ..j,
    constraint: Some(change.rule.unwrap_or(was)),
    center_faces: change.center_faces.unwrap_or(j.center_faces),
  }
  if change.rule is Some(rule) {
    let fit = rule.kept(j.a, j.b)
    if rule is Angle && change.angle is None && !(j.kind is Angle) {
      raise Invalid("angle needs `angle`")
    }
    if fit.swap {
      j = { ..j, a: j.b, b: j.a, }
    }
    if rule is Tangent {
      ignore((self.radius)(j.b))
    }
    edit = {
      ..edit,
      kind: Some(fit.kind),
      flip: Some(self.facing(fit, j.a, j.b, change.flip)),
    }
  } else if change.flip {
    edit = { ..edit, flip: Some(!j.flip), }
  }
  // The gap carries over.
  if change.offset is None &&
    (change.rule is Some(_) || change.center_faces is Some(_)) {
    edit = { ..edit, offset: Some(gap), }
  }
  self.edit_as(assembly.with_joint(j), id, edit, false)
}
