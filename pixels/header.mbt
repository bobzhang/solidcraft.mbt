// What a PNG's or JPEG's header says: crates/image-orientation/src/lib.rs. No pixels are decoded.

///|
/// The header of a picture's file.
#derive(Eq, @debug.Debug)
pub(all) struct Header {
  /// `png` or `jpeg`.
  format : String
  /// Its width and height as the file stores them.
  width : Int32
  height : Int32
  /// Its EXIF orientation, 1 to 8.
  orientation : Int32
}

///|
fn be16(b : BytesView, at : Int32) -> Int32 {
  (b[at].to_int() << 8) | b[at + 1].to_int()
}

///|
fn be32(b : BytesView, at : Int32) -> UInt32 {
  (be16(b, at).reinterpret_as_uint() << 16) |
  be16(b, at + 2).reinterpret_as_uint()
}

///|
/// The header of a file; none for anything but a PNG or JPEG with pixels.
pub fn header(b : BytesView) -> Header? {
  if b.length() > 24 &&
    b is [.. b"\x89PNG\r\n\x1a\n", _, _, _, _, .. b"IHDR", ..] {
    let (w, h) = (be32(b, 16), be32(b, 20))
    // A side over this has more pixels than any picture may.
    if w == 0U || h == 0U || w > 0x7fffffffU || h > 0x7fffffffU {
      return None
    }
    return Some({
      format: "png",
      width: w.reinterpret_as_int(),
      height: h.reinterpret_as_int(),
      orientation: png_orientation(b),
    })
  }
  if b is [0xFF, 0xD8, ..] {
    return jpeg_header(b)
  }
  None
}

///|
/// The width and height it shows at: the sides change places for the quarter turns.
pub fn Header::shown(self : Header) -> (Int32, Int32) {
  if self.orientation >= 5 {
    (self.height, self.width)
  } else {
    (self.width, self.height)
  }
}

///|
/// The orientation in an EXIF block, 1 when it says none.
fn exif_orientation(b : BytesView) -> Int32 {
  if b.length() < 8 {
    return 1
  }
  let little = match b {
    [.. b"II\x2a\x00", ..] => true
    [.. b"MM\x00\x2a", ..] => false
    _ => return 1
  }
  let u16 = (at : Int32) => {
    if little {
      (b[at + 1].to_int() << 8) | b[at].to_int()
    } else {
      be16(b, at)
    }
  }
  let u32 = (at : Int32) => {
    let (first, second) = (
      u16(at).reinterpret_as_uint(),
      u16(at + 2).reinterpret_as_uint(),
    )
    if little {
      (second << 16) | first
    } else {
      (first << 16) | second
    }
  }
  let ifd = u32(4)
  if ifd > (b.length() - 2).reinterpret_as_uint() {
    return 1
  }
  let ifd = ifd.reinterpret_as_int()
  for i in 0..<u16(ifd) {
    let at = ifd + 2 + 12 * i
    if at + 12 > b.length() {
      return 1
    }
    if u16(at) == 0x0112 {
      let value = u16(at + 8)
      return if u16(at + 2) == 3 &&
        u32(at + 4) == 1U &&
        value >= 1 &&
        value <= 8 {
        value
      } else {
        1
      }
    }
  }
  1
}

///|
/// A PNG's orientation: that of the first whole `eXIf` chunk before its pixels.
fn png_orientation(b : BytesView) -> Int32 {
  let mut at = 8
  while at + 12 <= b.length() {
    let length = be32(b, at)
    if length > (b.length() - at - 12).reinterpret_as_uint() {
      return 1
    }
    let end = at + 8 + length.reinterpret_as_int()
    let kind = b[at + 4:at + 8]
    if kind == b"IDAT" {
      return 1
    }
    if kind == b"eXIf" && @zip.crc32(b[at + 4:end]) == be32(b, end) {
      return exif_orientation(b[at + 8:end])
    }
    at = end + 4
  }
  1
}

///|
/// A JPEG's header: the size of its first frame, and the last EXIF block before its scan.
fn jpeg_header(b : BytesView) -> Header? {
  let mut stored = None
  let mut orientation = 1
  let mut scanned = false
  let mut i = 2
  while i + 9 < b.length() {
    if b[i] != 0xFF {
      i += 1
      continue
    }
    let m = b[i + 1].to_int()
    if m == 0xFF {
      i += 1
      continue
    }
    if m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7) {
      i += 2
      continue
    }
    let length = be16(b, i + 2)
    if stored is None && is_frame(m) {
      let (h, w) = (be16(b, i + 5), be16(b, i + 7))
      if w == 0 || h == 0 {
        return None
      }
      stored = Some((w, h))
    } else if m == 0xE1 &&
      !scanned &&
      length >= 2 &&
      i + 2 + length <= b.length() &&
      b[i + 4:i + 2 + length] is [.. b"Exif\x00\x00", .. exif] {
      orientation = exif_orientation(exif)
    }
    if m == 0xDA || m == 0xD9 {
      scanned = true
      if stored is Some(_) {
        break
      }
    }
    i += 2 + length
  }
  stored.map(size => {
    format: "jpeg",
    width: size.0,
    height: size.1,
    orientation,
  })
}

///|
/// Whether a marker starts a frame.
fn is_frame(m : Int32) -> Bool {
  m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC
}
