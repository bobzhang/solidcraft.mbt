// Ported from the tests of drawing.view.edit in crates/engine/src/cmd/drawing_view_tests.rs.

///|
/// A sheet with a front view, a view from above lined up with it and a section through the first.
fn three_views() -> (Drawing, Bodies, Array[UInt64], IdSource) raise {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let on = d.sheets[0].id
  let (d, front) = d.add_base(
    on,
    Front,
    Some(vec2(150.0, 120.0)),
    { ..ViewSettings::none(), scale: Some(Scale::new(1.0, 1.0)), },
    bodies,
    ids,
  )
  let (d, top) = d.add_projected(front, Side(Above), None, bodies, ids)
  (d, bodies, [front, top], ids)
}

///|
test "a view's settings are its own or its parent's" {
  let (d, bodies, views, _) = three_views()
  let (front, top) = (views[0], views[1])
  let none = ViewChanges::none()
  let d = d.change_view(
    front,
    {
      ..none,
      scale: Some(Some(Scale::parse("1:2"))),
      style: Some(Some(VisibleHidden)),
      line_group: Some(Some(Mm0_7)),
      tangent_edges: Some(Some(true)),
      reference_hides_model: Some(Some(true)),
    },
    bodies,
  )
  let look = d.resolve(top)
  assert_true(
    look.hidden &&
    look.tangent_edges &&
    look.line_group is Mm0_7 &&
    look.reference.hides_model,
  )
  assert_eq("\{look.scale}", "1:2")
  // Its own at the values it has now, so that the front's no longer reach it.
  let own = d.change_view(top, { ..none, linked: Some(false), }, bodies)
  let bare = { ..none, style: Some(None), line_group: Some(None), }
  let own = own.change_view(front, bare, bodies)
  assert_true(!own.resolve(front).hidden && own.resolve(top).hidden)
  assert_true(own.resolve(top).line_group is Mm0_7)
  let again = own.change_view(top, { ..none, linked: Some(true), }, bodies)
  assert_true(!again.resolve(top).hidden)
  let refused = (id : UInt64, changes : ViewChanges, why : String) => {
    assert_true(
      refused_as(why, () => ignore(own.change_view(id, changes, bodies))),
    )
  }
  refused(front, { ..none, linked: Some(true), }, "has no parent to follow")
  refused(front, { ..none, scale: Some(None), }, "its sheet has no scale")
  refused(top, { ..none, direction: Some(Left), }, "only a base view's")
  refused(top, { ..none, border: Some(true), }, "only a detail view")
  refused(top, { ..none, axonometry: Some(Dimetric), }, "only a pictorial view")
  refused(top, { ..none, name: Some("a\nb"), }, "one line")
  refused(
    top,
    { ..none, reference_shown_percent: Some(@double.not_a_number), },
    "0 to 100",
  )
  refused(
    top,
    { ..none, label: { ..LabelChanges::none(), letter: Some("A"), }, },
    "it has no label",
  )
}

///|
test "a turned view takes what is on it along and leaves its line" {
  let (d, bodies, views, ids) = three_views()
  let (front, top) = (views[0], views[1])
  let (d, note) = d.add_view_note(
    front,
    vec2(190.0, 130.0),
    "Edge",
    [],
    NoteLook::usual(),
    bodies,
    ids,
  )
  let none = ViewChanges::none()
  let above = d.view_centre(top)
  let turned = d.change_view(front, { ..none, rotation: Some(90.0), }, bodies)
  assert_eq(turned.resolve(front).rotation, 90.0)
  // The view above stays where it was, on its own; the turned one has the first letter.
  assert_eq(turned.view_centre(top), above)
  let letter = (id : UInt64) => {
    turned.view(id).bind(v => v.label).map(label => label.letter)
  }
  assert_eq((letter(front), letter(top)), (Some("A"), Some("B")))
  let at = (d : Drawing) => {
    guard d.record_of(Note, note) is Object({ "at": at, .. }) else { return [] }
    as_numbers(at, 2, "at")
  }
  let (was, now) = (at(d), at(turned))
  assert_eq(now, [-was[1], was[0]])
  let back = turned.change_view(
    front,
    { ..none, rotation: Some(360.0), },
    bodies,
  )
  assert_eq(at(back), was)
  assert_eq(back.resolve(front).rotation, 0.0)
  assert_true(
    refused_as("it no longer lines up", () => {
      let place = Some(ViewPlace::Aligned(80.0))
      let again = turned.change_view(
        top,
        { ..none, rotation: Some(10.0), },
        bodies,
      )
      ignore(again.change_view(top, { ..none, place, }, bodies))
    }),
  )
  assert_true(
    refused_as("a number of degrees", () => {
      let bad = { ..none, rotation: Some(@double.infinity), }
      ignore(d.change_view(front, bad, bodies))
    }),
  )
}

///|
test "a label is typed over and a letter names one view" {
  let (d, bodies, views, _) = three_views()
  let none = ViewChanges::none()
  let label = LabelChanges::none()
  let d = d.change_view(views[0], { ..none, rotation: Some(30.0), }, bodies)
  let d = d.change_view(
    views[1],
    {
      ..none,
      name: Some("  From above "),
      label: {
        ..label,
        letter: Some("Q"),
        words: Some("LOOK"),
        show_scale: Some(false),
        offset: Some(Some(vec2(5.0, -40.0))),
      },
    },
    bodies,
  )
  assert_eq(d.label_text(views[1]), Some("LOOK Q\nFrom above"))
  let again = Drawing::read(d.to_json())
  guard! again.view(views[1]) is Some({ label: Some(read), .. })
  assert_eq(read.offset, Some(vec2(5.0, -40.0)))
  let refused = (changes : LabelChanges, why : String) => {
    let changes = { ..none, label: changes, }
    assert_true(
      refused_as(why, () => ignore(d.change_view(views[1], changes, bodies))),
    )
  }
  refused({ ..label, letter: Some("A"), }, "has the letter A")
  refused({ ..label, letter: Some("q"), }, "one to three capital letters")
  refused({ ..label, words: Some("a\tb"), }, "one line of at most 4096 bytes")
  refused(
    { ..label, offset: Some(Some(vec2(6000.0, 0.0))), },
    "at most 5000 mm",
  )
}

///|
test "a detail's region and a section's line are given anew" {
  let (d, bodies, views, ids) = three_views()
  let none = ViewChanges::none()
  let centre = d.view_centre(views[0])
  let (d, detail) = d.add_detail(
    views[0],
    Circle(centre~, radius=5.0),
    None,
    None,
    bodies,
    ids,
  )
  let region = Region::Rectangle(
    min=centre,
    max=vec2(centre.x + 4.0, centre.y + 2.0),
  )
  let next = d.change_view(
    detail,
    { ..none, region: Some(region), on_paper: true, border: Some(true), },
    bodies,
  )
  guard! next.resolve(detail).detail is Some((Rectangle(min~, max~), true))
  assert_true((max.x - min.x - 4.0).abs() < 1.0e-9)
  assert_true((max.y - min.y - 2.0).abs() < 1.0e-9)
  let tiny = Some(Region::Circle(centre=vec2(0.0, 0.0), radius=0.0001))
  assert_true(
    refused_as("make the region or the scale larger", () => {
      ignore(d.change_view(detail, { ..none, region: tiny, }, bodies))
    }),
  )
  assert_true(
    refused_as("a turned detail view", () => {
      let turned = { ..none, rotation: Some(90.0), }
      ignore(d.change_view(detail, turned, bodies))
    }),
  )
  assert_true(
    refused_as("detail view of a turned view", () => {
      let turned = { ..none, rotation: Some(20.0), }
      ignore(d.change_view(views[0], turned, bodies))
    }),
  )
  let line = CuttingLine::new(Full, [vec2(0.0, 0.0), vec2(1.0, 0.0)], true)
  assert_true(
    refused_as("only a section view has a cutting line", () => {
      ignore(d.change_view(detail, { ..none, line: Some(line), }, bodies))
    }),
  )
  assert_true(
    refused_as("aligned section views", () => {
      let points = [
        centre,
        vec2(centre.x + 9.0, centre.y),
        vec2(centre.x + 9.0, 90.0),
      ]
      let line = Some(CuttingLine::new(Aligned, points, true))
      let (d, cut) = d.add_section_along(
        views[0],
        Full,
        [vec2(centre.x, centre.y - 90.0), vec2(centre.x, centre.y + 90.0)],
        true,
        None,
        bodies,
        ids,
      )
      ignore(d.change_view(cut, { ..none, line, }, bodies))
    }),
  )
}

///|
/// The numbers of `aligned_rotation`'s test in crates/cad-geom/src/view_orientation.rs.
test "a line is laid the nearer way, clockwise at a tie" {
  let (a, b) = (vec2(0.0, 0.0), vec2(2.0, 2.0))
  for
    one in [
      (false, 0.0, 0.0, 315.0),
      (true, 0.0, 0.0, 45.0),
      (false, 90.0, 0.0, 45.0),
      (false, 0.0, 200.0, 135.0),
      (false, 0.0, 720.0, 315.0),
    ] {
    let (upright, quarter, rotation, expected) = one
    assert_eq(turn_to_lay(a, b, upright, quarter, rotation), expected)
    assert_eq(turn_to_lay(b, a, upright, quarter, rotation), expected)
  }
  assert_eq(turn_to_lay(a, vec2(0.0, 1.0), false, 0.0, 0.0), 270.0)
  assert_true(
    refused_as("has no direction", () => {
      ignore(turn_to_lay(a, a, false, 0.0, 0.0))
    }),
  )
}

///|
test "a flat pattern view is laid along its bend" {
  let (_, bodies) = bodies_of(flanged(20.0, 0.5))
  let ids = IdSource::seeded(3UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let on = d.sheets[0].id
  let (d, view) = d.add_flat(on, "Plate", Turned(90), None, None, bodies, ids)
  let none = ViewChanges::none()
  let lay = (d : Drawing, lie : FlatLie) => {
    d.change_view(view, { ..none, lay: Some(lie), }, bodies)
  }
  // The bend runs along x, so a quarter turn stood it upright.
  let level = lay(d, Bend(1, upright=false))
  assert_true(level.resolve(view).rotation is (90.0 | 270.0))
  assert_eq(lay(d, Bend(1, upright=true)).resolve(view).rotation, 0.0)
  assert_eq(lay(level, LongestEdge).resolve(view).rotation % 90.0, 0.0)
  let refused = (changes : ViewChanges, why : String) => {
    assert_true(
      refused_as(why, () => ignore(d.change_view(view, changes, bodies))),
    )
  }
  refused({ ..none, lay: Some(Bend(9, upright=true)), }, "no current bend")
  refused({ ..none, lay: Some(Turned(90)), }, "only a new flat pattern view")
  refused({ ..none, lay: Some(LongestEdge), rotation: Some(3.0), }, "not both")
  refused({ ..none, direction: Some(Top), }, "looks straight at its flat")
}

///|
test "a section whose line is moved off the part shows the part whole, or nothing" {
  let (d, bodies, views, ids) = three_views()
  let none = ViewChanges::none()
  let centre = d.view_centre(views[0])
  let along = (x : Double) => {
    [vec2(x, centre.y - 90.0), vec2(x, centre.y + 90.0)]
  }
  let (d, cut) = d.add_section_along(
    views[0],
    Full,
    along(centre.x),
    true,
    None,
    bodies,
    ids,
  )
  assert_true(
    refused_as("doesn't cross any part of the parent view", () => {
      ignore(
        d.add_section_along(
          views[0],
          Full,
          along(centre.x + 400.0),
          true,
          None,
          bodies,
          ids,
        ),
      )
    }),
  )
  let mut whole = 0
  let mut nothing = 0
  for left in [true, false] {
    let line = CuttingLine::new(Full, along(centre.x + 400.0), left)
    let moved = d.change_view(
      cut,
      { ..none, line: Some(line), on_paper: true, },
      bodies,
    )
    let picture = moved.picture(
      moved.sheets[0].id,
      () => Ok(bodies),
      () => Err(Invalid("no design")),
      Some(test_letters()),
    )
    guard! picture.views.iter().find_first(v => v.id == cut) is Some(shown)
    match shown.failed {
      None => whole += 1
      Some(why) => {
        assert_eq(why.message(), "its cutting line keeps none of the parts")
        assert_true(
          picture.left_out
          .iter()
          .any(s => s.contains("keeps none of the parts")),
        )
        nothing += 1
      }
    }
    assert_true(picture.to_svg().contains("<svg"))
  }
  assert_eq((whole, nothing), (1, 1))
}

///|
test "a drawing that waits for an update says it shows the model as it is now" {
  let (d, bodies, _, _) = three_views()
  let said = (d : Drawing) => {
    let picture = d.picture(
      d.sheets[0].id,
      () => Ok(bodies),
      () => Err(Invalid("no design")),
      None,
    )
    picture.to_check.iter().any(s => s.contains("the model as it is now"))
  }
  assert_false(said(d))
  assert_true(said(d.with_fields([("updates", Json::string("deferred"))])))
}
