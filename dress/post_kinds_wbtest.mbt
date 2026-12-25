// New in this port, not ported: chamfers beside a post of round and flat walls, with the numbers
// SolidCraft 1.0.1's own app gives for the same designs.

///|
/// `body` with a post of radius 1, round towards smaller y with `front`, its axis at (x, y).
fn with_post(
  body : @brep.Brep,
  x : Double,
  y : Double,
  front : Bool,
) -> @brep.Brep raise {
  let post = pin(1.0, 4.0, x, y, 9.0)
  let block = a_box(
    (x - 1.0, if front { y } else { y - 2.0 }, 9.0),
    (2.0, 2.0, 4.0),
  )
  combined(combined(body, post, Union).0, block, Union).0
}

///|
test "a post of round and flat walls hangs over a chamfer that reaches a flat one" {
  let edge = at_points([(2.0, 0.0, 10.0)])
  let plate = a_box((0.0, 0.0, 0.0), (20.0, 14.0, 10.0))
  let front = with_post(plate, 9.1, 2.0, true)
  let back = with_post(plate, 9.1, 2.5, false)
  for
    case in [
      (front, 2.1, 2772.6123889804, 1241.95332976, (13, 31, 20)),
      (front, 3.0, 2726.7123889804, 1230.41918436, (13, 31, 20)),
      (back, 0.8, 2810.3123889804, 1258.61219496, (13, 31, 20)),
      (back, 2.4, 2759.1123889804, 1241.14702895, (13, 31, 20)),
      (back, 2.8, 2743.6017077536, 1234.769829, (12, 30, 20)),
    ] {
    let (body, d, volume, area, counts) = case
    let made = chamfer(body, edge, d).body
    measures("chamfered by \{d}", made, volume, area, 1.0e-8)
    assert_eq(counted(made), counts)
  }
  // the round wall alone is too near
  for d in [1.3, 1.9] {
    let why = try chamfer(front, edge, d) catch {
      Refused(why) => why
      e => e.to_string()
    } noraise {
      _ => "built"
    }
    assert_eq(
      why, "the chamfer is larger than the faces beside its edges allow; the largest distance that fits is 1 mm",
    )
  }
}

///|
test "a post of round and flat walls hangs over a chamfer of a curved edge that reaches a flat one" {
  let edge = at_points([(10.0, 0.0, 10.0)])
  let rod = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      10.0,
      10.0,
    ).brep
  let front = with_post(rod, 0.0, 7.5, true)
  let back = with_post(rod, 0.0, 8.0, false)
  for
    case in [
      (front, 1.3, 3107.5128197445, 1237.29157815, (10, 21, 13)),
      (front, 2.4, 2991.8257646711, 1195.91984217, (10, 21, 13)),
      (back, 2.4, 2991.8257646711, 1193.06142552, (10, 21, 13)),
      (back, 1.39004, 3100.415453851, 1231.28917464, (10, 21, 13)),
    ] {
    let (body, d, volume, area, counts) = case
    let made = chamfer(body, edge, d).body
    measures("chamfered by \{d}", made, volume, area, 1.0e-8)
    assert_eq(counted(made), counts)
  }
  // near 55 degrees of the round wall, where the app goes over from the one way to the other
  let refused = try chamfer(back, edge, 1.386053) catch {
    NotCovered(_) => true
    _ => false
  } noraise {
    _ => false
  }
  assert_true(refused)
}

///|
/// The app counts two edges and a corner less: its band is in two faces of one cone.
test "a post is carried down where a curved edge's chamfer reaches little of its round wall" {
  for
    case in [
      (20.0, 1.0, 18.0, 1.394617, 12463.790457755, 3692.44813673),
      (6.0, 2.0, 3.0, 1.448797, 1137.6201682457, 611.945908524),
    ] {
    let (radius, r, y, d, volume, area) = case
    let rod = pin(radius, 10.0, 0.0, 0.0, 0.0)
    let body = combined(rod, pin(r, 4.0, 0.0, y, 9.0), Union).0
    let body = combined(
        body,
        a_box((-r, y - 2.0, 9.0), (2.0 * r, 2.0, 4.0)),
        Union,
      ).0
    let made = chamfer(body, at_points([(radius, 0.0, 10.0)]), d).body
    measures("chamfered by \{d}", made, volume, area, 1.0e-8)
    assert_eq(counted(made), (9, 20, 13))
  }
}
