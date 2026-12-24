// New in this port, not ported: curvature-continuous rounds along a ring that other bosses
// interrupt, with the numbers SolidCraft's own app gives for the same designs.

///|
fn ring_round(
  name : String,
  boss : Double,
  others : Array[(Double, Double, Double, Double)],
  at_ : (Double, Double),
  radius : Double,
  volume : Double,
  area : Double,
) -> (Int32, Int32, Int32) raise {
  let block = @primitives.make_box(v3(-40.0, -40.0, 0.0), v3(80.0, 80.0, 20.0)).brep
  let mut body = with_pin(block, pin(boss, 10.0, 0.0, 0.0, 20.0), Union)
  for o in others {
    body = with_pin(body, pin(o.0, o.1, o.2, o.3, 20.0), Union)
  }
  let made = fillet(
    body,
    at_points([(at_.0, at_.1, 20.0)]),
    radius,
    style=Curvature,
    tangent_chain=true,
  )
  measures(name, made.body, volume, area, 4.0e-9)
  let c = @counts.merged(made.body)
  (c.faces, c.edges, c.vertices)
}

///|
test "each piece of an interrupted ring has a surface of its own" {
  assert_eq(
    ring_round(
      "opposite the seam",
      8.0,
      [(3.0, 10.0, -7.5, 0.0)],
      (6.4, -4.8),
      0.998,
      130143.222784,
      19718.2587117,
    ),
    (11, 24, 16),
  )
  assert_eq(
    ring_round(
      "a short piece, longer than the radius",
      8.0,
      [(2.0, 6.0, 7.835771, 1.562305)],
      (3.368286506939929, 7.256352114331719),
      1.2,
      130064.891618282,
      19695.4476922297,
    ),
    (12, 26, 17),
  )
}

///|
test "a piece of a ring shorter than the radius goes with the other" {
  assert_eq(
    ring_round(
      "0.8 of the radius",
      8.0,
      [(3.8, 6.0, 8.255637, 0.857006)],
      (3.368286506939929, 7.256352114331719),
      0.4,
      130175.156021640,
      19736.1285503238,
    ),
    (11, 24, 16),
  )
}

///|
/// The wall keeps its seam, which is in its loop twice and doesn't press it flat.
test "a ring between two bosses away from the seam" {
  assert_eq(
    ring_round(
      "two",
      12.0,
      [(3.0, 6.0, -7.869, -11.092), (3.0, 7.0, 12.4, -5.586)],
      (3.0346842298046477, -11.609939346326275),
      0.96,
      132834.916284719,
      20058.6947213942,
    ),
    (13, 30, 20),
  )
}
