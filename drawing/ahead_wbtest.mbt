///|
test "drawing in steps gives the view that drawing at once gives" {
  let (_, bodies) = bodies_of(drilled_box)
  let (_, other) = bodies_of(drilled_box)
  let view : ResolvedView = {
    source: 1UL,
    basis: NamedView::IsoFrontRight.basis(),
    scale: Scale::parse("1:2"),
    reference: { hidden: false, hides_model: false, shown_percent: 0.0, },
    hidden: true,
    style: VisibleHidden,
    reference_style: Visible,
    tangent_edges: true,
    line_group: Mm0_5,
    rotation: 30.0,
    detail: None,
    cut: None,
    breaks: None,
    flat: None,
  }
  let steps = []
  while bodies.ahead(view~) is Some(step) {
    steps.push(step)
    assert_true(steps.length() < 10)
  }
  assert_eq(steps, [
    "Measuring body 1 of 1", "Preparing body 1 of 1", "Drawing the lines",
  ])
  assert_true(bodies.picture(view).items == other.picture(view).items)
}
