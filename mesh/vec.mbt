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
/// A point's exact bits, to tell points apart by value.
fn bits(p : @values.Vec3) -> (UInt64, UInt64, UInt64) {
  (
    p.x.reinterpret_as_uint64(),
    p.y.reinterpret_as_uint64(),
    p.z.reinterpret_as_uint64(),
  )
}

///|
/// `bits` with `-0` read as `0`.
fn bits_unsigned_zero(p : @values.Vec3) -> (UInt64, UInt64, UInt64) {
  bits({ x: p.x + 0.0, y: p.y + 0.0, z: p.z + 0.0, })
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
