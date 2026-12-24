///|
fn @values.Vec2::dot(self : @values.Vec2, o : @values.Vec2) -> Double {
  self.x * o.x + self.y * o.y
}

///|
fn @values.Vec2::cross(self : @values.Vec2, o : @values.Vec2) -> Double {
  self.x * o.y - self.y * o.x
}

///|
fn @values.Vec2::finite(self : @values.Vec2) -> Bool {
  @values.is_finite(self.x) && @values.is_finite(self.y)
}

///|
fn distance(a : @values.Vec2, b : @values.Vec2) -> Double {
  let d = a - b
  @det.hypot(d.x, d.y)
}

///|
/// The larger, or the one that is a number.
fn fmax(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// The smaller, or the one that is a number.
fn fmin(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}
