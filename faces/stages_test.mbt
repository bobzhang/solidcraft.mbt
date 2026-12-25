// New in this port, not ported: flat faces moved past where the shape round them changes. The
// numbers are the ones the SolidCraft app gives for the same designs, or in closed form.

///|
/// A 40 × 30 × 10 plate with chamfers of 1 on some of its top edges: at x = 40, y = 30, then the
/// other two.
fn edged(n : Int) -> @brep.Brep raise {
  let rim = [
    at3(40.0, 15.0, 10.0),
    at3(20.0, 30.0, 10.0),
    at3(20.0, 0.0, 10.0),
    at3(0.0, 15.0, 10.0),
  ]
  bevelled(block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)), rim[:n].to_owned(), 1.0)
}

///|
test "a face moved past the chamfers round it" {
  for n in [1, 2, 4] {
    check(
      moved(edged(n), [(22.0, 14.0, 10.0)], -2.0),
      9600.0,
      area=3520.0,
      counts=(6, 12, 8),
    )
  }
  // a chamfered hole's rim and a chamfered foot
  let plate = block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
  let hole = bevelled(
    cut(plate, rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 4.0, 12.0)),
    [at3(16.0, 15.0, 10.0)],
    1.5,
  )
  check(
    moved(hole, [(3.0, 14.0, 10.0)], -2.0),
    9600.0 - 128.0 * PI,
    area=3520.0 + 32.0 * PI,
    counts=(7, 15, 10),
  )
  let post = bevelled(
    join(plate, rod((20.0, 15.0, 10.0), (0.0, 0.0, 1.0), 4.0, 8.0)),
    [at3(16.0, 15.0, 10.0)],
    1.5,
  )
  check(
    moved(post, [(3.0, 14.0, 10.0)], 2.0),
    14400.0 + 96.0 * PI,
    counts=(8, 15, 10),
  )
}

///|
test "a face moved at a corner of two chamfers" {
  for
    c in [
      (1.0, 12220.333333333, 3817.00714267, (8, 18, 12)),
      (3.0, 12640.333333333, 3929.85995642, (8, 18, 12)),
      (-0.5, 11826.604166667, 3727.11753237, (8, 18, 12)),
      (-2.0, 11381.0, 3616.74011537, (7, 15, 10)),
    ] {
    check(
      moved(edged(2), [(40.0, 14.0, 4.0)], c.0),
      c.1,
      area=c.2,
      counts=c.3,
    )
  }
  check(
    moved(edged(4), [(40.0, 14.0, 4.0)], 1.0),
    12186.333333333,
    area=3775.75945135,
    counts=(10, 22, 14),
  )
}

///|
test "a face moved past where one of its own edges closes" {
  // f451007: the upright chamfer reaches over the one on top
  let b = bevelled(
    block((0.0, 0.0, 0.0), (27.0, 34.0, 10.0)),
    [at3(0.0, 11.0, 10.0), at3(9.0, 0.0, 10.0)],
    2.0,
  )
  let b = bevelled(
    b,
    [
      at3(27.0, 11.0, 10.0),
      at3(27.0, 0.0, 5.0),
      at3(0.0, 34.0, 5.0),
      at3(0.0, 11.0, 0.0),
      at3(0.0, 0.0, 5.0),
    ],
    1.0,
  )
  check(
    moved(b, [(2.2, 34.0, 5.3)], 3.0),
    9749.08333333333,
    area=3110.1434880165766,
    counts=(13, 31, 20),
  )
}
