// The numbers are the original's tests' (crates/engine/src/cmd/features.rs:
// `rounds_turning_round_a_boss_edge_are_mitred_or_swept`,
// `a_tube_saved_with_the_old_auto_turn_keeps_its_swept_corners`): with A = r^2 (1 - pi / 4)
// the area a round fills and M = r^3 (5 / 6 - pi / 4) its moment about the side edge.

///|
test "the foot of a boss, its rounds swept about the uprights" {
  let plate = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(40.0, 30.0, 10.0)).brep
  let boss = @primitives.make_box(v3(15.0, 10.0, 9.0), v3(10.0, 10.0, 6.0)).brep
  let (body, _) = combined(plate, boss, Union)
  let foot = [
    v3(20.0, 10.0, 10.0),
    v3(25.0, 15.0, 10.0),
    v3(20.0, 20.0, 10.0),
    v3(15.0, 15.0, 10.0),
  ]
  for r in [0.5, 2.0, 4.0] {
    let made = fillet_swept(body, EdgePicks::at(foot), r).body
    let a = r * r * (1.0 - PI / 4.0)
    let m = r * r * r * (5.0 / 6.0 - PI / 4.0)
    same_to(measure(made).0, 12500.0 + 40.0 * a + 2.0 * PI * m, 1.0e-12)
    let turns = made.faces
      .iter()
      .filter(f => f.surface is RationalSpline(..))
      .count()
    assert_eq(turns, 4)
    assert_eq(kernel_counts(made), (19, 40, 24))
  }
}

///|
test "a square tube's rims, its inside turns swept" {
  let s = v3(100.0, 100.0, 50.0)
  let drill = @primitives.make_box(v3(10.0, 10.0, -5.0), v3(80.0, 80.0, 60.0)).brep
  let (body, _) = combined(block_with(s), drill, Difference)
  let rim = [
    ..block_edges(s)[:4].to_owned(),
    v3(50.0, 10.0, 50.0),
    v3(90.0, 50.0, 50.0),
    v3(50.0, 90.0, 50.0),
    v3(10.0, 50.0, 50.0),
  ]
  for r in [1.0, 4.0] {
    let made = fillet_swept(body, EdgePicks::at(rim), r).body
    let a = r * r * (1.0 - PI / 4.0)
    let m = r * r * r * (5.0 / 6.0 - PI / 4.0)
    // the outer round's mitres give back what two rounds would both take: r^3 (5/3 - pi/2) each
    let want = 180000.0 -
      a * 720.0 +
      4.0 * r * r * r * (5.0 / 3.0 - PI / 2.0) -
      2.0 * PI * m
    same_to(measure(made).0, want, 1.0e-12)
    let turns = made.faces
      .iter()
      .filter(f => f.surface is RationalSpline(..))
      .count()
    assert_eq(turns, 4)
  }
}
