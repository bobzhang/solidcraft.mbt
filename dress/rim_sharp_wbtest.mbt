// New in this port, not ported: shells whose wall is thicker than the round or the bevel all round
// a hole's rim, and walls outside a body part of which rises above an opened face. The volumes and
// areas are SolidCraft's, and of the last hole a closed formula's (the app refuses that one).

///|
fn sunk_block(
  size : @values.Vec3,
  at_ : @values.Vec3,
  diameter : Double,
  sunk : Double,
) -> @brep.Brep raise {
  hole(block_of(size.x, size.y, size.z), {
    position: at_,
    direction: v3(0.0, 0.0, -1.0),
    diameter,
    depth: None,
    kind: Countersink(diameter=sunk, angle=0.5 * PI),
  }).body
}

///|
test "a shell under a rounded countersink" {
  let rim = (at_ : @values.Vec3, sunk : Double) => {
    at_points([(at_.x + 0.5 * sunk, at_.y, at_.z)])
  }
  let c = v3(25.0, 28.0, 16.0)
  let body = sunk_block(v3(70.0, 56.0, 16.0), c, 4.0, 7.0)
  let body = fillet(body, rim(c, 7.0), 0.4).body
  let made = shell(body, FacePicks::at([]), 1.5)
  measures("closed", made.body, 16842.98522, 22462.858456, 1.0e-9)
  let c = v3(22.5, 25.0, 20.0)
  let body = sunk_block(v3(70.0, 50.0, 20.0), c, 4.0, 7.0)
  let body = fillet(body, rim(c, 7.0), 0.4).body
  let made = shell(body, FacePicks::at([v3(22.5, 30.5, 0.0)]), 2.0)
  measures("open below", made.body, 15989.0964585, 16497.4040626, 1.0e-9)
  // the round dies, and then the cone beside it
  let c = v3(20.435141, 21.882746, 18.732449)
  let body = sunk_block(
    v3(51.65395, 42.318482, 18.732449),
    c,
    4.998696,
    7.514756,
  )
  let body = fillet(body, rim(c, 7.514756), 1.766427).body
  let made = shell(body, FacePicks::at([v3(0.0, 14.106161, 6.24415)]), 2.208034)
  let (volume, _) = measure(made.body)
  assert_true((volume - 14729.878517764955).abs() < 1.0e-7)
}

///|
test "walls outside a post on an opened face" {
  let plate = block_of(60.0, 50.0, 15.0)
  let post = @primitives.make_cylinder(
      v3(25.0, 25.0, 14.0),
      v3(0.0, 0.0, 1.0),
      6.0,
      8.0,
    ).brep
  let body = with_pin(plate, post, Union)
  let made = shell(body, FacePicks::at([v3(1.5, 1.5, 15.0)]), 2.0, side=Outside)
  // the plate's tray and the post's cap, the lowest 2 * 2 + 1 of its wall gone
  measures(
    "outside",
    made.body,
    13752.0 + 578.053048261,
    14224.0 + 678.584013175,
    1.0e-9,
  )
}
