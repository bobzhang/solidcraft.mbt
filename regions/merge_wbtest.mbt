// Ported from the unit tests of `crates/sketch/src/profiles.rs`: `merge_regions` and
// `with_slivers_between`.

///|
/// A circle drawn twice at one place is one region far from the origin too (#5543): the two
/// copies start at different angles, and their centres, summed about the origin, lost their
/// digits there and came out further apart than a repeat may be, so both were kept.
test "a_circle_drawn_twice_far_from_the_origin_is_one_region" {
  for far in [0.0, 1.0e3, 1.0e6, 1.0e7] {
    let centre = v(far, 0.7 * far)
    let merged = merge_regions([
      solid(@values.Loop2::circle(centre, 5.0)),
      solid(@values.Loop2::circle(centre, 5.0, start=1.0)),
    ])
    assert_eq(merged.length(), 1)
    assert_true((merged[0].area() - 25.0 * PI).abs() < 1.0e-6)
  }
}

///|
/// #25609: a line crossing a fit-point spline between two fit points splits the spline's
/// cubic for the lens region while the outer region spans the unbroken cubic. Merging both
/// regions splits the partially overlapping cubic so the shared stretch cancels cleanly and
/// leaves one closed loop with no partially coincident edges.
test "merging_regions_split_across_a_fit_spline_between_fit_points_cancels_the_shared_stretch" {
  let sk = @sketch.Sketch::new()
  ignore(
    fit_spline(sk, [
      v(-6.0, 1.0),
      v(0.0, 0.0),
      v(10.0, 3.0),
      v(20.0, 4.5),
      v(30.0, 3.0),
      v(39.0, 0.5),
      v(41.0, -0.5),
      v(44.0, -2.0),
    ]),
  )
  let outline = [
    v(44.0, -2.0),
    v(49.0, -2.0),
    v(49.0, 20.0),
    v(-11.0, 20.0),
    v(-6.0, 1.0),
  ]
  for i in 1..<outline.length() {
    ignore(sk.add_line(outline[i - 1], outline[i]))
  }
  ignore(sk.add_line(v(0.0, 0.0), v(41.0, 0.0)))
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 2)
  let expected_area = ps[0].area + ps[1].area
  let merged = merge_regions([ps[0].region, ps[1].region])
  assert_eq(merged.length(), 1)
  assert_true(merged[0].holes.is_empty())
  assert_true((merged[0].area() - expected_area).abs() < 1.0e-6)
  assert_true(widest_gap(merged[0].outer) < 1.0e-6)
  // No pair of segments in the merged loop may partially overlap along the same curve.
  let segs = merged[0].outer.segs
  let tol = ENDPOINT_JOIN_TOL
  for i, a in segs {
    for j in (i + 1)..<segs.length() {
      for b in [segs[j], segs[j].reversed()] {
        assert_true(!same_seg(a, b, tol, MERGE_TOL))
        assert_true(partial_overlap(a, b, tol, MERGE_TOL) is None)
      }
    }
  }
}

///|
/// Merging two regions whose shared boundary is an interior sub-stretch of one cubic
/// (double crossing inside one cubic) or a staggered overlap cancels only the shared stretch.
test "merging_regions_cancels_interior_and_staggered_partial_cubic_overlaps" {
  // Case A: a line crosses a single cubic twice (interior sub-cubic shared between lens and
  // lower region).
  let sk = @sketch.Sketch::new()
  ignore(
    control_spline(sk, [(0.0, 0.0), (10.0, 12.0), (30.0, 12.0), (40.0, 0.0)]),
  )
  ignore(sk.add_line(v(0.0, 0.0), v(40.0, 0.0)))
  ignore(sk.add_line(v(0.0, 5.0), v(40.0, 5.0)))
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 2)
  let merged = merge_regions([ps[0].region, ps[1].region])
  assert_eq(merged.length(), 1)
  assert_true((merged[0].area() - (ps[0].area + ps[1].area)).abs() < 1.0e-6)
  assert_true(widest_gap(merged[0].outer) < 1.0e-6)

  // Case B: staggered overlap along one cubic: top region runs [0..0.7], bottom region runs
  // [1..0.3].
  let c = @values.Seg2::Cubic(
    p0=v(0.0, 0.0),
    p1=v(10.0, 4.0),
    p2=v(20.0, 4.0),
    p3=v(30.0, 0.0),
  )
  let top_seg = exact_part(c, 0.0, 0.7)
  let bot_seg = exact_part(c, 0.3, 1.0).reversed()
  let top = solid({
    segs: [
      top_seg,
      Line(a=top_seg.end(), b=v(top_seg.end().x, 10.0)),
      Line(a=v(top_seg.end().x, 10.0), b=v(0.0, 10.0)),
      Line(a=v(0.0, 10.0), b=top_seg.start()),
    ],
  })
  let bot = solid({
    segs: [
      bot_seg,
      Line(a=bot_seg.end(), b=v(bot_seg.end().x, -10.0)),
      Line(a=v(bot_seg.end().x, -10.0), b=v(30.0, -10.0)),
      Line(a=v(30.0, -10.0), b=bot_seg.start()),
    ],
  })
  let want_area = top.area() + bot.area()
  let merged = merge_regions([top, bot])
  assert_eq(merged.length(), 1)
  assert_true((merged[0].area() - want_area).abs() < 1.0e-6)
  assert_true(widest_gap(merged[0].outer) < 1.0e-6)

  // Case C: a degree-8 Bézier that meets a straight cubic at t = 0, 0.25, 0.5, 0.75, 1 but
  // bulges past MERGE_TOL between those parameters must NOT be treated as a partial overlap.
  let straight = @values.Seg2::Cubic(
    p0=v(-100.0, 0.0),
    p1=v(0.0, 0.0),
    p2=v(100.0, 0.0),
    p3=v(200.0, 0.0),
  )
  let mono = [
    0.0,
    9.0 / 10240.0,
    -33.0 / 2560.0,
    149.0 / 2560.0,
    -35.0 / 256.0,
    23.0 / 128.0,
    -11.0 / 80.0,
    3.0 / 50.0,
    -1.0 / 100.0,
  ]
  let binom = (n : Int32, k : Int32) => {
    let mut r = 1.0
    for i in 0..<k {
      r = r * (n - i).to_double() / (i + 1).to_double()
    }
    r
  }
  let pts = Array::makei(9, i => {
    let mut y = 0.0
    for j in 0..<=i {
      y += mono[j] * binom(i, j) / binom(8, j)
    }
    v(100.0 * (i.to_double() / 8.0), y)
  })
  guard! @profile.bezier(pts) is Some(wavy)
  assert_true(wavy.point_at(0.125).y.abs() > 5.0 * MERGE_TOL)
  assert_true(
    partial_overlap(straight, wavy.reversed(), ENDPOINT_JOIN_TOL, MERGE_TOL)
    is None,
  )
}

///|
/// #11924: the reporter's sketch: a circle and an arc drawn almost on it (its centre 1.4 micron
/// off) split the profiles beside them into halves, with slivers a micron wide between the
/// circle and the arc. The two halves picked take those slivers along; together they cover
/// what the circle's half and the slivers do. A region of ordinary width is never taken.
/// The original reads the sketch from JSON, with its constraints, which the search does not
/// look at: here its points and curves are added one by one.
test "hairline_slivers_between_picked_regions_are_taken_along" {
  let sk = @sketch.Sketch::new()
  // Points 1 to 13; 0 is the origin.
  for
    p in [
      v(32.45, 7.698628719231746),
      v(37.45, 7.698628719231746),
      v(32.45, 6.95),
      v(37.45, 6.95),
      v(37.45, 8.447257438463492),
      v(32.45, 8.447257438463492),
      v(34.95, 7.698628719231746),
      v(34.95, 5.95),
      v(34.95, 6.95),
      v(33.19982864156647, 7.682597241240228),
      v(32.451370340253256, 7.6986287192317295),
      v(36.7006805684385, 7.6666851833544944),
      v(37.44862872851365, 7.69862871923171),
    ] {
    ignore(sk.add_point(p))
  }
  let kinds : Array[(@sketch.CurveKind, String)] = [
    (Circle(c=1, r=0.75), "c1"),
    (Circle(c=2, r=0.75), "c2"),
    (Line(a=3, b=4), "l4"),
    (Line(a=4, b=5), "l5"),
    (Line(a=5, b=6), "l6"),
    (Line(a=6, b=3), "l7"),
    (Line(a=3, b=5), "l8"),
    (Line(a=4, b=6), "l9"),
    (Line(a=8, b=9), "l11"),
    (Arc(c=11, a=3, b=6), "a1"),
    (Arc(c=13, a=5, b=4), "a2"),
  ]
  for one in kinds {
    let (kind, id) = one
    let ci = sk.add_curve(kind, id~)
    sk.curves[ci].construction = id == "l8" || id == "l9"
    sk.curves[ci].reversed = id == "a1"
  }
  let all = find_profiles(sk).map(p => p.region)
  assert_eq(all.length(), 15)
  let near = (r : @values.Region2, x : Double) => {
    (r.centroid().x - x).abs() < 1.0e-3 && (r.area() - 0.883).abs() < 1.0e-3
  }
  let halves = [37.768, 37.132].map(x => all.filter(r => near(r, x))[0])
  let taken = with_slivers_between(all, halves)
  let slivers = taken[2:].to_owned()
  assert_true(!slivers.is_empty() && slivers.all(r => r.area() < 1.0e-3))
  let merged = merge_regions(taken)
  assert_eq(merged.length(), 1)
  let picked = sum(taken.map(r => r.area()))
  assert_true((merged[0].area() - picked).abs() < 1.0e-9)
  // Picked again, a sliver is not added twice, and a pick of everything adds nothing.
  assert_eq(with_slivers_between(all, taken).length(), taken.length())
  assert_eq(with_slivers_between(all, all).length(), all.length())
  // The 0.88 mm² halves are no slivers: picking one sliver takes neither along.
  assert_true(
    with_slivers_between(all, [slivers[0]]).all(r => r.area() < 1.0e-3),
  )
}
