// The record's structural checks: solidcore/crates/cad-values/src/brep.rs.
//
// Validation checks structure and resource budgets only: counts, indices, finite numbers,
// knot vectors, parameter ranges, topology and canonical order. It computes no geometry.

///|
/// The first version that carries an offset definition.
const OFFSET_VERSION : UInt32 = 5

///|
/// The most items (records, points, knots, uses) `Brep::validate` takes in a record that
/// comes from outside the kernel. A record the kernel built (`Brep::validate_built`) has no
/// such cap.
pub const MAX_ITEMS : Int32 = 4_000_000

///|
/// Bytes of a file's text one item is charged when the file raises that floor.
pub const ITEM_BYTES : UInt64 = 16

///|
/// The most items `item_limit` allows, whatever the size of the file.
pub const ITEM_LIMIT_CEILING : Int32 = 16_000_000

///|
/// The most shells, and twice that plus one the regions, a record from outside the kernel
/// may have.
pub const MAX_SHELLS : Int32 = 1024

///|
/// Maximum number of nested geometry edges, with the root at depth zero.
pub const MAX_DEPTH : Int32 = 16

///|
/// The highest spline degree a record may carry.
pub const MAX_SPLINE_DEGREE : Int32 = 16

///|
/// Most control points one spline direction may carry.
pub const MAX_SPLINE_CONTROLS : Int32 = 131_072

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
/// The tolerance a face's stand-in surface is fitted to: half the least tolerance the record
/// can state for the face, its own when positive and finite, and half the body's; then half
/// of that.
pub fn approximation_tolerance(
  face_tolerance : Double,
  body_tolerance : Double,
) -> Double {
  let body = body_tolerance / 2.0
  let least = if @values.is_finite(face_tolerance) && face_tolerance > 0.0 {
    // Rust's `min`: the number when the other is NaN.
    if face_tolerance < body || body.is_nan() {
      face_tolerance
    } else {
      body
    }
  } else {
    body
  }
  least / 2.0
}

///|
/// The item cap for a file of `file_bytes`: `file_bytes / ITEM_BYTES`, but never under
/// `MAX_ITEMS` and never over `ITEM_LIMIT_CEILING`.
pub fn item_limit(file_bytes : UInt64) -> Int32 {
  let cap = file_bytes / ITEM_BYTES
  if cap >= ITEM_LIMIT_CEILING.to_uint64() {
    ITEM_LIMIT_CEILING
  } else if cap <= MAX_ITEMS.to_uint64() {
    MAX_ITEMS
  } else {
    cap.to_int()
  }
}

///|
/// Why a record is refused. It shows as `portable B-rep: ` and the message.
#derive(Eq, @debug.Debug)
pub(all) suberror Invalid {
  Invalid(String)
}

///|
pub impl Show for Invalid with fn output(self, logger) {
  let Invalid(message) = self
  logger.write_string("portable B-rep: ")
  logger.write_string(message)
}

///|
pub extend Invalid with Show::{to_string}

///|
fn require(condition : Bool, message : String) -> Unit raise Invalid {
  if !condition {
    raise Invalid(message)
  }
}

///|
/// The items counted so far and the most allowed, shared by the checks of one input.
struct Budget {
  mut used : Int64
  limit : Int64
  /// Whether the counts of a record's own structure are capped too: its shells and regions.
  caps : Bool
  /// The running total that first passed `limit`.
  mut overflowed : Int64?
}

///|
/// The budget of a record from outside the kernel: `MAX_ITEMS`.
pub fn Budget::input() -> Budget {
  Budget::capped(MAX_ITEMS)
}

///|
fn Budget::capped(limit : Int32) -> Budget {
  { used: 0, limit: limit.to_int64(), caps: true, overflowed: None, }
}

///|
/// The budget of a record the kernel built in memory: no item budget, and no cap on the
/// counts of its own structure.
fn Budget::built() -> Budget {
  { used: 0, limit: 9223372036854775807L, caps: false, overflowed: None, }
}

///|
/// The items counted so far.
pub fn Budget::used(self : Budget) -> Int64 {
  self.used
}

///|
/// Every count is a list's length or a sum of a few, so the total can't overflow.
fn Budget::add(self : Budget, n : Int64) -> Unit raise Invalid {
  self.used += n
  if self.used > self.limit {
    self.overflowed = Some(self.used)
    raise Invalid("item budget")
  }
}

///|
fn Budget::count(self : Budget, n : Int32) -> Unit raise Invalid {
  self.add(n.to_int64())
}

///|
/// Finite and at most 1e12 in size (a NaN is neither).
fn sized(x : Double) -> Bool {
  x.abs() <= 1.0e12
}

///|
fn numbers(values : ArrayView[Double]) -> Unit raise Invalid {
  require(values.all(sized), "non-finite or excessive coordinate")
}

///|
fn points(
  values : ArrayView[@values.Vec3],
  budget : Budget,
) -> Unit raise Invalid {
  budget.count(values.length())
  require(
    values.all(p => sized(p.x) && sized(p.y) && sized(p.z)),
    "non-finite or excessive coordinate",
  )
}

///|
fn hpoints(
  values : ArrayView[@geom.HPoint],
  budget : Budget,
) -> Unit raise Invalid {
  budget.count(values.length())
  require(
    values.all(p => sized(p.x) && sized(p.y) && sized(p.z) && sized(p.w)),
    "non-finite or excessive coordinate",
  )
}

///|
fn knots(
  values : ArrayView[Double],
  count : Int32,
  budget : Budget,
) -> Unit raise Invalid {
  budget.count(values.length())
  numbers(values)
  let degree = values.length() - 1 - count
  require(degree >= 0, "spline degree")
  require(
    count >= 2 &&
    count <= MAX_SPLINE_CONTROLS &&
    degree >= 1 &&
    degree <= MAX_SPLINE_DEGREE &&
    degree < count,
    "spline degree or size",
  )
  for i in 1..<values.length() {
    require(values[i - 1] <= values[i], "unordered knots")
  }
  require(values[degree] < values[count], "empty spline domain")
  // No knot may have multiplicity greater than degree + 1.
  let mut run = 1
  for i in 1..<values.length() {
    run = if values[i - 1] == values[i] { run + 1 } else { 1 }
    require(run <= degree + 1, "knot multiplicity")
  }
}

///|
fn weights(values : ArrayView[@geom.HPoint]) -> Unit raise Invalid {
  require(values.all(p => p.w >= 1.0e-12), "non-positive rational weight")
}

///|
/// How many columns a net's first row has.
fn[T] columns(rows : Array[Array[T]]) -> Int32 {
  match rows {
    [first, ..] => first.length()
    [] => 0
  }
}

///|
fn[T] grid(
  u : Array[Double],
  v : Array[Double],
  rows : Array[Array[T]],
  budget : Budget,
  row_points : (ArrayView[T], Budget) -> Unit raise Invalid,
) -> Unit raise Invalid {
  let columns = columns(rows)
  knots(u, rows.length(), budget)
  knots(v, columns, budget)
  for row in rows {
    require(row.length() == columns, "ragged surface")
    row_points(row, budget)
  }
}

///|
/// A frame's numbers. That its axes are orthonormal is the kernel's check.
fn frame(f : Frame, budget : Budget) -> Unit raise Invalid {
  points([f.origin, f.x_axis, f.y_axis], budget)
}

///|
fn radius(r : Double) -> Unit raise Invalid {
  require(r >= 1.0e-12 && r <= 1.0e12, "radius")
}

///|
/// A tolerance in mm.
fn tolerance(t : Double) -> Unit raise Invalid {
  require(t > 0.0 && t <= 1.0e3, "tolerance")
}

///|
/// A parameter's natural range: periodic with period 2π, or between two bounds (infinite for
/// an unbounded direction).
#derive(Eq, @debug.Debug)
pub(all) enum Natural {
  Periodic
  Range(Double, Double)
}

///|
/// The natural range of an unbounded direction.
pub let unbounded : Natural = Range(-1.0 / 0.0, 1.0 / 0.0)

///|
/// The active interval of a spline's knots (already validated):
/// `[knots[degree], knots[count]]` for `count` control points.
pub fn knot_domain(k : ArrayView[Double], count : Int32) -> Natural {
  let degree = k.length() - 1 - count
  match (k.get(if degree < 0 { 0 } else { degree }), k.get(count)) {
    (Some(a), Some(b)) => Range(a, b)
    _ => Range(0.0, 0.0)
  }
}

///|
/// The range of `t`. Call on a validated record.
pub fn Curve::natural(self : Curve) -> Natural {
  match self {
    Line(..) => unbounded
    Circle(..) | Ellipse(..) => Periodic
    Polyline(points~) =>
      Range(
        0.0,
        if points.is_empty() {
          0.0
        } else {
          (points.length() - 1).to_double()
        },
      )
    Spline(knots~, points~) => knot_domain(knots, points.length())
    RationalSpline(knots~, homogeneous~) =>
      knot_domain(knots, homogeneous.length())
    SurfaceIntersection(leader~, ..) => leader.natural()
  }
}

///|
/// The natural ranges of the (u, v) a face's domain and pcurves are on, a plane's or a
/// spline's. Other surfaces are labels whose (u, v) are their NURBS form's.
fn parameter_natural(s : Surface) -> (Natural, Natural) raise Invalid {
  match s {
    Plane(..) | PlaneThrough(..) => (unbounded, unbounded)
    Spline(u_knots~, v_knots~, points~) =>
      (
        knot_domain(u_knots, points.length()),
        knot_domain(v_knots, columns(points)),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (
        knot_domain(u_knots, homogeneous.length()),
        knot_domain(v_knots, columns(homogeneous)),
      )
    _ => raise Invalid("a face's parameters on a surface without its own")
  }
}

///|
/// The structure of one curve record from outside the kernel, as `Brep::validate` checks an
/// edge's, counted against `budget`.
pub fn check_curve(c : Curve, budget : Budget) -> Unit raise Invalid {
  curve(c, 0, budget)
}

///|
/// The structure of one surface record from outside the kernel, as `Brep::validate` checks a
/// face's, counted against `budget`.
pub fn check_surface(s : Surface, budget : Budget) -> Unit raise Invalid {
  surface(s, 0, budget)
}

///|
/// `(min, max)` is a parameter interval inside `natural`: finite, min < max, and at most one
/// turn long where periodic.
pub fn check_interval(
  r : (Double, Double),
  natural : Natural,
) -> Unit raise Invalid {
  let (lo, hi) = r
  numbers([lo, hi])
  require(lo < hi, "empty parameter interval")
  match natural {
    Periodic => {
      let slack = 1.0e-12 *
        (1.0 + (if lo.abs() > hi.abs() { lo } else { hi }).abs())
      require(
        hi - lo <= @values.TAU + slack,
        "parameter interval exceeds one turn",
      )
    }
    Range(a, b) =>
      require(
        a <= lo && hi <= b,
        "parameter interval outside the natural domain",
      )
  }
}

///|
fn curve(c : Curve, depth : Int32, budget : Budget) -> Unit raise Invalid {
  require(depth <= MAX_DEPTH, "geometry depth")
  budget.count(1)
  match c {
    Line(start~, end~) => {
      points([start, end], budget)
      require(start != end, "collapsed line")
    }
    Circle(frame=f, radius=r) => {
      frame(f, budget)
      radius(r)
    }
    Ellipse(frame=f, radii~) => {
      frame(f, budget)
      radius(radii.0)
      radius(radii.1)
    }
    Polyline(points=p) => {
      require(p.length() >= 2, "empty polyline")
      points(p, budget)
      for i in 1..<p.length() {
        require(p[i - 1] != p[i], "collapsed polyline segment")
      }
    }
    Spline(knots=k, points=p) => {
      knots(k, p.length(), budget)
      points(p, budget)
    }
    RationalSpline(knots=k, homogeneous=p) => {
      knots(k, p.length(), budget)
      hpoints(p, budget)
      weights(p)
    }
    SurfaceIntersection(surfaces~, leader~, tolerance~) => {
      require(tolerance >= 0.0 && tolerance <= 1.0e3, "intersection tolerance")
      surface(surfaces.0, depth + 1, budget)
      surface(surfaces.1, depth + 1, budget)
      // The leader is only a starting guess for the trace: its knots are the producer's, and
      // a traced polyline may repeat a point.
      require(depth < MAX_DEPTH, "geometry depth")
      budget.count(1)
      match leader {
        Polyline(points=p) => {
          require(p.length() >= 2, "empty intersection leader")
          points(p, budget)
        }
        Spline(knots=k, points=p) => {
          knots(k, p.length(), budget)
          points(p, budget)
        }
        _ => raise Invalid("intersection leader")
      }
    }
  }
}

///|
/// A face's own surface: as `surface`, except that a cone or torus label, which comes with
/// its NURBS form, may be degenerate: a cone of half angle under 1e-12 and a torus whose
/// tube reaches its axis.
fn face_label(s : Surface, budget : Budget) -> Unit raise Invalid {
  match s {
    Cone(frame=f, radius_at_origin~, half_angle~) => {
      budget.count(1)
      frame(f, budget)
      numbers([radius_at_origin, half_angle])
      require(
        radius_at_origin >= 0.0 && half_angle.abs() < FRAC_PI_2,
        "cone dimensions",
      )
    }
    Torus(frame=f, major_radius~, minor_radius~, tube_start~) => {
      budget.count(1)
      frame(f, budget)
      radius(major_radius)
      radius(minor_radius)
      require(tube_start.abs() <= @values.TAU, "torus tube start")
    }
    _ => surface(s, 0, budget)
  }
}

///|
fn surface(s : Surface, depth : Int32, budget : Budget) -> Unit raise Invalid {
  require(depth <= MAX_DEPTH, "geometry depth")
  budget.count(1)
  match s {
    Plane(origin~, u_axis~, v_axis~) => points([origin, u_axis, v_axis], budget)
    PlaneThrough(origin~, u_point~, v_point~) =>
      points([origin, u_point, v_point], budget)
    Cylinder(frame=f, radius=r) | Sphere(frame=f, radius=r) => {
      frame(f, budget)
      radius(r)
    }
    Cone(frame=f, radius_at_origin~, half_angle~) => {
      frame(f, budget)
      numbers([radius_at_origin, half_angle])
      require(
        radius_at_origin >= 0.0 &&
        half_angle.abs() >= 1.0e-12 &&
        half_angle.abs() < FRAC_PI_2,
        "cone dimensions",
      )
    }
    Torus(frame=f, major_radius~, minor_radius~, tube_start~) => {
      frame(f, budget)
      radius(major_radius)
      radius(minor_radius)
      require(tube_start.abs() <= @values.TAU, "torus tube start")
      require(major_radius > minor_radius, "ring torus radii")
    }
    BallPatch(center~, radius=r) => {
      points([center], budget)
      radius(r)
    }
    Spline(u_knots~, v_knots~, points=p) =>
      grid(u_knots, v_knots, p, budget, points)
    RationalSpline(u_knots~, v_knots~, homogeneous=p) => {
      grid(u_knots, v_knots, p, budget, hpoints)
      for row in p {
        weights(row)
      }
    }
    PlacedRevolution(profile~, origin~, axis~, matrix~, ..) => {
      points([origin, axis], budget)
      // Four columns in the original's type.
      require(matrix.length() == 4, "a placement's matrix has four columns")
      hpoints(matrix, budget)
      curve(profile, depth + 1, budget)
    }
    Blend(definition~) => {
      let definition = BlendDefinition::of_json(definition) catch {
        DecodeError(why) => raise Invalid(why)
      }
      definition.check()
      budget.add(definition.items())
    }
    Sweep(definition~) => {
      let definition = SweepDefinition::of_json(definition) catch {
        DecodeError(why) => raise Invalid(why)
      }
      definition.check(budget)
    }
  }
}

///|
/// Whether a surface's (u, v) are its NURBS form's: it is a label, and needs its form.
fn Surface::is_label(self : Surface) -> Bool {
  match self {
    Cylinder(..)
    | Cone(..)
    | Sphere(..)
    | BallPatch(..)
    | Torus(..)
    | PlacedRevolution(..)
    | Blend(..)
    | Sweep(..) => true
    Plane(..) | PlaneThrough(..) | Spline(..) | RationalSpline(..) => false
  }
}

///|
/// Validate portable structure without evaluating geometry: resource budgets, geometry
/// records, parameter ranges, references, loops, regions, every edge's list of uses and the
/// canonical order. That frames are orthonormal and planes not degenerate, watertightness,
/// that edges lie on their surfaces and that pcurves lift onto their edges are the kernel's
/// checks.
///
/// For a record from outside the kernel: it is refused past `MAX_ITEMS` items.
pub fn Brep::validate(self : Brep) -> Unit raise Invalid {
  self.validate_within(Budget::input())
}

///|
/// `validate` for a record read from a file of `file_bytes`: the same walk, with the item
/// cap from `item_limit`. A record past it is checked without a cap before the error says it
/// is valid but too large, and names the count that first passed the cap and the cap.
pub fn Brep::validate_file(
  self : Brep,
  file_bytes : UInt64,
) -> Unit raise Invalid {
  let budget = Budget::capped(item_limit(file_bytes))
  self.validate_within(budget) catch {
    Invalid("item budget") => {
      self.validate_built()
      let counted = budget.overflowed.unwrap_or(9223372036854775807L)
      raise Invalid(
        "the file is valid but too large: \{counted} items, cap \{budget.limit}",
      )
    }
    e => raise e
  }
}

///|
/// `validate` for a record the kernel built in memory: every check but the caps that bound a
/// record from outside the kernel, which are the item budget and the counts of shells and
/// regions.
pub fn Brep::validate_built(self : Brep) -> Unit raise Invalid {
  self.validate_within(Budget::built())
}

///|
fn Brep::validate_within(self : Brep, budget : Budget) -> Unit raise Invalid {
  require(
    self.version >= OLDEST_VERSION && self.version <= VERSION,
    "unsupported version",
  )
  tolerance(self.tolerance)
  require(!self.shells.is_empty(), "shell count")
  require(!self.regions.is_empty(), "region count")
  // The caps on shells and regions belong to the item budget: they bound a record before
  // anything walks it.
  if budget.caps {
    require(self.shells.length() <= MAX_SHELLS, "shell count")
    require(self.regions.length() <= 2 * MAX_SHELLS + 1, "region count")
  }
  budget.add(
    self.regions.length().to_int64() +
    self.faces.length().to_int64() +
    self.edges.length().to_int64(),
  )
  for v in self.vertices {
    points([v.point], budget)
    tolerance(v.tolerance)
  }
  for e in self.edges {
    self.check_edge(e, budget)
  }
  for f in self.faces {
    self.check_face(f, budget)
  }
  check_topology(self)
}

///|
fn Brep::check_edge(
  self : Brep,
  e : Edge,
  budget : Budget,
) -> Unit raise Invalid {
  curve(e.curve, 0, budget)
  if e.nurbs is Some(n) {
    curve(n, 0, budget)
    require(n is (Spline(..) | RationalSpline(..)), "NURBS form is not a NURBS")
    require(
      e.curve is (Line(..) | Circle(..) | Ellipse(..)),
      "NURBS form on a curve that is not a line, circle or ellipse",
    )
  }
  // A circle or ellipse is a label: its geometry is its NURBS form.
  require(
    e.nurbs is Some(_) || !(e.curve is (Circle(..) | Ellipse(..))),
    "a circle or ellipse without its NURBS form",
  )
  check_interval(e.interval, e.parameters().natural())
  require(
    self.vertices.get(e.vertices.0) is Some(_) &&
    self.vertices.get(e.vertices.1) is Some(_),
    "edge vertices",
  )
  tolerance(e.tolerance)
  budget.count(e.uses.length())
}

///|
fn Brep::check_face(
  self : Brep,
  f : Face,
  budget : Budget,
) -> Unit raise Invalid {
  if self.version < OFFSET_VERSION && f.surface is Blend(definition~) {
    require(
      !(definition is { "offset": _, .. }),
      "an offset needs record version 5",
    )
    require(
      !(definition is { "blend_offset": _, .. }),
      "an offset of a blend by its definition needs record version 5",
    )
  }
  if f.nurbs is Some(n) {
    face_label(f.surface, budget)
    surface(n, 0, budget)
    require(n is (Spline(..) | RationalSpline(..)), "NURBS form is not a NURBS")
    require(
      f.surface.is_label(),
      "NURBS form on a surface that is not a cylinder, cone, sphere, ball patch, torus, revolution, blend or sweep",
    )
  } else {
    surface(f.surface, 0, budget)
    require(
      !f.surface.is_label(),
      "a cylinder, cone, sphere, ball patch, torus, revolution, blend or sweep without its NURBS form",
    )
  }
  let (u, v) = parameter_natural(f.parameters())
  check_interval(f.domain.0, u)
  check_interval(f.domain.1, v)
  budget.count(f.loops.length())
  for l in f.loops {
    if l is Edges(edges~) {
      budget.count(edges.length())
      for e in edges {
        check_curve2(e.pcurve, budget)
      }
    }
  }
}
