// Ported from solidcore/crates/solidcore-step/src/write.rs: a DATA section built entity by
// entity. Identical geometric entities are written once and shared; topological ones are
// distinct.

///|
/// A parameter of an entity to write.
priv enum Out {
  Int(Int32)
  Real(Double)
  Text(String)
  Enum(String)
  Ref(Int32)
  List(Array[Out])
  Typed(String, Array[Out])
  /// `$`.
  Null
  /// `*`.
  Derived
}

///|
fn text_of_real(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    return "0."
  }
  let s = @jsontext.number(x)
  guard s.find("e") is Some(at) else {
    // (JSON's numbers have an exponent below 1e-5, the original's below 1e-4)
    if x == 0.0 || x.abs() >= 1.0e-4 {
      return s
    }
    let sign = if x < 0.0 { "-" } else { "" }
    let digits = s[sign.length() + 6:].to_owned()
    return "\{sign}\{digits[:1]}.\{digits[1:]}E-5"
  }
  let mantissa = s[:at].to_owned()
  let power = s[at + 1:].to_owned().replace(old="+", new="")
  let point = if mantissa.contains(".") { "" } else { "." }
  "\{mantissa}\{point}E\{power}"
}

///|
fn hex(code : Int32, digits : Int32) -> String {
  let s = code.to_string(radix=16).to_upper()
  "0".repeat(digits - s.length()) + s
}

///|
/// A string literal: quotes doubled, what is not ASCII as `\X2\` and `\X4\` runs.
fn text_literal(s : String) -> String {
  let o = StringBuilder()
  o.write_char('\'')
  for c in s {
    let code = c.to_int()
    match c {
      '\'' => o.write_string("''")
      '\\' => o.write_string("\\\\")
      '\t' | '\n' | '\r' => o.write_string("\\X2\\\{hex(code, 4)}\\X0\\")
      _ =>
        if code < 0x20 || code == 0x7F {
          ()
        } else if code < 0x80 {
          o.write_char(c)
        } else if code <= 0xFFFF {
          o.write_string("\\X2\\\{hex(code, 4)}\\X0\\")
        } else {
          o.write_string("\\X4\\\{hex(code, 8)}\\X0\\")
        }
    }
  }
  o.write_char('\'')
  o.to_string()
}

///|
/// A DATA section under construction: entities are numbered from 1 in the order they are
/// added.
priv struct Writer {
  /// The lines so far, after what comes before them.
  text : StringBuilder
  mut count : Int32
  /// The shared entities by their text.
  shared : @hashmap.HashMap[String, Int32]
  /// How many numbers that are not finite were written (each as `0.`).
  mut non_finite : Int32
  /// Whether edges between planes go without their curves in the planes' own coordinates.
  brief : Bool
}

///|
fn Writer::after(head : String, brief~ : Bool = false) -> Writer {
  let text = StringBuilder()
  text.write_string(head)
  { text, count: 0, shared: @hashmap.HashMap([]), non_finite: 0, brief, }
}

///|
fn Writer::param(self : Writer, p : Out, o : StringBuilder) -> Unit {
  match p {
    Int(i) => o.write_string(i.to_string())
    Real(x) => {
      if x.is_nan() || x.is_inf() {
        self.non_finite += 1
      }
      o.write_string(text_of_real(x))
    }
    Text(s) => o.write_string(text_literal(s))
    Enum(e) => {
      o.write_char('.')
      o.write_string(e)
      o.write_char('.')
    }
    Ref(r) => {
      o.write_char('#')
      o.write_string(r.to_string())
    }
    List(v) => self.record("", v, o)
    Typed(name, v) => self.record(name, v, o)
    Null => o.write_char('$')
    Derived => o.write_char('*')
  }
}

///|
/// `name(v)`: an entity's record, a typed value, or a list where `name` is empty.
fn Writer::record(
  self : Writer,
  name : String,
  v : Array[Out],
  o : StringBuilder,
) -> Unit {
  o.write_string(name)
  o.write_char('(')
  for i, p in v {
    if i > 0 {
      o.write_char(',')
    }
    self.param(p, o)
  }
  o.write_char(')')
}

///|
fn Writer::line(self : Writer, body : String) -> Int32 {
  self.count += 1
  self.text.write_char('#')
  self.text.write_string(self.count.to_string())
  self.text.write_char('=')
  self.text.write_string(body)
  self.text.write_string(";\n")
  self.count
}

///|
fn Writer::line_shared(self : Writer, body : String) -> Int32 {
  if self.shared.get(body) is Some(id) {
    return id
  }
  let id = self.line(body)
  self.shared.set(body, id)
  id
}

///|
/// An entity, shared with an identical earlier one.
fn Writer::add(self : Writer, name : String, p : Array[Out]) -> Int32 {
  let o = StringBuilder()
  self.record(name, p, o)
  self.line_shared(o.to_string())
}

///|
/// An entity of its own even when an identical one exists: two vertices at one point are
/// two vertices.
fn Writer::add_distinct(self : Writer, name : String, p : Array[Out]) -> Int32 {
  let o = StringBuilder()
  self.record(name, p, o)
  self.line(o.to_string())
}

///|
/// A complex entity, its `records` given in alphabetical order, as Part 21 asks.
fn Writer::add_complex(
  self : Writer,
  records : Array[(String, Array[Out])],
) -> Int32 {
  let o = StringBuilder()
  o.write_char('(')
  for r in records {
    self.record(r.0, r.1, o)
  }
  o.write_char(')')
  self.line_shared(o.to_string())
}

///|
fn reals(v : Array[Double]) -> Out {
  List(v.map(x => Real(x)))
}

///|
fn refs(v : Array[Int32]) -> Out {
  List(v.map(x => Ref(x)))
}

///|
fn boolean(b : Bool) -> Out {
  Enum(if b { "T" } else { "F" })
}

///|
let unnamed : Out = Text("")

// Geometry: lengths in millimetres, angles in radians.

///|
fn Writer::point(self : Writer, p : Vec3) -> Int32 {
  self.add("CARTESIAN_POINT", [unnamed, reals([p.x, p.y, p.z])])
}

///|
fn Writer::point2(self : Writer, p : Vec2) -> Int32 {
  self.add("CARTESIAN_POINT", [unnamed, reals([p.x, p.y])])
}

///|
fn Writer::direction(self : Writer, d : Vec3) -> Int32 {
  self.add("DIRECTION", [unnamed, reals([d.x, d.y, d.z])])
}

///|
fn Writer::vector(self : Writer, d : Vec3, magnitude : Double) -> Int32 {
  let d = self.direction(d)
  self.add("VECTOR", [unnamed, Ref(d), Real(magnitude)])
}

///|
fn Writer::placement(self : Writer, p : Placement) -> Int32 {
  let o = self.point(p.origin)
  let x = self.direction(p.x)
  let z = self.direction(p.axis)
  self.add("AXIS2_PLACEMENT_3D", [unnamed, Ref(o), Ref(z), Ref(x)])
}

///|
/// A 3D curve. `tolerance`: how near its ends are one point.
fn Writer::curve(
  self : Writer,
  c : StepCurve,
  tolerance : Double,
) -> Int32 raise StepError {
  match c {
    Line(origin~, direction~, magnitude~) => {
      let p = self.point(origin)
      let v = self.vector(direction, magnitude)
      self.add("LINE", [unnamed, Ref(p), Ref(v)])
    }
    Circle(at~, radius~) => {
      let p = self.placement(at)
      self.add("CIRCLE", [unnamed, Ref(p), Real(radius)])
    }
    Ellipse(at~, major~, minor~) => {
      let p = self.placement(at)
      self.add("ELLIPSE", [unnamed, Ref(p), Real(major), Real(minor)])
    }
    Hyperbola(at~, major~, minor~) => {
      let p = self.placement(at)
      self.add("HYPERBOLA", [unnamed, Ref(p), Real(major), Real(minor)])
    }
    Parabola(at~, focal~) => {
      let p = self.placement(at)
      self.add("PARABOLA", [unnamed, Ref(p), Real(focal)])
    }
    Polyline(points) => {
      let ids = points.map(p => self.point(p))
      self.add("POLYLINE", [unnamed, refs(ids)])
    }
    Spline(s) =>
      self.spline_curve(
        s.knots,
        s.points.map(p => self.point(p)),
        s.weights,
        curve_closure(s.knots, s.points, s.weights, tolerance),
      )
  }
}

///|
/// Distinct knots and their multiplicities.
fn knots_of(full : Array[Double]) -> (Array[Double], Array[Int32]) {
  let knots = []
  let mults = []
  for k in full {
    let n = knots.length()
    if n > 0 && knots[n - 1] == k {
      mults[n - 1] += 1
    } else {
      knots.push(k)
      mults.push(1)
    }
  }
  (knots, mults)
}

///|
/// The degree of a spline of `count` points along one direction.
fn degree_of(knots : Array[Double], count : Int32) -> Int32 raise StepError {
  let d = knots.length() - count - 1
  guard d >= 1 && count > d else {
    raise Refused("a B-spline whose knots do not fit its points")
  }
  d
}

///|
/// A B-spline curve of the points `ids`, in space or in a surface's parameters.
fn Writer::spline_curve(
  self : Writer,
  full : Array[Double],
  ids : Array[Int32],
  weights : Array[Double]?,
  closed : String,
) -> Int32 raise StepError {
  let degree = degree_of(full, ids.length())
  let (knots, mults) = knots_of(full)
  // (a straight segment never crosses itself; of any other nothing is said)
  let crosses = if degree == 1 && ids.length() == 2 { "F" } else { "U" }
  let common : Array[Out] = [
    Int(degree),
    refs(ids),
    Enum("UNSPECIFIED"),
    Enum(closed),
    Enum(crosses),
  ]
  let ends : Array[Out] = [
    List(mults.map(m => Int(m))),
    reals(knots),
    Enum("UNSPECIFIED"),
  ]
  match weights {
    None => self.add("B_SPLINE_CURVE_WITH_KNOTS", [unnamed, ..common, ..ends])
    Some(w) =>
      self.add_complex([
        ("BOUNDED_CURVE", []),
        ("B_SPLINE_CURVE", common),
        ("B_SPLINE_CURVE_WITH_KNOTS", ends),
        ("CURVE", []),
        ("GEOMETRIC_REPRESENTATION_ITEM", []),
        ("RATIONAL_B_SPLINE_CURVE", [reals(w)]),
        ("REPRESENTATION_ITEM", [unnamed]),
      ])
  }
}

///|
/// A curve in a surface's parameters, on `surface`, an entity written already.
fn Writer::pcurve(
  self : Writer,
  surface : Int32,
  knots : Array[Double],
  points : Array[Vec2],
  weights : Array[Double]?,
) -> Int32 raise StepError {
  let flat = points.map(p => @values.vec3(p.x, p.y, 0.0))
  let closed = curve_closure(knots, flat, weights, pcurve_tolerance(points))
  let c = self.spline_curve(
    knots,
    points.map(p => self.point2(p)),
    weights,
    closed,
  )
  let context = self.add_complex([
    ("GEOMETRIC_REPRESENTATION_CONTEXT", [Int(2)]),
    ("PARAMETRIC_REPRESENTATION_CONTEXT", []),
    ("REPRESENTATION_CONTEXT", [Text("2D SPACE"), unnamed]),
  ])
  let rep = self.add("DEFINITIONAL_REPRESENTATION", [
    unnamed,
    refs([c]),
    Ref(context),
  ])
  self.add("PCURVE", [unnamed, Ref(surface), Ref(rep)])
}

///|
fn Writer::surface(
  self : Writer,
  s : StepSurface,
  tolerance : Double,
) -> Int32 raise StepError {
  match s {
    Plane(at~) => {
      let p = self.placement(at)
      self.add("PLANE", [unnamed, Ref(p)])
    }
    Cylinder(at~, radius~) => {
      let p = self.placement(at)
      self.add("CYLINDRICAL_SURFACE", [unnamed, Ref(p), Real(radius)])
    }
    Cone(at~, radius~, angle~) => {
      let p = self.placement(at)
      self.add("CONICAL_SURFACE", [unnamed, Ref(p), Real(radius), Real(angle)])
    }
    Sphere(at~, radius~) => {
      let p = self.placement(at)
      self.add("SPHERICAL_SURFACE", [unnamed, Ref(p), Real(radius)])
    }
    Torus(at~, major~, minor~) => {
      let p = self.placement(at)
      self.add("TOROIDAL_SURFACE", [unnamed, Ref(p), Real(major), Real(minor)])
    }
    Revolution(profile~, origin~, axis~) => {
      let c = self.curve(profile, tolerance)
      let o = self.point(origin)
      let d = self.direction(axis)
      let a = self.add("AXIS1_PLACEMENT", [unnamed, Ref(o), Ref(d)])
      self.add("SURFACE_OF_REVOLUTION", [unnamed, Ref(c), Ref(a)])
    }
    Extrusion(profile~, direction~) => {
      let c = self.curve(profile, tolerance)
      let l = direction.len()
      guard unit_or(direction) is Some(d) else {
        raise Refused("a degenerate extrusion")
      }
      let v = self.vector(d, l)
      self.add("SURFACE_OF_LINEAR_EXTRUSION", [unnamed, Ref(c), Ref(v)])
    }
    Spline(s) => self.spline_surface(s, tolerance)
  }
}

///|
fn Writer::spline_surface(
  self : Writer,
  s : SplineSurface,
  tolerance : Double,
) -> Int32 raise StepError {
  let columns = match s.points {
    [row, ..] => row.length()
    [] => 0
  }
  let (du, dv) = (
    degree_of(s.u_knots, s.points.length()),
    degree_of(s.v_knots, columns),
  )
  let ids = s.points.map(row => refs(row.map(p => self.point(p))))
  let (closed_u, closed_v) = s.closure(tolerance)
  let common : Array[Out] = [
    Int(du),
    Int(dv),
    List(ids),
    Enum("UNSPECIFIED"),
    Enum(closed_u),
    Enum(closed_v),
    Enum("U"),
  ]
  let (u_knots, u_mults) = knots_of(s.u_knots)
  let (v_knots, v_mults) = knots_of(s.v_knots)
  let ends : Array[Out] = [
    List(u_mults.map(m => Int(m))),
    List(v_mults.map(m => Int(m))),
    reals(u_knots),
    reals(v_knots),
    Enum("UNSPECIFIED"),
  ]
  match s.weights {
    None => self.add("B_SPLINE_SURFACE_WITH_KNOTS", [unnamed, ..common, ..ends])
    Some(w) =>
      self.add_complex([
        ("BOUNDED_SURFACE", []),
        ("B_SPLINE_SURFACE", common),
        ("B_SPLINE_SURFACE_WITH_KNOTS", ends),
        ("GEOMETRIC_REPRESENTATION_ITEM", []),
        ("RATIONAL_B_SPLINE_SURFACE", [List(w.map(reals))]),
        ("REPRESENTATION_ITEM", [unnamed]),
        ("SURFACE", []),
      ])
  }
}
