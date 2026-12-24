// Ported from crates/doc/src/drawing/fold.rs: the bases of the views a parent's paper doesn't
// give by a side: pictorial, auxiliary, and looking along a direction of the model.

///|
/// The least length a direction may have and still give a unit.
const MIN_DIRECTION : Double = 1.0e-9

///|
/// `v`'s unit, its length scaled by its largest component; `None` at or below 1e-9.
fn scaled_unit(v : Vec3) -> Vec3? {
  guard finite(v.x) && finite(v.y) && finite(v.z) else { return None }
  let m = fmax(fmax(v.x.abs(), v.y.abs()), v.z.abs())
  if m == 0.0 {
    return None
  }
  let (x, y, z) = (v.x / m, v.y / m, v.z / m)
  let s = (x * x + y * y + z * z).sqrt()
  if m * s > MIN_DIRECTION {
    Some(vec3(x / s, y / s, z / s))
  } else {
    None
  }
}

///|
/// How long a pictorial view shows its parent's paper x, its paper y and its depth.
#derive(Eq, @debug.Debug)
pub(all) enum Axonometry {
  Isometric
  Dimetric
  Scales(Double, Double, Double)
}

///|
/// The size of each component of the corner it looks from.
fn Axonometry::corner(self : Axonometry) -> Vec3 raise DrawingError {
  let (x, y, depth) = match self {
    Isometric => return vec3(1.0, 1.0, 1.0)
    Dimetric => return vec3(1.0, 1.0, 7.0.sqrt())
    Scales(x, y, depth) => (x, y, depth)
  }
  let refuse = "no axonometry of scales \{x} : \{y} : \{depth}"
  let scales = [x, y, depth]
  require(
    scales.iter().all(r => finite(r) && r > 0.0),
    "\{refuse}: each scale is a number above 0",
  )
  let largest = fmax(fmax(x, y), depth)
  let squares = scales.map(r => r / largest * (r / largest))
  let corner = [0.0, 0.0, 0.0]
  for i in 0..<3 {
    let (a, b) = (squares[(i + 1) % 3], squares[(i + 2) % 3])
    let square = fmax(a, b) - squares[i] + fmin(a, b)
    require(
      square >= 0.0,
      "\{refuse}: its \{["x", "y", "depth"][i]} scale is more than the other two allow",
    )
    corner[i] = square.sqrt()
  }
  vec3(corner[0], corner[1], corner[2])
}

///|
/// 1 when a view looks from the side it sits on (third angle), -1 when from the side away.
fn Projection::facing(self : Projection) -> Double {
  match self {
    Third => 1.0
    First => -1.0
  }
}

///|
/// The basis of the pictorial view on `parent`'s diagonal, `right` and `up` each ±1.
pub fn pictorial_basis(
  parent : Plane,
  right : Double,
  up : Double,
  projection : Projection,
  axonometry : Axonometry,
) -> Plane raise DrawingError {
  let from = projection.facing()
  let size = axonometry.corner()
  let refuse = "no view from the corner"
  require(
    plane_is_valid(parent),
    "\{refuse}: a frame not finite or not orthonormal within 1e-8",
  )
  guard scaled_unit(vec3(right * from * size.x, up * from * size.y, size.z))
    is Some(k) else {
    raise Invalid(
      "\{refuse}: a corner not finite, or of length at or below 1e-9: a longer one fits",
    )
  }
  let (x, y) = (parent.x, parent.y)
  let n = x.cross(y)
  guard scaled_unit(x.scale(k.z) - n.scale(k.x)) is Some(across) else {
    raise Invalid(
      "\{refuse}: a corner within 1e-9 rad of the frame's y has no horizontal: one further fits",
    )
  }
  let toward = -(x.scale(k.x) + y.scale(k.y) + n.scale(k.z))
  {
    origin: parent.origin,
    x: positive_zeros(across),
    y: positive_zeros(across.cross(toward)),
  }
}

///|
/// The basis of the auxiliary view on the side `toward` of `parent`, a direction on its paper.
pub fn auxiliary_basis(
  parent : Plane,
  toward : Vec2,
  projection : Projection,
) -> Plane raise DrawingError {
  require(
    plane_is_valid(parent),
    "no auxiliary view: a parent basis not finite or not orthonormal within 1e-8",
  )
  let side = toward.scale(projection.facing())
  guard scaled_unit(vec3(side.x, side.y, 0.0)) is Some(w) else {
    raise Invalid(
      "no auxiliary view: a side not finite, or of length at or below 1e-9: a longer one fits",
    )
  }
  let n = parent.x.cross(parent.y)
  // The fold line, square to the side.
  let f = vec2(-w.y, w.x)
  let fold = parent.x.scale(f.x) + parent.y.scale(f.y)
  {
    origin: parent.origin,
    x: positive_zeros(fold.scale(f.x) - n.scale(w.x)),
    y: positive_zeros(fold.scale(f.y) - n.scale(w.y)),
  }
}

///|
/// The basis of a view of `parent` that looks along `look`, a direction of the design.
pub fn looking_basis(parent : Plane, look : Vec3) -> Plane raise DrawingError {
  require(
    plane_is_valid(parent),
    "no view along a reference: a parent basis not finite or not orthonormal within 1e-8",
  )
  let n = parent.x.cross(parent.y)
  let axes = match @geom.frame_axes(-look, parent.y) {
    Some(axes) => Some(axes)
    None => @geom.frame_axes(-look, -n)
  }
  guard axes is Some((across, up)) else {
    raise Invalid(
      "no view along a reference: a direction not finite or of no length",
    )
  }
  { origin: parent.origin, x: positive_zeros(across), y: positive_zeros(up), }
}
