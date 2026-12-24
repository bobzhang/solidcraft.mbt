///|
/// Why compressed data could not be expanded. It shows as its message.
#derive(Eq, Debug)
pub(all) suberror InflateError {
  /// The data breaks the format.
  Corrupt(String)
  /// The data expands to more than this many bytes.
  OverLimit(Int32)
}

///|
pub impl Show for InflateError with fn output(self, logger) {
  logger.write_string(
    match self {
      Corrupt(message) => "corrupt deflate data: \{message}"
      OverLimit(limit) => "the data expands to more than \{limit} bytes"
    },
  )
}

///|
pub extend InflateError with Show::{to_string}

///|
/// The most bits looked up at once; longer codes are found one bit at a time.
const ROOT_BITS : Int32 = 10

///|
/// A Huffman code to read with, from the lengths of its symbols' codes (3.2.2).
priv struct Decoder {
  /// By the next bits, the first one lowest: the symbol times 16 plus its code's
  /// length, or 0 where the code is longer or there is none. As long as the
  /// longest code needs, `ROOT_BITS` at most, so a small code is cheap to make.
  root : FixedArray[Int32]
  /// How many codes there are of each length.
  count : FixedArray[Int32]
  /// The symbols in the order of their codes.
  symbols : FixedArray[Int32]
}

///|
/// The code of `lengths[from:to]`. The lengths must use up the whole space of
/// codes; a code of one symbol with one bit is allowed too, and one of none,
/// which can't be read with.
fn Decoder::new(
  lengths : FixedArray[Int32],
  from : Int32,
  to : Int32,
) -> Decoder raise InflateError {
  let count = FixedArray::make(MAX_CODE_BITS + 1, 0)
  for i in from..<to {
    count[lengths[i]] += 1
  }
  let used = to - from - count[0]
  count[0] = 0
  // The first code and the first place in `symbols` of each length.
  let codes = FixedArray::make(MAX_CODE_BITS + 1, 0)
  let places = FixedArray::make(MAX_CODE_BITS + 1, 0)
  let mut code = 0
  let mut place = 0
  let mut left = 1
  for n in 1..<=MAX_CODE_BITS {
    left = left * 2 - count[n]
    if left < 0 {
      raise Corrupt("a set of code lengths is over-subscribed")
    }
    code = code << 1
    codes[n] = code
    places[n] = place
    code += count[n]
    place += count[n]
  }
  if left > 0 && used > 0 && !(used == 1 && count[1] == 1) {
    raise Corrupt("a set of code lengths is incomplete")
  }
  let mut longest = MAX_CODE_BITS
  while longest > 1 && count[longest] == 0 {
    longest -= 1
  }
  let root_bits = if longest < ROOT_BITS { longest } else { ROOT_BITS }
  let root = FixedArray::make(1 << root_bits, 0)
  let symbols = FixedArray::make(used, 0)
  for i in from..<to {
    let n = lengths[i]
    if n == 0 {
      continue
    }
    symbols[places[n]] = i - from
    places[n] += 1
    if n <= root_bits {
      let entry = ((i - from) << 4) | n
      let mut at = reversed(codes[n], n)
      while at < root.length() {
        root[at] = entry
        at += 1 << n
      }
    }
    codes[n] += 1
  }
  { root, count, symbols, }
}

///|
priv struct Inflater {
  data : BytesView
  /// The next byte to take into `bits`.
  mut at : Int32
  /// Bits taken and not used, the next one lowest, and how many they are.
  mut bits : UInt32
  mut held : Int32
  limit : Int32
  /// The fixed codes, once a block has used them.
  mut fixed : (Decoder, Decoder)?
  mut out : FixedArray[Byte]
  mut size : Int32
}

///|
/// Take whole bytes while they fit: 25 bits or more, but at the end of the data.
fn Inflater::refill(self : Inflater) -> Unit {
  while self.held <= 24 && self.at < self.data.length() {
    self.bits = self.bits | (self.data[self.at].to_uint() << self.held)
    self.at += 1
    self.held += 8
  }
}

///|
/// The next `n` bits (up to 16) as a number, the first one lowest.
fn Inflater::take(self : Inflater, n : Int32) -> Int32 raise InflateError {
  if self.held < n {
    self.refill()
    if self.held < n {
      raise Corrupt("the data ends early")
    }
  }
  let v = (self.bits & ((1U << n) - 1)).reinterpret_as_int()
  self.bits = self.bits >> n
  self.held -= n
  v
}

///|
/// The next symbol of a code.
fn Inflater::symbol(
  self : Inflater,
  decoder : Decoder,
) -> Int32 raise InflateError {
  if self.held < MAX_CODE_BITS {
    self.refill()
  }
  let root = decoder.root
  let entry = root[self.bits.reinterpret_as_int() & (root.length() - 1)]
  let (symbol, n) = if entry != 0 {
    (entry >> 4, entry & 15)
  } else {
    // Codes of one length are consecutive numbers, after twice the last one of
    // the length before: follow the bits until the number is in the range.
    let mut code = 0
    let mut first = 0
    let mut place = 0
    let mut n = 1
    let mut bits = self.bits
    while n <= MAX_CODE_BITS {
      code = (code << 1) | (bits & 1).reinterpret_as_int()
      bits = bits >> 1
      let count = decoder.count[n]
      if code - first < count {
        break
      }
      place += count
      first = (first + count) << 1
      n += 1
    }
    if n > MAX_CODE_BITS {
      raise Corrupt(
        if self.held < MAX_CODE_BITS {
          "the data ends early"
        } else {
          "a code that stands for nothing"
        },
      )
    }
    (decoder.symbols[place + code - first], n)
  }
  if n > self.held {
    raise Corrupt("the data ends early")
  }
  self.bits = self.bits >> n
  self.held -= n
  symbol
}

///|
/// Make room for `n` more bytes, which must be within the limit.
fn Inflater::reserve(self : Inflater, n : Int32) -> Unit raise InflateError {
  if n > self.limit - self.size {
    raise OverLimit(self.limit)
  }
  let need = self.size + n
  let have = self.out.length()
  if need > have {
    let double = if have > self.limit / 2 { self.limit } else { have * 2 }
    let grown = FixedArray::make(
      if double < need {
        need
      } else {
        double
      },
      b'\x00',
    )
    self.out.blit_to(grown, len=self.size)
    self.out = grown
  }
}

///|
/// A block of bytes as they are (3.2.4).
fn Inflater::stored(self : Inflater) -> Unit raise InflateError {
  // The rest of the byte is skipped; whole bytes taken go back.
  self.at -= self.held / 8
  self.bits = 0
  self.held = 0
  guard self.data.clamped_view(start=self.at) is [a, b, c, d, ..] else {
    raise Corrupt("the data ends early")
  }
  let length = a.to_int() | (b.to_int() << 8)
  let check = c.to_int() | (d.to_int() << 8)
  if (length ^ check) != 0xFFFF {
    raise Corrupt("a stored block's length disagrees with its complement")
  }
  self.at += 4
  if length > self.data.length() - self.at {
    raise Corrupt("the data ends early")
  }
  self.reserve(length)
  self.out.blit_from_bytesview(
    self.size,
    self.data.clamped_view(start=self.at, end=self.at + length),
  )
  self.at += length
  self.size += length
}

///|
/// The two codes at the head of a dynamic block (3.2.7).
fn Inflater::codes(self : Inflater) -> (Decoder, Decoder) raise InflateError {
  let literals = self.take(5) + 257
  let distances = self.take(5) + 1
  let used = self.take(4) + 4
  if literals > END_OF_BLOCK + 1 + LENGTH_SYMBOLS {
    raise Corrupt("too many length symbols")
  }
  if distances > DISTANCE_SYMBOLS {
    raise Corrupt("too many distance symbols")
  }
  let lengths = FixedArray::make(19, 0)
  for i in 0..<used {
    lengths[code_length_order[i]] = self.take(3)
  }
  let decoder = Decoder::new(lengths, 0, 19)
  // The lengths of both codes are one run: a repeat may cross from one to the
  // other.
  let total = literals + distances
  let lengths = FixedArray::make(total, 0)
  let mut i = 0
  while i < total {
    let symbol = self.symbol(decoder)
    if symbol < 16 {
      lengths[i] = symbol
      i += 1
      continue
    }
    let (value, times) = if symbol == 16 {
      if i == 0 {
        raise Corrupt("a repeat of the length before the first")
      }
      (lengths[i - 1], self.take(2) + 3)
    } else if symbol == 17 {
      (0, self.take(3) + 3)
    } else {
      (0, self.take(7) + 11)
    }
    if times > total - i {
      raise Corrupt("more code lengths than symbols")
    }
    for _ in 0..<times {
      lengths[i] = value
      i += 1
    }
  }
  if lengths[END_OF_BLOCK] == 0 {
    raise Corrupt("a block without an end")
  }
  (Decoder::new(lengths, 0, literals), Decoder::new(lengths, literals, total))
}

///|
/// The literals and matches of a block up to its end (3.2.3).
fn Inflater::compressed(
  self : Inflater,
  literals : Decoder,
  distances : Decoder,
) -> Unit raise InflateError {
  while true {
    let symbol = self.symbol(literals)
    if symbol < END_OF_BLOCK {
      if self.size >= self.out.length() {
        self.reserve(1)
      }
      self.out[self.size] = symbol.to_byte()
      self.size += 1
      continue
    }
    if symbol == END_OF_BLOCK {
      return
    }
    let i = symbol - END_OF_BLOCK - 1
    if i >= LENGTH_SYMBOLS {
      raise Corrupt("a length symbol that is not used")
    }
    let length = length_base[i] + self.take(length_extra(i))
    let i = self.symbol(distances)
    if i >= DISTANCE_SYMBOLS {
      raise Corrupt("a distance symbol that is not used")
    }
    let distance = distance_base[i] + self.take(distance_extra(i))
    if distance > self.size {
      raise Corrupt("a match from before the start")
    }
    self.reserve(length)
    let out = self.out
    let from = self.size - distance
    if distance >= length {
      out.blit_to(out, len=length, src_offset=from, dst_offset=self.size)
    } else {
      // The match runs into what it writes.
      for k in 0..<length {
        out[self.size + k] = out[from + k]
      }
    }
    self.size += length
  }
}

///|
/// Expand the deflate stream at the start of `data` (RFC 1951) to at most
/// `limit` bytes, and say how many bytes of `data` it takes up. The memory used
/// grows with what comes out, never past twice that and the limit.
pub fn inflate_prefix(
  data : BytesView,
  limit : Int32,
) -> (Bytes, Int32) raise InflateError {
  let limit = if limit < 0 { 0 } else { limit }
  let start = if data.length() < 1 << 20 {
    data.length() * 2 + 64
  } else {
    1 << 21
  }
  expand(data, limit, if start > limit { limit } else { start })
}

///|
/// No stream expands more often than this: 258 bytes from two bits.
const MOST_EXPANSION : Int64 = 1032

///|
/// Expand a stream that fills `data` and is said to make `size` bytes. With no
/// more memory than those need twice, as they are given as `Bytes` in the end.
fn inflate_sized(data : BytesView, size : Int32) -> Bytes raise InflateError {
  if size.to_int64() > data.length().to_int64() * MOST_EXPANSION {
    raise Corrupt("too short for what it is said to hold")
  }
  let (bytes, used) = expand(data, size, size)
  if used != data.length() {
    raise Corrupt("\{data.length() - used} byte(s) after the end")
  }
  bytes
}

///|
/// `inflate_prefix` with room for `start` bytes at first, at most `limit`.
fn expand(
  data : BytesView,
  limit : Int32,
  start : Int32,
) -> (Bytes, Int32) raise InflateError {
  let self : Inflater = {
    data,
    at: 0,
    bits: 0,
    held: 0,
    limit,
    fixed: None,
    out: FixedArray::make(start, b'\x00'),
    size: 0,
  }
  // Every block takes at least three bits, so this ends with the data.
  while true {
    let last = self.take(1) == 1
    match self.take(2) {
      0 => self.stored()
      1 => {
        let (l, d) = match self.fixed {
          Some(codes) => codes
          None => {
            let codes = (
              Decoder::new(fixed_literal_lengths, 0, 288),
              Decoder::new(fixed_distance_lengths, 0, 32),
            )
            self.fixed = Some(codes)
            codes
          }
        }
        self.compressed(l, d)
      }
      2 => {
        let (l, d) = self.codes()
        self.compressed(l, d)
      }
      _ => raise Corrupt("a block of a type that is not used")
    }
    if last {
      break
    }
  }
  let bytes = Bytes::from_array(self.out.clamped_view(end=self.size))
  (bytes, self.at - self.held / 8)
}

///|
/// Expand a deflate stream (RFC 1951) to at most `limit` bytes. It must fill
/// `data`: bytes after its end are an error.
pub fn inflate(data : BytesView, limit : Int32) -> Bytes raise InflateError {
  let (bytes, used) = inflate_prefix(data, limit)
  if used != data.length() {
    raise Corrupt("\{data.length() - used} byte(s) after the end")
  }
  bytes
}
