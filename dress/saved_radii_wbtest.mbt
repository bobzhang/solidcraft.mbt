///|
/// The cube of the original's `cut_cube`, its upright cut by `cut`, `up` higher in space.
fn cut_cube(cut : Double, up~ : Double = 0.0) -> @brep.Brep raise DressError {
  let cube = @primitives.make_box(v3(0.0, 0.0, up), v3(20.0, 20.0, 20.0)) catch {
    _ => raise Broken("no cube")
  }
  let cube = cube.brep
  chamfer(cube, EdgePicks::at([v3(0.0, 20.0, up + 10.0)]), cut).body
}

///|
/// A hole of radius 2, 3 deep from `p` along `d`.
fn drilled(
  body : @brep.Brep,
  p : @values.Vec3,
  d : @values.Vec3,
) -> @brep.Brep raise DressError {
  let pin = @primitives.make_cylinder(p, d, 2.0, 3.0) catch {
    _ => raise Broken("no pin")
  }
  less(body, pin.brep)
}

///|
/// The edges beside the cut of a cube.
fn beside_cut(cut : Double, up~ : Double = 0.0) -> Array[@values.Vec3] {
  [v3(cut, 20.0, up + 10.0), v3(0.0, 20.0 - cut, up + 10.0)]
}

///|
test "saved radii are for edges of the same shape" {
  let saved = SavedRadii::recorded(
    [cut_cube(1.0)],
    beside_cut(1.0).map(p => (p, 1.707)),
    3.0,
  ).unwrap()
  let held = (body : @brep.Brep, picks : Array[@values.Vec3], asked : Double) => {
    saved.radii_for(body, EdgePicks::at(picks), asked)
  }
  let both = Some([1.707, 1.707])
  // another body of the same shape, moved, and picked in another order
  assert_eq(held(cut_cube(1.0), beside_cut(1.0), 3.0), both)
  assert_eq(held(cut_cube(1.0, up=5.0), beside_cut(1.0, up=5.0), 3.0), both)
  assert_eq(held(cut_cube(1.0), beside_cut(1.0).rev(), 3.0), both)
  // a hole in the far side, which a round of 3 doesn't reach
  let far = drilled(cut_cube(1.0), v3(20.0, 8.0, 10.0), v3(-1.0, 0.0, 0.0))
  assert_eq(held(far, beside_cut(1.0), 3.0), both)
  // one in a face beside an edge
  let near = drilled(cut_cube(1.0), v3(0.0, 8.0, 10.0), v3(1.0, 0.0, 0.0))
  assert_eq(held(near, beside_cut(1.0), 3.0), None)
  // one in the face at their end, which the round reaches, and further off in it
  let end = drilled(cut_cube(1.0), v3(3.5, 16.5, 20.0), v3(0.0, 0.0, -1.0))
  assert_eq(held(end, beside_cut(1.0), 3.0), None)
  // another cut, another radius, one edge of the two
  assert_eq(held(cut_cube(1.001), beside_cut(1.001), 3.0), None)
  assert_eq(held(cut_cube(1.0), beside_cut(1.0), 3.5), None)
  assert_eq(held(cut_cube(1.0), [beside_cut(1.0)[0]], 3.0), None)
}

///|
test "edges of one shape with two radii have them in place only" {
  let picks = beside_cut(1.0)
  let saved = SavedRadii::recorded(
    [cut_cube(1.0)],
    [(picks[0], 0.5), (picks[1], 1.0)],
    3.0,
  ).unwrap()
  assert_eq(
    saved.radii_for(cut_cube(1.0), EdgePicks::at(picks.rev()), 3.0),
    Some([1.0, 0.5]),
  )
  assert_eq(
    saved.radii_for(
      cut_cube(1.0, up=0.5),
      EdgePicks::at(beside_cut(1.0, up=0.5)),
      3.0,
    ),
    None,
  )
}

///|
test "radii no reduced round can have" {
  let body = cut_cube(1.0)
  let picks = beside_cut(1.0)
  let none = (radii : Array[Double], asked : Double) => {
    assert_true(
      SavedRadii::recorded([body], radii.mapi((i, r) => (picks[i], r)), asked)
      is None,
    )
  }
  let nan = @double.not_a_number
  none([], 3.0)
  none([3.0], 3.0)
  none([0.0, 0.5], 3.0)
  none([-1.0], 3.0)
  none([4.0, 0.5], 3.0)
  none([nan, 0.5], 3.0)
  none([1.0], nan)
  none([1.0], @double.infinity)
  assert_true(
    SavedRadii::recorded([body], [(v3(nan, 0.0, 0.0), 1.0)], 3.0) is None,
  )
  assert_true(SavedRadii::recorded([], [(picks[0], 1.0)], 3.0) is None)
}

///|
/// How far a round reaches: its radius on a right or a blunt edge, further on a sharp one.
test "a round reaches further on a sharp edge" {
  assert_true(reach_of(9.0, 0.0) is Some(r) && r > 9.0 && r < 9.2)
  assert_true(reach_of(9.0, 0.7) is Some(r) && r > 9.0 && r < 9.2)
  assert_true(reach_of(9.0, -0.5) is Some(r) && r >= 9.0 * 3.0.sqrt())
  assert_true(reach_of(9.0, -0.7) is None)
}
