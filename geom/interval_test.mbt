///|
test "rounded box length encloses a component crossing zero" {
  let vector : @geom.Box3 = {
    x: @geom.Ivl::new(-4.0, 2.0),
    y: @geom.Ivl::point(3.0),
    z: @geom.Ivl::point(0.0),
  }
  let squared = vector.norm_squared()
  assert_true(squared.lo > 8.9 && squared.lo <= 9.0)
  assert_true(squared.hi >= 25.0 && squared.hi < 25.1)
  let length = vector.norm()
  assert_true(length.lo <= 3.0 && length.hi >= 5.0)
}

///|
test "triangle bounds keep tiny crossings and reject parallel misses" {
  let v = @values.vec3
  let vertices = (v(0.0, 0.0, 1.0), v(1.0e-12, 0.0, 1.0), v(0.0, 1.0e-12, 1.0))
  let up = v(0.0, 0.0, 1.0)
  let meets = o => @geom.ray_meets_triangle_bounds(vertices, o, up)
  assert_true(meets(v(1.0e-13, 1.0e-13, 0.0)))
  assert_false(meets(v(1.0e-11, 1.0e-13, 0.0)))
  assert_false(meets(v(1.0e-13, 1.0e-13, 2.0)))
}

///|
/// Not in the original here (solidcore pins `Interval` against the code it came
/// from): each operation's ends by hand.
test "interval operations round one ulp outward and keep exact identities" {
  let up = @numerics.next_up
  let down = @numerics.next_down
  let a : @geom.Interval = { lo: 1.0, hi: 2.0, }
  let b : @geom.Interval = { lo: -3.0, hi: 0.5, }
  assert_eq(a.add(b), { lo: down(-2.0), hi: up(2.5), })
  assert_eq(a.sub(b), { lo: down(0.5), hi: up(5.0), })
  assert_eq(a.mul(b), { lo: down(-6.0), hi: up(1.0), })
  assert_eq(b.div(a), { lo: down(-3.0), hi: up(0.5), })
  assert_eq(a.div(b), @geom.interval_whole)
  assert_eq(a.add(@geom.interval_zero), a)
  assert_eq(a.scale(1.0), a)
  assert_eq(a.scale(-1.0), { lo: -2.0, hi: -1.0, })
  let third = @geom.Interval::point(0.3)
  assert_eq(third.sub(third), @geom.interval_zero)
  assert_eq(b.square(), { lo: 0.0, hi: up(9.0), })
  assert_eq(b.sqrt(), @geom.interval_whole)
  assert_eq(a.sqrt(), { lo: down(1.0), hi: up(2.0.sqrt()), })
  assert_eq(a.hull(b), { lo: -3.0, hi: 2.0, })
  assert_eq(a.intersect(b), None)
  assert_eq(a.intersect({ lo: 1.5, hi: 9.0, }), Some({ lo: 1.5, hi: 2.0, }))
  assert_eq(a.midpoint(), 1.5)
  assert_eq(a.mul(@geom.interval_whole), @geom.interval_whole)
}
