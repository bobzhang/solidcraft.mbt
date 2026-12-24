// A blend by its definition, the `definition` of `Surface::Blend`:
// solidcore/crates/cad-values/src/blend.rs. The record holds it as JSON; this reads it to
// check it and to write it back in its one form. Nothing here evaluates geometry.

///|
/// The most definitions a record nests (a round on a round on a round).
const RECORD_MAX_DEPTH : Int32 = 3

///|
priv enum BlendDefinition {
  /// A procedural blend: its net within the definition's bound of it.
  Procedural(BallBlend)
  /// A round of an exact class.
  ExactRound(ExactRound)
  /// A certified offset sheet's definition (record version 5).
  Offset(OffsetSheet)
  /// An offset of a procedural blend by its definition (record version 5).
  BlendOffset(BlendOffset)
}

///|
priv struct OffsetSheet {
  base : NurbsSurface
  distance : Double
  bound : Double
  map : ParameterMap
}

///|
priv struct BlendOffset {
  blend : NestedBlend
  distance : Double
  net_bound : Double
}

///|
priv struct NurbsCurve {
  dim : UInt32
  points_3d : Bool
  degree : UInt32
  knots : Array[Double]
  points : Array[@values.Vec3]
  weights : Array[Double]?
}

///|
priv struct NurbsSurface {
  u_degree : UInt32
  v_degree : UInt32
  u_count : UInt32
  v_count : UInt32
  u_knots : Array[Double]
  v_knots : Array[Double]
  points : Array[@values.Vec3]
  weights : Array[Double]?
}

///|
/// A cone or cylinder a NURBS form was built from.
priv struct Revolution {
  origin : @values.Vec3
  x_axis : @values.Vec3
  y_axis : @values.Vec3
  radius : Double
  semi_angle_deg : Double
}

///|
/// A plane a NURBS form was built from.
priv struct PlaneSupport {
  origin : @values.Vec3
  x_axis : @values.Vec3
  y_axis : @values.Vec3
  uv_scale : (Double, Double)
}

///|
priv enum Support {
  Nurbs(
    kind~ : String,
    form~ : NurbsSurface,
    revolution~ : Revolution?,
    plane~ : PlaneSupport?,
  )
  Blend(NestedBlend)
}

///|
priv enum Radius {
  Constant((Double, Double))
  Law(NurbsCurve)
  Edge
  EqualSetback
}

///|
priv enum ChamferSize {
  Distances((Double, Double))
  DistanceAngle(distance~ : Double, angle~ : Double)
  Chord(Double)
}

///|
priv struct Chamfer {
  size : ChamferSize
  wedge : Double
  /// Setbacks held at every station, not the constant offsets of a ball.
  setbacks : Bool
}

///|
/// The definition of a rolling-ball blend.
priv struct BallBlend {
  supports : (Support, Support)
  sides : (Double, Double)
  radius : Radius
  order : UInt32
  thumbweight : Double
  leader : NurbsCurve
  seeds : (NurbsCurve, NurbsCurve)
  bound : Double
  map : ParameterMap
  chamfer : Chamfer?
}

///|
/// A blend's definition and its net.
priv struct NestedBlend {
  definition : BallBlend
  net : NurbsSurface
}

///|
priv struct ExactRound {
  class : String
  supports : (Support, Support)
  radius : Double
  order : UInt32
  leader : NurbsCurve?
  inputs : ClassInputs
  chamfer : Chamfer?
  leader_map : LeaderMap
  net_kind : String
}

///|
priv struct ClassInputs {
  uv : ((Double, Double), (Double, Double))
  offsets : (Double, Double)
  centre : @values.Vec3
  tol : Double
  ball_on_collapsed : Bool
  radii_can_change : Bool
}

///|
priv struct LeaderMap {
  a : Double
  b : Double
  along_v : Bool
}

// Reading. serde ignores the fields it doesn't know here, as the original's types say no
// `deny_unknown_fields`.

///|
fn BlendDefinition::of_json(json : Json) -> BlendDefinition raise DecodeError {
  BlendDefinition::read(Value::of_json(json))
}

///|
fn BlendDefinition::read(value : Value) -> BlendDefinition raise DecodeError {
  let (name, body) = value.variant([
    "procedural", "exact_round", "offset", "blend_offset",
  ])
  let body = data(body)
  match name {
    "procedural" => Procedural(BallBlend::read(body))
    "exact_round" => ExactRound(ExactRound::read(body))
    "offset" => {
      let f = body.fields("struct OffsetDefinitionRecord", [], strict=false)
      Offset({
        base: NurbsSurface::read(f.must("base")),
        distance: f.must("distance").real(),
        bound: f.must("bound").real(),
        map: read_map(f.must("map")),
      })
    }
    // `variant` lets no other name through.
    _ => {
      let f = body.fields("struct BlendOffsetRecord", [], strict=false)
      BlendOffset({
        blend: NestedBlend::read(f.must("blend")),
        distance: f.must("distance").real(),
        net_bound: f.must("net_bound").real(),
      })
    }
  }
}

///|
fn read_map(value : Value) -> ParameterMap raise DecodeError {
  ParameterMap::read(value, "struct ParameterMapRecord", strict=false)
}

///|
fn NurbsCurve::read(value : Value) -> NurbsCurve raise DecodeError {
  let f = value.fields("struct NurbsCurveRecord", [], strict=false)
  {
    dim: f.must("dim").u32(),
    points_3d: f.must("points_3d").flag(),
    degree: f.must("degree").u32(),
    knots: f.must("knots").reals(),
    points: f.must("points").list(Value::vec3),
    weights: f.maybe("weights", Value::reals),
  }
}

///|
fn NurbsSurface::read(value : Value) -> NurbsSurface raise DecodeError {
  let f = value.fields("struct NurbsSurfaceRecord", [], strict=false)
  {
    u_degree: f.must("u_degree").u32(),
    v_degree: f.must("v_degree").u32(),
    u_count: f.must("u_count").u32(),
    v_count: f.must("v_count").u32(),
    u_knots: f.must("u_knots").reals(),
    v_knots: f.must("v_knots").reals(),
    points: f.must("points").list(Value::vec3),
    weights: f.maybe("weights", Value::reals),
  }
}

///|
fn Support::read(value : Value) -> Support raise DecodeError {
  let (name, body) = value.variant(["Nurbs", "Blend"])
  let body = data(body)
  if name == "Blend" {
    return Blend(NestedBlend::read(body))
  }
  let f = body.fields("struct variant SupportRecord::Nurbs", [], strict=false)
  Nurbs(
    kind=unit(
      f
      .must("kind")
      .variant(["Free", "Plane", "Cylinder", "Cone", "Sphere", "Torus"]),
    ),
    form=NurbsSurface::read(f.must("form")),
    revolution=f.maybe("revolution", value => {
      let f = value.fields("struct RevolutionRecord", [], strict=false)
      {
        origin: f.must("origin").vec3(),
        x_axis: f.must("x_axis").vec3(),
        y_axis: f.must("y_axis").vec3(),
        radius: f.must("radius").real(),
        semi_angle_deg: f.must("semi_angle_deg").real(),
      }
    }),
    plane=f.maybe("plane", value => {
      let f = value.fields("struct PlaneSupportRecord", [], strict=false)
      {
        origin: f.must("origin").vec3(),
        x_axis: f.must("x_axis").vec3(),
        y_axis: f.must("y_axis").vec3(),
        uv_scale: f.must("uv_scale").pair(Value::real),
      }
    }),
  )
}

///|
fn Radius::read(value : Value) -> Radius raise DecodeError {
  let variant = value.variant(["Constant", "Law", "Edge", "EqualSetback"])
  match variant.0 {
    "Constant" => {
      let f = data(variant.1).fields(
        "struct variant RadiusRecord::Constant",
        [],
        strict=false,
      )
      Constant(f.must("offsets").pair(Value::real))
    }
    "Law" => Law(NurbsCurve::read(data(variant.1)))
    _ => if unit(variant) == "Edge" { Edge } else { EqualSetback }
  }
}

///|
fn Chamfer::read(value : Value) -> Chamfer raise DecodeError {
  let f = value.fields("struct ChamferRecord", [], strict=false)
  let (name, body) = f
    .must("size")
    .variant(["Distances", "DistanceAngle", "Chord"])
  let body = data(body)
  let size : ChamferSize = match name {
    "Distances" => Distances(body.pair(Value::real))
    "Chord" => Chord(body.real())
    _ => {
      let f = body.fields(
        "struct variant ChamferSizeRecord::DistanceAngle",
        [],
        strict=false,
      )
      DistanceAngle(
        distance=f.must("distance").real(),
        angle=f.must("angle").real(),
      )
    }
  }
  {
    size,
    wedge: f.must("wedge").real(),
    setbacks: match f.0.get("kind") {
      Some(kind) => unit(kind.variant(["Offsets", "Setbacks"])) == "Setbacks"
      None => false
    },
  }
}

///|
fn BallBlend::read(value : Value) -> BallBlend raise DecodeError {
  let f = value.fields("struct BlendDefinitionRecord", [], strict=false)
  {
    supports: f.must("supports").pair(Support::read),
    sides: f.must("sides").pair(Value::real),
    radius: Radius::read(f.must("radius")),
    order: f.must("order").u32(),
    thumbweight: f.must("thumbweight").real(),
    leader: NurbsCurve::read(f.must("leader")),
    seeds: f.must("seeds").pair(NurbsCurve::read),
    bound: f.must("bound").real(),
    map: read_map(f.must("map")),
    chamfer: f.maybe("chamfer", Chamfer::read),
  }
}

///|
fn NestedBlend::read(value : Value) -> NestedBlend raise DecodeError {
  let f = value.fields("struct ProceduralBlendRecord", [], strict=false)
  {
    definition: BallBlend::read(f.must("definition")),
    net: NurbsSurface::read(f.must("net")),
  }
}

///|
fn ExactRound::read(value : Value) -> ExactRound raise DecodeError {
  let f = value.fields("struct ExactRoundDefinition", [], strict=false)
  let i = f.must("inputs").fields("struct ClassInputsRecord", [], strict=false)
  let m = f
    .must("leader_map")
    .fields("struct LeaderMapRecord", [], strict=false)
  {
    class: unit(
      f
      .must("class")
      .variant([
        "Line", "Circle", "Point", "Chord", "Conic", "ConicPair", "NodalQuartic",
      ]),
    ),
    supports: f.must("supports").pair(Support::read),
    radius: f.must("radius").real(),
    order: f.must("order").u32(),
    leader: f.maybe("leader", NurbsCurve::read),
    inputs: {
      uv: i.must("uv").pair(p => p.pair(Value::real)),
      offsets: i.must("offsets").pair(Value::real),
      centre: i.must("centre").vec3(),
      tol: i.must("tol").real(),
      ball_on_collapsed: i.must("ball_on_collapsed").flag(),
      radii_can_change: i.must("radii_can_change").flag(),
    },
    chamfer: f.maybe("chamfer", Chamfer::read),
    leader_map: {
      a: m.must("a").real(),
      b: m.must("b").real(),
      along_v: m.must("along_v").flag(),
    },
    net_kind: unit(
      f
      .must("net_kind")
      .variant([
        "Plane", "Cylinder", "Cone", "Sphere", "Torus", "Revolution", "BallPatch",
        "BSpline",
      ]),
    ),
  }
}

// Writing.

///|
fn BlendDefinition::value(self : BlendDefinition) -> Value {
  Object(
    match self {
      Procedural(d) => { "procedural": d.value() }
      ExactRound(r) => { "exact_round": r.value() }
      Offset(o) =>
        {
          "offset": Object({
            "base": o.base.value(),
            "distance": real(o.distance),
            "bound": real(o.bound),
            "map": o.map.value(),
          }),
        }
      BlendOffset(o) =>
        {
          "blend_offset": Object({
            "blend": o.blend.value(),
            "distance": real(o.distance),
            "net_bound": real(o.net_bound),
          }),
        }
    },
  )
}

///|
fn NurbsCurve::value(self : NurbsCurve) -> Value {
  Object({
    "dim": UInt(self.dim.to_uint64()),
    "points_3d": Bool(self.points_3d),
    "degree": UInt(self.degree.to_uint64()),
    "knots": reals(self.knots),
    "points": list(self.points, vec3),
    "weights": maybe(self.weights, w => reals(w)),
  })
}

///|
fn NurbsSurface::value(self : NurbsSurface) -> Value {
  Object({
    "u_degree": UInt(self.u_degree.to_uint64()),
    "v_degree": UInt(self.v_degree.to_uint64()),
    "u_count": UInt(self.u_count.to_uint64()),
    "v_count": UInt(self.v_count.to_uint64()),
    "u_knots": reals(self.u_knots),
    "v_knots": reals(self.v_knots),
    "points": list(self.points, vec3),
    "weights": maybe(self.weights, w => reals(w)),
  })
}

///|
fn Support::value(self : Support) -> Value {
  match self {
    Blend(b) => Object({ "Blend": b.value() })
    Nurbs(kind~, form~, revolution~, plane~) => {
      let fields : Map[String, Value] = {
        "kind": String(kind),
        "form": form.value(),
      }
      if revolution is Some(r) {
        fields["revolution"] = Object({
          "origin": vec3(r.origin),
          "x_axis": vec3(r.x_axis),
          "y_axis": vec3(r.y_axis),
          "radius": real(r.radius),
          "semi_angle_deg": real(r.semi_angle_deg),
        })
      }
      if plane is Some(p) {
        fields["plane"] = Object({
          "origin": vec3(p.origin),
          "x_axis": vec3(p.x_axis),
          "y_axis": vec3(p.y_axis),
          "uv_scale": real_pair(p.uv_scale),
        })
      }
      Object({ "Nurbs": Object(fields) })
    }
  }
}

///|
fn Radius::value(self : Radius) -> Value {
  match self {
    Constant(offsets) =>
      Object({ "Constant": Object({ "offsets": real_pair(offsets) }) })
    Law(law) => Object({ "Law": law.value() })
    Edge => String("Edge")
    EqualSetback => String("EqualSetback")
  }
}

///|
fn Chamfer::value(self : Chamfer) -> Value {
  let size : Map[String, Value] = match self.size {
    Distances(d) => { "Distances": real_pair(d) }
    DistanceAngle(distance~, angle~) =>
      {
        "DistanceAngle": Object({
          "distance": real(distance),
          "angle": real(angle),
        }),
      }
    Chord(l) => { "Chord": real(l) }
  }
  let fields : Map[String, Value] = {
    "size": Object(size),
    "wedge": real(self.wedge),
  }
  if self.setbacks {
    fields["kind"] = String("Setbacks")
  }
  Object(fields)
}

///|
fn BallBlend::value(self : BallBlend) -> Value {
  let fields : Map[String, Value] = {
    "supports": Array([self.supports.0.value(), self.supports.1.value()]),
    "sides": real_pair(self.sides),
    "radius": self.radius.value(),
    "order": UInt(self.order.to_uint64()),
    "thumbweight": real(self.thumbweight),
    "leader": self.leader.value(),
    "seeds": Array([self.seeds.0.value(), self.seeds.1.value()]),
    "bound": real(self.bound),
    "map": self.map.value(),
  }
  if self.chamfer is Some(c) {
    fields["chamfer"] = c.value()
  }
  Object(fields)
}

///|
fn NestedBlend::value(self : NestedBlend) -> Value {
  Object({ "definition": self.definition.value(), "net": self.net.value() })
}

///|
fn ExactRound::value(self : ExactRound) -> Value {
  let { inputs: i, leader_map: m, .. } = self
  let fields : Map[String, Value] = {
    "class": String(self.class),
    "supports": Array([self.supports.0.value(), self.supports.1.value()]),
    "radius": real(self.radius),
    "order": UInt(self.order.to_uint64()),
    "leader": maybe(self.leader, l => l.value()),
    "inputs": Object({
      "uv": Array([real_pair(i.uv.0), real_pair(i.uv.1)]),
      "offsets": real_pair(i.offsets),
      "centre": vec3(i.centre),
      "tol": real(i.tol),
      "ball_on_collapsed": Bool(i.ball_on_collapsed),
      "radii_can_change": Bool(i.radii_can_change),
    }),
  }
  if self.chamfer is Some(c) {
    fields["chamfer"] = c.value()
  }
  fields["leader_map"] = Object({
    "a": real(m.a),
    "b": real(m.b),
    "along_v": Bool(m.along_v),
  })
  fields["net_kind"] = String(self.net_kind)
  Object(fields)
}

// Checking. The original names the field too, which the record's refusal leaves out.

///|
fn all_finite(values : ArrayView[Double]) -> Bool {
  values.all(@values.is_finite)
}

///|
fn points_finite(points : ArrayView[@values.Vec3]) -> Bool {
  points.all(p => all_finite([p.x, p.y, p.z]))
}

///|
/// Whether there are `count + degree + 1` knots.
fn knots_fit(knots : Array[Double], count : UInt64, degree : UInt32) -> Bool {
  knots.length().to_uint64() == count + degree.to_uint64() + 1UL
}

///|
fn weights_fit(weights : Array[Double]?, count : Int32) -> Bool {
  match weights {
    None => true
    Some(w) => w.length() == count && all_finite(w)
  }
}

///|
fn NurbsCurve::check(self : NurbsCurve) -> Unit raise Invalid {
  require(
    self.dim == 2 || (self.dim == 3 && self.points_3d),
    "a curve's dimension is 2 or 3",
  )
  let count = self.points.length().to_uint64()
  require(
    self.degree >= 1 && count > self.degree.to_uint64(),
    "a curve has degree 1 or more and degree + 1 points",
  )
  require(
    knots_fit(self.knots, count, self.degree),
    "a curve has points + degree + 1 knots",
  )
  require(
    weights_fit(self.weights, self.points.length()),
    "a rational curve has a finite weight per point",
  )
  require(
    all_finite(self.knots) && points_finite(self.points),
    "a curve's numbers are finite",
  )
}

///|
fn length_of(list : Array[Double]?) -> Int64 {
  match list {
    Some(list) => list.length().to_int64()
    None => 0
  }
}

///|
/// How many numbers it holds, for the record's item budget.
fn NurbsCurve::items(self : NurbsCurve) -> Int64 {
  self.knots.length().to_int64() +
  self.points.length().to_int64() +
  length_of(self.weights)
}

///|
fn NurbsSurface::check(self : NurbsSurface) -> Unit raise Invalid {
  let nu = self.u_count.to_uint64()
  let nv = self.v_count.to_uint64()
  require(
    self.u_degree >= 1 &&
    self.v_degree >= 1 &&
    nu > self.u_degree.to_uint64() &&
    nv > self.v_degree.to_uint64(),
    "a surface has degree 1 or more and degree + 1 points each way",
  )
  // Two numbers of 32 bits: the product fits.
  require(
    nu * nv == self.points.length().to_uint64(),
    "a surface has u_count * v_count points",
  )
  require(
    knots_fit(self.u_knots, nu, self.u_degree) &&
    knots_fit(self.v_knots, nv, self.v_degree),
    "a surface has count + degree + 1 knots each way",
  )
  require(
    weights_fit(self.weights, self.points.length()),
    "a rational surface has a finite weight per point",
  )
  require(
    all_finite(self.u_knots) &&
    all_finite(self.v_knots) &&
    points_finite(self.points),
    "a surface's numbers are finite",
  )
}

///|
fn NurbsSurface::items(self : NurbsSurface) -> Int64 {
  self.u_knots.length().to_int64() +
  self.v_knots.length().to_int64() +
  self.points.length().to_int64() +
  length_of(self.weights)
}

///|
fn check_form(
  form : NurbsSurface,
  revolution : Revolution?,
  plane : PlaneSupport?,
) -> Unit raise Invalid {
  form.check()
  if revolution is Some(r) {
    require(
      points_finite([r.origin, r.x_axis, r.y_axis]) &&
      all_finite([r.radius, r.semi_angle_deg]),
      "a cone or cylinder's numbers are finite",
    )
  }
  if plane is Some(p) {
    let (su, sv) = p.uv_scale
    require(
      points_finite([p.origin, p.x_axis, p.y_axis]) &&
      all_finite([su, sv]) &&
      su != 0.0 &&
      sv != 0.0,
      "a plane's numbers are finite with non-zero scales",
    )
  }
}

///|
fn Support::check(self : Support, depth : Int32) -> Unit raise Invalid {
  match self {
    Nurbs(form~, revolution~, plane~, ..) => check_form(form, revolution, plane)
    Blend(b) => b.check(depth + 1)
  }
}

///|
fn Support::items(self : Support) -> Int64 {
  match self {
    Nurbs(form~, ..) => form.items()
    Blend(b) => b.items()
  }
}

///|
fn Chamfer::sizes(self : Chamfer) -> (Double, Double) {
  match self.size {
    Distances(d) => d
    DistanceAngle(distance~, angle~) => (distance, angle)
    Chord(l) => (l, l)
  }
}

///|
fn Chamfer::finite(self : Chamfer) -> Bool {
  let (a, b) = self.sizes()
  all_finite([a, b, self.wedge])
}

///|
fn BallBlend::check(self : BallBlend, depth : Int32) -> Unit raise Invalid {
  require(depth <= RECORD_MAX_DEPTH, "blends nest at most 3 definitions deep")
  self.supports.0.check(depth)
  self.supports.1.check(depth)
  require(
    all_finite([
      self.sides.0,
      self.sides.1,
      self.thumbweight,
      self.bound,
      self.map.a.0,
      self.map.a.1,
      self.map.b.0,
      self.map.b.1,
    ]),
    "a definition's numbers are finite",
  )
  let mut setbacks = false
  if self.chamfer is Some(c) {
    require(c.finite(), "a definition's numbers are finite")
    if c.setbacks {
      setbacks = true
      let (a, b) = c.sizes()
      require(a > 0.0 && b > 0.0, "a chamfer of setbacks has positive sizes")
      require(c.wedge == 0.0, "a chamfer of setbacks has no wedge: it is 0")
      require(
        !(c.size is DistanceAngle(..)),
        "a chamfer of setbacks by a distance and an angle is not defined yet",
      )
    }
  }
  // A chamfer of setbacks has no ball, and only it has none.
  require(
    setbacks == (self.radius is Edge) && !(setbacks && self.order != 0),
    "a chamfer of setbacks, of order 0, has the edge for its radius, and only it has",
  )
  match self.radius {
    Constant((a, b)) =>
      require(all_finite([a, b]), "a definition's numbers are finite")
    Law(law) => law.check()
    Edge => ()
    EqualSetback =>
      require(
        self.order == 0 &&
        self.chamfer is Some({ size: Distances((a, b)), setbacks: false, .. }) &&
        a > 0.0 &&
        b > 0.0,
        "a local wedge needs a chamfer of two positive setbacks",
      )
  }
  self.leader.check()
  self.seeds.0.check()
  self.seeds.1.check()
}

///|
fn BallBlend::items(self : BallBlend) -> Int64 {
  let law = match self.radius {
    Law(law) => law.items()
    Constant(_) | Edge | EqualSetback => 0
  }
  self.supports.0.items() +
  self.supports.1.items() +
  law +
  self.leader.items() +
  self.seeds.0.items() +
  self.seeds.1.items()
}

///|
fn NestedBlend::check(self : NestedBlend, depth : Int32) -> Unit raise Invalid {
  self.definition.check(depth)
  self.net.check()
}

///|
fn NestedBlend::items(self : NestedBlend) -> Int64 {
  self.definition.items() + self.net.items()
}

///|
fn ExactRound::check(self : ExactRound) -> Unit raise Invalid {
  for support in [self.supports.0, self.supports.1] {
    match support {
      Nurbs(form~, revolution~, plane~, ..) =>
        check_form(form, revolution, plane)
      Blend(_) => raise Invalid("an exact round's supports are faces")
    }
  }
  let { inputs: i, leader_map: m, .. } = self
  require(
    all_finite([
      self.radius,
      i.uv.0.0,
      i.uv.0.1,
      i.uv.1.0,
      i.uv.1.1,
      i.offsets.0,
      i.offsets.1,
      i.centre.x,
      i.centre.y,
      i.centre.z,
      i.tol,
      m.a,
      m.b,
    ]),
    "an exact round's numbers are finite",
  )
  require(m.b != 0.0, "the leader's map is singular")
  if self.class == "Chord" {
    guard self.chamfer is Some(c) else {
      raise Invalid("a chord keeps its chamfer's sizes")
    }
    require(
      self.order == 0 && self.radius == 0.0,
      "a chord's section is of order 0, with no ball",
    )
    require(c.finite(), "an exact round's numbers are finite")
    require(
      !c.setbacks,
      "an exact round's chamfer is of offsets: one of setbacks has no exact class yet",
    )
  } else {
    require(self.radius > 0.0, "the ball's radius is positive")
    require(
      self.order == 1 && self.chamfer is None,
      "an exact round's section is the ball's circle",
    )
  }
  if self.leader is Some(leader) {
    leader.check()
  }
}

///|
/// The structural check of the definition, nested supports included.
fn BlendDefinition::check(self : BlendDefinition) -> Unit raise Invalid {
  match self {
    Procedural(d) => d.check(1)
    ExactRound(r) => r.check()
    Offset(o) => {
      o.base.check()
      require(
        all_finite([
          o.distance,
          o.bound,
          o.map.a.0,
          o.map.a.1,
          o.map.b.0,
          o.map.b.1,
        ]),
        "a definition's numbers are finite",
      )
    }
    BlendOffset(o) => {
      o.blend.check(1)
      require(
        @values.is_finite(o.distance) && o.distance != 0.0,
        "an offset's distance is finite and not zero",
      )
      require(
        @values.is_finite(o.net_bound) && o.net_bound >= 0.0,
        "a bound is finite and not negative",
      )
    }
  }
}

///|
/// How many numbers it holds, for the record's item budget.
fn BlendDefinition::items(self : BlendDefinition) -> Int64 {
  match self {
    Procedural(d) => d.items()
    ExactRound(r) =>
      r.supports.0.items() +
      r.supports.1.items() +
      (match r.leader {
        Some(leader) => leader.items()
        None => 0
      })
    Offset(o) => o.base.items()
    BlendOffset(o) => o.blend.items()
  }
}
