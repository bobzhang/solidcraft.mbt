// Not a port: bodies that touch along a curve. Volumes, areas and the numbers of faces, edges
// and vertices are SolidCraft's own for the same designs, as its web app gave them (its
// kernel's, before seams and the like are merged for show; of pieces that only touch, all
// together).

///|
test "where two faces of the result touch along a curve, it is an edge" {
  // from the rim to an edge: a slit
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, 5.0, 7.0), still.z, 5.0, 20.0),
      Difference,
      6978.98238758,
      2808.40704497,
    ),
    content="9 20 12",
  )
  // from edge to edge: two faces
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, 5.0, -1.0), still.z, 5.0, 30.0),
      Difference,
      6429.20367321,
      2871.23889804,
    ),
    content="9 21 12",
  )
  // free in the flat face
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, 5.0, 5.0), still.z, 5.0, 10.0),
      Difference,
      7214.6018366,
      2871.23889804,
    ),
    content="10 18 12",
  )
  // the bar's side is gone there
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, 5.0, 10.0), still.z, 5.0, 20.0),
      Union,
      8785.3981634,
      2714.15926536,
    ),
    content="8 17 11",
  )
  // a circle goes round
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      ring(at(10.0, 10.0, 18.0), 6.0, 2.0),
      Difference,
      7526.25898875,
      2873.74101125,
    ),
    content="9 17 10",
  )
  // half of one
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      ring(at(20.0, 10.0, 18.0), 6.0, 2.0),
      Difference,
      7763.12949437,
      2611.7377644,
    ),
    content="9 21 12",
  )
  // two at once
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(5.0, 5.0, 7.0), still.z, 5.0, 20.0),
      Difference,
      6978.98238758,
      2808.40704497,
    ),
    content="11 25 14",
  )
  // a bore against the wall
  inspect(
    app(
      rod(at(0.0, 0.0, 0.0), still.z, 10.0, 20.0),
      rod(at(6.0, 0.0, -1.0), still.z, 4.0, 30.0),
      Difference,
      5277.87565803,
      2287.07945181,
    ),
    content="6 12 6",
  )
  inspect(
    app(
      rod(at(0.0, 0.0, 0.0), still.z, 10.0, 20.0),
      rod(at(6.0, 0.0, 5.0), still.z, 4.0, 30.0),
      Difference,
      5529.20307032,
      2261.94671058,
    ),
    content="6 11 6",
  )
  inspect(
    app(
      rod(at(0.0, 0.0, 0.0), still.z, 10.0, 20.0),
      rod(at(6.0, 0.0, 5.0), still.z, 4.0, 10.0),
      Difference,
      5780.53048261,
      2236.81396936,
    ),
    content="7 9 6",
  )
  // from outside
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, -5.0, 5.0), still.z, 5.0, 10.0),
      Union,
      8785.398163397,
      2871.238898038,
    ),
    content="10 18 12",
  )
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, -5.0, 0.0), still.z, 5.0, 20.0),
      Union,
      9570.79632679,
      3185.3981633969997,
    ),
    content="11 21 14",
  )
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, -5.0, 5.0), still.z, 5.0, 15.0),
      Union,
      9178.0972451,
      3028.318530718,
    ),
    content="10 20 14",
  )
  // none of the bar's, so none of the box's
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      rod(at(10.0, -5.0, -5.0), still.z, 5.0, 30.0),
      Union,
      10356.19449019,
      3499.55742876,
    ),
    content="9 15 10",
  )
  inspect(
    app(
      block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0)),
      ring(at(20.0, 10.0, 22.0), 6.0, 2.0),
      Union,
      8473.741011252,
      2873.741011252,
    ),
    content="7 14 9",
  )
  // but a round face keeps it
  inspect(
    app(
      rod(at(0.0, 0.0, 0.0), still.z, 10.0, 20.0),
      rod(at(14.0, 0.0, -5.0), still.z, 4.0, 30.0),
      Union,
      7791.149780899999,
      2739.468793926,
    ),
    content="7 9 6",
  )
}

///|
/// Whether the pieces of the union of two bodies touch; "one" when they became one.
fn pieces(a : Body, b : Body) -> String raise {
  let r = run(a, b, Union)
  if @boolean.lumps(r).length() < 2 {
    "one"
  } else {
    "\{@boolean.touching(r)}"
  }
}

///|
test "whether pieces touch" {
  let a = block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0))
  let small = at(10.0, 10.0, 10.0)
  // a gap
  inspect(
    pieces(a, rod(at(10.0, -15.0, 5.0), still.z, 5.0, 10.0)),
    content="false",
  )
  inspect(
    pieces(a, rod(at(10.0, -5.001, 5.0), still.z, 5.0, 10.0)),
    content="false",
  )
  // a line inside the box's face, across it, past it
  inspect(
    pieces(a, rod(at(10.0, -5.0, 5.0), still.z, 5.0, 10.0)),
    content="true",
  )
  inspect(
    pieces(a, rod(at(10.0, -5.0, 0.0), still.z, 5.0, 20.0)),
    content="true",
  )
  inspect(
    pieces(a, rod(at(10.0, -5.0, -5.0), still.z, 5.0, 30.0)),
    content="true",
  )
  // a point, an edge, a part of one, a corner
  inspect(pieces(a, ball(at(10.0, -5.0, 10.0), 5.0)), content="true")
  inspect(pieces(a, ball(at(10.0, -5.001, 10.0), 5.0)), content="false")
  inspect(
    pieces(a, block(at(20.0, 20.0, 0.0), at(10.0, 10.0, 20.0))),
    content="true",
  )
  inspect(pieces(a, block(at(20.0, 20.0, 5.0), small)), content="true")
  inspect(pieces(a, block(at(20.0, 20.0, 20.0), small)), content="true")
  // a ring lying on it, half over its side, and on its edge
  inspect(pieces(a, ring(at(10.0, 10.0, 22.0), 6.0, 2.0)), content="true")
  inspect(pieces(a, ring(at(20.0, 10.0, 22.0), 6.0, 2.0)), content="true")
  inspect(pieces(a, ring(at(10.0, 10.0, 22.001), 6.0, 2.0)), content="false")
}

///|
test "bodies set to touch at a point, anywhere" {
  let rng = { state: 31, }
  let mut right = 0
  for i in 0..<60 {
    let m = rng.motion(3.0)
    let r = rng.between(0.5, 3.0)
    let (a, b, c) = if i % 3 == 0 {
      // two bars that cross
      let s = rng.between(0.5, 3.0)
      let bar = (h : Double) => rod(at(-6.0, 0.3, r + h), still.x, s, 12.0)
      (rod(at(0.2, -6.0, -s), still.y, r, 12.0), bar(0.0), bar(0.001))
    } else {
      let o = if i % 3 == 1 {
        ring(at(0.0, 0.0, 0.0), rng.between(2.5, 5.0), rng.between(0.5, 2.0))
      } else {
        rod(at(0.0, 0.0, -20.0), still.z, rng.between(1.0, 4.0), 40.0)
      }
      let th = rng.between(0.0, 6.0)
      let (si, co) = @det.sin_cos(th)
      let far = rng.between(9.0, 11.0)
      let p = at(far * co, far * si, rng.between(-2.0, 2.0))
      let d = -(o.depth)(p)
      (o, ball(p, d), ball(p, d - 0.001))
    }
    let a = a.moved(m)
    let (x, y) = (pieces(a, b.moved(m)), pieces(a, c.moved(m)))
    if x == "true" && y == "false" {
      right += 1
    } else {
      println("\{i} \{a.text} \{b.text}: \{x} \{y}")
    }
  }
  inspect(right, content="60")
}

///|
test "bodies with a line of contact can be drawn, anywhere" {
  let rng = { state: 47, }
  let mut drawn = 0
  for i in 0..<48 {
    let m = rng.motion(5.0)
    let r = rng.between(2.0, 6.0)
    let box = block(at(0.0, 0.0, 0.0), at(20.0, 20.0, 20.0))
    let low = rng.between(-3.0, 12.0)
    let high = rng.between(4.0, 25.0)
    let x = rng.between(7.0, 13.0)
    let (a, b, op) = match i % 6 {
      0 => (box, rod(at(x, r, low), still.z, r, high), @boolean.Difference)
      1 => (box, rod(at(x, -r, low), still.z, r, high), Union)
      2 => (box, ring(at(x, 10.0, 18.0), r, 2.0), Difference)
      3 =>
        (
          rod(at(0.0, 0.0, 0.0), still.z, 10.0, 20.0),
          rod(at(10.0 - r, 0.0, low), still.z, r, high),
          Difference,
        )
      4 =>
        (
          rod(at(0.0, 0.0, 0.0), still.z, 10.0, 20.0),
          rod(at(10.0 + r, 0.0, low), still.z, r, high),
          Union,
        )
      _ => (box, rod(at(r, r, low), still.z, r, high), Difference)
    }
    guard @boolean.boolean(a.moved(m).brep, b.moved(m).brep, op).body
      is Some(made) else {
      continue
    }
    for l in @boolean.lumps(made) {
      let mesh = @tess.tessellate(l.brep, Display(Fine)) catch {
        e => fail("\{i} \{a.text} \{b.text}: \{e.message()}")
      }
      assert_true(mesh.triangles.length() > 0)
    }
    drawn += 1
  }
  inspect(drawn, content="48")
}
