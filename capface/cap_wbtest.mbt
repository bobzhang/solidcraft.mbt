// Ported from the tests of `solidcore/crates/solidcore-kernel/src/geom/form_fill/quad_cap.rs`.

///|
fn piece(
  points : Array[@geom.HPoint],
  range~ : (Double, Double) = (0, 1),
) -> Piece {
  let degree = points.length() - 1
  { range, degree, knots: clamped(degree), points, }
}

///|
fn made(sides : Array[Array[Piece]]) -> @nurbs.NurbsSurface raise {
  quad_cap(sides, plane=_ => None)
}

///|
fn why(run : () -> @nurbs.NurbsSurface raise) -> String {
  try run() catch {
    CapError(why) => why
    _ => "?"
  } noraise {
    _ => ""
  }
}

///|
let unproven = "quad cap has no conservative regularity certificate"

///|
fn turned(row : Array[@geom.HPoint]) -> Array[@geom.HPoint] {
  row.map(p => hp(-p.y, p.x, p.z, p.w))
}

///|
test "sides in one line at a corner are kept, and refused where they cross again" {
  let sides = h => {
    let c = [
      hp(0, 0, 0, 1),
      hp(1, 0, 0, 1),
      hp(0.5, h, 0, 1),
      hp(1.5, 0.5, 0, 1),
      hp(1, 1, 0, 1),
      hp(2, 2, 0, 1),
    ]
    [
      [piece([c[0], c[1]])],
      [piece([c[1], c[3], c[5]])],
      [piece([c[5], c[4]])],
      [piece([c[4], c[2], c[0]])],
    ]
  }
  let patch = made(sides(0.0))
  assert_true(patch.homogeneous()[2] == hp(0.5, 0, 0, 1))
  assert_eq(why(() => made(sides(-power(40)))), unproven)
  // Not in the plane either.
  let flat = _ => Some((p : @values.Vec3) => (p.x, p.y))
  assert_eq(why(() => quad_cap(sides(-power(40)), plane=flat)), unproven)
}

///|
test "simple sides in a plane do where the patch inside them folds" {
  let mut row = [
    hp(1, 0, 0, 1),
    hp(1, 0.5, 0, 1),
    hp(0.5, 1.015625, 0, 1),
    hp(0, 1, 0, 1),
  ]
  let sides = []
  for _ in 0..<4 {
    sides.push([piece(row)])
    row = turned(row)
  }
  assert_eq(why(() => made(sides)), unproven)
  let flat = _ => Some((p : @values.Vec3) => (p.x, p.y))
  assert_eq(quad_cap(sides, plane=flat).count(), (4, 4))
}

///|
test "rational sides in pieces give the surface that they are of" {
  let w = 0.5.sqrt()
  let cut = 0.375
  let base = @nurbs.Space::polynomial(2, 0.0, 1.0)
  let arc = [hp(1, 0, 0, 1), hp(w, w, 0, w), hp(0, 1, 0, 1)]
  let split = @nurbs.embed(
    base,
    arc,
    @nurbs.Space::new(2, [0, 0, 0, cut, cut, 1, 1, 1]),
  )
  let scale = (row : ArrayView[@geom.HPoint], z : Double, by : Double) => {
    row
    .to_owned()
    .map(p => hp(p.x * by, p.y * by, (p.z + p.w * z) * by, p.w * by))
  }
  let patch = made([
    [piece(scale(arc, 0.0, 7.0))],
    [piece(Array::makei(4, j => hp(0, 1, 2.0 * j.to_double() / 3.0, 1)))],
    [
      piece(scale(split[2:], 2.0, 3.0).rev(), range=(0, 1.0 - cut)),
      piece(scale(split[:3], 2.0, 11.0).rev(), range=(1.0 - cut, 1)),
    ],
    [piece([hp(1, 0, 2, 1), hp(1, 0, 0, 1)])],
  ])
  assert_eq(patch.degree(), (2, 3))
  assert_eq(patch.knots().0.iter().filter(k => k == cut).count(), 2)
  for u in [0.0, cut / 2.0, cut, 0.77, 1.0] {
    let a = 1.0 - u
    let d = a * a + 2.0 * w * a * u + u * u
    for v in [0.0, 0.2, 0.5, 1.0] {
      let expected = @values.vec3(
        (a * a + 2.0 * w * a * u) / d,
        (2.0 * w * a * u + u * u) / d,
        2.0 * v,
      )
      assert_true(patch.eval(u, v).dist(expected) < 1.0e-11)
    }
  }
}

///|
test "sides that don't meet or are no whole side are refused" {
  let line = (a : (Double, Double), b : (Double, Double)) => {
    piece([hp(a.0, a.1, 0, 1), hp(b.0, b.1, 0, 1)])
  }
  let square = [
    [line((0, 0), (1, 0))],
    [line((1, 0), (1, 1))],
    [line((1, 1), (0, 1))],
    [line((0, 1), (0, 0))],
  ]
  assert_eq(made(square).count(), (2, 2))
  let with_ = (side : Array[Piece]) => [square[0], side, square[2], square[3]]
  assert_eq(
    why(() => made(with_([line((1, 1.0e-8), (1, 1))]))),
    "quad cap boundary pieces do not meet",
  )
  assert_eq(
    why(() => made(with_([{ ..square[1][0], range: (0, 0.5), }]))),
    "quad cap boundary side is incomplete",
  )
  assert_eq(
    why(() => made(with_([{ ..square[1][0], range: (0.1, 1), }]))),
    "quad cap curve pieces must partition a bounded unit side",
  )
  assert_eq(
    why(() => {
      made(
        with_([{ ..square[1][0], points: [hp(1, 0, 0, -1), hp(1, 1, 0, 1)], }]),
      )
    }),
    "quad cap curve needs positive finite homogeneous controls",
  )
  assert_eq(
    why(() => made(with_([]))),
    "quad cap needs four complete bounded sides",
  )
  assert_eq(
    why(() => made(with_(Array::make(65, square[1][0])))),
    "quad cap needs four complete bounded sides",
  )
  // Closed in place, but not in weight.
  let heavy = with_([piece([hp(1, 0, 0, 1), hp(2, 2, 0, 2)])])
  assert_eq(
    why(() => made(heavy)),
    "quad cap boundary positions or weights do not close",
  )
}

///|
test "the rim of a sculpted opening keeps its weights" {
  let patch = made(sculpted_rim)
  assert_eq(patch.degree(), (3, 3))
  assert_eq(patch.count(), (19, 19))
  assert_true(patch.homogeneous().iter().any(p => p.w != 1.0))
}

///|
test "four round corners out of a plane, whole and in halves" {
  let cubic = @nurbs.Space::polynomial(3, 0.0, 1.0)
  let quartic = @nurbs.Space::polynomial(4, 0.0, 1.0)
  let halves = @nurbs.Space::new(4, [
    0, 0, 0, 0, 0, 0.5, 0.5, 0.5, 0.5, 1, 1, 1, 1, 1,
  ])
  let bottom = [
    hp(-1, -1, 0, 1),
    hp(-0.75, -1.25, 0, 1),
    hp(0.75, -1.25, 0, 1),
    hp(1, -1, 0, 1),
  ]
  for in_halves in [false, true] {
    let mut row = @nurbs.embed(cubic, bottom, quartic)
    let sides = []
    for side in 0..<4 {
      let own = row.copy()
      if side == 0 {
        own[2] = { ..own[2], z: 0.0625, }
      }
      sides.push(
        if in_halves {
          let fine = @nurbs.embed(quartic, own, halves)
          [
            piece(fine[:5].to_owned(), range=(0, 0.5)),
            piece(fine[4:].to_owned(), range=(0.5, 1)),
          ]
        } else {
          [piece(own)]
        },
      )
      row = turned(row)
    }
    let patch = made(sides)
    assert_true((patch.eval(0.5, 0.5).z - 3.0 / 256.0).abs() < 1.0e-14)
  }
}
