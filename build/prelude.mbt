// What the files of this package share: errors as `crates/doc/src/lib.rs` words them
// (`DocError`), and what Rust's standard library does and core does not.

///|
extend @values.Vec2 with @geom.Vec2Geom::{cross, dist, dot, len, len2}

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, normalized}

///|
extend @values.Plane with @geom.PlaneGeom::{
  flipped,
  normal,
  offset,
  to_world,
  dir_to_world,
  to_local,
  height,
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  closest_param,
  distance_to,
  end,
  point_at,
  reversed,
  start,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{
  contains,
  is_ccw,
  polyline,
  reversed,
}

///|
extend @values.Region2 with @profile.Region2Geom::{centroid, interior_point}

///|
/// Why a feature gives nothing.
#derive(Eq, Debug)
suberror Failure {
  /// An expression that can't be worked out.
  Expression(String)
  Invalid(String)
  Unknown(String)
  /// What the extruder refuses.
  Kernel(String)
  /// SolidCraft builds it; this package does not.
  NotCovered(String)
}

///|
/// The words of `DocError`.
pub fn Failure::message(self : Failure) -> String {
  match self {
    Expression(why) => "expression: \{why}"
    Invalid(why) => why
    Unknown(what) => "unknown \{what}"
    Kernel(why) => "invalid input: \{why}"
    NotCovered(why) => why
  }
}

///|
/// A geometry package's refusal: most are the kernel's invalid input, but the steps say some
/// themselves, without that word, and a call of SMLib that fails is an operation that failed.
fn refused(why : String) -> Failure {
  if why.has_prefix("SMLib ") {
    Invalid("the operation failed: \{why}")
  } else if why.has_prefix("none of the selected edges exist any more") ||
    why.has_prefix("the path curves are not connected end to end") ||
    why.has_prefix("midsurface: ") {
    Invalid(why)
  } else {
    Kernel(why)
  }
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
/// Rust's `f64::total_cmp`: IEEE 754's total order.
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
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

///|
/// Rust's `Ord for str`: by code points. (Core compares lengths first.)
fn str_cmp(a : String, b : String) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    let x = a[i].to_int()
    let y = b[i].to_int()
    if x != y {
      // A surrogate stands for a code point above every other code unit.
      let above = (c : Int32) => c >= 0xD800 && c < 0xE000
      return match (above(x), above(y)) {
        (true, false) => 1
        (false, true) => -1
        _ => x.compare(y)
      }
    }
  }
  a.length().compare(b.length())
}

///|
/// Rust's `Ord for Vec<String>`.
fn ids_cmp(a : Array[String], b : Array[String]) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    let c = str_cmp(a[i], b[i])
    if c != 0 {
      return c
    }
  }
  a.length().compare(b.length())
}

///|
/// Sorted, in new storage.
fn sorted(ids : Array[String]) -> Array[String] {
  let ids = ids.copy()
  ids.sort_by(str_cmp)
  ids
}

///|
/// Rust's `slice::sort_by`: stable. (Core's `sort_by` is not.)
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

///|
/// How many different ones there are.
fn count_distinct(ids : Array[String]) -> Int32 {
  Set::from_array(ids).length()
}

///|
/// Rust's `{ids:?}`.
fn listed(ids : Array[String]) -> String {
  "[\{ids.map(debug_text).join(", ")}]"
}

///|
/// Rust's `{s:?}`.
fn debug_text(s : String) -> String {
  let out = StringBuilder()
  out.write_char('"')
  for c in s {
    match c {
      '"' => out.write_string("\\\"")
      '\\' => out.write_string("\\\\")
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      '\u{0}' => out.write_string("\\0")
      c if c < ' ' || c == '\u{7f}' =>
        out.write_string("\\u{\{c.to_int().to_string(radix=16)}}")
      c => out.write_char(c)
    }
  }
  out.write_char('"')
  out.to_string()
}

///|
/// A number as Rust's `{}` writes it: the shortest decimal that reads back, written out
/// in full, a whole value without `.0`.
fn shown(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  let sign = if x.reinterpret_as_int64() < 0L { "-" } else { "" }
  if x.is_inf() {
    return sign + "inf"
  }
  let s = x.abs().to_string()
  guard s.split_once("e") is Some((mantissa, power)) else {
    return match s.strip_suffix(".0") {
      Some(whole) => "\{sign}\{whole}"
      None => sign + s
    }
  }
  let power = @string.parse_int(power) catch { _ => return sign + s }
  let (whole, fraction) = mantissa.split_once(".").unwrap_or((mantissa, ""))
  let fraction = if fraction == "0" { "" } else { fraction.to_owned() }
  let digits = "\{whole}\{fraction}"
  // Where the point goes in `digits`.
  let point = whole.length() + power
  if point <= 0 {
    "\{sign}0.\{"0".repeat(-point)}\{digits}"
  } else if point >= digits.length() {
    "\{sign}\{digits}\{"0".repeat(point - digits.length())}"
  } else {
    "\{sign}\{digits[:point]}.\{digits[point:]}"
  }
}

///|
/// A length in mm, without trailing zeros (`show_mm` of `crates/doc/src/eval.rs`): six
/// decimals, rounded from the exact value, a tie to the even digit.
fn show_mm(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    return shown(x)
  }
  show_fixed(x, 6).trim_end(chars="0").trim_end(chars=".").to_owned()
}

///|
/// Rust's `{x:.places$}`, for one place or more.
fn show_fixed(x : Double, places : Int32) -> String {
  if x.is_nan() || x.is_inf() {
    return shown(x)
  }
  let bits = x.abs().reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  let fraction = bits & 0xFFFFFFFFFFFFFUL
  // `x` is `mantissa` × 2^`power`, exactly.
  let (mantissa, power) = if exponent == 0 {
    (fraction, -1074)
  } else {
    (fraction | 0x10000000000000UL, exponent - 1075)
  }
  let scaled = @bigint.BigInt::from_uint64(mantissa) *
    10N.pow(@bigint.BigInt::from_int(places))
  let whole = if power >= 0 {
    scaled << power
  } else {
    let down = scaled >> -power
    let rest = scaled - (down << -power)
    let order = rest.compare(1N << (-power - 1))
    if order > 0 || (order == 0 && !(down % 2N).is_zero()) {
      down + 1N
    } else {
      down
    }
  }
  let digits = whole.to_string()
  let missing = places + 1 - digits.length()
  let digits = if missing > 0 { "0".repeat(missing) + digits } else { digits }
  let point = digits.length() - places
  let sign = if x.reinterpret_as_int64() < 0L { "-" } else { "" }
  "\{sign}\{digits[:point]}.\{digits[point:]}"
}
