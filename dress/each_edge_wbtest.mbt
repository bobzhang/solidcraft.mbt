// The numbers and counts are those of the bodies in two designs SolidCraft 0.69.0 saved
// (crates/engine/src/tests/fixtures: strip-round-reduce-0.69.0.sc and
// boss-foot-round-reduce-0.69.0.sc), which SolidCraft 0.70.0 gives as well.

///|
test "a strip narrower than the tolerance between two rounds closes up" {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(20.0, 20.0, 20.0)).brep
  let bevel = chamfer(block, EdgePicks::at([v3(0.0, 20.0, 10.0)]), 0.2)
  let picks = EdgePicks::at([v3(0.2, 20.0, 10.0), v3(0.0, 19.8, 10.0)])
  let made = fillet(bevel.body, picks, 0.3414)
  let (volume, area) = measure(made.body)
  assert_true((volume - 7999.4996960832).abs() < 1.0e-8 * volume)
  // (its area leaves out the strip, 3.5e-4 mm²; here the rounds have that between them)
  assert_true((area - 2397.01886589).abs() < 1.0e-6 * area)
  assert_eq(
    (
      made.body.faces.length(),
      made.body.edges.length(),
      made.body.vertices.length(),
      made.faces.length(),
    ),
    (8, 18, 12, 8),
  )
  // the bevel is gone, and the rounds keep their names
  let rounds = made.faces.filter(f => f is Blend(..))
  assert_eq(rounds.length(), 2)
  assert_true(rounds[0] != rounds[1])
  // a wider one stays
  let made = fillet(bevel.body, picks, 0.34)
  assert_eq(made.body.faces.length(), 9)
}

///|
test "each arc a boss leaves of a foot has a round of its own" {
  let block = @primitives.make_box(v3(-40.0, -40.0, 0.0), v3(80.0, 80.0, 20.0)).brep
  let post = (x : Double, r : Double) => {
    @primitives.make_cylinder(v3(x, 0.0, 20.0), v3(0.0, 0.0, 1.0), r, 10.0).brep
  }
  let (one, _) = combined(block, post(0.0, 10.0), Union)
  let (both, _) = combined(one, post(-7.0, 4.0), Union)
  let made = fillet(
    both,
    EdgePicks::at([v3(10.0, 0.0, 20.0)]),
    0.999,
    tangent_chain=true,
  )
  let (volume, area) = measure(made.body)
  assert_true((volume - 131198.45503759).abs() < 1.0e-8 * volume)
  assert_true((area - 19811.9802804).abs() < 1.0e-8 * area)
  let rounds : Array[(FaceFrom, @brep.Surface)] = []
  for i, f in made.faces {
    if f is Blend(..) {
      rounds.push((f, made.body.faces[i].surface))
    }
  }
  guard rounds is [a, b] else { fail("two rounds") }
  assert_true(a.0 != b.0)
  assert_true(a.1 != b.1)
  // where the ball starts along each, as the saved body has it
  let starts = [
    v3(8.995732, 6.328886, 20.999),
    v3(-10.998429, -0.112109, 20.999),
  ]
  for r in [a, b] {
    guard r.1
      is Blend(
        definition=Object(
          { "exact_round": Object({ "inputs": Object(inputs), .. }), .. },
        ),
      ) else {
      fail("a rolled ball")
    }
    let ball = json_vec(inputs.get("centre"))
    assert_true(starts.iter().any(p => (p - ball).len() < 1.0e-5))
  }
}
