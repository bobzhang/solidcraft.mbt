// Numbers and text as Rust has them: `{}` of an `f64` (`point_expr` in
// `crates/doc/src/document.rs`) and of a `serde_json::Number` (`ProfileSpec` in
// `crates/doc/src/frame.rs`).

///|
/// A number as Rust's `{}` prints it: the shortest decimal that reads back, written out
/// in full, a whole value without `.0`.
fn plain(x : Double) -> String {
  let text = @jsontext.number(x)
  guard text.split_once("e") is Some((mantissa, power)) else {
    return text.strip_suffix(".0").unwrap_or(text).to_owned()
  }
  let power = @string.parse_int(power) catch { _ => return text }
  let (sign, mantissa) = match mantissa.strip_prefix("-") {
    Some(rest) => ("-", rest)
    None => ("", mantissa)
  }
  // One digit is before the point, and the point goes further than the digits reach.
  let digits = mantissa.replace(old=".", new="")
  if power < 0 {
    "\{sign}0.\{"0".repeat(-power - 1)}\{digits}"
  } else {
    "\{sign}\{digits}\{"0".repeat(power + 1 - digits.length())}"
  }
}

///|
/// A number as `serde_json` prints one it read from `repr`: a whole one of 64 bits as it
/// is, any other as a double.
fn as_json(value : Double, repr : String?) -> String {
  match repr {
    Some(repr) if repr != "-0" && is_int64(repr) => repr
    None if value == value.floor() &&
      value.abs() < 9007199254740992.0 &&
      !(value == 0.0 && 1.0 / value < 0.0) => plain(value)
    _ => @jsontext.number(value)
  }
}

///|
/// Is a JSON number whole, and within what 64 bits hold.
fn is_int64(repr : String) -> Bool {
  if repr.contains_any(chars=".eE") {
    return false
  }
  match repr.strip_prefix("-") {
    Some(digits) => fits(digits, "9223372036854775808")
    None => fits(repr, "18446744073709551615")
  }
}

///|
fn fits(digits : StringView, largest : String) -> Bool {
  digits.length() < largest.length() ||
  (digits.length() == largest.length() && digits.lexical_compare(largest) <= 0)
}

///|
/// Has a text nothing but white space.
fn blank(text : String) -> Bool {
  text.iter().all(c => c.is_whitespace())
}

///|
fn utf8_length(text : StringView) -> Int32 {
  let mut length = 0
  for c in text {
    length += if c < '\u{80}' {
      1
    } else if c < '\u{800}' {
      2
    } else if c < '\u{10000}' {
      3
    } else {
      4
    }
  }
  length
}
