///|
/// The leader of a round of `radius` from the south to the east, its text of `half` at `at`.
fn led(
  radius : Double,
  at : Vec2,
  half : Vec2,
) -> (@dims.DimLayout, Array[Vec2]?, Int32) {
  let frame : @dims.DimFrame = Radial(
    center=vec2(0.0, 0.0),
    radius~,
    diameter=false,
    arc=Some((-PI / 2.0, PI / 2.0)),
  )
  let sizes : @dims.DimSizes = {
    arrow: ARROW_MM,
    gap: GAP_MM,
    overshoot: 2.0,
    offset: 10.0,
    above: true,
  }
  let layout = @dims.dim_layout_sized(frame, At(at), sizes, half, (None, None))
  let box = text_box(at, vec2(1.0, 0.0), half)
  let label : Label = {
    box,
    bounds: Aabb2::from_iter([box.0, box.1, box.2, box.3].iter()),
    centre: at,
    glyphs: None,
  }
  let (round, stroke) = point_at_round(frame, layout, label, 0.25)
  (round, stroke, layout.extensions)
}

///|
test "a round's radius points at the round whichever side its text is on" {
  let m = 3.0 * 0.5.sqrt()
  let half = vec2(5.0, 1.75)
  let far = 22.0 * 0.5.sqrt()
  // Both ways miss or hit the arc through the centre: the original's numbers.
  let opposite = [
    (vec2(-far, far), vec2(m, -m)),
    (vec2(-16.0, 12.0), vec2(2.4, -1.8)),
  ]
  for one in opposite {
    let (layout, _, extensions) = led(3.0, one.0, half)
    assert_eq(extensions, 1)
    assert_eq(layout.extensions, 0)
    guard! layout.arrows is [(tip, dir)] && layout.lines is [line]
    assert_true(tip.dist(one.1) < 1.0e-9)
    assert_true(dir.dist(one.1.scale(1.0 / 3.0)) < 1.0e-9)
    // The 3 mm arrowhead of an R3 starts at the centre.
    assert_true(line.any(p => p.len() < 1.0e-9))
  }
  // Where neither side meets it, the middle of the arc.
  let (layout, _, _) = led(3.0, vec2(-far, -far), half)
  guard! layout.arrows is [(tip, _)]
  assert_true(tip.dist(vec2(m, -m)) < 1.0e-9)
  // A leader on the arc stays as it is.
  let (layout, stroke, extensions) = led(3.0, vec2(far, -far), half)
  assert_eq(extensions, 0)
  assert_true(stroke is None && layout.lines is [[_, _]])
}

///|
test "a round's leader never runs through its text or its head" {
  let half = vec2(5.0, 1.75)
  for radius in [0.5, 1.0, 3.0, 8.0] {
    for i in 0..<72 {
      for d in [2.0, 5.0, 9.0, 20.0] {
        let at = @geom.from_angle(i.to_double() * TAU / 72.0).scale(d)
        let (layout, stroke, extensions) = led(radius, at, half)
        if extensions == 0 {
          continue
        }
        guard! layout.arrows is [(tip, dir)]
        assert_true((tip.len() - radius).abs() < 1.0e-9)
        assert_true(tip.x > -1.0e-9 && tip.y < 1.0e-9)
        assert_true((dir.len() - 1.0).abs() < 1.0e-9)
        let box = text_box(at, vec2(1.0, 0.0), half)
        if stroke is Some([_, _, ..] as line) {
          assert_eq(@geom.polyline_outside_rect(line, box, 0.0).length(), 1)
        }
      }
    }
  }
}
