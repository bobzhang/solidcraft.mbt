// The corner join's tests of crates/doc/src/sheet_surface_features.rs and of
// crates/feature-sheet-metal/src/flat/corner_tail.rs.

///|
/// A 120 x 90 plate 2 thick with a flange on each of the edges that meet at (120, 0); their bends
/// are joints 0 and 1.
fn unequal_corner(
  first : Double,
  second : Double,
  turn : Double,
) -> Sheet raise {
  let r : Rule = {
    ..Rule::of_thickness(2.0),
    bend_radius: 2.0,
    k_factor: 0.5,
    gap: 0.5,
  }
  let plane : @values.Plane = {
    origin: v3(0.0, 0.0, 0.0),
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 1.0, 0.0),
  }
  let plate = base(
    r,
    plane,
    polygon([v2(0.0, 0.0), v2(120.0, 0.0), v2(120.0, 90.0), v2(0.0, 90.0)]),
    feature="F2",
  )
  let one = plate.sheet.flange(
    [FlangeEdge::at(v3(60.0, 0.0, 2.0))],
    height=first,
    angle=turn,
    feature="F3",
  )
  one.sheet.flange(
    [FlangeEdge::at(v3(120.0, 45.0, 2.0))],
    height=second,
    angle=turn,
    feature="F4",
  ).sheet
}

///|
/// The rip between the flanges.
fn corner_rip(sheet : Sheet) -> Rip raise {
  for j in sheet.joints {
    if j.kind is Ripped(rip) {
      return rip
    }
  }
  fail("no rip")
}

///|
/// How far the top corner of bend `i`'s flange stands back from the corner: x = 0 in the first
/// one's chart, 90 in the second's.
fn top_cut(sheet : Sheet, i : Int32) -> Double {
  let j = sheet.joints[i]
  let k = j.b.panel
  let points = sheet.panels[k].region.outer.segs.map(s => s.start())
  let up = (p : @values.Vec2) => (p - j.b.origin).cross2(j.b.dir).abs()
  let mut top = 0.0
  for p in points {
    top = fmax(top, up(p))
  }
  let mut cut = @double.infinity
  for p in points {
    if up(p) > top - 1.0e-9 {
      cut = fmin(cut, if i == 0 { p.x } else { 90.0 - p.x })
    }
  }
  cut
}

///|
fn why_not(sheet : Sheet, join : Join, gap : Double?) -> String {
  try {
    ignore(sheet.corner_join(0, 1, join, gap, feature="F5"))
    ""
  } catch {
    Refused(why) => why
    _ => "?"
  }
}

///|
test "a corner join keeps every kind and either covering side on the rip" {
  let sheet = unequal_corner(20.0, 20.0, PI / 2.0)
  for kind in [Join::Rip, Partial(Some(1.0)), Full] {
    for covering in 0..<2 {
      let made = sheet.corner_join(
        covering,
        1 - covering,
        kind,
        None,
        feature="F5",
      )
      let first = made.sheet.joints[covering].b.panel
      let mut on_a = false
      for j in made.sheet.joints {
        if j.kind is Ripped(_) {
          on_a = j.a.panel == first
        }
      }
      match (kind, corner_rip(made.sheet).lap) {
        (Rip, Mitre(gap)) => assert_eq(gap, 0.5)
        (Partial(_), Overlap(covering_a~, amount=Some(x), gap~)) => {
          assert_eq(covering_a, on_a)
          assert_eq((x, gap), (1.0, 0.5))
        }
        (Full, Overlap(covering_a~, amount=None, gap~)) => {
          assert_eq(covering_a, on_a)
          assert_eq(gap, 0.5)
        }
        _ => fail("another lap")
      }
    }
  }
  let made = sheet.corner_join(0, 1, Rip, Some(0.8), feature="F5")
  assert_true(corner_rip(made.sheet).lap is Mitre(0.8))
}

///|
test "an overlap past the thickness is refused with the limit" {
  let sheet = unequal_corner(20.0, 20.0, PI / 2.0)
  for x in [0.0, -1.0, 2.5, @double.not_a_number, @double.infinity] {
    let why = why_not(sheet, Partial(Some(x)), None)
    assert_true(why.contains("at most 2 mm (sheet thickness)"))
    assert_true(why.contains("entered"))
  }
  assert_eq(why_not(sheet, Partial(Some(2.0)), None), "")
  for gap in [0.0, -0.5, @double.not_a_number] {
    assert_eq(
      why_not(sheet, Rip, Some(gap)),
      "the corner gap must be at least 0.01 mm",
    )
  }
  assert_eq(
    why_not(sheet, Partial(None), None),
    "partial overlap needs an overlap length",
  )
}

///|
test "a full overlap restores the taller covering side" {
  let sheet = unequal_corner(40.0, 20.0, PI / 2.0)
  let made = sheet.corner_join(0, 1, Full, None, feature="F5")
  assert_true(top_cut(made.sheet, 0).abs() < 1.0e-9)
}

///|
test "every kind goes round on unequal heights and unfolds" {
  for taller in 0..<2 {
    let (first, second) = if taller == 0 { (40.0, 20.0) } else { (20.0, 40.0) }
    let mut sheet = unequal_corner(first, second, PI / 2.0)
    for covering in 0..<2 {
      let kinds : Array[(Join, Double?, Double)] = [
        (Full, None, 0.0),
        (Partial(Some(1.0)), Some(0.8), 1.0),
        (Rip, None, 2.0 + 0.5 / 2.0.sqrt()),
        (Full, Some(0.8), 0.0),
      ]
      for c in kinds {
        let (kind, gap, cut) = c
        let made = sheet.corner_join(
          covering,
          1 - covering,
          kind,
          gap,
          feature="F5",
        )
        let cut = if !(kind is Rip) && taller != covering {
          2.0 + gap.unwrap_or(0.5)
        } else {
          cut
        }
        assert_true((top_cut(made.sheet, taller) - cut).abs() < 1.0e-9)
        let flat = made.sheet.unfold(feature="F6")
        let back = flat.sheet.refold(feature="F7")
        assert_eq(back.body.faces.length(), made.body.faces.length())
        assert_true(
          (volume_of(back.body) - volume_of(made.body)).abs() < 1.0e-6,
        )
        sheet = made.sheet
      }
    }
  }
}

///|
test "a slanted corner's mitre comes back after every overlap" {
  for angle in [72.0, 108.0] {
    for heights in [(40.0, 20.0), (20.0, 40.0)] {
      let start = unequal_corner(heights.0, heights.1, angle * PI / 180.0)
      let mut sheet = start
      for covering in 0..<2 {
        for kind in [Full, Partial(Some(1.0)), Join::Rip] {
          sheet = sheet.corner_join(
              covering,
              1 - covering,
              kind,
              None,
              feature="F5",
            ).sheet
          guard kind is Rip else { continue }
          for i, p in start.panels {
            let was = p.region.outer.segs
            let now = sheet.panels[i].region.outer.segs
            assert_eq(was.length(), now.length())
            for s in was {
              assert_true(
                now.any(x => {
                  s.start().dist2(x.start()) < 1.0e-9 &&
                  s.end().dist2(x.end()) < 1.0e-9
                }),
              )
            }
          }
        }
      }
    }
  }
}

///|
test "a corner's side carried on by other metal is refused" {
  let run = (points : Array[@values.Vec2]) => {
    try {
      ignore(
        retarget_tail(
          polygon(points),
          (v2(0.0, 0.0), v2(0.0, 2.0)),
          v2(0.0, 0.0),
          v2(1.0, 0.0),
          10.0,
          0.5,
          1.0,
        ),
      )
      true
    } catch {
      _ => false
    }
  }
  let clear = [
    v2(0.0, 0.0),
    v2(0.0, 2.0),
    v2(3.0, 2.0),
    v2(3.0, 4.0),
    v2(6.0, 0.0),
  ]
  let changed = [
    v2(0.0, 0.0),
    v2(0.0, 2.0),
    v2(0.5, 2.25),
    v2(0.5, 4.0),
    v2(6.0, 0.0),
  ]
  assert_true(run(clear))
  assert_true(run(clear.rev()))
  assert_true(!run(changed))
  assert_true(!run(changed.rev()))
}
