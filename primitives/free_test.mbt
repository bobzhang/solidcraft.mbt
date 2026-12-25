// Profiles with splines and conics turned about an axis. Ported from
// crates/kernel-solidcore/tests/revolve_on_axis.rs, crates/kernel-solidcore/src/tests.rs and
// solidcore/crates/solidcore-ops/tests/sweep.rs. The volumes are the originals' own, measured
// here on the exact faces.

///|
let flat_xy : @values.Plane = {
  origin: at(0, 0, 0),
  x: at(1, 0, 0),
  y: at(0, 1, 0),
}

///|
fn v2(x : Double, y : Double) -> @values.Vec2 {
  { x, y, }
}

///|
fn cubic(
  a : (Double, Double),
  b : (Double, Double),
  c : (Double, Double),
  d : (Double, Double),
) -> @values.Seg2 {
  Cubic(p0=v2(a.0, a.1), p1=v2(b.0, b.1), p2=v2(c.0, c.1), p3=v2(d.0, d.1))
}

///|
/// A quarter of an ellipse.
fn corner(
  a : (Double, Double),
  apex : (Double, Double),
  b : (Double, Double),
) -> @values.Seg2 {
  Conic(a=v2(a.0, a.1), apex=v2(apex.0, apex.1), b=v2(b.0, b.1), w=0.5.sqrt())
}

///|
test "an ellipse's end a hair past the axis goes onto it" {
  let quarter = (past : Double) => {
    [
      line((0, 0), (200, 0)),
      corner((200, 0), (200, 100), (-past, 100)),
      line((-past, 100), (0, 0)),
    ]
  }
  let half = 2.0 / 3.0 * pi * 200.0 * 200.0 * 100.0
  for past in [0.0, 1.0e-8, 1.0e-6, 1.0e-5, 5.0e-5, 9.0e-5] {
    for turn in [pi, tau] {
      check_volume(
        "\{past} \{turn}",
        turn_about(flat_xy, quarter(past), (0, 1), turn),
        half * turn / tau,
        within=if past < 1.0e-7 { 1.0e-9 } else { 1.0e-4 },
      )
    }
  }
  for past in [1.5e-4, 2.0e-4, 0.01] {
    let said = refusal(() => turn_about(flat_xy, quarter(past), (0, 1), tau))
    assert_true(said.contains("crosses the revolve axis"), msg=said)
  }
}

///|
test "a profile a hair short of the axis keeps its gap" {
  for gap in [1.0e-5, 5.0e-5, 9.0e-5] {
    let made = turn_about(
      flat_xy,
      [
        line((-5, gap), (5, gap)),
        corner((5, gap), (6, gap), (6, gap + 1.0)),
        line((6, gap + 1.0), (6, 3)),
        line((6, 3), (-6, 3)),
        line((-6, 3), (-6, gap + 1.0)),
        corner((-6, gap + 1.0), (-6, gap), (-5, gap)),
      ],
      (1, 0),
      tau,
    )
    made.brep.validate_built()
    // one face for each segment: the bore was not closed
    assert_eq(made.brep.faces.length(), 6)
  }
}

///|
test "a spline moved onto the axis still turns as one face" {
  for past in [0.0, 4.0e-5] {
    let spans = [
      cubic((0, -past), (1, 1), (2, 2), (3, 2)),
      cubic((3, 2), (4, 2), (5, 1.7), (6, 1)),
    ]
    // is each segment, either way round, a span the sketch drew?
    let drawn = (s : @values.Seg2) => {
      spans.iter().any(d => d == s || @geom.seg_reversed(d) == s)
    }
    for turn in [pi, tau] {
      let made = @primitives.revolve_region(
        flat_xy,
        { outer: { segs: [..spans, line((6, 1), (0, -past))], }, holes: [], },
        v2(0, 0),
        v2(1, 0),
        turn,
        one_curve=(s, t) => drawn(s) && drawn(t),
      )
      made.brep.validate_built()
      let ends = if turn == tau { 0 } else { 2 }
      assert_eq(made.brep.faces.length(), 2 + ends)
      assert_true(walls(made).contains([0, 1]))
    }
  }
}

///|
test "a spline dome that ends a hair past the axis" {
  let profile = (x : Double) => {
    [
      line((0, 0), (50, 0)),
      line((50, 0), (50, 2.4)),
      cubic((50, 2.4), (35, 2.4), (16, 8.5), (x, 8.5)),
      line((x, 8.5), (0, 2.4)),
      line((0, 2.4), (0, 0)),
    ]
  }
  check_volume(
    "dome",
    turn_about(xz, profile(-3.8e-9), (0, 1), tau),
    33608.582428514645,
    within=1.0e-7,
  )
  let said = refusal(() => turn_about(xz, profile(-1.0), (0, 1), tau))
  assert_true(said.contains("the profile crosses the revolve axis"), msg=said)
}

///|
test "one spline from the axis back to it" {
  let nose : @values.Seg2 = Bezier([
    v2(0, 0),
    v2(10, 0),
    v2(24, 30),
    v2(26, 90),
    v2(10, 150),
    v2(0, 180),
  ])
  let made = turn_about(xz, [nose, line((0, 180), (0, 0))], (0, 1), tau)
  assert_eq(made.brep.faces.length(), 1)
  check_volume("nose", made, 114905.08514808142)
}

///|
test "a spline that turns sharply at its end turns to a solid" {
  // the last control 0.05 mm from the end at 225 degrees
  let ang = 225.0 * pi / 180.0
  let leg = (70.0 + 0.05 * @det.cos(ang), 15.0 + 0.05 * @det.sin(ang))
  check_volume(
    "sharp",
    turn_about(
      flat_xy,
      [
        cubic((10, -20), (30, 20), leg, (70, 15)),
        line((70, 15), (70, -20)),
        line((70, -20), (10, -20)),
      ],
      (0, 1),
      tau,
    ),
    451050.978354522,
  )
}

///|
test "a part turn closes a spline at the axis" {
  for
    item in [
      (0.0, 1.2),
      (1.0e-9, 1.2),
      (1.0e-6, 40.0 * pi / 180.0),
      (1.0e-9, tau),
    ] {
    let (gap, angle) = item
    let made = turn_about(
      flat_xy,
      [
        cubic((gap, 8), (3, 9), (6, 9), (9, 8)),
        line((9, 8), (9, 0)),
        line((9, 0), (0, 0)),
        line((0, 0), (gap, 8)),
      ],
      (0, 1),
      angle,
    )
    check_volume("\{gap} \{angle}", made, angle * 81.0 * 4.25)
  }
}

///|
test "a part turn closes both ends of a bowed spline" {
  let gap = 1.0e-9
  let bow : @values.Seg2 = Conic(
    a=v2(gap, 0),
    apex=v2(6, 4),
    b=v2(gap, 8),
    w=1.0,
  )
  let made = turn_about(flat_xy, [bow, line((gap, 8), (gap, 0))], (0, 1), 1.2)
  check_volume("bow", made, 0.5 * 1.2 * 144.0 * 8.0 / 30.0)
}

///|
test "a closed spline beside the axis turns to a ring" {
  let c = (x : Double, y : Double) => v2(20.0 + x, y)
  // an ellipse 5 by 3 as four quarters, whole and as one face
  let w = 0.5.sqrt()
  let quarters : Array[@values.Seg2] = [
    Conic(a=c(5, 0), apex=c(5, 3), b=c(0, 3), w~),
    Conic(a=c(0, 3), apex=c(-5, 3), b=c(-5, 0), w~),
    Conic(a=c(-5, 0), apex=c(-5, -3), b=c(0, -3), w~),
    Conic(a=c(0, -3), apex=c(5, -3), b=c(5, 0), w~),
  ]
  for one in [true, false] {
    for turn in [1.0, -4.0, tau] {
      let made = @primitives.revolve_region(
        xz,
        { outer: { segs: quarters, }, holes: [], },
        v2(0, 0),
        v2(0, 1),
        turn,
        one_curve=(_, _) => one,
      )
      check_volume("\{one} \{turn}", made, 20.0 * turn.abs() * pi * 15.0)
      let caps = if turn == tau { 0 } else { 2 }
      assert_eq(made.brep.faces.length(), caps + (if one { 1 } else { 4 }))
    }
  }
}

///|
test "a conic that is a circle turns to a ball, a straight spline to a cone" {
  let made = turn_about(
    flat_xy,
    [line((0, 0), (5, 0)), corner((5, 0), (5, 5), (0, 5)), line((0, 5), (0, 0))],
    (0, 1),
    tau,
  )
  check_volume("ball", made, 2.0 / 3.0 * pi * 125.0)
  assert_true(surface_kinds(made.brep).contains("sphere"))
  let made = turn_about(
    flat_xy,
    [
      line((0, 0), (3, 0)),
      cubic((3, 0), (2, 2), (1, 4), (0, 6)),
      line((0, 6), (0, 0)),
    ],
    (0, 1),
    tau,
  )
  check_volume("cone", made, pi * 9.0 * 2.0)
  assert_true(surface_kinds(made.brep).contains("cone"))
}

///|
test "a spline that comes back to the axis inside itself is refused" {
  let said = refusal(() => {
    turn_about(
      flat_xy,
      [
        cubic((3, 0), (-1, 4), (-1, 6), (3, 10)),
        line((3, 10), (8, 10)),
        line((8, 10), (8, 0)),
        line((8, 0), (3, 0)),
      ],
      (0, 1),
      tau,
    )
  })
  assert_true(said.contains("touches the revolve axis"), msg=said)
}

///|
test "an arc whose centre lies past the axis turns into a barrel" {
  let (r, c, w) = (50.0, 30.0, 20.0)
  let high = (r * r - w * w).sqrt() - c
  let half = @det.atan2(w, high + c)
  let area = r * r * half - w * (high + c)
  let volume = pi *
    (
      2.0 * (r * r * w - w * w * w / 3.0) -
      2.0 * c * (area + 2.0 * w * (high + c)) +
      2.0 * c * c * w
    )
  let barrel : Array[@values.Seg2] = [
    Line(a=v2(-w, 0.0), b=v2(w, 0.0)),
    Line(a=v2(w, 0.0), b=v2(w, high)),
    Arc(center=v2(0.0, -c), radius=r, start=pi / 2.0 - half, sweep=2.0 * half),
    Line(a=v2(-w, high), b=v2(-w, 0.0)),
  ]
  for turn in [pi / 2.0, pi, tau] {
    check_volume(
      "\{turn}",
      turn_about(flat_xy, barrel, (1, 0), turn),
      volume * turn / tau,
      within=1.0e-9,
    )
  }
}
