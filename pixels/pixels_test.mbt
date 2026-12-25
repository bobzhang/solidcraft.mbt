// Pictures' files against the pixels SolidCraft 0.70.0 draws of them.

///|
/// Its pixels over two rectangles at 300 dpi, as check sums: one pixel a dot, and stretched.
fn drawn(file : Bytes) -> Array[UInt32] raise {
  let image = @pixels.Image::decode(file)
  let p = 25.4 / 300.0
  let (w, h) = (image.width.to_double(), image.height.to_double())
  [(20.0, 20.0, 1.0, 1.0), (40.0, 20.0, 0.37, 0.52), (60.013, 20.27, 3.3, 2.1)].map(at => {
      let (x, y, sx, sy) = at
      let rect : @geom.Aabb2 = {
        min: @values.vec2(x, y),
        max: @values.vec2(x + w * p * sx, y + h * p * sy),
      }
      let size = rect.max - rect.min
      let grid = @pixels.Grid::new(x, y, size.x, size.y, 300.0)
      let rows = image.rows(rect, grid, {
        x0: 0,
        y0: 0,
        x1: grid.width,
        y1: grid.height,
      })
      // What is written holds the same pixels.
      let png = @pixels.to_png(grid.width, grid.height, rows, grid.pitch)
      let again = @pixels.Image::decode(png)
      assert_eq(Bytes::from_array(again.rgba[:]), rows)
      @zip.crc32(rows)
    },
  )
}

///|
let palette : String =
  #|iVBORw0KGgoAAAANSUhEUgAAAD0AAAAvAQMAAABqslA6AAAABlBMVEUAAFo1ZWEBSL9eAAAAFElEQVR4nGMIhY
  #|AAxlUMYPCPaTUErGBu0EjQbeIAAAApSURBVIYAltUQqd8MqyBgBWMoVIQJqj2CmeEaGFxigUr9Yxg1mXomAwC9
  #|6ImBHaxsogAAAABJRU5ErkJggg==

///|
let interlaced : String =
  #|iVBORw0KGgoAAAANSUhEUgAAAD0AAAAvAgMAAAFaFRp8AAAADFBMVEX/AAAA/wAAAP8JCQlccX6GAAAALklEQV
  #|R4nGNgYGBkYGBiYGBmYGBhgAJMEbAYWBQsjiKDVxa/BCaPCcZghjHQbCJbMUJkmJRvtQAAAF1JREFUFYT+xhQG
  #|AQnMq0LBwJslDKZoFQQsQNgFE2FeDQEbWGDmDKzJDNKogIHREtW/x5keoQIGZh1+FPCE5RF6IFmiAgZGaVT5p0
  #|xyqICB+f9HFPCZRQ5Ny7B2KQClHZvA+LWVqwAAAABJRU5ErkJggg==

///|
let one_grey_clear : String =
  #|iVBORw0KGgoAAAANSUhEUgAAAD0AAAAvCAAAAAB1F52lAAAAAnRSTlMAgJsrThgAAADcSURBVHicvZa9maMwEI
  #|YH40DhlEAJhBcSXugSXIJLoARKcAlbwpbgEiiBkPA0f9JIAnajk22WR3xG2tevxMDj+ZqX5f3+kvZ+L8v8ej4e
  #|0zgMCNZwGMbp0WS7JyBi/Fhu2+JbDkAv+TK9JFdkb3q1OuZRm+az/YgQQoBAHWEH2GHf97BTo3P5Bl2PqVBn7x
  #|eDbO2QdYsgZgbxTY2xzYRtGsch/YeIwxipNdnuKRxQbs6khBufCDYEEGJ19lbPC91J0YsHvf0oLLQvEDRjlrAJ
  #|NOYWiuwpNWVGf/CcG+mTQBiHxVK6AAABuUlEQVS2JBtzi8esWpElahmEYUvCMbYEDers7WzmNlXEZsa5o59EH+
  #|sJe5YN9rBbnpmpaiFl73wnc3uDWrF2VJ8F1odBfD4fwaayKTZUaKaaz3Yv5eFdS+DcCj1zrf0dL9Zn2fo/zAFJ
  #|KOD1CcKNwYFgo8EEWZW910NFaInbAcAyC6IPc/gwCyebYRt4fZpqLhupGQpQFMXGZq451WrX8HxyzYXiKlHjrU
  #|oFEmzCjLyL3CifNCuz92r5VZvZ5vxqlmq8yvoIiNWwJdkiNm6jU81nu9lcU3ezawdPgzp7sUJ/wbKfZFuTzSoI
  #|NL+xcUvbWpW9eBpkiOfeiz7EgRqhUNkcNoHGqn0V2Ujt2DVdoFuG5peoZk+pud/2fEeO1GSryq6JbCAPUXoHwW
  #|aqedfau+LR7uZ3tJIa67OuiiLLRmtUm6xPza4p2y2HlQccu9ZWHnlO+FPR0WT7v8GqiQBQVB6hcC1taz57L+97
  #|8SRIIZ9VfdaVFWFs/EAw2QRaoVrOdouyaCoPhte4VmZvNSdfWhwALLORWlVNqGv/o/JY3g6EYUuyMbd4tAK3yh
  #|K1s8qDCzbYpHQ5rDz+Afi1Zgp+6bn0AAAAAElFTkSuQmCC

///|
let grey_of_four_bits : String =
  #|iVBORw0KGgoAAAANSUhEUgAAAD0AAAAvBAAAAACw53CkAAAA5UlEQVR4nIWUMVLjMBSGpTiFReXnLqXFDXDK7Z
  #|KUdIEbQG7A5AYkNwBXtISGOk5BHzPDAWJnh90tsUwoomq9T7IU27Czq8lM5G8sze///e+R8+ntIo7j5f3N1dmA
  #|ewSXfzyy9I5e+oGvaC6ybb4VghAKwANDf3Xw2f70YbsqRJw+A+aCK+W+2ItCSsSMgW/oR7d5hnii+mugySx6WC
  #|VJvLi5vhicgLrZD0eW3tFJ4AN4RAgUmIltWRCggc8NVfqq6zytqdrSeuv0UQre6kolby9RIMMFUNG2Pi/Hc7Qt
  #|cDJfxEmSrJf31xfjrOefggAAAcxJREFUkwDQHt4/s/SRTnigbiqF8i8ThaCeDxwM1fpapoFX75V/QwZHLj7tpS
  #|C1fz3lH253XS0IyoJ+uqiihEznaFS6SeL72dV4wAHAPx6eW/pIpyim8k/J2+r61v797NTf2iqvXc43YD3qEqyv
  #|RP8KVxKAI+Wfpruu+Q5TWlNgcqBkGj0kaZpu1gsVQDQQeIjxM/SJTjkE2j8lr/IPMHyGoj6rqymvDiPqA8ZwI7
  #|W8vXQZQXnM0F3Xq7TQ2jdTYENn0eo5zdI0WWIAhyHn/Liv4lfRJzpH/zx0Wvt36A9u6I92fb9KdUY9jJtL0T+s
  #|gSx0fUEVWNNduz/waPGpDvPFKs3yPN1gAC/HgxPOw+H5BMur6QudN/zb5kJgf4CvBGra1ueRL/l2RihG+4f9IQ
  #|X2B3WZElhRpc9+VG4jSJvDYI6FzPP8bbPGAJ4NQlwjFb8kU/SF3tbzRWRf5strh5qm+Fu+8Q3nVHUCI9V8IZV/
  #|PS1P0ffu4e1PPloaxc+ZKMs8XS9vrrDAYdgfXU4tfaERSqFmvuAALI1/hr52Dkmmrcpa6pzCv+bL+3/nS7RK87
  #|Isf79tVADHw7A/xOli6XcaNefLNi9KShrz5fUPzwuUgzhSyMsAAAAASUVORK5CYII=

///|
let baseline_jpeg : String =
  #|/9j/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAA6ABAAMAAA
  #|ABAAEAAKACAAQAAAABAAAAPaADAAQAAAABAAAALwAAAAD/7QA4UGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAA4
  #|QklNBCUAAAAAABDUHYzZjwCyBOmACZjs+EJ+/8AAEQgALwA9AwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAA
  #|AAAAABAgMEBQYHCAkKC//EALUQAAIBAwMCBAMFBQQEAAABfQECAwAEEQUSITFBBhNRYQcicRQygZGhCCNCscEV
  #|UtHwJDNicoIJChYXGBkaJSYnKCkqNDU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6g4SFho
  #|eIiYqSk5SVlpeYmZqio6Slpqeoqaqys7S1tre4ubrCw8TFxsfIycrS09TV1tfY2drh4uPk5ebn6Onq8fLz9PX2
  #|9/j5+v/EAB8BAAMBAQEBAQEBAQEAAAAAAAABAgMEBQYHCAkKC//EALURAAIBAgQEAwQHBQQEAAECdwABAgMRBA
  #|UhMQYSQVEHYXETIjKBCBRCkaGxwQkjM1LwFWJy0QoWJDThJfEXGBkaJicoKSo1Njc4OTpDREVGR0hJSlNUVVZX
  #|WFlaY2RlZmdoaWpzdHV2d3h5eoKDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJyt
  #|LT1NXW19jZ2uLj5OXm5+jp6vLz9PX29/j5+v/bAEMAGxsbGxsbLxsbL0IvLy9CWUJCQkJZcFlZWVlZcIhwcHBw
  #|cHCIiIiIiIiIiKOjo6Ojo76+vr6+1dXV1dXV1dXV1f/bAEMBISMjNjI2XTIyXd+XfJff39/f39/f39/f39/f39
  #|/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f3//dAAQABP/aAAwDAQACEQMRAD8AzkWru2nItN21
  #|q5fV/O56dOV0UHWmMtabrWYy1pCX1fzucWIlcqha0Y1poWljWqlL6v53MqErseq1YK1Oq1XK1hzfV/O56nNdH/
  #|/Qai1d205Fpu2pcvq/nc6qcrooOtMZa03WsxlrSEvq/nc4sRK5VC1oxrTQtOjWqlL6v53MqErscq1YK1Oq1AVr
  #|Dm+r+dz1Oa6P/9G6i1d205Fpu2uVy+r+dx05XRRdajZa03WsxlrWEvq/nc4sRK5VC1oxrSBaWNacpfV/O5lQld
  #|jlWrBWrCrVcrWPN9X87nqc10f/2Q==

///|
let progressive_jpeg : String =
  #|/9j/4AAQSkZJRgABAQAASABIAAD/4QBMRXhpZgAATU0AKgAAAAgAAYdpAAQAAAABAAAAGgAAAAAAA6ABAAMAAA
  #|ABAAEAAKACAAQAAAABAAAAPaADAAQAAAABAAAALwAAAAD/7QA4UGhvdG9zaG9wIDMuMAA4QklNBAQAAAAAAAA4
  #|QklNBCUAAAAAABDUHYzZjwCyBOmACZjs+EJ+/8IAEQgALwA9AwEiAAIRAQMRAf/EAB8AAAEFAQEBAQEBAAAAAA
  #|AAAAMCBAEFAAYHCAkKC//EAMMQAAEDAwIEAwQGBAcGBAgGcwECAAMRBBIhBTETIhAGQVEyFGFxIweBIJFCFaFS
  #|M7EkYjAWwXLRQ5I0ggjhU0AlYxc18JNzolBEsoPxJlQ2ZJR0wmDShKMYcOInRTdls1V1pJXDhfLTRnaA40dWZr
  #|QJChkaKCkqODk6SElKV1hZWmdoaWp3eHl6hoeIiYqQlpeYmZqgpaanqKmqsLW2t7i5usDExcbHyMnK0NTV1tfY
  #|2drg5OXm5+jp6vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAQIAAwQFBgcICQoL/8QAwxEAAgIBAwMDAg
  #|MFAgUCBASHAQACEQMQEiEEIDFBEwUwIjJRFEAGMyNhQhVxUjSBUCSRoUOxFgdiNVPw0SVgwUThcvEXgmM2cCZF
  #|VJInotIICQoYGRooKSo3ODk6RkdISUpVVldYWVpkZWZnaGlqc3R1dnd4eXqAg4SFhoeIiYqQk5SVlpeYmZqgo6
  #|SlpqeoqaqwsrO0tba3uLm6wMLDxMXGx8jJytDT1NXW19jZ2uDi4+Tl5ufo6ery8/T19vf4+fr/2wBDABsbGxsb
  #|Gy8bGy9CLy8vQllCQkJCWXBZWVlZWXCIcHBwcHBwiIiIiIiIiIijo6Ojo6O+vr6+vtXV1dXV1dXV1dX/2wBDAS
  #|EjIzYyNl0yMl3fl3yX39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39/f39//
  #|2gAMAwEAAhEDEQAAAWx5hulvDls2InESUkhBp1KNMJkBLpq2AnMSVki0Z9UnmExAly2bETjYpJCDTq//2gAIAQ
  #|EAAQUC+6P5gfzA/mB/MD+YHf8A/9oACAEDEQE/AYlyFgW2JchYFtiXIWBbf//aAAgBAhEBPwG/bQfbSfbb9tv2
  #|0H20n22/bb9tB9tJ9tv23//aAAgBAQAGPwL/AH4f/8QAMxABAAMAAgICAgIDAQEAAAILAREAITFBUWFxgZGhsc
  #|Hw0RDh8SAwQFBgcICQoLDA0OD/2gAIAQEAAT8hCxUqWKKFihYqVLFFCxQsVKliihYoWKlSxRQsULFSpYooWKFi
  #|pUsUULF//9oADAMBAAIRAxEAABCOpvFxWAqEpX3/xAAzEQEBAQADAAECBQUBAQABAQkBABEhMRBBUWEgcfCRga
  #|Gx0cHh8TBAUGBwgJCgsMDQ4P/aAAgBAxEBPxDQtLZuRaFpbNyLQtLZuRf/2gAIAQIRAT8QfzNvzm35jb+TZ/M2
  #|/ObfmNv5Nn8zb85t+Y2/k2//2gAIAQEAAT8Q/wDwSD/oH/8ACkH/AED/APhSD/oH/wDCkH/QP/4Ug/6B/wDwpB
  #|/0DX//2Q==

///|
fn bytes(text : String) -> Bytes raise {
  @base64.decode(text.replace_all(old="\n", new=""))
}

///|
test "palette" {
  assert_eq(drawn(bytes(palette)), [2079269695U, 147020335U, 2805573003U])
}

///|
test "interlaced" {
  assert_eq(drawn(bytes(interlaced)), [738339146U, 1442512792U, 2900575719U])
}

///|
test "one grey clear" {
  assert_eq(drawn(bytes(one_grey_clear)), [908515612U, 1981992439U, 434968584U])
}

///|
test "grey of four bits" {
  assert_eq(drawn(bytes(grey_of_four_bits)), [
    1205887073U, 1106376602U, 2941922261U,
  ])
}

///|
test "baseline JPEG" {
  assert_eq(drawn(bytes(baseline_jpeg)), [3940892416U, 3973156989U, 3745879044U])
}

///|
test "progressive JPEG" {
  assert_eq(drawn(bytes(progressive_jpeg)), [
    3940892416U, 3973156989U, 3745879044U,
  ])
}

///|
test "a damaged file raises and never stops the program" {
  for text in [palette, interlaced, baseline_jpeg, progressive_jpeg] {
    let whole = bytes(text)
    let end = whole[whole.length() - (if whole[0] == 0xFF { 2 } else { 12 }):]
    for n in 0..<whole.length() {
      // Cut short, with a proper end.
      let cut = Buffer()
      cut.write_bytesview(whole[:n])
      cut.write_bytesview(end)
      ignore(@pixels.Image::decode(cut.to_bytes())) catch {
        _ => ()
      }
      let other = Bytes::makei(whole.length(), i => {
        if i == n {
          whole[i] ^ 0x5a
        } else {
          whole[i]
        }
      })
      // A header that says a huge size is left to its limit.
      if @pixels.header(other) is Some(h) &&
        h.width.to_int64() * h.height.to_int64() > 100000L {
        continue
      }
      ignore(@pixels.Image::decode(other)) catch {
        _ => ()
      }
    }
  }
}

///|
test "turned as its orientation says" {
  let rows = (o : Int32) => {
    // Two columns and one row: red, then blue.
    let png = @pixels.to_png(2, 1, b"\xff\x00\x00\xff\x00\x00\xff\xff", 1.0)
    let exif = Bytes::from_array(
      [
        ..b"eXIfMM\x00\x2a\x00\x00\x00\x08\x00\x01\x01\x12\x00\x03\x00\x00\x00\x01\x00",
        o.to_byte(),
        ..b"\x00\x00\x00\x00\x00\x00",
      ],
    )
    let out = Buffer()
    out.write_bytesview(png[:33])
    out.write_uint_be((exif.length() - 4).reinterpret_as_uint())
    out.write_bytesview(exif)
    out.write_uint_be(@zip.crc32(exif))
    out.write_bytesview(png[33:])
    let image = @pixels.Image::decode(out.to_bytes())
    let first = if image.rgba[0] == 0xFF { "red" } else { "blue" }
    "\{image.width}x\{image.height} \{first}"
  }
  assert_eq(Array::makei(8, i => rows(i + 1)), [
    "2x1 red", "2x1 blue", "2x1 blue", "2x1 red", "1x2 red", "1x2 red", "1x2 blue",
    "1x2 blue",
  ])
}

///|
test "what isn't read is said" {
  let said = (b : Bytes) => {
    try @pixels.Image::decode(b) catch {
      e => e.to_string()
    } noraise {
      _ => "read"
    }
  }
  assert_eq(said(b"GIF89a"), "not a whole PNG or JPEG file")
  // Four colours of print, and arithmetic code.
  assert_eq(
    said(
      b"\xff\xd8\xff\xc0\x00\x14\x08\x00\x08\x00\x08\x04\x01\x11\x00\x02\x11\x00\x03\x11\x00\x04\x11\x00\xff\xd9",
    ),
    "This port can't do that yet: a JPEG in the colours of print (CMYK)",
  )
  assert_eq(
    said(
      b"\xff\xd8\xff\xc9\x00\x0b\x08\x00\x08\x00\x08\x01\x01\x11\x00\xff\xd9",
    ),
    "This port can't do that yet: a JPEG that is packed without loss or in arithmetic code",
  )
}

///|
/// A PNG of `width` by `height` grey pixels of one bit, all black.
fn long_png(width : Int32, height : Int32) -> Bytes {
  let out = Buffer()
  let chunk = (kind : BytesView, data : BytesView) => {
    let body = Buffer()
    body.write_bytesview(kind)
    body.write_bytesview(data)
    let body = body.to_bytes()
    out.write_uint_be(data.length().reinterpret_as_uint())
    out.write_bytesview(body)
    out.write_uint_be(@zip.crc32(body))
  }
  out.write_bytesview(b"\x89PNG\r\n\x1a\n")
  let head = Buffer()
  head.write_uint_be(width.reinterpret_as_uint())
  head.write_uint_be(height.reinterpret_as_uint())
  head.write_bytesview(b"\x01\x00\x00\x00\x00")
  chunk(b"IHDR", head.to_bytes())
  let rows = Buffer()
  rows.write_bytesview(b"\x78\x9c")
  rows.write_bytesview(
    @zip.deflate(Bytes::make(((width + 7) / 8 + 1) * height, 0)),
  )
  rows.write_uint_be(0U)
  chunk(b"IDAT", rows.to_bytes())
  chunk(b"IEND", b"")
  out.to_bytes()
}

///|
test "a picture of few rows or columns takes no longer than another" {
  // Read again for each dot it covers, each would be read a thousand times.
  for size in [(1000000, 1), (1, 1000000)] {
    let image = @pixels.Image::decode(long_png(size.0, size.1))
    let rect : @geom.Aabb2 = {
      min: @values.vec2(0.0, 0.0),
      max: @values.vec2(85.0, 85.0),
    }
    let grid = @pixels.Grid::new(0.0, 0.0, 85.0, 85.0, 300.0)
    let rows = image.rows(rect, grid, {
      x0: 0,
      y0: 0,
      x1: grid.width,
      y1: grid.height,
    })
    assert_eq(rows[:4], b"\x00\x00\x00\xff")
  }
}

///|
test "a table of codes that don't fit is damage" {
  // Five codes of one bit.
  let file = b"\xff\xd8\xff\xc4\x00\x18\x00\x05\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x01\x02\x03\x04\xff\xc0\x00\x0b\x08\x00\x08\x00\x08\x01\x01\x11\x00\xff\xd9"
  let said = try @pixels.Image::decode(file) catch {
    e => e.to_string()
  } noraise {
    _ => "read"
  }
  assert_eq(said, "a damaged JPEG file")
}
