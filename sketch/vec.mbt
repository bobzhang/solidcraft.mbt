// Short names for the plane geometry the solver uses, and small number helpers
// with the exact meaning the original's arithmetic has.

///|
fn @values.Vec2::dot(self : @values.Vec2, o : @values.Vec2) -> Double {
  @geom.Vec2Geom::dot(self, o)
}

///|
fn @values.Vec2::cross(self : @values.Vec2, o : @values.Vec2) -> Double {
  @geom.Vec2Geom::cross(self, o)
}

///|
fn @values.Vec2::len(self : @values.Vec2) -> Double {
  @geom.Vec2Geom::len(self)
}

///|
fn @values.Vec2::len2(self : @values.Vec2) -> Double {
  @geom.Vec2Geom::len2(self)
}

///|
fn @values.Vec2::lerp(
  self : @values.Vec2,
  o : @values.Vec2,
  t : Double,
) -> @values.Vec2 {
  @geom.Vec2Geom::lerp(self, o, t)
}

///|
fn @values.Vec2::dist(self : @values.Vec2, o : @values.Vec2) -> Double {
  @geom.Vec2Geom::dist(self, o)
}

///|
fn @values.Vec2::normalized(self : @values.Vec2) -> @values.Vec2? {
  @geom.Vec2Geom::normalized(self)
}

///|
fn @values.Vec2::perp(self : @values.Vec2) -> @values.Vec2 {
  @geom.Vec2Geom::perp(self)
}

///|
fn @values.Vec2::angle(self : @values.Vec2) -> Double {
  @geom.Vec2Geom::angle(self)
}

///|
/// The larger number; the other one where one is NaN.
fn fmax(a : Double, b : Double) -> Double {
  if a.is_nan() || a < b {
    b
  } else {
    a
  }
}

///|
/// The smaller number; the other one where one is NaN.
fn fmin(a : Double, b : Double) -> Double {
  if a.is_nan() || a > b {
    b
  } else {
    a
  }
}

///|
/// `x` held between `lo` and `hi`; NaN stays NaN.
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
/// The remainder of `x / y` that is at least 0.
fn rem_euclid(x : Double, y : Double) -> Double {
  let r = x % y
  if r < 0.0 {
    r + y.abs()
  } else {
    r
  }
}

///|
const PI : Double = 3.141592653589793

///|
const EPSILON : Double = 2.220446049250313e-16

///|
/// `a` turned by whole turns into (-π, π].
fn wrap_angle(a : Double) -> Double {
  let a = a % @values.TAU
  if a > PI {
    a - @values.TAU
  } else if a <= -PI {
    a + @values.TAU
  } else {
    a
  }
}

///|
/// How far `p` lies left of the line through `a` and `b`.
fn line_dist(p : @values.Vec2, a : @values.Vec2, b : @values.Vec2) -> Double {
  let d = b - a
  let l = fmax(d.len(), 1.0e-12)
  d.cross(p - a) / l
}

///|
/// How far apart `a` and `b` are, along the unit direction `dir` when it is given.
fn apart_along(
  a : @values.Vec2,
  b : @values.Vec2,
  dir : @values.Vec2?,
) -> Double {
  match dir {
    Some(d) => (b - a).dot(d).abs()
    None => a.dist(b)
  }
}

///|
/// How the distance from a point to a circle's edge changes with the distance to
/// the centre and with the radius.
fn circle_edge_gap_slopes(inside : Bool, far : Bool) -> (Double, Double) {
  match (far, inside) {
    (true, _) => (1.0, 1.0)
    (false, true) => (-1.0, 1.0)
    (false, false) => (1.0, -1.0)
  }
}

///|
/// The distance to a circle's edge from a point `apart` from its centre.
fn circle_edge_gap(
  apart : Double,
  radius : Double,
  inside : Bool,
  far : Bool,
) -> Double {
  let (by_apart, by_radius) = circle_edge_gap_slopes(inside, far)
  by_apart * apart + by_radius * radius
}

///|
/// The inverse of `circle_edge_gap`; negative when no place gives that distance.
fn apart_for_circle_edge_gap(
  gap : Double,
  radius : Double,
  inside : Bool,
  far : Bool,
) -> Double {
  let (by_apart, by_radius) = circle_edge_gap_slopes(inside, far)
  by_apart * (gap - by_radius * radius)
}

///|
/// The gradients of `circle_edge_gap` by the point and by an arc's `start`,
/// where the point lies level with the centre along `dir`.
fn circle_edge_gap_opening(
  centre : @values.Vec2,
  start : @values.Vec2?,
  dir : @values.Vec2,
  inside : Bool,
  far : Bool,
) -> (@values.Vec2, @values.Vec2) {
  let (by_apart, by_radius) = circle_edge_gap_slopes(inside, far)
  let out = match start {
    Some(start) => (start - centre).normalized()
    None => None
  }
  match out {
    None => (dir.scale(by_apart), @values.vec2_zero)
    Some(out) => {
      let back = by_apart * by_radius * out.dot(dir) < 0.0
      let dir = if back { -dir } else { dir }
      (dir.scale(by_apart), out.scale(by_radius))
    }
  }
}

///|
/// The line from `a` to `b` moved `distance` to its left (negative: to its right),
/// as an offset copies it; `None` where the two points have no direction between
/// them. With `runs_along`, from `crates/cad-geom/src/sketch.rs`.
fn line_copy(
  a : @values.Vec2,
  b : @values.Vec2,
  distance : Double,
) -> (@values.Vec2, @values.Vec2)? {
  guard (b - a).normalized() is Some(u) else { return None }
  let shift = u.perp().scale(distance)
  Some((a + shift, b + shift))
}

///|
/// Whether a piece cut to run from `start` to `end` on the line from `a` to `b`
/// still runs the way the line does, by more than `tol`: a copy its neighbours have
/// run over comes out with its ends reversed, or meeting.
fn runs_along(
  start : @values.Vec2,
  end : @values.Vec2,
  a : @values.Vec2,
  b : @values.Vec2,
  tol : Double,
) -> Bool {
  match (b - a).normalized() {
    Some(dir) => (end - start).dot(dir) > tol
    None => false
  }
}

///|
/// Rust's `f64::total_cmp`: IEEE 754's total order, which tells -0 from 0 and places
/// every NaN.
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// `x` with so many decimals, as `{:.n}` writes it: an exact half goes to the even
/// digit.
fn decimals(x : Double, n : Int32) -> String {
  let mut by = 1L
  for _ in 0..<n {
    by *= 10L
  }
  let scale = by.to_double()
  let a = x.abs()
  let p = a * scale
  if !(p < 9007199254740992.0) {
    return "\{x}"
  }
  // What the product was rounded by.
  let lost = @det.fma(a, scale, -p)
  let whole = p.floor()
  let over = p - whole - 0.5
  let digits = whole.to_int64()
  let up = over > 0.0 ||
    (over == 0.0 && (lost > 0.0 || (lost == 0.0 && digits % 2L == 1L)))
  let digits = if up { digits + 1L } else { digits }
  let sign = if x < 0.0 { "-" } else { "" }
  if n == 0 {
    return "\{sign}\{digits}"
  }
  let part = "\{digits % by}"
  "\{sign}\{digits / by}.\{"0".repeat(n - part.length())}\{part}"
}
