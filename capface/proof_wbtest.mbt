// Ported from the tests of `solidcore/crates/solidcore-kernel/src/geom/form_fill/regularity.rs`.

///|
fn hp(x : Double, y : Double, z : Double, w : Double) -> @geom.HPoint {
  { x, y, z, w, }
}

///|
fn clamped(degree : Int32) -> Array[Double] {
  Array::makei(2 * (degree + 1), i => if i <= degree { 0.0 } else { 1.0 })
}

///|
fn polynomial(
  degree : (Int32, Int32),
  controls : Array[@geom.HPoint],
) -> Bool raise {
  certify(
    degree,
    (clamped(degree.0), clamped(degree.1)),
    (degree.0 + 1, degree.1 + 1),
    controls,
  )
}

///|
/// It isn't proved, whether the proof ends or gives up.
fn unproved(run : () -> Bool raise) -> Bool {
  !(run() catch { _ => false })
}

///|
fn power(n : Int32) -> Double {
  let mut x = 1.0
  for _ in 0..<n {
    x *= 0.5
  }
  x
}

///|
test "a flat cap of 784 cells is regular" {
  let breaks = Array::makei(17, i => i.to_double() / 16.0)
  for i in 0..<17 {
    let t = i.to_double() / 16.0
    breaks.push(1.0 - t * t)
  }
  breaks.sort()
  breaks.dedup()
  assert_eq(breaks.length(), 29)
  let knots = [0.0, ..breaks, 1.0]
  let controls = breaks.map(v => breaks.map(u => hp(u, v, 0, 1))).flatten()
  assert_true(certify((1, 1), (knots, knots), (29, 29), controls))
}

///|
test "an exact corner refuses what is out of range" {
  let zero = (c, u, v) => {
    corner_normal(c, u, v, (1, 1), false) is Some((_, true))
  }
  let origin = hp(0, 0, 0, 1)
  assert_true(zero(origin, hp(1, 0, 0, 1), hp(2, 0, 0, 1)))
  for
    m in [5.0e-324, @double.min_positive, 1.0e-200, 1.0e-160, 1.0e200, 1.0e300] {
    assert_false(zero(origin, hp(m, 0, 0, 1), hp(0, -m, 0, 1)))
  }
  let most = @double.max_value
  assert_false(
    zero(hp(most, most, 0, 1), hp(-most, most, 0, 1), hp(most, -most, 0, 1)),
  )
  assert_false(
    zero(
      hp(0, 0, 0, 1.0e200),
      hp(1.0e200, 0, 0, 1.0e200),
      hp(0, -1.0e200, 0, 1.0e200),
    ),
  )
}

///|
test "a narrow fold between places that would be measured is found" {
  let a = 1.0 / 16.0
  let e = 0.01
  let k = a * a - e * e
  let n = 1.0 / 3.0 - a + k
  let x = [0.0, k / (3.0 * n), (2.0 * k - a) / (3.0 * n), 1.0]
  for i in 0..<=24 {
    let u = i.to_double() / 24.0
    assert_true(((u - a) * (u - a) - e * e) / n > 0.0)
  }
  let controls = [0.0, 1.0].map(v => x.map(x => hp(x, v, 0, 1))).flatten()
  assert_true(unproved(() => polynomial((3, 1), controls)))
}

///|
test "a quarter of a cylinder with its weights is regular" {
  let w = 0.5.sqrt()
  let controls = [0.0, 1.0]
    .map(v => [hp(1, v, 0, 1), hp(w, v * w, w, w), hp(0, v, 1, 1)])
    .flatten()
  assert_true(polynomial((2, 1), controls))
}

///|
test "a round corner is allowed where it is exact" {
  for up in [0.0, 1.0] {
    let controls = []
    for j in 0..<3 {
      for i in 0..<2 {
        let (u, v) = (i.to_double(), j.to_double() / 2.0)
        controls.push(
          hp(u + v, u * v + (if j == 2 { 1.0 } else { 0.0 }), up * u * v, 1),
        )
      }
    }
    assert_true(polynomial((1, 2), controls))
  }
}

///|
/// Two sides that run in one line at a corner, with the point beside it lifted, turned and moved.
fn tangent_corner(
  lift : Double,
  turn : Double,
  shift : (Double, Double),
) -> Array[@geom.HPoint] {
  let (sin, cos) = @det.sin_cos(turn)
  let out = []
  for j in 0..<3 {
    for i in 0..<2 {
      let (u, v) = (i.to_double(), j.to_double() / 2.0)
      let x = u + v
      let y = u * v +
        (if j == 2 { 1.0 } else { 0.0 }) +
        (if i == 0 && j == 1 { lift } else { 0.0 })
      out.push(
        hp(x * cos - y * sin + shift.0, x * sin + y * cos + shift.1, 0, 1),
      )
    }
  }
  out
}

///|
test "sides that cross again next to their corner are refused" {
  let e = power(40)
  let controls = tangent_corner(-e, 0.0, (0, 0))
  guard! corner_normal(controls[0], controls[1], controls[2], (1, 2), false)
    is Some((normal, false))
  assert_true(normal[2].hi < 0.0)
  assert_true(unproved(() => polynomial((1, 2), controls)))
  assert_true(polynomial((1, 2), tangent_corner(0.0, 0.0, (0, 0))))
  let far = tangent_corner(-power(20), 0.0, (0, 0))
  assert_true(unproved(() => polynomial((1, 2), far)))
}

///|
test "flat corners that are turned and rounded go by the way they face" {
  let mut reversed = 0
  for degrees in 0..<360 {
    let controls = tangent_corner(
      0.0,
      degrees.to_double() * (3.141592653589793 / 180.0),
      (37.25, -11.5),
    )
    guard! corner_normal(controls[0], controls[1], controls[2], (1, 2), false)
      is Some((normal, _))
    if normal[2].hi < 0.0 {
      reversed += 1
      assert_true(unproved(() => polynomial((1, 2), controls)))
    } else {
      assert_true(polynomial((1, 2), controls))
    }
  }
  assert_true(reversed > 0)
}

///|
test "a side without length and a seam that turns back are refused" {
  let collapsed = [
    hp(0, 0, 0, 1),
    hp(1, 0, 0, 1),
    hp(0, 0, 0, 1),
    hp(1, 1, 0, 1),
  ]
  assert_true(unproved(() => polynomial((1, 1), collapsed)))
  let controls = [0.0, 1.0]
    .map(v => [0.0, 1.0, 0.0].map(u => hp(u, v, 0, 1)))
    .flatten()
  assert_true(
    unproved(() => {
      certify((1, 1), ([0, 0, 0.5, 1, 1], [0, 0, 1, 1]), (3, 2), controls)
    }),
  )
}

///|
test "sizes, degrees, knots and weights that can't be are refused" {
  let controls = Array::make(4, hp(0, 0, 0, 1))
  let knots = [0.0, 0.0, 1.0, 1.0]
  let refused = (degree, u, size, controls) => {
    try certify(degree, (u, knots), size, controls) catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  assert_true(refused((2147483647, 1), knots, (2, 2), controls))
  assert_true(refused((1, 1), knots, (2147483647, 2), controls))
  assert_true(
    refused((1, 1), [0, 0, @double.not_a_number, 1], (2, 2), controls),
  )
  assert_true(refused((1, 1), knots, (2, 2), [hp(0, 0, 0, -1), ..controls[1:]]))
}

///|
test "a normal next to zero at a corner turns with the surface" {
  let controls = [
    hp(-14.666666666666666, -14.666666666666666, 0.03333333333333335, 1.0),
    hp(-14.333333333333334, -15.0, 0.03333333333333334, 1.0),
    hp(-13.916666666666668, -15.25, 0.03229166666666668, 1.0),
    hp(-13.458333333333334, -15.416666666666666, 0.03059895833333334, 1.0),
    hp(-15.0, -14.333333333333334, 0.03333333333333334, 1.0),
    hp(-14.611111111111114, -14.611111111111116, 0.03287037037037038, 1.0),
    hp(-14.13888888888889, -14.819444444444443, 0.031495949074074076, 1.0),
    hp(-13.625000000000004, -14.958333333333334, 0.029557291666666666, 1.0),
    hp(-15.25, -13.916666666666668, 0.03229166666666668, 1.0),
    hp(-14.819444444444443, -14.138888888888891, 0.031495949074074076, 1.0),
    hp(-14.305555555555557, -14.305555555555559, 0.029918981481481484, 1.0),
    hp(-13.75, -14.416666666666664, 0.02786458333333334, 1.0),
    hp(-15.416666666666666, -13.458333333333334, 0.03059895833333334, 1.0),
    hp(-14.958333333333336, -13.625000000000004, 0.029557291666666666, 1.0),
    hp(-14.416666666666664, -13.750000000000002, 0.02786458333333333, 1.0),
    hp(-13.833333333333334, -13.833333333333334, 0.025781250000000006, 1.0),
  ]
  guard! corner_normal(controls[0], controls[1], controls[4], (3, 3), false)
    is Some((normal, false))
  assert_true(normal[0].lo > 0.0 && normal[1].lo > 0.0 && normal[2].hi < 0.0)
  assert_true(normal[0].hi < 1.0e-15 && normal[2].lo > -1.0e-12)
  assert_true(polynomial((3, 3), controls))
}

///|
test "a corner whose normal opposes the middle on every axis is regular" {
  let e = power(40)
  let m = [[2.0, 3.0, 6.0], [3.0, -6.0, 2.0], [6.0, 2.0, -3.0]]
  let controls = []
  for j in 0..<3 {
    for i in 0..<2 {
      let (u, v) = (i.to_double(), j.to_double() / 2.0)
      let s = [
        u + v,
        u * v + (if j == 2 { 1.0 } else { 0.0 }) - e * v,
        u + v + e * v,
      ]
      let p = m.map(row => row[0] * s[0] + row[1] * s[1] + row[2] * s[2])
      controls.push(hp(p[0], p[1], p[2], 1))
    }
  }
  guard! corner_normal(controls[0], controls[1], controls[2], (1, 2), false)
    is Some((normal, false))
  for i, expected in [-49.0 * e, 49.0 * e, 49.0 * e] {
    assert_true(normal[i].lo <= expected && expected <= normal[i].hi)
    assert_true(normal[i].hi - normal[i].lo <= 1.0e-24)
  }
  assert_true(polynomial((1, 2), controls))
}

///|
test "a way at equal angles faces three ways, and there is none for dependent ones" {
  let v = @values.vec3
  let (a, b, c) = (v(2, 0, 0), v(0, 1.0e-20, 0), v(0, 0, 1.0e20))
  for ways in [[a, b, c], [b, a, c]] {
    guard! equal_angles(ways) is Some(way)
    let third = 1.0 / 3.0.sqrt()
    assert_true(way.dist(v(third, third, third)) < 2.0e-15)
  }
  assert_true(equal_angles([a, b, v(1, 1, 0)]) is None)
  assert_true(equal_angles([a, b, v(0, 0, 0)]) is None)
  assert_true(equal_angles([a, b, v(@double.not_a_number, 0, 1)]) is None)
}

///|
test "corner normals are exact at each corner of a patch with knots" {
  let knots = [0.0, 0.0, 0.0, 0.5, 1.0, 1.0, 1.0]
  let places = [0.0, 0.25, 0.75, 1.0]
  let controls = places.map(v => places.map(u => hp(u, v, 0, 1))).flatten()
  for c in [(0, 0), (1, 0), (0, 1), (1, 1)] {
    let (i, iu) = if c.0 == 1 { (3, 2) } else { (0, 1) }
    let (j, jv) = if c.1 == 1 { (3, 2) } else { (0, 1) }
    guard! corner_normal(
        controls[i + 4 * j],
        controls[iu + 4 * j],
        controls[i + 4 * jv],
        (2, 2),
        c.0 != c.1,
      )
      is Some((normal, false))
    for k in 0..<2 {
      assert_true(normal[k].lo == 0.0 && normal[k].hi == 0.0)
    }
    let z = normal[2]
    assert_true(z.lo > 0.0 && z.lo <= 0.25 && z.hi >= 0.25)
  }
  assert_true(certify((2, 2), (knots, knots), (4, 4), controls))
}
