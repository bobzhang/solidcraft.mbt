// `solidcore-hlr/src/hlr/vec.rs`: the vector measures hidden lines work with, and the helpers
// on numbers and lists the other files share.

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  any_perp,
  cross,
  dist,
  dist_to_segment,
  dot,
  len,
  len2,
  lerp,
  max,
  min,
  normalized,
}

///|
using @values {type Vec3, type Vec2, vec3, vec3_zero}

///|
using @geom {type HPoint}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
const FRAC_PI_2 : Double = 1.5707963267948966

///|
const EPSILON : Double = 2.220446049250313e-16

///|
const MAX : Double = 1.7976931348623157e308

///|
let infinity : Double = @double.infinity

///|
/// Two numbers: an interval, a point of a chart or of the screen.
type Pair = (Double, Double)

///|
fn rem_euclid(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b.abs()
  } else {
    r
  }
}

///|
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// The greater of two numbers, the one that is a number when the other isn't.
fn Double::fmax(self : Double, other : Double) -> Double {
  if self > other || other.is_nan() {
    self
  } else {
    other
  }
}

///|
/// The lesser of two numbers, the one that is a number when the other isn't.
fn Double::fmin(self : Double, other : Double) -> Double {
  if self < other || other.is_nan() {
    self
  } else {
    other
  }
}

///|
/// The sign of `x`: 1 or -1, for zeros too.
fn sign_of(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x.reinterpret_as_int64() < 0L {
    -1.0
  } else {
    1.0
  }
}

///|
/// `x` within `[lo, hi]`; `lo` when the bounds are the wrong way round.
fn clamp_to(x : Double, lo : Double, hi : Double) -> Double {
  if x < lo {
    lo
  } else if x > hi {
    if hi < lo {
      lo
    } else {
      hi
    }
  } else {
    x
  }
}

///|
/// Entry `k` (0 or 1) of a pair.
fn[T] pick(p : (T, T), k : Int32) -> T {
  if k == 0 {
    p.0
  } else {
    p.1
  }
}

///|
/// The pair with entry `k` (0 or 1) replaced.
fn[T] with_entry(p : (T, T), k : Int32, x : T) -> (T, T) {
  if k == 0 {
    (x, p.1)
  } else {
    (p.0, x)
  }
}

///|
/// The list without the entries that are the same as the kept one before them.
fn[T] dedup_by(list : Array[T], same : (T, T) -> Bool) -> Array[T] {
  let out : Array[T] = []
  for x in list {
    match out.last() {
      Some(kept) if same(x, kept) => ()
      _ => out.push(x)
    }
  }
  out
}

///|
/// Sorts the numbers and drops equal ones.
fn sorted_distinct(list : Array[Double]) -> Array[Double] {
  list.sort_by(total_cmp)
  dedup_by(list, (x, y) => x == y)
}

///|
/// Sorts keeping the order of entries that compare equal.
fn[T] stable_sort(list : Array[T], cmp : (T, T) -> Int32) -> Unit {
  let tagged = list.mapi((i, x) => (i, x))
  tagged.sort_by((a, b) => {
    let c = cmp(a.1, b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  for i, x in tagged {
    list[i] = x.1
  }
}

///|
/// The index of the first entry for which `before` is false; the entries for which it is true
/// come first.
fn[T] partition_point(list : ArrayView[T], before : (T) -> Bool) -> Int32 {
  let mut lo = 0
  let mut hi = list.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if before(list[mid]) {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}
