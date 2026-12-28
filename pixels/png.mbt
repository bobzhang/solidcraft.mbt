// PNG files (W3C PNG, third edition): read to eight bits a channel, and written.

///|
const BAD_PNG : String = "a damaged PNG file"

///|
/// The passes of an interlaced picture: first column and row, and the steps between.
let passes : ReadOnlyArray[(Int32, Int32, Int32, Int32)] = [
  (0, 0, 8, 8),
  (4, 0, 8, 8),
  (0, 4, 4, 8),
  (2, 0, 4, 4),
  (0, 2, 2, 4),
  (1, 0, 2, 2),
  (0, 1, 1, 2),
]

///|
/// The pixels of a whole PNG, four bytes each: red, green, blue and cover.
fn png_pixels(
  b : BytesView,
) -> (Int32, Int32, FixedArray[Byte]) raise PictureError {
  let (width, height) = (
    be32(b, 16).reinterpret_as_int(),
    be32(b, 20).reinterpret_as_int(),
  )
  let depth = b[24].to_int()
  let colour = b[25].to_int()
  let interlaced = b[28].to_int()
  let channels = match (colour, depth) {
    (0, 1 | 2 | 4 | 8 | 16) => 1
    (2, 8 | 16) => 3
    (3, 1 | 2 | 4 | 8) => 1
    (4, 8 | 16) => 2
    (6, 8 | 16) => 4
    _ => raise Invalid(BAD_PNG)
  }
  if b[26] != 0 || b[27] != 0 || interlaced > 1 {
    raise Invalid(BAD_PNG)
  }
  let packed = @buffer.Buffer()
  let mut palette : BytesView = b""
  let mut clear : BytesView? = None
  let mut at = 8
  let mut ended = false
  while at + 12 <= b.length() {
    let length = be32(b, at)
    if length > (b.length() - at - 12).reinterpret_as_uint() {
      raise Invalid(BAD_PNG)
    }
    let end = at + 8 + length.reinterpret_as_int()
    let kind = b[at + 4:at + 8]
    let data = b[at + 8:end]
    let whole = @zip.crc32(b[at + 4:end]) == be32(b, end)
    // A chunk that a reader has to know has a capital first.
    if !whole && (kind[0].to_int() & 0x20) == 0 {
      raise Invalid(BAD_PNG)
    }
    if whole {
      if kind == b"IDAT" {
        packed.write_bytesview(data)
      } else if kind == b"PLTE" {
        palette = data
      } else if kind == b"tRNS" && clear is None {
        clear = Some(data)
      } else if kind == b"IEND" {
        ended = true
        break
      }
    }
    at = end + 4
  }
  if !ended || (colour == 3 && palette.length() < 3) {
    raise Invalid(BAD_PNG)
  }
  let bits = channels * depth
  let row_bytes = (w : Int32) => (w.to_int64() * bits.to_int64() + 7L) / 8L
  // The size of each pass, an empty one left out.
  let sizes = []
  if interlaced == 1 {
    for pass in passes {
      let (x, y, dx, dy) = pass
      let w = (width - x + dx - 1) / dx
      let h = (height - y + dy - 1) / dy
      if w > 0 && h > 0 {
        sizes.push((w, h, pass))
      }
    }
  } else {
    sizes.push((width, height, (0, 0, 1, 1)))
  }
  let mut total = 0L
  for one in sizes {
    total += (row_bytes(one.0) + 1L) * one.1.to_int64()
  }
  if total > MAX_IMAGE_PIXELS * 4L + 1000000L {
    raise Invalid(
      "an image of \{width} × \{height} pixels takes over 256 MB to decode",
    )
  }
  let packed = packed.to_bytes()
  // The head of a deflated stream: its method, and a sum that 31 divides.
  if packed.length() < 6 ||
    (packed[0].to_int() & 15) != 8 ||
    packed[0].to_int() >> 4 > 7 ||
    be16(packed, 0) % 31 != 0 ||
    (packed[1].to_int() & 32) != 0 {
    raise Invalid(BAD_PNG)
  }
  let raw = @zip.inflate_prefix(packed[2:], total.to_int()) catch {
    _ => raise Invalid(BAD_PNG)
  }
  let raw = raw.0
  if raw.length().to_int64() < total {
    raise Invalid(BAD_PNG)
  }
  let out : FixedArray[Byte] = FixedArray::make(width * height * 4, 0)
  let step = if bits < 8 { 1 } else { bits / 8 }
  let mut from = 0
  for one in sizes {
    let (w, h, (x, y, dx, dy)) = one
    let length = row_bytes(w).to_int()
    let mut before : FixedArray[Byte] = FixedArray::make(length, 0)
    let mut row : FixedArray[Byte] = FixedArray::make(length, 0)
    for r in 0..<h {
      unfilter(raw, from, row, before, step)
      from += length + 1
      let line = (y + r * dy) * width
      for c in 0..<w {
        let to = (line + x + c * dx) * 4
        let sample = (k : Int32) => {
          if depth == 8 {
            row[c * channels + k].to_int()
          } else if depth == 16 {
            let i = (c * channels + k) * 2
            (row[i].to_int() << 8) | row[i + 1].to_int()
          } else {
            let bit = c * depth
            (row[bit / 8].to_int() >> (8 - depth - bit % 8)) &
            ((1 << depth) - 1)
          }
        }
        // To eight bits.
        let byte = (v : Int32) => {
          let v = match depth {
            16 => (v + 128) / 257
            8 => v
            _ => v * (255 / ((1 << depth) - 1))
          }
          v.to_byte()
        }
        let set = (r : Byte, g : Byte, b : Byte, a : Byte) => {
          out[to] = r
          out[to + 1] = g
          out[to + 2] = b
          out[to + 3] = a
        }
        match colour {
          3 => {
            let i = sample(0)
            if i * 3 + 3 > palette.length() {
              // As a colour the palette lacks is read: black.
              set(0, 0, 0, 255)
            } else {
              let a = match clear {
                Some(clear) if i < clear.length() => clear[i]
                _ => b'\xff'
              }
              set(palette[i * 3], palette[i * 3 + 1], palette[i * 3 + 2], a)
            }
          }
          0 => {
            let v = sample(0)
            let a : Byte = match clear {
              Some(clear) if clear.length() >= 2 && be16(clear, 0) == v => 0
              _ => 255
            }
            set(byte(v), byte(v), byte(v), a)
          }
          2 => {
            let (r, g, b) = (sample(0), sample(1), sample(2))
            let a : Byte = match clear {
              Some(clear) if clear.length() >= 6 &&
                be16(clear, 0) == r &&
                be16(clear, 2) == g &&
                be16(clear, 4) == b => 0
              _ => 255
            }
            set(byte(r), byte(g), byte(b), a)
          }
          4 => {
            let v = byte(sample(0))
            set(v, v, v, byte(sample(1)))
          }
          _ =>
            set(
              byte(sample(0)),
              byte(sample(1)),
              byte(sample(2)),
              byte(sample(3)),
            )
        }
      }
      let done = row
      row = before
      before = done
    }
  }
  (width, height, out)
}

///|
/// One row of a PNG, its filter taken off: `raw` from `from`, its filter's byte first.
fn unfilter(
  raw : Bytes,
  from : Int32,
  row : FixedArray[Byte],
  before : FixedArray[Byte],
  step : Int32,
) -> Unit raise PictureError {
  let filter = raw[from].to_int()
  if filter > 4 {
    raise Invalid(BAD_PNG)
  }
  for i in 0..<row.length() {
    let left = if i >= step { row[i - step].to_int() } else { 0 }
    let up = before[i].to_int()
    let add = match filter {
      0 => 0
      1 => left
      2 => up
      3 => (left + up) / 2
      _ => {
        let corner = if i >= step { before[i - step].to_int() } else { 0 }
        let guess = left + up - corner
        let (a, b, c) = (
          (guess - left).abs(),
          (guess - up).abs(),
          (guess - corner).abs(),
        )
        if a <= b && a <= c {
          left
        } else if b <= c {
          up
        } else {
          corner
        }
      }
    }
    row[i] = (raw[from + 1 + i].to_int() + add).to_byte()
  }
}

///|
/// Pixels of four bytes, row by row, as a PNG file whose pixels are `pitch` millimetres wide.
pub fn to_png(
  width : Int32,
  height : Int32,
  rgba : Bytes,
  pitch : Double,
) -> Bytes {
  let out = @buffer.Buffer()
  let chunk = (kind : Bytes, data : Bytes) => {
    let body = @buffer.Buffer()
    body.write_bytesview(kind)
    body.write_bytesview(data)
    let body = body.to_bytes()
    out.write_uint_be(data.length().reinterpret_as_uint())
    out.write_bytesview(body)
    out.write_uint_be(@zip.crc32(body))
  }
  out.write_bytesview(b"\x89PNG\r\n\x1a\n")
  let head = @buffer.Buffer()
  head.write_uint_be(width.reinterpret_as_uint())
  head.write_uint_be(height.reinterpret_as_uint())
  head.write_bytesview(b"\x08\x06\x00\x00\x00")
  chunk(b"IHDR", head.to_bytes())
  let phys = @buffer.Buffer()
  let per_metre = (1000.0 / pitch).round().to_int().reinterpret_as_uint()
  phys.write_uint_be(per_metre)
  phys.write_uint_be(per_metre)
  phys.write_byte(1)
  chunk(b"pHYs", phys.to_bytes())
  // Each row takes the filter that leaves the smallest numbers, of none, left and up.
  let length = width * 4
  let rows = @buffer.Buffer()
  for r in 0..<height {
    let from = r * length
    let kept = (filter : Int32, i : Int32) => {
      let less = match filter {
        1 => if i >= 4 { rgba[from + i - 4].to_int() } else { 0 }
        2 => if r > 0 { rgba[from + i - length].to_int() } else { 0 }
        _ => 0
      }
      (rgba[from + i].to_int() - less).to_byte()
    }
    let mut best = (0, @int.MAX_VALUE)
    for filter in 0..<3 {
      let mut size = 0
      for i in 0..<length {
        let v = kept(filter, i).to_int()
        size += if v < 128 { v } else { 256 - v }
      }
      if size < best.1 {
        best = (filter, size)
      }
    }
    rows.write_byte(best.0.to_byte())
    for i in 0..<length {
      rows.write_byte(kept(best.0, i))
    }
  }
  let rows = rows.to_bytes()
  let data = @buffer.Buffer()
  data.write_bytesview(b"\x78\x9c")
  data.write_bytesview(@zip.deflate(rows))
  let mut a = 1U
  let mut b = 0U
  for byte in rows {
    a = (a + byte.to_uint()) % 65521U
    b = (b + a) % 65521U
  }
  data.write_uint_be((b << 16) | a)
  chunk(b"IDAT", data.to_bytes())
  chunk(b"IEND", b"")
  out.to_bytes()
}
