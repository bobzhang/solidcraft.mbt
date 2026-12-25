// New in this port, not ported: blends of chains of edges that end at walls smaller than they are,
// with the numbers SolidCraft 1.0.1's own app gives for the same designs.

///|
/// A 40 × 30 × 12 block with its upright edge at the origin rounded by `r`, after the boxes
/// `gone` were cut out of it.
fn notched(
  r : Double,
  gone : Array[((Double, Double, Double), (Double, Double, Double))],
) -> @brep.Brep raise {
  let mut body = a_box((0.0, 0.0, 0.0), (40.0, 30.0, 12.0))
  for g in gone {
    body = less(body, a_box(g.0, g.1))
  }
  fillet(body, at_points([(0.0, 0.0, 5.0)]), r).body
}

///|
/// A notch across the edge along x, `d` deep.
fn on_x(d : Double) -> ((Double, Double, Double), (Double, Double, Double)) {
  ((18.0, -1.0, 12.0 - d), (3.0, 8.0, 5.0))
}

///|
/// One across the edge along y.
fn on_y(d : Double) -> ((Double, Double, Double), (Double, Double, Double)) {
  ((-1.0, 20.0, 12.0 - d), (9.0, 3.0, 5.0))
}

///|
let along_x : (Double, Double, Double) = (9.0, 0.0, 12.0)

///|
test "a chain chamfered up to notches shallower than the chamfer" {
  for
    case in [
      (3.0, 3.2, (14166.106023576, 4011.52240967), (20, 49, 31)),
      (5.0, 1.4, (14270.000924538, 4033.31616889), (20, 50, 32)),
      (5.0, 1.6, (14259.59868282, 4028.96042011), (20, 50, 32)),
    ] {
    let (r, d, sizes, counts) = case
    let body = notched(r, [on_x(0.8), on_y(0.6)])
    let made = chamfer(body, at_points([along_x]), d, tangent_chain=true)
    as_the_app("\{r}, \{d}", made.body, sizes, counts)
    assert_eq(made.warning, "")
  }
}

///|
test "a chain rounded up to notches shallower than the round" {
  for
    case in [
      (3.0, 3.2, 0.8, 0.6, (14267.318791916, 4029.1411852), (20, 49, 31)),
      (5.0, 1.4, 0.8, 0.6, (14289.545174906, 4041.89601511), (20, 50, 32)),
      // one of them deep enough
      (5.0, 2.0, 3.0, 0.6, (14228.044498897, 4062.67753546), (19, 48, 31)),
      (5.0, 2.0, 0.8, 3.0, (14216.644498897, 4070.08472097), (19, 48, 31)),
    ] {
    let (r, d, x, y, sizes, counts) = case
    let body = notched(r, [on_x(x), on_y(y)])
    let made = fillet(body, at_points([along_x]), d, tangent_chain=true)
    as_the_app("\{r}, \{d}, \{x}, \{y}", made.body, sizes, counts)
    assert_eq(made.warning, "")
  }
}

///|
/// Next to such a wall the round of the round's own radius goes: three cylinders meet there.
test "an arc as large as the round beside a short wall" {
  let said = "the edge at (0.585786, 0.585786, 12) was removed by the larger round, so it is not rounded"
  for pick in [along_x, (0.0, 15.0, 12.0), (0.5857864376, 0.5857864376, 12.0)] {
    let made = fillet(
      notched(2.0, [on_x(0.8)]),
      at_points([pick]),
      2.0,
      tangent_chain=true,
    )
    as_the_app(
      "picked at \{pick.0}",
      made.body,
      (14333.532294795, 4037.60621472),
      (14, 35, 23),
    )
    assert_true(made.warning.contains(said))
  }
  let made = fillet(
    notched(2.0, [on_x(3.0), on_y(0.6)]),
    at_points([along_x]),
    2.0,
    tangent_chain=true,
  )
  as_the_app(
    "beside one of two",
    made.body,
    (14281.516368259, 4086.78310162),
    (18, 47, 31),
  )
}

///|
/// What the app refuses is refused, or left where no rule was found.
test "rounds of chains at short walls that SolidCraft doesn't make" {
  for
    case in [
      // between the arc's distance from its corner and its radius, short walls at both ends
      (5.0, 1.6, [on_x(0.8), on_y(0.6)]),
      (5.0, 3.0, [on_x(0.8), on_y(0.6)]),
      (3.0, 2.9, [on_x(0.8), on_y(0.6)]),
      (2.0, 2.0, [on_x(0.8), on_y(0.6)]),
      // a little smaller than the arc
      (2.001, 2.0, [on_x(0.8)]),
      // a wall nearly as deep as the round
      (5.0, 2.0, [((18.0, -1.0, 10.1), (3.0, 50.0, 5.0))]),
      (2.0, 2.0, [((18.0, -1.0, 10.05), (3.0, 50.0, 5.0))]),
    ] {
    let (r, d, gone) = case
    let left = try
      fillet(notched(r, gone), at_points([along_x]), d, tangent_chain=true)
    catch {
      NotCovered(_) | Refused(_) => true
      _ => false
    } noraise {
      _ => false
    }
    guard left else { fail("a round of \{d} beside an arc of \{r}") }
  }
}

///|
/// f481038: the edge ends at a side 2.43 long there that runs on smoothly into an arc.
test "a round a little larger than a side that runs on into an arc" {
  let bar = combined(
      a_box((-10.0, 0.0, 0.0), (20.0, 60.0, 40.0)),
      pin(10.0, 40.0, 0.0, 0.0, 0.0),
      Union,
    ).0
  let body = less(bar, a_box((-11.0, 2.43, 31.9), (22.0, 200.0, 9.1)))
  as_the_app(
    "round",
    fillet(body, at_points([(0.0, 2.43, 40.0)]), 2.6).body,
    (44927.831139, 8612.9423188),
    (9, 21, 14),
  )
}
