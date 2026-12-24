///|
let text : Bytes = b"She sells sea shells by the sea shore; the shells she sells are sea shells, for sure.\n".repeat(
  3,
)

///|
/// The message of what `f` raises; empty when it raises nothing.
fn inflate_error(data : BytesView, limit : Int32) -> String {
  try {
    inflate(data, limit) |> ignore
    ""
  } catch {
    e => e.to_string()
  }
}

///|
/// Bytes from 0 up to `most`, small ones much more often, the same every time.
fn noise(n : Int32, most : Int32, seed : UInt32) -> Bytes {
  let mut state = seed
  Bytes::makei(n, _ => {
    state = state * 1103515245U + 12345U
    let a = (state >> 16).reinterpret_as_int() & 0xFF
    state = state * 1103515245U + 12345U
    let b = (state >> 16).reinterpret_as_int() & 0xFF
    (a * b * most / 65025).to_byte()
  })
}

///|
/// Inputs of every kind: empty, tiny, runs, text, noise, and longer than a
/// block and than the window.
fn samples() -> Array[Bytes] {
  let digits = StringBuilder()
  for i in 0..<9000 {
    digits.write_string(
      "<vertex x=\"\{i % 97}.\{i * 7919 % 1000}\" y=\"\{i}\"/>\n",
    )
  }
  let far = noise(32768, 255, 5)
  [
    b"",
    b"a",
    b"ab",
    b"aaa",
    b"abcabcabcabc",
    text,
    skewed,
    Bytes::make(100_000, b'\x00'),
    Bytes::makei(258 * 4 + 1, i => (i % 2).to_byte()),
    Bytes::makei(256, i => i.to_byte()),
    noise(70_000, 255, 1),
    noise(200_000, 60, 2),
    noise(40_000, 3, 3),
    // Matches of the greatest distance, and one past it.
    far + far,
    far + b"!" + far,
    @utf8.encode(digits.to_string()),
  ]
}

///|
test "crc-32 of known data" {
  assert_eq(crc32(b""), 0)
  // The check value of the algorithm's catalogue entry.
  assert_eq(crc32(b"123456789"), 0xCBF43926)
  assert_eq(crc32(b"The quick brown fox jumps over the lazy dog"), 0x414FA339)
}

///|
test "the tables are those of RFC 1951" {
  assert_true(
    length_base ==
    [
      3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67,
      83, 99, 115, 131, 163, 195, 227, 258,
    ],
  )
  assert_true(
    distance_base ==
    [
      1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
      1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
    ],
  )
  for d in 1..<=WINDOW {
    let i = distance_symbol(d)
    assert_true(
      d >= distance_base[i] && d < distance_base[i] + (1 << distance_extra(i)),
    )
  }
  for n in MIN_MATCH..<=MAX_MATCH {
    let i = length_symbol[n - MIN_MATCH].to_int()
    assert_true(
      n >= length_base[i] && n < length_base[i] + (1 << length_extra(i)),
    )
  }
}

///|
test "what zlib deflates is inflated" {
  for packed in [text_best, text_fixed, text_runs, text_flushed] {
    assert_true(inflate(packed, text.length()) == text)
    // Bytes after the end are an error, unless they are asked for.
    let more = packed + b"more"
    assert_eq(
      inflate_error(more, 1000),
      "corrupt deflate data: 4 byte(s) after the end",
    )
    assert_true(inflate_prefix(more, 1000).1 == packed.length())
  }
  assert_true(inflate(text_stored, 40)[:] == text[:40])
  assert_true(inflate(skewed_huffman, 2000) == skewed)
  assert_true(inflate(skewed_best, 2000) == skewed)
  assert_true(inflate(zeros_best, 100_000) == Bytes::make(100_000, b'\x00'))
}

///|
test "the output stops at the limit" {
  assert_eq(
    inflate_error(zeros_best, 99_999),
    "the data expands to more than 99999 bytes",
  )
  assert_eq(
    inflate_error(text_stored, 39),
    "the data expands to more than 39 bytes",
  )
  for packed in [text_best, text_fixed, text_flushed] {
    for limit in [-5, 0, 1, text.length() - 1] {
      assert_true(inflate_error(packed, limit).has_prefix("the data expands"))
    }
  }
}

///|
/// A stream from its bits, spaces left out: numbers with their first bit first.
fn bits(text : String) -> Bytes {
  let out = []
  let mut n = 0
  for c in text {
    if c is ('0' | '1') {
      if n % 8 == 0 {
        out.push(b'\x00')
      }
      if c == '1' {
        out[n / 8] = out[n / 8] | (1 << (n % 8)).to_byte()
      }
      n += 1
    }
  }
  Bytes::from_array(out)
}

///|
test "corrupt streams are errors" {
  let corrupt = (data : Bytes, why : String) => {
    assert_eq(inflate_error(data, 1000), "corrupt deflate data: " + why)
  }
  corrupt(b"", "the data ends early")
  // Final, the type 3.
  corrupt(b"\x07", "a block of a type that is not used")
  corrupt(
    b"\x01\x04\x00\xfa\xffabcd", "a stored block's length disagrees with its complement",
  )
  corrupt(b"\x01\x04\x00\xfb\xffabc", "the data ends early")
  corrupt(b"\x01\x04\x00", "the data ends early")
  // Fixed codes: length 3 at distance 1 with nothing before it, length symbol
  // 286 (11000110), distance symbol 30 after the literal 0.
  corrupt(bits("1 10 0000001 00000 0000000"), "a match from before the start")
  corrupt(bits("1 10 11000110 0000000"), "a length symbol that is not used")
  corrupt(
    bits("1 10 00110000 0000001 11110 0000000"),
    "a distance symbol that is not used",
  )
  // Dynamic codes: 286 + 1 length symbols, 31 distances.
  corrupt(bits("1 01 01111 00000 0000 0000000"), "too many length symbols")
  corrupt(bits("1 01 00000 01111 0000 0000000"), "too many distance symbols")
  // The code of the code lengths: three of one bit, one of two bits, none.
  corrupt(
    bits("1 01 00000 00000 0000 100 100 100 000"),
    "a set of code lengths is over-subscribed",
  )
  corrupt(
    bits("1 01 00000 00000 0000 010 000 000 000"),
    "a set of code lengths is incomplete",
  )
  corrupt(
    bits("1 01 00000 00000 0000 000 000 000 000 00000000 00000000"),
    "a code that stands for nothing",
  )
  // 16 first; 18 for 138 zeros twice, more than 258, and exactly 258, which
  // leaves the block no end.
  corrupt(
    bits("1 01 00000 00000 0000 100 000 000 000 0 00"),
    "a repeat of the length before the first",
  )
  corrupt(
    bits("1 01 00000 00000 0000 000 000 100 000 0 1111111 0 1111111"),
    "more code lengths than symbols",
  )
  corrupt(
    bits("1 01 00000 00000 0000 000 000 100 000 0 1111111 0 1011011"),
    "a block without an end",
  )
  // Every truncation of a good stream.
  for good in [text_best, text_fixed, text_flushed, skewed_huffman] {
    for n in 0..<good.length() {
      assert_eq(
        inflate_error(good[:n], 2000),
        "corrupt deflate data: the data ends early",
      )
    }
  }
}

///|
test "mutated streams end within the limit" {
  let mut state = 77U
  let next = (n : Int32) => {
    state = state * 1103515245U + 12345U
    ((state >> 8) % n.reinterpret_as_uint()).reinterpret_as_int()
  }
  let mut read = 0
  for good in [text_best, text_fixed, text_flushed, skewed_best, zeros_best] {
    for _ in 0..<4000 {
      let bad = good.to_array()
      for _ in 0..<=next(3) {
        bad[next(bad.length())] = next(256).to_byte()
      }
      let ok = try {
        assert_true(inflate(Bytes::from_array(bad), 5000).length() <= 5000)
        true
      } catch {
        _ => false
      }
      if ok {
        read += 1
      }
    }
  }
  assert_true(read > 0)
}

///|
test "what is deflated comes back" {
  for data in samples() {
    let packed = deflate(data)
    assert_true(inflate(packed, data.length()) == data)
    // Bytes that don't shrink are stored, at five bytes a block.
    assert_true(
      packed.length() <= data.length() + data.length() / 32768 * 5 + 10,
    )
  }
}

///|
test "code lengths are complete, limited and the best" {
  let kraft = (lengths : FixedArray[Int32], limit : Int32) => {
    let mut sum = 0
    for n in lengths {
      if n > 0 {
        sum += 1 << (limit - n)
      }
    }
    sum == 1 << limit
  }
  // Without a limit that matters these are Huffman's: 45 at 1 bit, 13 12 16 at
  // 3, 9 5 at 4 (the example of Cormen and others): 224 bits.
  let counts : FixedArray[Int32] = [45, 13, 12, 16, 9, 5]
  let lengths = code_lengths(counts, 15)
  assert_eq(coded_size(counts, lengths), 224)
  assert_true(kraft(lengths, 15))
  // At most 3 bits: two codes of 2 bits and four of 3 are the best.
  let lengths = code_lengths(counts, 3)
  assert_true(kraft(lengths, 3))
  assert_eq(coded_size(counts, lengths), 2 * (45 + 16) + 3 * (13 + 12 + 9 + 5))
  // Fibonacci's numbers make the deepest code.
  let deep = FixedArray::make(30, 1)
  for i in 2..<30 {
    deep[i] = deep[i - 1] + deep[i - 2]
  }
  for limit in [5, 7, 15] {
    let lengths = code_lengths(deep, limit)
    assert_true(kraft(lengths, limit) && lengths.all(n => n > 0 && n <= limit))
  }
  // One symbol, or none, still makes a code of two.
  assert_eq(code_lengths([0, 0, 7, 0], 7), [1, 0, 1, 0])
  assert_eq(code_lengths([0, 0, 0], 7), [1, 1, 0])
  assert_eq(code_lengths([9, 0, 0], 7), [1, 1, 0])
}

///|
test "a stream of a stated size" {
  let zeros = Bytes::make(1_000_000, b'\x00')
  let packed = deflate(zeros)
  assert_eq(inflate_sized(packed, 1_000_000), zeros)
  assert_eq(inflate_sized(deflate(b""), 0), b"")
  let refused = (size : Int32) => {
    try {
      inflate_sized(packed, size) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  assert_eq(refused(999_999), "the data expands to more than 999999 bytes")
  // No room is made for a size that no such stream can have.
  assert_eq(
    refused(2_000_000_000),
    Corrupt("too short for what it is said to hold").to_string(),
  )
}
