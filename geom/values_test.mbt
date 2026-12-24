///|
test "a unit vector has length one" {
  let v = @values.vec3
  let d = v(0.0, 3.0, 4.0).unit().unwrap()
  assert_eq(d.vec(), v(0.0, 0.6, 0.8))
  assert_eq(d.scale(5.0), v(0.0, 3.0, 4.0))
  assert_eq((-d).vec(), v(0.0, -0.6, -0.8))
  assert_eq(d.dot(@values.vec3_z), 0.8)
  assert_eq(@geom.unit_z.cross(@geom.unit_x.vec()), @values.vec3_y)
  assert_eq(@values.vec3_x.dot(d.vec()), 0.0)
  assert_eq(@values.vec3_x + d.vec(), v(1.0, 0.6, 0.8))
  let off = d.vec() - @geom.unit_z.vec()
  assert_true(@geom.Vec3Geom::dist(off, v(0.0, 0.6, -0.2)) < 1.0e-15)
}

///|
test "no length, no unit vector" {
  assert_eq(@values.vec3_zero.unit(), None)
  assert_eq(@values.vec3(nan, 0.0, 1.0).unit(), None)
  assert_eq(@values.vec3(inf, 0.0, 0.0).unit(), None)
}

///|
/// The unit vector is the vector maths' normalisation to the bit, over lengths
/// from far below `EPS` to far above 1, every sign, and the special values.
test "the unit vector is the vector normalisation bit for bit" {
  let next = xorshift(0x9e3779b97f4a7c15UL)
  let values = [
    0.0, -0.0, 1.0, -1.0, 1.0e-9, 1.0000000001e-9, nan, inf, min_positive, 1.0e300,
  ]
  for _ in 0..<20000 {
    let mantissa = (next() >> 11).to_double() / (1UL << 53).to_double() - 0.5
    let exponent = (next() % 40UL).to_int() - 20
    values.push(mantissa * @det.powi(10.0, exponent))
  }
  fn bits(v : @values.Vec3?) -> (UInt64, UInt64, UInt64)? {
    v.map(v => {
      (
        v.x.reinterpret_as_uint64(),
        v.y.reinterpret_as_uint64(),
        v.z.reinterpret_as_uint64(),
      )
    })
  }

  for i in 2..<values.length() {
    let v = @values.vec3(values[i - 2], values[i - 1], values[i])
    assert_eq(
      bits(@geom.UnitVec3::new(v).map(u => u.vec())),
      bits(v.normalized()),
    )
  }
  let v = @values.vec3(0.0, 0.6, 0.8)
  assert_eq(@geom.UnitVec3::from_unit(v).map(u => u.vec()), Some(v))
}

///|
test "half space clearance preserves contact and requires every margin" {
  // A 3 by 4 box has diagonal 5, so the size margin is 6e-9.
  let b : @geom.Aabb3 = {
    min: @values.vec3_zero,
    max: @values.vec3(3.0, 4.0, 0.0),
  }
  let small = Some((1.0e-10, 1.0e-10))
  assert_eq(b.half_space_side((-3.0, 0.0), None), Some(false))
  assert_eq(b.half_space_side((0.0, 3.0), None), Some(true))
  assert_eq(b.half_space_side((-1.0, 1.0), None), None)
  assert_eq(b.half_space_side((-3.0, 0.0), small), None)
  assert_eq(b.half_space_side((-3.0, -5.0e-9), small), None)
  assert_eq(b.half_space_side((-3.0, -7.0e-9), small), Some(false))
  assert_eq(b.half_space_side((7.0e-9, 3.0), small), Some(true))
  for margins in [(0.1, 0.2), (0.2, 0.1)] {
    assert_eq(b.half_space_side((-3.0, -0.2), Some(margins)), None)
    assert_eq(b.half_space_side((-3.0, -0.3), Some(margins)), Some(false))
  }
  for bad in [0.0, -1.0, inf, nan] {
    assert_eq(b.half_space_side((-3.0, -1.0), Some((bad, 0.1))), None)
    assert_eq(b.half_space_side((-3.0, -1.0), Some((0.1, bad))), None)
  }
  assert_eq(b.half_space_side((-1.0, -3.0), small), None)
  assert_eq(b.half_space_side((nan, -1.0), small), None)
  assert_eq(@geom.aabb3_empty.half_space_side((-3.0, -1.0), small), None)
}

///|
/// A unit box turned a quarter turn about z and moved by (10, 0, 0): its
/// image's box is [9, 10] x [0, 1] x [0, 1], from the corners alone. An empty
/// box stays empty.
test "the image of a box is the box of its corners' images" {
  let b = @geom.aabb3_empty
    .add(@values.vec3(0.0, 0.0, 0.0))
    .add(@values.vec3(1.0, 1.0, 1.0))
  let turned = b.image_bounds(p => @values.vec3(10.0 - p.y, p.x, p.z))
  assert_eq(turned.min, @values.vec3(9.0, 0.0, 0.0))
  assert_eq(turned.max, @values.vec3(10.0, 1.0, 1.0))
  assert_true(@geom.aabb3_empty.image_bounds(p => p).is_empty())
}

///|
/// The doc examples of `distance_to` and `distance_to_box`.
test "distances from a box" {
  let a : @geom.Aabb3 = {
    min: @values.vec3_zero,
    max: @values.vec3(1.0, 1.0, 1.0),
  }
  assert_eq(a.distance_to(@values.vec3(0.5, 0.5, 1.0)), 0.0)
  assert_eq(a.distance_to(@values.vec3(4.0, 5.0, 0.5)), 5.0)
  assert_eq(@geom.aabb3_empty.distance_to(@values.vec3_zero), inf)
  let b : @geom.Aabb3 = {
    min: @values.vec3(4.0, 5.0, 0.5),
    max: @values.vec3(6.0, 6.0, 2.0),
  }
  assert_eq(a.distance_to_box(b), 5.0)
  assert_eq(a.distance_to_box(a), 0.0)
}

///|
/// Not in the original: the parts no original unit test here reaches, and json.
test "box and unit vector odds and ends" {
  let a : @geom.Aabb3 = {
    min: @values.vec3_zero,
    max: @values.vec3(1.0, 1.0, 1.0),
  }
  let beside : @geom.Aabb3 = {
    min: @values.vec3(0.9, 0.0, 0.0),
    max: @values.vec3(2.0, 1.0, 1.0),
  }
  assert_true(a.may_penetrate(beside, 0.05))
  assert_false(a.may_penetrate(beside, 0.2))
  let out = a.inflated_outward(0.5)
  assert_eq(out.min.x, @numerics.next_down(-0.5))
  assert_eq(out.max.z, @numerics.next_up(1.5))
  assert_eq(a.inflated_outward(0.0), a)
  assert_eq(a.intersection(beside).size(), @values.vec3(1.0 - 0.9, 1.0, 1.0))
  assert_true(a.meets(beside) && a.contains(a.center()))
  assert_eq(a.union(@geom.aabb3_empty), a)
  json_inspect(a, content={ "min": [0, 0, 0], "max": [1, 1, 1] })
  let back : @geom.Aabb3 = @json.from_json({
    "min": [0, 0, 0],
    "max": [1, 1, 1],
  })
  assert_eq(back, a)
  json_inspect(@geom.unit_y, content=[0, 1, 0])
  let u : @geom.UnitVec3 = @json.from_json([0, 3, 4])
  assert_eq(u.vec(), @values.vec3(0.0, 0.6, 0.8))
  let none : @geom.UnitVec3? = Some(@json.from_json([0, 0, 0])) catch {
    _ => None
  }
  assert_eq(none, None)
}
