// New in this port: the names this package uses on other packages' types, and Rust's float and
// slice functions where core's differ.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, dist}

///|
/// Why a construction stopped: a network that has no surface, or a fault of the construction.
priv suberror Stop {
  Refused(Refusal)
  Failed(String)
}

///|
fn[T] refuse(r : Refusal) -> T raise {
  raise Stop::Refused(r)
}

///|
fn internal(reason : String) -> Error {
  Stop::Failed(reason)
}

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
let nought : @values.Vec3 = { x: 0.0, y: 0.0, z: 0.0, }

///|
/// Item `i`, or a fault: no index here is trusted.
fn[T] at(items : Array[T], i : Int32, what : String) -> T raise {
  match items.get(i) {
    Some(x) => x
    None => raise internal(what)
  }
}

///|
/// `a > b`, false where either is NaN.
fn gt(a : Double, b : Double) -> Bool {
  a > b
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
/// Rust's `f64::rem_euclid(1.0)`.
fn wrap1(a : Double) -> Double {
  let r = a % 1.0
  if r < 0.0 {
    r + 1.0
  } else {
    r
  }
}

///|
/// Rust's `f64::total_cmp`.
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// Rust's stable `sort_by`: core's isn't.
fn[T] stable_sort(items : Array[T], compare : (T, T) -> Int32) -> Array[T] {
  let tagged = Array::makei(items.length(), i => (i, items[i]))
  tagged.sort_by((a, b) => {
    let c = compare(a.1, b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  tagged.map(x => x.1)
}

///|
/// Rust's `partition_point`: how many items lead with `pred` true.
fn[T] partition_point(items : Array[T], pred : (T) -> Bool) -> Int32 {
  let mut lo = 0
  let mut hi = items.length()
  while lo < hi {
    let mid = (lo + hi) / 2
    if pred(items[mid]) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// The first index of `0..<n` with the least `key`.
fn least_index(n : Int32, key : (Int32) -> Double) -> Int32? {
  let mut best : (Int32, Double)? = None
  for i in 0..<n {
    let d = key(i)
    if best is Some((_, b)) && total_cmp(d, b) >= 0 {
      continue
    }
    best = Some((i, d))
  }
  best.map(b => b.0)
}

///|
/// A vector as the spline spaces carry it: `(x, y, z, 0)`.
fn h_of(v : @values.Vec3) -> @geom.HPoint {
  { x: v.x, y: v.y, z: v.z, w: 0.0, }
}

///|
fn vec_of(h : @geom.HPoint) -> @values.Vec3 {
  { x: h.x, y: h.y, z: h.z, }
}

///|
fn fit_points(
  interp : @nurbs.Interpolant,
  data : Array[@values.Vec3],
) -> Array[@values.Vec3] raise {
  interp.fit(data.map(h_of)).map(vec_of)
}

///|
fn eval_points(
  space : @nurbs.Space,
  ctrl : Array[@values.Vec3],
  t : Double,
  der : Int32,
) -> @values.Vec3 raise {
  vec_of(space.eval_mapped(ctrl, t, der, h_of))
}

///|
fn embed_points(
  from : @nurbs.Space,
  ctrl : Array[@values.Vec3],
  to : @nurbs.Space,
) -> Array[@values.Vec3] raise {
  @nurbs.embed(from, ctrl.map(h_of), to).map(vec_of)
}

///|
/// What the spline spaces' refusals are called in words, or `None` for another error.
fn space_words(e : Error) -> String? {
  match e {
    @nurbs.SpaceRefusal::CurveDefinition =>
      Some("the curve's control point, knot and degree counts do not agree")
    @nurbs.SpaceRefusal::Degree => Some("the degree is not allowed here")
    @nurbs.SpaceRefusal::Index => Some("an index is out of range")
    @nurbs.SpaceRefusal::Input => Some("the input data is not valid")
    @nurbs.SpaceRefusal::Knots => Some("the knot vector is not valid here")
    @nurbs.SpaceRefusal::Memory =>
      Some("the memory for the result cannot be allocated")
    @nurbs.SpaceRefusal::Numerical =>
      Some("a numerical failure (a division by zero or overflow)")
    @nurbs.SpaceRefusal::Parameter => Some("a parameter is outside the domain")
    @nurbs.SpaceRefusal::Singular => Some("the system of equations is singular")
    @nurbs.SpaceRefusal::Storage =>
      Some("a buffer supplied by the caller is too small")
    _ => None
  }
}

///|
/// A refusal of a spline fit as the network's, naming `what` was fitted.
fn fit_failed(e : Error, what : Fitted?) -> Error {
  match space_words(e) {
    Some(failure) => Stop::Refused(FitFailed(what~, failure~))
    None => e
  }
}
