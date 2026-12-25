// Rims blended past the side of the plate they are in: after the original's own tests
// (crates/kernel-solidcore/src/blend.rs, a_rim_s_blend_past_the_plate_s_side_builds_after_step_
// on_either_side, and crates/engine/src/tests/rim_blend_past_the_side_saved.rs), on plates made
// here instead of read from a STEP file. The counts are those of SolidCraft's own app.

///|
/// The integral of `f` over `[0, b]` (Simpson).
fn integral(b : Double, f : (Double) -> Double) -> Double {
  let n = 2000
  let step = b / n.to_double()
  let mut sum = 0.0
  for i in 0..<=n {
    let weight = if i == 0 || i == n {
      1.0
    } else {
      (2 + 2 * (i % 2)).to_double()
    }
    sum += weight * f(step * i.to_double())
  }
  sum * step / 3.0
}

///|
/// The area of the disc of radius `rho` on the near side of a line `gap` from its centre.
fn disc_within(rho : Double, gap : Double) -> Double {
  let past = if rho <= gap {
    0.0
  } else {
    let up = (rho * rho - gap * gap).sqrt()
    rho * rho * @det.atan2(up, gap) - gap * up
  }
  PI * rho * rho - past
}

///|
/// A 40 x 30 x 10 plate less `tool`.
fn holed(tool : @brep.Brep) -> @brep.Brep raise {
  let plate = @primitives.make_box(v3(-20.0, -15.0, 0.0), v3(40.0, 30.0, 10.0)).brep
  combined(plate, tool, Difference).0
}

///|
fn takes(
  what : String,
  body : @brep.Brep,
  made : @brep.Brep,
  taken : Double,
) -> Unit raise {
  let (v, _) = measure(body)
  let (w, _) = measure(made)
  guard (v - w - taken).abs() < 1.0e-6 * taken else {
    fail("\{what}: \{v - w} for \{taken}")
  }
}

///|
test "the rim of a ball's pocket past the plate's side" {
  let r = 5.0
  for case in [(9.0, 2.0), (9.0, 3.0), (8.0, 2.0), (8.5, 2.0), (9.9, 2.0)] {
    let (y, size) = case
    let gap = 15.0 - y
    let body = holed(@primitives.make_sphere(v3(0.0, y, 10.0), r).brep)
    let in_ball = (z : Double) => PI * (r * r - z * z)
    let edges = at_points([(0.0, y - r, 10.0)])
    let turn = 2.0 * @det.asin(size / (2.0 * r))
    let (deep, foot) = (r * @det.sin(turn), r * @det.cos(turn))
    let cone = integral(deep, z => {
      disc_within(r + size - (r + size - foot) * z / deep, gap) - in_ball(z)
    })
    let made = chamfer(body, edges, size, tangent_chain=true).body
    takes("chamfer \{y}", body, made, cone)
    // (at (8, 2) the cone only touches the side)
    if gap < r + size - 1.0e-6 {
      assert_eq(counted(made), (8, 17, 12))
    }
    let contact = ((r + size) * (r + size) - size * size).sqrt()
    let ring = integral(@det.acos(size / (r + size)), a => {
      (
        disc_within(contact - size * @det.sin(a), gap) -
        in_ball(size * (1.0 - @det.cos(a)))
      ) *
      size *
      @det.sin(a)
    })
    let made = fillet(body, edges, size, tangent_chain=true).body
    takes("round \{y}", body, made, ring)
    if gap < contact {
      assert_eq(counted(made), (9, 22, 15))
    }
  }
}

///|
test "the rim of a hole past the plate's side" {
  let (r, size) = (5.0, 2.0)
  // closed, and open at the side
  for case in [(9.0, (8, 20, 13)), (11.0, (9, 21, 14))] {
    let (y, counts) = case
    let gap = 15.0 - y
    let body = holed(
      @primitives.make_cylinder(v3(0.0, y, -1.0), v3(0.0, 0.0, 1.0), r, 12.0).brep,
    )
    let edges = at_points([(0.0, y - r, 10.0)])
    let cone = integral(size, z => {
      disc_within(r + size - z, gap) - disc_within(r, gap)
    })
    let made = chamfer(body, edges, size, tangent_chain=true).body
    takes("chamfer \{y}", body, made, cone)
    assert_eq(counted(made), counts)
    let ring = integral(0.5 * PI, a => {
      (disc_within(r + size - size * @det.sin(a), gap) - disc_within(r, gap)) *
      size *
      @det.sin(a)
    })
    let made = fillet(body, edges, size, tangent_chain=true).body
    takes("round \{y}", body, made, ring)
    assert_eq(counted(made), counts)
  }
}
