// New in this port. That the original sweeps at such corners and mitres at the others is its
// test `a_tube_saved_with_the_old_auto_turn_keeps_its_swept_corners`
// (crates/engine/src/cmd/features.rs) and was asked of SolidCraft's app.

///|
test "a round turns to be swept only where its side edge bends the other way" {
  let plate = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(36.0, 36.0, 6.0)).brep
  let boss = @primitives.make_box(v3(10.0, 10.0, 5.0), v3(8.0, 12.0, 7.0)).brep
  let (body, _) = combined(plate, boss, Union)
  let foot = [
    v3(14.0, 10.0, 6.0),
    v3(18.0, 16.0, 6.0),
    v3(14.0, 22.0, 6.0),
    v3(10.0, 16.0, 6.0),
  ]
  let sweeps = (points : Array[@values.Vec3]) => {
    turns_to_sweep(body, EdgePicks::at(points))
  }
  // the foot at the boss's convex uprights
  assert_true(sweeps(foot))
  assert_true(sweeps(foot[:2].to_owned()))
  // two sides that don't meet, and one alone
  assert_false(sweeps([foot[0], foot[2]]))
  assert_false(sweeps([foot[0]]))
  // all convex: the boss's top
  let top = foot.map(p => v3(p.x, p.y, 12.0))
  assert_false(sweeps(top))
  // a tube's rim: at the hole's uprights only
  let drill = @primitives.make_box(v3(10.0, 10.0, -1.0), v3(8.0, 12.0, 8.0)).brep
  let (tube, _) = combined(plate, drill, Difference)
  assert_true(turns_to_sweep(tube, EdgePicks::at(foot)))
  let outside = [v3(18.0, 0.0, 6.0), v3(36.0, 18.0, 6.0)]
  assert_false(turns_to_sweep(tube, EdgePicks::at(outside)))
  // a pocket's floor: all concave
  let cutter = @primitives.make_box(v3(10.0, 10.0, 2.0), v3(8.0, 12.0, 8.0)).brep
  let (pocket, _) = combined(plate, cutter, Difference)
  let floor = foot.map(p => v3(p.x, p.y, 2.0))
  assert_false(turns_to_sweep(pocket, EdgePicks::at(floor)))
}
