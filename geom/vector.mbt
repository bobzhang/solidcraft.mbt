// `vector.rs`: points and directions, `[f64; 3]` there and `Vec3` here. A function
// whose name would be too general in this package, or is another module's too, has
// the module's name before it (`vector::dot` is `vector_dot`). The original's
// crate-private `sub` and `add` are `Vec3`'s `-` and `+`.

///|
/// The dot product, summed x, y, z in that order.
pub fn vector_dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
/// `a · (b × c)`: the signed volume of the box the three span.
pub fn triple_product(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> Double {
  a.x * (b.y * c.z - b.z * c.y) +
  a.y * (b.z * c.x - b.x * c.z) +
  a.z * (b.x * c.y - b.y * c.x)
}

///|
/// How far `point` lies along `direction` from `origin`:
/// `(point - origin) · direction` (the distance itself for a unit `direction`).
pub fn vector_distance_along(
  point : @values.Vec3,
  origin : @values.Vec3,
  direction : @values.Vec3,
) -> Double {
  vector_dot(point - origin, direction)
}

///|
/// Squared length, summed x, y, z in that order.
pub fn vector_length_squared(v : @values.Vec3) -> Double {
  v.x * v.x + v.y * v.y + v.z * v.z
}

///|
/// The largest absolute coordinate.
pub fn max_dimension(v : @values.Vec3) -> Double {
  let d = if v.x.abs() > v.y.abs() { v.x.abs() } else { v.y.abs() }
  if v.z.abs() > d {
    v.z.abs()
  } else {
    d
  }
}

///|
/// The cross product `a × b`.
pub fn vector_cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  {
    x: a.y * b.z - a.z * b.y,
    y: a.z * b.x - a.x * b.z,
    z: a.x * b.y - a.y * b.x,
  }
}

///|
/// `v * d`, component by component.
pub fn vector_scaled(v : @values.Vec3, d : Double) -> @values.Vec3 {
  v.scale(d)
}

///|
/// A squared length within this of zero is no length: `vector_unit` refuses it.
pub const EFF_ZERO_SQ : Double = 1.0e-24

///|
/// The square root, with every input not above zero giving `0.0` (NaN stays).
pub fn non_negative_sqrt(x : Double) -> Double {
  if x <= 0.0 {
    0.0
  } else {
    @det.sqrt(x)
  }
}

///|
/// `v` divided by `sqrt(len_sq)`, its squared length; `v` itself when that is
/// already 1 to within `EFF_ZERO_SQ`.
fn unit_of_nonzero(v : @values.Vec3, len_sq : Double) -> @values.Vec3 {
  if (len_sq - 1.0).abs() > EFF_ZERO_SQ {
    v.over(non_negative_sqrt(len_sq))
  } else {
    v
  }
}

///|
/// `v` made unit; `None` for a squared length below `EFF_ZERO_SQ`.
pub fn vector_unit(v : @values.Vec3) -> @values.Vec3? {
  let len_sq = vector_length_squared(v)
  if len_sq < EFF_ZERO_SQ {
    return None
  }
  Some(unit_of_nonzero(v, len_sq))
}

///|
/// `v`'s length and its unit, however large or small `v` is: it is scaled by its
/// largest coordinate first. `None` for a vector that is zero or not finite.
pub fn vector_length_and_unit(v : @values.Vec3) -> (Double, @values.Vec3)? {
  let scale = max_dimension(v)
  if !(v.is_finite() && scale > 0.0) {
    return None
  }
  let scaled = v.over(scale)
  let len_sq = vector_length_squared(scaled)
  Some((scale * non_negative_sqrt(len_sq), unit_of_nonzero(scaled, len_sq)))
}

///|
/// The length, `sqrt` of `vector_length_squared` (no scaling: see
/// `vector_length_and_unit` for that).
pub fn vector_length(v : @values.Vec3) -> Double {
  non_negative_sqrt(vector_length_squared(v))
}

///|
/// The cosine of the angle between directions `a` and `b`: the dot product of
/// their units (`vector_length_and_unit`). `None` for a `min_length` that is
/// negative or not finite, a direction that is not finite or no longer than
/// `min_length`, or a cosine that is not finite.
pub fn vector_direction_cosine(
  a : @values.Vec3,
  b : @values.Vec3,
  min_length : Double,
) -> Double? {
  if !min_length.is_finite() || min_length < 0.0 {
    return None
  }
  guard vector_length_and_unit(a) is Some((la, a)) &&
    vector_length_and_unit(b) is Some((lb, b)) else {
    return None
  }
  if !la.is_finite() || !lb.is_finite() || la <= min_length || lb <= min_length {
    return None
  }
  let cosine = vector_dot(a, b)
  if cosine.is_finite() {
    Some(cosine)
  } else {
    None
  }
}

///|
/// Whether two 3D directions agree within cosine threshold `min_cos`
/// (`a·b >= min_cos`, or `|a·b| >= min_cos` when `unsigned`).
pub fn directions_aligned(
  a : @values.Vec3,
  b : @values.Vec3,
  min_cos : Double,
  unsigned : Bool,
) -> Bool {
  let d = vector_dot(a, b)
  let score = if unsigned { d.abs() } else { d }
  score >= min_cos
}

///|
/// The largest distance from `p` to a point of the box `[lo, hi]` (`lo <= hi` on
/// each axis): the distance to the farthest of its eight corners, which on each
/// axis is the bound farther from `p`.
pub fn box_far_distance(
  lo : @values.Vec3,
  hi : @values.Vec3,
  p : @values.Vec3,
) -> Double {
  let far = (lo : Double, hi : Double, x : Double) => {
    if (x - lo).abs() >= (hi - x).abs() {
      x - lo
    } else {
      hi - x
    }
  }
  vector_length({
    x: far(lo.x, hi.x, p.x),
    y: far(lo.y, hi.y, p.y),
    z: far(lo.z, hi.z, p.z),
  })
}

///|
/// The largest distance from `p` to a point of the box with opposite corners `a`
/// and `b` (each axis's two coordinates taken in either order):
/// `box_far_distance`. `None` for a coordinate that is not finite.
pub fn box_max_distance_to_point(
  a : @values.Vec3,
  b : @values.Vec3,
  p : @values.Vec3,
) -> Double? {
  if !a.is_finite() || !b.is_finite() || !p.is_finite() {
    return None
  }
  let order = (a : Double, b : Double) => if a > b { (b, a) } else { (a, b) }
  let (x0, x1) = order(a.x, b.x)
  let (y0, y1) = order(a.y, b.y)
  let (z0, z1) = order(a.z, b.z)
  Some(box_far_distance({ x: x0, y: y0, z: z0, }, { x: x1, y: y1, z: z1, }, p))
}

///|
/// `v` made unit, or `[0, 0, 1]` for a squared length below `EFF_ZERO_SQ`.
pub fn unit_or_z(v : @values.Vec3) -> @values.Vec3 {
  vector_unit(v).unwrap_or(@values.vec3_z)
}

///|
/// Why `unit_ortho_vectors` refuses.
#derive(Eq, Debug)
pub(all) suberror OrthoRefused {
  /// The vector's squared length is below `EFF_ZERO_SQ`.
  NoLength
  /// No perpendicular was found (a vector whose square overflows).
  NoPerpendicular
}

///|
/// An orthonormal frame `(x, y, z)` with `x` along `v`: `y` in the plane of `v`
/// and `y_reference` (on its side) when that is given and not parallel to `v`,
/// else perpendicular to `x` trying `(0, 1, 0)` then `(0, 0, 1)`; `z = x × y`.
pub fn unit_ortho_vectors(
  v : @values.Vec3,
  y_reference : @values.Vec3?,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise OrthoRefused {
  guard vector_unit(v) is Some(x_axis) else { raise NoLength }
  if y_reference is Some(y_ref) {
    let z_axis = vector_cross(x_axis, y_ref)
    if vector_length_squared(z_axis) > EFF_ZERO_SQ {
      let z_axis = unit_or_z(z_axis)
      let y_axis = unit_or_z(vector_cross(z_axis, x_axis))
      return (x_axis, y_axis, z_axis)
    }
  }
  let mut z_axis = vector_cross(x_axis, @values.vec3_y)
  if vector_length_squared(z_axis) < EFF_ZERO_SQ {
    z_axis = vector_cross(x_axis, @values.vec3_z)
    if vector_length_squared(z_axis) < EFF_ZERO_SQ {
      raise NoPerpendicular
    }
  }
  let z_axis = unit_or_z(z_axis)
  let y_axis = unit_or_z(vector_cross(z_axis, x_axis))
  (x_axis, y_axis, z_axis)
}

///|
/// The signed angle in radians about the unit `normal`, from the unit `start` to
/// the unit `end` (both square to `normal`, to 1e-9), in `(-PI, PI]`: a half turn
/// is `PI`. `None` for inputs that are not unit or not square to the normal.
pub fn signed_unit_angle(
  normal : @values.Vec3,
  start : @values.Vec3,
  end : @values.Vec3,
) -> Double? {
  let is_unit = (v : @values.Vec3) => {
    (vector_length_squared(v) - 1.0).abs() <= 1.0e-9
  }
  if !(is_unit(normal) && is_unit(start) && is_unit(end)) ||
    vector_dot(normal, start).abs() > 1.0e-9 ||
    vector_dot(normal, end).abs() > 1.0e-9 {
    return None
  }
  let sin = vector_dot(normal, vector_cross(start, end))
  let cos = vector_dot(start, end).clamp(min=-1.0, max=1.0)
  Some(if cos < 0.0 && sin.abs() < 1.0e-12 { PI } else { @det.atan2(sin, cos) })
}

///|
/// Arc cosine clamped to `0` / `PI` for arguments outside `(-1, 1)`.
pub fn clamped_acos(x : Double) -> Double {
  if x >= 1.0 {
    return 0.0
  }
  if x <= -1.0 {
    return PI
  }
  @det.acos(x)
}

///|
/// Arc sine clamped to `±PI/2` for arguments outside `(-1, 1)`.
pub fn clamped_asin(x : Double) -> Double {
  if x >= 1.0 {
    return PI / 2.0
  }
  if x <= -1.0 {
    return -PI / 2.0
  }
  @det.asin(x)
}

///|
/// The angle between `a` and `o` in `[0, PI]`, by the arc cosine of their cosine,
/// or for near parallel vectors (cosine squared at least 0.81) the arc sine of
/// their sine. `zero_sq` is the caller's tolerance: a vector whose squared length
/// is within it of zero has no direction (`None`).
pub fn vector_angle_between(
  a : @values.Vec3,
  o : @values.Vec3,
  zero_sq : Double,
) -> Double? {
  let v1_len_sq = vector_length_squared(a)
  let v2_len_sq = vector_length_squared(o)
  if v1_len_sq.abs() <= zero_sq || v2_len_sq.abs() <= zero_sq {
    return None
  }
  let dot_prep = vector_dot(a, o)
  let dot_sign = if dot_prep < 0.0 { -1.0 } else { 1.0 }
  let dot_squared = dot_prep * dot_prep / v1_len_sq / v2_len_sq
  let cosine = dot_sign * non_negative_sqrt(dot_squared)
  Some(
    if dot_squared < 0.81 {
      clamped_acos(cosine)
    } else {
      let crs_norm = vector_length_squared(vector_cross(a, o))
      let mag = non_negative_sqrt(crs_norm / v1_len_sq / v2_len_sq)
      if cosine < 0.0 {
        PI - clamped_asin(mag)
      } else {
        clamped_asin(mag)
      }
    },
  )
}

///|
/// Whether `a` and `o` are parallel to within `ang_tol_deg` degrees either way,
/// and whether they point against each other (`Some(true)` past a right angle,
/// `None` when either has no length). `zero_sq` as for `vector_angle_between`; an
/// angle it cannot give counts as 0.
pub fn parallel_sense(
  a : @values.Vec3,
  o : @values.Vec3,
  ang_tol_deg : Double,
  zero_sq : Double,
) -> (Bool, Bool?) {
  if !(vector_length_squared(a) > EFF_ZERO_SQ &&
    vector_length_squared(o) > EFF_ZERO_SQ) {
    return (false, None)
  }
  let ang = vector_angle_between(a, o, zero_sq).unwrap_or(0.0)
  let anti = ang > PI / 2.0
  let ang = if anti { PI - ang } else { ang }
  (ang < ang_tol_deg * (PI / 180.0), Some(anti))
}

///|
/// Whether `dir` is parallel (either way) or square to at least one of `normals`,
/// each to within `tol` radians. `false` for no normals, or for a `dir` (or the
/// normal) of no length, by `vector_angle_between` with a squared zero of `1e-24`.
pub fn square_or_parallel_to_any(
  dir : @values.Vec3,
  normals : ArrayView[@values.Vec3],
  tol : Double,
) -> Bool {
  for n in normals {
    if vector_angle_between(dir, n, 1.0e-24) is Some(a) &&
      (a <= tol || a >= PI - tol || (a - FRAC_PI_2).abs() <= tol) {
      return true
    }
  }
  false
}

///|
/// `v` with the sense of `like`: itself, or reversed when they point against each
/// other. `None` for numbers that are not finite or either of no length. `zero_sq`
/// as for `vector_angle_between`.
pub fn with_sense_of(
  v : @values.Vec3,
  like : @values.Vec3,
  zero_sq : Double,
) -> @values.Vec3? {
  if !v.is_finite() || !like.is_finite() {
    return None
  }
  if vector_length_squared(v) <= EFF_ZERO_SQ ||
    vector_length_squared(like) <= EFF_ZERO_SQ {
    return None
  }
  let scale = (v : @values.Vec3) => {
    v.scale(1.0 / v.x.abs().fmax(v.y.abs()).fmax(v.z.abs()))
  }
  match parallel_sense(scale(v), scale(like), 0.0, zero_sq).1 {
    Some(anti) => Some(if anti { -v } else { v })
    None => None
  }
}

///|
/// The unit direction from `from` to `to`; `None` when they are one point or a
/// coordinate is not finite.
pub fn direction_between(
  from : @values.Vec3,
  to : @values.Vec3,
) -> @values.Vec3? {
  directed_unit(to - from)
}

///|
/// How far a curve reaches along a unit direction, measured from the origin: its
/// nearest and its furthest point's dot product with the direction, and the
/// furthest point itself.
#derive(Eq, Debug)
pub(all) struct Reach {
  /// The least `p · direction` over the curve.
  near : Double
  /// The greatest `p · direction` over the curve.
  far : Double
  /// A point of the curve where `far` is reached.
  at_far : @values.Vec3
}

///|
/// The `Reach` of a set of points (a line's two ends, a polyline's vertices):
/// `None` for no points or a value that is not finite. Of points that reach
/// equally far, the first is `at_far`.
pub fn reach_along(
  points : ArrayView[@values.Vec3],
  direction : @values.Vec3,
) -> Reach? {
  let mut reach : Reach? = None
  for p in points {
    let d = vector_dot(p, direction)
    if !d.is_finite() {
      return None
    }
    reach = Some(
      match reach {
        None => { near: d, far: d, at_far: p, }
        Some(r) =>
          {
            near: r.near.fmin(d),
            far: if d > r.far {
              d
            } else {
              r.far
            },
            at_far: if d > r.far {
              p
            } else {
              r.at_far
            },
          }
      },
    )
  }
  reach
}

///|
/// The exact `Reach` of an arc of a circle along the unit `direction`, in closed
/// form: the arc runs counter-clockwise about the unit `axis`, through `span`
/// radians (a full turn for a whole circle), on the circle of `center` and
/// `radius`, from one of `ends` to the other through `mid`, the point halfway
/// along it. Its extremes are the circle's own where those lie on the arc, else
/// its ends. Which end the arc starts from is the one that, turned by `span`,
/// lands within `tol` of the other and passes `mid` halfway; `None` when neither
/// does, or for numbers that are not finite.
pub fn arc_reach_along(
  center : @values.Vec3,
  axis : @values.Vec3,
  radius : Double,
  span : Double,
  ends : (@values.Vec3, @values.Vec3),
  mid : @values.Vec3,
  direction : @values.Vec3,
  tol : Double,
) -> Reach? {
  if !(radius.is_finite() &&
    radius > 0.0 &&
    span.is_finite() &&
    span > 0.0 &&
    tol.is_finite()) {
    return None
  }
  let tau = 2.0 * PI
  // The point at angle `t` from the start direction `s` (unit, square to the
  // axis).
  let at = (s : @values.Vec3, t : Double) => {
    let w = vector_cross(axis, s)
    let (sin, cos) = @det.sin_cos(t)
    center + (s.scale(radius * cos) + w.scale(radius * sin))
  }
  let start_dir = (p : @values.Vec3) => {
    let v = p - center
    vector_unit(v - axis.scale(vector_dot(v, axis)))
  }
  let close = (a : @values.Vec3, b : @values.Vec3) => {
    vector_length_squared(a - b) <= tol * tol
  }
  let lands = (from : @values.Vec3, to : @values.Vec3) => {
    match start_dir(from) {
      Some(s) if close(at(s, span), to) && close(at(s, span / 2.0), mid) =>
        Some(s)
      _ => None
    }
  }
  let start = if span >= tau - 1.0e-12 {
    start_dir(ends.0)
  } else {
    match lands(ends.0, ends.1) {
      Some(s) => Some(s)
      None => lands(ends.1, ends.0)
    }
  }
  guard start is Some(s) else { return None }
  let w = vector_cross(axis, s)
  // `p(t) · d = c · d + r (cos t (s · d) + sin t (w · d))`: greatest at
  // `atan2(w · d, s · d)`.
  let a = vector_dot(s, direction)
  let b = vector_dot(w, direction)
  let points = [at(s, 0.0), at(s, span.fmin(tau))]
  if @det.hypot(a, b) * radius > 0.0 {
    let top = rem_euclid(@det.atan2(b, a), tau)
    for t in [top, rem_euclid(top + PI, tau)] {
      if t <= span {
        points.push(at(s, t))
      }
    }
  }
  reach_along(points, direction)
}
