// Rounds of edges that turn at a corner, one after another: the later one stops on the earlier
// one, which runs on over it. Volumes, areas and counts are the app's (0.70.0); the volume is also
// that of the section along each edge and, at each corner, of what lies under both rounds.

///|
/// A boss on a plate, or a hole through it, with its foot or rim rounded: first its two sides
/// along x, or one of them, then those along y.
fn turned_corner(
  size : (Double, Double, Double),
  hole : Bool,
  first : Double,
  second : Double,
  both : Bool,
) -> @brep.Brep raise {
  let (a, b, h) = size
  let z = if hole { 12.0 } else { 6.0 }
  let plate = a_box((0.0, 0.0, 0.0), (36.0, 36.0, z))
  let body = if hole {
    less(plate, a_box((10.0, 10.0, -1.0), (a, b, 14.0)))
  } else {
    combined(plate, a_box((10.0, 10.0, 5.0), (a, b, h + 1.0)), Union).0
  }
  let (x, y) = (10.0 + a / 2.0, 10.0 + b / 2.0)
  let along_x = [(x, 10.0, z)]
  let along_y = [(10.0 + a, y, z)]
  if both {
    along_x.push((x, 10.0 + b, z))
    along_y.push((10.0, y, z))
  }
  let body = fillet(body, at_points(along_x), first).body
  fillet(body, at_points(along_y), second).body
}

///|
test "a round beside an earlier one round a corner stops on it" {
  let boss = turned_corner((9.0, 10.0, 5.0), false, 2.4, 0.9, false)
  measures("boss", boss, 8239.130943092236, 3635.0284332436772, 1.0e-8)
  assert_eq(kernel_counts(boss), (13, 30, 20))
  let hole = turned_corner((9.0, 10.0, 0.0), true, 2.4, 0.9, false)
  measures("hole", hole, 14458.869056907763, 4585.028433243677, 1.0e-8)
  assert_eq(kernel_counts(hole), (12, 30, 20))
  let all = turned_corner((13.0, 9.0, 7.0), false, 2.5, 2.2, true)
  measures("all", all, 8653.5031413057, 3722.2899171975696, 1.0e-8)
  assert_eq(kernel_counts(all), (15, 36, 24))
}

///|
test "rounds of one radius made in turn meet as those made at once" {
  let one = turned_corner((11.0, 11.0, 8.0), false, 0.5, 0.5, false)
  measures("one", one, 8745.192293893799, 3803.4214585706704, 1.0e-8)
  assert_eq(kernel_counts(one), (13, 29, 19))
  for hole in [false, true] {
    let all = turned_corner((12.0, 13.0, 6.0), hole, 0.8, 0.8, true)
    let (volume, area) = if hole {
      (13672.936398772663, 4591.194329181881)
    } else {
      (8719.063601227337, 3739.1943291818807)
    }
    measures("all", all, volume, area, 1.0e-8)
    assert_eq(kernel_counts(all), (if hole { 14 } else { 15 }, 32, 20))
  }
}

///|
test "a round larger than the earlier one beside it is not made" {
  let made = Some(turned_corner((11.0, 11.0, 8.0), false, 1.5, 2.1, false)) catch {
    DressError::NotCovered(_) => None
    e => raise e
  }
  assert_true(made is None)
}
