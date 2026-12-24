///|
/// The digits of a positive number as core prints it, `text`, without leading or
/// trailing zeros, and the power of ten of the first one: it is `d.ddd × 10^e`.
/// Core prints the shortest digits that name the number.
fn shortest_digits(text : String) -> (String, Int32) {
  let digits = StringBuilder()
  let mut point = None
  let mut seen = 0
  let mut exponent = 0
  for i, c in text {
    match c {
      '0'..<='9' => {
        digits.write_char(c)
        seen += 1
      }
      '.' => point = Some(seen)
      _ => {
        // `e-7` or `e+21`
        let mut negative = false
        for d in text[i + 1:] {
          match d {
            '-' => negative = true
            '0'..<='9' => exponent = exponent * 10 + (d.to_int() - '0'.to_int())
            _ => ()
          }
        }
        if negative {
          exponent = -exponent
        }
        break
      }
    }
  }
  let all = digits.to_string()
  let significant = all.trim_start(chars="0")
  let zeros = all.length() - significant.length()
  (
    significant.trim_end(chars="0").to_owned(),
    point.unwrap_or(seen) - zeros - 1 + exponent,
  )
}

///|
fn is_negative(x : Double) -> Bool {
  x.reinterpret_as_int64() < 0L
}

///|
/// `x` where it has no digits to print: not a number, infinite or zero.
fn special(x : Double, zero : String) -> String? {
  if x.is_nan() {
    return Some("NaN")
  }
  let text = if x == 0.0 {
    zero
  } else if x.is_inf() {
    "inf"
  } else {
    return None
  }
  Some(if is_negative(x) { "-" + text } else { text })
}

///|
/// `x` as Rust's `{}` writes it: the shortest digits that read back as `x`,
/// never with an exponent, whole numbers without a point, and `-0` with its
/// sign. (`Double::to_string` writes exponents from 1e21 up and below 1e-6, and
/// `-0` as `0`.)
fn plain(x : Double) -> String {
  if special(x, "0") is Some(text) {
    return text
  }
  written_out(x < 0.0, x.abs().to_string())
}

///|
/// `x` as Rust's `{}` writes an `f32`: as `plain`, with the shortest digits that
/// tell it from the other single-precision numbers.
fn plain_float(x : Float) -> String {
  if special(x.to_double(), "0") is Some(text) {
    return text
  }
  written_out(x < 0.0, x.abs().to_string())
}

///|
/// The number that core prints as `text`, without an exponent.
fn written_out(negative : Bool, text : String) -> String {
  let (digits, exponent) = shortest_digits(text)
  let out = StringBuilder()
  if negative {
    out.write_char('-')
  }
  let whole = exponent + 1
  let n = digits.length()
  if whole <= 0 {
    out.write_string("0.")
    out.write_string("0".repeat(-whole))
    out.write_string(digits)
  } else if whole >= n {
    out.write_string(digits)
    out.write_string("0".repeat(whole - n))
  } else {
    out.write_view(digits[:whole])
    out.write_char('.')
    out.write_view(digits[whole:])
  }
  out.to_string()
}

///|
/// `x` as Rust's `{:e}` writes it: `1.5e-7`, `2e0`, `0e0`.
fn scientific(x : Double) -> String {
  if special(x, "0e0") is Some(text) {
    return text
  }
  let (digits, exponent) = shortest_digits(x.abs().to_string())
  let sign = if x < 0.0 { "-" } else { "" }
  let point = if digits.length() > 1 { "." } else { "" }
  "\{sign}\{digits[:1]}\{point}\{digits[1:]}e\{exponent}"
}

///|
/// A single-precision fraction from 0 to 1 as Rust's `{:.3}` writes it: the
/// exact value rounded to three places, a tie to the even digit.
fn three_places(x : Float) -> String {
  let sign = if x.reinterpret_as_int() < 0 { "-" } else { "" }
  // Exact: 24 bits times a thousand fit a double.
  let thousandths = x.to_double().abs() * 1000.0
  let below = thousandths.floor()
  let rest = thousandths - below
  let mut n = below.to_int()
  if rest > 0.5 || (rest == 0.5 && n % 2 == 1) {
    n += 1
  }
  "\{sign}\{n / 1000}.\{(n % 1000).to_string().pad_start(3, '0')}"
}

///|
/// Whether `token` is a number as Rust's `parse::<f64>` takes one: a sign, then
/// `inf`, `infinity` or `nan` in any case, or digits with at most one point and
/// an exponent. (`parse_double` takes underscores too.)
fn is_float(token : StringView) -> Bool {
  let n = token.length()
  let at = (i : Int32) => if i < n { token[i].to_int() } else { -1 }
  let digits_from = (i : Int32) => {
    let mut i = i
    while at(i) is (0x30..<=0x39) {
      i += 1
    }
    i
  }
  let start = if at(0) is ('+' | '-') { 1 } else { 0 }
  let word = token.clamped_view(start~)
  if word.equal_ignore_ascii_case("inf") ||
    word.equal_ignore_ascii_case("infinity") ||
    word.equal_ignore_ascii_case("nan") {
    return true
  }
  let mut end = digits_from(start)
  let mut digits = end - start
  if at(end) == '.' {
    let fraction = digits_from(end + 1)
    digits += fraction - end - 1
    end = fraction
  }
  if digits == 0 {
    return false
  }
  if at(end) is ('e' | 'E') {
    let from = if at(end + 1) is ('+' | '-') { end + 2 } else { end + 1 }
    end = digits_from(from)
    if end == from {
      return false
    }
  }
  end == n
}

///|
/// `token` as a double, rounded to the nearest; `None` if it is not a number.
fn parse_double(token : StringView) -> Double? {
  guard is_float(token) else { return None }
  Some(
    // The one error left for a well-formed number: past the largest double,
    // which Rust reads as infinite.
    @string.parse_double(token) catch {
      _ if token.has_prefix("-") => @double.neg_infinity
      _ => @double.infinity
    },
  )
}

///|
/// The digits of a decimal number, without leading or trailing zeros, and the
/// power of ten of the first one. `token` is one `is_float` takes, with digits
/// that are not all zero.
fn decimal_digits(token : StringView) -> (StringView, Int64) {
  let digits = StringBuilder()
  let mut point = None
  let mut seen = 0
  let mut exponent = 0L
  let mut negative = false
  let mut in_exponent = false
  for c in token {
    match c {
      '0'..<='9' if in_exponent =>
        // Past any exponent a text of this length can balance.
        if exponent < 1_000_000_000_000L {
          exponent = exponent * 10L + (c.to_int() - '0'.to_int()).to_int64()
        }
      '0'..<='9' => {
        digits.write_char(c)
        seen += 1
      }
      '.' => point = Some(seen)
      'e' | 'E' => in_exponent = true
      '-' if in_exponent => negative = true
      _ => ()
    }
  }
  let all = digits.to_string()
  let significant = all.trim_start(chars="0")
  let zeros = all.length() - significant.length()
  let shift = if negative { -exponent } else { exponent }
  (
    significant.trim_end(chars="0"),
    (point.unwrap_or(seen) - zeros - 1).to_int64() + shift,
  )
}

///|
/// How the decimal number `token` compares in size with `x`, exactly. `x` is
/// finite and not zero.
fn compare_size(token : StringView, x : Double) -> Int32 {
  // |x| = mantissa · 2^power, written out in full: a negative power of two is
  // the same power of five with the point moved.
  let raw = x.abs().reinterpret_as_uint64()
  let biased = (raw >> 52).to_int()
  let fraction = raw & 0xF_FFFF_FFFF_FFFFUL
  let (mantissa, power) = if biased == 0 {
    (fraction, -1074)
  } else {
    (fraction | 0x10_0000_0000_0000UL, biased - 1075)
  }
  let mantissa = @bigint.BigInt::from_uint64(mantissa)
  let (whole, shift) = if power >= 0 {
    (mantissa.shl(power), 0)
  } else {
    let five = @bigint.BigInt::from_int(5)
    (mantissa * five.pow(@bigint.BigInt::from_int(-power)), power)
  }
  let text = whole.to_string()
  let exponent = (text.length() - 1 + shift).to_int64()
  let (digits, own) = decimal_digits(token)
  if own != exponent {
    return own.compare(exponent)
  }
  digits.lexical_compare(text.trim_end(chars="0"))
}

///|
/// `token` as a single-precision number, rounded once from its decimal digits.
/// Rounding to a double first can land just between two floats and then go the
/// wrong way; those cases are settled by the digits.
fn parse_float(token : StringView) -> Float? {
  guard parse_double(token) is Some(wide) else { return None }
  let near = Float::from_double(wide)
  if near.to_double() == wide || !@values.is_finite(wide) || near.is_inf() {
    return Some(near)
  }
  // The float on the other side of `wide`.
  let magnitude = near.abs()
  let step = if magnitude.to_double() < wide.abs() { 1 } else { -1 }
  let other = Float::reinterpret_from_int(magnitude.reinterpret_as_int() + step)
  let gap = (wide.abs() - magnitude.to_double()).abs()
  if other.is_inf() || (other.to_double() - wide.abs()).abs() != gap {
    return Some(near)
  }
  let order = compare_size(token, wide)
  let size = if order * step > 0 { other } else { magnitude }
  // At the exact middle `near` is already the even one.
  Some(if wide < 0.0 { -size } else { size })
}

///|
/// `token` as an integer: a sign and digits. `None` if it is anything else or
/// does not fit.
fn parse_integer(token : StringView) -> Int64? {
  let (negative, digits) = match token {
    ['-', .. rest] => (true, rest)
    ['+', .. rest] => (false, rest)
    _ => (false, token)
  }
  if digits.is_empty() {
    return None
  }
  let mut value = 0L
  for c in digits {
    guard c is ('0'..<='9') else { return None }
    let digit = (c.to_int() - '0'.to_int()).to_int64()
    // Counted downwards: the least integer has no positive twin.
    if value < (-0x7FFF_FFFF_FFFF_FFFFL - 1L + digit) / 10L {
      return None
    }
    value = value * 10L - digit
  }
  if negative {
    Some(value)
  } else if value == -0x7FFF_FFFF_FFFF_FFFFL - 1L {
    None
  } else {
    Some(-value)
  }
}

///|
/// `token` as Rust's `parse::<u32>` reads it: no minus sign.
fn parse_index(token : StringView) -> UInt32? {
  if token.has_prefix("-") {
    return None
  }
  match parse_integer(token) {
    Some(v) if v <= 0xFFFF_FFFFL => Some(v.reinterpret_as_uint64().to_uint())
    _ => None
  }
}
