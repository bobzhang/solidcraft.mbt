// New in this port, not ported: rounds and chamfers round a post beside an arm or another boss,
// with the numbers SolidCraft's own app gives for the same designs.

///|
/// A post with an arm across half of it.
fn post_and_arm(
  post : (Double, Double),
  arm : (Double, Double, Double),
) -> @brep.Brep raise {
  let (r, h) = post
  let (length, half, high) = arm
  let box_ = @primitives.make_box(
      v3(0.0, -half, 0.0),
      v3(length, 2.0 * half, high),
    ).brep
  with_pin(pin(r, h, 0.0, 0.0, 0.0), box_, Union)
}

///|
test "both pieces of a rim are longer than its round" {
  let body = post_and_arm((22.4, 16.6), (53.1, 7.88, 10.2))
  let picks = at_points([(0.0, -22.4, 0.0)])
  let made = fillet(body, picks, 1.6, tangent_chain=true).body
  measures("arm", made, 31110.5693270193, 7037.91289221188, 4.0e-9)
  assert_eq(counted(made), (9, 20, 13))
  // a boss's foot, which another boss interrupts
  let block = @primitives.make_box(v3(-40.0, -40.0, 0.0), v3(80.0, 80.0, 20.0)).brep
  let one = with_pin(block, pin(10.0, 10.0, 0.0, 0.0, 20.0), Union)
  let body = with_pin(one, pin(4.0, 10.0, -7.0, 0.0, 20.0), Union)
  let picks = at_points([(10.0, 0.0, 20.0)])
  let made = fillet(body, picks, 0.5, tangent_chain=true).body
  measures("boss", made, 131188.997445394, 19824.2882278337, 4.0e-9)
  assert_eq(counted(made), (11, 24, 16))
}

///|
test "a piece of a rim shorter than its round" {
  let body = post_and_arm((9.4, 22.5), (18.3, 3.26, 16.4))
  let picks = at_points([(0.0, -9.4, 0.0)])
  let made = fillet(body, picks, 3.3, tangent_chain=true).body
  measures("arm", made, 7106.41355798143, 2237.37905431601, 4.0e-9)
  assert_eq(counted(made), (8, 18, 12))
}
