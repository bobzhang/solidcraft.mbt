// A sketch described: its curves, points, constraints and profiles with what is determined.
// Ported from `sketch_json` in `crates/engine/src/cmd/inspect.rs`, the reply of
// `sketch.inspect`. The profiles that 3D curves close in planes of their own are not in it.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot}

///|
extend @values.Plane with @geom.PlaneGeom::{to_world}

///|
fn num(x : Double) -> Json {
  Json::number(x)
}

///|
fn whole(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
fn at2(p : @values.Vec2) -> Json {
  Json::array([num(p.x), num(p.y)])
}

///|
fn at3(p : @values.Vec3) -> Json {
  Json::array([num(p.x), num(p.y), num(p.z)])
}

///|
fn words(list : Array[String]) -> Json {
  Json::array(list.map(s => Json::string(s)))
}

///|
fn or_null(text : String?) -> Json {
  match text {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
fn vec3_of(json : Json?) -> @values.Vec3? {
  match json {
    Some([Number(x, ..), Number(y, ..), Number(z, ..)]) =>
      Some(@values.vec3(x, y, z))
    _ => None
  }
}

///|
fn plane_json(p : @values.Plane) -> Json {
  { "origin": at3(p.origin), "x_dir": at3(p.x), "y_dir": at3(p.y) }
}

///|
/// What the original calls a constraint of this kind.
pub fn constraint_name(kind : @sketch.ConstraintKind) -> String {
  match kind {
    PatternPoint(..) | PatternRadius(..) => "Pattern"
    Coincident(..) | PointOnCurve(..) => "Coincident"
    PointAlong(..) => "PointAlong"
    Horizontal(..) | HorizontalPoints(..) => "Horizontal"
    Vertical(..) | VerticalPoints(..) => "Vertical"
    Parallel(..) => "Parallel"
    Perpendicular(..) => "Perpendicular"
    Collinear(..) => "Collinear"
    Tangent(..) => "Tangent"
    Equal(..) => "Equal"
    Concentric(..) => "Concentric"
    Midpoint(..) => "MidPoint"
    Symmetric(..) | SymmetricLines(..) => "Symmetry"
    Fix(..) => "Fix"
    Pierce(..) => "Pierce"
    Distance(..)
    | DistanceX(..)
    | DistanceY(..)
    | PointLineDistance(..)
    | LineCircleDistance(..)
    | PointCircleDistance(..)
    | CircleCircleDistance(..)
    | Length(..)
    | PatternSpacing(..)
    | SlotOverallLength(..) => "LinearDimension"
    Radius(..) => "RadialDimension"
    Diameter(..) => "DiameterDimension"
    Angle(..) | LineAngle(..) | ArcSweep(..) => "AngularDimension"
    Smooth(..) => "Smooth"
    ArcLength(..) => "ArcLengthDimension"
    LinearDiameter(..) => "LinearDiameterDimension"
    OffsetDistance(..) => "OffsetDimension"
  }
}

///|
/// A curve with the points it goes by: their ids and where they are.
fn curve_json(
  sk : @sketch.Sketch,
  i : Int32,
  determined : Bool,
) -> Map[String, Json] {
  let c = sk.curves[i]
  let o : Map[String, Json] = { "id": Json::string(c.id) }
  let id = (p : Int32) => {
    Json::string(
      match sk.points.get(p) {
        Some(p) => p.id
        None => ""
      },
    )
  }
  let at = (p : Int32) => {
    match sk.point(p) {
      Some(p) => at2(p)
      None => Json::null()
    }
  }
  let put = (name : String, p : Int32) => {
    o[name] = id(p)
    o["\{name}_at"] = at(p)
  }
  match c.kind {
    Line(a~, b~) => {
      o["type"] = "line"
      put("start", a)
      put("end", b)
    }
    Circle(c~, r~) => {
      o["type"] = "circle"
      put("center", c)
      o["radius"] = num(r)
    }
    Arc(c~, a~, b~) => {
      o["type"] = "arc"
      put("center", c)
      put("start", a)
      put("end", b)
      o["radius"] = match sk.radius(i) {
        Some(r) => num(r)
        None => Json::null()
      }
    }
    Ellipse(c~, m~, r~) => {
      o["type"] = "ellipse"
      put("center", c)
      put("major", m)
      o["minor_radius"] = num(r)
    }
    Conic(a~, b~, apex~, rho~) => {
      o["type"] = "conic"
      put("start", a)
      put("end", b)
      put("apex", apex)
      o["rho"] = num(rho)
    }
    Spline(pts~, control~, degree~, periodic~, nurbs~, handles~) => {
      o["type"] = "spline"
      o["points"] = Json::array(pts.map(id))
      o["points_at"] = Json::array(pts.map(at))
      o["control"] = Json::boolean(control)
      o["degree"] = whole(degree)
      o["periodic"] = Json::boolean(periodic)
      o["tangent_handles"] = Json::array(
        handles.map(p => {
          let line = sk.curves
            .iter()
            .find_first(l => {
              l.spline_handle_of == Some(c.id) &&
              l.kind is Line(a~, b~) &&
              (a == p || b == p)
            })
          (
            {
              "point": id(p),
              "at": at(p),
              "curve": or_null(line.map(l => l.id)),
            } : Json)
        }),
      )
      if nurbs is Some(n) {
        o["knots"] = Json::array(n.knots.map(num))
        if !n.weights.is_empty() {
          o["weights"] = Json::array(n.weights.map(num))
        }
      }
    }
  }
  o["construction"] = Json::boolean(c.construction)
  o["fixed"] = Json::boolean(sk.curve_locked(i))
  o["fully_constrained"] = Json::boolean(determined)
  if c.link is Some(link) {
    o["link"] = Json::string(link)
  }
  o
}

///|
/// A 3D curve, from what the design has of it.
fn wire_json(saved : Json) -> Json {
  guard saved is Object(w) else { return Json::null() }
  let pts = match w.get("pts") {
    Some(Array(l)) => l
    _ => []
  }
  let o : Map[String, Json] = {
    "id": w.get("id").unwrap_or(Json::null()),
    "points": whole(pts.length()),
    "start": pts.get(0).unwrap_or(Json::null()),
    "end": pts.get(pts.length() - 1).unwrap_or(Json::null()),
    "link": w.get("link").unwrap_or(Json::null()),
    "arc": Json::null(),
  }
  for key in ["ink_diameter", "ink_color"] {
    if w.get(key) is Some(x) && x != Json::null() {
      o[key] = x
    }
  }
  if w.get("arc") is Some(Object(arc)) &&
    (
      vec3_of(arc.get("center")),
      vec3_of(arc.get("start")),
      vec3_of(arc.get("end")),
      vec3_of(arc.get("normal")),
    )
    is (Some(c), Some(a), Some(b), Some(n)) {
    let (u, v) = (a - c, b - c)
    let turn = @det.atan2(u.cross(v).dot(n), u.dot(v))
    let turn = if turn <= 0.0 { turn + 6.283185307179586 } else { turn }
    o["arc"] = {
      "center": at3(c),
      "radius": arc.get("radius").unwrap_or(Json::null()),
      "start": at3(a),
      "end": at3(b),
      "sweep_deg": num(turn * (180.0 / 3.141592653589793)),
    }
  }
  if w.get("control") is Some(Object(control)) {
    o["control"] = {
      "degree": control.get("degree").unwrap_or(Json::null()),
      "points": w.get("fit").unwrap_or(Json::array([])),
    }
  }
  Json::object(o)
}

///|
fn wires_solve(report : @sketch.WireReport?) -> Json {
  guard report is Some(r) else { return Json::null() }
  let o : Map[String, Json] = {
    "ok": Json::boolean(r.ok),
    "dof": whole(r.dof),
    "failing": words(r.failing),
    "oversized": match r.oversized {
      Some(n) => whole(n)
      None => Json::null()
    },
  }
  if r.oversized_rows is Some(n) {
    o["oversized_rows"] = whole(n)
  }
  if r.out_of_time {
    o["out_of_time"] = Json::boolean(true)
  }
  if r.uncounted {
    o["uncounted"] = Json::boolean(true)
  }
  Json::object(o)
}

///|
/// Describe the solved sketch `sk`, which lies on `plane` in its component; `world` is the same
/// plane where the component stands. `report` is how it was solved, worked out here when it isn't
/// given. `expression` is what a parameter's row says.
pub fn inspect(
  sk : @sketch.Sketch,
  plane : @values.Plane,
  world~ : @values.Plane = plane,
  report? : @sketch.SolveReport,
  expression~ : (String) -> String? = _ => None,
) -> Json raise @sketch.SketchError {
  let report = match report {
    Some(r) => r
    None => {
      let sk = sk.copy()
      let flat = sk.solve()
      if sk.has_drawn_wires() {
        {
          ..flat,
          wires: Some(
            sk.solve_wires(places={ plane: Some(plane), planes: Map([]), }),
          ),
        }
      } else {
        flat
      }
    }
  }
  let holds = (list : Array[Bool], i : Int32) => list.get(i).unwrap_or(false)
  guard sk.to_json() is Object(saved) else { return Json::null() }
  let rows = (key : String) => {
    match saved.get(key) {
      Some(Array(l)) => l
      _ => []
    }
  }
  let own = (o : Map[String, Json], p : String) => {
    o["param"] = Json::string(p)
    o["expression"] = or_null(expression(p))
  }
  let constraints = []
  for i, row in rows("constraints") {
    guard row is Object(row) else { continue }
    let c = sk.constraints[i]
    let o : Map[String, Json] = {
      "id": Json::string(c.id),
      "name": Json::string(constraint_name(c.kind)),
    }
    if c.param is Some(p) {
      own(o, p)
    }
    // What the constraint has beside its kind stays out.
    for key, value in row {
      if !(key
        is ("id"
        | "name"
        | "param"
        | "expression"
        | "driven"
        | "driven_param"
        | "text"
        | "tolerance"
        | "role"
        | "count")) {
        o[key] = value
      }
    }
    constraints.push(Json::object(o))
  }
  let fixed = sk.fixed_points()
  let points = sk.points.mapi((i, p) => {
    let o : Map[String, Json] = {
      "id": Json::string(p.id),
      "at": at2(p.pos),
      "world": at3(world.to_world(p.pos)),
      "fixed": Json::boolean(holds(fixed, i)),
      "link": or_null(p.link),
      "fully_constrained": Json::boolean(holds(report.point_determined, i)),
    }
    if p.exprs is Some(e) {
      let by : Map[String, Json] = Map([])
      if e.x is Some(x) {
        by["x"] = Json::string(x)
      }
      if e.y is Some(y) {
        by["y"] = Json::string(y)
      }
      o["fixed_by"] = Json::object(by)
    }
    Json::object(o)
  })
  let wire_constraints = rows("wire_constraints").map(row => {
    guard row is Object(row) else { return row }
    let o = row.copy()
    if o.get("param") is Some(String(p)) {
      own(o, p)
    }
    if o.get("type") is Some(String("angle" | "plane_angle")) &&
      o.get("value") is Some(Number(x, ..)) {
      o["degrees"] = num(x * (180.0 / 3.141592653589793))
    }
    Json::object(o)
  })
  let profiles = @regions.find_profiles(sk).mapi((i, p) => {
    (
      {
        "index": whole(i),
        "area_mm2": num(p.area),
        "centroid_sketch": at2(p.centroid),
        "curves": words(@regions.distinct_curves(p.outer_curves)),
        "holes": Json::array(
          p.hole_curves.map(h => words(@regions.distinct_curves(h))),
        ),
      } : Json)
  })
  {
    "plane": plane_json(plane),
    "world_plane": plane_json(world),
    "status": if report.ok() {
      "solved"
    } else {
      "failed"
    },
    "dof": whole(report.shown_dof()),
    "fully_constrained": Json::boolean(report.shown_dof() == 0),
    "planar_dof": whole(report.dof),
    "failing": words(report.failing),
    "wires_solve": wires_solve(report.wires),
    "wire_constraints": Json::array(wire_constraints),
    "curves": Json::array(
      Array::makei(sk.curves.length(), i => {
        Json::object(curve_json(sk, i, holds(report.curve_determined, i)))
      }),
    ),
    "points": Json::array(points),
    "constraints": Json::array(constraints),
    "profiles": Json::array(profiles),
    "links": Json::array(rows("links")),
    "wires": Json::array(rows("wires").map(wire_json)),
  }
}
