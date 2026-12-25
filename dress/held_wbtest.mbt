// New in this port, not ported: rounds held at the far edge of a wall lower than they are
// (`held.mbt`). Volumes by hand: per length the area under the arc, from the wall to where the
// ball touches the floor, and at each mitred corner twice that area's moment about the wall.

///|
/// A floor 36 by 36 and 8 high with a boss 8 by 6 and 6 high on it.
fn low_boss() -> @brep.Brep raise {
  let floor = a_box((0.0, 0.0, 0.0), (36.0, 36.0, 8.0))
  combined(floor, a_box((11.0, 12.0, 7.0), (8.0, 6.0, 7.0)), Union).0
}

///|
/// The area under the arc of radius `r` held `h` up a wall.
fn under_held_arc(r : Double, h : Double) -> Double {
  let l = (2.0 * r * h - h * h).sqrt()
  integral(l, x => r - (r * r - (l - x) * (l - x)).sqrt())
}

///|
let boss_foot : Array[(Double, Double, Double)] = [
  (15.0, 12.0, 8.0),
  (19.0, 15.0, 8.0),
  (15.0, 18.0, 8.0),
  (11.0, 15.0, 8.0),
]

///|
test "a round higher than the boss beside it is held at its top" {
  let body = low_boss()
  for r in [7.0, 9.0, 14.0] {
    let made = fillet(body, at_points([(15.0, 12.0, 8.0)]), r).body
    let want = 10656.0 + 8.0 * under_held_arc(r, 6.0)
    let (v, _) = measure(made)
    assert_true((v - want).abs() < 1.0e-6 * want)
    assert_eq(counted(made), (11, 24, 16))
  }
  // the app's own numbers
  let seven = fillet(body, at_points([(15.0, 12.0, 8.0)]), 7.0).body
  measures("seven", seven, 10736.486611428, 3908.63315746, 1.0e-10)
}

///|
test "rounds round a boss that is lower than they are aren't covered" {
  // the app builds them at 8.2 and 8.6, and at 8.4 it doesn't
  let made = Some(fillet(low_boss(), at_points(boss_foot), 9.0)) catch {
    NotCovered(_) => None
    e => raise e
  }
  assert_true(made is None)
}

///|
test "a round that is to fit isn't made smaller where nothing is in its way" {
  // the rounds of a boss's foot run away from each other, whatever its width
  let body = low_boss()
  let exact = fillet(body, at_points(boss_foot), 5.0)
  let fitted = fillet_to_fit(body, at_points(boss_foot), 5.0)
  assert_eq(fitted.warning, "")
  assert_eq(measure(fitted.body), measure(exact.body))
}

///|
/// A step 5 high whose top falls away behind its edge by 10 degrees.
fn falling_step() -> @brep.Brep raise {
  let corners = [
    v2(0.0, 0.0),
    v2(42.0, 0.0),
    v2(42.0, 12.0),
    v2(20.0, 12.0),
    v2(20.0, 17.0),
    v2(0.0, 13.4735),
  ]
  let segs : Array[@values.Seg2] = Array::makei(corners.length(), i => {
    Line(a=corners[i], b=corners[(i + 1) % corners.length()])
  })
  drawn(segs, 8.2)
}

///|
test "a round isn't held where that leaves less than a square edge" {
  let edge = at_points([(20.0, 12.0, 4.1)])
  let made = fillet(falling_step(), edge, 6.75).body
  measures("held", made, 4733.2459073211, 2073.63312316, 1.0e-10)
  assert_eq(counted(made), (8, 18, 12))
  // here the app carries the wall on and has a face more
  let sharp = Some(fillet(falling_step(), edge, 6.0)) catch {
    NotCovered(_) => None
    e => raise e
  }
  assert_true(sharp is None)
}
