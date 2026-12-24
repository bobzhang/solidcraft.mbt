// The tests of `helix.rs`.

///|
test "a helix is made to a millionth of its largest size at least 1e 6" {
  for
    c in [
      ((40.0, 10.0, 10.0), 40.0e-6),
      ((5.0, 20.0, 30.0), 30.0e-6),
      ((0.5, 0.2, 0.2), 1.0e-6),
    ] {
    let ((h, r0, r1), want) = c
    assert_true((@geom.helix_tolerance(h, r0, r1) - want).abs() <= 1.0e-18)
  }
}

///|
/// A cylinder of radius 10 about Z through the origin, its face from z = 0 to z = 30.
fn round_face() -> @geom.HelixAsk {
  {
    surface: @geom.RoundSurface::cylinder(
      @values.vec3_zero, @values.vec3_z, 10.0,
    ),
    extent: (0.0, 30.0),
    input: Turns,
    turns: 3.0,
    pitch: 5.0,
    start: Angle(0.0),
    end: Angle(0.0),
    clockwise: true,
  }
}

///|
fn helix_near(a : Double, b : Double) -> Bool {
  let most = if a.abs() > b.abs() { a.abs() } else { b.abs() }
  (a - b).abs() <= 1.0e-9 * (1.0 + most)
}

///|
fn helix_near3(a : @values.Vec3, b : @values.Vec3) -> Bool {
  helix_near(a.x, b.x) && helix_near(a.y, b.y) && helix_near(a.z, b.z)
}

///|
fn refusal(ask : @geom.HelixAsk) -> @geom.HelixRefusal? {
  try @geom.place_helix(ask) catch {
    e => Some(e)
  } noraise {
    _ => None
  }
}

///|
test "the reference is the least aligned world axis" {
  // Z: X and Y tie, X is first.
  assert_eq(@geom.angle_reference(@values.vec3_z), Some(@values.vec3_x))
  // X: Y and Z tie, Y is first.
  assert_eq(@geom.angle_reference(@values.vec3_x), Some(@values.vec3_y))
  assert_eq(@geom.angle_reference(@values.vec3_zero), None)
}

///|
test "the extent is the least and most along the axis" {
  let v = @values.vec3
  let pts = [v(10.0, 0.0, 4.0), v(0.0, 10.0, -2.0), v(-10.0, 0.0, 7.0)]
  assert_eq(
    @geom.axial_extent(v(0.0, 0.0, 1.0), @values.vec3_z, pts),
    Some((-3.0, 6.0)),
  )
  assert_eq(@geom.axial_extent(@values.vec3_zero, @values.vec3_z, []), None)
}

///|
test "turns over the face give the pitch" {
  // 3 whole turns from 0 deg back to 0 deg over the 30 mm face: pitch 10.
  let h = @geom.place_helix(round_face())
  assert_true(helix_near(h.turns, 3.0))
  assert_true(helix_near(h.height, 30.0))
  assert_true(helix_near(h.pitch, 10.0))
  assert_true(helix_near(h.radius_start, 10.0))
  assert_true(helix_near(h.radius_end, 10.0))
  assert_true(helix_near3(h.start, @values.vec3(10.0, 0.0, 0.0)))
  assert_true(helix_near3(h.end, @values.vec3(10.0, 0.0, 30.0)))
  assert_true(h.right_handed)
}

///|
test "the end angle sets the part of a turn" {
  // Clockwise seen from below looking up is anticlockwise about +Z seen from above: from
  // 0 deg to 90 deg is a quarter turn, so 3 turns asked become 3.25.
  let ask = { ..round_face(), end: Angle(90.0), }
  let h = @geom.place_helix(ask)
  assert_true(helix_near(h.turns, 3.25))
  assert_true(helix_near3(h.end, @values.vec3(0.0, 10.0, 30.0)))
  // The other way round it is three quarters of a turn: 2.75 is nearest 3.
  let h = @geom.place_helix({ ..ask, clockwise: false, })
  assert_true(helix_near(h.turns, 2.75))
  assert_false(h.right_handed)
}

///|
test "a whole turn end never gives no turns" {
  let ask = { ..round_face(), turns: 0.2, }
  assert_true(helix_near(@geom.place_helix(ask).turns, 1.0))
  let ask = { ..ask, end: Angle(180.0), }
  assert_true(helix_near(@geom.place_helix(ask).turns, 0.5))
}

///|
test "the start angle turns the frame" {
  let ask = { ..round_face(), start: Angle(90.0), end: Angle(90.0), }
  let h = @geom.place_helix(ask)
  assert_true(helix_near3(h.start, @values.vec3(0.0, 10.0, 0.0)))
  let (x, t) = (h.matrix.x, h.matrix.t)
  assert_true(helix_near3(@values.vec3(x.x, x.y, x.z), @values.vec3_y))
  assert_true(helix_near3(@values.vec3(t.x, t.y, t.z), @values.vec3_zero))
}

///|
test "pitch to an angle stays on the face" {
  // 30 mm at pitch 7 is 4.29 turns: 4 whole turns stay on the face, 28 mm high.
  let ask : @geom.HelixAsk = { ..round_face(), input: Pitch, pitch: 7.0, }
  let h = @geom.place_helix(ask)
  assert_true(helix_near(h.turns, 4.0))
  assert_true(helix_near(h.height, 28.0) && helix_near(h.pitch, 7.0))
  // A pitch longer than the face: even one whole turn back to 0 deg rises past it.
  let ask = { ..ask, pitch: 40.0, }
  assert_eq(refusal(ask), Some(PitchPastFace))
  // A half turn to 180 deg at pitch 40 rises 20 mm and still fits.
  let h = @geom.place_helix({ ..ask, end: Angle(180.0), })
  assert_true(helix_near(h.turns, 0.5) && helix_near(h.height, 20.0))
}

///|
test "a wide or steep helix does not run past the face either" {
  // How far past the face a pitch may reach does not grow with the radius or the pitch:
  // 30.5 mm of rise on a 30 mm face is refused on a cylinder 1e9 mm wide, and for a
  // billionth of a turn at a pitch of 3.05e10 mm.
  let of_radius = radius => {
    @geom.RoundSurface::cylinder(@values.vec3_zero, @values.vec3_z, radius)
  }
  let ask : @geom.HelixAsk = { ..round_face(), input: Pitch, }
  assert_eq(
    refusal({ ..ask, surface: of_radius(1.0e9), pitch: 30.5, }),
    Some(PitchPastFace),
  )
  assert_eq(
    refusal({ ..ask, pitch: 3.05e10, end: Angle(360.0e-9 * 1.001), }),
    Some(PitchPastFace),
  )
  // A pitch of the face's own height makes its one turn, wherever the face is and
  // however wide: the extent's rounding does not refuse it.
  for c in [(10.0, 0.0), (1.0e6, 0.1), (10.0, 1.0e6 + 0.1)] {
    let (radius, low) = c
    let h = @geom.place_helix({
      ..ask,
      surface: of_radius(radius),
      extent: (low, low + 30.0),
      pitch: 30.0,
    })
    assert_true(helix_near(h.turns, 1.0) && helix_near(h.height, 30.0))
  }
}

///|
test "pitch to a point passes through it" {
  // From (10,0,0) to (0,10,20): a quarter turn and whole turns; 20 / 6 = 3.33 turns is
  // nearest 3.25, so the pitch becomes 20 / 3.25.
  let to = @values.vec3(0.0, 10.0, 20.0)
  let h = @geom.place_helix({
    ..round_face(),
    input: Pitch,
    pitch: 6.0,
    end: Point(to),
  })
  assert_true(helix_near(h.turns, 3.25) && helix_near(h.height, 20.0))
  assert_true(helix_near(h.pitch, 20.0 / 3.25))
  assert_true(helix_near3(h.end, to))
}

///|
test "turns and pitch set the height" {
  let ask : @geom.HelixAsk = {
    ..round_face(),
    input: TurnsAndPitch,
    turns: 2.0,
    pitch: 4.0,
  }
  let h = @geom.place_helix(ask)
  assert_true(helix_near(h.height, 8.0) && helix_near(h.turns, 2.0))
  assert_eq(
    refusal({ ..ask, end: Point(@values.vec3(10.0, 0.0, 8.0)), }),
    Some(EndPointWithTurnsAndPitch),
  )
}

///|
test "a start point near the top runs down" {
  // Start at the top rim: the far end of the face is the bottom, so it runs down 30 mm.
  let h = @geom.place_helix({
    ..round_face(),
    start: Point(@values.vec3(10.0, 0.0, 30.0)),
  })
  assert_true(helix_near(h.height, 30.0))
  assert_true(helix_near(h.matrix.z.z, -1.0))
  assert_true(helix_near3(h.end, @values.vec3(10.0, 0.0, 0.0)))
}

///|
test "a cone grows its radius with height" {
  // Apex at the origin, half-angle 45 deg: the radius is the height. Face from 10 to 20.
  let ask = {
    ..round_face(),
    surface: @geom.RoundSurface::cone(
      @values.vec3_zero,
      @values.vec3_z,
      to_radians(45.0),
    ),
    extent: (10.0, 20.0),
  }
  let h = @geom.place_helix(ask)
  assert_true(helix_near(h.radius_start, 10.0))
  assert_true(helix_near(h.radius_end, 20.0) && helix_near(h.height, 10.0))
  // A face down to the apex: the helix would reach it.
  assert_eq(refusal({ ..ask, extent: (0.0, 20.0), }), Some(Apex))
}

///|
test "a helix of hostile numbers is refused" {
  let ask = round_face()
  let v = @values.vec3
  assert_eq(refusal({ ..ask, turns: nan, }), Some(Turns))
  assert_eq(refusal({ ..ask, turns: 1.0e9, }), Some(Turns))
  assert_eq(refusal({ ..ask, input: Pitch, pitch: -1.0, }), Some(Pitch))
  assert_eq(
    refusal({ ..ask, start: Point(v(0.0, 0.0, 5.0)), }),
    Some(PointOnAxis),
  )
  assert_eq(refusal({ ..ask, end: Angle(inf), }), Some(Angle))
  assert_eq(
    refusal({
      ..ask,
      start: Point(v(10.0, 0.0, 5.0)),
      end: Point(v(0.0, 10.0, 5.0)),
    }),
    Some(NoHeight),
  )
  let flat = { ..ask.surface, axis: @values.vec3_zero, }
  assert_eq(refusal({ ..ask, surface: flat, }), Some(Surface))
}
