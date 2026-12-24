// Numbers as the original writes them.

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
/// The whole number nearest |`x`| × 10^`k`, an even one where two are as near.
fn tenths(x : Double, k : Int32) -> @bigint.BigInt {
  let bits = x.abs().reinterpret_as_uint64()
  let exponent = (bits >> 52).to_int()
  let fraction = bits & 0xFFFFFFFFFFFFFUL
  // |`x`| is `mantissa` × 2^`power`, exactly.
  let (mantissa, power) = if exponent == 0 {
    (fraction, -1074)
  } else {
    (fraction | 0x10000000000000UL, exponent - 1075)
  }
  let mut over = @bigint.BigInt::from_uint64(mantissa)
  let mut under = 1N
  let ten = 10N.pow(@bigint.BigInt::from_int(k.abs()))
  if k >= 0 {
    over = over * ten
  } else {
    under = under * ten
  }
  if power >= 0 {
    over = over << power
  } else {
    under = under << -power
  }
  let down = over / under
  let order = ((over - down * under) << 1).compare(under)
  if order > 0 || (order == 0 && !(down % 2N).is_zero()) {
    down + 1N
  } else {
    down
  }
}

///|
/// Rust's `{x:.places$e}`, for one place or more.
fn show_exponent(x : Double, places : Int32) -> String {
  if x == 0.0 || x.is_nan() || x.is_inf() {
    return shown(x)
  }
  // The power of ten that leaves `places` + 1 digits.
  let mut e = @det.log10(x.abs()).floor().to_int()
  let size = places + 1
  let mut digits = tenths(x, places - e).to_string()
  if digits.length() < size {
    e -= 1
    digits = tenths(x, places - e).to_string()
  } else if digits.length() > size {
    e += 1
    digits = tenths(x, places - e).to_string()
  }
  let sign = if x < 0.0 { "-" } else { "" }
  "\{sign}\{digits[:1]}.\{digits[1:]}e\{e}"
}

///|
/// Rust's `{x:.places$}`, for one place or more.
fn show_fixed(x : Double, places : Int32) -> String {
  if x.is_nan() || x.is_inf() {
    return shown(x)
  }
  let whole = tenths(x, places)
  let digits = whole.to_string()
  let missing = places + 1 - digits.length()
  let digits = if missing > 0 { "0".repeat(missing) + digits } else { digits }
  let point = digits.length() - places
  let sign = if x.reinterpret_as_int64() < 0L { "-" } else { "" }
  "\{sign}\{digits[:point]}.\{digits[point:]}"
}
