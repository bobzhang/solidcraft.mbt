// A sketch as a design file has it. Ported from what `crates/sketch/src` derives
// for its types with `serde`: the names of the fields, their order, and which are
// left out when they say nothing. The same sketch gives the same text in both.

///|
fn real(x : Double) -> Json {
  let text = @jsontext.number(x)
  if text == "null" {
    Json::null()
  } else {
    Json::number(x, repr=text)
  }
}

///|
fn whole(n : Int32) -> Json {
  Json::number(n.to_double(), repr=n.to_string())
}

///|
fn vec2_json(p : @values.Vec2) -> Json {
  Json::array([real(p.x), real(p.y)])
}

///|
fn vec3_json(p : @values.Vec3) -> Json {
  Json::array([real(p.x), real(p.y), real(p.z)])
}

///|
fn[T] list(items : Array[T], f : (T) -> Json) -> Json {
  Json::array(items.map(f))
}

///|
fn strings(items : Array[String]) -> Json {
  list(items, s => Json::string(s))
}

///|
/// The fields of an object, in the order they are written.
priv struct Out(Map[String, Json])

///|
fn Out::new() -> Out {
  Out(Map([]))
}

///|
fn Out::json(self : Out) -> Json {
  Json::object(self.0)
}

///|
fn Out::put(self : Out, key : String, value : Json) -> Unit {
  self.0[key] = value
}

///|
fn Out::text(self : Out, key : String, value : String) -> Unit {
  self.put(key, Json::string(value))
}

///|
fn Out::real(self : Out, key : String, value : Double) -> Unit {
  self.put(key, real(value))
}

///|
fn Out::whole(self : Out, key : String, value : Int32) -> Unit {
  self.put(key, whole(value))
}

///|
fn Out::flag(self : Out, key : String, value : Bool) -> Unit {
  self.put(key, Json::boolean(value))
}

///|
/// Written only when it is set.
fn Out::set_flag(self : Out, key : String, value : Bool) -> Unit {
  if value {
    self.flag(key, true)
  }
}

///|
/// Written only when there is one.
fn Out::some_text(self : Out, key : String, value : String?) -> Unit {
  if value is Some(s) {
    self.text(key, s)
  }
}

///|
/// Written only when it holds something.
fn[T] Out::some_list(
  self : Out,
  key : String,
  items : Array[T],
  f : (T) -> Json,
) -> Unit {
  if !items.is_empty() {
    self.put(key, list(items, f))
  }
}

///|
/// Pairs of an id and whether it runs forwards.
fn walk_json(walk : Array[(String, Bool)]) -> Json {
  list(walk, w => Json::array([Json::string(w.0), Json::boolean(w.1)]))
}

///|
fn SPoint::json(self : SPoint) -> Json {
  let o = Out::new()
  o.text("id", self.id)
  o.put("pos", vec2_json(self.pos))
  o.flag("fixed", self.fixed)
  o.some_text("link", self.link)
  if self.exprs is Some(e) {
    let x = Out::new()
    x.some_text("x", e.x)
    x.some_text("y", e.y)
    o.put("exprs", x.json())
  }
  o.set_flag("construction", self.construction)
  o.json()
}

///|
/// The kind of a curve, among the curve's own fields.
fn Out::curve_kind(o : Out, kind : CurveKind) -> Unit {
  match kind {
    Line(a~, b~) => {
      o.text("type", "line")
      o.whole("a", a)
      o.whole("b", b)
    }
    Circle(c~, r~) => {
      o.text("type", "circle")
      o.whole("c", c)
      o.real("r", r)
    }
    Arc(c~, a~, b~) => {
      o.text("type", "arc")
      o.whole("c", c)
      o.whole("a", a)
      o.whole("b", b)
    }
    Ellipse(c~, m~, r~) => {
      o.text("type", "ellipse")
      o.whole("c", c)
      o.whole("m", m)
      o.real("r", r)
    }
    Spline(pts~, control~, degree~, periodic~, nurbs~, handles~) => {
      o.text("type", "spline")
      o.put("pts", list(pts, whole))
      o.set_flag("control", control)
      o.whole("degree", degree)
      o.set_flag("periodic", periodic)
      if nurbs is Some(own) {
        let n = Out::new()
        n.put("knots", list(own.knots, real))
        n.some_list("weights", own.weights, real)
        o.put("nurbs", n.json())
      }
      o.some_list("handles", handles, whole)
    }
    Conic(a~, b~, apex~, rho~) => {
      o.text("type", "conic")
      o.whole("a", a)
      o.whole("b", b)
      o.whole("apex", apex)
      o.real("rho", rho)
    }
  }
}

///|
fn Curve::json(self : Curve) -> Json {
  let o = Out::new()
  o.text("id", self.id)
  o.curve_kind(self.kind)
  o.flag("construction", self.construction)
  o.set_flag("reversed", self.reversed)
  o.some_text("link", self.link)
  o.set_flag("centerline", self.centerline)
  o.set_flag("fixed", self.fixed)
  o.set_flag("infinite", self.infinite)
  o.some_text("spline_handle_of", self.spline_handle_of)
  o.some_text("spline_control_polygon_of", self.spline_control_polygon_of)
  o.some_text("cut_from", self.cut_from)
  o.json()
}

///|
fn LinearAxis::word(self : LinearAxis) -> String {
  match self {
    Aligned => "aligned"
    Horizontal => "horizontal"
    Vertical => "vertical"
  }
}

///|
fn TwoCircles::word(self : TwoCircles) -> String {
  match self {
    Apart => "apart"
    Crossing => "crossing"
    Nested => "nested"
    Overall => "overall"
    FarA => "far_a"
    FarB => "far_b"
  }
}

///|
/// Written unless it is measured straight.
fn Out::axis(o : Out, axis : LinearAxis) -> Unit {
  if axis != Aligned {
    o.text("axis", axis.word())
  }
}

///|
/// The kind of a constraint, among the constraint's own fields.
fn Out::constraint_kind(o : Out, kind : ConstraintKind) -> Unit {
  // The type and up to three references, each by its name.
  let refs = (word : String, named : Array[(String, Int32)]) => {
    o.text("type", word)
    for n in named {
      o.whole(n.0, n.1)
    }
  }
  match kind {
    PatternPoint(p~, q~, center~, angle~, offset~, directions~) => {
      refs("pattern_point", [("p", p), ("q", q)])
      o.put(
        "center",
        match center {
          Some(c) => whole(c)
          None => Json::null()
        },
      )
      o.real("angle", angle)
      o.put("offset", vec2_json(offset))
      let direction = (k : Int32) => {
        match directions.get(k) {
          Some(Some((l, along))) => Json::array([whole(l), vec2_json(along)])
          _ => Json::null()
        }
      }
      o.put("directions", Json::array([direction(0), direction(1)]))
    }
    PatternRadius(a~, b~) => refs("pattern_radius", [("a", a), ("b", b)])
    Coincident(p~, q~) => refs("coincident", [("p", p), ("q", q)])
    PointOnCurve(p~, c~) => refs("point_on_curve", [("p", p), ("c", c)])
    PointAlong(p~, c~, at~) => {
      refs("point_along", [("p", p), ("c", c)])
      o.real("at", at)
    }
    Horizontal(l~) => refs("horizontal", [("l", l)])
    Vertical(l~) => refs("vertical", [("l", l)])
    HorizontalPoints(p~, q~) => refs("horizontal_points", [("p", p), ("q", q)])
    VerticalPoints(p~, q~) => refs("vertical_points", [("p", p), ("q", q)])
    Parallel(a~, b~) => refs("parallel", [("a", a), ("b", b)])
    Perpendicular(a~, b~) => refs("perpendicular", [("a", a), ("b", b)])
    Collinear(a~, b~) => refs("collinear", [("a", a), ("b", b)])
    Tangent(a~, b~) => refs("tangent", [("a", a), ("b", b)])
    Smooth(a~, b~) => refs("smooth", [("a", a), ("b", b)])
    Equal(a~, b~) => refs("equal", [("a", a), ("b", b)])
    Concentric(a~, b~) => refs("concentric", [("a", a), ("b", b)])
    Midpoint(p~, l~) => refs("midpoint", [("p", p), ("l", l)])
    Symmetric(p~, q~, l~) => refs("symmetric", [("p", p), ("q", q), ("l", l)])
    SymmetricLines(a~, b~, l~) =>
      refs("symmetric_lines", [("a", a), ("b", b), ("l", l)])
    Fix(p~) => refs("fix", [("p", p)])
    Pierce(p~, sketch~, curve~, plane~, world~) => {
      refs("pierce", [("p", p)])
      o.put("sketch", Json::number(sketch.to_double(), repr=sketch.to_string()))
      o.text("curve", curve)
      let frame = Out::new()
      frame.put("origin", vec3_json(plane.origin))
      frame.put("x_dir", vec3_json(plane.x))
      frame.put("y_dir", vec3_json(plane.y))
      o.put("plane", frame.json())
      o.put("world", list(world, vec3_json))
    }
    Distance(p~, q~, ..) => refs("distance", [("p", p), ("q", q)])
    DistanceX(p~, q~, ..) => refs("distance_x", [("p", p), ("q", q)])
    DistanceY(p~, q~, ..) => refs("distance_y", [("p", p), ("q", q)])
    PointLineDistance(p~, l~, ..) =>
      refs("point_line_distance", [("p", p), ("l", l)])
    LineCircleDistance(l~, c~, ..) =>
      refs("line_circle_distance", [("l", l), ("c", c)])
    PointCircleDistance(p~, c~, ..) =>
      refs("point_circle_distance", [("p", p), ("c", c)])
    CircleCircleDistance(a~, b~, ..) =>
      refs("circle_circle_distance", [("a", a), ("b", b)])
    Length(l~, ..) => refs("length", [("l", l)])
    LineAngle(l~, ..) => refs("line_angle", [("l", l)])
    ArcSweep(c~, ..) => refs("arc_sweep", [("c", c)])
    SlotOverallLength(a~, b~, ..) =>
      refs("slot_overall_length", [("a", a), ("b", b)])
    Radius(c~, ..) => refs("radius", [("c", c)])
    Diameter(c~, ..) => refs("diameter", [("c", c)])
    Angle(a~, b~, ..) => refs("angle", [("a", a), ("b", b)])
    ArcLength(c~, ..) => refs("arc_length", [("c", c)])
    LinearDiameter(p~, l~, ..) => refs("linear_diameter", [("p", p), ("l", l)])
    OffsetDistance(output~, ..) => {
      o.text("type", "offset_distance")
      o.text("output", output)
    }
    PatternSpacing(pattern~, second~, ..) => {
      o.text("type", "pattern_spacing")
      o.text("pattern", pattern)
      o.set_flag("second", second)
    }
  }
  if kind.value() is Some(value) {
    o.real("value", value)
  }
  match kind {
    LineCircleDistance(inside~, far~, ..) => {
      o.set_flag("inside", inside)
      o.set_flag("far", far)
    }
    PointCircleDistance(inside~, far~, axis~, ..) => {
      o.set_flag("inside", inside)
      o.set_flag("far", far)
      o.axis(axis)
    }
    CircleCircleDistance(circles~, axis~, ..) => {
      if circles != Apart {
        o.text("circles", circles.word())
      }
      o.axis(axis)
    }
    Angle(flip~, ..) => o.set_flag("flip", flip)
    OffsetDistance(reverse~, ..) => o.flag("reverse", reverse)
    _ => ()
  }
}

///|
fn DimensionTolerance::json(self : DimensionTolerance) -> Json {
  let o = Out::new()
  match self {
    PlusMinus(plus~, minus~) => {
      o.real("plus", plus)
      o.real("minus", minus)
    }
    Limits(upper~, lower~) => {
      o.real("upper", upper)
      o.real("lower", lower)
    }
    Fit(code) => o.text("fit", code)
  }
  o.json()
}

///|
fn Constraint::json(self : Constraint) -> Json {
  let o = Out::new()
  o.text("id", self.id)
  o.constraint_kind(self.kind)
  o.some_text("param", self.param)
  o.set_flag("driven", self.driven)
  o.some_text("driven_param", self.driven_param)
  if self.text is Some(at) {
    o.put("text", vec2_json(at))
  }
  if self.tolerance is Some(t) {
    o.put("tolerance", t.json())
  }
  match self.role {
    Normal => ()
    Auxiliary => o.text("role", "auxiliary")
    Exact => o.text("role", "exact")
  }
  if self.count is Some(n) {
    o.put("count", Json::number(n.to_double(), repr=n.to_string()))
  }
  o.json()
}

///|
fn PatternAlignment::word(self : PatternAlignment) -> String {
  match self {
    Left => "left"
    Center => "center"
    Right => "right"
  }
}

///|
/// Written unless it is a plain count and spacing.
fn Out::row(o : Out, key : String, row : SketchPatternRow) -> Unit {
  if row == SketchPatternRow::plain() {
    return
  }
  let r = Out::new()
  if row.distance != CountSpacing {
    r.text("distance", row.distance.as_str())
  }
  r.some_text("extent", row.extent)
  r.some_list("spacing_list", row.spacing_list, s => Json::string(s))
  r.set_flag("copy_at_end", row.copy_at_end)
  r.some_list("offsets", row.offsets, real)
  o.put(key, r.json())
}

///|
fn SketchPatternKind::json(self : SketchPatternKind) -> Json {
  let o = Out::new()
  let text_or_null = (s : String?) => {
    match s {
      Some(s) => Json::string(s)
      None => Json::null()
    }
  }
  match self {
    Circular(k) => {
      o.text("type", "circular")
      o.text("center", k.center)
      o.whole("count", k.count)
      o.real("angle", k.angle)
      o.text("alignment", k.alignment.word())
      o.flag("reversed", k.reversed)
    }
    Rectangular(k) => {
      o.text("type", "rectangular")
      o.put("dir", vec2_json(k.dir))
      o.put(
        "dir2",
        match k.dir2 {
          Some(d) => vec2_json(d)
          None => Json::null()
        },
      )
      o.put("direction", text_or_null(k.direction))
      o.put("direction2", text_or_null(k.direction2))
      o.whole("count", k.count)
      o.real("spacing", k.spacing)
      o.whole("count2", k.count2)
      o.real("spacing2", k.spacing2)
      o.text("alignment", k.alignment.word())
      o.text("alignment2", k.alignment2.word())
      o.flag("reversed", k.reversed)
      o.flag("reversed2", k.reversed2)
      o.row("row", k.row)
      o.row("row2", k.row2)
    }
  }
  o.json()
}

///|
fn PatternInstance::json(self : PatternInstance) -> Json {
  let o = Out::new()
  o.put("index", Json::array([whole(self.index.0), whole(self.index.1)]))
  o.put("curves", strings(self.curves))
  o.put(
    "points",
    list(self.points, p => Json::array([Json::string(p.0), Json::string(p.1)])),
  )
  o.put("constraints", strings(self.constraints))
  o.json()
}

///|
/// By code point, as the original orders the keys of its maps.
fn compare_text(a : String, b : String) -> Int32 {
  let (x, y) = (a.iter(), b.iter())
  while true {
    match (x.next(), y.next()) {
      (None, None) => return 0
      (None, Some(_)) => return -1
      (Some(_), None) => return 1
      (Some(c), Some(d)) => if c != d { return c.compare(d) }
    }
  }
  0
}

///|
/// A map with its keys in order.
fn[T] map_json(map : Map[String, T], f : (T) -> Json) -> Json {
  let entries = map.to_array()
  entries.sort_by((a, b) => compare_text(a.0, b.0))
  let o = Out::new()
  for e in entries {
    o.put(e.0, f(e.1))
  }
  o.json()
}

///|
fn SketchPattern::json(self : SketchPattern) -> Json {
  let o = Out::new()
  o.text("id", self.id)
  o.put("entities", strings(self.entities))
  o.put("kind", self.kind.json())
  o.some_text("count_expression", self.count_expression)
  o.put("instances", list(self.instances, i => i.json()))
  if !self.expressions.is_empty() {
    o.put("expressions", map_json(self.expressions, e => Json::string(e)))
  }
  o.json()
}

///|
fn SketchGroup::json(self : SketchGroup) -> Json {
  let o = Out::new()
  o.text("id", self.id)
  o.some_text("name", self.name)
  o.put("curves", strings(self.curves))
  o.text("axis", self.axis)
  o.text("scale", if self.scale == Free { "free" } else { "fixed" })
  o.real("length", self.length)
  o.put(
    "points",
    list(self.points, p => Json::array([Json::string(p.0), vec2_json(p.1)])),
  )
  o.some_list("radii", self.radii, r => {
    Json::array([Json::string(r.0), real(r.1)])
  })
  let ids = (o : Out, key : String, items : Array[String]) => {
    o.some_list(key, items, s => Json::string(s))
  }
  ids(o, "held", self.held)
  ids(o, "loose", self.loose)
  o.set_flag("show_held", self.show_held)
  if self.open is Some(open) {
    let g = Out::new()
    ids(g, "driving", open.driving)
    ids(g, "outside", open.outside)
    ids(g, "points", open.points)
    ids(g, "own", open.own)
    o.put("open", g.json())
  }
  o.json()
}

///|
fn OffsetRole::json(self : OffsetRole) -> Json {
  let o = Out::new()
  o.text("output", self.output)
  o.text("kind", if self.kind == Line { "line" } else { "arc" })
  o.text("start", self.start)
  o.text("end", self.end)
  o.flag("retired", self.retired)
  if self.flags != OffsetRoleFlags::none() {
    let f = Out::new()
    f.flag("construction", self.flags.construction)
    f.flag("centerline", self.flags.centerline)
    f.flag("reversed", self.flags.reversed)
    f.flag("fixed", self.flags.fixed)
    f.set_flag("infinite", self.flags.infinite)
    o.put("flags", f.json())
  }
  o.json()
}

///|
fn OffsetChain::json(self : OffsetChain) -> Json {
  let o = Out::new()
  o.put("sources", walk_json(self.sources))
  o.put("outputs", strings(self.outputs))
  o.real("distance", self.distance)
  o.flag("closed", self.closed)
  o.set_flag("free_ends", self.free_ends)
  if self.topology is Some(t) {
    let topology = Out::new()
    topology.whole("version", t.version)
    topology.text("id", t.id)
    topology.put("roles", list(t.roles, r => r.json()))
    o.put("topology", topology.json())
  }
  o.json()
}

///|
fn FreeformOffset::json(self : FreeformOffset) -> Json {
  let o = Out::new()
  o.text("source", self.source)
  o.text("output", self.output)
  o.flag("forward", self.forward)
  o.real("distance", self.distance)
  o.whole("divisions", self.divisions)
  o.whole("pieces", self.pieces)
  o.flag("closed", self.closed)
  o.real("tolerance", self.tolerance)
  o.whole("certificate", self.certificate)
  o.json()
}

///|
fn FreeformChainOffset::json(self : FreeformChainOffset) -> Json {
  let o = Out::new()
  o.put("sources", walk_json(self.sources))
  o.put("outputs", strings(self.outputs))
  o.real("distance", self.distance)
  o.json()
}

///|
fn SketchView::json(self : SketchView) -> Json {
  let o = Out::new()
  o.set_flag("hide_profile", self.hide_profile)
  o.set_flag("hide_points", self.hide_points)
  o.set_flag("hide_dimensions", self.hide_dimensions)
  o.set_flag("hide_constraints", self.hide_constraints)
  o.set_flag("hide_projected", self.hide_projected)
  o.set_flag("hide_construction", self.hide_construction)
  o.set_flag("hide_control_polygons", self.hide_control_polygons)
  o.set_flag("hide_grid", self.hide_grid)
  o.set_flag("no_snap", self.no_snap)
  o.set_flag("slice", self.slice)
  o.set_flag("three_d", self.three_d)
  o.set_flag("no_plane_chosen", self.no_plane_chosen)
  if self.color is Some((r, g, b)) {
    o.put(
      "color",
      Json::array([whole(r.to_int()), whole(g.to_int()), whole(b.to_int())]),
    )
  }
  o.json()
}

///|
/// The sketch as a design has it, numbers written as the original writes them.
pub fn Sketch::to_json(self : Sketch) -> Json {
  let o = Out::new()
  o.put("points", list(self.points, p => p.json()))
  o.put("curves", list(self.curves, c => c.json()))
  o.put("constraints", list(self.constraints, c => c.json()))
  o.some_list("patterns", self.patterns, p => p.json())
  o.some_list("groups", self.groups, b => b.json())
  o.some_list("links", self.links, l => l.saved)
  o.some_list("offsets", self.offsets, r => r.json())
  o.some_list("freeform_offsets", self.freeform_offsets, r => r.json())
  o.some_list("freeform_chain_offsets", self.freeform_chain_offsets, r => {
    r.json()
  })
  o.some_list("wires", self.wires, w => w.saved)
  o.some_list("wire_constraints", self.wire_constraints, c => c.saved)
  o.set_flag("wires_joined", self.wires_joined)
  o.some_list("equations", self.equations, e => e.saved)
  o.put(
    "counters",
    map_json(self.counters, n => Json::number(n.to_double(), repr=n.to_string())),
  )
  if self.view != SketchView::default() {
    o.put("view", self.view.json())
  }
  o.json()
}

///|
/// The text of the sketch in a design saved as plain JSON: two spaces a level, with
/// a point's coordinates on one line.
pub fn Sketch::save(self : Sketch) -> String {
  @jsontext.pretty(self.to_json().stringify())
}
