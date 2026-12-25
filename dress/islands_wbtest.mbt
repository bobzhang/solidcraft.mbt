// New in this port, not ported: blends beside holes and bosses, with the numbers SolidCraft 1.0.1's
// own app gives for the same designs.

///|
fn pin(
  r : Double,
  h : Double,
  x : Double,
  y : Double,
  z : Double,
) -> @brep.Brep raise {
  @primitives.make_cylinder(v3(x, y, z), v3(0.0, 0.0, 1.0), r, h).brep
}

///|
fn with_pin(
  body : @brep.Brep,
  pin : @brep.Brep,
  op : @boolean.Op,
) -> @brep.Brep raise {
  combined(body, pin, op).0
}

///|
fn plate() -> @brep.Brep raise {
  @primitives.make_box(v3(0.0, 0.0, 0.0), v3(30.0, 30.0, 12.0)).brep
}

///|
fn step() -> @brep.Brep raise {
  let wall = @primitives.make_box(v3(0.0, 18.0, 12.0), v3(30.0, 12.0, 10.0)).brep
  with_pin(plate(), wall, Union)
}

///|
test "a round and a chamfer over holes beside an outer edge" {
  let edge = at_points([(15.0, 0.0, 12.0)])
  let hole = with_pin(plate(), pin(0.5, 8.0, 15.0, 1.5, 7.0), Difference)
  let made = fillet(hole, edge, 3.0)
  measures("in it", made.body, 10738.4589405, 3211.72114897, 2.0e-9)
  assert_eq(made.body.faces.length(), 9)
  // each wall and floor is still the operand's
  for i in 0..<hole.faces.length() {
    assert_true(made.faces.contains(Operand(i)))
  }
  let through = with_pin(plate(), pin(0.5, 20.0, 15.0, 1.5, -2.0), Difference)
  let made = fillet(through, edge, 3.0).body
  measures("through", made, 10732.9611534, 3232.14150122, 2.0e-9)
  let over = with_pin(plate(), pin(0.5, 8.0, 15.0, 2.8, 7.0), Difference)
  let made = chamfer(over, edge, 3.0).body
  measures("across the rail", made, 10661.2546112, 3192.88922513, 1.0e-9)
  let two = with_pin(hole, pin(0.5, 8.0, 8.0, 1.5, 7.0), Difference)
  let made = fillet(two, edge, 3.0).body
  measures("two", made, 10734.8603769, 3225.9334616, 2.0e-9)
}

///|
test "a round over a boss beside an outer edge" {
  let edge = at_points([(15.0, 0.0, 12.0)])
  let boss = with_pin(plate(), pin(0.5, 8.0, 15.0, 1.5, 10.0), Union)
  let made = fillet(boss, edge, 3.0).body
  measures("a boss", made, 10747.0983203, 3217.59355379, 2.0e-9)
}

///|
test "holes and bosses across the rail at an inner edge" {
  let edge = at_points([(15.0, 18.0, 12.0)])
  let boss = with_pin(step(), pin(0.5, 9.0, 15.0, 14.6, 10.0), Union)
  measures(
    "a round and a boss",
    fillet(boss, edge, 3.0).body,
    14463.4402672,
    4067.22507936,
    2.0e-9,
  )
  measures(
    "a chamfer and a boss",
    chamfer(boss, edge, 3.0).body,
    14540.4961373,
    4058.21083854,
    1.0e-9,
  )
  let hole = with_pin(step(), pin(0.5, 9.0, 15.0, 14.6, 6.0), Difference)
  measures(
    "a chamfer and a hole",
    chamfer(hole, edge, 3.0).body,
    14530.2859611,
    4055.154445,
    1.0e-9,
  )
  let hole = with_pin(step(), pin(0.5, 9.0, 15.0, 16.5, 6.0), Difference)
  measures(
    "a round and a hole all in it",
    fillet(hole, edge, 3.0).body,
    14452.9016797,
    4065.31921943,
    2.0e-9,
  )
}

///|
test "holes and bosses the original loses" {
  let lost = (what : String, x : String) => {
    "refused: SMLib fillet: operation: solidcore: blend_call: the round would remove the \{what} inside its band at \{x}, which it cannot keep yet: round it smaller, or make the \{what} after the round"
  }
  let edge = at_points([(15.0, 18.0, 12.0)])
  let boss = with_pin(step(), pin(0.5, 9.0, 15.0, 16.5, 10.0), Union)
  assert_eq(
    outcome(() => fillet(boss, edge, 3.0)),
    lost("boss", "(15, 16.5, 12)"),
  )
  // which a chamfer covers without a word: not made here
  assert_eq(
    outcome(() => chamfer(boss, edge, 3.0)),
    "not covered: a blend that reaches a hole or a cavity behind its faces",
  )
  // across the line from the rim's vertex, and beside it
  let post = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      20.0,
      10.0,
    ).brep
  let top = at_points([(-11.770022, 16.169928, 10.0)])
  let (c, s) = (16.35736386315955 / 20.0, 11.50811224520348 / 20.0)
  let on = with_pin(post, pin(0.5, 4.0, 18.5 * c, 18.5 * s, 8.0), Difference)
  let said = outcome(() => fillet(on, top, 3.0))
  assert_true(
    said.has_prefix(
      "refused: SMLib fillet: operation: solidcore: blend_call: the round would remove the hole inside its band at (15.13056157342258",
    ),
  )
  let beside = with_pin(
    post,
    pin(0.5, 4.0, 18.5 * c - 0.53 * s, 18.5 * s + 0.53 * c, 8.0),
    Difference,
  )
  measures(
    "beside it",
    fillet(beside, top, 3.0).body,
    12330.5555969,
    3608.86665918,
    2.0e-9,
  )
}

///|
test "a round over a low step that would end within a boss rolls past" {
  let low = poly(
    [
      (0.0, 0.0),
      (20.0, 0.0),
      (20.0, 10.0),
      (10.0, 10.0),
      (10.0, 10.5),
      (0.0, 10.5),
    ],
    20.0,
  )
  let edge = at_points([(10.0, 10.5, 4.0)])
  let pin = @primitives.make_box(v3(8.4, 10.25, 9.0), v3(0.5, 2.0, 0.5)).brep
  let slot = @primitives.make_box(v3(8.4, 7.5, 9.0), v3(0.5, 4.0, 0.5)).brep
  for
    c in [
      (with_pin(low, pin, Union), 4089.53242399, 1625.08500409),
      (with_pin(low, slot, Difference), 4088.34492399, 1627.1011417),
    ] {
    let made = fillet(c.0, edge, 2.0, keep_edges=true)
    measures("rolled", made.body, c.1, c.2, 1.0e-9)
    assert_eq(
      made.warning,
      "Couldn't keep the edge here, so the round rolls past it.",
    )
  }
  // a chamfer that ends within the slot is cut by it; one that takes the pin's whole foot is
  // refused (1.599 is the largest); the app's numbers
  as_the_app(
    "over the slot",
    chamfer(with_pin(low, slot, Difference), edge, 2.0).body,
    (4059.4125, 1667.1649891),
    (14, 33, 22),
  )
  let pinned = with_pin(low, pin, Union)
  refused_too_large(() => chamfer(pinned, edge, 2.0))
  let pin = @primitives.make_box(v3(6.0, 10.25, 9.0), v3(0.5, 2.0, 0.5)).brep
  as_the_app(
    "clear of a pin",
    chamfer(with_pin(low, pin, Union), edge, 2.0).body,
    (4060.4375, 1666.06854249),
    (14, 33, 22),
  )
}

///|
/// `a_tapered_round_beside_a_cavity_saved_by_0_69_0_stays_clear_of_it` of the original's
/// blend_fit.rs, with the app's numbers.
test "a tapered round beside a cavity stays clear of it" {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(7.2, 20.0, 20.0)).brep
  let hollow = @primitives.make_box(v3(2.0, 2.0, 10.0), v3(3.2, 16.0, 8.0)).brep
  let b = with_pin(block, hollow, Difference)
  let made = fillet_tapered(b, at_points([(7.2, 10.0, 20.0)]), 7.0)
  let (v, _) = measure(made.body)
  let corner = 1.0 - PI / 4.0
  let want = 7.2 * 400.0 - 3.2 * 128.0 - 20.0 * corner * 6.48 * 6.48
  assert_true((v - want).abs() <= 1.0e-3)
  // (the app fits its surface)
  measures("tapered", made.body, 2290.17593334, 1711.95277966, 1.0e-7)
  assert_eq(
    made.warning,
    "the radius tapers to the room on 1 of 1 edges, down to 6.48 mm",
  )
}

///|
/// The round of the whole rim of `disc` under two posts, with the word that SolidCraft may round
/// less of it: each post changes the volume by as much as it does alone.
fn whole_rim_under(
  disc : @brep.Brep,
  posts : Array[@brep.Brep],
  edge : EdgePicks,
  r : Double,
) -> Unit raise {
  let (plain, _) = measure(fillet(disc, edge, r).body)
  let mut want = plain
  let mut body = disc
  for post in posts {
    let (one, _) = measure(fillet(with_pin(disc, post, Union), edge, r).body)
    want = want + one - plain
    body = with_pin(body, post, Union)
  }
  let made = fillet(body, edge, r)
  made.body.validate_built()
  let (got, _) = measure(made.body)
  guard (got - want).abs() < 1.0e-7 * want else {
    fail("round \{r}: \{got}, want \{want}")
  }
  assert_true(made.warning.contains(WHOLE_RIM))
}

///|
/// Posts in the band of a rim's round. Of several of which one stands on the line the round ends
/// at, SolidCraft's app leaves some of the rim between them as it was (it has 2336.32000846 mm³
/// for uy-r50, 0.69 more than with all of the rim rounded); which arc, no rule was found for:
/// here all of it is rounded, and the body says so.
/// Where all stand wholly in the band (uy-r20), or one alone on the line, it rounds the whole.
test "a rim's round under several posts" {
  let disc = (r : Double) => {
    @primitives.make_cylinder(v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), r, 9.0).brep
  }
  let pin = (x : Double, y : Double, r : Double) => {
    @primitives.make_cylinder(v3(x, y, 8.0), v3(0.0, 0.0, 1.0), r, 4.0).brep
  }
  let box = (x : Double, y : Double, l : Double, w : Double) => {
    @primitives.make_box(v3(x, y, 8.0), v3(l, w, 4.0)).brep
  }
  let cases = [
    // uy-r00
    (
      12.584542,
      1.778047,
      [
        pin(-3.066677, 10.708554, 0.525044),
        box(-9.937107, 5.693258, 0.740088, 1.529109),
      ],
    ),
    // uy-r30
    (
      13.542622,
      2.947466,
      [
        box(-11.011303, -4.327646, 0.898282, 1.652145),
        pin(-6.416044, -10.405277, 1.082447),
      ],
    ),
    // uy-r50
    (
      9.098947,
      0.714742,
      [pin(8.481138, 0.73092, 0.17033), pin(6.213064, 6.196967, 0.259025)],
    ),
  ]
  for case in cases {
    let (r, size, posts) = case
    let edge = at_points([(r, 0.0, 9.0)])
    whole_rim_under(disc(r), posts, edge, size)
  }
  // vd-n125-Oj0: the second post stands clear of the round, 1.25 of its radii off the rim
  let near = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      16.987394,
      12.0,
    ).brep
  let posts = [
    @primitives.make_cylinder(
      v3(-8.984488, 11.40936, 11.0),
      v3(0.0, 0.0, 1.0),
      0.74684,
      6.0,
    ).brep,
    @primitives.make_cylinder(
      v3(-10.423139, -8.207872, 11.0),
      v3(0.0, 0.0, 1.0),
      0.74684,
      6.0,
    ).brep,
  ]
  whole_rim_under(near, posts, at_points([(16.987394, 0.0, 12.0)]), 2.378913)
  // vc-af09: part of a rim, and one post that the round ends within; the app has 17.2 mm³ more
  let half = less(
    @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      11.704899,
      12.0,
    ).brep,
    @primitives.make_box(v3(-40.0, -20.0, -1.0), v3(37.65902, 40.0, 14.0)).brep,
  )
  let post = @primitives.make_box(
      v3(7.980098, -6.761736, 11.0),
      v3(1.033124, 0.961242, 5.0),
    ).brep
  let part = with_pin(half, post, Union)
  refused_too_large(() => {
    fillet(part, at_points([(11.704899, 0.0, 12.0)]), 1.807602)
  })
  let inside = with_pin(
    with_pin(disc(8.729291), pin(-6.605362, 4.967644, 0.122567), Union),
    pin(-2.444362, -8.022459, 0.226592),
    Union,
  )
  let made = fillet(
    inside,
    at_points([(8.729291, 0.0, 9.0)]),
    0.68595,
    keep_edges=true,
  )
  measures("inside", made.body, 2149.72264794, 962.810454983, 1.0e-8)
}

///|
/// va-rf-h08: a pocket of which the line across the band from the rim's vertex cuts off a corner.
/// The app builds it, so its refusal isn't the word for it.
test "a pocket that a rim's seam only grazes" {
  let disc = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      15.20672,
      12.0,
    ).brep
  let pocket = @primitives.make_box(
      v3(9.606712, 7.395999, 4.0),
      v3(1.045271, 2.842845, 9.0),
    ).brep
  refused_too_large(() => {
    fillet(less(disc, pocket), at_points([(15.20672, 0.0, 12.0)]), 3.284911)
  })
}

///|
/// A chain of straight edges and one arc round a box's rounded corner: the post stands beside a
/// straight one, clear of the arc. The app's volume and area (f461083 of the recorded designs);
/// of two such posts, or one the arc's round ends within, it makes something else at times.
test "a chain's round under a post beside a straight part of it" {
  let pin = (x : Double, y : Double) => {
    @primitives.make_box(v3(x, y, 11.0), v3(0.3, 1.0, 6.0)).brep
  }
  let block = block_of(28.0, 10.0, 12.0)
  let edge = at_points([(0.0, 5.0, 12.0)])
  let with_corner = (pins : Array[@brep.Brep]) => {
    let mut body = block
    for p in pins {
      body = with_pin(body, p, Union)
    }
    fillet(body, at_points([(0.0, 0.0, 6.0)]), 1.9).body
  }
  let one = with_corner([pin(21.0, 0.8)])
  let made = fillet(one, edge, 1.0, tangent_chain=true)
  measures("one", made.body, 3344.299282474746, 1457.1729278868663, 1.0e-10)
  let two = with_corner([pin(21.0, 0.8), pin(12.0, 0.8)])
  refused_too_large(() => fillet(two, edge, 1.0, tangent_chain=true))
}
