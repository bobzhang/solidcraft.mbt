// Ported from the tests of `crates/doc/src/parting_draft.rs`.

///|
fn pull_facts(
  lie : PullLie,
  surface : Analytic,
  normals : (Double, Double),
  tangent : Array[(Int32, Bool)],
  plane : Int32?,
) -> PullFacts {
  {
    lie,
    surface: Some(surface),
    normals: Some(normals),
    catch_: Free,
    tangent,
    plane,
    full_round: false,
  }
}

///|
/// A round across the pull rides two drafted planes only where it meets them along edges.
test "a round rides only planes it meets along an edge" {
  let turn = @values.TAU / 360.0
  let angle = 3.0 * turn
  let drafted = quarter_turn - 4.0 * turn
  let (o, z) = (@values.vec3_zero, @values.vec3_z)
  let with_edges = (shares : Bool) => {
    [
      pull_facts(
        RoundAcross,
        Round(o, z, 1.0),
        (0.2, quarter_turn),
        [(1, shares), (2, shares)],
        None,
      ),
      pull_facts(Slanted, Flat(o, z), (drafted, drafted), [], Some(1)),
      pull_facts(Slanted, Flat(o, z), (drafted, drafted), [], Some(2)),
    ]
  }
  assert_true(rides_drafted_planes(with_edges(true), 0, angle, quarter_turn))
  assert_true(!rides_drafted_planes(with_edges(false), 0, angle, quarter_turn))
}

///|
/// A boss's top round cut through its axis is refused beside a wall it meets along an edge, not
/// beside one tangent to its surface elsewhere on the body.
test "a ring cut through its axis is refused only beside a wall it meets" {
  let angle = 3.0 * @values.TAU / 360.0
  let (o, z) = (@values.vec3_zero, @values.vec3_z)
  let with_edges = (shares : Bool) => {
    [
      pull_facts(
        CutThroughAxis,
        Ring(o, z, 5.0, 1.0),
        (0.0, quarter_turn),
        [(1, shares)],
        None,
      ),
      pull_facts(Along, Flat(o, z), (quarter_turn, quarter_turn), [], Some(1)),
    ]
  }
  assert_true(
    sort_side(with_edges(true), angle, []).refused is [(0, TooLittle)],
  )
  assert_true(sort_side(with_edges(false), angle, []).refused.is_empty())
}
