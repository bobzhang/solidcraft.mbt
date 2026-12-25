// Ported from the tests of crates/render/src/gif.rs, apng.rs and
// crates/engine/src/cmd/motion_animation.rs.

///|
fn drawn(
  width : Int32,
  height : Int32,
  colour : (Int32, Int32) -> (Int32, Int32, Int32),
) -> Bytes {
  Bytes::makei(width * height * 4, i => {
    let (r, g, b) = colour(i / 4 % width, i / 4 / width)
    [r, g, b, 255][i % 4].to_byte()
  })
}

///|
/// What the codes of a GIF's picture stand for.
fn unpacked(data : Bytes) -> Array[Byte] {
  let out = []
  let runs : Array[Array[Byte]] = []
  let mut size = 9
  let mut at = 0
  let mut before : Array[Byte]? = None
  for ;; {
    let mut code = 0
    for i in 0..<size {
      let bit = (data[(at + i) / 8].to_int() >> ((at + i) % 8)) & 1
      code = code | (bit << i)
    }
    at += size
    if code == CLEAR {
      runs.clear()
      for i in 0..<258 {
        runs.push([(i & 255).to_byte()])
      }
      size = 9
      before = None
      continue
    }
    if code == END {
      break
    }
    if before is Some(before) && runs.length() < CODES {
      let next = if code < runs.length() { runs[code] } else { before }
      runs.push([..before, next[0]])
    }
    let run = runs[code]
    out.append(run)
    before = Some(run)
    if runs.length() == 1 << size && size < 12 {
      size += 1
    }
  }
  out
}

///|
fn short(b : Bytes, at : Int32) -> Int32 {
  b[at].to_int() + b[at + 1].to_int() * 256
}

///|
/// The frames of a GIF, each drawn over the one before, and how long they show.
fn read(gif : Bytes) -> (Int32, Int32, Array[Bytes], Array[Int32]) {
  let width = short(gif, 6)
  let height = short(gif, 8)
  let canvas = FixedArray::make(width * height * 4, b'\xff')
  let frames = []
  let delays = []
  let mut at = 13 + 768
  while gif[at] != b'\x3b' {
    if gif[at] == b'\x21' {
      if gif[at + 1] == b'\xf9' {
        delays.push(short(gif, at + 4))
      }
      at += 2
      while gif[at] != 0 {
        at += gif[at].to_int() + 1
      }
      at += 1
      continue
    }
    let x0 = short(gif, at + 1)
    let y0 = short(gif, at + 3)
    let wide = short(gif, at + 5)
    at += 11
    let data = Buffer()
    while gif[at] != 0 {
      let n = gif[at].to_int()
      data.write_bytesview(gif[at + 1:at + 1 + n])
      at += n + 1
    }
    at += 1
    for i, place in unpacked(data.to_bytes()) {
      let to = ((y0 + i / wide) * width + x0 + i % wide) * 4
      for c in 0..<3 {
        canvas[to + c] = gif[13 + place.to_int() * 3 + c]
      }
    }
    frames.push(Bytes::from_array(canvas))
  }
  (width, height, frames, delays)
}

///|
test "few colours come back exactly, and frames keep their size" {
  let bands = (from : Int32, to : Int32) => {
    drawn(37, 23, (x, y) => {
      if x >= from && x < to {
        (250, 30, 30)
      } else if y > 15 {
        (20, 200, 60)
      } else {
        (220, 224, 230)
      }
    })
  }
  let a = bands(0, 10)
  // Only the red band moves.
  let b = bands(5, 15)
  let (width, height, frames, delays) = read(
    gif(37, 23, [a, b, b], [5, 5, 5]).unwrap(),
  )
  assert_eq((width, height, delays), (37, 23, [5, 5, 5]))
  assert_eq(frames, [a, b, b])
}

///|
test "a thin strong line keeps its colour among many shades" {
  let frame = drawn(300, 200, (x, y) => {
    if y == 100 {
      (30, 220, 40)
    } else if x is (40..<80) && y is (40..<80) {
      (200 + y % 40, 30, 30)
    } else {
      let g = 60 + x * 180 / 300
      (g, (g + y / 4).min(255), g + 10)
    }
  })
  let (_, _, frames, _) = read(gif(300, 200, [frame], [4]).unwrap())
  let at = (x : Int32, y : Int32) => colour(frames[0], y * 300 + x)
  assert_eq(at(150, 100), 0x1edc28)
  let red = at(60, 60)
  assert_true(
    channel(red, 16) > 180 && channel(red, 8) < 60 && channel(red, 0) < 60,
  )
  let mut worst = 0
  for i in 0..<frame.length() {
    worst = worst.max((frame[i].to_int() - frames[0][i].to_int()).abs())
  }
  assert_true(worst <= 12)
}

///|
/// Noise with many colours that comes out the same every time.
fn noise(seed : Int32) -> Bytes {
  let mut state = seed
  drawn(90, 70, (_, _) => {
    state = (state * 1103515245 + 12345) & 0x7fffffff
    ((state >> 8) & 63, (state >> 14) & 63, (state >> 20) & 63)
  })
}

///|
test "long runs of codes start over and stay readable" {
  // Far more codes than there are, and more than 17 colours after one.
  let palette_of = frame => {
    let counts = Counts::new()
    counts.add(frame)
    counts.palette()
  }
  let frame = noise(7)
  let palette = palette_of(frame)
  let (_, _, frames, _) = read(gif(90, 70, [frame], [4]).unwrap())
  for i in 0..<(90 * 70) {
    assert_eq(
      colour(frames[0], i),
      palette.colour(palette.place(colour(frame, i))),
    )
  }
}

///|
test "what can't be a GIF" {
  assert_true(gif(4, 4, [], []) is None)
  assert_true(gif(4, 4, [Bytes::make(63, 0)], [5]) is None)
  assert_true(gif(0, 4, [b""], [5]) is None)
  assert_true(gif(70_000, 1, [Bytes::make(280_000, 0)], [5]) is None)
  let frame = Bytes::make(64, 0)
  assert_true(gif(4, 4, [frame, frame], [5]) is None)
  assert_true(gif(4, 4, [frame], [5, 5]) is None)
  for fps in [0.0, -1.0, @double.not_a_number, @double.infinity] {
    assert_eq(delays(3, fps), [])
  }
}

///|
test "frames play at the rate asked for on average" {
  assert_eq(delays(6, 30), [3, 4, 3, 3, 4, 3])
  assert_eq(delays(6, 24), [4, 4, 5, 4, 4, 4])
  for fps in [1.0, 7.0, 12.0, 20.0, 24.0, 25.0, 29.97, 30.0, 33.0, 45.0, 50.0] {
    let d = delays(fps.round().to_int() * 3, fps)
    let total = d.fold(init=0, (a, b) => a + b).to_double()
    assert_true((total - d.length().to_double() * 100 / fps).abs() <= 0.5)
    assert_true(d.all(x => x is (2..<=100)))
  }
}

///|
test "a colour not counted goes to the place nearest by the splits" {
  let counts = Counts::new()
  for _ in 0..<300 {
    counts.add(b"\xdc\x14\x14\xff\x14\xdc\xdc\xff")
  }
  let palette = counts.palette()
  let warm = palette.colour(palette.place(0xfa1e1e))
  assert_true(channel(warm, 16) > 150 && channel(warm, 0) < 100)
  let counts = Counts::new()
  counts.add(b"\xdc\x14\x14\xff".repeat(16), stride=4)
  counts.add(b"\x14\x14\xdc\xff".repeat(16), stride=4)
  let palette = counts.palette()
  assert_eq(palette.colour(palette.place(0x1414dc)), 0x1414dc)
}

///|
test "which frames are counted" {
  assert_eq(sampled(3, 100, most=1000), ([true, true, true], 1))
  assert_eq(sampled(5, 100, most=300), ([true, false, true, false, true], 1))
  // Not two whole frames: up to 8 of them more thinly.
  let (picked, stride) = sampled(20, 1000, most=1500)
  assert_eq((picked.filter(p => p).length(), stride), (8, 6))
  assert_true(picked[0] && picked[19])
  assert_eq(sampled(0, 100), ([], 1))
}

///|
test "an APNG keeps every pixel, how opaque it is, and its delays" {
  let first = [240, 20, 30, 255, 0, 0, 0, 0]
  let second = [0, 0, 0, 0, 30, 60, 220, 128]
  let frame = (pixels : Array[Int32]) => {
    Bytes::makei(4 * 3 * 4, i => pixels.get(i).unwrap_or(0).to_byte())
  }
  let given = [frame(first), frame(second)]
  let film = Film::new(Apng, 4, 3, [4, 7]).unwrap()
  assert_eq(film.counted(), [])
  assert_true(film.push(given[0]))
  assert_true(film.finish() is None)
  assert_true(!film.push(b"\x00"))
  assert_true(film.push(given[1]) && !film.push(given[1]))
  let file = film.finish().unwrap()
  let long = at => {
    (file[at].to_int() << 24) |
    (file[at + 1].to_int() << 16) |
    (file[at + 2].to_int() << 8) |
    file[at + 3].to_int()
  }
  let kinds = []
  let mut frames = 0
  for at = 8; at < file.length(); {
    let n = long(at)
    let kind = file[at + 4:at + 8].to_owned()
    kinds.push(@utf8.decode_lossy(kind))
    assert_eq(
      long(at + 8 + n),
      @zip.crc32(file[at + 4:at + 8 + n]).reinterpret_as_int(),
    )
    match kind {
      b"acTL" => assert_eq((long(at + 8), long(at + 12)), (2, 0))
      b"fcTL" => {
        assert_eq(file[at + 29].to_int(), [4, 7][frames])
        assert_eq(file[at + 31].to_int(), 100)
      }
      b"IDAT" | b"fdAT" => {
        let from = at + 8 + (if kind == b"fdAT" { 4 } else { 0 })
        let rows = @zip.inflate(file[from + 2:at + 8 + n - 4], 1000)
        assert_eq(long(at + 8 + n - 4), adler32(rows))
        assert_eq(unfiltered(rows, 16), given[frames])
        frames += 1
      }
      _ => ()
    }
    continue at + 12 + n
  }
  assert_eq(kinds, ["IHDR", "acTL", "fcTL", "IDAT", "fcTL", "fdAT", "IEND"])
}

///|
fn unfiltered(rows : Bytes, width : Int32) -> Bytes {
  let count = rows.length() / (width + 1)
  let out = FixedArray::make(count * width, b'\x00')
  for y in 0..<count {
    for x in 0..<width {
      let to = y * width + x
      let left = if x >= 4 { out[to - 4].to_int() } else { 0 }
      let up = if y > 0 { out[to - width].to_int() } else { 0 }
      let corner = if x >= 4 && y > 0 {
        out[to - width - 4].to_int()
      } else {
        0
      }
      let row = y * (width + 1)
      let guess = expected(rows[row].to_int(), left, up, corner)
      out[to] = ((rows[row + 1 + x].to_int() + guess) & 255).to_byte()
    }
  }
  Bytes::from_array(out)
}

///|
test "every filter of a PNG row comes back" {
  let shades = drawn(64, 40, (x, y) => (x * 3, y * 5, (x + y) & 255))
  for frame in [shades, noise(3)] {
    let width = if frame == shades { 64 * 4 } else { 90 * 4 }
    assert_eq(unfiltered(filtered(frame, width), width), frame)
  }
}

///|
test "a film counts, then writes, as all at once" {
  let frames = [noise(1), noise(2)]
  let film = Film::new(Gif, 90, 70, [4, 5]).unwrap()
  assert_eq(film.counted(), [0, 1])
  for frame in frames {
    assert_true(film.count(frame))
  }
  for frame in frames {
    assert_true(film.push(frame))
  }
  assert_true(!film.count(frames[0]))
  assert_eq(film.finish(), gif(90, 70, frames, [4, 5]))
  assert_true(Film::new(Gif, 70_000, 1, [4]) is None)
  assert_true(Film::new(Gif, 4, 4, []) is None)
}

///|
test "the 17th run a code goes on to is kept only the second time" {
  let pixels = []
  for b in 1..<=17 {
    pixels.push(b'\x00')
    pixels.push(b.to_byte())
  }
  for _ in 0..<2 {
    pixels.push(b'\x00')
    pixels.push(b'\x11')
  }
  let packed = Codes::new().packed(
    FixedArray::from_array(pixels),
    pixels.length(),
    0,
    0,
    pixels.length() - 1,
    0,
  )
  assert_eq(unpacked(packed), pixels)
  // 39 codes of 9 bits; with that run kept there would be 38.
  assert_eq(packed.length(), 44)
}
