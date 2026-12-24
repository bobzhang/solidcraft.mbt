// Ported from solidcore/crates/solidcore-step/src/read.rs: STEP's curves and surfaces
// (ISO 10303-42), in millimetres and radians. Every count, number and reference is checked and
// nesting is capped; what the original reads and this doesn't (offsets, replicas) is refused by
// name.

///|
/// The deepest nesting of curves and surfaces.
const MAX_DEPTH : Int32 = 12

///|
/// The most control points of one B-spline.
const MAX_CONTROLS : Int32 = 100_000

///|
/// The largest number in a file's geometry, in its own units.
const MAX_NUMBER : Double = 1.0e9

///|
/// What is left of the work one file may ask for, in points looked at: far more than real files
/// need, so that a hostile one ends.
priv struct Work {
  mut left : Int64
}

///|
const MAX_WORK : Int64 = 3_000_000_000L

///|
fn Work::new() -> Work {
  { left: MAX_WORK, }
}

///|
fn Work::spend(self : Work, n : Int32) -> Unit raise StepError {
  self.left -= n.to_int64()
  if self.left < 0L {
    raise Refused("the file asks for more work than any real one")
  }
}

///|
/// Reads geometry in the units of one context.
priv struct Geo {
  ex : Exchange
  work : Work
  units : Units
  curves : @hashmap.HashMap[Int64, StepCurve]
  surfaces : @hashmap.HashMap[Int64, StepSurface]
}

///|
fn Geo::new(ex : Exchange, units : Units, work : Work) -> Geo {
  {
    ex,
    work,
    units,
    curves: @hashmap.HashMap([]),
    surfaces: @hashmap.HashMap([]),
  }
}

///|
fn Exchange::entity(self : Exchange, id : Int64) -> Entity raise StepError {
  match self.get(id) {
    Some(e) => e
    None => raise Refused("missing entity #\{id}")
  }
}

///|
fn reference(v : Val, what : String) -> Int64 raise StepError {
  match v {
    Ref(id) => id
    _ => raise Refused("\{what}: expected a reference")
  }
}

///|
fn number(v : Val, what : String) -> Double raise StepError {
  match v.number() {
    Some(x) if x.abs() < MAX_NUMBER => x
    Some(_) => raise Refused("\{what}: a number out of range")
    None => raise Refused("\{what}: expected a number")
  }
}

///|
fn positive(x : Double, what : String) -> Double raise StepError {
  if x > 0.0 {
    x
  } else {
    raise Refused("\{what} must be positive")
  }
}

///|
/// `.T.` or `.F.`.
fn truth(v : Val, what : String) -> Bool raise StepError {
  match v {
    Enum("T") => true
    Enum("F") => false
    _ => raise Refused("\{what}: expected a boolean")
  }
}

///|
/// The numbers of a CARTESIAN_POINT or DIRECTION, missing ones 0.
fn Geo::triple(self : Geo, id : Int64, name : String) -> Vec3 raise StepError {
  let e = self.ex.entity(id)
  if e.name() != name {
    raise Refused("#\{id}: expected \{name}, found \{e.name()}")
  }
  guard e.at(1) is List(c) && c.length() >= 1 && c.length() <= 3 else {
    raise Refused("#\{id}: \{name} without its numbers")
  }
  let at = (i : Int32) => {
    if i < c.length() {
      number(c[i], "#\{id}")
    } else {
      0.0
    }
  }
  @values.vec3(at(0), at(1), at(2))
}

///|
fn Geo::point(self : Geo, id : Int64) -> Vec3 raise StepError {
  self.triple(id, "CARTESIAN_POINT").scale(self.units.length)
}

///|
fn Geo::direction(self : Geo, id : Int64) -> Vec3 raise StepError {
  let d = self.triple(id, "DIRECTION")
  match unit_or(d) {
    Some(u) if d.len() > 1.0e-12 => u
    _ => raise Refused("#\{id}: zero direction")
  }
}

///|
/// A VECTOR, in millimetres.
fn Geo::vector(self : Geo, id : Int64) -> (Vec3, Double) raise StepError {
  let e = self.ex.entity(id)
  if e.name() != "VECTOR" {
    raise Refused("#\{id}: expected VECTOR, found \{e.name()}")
  }
  let d = self.direction(reference(e.at(1), "vector direction"))
  let m = number(e.at(2), "vector magnitude") * self.units.length
  if m == 0.0 {
    raise Refused("#\{id}: vector of no length")
  }
  if m > 0.0 {
    (d, m)
  } else {
    (-d, -m)
  }
}

///|
/// A unit direction square to a unit axis.
fn across(axis : Vec3) -> Vec3 {
  let a = if axis.x.abs() < 0.9 { @values.vec3_x } else { @values.vec3_y }
  unit_or(a - axis.scale(a.dot(axis))).unwrap_or(@values.vec3_x)
}

///|
/// AXIS2_PLACEMENT_3D, or a 2D one as the placement in the XY plane it is.
fn Geo::placement(self : Geo, id : Int64) -> Placement raise StepError {
  let e = self.ex.entity(id)
  let flat = match e.name() {
    "AXIS2_PLACEMENT_3D" => false
    "AXIS2_PLACEMENT_2D" => true
    n => raise Refused("#\{id}: unexpected placement \{n}")
  }
  let origin = self.point(reference(e.at(1), "placement location"))
  let axis = if !flat && e.at(2) is Ref(d) {
    self.direction(d)
  } else {
    @values.vec3_z
  }
  let x = if e.at(if flat { 2 } else { 3 }) is Ref(d) {
    let r = self.direction(d)
    let x = r - axis.scale(r.dot(axis))
    if x.len() > 1.0e-9 {
      unit_or(x).unwrap_or(across(axis))
    } else {
      across(axis)
    }
  } else {
    across(axis)
  }
  { origin, axis, x, }
}

///|
/// Every knot repeated by its multiplicity, for `count` control points, and the range of the
/// controls that have any effect: more than `degree + 1` equal knots at an end leave the
/// controls there without one, and some files write them.
fn knots_in(
  mults : Val,
  values : Val,
  count : Int32,
  degree : Int32,
) -> (Array[Double], Int32, Int32) raise StepError {
  guard mults is List(mults) else {
    raise Refused("B-spline without knot multiplicities")
  }
  guard values is List(values) else { raise Refused("B-spline without knots") }
  let most = count + degree + 1
  if values.length() != mults.length() {
    raise Refused("knots must not decrease, one multiplicity each")
  }
  let full : Array[Double] = []
  for i, v in values {
    let k = number(v, "knot")
    guard mults[i].whole() is Some(m) && m >= 1 && full.length() + m <= most else {
      raise Refused("bad knot multiplicity")
    }
    if full.last() is Some(last) && last > k {
      raise Refused("knots must not decrease, one multiplicity each")
    }
    for _ in 0..<m {
      full.push(k)
    }
  }
  if full.length() != most {
    raise Refused("knot multiplicities do not match the control points")
  }
  let mut from = 0
  while from + degree + 1 < most && full[from] == full[from + degree + 1] {
    from += 1
  }
  let mut to = count
  while to - 1 > from && full[to + degree] == full[to - 1] {
    to -= 1
  }
  if to - from <= degree {
    raise Refused("too few active control points")
  }
  let full = full[from:to + degree + 1].to_owned()
  // (inside, a knot more than `degree` times would let the curve jump)
  let (knots, mults) = knots_of(full)
  for i in 1..<(knots.length() - 1) {
    if mults[i] > degree {
      raise Refused("a B-spline that is not continuous")
    }
  }
  (full, from, to)
}

///|
/// The knots of a B-spline that lists none (BEZIER_, UNIFORM_ and QUASI_UNIFORM_).
fn implied_knots(
  e : Entity,
  count : Int32,
  degree : Int32,
) -> Array[Double] raise StepError {
  if count <= degree {
    raise Refused("too few control points")
  }
  if e.has("UNIFORM_CURVE") || e.has("UNIFORM_SURFACE") {
    return Array::makei(count + degree + 1, i => (i - degree).to_double())
  }
  let bezier = e.has("BEZIER_CURVE") || e.has("BEZIER_SURFACE")
  if bezier && (count - 1) % degree != 0 {
    raise Refused("Bezier control point count")
  }
  let inner = if bezier { degree } else { 1 }
  let last = (count - degree - 1 + inner) / inner
  Array::makei(count + degree + 1, i => {
    if i <= degree {
      0.0
    } else if i >= count {
      last.to_double()
    } else {
      ((i - degree - 1) / inner + 1).to_double()
    }
  })
}

///|
fn weights_in(v : Val, count : Int32) -> Array[Double] raise StepError {
  guard v is List(items) && items.length() == count else {
    raise Refused("weights do not match the control points")
  }
  items.map(w => positive(number(w, "weight"), "a weight"))
}

///|
fn degree_in(v : Val) -> Int32 raise StepError {
  match v.whole() {
    Some(d) if d >= 1 && d <= @brep.MAX_SPLINE_DEGREE => d
    _ => raise Refused("bad B-spline degree")
  }
}

///|
/// A B-spline's own parameters and its knots', of a simple or a complex entity.
fn spline_params(
  e : Entity,
  base : String,
  with_knots : String,
  own : Int32,
) -> (Array[Val], Array[Val]?) raise StepError {
  if e.is_complex() {
    match e.record(base) {
      Some(b) => (b, e.record(with_knots))
      None => raise Refused("not supported yet: complex entity \{e.name()}")
    }
  } else {
    let p = e.params()
    let from = if p.length() > 0 { 1 } else { 0 }
    let to = if p.length() < own { p.length() } else { own }
    (
      p[from:to].to_owned(),
      if e.name() == with_knots {
        Some(p[to:].to_owned())
      } else {
        None
      },
    )
  }
}

///|
fn param_of(p : Array[Val], i : Int32) -> Val {
  p.get(i).unwrap_or(Null)
}

///|
/// A B-spline curve; `scale` brings its points to millimetres (1 for one in parameters).
fn Geo::spline_curve(
  self : Geo,
  e : Entity,
  scale : Double,
) -> SplineCurve raise StepError {
  let (base, ends) = spline_params(
    e, "B_SPLINE_CURVE", "B_SPLINE_CURVE_WITH_KNOTS", 6,
  )
  let degree = degree_in(param_of(base, 0))
  guard param_of(base, 1) is List(ids) && ids.length() <= MAX_CONTROLS else {
    raise Refused("B-spline without control points, or with too many")
  }
  let points = ids.map(v => {
    self.triple(reference(v, "control point"), "CARTESIAN_POINT").scale(scale)
  })
  let count = points.length()
  let (knots, from, to) = match ends {
    Some(k) => knots_in(param_of(k, 0), param_of(k, 1), count, degree)
    None => (implied_knots(e, count, degree), 0, count)
  }
  let weights = match e.record("RATIONAL_B_SPLINE_CURVE") {
    Some(r) => Some(weights_in(param_of(r, 0), count)[from:to].to_owned())
    None => None
  }
  { knots, points: points[from:to].to_owned(), weights, }
}

///|
fn Geo::spline_surface(self : Geo, e : Entity) -> SplineSurface raise StepError {
  let (base, ends) = spline_params(
    e, "B_SPLINE_SURFACE", "B_SPLINE_SURFACE_WITH_KNOTS", 8,
  )
  let du = degree_in(param_of(base, 0))
  let dv = degree_in(param_of(base, 1))
  guard param_of(base, 2) is List(rows) && !rows.is_empty() else {
    raise Refused("B-spline surface without control points")
  }
  let points : Array[Array[Vec3]] = []
  let mut total = 0
  for r in rows {
    guard r is List(r) &&
      !r.is_empty() &&
      (points.is_empty() || r.length() == points[0].length()) else {
      raise Refused("ragged B-spline control net")
    }
    total += r.length()
    if total > MAX_CONTROLS {
      raise Refused("B-spline surface with too many control points")
    }
    points.push(r.map(v => self.point(reference(v, "control point"))))
  }
  let (nu, nv) = (points.length(), points[0].length())
  let ((u_knots, u0, u1), (v_knots, v0, v1)) = match ends {
    Some(k) =>
      (
        knots_in(param_of(k, 0), param_of(k, 2), nu, du),
        knots_in(param_of(k, 1), param_of(k, 3), nv, dv),
      )
    None =>
      ((implied_knots(e, nu, du), 0, nu), (implied_knots(e, nv, dv), 0, nv))
  }
  let weights = match e.record("RATIONAL_B_SPLINE_SURFACE") {
    Some([List(w), ..]) => {
      if w.length() != nu {
        raise Refused("weights do not match the control net")
      }
      Some(w[u0:u1].to_owned().map(r => weights_in(r, nv)[v0:v1].to_owned()))
    }
    Some(_) => raise Refused("rational surface without weights")
    None => None
  }
  {
    u_knots,
    v_knots,
    points: points[u0:u1].to_owned().map(r => r[v0:v1].to_owned()),
    weights,
  }
}

///|
/// A curve in space. A curve of a surface is its 3D curve, a trimmed one the curve it is cut
/// from: the vertices bound an edge.
fn Geo::curve(self : Geo, id : Int64) -> StepCurve raise StepError {
  self.curve_at(id, 0)
}

///|
fn Geo::curve_at(
  self : Geo,
  id : Int64,
  depth : Int32,
) -> StepCurve raise StepError {
  if self.curves.get(id) is Some(c) {
    return c
  }
  if depth > MAX_DEPTH {
    raise Refused(
      "curve #\{id}: definitions nested more than \{MAX_DEPTH} deep, or referring to themselves",
    )
  }
  let e = self.ex.entity(id)
  let mm = self.units.length
  let length = (i : Int32, what : String) => {
    positive(number(e.at(i), what) * mm, what)
  }
  let at = () => self.placement(reference(e.at(1), "curve placement"))
  let c : StepCurve = if e.is_complex() {
    Spline(self.spline_curve(e, mm))
  } else {
    match e.name() {
      "LINE" => {
        let origin = self.point(reference(e.at(1), "line point"))
        let (direction, magnitude) = self.vector(
          reference(e.at(2), "line vector"),
        )
        Line(origin~, direction~, magnitude~)
      }
      "CIRCLE" => Circle(at=at(), radius=length(2, "circle radius"))
      "ELLIPSE" =>
        Ellipse(
          at=at(),
          major=length(2, "ellipse axis"),
          minor=length(3, "ellipse axis"),
        )
      "HYPERBOLA" =>
        Hyperbola(
          at=at(),
          major=length(2, "hyperbola axis"),
          minor=length(3, "hyperbola axis"),
        )
      "PARABOLA" => {
        let focal = number(e.at(2), "focal distance") * mm
        if focal == 0.0 {
          raise Refused("parabola focal distance must not be zero")
        }
        Parabola(at=at(), focal~)
      }
      "B_SPLINE_CURVE_WITH_KNOTS"
      | "BEZIER_CURVE"
      | "UNIFORM_CURVE"
      | "QUASI_UNIFORM_CURVE" => Spline(self.spline_curve(e, mm))
      "POLYLINE" => {
        guard e.at(1) is List(ids) &&
          ids.length() >= 2 &&
          ids.length() <= MAX_CONTROLS else {
          raise Refused("polyline point count")
        }
        Polyline(ids.map(v => self.point(reference(v, "polyline point"))))
      }
      "TRIMMED_CURVE"
      | "SURFACE_CURVE"
      | "SEAM_CURVE"
      | "INTERSECTION_CURVE"
      | "BOUNDED_SURFACE_CURVE" =>
        self.curve_at(reference(e.at(1), "basis curve"), depth + 1)
      n => raise NotCovered("not supported yet: curve \{n}")
    }
  }
  self.curves.set(id, c)
  c
}

///|
/// The curves in surfaces' own parameters that a file gives with a 3D curve, each with its
/// surface. Only the B-splines, whose parameter is the 3D curve's where the writer kept to it.
fn Geo::pcurves(self : Geo, id : Int64) -> Array[(Int64, SplineCurve)] {
  let out = []
  let mut id = id
  for _ in 0..<MAX_DEPTH {
    guard self.ex.get(id) is Some(e) && !e.is_complex() else { break }
    match e.name() {
      "TRIMMED_CURVE" =>
        if e.at(1) is Ref(b) {
          id = b
          continue
        }
      "SURFACE_CURVE"
      | "SEAM_CURVE"
      | "INTERSECTION_CURVE"
      | "BOUNDED_SURFACE_CURVE" =>
        if e.at(2) is List(items) {
          for v in items {
            guard v is Ref(p) &&
              self.ex.get(p) is Some(p) &&
              p.name() == "PCURVE" &&
              p.at(1) is Ref(surface) &&
              p.at(2) is Ref(rep) &&
              self.ex.get(rep) is Some(rep) &&
              rep.at(1) is List([Ref(c)]) &&
              self.ex.get(c) is Some(c) &&
              (c.is_complex() || c.name() == "B_SPLINE_CURVE_WITH_KNOTS") else {
              continue
            }
            let c = self.spline_curve(c, 1.0) catch { _ => continue }
            out.push((surface, c))
          }
        }
      _ => ()
    }
    break
  }
  out
}

///|
fn Geo::surface(self : Geo, id : Int64) -> StepSurface raise StepError {
  self.surface_at(id, 0)
}

///|
fn Geo::surface_at(
  self : Geo,
  id : Int64,
  depth : Int32,
) -> StepSurface raise StepError {
  if self.surfaces.get(id) is Some(s) {
    return s
  }
  if depth > MAX_DEPTH {
    raise Refused(
      "surface #\{id}: definitions nested more than \{MAX_DEPTH} deep, or referring to themselves",
    )
  }
  let e = self.ex.entity(id)
  let mm = self.units.length
  let at = () => self.placement(reference(e.at(1), "surface placement"))
  let length = (i : Int32, what : String) => number(e.at(i), what) * mm
  let s : StepSurface = if e.is_complex() {
    Spline(self.spline_surface(e))
  } else {
    match e.name() {
      "PLANE" => Plane(at=at())
      "CYLINDRICAL_SURFACE" => {
        let what = "cylinder radius"
        Cylinder(at=at(), radius=positive(length(2, what), what))
      }
      "CONICAL_SURFACE" => {
        let radius = length(2, "cone radius")
        let angle = number(e.at(3), "semi angle") * self.units.angle
        if radius < 0.0 || angle.abs() >= FRAC_PI_2 - 1.0e-12 {
          raise Refused(
            "cone with a negative radius or a semi angle outside (-90°, 90°)",
          )
        }
        Cone(at=at(), radius~, angle~)
      }
      "SPHERICAL_SURFACE" => {
        let what = "sphere radius"
        Sphere(at=at(), radius=positive(length(2, what), what))
      }
      "TOROIDAL_SURFACE" | "DEGENERATE_TOROIDAL_SURFACE" => {
        let what = "torus minor radius"
        Torus(
          at=at(),
          major=length(2, "torus major radius"),
          minor=positive(length(3, what), what),
        )
      }
      "B_SPLINE_SURFACE_WITH_KNOTS"
      | "BEZIER_SURFACE"
      | "UNIFORM_SURFACE"
      | "QUASI_UNIFORM_SURFACE" => Spline(self.spline_surface(e))
      "SURFACE_OF_REVOLUTION" => {
        let profile = self.curve_at(
          reference(e.at(1), "revolution profile"),
          depth + 1,
        )
        let a = self.ex.entity(reference(e.at(2), "revolution axis"))
        if a.name() != "AXIS1_PLACEMENT" {
          raise Refused("expected AXIS1_PLACEMENT, found \{a.name()}")
        }
        let origin = self.point(reference(a.at(1), "axis location"))
        let axis = if a.at(2) is Ref(d) {
          self.direction(d)
        } else {
          @values.vec3_z
        }
        Revolution(profile~, origin~, axis~)
      }
      "SURFACE_OF_LINEAR_EXTRUSION" => {
        let profile = self.curve_at(
          reference(e.at(1), "extrusion profile"),
          depth + 1,
        )
        let (d, m) = self.vector(reference(e.at(2), "extrusion vector"))
        Extrusion(profile~, direction=d.scale(m))
      }
      "RECTANGULAR_TRIMMED_SURFACE" =>
        self.surface_at(reference(e.at(1), "trimmed surface basis"), depth + 1)
      n => raise NotCovered("not supported yet: surface \{n}")
    }
  }
  self.surfaces.set(id, s)
  s
}
