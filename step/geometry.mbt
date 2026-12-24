// Ported from solidcore/crates/solidcore-step/src/geom.rs: STEP geometry (ISO 10303-42) as
// plain data, in millimetres and radians and in STEP's own parameters.

///|
/// AXIS2_PLACEMENT_3D: an origin and two orthogonal unit directions.
priv struct Placement {
  origin : Vec3
  /// Local z.
  axis : Vec3
  /// Local x.
  x : Vec3
}

///|
/// Local y.
fn Placement::y(self : Placement) -> Vec3 {
  self.axis.cross(self.x)
}

///|
/// A B-spline curve, every knot repeated by its multiplicity.
priv struct SplineCurve {
  knots : Array[Double]
  points : Array[Vec3]
  /// One positive weight a point, for a rational curve.
  weights : Array[Double]?
}

///|
/// A B-spline surface; `points[i][j]` runs along u with `i`, along v with `j`.
priv struct SplineSurface {
  u_knots : Array[Double]
  v_knots : Array[Double]
  points : Array[Array[Vec3]]
  weights : Array[Array[Double]]?
}

///|
/// A STEP curve.
priv enum StepCurve {
  /// `origin + t·magnitude·direction`.
  Line(origin~ : Vec3, direction~ : Vec3, magnitude~ : Double)
  /// Parameter: the angle from the placement's x.
  Circle(at~ : Placement, radius~ : Double)
  Ellipse(at~ : Placement, major~ : Double, minor~ : Double)
  /// `origin + a·cosh t·x + b·sinh t·y`.
  Hyperbola(at~ : Placement, major~ : Double, minor~ : Double)
  /// `origin + f·t²·x + 2f·t·y`.
  Parabola(at~ : Placement, focal~ : Double)
  Spline(SplineCurve)
  /// Segment `i` is the parameters `[i, i + 1]`.
  Polyline(Array[Vec3])
}

///|
/// A STEP surface.
priv enum StepSurface {
  /// `origin + u·x + v·y`.
  Plane(at~ : Placement)
  /// `origin + r·(cos u·x + sin u·y) + v·z`.
  Cylinder(at~ : Placement, radius~ : Double)
  /// `origin + (r + v·tan a)·(cos u·x + sin u·y) + v·z`.
  Cone(at~ : Placement, radius~ : Double, angle~ : Double)
  /// `origin + r·cos v·(cos u·x + sin u·y) + r·sin v·z`.
  Sphere(at~ : Placement, radius~ : Double)
  /// `origin + (R + r·cos v)·(cos u·x + sin u·y) + r·sin v·z`.
  Torus(at~ : Placement, major~ : Double, minor~ : Double)
  Spline(SplineSurface)
  /// The profile at `v` turned by the angle `u` about the axis.
  Revolution(profile~ : StepCurve, origin~ : Vec3, axis~ : Vec3)
  /// `profile(u) + v·direction`.
  Extrusion(profile~ : StepCurve, direction~ : Vec3)
}
