// New in this port, not ported. The sections' areas are worked out from the shape: between the
// line x = 10 and the parabola (10 - 10 t, 6 + 12 t (1 - t)), by Green's theorem.

///|
/// A prism 8 high whose upright edge at (10, 6) is between a flat side and a parabola's wall: a
/// ridge, or a valley with material beyond x = 10.
fn beside_parabola(ridge : Bool) -> @brep.Brep raise {
  let at = @values.vec2
  let wall : @values.Seg2 = Conic(
    a=at(10.0, 6.0),
    apex=at(5.0, 12.0),
    b=at(0.0, 6.0),
    w=1.0,
  )
  let corners = if ridge {
    [at(0.0, 0.0), at(10.0, 0.0), at(10.0, 6.0)]
  } else {
    [at(0.0, 0.0), at(20.0, 0.0), at(20.0, 14.0), at(10.0, 14.0), at(10.0, 6.0)]
  }
  let segs : Array[@values.Seg2] = []
  for i in 1..<corners.length() {
    segs.push(Line(a=corners[i - 1], b=corners[i]))
  }
  segs.push(wall)
  segs.push(Line(a=at(0.0, 6.0), b=at(0.0, 0.0)))
  @extrude.extrude_region(
    {
      origin: @values.vec3(0.0, 0.0, 0.0),
      x: @values.vec3(1.0, 0.0, 0.0),
      y: @values.vec3(0.0, 1.0, 0.0),
    },
    { outer: { segs, }, holes: [], },
    0.0,
    8.0,
  ).brep
}

///|
test "a straight edge beside a parabola's wall is rounded and chamfered" {
  let edge = @dress.EdgePicks::at([@values.vec3(10.0, 6.0, 4.0)])
  let rounds = [
    (true, 0.5, 0.0038009432434942814),
    (true, 1.0, 0.015782959303430044),
    (true, 2.0, 0.0686451763050695),
    (false, 0.5, 0.33213738868247),
    (false, 1.0, 1.1427301038428879),
    (false, 2.0, 3.3955966020956163),
  ]
  for row in rounds {
    let (ridge, r, area) = row
    let prism = beside_parabola(ridge)
    let made = @dress.fillet(prism, edge, r)
    let (before, _) = @dress.measure(prism)
    let (after, _) = @dress.measure(made.body)
    let taken = if ridge { before - after } else { after - before }
    guard (taken - 8.0 * area).abs() < 1.0e-9 * before else {
      fail("\{ridge} \{r}: \{taken}, want \{8.0 * area}")
    }
    assert_eq(made.body.faces.length(), prism.faces.length() + 1)
  }
  for row in [(true, 0.43547858713338866), (false, 0.29227564758615415)] {
    let (ridge, area) = row
    let prism = beside_parabola(ridge)
    let made = @dress.chamfer(prism, edge, 1.0)
    let (before, _) = @dress.measure(prism)
    let (after, _) = @dress.measure(made.body)
    let taken = if ridge { before - after } else { after - before }
    guard (taken - 8.0 * area).abs() < 1.0e-9 * before else {
      fail("\{ridge}: \{taken}, want \{8.0 * area}")
    }
  }
}

///|
test "a round that doesn't fit beside a parabola's wall is refused" {
  let prism = beside_parabola(true)
  let edge = @dress.EdgePicks::at([@values.vec3(10.0, 6.0, 4.0)])
  for r in [40.0, 1.0e9] {
    let made : Result[@dress.Dressed, @dress.DressError] = Ok(
      @dress.fillet(prism, edge, r),
    ) catch {
      e => Err(e)
    }
    assert_true(made is Err(_))
  }
}
