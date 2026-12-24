// The sketch model: points, curves and the constraints between them, by index.
// Ported from `crates/sketch/src/model.rs`. Links to the model, text and 3D curves
// are kept as a design has them, but nothing here follows a link, lays out text or
// solves a 3D curve.

///|
/// The largest coordinate, radius or dimension a sketch accepts (mm).
pub const MAX_COORD : Double = 1.0e9

///|
/// Points or curves in one sketch, unless raised by `set_max_points`.
pub const DEFAULT_POINTS : Int32 = 20000

///|
/// The most `set_max_points` accepts.
pub const CEILING_POINTS : Int32 = 200000

///|
/// The most curves, and constraints, of any sketch.
pub const CEILING_CURVES : Int32 = 200000

///|
pub const CEILING_CONSTRAINTS : Int32 = 400000

///|
let preferred_points : Ref[Int32] = Ref(DEFAULT_POINTS)

///|
/// Raise the most points (and curves) a sketch holds. False, changing nothing,
/// outside `DEFAULT_POINTS..=CEILING_POINTS`.
pub fn set_max_points(points : Int32) -> Bool {
  if points < DEFAULT_POINTS || points > CEILING_POINTS {
    return false
  }
  preferred_points.val = points
  true
}

///|
pub fn max_points() -> Int32 {
  preferred_points.val
}

///|
pub fn max_curves() -> Int32 {
  max_points()
}

///|
pub fn max_constraints() -> Int32 {
  max_points() * 2
}

///|
#derive(Eq, Debug)
pub(all) suberror SketchError {
  Unknown(String)
  WrongKind(String, String)
  Duplicate(String)
  Invalid(String)
  TooLarge
}

///|
/// A sketch point. `fixed` points are constants for the solver.
#derive(Eq, Debug)
pub(all) struct SPoint {
  id : String
  mut pos : @values.Vec2
  mut fixed : Bool
  mut construction : Bool
  /// The id of the link that placed it: it stays where it is.
  mut link : String?
  /// The expressions over the design's parameters that place it.
  mut exprs : PointExprs?
}

///|
/// The expressions of a point; a coordinate without one keeps its number.
#derive(Eq, Debug)
pub(all) struct PointExprs {
  x : String?
  y : String?
}

///|
/// A point nothing else is known of.
pub fn SPoint::at(
  id : String,
  pos : @values.Vec2,
  fixed~ : Bool = false,
) -> SPoint {
  { id, pos, fixed, construction: false, link: None, exprs: None, }
}

///|
/// Does nothing move it: fixed, or placed by a link.
fn SPoint::is_held(self : SPoint) -> Bool {
  self.fixed || self.link is Some(_)
}

///|
/// A curve by the indices of its points. An arc runs counter-clockwise from `a`
/// to `b` about `c`.
#derive(Eq, Debug)
pub(all) enum CurveKind {
  Line(a~ : Int32, b~ : Int32)
  Circle(c~ : Int32, r~ : Double)
  Arc(c~ : Int32, a~ : Int32, b~ : Int32)
  /// Centre `c`, an end `m` of the major axis, and the minor radius.
  Ellipse(c~ : Int32, m~ : Int32, r~ : Double)
  /// A natural cubic through `pts`, or (`control`) a B-spline with `pts` as its
  /// control points, clamped uniform knots and the given degree.
  /// A closed (`periodic`) fit spline has its first point again as its last; a
  /// closed control spline has each point once. An open control spline may have
  /// knots and weights of its own, and a fit spline a tangent handle for each
  /// point.
  Spline(
    pts~ : Array[Int32],
    control~ : Bool,
    degree~ : Int32,
    periodic~ : Bool,
    nurbs~ : Nurbs?,
    handles~ : Array[Int32],
  )
  /// From `a` to `b` with end tangents that meet at `apex`; `rho` from 0 to 1 is
  /// how far it bows towards that: an ellipse below 1/2, a parabola, a hyperbola.
  Conic(a~ : Int32, b~ : Int32, apex~ : Int32, rho~ : Double)
}

///|
/// A spline through `pts`, or over them as control points: open, with uniform
/// knots and no handles unless asked for.
pub fn CurveKind::spline(
  pts : Array[Int32],
  control~ : Bool = false,
  degree~ : Int32 = 3,
  periodic~ : Bool = false,
  nurbs? : Nurbs,
  handles~ : Array[Int32] = [],
) -> CurveKind {
  Spline(pts~, control~, degree~, periodic~, nurbs~, handles~)
}

///|
/// The points the curve is defined by.
pub fn CurveKind::point_ids(self : CurveKind) -> Array[Int32] {
  match self {
    Line(a~, b~) => [a, b]
    Circle(c~, ..) => [c]
    Arc(c~, a~, b~) => [c, a, b]
    Ellipse(c~, m~, ..) => [c, m]
    Spline(pts~, handles~, ..) => [..pts, ..handles]
    Conic(a~, b~, apex~, ..) => [a, b, apex]
  }
}

///|
pub fn CurveKind::uses(self : CurveKind, p : Int32) -> Bool {
  self.point_ids().contains(p)
}

///|
/// The two ends of an open curve.
pub fn CurveKind::ends(self : CurveKind) -> (Int32, Int32)? {
  match self {
    Line(a~, b~) | Arc(a~, b~, ..) | Conic(a~, b~, ..) => Some((a, b))
    Spline(periodic=true, ..) => None
    Spline(pts=[a, .., b], ..) => Some((a, b))
    Spline(..) | Circle(..) | Ellipse(..) => None
  }
}

///|
/// Is it an ellipse, a conic or a spline.
pub fn CurveKind::is_freeform(self : CurveKind) -> Bool {
  self is (Ellipse(..) | Spline(..) | Conic(..))
}

///|
#derive(Eq, Debug)
pub(all) struct Curve {
  id : String
  mut kind : CurveKind
  mut construction : Bool
  /// An arc drawn clockwise: stored counter-clockwise all the same.
  mut reversed : Bool
  mut fixed : Bool
  /// A line without ends: where its two points sit along it is no freedom.
  mut infinite : Bool
  /// Marks an axis: like construction, it bounds no region.
  mut centerline : Bool
  /// The fit spline this line is a tangent handle of.
  mut spline_handle_of : String?
  /// The control spline this line is a side of the control polygon of.
  mut spline_control_polygon_of : String?
  /// The id of the link that made it: its points and its radius stay.
  mut link : String?
  /// The linked curve this piece was cut from, by id.
  mut cut_from : String?
}

///|
/// A drawn curve: a plain line type, owned by nothing.
pub fn Curve::of(id : String, kind : CurveKind) -> Curve {
  {
    id,
    kind,
    construction: false,
    reversed: false,
    fixed: false,
    infinite: false,
    centerline: false,
    spline_handle_of: None,
    spline_control_polygon_of: None,
    link: None,
    cut_from: None,
  }
}

///|
/// The spline that owns this handle line or control polygon side.
pub fn Curve::spline_guide_owner(self : Curve) -> String? {
  match self.spline_handle_of {
    Some(_) as id => id
    None => self.spline_control_polygon_of
  }
}

///|
/// Which way a linear dimension measures.
#derive(Eq, Debug)
pub(all) enum LinearAxis {
  Aligned
  Horizontal
  Vertical
}

///|
/// The axis it measures along: none for the distance itself.
pub fn LinearAxis::dir(self : LinearAxis) -> @values.Vec2? {
  match self {
    Aligned => None
    Horizontal => Some(@values.vec2_x)
    Vertical => Some(@values.vec2_y)
  }
}

///|
/// Which edges a dimension between two circles measures.
#derive(Eq, Debug)
pub(all) enum TwoCircles {
  /// Each outside the other: `distance − ra − rb`.
  Apart
  /// How far they overlap: `ra + rb − distance`.
  Crossing
  /// One inside the other: `|ra − rb| − distance`.
  Nested
  /// Far edge to far edge: `distance + ra + rb`.
  Overall
  /// Far edge of `a` to near edge of `b`: `distance + ra − rb`.
  FarA
  /// Near edge of `a` to far edge of `b`: `distance − ra + rb`.
  FarB
}

///|
/// How circles of radii `ra` and `rb` lie with centres `distance` apart.
pub fn TwoCircles::of(
  distance : Double,
  ra : Double,
  rb : Double,
) -> TwoCircles {
  if distance >= ra + rb {
    Apart
  } else if distance <= (ra - rb).abs() {
    Nested
  } else {
    Crossing
  }
}

///|
/// Which edges are measured when the far one is asked for on either side.
pub fn TwoCircles::picked(
  distance : Double,
  ra : Double,
  rb : Double,
  far_a : Bool,
  far_b : Bool,
) -> TwoCircles {
  match (far_a, far_b) {
    (true, true) => Overall
    (true, false) => FarA
    (false, true) => FarB
    (false, false) => TwoCircles::of(distance, ra, rb)
  }
}

///|
/// The gap between the edges.
pub fn TwoCircles::gap(
  self : TwoCircles,
  distance : Double,
  ra : Double,
  rb : Double,
) -> Double {
  match self {
    Apart => distance - ra - rb
    Crossing => ra + rb - distance
    Nested => (ra - rb).abs() - distance
    Overall => distance + ra + rb
    FarA => distance + ra - rb
    FarB => distance - ra + rb
  }
}

///|
/// What the dimension reads: `gap`, except that a far edge and a near one stay a
/// positive distance apart once one circle has moved inside the other.
pub fn TwoCircles::measured(
  self : TwoCircles,
  distance : Double,
  ra : Double,
  rb : Double,
) -> Double {
  match self {
    FarA | FarB => self.gap(distance, ra, rb).abs()
    _ => self.gap(distance, ra, rb)
  }
}

///|
/// How far apart the centres are when the gap is `value`.
pub fn TwoCircles::centres_apart(
  self : TwoCircles,
  value : Double,
  ra : Double,
  rb : Double,
) -> Double {
  match self {
    Apart => ra + rb + value
    Crossing => ra + rb - value
    Nested => (ra - rb).abs() - value
    Overall => value - ra - rb
    FarA => value - ra + rb
    FarB => value + ra - rb
  }
}

///|
/// What a constraint asks, by the indices of the points and curves it reads.
/// Lengths are mm and angles radians.
#derive(Eq, Debug)
pub(all) enum ConstraintKind {
  /// The point `q` of a pattern's copy: `p` turned by `angle` about `center` (the
  /// origin of the sketch without one) and moved by `offset` and, for each of at
  /// most two lines, by a distance along it and one square to it.
  PatternPoint(
    p~ : Int32,
    q~ : Int32,
    center~ : Int32?,
    angle~ : Double,
    offset~ : @values.Vec2,
    directions~ : Array[(Int32, @values.Vec2)?],
  )
  /// A copied circle or ellipse has the radius of its original.
  PatternRadius(a~ : Int32, b~ : Int32)
  Coincident(p~ : Int32, q~ : Int32)
  PointOnCurve(p~ : Int32, c~ : Int32)
  /// At the share `at` (0 to 1) of the curve's length from its start.
  PointAlong(p~ : Int32, c~ : Int32, at~ : Double)
  Horizontal(l~ : Int32)
  Vertical(l~ : Int32)
  HorizontalPoints(p~ : Int32, q~ : Int32)
  VerticalPoints(p~ : Int32, q~ : Int32)
  Parallel(a~ : Int32, b~ : Int32)
  /// Two lines, or a line and the circle or arc whose centre it passes through.
  Perpendicular(a~ : Int32, b~ : Int32)
  Collinear(a~ : Int32, b~ : Int32)
  Tangent(a~ : Int32, b~ : Int32)
  /// Two curves that share an end run on with one tangent and curvature.
  Smooth(a~ : Int32, b~ : Int32)
  Equal(a~ : Int32, b~ : Int32)
  Concentric(a~ : Int32, b~ : Int32)
  Midpoint(p~ : Int32, l~ : Int32)
  Symmetric(p~ : Int32, q~ : Int32, l~ : Int32)
  SymmetricLines(a~ : Int32, b~ : Int32, l~ : Int32)
  Fix(p~ : Int32)
  /// The point is where a curve of another sketch crosses the plane of this one:
  /// `world` is that curve and `plane` this sketch's plane, in space.
  Pierce(
    p~ : Int32,
    sketch~ : UInt64,
    curve~ : String,
    plane~ : @values.Plane,
    world~ : Array[@values.Vec3],
  )
  Distance(p~ : Int32, q~ : Int32, value~ : Double)
  DistanceX(p~ : Int32, q~ : Int32, value~ : Double)
  DistanceY(p~ : Int32, q~ : Int32, value~ : Double)
  PointLineDistance(p~ : Int32, l~ : Int32, value~ : Double)
  LineCircleDistance(
    l~ : Int32,
    c~ : Int32,
    value~ : Double,
    inside~ : Bool,
    far~ : Bool,
  )
  PointCircleDistance(
    p~ : Int32,
    c~ : Int32,
    value~ : Double,
    inside~ : Bool,
    far~ : Bool,
    axis~ : LinearAxis,
  )
  CircleCircleDistance(
    a~ : Int32,
    b~ : Int32,
    value~ : Double,
    circles~ : TwoCircles,
    axis~ : LinearAxis,
  )
  Length(l~ : Int32, value~ : Double)
  LineAngle(l~ : Int32, value~ : Double)
  ArcSweep(c~ : Int32, value~ : Double)
  SlotOverallLength(a~ : Int32, b~ : Int32, value~ : Double)
  Radius(c~ : Int32, value~ : Double)
  Diameter(c~ : Int32, value~ : Double)
  /// From line `a` to line `b`, counter-clockwise; `flip` measures from the
  /// other end of `a`.
  Angle(a~ : Int32, b~ : Int32, value~ : Double, flip~ : Bool)
  ArcLength(c~ : Int32, value~ : Double)
  LinearDiameter(p~ : Int32, l~ : Int32, value~ : Double)
  /// The normal distance of the offset that made the curve `output`, by id: the id
  /// stays when a curved boundary retires a corner. `refresh_offsets` drives the
  /// geometry. `reverse` for an offset to the other side.
  OffsetDistance(output~ : String, value~ : Double, reverse~ : Bool)
  /// The spacing of a rectangular pattern along its first direction, or its
  /// second. Driven, it is what the solve finds.
  PatternSpacing(pattern~ : String, second~ : Bool, value~ : Double)
}

///|
/// The value of a dimension.
pub fn ConstraintKind::value(self : ConstraintKind) -> Double? {
  match self {
    Distance(value~, ..)
    | DistanceX(value~, ..)
    | DistanceY(value~, ..)
    | PointLineDistance(value~, ..)
    | LineCircleDistance(value~, ..)
    | PointCircleDistance(value~, ..)
    | CircleCircleDistance(value~, ..)
    | Length(value~, ..)
    | LineAngle(value~, ..)
    | ArcSweep(value~, ..)
    | SlotOverallLength(value~, ..)
    | Radius(value~, ..)
    | Diameter(value~, ..)
    | Angle(value~, ..)
    | ArcLength(value~, ..)
    | LinearDiameter(value~, ..)
    | OffsetDistance(value~, ..)
    | PatternSpacing(value~, ..) => Some(value)
    _ => None
  }
}

///|
/// The same constraint asking for `value`; one that is no dimension is returned
/// as it is.
pub fn ConstraintKind::with_value(
  self : ConstraintKind,
  value : Double,
) -> ConstraintKind {
  match self {
    Distance(p~, q~, ..) => Distance(p~, q~, value~)
    DistanceX(p~, q~, ..) => DistanceX(p~, q~, value~)
    DistanceY(p~, q~, ..) => DistanceY(p~, q~, value~)
    PointLineDistance(p~, l~, ..) => PointLineDistance(p~, l~, value~)
    LineCircleDistance(l~, c~, inside~, far~, ..) =>
      LineCircleDistance(l~, c~, value~, inside~, far~)
    PointCircleDistance(p~, c~, inside~, far~, axis~, ..) =>
      PointCircleDistance(p~, c~, value~, inside~, far~, axis~)
    CircleCircleDistance(a~, b~, circles~, axis~, ..) =>
      CircleCircleDistance(a~, b~, value~, circles~, axis~)
    Length(l~, ..) => Length(l~, value~)
    LineAngle(l~, ..) => LineAngle(l~, value~)
    ArcSweep(c~, ..) => ArcSweep(c~, value~)
    SlotOverallLength(a~, b~, ..) => SlotOverallLength(a~, b~, value~)
    Radius(c~, ..) => Radius(c~, value~)
    Diameter(c~, ..) => Diameter(c~, value~)
    Angle(a~, b~, flip~, ..) => Angle(a~, b~, value~, flip~)
    ArcLength(c~, ..) => ArcLength(c~, value~)
    LinearDiameter(p~, l~, ..) => LinearDiameter(p~, l~, value~)
    OffsetDistance(output~, reverse~, ..) =>
      OffsetDistance(output~, value~, reverse~)
    PatternSpacing(pattern~, second~, ..) =>
      PatternSpacing(pattern~, second~, value~)
    other => other
  }
}

///|
pub fn ConstraintKind::is_angle(self : ConstraintKind) -> Bool {
  self is (Angle(..) | LineAngle(..) | ArcSweep(..))
}

///|
/// The points and the curves the constraint refers to.
pub fn ConstraintKind::indices(
  self : ConstraintKind,
) -> (Array[Int32], Array[Int32]) {
  match self {
    PatternPoint(p~, q~, center~, directions~, ..) =>
      (
        match center {
          Some(c) => [p, q, c]
          None => [p, q]
        },
        directions.filter_map(d => d.map(d => d.0)),
      )
    PatternRadius(a~, b~) => ([], [a, b])
    PatternSpacing(..) => ([], [])
    Coincident(p~, q~)
    | HorizontalPoints(p~, q~)
    | VerticalPoints(p~, q~)
    | Distance(p~, q~, ..)
    | DistanceX(p~, q~, ..)
    | DistanceY(p~, q~, ..) => ([p, q], [])
    PointOnCurve(p~, c~)
    | PointAlong(p~, c~, ..)
    | PointCircleDistance(p~, c~, ..) => ([p], [c])
    Horizontal(l~) | Vertical(l~) | Length(l~, ..) | LineAngle(l~, ..) =>
      ([], [l])
    Radius(c~, ..) | Diameter(c~, ..) | ArcSweep(c~, ..) | ArcLength(c~, ..) =>
      ([], [c])
    Parallel(a~, b~)
    | Perpendicular(a~, b~)
    | Collinear(a~, b~)
    | Tangent(a~, b~)
    | Smooth(a~, b~)
    | Equal(a~, b~)
    | Concentric(a~, b~)
    | Angle(a~, b~, ..)
    | SlotOverallLength(a~, b~, ..)
    | CircleCircleDistance(a~, b~, ..) => ([], [a, b])
    Midpoint(p~, l~)
    | PointLineDistance(p~, l~, ..)
    | LinearDiameter(p~, l~, ..) => ([p], [l])
    LineCircleDistance(l~, c~, ..) => ([], [l, c])
    Symmetric(p~, q~, l~) => ([p, q], [l])
    SymmetricLines(a~, b~, l~) => ([], [a, b, l])
    OffsetDistance(..) => ([], [])
    // The pierced curve has no index here.
    Fix(p~) | Pierce(p~, ..) => ([p], [])
  }
}

///|
/// What makes two constraints that are no dimensions the same one.
fn same_key(k : ConstraintKind) -> (Int32, Int32, Int32, Int32)? {
  fn pair(tag : Int32, x : Int32, y : Int32, l : Int32) {
    if x <= y {
      Some((tag, x, y, l))
    } else {
      Some((tag, y, x, l))
    }
  }

  match k {
    Coincident(p~, q~) => pair(0, p, q, 0)
    PointOnCurve(p~, c~) => Some((1, p, c, 0))
    Horizontal(l~) => Some((2, l, 0, 0))
    Vertical(l~) => Some((3, l, 0, 0))
    HorizontalPoints(p~, q~) => pair(4, p, q, 0)
    VerticalPoints(p~, q~) => pair(5, p, q, 0)
    Parallel(a~, b~) => pair(6, a, b, 0)
    Perpendicular(a~, b~) => pair(7, a, b, 0)
    Collinear(a~, b~) => pair(8, a, b, 0)
    Tangent(a~, b~) => pair(9, a, b, 0)
    Equal(a~, b~) => pair(10, a, b, 0)
    Concentric(a~, b~) => pair(11, a, b, 0)
    Midpoint(p~, l~) => Some((12, p, l, 0))
    Symmetric(p~, q~, l~) => pair(13, p, q, l)
    Fix(p~) => Some((14, p, 0, 0))
    Smooth(a~, b~) => pair(15, a, b, 0)
    SymmetricLines(a~, b~, l~) => pair(16, a, b, l)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Constraint {
  id : String
  mut kind : ConstraintKind
  /// The parameter that gives the value, by name.
  mut param : String?
  /// A reference dimension: it measures the sketch and constrains nothing.
  mut driven : Bool
  /// The parameter that has what a driven dimension measures, by name.
  mut driven_param : String?
  /// Where a dimension's text was placed, in the dimension's own frame.
  mut text : @values.Vec2?
  mut tolerance : DimensionTolerance?
  mut role : DimensionRole
  /// How many like features a dimension stands for.
  mut count : UInt32?
}

///|
/// A constraint that drives, with nothing said about how it is shown.
pub fn Constraint::of(
  id : String,
  kind : ConstraintKind,
  param? : String,
) -> Constraint {
  {
    id,
    kind,
    param,
    driven: false,
    driven_param: None,
    text: None,
    tolerance: None,
    role: Normal,
    count: None,
  }
}

///|
/// Set what a dimension asks for.
pub fn Constraint::set_value(self : Constraint, value : Double) -> Unit {
  self.kind = self.kind.with_value(value)
}

///|
/// Points, curves and constraints. Point 0 is the origin, fixed.
#derive(Eq, Debug)
pub struct Sketch {
  mut points : Array[SPoint]
  mut curves : Array[Curve]
  mut constraints : Array[Constraint]
  /// Offsets of lines, arcs and circles.
  mut offsets : Array[OffsetChain]
  /// Offsets of single free-form curves, linked to them.
  mut freeform_offsets : Array[FreeformOffset]
  /// Trimmed offsets of chains with a free-form curve in them.
  mut freeform_chain_offsets : Array[FreeformChainOffset]
  /// The patterns: their relations are constraints of the sketch.
  mut patterns : Array[SketchPattern]
  mut groups : Array[SketchGroup]
  /// The links to geometry outside the sketch.
  mut links : Array[Link]
  /// 3D curves and the constraints between them, as the design has them.
  mut wires : Array[WireRecord]
  mut wire_constraints : Array[WireRecord]
  mut wires_joined : Bool
  /// The formulas curves were drawn from.
  mut equations : Array[EquationCurve]
  mut view : SketchView
  priv mut counters : Map[String, UInt64]
}

///|
pub fn Sketch::new() -> Sketch {
  {
    points: [SPoint::at("origin", @values.vec2_zero, fixed=true)],
    curves: [],
    constraints: [],
    offsets: [],
    freeform_offsets: [],
    freeform_chain_offsets: [],
    patterns: [],
    groups: [],
    links: [],
    wires: [],
    wire_constraints: [],
    wires_joined: false,
    equations: [],
    view: SketchView::default(),
    counters: Map([]),
  }
}

///|
/// A copy sharing nothing with this sketch.
pub fn Sketch::copy(self : Sketch) -> Sketch {
  {
    points: self.points.map(p => { ..p, }),
    curves: self.curves.map(c => { ..c, }),
    constraints: self.constraints.map(c => { ..c, }),
    offsets: self.offsets.map(o => o.copy()),
    freeform_offsets: self.freeform_offsets.copy(),
    freeform_chain_offsets: self.freeform_chain_offsets.map(o => o.copy()),
    patterns: self.patterns.map(p => p.copy()),
    groups: self.groups.map(b => b.copy()),
    links: self.links.copy(),
    wires: self.wires.copy(),
    wire_constraints: self.wire_constraints.copy(),
    wires_joined: self.wires_joined,
    equations: self.equations.copy(),
    view: { ..self.view, },
    counters: self.counters.copy(),
  }
}

///|
/// Take over what `other` holds.
pub fn Sketch::become(self : Sketch, other : Sketch) -> Unit {
  self.points = other.points
  self.curves = other.curves
  self.constraints = other.constraints
  self.offsets = other.offsets
  self.freeform_offsets = other.freeform_offsets
  self.freeform_chain_offsets = other.freeform_chain_offsets
  self.patterns = other.patterns
  self.groups = other.groups
  self.links = other.links
  self.wires = other.wires
  self.wire_constraints = other.wire_constraints
  self.wires_joined = other.wires_joined
  self.equations = other.equations
  self.view = other.view
  self.counters = other.counters
}

///|
fn in_range(p : @values.Vec2) -> Bool {
  p.is_finite() && p.x.abs() < MAX_COORD && p.y.abs() < MAX_COORD
}

///|
fn radius_in_range(r : Double) -> Bool {
  @values.is_finite(r) && r > 1.0e-9 && r < MAX_COORD
}

///|
fn check_pos(p : @values.Vec2) -> Unit raise SketchError {
  if !in_range(p) {
    raise Invalid("point [\{p.x}, \{p.y}]")
  }
}

///|
fn Sketch::id_taken(self : Sketch, id : String) -> Bool {
  self.points.any(p => p.id == id) ||
  self.curves.any(c => c.id == id) ||
  self.constraints.any(c => c.id == id) ||
  self.offsets.any(o => o.topology is Some(t) && t.reserves(id)) ||
  self.patterns.any(p => p.id == id) ||
  self.groups.any(b => b.id == id) ||
  self.links.any(l => l.id == id) ||
  self.wires.any(w => w.id == id) ||
  self.wire_constraints.any(c => c.id == id)
}

///|
fn Sketch::ids_in_use(self : Sketch) -> Set[String] {
  let ids = Set([])
  for p in self.points {
    ids.insert(p.id)
  }
  for c in self.curves {
    ids.insert(c.id)
  }
  for c in self.constraints {
    ids.insert(c.id)
  }
  for p in self.patterns {
    ids.insert(p.id)
  }
  for b in self.groups {
    ids.insert(b.id)
  }
  for l in self.links {
    ids.insert(l.id)
  }
  for w in self.wires {
    ids.insert(w.id)
  }
  for c in self.wire_constraints {
    ids.insert(c.id)
  }
  for o in self.offsets {
    if o.topology is Some(t) {
      ids.insert(t.id)
      for r in t.roles {
        ids.insert(r.output)
      }
    }
  }
  ids
}

///|
/// The next free id of a prefix: the counter goes on past ids since deleted. Asks
/// `taken`, every id in use, instead of searching the sketch when given.
fn Sketch::next_id(
  self : Sketch,
  prefix : String,
  taken? : Set[String],
) -> String raise SketchError {
  let mut budget = self.points.length() +
    self.curves.length() +
    self.constraints.length() +
    self.patterns.length() +
    self.groups.length() +
    self.links.length() +
    self.wires.length() +
    self.wire_constraints.length() +
    1
  for o in self.offsets {
    if o.topology is Some(t) {
      budget += t.roles.length() + 1
    }
  }
  let mut n = self.counters.get(prefix).unwrap_or(0UL)
  // Every id in use, looked up once when the first one tried is taken.
  let mut used = taken
  for _ in 0..<budget {
    if n == 0xffffffffffffffffUL {
      raise Invalid("sketch identity counter exhausted")
    }
    n += 1UL
    let id = "\{prefix}\{n}"
    let taken = match used {
      Some(ids) => ids.contains(id)
      None => self.id_taken(id)
    }
    if !taken {
      self.counters[prefix] = n
      return id
    }
    if used is None {
      used = Some(self.ids_in_use())
    }
  }
  raise TooLarge
}

///|
fn Sketch::new_id(
  self : Sketch,
  id : String?,
  prefix : String,
) -> String raise SketchError {
  match id {
    Some("") => raise Invalid("empty id")
    Some(i) => if self.id_taken(i) { raise Duplicate(i) } else { i }
    None => self.next_id(prefix)
  }
}

///|
fn Sketch::curve_id(
  self : Sketch,
  id : String?,
  prefix : String,
) -> String raise SketchError {
  if self.curves.length() >= max_curves() {
    raise TooLarge
  }
  self.new_id(id, prefix)
}

///|
/// Add a free point; its index.
pub fn Sketch::add_point(
  self : Sketch,
  p : @values.Vec2,
  id? : String,
) -> Int32 raise SketchError {
  check_pos(p)
  if self.points.length() >= max_points() {
    raise TooLarge
  }
  let id = self.new_id(id, "p")
  self.points.push(SPoint::at(id, p))
  self.points.length() - 1
}

///|
/// A point made for a curve: `<curve>.<role>`, or the next free point id.
fn Sketch::own_point(
  self : Sketch,
  curve : String,
  role : String,
  p : @values.Vec2,
) -> Int32 raise SketchError {
  let id = "\{curve}.\{role}"
  if self.id_taken(id) {
    self.add_point(p)
  } else {
    self.add_point(p, id~)
  }
}

///|
/// The point asked for when the sketch holds it.
fn Sketch::given_point(self : Sketch, i : Int32?) -> Int32? {
  match i {
    Some(k) if k >= 0 && k < self.points.length() => i
    _ => None
  }
}

///|
fn Sketch::push_curve(self : Sketch, id : String, kind : CurveKind) -> Int32 {
  self.curves.push(Curve::of(id, kind))
  self.curves.length() - 1
}

///|
/// A line between two points the sketch holds; its index.
pub fn Sketch::add_line_pts(
  self : Sketch,
  a : Int32,
  b : Int32,
  id? : String,
) -> Int32 raise SketchError {
  let n = self.points.length()
  if a < 0 || b < 0 || a >= n || b >= n || a == b {
    raise Invalid("line needs two distinct points")
  }
  let id = self.curve_id(id, "l")
  self.push_curve(id, Line(a~, b~))
}

///|
/// A line from `p0` to `p1`, starting at the point `a` and ending at `b` where
/// they are given; its index.
pub fn Sketch::add_line(
  self : Sketch,
  p0 : @values.Vec2,
  p1 : @values.Vec2,
  a? : Int32,
  b? : Int32,
  id? : String,
) -> Int32 raise SketchError {
  check_pos(p0)
  check_pos(p1)
  let id = self.curve_id(id, "l")
  let a = match self.given_point(a) {
    Some(i) => i
    None => self.own_point(id, "start", p0)
  }
  let b = match self.given_point(b) {
    Some(i) if i != a => i
    _ => self.own_point(id, "end", p1)
  }
  self.add_line_pts(a, b, id~)
}

///|
/// A circle, about the point `c` where it is given; its index.
pub fn Sketch::add_circle(
  self : Sketch,
  center : @values.Vec2,
  r : Double,
  c? : Int32,
  id? : String,
) -> Int32 raise SketchError {
  if !radius_in_range(r) {
    raise Invalid("radius \{r}")
  }
  let id = self.curve_id(id, "c")
  let c = match self.given_point(c) {
    Some(i) => i
    None => self.own_point(id, "center", center)
  }
  self.push_curve(id, Circle(c~, r~))
}

///|
/// The arc about `center` counter-clockwise from `p0` to the direction of `p1`,
/// on the points `c`, `a` and `b` where they are given; its index.
pub fn Sketch::add_arc(
  self : Sketch,
  center : @values.Vec2,
  p0 : @values.Vec2,
  p1 : @values.Vec2,
  c? : Int32,
  a? : Int32,
  b? : Int32,
  id? : String,
) -> Int32 raise SketchError {
  let r = center.dist(p0)
  if !radius_in_range(r) {
    raise Invalid("degenerate arc")
  }
  let p1 = match (p1 - center).normalized() {
    Some(d) => center + d.scale(r)
    None => raise Invalid("degenerate arc")
  }
  let id = self.curve_id(id, "a")
  let c = match self.given_point(c) {
    Some(i) => i
    None => self.own_point(id, "center", center)
  }
  let a = match self.given_point(a) {
    Some(i) => i
    None => self.own_point(id, "start", p0)
  }
  let b = match self.given_point(b) {
    Some(i) if i != a => i
    _ => self.own_point(id, "end", p1)
  }
  self.push_curve(id, Arc(c~, a~, b~))
}

///|
/// The id of a constraint that already says what `kind` does. Two dimensions
/// are never the same.
pub fn Sketch::same_constraint(self : Sketch, kind : ConstraintKind) -> String? {
  // A pierce names a curve of another sketch, by id.
  if kind is Pierce(p~, sketch~, curve~, ..) {
    for c in self.constraints {
      if c.kind is Pierce(p=q, sketch=s, curve=k, ..) &&
        q == p &&
        s == sketch &&
        k == curve {
        return Some(c.id)
      }
    }
    return None
  }
  guard same_key(kind) is Some(want) else { return None }
  for c in self.constraints {
    if same_key(c.kind) is Some(key) && key == want {
      return Some(c.id)
    }
  }
  None
}

///|
/// Add a constraint once it is checked; its id, or that of the one that already
/// says the same.
pub fn Sketch::add_constraint(
  self : Sketch,
  kind : ConstraintKind,
  param? : String,
) -> String raise SketchError {
  self.validate(kind)
  if self.same_constraint(kind) is Some(same) {
    return same
  }
  if self.constraints.length() >= max_constraints() {
    raise TooLarge
  }
  let id = self.next_id("k")
  self.constraints.push(Constraint::of(id, kind, param?))
  id
}

///|
/// The position of a point.
pub fn Sketch::point(self : Sketch, i : Int32) -> @values.Vec2? {
  self.points.get(i).map(p => p.pos)
}

///|
/// The radius of a circle or arc.
pub fn Sketch::radius(self : Sketch, ci : Int32) -> Double? {
  match self.curves.get(ci) {
    Some({ kind: Circle(r~, ..), .. }) => Some(r)
    Some({ kind: Arc(c~, a~, ..), .. }) =>
      match (self.point(c), self.point(a)) {
        (Some(c), Some(a)) => Some(c.dist(a))
        _ => None
      }
    _ => None
  }
}

///|
/// The centre of a circle, arc or ellipse.
pub fn Sketch::center(self : Sketch, ci : Int32) -> @values.Vec2? {
  match self.curves.get(ci) {
    Some({ kind: Circle(c~, ..) | Arc(c~, ..) | Ellipse(c~, ..), .. }) =>
      self.point(c)
    _ => None
  }
}

///|
fn Sketch::is_line(self : Sketch, c : Int32) -> Bool {
  self.curves.get(c) is Some({ kind: Line(..), .. })
}

///|
fn Sketch::is_arc(self : Sketch, c : Int32) -> Bool {
  self.curves.get(c) is Some({ kind: Arc(..), .. })
}

///|
fn Sketch::is_round(self : Sketch, c : Int32) -> Bool {
  self.curves.get(c) is Some({ kind: Circle(..) | Arc(..), .. })
}

///|
fn Sketch::is_infinite(self : Sketch, c : Int32) -> Bool {
  self.curves.get(c) is Some({ infinite: true, .. })
}

///|
fn Sketch::name(self : Sketch, c : Int32) -> String {
  match self.curves.get(c) {
    Some(c) => c.id
    None => ""
  }
}

///|
/// Is each point held: fixed, placed by a link, fixed by a constraint, pierced, or
/// a point of a fixed curve.
pub fn Sketch::fixed_points(self : Sketch) -> Array[Bool] {
  let out = self.points.map(p => p.is_held())
  fn set(i : Int32) {
    if i >= 0 && i < out.length() {
      out[i] = true
    }
  }

  for c in self.constraints {
    if c.kind is (Fix(p~) | Pierce(p~, ..)) {
      set(p)
    }
  }
  for c in self.curves {
    if c.fixed {
      for p in c.kind.point_ids() {
        set(p)
      }
    }
  }
  out
}

///|
/// The value of every dimension, by constraint id.
pub fn Sketch::driving_values(self : Sketch) -> Map[String, Double] {
  let out = Map([])
  for c in self.constraints {
    if c.kind.value() is Some(v) {
      out[c.id] = v
    }
  }
  out
}
