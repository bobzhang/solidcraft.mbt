// Numbers in a file's bytes.

///|
using @timeline {type Refused}

///|
fn[T] refuse(why : String) -> T raise Refused {
  raise Refused(why)
}

///|
/// The tens that a double holds exactly.
let tens : FixedArray[Double] = [
  1.0, 1.0e1, 1.0e2, 1.0e3, 1.0e4, 1.0e5, 1.0e6, 1.0e7, 1.0e8, 1.0e9, 1.0e10, 1.0e11,
  1.0e12, 1.0e13, 1.0e14, 1.0e15, 1.0e16, 1.0e17, 1.0e18, 1.0e19, 1.0e20, 1.0e21,
  1.0e22,
]

///|
/// A decimal number as Rust's `parse::<f64>` takes one: a sign, then digits with at most one point
/// and an exponent, or `inf`, `infinity` or `nan` in any case.
fn number(b : BytesView) -> Double? {
  let n = b.length()
  let mut i = 0
  let negative = n > 0 && b[0] == b'-'
  if n > 0 && b[0] is (b'-' | b'+') {
    i = 1
  }
  let start = i
  let mut value = 0.0
  // How many digits there are from the first that isn't 0, and how many places after the point.
  let mut digits = 0
  let mut places = 0
  let mut any = false
  let mut point = false
  while i < n {
    let c = b[i]
    if c is (b'0'..<=b'9') {
      any = true
      if digits > 0 || c != b'0' {
        digits += 1
      }
      if digits <= 15 {
        value = value * 10.0 + (c.to_int() - 48).to_double()
      }
      if point {
        places += 1
      }
    } else if c == b'.' && !point {
      point = true
    } else {
      break
    }
    i += 1
  }
  if !any {
    let word = text_of(b.clamped_view(start~)).to_lower()
    return match word {
      "nan" => Some(@double.not_a_number)
      "inf" | "infinity" =>
        Some(if negative { @double.neg_infinity } else { @double.infinity })
      _ => None
    }
  }
  let mut exponent = 0
  if i < n && b[i] is (b'e' | b'E') {
    i += 1
    let below = i < n && b[i] == b'-'
    if i < n && b[i] is (b'-' | b'+') {
      i += 1
    }
    let from = i
    while i < n && b[i] is (b'0'..<=b'9') {
      if exponent < 100_000 {
        exponent = exponent * 10 + (b[i].to_int() - 48)
      }
      i += 1
    }
    if i == from {
      return None
    }
    if below {
      exponent = -exponent
    }
  }
  if i != n {
    return None
  }
  let power = exponent - places
  if digits <= 15 && power >= -22 && power <= 22 {
    // Both numbers are exact, so the one rounding is right.
    let value = if power < 0 {
      value / tens[-power]
    } else {
      value * tens[power]
    }
    return Some(if negative { -value } else { value })
  }
  Some(@string.parse_double(text_of(b))) catch {
    // The one error left for a well-formed number: past the largest double.
    _ => Some(if negative { @double.neg_infinity } else { @double.infinity })
  }
}

///|
/// Bytes as text, what is no text as `�`.
fn text_of(b : BytesView) -> String {
  @utf8.decode_lossy(b)
}

///|
/// The start of a name or value from the file, for a message.
fn short(text : String) -> String {
  String::from_iter(text.iter().take(32))
}

///|
/// A whole number from 0 up, as Rust's `parse::<u64>` takes one.
fn whole(b : BytesView) -> UInt64? {
  let b = if b.length() > 1 && b[0] == b'+' { b[1:] } else { b }
  if b.is_empty() {
    return None
  }
  let mut value = 0UL
  for c in b {
    guard c is (b'0'..<=b'9') else { return None }
    let digit = (c.to_int() - 48).to_uint64()
    if value > (0xFFFF_FFFF_FFFF_FFFFUL - digit) / 10UL {
      return None
    }
    value = value * 10UL + digit
  }
  Some(value)
}

///|
/// The unsigned number of `size` bytes at `at`, its lowest first; `None` past the end.
fn unsigned(b : BytesView, at : Int32, size : Int32) -> UInt64? {
  if at < 0 || at > b.length() - size {
    return None
  }
  let mut value = 0UL
  for i in size>..0 {
    value = (value << 8) | b[at + i].to_uint64()
  }
  Some(value)
}

///|
/// The same of four bytes, which must be there.
fn word(b : BytesView, at : Int32) -> UInt32 {
  b[at].to_uint() |
  (b[at + 1].to_uint() << 8) |
  (b[at + 2].to_uint() << 16) |
  (b[at + 3].to_uint() << 24)
}

///|
/// White space as a file of text has it between numbers.
fn is_blank(c : Byte) -> Bool {
  c is (b' ' | b'\t' | b'\n' | b'\r' | b'\x0c')
}

///|
/// The words of a line.
fn split_words(line : BytesView) -> Array[BytesView] {
  let out = []
  let mut from = -1
  for i in 0..<line.length() {
    if is_blank(line[i]) || line[i] == b'\x0b' {
      if from >= 0 {
        out.push(line[from:i])
        from = -1
      }
    } else if from < 0 {
      from = i
    }
  }
  if from >= 0 {
    out.push(line[from:])
  }
  out
}
