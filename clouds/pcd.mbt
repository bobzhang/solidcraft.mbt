// PCD files, which the Point Cloud Library writes. Ported from `crates/io/src/pcd.rs`: a header in
// text names the fields of a point (`FIELDS`), each one's `SIZE` in bytes, `TYPE` and `COUNT` of
// values, how many points there are and how they are stored (`DATA`): as text, as rows of
// little-endian values, or as one LZF-compressed block that holds each field's values for all the
// points in turn. `x`, `y` and `z` are the positions, a packed `rgb` or `rgba` the colours, and
// every other field with one value is a column. `VIEWPOINT` isn't applied. The file is untrusted:
// counts are checked against its size and have limits.

///|
/// The largest header.
const MAX_HEADER : Int32 = 1 << 20

///|
const MAX_FIELDS : Int32 = 256

///|
/// The most values in one point; a descriptor has a few hundred.
const MAX_VALUES : UInt64 = 65536

///|
/// How many times its length LZF data can grow at most: three bytes make up to 264.
const LZF_GROWTH : UInt64 = 88

///|
fn[T] bad_pcd(why : String) -> T raise Refused {
  refuse("PCD: \{why}")
}

///|
fn[T] pcd_ends() -> T raise Refused {
  bad_pcd("the file ends early")
}

///|
/// The type of a field's values.
#derive(Eq)
priv enum Num {
  Signed(Int32)
  Unsigned(Int32)
  Real(Int32)
}

///|
fn Num::of(kind : String, size : UInt64) -> Num? {
  match (kind.to_upper(), size) {
    ("I", 1 | 2 | 4 | 8) => Some(Signed(size.to_int()))
    ("U", 1 | 2 | 4 | 8) => Some(Unsigned(size.to_int()))
    ("F", 4 | 8) => Some(Real(size.to_int()))
    _ => None
  }
}

///|
fn Num::size(self : Num) -> Int32 {
  match self {
    Signed(n) | Unsigned(n) | Real(n) => n
  }
}

///|
fn Num::is_integer(self : Num) -> Bool {
  !(self is Real(_))
}

///|
/// The value at `at`.
fn Num::read(self : Num, b : BytesView, at : Int32) -> Double? {
  guard unsigned(b, at, self.size()) is Some(raw) else { return None }
  Some(
    match self {
      Unsigned(_) => raw.to_double()
      Signed(n) => {
        let shift = 64 - 8 * n
        ((raw << shift).reinterpret_as_int64() >> shift).to_double()
      }
      Real(4) => Float::reinterpret_from_uint(raw.to_uint()).to_double()
      Real(_) => raw.reinterpret_as_double()
    },
  )
}

///|
/// One field of a point.
priv struct PcdField {
  name : String
  num : Num
  /// How many values a point has of it.
  count : UInt64
  /// Where its first value is in a point, counted in values and in bytes.
  first : Int32
  offset : Int32
}

///|
priv enum Encoding {
  Ascii
  Binary
  Compressed
}

///|
priv struct PcdHeader {
  fields : Array[PcdField]
  points : UInt64
  encoding : Encoding
  /// Where the points start.
  body : Int32
  /// Values and bytes in one point.
  values : Int32
  row : Int32
}

///|
fn[T] per_field(
  given : Array[T]?,
  n : Int32,
  what : String,
) -> Array[T] raise Refused {
  guard given is Some(given) else { bad_pcd("no `\{what}` line") }
  if given.length() != n {
    bad_pcd("`\{what}` does not have one entry for each field")
  }
  given
}

///|
fn pcd_header(bytes : BytesView) -> PcdHeader raise Refused {
  let head = bytes.clamped_view(end=MAX_HEADER)
  let one = (rest : ArrayView[BytesView], what : String) => {
    guard rest is [v, ..] && whole(v) is Some(v) else {
      bad_pcd("`\{what}` is not a whole number")
    }
    Some(v)
  }
  let all = (rest : ArrayView[BytesView], what : String) => {
    Some(
      rest.map(v => {
        guard whole(v) is Some(v) else {
          bad_pcd("a `\{what}` is not a whole number")
        }
        v
      }),
    )
  }
  let mut names = []
  let mut sizes = None
  let mut types = None
  let mut counts = None
  let mut width = None
  let mut height = None
  let mut points = None
  let mut at = 0
  let encoding : Encoding = for ;; {
    if at >= head.length() {
      bad_pcd("no `DATA` line in the first megabyte")
    }
    let mut end = at
    while end < head.length() && head[end] != b'\n' {
      end += 1
    }
    let words = split_words(head[at:end])
    at = if end < head.length() { end + 1 } else { end }
    guard words is [key, .. rest] else { continue }
    if key == b"FIELDS" {
      names = rest.map(w => text_of(w))
    } else if key == b"SIZE" {
      sizes = all(rest, "SIZE")
    } else if key == b"TYPE" {
      types = Some(rest.map(w => text_of(w)))
    } else if key == b"COUNT" {
      counts = all(rest, "COUNT")
    } else if key == b"WIDTH" {
      width = one(rest, "WIDTH")
    } else if key == b"HEIGHT" {
      height = one(rest, "HEIGHT")
    } else if key == b"POINTS" {
      points = one(rest, "POINTS")
    } else if key == b"DATA" {
      let kind = if rest is [kind, ..] { text_of(kind) } else { "" }
      break match kind {
        "ascii" => Ascii
        "binary" => Binary
        "binary_compressed" => Compressed
        _ => bad_pcd("unknown `DATA` kind `\{short(kind)}`")
      }
    }
  }
  let n = names.length()
  if n == 0 {
    bad_pcd("no `FIELDS` line")
  }
  if n > MAX_FIELDS {
    bad_pcd("too many fields")
  }
  let sizes = per_field(sizes, n, "SIZE")
  let types = per_field(types, n, "TYPE")
  // A file without `COUNT` has one value of each field.
  let counts = if counts is Some(_) {
    per_field(counts, n, "COUNT")
  } else {
    Array::make(n, 1UL)
  }
  let fields = []
  let mut values = 0UL
  let mut row = 0UL
  for i, name in names {
    guard Num::of(types[i], sizes[i]) is Some(num) else {
      bad_pcd(
        "SolidCraft does not read the type of field `\{short(name)}` (`\{short(types[i])}` of \{sizes[i]} bytes)",
      )
    }
    let first = values
    if counts[i] > MAX_VALUES - values {
      bad_pcd("a point has more values than SolidCraft reads")
    }
    fields.push({
      name,
      num,
      count: counts[i],
      first: first.to_int(),
      offset: row.to_int(),
    })
    values += counts[i]
    row += counts[i] * num.size().to_uint64()
  }
  let points = match (points, width) {
    (Some(p), _) => p
    (None, Some(w)) => {
      let h = height.unwrap_or(1)
      if h != 0 && w > 0xFFFF_FFFF_FFFF_FFFFUL / h {
        bad_pcd("`WIDTH` times `HEIGHT` is too large")
      }
      w * h
    }
    (None, None) => bad_pcd("no `POINTS` line")
  }
  {
    fields,
    points,
    encoding,
    body: at,
    values: values.to_int(),
    row: row.to_int(),
  }
}

///|
/// Expand LZF-compressed data into exactly `size` bytes. A control byte under 32 copies that many
/// bytes and one more from the data. Any other copies bytes already written: its top three bits are
/// their count less two (seven: the next byte adds to the count), and its other five, with the byte
/// after as the low part, say how far back they start, less one.
fn lzf(data : BytesView, size : Int32) -> Bytes raise Refused {
  let damaged = "the compressed points are damaged"
  if size.to_uint64() > data.length().to_uint64() * LZF_GROWTH {
    bad_pcd(damaged)
  }
  let out = FixedArray::make(size, b'\x00')
  let n = data.length()
  let mut at = 0
  let mut done = 0
  let next = () => {
    if at >= n {
      bad_pcd(damaged)
    }
    at += 1
    data[at - 1].to_int()
  }
  while at < n {
    let control = next()
    if control < 32 {
      let run = control + 1
      if run > n - at || run > size - done {
        bad_pcd(damaged)
      }
      for i in 0..<run {
        out[done + i] = data[at + i]
      }
      at += run
      done += run
    } else {
      let mut length = (control >> 5) + 2
      if length == 9 {
        length += next()
      }
      let from = done - (((control & 0x1f) << 8) + next() + 1)
      if from < 0 || length > size - done {
        bad_pcd(damaged)
      }
      // One after the other: the copy may run into the bytes it writes.
      for i in 0..<length {
        out[done + i] = out[from + i]
      }
      done += length
    }
  }
  if done != size {
    bad_pcd(damaged)
  }
  Bytes::from_array(out)
}

///|
/// A value written as text. "Not a number" is read however a C library prints it (`nan`,
/// `-nan(ind)`, `1.#QNAN`).
fn pcd_number(token : BytesView) -> Double raise Refused {
  if number(token) is Some(v) {
    return v
  }
  let mut bare = token
  while bare is [b'+' | b'-', .. rest] {
    bare = rest
  }
  if bare is [b'n' | b'N', b'a' | b'A', b'n' | b'N', ..] ||
    bare is [b'1', b'.', b'#', ..] {
    return @double.not_a_number
  }
  bad_pcd("`\{short(text_of(token))}` is not a number")
}

///|
/// Where the points' values are.
priv struct PcdBody {
  encoding : Encoding
  /// The points as the file has them, or expanded.
  bytes : BytesView
  row : Int32
  points : Int32
  /// The values of the point being read, as text, and where the next point starts.
  tokens : Array[BytesView]
  mut at : Int32
}

///|
/// Start again at the first point.
fn PcdBody::rewind(self : PcdBody) -> Unit {
  self.at = 0
}

///|
/// Take the next point's `count` values of a file in text.
fn PcdBody::load(self : PcdBody, count : Int32) -> Unit raise Refused {
  guard self.encoding is Ascii else { return }
  let b = self.bytes
  let n = b.length()
  self.tokens.clear()
  let mut i = self.at
  for _ in 0..<count {
    while i < n && is_blank(b[i]) {
      i += 1
    }
    if i == n {
      pcd_ends()
    }
    let from = i
    while i < n && !is_blank(b[i]) {
      i += 1
    }
    self.tokens.push(b[from:i])
  }
  self.at = i
}

///|
/// Where in the bytes the value of `f` of point `r` is.
fn PcdBody::place(self : PcdBody, f : PcdField, r : Int32) -> Int32 {
  if self.encoding is Compressed {
    self.points * f.offset + r * f.num.size()
  } else {
    r * self.row + f.offset
  }
}

///|
fn PcdBody::value(
  self : PcdBody,
  f : PcdField,
  r : Int32,
) -> Double raise Refused {
  if self.encoding is Ascii {
    return pcd_number(self.tokens[f.first])
  }
  guard f.num.read(self.bytes, self.place(f, r)) is Some(v) else { pcd_ends() }
  v
}

///|
/// A packed colour: alpha, red, green and blue, blue lowest. Binary files hold the bits themselves
/// whatever the field's type. Text holds them as a whole number, and in a float field either that
/// (as the Point Cloud Library writes it) or a float whose own bits are the colour; a whole number
/// from 1 up is taken as the bits, since no usual colour is such a float. A colour that isn't a
/// number has lost its bits and is white.
fn PcdBody::color(
  self : PcdBody,
  f : PcdField,
  r : Int32,
) -> UInt32 raise Refused {
  if !(self.encoding is Ascii) {
    guard unsigned(self.bytes, self.place(f, r), 4) is Some(bits) else {
      pcd_ends()
    }
    return bits.to_uint()
  }
  let v = pcd_number(self.tokens[f.first])
  let is_whole = v >= 1.0 && v <= 4294967295.0 && v.trunc() == v
  if v.is_nan() {
    0xFFFFFF
  } else if f.num == Real(4) && !is_whole {
    Float::from_double(v).reinterpret_as_uint()
  } else {
    v.to_int64().reinterpret_as_uint64().to_uint()
  }
}

///|
/// Read a PCD file: every point when they fit in `most`, else every so many. `limit`: how many
/// bytes the points may take unpacked.
fn read_pcd(
  bytes : BytesView,
  most : Int32,
  limit~ : UInt64 = MAX_FILE.to_uint64(),
) -> Table raise Refused {
  let h = pcd_header(bytes)
  // The first `x`, `y` and `z` are the position and the first packed `rgb` or `rgba` the colour.
  let single = h.fields.filter(f => f.count == 1)
  let named = (name : String) => {
    single.iter().find_first(f => f.name.equal_ignore_ascii_case(name))
  }
  guard (named("x"), named("y"), named("z")) is (Some(x), Some(y), Some(z)) else {
    bad_pcd("the points have no `x`, `y` and `z`")
  }
  let rgb = single
    .iter()
    .find_first(f => {
      f.num.size() == 4 &&
      (
        f.name.equal_ignore_ascii_case("rgb") ||
        f.name.equal_ignore_ascii_case("rgba")
      )
    })
  let others = single.filter(f => {
    f.name != "_" &&
    !(physical_equal(f, x) || physical_equal(f, y) || physical_equal(f, z)) &&
    !(rgb is Some(c) && physical_equal(f, c))
  })
  if others.length() > MAX_COLUMNS {
    bad_pcd("more than \{MAX_COLUMNS} properties")
  }
  let body = bytes[h.body:]
  let size = body.length().to_uint64()
  let bytes_of_all = if h.points > 0xFFFF_FFFFUL {
    None
  } else {
    Some(h.points * h.row.to_uint64())
  }
  let short_by = "the file is too short for its \{h.points} points"
  let held = match h.encoding {
    Ascii => {
      // A value takes at least a byte.
      if h.points > size {
        bad_pcd(short_by)
      }
      body
    }
    Binary => {
      if !(bytes_of_all is Some(n) && n <= size) {
        bad_pcd(short_by)
      }
      body
    }
    Compressed => {
      // The block's length as it is stored, then the length it expands to.
      guard unsigned(body, 0, 4) is Some(stored) &&
        unsigned(body, 4, 4) is Some(expanded) &&
        stored <= size - 8 else {
        pcd_ends()
      }
      if bytes_of_all != Some(expanded) {
        bad_pcd(
          "the compressed points do not expand to the file's \{h.points} points",
        )
      }
      if expanded > limit {
        bad_pcd(
          "the compressed points expand to more than \{limit >> 20} MB, the most that is read here",
        )
      }
      lzf(body[8:8 + stored.to_int()], expanded.to_int())[:]
    }
  }
  let count = h.points.to_int()
  let source = {
    encoding: h.encoding,
    bytes: held,
    row: h.row,
    points: count,
    tokens: [],
    at: 0,
  }
  let out = Table::new(h.points, rgb is Some(_))
  // Points without a position (`nan`, as a depth camera writes where it saw nothing) are left out
  // before thinning, so they never take the place of points that have one.
  let each = 24 + (if rgb is Some(_) { 3 } else { 0 }) + 4 * others.length()
  let most_held = limit / each.to_uint64()
  let mut eligible = h.points
  if h.points > most.to_uint64() || h.points > most_held {
    eligible = 0
    for r in 0..<count {
      source.load(h.values)
      if @values.is_finite(source.value(x, r)) &&
        @values.is_finite(source.value(y, r)) &&
        @values.is_finite(source.value(z, r)) {
        eligible += 1
      }
    }
    source.rewind()
  }
  let stride = stride_of(eligible, most)
  if divided_up(eligible, stride) > most_held {
    bad_pcd(
      "the decoded point arrays exceed the \{limit >> 20} MB that are read here; keep fewer points",
    )
  }
  let columns : Array[Array[Float]] = others.map(_ => [])
  let mut seen = 0
  for r in 0..<count {
    source.load(h.values)
    let px = source.value(x, r)
    let py = source.value(y, r)
    let pz = source.value(z, r)
    if !(@values.is_finite(px) && @values.is_finite(py) && @values.is_finite(pz)) {
      out.skipped += 1
      continue
    }
    seen += 1
    if (seen - 1).to_uint64() % stride != 0 {
      continue
    }
    out.positions.push(px)
    out.positions.push(py)
    out.positions.push(pz)
    if rgb is Some(f) {
      let bits = source.color(f, r)
      out.colors.push((bits >> 16).to_byte())
      out.colors.push((bits >> 8).to_byte())
      out.colors.push(bits.to_byte())
    }
    for i, f in others {
      columns[i].push(Float::from_double(source.value(f, r)))
    }
  }
  for i, f in others {
    out.complex.columns.push({
      name: f.name,
      on: Point,
      integer: f.num.is_integer(),
      values: columns[i],
    })
  }
  out
}
