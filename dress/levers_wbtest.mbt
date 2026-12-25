// Blends of an edge that runs on smoothly into the foot of a boss, as the top edges of a lever's
// web do: new in this port, each volume against its integral. The counts are those of
// SolidCraft's own app (random levers of the comparison, 481600 and 481700).

///|
/// A web 30 long and 6 high between two bosses 12 high, their walls leaning in by `slope`.
fn lever(r : Double, slope : Double) -> @brep.Brep raise {
  let wide = (z : Double) => r - slope * z
  let across : Array[@values.Vec2] = [
    v2(-wide(0.0), 0.0),
    v2(wide(0.0), 0.0),
    v2(wide(6.0), 6.0),
    v2(-wide(6.0), 6.0),
  ]
  let segs : Array[@values.Seg2] = Array::makei(4, i => {
    @values.Seg2::Line(a=across[i], b=across[(i + 1) % 4])
  })
  let mut body = @extrude.extrude_region(
      { origin: v3(0.0, 0.0, 0.0), x: v3(0.0, 1.0, 0.0), y: v3(0.0, 0.0, 1.0), },
      { outer: { segs, }, holes: [], },
      0.0,
      30.0,
    ).brep
  for x in [0.0, 30.0] {
    let up = v3(0.0, 0.0, 1.0)
    let boss = if slope == 0.0 {
      @primitives.make_cylinder(v3(x, 0.0, 0.0), up, r, 12.0)
    } else {
      @primitives.make_cone(v3(x, 0.0, 0.0), up, r, wide(12.0), 12.0)
    }
    body = combined(body, boss.brep, Union).0
  }
  body
}

///|
/// What a blend takes off one top edge of it: `section`, from the flat face (0) to the side (1),
/// how far into the face and how far down the side.
fn lever_loss(
  r : Double,
  slope : Double,
  section : (Double) -> (Double, Double),
) -> Double {
  let lean = (1.0 + slope * slope).sqrt()
  let top = r - 6.0 * slope
  let e = 1.0e-5
  integral(1.0, x => {
    let (t, h) = section(x)
    let rate = (section(x - e).0 - section(x + e).0) / (2.0 * e)
    // the length there at each depth (Simpson)
    let long = (part : Double) => {
      let wide = top + slope * h * part / lean
      30.0 - 2.0 * fmax(t * (2.0 * wide - t), 0.0).sqrt()
    }
    rate * h / lean * (long(0.0) + 4.0 * long(0.5) + long(1.0)) / 6.0
  })
}

///|
test "a lever's top edges, rounded and chamfered out onto its bosses" {
  for case in [(7.0, 0.0), (7.0, 0.09), (7.0, -0.05), (10.0, 0.0)] {
    let (r, slope) = case
    let body = lever(r, slope)
    let top = r - 6.0 * slope
    let one = at_points([(15.0, -top, 6.0)])
    let both = at_points([(15.0, -top, 6.0), (15.0, top, 6.0)])
    for size in [1.0, 2.5] {
      // (evenly in the square root of how far in, as the ends run)
      let taken = lever_loss(r, slope, x => {
        (size * (1.0 - x) * (1.0 - x), size * x * (2.0 - x))
      })
      let made = chamfer(body, one, size, tangent_chain=true).body
      takes("chamfer \{r} \{slope} \{size}", body, made, taken)
      assert_eq(counted(made), (9, 21, 14))
      let made = chamfer(body, both, size, tangent_chain=true).body
      takes("chamfers \{r} \{slope} \{size}", body, made, 2.0 * taken)
      assert_eq(counted(made), (10, 24, 16))
      // the ball touches both faces; `half`: half the angle between their normals
      let half = 0.5 * (0.5 * PI - @det.atan2(slope, 1.0))
      let back = size * @det.tan(half)
      let taken = lever_loss(r, slope, x => {
        // round the ball from the flat face down to the side
        let a = 2.0 * half * x
        // off the edge along the face, and square to it
        let along = back - size * @det.sin(a)
        let under = size * (1.0 - @det.cos(a))
        // as so far into the face and so far down the side
        let h = under / @det.sin(2.0 * half)
        (along + h * @det.cos(2.0 * half), h)
      })
      let made = fillet(body, one, size, tangent_chain=true).body
      takes("round \{r} \{slope} \{size}", body, made, taken)
      assert_eq(counted(made), (9, 21, 14))
      let made = fillet(body, both, size, tangent_chain=true).body
      takes("rounds \{r} \{slope} \{size}", body, made, 2.0 * taken)
      // upright walls keep a part beside each end of a thin round (walls_carried.mbt)
      let parted = slope == 0.0 && size <= 0.2 * r
      assert_eq(counted(made), if parted { (14, 32, 20) } else { (10, 24, 16) })
    }
  }
}

///|
test "an edge ending a hair beside the place where it touches a round wall" {
  let radius = 5.0
  for past in [0.0, 1.0e-9, 1.0e-6, 9.0e-5, -1.0e-9, -1.0e-6, -9.0e-5] {
    // it starts at the edge's end
    assert_true(from_touch(past, 0.0, radius).abs() < 1.0e-15)
    let mut last = 0.0
    for k in 1..<=400 {
      let deep = 1.0e-3 * k.to_double()
      let far = from_touch(past, deep * deep, radius)
      // runs on from there, never more than twice `past` off the wall, and on it soon after
      assert_true(far > last)
      let wall = (past * past + deep * deep).sqrt() - past
      assert_true((far - wall).abs() <= 2.0 * past.abs())
      if past >= 0.0 || deep >= 0.05 * radius {
        assert_true((far - wall).abs() < 1.0e-15)
      }
      last = far
    }
  }
}
