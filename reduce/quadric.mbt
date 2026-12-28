// Ported from solidcore-faceted's mesh_reduce/quadric.rs: how far a point is from the planes of
// some triangles, squared and weighted with their areas (Garland and Heckbert, "Surface
// Simplification Using Quadric Error Metrics", 1997).

///|
/// The upper half of a symmetric matrix: xx, xy, xz, xw, yy, yz, yw, zz, zw, ww.
type Quadric = FixedArray[Double]

///|
fn no_quadric() -> Quadric {
  FixedArray::make(10, 0.0)
}

///|
/// The least number with all its digits.
const LEAST_NORMAL : Double = 2.2250738585072014e-308

///|
fn quadric(a : Vec3, b : Vec3, c : Vec3) -> Quadric? {
  let n = (b - a).cross(c - a)
  let length = @det.hypot(@det.hypot(n.x, n.y), n.z)
  let area = length * 0.5
  if !@values.is_finite(length) || !(area >= LEAST_NORMAL) {
    return None
  }
  let (x, y, z) = (n.x / length, n.y / length, n.z / length)
  let d = -(x * a.x + y * a.y + z * a.z)
  let q : Quadric = [
    area * x * x,
    area * x * y,
    area * x * z,
    area * x * d,
    area * y * y,
    area * y * z,
    area * y * d,
    area * z * z,
    area * z * d,
    area * d * d,
  ]
  if all_finite(q) {
    Some(q)
  } else {
    None
  }
}

///|
fn all_finite(q : Quadric) -> Bool {
  for x in q {
    if !@values.is_finite(x) {
      return false
    }
  }
  true
}

///|
fn sum_of(a : Quadric, b : Quadric) -> Quadric? {
  let out = FixedArray::makei(10, i => a[i] + b[i])
  if all_finite(out) {
    Some(out)
  } else {
    None
  }
}

///|
/// How bad the point is for both; less than nothing if that can't be told.
fn cost_at(a : Quadric, b : Quadric, p : Vec3) -> Double {
  let { x, y, z, } = p
  let value = (a[0] + b[0]) * x * x +
    2.0 * (a[1] + b[1]) * x * y +
    2.0 * (a[2] + b[2]) * x * z +
    2.0 * (a[3] + b[3]) * x +
    (a[4] + b[4]) * y * y +
    2.0 * (a[5] + b[5]) * y * z +
    2.0 * (a[6] + b[6]) * y +
    (a[7] + b[7]) * z * z +
    2.0 * (a[8] + b[8]) * z +
    (a[9] + b[9])
  if !@values.is_finite(value) {
    -1.0
  } else if value > 0.0 {
    value
  } else {
    0.0
  }
}
