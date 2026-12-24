// New in this port, not ported: rounds along open chains between curved faces
// (`rolling_open.mbt`). The sizes are the original application's (0.70.0) for the same design,
// the first four steps of its example `round-into-boss-wall`.

///|
/// A plate 80 by 60 and `h` thick, joined with `boss`.
fn plate_with(h : Double, boss : @brep.Brep) -> @brep.Brep raise DressError {
  let segs : Array[@values.Seg2] = [
    Line(a=v2(-40.0, -30.0), b=v2(40.0, -30.0)),
    Line(a=v2(40.0, -30.0), b=v2(40.0, 30.0)),
    Line(a=v2(40.0, 30.0), b=v2(-40.0, 30.0)),
    Line(a=v2(-40.0, 30.0), b=v2(-40.0, -30.0)),
  ]
  let joined = @boolean.boolean(drawn(segs, h), boss, Union) catch {
    _ => raise Broken("the plate")
  }
  guard joined.body is Some(plate) else { raise Broken("no plate") }
  plate
}

///|
test "a boss's foot on a rounded edge" {
  let boss = cylinder(v3(0.0, 26.0, 0.0), v3(0.0, 0.0, 1.0), 12.0, 30.0)
  let plate = plate_with(10.0, boss)
  let edged = fillet(plate, at_points([(-25.0, 30.0, 10.0)]), 2.0).body
  // up the wall, round the rounded edge and along the top
  let foot = at_points([(-11.313708498984761, 30.0, 5.0)])
  let made = fillet(edged, foot, 2.0, tangent_chain=true)
  measures("foot", made.body, 58386.4035975, 14177.234897, 1.0e-9)
  assert_eq(sizes(made.body), (13, 31, 20))
  assert_eq(made.faces.filter(f => f is Blend(_)).length(), 3)
}

///|
/// The design uc-087 of this port's own random ones: the round ends on the plate's side above
/// the plate, where the cone's edge in that side has to go on.
test "a cone's foot on a rounded edge" {
  let up = v3(0.0, 0.0, 1.0)
  let foot = v3(0.0, 27.14082297728698, 0.0)
  let cone = @primitives.make_cone(foot, up, 15.0, 9.0, 30.0).brep
  let plate = plate_with(10.0, cone)
  let edged = fillet(plate, at_points([(-25.0, 30.0, 10.0)]), 5.0).body
  let at = at_points([(-14.724982402461128, 30.0, 2.5)])
  let made = fillet(edged, at, 1.0, tangent_chain=true)
  measures("foot", made.body, 57838.2422749, 14035.9517768, 4.0e-9)
  assert_eq(sizes(made.body), (14, 33, 21))
}

///|
/// The last step of the example round_pieces_swept_under_a_degree: all edges lie in the flat
/// underside, and the walls run on smoothly into each other along creases that are splines.
test "a foot rounded along flats, rounds and a cone" {
  let body = round_pieces()
  let one = at_points([(17.4522107625, -6.8297390306, 3.7409977353)])
  let other = at_points([(17.4522107625, 6.8297390306, 3.7409977353)])
  let body = fillet(fillet(body, one, 13.0).body, other, 13.0).body
  let foot = at_points([
    (-15.0, 0.0, 0.0),
    (12.03277702, 8.9561307, 0.0),
    (12.03277702, -8.9561307, 0.0),
    (16.05933979, 5.77202673, 0.0),
    (16.05933979, -5.77202673, 0.0),
    (65.82916824, 4.66987298, 0.0),
    (65.82916824, -4.66987298, 0.0),
  ])
  let made = fillet(body, foot, 2.0, tangent_chain=true)
  measures("foot", made.body, 53582.681134276, 10720.741771, 4.0e-9)
  assert_eq(counted(made.body), (17, 39, 24))
  assert_eq(made.faces.filter(f => f is Blend(_)).length(), 7)
}
