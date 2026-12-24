// New in this port, not ported: rounds between two curved walls, with the reference
// application's numbers for the same bodies.

///|
/// `a` with `b` joined to it or cut from it, and the edge at `p` rounded.
fn rounded_where_met(
  name : String,
  a : @brep.Brep,
  b : @brep.Brep,
  joined : Bool,
  p : (Double, Double, Double),
  radius : Double,
  want : (Double, Double, Int32, Int32),
) -> Unit raise {
  let (body, _) = combined(a, b, if joined { Union } else { Difference })
  let made = fillet(body, at_points([p]), radius, tangent_chain=true)
  let (volume, area, faces, edges) = want
  measures(name, made.body, volume, area, 5.0e-9)
  assert_eq(
    (made.body.faces.length(), made.body.edges.length()),
    (faces, edges),
  )
  // the round alone is new
  assert_true(
    made.faces.iter().all(f => f is (Operand(_) | Blend(..))),
    msg=name,
  )
}

///|
test "rounds where two pipes meet" {
  let pipe = cylinder(v3(-60.0, 0.0, 0.0), v3(1.0, 0.0, 0.0), 15.0, 120.0)
  let drill = cylinder(
    v3(-13.680805733026748, 3.0, -37.58770483143634),
    v3(0.3420201433256687, 0.0, 0.9396926207859084),
    10.5,
    100.0,
  )
  rounded_where_met(
    "a slanted hole",
    pipe,
    drill,
    false,
    (2.3797642044348013, 13.5, 6.5383484153110105),
    0.3,
    (74777.0291724, 13598.5320368, 7, 15),
  )
  let pipe = cylinder(v3(-60.0, 0.0, 0.0), v3(1.0, 0.0, 0.0), 10.0, 120.0)
  rounded_where_met(
    "a branch",
    pipe,
    cylinder(v3(0.0, 2.0, 0.0), v3(0.0, 0.0, 1.0), 7.0, 60.0),
    true,
    (0.0, 9.0, 4.358898943540674),
    1.0,
    (45542.5014472, 10415.1613126, 8, 15),
  )
  // a ball as large as the hole
  rounded_where_met(
    "a wide mouth",
    pipe,
    cylinder(v3(0.0, 0.0, 0.0), v3(0.0, 0.0, 1.0), 3.0, 60.0),
    false,
    (0.0, 3.0, 9.539392014169456),
    3.0,
    (37300.3265408, 8308.40888808, 6, 11),
  )
}

///|
test "rounds where a pipe meets a ball or a cone" {
  let ball = @primitives.make_sphere(v3(0.0, 0.0, 0.0), 12.0).brep
  let up = v3(0.0, 0.0, 1.0)
  let zero = v3(0.0, 0.0, 0.0)
  rounded_where_met(
    "a drilled ball",
    ball,
    cylinder(zero, up, 3.0, 40.0),
    false,
    (3.0, 0.0, 11.61895003862225),
    0.5,
    (6902.25660963, 2020.57236844, 5, 9),
  )
  let ball = @primitives.make_sphere(v3(0.0, 0.0, 0.0), 20.0).brep
  rounded_where_met(
    "a ball on a rod",
    ball,
    cylinder(zero, up, 3.0, 40.0),
    true,
    (3.0, 0.0, 19.77371993328519),
    0.3,
    (34079.2542901, 5406.0153151, 5, 9),
  )
  let cone = @primitives.make_cone(zero, up, 20.0, 14.0, 30.0).brep
  rounded_where_met(
    "a drilled cone",
    cone,
    cylinder(v3(0.0, 0.0, 12.0), v3(1.0, 0.0, 0.0), 5.0, 40.0),
    false,
    (16.6, 0.0, 17.0),
    0.5,
    (26149.4890332, 5669.30418267, 8, 15),
  )
  let cone = @primitives.make_cone(zero, up, 20.0, 8.0, 30.0).brep
  rounded_where_met(
    "a cone on a rod",
    cone,
    cylinder(v3(0.0, 0.0, -10.0), up, 16.0, 60.0),
    true,
    (16.0, 0.0, 10.0),
    1.0,
    (50433.2684345, 8305.07429511, 8, 13),
  )
}

///|
/// A round too large for the pipe beside it is refused, never made.
test "rounds too large between two pipes" {
  let pipe = cylinder(v3(-60.0, 0.0, 0.0), v3(1.0, 0.0, 0.0), 10.0, 120.0)
  let hole = cylinder(v3(0.0, 0.0, -40.0), v3(0.0, 0.0, 1.0), 7.0, 100.0)
  let (body, _) = combined(pipe, hole, Difference)
  for r in [8.0, 12.0, 60.0] {
    ignore(
      fillet(
        body,
        at_points([(0.0, 7.0, 7.14142842854285)]),
        r,
        tangent_chain=true,
      ),
    ) catch {
      NotCovered(_) | Refused(_) => continue
      e => fail("\{r}: \{e}")
    }
    fail("\{r}: made a body")
  }
}
