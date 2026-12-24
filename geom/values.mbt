// `values.rs`: a unit vector and an axis-aligned box in space.

///|
/// A unit vector: length 1 up to rounding. Made only from a vector with a
/// length (`UnitVec3::new`), so a function taking one need not normalise it or
/// handle a zero vector again; its field can be read but not set from outside.
/// It has `Vec3Geom`'s methods (`d.dot(v)`) and `d.vec()` for the vector.
#derive(Eq, Debug)
pub struct UnitVec3(@values.Vec3)

///|
pub let unit_x : UnitVec3 = UnitVec3(@values.vec3_x)

///|
pub let unit_y : UnitVec3 = UnitVec3(@values.vec3_y)

///|
pub let unit_z : UnitVec3 = UnitVec3(@values.vec3_z)

///|
/// `v` scaled to length 1; `None` when it has no length (or is not finite).
pub fn UnitVec3::new(v : @values.Vec3) -> UnitVec3? {
  match v.normalized() {
    Some(u) => Some(UnitVec3(u))
    None => None
  }
}

///|
/// `v` as it is when its length is 1 within a few roundings (a unit vector
/// another kernel gave, kept bit for bit), else `v` scaled to length 1; `None`
/// when it has no length (or is not finite).
pub fn UnitVec3::from_unit(v : @values.Vec3) -> UnitVec3? {
  if v.is_finite() &&
    (v.x * v.x + v.y * v.y + v.z * v.z - 1.0).abs() <= 8.0 * EPSILON {
    Some(UnitVec3(v))
  } else {
    UnitVec3::new(v)
  }
}

///|
pub impl Neg for UnitVec3 with fn neg(self) {
  UnitVec3(-self.0)
}

///|
/// `self * k`, a plain vector.
pub fn UnitVec3::scale(self : UnitVec3, k : Double) -> @values.Vec3 {
  self.0.scale(k)
}

///|
/// Saved as the vector, `[x, y, z]`.
pub impl ToJson for UnitVec3 with fn to_json(self) {
  self.0.to_json()
}

///|
/// Read as a vector, then scaled to length 1.
pub impl @json.FromJson for UnitVec3 with fn from_json(json, path) {
  let v : @values.Vec3 = @json.FromJson::from_json(json, path)
  match UnitVec3::new(v) {
    Some(u) => u
    None =>
      raise @json.JsonDecodeError(
        (path, "a unit vector needs a finite vector with a length"),
      )
  }
}

///|
/// Axis-aligned bounding box. A value: `add` answers with the grown box.
#derive(Eq, Debug, ToJson, FromJson)
pub(all) struct Aabb3 {
  /// The least corner.
  min : @values.Vec3
  /// The greatest corner.
  max : @values.Vec3
}

///|
/// The box of no points: every coordinate's least above its greatest.
pub let aabb3_empty : Aabb3 = {
  min: { x: @double.infinity, y: @double.infinity, z: @double.infinity, },
  max: {
    x: @double.neg_infinity,
    y: @double.neg_infinity,
    z: @double.neg_infinity,
  },
}

///|
pub impl Default for Aabb3 with fn default() {
  aabb3_empty
}

///|
/// Can points of either box reach farther than `tol` inside the other? If one
/// interval contains the other, the pair is retained. Otherwise the width of
/// their overlap bounds the depth through the facing ends.
pub fn Aabb3::may_penetrate(self : Aabb3, other : Aabb3, tol : Double) -> Bool {
  fn shallow(lo_a : Double, hi_a : Double, lo_b : Double, hi_b : Double) {
    lo_a <= lo_b && hi_a <= hi_b && round_up(hi_a - lo_b) <= tol
  }

  fn apart(a0 : Double, a1 : Double, b0 : Double, b1 : Double) {
    shallow(a0, a1, b0, b1) || shallow(b0, b1, a0, a1)
  }

  !(apart(self.min.x, self.max.x, other.min.x, other.max.x) ||
  apart(self.min.y, self.max.y, other.min.y, other.max.y) ||
  apart(self.min.z, self.max.z, other.min.z, other.max.z))
}

///|
/// Whether it holds no point.
pub fn Aabb3::is_empty(self : Aabb3) -> Bool {
  !(self.min.x <= self.max.x &&
  self.min.y <= self.max.y &&
  self.min.z <= self.max.z)
}

///|
/// Grown to hold `p`, a finite point (one that is not finite is skipped).
pub fn Aabb3::add(self : Aabb3, p : @values.Vec3) -> Aabb3 {
  if p.is_finite() {
    { min: self.min.min(p), max: self.max.max(p), }
  } else {
    self
  }
}

///|
/// Grown to hold every finite point of `points`.
pub fn Aabb3::add_all(self : Aabb3, points : Iter[@values.Vec3]) -> Aabb3 {
  let mut b = self
  for p in points {
    b = b.add(p)
  }
  b
}

///|
/// The box around the finite points (non-finite ones are skipped).
pub fn Aabb3::from_iter(points : Iter[@values.Vec3]) -> Aabb3 {
  aabb3_empty.add_all(points)
}

///|
/// The box holding the images under `f` of its eight corners: for an affine `f`
/// (a move, a turn, a mirror), the box of the image of every point of this box.
/// Empty for an empty box.
pub fn Aabb3::image_bounds(
  self : Aabb3,
  f : (@values.Vec3) -> @values.Vec3,
) -> Aabb3 {
  let mut out = aabb3_empty
  if self.is_empty() {
    return out
  }
  let (lo, hi) = (self.min, self.max)
  for x in [lo.x, hi.x] {
    for y in [lo.y, hi.y] {
      for z in [lo.z, hi.z] {
        out = out.add(f({ x, y, z, }))
      }
    }
  }
  out
}

///|
/// The box holding both.
pub fn Aabb3::union(self : Aabb3, o : Aabb3) -> Aabb3 {
  if self.is_empty() {
    return o
  }
  if o.is_empty() {
    return self
  }
  { min: self.min.min(o.min), max: self.max.max(o.max), }
}

///|
/// Its centre; the origin for an empty box.
pub fn Aabb3::center(self : Aabb3) -> @values.Vec3 {
  if self.is_empty() {
    @values.vec3_zero
  } else {
    (self.min + self.max).scale(0.5)
  }
}

///|
/// Its extent along each axis; zero for an empty box.
pub fn Aabb3::size(self : Aabb3) -> @values.Vec3 {
  if self.is_empty() {
    @values.vec3_zero
  } else {
    self.max - self.min
  }
}

///|
/// The length of its diagonal.
pub fn Aabb3::diagonal(self : Aabb3) -> Double {
  self.size().len()
}

///|
/// Which side of a plane holds this box, given its least and greatest signed
/// heights: `true` is the normal's side; a crossing or an uncertain side gives
/// `None`. The ordinary half-space cut counts contact within a billionth of the
/// box scale as lying on the plane. A caller skipping construction must instead
/// supply the fitting and model tolerances (`clearance`) and clear all three
/// margins strictly.
pub fn Aabb3::half_space_side(
  self : Aabb3,
  heights : (Double, Double),
  clearance : (Double, Double)?,
) -> Bool? {
  let (lo, hi) = heights
  if !lo.is_finite() || !hi.is_finite() || lo > hi {
    return None
  }
  let size = self.diagonal()
  let tol = 1.0e-9 * (1.0 + size)
  let (above, below) = match clearance {
    Some((fit, model)) => {
      let positive = (v : Double) => v.is_finite() && v > 0.0
      if !(positive(size) && positive(fit) && positive(model)) {
        return None
      }
      let margin = tol.fmax(fit).fmax(model)
      (lo > margin, hi < -margin)
    }
    None => (lo >= -tol, hi <= tol)
  }
  match (above, below) {
    (true, false) => Some(true)
    (false, true) => Some(false)
    _ => None
  }
}

///|
/// The box grown by `by` on every side; an empty box stays empty.
pub fn Aabb3::inflated(self : Aabb3, by : Double) -> Aabb3 {
  if self.is_empty() {
    return self
  }
  let d = @values.vec3(by, by, by)
  { min: self.min - d, max: self.max + d, }
}

///|
/// Grow every bound outward, including rounding of the expansion.
pub fn Aabb3::inflated_outward(self : Aabb3, by : Double) -> Aabb3 {
  if self.is_empty() || by == 0.0 {
    return self
  }
  let { min, max, } = self.inflated(by)
  let down = @numerics.next_down
  let up = @numerics.next_up
  {
    min: { x: down(min.x), y: down(min.y), z: down(min.z), },
    max: { x: up(max.x), y: up(max.y), z: up(max.z), },
  }
}

///|
/// Whether `p` lies in the box, its sides included (never in an empty box,
/// never for NaN).
pub fn Aabb3::contains(self : Aabb3, p : @values.Vec3) -> Bool {
  p.x >= self.min.x &&
  p.y >= self.min.y &&
  p.z >= self.min.z &&
  p.x <= self.max.x &&
  p.y <= self.max.y &&
  p.z <= self.max.z
}

///|
/// How far `p` lies from the box: 0 in it or on its sides, infinite from an
/// empty box. Not meaningful for a point or box that is not finite.
pub fn Aabb3::distance_to(self : Aabb3, p : @values.Vec3) -> Double {
  (self.min - p).max(p - self.max).max(@values.vec3_zero).len()
}

///|
/// The distance between the two boxes' nearest points: 0 when they meet.
pub fn Aabb3::distance_to_box(self : Aabb3, o : Aabb3) -> Double {
  (self.min - o.max).max(o.min - self.max).max(@values.vec3_zero).len()
}

///|
/// The box both hold: empty when they do not meet.
pub fn Aabb3::intersection(self : Aabb3, o : Aabb3) -> Aabb3 {
  { min: self.min.max(o.min), max: self.max.min(o.max), }
}

///|
/// Whether the two boxes share a point (never when either is empty).
pub fn Aabb3::meets(self : Aabb3, o : Aabb3) -> Bool {
  self.min.x <= o.max.x &&
  o.min.x <= self.max.x &&
  self.min.y <= o.max.y &&
  o.min.y <= self.max.y &&
  self.min.z <= o.max.z &&
  o.min.z <= self.max.z
}
