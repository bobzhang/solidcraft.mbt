// New in this port, not ported: rounds and chamfers of a block's foot past the edges of its plate,
// with the numbers SolidCraft 1.0.1's own app gives for the same designs.

///|
fn block_on_a_plate(
  plate : (Double, Double),
  corner : (Double, Double),
) -> @brep.Brep raise {
  let (x, y) = corner
  combined(
    a_box((0.0, 0.0, 0.0), (plate.0, plate.1, 10.0)),
    a_box((x, y, 10.0), (10.0, 10.0, 9.0)),
    Union,
  ).0
}

///|
/// The four edges of its foot, that nearest y = 0 first.
fn its_foot(x : Double, y : Double) -> Array[(Double, Double, Double)] {
  [
    (x + 5.0, y, 10.0),
    (x + 5.0, y + 10.0, 10.0),
    (x, y + 5.0, 10.0),
    (x + 10.0, y + 5.0, 10.0),
  ]
}

///|
test "the round of a block's foot past the edges of its plate" {
  for
    case in (
      [
        (
          "one edge",
          (40.0, 30.0),
          (15.0, 0.4),
          (12950.570233139, 4129.45376288),
          (15, 35, 22),
        ),
        (
          "an edge it just passes",
          (40.0, 30.0),
          (15.0, 2.2),
          (12959.615838335, 4120.87254403),
          (15, 35, 22),
        ),
        (
          "a corner",
          (40.0, 30.0),
          (1.5, 1.0),
          (12955.534160877, 4127.87499419),
          (15, 35, 22),
        ),
        (
          "two edges across",
          (40.0, 13.0),
          (15.0, 1.5),
          (6157.7292768924, 2425.51473985),
          (16, 38, 24),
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
    let (name, plate, at, sizes, counts) = case
    let made = fillet(
        block_on_a_plate(plate, at),
        at_points(its_foot(at.0, at.1)),
        2.5,
      ).body
    as_the_app(name, made, sizes, counts)
  }
}

///|
test "the round of a rounded block's foot past the edges of its plate" {
  let rounded = (x : Double, y : Double, r : Double) => {
    let up : Array[(Double, Double, Double)] = []
    for a in [x, x + 10.0] {
      for b in [y, y + 10.0] {
        up.push((a, b, 14.0))
      }
    }
    fillet(block_on_a_plate((40.0, 30.0), (x, y)), at_points(up), r).body
  }
  as_the_app(
    "an edge",
    fillet(
      rounded(15.0, 1.5, 2.0),
      at_points([(20.0, 1.5, 10.0)]),
      2.5,
      tangent_chain=true,
    ).body,
    (12922.264864274, 4094.24893758),
    (23, 55, 34),
  )
  as_the_app(
    "a corner",
    fillet(
      rounded(1.5, 1.5, 3.0),
      at_points([(6.5, 1.5, 10.0)]),
      2.5,
      tangent_chain=true,
    ).body,
    (12880.981650088, 4081.66214619),
    (24, 58, 36),
  )
}

///|
test "the round of a block's foot past its plate's edge and a hole" {
  let plate = combined(
      a_box((0.0, 0.0, 0.0), (45.0, 26.0, 8.0)),
      a_box((22.635, 18.88, 8.0), (13.0, 6.0, 6.0)),
      Union,
    ).0
  let body = combined(plate, pin(2.0, 10.0, 29.135, 15.42, -1.0), Difference).0
  let foot = at_points([
    (29.135, 18.88, 8.0),
    (29.135, 24.88, 8.0),
    (22.635, 21.88, 8.0),
    (35.635, 21.88, 8.0),
  ])
  as_the_app(
    "a hole",
    fillet(body, foot, 2.0).body,
    (9762.195457792619, 3751.8765759578764),
    (16, 41, 26),
  )
}

///|
test "a chamfer of a block's foot past its plate's edge, and what isn't built there" {
  let body = block_on_a_plate((40.0, 30.0), (15.0, 1.5))
  let foot = its_foot(15.0, 1.5)
  as_the_app(
    "one edge",
    chamfer(body, at_points([foot[0]]), 2.5).body,
    (12926.25, 4156.46320344),
    (12, 30, 20),
  )
  // SolidCraft's own app refuses these
  let refused = (f : () -> Dressed raise) => {
    try f() catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  guard refused(() => chamfer(body, at_points(foot), 2.5)) else {
    fail("a chamfer all round")
  }
  guard refused(() => fillet(body, at_points([foot[0], foot[2]]), 2.5)) else {
    fail("two edges that meet at a corner")
  }
}
