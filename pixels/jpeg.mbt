// JPEG files (ITU T.81): baseline and progressive, of grey and of colour. In place of the crate
// zune-jpeg; the steps between samples are smoothed as it does.

///|
const BAD_JPEG : String = "a damaged JPEG file"

///|
/// The most pixels of a progressive file, whose numbers are all held until its last scan.
const MAX_PROGRESSIVE : Int64 = 24000000L

///|
let zigzag : ReadOnlyArray[Int32] = [
  0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48,
  41, 34, 27, 20, 13, 6, 7, 14, 21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15,
  23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62,
  63,
]

///|
/// A table of codes.
priv struct Codes {
  /// For each eight bits: a code's length and value, 0 when it is longer.
  short : FixedArray[Int32]
  /// By length: the first code past the last of that length, moved to 16 bits.
  ends : FixedArray[Int32]
  /// By length: what takes a code to its value's place.
  moves : FixedArray[Int32]
  values : BytesView
}

///|
fn Codes::new(
  counts : BytesView,
  values : BytesView,
) -> Codes raise PictureError {
  let short = FixedArray::make(256, 0)
  let ends = FixedArray::make(18, 0)
  let moves = FixedArray::make(18, 0)
  let mut code = 0
  let mut at = 0
  for length in 1..<=16 {
    moves[length] = at - code
    let count = counts[length - 1].to_int()
    // No code is all ones.
    if count != 0 && code + count >= 1 << length {
      raise Invalid(BAD_JPEG)
    }
    for _ in 0..<count {
      if length <= 8 {
        let first = code << (8 - length)
        for i in 0..<(1 << (8 - length)) {
          short[first + i] = (length << 8) | values[at].to_int()
        }
      }
      code += 1
      at += 1
    }
    ends[length] = code << (16 - length)
    code = code << 1
  }
  ends[17] = @int.MAX_VALUE
  { short, ends, moves, values, }
}

///|
/// The bits of a scan.
priv struct Bits {
  data : BytesView
  mut at : Int32
  mut held : UInt64
  mut count : Int32
  /// How many bits were asked for past the scan's end.
  mut past : Int32
}

///|
fn Bits::fill(self : Bits) -> Unit {
  while self.count <= 48 {
    let mut byte = 0UL
    if self.at < self.data.length() {
      let b = self.data[self.at]
      if b == 0xFF {
        if self.at + 1 < self.data.length() && self.data[self.at + 1] == 0 {
          byte = 0xFFUL
          self.at += 2
        } else {
          // A marker: the scan or its part ends here.
          self.past += 8
        }
      } else {
        byte = b.to_uint64()
        self.at += 1
      }
    } else {
      self.past += 8
    }
    self.held = (self.held << 8) | byte
    self.count += 8
  }
}

///|
fn Bits::peek16(self : Bits) -> Int32 {
  if self.count < 16 {
    self.fill()
  }
  ((self.held >> (self.count - 16)) & 0xFFFFUL).to_int()
}

///|
fn Bits::take(self : Bits, n : Int32) -> Int32 {
  if n == 0 {
    return 0
  }
  if self.count < n {
    self.fill()
  }
  self.count -= n
  ((self.held >> self.count) & ((1UL << n) - 1UL)).to_int()
}

///|
/// A number of `n` bits, with its sign.
fn Bits::signed(self : Bits, n : Int32) -> Int32 {
  if n == 0 {
    return 0
  }
  let v = self.take(n)
  if v < 1 << (n - 1) {
    v - (1 << n) + 1
  } else {
    v
  }
}

///|
fn Bits::code(self : Bits, codes : Codes) -> Int32 raise PictureError {
  let next = self.peek16()
  let found = codes.short[next >> 8]
  if found != 0 {
    self.count -= found >> 8
    return found & 0xFF
  }
  let mut length = 9
  while next >= codes.ends[length] {
    length += 1
  }
  if length > 16 {
    raise Invalid(BAD_JPEG)
  }
  let at = (next >> (16 - length)) + codes.moves[length]
  if at < 0 || at >= codes.values.length() {
    raise Invalid(BAD_JPEG)
  }
  self.count -= length
  codes.values[at].to_int()
}

///|
/// Goes past the marker between two parts of a scan.
fn Bits::restart(self : Bits) -> Unit raise PictureError {
  self.held = 0UL
  self.count = 0
  self.past = 0
  while self.at + 1 < self.data.length() {
    if self.data[self.at] == 0xFF {
      let m = self.data[self.at + 1].to_int()
      if m >= 0xD0 && m <= 0xD7 {
        self.at += 2
        return
      }
      if m != 0 && m != 0xFF {
        break
      }
    }
    self.at += 1
  }
  raise Invalid(BAD_JPEG)
}

///|
/// One colour of a picture.
priv struct Plane {
  id : Int32
  /// How many blocks of it a unit has across and down.
  h : Int32
  v : Int32
  table : Int32
  /// The blocks that hold the picture, and those of whole units.
  across : Int32
  down : Int32
  wide : Int32
  high : Int32
  /// A progressive file's numbers, 64 a block.
  numbers : FixedArray[Int16]
  /// Its samples, `wide` × 8 a row.
  samples : FixedArray[Byte]
  mut dc : Codes?
  mut ac : Codes?
  mut last : Int32
}

///|
/// The pixels of a whole JPEG, four bytes each.
fn jpeg_pixels(
  b : BytesView,
) -> (Int32, Int32, FixedArray[Byte]) raise PictureError {
  let steps : FixedArray[FixedArray[Int32]?] = FixedArray::make(4, None)
  let dc : FixedArray[Codes?] = FixedArray::make(4, None)
  let ac : FixedArray[Codes?] = FixedArray::make(4, None)
  let planes : Array[Plane] = []
  let mut width = 0
  let mut height = 0
  let mut most_h = 1
  let mut most_v = 1
  let mut progressive = false
  let mut every = 0
  let mut adobe = -1
  let mut scans = 0
  let mut at = 2
  while at + 4 <= b.length() {
    if b[at] != 0xFF {
      at += 1
      continue
    }
    let m = b[at + 1].to_int()
    if m == 0xFF {
      at += 1
      continue
    }
    if m == 0 || m == 1 || (m >= 0xD0 && m <= 0xD8) {
      at += 2
      continue
    }
    if m == 0xD9 {
      break
    }
    let length = be16(b, at + 2)
    if length < 2 || at + 2 + length > b.length() {
      raise Invalid(BAD_JPEG)
    }
    let data = b[at + 4:at + 2 + length]
    at += 2 + length
    if m == 0xDB {
      let mut i = 0
      while i < data.length() {
        let (wide, to) = (data[i].to_int() >> 4, data[i].to_int() & 15)
        i += 1
        let size = if wide == 0 { 64 } else { 128 }
        if to > 3 || wide > 1 || i + size > data.length() {
          raise Invalid(BAD_JPEG)
        }
        let table = FixedArray::make(64, 0)
        for k in 0..<64 {
          table[zigzag[k]] = if wide == 0 {
            data[i + k].to_int()
          } else {
            be16(data, i + 2 * k)
          }
        }
        steps[to] = Some(table)
        i += size
      }
    } else if m == 0xC4 {
      let mut i = 0
      while i + 17 <= data.length() {
        let (kind, to) = (data[i].to_int() >> 4, data[i].to_int() & 15)
        let counts = data[i + 1:i + 17]
        let mut total = 0
        for c in counts {
          total += c.to_int()
        }
        i += 17
        if to > 3 || kind > 1 || total > 256 || i + total > data.length() {
          raise Invalid(BAD_JPEG)
        }
        let codes = Codes::new(counts, data[i:i + total])
        if kind == 0 {
          dc[to] = Some(codes)
        } else {
          ac[to] = Some(codes)
        }
        i += total
      }
    } else if m == 0xDD {
      if data.length() < 2 {
        raise Invalid(BAD_JPEG)
      }
      every = be16(data, 0)
    } else if m == 0xEE {
      if data.length() >= 12 && data is [.. b"Adobe", ..] {
        adobe = data[11].to_int()
      }
    } else if is_frame(m) {
      if m > 0xC2 {
        raise NotYet("a JPEG that is packed without loss or in arithmetic code")
      }
      if !planes.is_empty() || data.length() < 6 {
        raise Invalid(BAD_JPEG)
      }
      if data[0] != 8 {
        raise NotYet("a JPEG of more than eight bits a colour")
      }
      progressive = m == 0xC2
      height = be16(data, 1)
      width = be16(data, 3)
      let count = data[5].to_int()
      if width == 0 || height == 0 || data.length() < 6 + 3 * count {
        raise Invalid(BAD_JPEG)
      }
      if count == 4 {
        raise NotYet("a JPEG in the colours of print (CMYK)")
      }
      if count != 1 && count != 3 {
        raise Invalid(BAD_JPEG)
      }
      let pixels = width.to_int64() * height.to_int64()
      if pixels > MAX_IMAGE_PIXELS {
        raise Invalid(
          "an image of \{width} × \{height} pixels: at most 64 megapixels",
        )
      }
      if progressive && pixels > MAX_PROGRESSIVE {
        raise NotYet("a progressive JPEG of more than 24 megapixels")
      }
      let read = []
      for k in 0..<count {
        let sides = data[7 + 3 * k].to_int()
        let (h, v) = (sides >> 4, sides & 15)
        let table = data[8 + 3 * k].to_int()
        if h < 1 || h > 4 || v < 1 || v > 4 || table > 3 {
          raise Invalid(BAD_JPEG)
        }
        read.push((data[6 + 3 * k].to_int(), h, v, table))
        most_h = if h > most_h { h } else { most_h }
        most_v = if v > most_v { v } else { most_v }
      }
      if count == 1 {
        // One colour alone stands block after block, whatever its sides say.
        read[0] = (read[0].0, 1, 1, read[0].3)
        most_h = 1
        most_v = 1
      }
      for one in read {
        let (id, h, v, table) = one
        if most_h % h != 0 || most_v % v != 0 {
          raise NotYet("a JPEG whose colours have sides of \{h} to \{most_h}")
        }
        let units_x = (width + 8 * most_h - 1) / (8 * most_h)
        let units_y = (height + 8 * most_v - 1) / (8 * most_v)
        let (wide, high) = (units_x * h, units_y * v)
        let (w, d) = (
          (width * h + most_h - 1) / most_h,
          (height * v + most_v - 1) / most_v,
        )
        planes.push({
          id,
          h,
          v,
          table,
          across: (w + 7) / 8,
          down: (d + 7) / 8,
          wide,
          high,
          numbers: FixedArray::make(
            if progressive {
              wide * high * 64
            } else {
              0
            },
            Int16::from_int(0),
          ),
          samples: FixedArray::make(wide * high * 64, 0),
          dc: None,
          ac: None,
          last: 0,
        })
      }
    } else if m == 0xDA {
      if planes.is_empty() || data.length() < 1 {
        raise Invalid(BAD_JPEG)
      }
      let count = data[0].to_int()
      if count < 1 || count > planes.length() || data.length() < 4 + 2 * count {
        raise Invalid(BAD_JPEG)
      }
      let chosen = []
      for k in 0..<count {
        let id = data[1 + 2 * k].to_int()
        guard planes.iter().find_first(p => p.id == id) is Some(plane) else {
          raise Invalid(BAD_JPEG)
        }
        let tables = data[2 + 2 * k].to_int()
        if tables >> 4 > 3 || (tables & 15) > 3 {
          raise Invalid(BAD_JPEG)
        }
        plane.dc = dc[tables >> 4]
        plane.ac = ac[tables & 15]
        plane.last = 0
        chosen.push(plane)
      }
      let scan : Scan = {
        start: data[1 + 2 * count].to_int(),
        end: data[2 + 2 * count].to_int(),
        high: data[3 + 2 * count].to_int() >> 4,
        low: data[3 + 2 * count].to_int() & 15,
        run: 0,
      }
      let bits : Bits = { data: b, at, held: 0UL, count: 0, past: 0, }
      if progressive {
        if scan.start > scan.end ||
          scan.end > 63 ||
          scan.low > 13 ||
          (scan.start == 0 && scan.end != 0) ||
          (scan.start > 0 && count > 1) {
          raise Invalid(BAD_JPEG)
        }
      }
      read_scan(bits, scan, chosen, planes, every, progressive, steps)
      scans += 1
      // A file with scans without end isn't read for ever.
      if scans > 1000 {
        raise Invalid(BAD_JPEG)
      }
      at = bits.at
    }
  }
  if planes.is_empty() || scans == 0 {
    raise Invalid(BAD_JPEG)
  }
  if progressive {
    let block = FixedArray::make(64, 0)
    for plane in planes {
      guard steps[plane.table] is Some(step) else { raise Invalid(BAD_JPEG) }
      for i in 0..<(plane.wide * plane.high) {
        for k in 0..<64 {
          block[k] = plane.numbers[i * 64 + k].to_int() * step[k]
        }
        plane.set_block(i, block)
      }
    }
  }
  let rgb = adobe == 0 ||
    (
      adobe < 0 &&
      planes.length() == 3 &&
      planes[0].id == 'R'.to_int() &&
      planes[1].id == 'G'.to_int() &&
      planes[2].id == 'B'.to_int()
    )
  (width, height, joined(planes, width, height, most_h, most_v, rgb))
}

///|
/// Which numbers a scan brings.
priv struct Scan {
  start : Int32
  end : Int32
  high : Int32
  low : Int32
  /// How many blocks from here on have nothing more.
  mut run : Int32
}

///|
fn read_scan(
  bits : Bits,
  scan : Scan,
  chosen : Array[Plane],
  planes : Array[Plane],
  every : Int32,
  progressive : Bool,
  steps : FixedArray[FixedArray[Int32]?],
) -> Unit raise PictureError {
  let block = FixedArray::make(64, 0)
  let one = (plane : Plane, x : Int32, y : Int32) => {
    let i = y * plane.wide + x
    if progressive {
      scan.block(bits, plane, i * 64)
    } else {
      guard steps[plane.table] is Some(step) else { raise Invalid(BAD_JPEG) }
      read_block(bits, plane, block, step)
      plane.set_block(i, block)
    }
  }
  let next = (done : Int32, all : Int32) => {
    if bits.past > 1024 {
      raise Invalid(BAD_JPEG)
    }
    if every > 0 && done % every == 0 && done < all {
      bits.restart()
      scan.run = 0
      for plane in chosen {
        plane.last = 0
      }
    }
  }
  if chosen is [plane] {
    let all = plane.across * plane.down
    for i in 0..<all {
      one(plane, i % plane.across, i / plane.across)
      next(i + 1, all)
    }
  } else {
    let first = planes[0]
    let units = first.wide / first.h
    let all = units * (first.high / first.v)
    for i in 0..<all {
      let (x, y) = (i % units, i / units)
      for plane in chosen {
        for v in 0..<plane.v {
          for h in 0..<plane.h {
            one(plane, x * plane.h + h, y * plane.v + v)
          }
        }
      }
      next(i + 1, all)
    }
  }
  // Back to the bytes that weren't used: the next marker is found from there.
  bits.held = 0UL
}

///|
fn Plane::codes(self : Plane) -> (Codes, Codes) raise PictureError {
  match (self.dc, self.ac) {
    (Some(dc), Some(ac)) => (dc, ac)
    _ => raise Invalid(BAD_JPEG)
  }
}

///|
/// One block of a baseline scan, multiplied out.
fn read_block(
  bits : Bits,
  plane : Plane,
  block : FixedArray[Int32],
  step : FixedArray[Int32],
) -> Unit raise PictureError {
  let (dc, ac) = plane.codes()
  block.fill(0)
  let size = bits.code(dc)
  if size > 16 {
    raise Invalid(BAD_JPEG)
  }
  plane.last += bits.signed(size)
  block[0] = plane.last * step[0]
  let mut k = 1
  while k < 64 {
    let code = bits.code(ac)
    let (run, size) = (code >> 4, code & 15)
    if size == 0 {
      if run < 15 {
        break
      }
      k += 16
    } else {
      k += run
      if k > 63 {
        raise Invalid(BAD_JPEG)
      }
      let to = zigzag[k]
      block[to] = bits.signed(size) * step[to]
      k += 1
    }
  }
}

///|
/// One block of a progressive scan, whose numbers stand from `at`.
fn Scan::block(
  self : Scan,
  bits : Bits,
  plane : Plane,
  at : Int32,
) -> Unit raise PictureError {
  let to = plane.numbers
  let bit = 1 << self.low
  if self.start == 0 {
    if self.high == 0 {
      guard plane.dc is Some(dc) else { raise Invalid(BAD_JPEG) }
      let size = bits.code(dc)
      if size > 16 {
        raise Invalid(BAD_JPEG)
      }
      plane.last += bits.signed(size)
      to[at] = Int16::from_int(plane.last * bit)
    } else if bits.take(1) == 1 {
      to[at] = Int16::from_int(to[at].to_int() | bit)
    }
    return
  }
  guard plane.ac is Some(ac) else { raise Invalid(BAD_JPEG) }
  if self.high == 0 {
    if self.run > 0 {
      self.run -= 1
      return
    }
    let mut k = self.start
    while k <= self.end {
      let code = bits.code(ac)
      let (run, size) = (code >> 4, code & 15)
      if size == 0 {
        if run < 15 {
          self.run = (1 << run) - 1 + bits.take(run)
          break
        }
        k += 16
      } else {
        k += run
        if k > 63 {
          raise Invalid(BAD_JPEG)
        }
        to[at + zigzag[k]] = Int16::from_int(bits.signed(size) * bit)
        k += 1
      }
    }
    return
  }
  // One more bit for the numbers there are.
  let finer = (i : Int32) => {
    let v = to[i].to_int()
    if bits.take(1) == 1 && (v.abs() & bit) == 0 {
      to[i] = Int16::from_int(if v >= 0 { v + bit } else { v - bit })
    }
  }
  let mut k = self.start
  if self.run == 0 {
    while k <= self.end {
      let code = bits.code(ac)
      let mut run = code >> 4
      let size = code & 15
      let mut new = 0
      if size == 0 {
        if run < 15 {
          self.run = (1 << run) + bits.take(run)
          break
        }
      } else {
        if size != 1 {
          raise Invalid(BAD_JPEG)
        }
        new = if bits.take(1) == 1 { bit } else { -bit }
      }
      while k <= self.end {
        let i = at + zigzag[k]
        k += 1
        if to[i].to_int() != 0 {
          finer(i)
        } else {
          if run == 0 {
            if new != 0 {
              to[i] = Int16::from_int(new)
            }
            break
          }
          run -= 1
        }
      }
    }
  }
  if self.run > 0 {
    while k <= self.end {
      let i = at + zigzag[k]
      if to[i].to_int() != 0 {
        finer(i)
      }
      k += 1
    }
    self.run -= 1
  }
}

///|
fn clamped(v : Int32) -> Byte {
  if v < 0 {
    b'\x00'
  } else if v > 255 {
    b'\xff'
  } else {
    v.to_byte()
  }
}

///|
/// The samples of block `i` from its numbers, which are lost.
fn Plane::set_block(self : Plane, i : Int32, n : FixedArray[Int32]) -> Unit {
  let stride = self.wide * 8
  let at = i / self.wide * 8 * stride + i % self.wide * 8
  let mut flat = true
  for k in 1..<64 {
    if n[k] != 0 {
      flat = false
      break
    }
  }
  if flat {
    let v = clamped((n[0] + 4 + 1024) >> 3)
    for y in 0..<8 {
      for x in 0..<8 {
        self.samples[at + y * stride + x] = v
      }
    }
    return
  }
  // Down the columns, then along the rows.
  for x in 0..<8 {
    turn(n, x, 8, 512)
    for y in 0..<8 {
      n[x + 8 * y] = n[x + 8 * y] >> 10
    }
  }
  for y in 0..<8 {
    turn(n, y * 8, 1, 512 + 65536 + (128 << 17))
    for x in 0..<8 {
      self.samples[at + y * stride + x] = clamped(n[y * 8 + x] >> 17)
    }
  }
}

///|
/// The cosine transform of eight numbers, in steps of 1/4096.
fn turn(n : FixedArray[Int32], at : Int32, step : Int32, round : Int32) -> Unit {
  let get = (k : Int32) => n[at + k * step]
  let (p2, p3) = (get(2), get(6))
  let p1 = (p2 + p3) * 2217
  let t2 = p1 + p3 * -7567
  let t3 = p1 + p2 * 3135
  let (p2, p3) = (get(0), get(4))
  let t0 = (p2 + p3) * 4096
  let t1 = (p2 - p3) * 4096
  let x0 = t0 + t3 + round
  let x3 = t0 - t3 + round
  let x1 = t1 + t2 + round
  let x2 = t1 - t2 + round
  let (t0, t1, t2, t3) = (get(7), get(5), get(3), get(1))
  let p3 = t0 + t2
  let p4 = t1 + t3
  let p1 = t0 + t3
  let p2 = t1 + t2
  let p5 = (p3 + p4) * 4816
  let p1 = p5 + p1 * -3685
  let p2 = p5 + p2 * -10497
  let p3 = p3 * -8034
  let p4 = p4 * -1597
  let t3 = t3 * 6149 + p1 + p4
  let t2 = t2 * 12586 + p2 + p3
  let t1 = t1 * 8410 + p2 + p4
  let t0 = t0 * 1223 + p1 + p3
  n[at] = x0 + t3
  n[at + 7 * step] = x0 - t3
  n[at + step] = x1 + t2
  n[at + 6 * step] = x1 - t2
  n[at + 2 * step] = x2 + t1
  n[at + 5 * step] = x2 - t1
  n[at + 3 * step] = x3 + t0
  n[at + 4 * step] = x3 - t0
}

///|
/// The row `y` of a plane as wide as the picture's units: a plane of half the size is smoothed
/// between its samples, others are repeated.
fn Plane::row(
  self : Plane,
  y : Int32,
  most_h : Int32,
  most_v : Int32,
  out : FixedArray[Byte],
) -> Unit {
  let stride = self.wide * 8
  let rows = self.high * 8
  let (dx, dy) = (most_h / self.h, most_v / self.v)
  let near = y / dy
  let sample = (x : Int32) => {
    let v = self.samples[near * stride + x].to_int()
    if dy != 2 || dx > 2 {
      return v
    }
    let far = if y % 2 == 0 { near - 1 } else { near + 1 }
    let far = if far < 0 || far >= rows { near } else { far }
    (3 * v + self.samples[far * stride + x].to_int() + 2) >> 2
  }
  if dx == 2 && dy <= 2 {
    let mut before = sample(0)
    let mut here = before
    for x in 0..<stride {
      let after = if x + 1 < stride { sample(x + 1) } else { here }
      out[2 * x] = ((3 * here + before + 2) >> 2).to_byte()
      out[2 * x + 1] = ((3 * here + after + 2) >> 2).to_byte()
      before = here
      here = after
    }
  } else {
    for x in 0..<stride {
      let v = sample(x).to_byte()
      for k in 0..<dx {
        out[x * dx + k] = v
      }
    }
  }
}

///|
/// The planes as pixels.
fn joined(
  planes : Array[Plane],
  width : Int32,
  height : Int32,
  most_h : Int32,
  most_v : Int32,
  rgb : Bool,
) -> FixedArray[Byte] {
  let out : FixedArray[Byte] = FixedArray::make(width * height * 4, 255)
  let rows = planes.map(p => {
    let row : FixedArray[Byte] = FixedArray::make(
      p.wide * 8 * (most_h / p.h),
      0,
    )
    row
  })
  for y in 0..<height {
    for i, plane in planes {
      plane.row(y, most_h, most_v, rows[i])
    }
    for x in 0..<width {
      let to = (y * width + x) * 4
      if rows is [grey] {
        out[to] = grey[x]
        out[to + 1] = grey[x]
        out[to + 2] = grey[x]
      } else if rgb {
        for k in 0..<3 {
          out[to + k] = rows[k][x]
        }
      } else {
        let light = rows[0][x].to_int() * 16384 + 8192
        let blue = rows[1][x].to_int() - 128
        let red = rows[2][x].to_int() - 128
        out[to] = clamped((light + red * 22970) >> 14)
        out[to + 1] = clamped((light - red * 11700 - blue * 5638) >> 14)
        out[to + 2] = clamped((light + blue * 29032) >> 14)
      }
    }
  }
  out
}
