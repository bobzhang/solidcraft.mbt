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
  let made = chamfer(stepped(), at_points([valley, floor_end, wall_end]), 3.0)
  measures(
    "two ridges and a valley",
    made.body,
    16766.25,
    4618.72570312,
    1.0e-9,
  )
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
    at_points(
      [
        ..inner,
        (20.0, 20.0, 20.0),
        (30.0, 10.0, 20.0),
        (30.0, 30.0, 8.0),
        (40.0, 20.0, 8.0),
      ],
    ),
    3.0,
  )
  measures("seven", made.body, 19038.0, 4983.84480452, 1.0e-9)
  assert_eq(made.body.faces.length(), 18)
}

///|
fn round_measures(
  name : String,
  made : Dressed,
  volume : Double,
  area : Double,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  // the app's own patch is fitted to a tolerance
  measures(name, made.body, volume, area, 3.0e-7)
  let b = made.body
  let own = (b.faces.length(), b.edges.length(), b.vertices.length())
  assert_true(own == counts)
}

///|
test "a rounded valley and ridge at one corner" {
  let ends = [valley, floor_end]
  round_measures(
    "1",
    fillet(stepped(), at_points(ends), 1.0),
    16802.14773875,
    4698.90828471,
    (11, 26, 17),
  )
  let made = fillet(stepped(), at_points(ends), 3.0)
  round_measures("3", made, 16819.360636814, 4658.93557234, (11, 26, 17))
  // along its sides the corner's patch is tangent to both rounds and to the front
  let draft = Draft::reading(made.body)
  let mut seen = 0
  for f in draft.faces {
    guard f.surface is Spline(..) else { continue }
    seen += 1
    for k in 1..<8 {
      let s = k.to_double() / 8.0
      let normal = (u, v) => {
        let (_, a, b) = surface_at(f.surface, u, v)
        unit_of(a.cross(b))
      }
      let front = normal(1.0, s)
      assert_true(front.cross(v3(0.0, 1.0, 0.0)).len() < 2.0e-3)
      let (p, _, _) = surface_at(f.surface, 0.0, s)
      let out = unit_of(v3(p.x - 23.0, 0.0, p.z - 11.0))
      assert_true(normal(0.0, s).cross(out).len() < 2.0e-3)
      let (p, _, _) = surface_at(f.surface, s, 0.0)
      let out = unit_of(v3(0.0, p.y - 3.0, p.z - 5.0))
      assert_true(normal(s, 0.0).cross(out).len() < 2.0e-3)
    }
  }
  assert_eq(seen, 1)
  // the ridge up the wall instead of the one along the floor
  round_measures(
    "wall",
    fillet(stepped(), at_points([valley, wall_end]), 3.0),
    16834.811969044,
    4669.2364605,
    (11, 26, 17),
  )
}

///|
test "three rounds at one corner, one the other way" {
  let made = fillet(stepped(), at_points([valley, floor_end, wall_end]), 3.0)
  round_measures(
    "two ridges and a valley",
    made,
    16796.591077649,
    4642.82691841,
    (12, 28, 18),
  )
  // each face made from its own edge, the corner's piece from the corner
  assert_eq(made.faces.iter().filter(f => f is Blend(..)).count(), 3)
  assert_eq(made.faces.iter().filter(f => f is Corner(_)).count(), 1)
  let inner = [(20.0, 20.0, 8.0), (30.0, 10.0, 8.0), (20.0, 10.0, 14.0)]
  let made = fillet(
    cornered(),
    at_points(
      [
        ..inner,
        (20.0, 20.0, 20.0),
        (30.0, 10.0, 20.0),
        (30.0, 30.0, 8.0),
        (40.0, 20.0, 8.0),
      ],
    ),
    3.0,
  )
  round_measures("seven", made, 19144.535774434, 5034.84630839, (20, 46, 28))
}

///|
test "the cubic through values and slopes" {
  // a cubic comes back as itself, its weights add up and its flux through a plane is the area's
  let p = (t : Double) => v3(t, t * t, t * t * t - 2.0 * t)
  let n = PATCH_SPANS
  let line = patch_line(
    Array::makei(n + 1, k => p(k.to_double() / n.to_double())),
    v3(1.0, 0.0, -2.0),
    v3(1.0, 2.0, 1.0),
  )
  let knots = patch_knots()
  for t in [0.003, 0.02, 0.4, 0.71, 0.995] {
    let k = (t * n.to_double()).to_int() + 3
    let (w, d) = cubic_weights(knots, k, t)
    let mut at_t = v3(0.0, 0.0, 0.0)
    let mut slope = v3(0.0, 0.0, 0.0)
    for r in 0..<4 {
      at_t = at_t + line[k - 3 + r].scale(w[r])
      slope = slope + line[k - 3 + r].scale(d[r])
    }
    assert_true((at_t - p(t)).len() < 1.0e-13)
    assert_true((slope - v3(1.0, 2.0 * t, 3.0 * t * t - 2.0)).len() < 1.0e-11)
  }
  // a net's own places are its knots' means
  let mean = (i : Int32) => (knots[i + 1] + knots[i + 2] + knots[i + 3]) / 3.0
  let net = Array::makei(n + 3, i => {
    Array::makei(n + 3, j => v3(3.0 * mean(i), 2.0 * mean(j), 5.0))
  })
  let flux = patch_flux(net, v3(0.0, 0.0, 1.0))
  // (the sum of 65,536 terms, each rounded)
  assert_true((flux - 24.0).abs() < 1.0e-9)
}
