// Offsets and thickened sheets of free-form walls, against integrals over the curve: moved by d
// to its right, a curve turning by k per length has the length L + d * turn (counter-clockwise
// turns positive), so its strip has the area L d + turn d d / 2. The skins are fitted to within
// 1e-5, as the original's: over some 300 random designs the released app's (0.70.0) numbers come
// out to a millionth (fuzz packs 430000 to 432000), and these must too.

///|
let hump : @values.Seg2 = Cubic(
  p0=v(0.0, 0.0),
  p1=v(5.0, 4.0),
  p2=v(12.0, 4.0),
  p3=v(18.0, 0.0),
)

///|
/// The integral along `hump` of `f(height, its slope's y over its speed, speed, turning)`.
fn along(f : (Double, Double, Double, Double) -> Double) -> Double {
  let n = 2000
  let mut sum = 0.0
  for i in 0..<=n {
    let t = i.to_double() / n.to_double()
    let s = 1.0 - t
    let y = 12.0 * s * t
    let (dx, dy) = (
      3.0 * (s * s * 5.0 + 2.0 * s * t * 7.0 + t * t * 6.0),
      12.0 * (s - t),
    )
    let (ddx, ddy) = (6.0 * (s * 2.0 - t), -24.0)
    let speed = (dx * dx + dy * dy).sqrt()
    let turning = (dx * ddy - dy * ddx) / (speed * speed)
    let w = if i == 0 || i == n { 1.0 } else if i % 2 == 1 { 4.0 } else { 2.0 }
    // the way it faces, to its right: (dy, -dx) over the speed
    sum = sum + w * f(y, -dx / speed, speed, turning)
  }
  sum / (3.0 * n.to_double())
}

///|
fn wall() -> @brep.Brep raise {
  @surfaces.extrude_sheet(@values.plane_xy, [[hump]], 0.0, 10.0).body
}

///|
/// `hump` turned by two radians about the line 7 below it.
fn turned_wall() -> @brep.Brep raise {
  @surfaces.revolve_sheet(
    @values.plane_xy,
    [
      [
        // in two halves
        Cubic(p0=v(0.0, 0.0), p1=v(2.5, 2.0), p2=v(5.5, 3.0), p3=v(8.625, 3.0)),
        Cubic(
          p0=v(8.625, 3.0),
          p1=v(11.75, 3.0),
          p2=v(15.0, 2.0),
          p3=v(18.0, 0.0),
        ),
      ],
    ],
    v(0.0, -7.0),
    v(1.0, 0.0),
    0.0,
    2.0,
    one_curve=(_, _) => true,
  ).body
}

///|
test "a free-form wall moved" {
  let long = along((_, _, speed, _) => speed)
  let turn = along((_, _, _, k) => k)
  assert_true(near(turn, -(@det.atan2(4.0, 5.0) + @det.atan2(4.0, 6.0))))
  for d in [1.0, -1.0, 3.0, -3.0] {
    check(
      @surfaces.offset_surface(wall(), [0], d),
      None,
      10.0 * (long + d * turn),
      [1, 1, 1],
      [1, 4, 4],
      slack=1.0e-6,
    )
  }
}

///|
test "a free-form wall thickened" {
  let long = along((_, _, speed, _) => speed)
  let turn = along((_, _, _, k) => k)
  for d in [1.0, -1.0, 2.5, -2.5] {
    let strip = (long * d + turn * d * d / 2.0).abs()
    check(
      @surfaces.thicken(wall(), d, false),
      Some(10.0 * strip),
      10.0 * (2.0 * long + d * turn) + 2.0 * strip + 20.0 * d.abs(),
      [6, 12, 8],
      [6, 12, 8],
      slack=1.0e-6,
    )
  }
  // both ways
  check(
    @surfaces.thicken(wall(), 2.0, true),
    Some(20.0 * long),
    20.0 * long + 4.0 * long + 40.0,
    [6, 12, 8],
    [6, 12, 8],
    slack=1.0e-6,
  )
}

///|
test "a turned free-form wall moved and thickened" {
  for d in [1.0, -1.0, 2.0] {
    let skin = (d : Double) => {
      2.0 * along((y, n, speed, k) => (y + 7.0 + n * d) * (speed + d * k))
    }
    check(
      @surfaces.offset_surface(turned_wall(), [0], d),
      None,
      skin(d),
      [1, 1, 1],
      [1, 4, 4],
      slack=1.0e-6,
    )
    let volume = 2.0 *
      along((y, n, speed, k) => {
        let r = y + 7.0
        r * speed * d +
        (n * speed + r * k) * d * d / 2.0 +
        n * k * d * d * d / 3.0
      })
    let strip = along((_, _, speed, k) => speed * d + k * d * d / 2.0)
    // the walls over the curve's ends, both 7 from the axis
    let ends = [(4.0, 5.0), (-4.0, 6.0)]
      .map(e => {
        let n = -e.1 / (e.0 * e.0 + e.1 * e.1).sqrt()
        2.0 * (7.0 * d + n * d * d / 2.0).abs()
      })
      .fold(init=0.0, (a, b) => a + b)
    check(
      @surfaces.thicken(turned_wall(), d, false),
      Some(volume.abs()),
      skin(0.0) + skin(d) + 2.0 * strip.abs() + ends,
      [6, 12, 8],
      [6, 12, 8],
      slack=1.0e-6,
    )
  }
}

///|
/// The walls over a sheet's flat ends lie on planes, so a curve turned as two walls (as designs
/// saved before `faced` do) shows one wall over each end of the turn, as the released app does
/// (fuzz pack 487600: three walls, 14 faces in its kernel and 10 shown).
test "the ends of two turned free-form walls, thickened" {
  let halves = @surfaces.revolve_sheet(
      @values.plane_xy,
      [
        [
          Cubic(
            p0=v(0.0, 0.0),
            p1=v(2.5, 2.0),
            p2=v(5.5, 3.0),
            p3=v(8.625, 3.0),
          ),
          Cubic(
            p0=v(8.625, 3.0),
            p1=v(11.75, 3.0),
            p2=v(15.0, 2.0),
            p3=v(18.0, 0.0),
          ),
        ],
      ],
      v(0.0, -7.0),
      v(1.0, 0.0),
      0.0,
      2.0,
    ).body
  assert_eq(halves.faces.length(), 2)
  let made = @surfaces.thicken(halves, 1.0, false).body
  made.validate()
  let flat = made.faces.iter().filter(f => f.surface is Plane(..)).count()
  assert_eq(flat, 4)
  let shown = @counts.merged(made)
  assert_eq((shown.faces, shown.edges, shown.vertices), (8, 18, 12))
  assert_eq(
    (made.faces.length(), made.edges.length(), made.vertices.length()),
    (10, 20, 12),
  )
}

///|
test "free-form walls that aren't thickened" {
  // too thin for the fit to come out to a millionth
  for
    x in [
      (wall(), 0.2, false),
      (wall(), 0.9, true),
      (turned_wall(), 0.6, false),
    ] {
    let (sheet, d, both) = x
    assert_true(
      refusal(() => @surfaces.thicken(sheet, d, both)).contains(
        "thickening a spline surface by less than",
      ),
    )
  }
  // past the curve's own centre
  let sheet = wall()
  assert_true(refusal(() => @surfaces.thicken(sheet, 40.0, false)) != "made")
  // a neck between two rims
  let neck = @surfaces.blend_between(
      post(0.0, 10.0, 0.0, 30.0),
      [p3(0.0, 10.0, 30.0)],
      post(0.0, 6.0, 40.0, 70.0),
      [p3(0.0, 6.0, 40.0)],
      plain_blend((2, 2)),
    ).body
  assert_eq(
    refusal(() => @surfaces.thicken(neck, 1.0, false)),
    "not supported yet: thickening a spline surface with a slit along its seam",
  )
}
