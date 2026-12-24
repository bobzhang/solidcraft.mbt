// `plane_geom.rs`: the geometry of a sketch plane, made from directions, and mapping
// points to and from it.

///|
/// The plane through `origin` with the given axes, re-orthonormalised; `None` if
/// degenerate (`Plane::new`, `sketch::plane_new`).
pub fn plane_new(
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> @values.Plane? {
  guard x.normalized() is Some(x) &&
    x.cross(y).normalized() is Some(n) &&
    n.cross(x).normalized() is Some(y) &&
    origin.is_finite() else {
    return None
  }
  Some({ origin, x, y, })
}

///|
/// The plane through `origin` with normal `n` (in-plane axes chosen
/// deterministically; `Plane::from_normal`).
pub fn plane_from_normal(
  origin : @values.Vec3,
  n : @values.Vec3,
) -> @values.Plane? {
  guard n.normalized() is Some(n) else { return None }
  // Horizontal planes keep world X as sketch x; others use the horizontal direction
  // Z × n.
  let cand = if n.dot(@values.vec3_z).abs() > 0.9 {
    @values.vec3_x
  } else {
    @values.vec3_z.cross(n)
  }
  guard (cand - n.scale(cand.dot(n))).normalized() is Some(x) else {
    return None
  }
  plane_new(origin, x, n.cross(x))
}

///|
/// The geometry of a sketch plane. Its constructors are `plane_new` and
/// `plane_from_normal`.
pub trait PlaneGeom {
  /// The same plane seen from its other side: a half turn about the sketch x axis
  /// (y reversed), or about the y axis (x reversed) when the flag (`about_y`) is
  /// true. Still right-handed.
  fn flipped(Self, Bool) -> @values.Plane
  /// The unit normal, `x × y`.
  fn normal(Self) -> @values.Vec3
  /// The point in space at a sketch point.
  fn to_world(Self, @values.Vec2) -> @values.Vec3
  /// The direction in space of a sketch direction.
  fn dir_to_world(Self, @values.Vec2) -> @values.Vec3
  /// The sketch point under a point in space, projected along the normal.
  fn to_local(Self, @values.Vec3) -> @values.Vec2
  /// The sketch direction of a space direction, projected along the normal: its
  /// parts along the plane's two axes.
  fn dir_to_local(Self, @values.Vec3) -> @values.Vec2
  /// Signed distance of a point above the plane (along the normal).
  fn height(Self, @values.Vec3) -> Double
  /// `matches_oriented_face(point, normal, min_alignment, max_height)`: whether a
  /// planar face point and unit normal agree with this oriented plane. Alignment
  /// must exceed `min_alignment`; absolute height may equal `max_height`.
  fn matches_oriented_face(Self, @values.Vec3, @values.Vec3, Double, Double) -> Bool
  /// The plane moved along its normal by a distance.
  fn offset(Self, Double) -> @values.Plane
  /// The plane turned about its normal by an angle (radians, from its x axis
  /// towards its y axis): the same origin and normal.
  fn turned(Self, Double) -> @values.Plane
  /// `intersect_ray(o, dir)`: the intersection of the ray `o + t·dir` with the plane
  /// (`t` may be negative).
  fn intersect_ray(Self, @values.Vec3, @values.Vec3) -> @values.Vec3?
}

///|
pub impl PlaneGeom for @values.Plane with fn flipped(self, about_y) {
  if about_y {
    { ..self, x: -self.x, }
  } else {
    { ..self, y: -self.y, }
  }
}

///|
pub impl PlaneGeom for @values.Plane with fn normal(self) {
  self.x.cross(self.y)
}

///|
pub impl PlaneGeom for @values.Plane with fn to_world(self, p) {
  self.origin + self.x.scale(p.x) + self.y.scale(p.y)
}

///|
pub impl PlaneGeom for @values.Plane with fn dir_to_world(self, d) {
  self.x.scale(d.x) + self.y.scale(d.y)
}

///|
pub impl PlaneGeom for @values.Plane with fn to_local(self, p) {
  self.dir_to_local(p - self.origin)
}

///|
pub impl PlaneGeom for @values.Plane with fn dir_to_local(self, d) {
  { x: d.dot(self.x), y: d.dot(self.y), }
}

///|
pub impl PlaneGeom for @values.Plane with fn height(self, p) {
  (p - self.origin).dot(self.normal())
}

///|
pub impl PlaneGeom for @values.Plane with fn matches_oriented_face(
  self,
  point,
  normal,
  min_alignment,
  max_height,
) {
  normal.dot(self.normal()) > min_alignment &&
  self.height(point).abs() <= max_height
}

///|
pub impl PlaneGeom for @values.Plane with fn offset(self, d) {
  { ..self, origin: self.origin + self.normal().scale(d), }
}

///|
pub impl PlaneGeom for @values.Plane with fn turned(self, angle) {
  let (s, c) = @det.sin_cos(angle)
  {
    origin: self.origin,
    x: self.x.scale(c) + self.y.scale(s),
    y: self.y.scale(c) - self.x.scale(s),
  }
}

///|
pub impl PlaneGeom for @values.Plane with fn intersect_ray(self, o, dir) {
  let n = self.normal()
  let den = dir.dot(n)
  if den.abs() < 1.0e-12 {
    return None
  }
  let t = (self.origin - o).dot(n) / den
  if t.is_finite() {
    Some(o + dir.scale(t))
  } else {
    None
  }
}

///|
/// A flat face's outline from its exact edges: its outward normal, the points of its
/// outline (corners, middles of straight edges), and its round edges as circles (the
/// centre and a point on the rim). A disc or a ring has no points, only circles.
#derive(Eq, Debug)
pub(all) struct FlatOutline {
  /// The face's outward normal.
  normal : @values.Vec3
  /// Its corners and the middles of its straight edges.
  points : Array[@values.Vec3]
  /// Its round edges: each circle's centre and a point on its rim.
  circles : Array[(@values.Vec3, @values.Vec3)]
}

///|
pub impl Default for FlatOutline with fn default() {
  { normal: @values.vec3_zero, points: [], circles: [], }
}

///|
/// The face's plane, through one of its outline's points or circle centres.
pub fn FlatOutline::plane(self : FlatOutline) -> @values.Plane? {
  match self.anchor() {
    Some(at) => plane_from_normal(at, self.normal)
    None => None
  }
}

///|
/// The box the outline covers in `plane`'s coordinates, seen along its normal: its
/// points, and each circle as far as its radius reaches along the plane's two axes.
/// Empty with no outline.
pub fn FlatOutline::shadow(self : FlatOutline, plane : @values.Plane) -> Aabb2 {
  let mut area = aabb2_empty
  for p in self.points {
    area = area.add(plane.to_local(p))
  }
  for circle in self.circles {
    let (centre, rim) = circle
    let c = plane.to_local(centre)
    let r = rim.dist(centre)
    area = area
      .add({ x: c.x - r, y: c.y - r, })
      .add({ x: c.x + r, y: c.y + r, })
  }
  area
}

///|
/// A point of the outline: its first point, else its first circle's centre.
pub fn FlatOutline::anchor(self : FlatOutline) -> @values.Vec3? {
  match (self.points, self.circles) {
    ([p, ..], _) => Some(p)
    (_, [(centre, _), ..]) => Some(centre)
    _ => None
  }
}

///|
/// The outline moved by `by`.
pub fn FlatOutline::moved(self : FlatOutline, by : @values.Vec3) -> FlatOutline {
  {
    normal: self.normal,
    points: self.points.map(p => p + by),
    circles: self.circles.map(c => (c.0 + by, c.1 + by)),
  }
}

///|
/// The face made ready to be met flush: its plane and the box its outline covers in
/// it. `None` with no outline or a degenerate normal.
pub fn FlatOutline::flush_target(self : FlatOutline) -> FlushTarget? {
  guard self.plane() is Some(plane) else { return None }
  let shadow = self.shadow(plane)
  if shadow.is_empty() {
    None
  } else {
    Some({ plane, shadow, })
  }
}

///|
/// The centre of the box the outline covers in its own plane: a rectangle's centre, a
/// disc's or a ring's centre. `None` with no outline or a degenerate normal.
pub fn FlatOutline::centre(self : FlatOutline) -> @values.Vec3? {
  guard self.flush_target() is Some({ plane, shadow, }) else { return None }
  let centre = plane.to_world(shadow.center())
  if centre.is_finite() {
    Some(centre)
  } else {
    None
  }
}

///|
/// A flat face made ready to be met flush (Assemble mode's face snap), worked out
/// once: its plane and the box its outline covers in it
/// (`FlatOutline::flush_target`).
#derive(Eq, Debug)
pub(all) struct FlushTarget {
  /// The face's plane, its normal the face's outward normal.
  plane : @values.Plane
  /// The box the face's outline covers in that plane.
  shadow : Aabb2
}

///|
/// How the flat face `moving`, moved on by `by`, comes flush on `target`, which it
/// faces: its signed height above the target's plane and the target's unit normal, so
/// the move `-gap` along that normal puts the two in one plane, facing.
///
/// `None` when the normals are not opposite to within `facing` (the largest `1 + cos`
/// of the angle between them still taken as facing), when the two outlines (round
/// edges included) do not overlap seen along the target's normal, or when `moving` is
/// degenerate (no outline, a zero or non-finite normal).
pub fn flush_gap(
  moving : FlatOutline,
  by : @values.Vec3,
  target : FlushTarget,
  facing : Double,
) -> (Double, @values.Vec3)? {
  let n = target.plane.normal()
  guard moving.normal.normalized() is Some(faces) else { return None }
  if faces.dot(n) > -1.0 + facing {
    return None
  }
  let moved = moving.moved(by)
  if !moved.shadow(target.plane).meets(target.shadow) {
    return None
  }
  guard moved.anchor() is Some(at) else { return None }
  let gap = target.plane.height(at)
  if gap.is_finite() {
    Some((gap, n))
  } else {
    None
  }
}

///|
/// The gap between a plane that runs on for ever (through `point`, facing the unit
/// `normal`) and a shape given as triangles (a segment is `(a, b, b)`, a point
/// `(p, p, p)`): 0 where one of them reaches both sides of the plane or has a corner
/// on it, else the height of the nearest corner. Pieces on opposite sides that never
/// meet the plane are not a crossing. Returns the distance, the point on the plane and
/// the point on the shape (the two are one where a triangle crosses). `None` for no
/// triangles, a corner that isn't finite, or a point on the plane that isn't.
pub fn gap_to_plane(
  point : @values.Vec3,
  normal : @values.Vec3,
  triangles : Iter[(@values.Vec3, @values.Vec3, @values.Vec3)],
) -> (Double, @values.Vec3, @values.Vec3)? {
  let mut nearest : (Double, @values.Vec3)? = None
  let mut crossing : @values.Vec3? = None
  for triangle in triangles {
    let (a, b, c) = triangle
    let ha = (a - point).dot(normal)
    let hb = (b - point).dot(normal)
    let hc = (c - point).dot(normal)
    for corner in [(a, ha), (b, hb), (c, hc)] {
      let (v, h) = corner
      if !h.is_finite() {
        return None
      }
      match nearest {
        Some((best, _)) if !(h.abs() < best.abs()) => ()
        _ => nearest = Some((h, v))
      }
    }
    for side in [(a, ha, b, hb), (b, hb, c, hc), (c, hc, a, ha)] {
      let (p, hp, q, hq) = side
      if crossing is None && ((hp < 0.0 && hq > 0.0) || (hp > 0.0 && hq < 0.0)) {
        // Heights of opposite signs near the largest double can overflow their
        // difference; halved, it can't.
        let span = hp - hq
        let t = if span.is_finite() {
          hp / span
        } else {
          hp * 0.5 / (hp * 0.5 - hq * 0.5)
        }
        crossing = Some(p + (q - p).scale(t))
      }
    }
  }
  guard nearest is Some((h, v)) else { return None }
  if crossing is Some(x) {
    return if x.is_finite() { Some((0.0, x, x)) } else { None }
  }
  foot_on_plane(normal, h, v)
}

///|
/// The answer for a point `v` of a shape at height `h` above a plane: the distance,
/// its foot on the plane and the point; `None` for a foot that is not finite.
fn foot_on_plane(
  normal : @values.Vec3,
  h : Double,
  v : @values.Vec3,
) -> (Double, @values.Vec3, @values.Vec3)? {
  let on_plane = v - normal.scale(h)
  if on_plane.is_finite() {
    Some((h.abs(), on_plane, v))
  } else {
    None
  }
}

///|
/// Whether two cutting planes, each a point on it and its unit normal, are one cut as
/// stored: the points within 1e-9 of each other, relative to how far from the origin
/// they lie, and the normals within 1e-9. Planes copied from one another, or read back
/// from a saved number, are; the same plane through another of its points is not.
pub fn same_cut(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
) -> Bool {
  let tol = 1.0e-9 * (1.0 + a.0.len().fmax(b.0.len()))
  (a.0 - b.0).len() <= tol && (a.1 - b.1).len() <= 1.0e-9
}

///|
/// The point of a shape given as points (its corners, or samples along it) farthest
/// from a plane that runs on for ever (through `point`, facing the unit `normal`), on
/// either side. Returns the distance, the point on the plane and the point on the
/// shape. `None` for no points or one that isn't finite, a distance past the largest
/// double, or a point on the plane past it. A point whose coordinates differ from the
/// plane's point by more than the largest double still gives its distance where that is
/// a double (`height_above`).
pub fn farthest_from_plane(
  point : @values.Vec3,
  normal : @values.Vec3,
  points : Iter[@values.Vec3],
) -> (Double, @values.Vec3, @values.Vec3)? {
  let mut farthest : (Double, @values.Vec3)? = None
  for v in points {
    let h = height_above(point, normal, v)
    if !h.is_finite() {
      return None
    }
    match farthest {
      Some((best, _)) if !(h.abs() > best.abs()) => ()
      _ => farthest = Some((h, v))
    }
  }
  guard farthest is Some((h, v)) else { return None }
  foot_on_plane(normal, h, v)
}

///|
/// The height of `v` above the plane through `point` facing the unit `normal`,
/// `(v - point) . normal`, worked on quarters: each `v / 4 - point / 4` is at most half
/// the largest double for any two finite points (where `v - point` can pass it), and
/// with a unit normal every partial sum of the products stays under it, so nothing
/// overflows before the last product by 4. Quartering and the product by 4 are exact,
/// so the height is the plain one's bit for bit wherever that is finite and nothing in
/// it is subnormal.
fn height_above(
  point : @values.Vec3,
  normal : @values.Vec3,
  v : @values.Vec3,
) -> Double {
  let quarter = (a : Double, b : Double) => a * 0.25 - b * 0.25
  let h = quarter(v.x, point.x) * normal.x +
    quarter(v.y, point.y) * normal.y +
    quarter(v.z, point.z) * normal.z
  h * 4.0
}

///|
/// `farthest_from_plane` of a surface inside the box `bounds` (its least and greatest
/// corners) that reaches from level `low` to level `high` (`levels`) along `normal`,
/// searched on the surface itself (`closest`, as in `lowest_point`). `None` where the
/// search finds no point at the farther level.
pub fn farthest_from_plane_in_box(
  point : @values.Vec3,
  normal : @values.Vec3,
  bounds : (@values.Vec3, @values.Vec3),
  levels : (Double, Double),
  closest : (@values.Vec3) -> @values.Vec3?,
) -> (Double, @values.Vec3, @values.Vec3)? {
  let (low, high) = levels
  let far = if high.abs() >= low.abs() { high } else { low }
  // The farthest point is the one nearest a plane through that level, facing back.
  let toward = if far < 0.0 { normal } else { -normal }
  let through = point + normal.scale(far)
  guard lowest_point_in_box(through, toward, bounds, 0.0, closest) is Some(x) else {
    return None
  }
  farthest_from_plane(point, normal, Iter::singleton(x))
}

///|
/// The gap to a plane of a connected shape that reaches from level `low` to level
/// `high` along the plane's normal, and the side it stands on (1 above, -1 below).
/// `(0, 0)` where the reach spans the plane.
pub fn gap_of_levels(low : Double, high : Double) -> (Double, Double) {
  if low > 0.0 {
    (low, 1.0)
  } else if high < 0.0 {
    (-high, -1.0)
  } else {
    (0.0, 0.0)
  }
}

///|
/// The point of a surface nearest a plane, where the surface is known to come down to
/// `level` above it (`normal` faces the surface's side). `closest` gives the surface's
/// nearest point to a point in space: asked from far behind the plane, under the best
/// point so far, it steps down to the surface's lowest point. Starts at `start`, a
/// point of the surface, and returns the lowest point reached.
pub fn lowest_point(
  point : @values.Vec3,
  normal : @values.Vec3,
  start : @values.Vec3,
  level : Double,
  closest : (@values.Vec3) -> @values.Vec3?,
) -> @values.Vec3 {
  let height = (v : @values.Vec3) => (v - point).dot(normal)
  let mut x = start
  for _ in 0..<32 {
    if height(x) - level <= 1.0e-9 {
      break
    }
    match closest(x - normal.scale(height(x) + BEHIND)) {
      Some(next) if height(next) < height(x) => x = next
      _ => break
    }
  }
  x
}

///|
/// Far enough behind a plane (mm) that the step across a surface is small beside the
/// step down.
const BEHIND : Double = 1.0e4

///|
/// Points to search a surface from: the middle and the corners of the box
/// `min`..`max` round it.
fn seeds(min : @values.Vec3, max : @values.Vec3) -> Array[@values.Vec3] {
  let corner = (x : @values.Vec3, y : @values.Vec3, z : @values.Vec3) => {
    @values.vec3(x.x, y.y, z.z)
  }
  [
    (min + max).scale(0.5),
    min,
    max,
    corner(max, min, min),
    corner(min, max, min),
    corner(min, min, max),
    corner(max, max, min),
    corner(max, min, max),
    corner(min, max, max),
  ]
}

///|
/// `lowest_point` of a surface inside the box `bounds` (its least and greatest
/// corners), started from below the box's middle and then its corners until one search
/// comes down to `level`. `None` where none does.
pub fn lowest_point_in_box(
  point : @values.Vec3,
  normal : @values.Vec3,
  bounds : (@values.Vec3, @values.Vec3),
  level : Double,
  closest : (@values.Vec3) -> @values.Vec3?,
) -> @values.Vec3? {
  let height = (v : @values.Vec3) => (v - point).dot(normal)
  for seed in seeds(bounds.0, bounds.1) {
    guard closest(seed - normal.scale(height(seed) + BEHIND)) is Some(start) else {
      continue
    }
    let x = lowest_point(point, normal, start, level, closest)
    if (height(x) - level).abs() <= 1.0e-6 {
      return Some(x)
    }
  }
  None
}

///|
/// `point_on_both` for a surface inside the box `bounds` (its least and greatest
/// corners), started under the box's middle and then its corners until one search
/// meets. `None` where none does.
pub fn point_on_both_in_box(
  point : @values.Vec3,
  normal : @values.Vec3,
  bounds : (@values.Vec3, @values.Vec3),
  closest : (@values.Vec3) -> @values.Vec3?,
) -> @values.Vec3? {
  let height = (v : @values.Vec3) => (v - point).dot(normal)
  for seed in seeds(bounds.0, bounds.1) {
    let start = seed - normal.scale(height(seed))
    if point_on_both(point, normal, start, closest) is Some(x) {
      return Some(x)
    }
  }
  None
}

///|
/// A point of a surface that lies on a plane, near `start`: the surface's nearest
/// point (`closest`) and the plane's are taken in turn until they are one. `None` where
/// they don't come together.
pub fn point_on_both(
  point : @values.Vec3,
  normal : @values.Vec3,
  start : @values.Vec3,
  closest : (@values.Vec3) -> @values.Vec3?,
) -> @values.Vec3? {
  let mut from = start
  for _ in 0..<32 {
    guard closest(from) is Some(on_surface) else { return None }
    let h = (on_surface - point).dot(normal)
    if h.abs() <= 1.0e-7 {
      return Some(on_surface)
    }
    from = on_surface - normal.scale(h)
  }
  None
}

///|
/// How a flat face is carried onto a target plane (Replace Face with a plane target).
#derive(Eq, Debug)
pub(all) enum FaceOntoPlane {
  /// The target is parallel to the face: move the face this far along its normal.
  Offset(Double)
  /// The target is at an angle: turn the face by `angle` radians (under a quarter
  /// turn) about the unit `axis` through `origin` (right-handed; the point of the face
  /// that was given), then move it by `translate`, along the face's new normal.
  Turn(
    origin~ : @values.Vec3,
    axis~ : @values.Vec3,
    angle~ : Double,
    translate~ : @values.Vec3,
  )
}

///|
/// The motion that puts the flat face through `at`, with unit normal `normal`, onto
/// `target`.
///
/// A target within 1e-9 of parallel (either way round) gives `Offset`. Any other gives
/// `Turn`: the face turns about `at` by the smaller angle that makes it parallel to the
/// target, so it keeps facing out of its body, then moves along its new normal onto the
/// target. `None` for a zero normal.
pub fn face_onto_plane(
  at : @values.Vec3,
  normal : @values.Vec3,
  target : @values.Plane,
) -> FaceOntoPlane? {
  let tn = target.normal()
  if normal.dot(tn).abs() >= 1.0 - 1.0e-9 {
    return Some(Offset((target.origin - at).dot(normal)))
  }
  guard normal.normalized() is Some(n) else { return None }
  let along = n.dot(tn)
  // The target's side that the face already faces: a turn under a quarter turn.
  let to = if along < 0.0 { -tn } else { tn }
  let across = n.cross(to)
  guard across.normalized() is Some(axis) else { return None }
  let angle = @det.atan2(across.length(), n.dot(to))
  Some(
    Turn(
      origin=at,
      axis~,
      angle~,
      translate=to.scale((target.origin - at).dot(to)),
    ),
  )
}
