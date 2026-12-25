// New in this port, not ported: picks that lie on no edge. Which edge they follow is SolidCraft's
// answer; where its own order of edges decides between two as near, the pick is refused.

///|
test "a pick halfway between two edges of a block" {
  // tn-thin-0 and tn-thin-2 are blocks like this: the volumes are theirs by formula
  let block = block_of(60.0, 40.0, 3.0)
  let made = fillet(block, at_points([(30.0, 0.0, 1.5)]), 0.5)
  let (volume, _) = measure(made.body)
  let gone = (1.0 - PI / 4.0) * 0.25 * 60.0
  assert_true((volume - (7200.0 - gone)).abs() < 1.0e-9)
}

///|
test "a pick whose edge a notch has cut in two" {
  let tie = (body : @brep.Brep, p : (Double, Double, Double)) => {
    let mut said = ""
    ignore(fillet(body, at_points([p]), 0.4)) catch {
      NotCovered(why) => said = why
      e => said = "other: \{e}"
    }
    assert_eq(
      said, "an edge whose picked point is as near to another edge (pick the edge again)",
    )
  }
  let block = block_of(47.0, 40.0, 11.0)
  let notch = @primitives.make_box(v3(22.0, -1.0, -1.0), v3(3.0, 4.0, 13.0)).brep
  tie(less(block, notch), (23.5, 0.0, 11.0))
  // halfway between a straight edge and a hole's rim
  let hole = @primitives.make_cylinder(
      v3(7.0, 21.0, -1.0),
      v3(0.0, 0.0, 1.0),
      1.0,
      14.0,
    ).brep
  tie(less(block_of(55.0, 42.0, 12.0), hole), (3.0, 21.0, 12.0))
}

///|
test "a pick nearer to one half of a cut edge" {
  let block = block_of(47.0, 40.0, 11.0)
  let notch = @primitives.make_box(v3(22.0, -1.0, -1.0), v3(3.0, 4.0, 13.0)).brep
  let body = less(block, notch)
  let near = fillet(body, at_points([(21.5, 0.0, 11.0)]), 0.4).body
  let middle = fillet(body, at_points([(11.0, 0.0, 11.0)]), 0.4).body
  assert_eq(measure(near), measure(middle))
}

///|
test "a pick out of reach of two edges as near is lost, as in the original" {
  // f123285 and f147013 of the random designs: the app says this too
  let block = block_of(47.0, 40.0, 30.0)
  let notch = @primitives.make_box(v3(17.0, -1.0, -1.0), v3(13.0, 14.0, 32.0)).brep
  let mut said = ""
  ignore(fillet(less(block, notch), at_points([(23.5, 0.0, 30.0)]), 0.4)) catch {
    Refused(why) => said = why
    e => said = "other: \{e}"
  }
  assert_eq(said, "none of the selected edges exist any more")
}

///|
test "a pick where two pieces of a rim meet" {
  // the bar of "a slanted rim chamfered": its rim is in two pieces, which a chain takes together
  let a = 25.0 * PI / 180.0
  let bar = less(
    cylinder(v3(0.0, 0.0, 0.0), v3(@det.sin(a), 0.0, @det.cos(a)), 8.0, 60.0),
    slab(v3(0.0, 0.0, 20.0), v3(1.0, 0.0, 0.0), v3(0.0, 1.0, 0.0), 150.0, 200.0),
  )
  let mid = 20.0 * @det.sin(a) / @det.cos(a)
  let far = 8.0 / @det.cos(a)
  let refused = p => {
    ignore(fillet(bar, at_points([p]), 1.0)) catch {
      NotCovered(why) => return why.contains("pick the edge again")
      _ => return false
    }
    false
  }
  assert_true(
    refused((mid - far, 0.0, 20.0)) || refused((mid + far, 0.0, 20.0)),
  )
  let chained = p => {
    measure(fillet(bar, at_points([p]), 1.0, tangent_chain=true).body).0
  }
  assert_true(
    (chained((mid - far, 0.0, 20.0)) - chained((mid + far, 0.0, 20.0))).abs() <
    1.0e-6,
  )
}
