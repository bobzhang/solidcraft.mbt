// What a request says, read as `crates/engine/src/params.rs` reads it, and numbers as it prints them.

///|
fn[T] refuse(why : String) -> T raise @timeline.Refused {
  raise @timeline.Refused::Refused(why)
}

///|
/// A finite number below 1e9.
fn number(value : Json?) -> Double? {
  match value {
    Some(Number(x, ..)) if @values.is_finite(x) && x.abs() < 1.0e9 => Some(x)
    _ => None
  }
}

///|
/// A whole number from 0.
fn whole(value : Json?) -> Int32? {
  match value {
    Some(Number(x, ..)) if x >= 0.0 && x <= 2147483647.0 && x.floor() == x =>
      Some(x.to_int())
    _ => None
  }
}

///|
/// A number that may be left out; one that is there and of no use is refused.
fn optional(
  asked : Map[String, Json],
  name : String,
) -> Double? raise @timeline.Refused {
  match asked.get(name) {
    None | Some(Null) => None
    given =>
      match number(given) {
        Some(x) => Some(x)
        None => refuse("`\{name}` must be a finite number below 1e9")
      }
  }
}

///|
/// A yes or no that may be left out.
fn flag(
  asked : Map[String, Json],
  name : String,
) -> Bool raise @timeline.Refused {
  match asked.get(name) {
    None | Some(Null | False) => false
    Some(True) => true
    _ => refuse("`\{name}` must be true or false")
  }
}

///|
/// A number as Rust's `{}` prints it: the shortest decimal that reads back, written out in full,
/// a whole one without `.0`.
fn shown(x : Double) -> String {
  let sign = if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) { "-" } else { "" }
  let text = x.abs().to_string()
  guard text.split_once("e") is Some((mantissa, power)) else {
    return sign + text
  }
  let power = @string.parse_int(power) catch { _ => return sign + text }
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
/// A number from 0 to 1e6 with two decimals.
fn hundredths(x : Double) -> String {
  let n = (x * 100.0).round().to_int64()
  "\{n / 100}.\{(n % 100).to_string().pad_start(2, '0')}"
}

///|
/// A number from 0 to 1e6 with three decimals.
fn thousandths(x : Double) -> String {
  let n = (x * 1000.0).round().to_int64()
  "\{n / 1000}.\{(n % 1000).to_string().pad_start(3, '0')}"
}
