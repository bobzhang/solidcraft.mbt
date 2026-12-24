// New in this port: which way sewn, rounded and halfway sheets face, told by the volume they
// thicken to. The numbers are the released app's.

///|
/// Strips 10 wide along a spiral, sewn in this order, those of `turned` facing the other way,
/// thickened by 1.
fn sewn_strips(
  order : Array[Int32],
  turned : Array[Int32],
) -> (Double, Array[Int32]) raise {
  let corners = [
    (0.0, 0.0),
    (20.0, 0.0),
    (20.0, 16.0),
    (6.0, 16.0),
    (6.0, 6.0),
    (13.0, 6.0),
  ]
  let strips = order.map(i => {
    let (y0, z0) = corners[i]
    let (y1, z1) = corners[i + 1]
    let long = (y1 - y0).abs() + (z1 - z0).abs()
    let back = turned.contains(i)
    let plane : @values.Plane = {
      origin: p3(if back { 10.0 } else { 0.0 }, y0, z0),
      x: p3(if back { -1.0 } else { 1.0 }, 0.0, 0.0),
      y: p3(0.0, (y1 - y0) / long, (z1 - z0) / long),
    }
    @surfaces.patch(plane, rect(0.0, 0.0, 10.0, long)).body
  })
  let sewn = @surfaces.stitch(strips, 0.01)
  let (volume, _, seen, _) = tuple(@surfaces.thicken(sewn.body, 1.0, false))
  (volume.unwrap(), seen)
}

///|
test "a sewn sheet faces as most of its faces do, or as its first" {
  let check = (order, turned, want : Double) => {
    let (volume, _) = sewn_strips(order, turned)
    assert_true(near(volume, want))
  }
  check([1, 0, 2], [1], 480.0)
  check([2, 1, 0], [2], 480.0)
  check([0, 3, 1, 2, 4], [0, 4], 630.0)
  // as many each way
  let (first, _) = sewn_strips([0, 1], [0])
  let (second, _) = sewn_strips([1, 0], [0])
  assert_true(near(first + second, 720.0) && !near(first, second))
}

///|
/// The volume and counts of the thickened halfway sheet of `body`.
fn halfway_thickened(
  body : @brep.Brep,
  pairs : Array[(@values.Vec3, @values.Vec3)],
) -> (Double, Array[Int32]) raise {
  guard mid(body, pairs, spec(6.0)) is [m] else { fail("one body") }
  let (volume, _, seen, _) = tuple(@surfaces.thicken(m.body, 1.0, false))
  (volume.unwrap(), seen)
}

///|
test "a halfway sheet faces as its first wall says; its round holes are halves" {
  let ell = [
    (0.0, 0.0),
    (40.0, 0.0),
    (40.0, 4.0),
    (4.0, 4.0),
    (4.0, 30.0),
    (0.0, 30.0),
  ]
  let pairs = [
    (p3(20.0, 0.0, 10.0), p3(20.0, 4.0, 10.0)),
    (p3(0.0, 20.0, 10.0), p3(4.0, 20.0, 10.0)),
  ]
  // inside the corner or outside, by how the faces are numbered; the app has 1300 and 1340
  let (volume, _) = halfway_thickened(solid(profile_of(ell), 20.0), pairs)
  let (swapped, _) = halfway_thickened(
    solid(profile_of(ell), 20.0),
    pairs.rev(),
  )
  assert_true(near(volume, 1300.0) || near(volume, 1340.0))
  assert_true(near(swapped, 1300.0) || near(swapped, 1340.0))
  let plate = {
    ..rect(0.0, 0.0, 50.0, 20.0),
    holes: [@values.Loop2::circle(@values.vec2(30.0, 10.0), 2.0)],
  }
  let (volume, seen) = halfway_thickened(solid(plate, 2.0), [
    (p3(25.0, 5.0, 0.0), p3(25.0, 5.0, 2.0)),
  ])
  assert_true(near(volume, 987.433629385641))
  assert_eq(seen, [7, 14, 10])
}

///|
test "a rounded seam faces as the sewn surfaces do" {
  // the second sheet's side decides nothing: what is sewn first does
  let floor = @surfaces.patch(@values.plane_xy, rect(-10.0, -10.0, 10.0, 10.0)).body
  let thick = (back : Bool, swapped : Bool) => {
    let plane : @values.Plane = {
      origin: p3(0.0, 0.0, 0.0),
      x: p3(if back { -1.0 } else { 1.0 }, 0.0, 0.0),
      y: p3(0.0, 0.0, 1.0),
    }
    let wall = @surfaces.patch(plane, rect(-10.0, -10.0, 10.0, 10.0)).body
    let on = p3(0.0, 5.0, 0.0)
    let up = p3(0.0, 0.0, 5.0)
    let made = if swapped {
      @surfaces.round_seam(wall, floor, up, on, 2.0, false)
    } else {
      @surfaces.round_seam(floor, wall, on, up, 2.0, false)
    }
    for m in [made.both, made.first] {
      ignore(tuple(@surfaces.thicken(m.body, 0.5, false)))
    }
    let sewn = @surfaces.thicken(made.sewn.body, 0.5, false)
    let both = @surfaces.thicken(made.both.body, 0.5, false)
    (tuple(sewn).0.unwrap() > 200.0, tuple(both).0.unwrap() > 191.0)
  }
  for x in [(false, false), (false, true), (true, false), (true, true)] {
    let (sewn, both) = thick(x.0, x.1)
    assert_eq(sewn, both)
  }
}

///|
test "a round's end that would lie against the floor beside it, thickened" {
  let floor = @surfaces.patch(@values.plane_xy, rect(-10.5, -5.5, 9.0, 20.0)).body
  let plane : @values.Plane = {
    origin: p3(0.0, 0.0, 0.0),
    x: p3(1.0, 0.0, 0.0),
    y: p3(0.0, 0.0, 1.0),
  }
  let wall = @surfaces.patch(plane, rect(-10.0, -0.5, 7.5, 12.5)).body
  let made = @surfaces.round_seam(
    wall,
    floor,
    p3(0.0, 0.0, 7.5),
    p3(1.5, 5.0, 0.0),
    1.5,
    false,
  )
  let why = try @surfaces.thicken(made.both.body, 0.5, false) catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
  let other = try @surfaces.thicken(made.both.body, -0.5, false) catch {
    e => e.to_string()
  } noraise {
    _ => "made"
  }
  assert_true([why, other].iter().any(w => w.contains("touches itself")))
}
