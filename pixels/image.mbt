// A picture's file on paper: crates/render/src/sheet_image.rs. It is decoded once and stretched over
// its rectangle: each pixel of the grid is the average of the picture under it, in linear light, its
// colour weighed by its cover.

///|
/// A file's pixels, turned as its EXIF orientation says: four bytes each, the top row first.
pub struct Image {
  width : Int32
  height : Int32
  rgba : FixedArray[Byte]
}

///|
/// The picture in a whole PNG or JPEG file.
pub fn Image::decode(b : BytesView) -> Image raise PictureError {
  let whole = match b {
    [.. b"\x89PNG\r\n\x1a\n", ..] =>
      b.length() > 45 &&
      b[b.length() - 12:] == b"\x00\x00\x00\x00IEND\xae\x42\x60\x82"
    [0xFF, 0xD8, 0xFF, .., 0xFF, 0xD9] => true
    _ => false
  }
  guard whole && header(b) is Some(head) else {
    raise Invalid("not a whole PNG or JPEG file")
  }
  if head.width.to_int64() * head.height.to_int64() > MAX_IMAGE_PIXELS {
    raise Invalid(
      "an image of \{head.width} × \{head.height} pixels: at most 64 megapixels",
    )
  }
  let (width, height, rgba) = if head.format == "png" {
    png_pixels(b)
  } else {
    jpeg_pixels(b)
  }
  { width, height, rgba, }.turned(head.orientation)
}

///|
/// The picture turned and mirrored as an EXIF orientation says.
fn Image::turned(self : Image, orientation : Int32) -> Image {
  if orientation <= 1 || orientation > 8 {
    return self
  }
  let (w, h) = (self.width, self.height)
  let (width, height) = if orientation >= 5 { (h, w) } else { (w, h) }
  let rgba : FixedArray[Byte] = FixedArray::make(self.rgba.length(), 0)
  for y in 0..<height {
    for x in 0..<width {
      let (from_x, from_y) = match orientation {
        2 => (w - 1 - x, y)
        3 => (w - 1 - x, h - 1 - y)
        4 => (x, h - 1 - y)
        5 => (y, x)
        6 => (y, h - 1 - x)
        7 => (w - 1 - y, h - 1 - x)
        _ => (w - 1 - y, x)
      }
      let (from, to) = ((from_y * w + from_x) * 4, (y * width + x) * 4)
      for k in 0..<4 {
        rgba[to + k] = self.rgba[from + k]
      }
    }
  }
  { width, height, rgba, }
}

///|
/// The pixels of a side that a pixel of the grid covers: the first, and how much of each.
priv struct Span {
  first : Int32
  weights : Array[Double]
}

///|
/// Those of a side of `count` pixels, `side` long, that `a` to `b` covers.
fn span(a : Double, b : Double, side : Double, count : Int32) -> Span {
  let n = count.to_double()
  let within = (v : Double) => if v < 0.0 { 0.0 } else if v > n { n } else { v }
  let (a, b) = (within(a / side * n), within(b / side * n))
  if b - a <= 1.0e-9 {
    return { first: 0, weights: [], }
  }
  let (first, last) = (a.floor().to_int(), b.ceil().to_int())
  let weights = []
  for t in first..<last {
    let (low, high) = (t.to_double(), t.to_double() + 1.0)
    weights.push(
      (if b < high { b } else { high }) - (if a > low { a } else { low }),
    )
  }
  { first, weights, }
}

///|
/// How many pixels of a row or column are many for one dot.
const MANY : Int32 = 64

///|
/// The one pixel it lies in, if it does.
fn Span::within(self : Span) -> Int32? {
  if self.weights.length() == 1 {
    Some(self.first)
  } else {
    None
  }
}

///|
/// An sRGB value as linear light.
fn linear(encoded : Double) -> Double {
  if encoded <= 0.04045 {
    encoded / 12.92
  } else {
    @det.powf((encoded + 0.055) / 1.055, 2.4)
  }
}

///|
/// Linear light as the nearest sRGB code.
fn encoded(linear : Double) -> Byte {
  let v = if linear <= 0.0031308 {
    12.92 * linear
  } else {
    1.055 * @det.powf(linear, 1.0 / 2.4) - 0.055
  }
  let v = if v > 0.0 { if v < 1.0 { v } else { 1.0 } } else { 0.0 }
  (v * 255.0 + 0.5).floor().to_int().to_byte()
}

///|
/// The picture stretched over `rect` on paper, for a window of a grid: four bytes a pixel, the top
/// row first.
pub fn Image::rows(
  self : Image,
  rect : @geom.Aabb2,
  grid : Grid,
  window : Window,
) -> Bytes raise PictureError {
  let size = rect.max - rect.min
  if ![rect.min.x, rect.min.y, size.x, size.y].iter().all(finite) ||
    size.x <= 0.0 ||
    size.y <= 0.0 {
    raise Invalid("an image needs a finite rectangle of some size")
  }
  if window.x0 < 0 ||
    window.y0 < 0 ||
    window.x0 >= window.x1 ||
    window.y0 >= window.y1 ||
    window.x1 > grid.width ||
    window.y1 > grid.height {
    raise Invalid("a window outside its grid")
  }
  let columns = Array::makei(window.x1 - window.x0, i => {
    let (a, b) = grid.column(window.x0 + i)
    span(a - rect.min.x, b - rect.min.x, size.x, self.width)
  })
  let light = FixedArray::makei(256, code => linear(code.to_double() / 255.0))
  let out : FixedArray[Byte] = FixedArray::make(
    columns.length() * (window.y1 - window.y0) * 4,
    0,
  )
  let mut to = 0
  let line = columns.length() * 4
  // Dots beside each other that lie within one row or column of the picture are the same. Where
  // each takes many pixels, they are read once: a picture of one long row would else take minutes.
  let widest = columns.fold(init=0, (n, c) => {
    let own = c.weights.length()
    if own > n {
      own
    } else {
      n
    }
  })
  let mut before : Int32? = None
  for r in window.y0..<window.y1 {
    let (low, high) = grid.row(r)
    let row = span(rect.max.y - high, rect.max.y - low, size.y, self.height)
    let within = row.within()
    if widest > MANY && within is Some(_) && within == before {
      for i in 0..<line {
        out[to + i] = out[to + i - line]
      }
      to += line
      continue
    }
    before = within
    let mut left : Int32? = None
    for column in columns {
      let within = column.within()
      if row.weights.length() > MANY && within is Some(_) && within == left {
        for k in 0..<4 {
          out[to + k] = out[to + k - 4]
        }
      } else {
        self.average(column, row, light, out, to)
      }
      left = within
      to += 4
    }
  }
  Bytes::from_array(out[:])
}

///|
/// Writes the average of the pixels `column` and `row` cover.
fn Image::average(
  self : Image,
  column : Span,
  row : Span,
  light : FixedArray[Double],
  out : FixedArray[Byte],
  to : Int32,
) -> Unit {
  let sum = (weights : Array[Double]) => weights.fold(init=0.0, (a, b) => a + b)
  let total = sum(column.weights) * sum(row.weights)
  if total <= 0.0 {
    return
  }
  let mut red = 0.0
  let mut green = 0.0
  let mut blue = 0.0
  let mut cover = 0.0
  for i, wy in row.weights {
    for k, wx in column.weights {
      let at = ((row.first + i) * self.width + column.first + k) * 4
      let alpha = self.rgba[at + 3].to_double() / 255.0
      let w = wx * wy
      red += light[self.rgba[at].to_int()] * alpha * w
      green += light[self.rgba[at + 1].to_int()] * alpha * w
      blue += light[self.rgba[at + 2].to_int()] * alpha * w
      cover += alpha * w
    }
  }
  if cover <= 0.0 {
    return
  }
  out[to] = encoded(red / cover)
  out[to + 1] = encoded(green / cover)
  out[to + 2] = encoded(blue / cover)
  out[to + 3] = (cover / total * 255.0 + 0.5).floor().to_int().to_byte()
}
