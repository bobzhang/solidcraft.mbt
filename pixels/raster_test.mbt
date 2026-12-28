// Shaded pictures, with what crates/render's tests of its picture tasks hold.

///|
fn square(
  z : Double,
  side : Double,
  color : (Int32, Int32, Int32),
  opacity : Double,
) -> @pixels.Solid {
  let p = (x : Double, y : Double) => @values.vec3(x, y, z)
  let up = @values.vec3(0.0, 0.0, 1.0)
  {
    positions: [p(0.0, 0.0), p(side, 0.0), p(side, side), p(0.0, side)],
    normals: Array::make(6, up),
    triangles: [(0, 1, 2), (0, 2, 3)],
    faces: [0, 0],
    look: { color, opacity, },
    face_looks: Map([]),
  }
}

///|
let from_above : @pixels.Eye = {
  origin: @values.vec3(0.0, 0.0, 0.0),
  x: @values.vec3(1.0, 0.0, 0.0),
  y: @values.vec3(0.0, 1.0, 0.0),
  scale: 1.0,
  shift: @values.vec2(0.0, 0.0),
}

///|
let ten : @pixels.Grid = {
  x0: 0.0,
  y0: 0.0,
  pitch: 1.0,
  width: 10,
  height: 10,
}

///|
fn dot(
  rows : Bytes,
  wide : Int32,
  x : Int32,
  y : Int32,
) -> (Int32, Int32, Int32, Int32) {
  let at = (y * wide + x) * 4
  let of = (i : Int32) => rows[at + i].to_int()
  (of(0), of(1), of(2), of(3))
}

///|
test "a square covers its own pixels, unlit in its own colour" {
  let rows = @pixels.shaded(
    [square(0.0, 4.0, (200, 100, 50), 1.0)],
    [Unlit],
    from_above,
    ten,
    all_of_it,
  )
  assert_eq(rows.length(), 400)
  for y in 0..<10 {
    for x in 0..<10 {
      let inside = x < 4 && y >= 6
      assert_eq(
        dot(rows, 10, x, y),
        if inside {
          (200, 100, 50, 255)
        } else {
          (0, 0, 0, 0)
        },
      )
    }
  }
}

///|
test "a part of a picture has the pixels of the whole" {
  let solids = [
    square(0.0, 7.3, (200, 100, 50), 1.0),
    square(2.0, 5.1, (20, 100, 250), 0.4),
  ]
  let roles : Array[@pixels.Role] = [Painted, Painted]
  let eye = { ..from_above, shift: @values.vec2(0.7, 0.2), }
  let whole = @pixels.shaded(solids, roles, eye, ten, all_of_it)
  let window : @pixels.Window = { x0: 3, y0: 2, x1: 9, y1: 8, }
  let part = @pixels.shaded(solids, roles, eye, ten, window)
  for y in 0..<6 {
    for x in 0..<6 {
      assert_eq(dot(part, 6, x, y), dot(whole, 10, x + 3, y + 2))
    }
  }
}

///|
test "what only hides takes away what is behind it and not what is in front" {
  let far = square(0.0, 8.0, (200, 100, 50), 1.0)
  let near = square(1.0, 4.0, (0, 0, 0), 1.0)
  let hidden = @pixels.shaded(
    [far, near],
    [Unlit, DepthOnly],
    from_above,
    ten,
    all_of_it,
  )
  assert_eq(dot(hidden, 10, 1, 8), (0, 0, 0, 0))
  assert_eq(dot(hidden, 10, 6, 8), (200, 100, 50, 255))
  let shown = @pixels.shaded(
    [far, near],
    [DepthOnly, Unlit],
    from_above,
    ten,
    all_of_it,
  )
  assert_eq(dot(shown, 10, 1, 8), (0, 0, 0, 255))
  assert_eq(dot(shown, 10, 6, 8), (0, 0, 0, 0))
}

///|
test "glass lets through what is behind it, whichever comes first" {
  let far = square(0.0, 8.0, (255, 0, 0), 1.0)
  let glass = square(1.0, 8.0, (0, 0, 255), 0.5)
  let a = @pixels.shaded(
    [far, glass],
    [Unlit, Unlit],
    from_above,
    ten,
    all_of_it,
  )
  let b = @pixels.shaded(
    [glass, far],
    [Unlit, Unlit],
    from_above,
    ten,
    all_of_it,
  )
  // Half of each in linear light.
  assert_eq(dot(a, 10, 2, 5), (188, 0, 188, 255))
  assert_eq(a, b)
  let alone = @pixels.shaded([glass], [Unlit], from_above, ten, all_of_it)
  assert_eq(dot(alone, 10, 2, 5), (0, 0, 255, 128))
}

///|
test "a surface square on to the eye is lighter than one turned away" {
  let flat = square(0.0, 8.0, (128, 128, 128), 1.0)
  let steep = @values.vec3(0.9, 0.0, 0.1)
  let turned = { ..flat, normals: Array::make(6, steep), }
  let of = (solid : @pixels.Solid) => {
    dot(
      @pixels.shaded([solid], [Painted], from_above, ten, all_of_it),
      10,
      2,
      5,
    ).0
  }
  assert_true(of(flat) > 128)
  assert_true(of(turned) < of(flat))
}

///|
test "a picture asked for with no sense says so" {
  let solid = square(0.0, 8.0, (1, 2, 3), 1.0)
  for scale in [0.0, @double.not_a_number, 1.0e308] {
    let r : Result[Bytes, Error] = Ok(
      @pixels.shaded([solid], [Unlit], { ..from_above, scale, }, ten, all_of_it),
    ) catch {
      e => Err(e)
    }
    assert_true(r is Err(_))
  }
}

///|
let all_of_it : @pixels.Window = { x0: 0, y0: 0, x1: 10, y1: 10, }
