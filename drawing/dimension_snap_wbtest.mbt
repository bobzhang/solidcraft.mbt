// Ported from solidcore/crates/cad-geom/src/dimension_snap_tests.rs.

///|
/// A level dimension of the edge from (0, 20) to (40, 20), its line at y = 30 and its text's middle
/// 1.5 above it.
fn dragged() -> Dragged {
  {
    line: (vec2(0.0, 30.0), vec2(40.0, 30.0)),
    extensions: [
      (vec2(0.0, 21.0), vec2(0.0, 32.0)),
      (vec2(40.0, 21.0), vec2(40.0, 32.0)),
    ],
    outline: [],
    text: vec2(20.0, 31.5),
  }
}

///|
fn line_at(y : Double) -> (Vec2, Vec2) {
  (vec2(-5.0, y), vec2(45.0, y))
}

///|
fn usual_snaps(d : Dragged, others : Array[(Vec2, Vec2)]) -> DimensionSnaps? {
  d.snaps(others, part_offset=10.0, spacing=7.0, gap=1.0)
}

///|
test "a dimension alone snaps to its part offset and its middle" {
  guard! usual_snaps(dragged(), []) is Some(snaps)
  assert_eq(snaps.unit, vec2(1.0, 0.0))
  assert_eq(snaps.across, [(31.5, PartOffset)])
  assert_eq(snaps.along, [(20.0, Centre)])
  assert_eq(snaps.reach, Some(20.0))
}

///|
test "a parallel dimension gives whole spacings, two the fractions between them" {
  guard! usual_snaps(dragged(), [line_at(37.0)]) is Some(snaps)
  assert_eq(snaps.across, [
    (17.5, Spacing(3)),
    (24.5, Spacing(2)),
    // Also the part offset, which is kept.
    (31.5, PartOffset),
    (45.5, Spacing(1)),
    (52.5, Spacing(2)),
    (59.5, Spacing(3)),
  ])
  guard! dragged().snaps(
      [line_at(30.0), line_at(51.0)],
      part_offset=0.0,
      spacing=0.0,
      gap=1.0,
    )
    is Some(snaps)
  assert_eq(snaps.across, [
    (36.75, Fraction(1, 4)),
    (38.5, Fraction(1, 3)),
    (42.0, Fraction(1, 2)),
    (45.5, Fraction(2, 3)),
    (47.25, Fraction(3, 4)),
  ])
  guard! usual_snaps(dragged(), [line_at(37.0), line_at(37.0)]) is Some(snaps)
  assert_false(snaps.across.iter().any(s => s.1 is Fraction(_, _)))
  // One at a slant, one off to the side and one upright.
  let others = [
    (vec2(0.0, 40.0), vec2(40.0, 41.0)),
    (vec2(60.0, 40.0), vec2(90.0, 40.0)),
    (vec2(20.0, 40.0), vec2(20.0, 80.0)),
  ]
  guard! usual_snaps(dragged(), others) is Some(snaps)
  assert_eq(snaps.across, [(31.5, PartOffset)])
}

///|
test "a dragged text lands on the snaps in reach" {
  let below : Dragged = {
    line: (vec2(40.0, 10.0), vec2(0.0, 10.0)),
    extensions: [
      (vec2(0.0, 19.0), vec2(0.0, 8.0)),
      (vec2(40.0, 19.0), vec2(40.0, 8.0)),
    ],
    outline: [],
    text: vec2(20.0, 8.5),
  }
  guard! usual_snaps(below, [line_at(3.0)]) is Some(snaps)
  let (at, across, _) = snaps.snapped(vec2(20.0, 8.8), 1.0)
  assert_eq(across, Some(PartOffset))
  assert_true((at.y - 8.5).abs() < 1.0e-12)
  guard! usual_snaps(dragged(), [line_at(37.0)]) is Some(snaps)
  let (at, across, along) = snaps.snapped(vec2(20.6, 45.0), 1.0)
  assert_true(at.dist(vec2(20.0, 45.5)) < 1.0e-12)
  assert_eq((across, along), (Some(Spacing(1)), Some(Centre)))
  assert_eq(
    snaps.snapped(vec2(25.0, 48.0), 1.0),
    (vec2(25.0, 48.0), None, None),
  )
  for zone in [0.0, -1.0, @double.not_a_number, @double.infinity] {
    assert_true(snaps.snapped(vec2(20.0, 31.5), zone).1 is None)
  }
}

///|
test "numbers that aren't finite snap nothing" {
  let nan = @double.not_a_number
  let d = dragged()
  for
    line in [
      (vec2(0.0, 30.0), vec2(0.0, 30.0)),
      (vec2(nan, 30.0), vec2(40.0, 30.0)),
    ] {
    assert_true(usual_snaps({ ..d, line, }, []) is None)
  }
  let text = vec2(20.0, @double.infinity)
  assert_true(usual_snaps({ ..d, text, }, []) is None)
  for bad in [0.0, -7.0, nan, @double.infinity] {
    guard! d.snaps([line_at(37.0)], part_offset=bad, spacing=bad, gap=1.0)
      is Some(snaps)
    assert_true(snaps.across.is_empty())
  }
  let wild = [
    line_at(nan),
    line_at(1.0e300),
    line_at(-1.0e300),
    (vec2(nan, nan), vec2(1.0, 1.0)),
  ]
  guard! usual_snaps(d, wild) is Some(snaps)
  assert_true(snaps.across.iter().all(s => finite(s.0)))
}

///|
test "no snap lands on a line, and a crowd gives its nearest lines' snaps" {
  let beside = Array::makei(33, i => 40.0 + i.to_double())
  let snaps = across_snaps(None, 1.0, 30.0, beside, 10.0, 7.0)
  assert_false(
    snaps.iter().any(s => beside.iter().any(b => (s.0 - b).abs() <= 1.0e-9)),
  )
  let crowd = Array::makei(500, i => line_at(40.0 + i.to_double()))
  guard! usual_snaps(dragged(), crowd) is Some(snaps)
  assert_true(snaps.across.length() <= 1 + 32 * 2 * 3 + 31 * 5)
  assert_true(snaps.across.iter().any(s => (s.0 - 34.5).abs() < 1.0e-9))
}

///|
/// The outline of a block under the edge at y = 20, down to y = -10.
fn block_outline() -> Array[Seg2] {
  let corners = [
    vec2(0.0, 20.0),
    vec2(40.0, 20.0),
    vec2(40.0, -10.0),
    vec2(0.0, -10.0),
  ]
  Array::makei(4, i => Line(a=corners[i], b=corners[(i + 1) % 4]))
}

///|
/// The part offset of the edge at y = 20 dimensioned below the block, past `more` of its outline.
fn offset_below(more : Array[Seg2]) -> Double {
  let below : Dragged = {
    line: (vec2(0.0, -25.0), vec2(40.0, -25.0)),
    extensions: [
      (vec2(0.0, 19.0), vec2(0.0, -27.0)),
      (vec2(40.0, 19.0), vec2(40.0, -27.0)),
    ],
    outline: more,
    text: vec2(20.0, -23.5),
  }
  match usual_snaps(below, []) {
    Some({ across: [(at, PartOffset)], .. }) => at
    _ => 0.0
  }
}

///|
test "the part offset stands clear of the outline within the span" {
  let block = block_outline()
  assert_eq(offset_below([]), 11.5)
  assert_eq(offset_below(block), -18.5)
  let tab : Seg2 = Line(a=vec2(60.0, -40.0), b=vec2(80.0, -40.0))
  // A slope that leaves the span at x = 40, where it has come down to y = -20.
  let slope : Seg2 = Line(a=vec2(30.0, -10.0), b=vec2(50.0, -30.0))
  assert_true((offset_below([..block, tab, slope]) + 28.5).abs() < 1.0e-9)
  let round : Seg2 = Arc(
    center=vec2(20.0, -10.0),
    radius=5.0,
    start=PI,
    sweep=PI,
  )
  assert_true((offset_below([..block, round]) + 23.5).abs() < 0.02)
  let bad : Seg2 = Line(
    a=vec2(@double.not_a_number, -50.0),
    b=vec2(20.0, @double.infinity),
  )
  assert_eq(offset_below([bad]), 11.5)
  // Two centres under the block's top: the line clears the top.
  let centres = {
    ..dragged(),
    extensions: [
      (vec2(0.0, 11.0), vec2(0.0, 32.0)),
      (vec2(40.0, 11.0), vec2(40.0, 32.0)),
    ],
    outline: block,
  }
  guard! usual_snaps(centres, []) is Some(snaps)
  assert_eq(snaps.across, [(31.5, PartOffset)])
}
