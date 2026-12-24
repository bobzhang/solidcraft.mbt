// The native B-rep record: solidcore/crates/cad-values/src/brep.rs and brep/curve2.rs.
// Millimetres, radians, right-handed Z-up; docs/native-brep.md gives the semantics.

///|
/// The record's version, written by this package.
pub const VERSION : UInt32 = 5

///|
/// The oldest version this package reads.
pub const OLDEST_VERSION : UInt32 = 4

///|
/// A body. Every list is in canonical order (docs/native-brep.md, "Canonical order"): a
/// face's index here is its face index everywhere, and so for edges and vertices.
#derive(Eq, @debug.Debug)
pub(all) struct Brep {
  version : UInt32
  /// Intersection tolerance, mm.
  tolerance : Double
  /// `regions[0]` is the infinite region, then the bounded regions.
  regions : Array[Region]
  shells : Array[Shell]
  faces : Array[Face]
  edges : Array[Edge]
  vertices : Array[Vertex]
}

///|
/// A connected volume of space. A bounded region's `shells[0]` is its outer shell.
#derive(Eq, @debug.Debug)
pub(all) struct Region {
  shells : Array[Int32]
  /// A bounded region that is empty space, not material. False for the infinite region.
  void_ : Bool
}

///|
/// A connected boundary component. One record stands for both runtime sides of a shell.
#derive(Eq, @debug.Debug)
pub(all) enum Shell {
  Faces(faces~ : Array[OrientedFace], wires~ : Array[Int32])
  Wire(edges~ : Array[Int32])
  Vertex(vertex~ : Int32)
}

///|
/// A face as one shell uses it. `forward`: the face's normal in this shell is the natural
/// normal (dS/du x dS/dv) of the surface its (u, v) are on, `Face::parameters`.
#derive(Eq, @debug.Debug)
pub(all) struct OrientedFace {
  face : Int32
  forward : Bool
}

///|
/// A bounded piece of a surface.
#derive(Eq, @debug.Debug)
pub(all) struct Face {
  /// What the face is.
  surface : Surface
  /// The NURBS form the face is parameterised on, when it differs from `surface`'s own
  /// parameters. When given, `domain` and every pcurve are in this surface's (u, v).
  nurbs : Surface?
  /// `((u0, u1), (v0, v1))`.
  domain : ((Double, Double), (Double, Double))
  /// Seen from the surface's natural normal the outer loop runs counter-clockwise and inner
  /// loops clockwise. The first loop is an edge loop.
  loops : Array[Loop]
}

///|
/// A face boundary.
#derive(Eq, @debug.Debug)
pub(all) enum Loop {
  Edges(edges~ : Array[OrientedEdge])
  Vertex(vertex~ : Int32)
}

///|
/// One occurrence of an edge in a face's loop.
#derive(Eq, @debug.Debug)
pub(all) struct OrientedEdge {
  edge : Int32
  /// The loop runs along the edge from interval min (start vertex) to max (end vertex).
  forward : Bool
  /// The edge in this face's (u, v), on the edge's own interval and running min -> max
  /// whatever `forward` says.
  pcurve : Curve2
}

///|
/// A bounded piece of a curve.
#derive(Eq, @debug.Debug)
pub(all) struct Edge {
  /// What the edge is.
  curve : Curve
  /// The NURBS form the edge is parameterised on, when it differs from `curve`'s own
  /// parameter. When given, `interval` and the pcurves' parameter are this curve's.
  nurbs : Curve?
  /// `(min, max)`, min < max.
  interval : (Double, Double)
  /// `(start, end)`, at interval min and max; equal for a closed edge.
  vertices : (Int32, Int32)
  tolerance : Double
  /// Every oriented edge on this edge, the primary use first, the rest in radial order.
  uses : Array[EdgeUseRef]
}

///|
/// Where one use of an edge sits: `faces[face]`, `loops[loop_]`, `edges[position]`.
#derive(Eq, @debug.Debug)
pub(all) struct EdgeUseRef {
  face : Int32
  loop_ : Int32
  position : Int32
  /// Always `!forward` of the use it names.
  upper : Bool
}

///|
/// A point.
#derive(Eq, @debug.Debug)
pub(all) struct Vertex {
  point : @values.Vec3
  tolerance : Double
}

///|
/// Right-handed orthonormal frame; z = `x_axis` x `y_axis`.
#derive(Eq, @debug.Debug)
pub(all) struct Frame {
  origin : @values.Vec3
  x_axis : @values.Vec3
  y_axis : @values.Vec3
}

///|
/// Unbounded 3D curves, each with its parameter `t`.
#derive(Eq, @debug.Debug)
pub(all) enum Curve {
  /// `start + t * (end - start)`.
  Line(start~ : @values.Vec3, end~ : @values.Vec3)
  /// `origin + radius * (cos t * x + sin t * y)`.
  Circle(frame~ : Frame, radius~ : Double)
  /// `origin + radii.0 cos t * x + radii.1 sin t * y`.
  Ellipse(frame~ : Frame, radii~ : (Double, Double))
  /// Segment i spans t in [i, i + 1].
  Polyline(points~ : Array[@values.Vec3])
  Spline(knots~ : Array[Double], points~ : Array[@values.Vec3])
  RationalSpline(knots~ : Array[Double], homogeneous~ : Array[@geom.HPoint])
  /// The intersection of two surfaces, traced from `leader` to within `tolerance`.
  SurfaceIntersection(
    surfaces~ : (Surface, Surface),
    leader~ : Curve,
    tolerance~ : Double,
  )
}

///|
/// Unbounded surfaces, each with its (u, v). Natural normals are dS/du x dS/dv.
#derive(Eq, @debug.Debug)
pub(all) enum Surface {
  Plane(origin~ : @values.Vec3, u_axis~ : @values.Vec3, v_axis~ : @values.Vec3)
  PlaneThrough(
    origin~ : @values.Vec3,
    u_point~ : @values.Vec3,
    v_point~ : @values.Vec3,
  )
  Cylinder(frame~ : Frame, radius~ : Double)
  Cone(frame~ : Frame, radius_at_origin~ : Double, half_angle~ : Double)
  Sphere(frame~ : Frame, radius~ : Double)
  Torus(
    frame~ : Frame,
    major_radius~ : Double,
    minor_radius~ : Double,
    tube_start~ : Double,
  )
  BallPatch(center~ : @values.Vec3, radius~ : Double)
  /// `points[i][j]`, i along u.
  Spline(
    u_knots~ : Array[Double],
    v_knots~ : Array[Double],
    points~ : Array[Array[@values.Vec3]],
  )
  RationalSpline(
    u_knots~ : Array[Double],
    v_knots~ : Array[Double],
    homogeneous~ : Array[Array[@geom.HPoint]],
  )
  PlacedRevolution(
    profile~ : Curve,
    origin~ : @values.Vec3,
    axis~ : @values.Vec3,
    matrix~ : Array[@geom.HPoint],
    forward~ : Bool,
  )
  /// A blend by its definition, kept as it was read: this port doesn't model blends yet.
  Blend(definition~ : Json)
  /// A screw-swept wall by its definition, kept as it was read.
  Sweep(definition~ : Json)
}

///|
/// An edge in its face's (u, v).
#derive(Eq, @debug.Debug)
pub(all) enum Curve2 {
  Spline(knots~ : Array[Double], points~ : Array[@values.Vec2])
  /// Homogeneous `(u*w, v*w, w)`, held in a `Vec3`.
  RationalSpline(knots~ : Array[Double], homogeneous~ : Array[@values.Vec3])
}

///|
/// The curve the edge's interval and pcurves are on.
pub fn Edge::parameters(self : Edge) -> Curve {
  match self.nurbs {
    Some(c) => c
    None => self.curve
  }
}

///|
/// The surface the face's domain and pcurves are on.
pub fn Face::parameters(self : Face) -> Surface {
  match self.nurbs {
    Some(s) => s
    None => self.surface
  }
}
