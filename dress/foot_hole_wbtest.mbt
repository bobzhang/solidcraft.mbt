// New in this port, not ported: chamfers at a wall's foot over a hole in the floor, with the numbers
// SolidCraft's own app gives for the same designs.

///|
/// A block with a wall on it, and its floor drilled from below up to `top`.
fn drilled_floor(
  floor : (Double, Double, Double),
  wall : ((Double, Double, Double), (Double, Double, Double)),
  hole : (Double, Double, Double),
  bottom : Double,
  top : Double,
) -> @brep.Brep raise {
  let body = combined(
      a_box((0.0, 0.0, 0.0), floor),
      a_box(wall.0, wall.1),
      Union,
    ).0
  let drill = @primitives.make_cylinder(
      v3(hole.0, hole.1, bottom),
      v3(0.0, 0.0, 1.0),
      hole.2,
      top - bottom,
    ).brep
  combined(body, drill, Difference).0
}

///|
test "a hole right through stays open under a chamfer at a wall's foot" {
  as_the_app(
    "f462031",
    chamfer(
      drilled_floor(
        (25.0, 17.0, 4.0),
        ((0.0, 8.0, 3.0), (25.0, 9.0, 10.0)),
        (8.9, 6.85, 0.21),
        -1.0,
        5.0,
      ),
      at_points([(2.0, 8.0, 4.0)]),
      2.0,
      tangent_chain=true,
    ).body,
    (3774.3280604552865, 1778.775626980421),
    (10, 24, 16),
  )
  as_the_app(
    "f462097",
    chamfer(
      drilled_floor(
        (24.0, 20.0, 4.0),
        ((0.0, 8.0, 3.0), (24.0, 12.0, 12.0)),
        (15.2, 6.999, 0.319),
        -1.0,
        5.0,
      ),
      at_points([(2.0, 8.0, 4.0)]),
      2.2,
      tangent_chain=true,
    ).body,
    (5144.4179233194955, 2087.5592157240444),
    (10, 24, 16),
  )
}

///|
/// The app fills a blind hole and says nothing of it, so none is made here.
test "a blind hole under a chamfer at a wall's foot" {
  let body = drilled_floor(
    (25.0, 17.0, 4.0),
    ((0.0, 8.0, 3.0), (25.0, 9.0, 10.0)),
    (8.9, 6.85, 0.21),
    2.0,
    5.0,
  )
  let made = try
    chamfer(body, at_points([(2.0, 8.0, 4.0)]), 2.0, tangent_chain=true)
  catch {
    NotCovered(why) | Refused(why) => why
    _ => "another error"
  } noraise {
    _ => "made"
  }
  inspect(made, content="a blend larger than the faces beside its edges")
}
