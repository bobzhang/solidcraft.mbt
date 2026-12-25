// Animated GIFs (GIF89a) from RGBA frames, for motion animations. Ported from
// crates/render/src/gif.rs: each frame after the first holds only the rectangle that changed, and
// nothing is dithered, so what stands still stays still.

///|
/// How long each of `frames` frames shows, in hundredths of a second, so that they play at `fps`
/// on average: 24 frames a second are frames of 4 and of 5. None is shorter than 2, which viewers
/// slow down, or longer than a second. Empty for a rate that is no number above 0.
pub fn delays(frames : Int32, fps : Double) -> Array[Int32] {
  if fps.is_nan() || fps.is_inf() || fps <= 0 {
    return []
  }
  let at = (k : Int32) => (k.to_double() * 100 / fps).round()
  Array::makei(frames.max(0), k => {
    (at(k + 1) - at(k)).clamp(min=2, max=100).to_int()
  })
}

///|
/// Writes a GIF frame by frame; it repeats for ever.
struct Gif {
  width : Int32
  height : Int32
  palette : Palette
  out : Buffer
  codes : Codes
  mut before : FixedArray[Byte]?
}

///|
fn put_short(out : Buffer, v : Int32) -> Unit {
  out.write_byte((v & 255).to_byte())
  out.write_byte((v >> 8).to_byte())
}

///|
/// `None` for a side that a GIF can't have (1 to 65535).
pub fn Gif::new(width : Int32, height : Int32, palette : Palette) -> Gif? {
  guard width is (1..<=65535) && height is (1..<=65535) else { return None }
  let out = Buffer()
  out.write_bytesview(b"GIF89a")
  put_short(out, width)
  put_short(out, height)
  // One table of 256 colours, the first one behind everything, square pixels.
  out.write_bytesview(b"\xf7\x00\x00")
  for place in 0..<COLOURS {
    let rgb = palette.colour(place)
    for shift in [16, 8, 0] {
      out.write_byte(channel(rgb, shift).to_byte())
    }
  }
  // Repeat for ever.
  out.write_bytesview(b"\x21\xff\x0bNETSCAPE2.0\x03\x01\x00\x00\x00")
  Some({ width, height, palette, out, codes: Codes::new(), before: None, })
}

///|
/// Adds a frame of RGBA pixels, rows from top to bottom, shown for `delay` hundredths of a
/// second. False for a frame of another size.
pub fn Gif::push(self : Gif, frame : BytesView, delay : Int32) -> Bool {
  guard frame.length().to_int64() ==
    self.width.to_int64() * self.height.to_int64() * 4 else {
    return false
  }
  let now = self.palette.places_of(frame)
  let (x0, y0, x1, y1) = match self.before {
    Some(before) => changed(before, now, self.width)
    None => (0, 0, self.width - 1, self.height - 1)
  }
  let out = self.out
  // It stays under the next frame.
  out.write_bytesview(b"\x21\xf9\x04\x04")
  put_short(out, delay)
  out.write_bytesview(b"\x00\x00\x2c")
  put_short(out, x0)
  put_short(out, y0)
  put_short(out, x1 - x0 + 1)
  put_short(out, y1 - y0 + 1)
  out.write_bytesview(b"\x00\x08")
  let coded = self.codes.packed(now, self.width, x0, y0, x1, y1)
  for at = 0; at < coded.length(); at = at + 255 {
    let block = coded[at:(at + 255).min(coded.length())]
    out.write_byte(block.length().to_byte())
    out.write_bytesview(block)
  }
  out.write_byte(0)
  self.before = Some(now)
  true
}

///|
/// The file, or `None` without a frame.
pub fn Gif::finish(self : Gif) -> Bytes? {
  guard self.before is Some(_) else { return None }
  self.out.write_byte(0x3b)
  Some(self.out.to_bytes())
}

///|
/// The smallest rectangle with every pixel that differs, corners included; the first pixel when
/// none does.
fn changed(
  before : FixedArray[Byte],
  now : FixedArray[Byte],
  width : Int32,
) -> (Int32, Int32, Int32, Int32) {
  let mut x0 = width
  let mut x1 = -1
  let mut y0 = -1
  let mut y1 = -1
  for i, place in now {
    if before[i] != place {
      let x = i % width
      let y = i / width
      if y0 < 0 {
        y0 = y
      }
      y1 = y
      x0 = x0.min(x)
      x1 = x1.max(x)
    }
  }
  if x1 < 0 {
    (0, 0, 0, 0)
  } else {
    (x0, y0, x1, y1)
  }
}

///|
/// The GIF of all `frames` at once, with a palette of all their colours. `None` without a
/// frame, for one of the wrong size, or without a delay for each.
pub fn gif(
  width : Int32,
  height : Int32,
  frames : Array[Bytes],
  delays : Array[Int32],
) -> Bytes? {
  guard frames.length() == delays.length() else { return None }
  let counts = Counts::new()
  for frame in frames {
    counts.add(frame)
  }
  guard Gif::new(width, height, counts.palette()) is Some(out) else {
    return None
  }
  for i, frame in frames {
    guard out.push(frame, delays[i]) else { return None }
  }
  out.finish()
}
