// Numbers as a design file has them. The original gets this from its `serde_json`
// and `zmij` crates; written here from what they put in files, not from their code.

///|
/// The shortest text that reads back as `x`: with a point always, and with an
/// exponent below 0.00001 and from 1e16 up. What is no finite number is `null`.
pub fn number(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    return "null"
  }
  if x == 0.0 {
    return if x.reinterpret_as_int64() < 0L { "-0.0" } else { "0.0" }
  }
  let (digits, exponent) = shortest(x.abs())
  let out = StringBuilder()
  if x < 0.0 {
    out.write_char('-')
  }
  let n = digits.length()
  if exponent < -5 || exponent > 15 {
    out.write_view(digits[:1])
    if n > 1 {
      out.write_char('.')
      out.write_view(digits[1:])
    }
    out.write_string(if exponent < 0 { "e" } else { "e+" })
    out.write_string(exponent.to_string())
  } else if exponent < 0 {
    out.write_string("0.")
    out.write_string("0".repeat(-exponent - 1))
    out.write_string(digits)
  } else if n <= exponent + 1 {
    out.write_string(digits)
    out.write_string("0".repeat(exponent + 1 - n))
    out.write_string(".0")
  } else {
    out.write_view(digits[:exponent + 1])
    out.write_char('.')
    out.write_view(digits[exponent + 1:])
  }
  out.to_string()
}

///|
/// The digits of a positive number, from its first to its last that is not 0, and
/// the power of ten its first digit stands for.
fn shortest(x : Double) -> (String, Int32) {
  // The core library finds the same shortest digits; only its layout differs.
  let digits = StringBuilder()
  let mut point : Int32? = None
  let mut power = 0
  let mut exponent_sign = 0
  let mut seen = 0
  // Zeros between the point and the first digit.
  let mut leading = 0
  for c in x.to_string() {
    match c {
      '.' => point = Some(seen)
      'e' | 'E' => exponent_sign = 1
      '-' => exponent_sign = -1
      '+' => ()
      _ => {
        let d = c.to_int() - '0'.to_int()
        if exponent_sign != 0 {
          power = power * 10 + d
        } else if seen == 0 && d == 0 {
          if point is Some(_) {
            leading += 1
          }
        } else {
          digits.write_char(c)
          seen += 1
        }
      }
    }
  }
  let all = digits.to_string()
  let mut end = all.length()
  while end > 1 && all[end - 1] == '0' {
    end -= 1
  }
  let whole = point.unwrap_or(seen)
  let first = if whole > 0 { whole - 1 } else { -leading - 1 }
  (all[:end].to_owned(), first + power * exponent_sign)
}
