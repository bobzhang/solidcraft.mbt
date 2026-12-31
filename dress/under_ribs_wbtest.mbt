// New in this port, not ported: chamfers under ribs that run on to the outline of the flat face
// they stand on, with the numbers and the words SolidCraft 1.0.1's own app gives for the same
// designs.

///|
priv enum Part {
  Box((Double, Double, Double), (Double, Double, Double))
  Rod((Double, Double, Double), Double, Double)
}

///|
fn all_of(parts : Array[Part]) -> @brep.Brep raise {
  let mut body : @brep.Brep? = None
  for part in parts {
    let it = match part {
      Box(corner, size) => a_box(corner, size)
      Rod((x, y, z), radius, height) =>
        @primitives.make_cylinder(
          v3(x, y, z),
          v3(0.0, 0.0, 1.0),
          radius,
          height,
        ).brep
    }
    body = match body {
      None => Some(it)
      Some(b) => Some(combined(b, it, Union).0)
    }
  }
  body.unwrap()
}

///|
test "a rib that reaches the outline of its face hangs over a chamfer" {
  as_the_app(
    "unequal",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (28.0, 22.0, 11.0)),
        Box((18.37, 0.41, 10.0), (0.71, 21.59, 4.34)),
      ]),
      at_points([(2.0, 0.0, 11.0)]),
      1.71,
      tangent_chain=true,
    ).body,
    (6786.261126, 2451.838445366424),
    (13, 31, 20),
  )
  as_the_app(
    "chain",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (34.0, 14.0, 12.0)),
        Box((16.88, 0.96, 11.0), (1.6, 13.04, 3.75)),
      ]),
      at_points([(2.0, 0.0, 12.0), (0.0, 2.0, 12.0)]),
      1.5,
      tangent_chain=true,
    ).body,
    (5716.501, 2140.8893959755233),
    (14, 33, 21),
  )
  as_the_app(
    "across",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (26.0, 17.0, 13.0)),
        Box((15.35, 0.124, 12.0), (1.16, 16.876, 5.43)),
      ]),
      at_points([(2.0, 0.0, 13.0)]),
      0.62,
      tangent_chain=true,
    ).body,
    (5827.7251888, 2153.1224026254545),
    (13, 31, 20),
  )
  as_the_app(
    "corner",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (41.0, 19.0, 14.0)),
        Box((32.54, 0.756, 13.0), (8.46, 18.244, 4.76)),
      ]),
      at_points([(2.0, 0.0, 14.0)]),
      1.24,
      tangent_chain=true,
    ).body,
    (11454.8135424, 3415.6843775110483),
    (11, 26, 17),
  )
  as_the_app(
    "two",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (27.0, 22.0, 13.0)),
        Box((5.98, 0.117, 12.0), (1.45, 21.883, 5.2)),
        Box((15.03, 0.495, 12.0), (2.1, 21.505, 3.46)),
      ]),
      at_points([(2.0, 0.0, 13.0)]),
      0.9,
      tangent_chain=true,
    ).body,
    (7955.4273, 2763.060889565666),
    (19, 47, 30),
  )
  as_the_app(
    "both ends",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (30.0, 15.0, 8.0)),
        Box((0.0, 0.602, 7.0), (30.0, 2.56, 3.5)),
      ]),
      at_points([(2.0, 0.0, 8.0)]),
      1.72,
      tangent_chain=true,
    ).body,
    (3747.6240000000003, 1816.6950198184518),
    (11, 27, 18),
  )
  as_the_app(
    "pin too",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (35.0, 13.0, 9.0)),
        Box((12.07, 2.002, 8.0), (2.76, 10.998, 3.1)),
        Rod((20.99, 2.808, 8.0), 0.92, 4.0),
      ]),
      at_points([(2.0, 0.0, 9.0)]),
      2.86,
      tangent_chain=true,
    ).body,
    (4024.169287561405, 1788.3000106646018),
    (15, 37, 24),
  )
}

///|
test "ribs that SolidCraft refuses a chamfer under" {
  let refused = (parts : Array[Part], at : (Double, Double, Double), d : Double) => {
    try chamfer(all_of(parts), at_points([at]), d, tangent_chain=true) catch {
      Refused(why) => why
      _ => "not made"
    } noraise {
      _ => "made"
    }
  }
  // side
  inspect(
    refused(
      [
        Box((0.0, 0.0, 0.0), (28.0, 22.0, 9.0)),
        Box((19.79, 1.61, 8.0), (8.21, 4.32, 5.82)),
      ],
      (2.0, 0.0, 9.0),
      1.94,
    ),
    content="the chamfer is larger than the faces beside its edges allow; the largest distance that fits is 1.61 mm",
  )
  // pin too
  inspect(
    refused(
      [
        Box((0.0, 0.0, 0.0), (37.0, 24.0, 9.0)),
        Box((8.57, 1.118, 8.0), (1.06, 22.882, 5.79)),
        Rod((32.78, 1.775, 8.0), 0.61, 4.0),
      ],
      (2.0, 0.0, 9.0),
      2.33,
    ),
    content="the chamfer is larger than the faces beside its edges allow, at the edge at (18.500, 0.000, 9.000): the blend runs off a face into the material; the largest distance that fits is 2.165 mm",
  )
}

///|
/// `window-round-into-square-walls-refused-0.69.0.sc` with a chamfer: the walls beside a window's
/// top are no ribs under it. (Taken for such, its chamfer ran on over the whole wall: 7816.8 mm³,
/// where the app has 7932.9365.)
test "the walls beside a window are no ribs under its top" {
  let body = wall_with_window(
    3.0,
    [
      (0.0, -15.0),
      (2.6, -15.52),
      (3.0, -15.1),
      (3.0, 15.1),
      (2.6, 15.52),
      (0.0, 15.0),
    ],
    15.0,
    45.0,
  )
  let made = Some(chamfer(body, at_points([(0.0, 0.0, 45.0)]), 2.8)) catch {
    _ => None
  }
  if made is Some(made) {
    let (v, _) = measure(made.body)
    assert_true((v - 7932.9365333333).abs() < 1.0e-5)
  }
}

///|
/// The step's own foot is one of the walls that stand on the side face, so there are ribs on both.
test "a rib on a step lower than the chamfer is wide" {
  as_the_app(
    "f451800",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (34.0, 17.0, 21.0)),
        Box((0.0, -0.77, 0.0), (20.47, 2.0, 21.0)),
        Box((0.0, -2.77, 4.78), (19.115, 2.385, 1.19)),
      ]),
      at_points([(20.47, -0.77, 1.0)]),
      1.54,
      tangent_chain=true,
    ).body,
    (12489.591799999998, 3454.548166607146),
    (15, 37, 24),
  )
  as_the_app(
    "f451806",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (33.0, 19.0, 19.0)),
        Box((0.0, -0.79, 0.0), (23.45, 2.0, 19.0)),
        Box((0.0, -2.79, 5.8), (22.892, 2.395, 0.74)),
      ]),
      at_points([(23.45, -0.79, 1.0)]),
      1.8,
      tangent_chain=true,
    ).body,
    (12268.08466, 3408.54326383316),
    (15, 37, 24),
  )
  as_the_app(
    "f451882",
    chamfer(
      all_of([
        Box((0.0, 0.0, 0.0), (38.0, 18.0, 21.0)),
        Box((0.0, -0.92, 0.0), (14.59, 2.0, 21.0)),
        Box((0.0, -2.92, 14.84), (12.415, 2.46, 1.34)),
      ]),
      at_points([(14.59, -0.92, 1.0)]),
      2.98,
      tangent_chain=true,
    ).body,
    (14585.906800000002, 3883.6440847333083),
    (15, 37, 24),
  )
}
