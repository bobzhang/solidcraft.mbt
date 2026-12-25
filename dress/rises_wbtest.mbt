// New in this port, not ported: walls outside a body part of which rises above an opened face.

///|
test "walls outside a post on an opened face are refused" {
  let plate = block_of(60.0, 50.0, 15.0)
  let post = @primitives.make_cylinder(
      v3(25.0, 25.0, 14.0),
      v3(0.0, 0.0, 1.0),
      6.0,
      8.0,
    ).brep
  let body = with_pin(plate, post, Union)
  let top = FacePicks::at([v3(1.5, 1.5, 15.0)])
  let refused = side => {
    try shell(body, top, 2.0, side~) catch {
      NotCovered(_) => true
      _ => false
    } noraise {
      _ => false
    }
  }
  assert_true(refused(Outside))
  assert_true(refused(Both))
  // opened below, nothing rises over it
  ignore(shell(body, FacePicks::at([v3(1.5, 1.5, 0.0)]), 2.0, side=Outside))
}
