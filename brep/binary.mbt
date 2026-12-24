// Bounded tagged binary values: integers and the bits of floats stay exact. Ported from
// solidcore/crates/solidcore-record/src/native/binary.rs. There a body is written as it
// serializes; here its value is built, checked with the same limits and errors in the same
// order, and written.

///|
/// The most bytes a string or a key may have.
const MAX_STRING : Int32 = 1 << 20

///|
/// The deepest a value may lie.
const MAX_NESTING : Int32 = 48

///|
priv struct Input {
  bytes : BytesView
  mut at : Int32
}

///|
fn Input::left(self : Input) -> Int32 {
  self.bytes.length() - self.at
}

///|
fn Input::take(self : Input, n : Int32) -> BytesView raise NativeError {
  if n < 0 || n > self.left() {
    raise NativeError("truncated value")
  }
  let head = self.bytes[self.at:self.at + n]
  self.at += n
  head
}

///|
/// A length, or the greatest `Int` for one past it: over every budget.
fn Input::length(self : Input) -> Int32 raise NativeError {
  let b = self.take(4)
  let n = b[0].to_uint() |
    (b[1].to_uint() << 8) |
    (b[2].to_uint() << 16) |
    (b[3].to_uint() << 24)
  if n > 0x7fffffff {
    0x7fffffff
  } else {
    n.reinterpret_as_int()
  }
}

///|
fn Input::word(self : Input) -> UInt64 raise NativeError {
  let b = self.take(8)
  let mut n = 0UL
  for i in 0..<8 {
    n = n | (b[i].to_uint64() << (8 * i))
  }
  n
}

///|
fn Input::string(self : Input) -> String raise NativeError {
  let n = self.length()
  if n > MAX_STRING {
    raise NativeError("string budget")
  }
  let bytes = self.take(n)
  if utf8_fault(bytes) is Some(why) {
    raise NativeError(why)
  }
  @utf8.decode(bytes) catch {
    _ => raise NativeError("invalid utf-8 sequence")
  }
}

///|
/// Where `bytes` are not UTF-8, in the words of Rust's `Utf8Error`.
fn utf8_fault(bytes : BytesView) -> String? {
  let n = bytes.length()
  let mut i = 0
  while i < n {
    let first = bytes[i].to_int()
    if first < 0x80 {
      i += 1
      continue
    }
    // How many bytes follow, and what the first of them may be.
    let (more, low, high) = match first {
      0xc2..<=0xdf => (1, 0x80, 0xbf)
      0xe0 => (2, 0xa0, 0xbf)
      0xed => (2, 0x80, 0x9f)
      0xe1..<=0xef => (2, 0x80, 0xbf)
      0xf0 => (3, 0x90, 0xbf)
      0xf1..<=0xf3 => (3, 0x80, 0xbf)
      0xf4 => (3, 0x80, 0x8f)
      _ => (0, 0, 0)
    }
    if more == 0 {
      return Some("invalid utf-8 sequence of 1 bytes from index \{i}")
    }
    for k in 1..<=more {
      if i + k >= n {
        return Some("incomplete utf-8 byte sequence from index \{i}")
      }
      let b = bytes[i + k].to_int()
      let (low, high) = if k == 1 { (low, high) } else { (0x80, 0xbf) }
      if b < low || b > high {
        return Some("invalid utf-8 sequence of \{k} bytes from index \{i}")
      }
    }
    i += more + 1
  }
  None
}

///|
fn Input::value(
  self : Input,
  depth : Int32,
  budget : Ref[Int32],
) -> Value raise NativeError {
  if depth > MAX_NESTING || budget.val <= 0 {
    raise NativeError("value budget/depth")
  }
  budget.val -= 1
  match self.take(1)[0].to_int() {
    0 => Null
    1 => Bool(false)
    2 => Bool(true)
    3 => signed(self.word().reinterpret_as_int64())
    4 => UInt(self.word())
    5 => {
      let x = self.word().reinterpret_as_double()
      if !@values.is_finite(x) {
        raise NativeError("non-finite number")
      }
      Float(x)
    }
    6 => String(self.string())
    7 | 8 as tag => {
      let n = self.length()
      if n > NATIVE_MAX_ITEMS || n > self.left() || n > budget.val {
        raise NativeError("collection budget")
      }
      if tag == 7 {
        let items = []
        for _ in 0..<n {
          items.push(self.value(depth + 1, budget))
        }
        Array(items)
      } else {
        let fields : Map[String, Value] = Map([])
        for _ in 0..<n {
          let key = self.string()
          if fields.contains(key) {
            raise NativeError("duplicate key")
          }
          fields[key] = self.value(depth + 1, budget)
        }
        Object(fields)
      }
    }
    _ => raise NativeError("unknown binary tag")
  }
}

///|
/// The tagged binary value at the start of `input`, and what follows it. Takes one from
/// `budget` for each value read.
pub fn read_value(
  input : BytesView,
  budget : Ref[Int32],
) -> (Value, BytesView) raise NativeError {
  let input = { bytes: input, at: 0, }
  let value = input.value(0, budget)
  (value, input.bytes[input.at:])
}

///|
/// The UTF-8 bytes of a string. Half a surrogate pair, which a Rust string can't hold,
/// counts and is written as U+FFFD.
fn utf8_length(s : String) -> Int32 {
  let mut n = 0
  for c in s {
    let c = c.to_int()
    n += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
  }
  n
}

///|
fn write_text(s : String, out : Buffer) -> Unit {
  out.write_uint_le(utf8_length(s).reinterpret_as_uint())
  for c in s {
    let c = c.to_int()
    if c < 0x80 {
      out.write_byte(c.to_byte())
    } else if c < 0x800 {
      out.write_byte((0xc0 | (c >> 6)).to_byte())
      out.write_byte((0x80 | (c & 0x3f)).to_byte())
    } else if c < 0x10000 {
      let c = if c >= 0xd800 && c < 0xe000 { 0xfffd } else { c }
      out.write_byte((0xe0 | (c >> 12)).to_byte())
      out.write_byte((0x80 | ((c >> 6) & 0x3f)).to_byte())
      out.write_byte((0x80 | (c & 0x3f)).to_byte())
    } else {
      out.write_byte((0xf0 | (c >> 18)).to_byte())
      out.write_byte((0x80 | ((c >> 12) & 0x3f)).to_byte())
      out.write_byte((0x80 | ((c >> 6) & 0x3f)).to_byte())
      out.write_byte((0x80 | (c & 0x3f)).to_byte())
    }
  }
}

///|
/// `value` appended to `out` as a tagged binary value, objects in key order. `encode` checks
/// a body's value first; this writes any (a hostile one, in tests).
pub fn write_value(value : Value, out : Buffer) -> Unit raise NativeError {
  write_at(value, out, 0)
}

///|
fn write_at(
  value : Value,
  out : Buffer,
  depth : Int32,
) -> Unit raise NativeError {
  if depth > MAX_NESTING || out.length() > MAX_BYTES {
    raise NativeError("encoding budget")
  }
  match value {
    Null => out.write_byte(0)
    Bool(b) => out.write_byte(if b { 2 } else { 1 })
    UInt(n) => {
      out.write_byte(4)
      out.write_uint64_le(n)
    }
    Int(n) => {
      out.write_byte(if n < 0 { 3 } else { 4 })
      out.write_int64_le(n)
    }
    Float(x) => {
      if !@values.is_finite(x) {
        raise NativeError("number")
      }
      out.write_byte(5)
      out.write_uint64_le(x.reinterpret_as_uint64())
    }
    String(s) => {
      out.write_byte(6)
      write_text(s, out)
    }
    Array(items) => {
      out.write_byte(7)
      out.write_uint_le(items.length().reinterpret_as_uint())
      for x in items {
        write_at(x, out, depth + 1)
      }
    }
    Object(fields) => {
      out.write_byte(8)
      out.write_uint_le(fields.length().reinterpret_as_uint())
      for entry in sorted_entries(fields) {
        write_text(entry.0, out)
        write_at(entry.1, out, depth + 1)
      }
    }
  }
  if out.length() > MAX_BYTES {
    raise NativeError("encoding size")
  }
}

///|
/// What writing a body counts: its values, and the bytes they take.
priv struct Writer {
  mut size : Int32
  mut values : Int32
}

///|
fn Writer::grow(self : Writer, n : Int32) -> Unit raise NativeError {
  self.size += n
  if self.size > MAX_BYTES {
    raise NativeError("encoding size")
  }
}

///|
/// Count a value at `depth` and its tag.
fn Writer::start(self : Writer, depth : Int32) -> Unit raise NativeError {
  if depth > MAX_NESTING {
    raise NativeError("nesting")
  }
  self.values += 1
  if self.values > MAX_VALUES {
    raise NativeError("value budget")
  }
  self.grow(1)
}

///|
fn Writer::text(self : Writer, n : Int32) -> Unit raise NativeError {
  if n > MAX_STRING {
    raise NativeError("string budget")
  }
  self.grow(4)
  self.grow(n)
}

///|
/// The limits on a value to write, met in the order its fields are declared in.
fn Writer::count(
  self : Writer,
  value : Value,
  depth : Int32,
) -> Unit raise NativeError {
  match value {
    Null | Bool(_) => self.start(depth)
    UInt(_) | Int(_) => {
      self.start(depth)
      self.grow(8)
    }
    Float(x) => {
      if x.abs() > 1.0e12 {
        raise NativeError("non-finite metadata")
      }
      self.start(depth)
      self.grow(8)
    }
    String(s) => {
      let n = utf8_length(s)
      if n > MAX_STRING {
        raise NativeError("string budget")
      }
      self.start(depth)
      self.text(n)
    }
    Array(items) => {
      self.start(depth)
      self.grow(4)
      for i, x in items {
        if i >= NATIVE_MAX_ITEMS {
          raise NativeError("array budget")
        }
        self.count(x, depth + 1)
      }
    }
    Object(fields) => {
      self.start(depth)
      self.grow(4)
      let mut i = 0
      for key, x in fields {
        if i >= NATIVE_MAX_ITEMS {
          raise NativeError("object budget")
        }
        i += 1
        self.text(utf8_length(key))
        self.count(x, depth + 1)
      }
    }
  }
}

///|
/// `value` appended to `out`, refused where the limits of a file refuse it: nesting past 48,
/// a string over 1 MiB, a list of more than `NATIVE_MAX_ITEMS`, a float over 1e12 in size,
/// more than `MAX_VALUES` values, more than `MAX_BYTES` in `out`.
fn write_serialized(value : Value, out : Buffer) -> Unit raise NativeError {
  ({ size: out.length(), values: 0, } : Writer).count(value, 0)
  write_at(value, out, 0)
}
