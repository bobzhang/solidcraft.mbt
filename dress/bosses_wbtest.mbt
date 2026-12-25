// New in this port, not ported: chamfers and rounds that end within a boss. The numbers are
// SolidCraft's app's for the same designs.

///|
fn pinned_disc(
  r : Double,
  h : Double,
  x : Double,
  y : Double,
  pin : Double,
) -> @brep.Brep raise {
  let up = v3(0.0, 0.0, 1.0)
  let disc = @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, r, h).brep
  let boss = @primitives.make_cylinder(v3(x, y, h - 1.0), up, pin, 4.0).brep
  combined(disc, boss, Union).0
}

///|
fn posted_block(corner : @values.Vec3, size : @values.Vec3) -> @brep.Brep raise {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(20.0, 10.0, 10.0)).brep
  combined(block, @primitives.make_box(corner, size).brep, Union).0
}

///|
test "a chamfer of a rim is cut straight through under a pin" {
  let body = pinned_disc(7.0, 6.0, -6.043, 0.0, 0.528)
  let made = chamfer(body, EdgePicks::at([v3(7.0, 0.0, 6.0)]), 1.2)
  let (v, a) = measure(made.body)
  assert_true((v - 896.3980208746972).abs() < 1.0e-6 * v)
  assert_true((a - 550.3132679292452).abs() < 1.0e-6 * a)
  assert_eq(made.body.faces.length(), 7)
}

///|
test "a chamfer of a straight edge is cut straight through under a square post" {
  // the post stands 0.4 to 1.4 back from the edge, the chamfer reaches 0.5
  let body = posted_block(v3(10.0, 0.4, 9.0), v3(1.0, 1.0, 3.0))
  let made = chamfer(body, EdgePicks::at([v3(2.0, 0.0, 10.0)]), 0.5)
  let (v, _) = measure(made.body)
  assert_true((v - (2000.0 + 2.0 - 20.0 * 0.125)).abs() < 1.0e-9 * v)
  assert_eq(made.body.faces.length(), 13)
}

///|
fn why_not(make : () -> Dressed raise DressError) -> String {
  ignore(make()) catch {
    e => return e.to_string()
  }
  "made a body"
}

///|
/// The app's words, for the same designs.
test "no G2 or chord round ends within a pin, and no G2 round within a hole" {
  let up = v3(0.0, 0.0, 1.0)
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(20.0, 12.0, 9.0)).brep
  let picks = EdgePicks::at([v3(2.0, 0.0, 9.0)])
  let pin = @primitives.make_cylinder(v3(7.0, 1.15, 8.0), up, 0.35, 4.0).brep
  let pinned = combined(block, pin, Union).0
  inspect(
    why_not(() => fillet(pinned, picks, 1.2, style=Curvature)),
    content="the G2 fillet is larger than the faces beside its edges allow, at the edge at (10.000, 0.000, 9.000), limited by the face containing (7.000, 0.800, 9.000): the blend runs off a face into the material; it builds at a radius of 0.79 mm",
  )
  let pin = @primitives.make_cylinder(v3(11.0, 0.56, 8.0), up, 0.168, 4.0).brep
  let pinned = combined(block, pin, Union).0
  inspect(
    why_not(() => fillet(pinned, picks, 0.8, style=Chord)),
    content="the chord fillet is larger than the faces beside its edges allow, at the edge at (10.000, 0.000, 9.000), limited by the face containing (11.000, 0.392, 9.000): the blend runs off a face into the material; it builds at a chord width of 0.544372 mm",
  )
  let bore = @primitives.make_cylinder(v3(7.0, 1.15, -1.0), up, 0.35, 11.0).brep
  inspect(
    why_not(() => fillet(less(block, bore), picks, 1.2, style=Curvature)),
    content="SMLib G2 fillet: operation: the blend failed (status 1001): unsupported: a blend past its faces lies on the body's boundary away from its creases: a blend past its faces lies on the body's boundary away from its creases, at the edge at (10.000, 0.000, 9.000)",
  )
  // a chord round past a hole is made
  ignore(fillet(less(block, bore), picks, 1.2 * 2.0.sqrt(), style=Chord))
}

///|
test "a rim's round that ends within two pins goes all round, with a word" {
  let up = v3(0.0, 0.0, 1.0)
  let one = pinned_disc(9.0, 7.0, -2.0, 8.05, 0.23)
  let rim = EdgePicks::at([v3(9.0, 0.0, 7.0)])
  ignore(fillet(one, rim, 0.9))
  let pin = @primitives.make_cylinder(v3(2.0, 8.05, 6.0), up, 0.23, 4.0).brep
  let two = combined(one, pin, Union).0
  let made = fillet(two, rim, 0.9)
  assert_true(made.warning.contains(WHOLE_RIM))
  // the second takes as much as the first
  let (none, _) = measure(
    fillet(
      @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, 9.0, 7.0).brep,
      rim,
      0.9,
    ).body,
  )
  let (first, _) = measure(fillet(one, rim, 0.9).body)
  let (both, _) = measure(made.body)
  assert_true((both - 2.0 * first + none).abs() < 1.0e-6)
}
