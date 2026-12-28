// New in this port, not ported: blends that end where a round wall has its seam close by, against
// what SolidCraft's app (0.70.0) gives.

///|
fn hub_and_arm(
  radius : Double,
  height : Double,
  length : Double,
  half : Double,
  thick : Double,
) -> @brep.Brep raise {
  let hub = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      radius,
      height,
    ).brep
  let arm = @primitives.make_box(
      v3(0.0, -half, 0.0),
      v3(length, 2.0 * half, thick),
    ).brep
  combined(hub, arm, Union).0
}

///|
/// The arm's side meets the hub 2.4 degrees from the hub's seam.
test "chamfers of an arm's two edges, up to a hub's seam" {
  for
    case in [
      (3.0, 2.8, 3479.79737419, 2957.34172996),
      (3.0, 3.0, 3424.47178488, 2945.88362326),
      (9.0, 2.8, 7017.67052511, 3473.81956221),
      (9.0, 3.0, 6962.34493579, 3462.36145551),
    ] {
    let (height, distance, volume, area) = case
    let body = hub_and_arm(13.7, height, 60.0, 7.4, 3.0)
    let made = chamfer(
      body,
      at_points([(37.0, -7.4, 0.0), (37.0, 7.4, 0.0)]),
      distance,
    )
    let (v, a) = measure(made.body)
    assert_true((v - volume).abs() < 1.0e-7)
    assert_true((a - area).abs() < 1.0e-7)
  }
}

///|
/// The arc round the hub ends 2.7 and 0.2 degrees from the seam. The areas are those of an integral
/// made apart from this package: the app's are 3.6e-6 and 4.4e-6 larger.
test "a chamfer round a hub up to its arm, beside the seam" {
  for
    case in [
      (10.8, 15.3, 32.1, 5.8, 8.2, 4.9, 7145.02904975, 2489.44555152),
      (17.3, 33.5, 54.3, 9.9, 3.8, 3.8, 33784.111368, 7130.47116412),
    ] {
    let (radius, height, length, half, thick, distance, volume, area) = case
    let made = chamfer(
      hub_and_arm(radius, height, length, half, thick),
      at_points([(-radius, 0.0, 0.0)]),
      distance,
      tangent_chain=true,
    )
    let (v, a) = measure(made.body)
    assert_true((v - volume).abs() < 1.0e-6)
    assert_true((a - area).abs() < 2.0e-7)
  }
}

///|
/// The post stands beside the other piece of the arc than the picked one.
test "a chamfer of half a rim that ends within a post, past the wall's seam" {
  let disc = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      11.0,
      7.0,
    ).brep
  let away = @primitives.make_box(v3(-20.0, -20.0, -1.0), v3(20.0, 40.0, 9.0)).brep
  let post = @primitives.make_cylinder(
      v3(8.789, 2.719, 6.0),
      v3(0.0, 0.0, 1.0),
      0.6,
      4.0,
    ).brep
  let body = combined(combined(disc, away, Difference).0, post, Union).0
  let made = chamfer(
    body,
    at_points([(6.837709650977308, 8.616596005902318, 7.0)]),
    2.0,
  )
  let (v, a) = measure(made.body)
  assert_true((v - 1268.931160686964).abs() < 1.0e-9)
  assert_true((a - 741.8709011116237).abs() < 1.0e-5)
}
