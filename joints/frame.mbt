// Placements as 4×4 matrices. Ported from `crates/doc/src/assembly.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{any_perp, cross, dot, len, normalized}

///|
/// A 4×4 matrix by its columns, one after the other: the three axes, then the origin.
#derive(Eq, Debug)
pub struct Mat {
  cells : FixedArray[Double]
}

///|
pub fn Mat::identity() -> Mat {
  Mat::of(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0)
}

///|
/// The axes x, y and z, then the origin.
fn Mat::of(
  xx : Double,
  xy : Double,
  xz : Double,
  yx : Double,
  yy : Double,
  yz : Double,
  zx : Double,
  zy : Double,
  zz : Double,
  ox : Double,
  oy : Double,
  oz : Double,
) -> Mat {
  { cells: [xx, xy, xz, 0, yx, yy, yz, 0, zx, zy, zz, 0, ox, oy, oz, 1], }
}

///|
/// Four columns of four numbers, `None` for anything else.
pub fn Mat::from_columns(columns : ArrayView[Array[Double]]) -> Mat? {
  guard columns.length() == 4 && columns.all(c => c.length() == 4) else {
    return None
  }
  Some({ cells: FixedArray::makei(16, i => columns[i / 4][i % 4]), })
}

///|
pub fn Mat::columns(self : Mat) -> Array[Array[Double]] {
  Array::makei(4, c => Array::makei(4, r => self.at(c, r)))
}

///|
/// Row `r` of column `c`.
fn Mat::at(self : Mat, c : Int32, r : Int32) -> Double {
  self.cells[c * 4 + r]
}

///|
/// The matrix with the first three rows of column 3 given.
fn Mat::moved_to(self : Mat, x : Double, y : Double, z : Double) -> Mat {
  let cells = self.cells.copy()
  cells[12] = x
  cells[13] = y
  cells[14] = z
  { cells, }
}

///|
/// `b`, then `self` (`mat_mul`).
pub fn Mat::times(self : Mat, b : Mat) -> Mat {
  let (a, b) = (self.cells, b.cells)
  let out = FixedArray::make(16, 0.0)
  for c in 0..<4 {
    let (b0, b1, b2, b3) = (b[c * 4], b[c * 4 + 1], b[c * 4 + 2], b[c * 4 + 3])
    for r in 0..<4 {
      // Rust's sum starts from -0.
      out[c * 4 + r] = -0.0 +
        a[r] * b0 +
        a[4 + r] * b1 +
        a[8 + r] * b2 +
        a[12 + r] * b3
    }
  }
  { cells: out, }
}

///|
pub fn Mat::point(self : Mat, p : @values.Vec3) -> @values.Vec3 {
  let m = self.cells
  @values.vec3(
    m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12],
    m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
    m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14],
  )
}

///|
pub fn Mat::vector(self : Mat, v : @values.Vec3) -> @values.Vec3 {
  let m = self.cells
  @values.vec3(
    m[0] * v.x + m[4] * v.y + m[8] * v.z,
    m[1] * v.x + m[5] * v.y + m[9] * v.z,
    m[2] * v.x + m[6] * v.y + m[10] * v.z,
  )
}

///|
/// The first three rows of column `c`: an axis, or for 3 the origin.
pub fn Mat::axis(self : Mat, c : Int32) -> @values.Vec3 {
  @values.vec3(self.at(c, 0), self.at(c, 1), self.at(c, 2))
}

///|
/// The inverse of an affine transform (`mat_inverse`), `None` for a flattened one.
pub fn Mat::inverse(self : Mat) -> Mat? {
  let det = self.axis(0).dot(self.axis(1).cross(self.axis(2)))
  if det.abs() < 1.0e-14 || !@values.is_finite(det) {
    return None
  }
  let others = (i : Int32) => {
    match i {
      0 => (1, 2)
      1 => (0, 2)
      _ => (0, 1)
    }
  }
  let cells = FixedArray::make(16, 0.0)
  for c in 0..<3 {
    for r in 0..<3 {
      // Cofactor of (c, r) / det.
      let (r0, r1) = others(c)
      let (c0, c1) = others(r)
      let minor = self.at(c0, r0) * self.at(c1, r1) -
        self.at(c1, r0) * self.at(c0, r1)
      let sign = if (r + c) % 2 == 0 { 1.0 } else { -1.0 }
      cells[c * 4 + r] = sign * minor / det
    }
  }
  cells[15] = 1.0
  let out : Mat = { cells, }
  let t = out.vector(self.axis(3))
  Some(out.moved_to(-t.x, -t.y, -t.z))
}

///|
/// How far the three axes are from orthonormal (`rotation_deviation`).
fn Mat::deviation(self : Mat) -> Double {
  if !self.cells.all(@values.is_finite) {
    return @double.infinity
  }
  let axes = [self.axis(0), self.axis(1), self.axis(2)]
  let lengths = axes.map(a => a.dot(a).sqrt())
  if lengths.any(l => !@values.is_finite(l) || l <= 0.0) {
    return @double.infinity
  }
  let mut worst = 0.0
  for l in lengths {
    worst = fmax(worst, (l - 1.0).abs())
  }
  for pair in [(0, 1), (0, 2), (1, 2)] {
    let (i, j) = pair
    worst = fmax(
      worst,
      (axes[i].dot(axes[j]) / (lengths[i] * lengths[j])).abs(),
    )
  }
  worst
}

///|
/// The most a rotation may deviate and still be taken for one.
const ROTATION_TOLERANCE : Double = 1.0e-5

///|
/// Below this a rotation is left as it is.
const ROTATION_EXACT : Double = 1.0e-13

///|
/// Whether it is a placement an occurrence may have: finite, a rotation that does not
/// mirror and a translation within 1e9 mm.
pub fn Mat::is_placement(self : Mat) -> Bool {
  let m = self.cells
  m.all(@values.is_finite) &&
  m[12].abs() <= 1.0e9 &&
  m[13].abs() <= 1.0e9 &&
  m[14].abs() <= 1.0e9 &&
  self.deviation() < ROTATION_TOLERANCE &&
  self.axis(0).cross(self.axis(1)).dot(self.axis(2)) > 0.0 &&
  m[3].abs() < 1.0e-9 &&
  m[7].abs() < 1.0e-9 &&
  m[11].abs() < 1.0e-9 &&
  (m[15] - 1.0).abs() < 1.0e-9
}

///|
/// Whether it is one but for the rounding of a product of `placements` of them.
fn Mat::is_composed_placement(self : Mat, placements : Int32) -> Bool {
  let n = if placements < 1 { 1 } else { placements }
  self.deviation() < ROTATION_TOLERANCE * n.to_double() * 1.01 &&
  self.exact() is Some(_)
}

///|
/// With the nearest exact rotation, when that is a placement (`exact_placement`).
pub fn Mat::exact(self : Mat) -> Mat? {
  guard self.nearest_rotation() is Some(rotation) else { return None }
  let cells = self.cells.copy()
  for c in 0..<3 {
    for r in 0..<3 {
      cells[c * 4 + r] = rotation[c * 3 + r]
    }
  }
  let out : Mat = { cells, }
  if out.is_placement() {
    Some(out)
  } else {
    None
  }
}

///|
/// The rotation nearest to the axes (`nearest_rotation`): the Newton iteration
/// `R <- (R + R^-T) / 2`.
fn Mat::nearest_rotation(self : Mat) -> FixedArray[Double]? {
  let mut r = FixedArray::makei(9, i => self.at(i / 3, i % 3))
  let o = self.axis(3)
  if self.deviation() < ROTATION_EXACT &&
    o.x.abs() < 1.0e-9 &&
    o.y.abs() < 1.0e-9 &&
    o.z.abs() < 1.0e-9 {
    return Some(r)
  }
  for _ in 0..<100 {
    guard inverse3(r) is Some(inverse) else { return None }
    let now = r
    let next = FixedArray::makei(9, i => {
      0.5 * (now[i] + inverse[i % 3 * 3 + i / 3])
    })
    let mut change = 0.0
    for i, v in next {
      change = fmax(change, (v - now[i]).abs())
    }
    r = next
    if !r.all(@values.is_finite) {
      return None
    }
    if change < 1.0e-15 {
      break
    }
  }
  Some(r)
}

///|
/// The inverse of a 3×3 matrix, `None` for a singular one.
fn inverse3(a : FixedArray[Double]) -> FixedArray[Double]? {
  let cofactor = (r : Int32, c : Int32) => {
    let (r0, r1) = ((r + 1) % 3, (r + 2) % 3)
    let (c0, c1) = ((c + 1) % 3, (c + 2) % 3)
    a[r0 * 3 + c0] * a[r1 * 3 + c1] - a[r0 * 3 + c1] * a[r1 * 3 + c0]
  }
  let det = a[0] * cofactor(0, 0) +
    a[1] * cofactor(0, 1) +
    a[2] * cofactor(0, 2)
  if !@values.is_finite(det) || det == 0.0 {
    return None
  }
  Some(FixedArray::makei(9, i => cofactor(i % 3, i / 3) / det))
}

///|
/// A frame at `o` with `z` and, laid square to it, `x`: with `strict_x` none when `x` gives
/// no direction, else one chosen from `z` alone (`frame_with_x_policy`).
pub fn frame(
  o : @values.Vec3,
  z : @values.Vec3,
  x : @values.Vec3?,
  strict_x~ : Bool = false,
) -> Mat? {
  guard z.normalized() is Some(z) else { return None }
  let laid = match x {
    Some(x) => (x - z.scale(x.dot(z))).normalized()
    None => None
  }
  let x = match laid {
    Some(x) => x
    None if strict_x => return None
    None => z.any_perp()
  }
  guard z.cross(x).normalized() is Some(y) else { return None }
  Some(Mat::of(x.x, x.y, x.z, y.x, y.y, y.z, z.x, z.y, z.z, o.x, o.y, o.z))
}

///|
fn rot_z(a : Double) -> Mat {
  let (s, c) = @det.sin_cos(a)
  Mat::of(c, s, 0, -s, c, 0, 0, 0, 1, 0, 0, 0)
}

///|
fn rot_x(a : Double) -> Mat {
  let (s, c) = @det.sin_cos(a)
  Mat::of(1, 0, 0, 0, c, s, 0, -s, c, 0, 0, 0)
}

///|
fn rot_y(a : Double) -> Mat {
  let (s, c) = @det.sin_cos(a)
  Mat::of(c, 0, -s, 0, 1, 0, s, 0, c, 0, 0, 0)
}

///|
fn shift(x : Double, y : Double, z : Double) -> Mat {
  Mat::identity().moved_to(x, y, z)
}

///|
/// How far two placements differ: mm, and radians.
pub fn mismatch(a : Mat, b : Mat) -> (Double, Double) {
  let t = (a.axis(3) - b.axis(3)).len()
  // Both the cosine and the sine: the cosine alone loses small angles to rounding.
  let c = (i : Int32, k : Int32) => {
    -0.0 +
    a.at(i, 0) * b.at(k, 0) +
    a.at(i, 1) * b.at(k, 1) +
    a.at(i, 2) * b.at(k, 2)
  }
  let sin2 = @values.vec3(
    c(1, 2) - c(2, 1),
    c(2, 0) - c(0, 2),
    c(0, 1) - c(1, 0),
  ).len()
  (t, @det.atan2(sin2, c(0, 0) + c(1, 1) + c(2, 2) - 1.0))
}

///|
/// Rust's `f64::max`: the operand that is a number when the other is NaN.
fn fmax(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Rust's `f64::min`.
fn fmin(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Rust's `f64::rem_euclid`.
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b.abs()
  } else {
    r
  }
}
