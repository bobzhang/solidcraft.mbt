// `rigid.rs` has no unit tests of its own (its one doc test shows that a `Rigid2`
// cannot be written field by field, which `pub struct` keeps). These are new.

///|
test "a plane motion, its inverse and what follows it" {
  let p = @values.vec2
  let from = p(1.0, 2.0)
  let m = @geom.Rigid2::onto(from, p(2.0, 0.0), p(5.0, 5.0), p(0.0, 3.0)).unwrap()
  assert_eq(m.point(from), p(5.0, 5.0))
  assert_eq(m.vector(p(1.0, 0.0)), p(0.0, 1.0))
  assert_eq(m.angle(), pi / 2.0)
  assert_eq(@geom.Rigid2::onto(from, p(0.0, 0.0), from, from), None)
  let turn = @geom.Rigid2::turn(0.7).then_shift(p(3.0, -4.0))
  let both = m.then(turn)
  let q = p(-7.0, 11.0)
  assert_true(both.point(q).dist(turn.point(m.point(q))) < 1.0e-14)
  assert_true(both.inverse().point(both.point(q)).dist(q) < 1.0e-14)
  assert_eq(
    @geom.rigid2_identity.then(@geom.Rigid2::shifted(q)).point(from),
    q + from,
  )
  assert_eq(
    @geom.Rigid2::along_unit(p(0.6, 0.8), q).point(p(5.0, 0.0)),
    p(3.0, 4.0) + q,
  )
}

///|
test "every kind of segment moves" {
  let p = @values.vec2
  let m = @geom.Rigid2::along_unit(p(0.0, 1.0), p(10.0, 0.0))
  let (a, b, c, d) = (p(1.0, 0.0), p(0.0, 1.0), p(2.0, 3.0), p(-1.0, 4.0))
  let l : @values.Loop2 = {
    segs: [
      Line(a~, b~),
      Arc(center=a, radius=2.0, start=0.25, sweep=-1.0),
      Cubic(p0=a, p1=b, p2=c, p3=d),
      Conic(a~, apex=b, b=c, w=0.5),
      Bezier([a, b, c, d, a]),
    ],
  }
  let (a, b, c, d) = (p(10.0, 1.0), p(9.0, 0.0), p(7.0, 2.0), p(6.0, -1.0))
  let moved : @values.Loop2 = {
    segs: [
      Line(a~, b~),
      Arc(center=a, radius=2.0, start=0.25 + pi / 2.0, sweep=-1.0),
      Cubic(p0=a, p1=b, p2=c, p3=d),
      Conic(a~, apex=b, b=c, w=0.5),
      Bezier([a, b, c, d, a]),
    ],
  }
  assert_eq(m.loop2(l), moved)
  assert_eq(m.region({ outer: l, holes: [l], }), {
    outer: moved,
    holes: [moved],
  })
}

///|
test "a space motion, its inverse and what follows it" {
  let v = @values.vec3
  let origin = v(1.0, 2.0, 3.0)
  let f = @geom.Rigid3::frame(origin, @values.vec3_y, @values.vec3_z).unwrap()
  assert_eq(f.z, @values.vec3_x)
  assert_eq(f.point(@values.vec3_zero), origin)
  assert_eq(f.point(v(5.0, 6.0, 7.0)), v(8.0, 7.0, 9.0))
  assert_eq(f.inverse().point(v(8.0, 7.0, 9.0)), v(5.0, 6.0, 7.0))
  assert_eq(f.then(f.inverse()), @geom.rigid3_identity)
  // A third of a turn about (1, 1, 1).
  assert_true(
    (@geom.rigid3_identity.angle_to(f) - 2.0 * pi / 3.0).abs() < 1.0e-15,
  )
  let y = @values.vec3_y
  assert_eq(@geom.Rigid3::frame(origin, y, y), None)
  assert_eq(@geom.Rigid3::frame(origin, y.scale(2.0), @values.vec3_z), None)
  let back : @geom.Rigid3 = @json.from_json(ToJson::to_json(f))
  assert_eq(back, f)
}
