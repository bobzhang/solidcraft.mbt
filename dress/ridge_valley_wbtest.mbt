// New in this port, not ported: chamfers along ridges and valleys of one corner in one step. The
// numbers are the ones the SolidCraft app gives for the same designs.

///|
/// A 40 × 30 × 20 block whose half from x = 20 on is only 8 high.
fn stepped() -> @brep.Brep raise {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 20.0)).brep
  let c = @primitives.make_box(v3(20.0, -1.0, 8.0), v3(40.0, 40.0, 30.0)).brep
  guard @boolean.boolean(b, c, Difference).body is Some(made) else {
    fail("no body")
  }
  made
}

///|
/// The block with a quarter of it, x > 20 and y > 10, only 8 high.
fn cornered() -> @brep.Brep raise {
  let b = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 20.0)).brep
  let c = @primitives.make_box(v3(20.0, 10.0, 8.0), v3(40.0, 40.0, 30.0)).brep
  guard @boolean.boolean(b, c, Difference).body is Some(made) else {
    fail("no body")
  }
  made
}

///|
let valley : (Double, Double, Double) = (20.0, 14.0, 8.0)

///|
let floor_end : (Double, Double, Double) = (30.0, 0.0, 8.0)

///|
let wall_end : (Double, Double, Double) = (20.0, 0.0, 14.0)

///|
test "a chamfered valley and ridge at one corner" {
  for
    c in [
      ([valley, floor_end], 1.0, 16805.0, 4691.71067812),
      ([valley, floor_end], 3.0, 16845.0, 4641.13203436),
      ([valley, wall_end], 1.0, 16809.0, 4696.39696962),
      ([valley, wall_end], 3.0, 16881.0, 4655.19090886),
      ([valley, floor_end, (30.0, 30.0, 8.0)], 3.0, 16755.0, 4605.9848481),
    ] {
    let made = chamfer(stepped(), at_points(c.0), c.1)
    measures("\{c.0.length()} at \{c.1}", made.body, c.2, c.3, 1.0e-9)
  }
  // the corner's own face: from the valley's line on the wall to where both lines cross on the
  // floor, to where the ridge's line would meet the wall's edge run on
  let made = chamfer(stepped(), at_points([valley, floor_end]), 3.0)
  // (the app's own counts, the old corner among them)
  assert_eq(made.body.faces.length(), 11)
  assert_eq(made.body.edges.length(), 26)
  assert_eq(made.body.vertices.length(), 17)
  for p in [(20.0, 0.0, 11.0), (23.0, 3.0, 8.0), (20.0, 0.0, 5.0)] {
    let p = v3(p.0, p.1, p.2)
    assert_true(
      made.body.vertices.iter().any(v => (v.point - p).len() < 1.0e-9),
    )
  }
}

///|
test "a valley and a ridge where the third edge is a valley too" {
  // a block on a plate, flush with its side
  let plate = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 8.0)).brep
  let post = @primitives.make_box(v3(10.0, 0.0, 8.0), v3(12.0, 14.0, 10.0)).brep
  guard @boolean.boolean(plate, post, Union).body is Some(b) else {
    fail("no body")
  }
  let made = chamfer(b, at_points([(10.0, 7.0, 8.0), (4.0, 0.0, 8.0)]), 3.0)
  measures("beside a post", made.body, 11298.0, 4006.82337649, 1.0e-9)
}

///|
test "three chamfers at one corner of a stepped block" {
  // f451130: three ridges, on a part that isn't a block
  let ends = [(40.0, 0.0, 4.0), (40.0, 15.0, 8.0), floor_end]
  let made = chamfer(stepped(), at_points(ends), 1.0)
  assert_eq(made.body.faces.length(), 11)
  assert_eq(made.body.edges.length(), 27)
  assert_eq(made.body.vertices.length(), 18)
  let made = chamfer(
    stepped(),
    at_points([valley, floor_end, wall_end]),
    3.0,
  )
  measures("two ridges and a valley", made.body, 16766.25, 4618.72570312, 1.0e-9)
  // the point where the three planes meet
  assert_true(
    made.body.vertices
    .iter()
    .any(v => (v.point - v3(21.5, 4.5, 9.5)).len() < 1.0e-9),
  )
  let inner = [(20.0, 20.0, 8.0), (30.0, 10.0, 8.0), (20.0, 10.0, 14.0)]
  let made = chamfer(cornered(), at_points(inner), 3.0)
  measures("three valleys", made.body, 19413.75, 5120.47949109, 1.0e-9)
  let made = chamfer(
    cornered(),
    at_points([
      ..inner,
      (20.0, 20.0, 20.0),
      (30.0, 10.0, 20.0),
      (30.0, 30.0, 8.0),
      (40.0, 20.0, 8.0),
    ]),
    3.0,
  )
  measures("seven", made.body, 19038.0, 4983.84480452, 1.0e-9)
  assert_eq(made.body.faces.length(), 18)
}
