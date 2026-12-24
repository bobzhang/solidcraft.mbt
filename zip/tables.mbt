// The constants of RFC 1951.

///|
/// The symbol that ends a block.
const END_OF_BLOCK : Int32 = 256

///|
/// The length symbols are 257 and up; symbols 286 and 287 are never used.
const LENGTH_SYMBOLS : Int32 = 29

///|
/// Distance symbols 30 and 31 are never used.
const DISTANCE_SYMBOLS : Int32 = 30

///|
const MIN_MATCH : Int32 = 3

///|
const MAX_MATCH : Int32 = 258

///|
/// The furthest back a match may start.
const WINDOW : Int32 = 32768

///|
/// The longest code of the literal and distance alphabets.
const MAX_CODE_BITS : Int32 = 15

///|
/// The order in which the lengths of the code length codes are stored (3.2.7).
let code_length_order : FixedArray[Int32] = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15,
]

///|
/// Extra bits of length symbol `257 + i` (3.2.5): none for the first eight and
/// the last (258 alone), then one more every four.
fn length_extra(i : Int32) -> Int32 {
  if i < 8 || i == LENGTH_SYMBOLS - 1 {
    0
  } else {
    i / 4 - 1
  }
}

///|
/// Extra bits of distance symbol `i`: none for the first four, then one more
/// every two.
fn distance_extra(i : Int32) -> Int32 {
  if i < 4 {
    0
  } else {
    i / 2 - 1
  }
}

///|
/// The shortest length of each length symbol.
let length_base : FixedArray[Int32] = {
  let base = FixedArray::make(LENGTH_SYMBOLS, MAX_MATCH)
  let mut next = MIN_MATCH
  for i in 0..<(LENGTH_SYMBOLS - 1) {
    base[i] = next
    next += 1 << length_extra(i)
  }
  base
}

///|
/// The shortest distance of each distance symbol.
let distance_base : FixedArray[Int32] = {
  let base = FixedArray::make(DISTANCE_SYMBOLS, 0)
  let mut next = 1
  for i in 0..<DISTANCE_SYMBOLS {
    base[i] = next
    next += 1 << distance_extra(i)
  }
  base
}

///|
/// The code lengths of the fixed literal code (3.2.6).
let fixed_literal_lengths : FixedArray[Int32] = FixedArray::makei(288, i => {
  if i < 144 {
    8
  } else if i < 256 {
    9
  } else if i < 280 {
    7
  } else {
    8
  }
})

///|
let fixed_distance_lengths : FixedArray[Int32] = FixedArray::make(32, 5)

///|
/// The lowest `n` bits of `code`, the first one last.
fn reversed(code : Int32, n : Int32) -> Int32 {
  let mut code = code
  let mut out = 0
  for _ in 0..<n {
    out = (out << 1) | (code & 1)
    code = code >> 1
  }
  out
}
