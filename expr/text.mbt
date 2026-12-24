// Text and number helpers that behave as the Rust standard library's do.

///|
/// Whether a UTF-16 unit is Unicode white space, none of which takes two units.
/// (A view's end is looked at by unit: matching `[.. rest, c]` on one that ends
/// with half a surrogate pair is out of bounds.)
fn is_space_unit(unit : UInt16) -> Bool {
  unit.to_int().to_char() is Some(c) && c.is_whitespace()
}

///|
/// `s` without the Unicode white space at its start.
fn trim_start(s : StringView) -> StringView {
  let mut start = 0
  while start < s.length() && is_space_unit(s[start]) {
    start += 1
  }
  s[start:]
}

///|
/// `s` without the Unicode white space around it (core's `trim` strips ASCII
/// spaces only).
fn trim(s : StringView) -> StringView {
  let s = trim_start(s)
  let mut end = s.length()
  while end > 0 && is_space_unit(s[end - 1]) {
    end -= 1
  }
  s[:end]
}

///|
/// Whether `s` takes more than `limit` bytes in UTF-8. A text of more UTF-16
/// units than that always does, so a huge one is not read.
fn longer_than_utf8(s : String, limit : Int32) -> Bool {
  if s.length() > limit {
    return true
  }
  let mut bytes = 0
  for c in s {
    let c = c.to_int()
    bytes += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
  }
  bytes > limit
}

///|
/// The order of two texts by code point, which is that of their UTF-8 bytes
/// (`String`'s own `compare` puts the shorter first, and UTF-16 units put
/// U+E000 to U+FFFF after the characters beyond them).
fn compare_code_points(a : String, b : String) -> Int32 {
  let rank = (unit : UInt16) => {
    let unit = unit.to_int()
    if unit is (0xD800..<=0xDFFF) {
      unit + 0x10000
    } else {
      unit
    }
  }
  let common = a.length().min(b.length())
  for i in 0..<common {
    if a[i] != b[i] {
      return rank(a[i]).compare(rank(b[i]))
    }
  }
  a.length().compare(b.length())
}

///|
/// A number as Rust's `{}` prints it: the shortest decimal that reads back,
/// written out in full (`100000000000000000000000`, `0.0000001`), a whole value
/// without `.0`.
fn display_number(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  let sign = if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) { "-" } else { "" }
  if x.is_inf() {
    return sign + "inf"
  }
  let s = x.abs().to_string()
  guard s.split_once("e") is Some((mantissa, power)) else { return sign + s }
  let power = @string.parse_int(power) catch { _ => return sign + s }
  let (whole, fraction) = mantissa.split_once(".").unwrap_or((mantissa, ""))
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
/// The number a text of ASCII digits, points and an exponent stands for, as
/// Rust's `str::parse` reads it (`5.` and `.5` are numbers, and one too large
/// is infinite); None when it is none.
fn parse_number(t : String) -> Double? {
  let mut digits = 0
  let mut points = 0
  for c in t {
    match c {
      '0'..<='9' => digits += 1
      '.' => points += 1
      _ => break
    }
  }
  guard digits > 0 && points <= 1 else { return None }
  // The shape is right, so the only failure left is a number out of range.
  Some(@string.parse_double(t) catch { _ => infinity })
}

///|
let infinity : Double = 1.0 / 0.0

///|
let pi : Double = 3.141592653589793

///|
/// Rust's `f64::EPSILON`, 2⁻⁵².
let epsilon : Double = 2.220446049250313e-16

///|
fn is_finite(x : Double) -> Bool {
  !(x.is_nan() || x.is_inf())
}

///|
/// Rust's `f64::signum`, for a number that is not zero.
fn signum(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x < 0.0 {
    -1.0
  } else {
    1.0
  }
}

///|
/// Rust's `f64::rem_euclid`.
fn rem_euclid(x : Double, y : Double) -> Double {
  let r = x % y
  if r < 0.0 {
    r + y.abs()
  } else {
    r
  }
}
