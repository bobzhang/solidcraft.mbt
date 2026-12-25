// New in this port, not ported: blends of a boss's foot past the edge of its plate, and of a rim as
// large as its disc, with the numbers SolidCraft 1.0.1's own app gives for the same designs.

///|
fn on_a_plate(
  plate : (Double, Double),
  pins : Array[(Double, Double, Double, Double)],
) -> @brep.Brep raise {
  let mut body = a_box((0.0, 0.0, 0.0), (plate.0, plate.1, 10.0))
  for p in pins {
    let (x, y, r, h) = p
    body = combined(body, pin(r, h, x, y, 10.0), Union).0
  }
  body
}

///|
fn as_the_app(
  name : String,
  made : @brep.Brep,
  sizes : (Double, Double),
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  measures(name, made, sizes.0, sizes.1, 1.0e-7)
  let got = counted(made)
  guard got == counts else {
    fail("\{name}: \{got.0} \{got.1} \{got.2} faces, edges, corners")
  }
  made.validate_built()
}

///|
test "the round of a boss's foot past the edges of its plate" {
  for
    case in (
      [
        (
          "one edge",
          (40.0, 30.0),
          (20.0, 6.5),
          (12989.089984956, 4146.77266892),
          (9, 18, 12),
        ),
        (
          "two edges",
          (40.0, 13.0),
          (20.0, 6.5),
          (6188.8591774482, 2447.48363182),
          (10, 21, 14),
        ),
        (
          "beside a corner",
          (40.0, 30.0),
          (5.5, 5.5),
          (12983.960449914, 4153.15415634),
          (10, 21, 14),
        ),
        (
          "over a corner",
          (40.0, 30.0),
          (5.2, 5.2),
          (12980.338197025, 4155.7891114),
          (9, 18, 12),
        ),
        (
          "three edges",
          (13.0, 40.0),
          (6.5, 6.5),
          (6188.6283699408, 2448.19459472),
          (11, 24, 16),
        ),
      ] :
      Array[
        (
          String,
          (Double, Double),
          (Double, Double),
          (Double, Double),
          (Int32, Int32, Int32),
        ),
      ]) {
    let (name, plate, (x, y), sizes, counts) = case
    let body = on_a_plate(plate, [(x, y, 5.0, 12.0)])
    let made = fillet(body, at_points([(x - 5.0, y, 10.0)]), 2.5).body
    as_the_app(name, made, sizes, counts)
  }
}

///|
test "the blend of a boss's foot past a hole, a step and another boss" {
  let one = on_a_plate((40.0, 30.0), [(20.0, 15.0, 5.0, 12.0)])
  let foot = at_points([(15.0, 15.0, 10.0)])
  let holed = combined(one, pin(3.0, 12.0, 28.8, 15.0, -1.0), Difference).0
  as_the_app(
    "a hole",
    fillet(holed, foot, 1.5).body,
    (12675.860613142, 4289.97971345),
    (10, 21, 14),
  )
  let blind = combined(one, pin(3.0, 12.0, 28.8, 15.0, 6.0), Difference).0
  as_the_app(
    "a blind hole",
    fillet(blind, foot, 1.5).body,
    (12845.506616436, 4233.43104569),
    (11, 21, 14),
  )
  let stepped = combined(
      a_box((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)),
      a_box((-1.0, 0.0, 6.0), (50.0, 5.0, 10.0)),
      Difference,
    ).0
  let stepped = combined(stepped, pin(5.0, 12.0, 20.0, 11.5, 10.0), Union).0
  as_the_app(
    "a step",
    fillet(stepped, at_points([(15.0, 11.5, 10.0)]), 2.5).body,
    (12189.089984956, 4106.77266892),
    (11, 24, 16),
  )
  let two = on_a_plate((40.0, 30.0), [
    (14.0, 15.0, 5.0, 12.0),
    (25.5, 15.0, 5.0, 9.0),
  ])
  as_the_app(
    "another boss",
    fillet(two, at_points([(9.0, 15.0, 10.0)]), 2.0).body,
    (13678.697073971, 4434.42325989),
    (11, 23, 15),
  )
  let beside = on_a_plate((40.0, 30.0), [(20.0, 6.5, 5.0, 12.0)])
  let foot = at_points([(15.0, 6.5, 10.0)])
  let tube = combined(beside, pin(4.0, 20.0, 20.0, 6.5, 5.0), Difference).0
  as_the_app(
    "a hollow boss",
    fillet(tube, foot, 2.5).body,
    (12134.576783179, 4574.02926981),
    (11, 21, 14),
  )
  as_the_app(
    "a chamfer",
    chamfer(beside, foot, 2.5).body,
    (13055.019639329, 4141.93779831),
    (9, 20, 13),
  )
  // SolidCraft's own app refuses a round higher than the boss
  let low = on_a_plate((40.0, 30.0), [(20.0, 6.5, 5.0, 2.0)])
  let high = try fillet(low, foot, 2.5) catch {
    _ => false
  } noraise {
    _ => true
  }
  guard !high else { fail("a round higher than its boss") }
}

///|
test "a rim blended as far as the middle of its disc" {
  let post = on_a_plate((40.0, 30.0), [(20.0, 15.0, 5.0, 12.0)])
  let top = at_points([(15.0, 15.0, 22.0)])
  as_the_app(
    "a round",
    fillet(post, top, 5.0).body,
    (12811.578102177, 4098.45130209),
    (8, 16, 11),
  )
  as_the_app(
    "a chamfer",
    chamfer(post, top, 5.0).body,
    (12680.678408278, 4052.44374287),
    (8, 17, 12),
  )
  let holed = combined(
      a_box((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)),
      pin(5.0, 7.0, 20.0, 15.0, 4.0),
      Difference,
    ).0
  as_the_app(
    "a hole's floor",
    fillet(holed, at_points([(15.0, 15.0, 4.0)]), 5.0).body,
    (11659.660795861, 3909.95574288),
    (8, 16, 11),
  )
  let over = try fillet(post, top, 5.5) catch {
    _ => false
  } noraise {
    _ => true
  }
  guard !over else { fail("a round larger than its disc") }
}
