// Animated PNGs from RGBA frames: nothing is lost, and what is see-through stays so. As
// crates/render/src/apng.rs writes them: whole frames, repeated for ever.

///|
/// Writes an animated PNG frame by frame.
struct Apng {
  width : Int32
  height : Int32
  frames : Int32
  out : Buffer
  mut done : Int32
  /// The number the next chunk of the animation has.
  mut next : Int32
}

///|
fn put_int(out : Buffer, v : Int32) -> Unit {
  for shift in [24, 16, 8, 0] {
    out.write_byte(channel(v, shift).to_byte())
  }
}

///|
fn put_chunk(out : Buffer, kind : BytesView, data : BytesView) -> Unit {
  put_int(out, data.length())
  let all = Buffer()
  all.write_bytesview(kind)
  all.write_bytesview(data)
  let all = all.to_bytes()
  out.write_bytesview(all)
  put_int(out, @zip.crc32(all).reinterpret_as_int())
}

///|
/// For `frames` frames. `None` without any, or for a side below 1.
pub fn Apng::new(width : Int32, height : Int32, frames : Int32) -> Apng? {
  guard width >= 1 && height >= 1 && frames >= 1 else { return None }
  let out = Buffer()
  out.write_bytesview(b"\x89PNG\r\n\x1a\n")
  let head = Buffer()
  put_int(head, width)
  put_int(head, height)
  head.write_bytesview(b"\x08\x06\x00\x00\x00")
  put_chunk(out, b"IHDR", head.to_bytes())
  let animated = Buffer()
  put_int(animated, frames)
  put_int(animated, 0)
  put_chunk(out, b"acTL", animated.to_bytes())
  Some({ width, height, frames, out, done: 0, next: 0, })
}

///|
fn Apng::number(self : Apng) -> Int32 {
  self.next += 1
  self.next - 1
}

///|
/// Adds a frame of RGBA pixels, rows from top to bottom, shown for `delay` hundredths of a
/// second. False for a frame of another size, or one too many.
pub fn Apng::push(self : Apng, frame : BytesView, delay : Int32) -> Bool {
  guard self.done < self.frames &&
    frame.length().to_int64() ==
    self.width.to_int64() * self.height.to_int64() * 4 else {
    return false
  }
  let control = Buffer()
  put_int(control, self.number())
  put_int(control, self.width)
  put_int(control, self.height)
  put_int(control, 0)
  put_int(control, 0)
  control.write_byte((delay >> 8).to_byte())
  control.write_byte((delay & 255).to_byte())
  // Of a hundred a second; cleared afterwards, and put in place of what is there.
  control.write_bytesview(b"\x00\x64\x01\x00")
  put_chunk(self.out, b"fcTL", control.to_bytes())
  let rows = filtered(frame, self.width * 4)
  let data = Buffer()
  if self.done > 0 {
    put_int(data, self.number())
  }
  data.write_bytesview(b"\x78\x9c")
  data.write_bytesview(@zip.deflate(rows))
  put_int(data, adler32(rows))
  put_chunk(
    self.out,
    if self.done == 0 {
      b"IDAT"
    } else {
      b"fdAT"
    },
    data.to_bytes(),
  )
  self.done += 1
  true
}

///|
/// The file, or `None` when frames are missing.
pub fn Apng::finish(self : Apng) -> Bytes? {
  guard self.done == self.frames else { return None }
  put_chunk(self.out, b"IEND", b"")
  Some(self.out.to_bytes())
}

///|
/// What a row's byte is expected to be: from the one to its left, above it, and left of that.
fn expected(kind : Int32, left : Int32, up : Int32, corner : Int32) -> Int32 {
  match kind {
    0 => 0
    1 => left
    2 => up
    3 => (left + up) >> 1
    _ => {
      let p = left + up - corner
      let a = (p - left).abs()
      let b = (p - up).abs()
      let c = (p - corner).abs()
      if a <= b && a <= c {
        left
      } else if b <= c {
        up
      } else {
        corner
      }
    }
  }
}

///|
/// The rows, each as its differences from what one of PNG's five filters expects, the one whose
/// differences are the smallest together, after that filter's number.
fn filtered(frame : BytesView, width : Int32) -> Bytes {
  let rows = frame.length() / width
  let out = FixedArray::make(rows * (width + 1), b'\x00')
  for y in 0..<rows {
    let from = y * width
    let to = y * (width + 1)
    let mut least = 2147483647
    for kind in 0..<5 {
      let difference = (x : Int32) => {
        let left = if x >= 4 { frame[from + x - 4].to_int() } else { 0 }
        let up = if y > 0 { frame[from + x - width].to_int() } else { 0 }
        let corner = if x >= 4 && y > 0 {
          frame[from + x - width - 4].to_int()
        } else {
          0
        }
        (frame[from + x].to_int() - expected(kind, left, up, corner)) & 255
      }
      let mut sum = 0
      for x in 0..<width {
        let d = difference(x)
        sum += d.min(256 - d)
        if sum >= least {
          break
        }
      }
      if sum < least {
        least = sum
        out[to] = kind.to_byte()
        for x in 0..<width {
          out[to + 1 + x] = difference(x).to_byte()
        }
      }
    }
  }
  Bytes::from_array(out)
}

///|
/// The check of zlib's format (RFC 1950).
fn adler32(data : BytesView) -> Int32 {
  let mut a = 1
  let mut b = 0
  for byte in data {
    a = (a + byte.to_int()) % 65521
    b = (b + a) % 65521
  }
  (b << 16) | a
}
