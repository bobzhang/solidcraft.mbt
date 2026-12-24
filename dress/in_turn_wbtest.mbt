// New in this port: upright edges rounded after the edges round their ends, against the numbers
// of SolidCraft's own bodies for the same features.

///|
let rim_top : Array[(Double, Double, Double)] = [
  (20.0, 0.0, 20.0),
  (40.0, 15.0, 20.0),
  (20.0, 30.0, 20.0),
  (0.0, 15.0, 20.0),
]

///|
fn block_of(w : Double, d : Double, h : Double) -> @brep.Brep raise {
  @primitives.make_box(v3(0.0, 0.0, 0.0), v3(w, d, h)).brep
}

///|
/// The body with one set of edges rounded after another, and its faces that the rounds made.
fn rounded_in_turn(
  body : @brep.Brep,
  steps : Array[(EdgePicks, Double)],
) -> (@brep.Brep, Array[Int32]) raise {
  let mut body = body
  let mut rounds : Array[Int32] = []
  for step in steps {
    let made = fillet(body, step.0, step.1, rounds~)
    rounds = made.rounds_on_record(rounds)
    body = made.body
  }
  (body, rounds)
}

///|
/// 40 x 30 x 20, 3 round the top, then one upright edge, smaller, as large and larger.
test "an upright edge after the top's edges" {
  let (top, rounds) = rounded_in_turn(block_of(40.0, 30.0, 20.0), [
    (at_points(rim_top), 3.0),
  ])
  assert_eq(rounds.length(), 4)
  for
    c in [
      (1.0, 23735.8782477, 5006.13601919),
      (2.0, 23723.645943, 4996.90269425),
      (3.0, 23703.2587685, 4986.9534848),
      (4.0, 23674.0434825, 4975.91763301),
      (5.0, 23636.244123, 4964.02337386),
    ] {
    let (r, volume, area) = c
    let made = fillet(top, at_points([(0.0, 0.0, 10.0)]), r, rounds~)
    measures("\{r}", made.body, volume, area, 1.0e-10)
  }
  let four = at_points([
    (0.0, 0.0, 10.0),
    (40.0, 0.0, 10.0),
    (40.0, 30.0, 10.0),
    (0.0, 30.0, 10.0),
  ])
  let made = fillet(top, four, 2.0, rounds~)
  measures("all", made.body, 23674.7167243, 4943.69941181, 1.0e-10)
  // each upright's round and each patch at its top come from the edges picked
  let blends = made.faces.iter().filter(f => f is Blend(..)).count()
  assert_eq(blends, 8)
}

///|
/// 30 x 24 x 14 and 30 x 30 x 14, the top and the bottom round alike and not: where the upright's
/// round is as large as one of the two the original's body is another, which is refused.
test "an upright edge between two rounded ends" {
  let ends = (t : Double, b : Double) => {
    let ring = (z : Double) => {
      at_points([
        (15.0, 30.0, z),
        (0.0, 15.0, z),
        (15.0, 0.0, z),
        (30.0, 15.0, z),
      ])
    }
    rounded_in_turn(block_of(30.0, 30.0, 14.0), [
      (ring(14.0), t),
      (ring(0.0), b),
    ])
  }
  let edge = at_points([(0.0, 0.0, 7.0)])
  for
    c in [
      (1.5, 2.0, 1.0, 12440.6566661, 3290.4062776),
      (1.5, 2.0, 2.5, 12425.8382195, 3280.29179036),
      (2.0, 3.0, 2.5, 12261.9630706, 3199.97496418),
      (3.0, 1.5, 4.0, 12277.3848771, 3214.61340985),
    ] {
    let (t, b, r, volume, area) = c
    let (body, rounds) = ends(t, b)
    let made = fillet(body, edge, r, rounds~)
    measures("\{t} \{b} \{r}", made.body, volume, area, 1.0e-10)
  }
  for c in [(1.5, 2.0, 1.5), (1.5, 2.0, 2.0), (3.0, 2.0, 3.0)] {
    let (t, b, r) = c
    let (body, rounds) = ends(t, b)
    let made = outcome(() => fillet(body, edge, r, rounds~))
    assert_true(made.has_prefix("not covered"))
  }
}

///|
/// The top's round along one side only, which the upright's round runs on over: the original's
/// body is this one only where the bottom's rounds are as large as the upright's.
test "an upright edge that runs on over a round" {
  let body = (t : Double, b : Double) => {
    let ring = [
      (15.0, 0.0, 0.0),
      (0.0, 12.0, 0.0),
      (15.0, 24.0, 0.0),
      (30.0, 12.0, 0.0),
    ]
    rounded_in_turn(block_of(30.0, 24.0, 14.0), [
      (at_points([(0.0, 12.0, 14.0)]), t),
      (at_points(ring), b),
    ])
  }
  let edge = at_points([(0.0, 24.0, 7.0)])
  let (first, rounds) = body(3.0, 2.0)
  let made = outcome(() => fillet(first, edge, 1.0, tangent_chain=true, rounds~))
  assert_true(made.has_prefix("not covered"))
  let (second, rounds) = body(3.0, 1.5)
  let made = fillet(second, edge, 1.5, tangent_chain=true, rounds~)
  measures("on", made.body, 9962.66370544, 2818.19763316, 1.0e-10)
}

///|
/// A pocket of 24 x 14 x 10 in 40 x 30 x 20, 2 round its floor, then one of its corners.
test "a pocket's corner after its floor" {
  let pocket = less(
    block_of(40.0, 30.0, 20.0),
    @primitives.make_box(v3(8.0, 8.0, 10.0), v3(24.0, 14.0, 15.0)).brep,
  )
  let (floor, rounds) = rounded_in_turn(pocket, [
    (
      at_points([
        (20.0, 8.0, 10.0),
        (20.0, 22.0, 10.0),
        (8.0, 15.0, 10.0),
        (32.0, 15.0, 10.0),
      ]),
      2.0,
    ),
  ])
  for
    c in [
      (1.0, 20704.1740579, 5888.56558073),
      (2.0, 20710.1829094, 5884.7698931),
      (3.0, 20720.5445696, 5880.84628795),
    ] {
    let (r, volume, area) = c
    let made = fillet(floor, at_points([(8.0, 8.0, 16.0)]), r, rounds~)
    measures("\{r}", made.body, volume, area, 1.0e-10)
  }
}

///|
/// The inner corner of an L, 40 x 14 and 20 x 30, 20 tall, under a rounded top: the round of a
/// valley between those of ridges.
test "an inner corner under a rounded top" {
  let (l, _) = combined(
    block_of(40.0, 14.0, 20.0),
    block_of(20.0, 30.0, 20.0),
    Union,
  )
  let rim = [(40.0, 7.0, 20.0), (30.0, 14.0, 20.0), (20.0, 22.0, 20.0)]
  let (whole, rounds) = rounded_in_turn(l, [
    (
      at_points(
        [..rim, (10.0, 30.0, 20.0), (0.0, 15.0, 20.0), (20.0, 0.0, 20.0)],
      ),
      2.0,
    ),
  ])
  let inner = (20.0, 14.0, 8.0)
  for
    c in [
      (1.0, 17487.7158823, 4429.64950667),
      (3.0, 17522.7890393, 4416.6518523),
      (5.0, 17592.1984902, 4407.08782731),
    ] {
    let (r, volume, area) = c
    let made = fillet(whole, at_points([inner]), r, rounds~)
    measures("\{r}", made.body, volume, area, 1.0e-10)
  }
  // beside an edge whose round runs on over the end of the top's the original's is another body
  let (part, rounds) = rounded_in_turn(l, [(at_points(rim), 2.0)])
  let two = fillet(
    part,
    at_points([inner, (40.0, 14.0, 8.0)]),
    1.0,
    tangent_chain=true,
    rounds~,
  )
  measures("two", two.body, 17557.7557238, 4498.80361672, 1.0e-10)
  for beside in [(20.0, 30.0, 8.0), (40.0, 0.0, 8.0)] {
    let made = outcome(() => {
      fillet(part, at_points([inner, beside]), 1.0, tangent_chain=true, rounds~)
    })
    assert_true(made.has_prefix("not covered"))
  }
}

///|
/// The top rounded and one edge of the bottom, then an upright that ends at that one: all of them
/// are one blend to the original, whose corner there is another, so it is refused.
test "an upright edge that ends at one earlier round" {
  let rim = [(20.0, 0.0, 30.0), (40.0, 18.0, 30.0), (20.0, 36.0, 30.0)]
  let (body, rounds) = rounded_in_turn(block_of(40.0, 36.0, 30.0), [
    (at_points([..rim, (0.0, 18.0, 30.0)]), 3.0),
    (at_points([(20.0, 0.0, 0.0), (20.0, 36.0, 0.0)]), 3.0),
  ])
  let edge = at_points([(40.0, 36.0, 15.0)])
  assert_true(
    outcome(() => fillet(body, edge, 2.0, rounds~)).has_prefix("not covered"),
  )
}

///|
test "two chamfers at the ends of an edge between them" {
  // the app: "the largest distance that fits is 0.5856 mm"
  let b = beveled(v3(52.0, 43.0, 29.0), [(1.0, [(0.0, 0.0, 14.5)])])
  let at_both = at_points([(1.0, 0.0, 14.5), (0.0, 21.5, 0.0)])
  let made = chamfer(b, at_both, 0.5)
  measures("half", made.body, 64821.6659046, 9949.07640787, 1.0e-9)
  let made = chamfer(b, at_both, 0.55)
  measures("near the limit", made.body, 64820.0182237, 9947.53588389, 1.0e-9)
  for size in [0.62, 1.0] {
    ignore(chamfer(b, at_both, size)) catch {
      NotCovered(why) => {
        assert_eq(why, "a blend larger than the faces beside its edges")
        continue
      }
      e => fail("\{size}: \{e}")
    }
    fail("\{size}: made a body")
  }
}
