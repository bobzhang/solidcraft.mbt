// The pictures and the numbers wanted are those of crates/engine/src/cmd/compare_picture_tests.rs.

///|
/// A picture painted by `paint`, in red, green, blue and opacity.
fn painted(
  w : Int32,
  h : Int32,
  paint : (Int32, Int32) -> (Int32, Int32, Int32, Int32),
) -> (Bytes, Int32, Int32) {
  let bytes = Bytes::makei(w * h * 4, i => {
    let c = paint(i / 4 % w, i / 4 / w)
    (match i % 4 {
      0 => c.0
      1 => c.1
      2 => c.2
      _ => c.3
    }).to_byte()
  })
  (bytes, w, h)
}

///|
fn grey(v : Int32) -> (Int32, Int32, Int32, Int32) {
  (v, v, v, 255)
}

///|
/// A white rectangle before grey, from x0, y0 up to x1, y1.
fn rectangle(
  w : Int32,
  h : Int32,
  at : (Int32, Int32, Int32, Int32),
  behind~ : Int32 = 200,
) -> (Bytes, Int32, Int32) {
  painted(w, h, (x, y) => {
    if x >= at.0 && y >= at.1 && x < at.2 && y < at.3 {
      grey(255)
    } else {
      grey(behind)
    }
  })
}

///|
/// A block 20 wide, 10 deep and 30 high, or as given, from the front.
fn front(
  wide~ : Double = 20.0,
  high~ : Double = 30.0,
) -> @inspect.Silhouette raise {
  @inspect.silhouette(
    blocks([(0.0, wide, high)]),
    @inspect.Eye::named("front").unwrap(),
  )
}

///|
fn matched(
  shape : @inspect.Silhouette,
  picture : (Bytes, Int32, Int32),
  crop? : @inspect.Crop,
  whole? : Bool,
  fit? : @inspect.PictureFit,
) -> @inspect.PictureMatch raise {
  @inspect.compare_picture(
    shape,
    picture.0,
    picture.1,
    picture.2,
    crop?,
    whole?,
    fit?,
  )
}

///|
fn refused(
  picture : (Bytes, Int32, Int32),
  crop? : @inspect.Crop,
  whole? : Bool,
) -> String raise {
  try matched(front(), picture, crop?, whole?) catch {
    @inspect.Refused(said) => said
    e => raise e
  } noraise {
    _ => fail("not refused")
  }
}

///|
fn all_near(side : Array[Double?], want : Double, by : Double) -> Unit raise {
  assert_eq(side.length(), 9)
  for e in side {
    guard e is Some(e) else { fail("nothing at a place") }
    close(e, want, by~)
  }
}

///|
test "a matching picture has a high overlap and flat edges" {
  let m = matched(front(), rectangle(200, 280, (20, 20, 180, 260)))
  assert_true(m.overlap > 0.95)
  for side in [m.top, m.bottom, m.left, m.right] {
    all_near(side, 0.0, 0.6)
  }
  assert_eq(m.size(), (160, 240))
  let (w, h, bytes) = m.overlay()
  assert_eq((w, h, bytes.length()), (176, 256, 176 * 256 * 4))
  // The margin, then the bodies.
  assert_eq(bytes[0:4].to_owned(), b"\xfa\xfa\xfa\xff")
  let middle = (128 * w + 88) * 4
  assert_eq(bytes[middle:middle + 4].to_owned(), b"\xeb\x3c\x3c\xff")
}

///|
test "a step in the lower edge is given in mm" {
  let picture = painted(200, 280, (x, y) => {
    let bottom = if x >= 100 { 225 } else { 260 }
    if x >= 20 && x < 180 && y >= 20 && y < bottom {
      grey(255)
    } else {
      grey(200)
    }
  })
  let m = matched(front(), picture)
  // 35 pixels at 8 a millimetre.
  for i, e in m.bottom {
    close(e.unwrap(), if i < 4 { 0.0 } else { 4.375 }, by=0.6)
  }
  assert_true(
    m.overlap <
    matched(front(), rectangle(200, 280, (20, 20, 180, 260))).overlap,
  )
}

///|
test "a bracket with a short upright" {
  // An arm of 40 by 6 with an upright of 6 by 30 hanging from it.
  let s = steps()
  s.block("Arm", [40.0, 20.0, 6.0], [0.0, 0.0, 24.0])
  s.block("Upright", [6.0, 20.0, 30.0], [0.0, 0.0, 0.0])
  let meshes = s
    .model()
    .bodies()
    .map(b => {
      guard b.brep is Some(brep) else { fail("no shape") }
      @tess.tessellate(brep, Display(Normal))
    })
  let shape = @inspect.silhouette(
    meshes,
    @inspect.Eye::named("front").unwrap(),
    rows=480,
  )
  let picture = painted(840, 840, (x, y) => {
    let within = (a, lo, hi) => a >= lo && a < hi
    let part = (within(x, 20, 820) && within(y, 20, 140)) ||
      (within(x, 20, 140) && within(y, 20, 820))
    grey(if part { 255 } else { 200 })
  })
  let m = matched(shape, picture)
  close(m.overlap, 0.865, by=0.01)
  close(m.bottom[0].unwrap(), -10.0, by=0.2)
  for i in 1..<9 {
    close(m.bottom[i].unwrap(), 0.0, by=0.1)
  }
  all_near(m.top, 0.0, 0.1)
  // Below the bodies there is nothing to compare.
  for side in [m.left, m.right] {
    assert_true(side[8] is None)
    for e in side {
      if e is Some(e) {
        close(e, 0.0, by=0.1)
      }
    }
  }
}

///|
test "a shaded background, a light one, and a part at the border" {
  let shaded = painted(200, 300, (x, y) => {
    if x >= 20 && x < 180 && y >= 20 && y < 280 {
      grey(255)
    } else {
      (200 + y / 30, 200, 200, 255)
    }
  })
  assert_true(matched(front(), shaded).overlap > 0.9)
  let light = rectangle(200, 280, (20, 20, 180, 260), behind=245)
  assert_true(matched(front(), light).overlap > 0.95)
  let touching = rectangle(200, 280, (0, 20, 160, 260))
  assert_true(matched(front(), touching).overlap > 0.95)
  // The outline smeared over some pixels, as in a JPEG file: no step is over 3.
  let smeared = painted(200, 300, (x, y) => {
    let d = (x - 20).min(179 - x).min(y - 20).min(279 - y)
    grey((245 + (d + 2) * 3).clamp(min=245, max=255))
  })
  assert_true(matched(front(), smeared).overlap > 0.9)
}

///|
test "the opacity says what the part is only where the border is seen through" {
  let square = (x : Int32, y : Int32) => x >= 10 && x < 50 && y >= 10 && y < 50
  let shape = front(wide=4.0, high=4.0)
  let speck = painted(60, 60, (x, y) => {
    let v = if square(x, y) { 255 } else { 128 }
    (v, v, v, if x == 5 && y == 55 { 254 } else { 255 })
  })
  let faint = painted(60, 60, (x, y) => {
    if square(x, y) {
      (255, 255, 255, 100)
    } else {
      (0, 0, 0, 0)
    }
  })
  for picture in [speck, faint] {
    let m = matched(shape, picture)
    close(m.mm_per_px.0, 0.1, by=0.01)
    assert_true(m.overlap > 0.9)
  }
}

///|
test "a crop takes one part of a board" {
  let board = painted(400, 300, (x, y) => {
    let one = x >= 20 && x < 180 && y >= 20 && y < 260
    let other = x >= 210 &&
      x < 390 &&
      y >= 5 &&
      y < 295 &&
      !(x >= 300 && y >= 100 && y < 200)
    grey(if one || other { 255 } else { 200 })
  })
  let half = matched(front(), board, crop=Fraction(0.0, 0.0, 0.5, 1.0))
  assert_eq(half.size().0, 160)
  assert_true(half.overlap > 0.95)
  assert_true(matched(front(), board).overlap < half.overlap)
  let one = rectangle(200, 280, (20, 20, 180, 260))
  let m = matched(front(), one, crop=Pixels(10.0, 10.0, 180.0, 260.0))
  assert_true(m.overlap > 0.95)
  // A crop that is all part.
  let tight = painted(100, 100, (x, _) => grey(if x < 85 { 255 } else { 200 }))
  let shape = front(wide=17.0, high=20.0)
  assert_true(matched(shape, tight).overlap < 0.5)
  let m = matched(shape, tight, crop=Pixels(0.0, 0.0, 85.0, 100.0), whole=true)
  assert_true(m.overlap > 0.95)
  close(m.mm_per_px.0, 0.2, by=0.01)
}

///|
test "the scale is the same both ways" {
  let square = rectangle(220, 220, (10, 10, 210, 210))
  let m = matched(front(), square)
  close(m.overlap, 2.0 / 3.0, by=0.02)
  close(m.aspect_mismatch, 1.5, by=0.01)
  // What hangs over at the top and at the bottom is 10 mm together.
  for i in 0..<9 {
    let (a, b) = (m.top[i].unwrap(), m.bottom[i].unwrap())
    assert_true(a >= 0.0 && b >= 0.0)
    close(a + b, 10.0, by=0.6)
  }
  let m = matched(front(), square, fit=Height)
  close(m.overlap, 2.0 / 3.0, by=0.02)
  // A sliver fitted by its width takes no more than the grid.
  let sliver = front(wide=2.0, high=1000.0)
  let m = matched(sliver, rectangle(1030, 1010, (3, 5, 1027, 1005)))
  assert_true(m.overlap < 0.1)
}

///|
test "holes are not compared" {
  let picture = painted(220, 220, (x, y) => {
    let within = (v, lo, hi) => v >= lo && v < hi
    let plate = within(x, 10, 210) && within(y, 10, 210)
    let hole = within(x, 60, 160) && within(y, 60, 160)
    grey(if plate && !hole { 255 } else { 200 })
  })
  let m = matched(front(wide=200.0, high=200.0), picture)
  assert_true(m.overlap > 0.98)
}

///|
test "pictures without a part are refused" {
  assert_true(
    refused(painted(64, 64, (_, _) => grey(200))).contains("too close"),
  )
  assert_true(
    refused(painted(64, 64, (_, _) => (0, 0, 0, 0))).contains("transparent"),
  )
  let good = rectangle(200, 280, (20, 20, 180, 260))
  let crops : Array[@inspect.Crop] = [
    Pixels(0.0, 0.0, 1.0, 1.0),
    Pixels(200.0, 0.0, 10.0, 10.0),
    Pixels(-1.0, 0.0, 10.0, 10.0),
    Pixels(0.0 / 0.0, 0.0, 10.0, 10.0),
    Fraction(0.0, 0.0, 1.5, 1.0),
    Fraction(0.0, 0.0, 0.0 / 0.0, 1.0),
  ]
  for crop in crops {
    ignore(refused(good, crop~))
  }
  ignore(refused(good, crop=Pixels(0.0, 0.0, 1.0, 1.0), whole=true))
  ignore(refused((good.0, 200, 281)))
  ignore(refused((b"", 0, 0)))
  ignore(refused((b"", 1 << 20, 1 << 20)))
  // Far too large a crop is what there is.
  assert_true(
    matched(front(), good, crop=Pixels(0.0, 0.0, 1.0e300, 1.0e300)).overlap >
    0.95,
  )
}
