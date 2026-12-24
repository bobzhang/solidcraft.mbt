///|
/// Shortest length `normalized` takes as one.
const EPS : Double = 1.0e-9

///|
/// The dot product, summed x, y, z in that order.
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  {
    x: a.y * b.z - a.z * b.y,
    y: a.z * b.x - a.x * b.z,
    z: a.x * b.y - a.y * b.x,
  }
}

///|
fn length(v : @values.Vec3) -> Double {
  dot(v, v).sqrt()
}

///|
fn distance(a : @values.Vec3, b : @values.Vec3) -> Double {
  length(a - b)
}

///|
/// The unit vector: `None` unless the length is finite and above `EPS`.
fn normalized(v : @values.Vec3) -> @values.Vec3? {
  let l = length(v)
  if l > EPS && @values.is_finite(l) {
    Some(v.over(l))
  } else {
    None
  }
}

///|
/// The unit normal of the triangle, or zero for one with no area.
fn facet_normal(
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> @values.Vec3 {
  normalized(cross(b - a, c - a)).unwrap_or(@values.vec3_zero)
}

///|
/// The larger number, and the other one where one is NaN, as Rust's `f64::max`
/// (`Double::max` gives NaN if either is).
fn larger(a : Double, b : Double) -> Double {
  if a > b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// The smaller number, and the other one where one is NaN, as Rust's `f64::min`.
fn smaller(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// The least and the greatest of each component.
fn span_of(a : @values.Vec3, b : @values.Vec3) -> (@values.Vec3, @values.Vec3) {
  (
    { x: smaller(a.x, b.x), y: smaller(a.y, b.y), z: smaller(a.z, b.z), },
    { x: larger(a.x, b.x), y: larger(a.y, b.y), z: larger(a.z, b.z), },
  )
}

///|
/// The diagonal of the box round the finite points; 0 where there is none.
fn bounds_diagonal(points : ArrayView[@values.Vec3]) -> Double {
  let mut bounds = None
  for p in points {
    if p.is_finite() {
      bounds = match bounds {
        None => Some((p, p))
        Some((lo, hi)) => Some((span_of(lo, p).0, span_of(hi, p).1))
      }
    }
  }
  match bounds {
    Some((lo, hi)) => length(hi - lo)
    None => 0.0
  }
}

///|
/// A point's exact bits with `-0` read as `0`, to tell points apart by value.
fn bits(p : @values.Vec3) -> (UInt64, UInt64, UInt64) {
  (
    (p.x + 0.0).reinterpret_as_uint64(),
    (p.y + 0.0).reinterpret_as_uint64(),
    (p.z + 0.0).reinterpret_as_uint64(),
  )
}

///|
/// The same in single precision: what a file of `f32` coordinates tells apart.
fn single_bits(p : @values.Vec3) -> (UInt32, UInt32, UInt32) {
  let (x, y, z) = p.to_floats()
  (
    (x + 0.0).reinterpret_as_uint(),
    (y + 0.0).reinterpret_as_uint(),
    (z + 0.0).reinterpret_as_uint(),
  )
}

///|
/// The item a file or mesh index names, `None` out of range.
fn[T] item(list : ArrayView[T], i : UInt32) -> T? {
  if i < list.length().reinterpret_as_uint() {
    Some(list[i.reinterpret_as_int()])
  } else {
    None
  }
}
