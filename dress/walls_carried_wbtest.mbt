// Rounds of a lever's top edges beside bosses that the original builds with their walls carried
// down: new in this port. What is refused, and where the wall's parts begin, are the answers of
// SolidCraft's own app to levers made for it.

///|
/// A web 40 long, 20 wide and `high` high between two bosses of radius 10, `one` and `other` high.
fn low_lever(high : Double, one : Double, other : Double) -> @brep.Brep raise {
  let mut body = a_box((0.0, -10.0, 0.0), (40.0, 20.0, high))
  for boss in [(0.0, one), (40.0, other)] {
    let boss = @primitives.make_cylinder(
      v3(boss.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      10.0,
      boss.1,
    )
    body = combined(body, boss.brep, Union).0
  }
  body
}

///|
/// The counts of its two top edges' rounds, or what is said instead.
fn both_rounds(
  high : Double,
  one : Double,
  other : Double,
  r : Double,
) -> Result[(Int32, Int32, Int32), String] raise {
  let picks = at_points([(20.0, -10.0, high), (20.0, 10.0, high)])
  let body = low_lever(high, one, other)
  Ok(counted(fillet(body, picks, r, tangent_chain=true).body)) catch {
    Refused(why) => Err(why)
    e => raise e
  }
}

///|
test "how high a wall has to stand beside a round that ends on it" {
  let refused : Result[(Int32, Int32, Int32), String] = Err(
    "the fillet is larger than the faces beside its edges allow, at the edge at (20.000, -10.000, 8.000): the blend runs off a face into the material",
  )
  let parted : Result[(Int32, Int32, Int32), String] = Ok((14, 32, 20))
  let r = 1.4
  assert_eq(both_rounds(8.0, 8.0 + 1.49 * r, 14.0, r), refused)
  assert_eq(both_rounds(8.0, 8.0 + 1.51 * r, 14.0, r), parted)
  // a round too thin to leave a part of the wall asks as much
  assert_eq(both_rounds(8.0, 8.8, 16.0, 0.6), refused)
  // and how far down
  assert_true(both_rounds(1.24 * r, 14.0, 14.0, r) is Err(_))
  assert_eq(both_rounds(1.26 * r, 14.0, 14.0, r), parted)
}

///|
test "which rounds leave a part of the wall" {
  for case in [(0.0832, false), (0.0834, true), (0.1999, true), (0.2001, false)] {
    let (share, parted) = case
    let made = both_rounds(8.0, 16.0, 16.0, 10.0 * share)
    assert_eq(made, Ok(if parted { (14, 32, 20) } else { (10, 24, 16) }))
  }
}

///|
test "a wall's part is a face of the round" {
  let body = low_lever(8.0, 16.0, 16.0)
  let picks = at_points([(20.0, -10.0, 8.0), (20.0, 10.0, 8.0)])
  let made = fillet(body, picks, 1.5, tangent_chain=true)
  let mut parts = 0
  for i, f in made.body.faces {
    if made.faces[i] is Blend(..) && f.surface is Spline(..) {
      parts += 1
    }
  }
  assert_eq(parts, 4)
  made.body.validate_built()
}

///|
test "the round of one edge alone asks for no more than itself" {
  let picks = at_points([(20.0, -10.0, 8.0)])
  for boss in [8.4, 16.0] {
    let made = fillet(
      low_lever(8.0, boss, 14.0),
      picks,
      1.4,
      tangent_chain=true,
    )
    assert_eq(counted(made.body), (9, 21, 14))
  }
}

///|
test "how thin a round the original still builds beside a wall" {
  for
    case in [
      (0.0999, true),
      (0.1, false),
      (0.2, false),
      (0.357, false),
      (0.358, true),
    ] {
    let (r, builds) = case
    assert_eq(both_rounds(8.0, 16.0, 16.0, r) is Ok(_), builds)
  }
  // one it takes no wedge for asks nothing of the wall's height
  assert_true(both_rounds(8.0, 8.05, 16.0, 0.08) is Ok(_))
  assert_true(both_rounds(8.0, 8.05, 16.0, 0.12) is Err(_))
}
