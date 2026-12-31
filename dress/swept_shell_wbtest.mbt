// New in this port, not ported: tests of swept_shell.mbt.

///|
/// A path in the plane of x and z.
fn bent_path(curves : Array[@values.Seg2]) -> Array[PathPiece] raise {
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 0.0, 1.0),
  }
  chain_path([(plane, curves)], v3(0.0, 0.0, 0.0))
}

///|
/// A path that starts straight up, square to a profile in the plane of x and y.
let square_start : Array[@values.Seg2] = [
  Cubic(p0=v2(0.0, 0.0), p1=v2(0.0, 9.0), p2=v2(4.0, 17.0), p3=v2(13.0, 22.0)),
]

///|
fn oblong(length : Double, width : Double) -> @values.Region2 {
  let (x, y) = (0.5 * length, 0.5 * width)
  {
    outer: @values.Loop2::polygon([v2(-x, -y), v2(x, -y), v2(x, y), v2(-x, y)]),
    holes: [],
  }
}

///|
test "a swept body hollowed through both its ends" {
  // square to its path, a body is its profile times the path's length, and so is its hollow
  let end = v3(13.0, 0.0, 22.0)
  let ends = FacePicks::at([v3(0.1, 0.1, 0.0), end])
  let tube = sweep(flat_xy, disc(4.0), bent_path(square_start)).body
  for t in [0.4, 1.0, 1.7] {
    let made = shell(tube, ends, t).body
    let r = (4.0 - t) / 4.0
    let part = measure(made).0 / measure(tube).0
    assert_true((part - (1.0 - r * r)).abs() < 2.0e-6, msg="\{t}: \{part}")
    assert_eq(counted(made), (4, 6, 4))
  }
  let bar = sweep(flat_xy, oblong(7.0, 5.0), bent_path(square_start)).body
  for t in [0.3, 1.2] {
    let made = shell(bar, ends, t).body
    let hollow = (7.0 - 2.0 * t) * (5.0 - 2.0 * t) / 35.0
    let part = measure(made).0 / measure(bar).0
    assert_true((part - (1.0 - hollow)).abs() < 2.0e-6, msg="\{t}: \{part}")
    assert_eq(counted(made), (10, 24, 16))
  }
}

///|
test "a swept body closed or opened at one end" {
  // the same body with one end more has a cap that thick: its own area times the wall, but for
  // how the way bends inside it
  let bar = sweep(flat_xy, oblong(7.0, 5.0), bent_path(square_start)).body
  let start = v3(0.1, 0.1, 0.0)
  let end = v3(13.0, 0.0, 22.0)
  let volume = (picks : Array[@values.Vec3]) => {
    let made = shell(bar, FacePicks::at(picks), 0.5).body
    (measure(made).0, counted(made))
  }
  let (both, _) = volume([start, end])
  let (one, faces) = volume([start])
  let (other, _) = volume([end])
  let (none, closed) = volume([])
  assert_eq(faces, (11, 24, 16))
  assert_eq(closed, (12, 24, 16))
  assert_true((one - both - 12.0).abs() < 0.02, msg="\{one - both}")
  assert_true((other - both - 12.0).abs() < 0.02, msg="\{other - both}")
  assert_true((none - one - other + both).abs() < 1.0e-9 * both)
}

///|
test "a swept body opened at a side" {
  // its sides that face y are flat, so the hollow is as deep in y as there is room, and
  // otherwise the same
  let bar = sweep(flat_xy, oblong(7.0, 5.0), bent_path(square_start)).body
  let whole = measure(bar).0
  for t in [0.4, 1.1] {
    let closed = shell(bar, FacePicks::at([]), t).body
    let made = shell(bar, FacePicks::at([v3(0.0, -2.5, 3.0)]), t).body
    let ratio = (whole - measure(made).0) / (whole - measure(closed).0)
    let due = (5.0 - t) / (5.0 - 2.0 * t)
    assert_true((ratio - due).abs() < 2.0e-6, msg="\{t}: \{ratio} for \{due}")
    assert_eq(counted(made), (11, 24, 16))
  }
}

///|
/// A rectangle with corners rounded by `r`.
fn rounded_oblong(
  length : Double,
  width : Double,
  r : Double,
) -> @values.Region2 {
  let (x, y) = (0.5 * length - r, 0.5 * width - r)
  let segs : Array[@values.Seg2] = []
  let quarter = 0.5 * PI
  for k, c in [v2(x, -y), v2(x, y), v2(-x, y), v2(-x, -y)] {
    let turn = [-1.0, 0.0, 1.0, 2.0][k] * quarter
    segs.push(Arc(center=c, radius=r, start=turn, sweep=quarter))
    let (a, b) = [
        (v2(x + r, -y), v2(x + r, y)),
        (v2(x, y + r), v2(-x, y + r)),
        (v2(-x - r, y), v2(-x - r, -y)),
        (v2(-x, -y - r), v2(x, -y - r)),
      ][k]
    segs.push(Line(a~, b~))
  }
  { outer: { segs, }, holes: [], }
}

///|
test "a swept body with rounds as tight as its wall" {
  let bar = sweep(
      flat_xy,
      rounded_oblong(7.0, 5.0, 0.8),
      bent_path(square_start),
      parted=_ => true,
    ).body
  let ends = FacePicks::at([v3(0.1, 0.1, 0.0), v3(13.0, 0.0, 22.0)])
  let area = (l : Double, w : Double, r : Double) => l * w - (4.0 - PI) * r * r
  let made = shell(bar, ends, 0.5).body
  let part = measure(made).0 / measure(bar).0
  let due = 1.0 - area(6.0, 4.0, 0.3) / area(7.0, 5.0, 0.8)
  assert_true((part - due).abs() < 2.0e-6, msg="\{part} for \{due}")
  assert_eq(counted(made), (18, 48, 32))
  // past them nothing is left of the rounds: not covered, and no body
  for t in [0.79, 0.8, 1.0] {
    let made = Some(shell(bar, ends, t)) catch { _ => None }
    assert_true(made is None, msg="\{t}")
  }
}

///|
test "a swept body whose own wall folds over where it is moved" {
  // the app's words for this one: "the wall is thicker than the face curves at (3.791903, -0,
  // 13.954945)", and it takes 0.16 mm; its volume alone would not have said so
  let way = @fit.fit_beziers([
    v2(0.0, 0.0),
    v2(0.4, 7.2),
    v2(-1.1, 12.9),
    v2(0.0, 19.1),
    v2(-1.4, 24.8),
  ])
  let half = (x : Double, start : Double) => {
    (Arc(center=v2(x, 0.0), radius=3.0, start~, sweep=PI) : @values.Seg2)
  }
  let profile : @values.Region2 = {
    outer: {
      segs: [
        half(2.0, -0.5 * PI),
        Line(a=v2(2.0, 3.0), b=v2(-2.0, 3.0)),
        half(-2.0, 0.5 * PI),
        Line(a=v2(-2.0, -3.0), b=v2(2.0, -3.0)),
      ],
    },
    holes: [],
  }
  let body = sweep(flat_xy, profile, bent_path(way), parted=_ => true).body
  measures("the body", body, 1305.79660358, 780.094259131, 1.0e-9)
  let made = Some(shell(body, FacePicks::at([]), 0.31)) catch { _ => None }
  assert_true(made is None)
  ignore(shell(body, FacePicks::at([]), 0.1))
}

///|
test "a round wall that meets another at an inner corner goes straight on to it" {
  // the app's volumes and areas; carried on round, the round wall gives others (at 0.27 an area
  // 5.8e-4 larger)
  let oval : @values.Region2 = {
    outer: {
      segs: [
        Arc(
          center=v2(0.0, 0.0),
          radius=5.0,
          start=0.0,
          sweep=@det.atan2(4.0, 3.0),
        ),
        Arc(
          center=v2(1.5, 2.0),
          radius=2.5,
          start=@det.atan2(4.0, 3.0),
          sweep=PI - @det.atan2(4.0, 3.0),
        ),
        Arc(center=v2(0.0, 2.0), radius=1.0, start=PI, sweep=0.5 * PI),
        Line(a=v2(0.0, 1.0), b=v2(5.0, 0.0)),
      ],
    },
    holes: [],
  }
  let way = @fit.fit_beziers([v2(0.0, 0.0), v2(1.0, 6.0), v2(4.0, 12.0)])
  let body = sweep(flat_xy, oval, bent_path(way), parted=_ => true).body
  let start = FacePicks::at([v3(1.0, 3.0, 0.0)])
  for
    due in [
      (0.27, 54.7207438538, 409.83330927),
      (0.6, 110.610690989, 378.472622752),
      (0.9, 151.340746794, 350.555684518),
    ] {
    let (t, volume, area) = due
    let made = shell(body, start, t).body
    let (v, a) = measure(made)
    assert_true((v / volume - 1.0).abs() < 1.0e-6, msg="\{t}: volume \{v}")
    assert_true((a / area - 1.0).abs() < 2.0e-7, msg="\{t}: area \{a}")
    assert_eq(counted(made), (11, 24, 16))
  }
}
