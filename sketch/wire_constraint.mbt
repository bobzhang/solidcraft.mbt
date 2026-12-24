// 3D curves and the constraints among the points they are drawn through, as they are read
// from what a sketch keeps of them, checked and written back. Ported from
// `crates/sketch/src/wire_solve.rs` and `crates/sketch/src/wire.rs`; `wire_solve.mbt` has
// the solve.
//
// Not ported: what adds, moves, breaks or removes 3D curves and constraints. The original
// refuses a design whose 3D curves or constraints can't be read or are not right; here
// only what works with them does.

///|
/// Most a 3D length dimension may ask for, in millimetres.
const MAX_WIRE_LENGTH : Double = 1.0e6

///|
/// The shortest distance a 3D dimension drives: a distance of nothing has no direction.
const MIN_WIRE_DISTANCE : Double = 1.0e-6

///|
/// An angle this close to 0 or 180 degrees holds the lines parallel.
const PARALLEL_ANGLE : Double = 1.0e-9

///|
/// Most points one 3D curve may have.
const MAX_WIRE_POINTS : Int32 = 100000

///|
/// Most 3D curves of a sketch.
const MAX_WIRES : Int32 = 20000

///|
/// Most points of all the 3D curves of a sketch.
const MAX_ALL_WIRE_POINTS : Int32 = 1000000

///|
/// Most a chord of a sampled 3D arc is off the arc.
const WIRE_ARC_TOL : Double = 1.0e-3

///|
/// Fewest control points of a 3D control point spline.
const MIN_CONTROL_POINTS : Int32 = 3

///|
/// Samples of each knot span of a 3D control point spline.
const CONTROL_SPAN_SAMPLES : Int32 = 24

///|
/// Where the design has what 3D constraints of a sketch are held to besides its 3D curves,
/// in the coordinates of the component the sketch is in.
#derive(Eq, Debug)
pub(all) struct WirePlaces {
  /// The plane of the sketch, through which its points and planar curves are in space.
  plane : @values.Plane?
  /// The plane of the model a 3D constraint is held to, by the id of the constraint.
  /// Origin planes that a constraint has by name (`xy`, `yz`, `xz`) need not be here.
  planes : Map[String, @values.Plane]
}

///|
/// Nothing is known.
pub fn WirePlaces::default() -> WirePlaces {
  { plane: None, planes: Map([]), }
}

///|
/// One of the points a 3D curve is drawn through, or a point it is held to: `index` counts
/// the points of the curve `wire`. For a curve taken from the model 0 is its start and 1
/// its end; for a planar point or line `wire` is its id.
#derive(Eq, Hash, Debug)
pub(all) struct WirePoint {
  wire : String
  index : Int32
}

///|
/// An arc in space, from `start` counter-clockwise about `normal`.
priv struct WireArc {
  center : @values.Vec3
  normal : @values.Vec3
  radius : Double
  start : @values.Vec3
  end : @values.Vec3
}

///|
/// The exact curve of a 3D curve taken from the model, as far as a constraint can be held
/// to it.
priv enum ExactCurve {
  Straight(@values.Vec3, @values.Vec3)
  Round(
    center~ : @values.Vec3,
    x~ : @values.Vec3,
    y~ : @values.Vec3,
    radius~ : Double,
  )
  Free
}

///|
/// A 3D curve of a sketch.
priv struct SpaceCurve {
  id : String
  pts : Array[@values.Vec3]
  /// It is fixed in the world, and does not follow the sketch's component.
  in_world : Bool
  link : String?
  fit : Array[@values.Vec3]
  arc : WireArc?
  /// The degree of a control point spline.
  control : Int32?
  exact : Array[ExactCurve]
}

///|
fn Place::wire_arc(self : Place, value : Json) -> WireArc raise SketchError {
  let o = self.object(value)
  let vec = (at : Place, v) => at.vec3(v)
  {
    center: o.read("center", vec),
    normal: o.read("normal", vec),
    radius: o.real("radius"),
    start: o.read("start", vec),
    end: o.read("end", vec),
  }
}

///|
fn Place::exact_curve(
  self : Place,
  value : Json,
) -> ExactCurve raise SketchError {
  self
  .object(value)
  .read("curve", (at, v) => {
    let o = at.object(v)
    let vec = (at : Place, v) => at.vec3(v)
    match o.text("kind") {
      "line" => Straight(o.read("start", vec), o.read("end", vec))
      "circle" => {
        let radius = o.real("radius")
        o.read("frame", (at, v) => {
          let o = at.object(v)
          Round(
            center=o.read("origin", vec),
            x=o.read("x_axis", vec),
            y=o.read("y_axis", vec),
            radius~,
          )
        })
      }
      _ => Free
    }
  })
}

///|
/// The curve as it was saved.
fn WireRecord::space_curve(self : WireRecord) -> SpaceCurve raise SketchError {
  let place : Place = {
    path: "3D curve \{self.id}",
    unknown: [],
    strict: false,
  }
  let o = place.object(self.saved)
  let vecs = (at : Place, v) => at.list(v, (at, v) => at.vec3(v))
  if o.read_some("ink_diameter", (at, v) => at.real(v)) is Some(d) &&
    !(d >= 1.0e-9 && d <= 1.0e9) {
    raise wires_invalid()
  }
  {
    id: self.id,
    pts: o.read("pts", vecs),
    in_world: o.word("space", true, word => {
      match word {
        "world" => Some(true)
        "component" => Some(false)
        _ => None
      }
    }),
    link: self.link,
    fit: o.read_or("fit", [], vecs),
    arc: o.read_some("arc", (at, v) => at.wire_arc(v)),
    control: o.read_some("control", (at, v) => {
      let o = at.object(v)
      o.read("degree", (at, v) => at.byte(v))
    }),
    exact: o.list("exact", (at, v) => at.exact_curve(v)),
  }
}

///|
/// The curve drawn through other points, already sampled.
fn WireRecord::redrawn(
  self : WireRecord,
  fit : Array[@values.Vec3],
  arc : WireArc?,
  pts : Array[@values.Vec3],
) -> WireRecord {
  guard self.saved is Object(fields) else { return self }
  let fields = fields.copy()
  fields["fit"] = Json::array(fit.map(p => p.to_json()))
  fields["pts"] = Json::array(pts.map(p => p.to_json()))
  match arc {
    Some(arc) =>
      fields["arc"] = {
        "center": arc.center.to_json(),
        "normal": arc.normal.to_json(),
        "radius": Json::number(arc.radius),
        "start": arc.start.to_json(),
        "end": arc.end.to_json(),
      }
    None => fields.remove("arc")
  }
  { ..self, saved: Json::object(fields), }
}

///|
/// Is it drawn, and not taken from the model.
fn SpaceCurve::is_drawn(self : SpaceCurve) -> Bool {
  self.link is None && !self.fit.is_empty()
}

///|
fn SpaceCurve::is_line(self : SpaceCurve) -> Bool {
  self.fit.length() == 2 && self.arc is None
}

///|
/// The samples the drawn spline or line has with the points `fit`.
fn SpaceCurve::samples_of(
  self : SpaceCurve,
  fit : Array[@values.Vec3],
) -> Array[@values.Vec3] raise SketchError {
  match self.control {
    Some(degree) => drawn_control(fit, degree)
    None => drawn_polyline(fit)
  }
}

///|
/// The circle through three points, from the first through the second to the third. None
/// for points in a line or at one place, and for a circle out of range.
fn arc_from_3_points(
  start : @values.Vec3,
  through : @values.Vec3,
  end : @values.Vec3,
) -> WireArc? {
  let len2 = (p : @values.Vec3) => @geom.Vec3Geom::len2(p)
  let b = through - start
  let c = end - start
  if len2(b) < 1.0e-18 || len2(c) < 1.0e-18 {
    return None
  }
  let n = cross3(b, c)
  // Points in a line make `n` vanish beside the lengths of the chords.
  if len2(n) < 1.0e-18 * len2(b) * len2(c) {
    return None
  }
  guard @geom.Vec3Geom::normalized(n) is Some(normal) else { return None }
  let center = start +
    (cross3(n, b).scale(len2(c)) + cross3(c, n).scale(len2(b))).scale(
      0.5 / len2(n),
    )
  let radius = dist3(center, start)
  guard center.is_finite() && radius_in_range(radius) else { return None }
  Some({ center, normal, radius, start, end, })
}

///|
/// The angle the arc turns through, above 0 and up to a whole turn.
fn WireArc::sweep(self : WireArc) -> Double {
  let u = self.start - self.center
  let v = self.end - self.center
  let a = @det.atan2(dot3(cross3(u, v), self.normal), dot3(u, v))
  if a <= 0.0 {
    a + @values.TAU
  } else {
    a
  }
}

///|
/// The arc as chords that stay within `tol` of it.
fn WireArc::polyline(self : WireArc, tol : Double) -> Array[@values.Vec3] {
  let sweep = self.sweep()
  if !(self.radius > 0.0) ||
    !@values.is_finite(self.radius) ||
    !@values.is_finite(sweep) {
    return [self.start, self.end]
  }
  let max_step = fmax(
    2.0 * @det.acos(1.0 - clamp(tol / self.radius, 0.0, 1.0)),
    1.0e-4,
  )
  let steps = (sweep / max_step).ceil().to_int()
  let n = if steps < 2 {
    2
  } else if steps > MAX_WIRE_POINTS {
    MAX_WIRE_POINTS
  } else {
    steps
  }
  let u = self.start - self.center
  let e = cross3(self.normal, u)
  Array::makei(n + 1, k => {
    if k == n {
      self.end
    } else {
      let t = sweep * k.to_double() / n.to_double()
      self.center + u.scale(@det.cos(t)) + e.scale(@det.sin(t))
    }
  })
}

///|
/// The samples of the control point spline of this degree over `ctrl`: each knot span as
/// its Bézier piece, sampled evenly. None when it can't be worked out.
fn control_samples(
  ctrl : Array[@values.Vec3],
  degree : Int32,
) -> Array[@values.Vec3]? {
  let n = ctrl.length()
  if n < 2 || degree < 1 {
    return None
  }
  let k = if degree < n - 1 { degree } else { n - 1 }
  let spans = if n - k > 1 { n - k } else { 1 }
  let knots = Array::make(k + 1, 0.0)
  let breaks = [0.0]
  for i in 1..<spans {
    let knot = i.to_double() / spans.to_double()
    knots.push(knot)
    breaks.push(knot)
  }
  breaks.push(1.0)
  for _ in 0..<=k {
    knots.push(1.0)
  }
  let points = ctrl.map(p => @geom.HPoint::weighted(p, 1.0))
  let out = [ctrl[0]]
  for s in 1..<breaks.length() {
    let piece = @nurbs.segment(k, knots, points, breaks[s - 1], breaks[s]).1 catch {
        _ => return None
      }
    for i in 1..<=CONTROL_SPAN_SAMPLES {
      let at = i.to_double() / CONTROL_SPAN_SAMPLES.to_double()
      guard @geom.bezier_point(piece, at).project() is Some(p) else {
        return None
      }
      out.push(p)
    }
  }
  // The curve ends on its last control point, not on one rounded beside it.
  out[out.length() - 1] = ctrl[n - 1]
  Some(out)
}

///|
/// The polyline of a control point spline over the points.
fn drawn_control(
  ctrl : Array[@values.Vec3],
  degree : Int32,
) -> Array[@values.Vec3] raise SketchError {
  if ctrl.length() < MIN_CONTROL_POINTS || ctrl.length() > MAX_FIT_POINTS {
    raise Invalid(
      "a 3D control point spline needs \{MIN_CONTROL_POINTS} to \{MAX_FIT_POINTS} control points",
    )
  }
  if degree < 1 || degree > @values.MAX_BEZIER_DEGREE {
    raise Invalid(
      "a 3D control point spline has degree 1 to \{@values.MAX_BEZIER_DEGREE}",
    )
  }
  if !ctrl.all(in_range3) {
    raise Invalid("3D point out of range")
  }
  for i in 1..<ctrl.length() {
    if dist3(ctrl[i - 1], ctrl[i]) < 1.0e-9 {
      raise Invalid("neighbouring control points of a 3D curve must differ")
    }
  }
  guard control_samples(ctrl, degree) is Some(pts) && pts.all(in_range3) else {
    raise Invalid("3D spline samples out of range")
  }
  pts
}

///|
fn wires_invalid() -> SketchError {
  Invalid("3D curve arrays, ids or point bounds are invalid")
}

///|
/// Is a saved arc in range, with its ends on its circle.
fn WireArc::is_consistent(self : WireArc, fit : Array[@values.Vec3]) -> Bool {
  let on_circle = (p : @values.Vec3) => {
    (dist3(self.center, p) - self.radius).abs() <
    1.0e-6 * fmax(self.radius, 1.0)
  }
  in_range3(self.center) &&
  in_range3(self.start) &&
  in_range3(self.end) &&
  self.normal.is_finite() &&
  (len3(self.normal) - 1.0).abs() < 1.0e-6 &&
  radius_in_range(self.radius) &&
  fit.length() == 3 &&
  on_circle(self.start) &&
  on_circle(self.end)
}

///|
/// The 3D curves of the sketch, checked as the original checks those of a design.
fn Sketch::space_curves(self : Sketch) -> Array[SpaceCurve] raise SketchError {
  if self.wires.length() > MAX_WIRES {
    raise Invalid("too many 3D curves")
  }
  let out = []
  let ids = Set([])
  let mut work = 0
  let bad_id = (id : String) => id.is_empty() || byte_length(id) > 512
  for record in self.wires {
    let w = record.space_curve()
    let (pts, fit) = (w.pts.length(), w.fit.length())
    if pts > MAX_WIRE_POINTS || fit > MAX_FIT_POINTS {
      raise wires_invalid()
    }
    work += pts + fit
    if work > MAX_ALL_WIRE_POINTS ||
      bad_id(w.id) ||
      ids.contains(w.id) ||
      (w.link is Some(link) && bad_id(link)) ||
      pts == 0 ||
      (pts == 1 && fit != 1 && !(fit == 0 && w.link is Some(_))) ||
      !w.pts.all(in_range3) ||
      !w.fit.all(in_range3) ||
      (w.arc is Some(arc) && !arc.is_consistent(w.fit)) ||
      (
        w.control is Some(degree) &&
        (
          degree < 1 ||
          degree > @values.MAX_BEZIER_DEGREE ||
          fit < MIN_CONTROL_POINTS ||
          w.link is Some(_) ||
          w.arc is Some(_) ||
          !w.exact.is_empty()
        )
      ) {
      raise wires_invalid()
    }
    ids.insert(w.id)
    out.push(w)
  }
  out
}

///|
/// An axis of the space the 3D curves are in.
priv enum SpaceAxis {
  X
  Y
  Z
}

///|
fn SpaceAxis::unit(self : SpaceAxis) -> @values.Vec3 {
  match self {
    X => @values.vec3_x
    Y => @values.vec3_y
    Z => @values.vec3_z
  }
}

///|
/// The plane a 3D constraint is held to, with a point on it and its normal.
priv enum PlaneOf {
  /// A plane through the origin of the space the 3D curves are in.
  Origin(@values.Vec3)
  /// A plane of the model; `frame` is none while nothing says where it is.
  Model(source~ : String, frame~ : (@values.Vec3, @values.Vec3)?)
}

///|
fn PlaneOf::frame(self : PlaneOf) -> (@values.Vec3, @values.Vec3)? {
  match self {
    Origin(normal) => Some((@values.vec3_zero, normal))
    Model(frame~, ..) => frame
  }
}

///|
/// The frame for a residual; one that is not known reads as no plane. The solve leaves
/// such a constraint out.
fn PlaneOf::frame_or_none(self : PlaneOf) -> (@values.Vec3, @values.Vec3) {
  self.frame().unwrap_or((@values.vec3_zero, @values.vec3_zero))
}

///|
/// What a 3D constraint asks for. Its points and lines are drawn 3D curves, which the
/// solve moves, or what they are held to: a 3D curve taken from the model, or a point or
/// curve of the sketch's own plane.
priv enum WireLaw {
  Coincident3(WirePoint, WirePoint)
  /// On the infinite line.
  PointOnLine3(p~ : WirePoint, line~ : String)
  Midpoint3(p~ : WirePoint, line~ : String)
  Fix3(p~ : WirePoint, at~ : @values.Vec3)
  AlongAxis3(line~ : String, axis~ : SpaceAxis)
  Distance3(WirePoint, WirePoint, value~ : Double)
  /// `reversed` when the second point was before the first along the axis.
  AxisDistance3(
    WirePoint,
    WirePoint,
    axis~ : SpaceAxis,
    reversed~ : Bool,
    value~ : Double,
  )
  /// Between the lines' directions, each from its start, or from its end when reversed.
  Angle3(
    String,
    String,
    a_reversed~ : Bool,
    b_reversed~ : Bool,
    value~ : Double,
  )
  Radius3(arc~ : String, value~ : Double)
  Parallel3(String, String)
  Perpendicular3(String, String)
  Collinear3(String, String)
  /// Lines as long as each other, or arcs with one radius.
  Equal3(String, String, arcs~ : Bool)
  /// The end `line_end` (0 or 1) of the line on the end `arc_end` (0 or 2) of the arc,
  /// leaving it the way the arc runs on.
  Tangent3(line~ : String, arc~ : String, line_end~ : Int32, arc_end~ : Int32)
  ParallelToPlane3(line~ : String, plane~ : PlaneOf)
  PerpendicularToPlane3(line~ : String, plane~ : PlaneOf)
  /// `end` is none for a line that touches a circle anywhere, or the point of the curve
  /// that is on the target.
  TangentCurve3(
    curve~ : String,
    target~ : String,
    end~ : Int32?,
    curve_is_arc~ : Bool,
  )
  TangentToPlane3(
    curve~ : String,
    plane~ : PlaneOf,
    end~ : Int32?,
    curve_is_arc~ : Bool,
  )
  OnPlane3(p~ : WirePoint, plane~ : PlaneOf)
  PlaneDistance3(
    p~ : WirePoint,
    plane~ : PlaneOf,
    reversed~ : Bool,
    value~ : Double,
  )
  PlaneAngle3(
    line~ : String,
    plane~ : PlaneOf,
    reversed~ : Bool,
    value~ : Double,
  )
  /// On the infinite line or the whole circle of the curve.
  PointOnCurve3(p~ : WirePoint, curve~ : String)
}

///|
/// A 3D constraint of a sketch.
priv struct SpaceLaw {
  id : String
  law : WireLaw
  param : String?
  driven : Bool
  /// The expressions that place a point that is fixed.
  exprs : Array[String?]
}

///|
fn Place::wire_point(self : Place, value : Json) -> WirePoint raise SketchError {
  let o = self.object(value)
  { wire: o.text("wire"), index: o.whole("index"), }
}

///|
fn Place::plane_of(
  self : Place,
  value : Json,
  resolved : @values.Plane?,
) -> PlaneOf raise SketchError {
  if value is String(_) {
    return self.word(value, word => {
      match word {
        "xy" => Some(Origin(@values.vec3_z))
        "yz" => Some(Origin(@values.vec3_x))
        "xz" => Some(Origin(@values.vec3_y))
        _ => None
      }
    })
  }
  let o = self.object(value)
  let source = o.read("source", (at, v) => at.object(v).text("type"))
  Model(source~, frame=resolved.map(p => (p.origin, cross3(p.x, p.y))))
}

///|
/// The constraint as it was saved.
fn WireRecord::space_law(
  self : WireRecord,
  places : WirePlaces,
) -> SpaceLaw raise SketchError {
  let place : Place = {
    path: "3D constraint \{self.id}",
    unknown: [],
    strict: false,
  }
  let o = place.object(self.saved)
  let point = key => o.read(key, (at, v) => at.wire_point(v))
  let plane = () => {
    o.read("plane", (at, v) => at.plane_of(v, places.planes.get(self.id)))
  }
  let axis = () => {
    o.read("axis", (at, v) => {
      at.word(v, word => {
        match word {
          "x" => Some(SpaceAxis::X)
          "y" => Some(Y)
          "z" => Some(Z)
          _ => None
        }
      })
    })
  }
  let end = () => o.read_some("end", (at, v) => at.whole(v))
  let exprs = []
  let law : WireLaw = match o.text("type") {
    "coincident" => Coincident3(point("a"), point("b"))
    "point_on_line" => PointOnLine3(p=point("p"), line=o.text("line"))
    "midpoint" => Midpoint3(p=point("p"), line=o.text("line"))
    "fix" => {
      if o.read_some("exprs", (at, v) => at.object(v)) is Some(e) {
        for key in ["x", "y", "z"] {
          exprs.push(e.some_text(key))
        }
      }
      Fix3(p=point("p"), at=o.read("at", (at, v) => at.vec3(v)))
    }
    "along_axis" => AlongAxis3(line=o.text("line"), axis=axis())
    "distance" => Distance3(point("a"), point("b"), value=o.real("value"))
    "axis_distance" =>
      AxisDistance3(
        point("a"),
        point("b"),
        axis=axis(),
        reversed=o.flag("reversed"),
        value=o.real("value"),
      )
    "angle" =>
      Angle3(
        o.text("a"),
        o.text("b"),
        a_reversed=o.flag("a_reversed"),
        b_reversed=o.flag("b_reversed"),
        value=o.real("value"),
      )
    "radius" => Radius3(arc=o.text("arc"), value=o.real("value"))
    "parallel" => Parallel3(o.text("a"), o.text("b"))
    "perpendicular" => Perpendicular3(o.text("a"), o.text("b"))
    "collinear" => Collinear3(o.text("a"), o.text("b"))
    "equal" => Equal3(o.text("a"), o.text("b"), arcs=o.flag("arcs"))
    "tangent" =>
      Tangent3(
        line=o.text("line"),
        arc=o.text("arc"),
        line_end=o.whole("line_end"),
        arc_end=o.whole("arc_end"),
      )
    "parallel_to_plane" => ParallelToPlane3(line=o.text("line"), plane=plane())
    "perpendicular_to_plane" =>
      PerpendicularToPlane3(line=o.text("line"), plane=plane())
    "tangent_curve" =>
      TangentCurve3(
        curve=o.text("curve"),
        target=o.text("target"),
        end=end(),
        curve_is_arc=o.flag("curve_is_arc"),
      )
    "tangent_to_plane" =>
      TangentToPlane3(
        curve=o.text("curve"),
        plane=plane(),
        end=end(),
        curve_is_arc=o.flag("curve_is_arc"),
      )
    "on_plane" => OnPlane3(p=point("p"), plane=plane())
    "plane_distance" =>
      PlaneDistance3(
        p=point("p"),
        plane=plane(),
        reversed=o.flag("reversed"),
        value=o.real("value"),
      )
    "plane_angle" =>
      PlaneAngle3(
        line=o.text("line"),
        plane=plane(),
        reversed=o.flag("reversed"),
        value=o.real("value"),
      )
    "point_on_curve" => PointOnCurve3(p=point("p"), curve=o.text("curve"))
    other => place.fail("unknown variant `\{other}`")
  }
  {
    id: self.id,
    law,
    param: o.some_text("param"),
    driven: o.flag("driven"),
    exprs,
  }
}

///|
/// The constraint with another value, or another place for a point that is fixed.
fn WireRecord::with_number(
  self : WireRecord,
  key : String,
  value : Json,
) -> WireRecord {
  guard self.saved is Object(fields) else { return self }
  let fields = fields.copy()
  fields[key] = value
  { ..self, saved: Json::object(fields), }
}

///|
fn line_ends3(line : String) -> Array[WirePoint] {
  [{ wire: line, index: 0, }, { wire: line, index: 1, }]
}

///|
fn arc_points(arc : String) -> Array[WirePoint] {
  [{ wire: arc, index: 0, }, { wire: arc, index: 1, }, { wire: arc, index: 2, }]
}

///|
/// The points it reads, lines as their two ends. Those of the curves of `TangentCurve3`,
/// `TangentToPlane3` and `PointOnCurve3` are found from what the curves are.
fn WireLaw::points(self : WireLaw) -> Array[WirePoint] {
  match self {
    Coincident3(a, b) | Distance3(a, b, ..) | AxisDistance3(a, b, ..) => [a, b]
    PointOnLine3(p~, line~) | Midpoint3(p~, line~) => [p, ..line_ends3(line)]
    Fix3(p~, ..)
    | OnPlane3(p~, ..)
    | PlaneDistance3(p~, ..)
    | PointOnCurve3(p~, ..) => [p]
    AlongAxis3(line~, ..)
    | ParallelToPlane3(line~, ..)
    | PerpendicularToPlane3(line~, ..)
    | PlaneAngle3(line~, ..) => line_ends3(line)
    Radius3(arc~, ..) => arc_points(arc)
    Equal3(a, b, arcs=true) => [..arc_points(a), ..arc_points(b)]
    Angle3(a, b, ..)
    | Parallel3(a, b)
    | Perpendicular3(a, b)
    | Collinear3(a, b)
    | Equal3(a, b, ..) => [..line_ends3(a), ..line_ends3(b)]
    Tangent3(line~, arc~, ..) => [..line_ends3(line), ..arc_points(arc)]
    TangentCurve3(_) | TangentToPlane3(_) => []
  }
}

///|
/// The curves and points it names.
fn WireLaw::names(self : WireLaw) -> Array[String] {
  match self {
    Coincident3(a, b) | Distance3(a, b, ..) | AxisDistance3(a, b, ..) =>
      [a.wire, b.wire]
    PointOnLine3(p~, line~) | Midpoint3(p~, line~) => [p.wire, line]
    Fix3(p~, ..) | OnPlane3(p~, ..) | PlaneDistance3(p~, ..) => [p.wire]
    AlongAxis3(line~, ..)
    | ParallelToPlane3(line~, ..)
    | PerpendicularToPlane3(line~, ..)
    | PlaneAngle3(line~, ..) => [line]
    Angle3(a, b, ..)
    | Parallel3(a, b)
    | Perpendicular3(a, b)
    | Collinear3(a, b)
    | Equal3(a, b, ..) => [a, b]
    Radius3(arc~, ..) => [arc]
    Tangent3(line~, arc~, ..) => [line, arc]
    TangentCurve3(curve~, target~, ..) => [curve, target]
    TangentToPlane3(curve~, ..) => [curve]
    PointOnCurve3(p~, curve~) => [p.wire, curve]
  }
}

///|
/// The plane it is held to.
fn WireLaw::plane(self : WireLaw) -> PlaneOf? {
  match self {
    ParallelToPlane3(plane~, ..)
    | PerpendicularToPlane3(plane~, ..)
    | TangentToPlane3(plane~, ..)
    | OnPlane3(plane~, ..)
    | PlaneDistance3(plane~, ..)
    | PlaneAngle3(plane~, ..) => Some(plane)
    _ => None
  }
}

///|
/// Can it be solved: the plane it is held to is known.
fn WireLaw::is_resolved(self : WireLaw) -> Bool {
  match self.plane() {
    Some(plane) => plane.frame() is Some(_)
    None => true
  }
}

///|
/// The value of a dimension, in millimetres or radians.
fn WireLaw::value(self : WireLaw) -> Double? {
  match self {
    Distance3(_, _, value~)
    | AxisDistance3(_, _, value~, ..)
    | Angle3(_, _, value~, ..)
    | Radius3(value~, ..)
    | PlaneDistance3(value~, ..)
    | PlaneAngle3(value~, ..) => Some(value)
    _ => None
  }
}

///|
/// Do its residuals say how far a point has still to go: lengths, and not directions,
/// which would let a line that is turned step far.
fn WireLaw::in_mm(self : WireLaw) -> Bool {
  !(self
  is (Angle3(_)
  | PlaneAngle3(_)
  | Parallel3(_)
  | Perpendicular3(_)
  | ParallelToPlane3(_)
  | PerpendicularToPlane3(_)
  | Collinear3(_)
  | Tangent3(_)
  | TangentCurve3(_)
  | TangentToPlane3(_)))
}

///|
fn WireLaw::is_angle(self : WireLaw) -> Bool {
  self is (Angle3(_) | PlaneAngle3(_))
}

///|
/// What a dimension measures with its points at `at`. None where it measures nothing, as
/// the radius of an arc whose points are in a line.
fn WireLaw::measure_at(self : WireLaw, at : Array[@values.Vec3]) -> Double? {
  let p = (i : Int32) => at.get(i).unwrap_or(@values.vec3_zero)
  let v = match self {
    Distance3(_) => dist3(p(0), p(1))
    AxisDistance3(_, _, axis~, reversed~, ..) => {
      let d = dot3(p(1) - p(0), axis.unit())
      if reversed {
        -d
      } else {
        d
      }
    }
    Angle3(_, _, a_reversed~, b_reversed~, ..) => {
      let u = if a_reversed { p(0) - p(1) } else { p(1) - p(0) }
      let v = if b_reversed { p(2) - p(3) } else { p(3) - p(2) }
      @det.atan2(len3(cross3(u, v)), dot3(u, v))
    }
    Radius3(_) => {
      let (a, b, c) = (p(0), p(1), p(2))
      let twice_area = len3(cross3(b - a, c - a))
      if twice_area <= 1.0e-12 * fmax(dist3(a, b) * dist3(c, a), 1.0e-300) {
        return None
      }
      dist3(a, b) * dist3(b, c) * dist3(c, a) / (2.0 * twice_area)
    }
    PlaneDistance3(plane~, reversed~, ..) => {
      guard plane.frame() is Some((o, n)) else { return None }
      let d = dot3(p(0) - o, n)
      if reversed {
        -d
      } else {
        d
      }
    }
    PlaneAngle3(plane~, ..) => {
      guard plane.frame() is Some((_, n)) else { return None }
      plane_angle3((V3::of(p(0)) : V3[Double]), V3::of(p(1)), V3::of(n)).abs()
    }
    _ => return None
  }
  if @values.is_finite(v) {
    Some(v)
  } else {
    None
  }
}

///|
/// Its residuals with its points at `at`, added to `out`. Directions are compared with
/// length 1 and then weighed by the size of the lines, as a constant of the step, so they
/// count as much as a length at any size and shrinking a line gains nothing.
fn[T : Num] WireLaw::residuals(
  self : WireLaw,
  at : Array[V3[T]],
  out : Array[T],
) -> Unit {
  let zero = V3::of(@values.vec3_zero)
  let p = (i : Int32) => at.get(i).unwrap_or(zero)
  let rest = () => at[if at.is_empty() { 0 } else { 1 }:]
  let frame = (plane : PlaneOf) => {
    let (o, n) = plane.frame_or_none()
    (V3::of(o), V3::of(n))
  }
  let directed = (a : V3[T], b : V3[T], reversed : Bool) => {
    if reversed {
      a - b
    } else {
      b - a
    }
  }
  let signed = (d : T, reversed : Bool) => if reversed { -d } else { d }
  match self {
    Midpoint3(_) => out.append((p(0) - (p(1) + p(2)).scale(T::num(0.5))).xyz())
    Coincident3(_) => out.append((p(0) - p(1)).xyz())
    PointOnLine3(_) | PointOnCurve3(_) =>
      out.append(point_on_curve3(p(0), rest()))
    Fix3(at~, ..) => out.append((p(0) - V3::of(at)).xyz())
    AlongAxis3(axis~, ..) => {
      let d = p(1) - p(0)
      out.append(
        match axis {
          X => [d.y, d.z]
          Y => [d.z, d.x]
          Z => [d.x, d.y]
        },
      )
    }
    Distance3(_, _, value~) => out.push((p(1) - p(0)).len() - T::num(value))
    AxisDistance3(_, _, axis~, reversed~, value~) => {
      let d = plane_distance3(p(1), p(0), V3::of(axis.unit()))
      out.push(signed(d, reversed) - T::num(value))
    }
    Angle3(_, _, a_reversed~, b_reversed~, value~) => {
      let du = directed(p(0), p(1), a_reversed)
      let dv = directed(p(2), p(3), b_reversed)
      let u = unit3(du)
      let v = unit3(dv)
      let w = weight_of_two(du, dv)
      if value <= PARALLEL_ANGLE {
        // Smooth where the lines are parallel, unlike the angle.
        out.append((u - v).scale(w).xyz())
      } else if value >= PI - PARALLEL_ANGLE {
        out.append((u + v).scale(w).xyz())
      } else {
        out.push((u.cross(v).len().angle_from(u.dot(v)) - T::num(value)) * w)
      }
    }
    Radius3(value~, ..) =>
      out.push(circumradius3(p(0), p(1), p(2)) - T::num(value))
    Parallel3(_) => {
      let u = p(1) - p(0)
      let v = p(3) - p(2)
      out.append(unit3(u).cross(unit3(v)).scale(weight_of_two(u, v)).xyz())
    }
    Perpendicular3(_) => {
      let u = p(1) - p(0)
      let v = p(3) - p(2)
      out.push(unit3(u).dot(unit3(v)) * weight_of_two(u, v))
    }
    Collinear3(_) => {
      let u = p(1) - p(0)
      let v = p(3) - p(2)
      let d = unit3(u)
      out.append(d.cross(unit3(v)).scale(weight_of_two(u, v)).xyz())
      out.append((p(2) - p(0)).cross(d).xyz())
    }
    Equal3(_, _, arcs=true) =>
      out.push(
        circumradius3(p(0), p(1), p(2)) - circumradius3(p(3), p(4), p(5)),
      )
    Equal3(_) => out.push((p(1) - p(0)).len() - (p(3) - p(2)).len())
    Tangent3(line_end~, arc_end~, ..) => {
      // The way the arc runs on past its end, out of the arc: the line leaves the end
      // they share that way, so it cannot fold back.
      let s = p(2)
      let m = p(3)
      let e = p(4)
      let n = (m - s).cross(e - s)
      let center = circumcenter3(s, m, e)
      let at = if arc_end == 0 { s } else { e }
      let out_of = if arc_end == 0 { -T::num(1.0) } else { T::num(1.0) }
      let along = unit3(n.cross(at - center)).scale(out_of)
      let near = if line_end == 0 { p(0) } else { p(1) }
      let far = if line_end == 0 { p(1) } else { p(0) }
      out.append(
        (unit3(far - near) - along).scale(weight((far - near).len())).xyz(),
      )
      out.append((near - at).xyz())
    }
    ParallelToPlane3(plane~, ..) => {
      let u = p(1) - p(0)
      out.push(unit3(u).dot(frame(plane).1) * weight(u.len()))
    }
    PerpendicularToPlane3(plane~, ..) =>
      out.append(perpendicular_to_plane3(p(0), p(1), frame(plane).1))
    TangentCurve3(end~, curve_is_arc~, ..) =>
      out.append(
        match (curve_is_arc, end, at.length()) {
          (false, None, 5) =>
            line_tangent_to_circle3(p(0), p(1), p(2), p(3), p(4))
          (false, Some(_), 5) =>
            line_end_tangent_to_circle3(p(0), p(1), p(2), p(3), p(4))
          (false, Some(_), 4) =>
            direction_tangent_to_line3(p(0), p(1), p(2), p(3))
          (true, Some(end), 5) =>
            arc_end_tangent_to_line3(p(0), p(1), p(2), end, p(3), p(4))
          (true, Some(end), 6) =>
            arc_end_tangent_to_circle3(p(0), p(1), p(2), end, p(3), p(4), p(5))
          _ => [T::num(@double.not_a_number)]
        },
      )
    TangentToPlane3(plane~, end~, curve_is_arc~, ..) => {
      let (o, n) = frame(plane)
      out.append(
        match (curve_is_arc, end) {
          (false, None) =>
            [plane_distance3(p(0), o, n), plane_distance3(p(1), o, n)]
          (false, Some(_)) => direction_tangent_to_plane3(p(0), p(1), o, n)
          (true, Some(end)) =>
            arc_end_tangent_to_plane3(p(0), p(1), p(2), end, o, n)
          _ => [T::num(@double.not_a_number)]
        },
      )
    }
    OnPlane3(plane~, ..) => {
      let (o, n) = frame(plane)
      out.push(plane_distance3(p(0), o, n))
    }
    PlaneDistance3(plane~, reversed~, value~, ..) => {
      let (o, n) = frame(plane)
      out.push(signed(plane_distance3(p(0), o, n), reversed) - T::num(value))
    }
    PlaneAngle3(plane~, reversed~, value~, ..) =>
      out.append(
        plane_angle_residual(p(0), p(1), frame(plane).1, reversed, value),
      )
  }
}

///|
/// Its residuals in plain numbers.
fn WireLaw::residuals_at(
  self : WireLaw,
  at : Array[@values.Vec3],
) -> Array[Double] {
  let out : Array[Double] = []
  self.residuals(at.map(p => V3::of(p)), out)
  out
}

///|
/// Do the residuals say that it holds.
fn within_accept(residuals : Array[Double]) -> Bool {
  residuals.all(v => v.abs() <= ACCEPT)
}

///|
/// What a constraint reads, as the sketch has it: a drawn 3D point the solve moves, or a
/// fixed place.
priv enum Operand {
  Moving(@values.Vec3)
  Held(@values.Vec3)
}

///|
fn Operand::at(self : Operand) -> @values.Vec3 {
  match self {
    Moving(at) | Held(at) => at
  }
}

///|
/// The 3D curves and constraints of a sketch, and its points and curves by id.
priv struct SpaceSketch {
  sketch : Sketch
  plane : @values.Plane?
  curves : Array[SpaceCurve]
  laws : Array[SpaceLaw]
  /// 3D curves, points and planar curves by id.
  spatial : Map[String, SpaceCurve]
  points : Map[String, Int32]
  planar : Map[String, Int32]
}

///|
fn Sketch::in_space(
  self : Sketch,
  places : WirePlaces,
) -> SpaceSketch raise SketchError {
  let curves = self.space_curves()
  let spatial = Map([])
  for w in curves {
    spatial[w.id] = w
  }
  {
    sketch: self,
    plane: places.plane,
    curves,
    laws: self.wire_constraints.map(c => c.space_law(places)),
    spatial,
    points: first_index(self.points.iter().map(p => p.id)),
    planar: first_index(self.curves.iter().map(c => c.id)),
  }
}

///|
fn SpaceSketch::drawn(self : SpaceSketch, id : String) -> SpaceCurve? {
  self.spatial.get(id).bind(w => if w.is_drawn() { Some(w) } else { None })
}

///|
fn SpaceSketch::linked(self : SpaceSketch, id : String) -> SpaceCurve? {
  self.spatial
  .get(id)
  .bind(w => if w.link is Some(_) && !w.pts.is_empty() { Some(w) } else { None })
}

///|
/// The kind of a planar curve.
fn SpaceSketch::flat(self : SpaceSketch, id : String) -> CurveKind? {
  match self.planar.get(id) {
    Some(i) => self.sketch.curves.get(i).map(c => c.kind)
    None => None
  }
}

///|
/// Where a planar point is in space.
fn SpaceSketch::raised(self : SpaceSketch, point : Int32) -> @values.Vec3? {
  match (self.plane, self.sketch.points.get(point)) {
    (Some(plane), Some(p)) => Some(plane_point3(plane, p.pos))
    _ => None
  }
}

///|
/// Where a point it reads is, and whether the solve moves it.
fn SpaceSketch::operand(self : SpaceSketch, p : WirePoint) -> Operand? {
  if self.drawn(p.wire) is Some(w) {
    return w.fit.get(p.index).map(at => Operand::Moving(at))
  }
  if self.linked(p.wire) is Some(w) {
    return match p.index {
      0 => Some(Held(w.pts[0]))
      1 if w.pts.length() > 1 => Some(Held(w.pts[w.pts.length() - 1]))
      _ => None
    }
  }
  if p.index == 0 && self.points.get(p.wire) is Some(i) {
    return self.raised(i).map(at => Operand::Held(at))
  }
  // The ends of a planar line.
  guard self.flat(p.wire) is Some(Line(a~, b~)) else { return None }
  let end = match p.index {
    0 => a
    1 => b
    _ => return None
  }
  self.raised(end).map(at => Operand::Held(at))
}

///|
/// The points a curve stands for: two on a line, three on a circle. None for any other
/// curve, and for a planar one when nothing says where the sketch's plane is.
fn SpaceSketch::curve_operand(
  self : SpaceSketch,
  id : String,
) -> Array[Operand]? {
  if self.drawn(id) is Some(w) {
    return if w.is_line() || (w.fit.length() == 3 && w.arc is Some(_)) {
      Some(w.fit.map(at => Operand::Moving(at)))
    } else {
      None
    }
  }
  let held = (points : Array[@values.Vec3]) => {
    Some(points.map(at => Operand::Held(at)))
  }
  if self.linked(id) is Some(w) {
    return match w.exact {
      [Straight(a, b)] => held([a, b])
      [Round(center~, x~, y~, radius~)] =>
        held(circle_points3(center, x, y, radius, 0.0))
      // Known only by its points: straight when it has two.
      [] if w.pts.length() == 2 => held(w.pts)
      _ => None
    }
  }
  guard self.plane is Some(plane) else { return None }
  match self.flat(id) {
    Some(Line(a~, b~)) =>
      match (self.raised(a), self.raised(b)) {
        (Some(a), Some(b)) => held([a, b])
        _ => None
      }
    Some(Circle(c~, r~)) =>
      match self.raised(c) {
        Some(c) => held(circle_points3(c, plane.x, plane.y, r, 0.0))
        None => None
      }
    Some(Arc(c~, a~, ..)) =>
      match (self.sketch.points.get(c), self.sketch.points.get(a)) {
        (Some(c), Some(a)) => held(arc_circle_points3(c.pos, a.pos, plane))
        _ => None
      }
    _ => None
  }
}

///|
/// Everything a constraint reads, in the order its residuals do, each with the drawn point
/// it is. None when something is missing: a curve that is gone, a planar point when nothing
/// says where the plane is.
fn SpaceSketch::operands(
  self : SpaceSketch,
  law : WireLaw,
) -> Array[(WirePoint, Operand)]? {
  // A plane of the model is in the component's space, and not in the world's.
  if law.plane() is Some(Model(_)) && self.names_world(law) {
    return None
  }
  let out = []
  for p in law.points() {
    guard self.operand(p) is Some(at) else { return None }
    out.push((p, at))
  }
  fn whole_curve(id : String) -> Bool {
    guard self.curve_operand(id) is Some(points) else { return false }
    for index, at in points {
      out.push(({ wire: id, index, }, at))
    }
    true
  }

  fn end_of_curve(id : String, curve_is_arc : Bool, end : Int32?) -> Bool {
    guard self.drawn(id) is Some(w) &&
      w.tangent_points(curve_is_arc, end) is Some(points) else {
      return false
    }
    for index in points {
      out.push(({ wire: id, index, }, Moving(w.fit[index])))
    }
    true
  }

  let found = match law {
    PointOnCurve3(curve~, ..) => whole_curve(curve)
    TangentCurve3(curve~, target~, end~, curve_is_arc~) =>
      end_of_curve(curve, curve_is_arc, end) && whole_curve(target)
    TangentToPlane3(curve~, end~, curve_is_arc~, ..) =>
      end_of_curve(curve, curve_is_arc, end)
    _ => true
  }
  if found {
    Some(out)
  } else {
    None
  }
}

///|
/// Does it name a 3D curve that is fixed in the world.
fn SpaceSketch::names_world(self : SpaceSketch, law : WireLaw) -> Bool {
  law.names().any(id => self.spatial.get(id) is Some({ in_world: true, .. }))
}

///|
/// Does it name a point or curve of the sketch's plane.
fn SpaceSketch::names_flat(self : SpaceSketch, law : WireLaw) -> Bool {
  law.names().any(id => self.points.contains(id) || self.planar.contains(id))
}

///|
/// The points of a drawn curve that `TangentCurve3` and `TangentToPlane3` read, the one that
/// touches first. None when the curve has no such end.
fn SpaceCurve::tangent_points(
  self : SpaceCurve,
  curve_is_arc : Bool,
  end : Int32?,
) -> Array[Int32]? {
  let last = self.fit.length() - 1
  if curve_is_arc {
    return if self.arc is Some(_) && last == 2 && end is Some(0 | 2) {
      Some([0, 1, 2])
    } else {
      None
    }
  }
  if self.arc is Some(_) || last < 1 {
    return None
  }
  if self.control is Some(_) {
    return match end {
      Some(0) => Some([0, 1])
      Some(e) if e == last => Some([last, last - 1])
      _ => None
    }
  }
  guard last == 1 else { return None }
  match end {
    None | Some(0) => Some([0, 1])
    Some(1) => Some([1, 0])
    _ => None
  }
}

///|
/// Check a constraint: what it names exists, at least one of them is a drawn 3D curve the
/// solve can move, lines are lines and arcs arcs where they must be, and drawn curves are
/// in one space. The value of a dimension that only measures need only be a number.
fn SpaceSketch::validate(
  self : SpaceSketch,
  entry : SpaceLaw,
) -> Unit raise SketchError {
  let law = entry.law
  let drawn = (id : String) => self.drawn(id) is Some(_)
  let drawn_arc = (id : String) => self.drawn(id) is Some({ arc: Some(_), .. })
  for p in law.points() {
    let known = (self.drawn(p.wire) is Some(w) && p.index < w.fit.length()) ||
      (
        self.linked(p.wire) is Some(w) &&
        (p.index == 0 || (p.index == 1 && w.pts.length() > 1))
      ) ||
      (p.index <= 1 && self.flat(p.wire) is Some(Line(_))) ||
      (p.index == 0 && self.points.contains(p.wire))
    if !known {
      raise Invalid(
        "`\{p.wire}` has no 3D point \{p.index} (a drawn 3D point, an included model point or a 2D point)",
      )
    }
  }
  if law is Fix3(p~, ..) && !drawn(p.wire) {
    raise Invalid(
      "`\{p.wire}` is not a drawn 3D point (only those can be fixed)",
    )
  }
  let moving = law.points().any(p => drawn(p.wire)) ||
    (
      law
      is (PointOnCurve3(curve~, ..)
      | TangentCurve3(curve~, ..)
      | TangentToPlane3(curve~, ..)) &&
      drawn(curve)
    )
  if !moving {
    raise Invalid(
      "this holds nothing the 3D sketch can move: name a drawn 3D point or curve",
    )
  }
  let line = (id : String) => {
    match self.drawn(id) {
      Some(w) => w.is_line()
      None =>
        self.curve_operand(id) is Some([_, _]) || self.flat(id) is Some(Line(_))
    }
  }
  match law {
    Midpoint3(line=l, ..) | PointOnLine3(line=l, ..) | AlongAxis3(line=l, ..) if !line(
        l,
      ) =>
      raise Invalid(
        "`\{l}` is not a 3D line, an included straight model edge or a 2D line",
      )
    PointOnCurve3(p~, curve~) => {
      // A planar curve is checked by its kind: its place needs the sketch's plane.
      if self.curve_operand(curve) is None &&
        !(self.flat(curve) is Some(Line(_) | Circle(_) | Arc(_))) {
        raise Invalid(
          "`\{curve}` is not a curve a 3D point can be held on (a straight or circular included model edge, a 2D line, circle or arc, or a drawn 3D line or arc)",
        )
      }
      if p.wire == curve {
        raise Invalid("a curve's own point is already on it")
      }
    }
    Coincident3(a, b) if a == b =>
      raise Invalid("a point cannot be coincident with itself")
    // A line's or an arc's own ends together would squeeze it away; a spline may close.
    Coincident3(a, b) if a.wire == b.wire &&
      self.drawn(a.wire) is Some(w) &&
      w.fit.length() <= 3 =>
      raise Invalid("`\{a.wire}` cannot be joined to itself")
    Midpoint3(p~, line~) if p.wire == line =>
      raise Invalid(
        "a line's own end can't be its midpoint: the line would shrink to a point",
      )
    PointOnLine3(p~, line~) if p.wire == line =>
      raise Invalid("a line's own end is already on it")
    Fix3(at~, ..) if !in_range3(at) => raise Invalid("3D point out of range")
    Distance3(a, b, ..) | AxisDistance3(a, b, ..) if a == b =>
      raise Invalid("a distance needs two different points")
    Angle3(a, b, ..) if a == b || !line(a) || !line(b) =>
      raise Invalid("an angle needs two different drawn 3D lines")
    Radius3(arc~, ..) if !drawn_arc(arc) =>
      raise Invalid("`\{arc}` is not a drawn 3D arc")
    Parallel3(a, b) | Perpendicular3(a, b) | Collinear3(a, b) if a == b ||
      !line(a) ||
      !line(b) => raise Invalid("this needs two different drawn 3D lines")
    Equal3(a, b, arcs~) => {
      let good = if arcs {
        drawn_arc(a) && drawn_arc(b)
      } else {
        line(a) && line(b)
      }
      if a == b || !good {
        raise Invalid(
          "Equal needs two different drawn 3D lines, or two different drawn 3D arcs",
        )
      }
    }
    Tangent3(line=l, arc~, line_end~, arc_end~) if !line(l) ||
      !drawn_arc(arc) ||
      line_end > 1 ||
      !(arc_end is (0 | 2)) =>
      raise Invalid(
        "Tangent needs a drawn 3D line and a drawn 3D arc that meet at an end",
      )
    ParallelToPlane3(line=l, ..)
    | PerpendicularToPlane3(line=l, ..)
    | PlaneAngle3(line=l, ..) if !line(l) =>
      raise Invalid("`\{l}` is not a drawn 3D line")
    TangentCurve3(curve~, target~, end~, curve_is_arc~) => {
      if curve == target {
        raise Invalid("Tangent needs two different curves")
      }
      guard self.drawn(curve) is Some(w) &&
        w.tangent_points(curve_is_arc, end) is Some(_) else {
        raise Invalid(
          "`\{curve}` is not a drawn 3D line, arc or control-point spline for that end",
        )
      }
      let allow_line = curve_is_arc || w.control is Some(_)
      let good = match self.flat(target) {
        Some(Line(_)) => allow_line
        Some(Circle(_) | Arc(_)) => true
        _ =>
          match self.curve_operand(target) {
            Some([_, _]) => allow_line
            Some([_, _, _]) => true
            _ => false
          }
      }
      if !good {
        raise Invalid("`\{target}` cannot be made tangent to `\{curve}`")
      }
    }
    TangentToPlane3(curve~, end~, curve_is_arc~, ..) if !(self.drawn(curve)
      is Some(w) &&
      w.tangent_points(curve_is_arc, end) is Some(_)) =>
      raise Invalid(
        "`\{curve}` is not a drawn 3D line, arc or control-point spline for that end",
      )
    _ => ()
  }
  if law.value() is Some(v) {
    if entry.driven {
      if !@values.is_finite(v) {
        raise Invalid("a 3D dimension's value must be a number")
      }
    } else {
      let refusal = match law {
        Angle3(_) =>
          if v >= 0.0 && v <= PI {
            None
          } else {
            Some("a 3D angle must be between 0 and 180 degrees")
          }
        PlaneAngle3(_) =>
          if v >= 0.0 && v <= FRAC_PI_2 {
            None
          } else {
            Some("an angle to a plane must be between 0 and 90 degrees")
          }
        Radius3(_) =>
          if v > 1.0e-9 && v <= MAX_WIRE_LENGTH {
            None
          } else {
            Some("a 3D radius must be above 0 and at most 1000000 mm")
          }
        AxisDistance3(_) =>
          if v.abs() <= MAX_WIRE_LENGTH {
            None
          } else {
            Some(
              "a 3D distance along an axis must be at most 1000000 mm either way",
            )
          }
        PlaneDistance3(_) =>
          if v.abs() <= MAX_WIRE_LENGTH {
            None
          } else {
            Some(
              "a distance from a plane must be at most 1000000 mm either way",
            )
          }
        _ =>
          if v >= MIN_WIRE_DISTANCE && v <= MAX_WIRE_LENGTH {
            None
          } else {
            Some(
              "a 3D distance must be above 0 and at most 1000000 mm (make two points coincident to put them at one place)",
            )
          }
      }
      if refusal is Some(why) {
        raise Invalid(why)
      }
    }
  }
  for e in entry.exprs {
    if e is Some(e) && (e.is_empty() || byte_length(e) > 4096) {
      raise Invalid("a 3D point's expression must be 1 to 4096 characters")
    }
  }
  let spaces = law
    .names()
    .filter_map(id => self.spatial.get(id).map(w => w.in_world))
  if spaces.contains(true) {
    if spaces.contains(false) {
      raise Invalid(
        "these 3D curves are in different coordinate spaces (one fixed in the world, one in its component)",
      )
    }
    if self.names_flat(law) {
      raise Invalid(
        "a 3D curve fixed in the world cannot be held to the sketch's 2D geometry",
      )
    }
    if law.plane() is Some(Model(_)) {
      raise Invalid(
        "a 3D curve fixed in the world cannot be held to a component-space model plane",
      )
    }
  }
  if law.plane() is Some(Model(source~, ..)) &&
    !(source is ("plane" | "construction_plane" | "face")) {
    raise Invalid(
      "a 3D constraint is held to an origin or construction plane or a planar model face",
    )
  }
}

///|
/// Check every 3D constraint, and that no other thing of the sketch has its id.
fn SpaceSketch::validate_all(self : SpaceSketch) -> Unit raise SketchError {
  if self.laws.length() > CEILING_CONSTRAINTS {
    raise TooLarge
  }
  let ids = Set([])
  let sk = self.sketch
  for c in sk.constraints {
    ids.insert(c.id)
  }
  for l in sk.links {
    ids.insert(l.id)
  }
  for p in sk.patterns {
    ids.insert(p.id)
  }
  for entry in self.laws {
    let id = entry.id
    if id.is_empty() ||
      byte_length(id) > 512 ||
      ids.contains(id) ||
      self.points.contains(id) ||
      self.planar.contains(id) ||
      self.spatial.contains(id) {
      raise Invalid("3D constraint ids are invalid")
    }
    ids.insert(id)
    self.validate(entry) catch {
      Invalid(why) => raise Invalid("\{id}: \{why}")
      other => raise other
    }
  }
}
