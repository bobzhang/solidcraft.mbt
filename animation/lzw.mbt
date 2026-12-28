// The compression inside a GIF: LZW with codes of 9 to 12 bits, their first bit lowest.

///|
/// Says "start over".
const CLEAR : Int32 = 256

///|
/// Says "that's all".
const END : Int32 = 257

///|
/// How many codes there are at most.
const CODES : Int32 = 4096

///|
/// The code for each run of bytes: that of a code and one more byte. What is from before the last
/// start is told by its round, so that starting over costs nothing.
///
/// The original's writer (weezl) doesn't keep the 17th run a code goes on to until that comes up
/// again. Any reader takes that; it is done here too, so that the files are the same.
priv struct Codes {
  after : FixedArray[Int32]
  /// How many runs each code goes on to.
  onward : FixedArray[Int32]
  mut round : Int32
}

///|
fn Codes::new() -> Codes {
  {
    after: FixedArray::make(CODES * 256, 0),
    onward: FixedArray::make(CODES, 0),
    round: 0,
  }
}

///|
fn Codes::start(self : Codes) -> Unit {
  self.onward.fill(0)
  self.round += 1
  if self.round >= 1 << 18 {
    self.after.fill(0)
    self.round = 1
  }
}

///|
/// The pixels of a rectangle, corners included, row by row.
fn Codes::packed(
  self : Codes,
  pixels : FixedArray[Byte],
  width : Int32,
  x0 : Int32,
  y0 : Int32,
  x1 : Int32,
  y1 : Int32,
) -> Bytes {
  let out = Buffer()
  let mut bits = 0
  let mut held = 0
  let mut size = 9
  let put = (code : Int32) => {
    bits = bits | (code << held)
    held += size
    while held >= 8 {
      out.write_byte((bits & 255).to_byte())
      bits = bits >> 8
      held -= 8
    }
  }
  put(CLEAR)
  self.start()
  let mut next = END + 1
  let mut run = -1
  for y in y0..<=y1 {
    for x in x0..<=x1 {
      let byte = pixels[y * width + x].to_int()
      if run < 0 {
        run = byte
        continue
      }
      let at = run * 256 + byte
      let known = self.after[at]
      if known >> 12 == self.round {
        run = known & (CODES - 1)
        continue
      }
      put(run)
      let from = run
      run = byte
      if next == CODES {
        put(CLEAR)
        self.start()
        size = 9
        next = END + 1
      } else {
        if next == 1 << size {
          size += 1
        }
        self.onward[from] += 1
        if self.onward[from] != 17 {
          self.after[at] = (self.round << 12) | next
        }
        next += 1
      }
    }
  }
  if run >= 0 {
    put(run)
    if next == 1 << size && size < 12 {
      size += 1
    }
  }
  put(END)
  if held > 0 {
    out.write_byte((bits & 255).to_byte())
  }
  out.to_bytes()
}
