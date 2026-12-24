///|
/// Bits written the first one lowest.
priv struct BitWriter {
  out : @buffer.Buffer
  mut bits : UInt32
  mut held : Int32
}

///|
/// Write the low `n` bits (up to 16) of `v`, which has no others.
fn BitWriter::put(self : BitWriter, v : Int32, n : Int32) -> Unit {
  self.bits = self.bits | (v.reinterpret_as_uint() << self.held)
  self.held += n
  while self.held >= 8 {
    self.out.write_byte(self.bits.to_byte())
    self.bits = self.bits >> 8
    self.held -= 8
  }
}

///|
/// Go on at the next whole byte.
fn BitWriter::align(self : BitWriter) -> Unit {
  if self.held > 0 {
    self.out.write_byte(self.bits.to_byte())
  }
  self.bits = 0
  self.held = 0
}

///|
/// A Huffman code to write with: each symbol's code, its first bit lowest, and
/// how long it is (0 for a symbol without one).
priv struct Encoder {
  codes : FixedArray[Int32]
  lengths : FixedArray[Int32]
}

///|
/// The code with these lengths (3.2.2).
fn Encoder::new(lengths : FixedArray[Int32]) -> Encoder {
  let next = FixedArray::make(MAX_CODE_BITS + 2, 0)
  for n in lengths {
    if n > 0 {
      next[n + 1] += 1
    }
  }
  // From how many codes each length has to the first code of the next one.
  for n in 1..<=(MAX_CODE_BITS + 1) {
    next[n] = (next[n - 1] + next[n]) << 1
  }
  let codes = FixedArray::makei(lengths.length(), i => {
    let n = lengths[i]
    if n == 0 {
      0
    } else {
      let code = next[n]
      next[n] = code + 1
      reversed(code, n)
    }
  })
  { codes, lengths, }
}

///|
fn BitWriter::symbol(self : BitWriter, code : Encoder, symbol : Int32) -> Unit {
  self.put(code.codes[symbol], code.lengths[symbol])
}

///|
/// The best code lengths, none over `limit`, for symbols used `counts` times
/// (package-merge: Larmore and Hirschberg, 1990). At least two symbols get a
/// code, used or not, since some readers refuse a code of only one.
fn code_lengths(counts : FixedArray[Int32], limit : Int32) -> FixedArray[Int32] {
  let lengths = FixedArray::make(counts.length(), 0)
  let used = []
  for i, n in counts {
    if n > 0 {
      used.push((n, i))
    }
  }
  for i in 0..<2 {
    if used.length() < 2 && !used.any(u => u.1 == i) {
      used.push((0, i))
    }
  }
  used.sort()
  let n = used.length()
  // The list of each length, from the longest: the symbols and, from the list
  // before, its items in pairs, merged by weight. `is_symbol` tells which.
  let lists : Array[Array[Bool]] = []
  let mut weights : Array[Int64] = []
  for _ in 0..<limit {
    let merged = []
    let is_symbol = []
    let pairs = weights.length() / 2
    let mut s = 0
    let mut p = 0
    while s < n || p < pairs {
      let pair = if p < pairs {
        weights[2 * p] + weights[2 * p + 1]
      } else {
        0L
      }
      if s < n && (p == pairs || used[s].0.to_int64() <= pair) {
        merged.push(used[s].0.to_int64())
        is_symbol.push(true)
        s += 1
      } else {
        merged.push(pair)
        is_symbol.push(false)
        p += 1
      }
    }
    lists.push(is_symbol)
    weights = merged
  }
  // The lightest 2n - 2 items of the last list make the code: a symbol's length
  // is how many times it is among them, packages opened.
  let mut take = 2 * n - 2
  for list in lists.rev() {
    let mut symbols = 0
    for i in 0..<take {
      if list[i] {
        lengths[used[symbols].1] += 1
        symbols += 1
      }
    }
    take = 2 * (take - symbols)
  }
  lengths
}

///|
/// The length symbol, less 257, of each match length less 3.
let length_symbol : FixedArray[Byte] = {
  let of = FixedArray::make(MAX_MATCH - MIN_MATCH + 1, b'\x00')
  for i in 0..<LENGTH_SYMBOLS {
    // Each symbol's lengths start where the last one's end, and 258 has its own.
    for n in length_base[i]..<=MAX_MATCH {
      of[n - MIN_MATCH] = i.to_byte()
    }
  }
  of
}

///|
/// The distance symbol of a distance.
fn distance_symbol(distance : Int32) -> Int32 {
  let d = distance - 1
  if d < 4 {
    return d
  }
  // The highest bit and the one after it make the symbol.
  let high = 31 - d.clz()
  2 * high + ((d >> (high - 1)) & 1)
}

///|
/// Most literals and matches in one block.
const BLOCK_TOKENS : Int32 = 32768

///|
/// The literals and matches of a block: a literal as itself, a match as its
/// length times 65536 plus its distance less one.
priv struct Block {
  tokens : FixedArray[Int32]
  mut size : Int32
  literals : FixedArray[Int32]
  distances : FixedArray[Int32]
}

///|
fn Block::new() -> Block {
  {
    tokens: FixedArray::make(BLOCK_TOKENS, 0),
    size: 0,
    literals: FixedArray::make(END_OF_BLOCK + 1 + LENGTH_SYMBOLS, 0),
    distances: FixedArray::make(DISTANCE_SYMBOLS, 0),
  }
}

///|
fn Block::literal(self : Block, b : Byte) -> Unit {
  self.tokens[self.size] = b.to_int()
  self.size += 1
  self.literals[b.to_int()] += 1
}

///|
fn Block::add_match(self : Block, length : Int32, distance : Int32) -> Unit {
  self.tokens[self.size] = (length << 16) | (distance - 1)
  self.size += 1
  let l = END_OF_BLOCK + 1 + length_symbol[length - MIN_MATCH].to_int()
  self.literals[l] += 1
  self.distances[distance_symbol(distance)] += 1
}

///|
/// The bits the tokens take with codes of these lengths, extra bits left out.
fn coded_size(counts : FixedArray[Int32], lengths : FixedArray[Int32]) -> Int64 {
  let mut bits = 0L
  for i, n in counts {
    bits += n.to_int64() * lengths[i].to_int64()
  }
  bits
}

///|
/// Write the tokens and the end of the block.
fn BitWriter::tokens(
  self : BitWriter,
  block : Block,
  literals : Encoder,
  distances : Encoder,
) -> Unit {
  for k in 0..<block.size {
    let token = block.tokens[k]
    let length = token >> 16
    if length == 0 {
      self.symbol(literals, token)
      continue
    }
    let i = length_symbol[length - MIN_MATCH].to_int()
    self.symbol(literals, END_OF_BLOCK + 1 + i)
    self.put(length - length_base[i], length_extra(i))
    let distance = (token & 0xFFFF) + 1
    let i = distance_symbol(distance)
    self.symbol(distances, i)
    self.put(distance - distance_base[i], distance_extra(i))
  }
  self.symbol(literals, END_OF_BLOCK)
}

///|
/// How many of `lengths` are left without the zeros at the end, `least` or more.
fn without_zeros(lengths : FixedArray[Int32], least : Int32) -> Int32 {
  let mut n = lengths.length()
  while n > least && lengths[n - 1] == 0 {
    n -= 1
  }
  n
}

///|
/// The code lengths of a dynamic block's two codes as its head stores them
/// (3.2.7): each symbol with what its extra bits hold.
fn run_lengths(lengths : Array[Int32]) -> Array[(Int32, Int32)] {
  let out = []
  let mut i = 0
  while i < lengths.length() {
    let value = lengths[i]
    let mut run = 1
    while i + run < lengths.length() && lengths[i + run] == value {
      run += 1
    }
    i += run
    if value != 0 {
      out.push((value, 0))
      run -= 1
    }
    while run >= 3 {
      let (symbol, least, most) = if value != 0 {
        (16, 3, 6)
      } else if run >= 11 {
        (18, 11, 138)
      } else {
        (17, 3, 10)
      }
      let n = if run < most { run } else { most }
      out.push((symbol, n - least))
      run -= n
    }
    for _ in 0..<run {
      out.push((value, 0))
    }
  }
  out
}

///|
/// Write `data[from:to]`, whose tokens `block` holds, as the kind of block that
/// comes out smallest, and empty `block`.
fn BitWriter::block(
  self : BitWriter,
  block : Block,
  data : BytesView,
  last : Bool,
) -> Unit {
  let final_bit = if last { 1 } else { 0 }
  block.literals[END_OF_BLOCK] += 1
  let literals = code_lengths(block.literals, MAX_CODE_BITS)
  let distances = code_lengths(block.distances, MAX_CODE_BITS)
  let literal_count = without_zeros(literals, END_OF_BLOCK + 1)
  let distance_count = without_zeros(distances, 1)
  let both = []
  for i in 0..<literal_count {
    both.push(literals[i])
  }
  for i in 0..<distance_count {
    both.push(distances[i])
  }
  let head = run_lengths(both)
  let head_counts = FixedArray::make(19, 0)
  for item in head {
    head_counts[item.0] += 1
  }
  let head_lengths = code_lengths(head_counts, 7)
  let mut order = 19
  while order > 4 && head_lengths[code_length_order[order - 1]] == 0 {
    order -= 1
  }
  let run_bits = (symbol : Int32) => {
    match symbol {
      16 => 2
      17 => 3
      18 => 7
      _ => 0
    }
  }
  // What each kind takes, in bits; the matches' extra bits are the same in two
  // of them.
  let mut extra = 0L
  for i in 0..<LENGTH_SYMBOLS {
    extra += block.literals[END_OF_BLOCK + 1 + i].to_int64() *
      length_extra(i).to_int64()
  }
  for i in 0..<DISTANCE_SYMBOLS {
    extra += block.distances[i].to_int64() * distance_extra(i).to_int64()
  }
  let mut dynamic_bits = extra +
    coded_size(block.literals, literals) +
    coded_size(block.distances, distances) +
    coded_size(head_counts, head_lengths) +
    (14 + 3 * order).to_int64()
  for item in head {
    dynamic_bits += run_bits(item.0).to_int64()
  }
  let fixed_bits = extra +
    coded_size(block.literals, fixed_literal_lengths) +
    coded_size(block.distances, fixed_distance_lengths)
  let pieces = (data.length() + 65534) / 65535
  let stored_bits = 8L * data.length().to_int64() + 40L * pieces.to_int64()
  if pieces > 0 && stored_bits < fixed_bits && stored_bits < dynamic_bits {
    for k in 0..<pieces {
      let piece = data.clamped_view(start=k * 65535, end=(k + 1) * 65535)
      self.put(if k == pieces - 1 { final_bit } else { 0 }, 1)
      self.put(0, 2)
      self.align()
      self.put(piece.length(), 16)
      self.put(piece.length() ^ 0xFFFF, 16)
      self.out.write_bytesview(piece)
    }
  } else if fixed_bits <= dynamic_bits {
    self.put(final_bit, 1)
    self.put(1, 2)
    self.tokens(
      block,
      Encoder::new(fixed_literal_lengths),
      Encoder::new(fixed_distance_lengths),
    )
  } else {
    self.put(final_bit, 1)
    self.put(2, 2)
    self.put(literal_count - 257, 5)
    self.put(distance_count - 1, 5)
    self.put(order - 4, 4)
    for i in 0..<order {
      self.put(head_lengths[code_length_order[i]], 3)
    }
    let code = Encoder::new(head_lengths)
    for item in head {
      self.symbol(code, item.0)
      self.put(item.1, run_bits(item.0))
    }
    self.tokens(block, Encoder::new(literals), Encoder::new(distances))
  }
  block.size = 0
  block.literals.fill(0)
  block.distances.fill(0)
}

///|
const HASH_BITS : Int32 = 15

///|
/// Most earlier places tried for one match.
const MAX_CHAIN : Int32 = 128

///|
/// A match this long is taken without looking for a longer one.
const LONG_ENOUGH : Int32 = 128

///|
/// A match of three bytes from further back costs about as much as the bytes.
const FAR_FOR_THREE : Int32 = 4096

///|
/// Where the three bytes at each place were seen before: chains of places by a
/// hash of the bytes, newest first, no further back than the window.
priv struct Matcher {
  data : BytesView
  /// The newest place of each hash, or -1.
  head : FixedArray[Int32]
  /// By a place's remainder by `WINDOW`, the place before it in its chain.
  before : FixedArray[Int32]
}

///|
fn Matcher::new(data : BytesView) -> Matcher {
  {
    data,
    head: FixedArray::make(1 << HASH_BITS, -1),
    before: FixedArray::make(WINDOW, -1),
  }
}

///|
/// Add the place `at` to its chain, and give the one before it (-1: none).
fn Matcher::add(self : Matcher, at : Int32) -> Int32 {
  let data = self.data
  if at + MIN_MATCH > data.length() {
    return -1
  }
  let three = data[at].to_uint() |
    (data[at + 1].to_uint() << 8) |
    (data[at + 2].to_uint() << 16)
  let hash = ((three * 0x9E3779B1U) >> (32 - HASH_BITS)).reinterpret_as_int()
  let old = self.head[hash]
  self.before[at & (WINDOW - 1)] = old
  self.head[hash] = at
  old
}

///|
/// The longest match for `at` in the chain from `from`, if it is longer than
/// `least`: its length and distance, else a length of 0.
fn Matcher::longest(
  self : Matcher,
  at : Int32,
  from : Int32,
  least : Int32,
) -> (Int32, Int32) {
  let data = self.data
  let room = data.length() - at
  let most = if room < MAX_MATCH { room } else { MAX_MATCH }
  let mut best = least
  let mut distance = 0
  let mut place = from
  let mut tries = MAX_CHAIN
  while place >= 0 && at - place <= WINDOW && tries > 0 && best < most {
    // A longer match has the same byte where the best one ends.
    if data[place + best] == data[at + best] {
      let mut n = 0
      while n < most && data[place + n] == data[at + n] {
        n += 1
      }
      if n > best {
        best = n
        distance = at - place
        if n >= LONG_ENOUGH {
          break
        }
      }
    }
    let next = self.before[place & (WINDOW - 1)]
    // The slot of a place that fell out of the window holds a newer one.
    if next >= place {
      break
    }
    place = next
    tries -= 1
  }
  if distance > 0 && (best > MIN_MATCH || distance <= FAR_FOR_THREE) {
    (best, distance)
  } else {
    (0, 0)
  }
}

///|
/// `data` as a deflate stream (RFC 1951). Matches come from hash chains, a match
/// giving way to a longer one at the next byte, and each block takes the
/// smallest of the three forms.
pub fn deflate(data : BytesView) -> Bytes {
  let writer : BitWriter = { out: @buffer.Buffer(), bits: 0, held: 0, }
  let matcher = Matcher::new(data)
  let block = Block::new()
  let n = data.length()
  // Where the block's bytes start, and the first byte without a token.
  let mut start = 0
  let mut at = 0
  // The match at `at`, once it has been looked for.
  let mut found : (Int32, Int32)? = None
  while at < n {
    let (length, distance) = match found {
      Some(m) => m
      None => {
        let from = matcher.add(at)
        matcher.longest(at, from, MIN_MATCH - 1)
      }
    }
    found = None
    if length == 0 {
      block.literal(data[at])
      at += 1
    } else {
      let next = if length < LONG_ENOUGH {
        let from = matcher.add(at + 1)
        matcher.longest(at + 1, from, length)
      } else {
        (0, 0)
      }
      if next.0 > 0 {
        block.literal(data[at])
        at += 1
        found = Some(next)
      } else {
        block.add_match(length, distance)
        let added = if length < LONG_ENOUGH { 2 } else { 1 }
        for k in added..<length {
          matcher.add(at + k) |> ignore
        }
        at += length
      }
    }
    if block.size == BLOCK_TOKENS {
      writer.block(block, data.clamped_view(start~, end=at), at == n)
      start = at
    }
  }
  if start < n || n == 0 {
    writer.block(block, data.clamped_view(start~), true)
  }
  writer.align()
  writer.out.to_bytes()
}
