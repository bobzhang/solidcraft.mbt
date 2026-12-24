// `box2.rs`: a box in the plane that grows round points.

///|
/// A box in the plane, grown round finite points; empty (its least corner above
/// its greatest) until it holds one. A value: `add` answers with the grown box.
#derive(Eq, Debug)
pub(all) struct Box2 {
  /// The least corner.
  min : @values.Vec2
  /// The greatest corner.
  max : @values.Vec2
}

///|
/// The box that holds nothing.
pub let box2_empty : Box2 = {
  min: { x: @double.infinity, y: @double.infinity, },
  max: { x: @double.neg_infinity, y: @double.neg_infinity, },
}

///|
/// Whether it holds nothing.
pub fn Box2::is_empty(self : Box2) -> Bool {
  !(self.min.x <= self.max.x && self.min.y <= self.max.y)
}

///|
/// Grown to hold `p`; a point that is not finite is left out.
pub fn Box2::add(self : Box2, p : @values.Vec2) -> Box2 {
  if p.is_finite() {
    { min: min2(self.min, p), max: max2(self.max, p), }
  } else {
    self
  }
}

///|
/// The box around the finite points.
pub fn Box2::from_iter(points : Iter[@values.Vec2]) -> Box2 {
  let mut b = box2_empty
  for p in points {
    b = b.add(p)
  }
  b
}

///|
/// The box that holds both.
pub fn Box2::union(self : Box2, o : Box2) -> Box2 {
  if self.is_empty() {
    return o
  }
  if o.is_empty() {
    return self
  }
  { min: min2(self.min, o.min), max: max2(self.max, o.max), }
}

///|
/// Its sides, nothing for an empty box.
pub fn Box2::size(self : Box2) -> @values.Vec2 {
  if self.is_empty() {
    @values.vec2_zero
  } else {
    self.max - self.min
  }
}

///|
/// The length of its diagonal.
pub fn Box2::diagonal(self : Box2) -> Double {
  self.size().len()
}

///|
/// Grown by `by` every way; an empty box stays empty.
pub fn Box2::inflated(self : Box2, by : Double) -> Box2 {
  if self.is_empty() {
    return self
  }
  let d = @values.vec2(by, by)
  { min: self.min - d, max: self.max + d, }
}

///|
/// Whether the two boxes share a point.
pub fn Box2::meets(self : Box2, o : Box2) -> Bool {
  self.min.x <= o.max.x &&
  o.min.x <= self.max.x &&
  self.min.y <= o.max.y &&
  o.min.y <= self.max.y
}
