// Where a Form stands, apart from the points of its cage. Ported from
// `crates/doc/src/forms/placement.rs` and
// `solidcore/crates/solidcore-kernel/src/geom/affine_fit.rs`.

///|
/// The farthest a coordinate of a Form may be from 0.
const MAX_REACH : Double = 100000.0

///|
fn[T] deny(why : String) -> T raise FormError {
  raise FormError(why)
}

///|
#derive(Eq)
pub(all) struct Placement {
  origin : @values.Vec3
  axes : (@values.Vec3, @values.Vec3, @values.Vec3)
}

///|
pub fn Placement::new() -> Placement {
  {
    origin: @values.vec3(0, 0, 0),
    axes: (@values.vec3(1, 0, 0), @values.vec3(0, 1, 0), @values.vec3(0, 0, 1)),
  }
}

///|
pub fn Placement::is_identity(self : Placement) -> Bool {
  self == Placement::new()
}

///|
pub fn Placement::matrix(self : Placement) -> @geom.Matrix {
  let (x, y, z) = self.axes
  @geom.Matrix::of_axes(x, y, z, self.origin)
}

///|
/// Of a map that only moves and turns.
pub fn Placement::of_matrix(m : @geom.Matrix) -> Placement raise FormError {
  let clean = [m.x, m.y, m.z].all(r => {
    r.xyz().is_finite() && r.w.abs() <= 1.0e-10
  })
  if !clean || !m.t.xyz().is_finite() || !((m.t.w - 1.0).abs() <= 1.0e-10) {
    deny("Form placement must be a finite rigid transform")
  }
  let placement = {
    origin: m.t.xyz(),
    axes: (m.x.xyz(), m.y.xyz(), m.z.xyz()),
  }
  placement.validate()
  placement
}

///|
pub fn Placement::validate(self : Placement) -> Unit raise FormError {
  if !bounded(self.origin) || !@geom.proper_axes(self.axes, 1.0e-8) {
    deny(
      "Form placement requires a proper orthonormal frame and bounded origin",
    )
  }
}

///|
pub fn Placement::point(self : Placement, p : @values.Vec3) -> @values.Vec3 {
  self.vector(p) + self.origin
}

///|
pub fn Placement::vector(self : Placement, v : @values.Vec3) -> @values.Vec3 {
  let (x, y, z) = self.axes
  x.scale(v.x) + y.scale(v.y) + z.scale(v.z)
}

///|
pub fn Placement::local_point(
  self : Placement,
  p : @values.Vec3,
) -> @values.Vec3 {
  self.local_vector(p - self.origin)
}

///|
pub fn Placement::local_vector(
  self : Placement,
  v : @values.Vec3,
) -> @values.Vec3 {
  let (x, y, z) = self.axes
  @values.vec3(v.dot(x), v.dot(y), v.dot(z))
}

///|
/// The map that takes some points to others.
priv enum PointFit {
  /// It keeps all distances.
  Rigid(@geom.Matrix)
  /// It stretches, but mirrors nothing.
  Affine(@geom.Matrix)
}

///|
/// How far a point may miss its target.
const RESIDUAL : Double = 1.0e-8

///|
/// The last of the points that are farthest by `distance`.
fn farthest(
  from : Array[@values.Vec3],
  distance : (@values.Vec3) -> Double,
) -> Int32 {
  let mut best = 0
  let mut most = distance(from[0])
  for i in 1..<from.length() {
    let d = distance(from[i])
    if d >= most {
      best = i
      most = d
    }
  }
  best
}

///|
fn fits(
  from : Array[@values.Vec3],
  to : Array[@values.Vec3],
  map : @geom.Matrix,
) -> Bool {
  for i, p in from {
    if !(map.apply_point(p).dist(to[i]) < RESIDUAL) {
      return false
    }
  }
  true
}

///|
/// The map that takes each point of `from` to the one of `to`: a move or a turn if one does, else a
/// proper affine map. Points in a plane don't say how much the direction across it is stretched; it
/// takes the geometric mean of the two in the plane.
fn fit_between(
  from : Array[@values.Vec3],
  to : Array[@values.Vec3],
) -> PointFit? {
  if from.is_empty() ||
    from.length() != to.length() ||
    !from.all(p => p.is_finite()) ||
    !to.all(p => p.is_finite()) {
    return None
  }
  let a = from[0]
  let b = to[0]
  let shift = b - a
  let mut moved = true
  for i, p in from {
    moved = moved && (to[i] - p).dist(shift) < 1.0e-9
  }
  if moved {
    return Some(Rigid(@geom.Matrix::translation_of(shift)))
  }
  let second = farthest(from, p => p.dist(a))
  let e1 = from[second] - a
  let d1 = to[second] - b
  if turn_between(from, to, a, b, e1, d1) is Some(map) {
    return Some(Rigid(map))
  }
  let third = farthest(from, p => (p - a).cross(e1).len2())
  let e2 = from[third] - a
  let d2 = to[third] - b
  guard e1.cross(e2).normalized() is Some(normal) else { return None }
  let fourth = farthest(from, p => (p - a).dot(normal).abs())
  let out = from[fourth] - a
  let (e3, d3) = if out.dot(normal).abs() > RESIDUAL {
    (out, to[fourth] - b)
  } else {
    let cross = d1.cross(d2)
    guard cross.normalized() is Some(across) else { return None }
    (normal, across.scale((cross.len() / e1.cross(e2).len()).sqrt()))
  }
  let volume = e1.dot(e2.cross(e3))
  if !volume.is_finite() ||
    volume.abs() < 1.0e-12 * e1.len() * e2.len() * e3.len() {
    return None
  }
  let g1 = e2.cross(e3).over(volume)
  let g2 = e3.cross(e1).over(volume)
  let g3 = e1.cross(e2).over(volume)
  let image = (v : @values.Vec3) => {
    d1.scale(v.dot(g1)) + d2.scale(v.dot(g2)) + d3.scale(v.dot(g3))
  }
  let x = image(@values.vec3(1, 0, 0))
  let y = image(@values.vec3(0, 1, 0))
  let z = image(@values.vec3(0, 0, 1))
  let map = @geom.Matrix::of_axes(x, y, z, b - image(a))
  if opens_space(x, y, z) && fits(from, to, map) {
    Some(Affine(map))
  } else {
    None
  }
}

///|
/// Whether the images of the axes keep their sense and span more than a plane, beyond what
/// rounding may feign.
fn opens_space(x : @values.Vec3, y : @values.Vec3, z : @values.Vec3) -> Bool {
  let a = y.cross(z)
  let b = z.cross(x)
  let c = x.cross(y)
  let det = x.dot(a)
  let lengths = (x.len2() + y.len2() + z.len2()).sqrt()
  let areas = (a.len2() + b.len2() + c.len2()).sqrt()
  let rounding = 4.0e-15 * x.len() * y.len() * z.len()
  det - 1.0e-12 > rounding && det > 1.0e-12 * lengths * areas + rounding
}

///|
/// The turn that takes `a` to `b` and the direction `e1` to `d1`, if it takes all points.
fn turn_between(
  from : Array[@values.Vec3],
  to : Array[@values.Vec3],
  a : @values.Vec3,
  b : @values.Vec3,
  e1 : @values.Vec3,
  d1 : @values.Vec3,
) -> @geom.Matrix? {
  guard e1.normalized() is Some(x) else { return None }
  let third = farthest(from, p => (p - a).cross(x).len2())
  guard x.cross(from[third] - a).normalized() is Some(z) &&
    d1.normalized() is Some(u) &&
    u.cross(to[third] - b).normalized() is Some(w) else {
    return None
  }
  let y = z.cross(x)
  let v = w.cross(u)
  let turn = (p : @values.Vec3) => {
    u.scale(p.dot(x)) + v.scale(p.dot(y)) + w.scale(p.dot(z))
  }
  let map = @geom.Matrix::of_axes(
    turn(@values.vec3(1, 0, 0)),
    turn(@values.vec3(0, 1, 0)),
    turn(@values.vec3(0, 0, 1)),
    b - turn(a),
  )
  if fits(from, to, map) {
    Some(map)
  } else {
    None
  }
}
