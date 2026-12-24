// `aabb2.rs`: a box in the plane, the 2D `Aabb3`.

///|
/// Axis-aligned box in the plane; `aabb2_empty` (low +∞, high −∞) holds
/// nothing. A value: `add` answers with the grown box.
#derive(Eq, Debug, ToJson)
pub(all) struct Aabb2 {
  /// The least corner.
  min : @values.Vec2
  /// The greatest corner.
  max : @values.Vec2
}

///|
/// The box that holds nothing.
pub let aabb2_empty : Aabb2 = {
  min: { x: @double.infinity, y: @double.infinity, },
  max: { x: @double.neg_infinity, y: @double.neg_infinity, },
}

///|
pub impl Default for Aabb2 with fn default() {
  aabb2_empty
}

///|
/// Unknown fields are refused, as in the original.
pub impl @json.FromJson for Aabb2 with fn from_json(json, path) {
  guard json is Object(fields) &&
    fields.length() == 2 &&
    json is { "min": min, "max": max, .. } else {
    raise @json.JsonDecodeError((path, "expected min and max alone"))
  }
  {
    min: @json.FromJson::from_json(min, path.add_key("min")),
    max: @json.FromJson::from_json(max, path.add_key("max")),
  }
}

///|
/// Whether it holds nothing.
pub fn Aabb2::is_empty(self : Aabb2) -> Bool {
  !(self.min.x <= self.max.x && self.min.y <= self.max.y)
}

///|
/// Grown to hold `p`; a point that is not finite is skipped.
pub fn Aabb2::add(self : Aabb2, p : @values.Vec2) -> Aabb2 {
  if p.is_finite() {
    { min: min2(self.min, p), max: max2(self.max, p), }
  } else {
    self
  }
}

///|
/// Grown to hold every finite point of `points`.
pub fn Aabb2::add_all(self : Aabb2, points : Iter[@values.Vec2]) -> Aabb2 {
  let mut b = self
  for p in points {
    b = b.add(p)
  }
  b
}

///|
/// The box around the finite points (non-finite ones are skipped).
pub fn Aabb2::from_iter(points : Iter[@values.Vec2]) -> Aabb2 {
  aabb2_empty.add_all(points)
}

///|
/// The smaller of each coordinate.
fn min2(a : @values.Vec2, b : @values.Vec2) -> @values.Vec2 {
  { x: a.x.fmin(b.x), y: a.y.fmin(b.y), }
}

///|
/// The larger of each coordinate.
fn max2(a : @values.Vec2, b : @values.Vec2) -> @values.Vec2 {
  { x: a.x.fmax(b.x), y: a.y.fmax(b.y), }
}

///|
/// The box that holds both.
pub fn Aabb2::union(self : Aabb2, o : Aabb2) -> Aabb2 {
  if self.is_empty() {
    return o
  }
  if o.is_empty() {
    return self
  }
  { min: min2(self.min, o.min), max: max2(self.max, o.max), }
}

///|
/// Its middle; the origin for an empty box.
pub fn Aabb2::center(self : Aabb2) -> @values.Vec2 {
  if self.is_empty() {
    @values.vec2_zero
  } else {
    (self.min + self.max).scale(0.5)
  }
}

///|
/// Its sides, nothing for an empty box.
pub fn Aabb2::size(self : Aabb2) -> @values.Vec2 {
  if self.is_empty() {
    @values.vec2_zero
  } else {
    self.max - self.min
  }
}

///|
/// The length of its diagonal.
pub fn Aabb2::diagonal(self : Aabb2) -> Double {
  self.size().len()
}

///|
/// The box grown by `by` on every side; an empty box stays empty.
pub fn Aabb2::inflated(self : Aabb2, by : Double) -> Aabb2 {
  if self.is_empty() {
    return self
  }
  let d = @values.vec2(by, by)
  { min: self.min - d, max: self.max + d, }
}

///|
/// Whether `p` lies in the box, its sides included (never in an empty box,
/// never for NaN).
pub fn Aabb2::contains(self : Aabb2, p : @values.Vec2) -> Bool {
  p.x >= self.min.x &&
  p.y >= self.min.y &&
  p.x <= self.max.x &&
  p.y <= self.max.y
}

///|
/// The box both hold: empty when they do not meet.
pub fn Aabb2::intersection(self : Aabb2, o : Aabb2) -> Aabb2 {
  { min: max2(self.min, o.min), max: min2(self.max, o.max), }
}

///|
/// Whether the two boxes share a point (never when either is empty).
pub fn Aabb2::meets(self : Aabb2, o : Aabb2) -> Bool {
  self.min.x <= o.max.x &&
  o.min.x <= self.max.x &&
  self.min.y <= o.max.y &&
  o.min.y <= self.max.y
}

///|
/// Whether the two boxes share some area, not only an edge or a corner (never
/// when either is empty).
pub fn Aabb2::overlaps(self : Aabb2, o : Aabb2) -> Bool {
  self.min.x < o.max.x &&
  o.min.x < self.max.x &&
  self.min.y < o.max.y &&
  o.min.y < self.max.y
}

///|
/// How far `p` is from the box: 0 on or in it; +∞ for an empty box or a point
/// that is not finite.
pub fn Aabb2::distance_to(self : Aabb2, p : @values.Vec2) -> Double {
  if self.is_empty() || !p.is_finite() {
    return @double.infinity
  }
  let dx = (self.min.x - p.x).fmax(p.x - self.max.x).fmax(0.0)
  let dy = (self.min.y - p.y).fmax(p.y - self.max.y).fmax(0.0)
  @values.vec2(dx, dy).len()
}

///|
/// The box of `size` centred on `centre`, shrunk evenly (never grown) until it
/// fits inside `limit`, as a picture is placed on a sheet. `None` unless
/// `centre` is finite and `size`, `limit` and the box are finite and above zero
/// on both axes.
pub fn Aabb2::centred_within(
  centre : @values.Vec2,
  size : @values.Vec2,
  limit : @values.Vec2,
) -> Aabb2? {
  let positive = (v : @values.Vec2) => v.is_finite() && v.x > 0.0 && v.y > 0.0
  if !centre.is_finite() || !positive(size) || !positive(limit) {
    return None
  }
  let fit = (limit.x / size.x).fmin(limit.y / size.y).fmin(1.0)
  let half = size.scale(fit * 0.5)
  if positive(half) {
    Some({ min: centre - half, max: centre + half, })
  } else {
    None
  }
}

///|
/// Where `p` sits in the box: (0, 0) at `min`, (1, 1) at `max`, each side taken
/// as at least 1e-9 long so a flat box still divides.
pub fn Aabb2::relative(self : Aabb2, p : @values.Vec2) -> @values.Vec2 {
  {
    x: (p.x - self.min.x) / (self.max.x - self.min.x).fmax(1.0e-9),
    y: (p.y - self.min.y) / (self.max.y - self.min.y).fmax(1.0e-9),
  }
}
