// The one palette all frames of a GIF share. Ported from crates/render/src/gif.rs: the frames'
// colours are split where that takes away the most squared error, so a small part of a strong
// colour keeps it instead of being averaged into the shading around it.

///|
/// How many colours a GIF's palette holds.
const COLOURS : Int32 = 256

///|
/// How many pixels have a colour, and the sums its mean and squared error follow from. They are
/// whole numbers, so the order they are added in doesn't matter.
priv struct Sums {
  mut n : Double
  mut r : Double
  mut g : Double
  mut b : Double
  mut q : Double
}

///|
fn Sums::none() -> Sums {
  { n: 0, r: 0, g: 0, b: 0, q: 0, }
}

///|
fn Sums::of(rgb : Int32, n : Double) -> Sums {
  let r = channel(rgb, 16).to_double()
  let g = channel(rgb, 8).to_double()
  let b = channel(rgb, 0).to_double()
  { n, r: n * r, g: n * g, b: n * b, q: n * (r * r + g * g + b * b), }
}

///|
fn Sums::add(self : Sums, o : Sums) -> Unit {
  self.n += o.n
  self.r += o.r
  self.g += o.g
  self.b += o.b
  self.q += o.q
}

///|
/// The squared distance of the pixels from their mean colour, without those of `less`.
fn Sums::error(self : Sums, less? : Sums) -> Double {
  let { n, r, g, b, q, } = match less {
    Some(o) =>
      Sums::{
        n: self.n - o.n,
        r: self.r - o.r,
        g: self.g - o.g,
        b: self.b - o.b,
        q: self.q - o.q,
      }
    None => self
  }
  if n <= 0 {
    0
  } else {
    q - (r * r + g * g + b * b) / n
  }
}

///|
fn Sums::mean(self : Sums) -> Int32 {
  if self.n <= 0 {
    return 0
  }
  let part = (sum : Double) => {
    (sum / self.n).round().clamp(min=0, max=255).to_int()
  }
  (part(self.r) << 16) | (part(self.g) << 8) | part(self.b)
}

///|
fn channel(rgb : Int32, shift : Int32) -> Int32 {
  (rgb >> shift) & 255
}

///|
/// Colours that get one place in the palette, and their best split: the error it takes away, the
/// channel, and the largest value of that on the low side.
priv struct Group {
  node : Int32
  colours : Array[(Int32, Sums)]
  sums : Sums
  split : (Double, Int32, Int32)?
}

///|
fn Group::new(node : Int32, colours : Array[(Int32, Sums)]) -> Group {
  let sums = Sums::none()
  for c in colours {
    sums.add(c.1)
  }
  let mut best : (Double, Int32, Int32)? = None
  for shift in [16, 8, 0] {
    let bins = FixedArray::makei(256, _ => Sums::none())
    for c in colours {
      bins[channel(c.0, shift)].add(c.1)
    }
    let low = Sums::none()
    for v, bin in bins {
      low.add(bin)
      if low.n <= 0 || low.n >= sums.n {
        continue
      }
      let gain = sums.error() - low.error() - sums.error(less=low)
      if !(best is Some((most, _, _)) && gain <= most) {
        best = Some((gain, shift, v))
      }
    }
  }
  let split = if best is Some((gain, _, _)) && gain > 0 { best } else { None }
  { node, colours, sums, split, }
}

///|
/// Counts the colours of frames, to make the palette they share.
struct Counts {
  colours : Map[Int32, Int32]
}

///|
pub fn Counts::new() -> Counts {
  { colours: Map([]), }
}

///|
/// The colour of the pixel at `i`; how opaque it is doesn't count.
fn colour(frame : BytesView, i : Int32) -> Int32 {
  (frame[i * 4].to_int() << 16) |
  (frame[i * 4 + 1].to_int() << 8) |
  frame[i * 4 + 2].to_int()
}

///|
/// Counts one frame of RGBA pixels, or every `stride`-th pixel of it.
pub fn Counts::add(
  self : Counts,
  frame : BytesView,
  stride~ : Int32 = 1,
) -> Unit {
  let count = (rgb, n) => {
    self.colours[rgb] = self.colours.get(rgb).unwrap_or(0) + n
  }
  // Runs of one colour, such as the background, are counted at once.
  let mut run = -1
  let mut n = 0
  for i = 0; i < frame.length() / 4; i = i + stride.max(1) {
    let rgb = colour(frame, i)
    if rgb != run {
      if n > 0 {
        count(run, n)
      }
      run = rgb
      n = 0
    }
    n += 1
  }
  if n > 0 {
    count(run, n)
  }
}

///|
priv enum Node {
  Place(Int32)
  Split(shift~ : Int32, at~ : Int32, left~ : Int32, right~ : Int32)
}

///|
/// Up to 256 colours, and how any colour finds its place among them.
struct Palette {
  /// 0xRRGGBB
  colours : Array[Int32]
  places : Map[Int32, Int32]
  nodes : Array[Node]
}

///|
/// The palette for the colours counted.
pub fn Counts::palette(self : Counts) -> Palette {
  let nodes = [Place(0)]
  let groups = [
    Group::new(
      0,
      self.colours
      .iter()
      .map(c => (c.0, Sums::of(c.0, c.1.to_double())))
      .to_array(),
    ),
  ]
  while groups.length() < COLOURS {
    // The last one of those that take away the most.
    let mut best : (Int32, Double)? = None
    for i, group in groups {
      if group.split is Some((gain, _, _)) &&
        !(best is Some((_, most)) && gain < most) {
        best = Some((i, gain))
      }
    }
    guard best is Some((i, _)) &&
      groups[i] is { split: Some((_, shift, at)), node, colours, .. } else {
      break
    }
    let last = groups.unsafe_pop()
    if i < groups.length() {
      groups[i] = last
    }
    let left = nodes.length()
    nodes.push(Place(0))
    nodes.push(Place(0))
    nodes[node] = Split(shift~, at~, left~, right=left + 1)
    groups.push(
      Group::new(left, colours.filter(c => channel(c.0, shift) <= at)),
    )
    groups.push(
      Group::new(left + 1, colours.filter(c => channel(c.0, shift) > at)),
    )
  }
  let places = Map([])
  for i, group in groups {
    nodes[group.node] = Place(i)
    for c in group.colours {
      places[c.0] = i
    }
  }
  { colours: groups.map(group => group.sums.mean()), places, nodes, }
}

///|
/// The place of a colour, 0xRRGGBB, whether it was counted or not.
pub fn Palette::place(self : Palette, rgb : Int32) -> Int32 {
  if self.places.get(rgb) is Some(i) {
    return i
  }
  for at = 0 {
    match self.nodes[at] {
      Place(i) => break i
      Split(shift~, at=value, left~, right~) =>
        continue if channel(rgb, shift) <= value { left } else { right }
    }
  }
}

///|
/// The colour at a place, 0xRRGGBB; black past the last.
pub fn Palette::colour(self : Palette, place : Int32) -> Int32 {
  self.colours.get(place).unwrap_or(0)
}

///|
/// A frame's pixels as places in the palette.
fn Palette::places_of(self : Palette, frame : BytesView) -> FixedArray[Byte] {
  let mut last = -1
  let mut place = b'\x00'
  FixedArray::makei(frame.length() / 4, i => {
    let rgb = colour(frame, i)
    if rgb != last {
      last = rgb
      place = self.place(rgb).to_byte()
    }
    place
  })
}

///|
/// Which of `frames` frames to count, and every how many pixels of each, so that no more than
/// `most` pixels are looked at: as many whole frames as fit, evenly spaced; when not even two
/// do, up to 8 of them more thinly.
pub fn sampled(
  frames : Int32,
  pixels : Int64,
  most~ : Int64 = 16777216,
) -> (Array[Bool], Int32) {
  if frames <= 0 {
    return ([], 1)
  }
  let whole = most / pixels.max(1)
  if whole >= frames.to_int64() {
    return (Array::make(frames, true), 1)
  }
  let (count, stride) = if whole >= 2 || frames < 2 {
    (whole.max(1).to_int(), 1)
  } else {
    let count = frames.min(8)
    let most = most.max(1)
    let stride = (count.to_int64() * pixels + most - 1) / most
    (count, stride.max(1).to_int())
  }
  let picked = Array::make(frames, false)
  if count == 1 {
    picked[0] = true
  } else {
    for i in 0..<count {
      picked[i * (frames - 1) / (count - 1)] = true
    }
  }
  (picked, stride)
}
