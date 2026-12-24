// Not a port (see error.mbt): the vector names and small numeric helpers of this package.

///|
extend @values.Vec3 with @geom.Vec3Geom::{any_perp, cross, dist, dot, len}

///|
extend @values.Vec2 with @geom.Vec2Geom::{cross, dot}

///|
const PI : Double = 3.141592653589793

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
const FRAC_1_SQRT_2 : Double = 0.7071067811865476

///|
const TAU : Double = 6.283185307179586

///|
let inf : Double = 1.0 / 0.0

///|
/// A pair of angles that isn't known.
let unknown : @values.Vec2 = { x: 0.0 / 0.0, y: 0.0 / 0.0, }

///|
/// The larger; a NaN on the left is passed over.
fn dmax(a : Double, b : Double) -> Double {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// The smaller; a NaN on the left is passed over.
fn dmin(a : Double, b : Double) -> Double {
  if a < b {
    a
  } else {
    b
  }
}

///|
fn clamp(x : Double, lo : Double, hi : Double) -> Double {
  if x < lo {
    lo
  } else if x > hi {
    hi
  } else {
    x
  }
}

///|
/// The vector over its length; `None` when it has none to speak of.
fn unit(v : @values.Vec3) -> @values.Vec3? {
  let l = v.len()
  if l > 1.0e-300 && l < inf {
    Some(v.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// The unit vector, or z for a vector without a direction.
fn unit_or_z(v : @values.Vec3) -> @values.Vec3 {
  match unit(v) {
    Some(u) => u
    None => @values.vec3_z
  }
}

///|
/// `a + s·b`.
fn along(a : @values.Vec3, s : Double, b : @values.Vec3) -> @values.Vec3 {
  { x: a.x + s * b.x, y: a.y + s * b.y, z: a.z + s * b.z, }
}

///|
/// `x` moved by whole turns to within half a turn of `near`.
fn near_angle(x : Double, near : Double) -> Double {
  x - TAU * ((x - near) / TAU).round()
}

///|
/// Stable merge sort (core's own isn't stable).
fn[T] stable_sort(items : Array[T], order : (T, T) -> Int32) -> Unit {
  let n = items.length()
  let mut from = items.copy()
  let mut to = items.copy()
  let mut width = 1
  while width < n {
    let mut lo = 0
    while lo < n {
      let mid = if n - lo > width { lo + width } else { n }
      let hi = if n - mid > width { mid + width } else { n }
      let mut i = lo
      let mut j = mid
      for k in lo..<hi {
        if i < mid && (j >= hi || order(from[i], from[j]) <= 0) {
          to[k] = from[i]
          i += 1
        } else {
          to[k] = from[j]
          j += 1
        }
      }
      lo = hi
    }
    let swap = from
    from = to
    to = swap
    width = width * 2
  }
  for i in 0..<n {
    items[i] = from[i]
  }
}

///|
/// An axis-aligned box; empty until a point is added.
priv struct Box {
  mut x0 : Double
  mut y0 : Double
  mut z0 : Double
  mut x1 : Double
  mut y1 : Double
  mut z1 : Double
}

///|
fn Box::new() -> Box {
  { x0: inf, y0: inf, z0: inf, x1: -inf, y1: -inf, z1: -inf, }
}

///|
fn Box::add(self : Box, p : @values.Vec3) -> Unit {
  self.x0 = dmin(p.x, self.x0)
  self.y0 = dmin(p.y, self.y0)
  self.z0 = dmin(p.z, self.z0)
  self.x1 = dmax(p.x, self.x1)
  self.y1 = dmax(p.y, self.y1)
  self.z1 = dmax(p.z, self.z1)
}

///|
fn Box::join(self : Box, o : Box) -> Unit {
  self.x0 = dmin(o.x0, self.x0)
  self.y0 = dmin(o.y0, self.y0)
  self.z0 = dmin(o.z0, self.z0)
  self.x1 = dmax(o.x1, self.x1)
  self.y1 = dmax(o.y1, self.y1)
  self.z1 = dmax(o.z1, self.z1)
}

///|
fn Box::meets(self : Box, o : Box, by : Double) -> Bool {
  self.x0 - by <= o.x1 &&
  o.x0 - by <= self.x1 &&
  self.y0 - by <= o.y1 &&
  o.y0 - by <= self.y1 &&
  self.z0 - by <= o.z1 &&
  o.z0 - by <= self.z1
}

///|
fn Box::holds(self : Box, p : @values.Vec3, by : Double) -> Bool {
  p.x >= self.x0 - by &&
  p.x <= self.x1 + by &&
  p.y >= self.y0 - by &&
  p.y <= self.y1 + by &&
  p.z >= self.z0 - by &&
  p.z <= self.z1 + by
}

///|
/// The part both boxes hold, grown by `by`.
fn Box::common(self : Box, o : Box, by : Double) -> Box {
  {
    x0: dmax(self.x0, o.x0) - by,
    y0: dmax(self.y0, o.y0) - by,
    z0: dmax(self.z0, o.z0) - by,
    x1: dmin(self.x1, o.x1) + by,
    y1: dmin(self.y1, o.y1) + by,
    z1: dmin(self.z1, o.z1) + by,
  }
}

///|
fn Box::center(self : Box) -> @values.Vec3 {
  @values.vec3(
    0.5 * (self.x0 + self.x1),
    0.5 * (self.y0 + self.y1),
    0.5 * (self.z0 + self.z1),
  )
}

///|
fn Box::diagonal(self : Box) -> Double {
  if self.x1 < self.x0 {
    return 0.0
  }
  @values.vec3(self.x1 - self.x0, self.y1 - self.y0, self.z1 - self.z0).len()
}
