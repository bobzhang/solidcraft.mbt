// Ported from `crates/sketch/src/tests.rs`: `merge_regions`.

///|
fn solid(corners : Array[@values.Vec2]) -> @values.Region2 {
  { outer: @values.Loop2::polygon(corners), holes: [], }
}

///|
test "merging_adjacent_regions" {
  let m = @regions.merge_regions([
    solid(box_of(0.0, 0.0, 10.0, 10.0)),
    solid(box_of(10.0, 0.0, 20.0, 10.0)),
    solid([v(50.0, 0.0), v(60.0, 0.0), v(60.0, 10.0)]),
  ])
  assert_eq(m.length(), 2)
  let areas = m.map(region_area)
  areas.sort()
  assert_near(areas[0], 50.0, 1.0e-9)
  assert_near(areas[1], 200.0, 1.0e-9)
  // The two squares make one rectangle: the outline isn't left split where the shared edge was.
  let sides = m.map(r => r.outer.segs.length())
  assert_true(sides.contains(4) && sides.contains(3))
}

///|
/// Two regions on either side of an arc whose end is a tangent touch: the sketch splits the
/// touch into two corners a few hundredths of a micron apart, so each region's copy of the arc
/// ends at its own corner (#12612, 3e-5 to 6e-5 mm apart). Ends that close are one corner of a
/// profile (`ENDPOINT_JOIN_TOL`), so the arc is a shared boundary and the merged region is the
/// square without it. Before, the copies were not matched (within 1e-5 mm only) and stayed in the
/// outline as a slit, out along the arc and back, which SMLib's extrusion refused (status 1005).
test "regions_sharing_an_arc_whose_tangent_end_is_split_merge_without_a_slit" {
  let delta = 5.0e-6 // radians on r 10: 5e-5 mm
  let o = v(0.0, 0.0)
  let quarter : @values.Region2 = {
    outer: {
      segs: [
        Line(a=o, b=v(10.0, 0.0)),
        Arc(center=o, radius=10.0, start=0.0, sweep=HALF_PI),
        Line(a=v(0.0, 10.0), b=o),
      ],
    },
    holes: [],
  }
  let rest : @values.Region2 = {
    outer: {
      segs: [
        Line(a=on_circle(o, 10.0, delta), b=v(20.0, 0.0)),
        Line(a=v(20.0, 0.0), b=v(20.0, 20.0)),
        Line(a=v(20.0, 20.0), b=v(0.0, 20.0)),
        Line(a=v(0.0, 20.0), b=v(0.0, 10.0)),
        Arc(center=o, radius=10.0, start=HALF_PI, sweep=-(HALF_PI - delta)),
      ],
    },
    holes: [],
  }
  guard! @regions.merge_regions([quarter, rest]) is [r]
  assert_true(r.holes.is_empty())
  assert_near(region_area(r), 400.0, 1.0e-3)
  // The arc is not left in the outline.
  assert_true(r.outer.segs.all(s => s is Line(..)))
  assert_eq(r.outer.segs.length(), 4)
  // Every corner closes exactly: each side starts where the one before it ends.
  assert_eq(widest_gap(r.outer), 0.0)
}

///|
/// Merging regions that include or border a narrow sliver (width between `MERGE_TOL` and
/// `ENDPOINT_JOIN_TOL`) must never cancel the sliver's opposite sides against each other, nor
/// jump across its short step edges when chaining the merged boundary.
test "merge_regions_preserves_narrow_slivers_and_steps" {
  for d in [1.3169768e-5, 5.0e-5, 9.9e-5] {
    // (1) A narrow sliver profile alone stays a 4-segment rectangle.
    let sk = @sketch.Sketch::new()
    ignore(polygon(sk, box_of(0.0, 0.0, d, 2.0)))
    let ps = @regions.find_profiles(sk)
    assert_eq(ps.length(), 1)
    guard! @regions.merge_regions([ps[0].region]) is [m]
    assert_eq(m.outer.segs.length(), 4)
    assert_true(m.holes.is_empty())
    assert_near(region_area(m), 2.0 * d, 1.0e-11)

    // (2) Outer wall ring enclosing an inner pocket + shelf shifted left by `d`:
    let sk = @sketch.Sketch::new()
    ignore(polygon(sk, box_of(-16.5, -47.5, 16.5, 47.5)))
    ignore(polygon(sk, box_of(-14.625, -45.375, 14.625, 45.375)))
    ignore(polygon(sk, box_of(-14.625 - d, -1.0, 14.625 - d, 1.0)))
    let ps = @regions.find_profiles(sk)
    assert_eq(ps.length(), 4)

    // (2a) Selecting all profiles except the sliver produces the outer box with one clean
    // 4-segment sliver hole (never two 1-segment line holes).
    let without_sliver = ps.filter(p => p.area > 1.0e-2).map(p => p.region)
    guard! @regions.merge_regions(without_sliver) is [m]
    assert_eq(m.outer.segs.length(), 4)
    assert_eq(m.holes.map(h => h.segs.length()), [4])
    assert_near(region_area(m), 33.0 * 95.0 - 2.0 * d, 1.0e-8)

    // (2b) Selecting the wall ring alone merges its 3 adjacent inner holes into 1 clean
    // 8-segment stepped hole loop (never a diagonal + 1-segment line hole).
    guard! @regions.merge_regions([ps[0].region]) is [m]
    assert_eq(m.outer.segs.length(), 4)
    assert_eq(m.holes.map(h => h.segs.length()), [8])
    assert_true(widest_gap(m.holes[0]) <= 1.0e-12)
    assert_near(region_area(m), 33.0 * 95.0 - 29.25 * 90.75 - 2.0 * d, 1.0e-8)
  }

  // (3) A full circle cut at one point with radius in (MERGE_TOL, tol / TAU] stays a closed
  // profile (matching `has_width`, which keeps circles wider than `MERGE_TOL`).
  let sk = @sketch.Sketch::new()
  let r = 1.2e-6
  ignore(sk.add_circle(v(0.0, 0.0), r))
  ignore(sk.add_line(v(r, -1.0), v(r, 1.0)))
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_near(ps[0].area, PI * r * r, 1.0e-16)
}
