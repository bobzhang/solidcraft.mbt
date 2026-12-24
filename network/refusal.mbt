// What a curve network is made of and why one is refused: the types of
// solidcore/crates/solidcore-kernel/src/nurbs/network.rs.

///|
/// The most curves in one direction.
pub const MAX_NETWORK_CURVES : Int32 = 64

///|
/// The most spans one direction is fitted with.
const MAX_SPANS : Int32 = 512

///|
const BREAK_GAP : Double = 1.0e-12

///|
/// Where each span is checked against its curve.
let sample_at : Array[Double] = [0.25, 0.5, 0.75]

///|
/// The kernel's zero for parameters (solidcore-kernel's math.rs).
const EFF_ZERO_PARAM : Double = 1.2e-8

///|
/// The radians two directions may differ by and still be tangent (1 degree).
const TANGENT_TOL : Double = 0.0175

///|
/// The share normal curvatures may differ by where a curve leaves a face with G2.
const CURVATURE_TOL : Double = 0.02

///|
/// The largest tangent strength: any larger could turn a curve's parameter back.
pub const MAX_STRENGTH : Double = 3.0

///|
/// The smallest tangent strength.
pub const MIN_STRENGTH : Double = 0.1

///|
/// A curve of a network, read at a parameter from 0 to 1.
pub(all) struct NetCurve {
  point : (Double) -> @values.Vec3?
  /// A side shrunk to a point.
  is_point : Bool
  /// Where its pieces turn most sharply into one another, and by how much (radians).
  sharpest_joint : (@values.Vec3, Double)?
  /// The parameters its pieces meet at.
  joints : Array[Double]
}

///|
/// The curve that is the point `p`.
pub fn NetCurve::of_point(p : @values.Vec3) -> NetCurve {
  { point: _ => Some(p), is_point: true, sharpest_joint: None, joints: [], }
}

///|
/// The curve `point` gives, in one piece.
pub fn NetCurve::plain(point : (Double) -> @values.Vec3?) -> NetCurve {
  { point, is_point: false, sharpest_joint: None, joints: [], }
}

///|
/// A face where a curve runs along its edge: its normal, the direction out of it across the
/// curve, and its second form on (tangent, tangent), (tangent, outward), (outward, outward).
#derive(Eq, @debug.Debug)
pub(all) struct FaceFrame {
  normal : @values.Vec3
  outward : @values.Vec3
  form : (Double, Double, Double)
}

///|
/// How the surface goes on from the face beside one of its sides.
#derive(Eq, @debug.Debug)
pub(all) enum Continuity {
  G0
  G1
  G2
}

///|
fn Continuity::order(self : Continuity) -> Int32 {
  match self {
    G0 => 0
    G1 => 1
    G2 => 2
  }
}

///|
/// A curve's condition: the face beside it at a point and tangent of the curve, and a factor on
/// the length of the surface's tangent across the curve.
pub(all) struct Condition {
  continuity : Continuity
  face : (@values.Vec3, @values.Vec3) -> FaceFrame?
  strength : Double
}

///|
pub(all) struct NetworkCurve {
  curve : NetCurve
  condition : Condition?
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum Family {
  U
  V
}

///|
/// A curve by its place among those given.
#derive(Eq, @debug.Debug)
pub(all) struct CurveId {
  family : Family
  index : Int32
}

///|
/// How far apart curves may pass and still cross, and how far the surface may stray from them.
#derive(Eq, @debug.Debug)
pub(all) struct Tolerances {
  cross : Double
  fit : Double
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum Fitted {
  Curve(CurveId)
  CrossTangent(CurveId)
}

///|
/// Why a network has no surface.
#derive(Eq, @debug.Debug)
pub(all) enum Refusal {
  TooManyPieces(curve~ : CurveId)
  NotEvaluated(curve~ : CurveId)
  PointMoves(curve~ : CurveId)
  PointConditioned(curve~ : CurveId)
  StrengthOutOfRange(curve~ : CurveId, strength~ : Double)
  NoLength(curve~ : CurveId)
  Miss(
    a~ : CurveId,
    b~ : CurveId,
    gap~ : Double,
    at~ : @values.Vec3,
    tol~ : Double,
  )
  CrossTwice(a~ : CurveId, b~ : CurveId)
  NotFitted(what~ : Fitted, off~ : Double, joint~ : (@values.Vec3, Double)?)
  CrossedOutOfOrder(curve~ : CurveId)
  TooManyCurves
  ClosedBothWays(u~ : CurveId, v~ : CurveId)
  ClosedAndOpen(closed~ : CurveId, open~ : CurveId)
  ClosedConditioned(curve~ : CurveId)
  ConditionsBothWays
  CurvatureBothWays
  CreasedCorner(u~ : CurveId, v~ : CurveId, degrees~ : Double)
  CornerNotFitted(u~ : CurveId, v~ : CurveId, off~ : Double)
  TooFewCurves
  OneCurve
  PointMisplaced
  OutOfOrder(curve~ : CurveId)
  MeetAtEnd(a~ : CurveId, b~ : CurveId)
  PointInside(curve~ : CurveId)
  ConditionInside(curve~ : CurveId)
  MustStartOn(v~ : CurveId, u~ : CurveId)
  NoDirection(v~ : CurveId, u~ : CurveId)
  LeavesFace(
    v~ : CurveId,
    u~ : CurveId,
    continuity~ : Continuity,
    degrees~ : Double,
  )
  LeansOffFace(
    curve~ : CurveId,
    boundary~ : CurveId,
    degrees~ : Double,
    strength~ : Double,
  )
  TurnsBack(v~ : CurveId, u~ : CurveId)
  CurvatureOff(v~ : CurveId, u~ : CurveId, got~ : Double, want~ : Double)
  TangentTurnsBack(curve~ : CurveId)
  StrengthFolds(curve~ : CurveId, strength~ : Double, largest~ : Double)
  StrengthNotProved(curve~ : CurveId, strength~ : Double, largest~ : Double)
  FaceNotEvaluated(curve~ : CurveId, at~ : @values.Vec3)
  FaceNoNormal(curve~ : CurveId)
  AlongNormal(curve~ : CurveId)
  NoOutward(curve~ : CurveId)
  CrossEndAndPartway
  CrossOppositeEnds(curve~ : CurveId)
  CrossOutOfOrder
  SamePlace
  OnEachOther(a~ : CurveId, b~ : CurveId)
  FitFailed(what~ : Fitted?, failure~ : String)
}

///|
/// The curves the surface's sides are: whether it is closed round in u, the first and last curve
/// along u, and those along v (none where no curve of that direction is a side).
#derive(Eq, @debug.Debug)
pub(all) struct Sides {
  closed : Bool
  u_ends : (CurveId, CurveId)
  v_ends : (CurveId, CurveId)?
}

///|
/// A clamped spline surface, `points[i][j]` the i-th along u and j-th along v.
#derive(Eq, @debug.Debug)
pub(all) struct NetSurface {
  u_degree : Int32
  v_degree : Int32
  u_knots : Array[Double]
  v_knots : Array[Double]
  points : Array[Array[@values.Vec3]]
}

///|
/// Why there is no surface: a network the construction refuses, or a fault of its own.
#derive(Eq, @debug.Debug)
pub(all) suberror NetworkError {
  NoSurface(Refusal)
  Fault(String)
}

///|
const UNIT_FLOOR : Double = 1.0e-9

///|
fn unit(v : @values.Vec3) -> @values.Vec3? {
  let len = v.len()
  if gt(len, UNIT_FLOOR) && len.is_finite() {
    Some(v.over(len))
  } else {
    None
  }
}

///|
/// How far `p` is from the segment `a b`.
pub fn dist_to_segment(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Double {
  let ab = b - a
  let len2 = ab.dot(ab)
  let t = if len2 > 0.0 { clamp((p - a).dot(ab) / len2, 0.0, 1.0) } else { 0.0 }
  (a + ab.scale(t)).dist(p)
}
