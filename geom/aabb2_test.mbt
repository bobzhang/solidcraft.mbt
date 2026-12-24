///|
fn box(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> @geom.Aabb2 {
  { min: { x: x0, y: y0, }, max: { x: x1, y: y1, }, }
}

///|
/// A point's distance from a box: 0 inside and on the sides, straight across
/// beside a side, to the corner off a corner; +∞ from an empty box or for a
/// point that is not finite.
test "a point's distance from a box is to its nearest point" {
  let p = @values.vec2
  let b = box(0.0, 0.0, 4.0, 2.0)
  assert_eq(b.distance_to(p(1.0, 1.0)), 0.0, msg="inside")
  assert_eq(b.distance_to(p(4.0, 2.0)), 0.0, msg="on a corner")
  assert_eq(b.distance_to(p(6.0, 1.0)), 2.0, msg="beside a side")
  assert_eq(b.distance_to(p(-1.0, 1.0)), 1.0, msg="beside the other side")
  assert_eq(b.distance_to(p(7.0, 6.0)), 5.0, msg="off a corner")
  assert_eq(@geom.aabb2_empty.distance_to(@values.vec2_zero), inf)
  let inverted = box(1.0, 0.0, 0.0, 1.0)
  assert_eq(
    inverted.distance_to(p(0.5, 0.5)),
    inf,
    msg="a box with its corners crossed holds nothing",
  )
  assert_eq(b.distance_to(p(nan, 0.0)), inf)
  assert_eq(b.distance_to(p(inf, 0.0)), inf)
}

///|
test "a box from points holds them and grows" {
  let p = @values.vec2
  let empty = @geom.aabb2_empty
  let b = @geom.Aabb2::from_iter(
    [p(1.0, 2.0), p(-1.0, 0.0), p(inf, 0.0)].iter(),
  )
  assert_eq(b, box(-1.0, 0.0, 1.0, 2.0), msg="the infinite point is skipped")
  assert_true(
    b.contains(p(0.0, 1.0)) &&
    !b.contains(p(0.0, 3.0)) &&
    !b.contains(p(nan, 1.0)),
  )
  assert_true(b.inflated(1.0).contains(p(0.0, 3.0)))
  assert_true(
    empty.inflated(1.0e9).is_empty() && !empty.contains(@values.vec2_zero),
  )
  let far = box(2.0, 0.0, 3.0, 1.0)
  assert_true(!b.meets(far) && b.inflated(1.0).meets(far) && !b.meets(empty))
  let beside = box(1.0, 0.0, 2.0, 2.0)
  assert_true(
    b.meets(beside) && !b.overlaps(beside),
    msg="an edge shared is no overlap",
  )
  assert_true(
    b.inflated(0.5).overlaps(beside) && !b.overlaps(empty) && !empty.overlaps(b),
  )
  assert_eq(b.union(far).max, p(3.0, 2.0))
  assert_eq(b.relative(p(0.0, 1.0)), p(0.5, 0.5))
}

///|
test "a centred box shrinks evenly to fit and never grows" {
  let p = @values.vec2
  let at = p(10.0, 20.0)
  assert_eq(
    @geom.Aabb2::centred_within(at, p(4.0, 2.0), p(100.0, 100.0)),
    Some(box(8.0, 19.0, 12.0, 21.0)),
    msg="a box that fits keeps its size",
  )
  assert_eq(
    @geom.Aabb2::centred_within(at, p(400.0, 100.0), p(200.0, 200.0)),
    Some(box(-90.0, -5.0, 110.0, 45.0)),
    msg="the tighter side sets one scale for both",
  )
  for
    c in [
      (@values.vec2_zero, p(1.0, 1.0)),
      (p(-1.0, 1.0), p(1.0, 1.0)),
      (p(1.0, 1.0), p(0.0, 1.0)),
      (p(nan, 1.0), p(1.0, 1.0)),
      (p(1.0, 1.0), p(inf, 1.0)),
      (p(@double.max_value, 1.0), p(min_positive, 1.0)),
    ] {
    let (size, limit) = c
    assert_eq(@geom.Aabb2::centred_within(at, size, limit), None)
  }
  assert_eq(
    @geom.Aabb2::centred_within(p(nan, 0.0), p(1.0, 1.0), p(1.0, 1.0)),
    None,
  )
}

///|
/// Not in the original (`box2.rs` has no tests; `deny_unknown_fields` is
/// serde's).
test "box2 and json" {
  let p = @values.vec2
  let b = @geom.Box2::from_iter([p(1.0, 2.0), p(-2.0, 6.0), p(nan, 9.0)].iter())
  assert_eq(b, { min: p(-2.0, 2.0), max: p(1.0, 6.0), })
  assert_eq(b.diagonal(), 5.0)
  assert_eq(@geom.box2_empty.diagonal(), 0.0)
  assert_true(@geom.box2_empty.inflated(5.0).is_empty())
  assert_eq(b.union(@geom.box2_empty), b)
  assert_true(b.meets(b.inflated(1.0)) && !b.meets(@geom.box2_empty))
  let back : @geom.Aabb2 = @json.from_json({ "min": [1, 2], "max": [3, 4] })
  assert_eq(back, box(1.0, 2.0, 3.0, 4.0))
  let odd : @geom.Aabb2? = Some(
    @json.from_json({ "min": [1, 2], "max": [3, 4], "mid": 1 }),
  ) catch {
    _ => None
  }
  assert_eq(odd, None)
}
