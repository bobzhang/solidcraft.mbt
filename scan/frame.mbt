// The frame of a scan from a plane, a direction and an origin picked on it (3-2-1 datums), and the
// turn and shift that lay it on another frame. Ported from `crates/feature-mesh-fit/src/scan_frame.rs`
// and `ops/scan_align.rs`, the plane fit from the kernel's `best_fit_plane_to_points`.

///|
/// Why an alignment isn't made.
#derive(@debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// The direction may be this close to the plane's normal, as the sine of the angle between them.
const MIN_IN_PLANE_SIN : Double = 1.0e-5

///|
/// The least length of a direction.
const MIN_DIR_LEN : Double = 1.0e-12

///|
/// The most points for a plane or an origin.
pub const MAX_POINTS : Int32 = 100_000

///|
/// What the points of a plane may be off it, in millimetres, when nothing else is said.
pub const DEFAULT_TOLERANCE : Double = 1.0e-6

///|
fn[T] refuse(why : String) -> T raise Refused {
  raise Refused(why)
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @values.vec3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  )
}

///|
fn length(v : @values.Vec3) -> Double {
  dot(v, v).sqrt()
}

///|
/// The vector at length one, or none for one without a direction.
fn unit(v : @values.Vec3) -> @values.Vec3? {
  let l = length(v)
  if @values.is_finite(l) && l > MIN_DIR_LEN {
    Some(v.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// A plane through picked points, or one that was given.
pub struct PlaneFit {
  /// The middle of the points.
  origin : @values.Vec3
  /// Of length one.
  normal : @values.Vec3
  /// How many points it was fitted to, none for a given plane.
  samples : Int32
  /// The root mean square of the points' distances from it.
  rms : Double
  /// The largest of those distances.
  farthest : Double
  /// Whether no point is farther off than the tolerance.
  planar : Bool
}

///|
/// The plane that fits the points best.
pub fn fit_plane(
  points : ArrayView[@values.Vec3],
  tolerance : Double,
) -> PlaneFit raise Refused {
  if !(@values.is_finite(tolerance) && tolerance > 0) {
    refuse("tolerance must be finite and positive")
  }
  if points.length() < 3 {
    refuse("plane fit requires at least 3 points")
  }
  if points.length() > MAX_POINTS {
    refuse("the plane accepts at most \{MAX_POINTS} points")
  }
  if points.any(p => !p.is_finite()) {
    refuse("plane fit points must be finite")
  }
  let count = points.length().to_double()
  let origin = points
    .iter()
    .fold(init=@values.vec3_zero, (sum, p) => sum + p)
    .over(count)
  let widest = points
    .iter()
    .fold(init=0.0, (most, p) => Double::max(most, length(p - origin)))
  let line = "plane fit points are coincident or collinear"
  if !@values.is_finite(widest) {
    refuse("fitted plane is not finite")
  }
  if widest <= tolerance {
    refuse(line)
  }
  // The scatter matrix; its eigenvectors are along the points and across them.
  let mut xx = 0.0
  let mut xy = 0.0
  let mut xz = 0.0
  let mut yy = 0.0
  let mut yz = 0.0
  let mut zz = 0.0
  for p in points {
    let y = p - origin
    xx += y.x * y.x
    xy += y.x * y.y
    xz += y.x * y.z
    yy += y.y * y.y
    yz += y.y * y.z
    zz += y.z * y.z
  }
  let eigen = @geom.symmetric3(
    (
      @values.vec3(xx, xy, xz),
      @values.vec3(xy, yy, yz),
      @values.vec3(xz, yz, zz),
    ),
  ) catch {
    _ => refuse("no plane can be fitted to these points")
  }
  let (a, b, c) = eigen.vectors
  let along = unit(@values.vec3(a.z, b.z, c.z)).unwrap_or(@values.vec3_z)
  if points.all(p => {
      let y = p - origin
      length(y - along.scale(dot(y, along))) <= tolerance
    }) {
    refuse(line)
  }
  guard unit(@values.vec3(a.x, b.x, c.x)) is Some(normal) else {
    refuse("plane normal is degenerate")
  }
  let mut farthest = 0.0
  let mut squares = 0.0
  for p in points {
    let off = dot(normal, p - origin).abs()
    squares += off * off
    farthest = Double::max(farthest, off)
  }
  {
    origin,
    normal,
    samples: points.length(),
    rms: (squares / count).sqrt(),
    farthest,
    planar: farthest <= tolerance,
  }
}

///|
/// A plane that is known: a point on it and its normal of any length.
pub fn plane(
  origin : @values.Vec3,
  normal : @values.Vec3,
) -> PlaneFit raise Refused {
  if !(origin.is_finite() && normal.is_finite()) {
    refuse("plane origin and normal must be finite")
  }
  guard unit(normal) is Some(normal) else {
    refuse("plane normal must be non-zero")
  }
  { origin, normal, samples: 0, rms: 0, farthest: 0, planar: true, }
}

///|
/// The direction laid into the plane, at length one. `least` is the shortest one that counts.
fn into_plane(
  direction : @values.Vec3,
  normal : @values.Vec3,
  least : Double,
) -> @values.Vec3 raise Refused {
  let flat = direction - normal.scale(dot(direction, normal))
  let l = length(flat)
  if !(@values.is_finite(l) &&
    l > least &&
    l / length(direction) > MIN_IN_PLANE_SIN) {
    refuse("direction is normal or nearly normal to the primary plane")
  }
  flat.over(l)
}

///|
/// The way along a plane.
pub(all) enum Direction {
  /// From one point to another.
  Between(@values.Vec3, @values.Vec3)
  /// Of any length.
  Along(@values.Vec3)
}

///|
fn Direction::on(
  self : Direction,
  normal : @values.Vec3,
  tolerance : Double,
) -> @values.Vec3 raise Refused {
  match self {
    Between(from, to) => {
      if !(from.is_finite() && to.is_finite()) {
        refuse("direction points and plane normal must be finite")
      }
      let way = to - from
      let l = length(way)
      if !(@values.is_finite(l) && l > tolerance) {
        refuse("direction points are coincident or closer than tolerance")
      }
      into_plane(way, normal, tolerance)
    }
    Along(way) => {
      if !way.is_finite() {
        refuse("direction and plane normal must be finite")
      }
      let l = length(way)
      if !(@values.is_finite(l) && l > MIN_DIR_LEN) {
        refuse("direction vector must be non-zero")
      }
      into_plane(way, normal, MIN_DIR_LEN)
    }
  }
}

///|
/// Three axes at right angles, right-handed, and where they meet.
pub struct Frame {
  origin : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
}

///|
/// The design's own axes.
pub fn Frame::world() -> Frame {
  {
    origin: @values.vec3_zero,
    x: @values.vec3_x,
    y: @values.vec3_y,
    z: @values.vec3_z,
  }
}

///|
/// The frame at `origin` that faces along `z`, with `x` laid into its plane.
pub fn Frame::new(
  origin : @values.Vec3,
  x~ : @values.Vec3,
  z~ : @values.Vec3,
) -> Frame raise Refused {
  framed(plane(origin, z), Along(x), origin, false, false, DEFAULT_TOLERANCE)
}

///|
fn framed(
  plane : PlaneFit,
  direction : Direction,
  origin : @values.Vec3,
  flip_normal : Bool,
  flip_direction : Bool,
  tolerance : Double,
) -> Frame raise Refused {
  if !origin.is_finite() {
    refuse("origin and plane must be finite")
  }
  let along = direction.on(plane.normal, tolerance)
  let z = if flip_normal { plane.normal.scale(-1) } else { plane.normal }
  let along = if flip_direction { along.scale(-1) } else { along }
  guard unit(along - z.scale(dot(along, z))) is Some(x) &&
    unit(cross(z, x)) is Some(y) else {
    refuse("frame axes are degenerate")
  }
  let origin = origin -
    plane.normal.scale(dot(origin - plane.origin, plane.normal))
  { origin, x, y, z, }
}

///|
/// The place of the frame, which takes its own coordinates to the design's.
fn Frame::matrix(self : Frame) -> @joints.Mat? {
  let column = (v : @values.Vec3, w : Double) => [v.x, v.y, v.z, w]
  @joints.Mat::from_columns([
    column(self.x, 0),
    column(self.y, 0),
    column(self.z, 0),
    column(self.origin, 1),
  ])
}

///|
/// The middle of the points, for an origin where the scan has none, as that of a ring.
pub fn middle(points : ArrayView[@values.Vec3]) -> @values.Vec3 raise Refused {
  if points.is_empty() {
    refuse("the origin needs one or more points")
  }
  if points.length() > MAX_POINTS {
    refuse(
      "the origin has \{points.length()} points, more than the \{MAX_POINTS} it takes",
    )
  }
  if points.any(p => !p.is_finite()) {
    refuse("the origin's points must be finite")
  }
  if points is [only] {
    return only
  }
  let sum = points.iter().fold(init=@values.vec3_zero, (sum, p) => sum + p)
  sum.scale(1.0 / points.length().to_double())
}

///|
/// How a scan is to be moved.
pub struct Alignment {
  plane : PlaneFit
  /// The origin as given, and how far it was from the plane it is laid on.
  origin : @values.Vec3
  off_plane : Double
  source : Frame
  target : Frame
  /// The turn and shift, in the design's axes: it never scales or mirrors.
  place : @joints.Mat
}

///|
/// The turn and shift that lay the plane, the direction in it and the origin on the target's plane,
/// x axis and origin, by default the design's own. The flips turn the plane or the direction round.
pub fn align(
  plane : PlaneFit,
  direction : Direction,
  origin : @values.Vec3,
  flip_normal~ : Bool = false,
  flip_direction~ : Bool = false,
  target~ : Frame = Frame::world(),
  tolerance~ : Double = DEFAULT_TOLERANCE,
) -> Alignment raise Refused {
  if !(@values.is_finite(tolerance) && tolerance > 0 && tolerance <= 1.0e3) {
    refuse("the tolerance must be a finite number in (0, 1000] mm")
  }
  let source = framed(
    plane, direction, origin, flip_normal, flip_direction, tolerance,
  )
  let bad = "alignment transform exceeds supported numeric range"
  guard source.matrix() is Some(from) &&
    target.matrix() is Some(to) &&
    from.inverse() is Some(back) else {
    refuse(bad)
  }
  let place = to.times(back)
  if !place.is_placement() {
    refuse(bad)
  }
  {
    plane,
    origin,
    off_plane: dot(origin - plane.origin, plane.normal).abs(),
    source,
    target,
    place,
  }
}
