// From the tests of `crates/feature-contact`.

///|
const TOUCH : Double = 1.0e-6

///|
fn rect(x : Double, y : Double, w : Double, h : Double) -> Array[@values.Seg2] {
  let v = @values.vec2
  @values.Loop2::polygon([v(x, y), v(x + w, y), v(x + w, y + h), v(x, y + h)]).segs
}

///|
fn circle(x : Double, y : Double, r : Double) -> Array[@values.Seg2] {
  @values.Loop2::circle(@values.vec2(x, y), r).segs
}

///|
fn layer(loops : Array[Array[@values.Seg2]]) -> Layer {
  Layer::new(0.0, 1.0, material_left(loops))
}

///|
fn says(a : Layer, b : Layer, touch~ : Double = TOUCH) -> Bool? raise {
  let found = overlap(a, b, touch)
  // The other way round.
  assert_true(overlap(b, a, touch) == found)
  found
}

///|
test "crossing outlines share area and touching ones do not" {
  let bar = (x : Double, y : Double) => layer([rect(x, y, 10.0, 4.0)])
  let disc = (x : Double, y : Double) => layer([circle(x, y, 2.0)])
  let still = bar(0.0, 0.0)
  for
    t in [
      (10.0, 0.0, false),
      (10.0, 1.0, false),
      (3.0, 4.0, false),
      (10.0, 4.0, false),
      (0.0, 0.0, true),
      (3.0, 0.0, true),
      (9.999, 0.0, true),
      (9.99995, 1.0, true),
      (9.999999, 1.0, false),
      (10.000001, 1.0, false),
    ] {
    assert_true(says(still, bar(t.0, t.1)) == Some(t.2))
  }
  for depth in [3.0e-5, 1.0e-4, 1.0e-3, 0.1, 1.0, 2.0] {
    assert_true(says(still, disc(5.0, -2.0 + depth)) == Some(true))
    assert_true(says(still, disc(5.0, -2.0 - depth)) == Some(false))
    let k = 0.7071067811865476 * (2.0 - depth)
    assert_true(says(still, disc(-k, -k)) == Some(true))
  }
  for depth in [0.0, 1.0e-9, 1.0e-6, 1.0e-5] {
    assert_true(says(still, disc(5.0, -2.0 + depth)) == Some(false))
  }
  // A pin in its hole: touching the wall, into it, and filling it.
  let plate = layer([rect(0.0, 0.0, 10.0, 4.0), circle(5.0, 2.0, 1.0)])
  let pin = (r : Double, x : Double) => layer([circle(5.0 + x, 2.0, r)])
  assert_true(says(plate, pin(0.9, 0.1)) == Some(false))
  assert_true(says(plate, pin(0.9, 0.1001)) == Some(true))
  assert_true(says(plate, pin(1.0, 0.0)) == Some(false))
}

///|
test "a pin a touch wider than its bore is no overlap" {
  let touch = 1.0e-6 * 33.0.sqrt()
  let plate = layer([rect(0.0, 0.0, 4.0, 4.0), circle(2.0, 2.0, 0.5)])
  for t in [(0.50001, false), (0.50005, true), (0.49999, false)] {
    assert_true(
      says(plate, layer([circle(2.0, 2.0, t.0)]), touch~) == Some(t.1),
    )
  }
}

///|
test "parts in several pieces are decided piece by piece" {
  let pieces = layer([
    rect(0.0, 0.0, 40.0, 40.0),
    rect(5.0, 5.0, 30.0, 30.0),
    circle(20.0, 20.0, 5.0),
    rect(50.0, 0.0, 10.0, 40.0),
  ])
  for
    t in [
      (6.0, 6.0, 5.0, 28.0, false),
      (18.0, 18.0, 4.0, 4.0, true),
      (14.0, 14.0, 12.0, 12.0, true),
      (24.0, 19.0, 4.0, 2.0, true),
      (25.1, 19.0, 4.0, 2.0, false),
      (41.0, 0.0, 8.0, 40.0, false),
      (41.0, 0.0, 9.1, 40.0, true),
      (52.0, 10.0, 2.0, 2.0, true),
      (-5.0, -5.0, 80.0, 60.0, true),
    ] {
    let (x, y, w, h, hit) = t
    assert_true(says(pieces, layer([rect(x, y, w, h)])) == Some(hit))
  }
}
