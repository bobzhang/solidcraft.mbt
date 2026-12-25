// Ported from crates/kernel-solidcore/src/face_debug.rs and `inspect.face_kernel_info`
// (crates/engine/src/cmd/inspect.rs): what the kernel keeps of a face.

///|
/// The kind a face is kept as: the label is read, not the face's shape, so a flat face kept as a
/// B-spline is a `Spline`.
#derive(Eq)
pub(all) enum FaceKind {
  Plane
  /// By three points, as what made it had it.
  PlaneThrough
  Cylinder
  Cone
  Sphere
  /// The rational patch on a sphere where three equal rounds meet.
  BallPatch
  Torus
  Spline
  /// A rational B-spline.
  Nurbs
  /// A profile turned about an axis.
  Revolution
  /// A round, by its definition.
  Blend
  /// A screw-swept wall, by its definition.
  Sweep
}

///|
/// Every kind, in the original's order.
pub let face_kinds : Array[FaceKind] = [
  Plane,
  PlaneThrough,
  Cylinder,
  Cone,
  Sphere,
  BallPatch,
  Torus,
  Spline,
  Nurbs,
  Revolution,
  Blend,
  Sweep,
]

///|
/// The name the original's answers have for it.
pub fn FaceKind::id(self : FaceKind) -> String {
  match self {
    Plane => "plane"
    PlaneThrough => "plane_through"
    Cylinder => "cylinder"
    Cone => "cone"
    Sphere => "sphere"
    BallPatch => "ball_patch"
    Torus => "torus"
    Spline => "spline"
    Nurbs => "nurbs"
    Revolution => "revolution"
    Blend => "blend"
    Sweep => "sweep"
  }
}

///|
/// The colour the Surface Types view gives it (crates/color/src/kernel_kinds.rs); none for flat
/// faces, which keep the body's.
pub fn FaceKind::color(self : FaceKind) -> (Int32, Int32, Int32)? {
  match self {
    Plane | PlaneThrough => None
    Cylinder => Some((92, 161, 230))
    Cone => Some((92, 230, 230))
    Sphere => Some((161, 92, 230))
    BallPatch => Some((230, 92, 230))
    Torus => Some((230, 161, 92))
    Spline => Some((230, 92, 92))
    Nurbs => Some((230, 92, 161))
    Revolution => Some((161, 230, 92))
    Blend => Some((92, 230, 161))
    Sweep => Some((92, 230, 92))
  }
}

///|
/// The kind of the face.
pub fn FaceKind::of(face : @brep.Face) -> FaceKind {
  match face.surface {
    Plane(..) => Plane
    PlaneThrough(..) => PlaneThrough
    Cylinder(..) => Cylinder
    Cone(..) => Cone
    Sphere(..) => Sphere
    BallPatch(..) => BallPatch
    Torus(..) => Torus
    Spline(..) => Spline
    RationalSpline(..) => Nurbs
    PlacedRevolution(..) => Revolution
    // A round about a circle is a torus that has its definition with it.
    Blend(
      definition=Object(
        { "exact_round": Object({ "net_kind": String("Torus"), .. }), .. },
      ),
    ) => Torus
    Blend(..) => Blend
    Sweep(..) => Sweep
  }
}

///|
/// The name the original's answers have for the kind of a curve.
fn curve_id(curve : @brep.Curve) -> String {
  match curve {
    Line(..) => "line"
    Circle(..) => "circle"
    Ellipse(..) => "ellipse"
    Polyline(..) => "polyline"
    Spline(..) => "spline"
    RationalSpline(..) => "nurbs"
    SurfaceIntersection(..) => "intersection"
  }
}

///|
/// The net of a spline surface, along u and along v.
pub struct SplineNet {
  degree : (Int32, Int32)
  points : (Int32, Int32)
  /// Each counted as often as it is repeated.
  knots : (Int32, Int32)
  rational : Bool
}

///|
/// The numbers of a face that is one of the simple shapes.
pub enum FaceShape {
  /// A point on the axis, the axis and the radius.
  Round(@values.Vec3, @values.Vec3, Double)
  /// The tip, the axis from it into the cone and the angle between them in degrees.
  Tapered(@values.Vec3, @values.Vec3, Double)
  Ball(@values.Vec3, Double)
  /// The centre, the axis, and the radii of the ring and of the tube.
  Ring(@values.Vec3, @values.Vec3, Double, Double)
}

///|
/// What is kept of a face.
pub struct FaceInfo {
  kind : FaceKind
  /// How a `Blend` is defined: `procedural`, `exact_round`, `offset` or `blend_offset`.
  blend : String?
  /// The kind of the curve a `Revolution` turns.
  profile : String?
  /// Its (u, v) are on a NURBS form kept beside the surface.
  nurbs_form : Bool
  /// The net its (u, v) are on, where that is a spline.
  net : SplineNet?
  /// Whether it is seen along the surface's own normal; none when no shell uses it.
  forward : Bool?
  loops : Int32
  edges : Int32
  /// The edges its loops run along twice.
  seams : Int32
  vertices : Int32
  /// How many edges are on each kind of curve.
  curves : Array[(String, Int32)]
  domain : ((Double, Double), (Double, Double))
  /// The widest of its edges and corners.
  tolerance : Double?
  /// Its exact area.
  area : Double?
  shape : FaceShape?
}

///|
/// What is kept of the face `f`; none when the body hasn't got it.
pub fn FaceInfo::of(brep : @brep.Brep, f : Int32) -> FaceInfo? {
  guard brep.faces.get(f) is Some(face) else { return None }
  let kind = FaceKind::of(face)
  let mut forward : Bool? = None
  for shell in brep.shells {
    if forward is None && shell is Faces(faces~, ..) {
      forward = faces
        .iter()
        .find_first(used => used.face == f)
        .map(used => used.forward)
    }
  }
  let uses : Map[Int32, Int32] = Map([])
  let corners : Set[Int32] = Set([])
  for l in face.loops {
    match l {
      Edges(edges~) =>
        for e in edges {
          uses[e.edge] = uses.get_or_default(e.edge, 0) + 1
        }
      Vertex(vertex~) => corners.insert(vertex)
    }
  }
  let mut tolerance : Double? = None
  let widen = (t : Double) => {
    if t.is_finite() {
      tolerance = Some(tolerance.map_or(t, m => m.fmax(t)))
    }
  }
  let mut seams = 0
  let counts : Map[String, Int32] = Map([])
  for e, times in uses {
    guard brep.edges.get(e) is Some(edge) else { continue }
    let id = curve_id(edge.curve)
    counts[id] = counts.get_or_default(id, 0) + 1
    corners.insert(edge.vertices.0)
    corners.insert(edge.vertices.1)
    widen(edge.tolerance)
    if times > 1 {
      seams += 1
    }
  }
  for v in corners {
    if brep.vertices.get(v) is Some(corner) {
      widen(corner.tolerance)
    }
  }
  let order = [
    "line", "circle", "ellipse", "polyline", "spline", "nurbs", "intersection",
  ]
  Some({
    kind,
    blend: match face.surface {
      Blend(definition=Object(d)) =>
        ["procedural", "exact_round", "offset", "blend_offset"]
        .iter()
        .find_first(k => d.contains(k))
      _ => None
    },
    profile: match face.surface {
      PlacedRevolution(profile~, ..) => Some(curve_id(profile))
      _ => None
    },
    nurbs_form: face.nurbs is Some(_),
    net: net_of(face.nurbs.unwrap_or(face.surface)),
    forward,
    loops: face.loops.length(),
    edges: uses.length(),
    seams,
    vertices: corners.length(),
    curves: order.filter_map(id => counts.get(id).map(n => (id, n))),
    domain: face.domain,
    tolerance,
    area: Some(@tess.face_area(brep, f)) catch {
      _ => None
    },
    shape: shape_of(brep, face),
  })
}

///|
/// A knot list is given in full: the degree follows from its length.
fn net_of(surface : @brep.Surface) -> SplineNet? {
  let (u, v, points, rational) = match surface {
    Spline(u_knots~, v_knots~, points~) =>
      (
        u_knots.length(),
        v_knots.length(),
        (points.length(), points.get(0).map_or(0, row => row.length())),
        false,
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (
        u_knots.length(),
        v_knots.length(),
        (
          homogeneous.length(),
          homogeneous.get(0).map_or(0, row => row.length()),
        ),
        true,
      )
    _ => return None
  }
  let degree = (u - points.0 - 1, v - points.1 - 1)
  Some({ degree, points, knots: (u, v), rational, })
}

///|
fn shape_of(brep : @brep.Brep, face : @brep.Face) -> FaceShape? {
  let axis_of = (frame : @brep.Frame) => {
    frame.x_axis.cross(frame.y_axis).normalized()
  }
  match face.surface {
    Cone(frame~, radius_at_origin~, half_angle~) => {
      guard axis_of(frame) is Some(axis) else { return None }
      let slope = @det.tan(half_angle)
      guard slope.abs() > 1.0e-12 else { return None }
      let tip = frame.origin - axis.scale(radius_at_origin / slope)
      let into = if slope > 0.0 { axis } else { -axis }
      Some(Tapered(tip, into, half_angle.abs() * 180.0 / PI))
    }
    Sphere(frame~, radius~) => Some(Ball(frame.origin, radius))
    BallPatch(center~, radius~) => Some(Ball(center, radius))
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      axis_of(frame).map(axis => {
        FaceShape::Ring(frame.origin, axis, major_radius, minor_radius)
      })
    _ =>
      match cylinder_of(face) {
        Some((frame, radius)) =>
          axis_of(frame).map(axis => {
            FaceShape::Round(frame.origin, axis, radius)
          })
        None => ring_of(brep, face)
      }
  }
}

///|
/// The torus a face lies on where it is given as a spline, or as a round with its definition.
/// Ported from crates/kernel-solidcore/src/surface_kind.rs (`torus_of_face`).
fn ring_of(brep : @brep.Brep, face : @brep.Face) -> FaceShape? {
  guard face.nurbs.unwrap_or(face.surface) is (Spline(..) | RationalSpline(..)) else {
    return None
  }
  let surf = Surf::of(face) catch { _ => return None }
  let ((u0, u1), (v0, v1)) = face.domain
  guard u1 - u0 > 0.0 && v1 - v0 > 0.0 && (u1 - u0 + v1 - v0).is_finite() else {
    return None
  }
  // As far as the body reaches from one of its corners.
  let mut size = 0.0
  for v in brep.vertices {
    size = size.fmax((v.point - brep.vertices[0].point).len())
  }
  let near = if size.is_finite() {
    (size * 1.0e-4).fmax(1.0e-5)
  } else {
    1.0e-5
  }
  let at = (s : Double, t : Double) => {
    surf.partials(u0 + (u1 - u0) * s, v0 + (v1 - v0) * t, 0).map(d => d[0][0])
  }
  match ring_across(at, near) {
    None => ring_across((s, t) => at(t, s), near)
    found => found
  }
}

///|
/// The torus whose tube the lines along the second parameter go round.
fn ring_across(
  at : (Double, Double) -> @values.Vec3?,
  near : Double,
) -> FaceShape? {
  let middles = []
  let mut minor = 0.0
  for i in 0..<=4 {
    let line = []
    for j in 0..<=16 {
      guard at(i.to_double() / 4.0, j.to_double() / 16.0) is Some(p) else {
        return None
      }
      line.push(p)
    }
    guard circle_through(line, near) is Some((middle, _, radius)) else {
      return None
    }
    if i == 0 {
      minor = radius
    }
    guard (radius - minor).abs() <= near else { return None }
    middles.push(middle)
  }
  guard circle_through(middles, near) is Some((center, axis, major)) else {
    return None
  }
  // Every point is the tube's radius from the ring on its own side of the axis or, on a tube wider
  // than its ring, from the ring across it.
  let mut across : Bool? = None
  for i in 0..<=3 {
    for j in 0..<=3 {
      guard at(i.to_double() / 3.0, j.to_double() / 3.0) is Some(p) else {
        return None
      }
      let up = (p - center).dot(axis)
      let out = (p - center - axis.scale(up)).len()
      let on = (r : Double) => ((out - r) * (out - r) + up * up).sqrt() - minor
      let this = match
        (on(major).abs() <= 5.0 * near, on(-major).abs() <= 5.0 * near) {
        (true, false) => false
        (false, true) => true
        (true, true) => continue
        (false, false) => return None
      }
      guard across.unwrap_or(this) == this else { return None }
      across = Some(this)
    }
  }
  guard across != Some(true) || minor > major else { return None }
  Some(Ring(center, axis, major, minor))
}

///|
/// The centre, axis and radius of the circle all the points lie on, given in order along it.
fn circle_through(
  line : Array[@values.Vec3],
  near : Double,
) -> (@values.Vec3, @values.Vec3, Double)? {
  let last = line.length() - 1
  let closed = (line[0] - line[last]).len() <= near
  let (a, b, c) = if closed {
    (line[last / 4], line[last / 2], line[3 * last / 4])
  } else {
    (line[0], line[last / 2], line[last])
  }
  let (u, v) = (b - a, c - a)
  let w = u.cross(v)
  let (uu, vv, ww) = (u.dot(u), v.dot(v), w.dot(w))
  guard ww > uu * vv * 1.0e-16 && w.normalized() is Some(axis) else {
    return None
  }
  let center = a + (v.scale(uu) - u.scale(vv)).cross(w).scale(1.0 / (2.0 * ww))
  let radius = (a - center).len()
  guard radius.is_finite() &&
    radius > near &&
    line.all(p => {
      ((p - center).len() - radius).abs() <= near &&
      (p - center).dot(axis).abs() <= near
    }) else {
    return None
  }
  Some((center, axis, radius))
}
