// New in this port: the names this package uses on other packages' types, and small helpers.

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  cross,
  dot,
  len,
  dist,
  lerp,
  normalized,
}

///|
extend @values.Vec2 with @geom.Vec2Geom::{
  cross as cross2,
  dot as dot2,
  dist as dist2,
  len as len2,
  lerp as lerp2,
  perp as left,
  normalized as unit2,
}

///|
extend @values.Plane with @geom.PlaneGeom::{normal}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  start,
  end,
  point_at,
  start_tangent,
  end_tangent,
  length,
  part,
  closest_param,
  reversed as turned_back,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{
  ccw,
  signed_area,
  contains as holds,
  reversed as run_back,
}

///|
extend @values.Region2 with @profile.Region2Geom::{area, contains as holds}

///|
fn v2(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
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
/// Rust's `f64::min`: the operand that is a number when the other is NaN.
fn fmin(a : Double, b : Double) -> Double {
  if a < b || b.is_nan() {
    a
  } else {
    b
  }
}

///|
/// Item `i`, or an error: no index here is trusted.
fn[T] at(items : Array[T], i : Int32) -> T raise SheetError {
  match items.get(i) {
    Some(x) => x
    None => raise Broken("an index out of range")
  }
}

///|
/// Sets item `i`.
fn[T] put(items : Array[T], i : Int32, x : T) -> Unit raise SheetError {
  guard i >= 0 && i < items.length() else {
    raise Broken("an index out of range")
  }
  items[i] = x
}

///|
/// `a / |a|`, or a refusal where `a` has no direction.
fn unit_of(a : @values.Vec3) -> @values.Vec3 raise SheetError {
  let l = a.len()
  guard l > 1.0e-12 && l.is_finite() else {
    raise Broken("a direction of no length")
  }
  a.scale(1.0 / l)
}

///|
/// The way from `a` to `b`, unit long.
fn way2(a : @values.Vec2, b : @values.Vec2) -> @values.Vec2 raise SheetError {
  match (b - a).unit2() {
    Some(d) => d
    None => raise Refused("the edge has no length")
  }
}

///|
/// Where the lines through `p` along `u` and through `q` along `w` cross.
fn cross_lines(
  p : @values.Vec2,
  u : @values.Vec2,
  q : @values.Vec2,
  w : @values.Vec2,
) -> @values.Vec2? {
  let cross = u.cross2(w)
  if cross.abs() > 1.0e-12 {
    Some(p + u.scale((q - p).cross2(w) / cross))
  } else {
    None
  }
}

///|
/// How far `p` lies from the stretch `a`-`b`.
fn from_stretch(p : @values.Vec2, a : @values.Vec2, b : @values.Vec2) -> Double {
  let d = b - a
  let l = d.dot2(d)
  if l <= 0.0 {
    return p.dist2(a)
  }
  let t = fmax(0.0, fmin(1.0, (p - a).dot2(d) / l))
  p.dist2(a + d.scale(t))
}

///|
/// `x` with `n` decimals, as Rust's `{:.n}` writes it.
fn decimals(x : Double, n : Int32) -> String {
  let mut scale = 1.0
  for _ in 0..<n {
    scale = scale * 10.0
  }
  let r = (x.abs() * scale).round()
  guard r < 9.0e15 else { return x.to_string() }
  let digits = r.to_int64().to_string()
  let mut s = digits
  while s.length() <= n {
    s = "0" + s
  }
  let cut = s.length() - n
  let sign = if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) { "-" } else { "" }
  let chars = s.to_array()
  let whole = String::from_array(chars[:cut].to_owned())
  if n == 0 {
    sign + whole
  } else {
    sign + whole + "." + String::from_array(chars[cut:].to_owned())
  }
}

///|
/// A point as the original's messages write one.
fn spot(p : @values.Vec3) -> String {
  "(\{decimals(p.x, 3)}, \{decimals(p.y, 3)}, \{decimals(p.z, 3)})"
}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// Sorts, keeping things that are alike in their order.
fn[T] stable_sort(items : Array[T], cmp : (T, T) -> Int32) -> Unit {
  let keyed = items.mapi((i, item) => (i, item))
  keyed.sort_by((a, b) => {
    let c = cmp(a.1, b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  for i, item in keyed {
    items[i] = item.1
  }
}
