// Ported from solidcore-faceted's mesh_reduce.rs and mesh_reduce/collision.rs: which side of a line
// or a plane a point is on, exactly.

///|
/// The numbers are too large or too small to tell.
priv suberror Unsure {
  Unsure
}

///|
/// A sum of doubles that don't overlap, the least first: an exact number. Its sign is its last
/// term's.
type Sum = Array[Double]

///|
/// A product under this may have lost more than its rounding.
const LEAST_PRODUCT : Double = 2.2250738585072014e-308 * 18014398509481984.0

///|
/// 2²⁷ + 1, which splits a double into two halves.
const SPLITTER : Double = 134217729.0

///|
fn grow(sum : Sum, value : Double) -> Sum raise Unsure {
  let out = []
  let mut q = value
  for x in sum {
    let next = q + x
    if !@values.is_finite(next) {
      raise Unsure
    }
    let other = next - q
    let error = q - (next - other) + (x - other)
    if !@values.is_finite(other) || !@values.is_finite(error) {
      raise Unsure
    }
    if error != 0.0 {
      out.push(error)
    }
    q = next
  }
  if q != 0.0 {
    out.push(q)
  }
  out
}

///|
fn less(a : Double, b : Double) -> Sum raise Unsure {
  grow([a], -b)
}

///|
fn times(a : Sum, b : Sum) -> Sum raise Unsure {
  let mut out = []
  for x in a {
    for y in b {
      let high = x * y
      if !@values.is_finite(high) ||
        (x != 0.0 && y != 0.0 && high.abs() < LEAST_PRODUCT) {
        raise Unsure
      }
      let t = SPLITTER * x
      let xh = t - (t - x)
      let t = SPLITTER * y
      let yh = t - (t - y)
      let (xl, yl) = (x - xh, y - yh)
      let low = xl * yl - (high - xh * yh - xl * yh - xh * yl)
      out = grow(grow(out, low), high)
    }
  }
  out
}

///|
fn minus(a : Sum, b : Sum) -> Sum raise Unsure {
  let mut out = a
  for x in b {
    out = grow(out, -x)
  }
  out
}

///|
fn sign(sum : Sum) -> Int32 {
  match sum.last() {
    Some(x) if x > 0.0 => 1
    Some(x) if x < 0.0 => -1
    _ => 0
  }
}

///|
fn fine(x : Double) -> Bool {
  x == 0.0 || (x.abs() >= 1.0e-40 && x.abs() <= 1.0e40)
}

///|
/// Whether products of three differences of such points can neither overflow nor vanish.
fn tame(p : Vec3) -> Bool {
  fine(p.x) && fine(p.y) && fine(p.z)
}

///|
/// The sign of a determinant if its rounding can't have changed it; else 2. `sum` is that of the
/// sizes of its terms: with none of them there is nothing to round.
fn filtered(det : Double, sum : Double, error : Double) -> Int32 {
  if sum == 0.0 {
    0
  } else if det.abs() > sum * error {
    if det > 0.0 {
      1
    } else {
      -1
    }
  } else {
    2
  }
}

///|
/// As `turn`, but 0 also if rounding leaves it open.
fn clear_turn(a : Vec3, b : Vec3, c : Vec3, axis : Int32) -> Int32 {
  if !(tame(a) && tame(b) && tame(c)) {
    return 0
  }
  let (x, y) = others(axis)
  let p = (along(b, x) - along(a, x)) * (along(c, y) - along(a, y))
  let q = (along(b, y) - along(a, y)) * (along(c, x) - along(a, x))
  let s = filtered(p - q, p.abs() + q.abs(), 1.0e-14)
  if s == 2 {
    0
  } else {
    s
  }
}

///|
/// The sign of the turn from `a` over `b` to `c`, seen along an axis.
fn turn(a : Vec3, b : Vec3, c : Vec3, axis : Int32) -> Int32 raise Unsure {
  if (a == b || b == c || c == a) &&
    a.is_finite() &&
    b.is_finite() &&
    c.is_finite() {
    return 0
  }
  if tame(a) && tame(b) && tame(c) {
    let (x, y) = others(axis)
    let p = (along(b, x) - along(a, x)) * (along(c, y) - along(a, y))
    let q = (along(b, y) - along(a, y)) * (along(c, x) - along(a, x))
    let s = filtered(p - q, p.abs() + q.abs(), 1.0e-14)
    if s != 2 {
      return s
    }
    let s = whole_turn(
      along(b, x) - along(a, x),
      along(c, y) - along(a, y),
      along(b, y) - along(a, y),
      along(c, x) - along(a, x),
      exact=no_loss(b, a, x) &&
        no_loss(c, a, y) &&
        no_loss(b, a, y) &&
        no_loss(c, a, x),
    )
    if s != 2 {
      return s
    }
  }
  exact_turn(a, b, c, axis)
}

///|
fn exact_turn(a : Vec3, b : Vec3, c : Vec3, axis : Int32) -> Int32 raise Unsure {
  let (x, y) = others(axis)
  let p = times(less(along(b, x), along(a, x)), less(along(c, y), along(a, y)))
  let q = times(less(along(b, y), along(a, y)), less(along(c, x), along(a, x)))
  sign(minus(p, q))
}

///|
/// The sign of the volume of `a`, `b`, `c`, `d`: 0 if they are in one plane.
fn side(a : Vec3, b : Vec3, c : Vec3, d : Vec3) -> Int32 raise Unsure {
  if (a == b || a == c || a == d || b == c || b == d || c == d) &&
    a.is_finite() &&
    b.is_finite() &&
    c.is_finite() &&
    d.is_finite() {
    return 0
  }
  if tame(a) && tame(b) && tame(c) && tame(d) {
    let u = b - a
    let v = c - a
    let w = d - a
    let (px, py, pz) = (v.y * w.z, v.z * w.x, v.x * w.y)
    let (qx, qy, qz) = (v.z * w.y, v.x * w.z, v.y * w.x)
    let det = u.x * (px - qx) + u.y * (py - qy) + u.z * (pz - qz)
    let sum = u.x.abs() * (px.abs() + qx.abs()) +
      u.y.abs() * (py.abs() + qy.abs()) +
      u.z.abs() * (pz.abs() + qz.abs())
    let s = filtered(det, sum, 1.0e-13)
    if s != 2 {
      return s
    }
    let s = whole_side(a, b, c, d)
    if s != 2 {
      return s
    }
  }
  exact_side(a, b, c, d)
}

///|
/// Whether the difference along an axis is what doubles say.
fn no_loss(p : Vec3, q : Vec3, axis : Int32) -> Bool {
  let (a, b) = (along(p, axis), along(q, axis))
  let d = a - b
  let v = a - d
  a - (d + v) + (v - b) == 0.0
}

///|
/// The exponent of a number's last digit that isn't 0; a large one for 0 itself.
fn last_digit(x : Double) -> Int32 {
  if x == 0.0 {
    return 9999
  }
  let bits = x.reinterpret_as_uint64()
  let digits = (bits & 0xFFFFFFFFFFFFFUL) | 0x10000000000000UL
  ((bits >> 52) & 0x7FFUL).to_int() - 1075 + digits.ctz()
}

///|
/// The numbers as multiples of a power of two, if they are all under 2²⁹ then.
fn wholes(list : FixedArray[Double]) -> FixedArray[Int64]? {
  let mut low = 9999
  for x in list {
    low = low.min(last_digit(x))
  }
  if low == 9999 {
    return Some(FixedArray::make(list.length(), 0L))
  }
  if low < -900 || low > 900 {
    return None
  }
  let scale = ((1023 - low).to_int64() << 52).reinterpret_as_double()
  let out = FixedArray::make(list.length(), 0L)
  for i, x in list {
    let y = x * scale
    if y.abs() >= 536870912.0 {
      return None
    }
    out[i] = y.to_int64()
  }
  Some(out)
}

///|
fn sign_of(x : Int64) -> Int32 {
  if x > 0L {
    1
  } else if x < 0L {
    -1
  } else {
    0
  }
}

///|
/// The sign of a·b - c·d in whole numbers, which most meshes' corners allow; else 2.
fn whole_turn(
  a : Double,
  b : Double,
  c : Double,
  d : Double,
  exact~ : Bool,
) -> Int32 {
  guard exact && wholes([a, b, c, d]) is Some(n) else { return 2 }
  sign_of(n[0] * n[1] - n[2] * n[3])
}

///|
/// As `side`, in whole numbers; 2 where they don't do.
fn whole_side(a : Vec3, b : Vec3, c : Vec3, d : Vec3) -> Int32 {
  for axis in 0..<3 {
    if !(no_loss(b, a, axis) && no_loss(c, a, axis) && no_loss(d, a, axis)) {
      return 2
    }
  }
  let (u, v, w) = (b - a, c - a, d - a)
  guard wholes([u.x, u.y, u.z, v.x, v.y, v.z, w.x, w.y, w.z]) is Some(n) else {
    return 2
  }
  // Each of these under 2⁵⁹, then in two halves.
  let x = n[4] * n[8] - n[5] * n[7]
  let y = n[5] * n[6] - n[3] * n[8]
  let z = n[3] * n[7] - n[4] * n[6]
  let half = 0xFFFFFFFFL
  let low = n[0] * (x & half) + n[1] * (y & half) + n[2] * (z & half)
  let high = n[0] * (x >> 32) + n[1] * (y >> 32) + n[2] * (z >> 32)
  let high = high + (low >> 32)
  if high != 0L {
    sign_of(high)
  } else {
    sign_of(low & half)
  }
}

///|
fn exact_side(a : Vec3, b : Vec3, c : Vec3, d : Vec3) -> Int32 raise Unsure {
  let from = (p : Vec3) => [less(p.x, a.x), less(p.y, a.y), less(p.z, a.z)]
  let u = from(b)
  let v = from(c)
  let w = from(d)
  let mut det = []
  for i in 0..<3 {
    let (j, k) = others(i)
    for x in times(u[i], minus(times(v[j], w[k]), times(v[k], w[j]))) {
      det = grow(det, x)
    }
  }
  sign(det)
}
