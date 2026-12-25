// Half and stepped sections. The numbers are those of
// crates/doc/src/drawing/cutting_line_tests.rs and crates/feature-drawing/src/section_reach.rs.

///|
test "the kept region holds the arrows' side" {
  // How much of a 40 by 40 box, sampled at the middles of its millimetre cells, a region holds.
  let cells = (corners : Array[Vec2]) => {
    let mut count = 0
    for i in 0..<40 {
      for j in 0..<40 {
        let p = vec2(i.to_double() + 0.5, j.to_double() + 0.5)
        let mut inside = false
        for side in sides(corners) {
          let (a, b) = side
          if (a.y > p.y) != (b.y > p.y) &&
            p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) {
            inside = !inside
          }
        }
        if inside {
          count += 1
        }
      }
    }
    count
  }
  let around : Aabb2 = { min: vec2(0.0, 0.0), max: vec2(40.0, 40.0), }
  let cases : Array[(SectionKind, Array[(Double, Double)], Bool, Int32)] = [
    (Full, [(-5.0, 20.0), (45.0, 20.0)], false, 800),
    (Full, [(-5.0, 20.0), (45.0, 20.0)], true, 800),
    (Full, [(10.0, 10.0), (12.0, 10.0)], false, 400),
    (Full, [(0.0, 0.0), (40.0, 20.0)], false, 400),
    (Half, [(-5.0, 20.0), (20.0, 20.0), (20.0, -5.0)], true, 1200),
    (Half, [(-5.0, 20.0), (20.0, 20.0), (20.0, 45.0)], false, 1200),
    (
      Offset,
      [(-5.0, 10.0), (15.0, 10.0), (15.0, 30.0), (45.0, 30.0)],
      false,
      900,
    ),
    (Aligned, [(20.0, 45.0), (20.0, 20.0), (45.0, 20.0)], true, 400),
    (Full, [(-5.0, 60.0), (45.0, 60.0)], false, 1600),
    (Full, [(-5.0, 60.0), (45.0, 60.0)], true, 0),
  ]
  for one in cases {
    let (kind, points, left, count) = one
    let region = cut_line(kind, points, left).kept(around)
    assert_true(@values.Loop2::polygon(region).signed_area() > 0.0)
    assert_eq(cells(region), count)
  }
}

///|
test "a step no longer than the tolerance is closed" {
  let stepped = (jog : Double) => {
    cut_line(Offset, [(0.0, 0.0), (5.0, 0.0), (5.0, jog), (9.0, jog)], false)
  }
  assert_true(
    stepped(1.0e-6).closed_within(2.0e-6) ==
    cut_line(Full, [(0.0, 0.0), (9.0, 0.0)], false),
  )
  assert_true(stepped(3.0e-6).closed_within(2.0e-6) == stepped(3.0e-6))
  let two = cut_line(
    Offset,
    [
      (0.0, 0.0),
      (5.0, 0.0),
      (5.0, 1.0e-6),
      (7.0, 1.0e-6),
      (7.0, 4.0),
      (9.0, 4.0),
    ],
    false,
  )
  assert_true(
    two.closed_within(2.0e-6) ==
    cut_line(Offset, [(0.0, 0.0), (7.0, 0.0), (7.0, 4.0), (9.0, 4.0)], false),
  )
  // The end pieces are carried on, however short.
  let ends = ring([(0.0, 0.0), (0.001, 0.0), (0.001, 3.0), (0.002, 3.0)])
  assert_true(closed_steps(ends, 0.01) == ends)
}

///|
test "spans join across gaps of the tolerance and intersect" {
  assert_true(
    covered_spans([(3.0, 4.0), (1.05, 2.0), (0.0, 1.0)], 0.1) ==
    [(0.0, 2.0), (3.0, 4.0)],
  )
  assert_true(
    shared_spans([(0.0, 2.0), (3.0, 4.0)], [(1.0, 3.5)]) ==
    [(1.0, 2.0), (3.0, 3.5)],
  )
  assert_true(
    uncovered_spans((0.0, 10.0), [(2.0, 3.0), (3.05, 5.0)], 0.1) ==
    [(0.0, 2.0), (5.0, 10.0)],
  )
  assert_true(uncovered_spans((1.05, 3.95), [(1.0, 4.0)], 0.1).is_empty())
}

///|
test "hatch lines run through the widest gap between the corners' heights" {
  assert_true(
    (hatch_origin(ring([(3.0, 1.0), (-4.0, 12.0), (0.0, 9.0)]), 0.0, 10.0) -
    vec2(0.0, 5.5)).len() <
    1.0e-12,
  )
  assert_true(
    (hatch_origin(ring([(1.0, 7.0), (2.0, 7.0)]), -PI / 2.0, 10.0) -
    vec2(6.5, 0.0)).len() <
    1.0e-12,
  )
  assert_true(hatch_origin([], 0.0, 10.0) == vec2(0.0, 0.0))
}

///|
test "half and stepped sections through a drilled box" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, top) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  // The box is 40 by 30 and 20 high, its hole of 10 across at (15, 12).
  let at = (p : (Double, Double)) => vec2(180.0 + p.0, 135.0 + p.1)
  let cut = (kind : SectionKind, points : Array[(Double, Double)], left : Bool) => {
    let (d, id) = d.add_section_along(
      top,
      kind,
      points.map(at),
      left,
      None,
      bodies,
      ids,
    )
    let view = d.resolve(id)
    let own = d.source_bodies(view, () => Ok(bodies))
    let frame = own.view_frame(view, d.view_centre(id))
    let areas = own.caps[0].map(f => {
      own.bodies[0].cap(f, frame).outer.signed_area()
    })
    areas.sort()
    (own, areas)
  }
  let near = (a : Array[Double], b : Array[Double]) => {
    a.length() == b.length() &&
    a.mapi((i, x) => (x - b[i]).abs() < 1.0e-9).all(x => x)
  }
  // Along the hole's middle, then at x = 28 up to y = 25: the last leg cuts 12 by 20 of the box.
  let (own, areas) = cut(
    Offset,
    [(-5.0, 12.0), (28.0, 12.0), (28.0, 25.0), (45.0, 25.0)],
    true,
  )
  assert_true(near(areas, [160.0, 200.0, 240.0]))
  // The two edges of the step, whole: both legs' cuts reach it over the full height.
  guard own.bodies[0].shape.steps is Some(steps) else { fail("no steps") }
  assert_eq(steps.omitted.length(), 2)
  assert_true(steps.partial.is_empty())
  assert_eq(steps.clips.length(), 1)
  for e in steps.omitted {
    let edge = own.bodies[0].shape.brep.edges[e]
    for v in [edge.vertices.0, edge.vertices.1] {
      assert_true(
        (own.bodies[0].shape.brep.vertices[v].point.x - 28.0).abs() < 1.0e-9,
      )
    }
    assert_true(own.bodies[0].shape.edge(e, true) == (false, false))
  }
  // A half section's second piece is seen end on: its line stays, and nothing of it is hatched.
  let (own, areas) = cut(Half, [(-5.0, 12.0), (15.0, 12.0), (15.0, -5.0)], true)
  assert_true(near(areas, [200.0]))
  guard own.bodies[0].shape.steps is Some(steps) else { fail("no steps") }
  assert_true(steps.omitted.is_empty() && steps.clips.is_empty())
}

///|
test "what a section keeps can be picked and measured, what it cuts away can't" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(5UL)
  let d = Drawing::new("D", a_sheet("a3"), None, Third, [], ids)
  let settings = { ..ViewSettings::none(), scale: Some(Scale::parse("1:1")), }
  let (d, top) = d.add_base(
    d.sheets[0].id,
    Top,
    Some(vec2(200.0, 150.0)),
    settings,
    bodies,
    ids,
  )
  let at = (p : (Double, Double)) => vec2(180.0 + p.0, 135.0 + p.1)
  // Cut at x = 15, looking to the right: the box from 15 to 40, seen from its left.
  let line : Array[(Double, Double)] = [(15.0, 35.0), (15.0, -5.0)]
  let (d, id) = d.add_section_along(
    top,
    Full,
    line.map(at),
    true,
    None,
    bodies,
    ids,
  )
  let view = d.resolve(id)
  guard view.cut is Some(cut) else { fail("no cut") }
  assert_true(cut.keeps(vec3(20.0, 0.0, 0.0)))
  assert_true(cut.keeps(vec3(15.0, 0.0, 0.0)))
  assert_true(!cut.keeps(vec3(10.0, 0.0, 0.0)))
  let stepped : Cut = {
    ..cut,
    line: cut_line(Half, [(-25.0, 0.0), (0.0, 0.0), (0.0, -25.0)], true),
  }
  let middle = cut.parent.origin
  let point = (x : Double, y : Double) => {
    middle + cut.parent.x.scale(x) + cut.parent.y.scale(y)
  }
  assert_true(!stepped.keeps(point(-5.0, -5.0)))
  assert_true(
    stepped.keeps(point(5.0, -5.0)) &&
    stepped.keeps(point(-5.0, 0.0)) &&
    stepped.keeps(point(-5.0, 5.0)),
  )
  // The far wall's upright edge is kept and is as high as the box.
  let own = d.source_bodies(view, () => Ok(bodies))
  let frame = own.view_frame(view, d.view_centre(id))
  let far = frame.to_paper(vec3(40.0, 0.0, 10.0))
  guard d.pick(id, far, bodies) is Some(picked) else { fail("nothing there") }
  assert_eq(picked.kind, "edge")
  let (d, dim) = d.add_dimension(
    id,
    [picked],
    NewDimension::usual(),
    bodies,
    ids,
  )
  guard d.stored("dimensions")
    is [Object({ "last_good": Number(value, ..), .. })] else {
    fail("no dimension")
  }
  assert_true((value - 20.0).abs() < 1.0e-9)
  let picture = d.picture(
    d.sheets[0].id,
    () => Ok(bodies),
    () => Err(Invalid("not asked for")),
    Some(test_letters()),
  )
  assert_true(picture.missing.is_empty())
  assert_eq(picture.dimensions.map(d => d.id), [dim])
}
