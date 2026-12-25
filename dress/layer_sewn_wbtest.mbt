// New in this port, not ported: the numbers SolidCraft 1.0.1's own app gives for the same designs.

///|
/// A post and an arm on it, both chamfered at the bottom, and the valleys between the two
/// chamfers' faces rounded up to where the post's wall and the arm's side meet them. Which of the
/// two the app stops at shows in the volume: at y < 0 the arm's side, at y > 0 the post's wall for
/// an arm to the right, and the other way round for one to the left.
test "a round between two chamfers up to the wall and the side above them" {
  let right = [(17.279154327930325, -9.770021786647494, 2.65)]
  let left = [(17.279154327930325, 9.770021786647494, 2.65)]
  let turned = [(-17.279154327930325, 9.770021786647494, 2.65)]
  for
    case in [
      (
        "at the arm's side", 1.0, false, right, 58795.20483220434, 8940.578975512,
      ),
      ("the arm first", 1.0, true, right, 58795.204832204, 8940.57897551),
      ("at the post's wall", 1.0, false, left, 58795.21499563, 8940.54278142),
      ("both", 1.0, false, [..right, ..left], 58795.962633009, 8939.9081956),
      (
        "an arm to the left", -1.0, false, turned, 58795.204832204, 8940.57897554,
      ),
    ] {
    let (name, way, arm_first, at, volume, area) = case
    let post = pin(22.5, 35.5, 0.0, 0.0, 0.0)
    let arm = a_box(
      (if way > 0.0 { 0.0 } else { -39.8 }, -11.3, 0.0),
      (39.8, 22.6, 10.2),
    )
    let body = if arm_first {
      combined(arm, post, Union).0
    } else {
      combined(post, arm, Union).0
    }
    let body = chamfer(
        body,
        at_points([(-22.5 * way, 0.0, 0.0)]),
        5.3,
        tangent_chain=true,
      ).body
    let body = chamfer(
        body,
        at_points([(31.15 * way, -11.3, 0.0), (31.15 * way, 11.3, 0.0)]),
        5.3,
        side=Angle(@values.TAU / 12.0),
      ).body
    measures(name, fillet(body, at_points(at), 2.0).body, volume, area, 1.0e-8)
  }
}

///|
/// The same where the arm's chamfer is the lower one, so that three faces meet at the valley's end
/// with a second valley between the post's chamfer and the arm's side; and where both are as high
/// as each other or as the arm, with a radius that carries the round far past its edge.
test "a round between chamfers of other heights" {
  for
    case in [
      (
        "the arm's chamfer lower",
        (10.6, 24.5),
        (42.0, 2.3, 6.8),
        (3.5, 1.8, 30.0),
        [(7.799373700140611, -1.7803847577293368, 0.9)],
        1.0,
        9233.962898746313,
        2873.449069651524,
      ),
      (
        "lower, and both",
        (20.6, 34.0),
        (72.4, 12.0, 9.5),
        (4.6, 1.9, 20.0),
        [
          (12.30778059835128, -11.654228277447107, 0.95),
          (12.30778059835128, 11.654228277447107, 0.95),
        ],
        1.0,
        56347.14779651145,
        10303.194103433812,
      ),
      (
        "as high as the arm, a large radius",
        (17.3, 36.7),
        (43.8, 5.6, 4.2),
        (4.2, 4.2, 45.0),
        [(14.791551642745262, -3.5, 2.1), (14.791551642745262, 3.5, 2.1)],
        6.2,
        34472.9253180586,
        6298.78488230625,
      ),
      (
        "on the other side only, 30 degrees",
        (14.0, 24.2),
        (21.9, 3.5, 7.6),
        (3.1, 3.1, 30.0),
        [(12.1744, 2.6051, 1.55)],
        1.8,
        14915.26950046,
        3419.05634773,
      ),
    ] {
    let (
      name,
      (r, h),
      (long, half, high),
      (low, side, angle),
      at,
      radius,
      volume,
      area,
    ) = case
    let body = combined(
        pin(r, h, 0.0, 0.0, 0.0),
        a_box((0.0, -half, 0.0), (long, 2.0 * half, high)),
        Union,
      ).0
    let body = chamfer(
        body,
        at_points([(-r, 0.0, 0.0)]),
        low,
        tangent_chain=true,
      ).body
    let x = 0.5 * (r + long)
    let body = chamfer(
        body,
        at_points([(x, -half, 0.0), (x, half, 0.0)]),
        side,
        side=Angle(angle * @values.TAU / 360.0),
      ).body
    measures(
      name,
      fillet(body, at_points(at), radius).body,
      volume,
      area,
      1.0e-8,
    )
  }
}
