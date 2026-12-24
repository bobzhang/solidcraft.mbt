// Ported from kernel-solidcore/src/build.rs and doc/src/eval_more.rs: the primitives as the
// app builds them, with what it says of bad input.

///|
/// Why no solid was made: the message the app shows.
#derive(Eq, @debug.Debug)
pub(all) suberror PrimitiveError {
  /// Input no solid can be made of.
  Invalid(String)
  /// The kernel could not make the solid.
  Failed(String)
  /// Something the original makes that this port does not.
  Unsupported(String)
}

///|
pub fn PrimitiveError::message(self : PrimitiveError) -> String {
  match self {
    Invalid(m) => "invalid input: \{m}"
    Failed(m) => "the operation failed: \{m}"
    Unsupported(m) => m
  }
}

///|
pub extend PrimitiveError with Show::{to_string}

///|
pub impl Show for PrimitiveError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// The seam's angle on a cylinder's circle, radians: off the frame's axes, where faces placed
/// on a grid would cut the cylinder along it.
pub const SEAM_ANGLE : Double = 0.6131

///|
/// The largest size a builder takes, mm.
pub const BUILD_PARAMETER_LIMIT : Double = 1.0e7

///|
fn build_parameter(x : Double, what : String) -> Double raise PrimitiveError {
  if finite(x) && x.abs() < BUILD_PARAMETER_LIMIT {
    x
  } else {
    raise Invalid("\{what} = \{shown(x)}")
  }
}

///|
/// `Plane::offset`: the plane moved along its normal.
fn plane_offset(plane : @values.Plane, d : Double) -> Vec3 {
  plane.origin + plane.x.cross(plane.y).scale(d)
}

///|
/// The circle of `radius` about `center` from `start` radians round to itself.
fn seam_circle(
  center : Vec3,
  axis : Vec3,
  reference : Vec3,
  radius : Double,
  start : Double,
) -> Ring? {
  guard Placement::about(center, axis, reference) is Some({ x, y, .. }) else {
    return None
  }
  let cos = @det.cos(start)
  let sin = @det.sin(start)
  let frame = Placement::new(
    center,
    x.scale(cos) + y.scale(sin),
    y.scale(cos) - x.scale(sin),
  )
  Some(Ring::arc(frame, radius, { lo: 0.0, hi: 360.0, }))
}

///|
/// A cylinder: the base's centre, the axis' direction, the radius and the height (a negative
/// one goes the other way).
pub fn make_cylinder(
  base : Vec3,
  axis : Vec3,
  radius : Double,
  height : Double,
) -> Solid raise PrimitiveError {
  guard @geom.plane_from_normal(base, axis) is Some(plane) else {
    raise Invalid("cylinder axis")
  }
  let square = (v : Vec3) => (v.dot(v) - 1.0).abs() <= 1.0e-8
  guard finite_vec(plane.origin) &&
    square(plane.x) &&
    square(plane.y) &&
    plane.x.dot(plane.y).abs() <= 1.0e-8 else {
    raise Invalid("extrude frame is not finite and orthonormal")
  }
  let radius = build_parameter(radius, "radius")
  if radius <= 1.0e-6 {
    raise Invalid("radius must be positive")
  }
  let height = build_parameter(height, "height")
  let (lo, hi) = if height >= 0.0 { (0.0, height) } else { (height, 0.0) }
  if hi - lo < 1.0e-6 {
    raise Invalid("extrude distance is zero")
  }
  let normal = plane.x.cross(plane.y)
  guard seam_circle(
      plane_offset(plane, lo),
      normal,
      plane.x,
      radius,
      SEAM_ANGLE,
    )
    is Some(circle) &&
    // once in `extrude` and once in `create_linear_sweep`: the second can move the last bit
    @geom.vector_unit(normal) is Some(direction) &&
    @geom.vector_unit(direction) is Some(direction) &&
    sweep_circle(circle, direction, hi - lo) is Some(solid) else {
    raise Failed("cylinder")
  }
  solid
}

///|
/// A box from one corner to the opposite one, its sides along the axes. A size may be
/// negative.
pub fn make_box(corner : Vec3, size : Vec3) -> Solid raise PrimitiveError {
  let end = corner + size
  let lo = vec(
    fmin(corner.x, end.x),
    fmin(corner.y, end.y),
    fmin(corner.z, end.z),
  )
  let hi = vec(
    fmax(corner.x, end.x),
    fmax(corner.y, end.y),
    fmax(corner.z, end.z),
  )
  let s = hi - lo
  if !(s.x > 1.0e-6 &&
    s.y > 1.0e-6 &&
    s.z > 1.0e-6 &&
    finite_vec(s) &&
    (s.x * s.x + s.y * s.y + s.z * s.z).sqrt() < 1.0e7) {
    raise Invalid("box needs a positive size in x, y and z")
  }
  let start = build_parameter(lo.z, "start")
  let stop = build_parameter(hi.z, "end")
  // the plane XY at the start, as `Plane::to_world` places a point
  let place = (x : Double, y : Double) => vec(x, y, start)
  let corners = [
    place(lo.x, lo.y),
    place(hi.x, lo.y),
    place(hi.x, hi.y),
    place(lo.x, hi.y),
  ]
  guard sweep_lines(
      corners,
      vec_z,
      stop - start,
      [Named("-y"), Named("+x"), Named("+y"), Named("-x")],
      (Named("-z"), Named("+z")),
    )
    is Some(solid) else {
    raise Failed("box")
  }
  solid
}

///|
/// A sphere, its poles above and below the centre.
pub fn make_sphere(
  center : Vec3,
  radius : Double,
) -> Solid raise PrimitiveError {
  let radius = build_parameter(radius, "radius")
  if radius <= 1.0e-6 ||
    !finite_vec(center) ||
    @geom.vector_length(center) >= 1.0e7 {
    raise Invalid("radius must be positive")
  }
  let frame = Placement::new(center, vec_x, { x: 0.0, y: 1.0, z: 0.0, })
  guard sphere_face(frame, radius, { lo: -90.0, hi: 90.0, }, 360.0)
    is Some(face) &&
    closed_face(face, Named("side")) is Some(solid) else {
    raise Failed("sphere")
  }
  solid
}

///|
/// A torus about the line along z through the centre: how far the middle of its tube is from
/// that line, and the tube's radius.
pub fn make_torus(
  center : Vec3,
  major : Double,
  minor : Double,
) -> Solid raise PrimitiveError {
  let major = build_parameter(major, "major radius")
  let minor = build_parameter(minor, "minor radius")
  if !finite_vec(center) {
    raise Invalid("torus center must be finite")
  }
  if !(minor > 1.0e-6 && major > minor) {
    raise Invalid("torus needs major > minor > 0")
  }
  let frame = Placement::new(center, vec_x, { x: 0.0, y: 1.0, z: 0.0, })
  guard torus_face(frame, major, minor, { lo: 0.0, hi: 360.0, }, 360.0)
    is Some(face) &&
    closed_face(face, Named("face:0")) is Some(solid) else {
    raise Failed("torus")
  }
  solid
}

///|
fn closed_face(face : Turned, name : FaceOrigin) -> Solid? {
  let work = Work::new()
  work.natural_face(name, face, true)
  work.finish()
}

///|
/// The largest coordinate and size of a cone, mm.
const MAX_CONE_SIZE : Double = 1.0e7

///|
/// A cone or a frustum: the base's centre, the axis' direction, the radius at the base and at
/// the top, and the height (a negative one goes the other way). Either radius may be 0, the
/// apex. Made as the half section in the XZ plane turned about z, then moved into place.
pub fn make_cone(
  base : Vec3,
  axis : Vec3,
  radius : Double,
  top_radius : Double,
  height : Double,
) -> Solid raise PrimitiveError {
  let in_range = (v : Double) => finite(v) && v.abs() <= MAX_CONE_SIZE
  if !(in_range(base.x) && in_range(base.y) && in_range(base.z)) {
    raise Invalid("the cone's base is out of range")
  }
  if !(in_range(radius) && in_range(top_radius) && in_range(height)) {
    raise Invalid("cone sizes must be finite and within 10000000 mm")
  }
  if radius < 0.0 || !(fmax(radius, top_radius) > 1.0e-6) {
    raise Invalid("the cone's radius must be positive")
  }
  if top_radius < 0.0 {
    raise Invalid("the cone's top radius must be 0 or more")
  }
  if !(height.abs() > 1.0e-6) {
    raise Invalid("the cone's height must not be zero")
  }
  guard unit_length(axis) is Some(dir) else {
    raise Invalid("the cone's axis has no direction")
  }
  let (dir, h) = if height < 0.0 { (-dir, -height) } else { (dir, height) }
  // with its apex at the base it is the same cone turned over
  let flipped = !(radius > 1.0e-6)
  let (base, dir, radius, top_radius) = if flipped {
    (base + times(dir, h), -dir, top_radius, 0.0)
  } else {
    (base, dir, radius, top_radius)
  }
  let section : Array[Vec2] = if top_radius > 1.0e-6 {
    [
      @values.vec2_zero,
      { x: radius, y: 0.0, },
      { x: top_radius, y: h, },
      { x: 0.0, y: h, },
    ]
  } else {
    [@values.vec2_zero, { x: radius, y: 0.0, }, { x: 0.0, y: h, }]
  }
  let n = section.length()
  let outer : Loop2 = {
    segs: section.mapi((i, a) => Line(a~, b=section[(i + 1) % n])),
  }
  let plane : Plane = { origin: vec_zero, x: vec_x, y: vec_z, }
  let made = revolve_region(
    plane,
    { outer, holes: [], },
    @values.vec2_zero,
    { x: 0.0, y: 1.0, },
    TAU,
  )
  let origins = made.origins.map(o => {
    match o {
      Segment(segments=[0], ..) => Named(if flipped { "top" } else { "bottom" })
      Segment(segments=[1], ..) => Named("side")
      Segment(segments=[2], ..) => Named("top")
      _ => o
    }
  })
  let made = { ..made, origins, }
  if @geom.vector_length(dir - vec_z) < 1.0e-12 &&
    @geom.vector_length(base) == 0.0 {
    return made
  }
  guard @geom.plane_from_normal(base, dir) is Some({ x, .. }) else {
    raise Invalid("the cone's axis has no direction")
  }
  transform(made, @geom.Matrix::of_axes(x, dir.cross(x), dir, base))
}
