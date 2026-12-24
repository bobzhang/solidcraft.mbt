// The tests of crates/feature-frames/src/tube_cope.rs, by their names.

///|
let cope_x : @values.Vec3 = @values.vec3(1.0, 0.0, 0.0)

///|
let cope_y : @values.Vec3 = @values.vec3(0.0, 1.0, 0.0)

///|
let cope_z : @values.Vec3 = @values.vec3(0.0, 0.0, 1.0)

///|
/// The start of a straight 200 mm tube along +X from the origin, section x = +Y.
fn cope_start() -> @frame.Terminal raise {
  @frame.terminal_at(@values.vec3_zero, cope_y, cope_z, 200.0, false)
}

///|
/// A mate along +Y through the origin, 300 long, from y = -150.
fn cope_mate(radius : Double) -> @frame.Mate {
  {
    origin: @values.vec3(0.0, -150.0, 0.0),
    axis: cope_y,
    radius,
    length: 300.0,
    coped_start: 0.0,
    coped_end: 0.0,
  }
}

///|
test "a_path_end_turns_its_section_round_into_the_stock" {
  let t = @frame.terminal_at(
    @values.vec3(5.0, 0.0, 0.0),
    cope_y,
    cope_z,
    10.0,
    true,
  )
  assert_true(t.axis == -cope_x && t.x == cope_y && t.y == -cope_z)
  let bad = Some(
    @frame.terminal_at(@values.vec3_zero, cope_y, cope_y, 10.0, false),
  ) catch {
    _ => None
  }
  assert_true(bad is None)
}

///|
test "a_square_mate_reaches_its_radius_in_and_spans_the_tube_along_itself" {
  // c = 0, sine = 1: depth = R; along = 150, so the joint spans 150 -/+ r on the mate.
  let fit = cope_start().fit(20.0, cope_mate(30.0), [])
  assert_true(
    fit == Ok({ origin: @values.vec3(0.0, -150.0, 0.0), depth: 30.0, }),
  )
  let coped = { ..cope_mate(30.0), coped_start: 130.0, }
  assert_true(cope_start().fit(20.0, coped, []) == Err(MateCope))
  let coped = { ..coped, coped_start: 129.0, }
  assert_true(cope_start().fit(20.0, coped, []) is Ok(_))
}

///|
test "refusals_carry_what_failed" {
  let off = { ..cope_mate(30.0), origin: @values.vec3(20.0, -150.0, 0.0), }
  assert_true(cope_start().fit(20.0, off, []) == Err(OffAxis(20.0)))
  assert_true(
    cope_start().fit(20.0, cope_mate(15.0), []) ==
    Err(Smaller(mate_diameter=30.0, tube_diameter=40.0)),
  )
  let along = {
    ..cope_mate(30.0),
    axis: cope_x,
    origin: @values.vec3(-150.0, 0.0, 0.0),
  }
  assert_true(cope_start().fit(20.0, along, []) is Err(Parallel(_)))
  let others = [
    @frame.line_box(
      @values.vec3(0.0, 100.0, 0.0),
      @values.vec3(10.0, 100.0, 0.0),
      20.0,
    ),
  ]
  assert_true(
    cope_start().fit(20.0, cope_mate(30.0), others) == Err(MeetsOther),
  )
}

///|
test "equal_square_tubes_unwrap_to_r_times_abs_cos" {
  // R = r, c = 0: the exit station is |w| = r*|cos(theta)|. L = r, so with tolerance 0.05 the step is
  // 0.05/20 and n = ceil(2*pi/0.0025) = 2514.
  guard cope_start().template(20.0, [(cope_y, 20.0)], 20.0, 0.0, 0.05, 65536)
    is Ok(t) else {
    fail("refused")
  }
  assert_eq(t.points.length(), 2515)
  for i, p in t.points {
    let theta = @values.TAU * (i % 2514).to_double() / 2514.0
    assert_true((p.1 - 20.0 * @det.cos(theta).abs()).abs() < 1.0e-9)
  }
  assert_true((t.circumference - 20.0 * @values.TAU).abs() < 1.0e-12)
  assert_true(t.seam_direction == cope_y)
}

///|
test "a_tight_tolerance_refuses_the_template" {
  // without the half about cancelling
  let start = cope_start()
  let mates = [(cope_y, 20.0)]
  assert_true(
    start.template(20.0, mates, 20.0, 0.0, 1.0e-6, 65536) ==
    Err(TooManySegments),
  )
  assert_true(
    start.template(20.0, mates, 10.0, 0.0, 0.05, 65536) == Err(OutsideDepth),
  )
}

///|
test "a_mate_axis_a_hair_off_unit_length_is_rescaled_before_the_cut" {
  // A mate axis 1e-8 short of unit length, nearly along the tube (sine 0.0014), from `-axis` so its
  // axis passes through the endpoint. Unnormalised, the cut's depth comes out as 7.1067 and its station
  // at radial +Y as 7.0707; with the axis rescaled both are `(R + c*r)/sine = 7.1428536` for equal radii
  // 0.005.
  let axis = @values.vec3(0.99999901, 0.0014, 0.0)
  let m : @frame.Mate = {
    origin: -axis,
    axis,
    radius: 0.005,
    length: 20.0,
    coped_start: 0.0,
    coped_end: 0.0,
  }
  assert_true(
    (axis.len() - 1.0).abs() <= 1.0e-8 && (axis.len() - 1.0).abs() > 9.0e-9,
  )
  let n = axis.scale(1.0 / axis.len())
  let sine = (1.0 - n.x * n.x).sqrt()
  let exact = (0.005 + n.x * 0.005) / sine
  assert_true((exact - 7.14285357).abs() < 1.0e-8)
  // The terminal is 7.12 long: the true cut reaches past it.
  let zero = @values.vec3_zero
  let t = @frame.terminal_at(zero, cope_y, cope_z, 7.12, false)
  assert_true(t.fit(0.005, m, []) == Err(PastTerminal))
  // Long enough, the fit's depth is the normalised one.
  let t = @frame.terminal_at(zero, cope_y, cope_z, 7.2, false)
  guard t.fit(0.005, m, []) is Ok(f) else { fail("refused") }
  assert_true((f.depth - exact).abs() < 1.0e-9)
  // The template's first point is the seam at radial +Y (the end's x): the same station.
  guard t.template(0.005, [(axis, 0.005)], f.depth, 0.0, 0.01, 65536) is Ok(tpl) else {
    fail("refused")
  }
  assert_true((tpl.points[0].1 - exact).abs() < 1.0e-9)
  assert_true((tpl.outer_diameter - 0.01).abs() < 1.0e-15)
}

///|
test "end_cuts_cross_when_they_meet_within_the_clearance" {
  // Separated, touching and overlapping cuts on a 100 mm straight.
  assert_true(!@frame.ends_cross(30.0, 40.0, 100.0))
  assert_true(@frame.ends_cross(50.0, 50.0, 100.0))
  assert_true(@frame.ends_cross(50.0, 50.0 - 1.0e-5 / 2.0, 100.0))
  assert_true(@frame.ends_cross(60.0, 50.0, 100.0))
  assert_true(@frame.ends_cross(@double.not_a_number, 0.0, 100.0))
  assert_true(@frame.ends_cross(0.0, 0.0, @double.infinity))
}
