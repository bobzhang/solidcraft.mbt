///|
/// The original's `solidcraft_testkit::mutations`: deterministic mutations of a
/// valid file. Here each case must only give an error or a result (an abort
/// fails the test); the original also bounds the time.
priv struct Rng {
  mut state : UInt64
}

///|
fn Rng::next(self : Rng) -> UInt64 {
  self.state = self.state ^ (self.state << 13)
  self.state = self.state ^ (self.state >> 7)
  self.state = self.state ^ (self.state << 17)
  self.state
}

///|
/// A value in `0..<n` (0 when `n` is 0).
fn Rng::below(self : Rng, n : Int32) -> Int32 {
  if n == 0 {
    0
  } else {
    (self.next() % n.to_int64().reinterpret_as_uint64()).to_int()
  }
}

///|
/// Numbers a hostile file might hold in place of a real one.
let liars : Array[String] = [
  "nan", "inf", "-inf", "1e400", "-1e400", "-0", "4294967296", "-1", "99999999999999999999",
  "0x7fffffff",
]

///|
fn mutations(good : Bytes, text : Bool, seed : UInt64) -> Array[Bytes] {
  let out : Array[Bytes] = []
  let n = good.length()
  let rng = { state: seed | 1, }
  let part = (from : Int32, to : Int32) => good[from:to].to_owned()
  let max_cuts = 1024
  if n <= max_cuts {
    for k in 0..<n {
      out.push(part(0, k))
    }
  } else {
    for k in 0..<64 {
      out.push(part(0, k))
      out.push(part(0, n - 64 + k))
    }
    for i in 0..<(max_cuts - 128) {
      out.push(part(0, 64 + i * (n - 128) / (max_cuts - 128)))
    }
  }
  // Bytes flipped, zeroed and saturated.
  for i in 0..<384 {
    let at = rng.below(n)
    let byte = match i % 3 {
      0 => good[at] ^ ((rng.next() >> 32).to_byte() | 1)
      1 => b'\x00'
      _ => b'\xff'
    }
    out.push(Bytes::makei(n, k => if k == at { byte } else { good[k] }))
  }
  // Runs of bytes dropped, repeated and swapped with their neighbour.
  for _ in 0..<96 {
    let at = rng.below(n)
    let len = 1 + rng.below(if n - at < 64 { n - at } else { 64 })
    let end = at + len
    out.push(part(0, at) + part(end, n))
    out.push(part(0, end) + part(at, n))
    if end + len <= n {
      out.push(
        part(0, at) + part(end, end + len) + part(at, end) + part(end + len, n),
      )
    }
  }
  // The whole file: with garbage after it, twice over, reversed.
  out.push(good + Bytes::makei(4096, _ => (rng.next() >> 40).to_byte()))
  out.push(good + good)
  out.push(Bytes::makei(n, k => good[n - 1 - k]))
  if text {
    text_mutations(@utf8.decode_lossy(good), rng, out)
  }
  out
}

///|
/// A text file's lines dropped, repeated and swapped, its words exchanged and
/// its numbers replaced by lies.
fn text_mutations(text : String, rng : Rng, out : Array[Bytes]) -> Unit {
  let lines = []
  let mut from = 0
  for i in 0..<text.length() {
    if text[i] == '\n' {
      lines.push(text[from:i + 1].to_owned())
      from = i + 1
    }
  }
  if from < text.length() {
    lines.push(text[from:].to_owned())
  }
  let emit = (v : Array[String]) => out.push(@utf8.encode(v.join("")))
  let count = lines.length()
  let picked = if count <= 200 {
    Array::makei(count, i => i)
  } else {
    Array::makei(200, _ => rng.below(count))
  }
  for i in picked {
    let v = lines.copy()
    v.remove(i) |> ignore
    emit(v)
    let v = lines.copy()
    v.insert(i, lines[i])
    emit(v)
    if i + 1 < count {
      let v = lines.copy()
      v.swap(i, i + 1)
      emit(v)
    }
  }
  // A line in place of another.
  for _ in 0..<(if count * count < 200 { count * count } else { 200 }) {
    let v = lines.copy()
    let i = rng.below(count)
    v[i] = lines[rng.below(count)]
    emit(v)
  }
  let swap = (span : (Int32, Int32), word : String) => {
    out.push(@utf8.encode("\{text[:span.0]}\{word}\{text[span.1:]}"))
  }
  // A word in place of another of the file's own words: every pair in a small
  // file, a sample in a large one.
  let words = word_spans(text)
  let vocabulary = words.map(w => text[w.0:w.1].to_owned())
  vocabulary.sort()
  vocabulary.dedup()
  if words.length() * vocabulary.length() <= 3000 {
    for span in words {
      for word in vocabulary {
        if text[span.0:span.1] != word {
          swap(span, word)
        }
      }
    }
  } else {
    for _ in 0..<400 {
      let span = words[rng.below(words.length())]
      swap(span, vocabulary[rng.below(vocabulary.length())])
    }
  }
  // Numbers: each of up to 200 of them, in turn, becomes one of the liars.
  let numbers = number_spans(text)
  let chosen = if numbers.length() <= 200 {
    numbers
  } else {
    Array::makei(200, _ => numbers[rng.below(numbers.length())])
  }
  for k, span in chosen {
    swap(span, liars[k % liars.length()])
  }
  // Every number lying at once.
  for liar in liars {
    let t = StringBuilder()
    let mut at = 0
    for span in numbers {
      t.write_view(text[at:span.0])
      t.write_string(liar)
      at = span.1
    }
    t.write_view(text[at:])
    out.push(@utf8.encode(t.to_string()))
  }
}

///|
/// Whether a word can go on with `c`: ASCII letters, digits and `_`.
fn in_word(c : UInt16) -> Bool {
  c is ('0'..<='9' | 'a'..<='z' | 'A'..<='Z' | '_')
}

///|
/// Where the words of `text` begin and end (runs of ASCII letters, digits and `_`
/// that start with a letter).
fn word_spans(text : String) -> Array[(Int32, Int32)] {
  let out = []
  let n = text.length()
  let mut i = 0
  while i < n {
    if !(text[i] is ('a'..<='z' | 'A'..<='Z')) ||
      (i > 0 && in_word(text[i - 1])) {
      i += 1
      continue
    }
    let from = i
    while i < n && in_word(text[i]) {
      i += 1
    }
    out.push((from, i))
  }
  out
}

///|
/// Where the decimal numbers in `text` begin and end (a sign, digits, a point, an
/// exponent).
fn number_spans(text : String) -> Array[(Int32, Int32)] {
  let out = []
  let n = text.length()
  let is_digit = (i : Int32) => i < n && text[i] is ('0'..<='9')
  let mut i = 0
  while i < n {
    let starts = is_digit(i) || (text[i] is ('-' | '.') && is_digit(i + 1))
    if !starts || (i > 0 && in_word(text[i - 1])) {
      i += 1
      continue
    }
    let from = i
    i += 1
    while i < n &&
          (
            is_digit(i) ||
            text[i] == '.' ||
            (text[i] is ('e' | 'E') && i + 1 < n)
          ) {
      if text[i] is ('e' | 'E') && text[i + 1] is ('-' | '+') {
        i += 1
      }
      i += 1
    }
    out.push((from, i))
  }
  out
}

///|
test "stl survives mutation" {
  let binary = stl_binary([cube()], "fuzz")
  let ascii = @utf8.encode(stl_ascii([cube()], "fuzz"))
  assert_eq(stl(binary).length(), 12)
  assert_eq(stl(ascii).length(), 12)
  let mut read = 0
  for b in mutations(binary, false, 0x5717) {
    if stl_error(b) == "" {
      read += 1
    }
  }
  for b in mutations(ascii, true, 0x5718) {
    if stl_error(b) == "" {
      read += 1
    }
  }
  assert_true(read > 100)
}

///|
test "obj survives mutation" {
  let good = @utf8.encode(obj([("Cube", cube())]))
  let (objects, _) = read_obj(good, "fuzz")
  assert_eq(objects[0].triangles.length(), 12)
  let mut read = 0
  for b in mutations(good, true, 0x0b1) {
    let ok = try {
      read_obj(b, "fuzz") |> ignore
      true
    } catch {
      _ => false
    }
    if ok {
      read += 1
    }
  }
  assert_true(read > 100)
}
