// Ported from crates/engine/src/cmd/compare_picture.rs: how well the outline of bodies in a view
// matches the part in a picture. The reading of the picture file is left to the caller.

///|
/// The most pixels of a picture.
const MOST_PICTURE : Int32 = 16_777_216

///|
/// The most squares either outline is compared on, along its longer side.
const MOST_GRID : Double = 1024.0

///|
/// The background grows from the border through steps of at most this in each colour, so that
/// shading belongs to it and the part's outline stops it.
const SHADE_STEP : Int32 = 12

///|
/// The step tried when nothing is found so: for a white part before light grey.
const FINE_STEP : Int32 = 4

///|
/// At last everything this near to the border's main colour is background: a JPEG file blurs the
/// outline of a light part into smaller steps than any of the above.
const NEAR_MAIN : Int32 = 8

///|
/// A pixel less opaque than this is seen through.
const SEEN_THROUGH : Int32 = 128

///|
/// The fewest pixels of a part.
const LEAST_PART : Int32 = 16

///|
/// How many places along each side the outlines are compared at.
const STATIONS : Int32 = 9

///|
/// The part of a picture that is looked at: left, top, width and height.
pub(all) enum Crop {
  Pixels(Double, Double, Double, Double)
  /// As fractions, from 0 to 1, of the picture's width and height.
  Fraction(Double, Double, Double, Double)
}

///|
/// The side that the outline of the bodies is scaled by to the size of the part in the picture.
/// The scale is the same both ways, whichever it is.
#derive(Eq, @debug.Debug)
pub(all) enum PictureFit {
  Width
  Height
}

///|
/// Squares that belong to a shape or don't, row by row from the top.
priv struct Mask {
  width : Int32
  height : Int32
  on : FixedArray[Bool]
}

///|
/// Colours with their opacity, four bytes a pixel.
priv struct Pixels {
  width : Int32
  height : Int32
  bytes : BytesView
  /// Pixels from one row to the next, and the first one.
  stride : Int32
  start : Int32
}

///|
/// How the outline of bodies lies over the part in a picture where the two match best.
pub struct PictureMatch {
  /// What both cover over what either covers: 1 where they are the same.
  overlap : Double
  /// At nine places along each side, how far the bodies reach past the picture, in mm. None
  /// where one of the two has nothing there.
  top : Array[Double?]
  bottom : Array[Double?]
  left : Array[Double?]
  right : Array[Double?]
  /// How much wider for its height the part in the picture is than the bodies.
  aspect_mismatch : Double
  /// Millimetres a square, across and down.
  mm_per_px : (Double, Double)
  priv picture : Mask
  priv model : Mask
  priv at : (Int32, Int32)
}

///|
/// Width and height of the part found in the picture, in squares.
pub fn PictureMatch::size(self : PictureMatch) -> (Int32, Int32) {
  (self.picture.width, self.picture.height)
}

///|
/// Compares the outline of bodies with the part in a picture, given as four bytes a pixel: red,
/// green, blue and opacity. Only outlines are compared: holes are filled in both. The part is the
/// largest piece that stands out from the picture's border, or, with `whole`, all of `crop`.
pub fn compare_picture(
  model : Silhouette,
  bytes : BytesView,
  width : Int32,
  height : Int32,
  crop? : Crop,
  whole~ : Bool = false,
  fit~ : PictureFit = Width,
) -> PictureMatch raise Refused {
  guard width > 0 && height > 0 else {
    raise Refused("The picture has no pixels.")
  }
  guard width <= MOST_PICTURE / height else {
    raise Refused(
      "The picture is \{width} by \{height} pixels, more than the 16 million this can take.",
    )
  }
  guard bytes.length() == width * height * 4 else {
    raise Refused("The picture's size doesn't fit its pixels.")
  }
  let all : Pixels = { width, height, bytes, stride: width, start: 0, }
  let seen = match crop {
    Some(crop) => all.crop(crop)
    None => all
  }
  guard seen.width >= 2 && seen.height >= 2 else {
    raise Refused(
      "There is no part in the picture: what is looked at is smaller than 2 by 2 pixels.",
    )
  }
  let picture = if whole {
    let (w, h) = on_grid(seen.width.to_double(), seen.height.to_double())
    { width: w, height: h, on: FixedArray::make(w * h, true), }
  } else {
    seen.part()
  }
  let scale = match fit {
    Width => picture.width.to_double() / model.width.to_double()
    Height => picture.height.to_double() / model.height.to_double()
  }
  let (w, h) = on_grid(
    (model.width.to_double() * scale).round().fmax(2.0),
    (model.height.to_double() * scale).round().fmax(2.0),
  )
  let shape = Mask::of(model).resized(w, h)
  shape.fill_holes()
  let (overlap, dx, dy) = best_place(shape, picture)
  let mm_per_px = (
    model.width.to_double() * model.mm_per_px / w.to_double(),
    model.height.to_double() * model.mm_per_px / h.to_double(),
  )
  // Along a row or a column, what the bodies reach past the picture at either end.
  let past = (upright : Bool, first : Bool) => {
    Array::makei(STATIONS, i => {
      let long = if upright { picture.width } else { picture.height }
      let k = long * (i + 1) / (STATIONS + 1)
      let (theirs, ours, move_, mm) = if upright {
        (
          picture.end_of_column(k, first),
          shape.end_of_column(k - dx, first),
          dy,
          mm_per_px.1,
        )
      } else {
        (
          picture.end_of_row(k, first),
          shape.end_of_row(k - dy, first),
          dx,
          mm_per_px.0,
        )
      }
      guard (theirs, ours) is (Some(p), Some(m)) else { return None }
      let more = m + move_ - p
      Some((if first { -more } else { more }).to_double() * mm)
    })
  }
  {
    overlap,
    top: past(true, true),
    bottom: past(true, false),
    left: past(false, true),
    right: past(false, false),
    aspect_mismatch: picture.width.to_double() *
    h.to_double() /
    (picture.height.to_double() * w.to_double()),
    mm_per_px,
    picture,
    model: shape,
    at: (dx, dy),
  }
}

///|
/// A picture of both, with a margin of 8 pixels: the picture's part in blue and the bodies over
/// it in red. Width, height, and four bytes a pixel.
pub fn PictureMatch::overlay(self : PictureMatch) -> (Int32, Int32, Bytes) {
  let margin = 8
  let (dx, dy) = self.at
  let x0 = dx.min(0) - margin
  let y0 = dy.min(0) - margin
  let width = self.picture.width.max(dx + self.model.width) + margin - x0
  let height = self.picture.height.max(dy + self.model.height) + margin - y0
  let bytes = Bytes::makei(width * height * 4, i => {
    let (x, y) = (i / 4 % width + x0, i / 4 / width + y0)
    let color = if self.model.has(x - dx, y - dy) {
      (235, 60, 60)
    } else if self.picture.has(x, y) {
      (70, 110, 230)
    } else {
      (250, 250, 250)
    }
    let value = match i % 4 {
      0 => color.0
      1 => color.1
      2 => color.2
      _ => 255
    }
    value.to_byte()
  })
  (width, height, bytes)
}

///|
fn Pixels::crop(self : Pixels, crop : Crop) -> Pixels raise Refused {
  let (x, y, w, h) = match crop {
    Pixels(x, y, w, h) => (x, y, w, h)
    Fraction(x, y, w, h) => {
      guard [x, y, w, h].all(v => v <= 1.0) else {
        raise Refused("Fractions of the picture are from 0 to 1.")
      }
      let (wide, high) = (self.width.to_double(), self.height.to_double())
      (x * wide, y * high, w * wide, h * high)
    }
  }
  guard [x, y, w, h].all(v => is_real(v) && v >= 0.0) else {
    raise Refused("The place in the picture must be numbers from 0 up.")
  }
  let whole = (v : Double) => v.round().fmin(1.0e9).to_int()
  let (x, y) = (whole(x), whole(y))
  guard x < self.width && y < self.height else {
    raise Refused("The place to look at starts outside the picture.")
  }
  {
    ..self,
    width: whole(w).clamp(min=1, max=self.width - x),
    height: whole(h).clamp(min=1, max=self.height - y),
    start: self.start + y * self.stride + x,
  }
}

///|
fn Pixels::offset(self : Pixels, i : Int32) -> Int32 {
  (self.start + i / self.width * self.stride + i % self.width) * 4
}

///|
fn Pixels::opacity(self : Pixels, i : Int32) -> Int32 {
  self.bytes[self.offset(i) + 3].to_int()
}

///|
/// Red, green and blue in one number.
fn Pixels::color(self : Pixels, i : Int32) -> Int32 {
  let at = self.offset(i)
  (self.bytes[at].to_int() << 16) |
  (self.bytes[at + 1].to_int() << 8) |
  self.bytes[at + 2].to_int()
}

///|
/// The largest difference of two colours in red, green or blue.
fn color_step(a : Int32, b : Int32) -> Int32 {
  let one = (shift : Int32) => {
    (((a >> shift) & 255) - ((b >> shift) & 255)).abs()
  }
  one(16).max(one(8)).max(one(0))
}

///|
/// The squares along the border, the corners twice.
fn border(width : Int32, height : Int32) -> Array[Int32] {
  let list = []
  for x in 0..<width {
    list.push(x)
    list.push((height - 1) * width + x)
  }
  for y in 0..<height {
    list.push(y * width)
    list.push(y * width + width - 1)
  }
  list
}

///|
/// Goes on from `queue` to the squares beside that `enter`, given the one before and the next,
/// lets in. It has to refuse a square that it has let in.
fn spread_over(
  width : Int32,
  height : Int32,
  queue : Array[Int32],
  enter : (Int32, Int32) -> Bool,
) -> Unit {
  while queue.pop() is Some(i) {
    let x = i % width
    if x > 0 && enter(i, i - 1) {
      queue.push(i - 1)
    }
    if x + 1 < width && enter(i, i + 1) {
      queue.push(i + 1)
    }
    if i >= width && enter(i, i - width) {
      queue.push(i - width)
    }
    if i < (height - 1) * width && enter(i, i + width) {
      queue.push(i + width)
    }
  }
}

///|
/// The part in a picture, in a frame that just holds it, with its holes filled.
fn Pixels::part(self : Pixels) -> Mask raise Refused {
  let (width, height) = (self.width, self.height)
  let edge = border(width, height)
  // Only where most of the border is seen through does the opacity say what the part is: one
  // pixel that isn't quite opaque mustn't.
  let clear = edge.iter().filter(i => self.opacity(i) < SEEN_THROUGH).count()
  if clear * 2 > edge.length() {
    let on = FixedArray::makei(width * height, i => self.opacity(i) > 0)
    guard largest_piece({ width, height, on, }) is Some(part) else {
      raise Refused(
        "There is no part in the picture: it is transparent all over.",
      )
    }
    return part
  }
  let counts : Map[Int32, Int32] = Map([])
  for i in edge {
    let color = self.color(i)
    counts[color] = counts.get_or_default(color, 0) + 1
  }
  let mut main = 0
  let mut most = 0
  for color, n in counts {
    if n > most {
      main = color
      most = n
    }
  }
  for limit in [SHADE_STEP, FINE_STEP] {
    let on = FixedArray::make(width * height, true)
    let queue = []
    for i in edge {
      if on[i] && color_step(main, self.color(i)) <= limit {
        on[i] = false
        queue.push(i)
      }
    }
    spread_over(width, height, queue, (i, j) => {
      let far = !on[j] || color_step(self.color(i), self.color(j)) > limit
      if !far {
        on[j] = false
      }
      !far
    })
    if largest_piece({ width, height, on, }) is Some(part) {
      return part
    }
  }
  let on = FixedArray::makei(width * height, i => {
    color_step(main, self.color(i)) > NEAR_MAIN
  })
  guard largest_piece({ width, height, on, }) is Some(part) else {
    raise Refused(
      "There is no part in the picture: its colour is too close to the background's.",
    )
  }
  part
}

///|
/// The largest piece whose squares hang together by their sides, on the grid of the comparison
/// and with its holes filled; None if all are tiny.
fn largest_piece(mask : Mask) -> Mask? {
  let { width, height, on, } = mask
  let piece = FixedArray::make(width * height, 0)
  let queue = []
  let mut pieces = 0
  let mut best = 0
  let mut most = 0
  let mut frame = (0, 0, 0, 0)
  for start in 0..<(width * height) {
    guard on[start] && piece[start] == 0 else { continue }
    pieces += 1
    let k = pieces
    let mut count = 1
    let mut x0 = start % width
    let mut x1 = x0
    let y0 = start / width
    let mut y1 = y0
    piece[start] = k
    queue.push(start)
    spread_over(width, height, queue, (_, j) => {
      let free = on[j] && piece[j] == 0
      if free {
        piece[j] = k
        count += 1
        x0 = x0.min(j % width)
        x1 = x1.max(j % width)
        y1 = y1.max(j / width)
      }
      free
    })
    if count > most {
      most = count
      best = k
      frame = (x0, y0, x1, y1)
    }
  }
  guard most >= LEAST_PART else { return None }
  let (x0, y0, x1, y1) = frame
  let w = x1 - x0 + 1
  let h = y1 - y0 + 1
  let tight : Mask = {
    width: w,
    height: h,
    on: FixedArray::makei(w * h, i => {
      piece[(y0 + i / w) * width + x0 + i % w] == best
    }),
  }
  let (gw, gh) = on_grid(w.to_double(), h.to_double())
  let part = tight.resized(gw, gh)
  part.fill_holes()
  Some(part)
}

///|
/// A size brought down to the grid of the comparison, in its proportions.
fn on_grid(width : Double, height : Double) -> (Int32, Int32) {
  let scale = (MOST_GRID / width.fmax(height)).fmin(1.0)
  let one = (v : Double) => (v * scale).round().to_int().max(2)
  (one(width), one(height))
}

///|
fn Mask::of(shape : Silhouette) -> Mask {
  let on = FixedArray::make(shape.width * shape.height, false)
  for y, row in shape.rows {
    for span in row {
      for x in span.0..<span.1 {
        on[y * shape.width + x] = true
      }
    }
  }
  { width: shape.width, height: shape.height, on, }
}

///|
fn Mask::has(self : Mask, x : Int32, y : Int32) -> Bool {
  x >= 0 &&
  y >= 0 &&
  x < self.width &&
  y < self.height &&
  self.on[y * self.width + x]
}

///|
/// The mask at another size: each square is the one that was at its corner.
fn Mask::resized(self : Mask, width : Int32, height : Int32) -> Mask {
  if width == self.width && height == self.height {
    return self
  }
  let from = (k : Int32, old : Int32, new : Int32) => {
    (k.to_int64() * old.to_int64() / new.to_int64()).to_int()
  }
  {
    width,
    height,
    on: FixedArray::makei(width * height, i => {
      self.on[from(i / width, self.height, height) * self.width +
      from(i % width, self.width, width)]
    }),
  }
}

///|
/// Adds the squares that can't be reached from outside.
fn Mask::fill_holes(self : Mask) -> Unit {
  let { width, height, on, } = self
  let outside = FixedArray::make(width * height, false)
  let queue = []
  for i in border(width, height) {
    if !on[i] && !outside[i] {
      outside[i] = true
      queue.push(i)
    }
  }
  spread_over(width, height, queue, (_, j) => {
    let free = !on[j] && !outside[j]
    if free {
      outside[j] = true
    }
    free
  })
  for i in 0..<(width * height) {
    on[i] = !outside[i]
  }
}

///|
/// The covered squares of each row, from the first number up to the second.
fn Mask::spans(self : Mask) -> Array[Array[(Int32, Int32)]] {
  Array::makei(self.height, y => {
    let row = []
    let mut from = -1
    for x in 0..<=self.width {
      let on = self.has(x, y)
      if on && from < 0 {
        from = x
      } else if !on && from >= 0 {
        row.push((from, x))
        from = -1
      }
    }
    row
  })
}

///|
/// The first or last covered row of a column.
fn Mask::end_of_column(self : Mask, x : Int32, first : Bool) -> Int32? {
  for k in 0..<self.height {
    let y = if first { k } else { self.height - 1 - k }
    if self.has(x, y) {
      return Some(y)
    }
  }
  None
}

///|
/// The first or last covered column of a row.
fn Mask::end_of_row(self : Mask, y : Int32, first : Bool) -> Int32? {
  for k in 0..<self.width {
    let x = if first { k } else { self.width - 1 - k }
    if self.has(x, y) {
      return Some(x)
    }
  }
  None
}

///|
/// Squares that the shape, moved by `dx` and `dy`, shares with the picture.
fn shared_squares(
  shape : Array[Array[(Int32, Int32)]],
  picture : Array[Array[(Int32, Int32)]],
  dx : Int32,
  dy : Int32,
) -> Int32 {
  let mut hits = 0
  let from = (-dy).max(0)
  let to = shape.length().min(picture.length() - dy)
  for r in from..<to {
    let theirs = picture[r + dy]
    for span in shape[r] {
      let (lo, hi) = (span.0 + dx, span.1 + dx)
      for other in theirs {
        if other.0 >= hi {
          break
        }
        hits += (hi.min(other.1) - lo.max(other.0)).max(0)
      }
    }
  }
  hits
}

///|
/// Slides the shape over the picture to where what both cover is most of what either covers:
/// that share, and how far right and down the shape is moved. First in larger steps over all
/// places where the two meet, then in single squares about the best of these.
fn best_place(shape : Mask, picture : Mask) -> (Double, Int32, Int32) {
  let ours = shape.spans()
  let theirs = picture.spans()
  let area = (rows : Array[Array[(Int32, Int32)]]) => {
    let mut sum = 0
    for row in rows {
      for span in row {
        sum += span.1 - span.0
      }
    }
    sum
  }
  let both = area(ours) + area(theirs)
  let (lo_x, hi_x) = (1 - shape.width, picture.width)
  let (lo_y, hi_y) = (1 - shape.height, picture.height)
  let step_x = ((hi_x - lo_x) / 64).clamp(min=4, max=32)
  let step_y = ((hi_y - lo_y) / 64).clamp(min=4, max=32)
  let search = (
    x0 : Int32,
    x1 : Int32,
    sx : Int32,
    y0 : Int32,
    y1 : Int32,
    sy : Int32,
  ) => {
    let mut best = (-1L, 0, 0)
    for dy = y0; dy <= y1; dy = dy + sy {
      for dx = x0; dx <= x1; dx = dx + sx {
        let hits = shared_squares(ours, theirs, dx, dy)
        let either = both - hits
        guard either > 0 else { continue }
        let score = hits.to_int64() * 1_000_000L / either.to_int64()
        if score > best.0 {
          best = (score, dx, dy)
        }
      }
    }
    (best.1, best.2)
  }
  let (x, y) = search(lo_x, hi_x, step_x, lo_y, hi_y, step_y)
  let (x, y) = search(
    (x - step_x).max(lo_x),
    (x + step_x).min(hi_x),
    1,
    (y - step_y).max(lo_y),
    (y + step_y).min(hi_y),
    1,
  )
  let hits = shared_squares(ours, theirs, x, y)
  let either = both - hits
  let overlap = if either > 0 {
    hits.to_double() / either.to_double()
  } else {
    0.0
  }
  (overlap, x, y)
}
