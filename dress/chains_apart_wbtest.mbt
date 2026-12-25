// New in this port, not ported: rounds of rims that lie apart in one step, with the numbers
// SolidCraft's own app gives for the same designs of this port's own random ones.

///|
/// The outline of straight lines through `points` turned about the x axis.
fn turned(
  points : Array[(Double, Double)],
  angle : Double,
) -> @brep.Brep raise DressError {
  let segs : Array[@values.Seg2] = []
  for i, p in points {
    let q = at(points, (i + 1) % points.length())
    segs.push(Line(a=v2(p.0, p.1), b=v2(q.0, q.1)))
  }
  let region : @values.Region2 = { outer: { segs, }, holes: [], }
  @primitives.revolve_region(
    flat_xy,
    region,
    v2(0.0, 0.0),
    v2(1.0, 0.0),
    angle * PI / 180.0,
  ).brep catch {
    _ => raise Broken("turned")
  }
}

///|
/// f147019: the two arcs share no vertex, and neither has a flat face beside it.
test "two arcs between cones in one step" {
  let body = turned([(0.0, 0.0), (53.0, 0.0), (42.4, 22.0), (10.6, 22.0)], 90.0)
  let y = 22.0 * @det.sin(PI / 4.0)
  let made = fillet(body, at_points([(10.6, y, y), (42.4, y, y)]), 0.5)
  measures("arcs", made.body, 14773.3316034, 3803.68751553, 4.0e-9)
  assert_eq(counted(made.body), (7, 17, 12))
  let blends = made.faces.filter_map(f => {
    if f is Blend(pick~, ..) {
      Some(pick)
    } else {
      None
    }
  })
  blends.sort()
  assert_eq(blends, [0, 1])
}

///|
/// ug-022: both ends run to a point.
test "two rims between cones that run to points" {
  let body = turned(
    [(0.0, 0.0), (30.512, 0.0), (22.983, 8.764), (15.574, 6.221)],
    360.0,
  )
  let on = (x : Double, r : Double) => {
    let a = 37.0 * PI / 180.0
    (x, r * @det.cos(a), r * @det.sin(a))
  }
  let picks = at_points([on(15.574, 6.221), on(22.983, 8.764)])
  let made = fillet(body, picks, 1.77)
  measures("rims", made.body, 2542.22260867, 997.485567265, 4.0e-9)
  assert_eq(counted(made.body), (5, 11, 8))
}

///|
/// The same rims with rounds so large that one would run into the other.
test "two rims whose rounds reach each other" {
  let body = turned(
    [(0.0, 0.0), (30.512, 0.0), (22.983, 8.764), (15.574, 6.221)],
    360.0,
  )
  let picks = at_points([(15.574, 6.221, 0.0), (22.983, 8.764, 0.0)])
  for r in [12.0, 30.0] {
    let said = try fillet(body, picks, r) |> ignore catch {
      NotCovered(_) => "not covered"
      Refused(_) => "refused"
      Broken(_) => "broken"
    } noraise {
      _ => "built"
    }
    assert_eq(said, "not covered")
  }
}
