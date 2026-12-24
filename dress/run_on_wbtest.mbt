// New in this port: blends of upright edges that run on through the blends made round their ends
// before, against the numbers of SolidCraft's own bodies for the same features.

///|
/// 40 x 30 x 20, the top chamfered, then one upright edge chamfered or rounded, however large.
test "an upright edge under a chamfered top" {
  let edge = at_points([(0.0, 0.0, 10.0)])
  let top = (d : Double) => {
    chamfer(block_of(40.0, 30.0, 20.0), at_points(rim_top), d).body
  }
  let bevelled = chamfer(top(3.0), edge, 2.5)
  measures("chamfer", bevelled.body, 23351.5729167, 4908.82737566, 1.0e-10)
  assert_eq(bevelled.faces.iter().filter(f => f is Blend(..)).count(), 1)
  for
    c in [
      (3.0, 2.0, 23391.2523576, 4923.01903546),
      (3.0, 6.0, 23270.4863028, 4882.26480488),
      (1.0, 4.0, 23864.8600549, 5077.91175139),
    ] {
    let (d, r, volume, area) = c
    let made = fillet(top(d), edge, r)
    measures("\{d} \{r}", made.body, volume, area, 1.0e-10)
  }
}

///|
/// The same with the top rounded: a chamfer's plane cuts on through both rounds.
test "a chamfer under a rounded top" {
  let top = fillet(block_of(40.0, 30.0, 20.0), at_points(rim_top), 3.0).body
  let made = chamfer(top, at_points([(0.0, 0.0, 10.0)]), 2.5)
  measures("plane", made.body, 23682.4764201, 4983.31834332, 1.0e-10)
}

///|
/// Four edges round a rectangle at one height, by their middles.
fn square_ring(
  x : (Double, Double),
  y : (Double, Double),
  z : Double,
) -> EdgePicks {
  let (a, b) = x
  let (c, d) = y
  at_points([
    (0.5 * (a + b), c, z),
    (b, 0.5 * (c + d), z),
    (0.5 * (a + b), d, z),
    (a, 0.5 * (c + d), z),
  ])
}

///|
/// A cylinder of radius 1 through everything at (x, y).
fn bore(x : Double, y : Double) -> @brep.Brep raise {
  @primitives.make_cylinder(v3(x, y, -5.0), v3(0.0, 0.0, 1.0), 1.0, 30.0).brep
}

///|
/// 60 x 50 x 20, its top rounded, then a hole, then one upright edge: the hole ends what the
/// rounds have to do with each other, and the last one runs on through the two at its end.
test "an upright edge's round after a hole" {
  let block = block_of(60.0, 50.0, 20.0)
  let edge = at_points([(0.0, 0.0, 8.0)])
  let hole = bore(30.0, 25.0)
  for
    c in [
      (1.0, 1.0, 59886.1809091, 10415.7772298),
      (1.0, 4.0, 59822.7801262, 10385.4366878),
      (3.0, 0.5, 59521.673036, 10227.17579),
      (3.0, 3.0, 59487.59266, 10205.0041909),
    ] {
    let (t, r, volume, area) = c
    let top = fillet(block, square_ring((0.0, 60.0), (0.0, 50.0), 20.0), t).body
    let body = less(top, hole)
    let made = fillet(body, edge, r)
    measures("\{t} \{r}", made.body, volume, area, 1.0e-9)
    assert_eq(made.faces.iter().filter(f => f is Blend(..)).count(), 1)
  }
}

///|
/// A pocket of 24 x 14 x 10 in it, its rim or its floor rounded, a hole beside it, then a corner
/// of the pocket: the round stops square to the edge under the rim, and runs on into the floor's.
test "a pocket's corner after a hole" {
  let pocket = less(
    block_of(60.0, 50.0, 20.0),
    @primitives.make_box(v3(18.0, 18.0, 10.0), v3(24.0, 14.0, 15.0)).brep,
  )
  let edge = at_points([(18.0, 18.0, 14.0)])
  let hole = bore(8.0, 8.0)
  for
    c in [
      (20.0, 1.0, 1.0, 56562.4063425, 11243.4645792),
      (20.0, 2.0, 4.0, 56536.3303728, 11202.6725274),
      (20.0, 3.0, 0.5, 56420.4020472, 11185.117206),
      (10.0, 1.0, 4.0, 56626.3172094, 11231.2774224),
      (10.0, 2.0, 1.0, 56641.172262, 11208.3384198),
      (10.0, 3.0, 3.0, 56729.3054883, 11167.159121),
    ] {
    let (z, t, r, volume, area) = c
    let ring = fillet(pocket, square_ring((18.0, 42.0), (18.0, 32.0), z), t).body
    let made = fillet(less(ring, hole), edge, r)
    measures("\{z} \{t} \{r}", made.body, volume, area, 1.0e-9)
    let ends = made.faces.iter().filter(f => f is Corner(_)).count()
    assert_eq(ends, if z == 20.0 { 1 } else { 0 })
  }
}

///|
/// The upright edge between a rounded top and a rounded bottom, after a hole: from twice their
/// radius on it is built, and shorter ones, most of which the original refuses, are not.
test "a short upright edge between rounds that something came after" {
  let body = (long : Double) => {
    let h = 4.0 + long
    let one = fillet(
        block_of(60.0, 50.0, h),
        square_ring((0.0, 60.0), (0.0, 50.0), h),
        2.0,
      ).body
    let two = fillet(one, square_ring((0.0, 60.0), (0.0, 50.0), 0.0), 2.0).body
    less(two, bore(30.0, 25.0))
  }
  let short = body(3.0)
  let edge = at_points([(0.0, 0.0, 3.5)])
  assert_true(outcome(() => fillet(short, edge, 3.0)).has_prefix("not covered"))
  let made = fillet(body(5.0), edge, 3.0)
  assert_eq(made.faces.iter().filter(f => f is Blend(..)).count(), 1)
}

///|
/// The same edges with those they run on into: past the end of each the ball rolls on along the
/// crease between the two earlier rounds until that closes.
test "a round that goes on along the crease between two earlier ones" {
  let edge = at_points([(0.0, 0.0, 8.0)])
  let hole = bore(30.0, 25.0)
  for
    c in [
      (1.0, 0.5, 59889.2850816, 10420.0833539),
      (2.0, 1.0, 59747.2452769, 10319.625543),
      (3.0, 2.0, 59506.332224, 10213.2997989),
      (3.0, 3.0, 59485.9135931, 10203.3251241),
    ] {
    let (t, r, volume, area) = c
    let block = block_of(60.0, 50.0, 20.0)
    let top = fillet(block, square_ring((0.0, 60.0), (0.0, 50.0), 20.0), t).body
    let made = fillet(less(top, hole), edge, r, tangent_chain=true)
    measures("block \{t} \{r}", made.body, volume, area, 1.0e-10)
    assert_eq(made.faces.iter().filter(f => f is Blend(..)).count(), 2)
  }
  let pocket = less(
    block_of(60.0, 50.0, 20.0),
    @primitives.make_box(v3(18.0, 18.0, 10.0), v3(24.0, 14.0, 15.0)).brep,
  )
  let edge = at_points([(18.0, 18.0, 14.0)])
  let hole = bore(8.0, 8.0)
  for
    c in [
      (20.0, 1.0, 2.0, 56568.6784945, 11238.837708),
      (20.0, 2.0, 4.0, 56540.1535917, 11199.6163748),
      (20.0, 3.0, 0.5, 56420.502467, 11184.6976432),
      (10.0, 1.0, 0.5, 56593.6120432, 11244.1420022),
      (10.0, 3.0, 2.0, 56721.2960162, 11169.0166739),
      (10.0, 3.0, 3.0, 56730.9845552, 11165.4800541),
    ] {
    let (z, t, r, volume, area) = c
    let ring = fillet(pocket, square_ring((18.0, 42.0), (18.0, 32.0), z), t).body
    let made = fillet(less(ring, hole), edge, r, tangent_chain=true)
    measures("pocket \{z} \{t} \{r}", made.body, volume, area, 1.0e-10)
  }
  // larger than the rounds it rolls between, or than its centre's path is bent
  for c in [(10.0, 2.0, 3.0), (20.0, 1.0, 3.0)] {
    let (z, t, r) = c
    let ring = fillet(pocket, square_ring((18.0, 42.0), (18.0, 32.0), z), t).body
    let body = less(ring, hole)
    let made = outcome(() => fillet(body, edge, r, tangent_chain=true))
    assert_true(made.has_prefix("not covered"))
  }
}
