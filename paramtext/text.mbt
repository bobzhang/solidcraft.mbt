// Text and number helpers that behave as the Rust standard library's do. `expr` has
// the same trimming and `{}` for itself.

///|
/// Whether a UTF-16 unit is Unicode white space, none of which takes two units.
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
/// `s` without the Unicode white space around it.
fn trim(s : StringView) -> StringView {
  let s = trim_start(s)
  let mut end = s.length()
  while end > 0 && is_space_unit(s[end - 1]) {
    end -= 1
  }
  s[:end]
}

///|
/// How many bytes a character takes in UTF-8.
fn utf8_len(c : Char) -> Int32 {
  let c = c.to_int()
  if c < 0x80 {
    1
  } else if c < 0x800 {
    2
  } else if c < 0x10000 {
    3
  } else {
    4
  }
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
    bytes += utf8_len(c)
  }
  bytes > limit
}

///|
/// Rust's `char::is_alphabetic`, or `_`.
fn starts_name(c : Char) -> Bool {
  if c.is_ascii() {
    c.is_ascii_alphabetic() || c == '_'
  } else {
    @expr.is_name_shaped(c.to_string())
  }
}

///|
/// Rust's `char::is_alphanumeric`, or `_` or `.`.
fn continues_name(c : Char) -> Bool {
  if c.is_ascii() {
    c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_' || c == '.'
  } else {
    @expr.is_name_shaped("a\{c}")
  }
}

///|
/// Whether the ASCII quote `q` comes an odd number of times in a row anywhere, so
/// that not all of them are doubled.
fn has_single(s : StringView, q : UInt16) -> Bool {
  let mut odd = false
  for i in 0..<s.length() {
    if s[i] == q {
      odd = !odd
    } else if odd {
      return true
    }
  }
  odd
}

///|
/// A number as Rust's `{}` writes it: the shortest decimal that reads back,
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
/// A finite number with `decimals` decimals, as Rust's `{:.*}` writes it: rounded
/// from its exact value, a tie to the even digit. One that rounds to zero gets no
/// minus sign, which Rust writes and `show_number` then takes off.
fn fixed(x : Double, decimals : Int32) -> String {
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
    10N.pow(@bigint.BigInt::from_int(decimals))
  let whole = if power >= 0 {
    scaled << power
  } else {
    let down = scaled >> -power
    let rest = scaled - (down << -power)
    let half = 1N << (-power - 1)
    let order = rest.compare(half)
    if order > 0 || (order == 0 && !(down % 2N).is_zero()) {
      down + 1N
    } else {
      down
    }
  }
  let sign = if x < 0.0 && !whole.is_zero() { "-" } else { "" }
  let digits = whole.to_string()
  if decimals == 0 {
    return sign + digits
  }
  let missing = decimals + 1 - digits.length()
  let digits = if missing > 0 { "0".repeat(missing) + digits } else { digits }
  let point = digits.length() - decimals
  "\{sign}\{digits[:point]}.\{digits[point:]}"
}
