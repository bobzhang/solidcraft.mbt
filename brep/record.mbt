// The record as JSON: what serde derives for the types of
// solidcore/crates/cad-values/src/brep.rs and brep/curve2.rs. The names of the fields, their
// order, the tag `kind`, the fields left out when they say nothing, and refusing a field or
// kind that is not known.

///|
fn tagged(kind : String, fields : Map[String, Value]) -> Value {
  let out : Map[String, Value] = Map([("kind", Value::String(kind))])
  for key, value in fields {
    out[key] = value
  }
  Object(out)
}

///|
fn frame_value(f : Frame) -> Value {
  Object({
    "origin": vec3(f.origin),
    "x_axis": vec3(f.x_axis),
    "y_axis": vec3(f.y_axis),
  })
}

///|
fn read_frame(value : Value) -> Frame raise DecodeError {
  let f = value.fields("struct Frame", ["origin", "x_axis", "y_axis"])
  {
    origin: f.must("origin").vec3(),
    x_axis: f.must("x_axis").vec3(),
    y_axis: f.must("y_axis").vec3(),
  }
}

///|
/// The curve as serde makes a value of it.
fn Curve::value(self : Curve) -> Value {
  match self {
    Line(start~, end~) =>
      tagged("line", { "start": vec3(start), "end": vec3(end) })
    Circle(frame~, radius~) =>
      tagged("circle", { "frame": frame_value(frame), "radius": real(radius) })
    Ellipse(frame~, radii~) =>
      tagged("ellipse", {
        "frame": frame_value(frame),
        "radii": real_pair(radii),
      })
    Polyline(points~) => tagged("polyline", { "points": list(points, vec3) })
    Spline(knots~, points~) =>
      tagged("spline", { "knots": reals(knots), "points": list(points, vec3) })
    RationalSpline(knots~, homogeneous~) =>
      tagged("rational_spline", {
        "knots": reals(knots),
        "homogeneous": list(homogeneous, hpoint),
      })
    SurfaceIntersection(surfaces~, leader~, tolerance~) =>
      tagged("surface_intersection", {
        "surfaces": Array([surfaces.0.value(), surfaces.1.value()]),
        "leader": leader.value(),
        "tolerance": real(tolerance),
      })
  }
}

///|
let curve_kinds : Array[(String, Array[String])] = [
  ("line", ["start", "end"]),
  ("circle", ["frame", "radius"]),
  ("ellipse", ["frame", "radii"]),
  ("polyline", ["points"]),
  ("spline", ["knots", "points"]),
  ("rational_spline", ["knots", "homogeneous"]),
  ("surface_intersection", ["surfaces", "leader", "tolerance"]),
]

///|
fn Curve::read(value : Value) -> Curve raise DecodeError {
  let (kind, f) = value.tagged("Curve", curve_kinds)
  match kind {
    "line" => Line(start=f.must("start").vec3(), end=f.must("end").vec3())
    "circle" =>
      Circle(frame=read_frame(f.must("frame")), radius=f.must("radius").real())
    "ellipse" =>
      Ellipse(
        frame=read_frame(f.must("frame")),
        radii=f.must("radii").pair(Value::real),
      )
    "polyline" => Polyline(points=f.must("points").list(Value::vec3))
    "spline" =>
      Spline(
        knots=f.must("knots").reals(),
        points=f.must("points").list(Value::vec3),
      )
    "rational_spline" =>
      RationalSpline(
        knots=f.must("knots").reals(),
        homogeneous=f.must("homogeneous").list(Value::hpoint),
      )
    // `tagged` lets no other kind through.
    _ =>
      SurfaceIntersection(
        surfaces=f.must("surfaces").pair(Surface::read),
        leader=Curve::read(f.must("leader")),
        tolerance=f.must("tolerance").real(),
      )
  }
}

///|
/// The surface as serde makes a value of it.
fn Surface::value(self : Surface) -> Value {
  match self {
    Plane(origin~, u_axis~, v_axis~) =>
      tagged("plane", {
        "origin": vec3(origin),
        "u_axis": vec3(u_axis),
        "v_axis": vec3(v_axis),
      })
    PlaneThrough(origin~, u_point~, v_point~) =>
      tagged("plane_through", {
        "origin": vec3(origin),
        "u_point": vec3(u_point),
        "v_point": vec3(v_point),
      })
    Cylinder(frame~, radius~) =>
      tagged("cylinder", { "frame": frame_value(frame), "radius": real(radius) })
    Cone(frame~, radius_at_origin~, half_angle~) =>
      tagged("cone", {
        "frame": frame_value(frame),
        "radius_at_origin": real(radius_at_origin),
        "half_angle": real(half_angle),
      })
    Sphere(frame~, radius~) =>
      tagged("sphere", { "frame": frame_value(frame), "radius": real(radius) })
    Torus(frame~, major_radius~, minor_radius~, tube_start~) => {
      let fields : Map[String, Value] = {
        "frame": frame_value(frame),
        "major_radius": real(major_radius),
        "minor_radius": real(minor_radius),
      }
      // Left out where it is zero, -0 too: its default.
      if tube_start != 0.0 {
        fields["tube_start"] = real(tube_start)
      }
      tagged("torus", fields)
    }
    BallPatch(center~, radius~) =>
      tagged("ball_patch", { "center": vec3(center), "radius": real(radius) })
    Spline(u_knots~, v_knots~, points~) =>
      tagged("spline", {
        "u_knots": reals(u_knots),
        "v_knots": reals(v_knots),
        "points": list(points, row => list(row, vec3)),
      })
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      tagged("rational_spline", {
        "u_knots": reals(u_knots),
        "v_knots": reals(v_knots),
        "homogeneous": list(homogeneous, row => list(row, hpoint)),
      })
    PlacedRevolution(profile~, origin~, axis~, matrix~, forward~) =>
      tagged("placed_revolution", {
        "profile": profile.value(),
        "origin": vec3(origin),
        "axis": vec3(axis),
        "matrix": list(matrix, hpoint),
        "forward": Bool(forward),
      })
    // A definition that can't be read is written as it stands; `validate` refuses it.
    Blend(definition~) => {
      let raw = Value::of_json(definition)
      let definition = BlendDefinition::read(raw).value() catch { _ => raw }
      tagged("blend", { "definition": definition })
    }
    Sweep(definition~) => {
      let raw = Value::of_json(definition)
      let definition = SweepDefinition::read(raw).value() catch { _ => raw }
      tagged("sweep", { "definition": definition })
    }
  }
}

///|
let surface_kinds : Array[(String, Array[String])] = [
  ("plane", ["origin", "u_axis", "v_axis"]),
  ("plane_through", ["origin", "u_point", "v_point"]),
  ("cylinder", ["frame", "radius"]),
  ("cone", ["frame", "radius_at_origin", "half_angle"]),
  ("sphere", ["frame", "radius"]),
  ("torus", ["frame", "major_radius", "minor_radius", "tube_start"]),
  ("ball_patch", ["center", "radius"]),
  ("spline", ["u_knots", "v_knots", "points"]),
  ("rational_spline", ["u_knots", "v_knots", "homogeneous"]),
  ("placed_revolution", ["profile", "origin", "axis", "matrix", "forward"]),
  ("blend", ["definition"]),
  ("sweep", ["definition"]),
]

///|
fn Surface::read(value : Value) -> Surface raise DecodeError {
  let (kind, f) = value.tagged("Surface", surface_kinds)
  match kind {
    "plane" =>
      Plane(
        origin=f.must("origin").vec3(),
        u_axis=f.must("u_axis").vec3(),
        v_axis=f.must("v_axis").vec3(),
      )
    "plane_through" =>
      PlaneThrough(
        origin=f.must("origin").vec3(),
        u_point=f.must("u_point").vec3(),
        v_point=f.must("v_point").vec3(),
      )
    "cylinder" =>
      Cylinder(
        frame=read_frame(f.must("frame")),
        radius=f.must("radius").real(),
      )
    "cone" =>
      Cone(
        frame=read_frame(f.must("frame")),
        radius_at_origin=f.must("radius_at_origin").real(),
        half_angle=f.must("half_angle").real(),
      )
    "sphere" =>
      Sphere(frame=read_frame(f.must("frame")), radius=f.must("radius").real())
    "torus" =>
      Torus(
        frame=read_frame(f.must("frame")),
        major_radius=f.must("major_radius").real(),
        minor_radius=f.must("minor_radius").real(),
        tube_start=match f.0.get("tube_start") {
          Some(x) => x.real()
          None => 0.0
        },
      )
    "ball_patch" =>
      BallPatch(center=f.must("center").vec3(), radius=f.must("radius").real())
    "spline" =>
      Spline(
        u_knots=f.must("u_knots").reals(),
        v_knots=f.must("v_knots").reals(),
        points=f.must("points").list(row => row.list(Value::vec3)),
      )
    "rational_spline" =>
      RationalSpline(
        u_knots=f.must("u_knots").reals(),
        v_knots=f.must("v_knots").reals(),
        homogeneous=f.must("homogeneous").list(row => row.list(Value::hpoint)),
      )
    "placed_revolution" =>
      PlacedRevolution(
        profile=Curve::read(f.must("profile")),
        origin=f.must("origin").vec3(),
        axis=f.must("axis").vec3(),
        matrix=f.must("matrix").fixed(4).map(Value::hpoint),
        forward=f.must("forward").flag(),
      )
    "blend" =>
      Blend(
        definition=BlendDefinition::read(f.must("definition")).value().json(),
      )
    // `tagged` lets no other kind through.
    _ =>
      Sweep(
        definition=SweepDefinition::read(f.must("definition")).value().json(),
      )
  }
}

///|
/// The pcurve as serde makes a value of it.
fn Curve2::value(self : Curve2) -> Value {
  match self {
    Spline(knots~, points~) =>
      tagged("spline", { "knots": reals(knots), "points": list(points, vec2) })
    RationalSpline(knots~, homogeneous~) =>
      tagged("rational_spline", {
        "knots": reals(knots),
        "homogeneous": list(homogeneous, vec3),
      })
  }
}

///|
fn Curve2::read(value : Value) -> Curve2 raise DecodeError {
  let (kind, f) = value.tagged("Curve2", [
    ("spline", ["knots", "points"]),
    ("rational_spline", ["knots", "homogeneous"]),
  ])
  let knots = f.must("knots").reals()
  if kind == "spline" {
    Spline(knots~, points=f.must("points").list(Value::vec2))
  } else {
    RationalSpline(knots~, homogeneous=f.must("homogeneous").list(Value::vec3))
  }
}

///|
fn Region::value(self : Region) -> Value {
  Object({ "shells": list(self.shells, index), "void": Bool(self.void_) })
}

///|
fn Region::read(value : Value) -> Region raise DecodeError {
  let f = value.fields("struct Region", ["shells", "void"])
  { shells: f.must("shells").list(Value::index), void_: f.must("void").flag(), }
}

///|
fn Shell::value(self : Shell) -> Value {
  match self {
    Faces(faces~, wires~) =>
      tagged("faces", {
        "faces": list(faces, f => {
          Object({ "face": index(f.face), "forward": Bool(f.forward) })
        }),
        "wires": list(wires, index),
      })
    Wire(edges~) => tagged("wire", { "edges": list(edges, index) })
    Vertex(vertex~) => tagged("vertex", { "vertex": index(vertex) })
  }
}

///|
fn Shell::read(value : Value) -> Shell raise DecodeError {
  let (kind, f) = value.tagged("Shell", [
    ("faces", ["faces", "wires"]),
    ("wire", ["edges"]),
    ("vertex", ["vertex"]),
  ])
  match kind {
    "faces" =>
      Faces(
        faces=f
          .must("faces")
          .list(value => {
            let f = value.fields("struct OrientedFace", ["face", "forward"])
            { face: f.must("face").index(), forward: f.must("forward").flag(), }
          }),
        wires=f.must("wires").list(Value::index),
      )
    "wire" => Wire(edges=f.must("edges").list(Value::index))
    _ => Vertex(vertex=f.must("vertex").index())
  }
}

///|
fn Loop::value(self : Loop) -> Value {
  match self {
    Edges(edges~) =>
      tagged("edges", {
        "edges": list(edges, e => {
          Object({
            "edge": index(e.edge),
            "forward": Bool(e.forward),
            "pcurve": e.pcurve.value(),
          })
        }),
      })
    Vertex(vertex~) => tagged("vertex", { "vertex": index(vertex) })
  }
}

///|
fn Loop::read(value : Value) -> Loop raise DecodeError {
  let (kind, f) = value.tagged("Loop", [
    ("edges", ["edges"]),
    ("vertex", ["vertex"]),
  ])
  if kind == "edges" {
    Edges(
      edges=f
        .must("edges")
        .list(value => {
          let f = value.fields("struct OrientedEdge", [
            "edge", "forward", "pcurve",
          ])
          {
            edge: f.must("edge").index(),
            forward: f.must("forward").flag(),
            pcurve: Curve2::read(f.must("pcurve")),
          }
        }),
    )
  } else {
    Vertex(vertex=f.must("vertex").index())
  }
}

///|
fn Face::value(self : Face) -> Value {
  let fields : Map[String, Value] = { "surface": self.surface.value() }
  if self.nurbs is Some(form) {
    fields["nurbs"] = form.value()
  }
  let (u, v) = self.domain
  fields["domain"] = Array([real_pair(u), real_pair(v)])
  fields["loops"] = list(self.loops, l => l.value())
  Object(fields)
}

///|
fn Face::read(value : Value) -> Face raise DecodeError {
  let f = value.fields("struct Face", ["surface", "nurbs", "domain", "loops"])
  {
    surface: Surface::read(f.must("surface")),
    nurbs: f.maybe("nurbs", Surface::read),
    domain: f.must("domain").pair(r => r.pair(Value::real)),
    loops: f.must("loops").list(Loop::read),
  }
}

///|
fn Edge::value(self : Edge) -> Value {
  let fields : Map[String, Value] = { "curve": self.curve.value() }
  if self.nurbs is Some(form) {
    fields["nurbs"] = form.value()
  }
  fields["interval"] = real_pair(self.interval)
  fields["vertices"] = Array([index(self.vertices.0), index(self.vertices.1)])
  fields["tolerance"] = real(self.tolerance)
  fields["uses"] = list(self.uses, u => {
    Object({
      "face": index(u.face),
      "loop": index(u.loop_),
      "position": index(u.position),
      "upper": Bool(u.upper),
    })
  })
  Object(fields)
}

///|
fn Edge::read(value : Value) -> Edge raise DecodeError {
  let f = value.fields("struct Edge", [
    "curve", "nurbs", "interval", "vertices", "tolerance", "uses",
  ])
  {
    curve: Curve::read(f.must("curve")),
    nurbs: f.maybe("nurbs", Curve::read),
    interval: f.must("interval").pair(Value::real),
    vertices: f.must("vertices").pair(Value::index),
    tolerance: f.must("tolerance").real(),
    uses: f
    .must("uses")
    .list(value => {
      let f = value.fields("struct EdgeUseRef", [
        "face", "loop", "position", "upper",
      ])
      {
        face: f.must("face").index(),
        loop_: f.must("loop").index(),
        position: f.must("position").index(),
        upper: f.must("upper").flag(),
      }
    }),
  }
}

///|
/// The record as serde makes a value of it.
fn Brep::value(self : Brep) -> Value {
  Object({
    "version": UInt(self.version.to_uint64()),
    "tolerance": real(self.tolerance),
    "regions": list(self.regions, r => r.value()),
    "shells": list(self.shells, s => s.value()),
    "faces": list(self.faces, f => f.value()),
    "edges": list(self.edges, e => e.value()),
    "vertices": list(self.vertices, v => {
      Object({ "point": vec3(v.point), "tolerance": real(v.tolerance) })
    }),
  })
}

///|
fn Brep::read(value : Value) -> Brep raise DecodeError {
  let f = value.fields("struct Brep", [
    "version", "tolerance", "regions", "shells", "faces", "edges", "vertices",
  ])
  {
    version: f.must("version").u32(),
    tolerance: f.must("tolerance").real(),
    regions: f.must("regions").list(Region::read),
    shells: f.must("shells").list(Shell::read),
    faces: f.must("faces").list(Face::read),
    edges: f.must("edges").list(Edge::read),
    vertices: f
    .must("vertices")
    .list(value => {
      let f = value.fields("struct Vertex", ["point", "tolerance"])
      { point: f.must("point").vec3(), tolerance: f.must("tolerance").real(), }
    }),
  }
}

///|
/// A value for `Json` that came from elsewhere: a number too large for a double is refused,
/// as `serde_json` refuses its text.
fn finite_value(json : Json) -> Value raise DecodeError {
  fn check(value : Value) -> Unit raise DecodeError {
    match value {
      Float(x) =>
        if !@values.is_finite(x) {
          raise DecodeError("number out of range")
        }
      Array(items) =>
        for x in items {
          check(x)
        }
      Object(fields) =>
        for _, x in fields {
          check(x)
        }
      _ => ()
    }
  }

  let value = Value::of_json(json)
  check(value)
  value
}

///|
/// The body a JSON text holds, read as `serde_json::from_str` reads it. Not validated: see
/// `Brep::validate`.
pub fn Brep::parse(text : StringView) -> Brep raise DecodeError {
  Brep::from_json(parse_json(text))
}

///|
/// As `serde_json`: nested at most 127 deep, no key twice.
fn parse_json(text : StringView) -> Json raise DecodeError {
  let text = text.to_owned()
  if @jsontext.depth(text) > 127 {
    raise DecodeError("recursion limit exceeded")
  }
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true) catch {
    e => raise DecodeError(e.to_string())
  }
}

///|
/// The body `json` holds. To tell `1.0`, which is no index, from `1`, parse the text with
/// `preserve_number_repr=true`.
pub fn Brep::from_json(json : Json) -> Brep raise DecodeError {
  Brep::read(finite_value(json))
}

///|
pub fn Curve::from_json(json : Json) -> Curve raise DecodeError {
  Curve::read(finite_value(json))
}

///|
pub fn Surface::from_json(json : Json) -> Surface raise DecodeError {
  Surface::read(finite_value(json))
}

///|
pub fn Curve2::from_json(json : Json) -> Curve2 raise DecodeError {
  Curve2::read(finite_value(json))
}

///|
/// The body as `serde_json` writes it: `stringify` gives the same text.
pub impl ToJson for Brep with fn to_json(self) {
  self.value().json()
}

///|
pub impl ToJson for Curve with fn to_json(self) {
  self.value().json()
}

///|
pub impl ToJson for Surface with fn to_json(self) {
  self.value().json()
}

///|
pub impl ToJson for Curve2 with fn to_json(self) {
  self.value().json()
}

///|
pub extend Brep with ToJson::{to_json}

///|
pub extend Curve with ToJson::{to_json}

///|
pub extend Surface with ToJson::{to_json}

///|
pub extend Curve2 with ToJson::{to_json}
