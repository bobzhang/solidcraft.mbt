// Pictures of shaded views: crates/engine/src/drawing_picture_tests.rs.

///|
/// A view of the drilled box from above, at 1:1.
fn from_above(style : VisualStyle) -> ResolvedView raise {
  {
    source: 1UL,
    basis: NamedView::Top.basis(),
    scale: Scale::parse("1:1"),
    reference: { hidden: false, hides_model: false, shown_percent: 0.0, },
    hidden: style.draws_hidden(),
    style,
    reference_style: Visible,
    tangent_edges: true,
    line_group: Mm0_5,
    rotation: 0.0,
    detail: None,
    cut: None,
    breaks: None,
    flat: None,
  }
}

///|
/// The pictures of a view on (100, 80).
fn shaded_pictures(
  bodies : Bodies,
  view : ResolvedView,
) -> Array[Picture] raise {
  bodies
  .shadings(7UL, view, vec2(100.0, 80.0), 100.0)
  .filter_map(item => {
    match item {
      Picture(p) => Some(p)
      _ => None
    }
  })
}

///|
test "each style and hide setting gives its pictures" {
  let cases : Array[
    (VisualStyle, VisualStyle, Bool, Array[(@pixels.Role, @pixels.Role)]),
  ] = [
    (Visible, VisibleHidden, false, []),
    (Visible, Visible, true, []),
    (Shaded, Shaded, true, [(Painted, Painted)]),
    (Shaded, Shaded, false, [(Absent, Painted), (Painted, Absent)]),
    (Shaded, Visible, true, [(Painted, DepthOnly)]),
    (Shaded, VisibleHidden, false, [(Painted, Absent)]),
    (Visible, Shaded, false, [(DepthOnly, Painted)]),
    (VisibleHidden, Shaded, true, [(DepthOnly, Painted)]),
    (UnlitVisible, ShadedVisible, true, [(Unlit, Painted)]),
  ]
  for one in cases {
    let (model, parts, hides, want) = one
    assert_eq(
      pictures_of(model, parts, hides, [false, true]).map(p => (p[0], p[1])),
      want,
    )
  }
  // A picture with nothing painted in it is left out.
  assert_true(pictures_of(Visible, Shaded, false, [false, false]).is_empty())
  assert_eq(pictures_of(Shaded, Shaded, false, [false]), [[Painted]])
  assert_true(pictures_of(Shaded, Visible, false, [true]).is_empty())
}

///|
test "every style is read and written by its name" {
  for
    style in (
      [
        Visible,
        VisibleHidden,
        Shaded,
        ShadedVisible,
        ShadedVisibleHidden,
        UnlitVisible,
      ] : Array[VisualStyle]) {
    assert_eq(VisualStyle::named(style.name()), Some(style))
  }
  assert_true(VisualStyle::named("Shaded") is None)
}

///|
test "a view's picture lies on its lines and shows its hole" {
  let (_, bodies) = bodies_of(drilled_box)
  let pictures = shaded_pictures(bodies, from_above(ShadedVisible))
  assert_eq(pictures.length(), 1)
  let picture = pictures[0]
  assert_true(picture.file() is None)
  assert_eq((picture.source, picture.named), (7UL, 7UL))
  // The box is 40 by 30, its hole at (15, 12) with a radius of 5.
  assert_true(picture.rect.min.dist(vec2(80.0, 65.0)) < 1.0e-9)
  assert_true(picture.rect.max.dist(vec2(120.0, 95.0)) < 1.0e-9)
  guard! picture.on_page(vec2(420.0, 297.0)) is Some(shown)
  let cover = (x : Double, y : Double) => {
    let { min, max, } = shown.covers
    let column = ((x - min.x) / (max.x - min.x) * shown.width.to_double()).to_int()
    let row = ((max.y - y) / (max.y - min.y) * shown.height.to_double()).to_int()
    shown.rows[(row * shown.width + column) * 4 + 3].to_int()
  }
  assert_eq(cover(82.0, 67.0), 255)
  assert_eq(cover(95.0, 77.0), 0)
  assert_eq(cover(95.0, 73.0), 0)
  assert_eq(cover(95.0, 70.0), 255)
}

///|
test "a view shaded alone has no lines, and one with lines has them" {
  let (_, bodies) = bodies_of(drilled_box)
  let count = (style : VisualStyle) => {
    let picture = bodies.draw(from_above(style))
    picture.items.length()
  }
  assert_eq(count(Shaded), 0)
  assert_true(count(ShadedVisible) > 0)
  assert_eq(count(ShadedVisible), count(Visible))
  assert_eq(count(ShadedVisibleHidden), count(VisibleHidden))
  assert_true(shaded_pictures(bodies, from_above(VisibleHidden)).is_empty())
}

///|
test "a detail's picture is cut to its window" {
  let ring : Region = Circle(centre=vec2(100.0, 80.0), radius=5.0)
  let (_, bodies) = bodies_of(drilled_box)
  let whole = shaded_pictures(bodies, from_above(Shaded))[0]
  assert_true(whole.cut_by() is None)
  // A window that holds all of the picture cuts nothing.
  let far : Region = Circle(centre=vec2(100.0, 80.0), radius=25.0)
  assert_true({ ..whole, clip: Some(far), }.cut_by() is None)
  let cut = { ..whole, clip: Some(ring), }
  assert_true(cut.cut_by() is Some(Circle(..)))
  let scene : Scene = {
    size: vec2(210.0, 297.0),
    groups: [{ object: 7UL, kind: View, items: [Picture(cut)], }],
  }
  let svg = scene.to_svg()
  assert_true(
    svg.contains(
      "<clipPath id=\"clip1\"><circle cx=\"100\" cy=\"217\" r=\"5\"/></clipPath>\n<image ",
    ),
  )
  assert_true(svg.contains(" clip-path=\"url(#clip1)\" href="))
}

///|
test "an SVG for a screen has its pictures in fewer dots" {
  let (_, bodies) = bodies_of(drilled_box)
  let picture = shaded_pictures(bodies, from_above(Shaded))[0]
  let scene : Scene = {
    size: vec2(210.0, 297.0),
    groups: [{ object: 7UL, kind: View, items: [Picture(picture)], }],
  }
  assert_true(scene.to_svg(dpi=50.0).length() < scene.to_svg().length())
  // More than the sheet's own is never drawn.
  assert_eq(scene.to_svg(dpi=1000.0), scene.to_svg())
}

///|
test "a view keeps its shading when its hidden lines are switched" {
  let (d, front, right, _, _, _, _) = lined_up()
  let d = d.set_style(front, Some(ShadedVisible))
  assert_eq(d.style_of(front), ShadedVisible)
  let hide = (d : Drawing, hidden : Bool) => {
    d.set_view(front, { ..ViewSettings::none(), hidden: Some(hidden), })
  }
  let d = hide(d, true)
  assert_eq(d.style_of(front), ShadedVisibleHidden)
  assert_eq(hide(d, false).style_of(front), ShadedVisible)
  let plain = d.set_style(front, Some(Visible))
  assert_eq(hide(plain, true).style_of(front), VisibleHidden)
  // A view without a style of its own follows its parent.
  let d = d.set_style(right, None)
  assert_eq(d.style_of(right), d.style_of(front))
}
