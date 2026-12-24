// The tests of `cylinder.rs`.

///|
let z_axis : @values.Vec3 = @values.vec3_z

///|
fn radius_band(
  axis : @values.Vec3,
  lo : Double,
  hi : Double,
) -> @geom.RadiusBand {
  { origin: @values.vec3_zero, axis, range: { lo, hi, }, }
}

///|
test "radius band boxes straddling inside and outside" {
  let v = @values.vec3
  let o = @values.vec3_zero
  // About z, [3,4] x [0,0] has radial range [3,4].
  let d = @geom.box_axis_distances(
    o,
    z_axis,
    v(3.0, 0.0, -8.0),
    v(4.0, 0.0, 9.0),
  ).unwrap()
  assert_true(d.lo <= 3.0 && d.lo > 2.9999999999999)
  assert_true(d.hi >= 4.0 && d.hi < 4.0000000000001)
  let one = v(1.0, 1.0, 1.0)
  for
    c in [
      (v(3.0, 0.0, -8.0), v(4.0, 0.0, 9.0), false),
      (-one, one, true), // maximum sqrt(2), inside radius 3.5
      (v(5.0, 0.0, 0.0), v(6.0, 1.0, 1.0), true),
    ] {
    let (lo, hi, rejected) = c
    assert_eq(radius_band(z_axis, 3.4, 3.6).excludes_box(lo, hi), rejected)
  }
  // Equality at either edge of the tolerance band must survive.
  for x in [3.0, 4.0] {
    let p = v(x, 0.0, 0.0)
    assert_false(radius_band(z_axis, 3.0, 4.0).excludes_box(p, p))
  }
}

///|
test "tilted axis box distance encloses hand derived range" {
  let v = @values.vec3
  // The line (t,t,0); points (x,0,0), 2 <= x <= 4, have distance x/sqrt(2).
  let axis = v(1.0, 1.0, 0.0)
  let (lo, hi) = (v(2.0, 0.0, 0.0), v(4.0, 0.0, 0.0))
  let d = @geom.box_axis_distances(@values.vec3_zero, axis, lo, hi).unwrap()
  assert_true(d.lo <= 2.0.sqrt() && d.lo > 2.0.sqrt() - 1.0e-12)
  assert_true(d.hi >= 8.0.sqrt() && d.hi < 8.0.sqrt() + 1.0e-12)
  assert_true(radius_band(axis, 3.9, 4.1).excludes_box(lo, hi))
}

///|
test "radius band uncertain inputs never reject" {
  for x in [0.0, nan, @double.max_value] {
    let axis = @values.vec3(x, x, x)
    assert_false(
      radius_band(axis, 3.9, 4.1).excludes_box(
        @values.vec3_zero,
        @values.vec3(1.0, 1.0, 1.0),
      ),
    )
  }
}

///|
test "a circle's extreme is its radius out along the direction square to its axis" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let x = @values.vec3_x
  let extreme = @geom.circle_extreme
  // A circle of radius 50 round z about (10, 0, 5) reaches x = 60 and x = -40.
  let centre = v(10.0, 0.0, 5.0)
  assert_eq(extreme(centre, z_axis, 50.0, x), Some(v(60.0, 0.0, 5.0)))
  assert_eq(
    extreme(centre, z_axis, 50.0, v(-3.0, 0.0, 0.0)),
    Some(v(-40.0, 0.0, 5.0)),
  )
  // A direction tilted out of the circle's plane keeps only its part in that plane.
  let tilted = extreme(centre, v(0.0, 0.0, 2.0), 50.0, v(0.0, 1.0, 1.0)).unwrap()
  assert_true(tilted.dist(v(10.0, 50.0, 5.0)) < 1.0e-12)
  // Along the axis every point is as far; no length, no radius or not finite: none.
  assert_eq(extreme(centre, z_axis, 50.0, z_axis), None)
  assert_eq(extreme(centre, z_axis, 50.0, o), None)
  assert_eq(extreme(centre, o, 50.0, x), None)
  assert_eq(extreme(centre, z_axis, 0.0, x), None)
  assert_eq(extreme(v(nan, 0.0, 0.0), z_axis, 50.0, x), None)
  assert_eq(extreme(centre, z_axis, inf, x), None)
}

///|
fn on_wall(
  p : @values.Vec3,
  radius : Double,
  start : Double,
  end : Double,
) -> @values.Vec3? {
  @geom.wall_point(p, @values.vec3_zero, z_axis, radius, start, end)
}

///|
test "a point beside the wall lands on it and a rim pick moves in" {
  let v = @values.vec3
  // Radius 2 round z from 0 to 10: a pick at radius 4, height 4, lands at radius 2,
  // height 4.
  assert_eq(on_wall(v(4.0, 0.0, 4.0), 2.0, 0.0, 10.0), Some(v(2.0, 0.0, 4.0)))
  // On the bottom rim (within 1e-3) or past the top: a tenth of at most 1 in from that
  // rim.
  assert_eq(
    on_wall(v(0.0, 4.0, 0.0005), 2.0, 0.0, 10.0),
    Some(v(0.0, 2.0, 0.1)),
  )
  assert_eq(on_wall(v(0.0, 4.0, 12.0), 2.0, 0.0, 10.0), Some(v(0.0, 2.0, 9.9)))
  // A short wall of 0.5: 1% is 0.005, but at most 1e-3; the inset is 0.05.
  assert_eq(on_wall(v(1.0, 0.0, 0.0), 1.0, 0.0, 0.5), Some(v(1.0, 0.0, 0.05)))
}

///|
test "a frame turned from world axes turns back onto them exactly" {
  let v = @values.vec3
  let u = 0.6131
  let (s, c) = @det.sin_cos(u)
  let turned = (a : @values.Vec3, b : @values.Vec3) => {
    @geom.y_turned_back(a.scale(c) + b.scale(s), a.scale(-s) + b.scale(c), u)
  }
  let parts = (p : @values.Vec3) => [p.x, p.y, p.z]
  // The plane's axes `a`, `b`, and the frame turned by `u` from them, as a cylinder's
  // record frame is built: y comes back with no rounding across it.
  for
    ab in [
      (v(1.0, 0.0, 0.0), v(0.0, 1.0, 0.0)),
      (v(-1.0, 0.0, 0.0), v(0.0, 0.0, 1.0)),
      (v(0.0, 1.0, 0.0), v(0.0, 0.0, 1.0)),
      (v(1.0, 0.0, 0.0), v(0.0, -1.0, 0.0)),
    ] {
    let (a, b) = ab
    let back = parts(turned(a, b))
    for i, want in parts(b) {
      if want == 0.0 {
        assert_eq(back[i], 0.0)
      } else {
        assert_true((back[i] - want).abs() <= 2.220446049250313e-16)
      }
    }
  }
  // A frame off the world axes turns back within a rounding of its plane's y.
  let b = v(0.0, 0.0, 1.0)
  let back = parts(turned(v(0.6, 0.8, 0.0), b))
  for i, want in parts(b) {
    assert_true((back[i] - want).abs() <= 1.0e-15)
  }
}

///|
test "a frame on the axis says which way its own axis points" {
  let v = @values.vec3
  let (x, y) = (@values.vec3_x, @values.vec3_y)
  let on = (origin, x, y, off) => {
    @geom.frame_on_axis(origin, x, y, v(2.0, 3.0, -7.0), z_axis, off)
  }
  // On the line through the point along z: its axis x × y along z, y × x against it.
  assert_eq(on(v(2.0, 3.0, 5.0), x, y, 1.0e-9), Some(false))
  assert_eq(on(v(2.0, 3.0, 5.0), y, x, 1.0e-9), Some(true))
  // Beside the line, or its axis (z × y = -x) square to it.
  assert_eq(on(v(2.0, 3.1, 5.0), x, y, 1.0e-9), None)
  assert_eq(on(v(2.0, 3.0, 5.0), z_axis, y, 1.0e-9), None)
  // Within `off` of the line.
  assert_eq(on(v(2.0, 3.0 + 1.0e-7, 5.0), x, y, 1.0e-6), Some(false))
}

///|
test "on the axis or with no wall there is none" {
  let v = @values.vec3
  assert_eq(on_wall(v(0.0, 0.0, 4.0), 2.0, 0.0, 10.0), None)
  let p = v(5.0, 0.0, 4.0)
  assert_eq(on_wall(p, 2.0, 3.0, 3.0), None)
  assert_eq(on_wall(p, 2.0, nan, 3.0), None)
  assert_eq(on_wall(p, 2.0, 0.0, inf), None)
}

///|
test "the half width is the wider side along the reading direction" {
  let p = @values.vec2
  let (c, lo, hi) = (p(1.0, 2.0), p(-3.0, -1.0), p(2.0, 9.0))
  assert_eq(@geom.region_half_width(c, lo, hi, false), 4.0)
  assert_eq(@geom.region_half_width(c, lo, hi, true), 7.0)
}

///|
test "the ring pad covers the sag and stops short of the far side" {
  // r 30, r_in 28, a region 20 wide: the inside falls 30 - sqrt(784 - 400) from the
  // tangent plane.
  let sag = 30.0 - 384.0.sqrt()
  let got = @geom.ring_pad(30.0, 28.0, 20.0, 0.7, 0.2)
  assert_true((got - (0.7 * 2.5 + 2.0 + sag)).abs() < 1.0e-12)
  // Past the ring's inner circle the sag is the whole radius, capped at the far side:
  // r.
  assert_eq(@geom.ring_pad(30.0, 28.0, 29.0, 10.0, 2.0), 30.0)
  // A wide reach is cut at the far side, 30 + sqrt(784 - 100) - 0.2.
  let far = 30.0 + 684.0.sqrt() - 0.2
  let got = @geom.ring_pad(30.0, 28.0, 10.0, 100.0, 0.2)
  assert_true((got - far).abs() < 1.0e-12)
}

///|
test "a hull is boxed by its points' angles and heights" {
  let v = @values.vec3
  let tau = 2.0 * pi
  let hull = (points : Array[@values.Vec3], near) => {
    @geom.hull_round_axis(
      points, @values.vec3_zero, z_axis, @values.vec3_x, @values.vec3_y, near,
    )
  }
  let quarter = pi / 2.0
  // Points at 0, 45 and 90 degrees round z, heights 1 to 3: the wedge from 0 to a
  // quarter.
  let pts = [v(2.0, 0.0, 1.0), v(3.0, 3.0, 3.0), v(0.0, 5.0, 2.0)]
  let b = hull(pts, 0.0).unwrap()
  assert_true(b.0.abs() < 1.0e-15 && (b.1 - quarter).abs() < 1.0e-15)
  assert_true(b.2 == 1.0 && b.3 == 3.0)
  // Taken on the turn about `near`: a whole turn on, the box is a turn on.
  let c = hull(pts, tau).unwrap()
  assert_true((c.0 - tau).abs() < 1.0e-12)
  assert_true((c.1 - tau - quarter).abs() < 1.0e-12)
  // Across the angle pi: one wedge about pi, not split there.
  let d = hull([v(-1.0, 0.1, 0.0), v(-1.0, -0.1, 0.0)], pi).unwrap()
  assert_true(d.0 < pi && d.1 > pi && d.1 - d.0 < 0.3)
  // A wedge of a half turn or more, a point on the axis, no points or a NaN: no box.
  let x = v(1.0, 0.0, 0.0)
  assert_eq(hull([x, -x], 0.0), None)
  assert_eq(hull([x, v(0.0, 0.0, 4.0)], 0.0), None)
  assert_eq(hull([], 0.0), None)
  assert_eq(hull([v(nan, 1.0, 0.0)], 0.0), None)
  assert_eq(hull(pts, inf), None)
}

///|
/// New: the functions the original's tests leave out.
test "a cylinder's generator, station, normals and quarter radials" {
  let v = @values.vec3
  let origin = v(1.0, 2.0, 3.0)
  assert_eq(
    @geom.cylinder_generator(origin, z_axis, 4.0, @values.vec3_x),
    (v(5.0, 2.0, 3.0), v(0.0, 1.0, 0.0)),
  )
  assert_eq(@geom.cylinder_station(v(9.0, 9.0, 8.0), origin, z_axis), 5.0)
  let wall = v(5.0, 2.0, 7.0)
  assert_eq(@geom.towards_axis(wall, origin, z_axis), v(-4.0, 0.0, 0.0))
  assert_true(@geom.inward_normal(wall, origin, z_axis, v(-1.0, 0.0, 0.0)))
  assert_false(@geom.inward_normal(wall, origin, z_axis, v(1.0, 0.0, 0.0)))
  for axis in [z_axis, @values.vec3_x, v(0.6, 0.0, 0.8)] {
    let (a, b, c, d) = @geom.quarter_radials(axis, 3.0)
    for r in [a, b, c, d] {
      assert_true((r.dist(@values.vec3_zero) - 3.0).abs() < 1.0e-14)
      assert_true(r.dot(axis).abs() < 1.0e-14)
    }
    assert_true(a.dot(b).abs() < 1.0e-14)
    assert_true((a + c).dist(b + d) < 1.0e-14)
  }
}
