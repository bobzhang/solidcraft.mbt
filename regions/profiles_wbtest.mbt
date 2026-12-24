// Ported from the unit tests of `crates/sketch/src/profiles.rs`: lobes, grids, the search
// island by island, and regions bounded by splines, conics and ellipses.

///|
fn plain_edge(seg : @values.Seg2, u : Int32, v : Int32) -> Edge {
  { seg, u, v, id: "", tag: None, coverage: None, analytic: true, curve: 0, }
}

///|
/// A lobe is a stretch back to the node it left: it is left out of the loop, and a loop
/// through its nodes once each has no lobe to look for (the search would be the square of
/// the loop's length there, an imported outline of thousands of segments).
test "a_lobe_of_no_area_is_left_out_and_a_loop_with_no_revisited_node_keeps_all" {
  let line = (a, b) => @values.Seg2::Line(a~, b~)
  let steps = (segs : Array[@values.Seg2], nodes : Array[(Int32, Int32)]) => {
    nodes.mapi((i, n) => Step::{
      half: 2 * i,
      from: n.0,
      to: n.1,
      edge: plain_edge(segs[i], n.0, n.1),
    })
  }
  // A loop that runs out and back along one line: edges 1 and 2 are a lobe of no area.
  let segs = [
    line(v(0.0, 0.0), v(1.0, 0.0)),
    line(v(1.0, 0.0), v(2.0, 0.0)),
    line(v(2.0, 0.0), v(1.0, 0.0)),
    line(v(1.0, 0.0), v(1.0, 1.0)),
    line(v(1.0, 1.0), v(0.0, 0.0)),
  ]
  let nodes = [(0, 1), (1, 2), (2, 1), (1, 3), (3, 0)]
  assert_eq(without_lobes_of_no_area(segs, steps(segs, nodes), _ => false), [
    true, false, false, true, true,
  ])
  // Each node is left once: nothing to take out, however long the loop.
  let n = 5000
  let at = (k : Int32) => {
    let a = TAU * k.to_double() / n.to_double()
    v(100.0 * @det.cos(a), 100.0 * @det.sin(a))
  }
  let unique = Array::makei(n, k => line(at(k), at(k + 1)))
  let nodes = Array::makei(n, k => (k, (k + 1) % n))
  assert_true(
    without_lobes_of_no_area(unique, steps(unique, nodes), _ => false).all(k =>
      k),
  )
}

///|
/// An outline imported as thousands of short segments is one closed profile, found as one:
/// the search splits it into islands by piece boxes, and the parts are a share of the
/// drawing's extent, not sixteen per segment.
test "an_imported_outline_of_short_segments_is_one_profile" {
  let sk = @sketch.Sketch::new()
  let n = 3000
  let at = (k : Int32) => {
    let a = TAU * k.to_double() / n.to_double()
    v(100.0 * @det.cos(a), 100.0 * @det.sin(a))
  }
  for k in 0..<n {
    ignore(sk.add_line(at(k), at(k + 1)))
  }
  let profiles = find_profiles(sk)
  assert_eq(profiles.length(), 1)
  assert_true(profiles[0].hole_curves.is_empty())
  assert_eq(profiles[0].outer_curves.length(), n)
}

///|
test "grid_cells_refuse_infinite_and_huge_boxes" {
  let bounds = (x0, y0, x1, y1) => @geom.Aabb2::{
    min: v(x0, y0),
    max: v(x1, y1),
  }
  let infinity = @double.infinity
  let small = bounds(0.0, 0.0, 10.0, 10.0)
  let grid = Grid::new([small])
  // A box spanning the whole grid touches the 2 x 2 cells at its corners.
  assert_eq(grid.cells(small).map(c => c.length()), Some(4))
  let inf = bounds(-infinity, -infinity, infinity, infinity)
  assert_true(grid.cells(inf) is None)
  assert_true(grid.cells(bounds(@double.not_a_number, 0.0, 1.0, 1.0)) is None)
  let huge = bounds(-1.0e300, -1.0e300, 1.0e300, 1.0e300)
  assert_true(grid.cells(huge) is None)
  // A grid built over an infinite box falls back to unit cells and still answers.
  let grid = Grid::new([small, inf])
  assert_true(grid.cells(inf) is None)
  assert_true(grid.cells(huge) is None)
}

///|
/// The part of a conic between two of its points ends at the second one: a conic's tail
/// after a split has its parameter re-normalised, so the end is not at the old fraction.
test "exact_between_ends_a_conic_part_at_its_given_point" {
  let conic = @values.Seg2::Conic(
    a=v(0.0, 0.0),
    apex=v(1.0, 1.0),
    b=v(2.0, 0.0),
    w=0.5,
  )
  let from = conic.point_at(0.5)
  let to = conic.point_at(0.75)
  guard! exact_between(conic, from, to, 1.0e-9) is Some(part)
  assert_true(part.start().dist(from) < 1.0e-9 && part.end().dist(to) < 1.0e-9)
  guard! exact_between(conic, to, from, 1.0e-9) is Some(back)
  assert_true(back.start().dist(to) < 1.0e-9 && back.end().dist(from) < 1.0e-9)
}

///|
fn cubic_lens(sk : @sketch.Sketch, reversed : Bool) -> Unit raise {
  // SVG's default pixel scale. The two cubic integrals give area 1353/20 before scaling.
  let scale = 25.4 / 96.0
  for
    controls in [
      [(0.0, 0.0), (0.0, 5.0), (12.0, 4.0), (11.0, -1.0)],
      [(11.0, -1.0), (10.0, -6.0), (-1.0, -5.0), (0.0, 0.0)],
    ] {
    let controls = if reversed { controls.rev() } else { controls }
    // Equal coordinates deliberately use separate point IDs, as imported curves can.
    ignore(control_spline(sk, controls.map(c => (c.0 * scale, -c.1 * scale))))
  }
}

///|
/// #15408: repeated SVG outlines must not erase the region when their direction reverses.
test "duplicate_cubic_outlines_keep_the_profile_and_source_curves" {
  for reversed in [true, false] {
    let sk = @sketch.Sketch::new()
    cubic_lens(sk, false)
    let original = find_profiles(sk)
    assert_eq(original.length(), 1)
    let scale = 25.4 / 96.0
    let expected = 1353.0 / 20.0 * (scale * scale)
    assert_true((original[0].area - expected).abs() < 1.0e-12)
    let first_copy = sk.points.length()
    cubic_lens(sk, reversed)
    for i in first_copy..<sk.points.length() {
      let point = sk.points[i]
      let flip = (x : Double) => if x == 0.0 { -x } else { x }
      point.pos = v(flip(point.pos.x), flip(point.pos.y))
    }
    let points = sk.points.map(p => { ..p, })
    let curves = sk.curves.map(c => { ..c, })
    ignore(islands_match_whole(sk))
    assert_same(find_profiles(sk), original)
    assert_eq(sk.curves.length(), 4)
    // Finding profiles preserves every imported curve and point.
    assert_eq(sk.points, points)
    assert_eq(sk.curves, curves)
  }
}

///|
/// The original's `moving_a_duplicate_cubic_outline_updates_cached_profiles`; there is no
/// cache here.
test "moving_a_duplicate_cubic_outline_gives_a_second_region" {
  let sk = @sketch.Sketch::new()
  cubic_lens(sk, false)
  let first_copy = sk.points.length()
  cubic_lens(sk, true)
  assert_eq(find_profiles(sk).length(), 1)
  for i in first_copy..<sk.points.length() {
    let point = sk.points[i]
    point.pos = v(point.pos.x + 10.0, point.pos.y)
  }
  ignore(islands_match_whole(sk))
  let profiles = find_profiles(sk)
  assert_eq(profiles.length(), 2)
  for curve in sk.curves {
    assert_true(profiles.any(p => p.outer_curves.contains(curve.id)))
  }
}

///|
test "cubic_boundaries_with_the_same_ends_keep_their_distinct_regions" {
  let sk = @sketch.Sketch::new()
  for
    controls in [
      [(0.0, 0.0), (0.0, 3.0), (3.0, 3.0), (3.0, 0.0)],
      [(3.0, 0.0), (3.0, -3.0), (0.0, -3.0), (0.0, 0.0)],
      [(0.0, 0.0), (0.0, 2.0), (3.0, 2.0), (3.0, 0.0)],
    ] {
    ignore(control_spline(sk, controls))
  }
  ignore(islands_match_whole(sk))
  let profiles = find_profiles(sk)
  assert_eq(profiles.length(), 2)
  for curve in sk.curves {
    assert_true(profiles.any(p => p.outer_curves.contains(curve.id)))
  }
}

///|
/// #6896: letters with counters (holes), a frame round them that touches none (its holes
/// come from other islands), a disc in a counter, a circle crossing two letters, and curves
/// whose ends join or cross next to another curve's end from just apart. The original's
/// letters come from its text sketches, which are not ported: here they are rings of lines,
/// arcs and splines at about the same places.
test "profiles_found_island_by_island_match_one_whole_search" {
  let sk = @sketch.Sketch::new()
  // "B": a box with two square counters.
  rectangle(sk, 5.0, 0.0, 12.0, 10.0)
  rectangle(sk, 7.0, 1.0, 10.0, 4.0)
  rectangle(sk, 7.0, 6.0, 10.0, 9.0)
  // "8": two round counters in a stadium.
  ignore(sk.add_arc(v(17.0, 7.0), v(20.0, 7.0), v(14.0, 7.0)))
  ignore(sk.add_line(v(14.0, 7.0), v(14.0, 3.0)))
  ignore(sk.add_arc(v(17.0, 3.0), v(14.0, 3.0), v(20.0, 3.0)))
  ignore(sk.add_line(v(20.0, 3.0), v(20.0, 7.0)))
  ignore(sk.add_circle(v(17.0, 7.0), 1.5))
  ignore(sk.add_circle(v(17.0, 3.0), 1.5))
  // "O": two rings of two cubics.
  for h in [5.0, 3.0] {
    for s in [1.0, -1.0] {
      ignore(
        control_spline(sk, [
          (28.5 - h, 5.0),
          (28.5 - h, 5.0 + s * h * 4.0 / 3.0),
          (28.5 + h, 5.0 + s * h * 4.0 / 3.0),
          (28.5 + h, 5.0),
        ]),
      )
    }
  }
  // "A" and "R".
  for
    t in [
      [(5.0, -20.0), (13.0, -20.0), (9.0, -10.0)],
      [(7.5, -18.0), (10.5, -18.0), (9.0, -14.0)],
    ] {
    for i in 0..<3 {
      let (a, b) = (t[i], t[(i + 1) % 3])
      ignore(sk.add_line(v(a.0, a.1), v(b.0, b.1)))
    }
  }
  rectangle(sk, 15.0, -20.0, 22.0, -10.0)
  rectangle(sk, 17.0, -15.0, 20.0, -12.0)
  rectangle(sk, 0.0, -30.0, 60.0, 15.0)
  // A disc inside the O's counter, touching nothing: the counter's hole... and a profile.
  let disc = sk.add_circle(v(28.5, 5.0), 1.0)
  let disc = sk.curves[disc].id
  // A circle across the A and the R: one island with both.
  ignore(sk.add_circle(v(14.0, -15.0), 4.0))
  // A triangle whose corners miss by 5e-5 (joined), beside a line crossing next to a stray
  // end 5e-4 away (the stray end decides whether the crossing cuts).
  ignore(sk.add_line(v(70.0, 0.0), v(80.0, 0.0)))
  ignore(sk.add_line(v(80.0 + 5.0e-5, 0.0), v(75.0, 8.0)))
  ignore(sk.add_line(v(75.0, 8.0 + 5.0e-5), v(70.0, 0.0)))
  rectangle(sk, 90.0, 0.0, 100.0, 10.0)
  ignore(sk.add_line(v(95.0, -5.0), v(95.0, 15.0)))
  ignore(sk.add_line(v(95.0 + 5.0e-4, 10.0 + 5.0e-4), v(105.0, 20.0)))
  // An arc and a ring far off on their own.
  ignore(sk.add_arc(v(130.0, 0.0), v(135.0, 0.0), v(125.0, 0.0)))
  ignore(sk.add_line(v(125.0, 0.0), v(135.0, 0.0)))
  ignore(sk.add_circle(v(150.0, 0.0), 5.0))
  ignore(sk.add_circle(v(150.0, 0.0), 3.0))
  let islands = islands_match_whole(sk)
  assert_true(islands >= 8)
  let profiles = find_profiles(sk)
  // The frame has the letters (and their crossing circle) as holes, across island borders.
  guard! profiles.filter(p => {
      p.outer_curves.length() == 4 && p.region.outer.signed_area() > 2000.0
    })
    is [frame]
  assert_true(frame.hole_curves.length() >= 4)
  // The disc in the O's counter is a hole of the counter, which is its own profile.
  assert_true(profiles.any(p => p.hole_curves.any(h => h == [disc])))
}

///|
/// #12324: a fit spline ending on another fit spline between two of the samples its polyline
/// takes, and bulging out of it, closes a region with it. The chords run up to the sampling
/// tolerance inside the curve, so the bulge's ends, on the curve itself, ended short of them
/// and the region was not found. The original's outline is one closed spline; here it is an
/// open one through the same points with a line from its last point to its first.
test "a_spline_ending_on_a_spline_between_its_samples_closes_a_region" {
  let sk = @sketch.Sketch::new()
  let ring = [
    v(20.0, 0.0),
    v(10.0, 17.0),
    v(-10.0, 17.0),
    v(-20.0, 0.0),
    v(-10.0, -17.0),
    v(10.0, -17.0),
  ]
  let outline = fit_spline(sk, ring)
  ignore(sk.add_line(ring[5], ring[0]))
  let pieces = sk.exact_pieces(outline)
  assert_true(pieces.length() >= 2)
  // The point of a piece furthest out from the middle chord of its polyline.
  let off_chord = (seg : @values.Seg2) => {
    let poly = seg.polyline(SAMPLE_TOL)
    let k = (poly.length() / 2 - 1).max(0)
    let (p, q) = (poly[k], poly[k + 1])
    let e = seg.point_at(seg.closest_param((p + q).scale(0.5)))
    ((e - p).cross(q - p).abs() / p.dist(q), e)
  }
  let (gap0, start) = off_chord(pieces[0])
  let (gap1, end) = off_chord(pieces[1])
  assert_true(gap0 > 1.0e-4 && gap1 > 1.0e-4)
  // Bulging out past the fit point the two pieces share.
  let corner = pieces[0].end().scale(1.15)
  let bulge = fit_spline(sk, [start, corner, end])
  ignore(islands_match_whole(sk))
  let profiles = find_profiles(sk)
  assert_eq(profiles.length(), 2)
  let outline = sk.curves[outline].id
  let bulge = sk.curves[bulge].id
  guard! profiles.filter(p => p.outer_curves.contains(bulge)) is [lens]
  assert_true(lens.outer_curves.contains(outline))
  guard! profiles.filter(p => !p.outer_curves.contains(bulge)) is [inside]
  assert_true(lens.area > 0.1 && lens.area < inside.area * 0.2)
  assert_true(widest_gap(lens.region.outer) < 1.0e-6)
}

///|
/// #20555: a region whose end runs along a spline split in two and a copy of it 0.0004 mm
/// away. The copies never cross, but their polylines do, so the loop changes curve many times
/// along its end. A junction whose crossing was found (a chord of one copy against the exact
/// other) moved its plain neighbour's end there; the exact run then gave up at its other end,
/// which put its polyline back and left the loop open by 0.0077 mm. The loop is closed, and
/// its area is the drawing's: the end lies within the copies' 0.00044 mm apart plus the
/// 0.001 mm chord tolerance of the copy that bounds it, over the region's 4 mm height, so
/// within 0.006 mm2 of the area to the right of the copy.
test "a_region_ending_on_two_near_copies_of_a_spline_is_a_closed_loop" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(10.0, -2.0006), v(35.0, -2.0006)))
  ignore(sk.add_line(v(10.0, 1.9994), v(35.0, 1.9994)))
  ignore(sk.add_line(v(35.0, -2.0006), v(35.0, 1.9994)))
  // A cubic quarter of the arc r = 20 about the origin from y = -2 to 0, the half from 0 to
  // 2, and one cubic over the same arc about (0.0004, 0.0004), past both lines.
  for
    controls in [
      [(19.89975, -2.0), (19.96654, -1.33543), (20.0, -0.66792), (20.0, 0.0)],
      [(20.0, 0.0), (20.0, 0.66792), (19.96654, 1.33543), (19.89975, 2.0)],
      [
        (19.8991, -2.01),
        (20.03515, -0.66338),
        (20.03416, 0.69358),
        (19.89613, 2.04),
      ],
    ] {
    ignore(control_spline(sk, controls))
  }
  guard! find_profiles(sk).filter(p => p.contains(v(30.0, 0.0))) is [region, ..]
  assert_true(widest_gap(region.region.outer) < 1.0e-9)
  // The area between the lines right of the copy, x = 35 - X(t) integrated against Y'(t)
  // over the copy's cubic between the lines (Simpson's rule, 200 000 steps).
  let right_of_copy = 60.1319328
  assert_true((region.area - right_of_copy).abs() < 6.0e-3)
}

///|
/// #17462: a spline crossing a circle bounds both regions with its exact sub-curve up to the
/// true crossings. The polyline pieces the circle splits lost their spline's tag, so each
/// loop bridged from the last whole piece to the crossing with a straight chord, a sliver
/// face on the extruded wall that a fillet along the spline then ran into.
test "a_spline_crossing_a_circle_keeps_its_exact_curve_to_the_crossings" {
  let sk = @sketch.Sketch::new()
  let circle = sk.add_circle(v(0.0, 0.0), 5.0)
  let spline = control_spline(sk, [
    (0.5, -8.0),
    (6.0, -3.0),
    (6.5, 3.5),
    (1.0, 8.0),
  ])
  let circle = sk.curves[circle].id
  let spline = sk.curves[spline].id
  let profiles = find_profiles(sk)
  assert_eq(profiles.length(), 2)
  // Together they are the disc: neither loop takes more or less of the spline.
  let area = sum(profiles.map(p => p.area))
  assert_true((area - 25.0 * PI).abs() < 1.0e-6)
  for p in profiles {
    assert_true(
      p.outer_curves.contains(circle) && p.outer_curves.contains(spline),
    )
    // No chord stands in for the spline.
    assert_true(!p.region.outer.segs.any(s => s is Line(..)))
    assert_true(widest_gap(p.region.outer) < 1.0e-9)
    for s in p.region.outer.segs {
      if s is Cubic(..) {
        // The spline's ends in the loop are its crossings.
        for end in [s.start(), s.end()] {
          assert_true((end.len() - 5.0).abs() < 1.0e-9)
        }
      }
    }
  }
}

///|
/// #20781: a line crossing a spline at a shallow angle (close to its flat top) found no
/// true crossing within a hundredth of the chords' one, so both loops kept the spline's chords
/// instead of the exact curve, and a cut along it came out as a run of planar slivers. The
/// original's spline is closed; here it is open, over the same control points from the lowest
/// round to the next but one, closed below by a line.
test "a_line_crossing_a_spline_at_a_shallow_angle_keeps_the_exact_curve" {
  let sk = @sketch.Sketch::new()
  let controls = Array::makei(12, k => {
    let a = TAU * (k - 3).to_double() / 12.0
    (30.0 * @det.cos(a), 10.0 * @det.sin(a))
  })
  let spline = control_spline(sk, controls)
  let first = controls[0]
  let last = controls[11]
  ignore(sk.add_line(v(last.0, last.1), v(first.0, first.1)))
  let mut top = -1.0e300
  for p in sk.polyline(spline) {
    top = top.fmax(p.y)
  }
  ignore(sk.add_line(v(-40.0, top - 0.004), v(40.0, top - 0.004)))
  let profiles = find_profiles(sk)
  assert_eq(profiles.length(), 2)
  let lines = profiles.map(p => {
    p.region.outer.segs.filter(s => s is Line(..)).length()
  })
  lines.sort()
  // The cap has the cutting line only, the rest the closing line too: no chord stands in for
  // the spline.
  assert_eq(lines, [1, 2])
  for p in profiles {
    assert_true(widest_gap(p.region.outer) < 1.0e-6)
  }
}

///|
/// #17462: a split piece keeps its free-form tag, so a loop that enters a spline at a
/// crossing inside its first piece and leaves it at one inside its last has as many
/// pieces, in order, as the whole spline. It is still only the part between the crossings:
/// the regions either side of a line cut close to the spline's ends add up to the uncut
/// region.
test "a_loop_between_crossings_in_a_splines_end_pieces_takes_only_the_part_between_them" {
  let lens = (cut : Bool) => {
    let sk = @sketch.Sketch::new()
    let a = sk.add_point(v(0.0, 0.0))
    let b = sk.add_point(v(10.0, 0.0))
    let c = sk.add_point(v(0.0, 6.0))
    let d = sk.add_point(v(10.0, 6.0))
    ignore(
      sk.add_curve(
        @sketch.CurveKind::spline([a, c, d, b], control=true, degree=3),
      ),
    )
    ignore(sk.add_line_pts(a, b))
    if cut {
      // y = 0.1 meets the spline at t ~ 0.0056 and 0.9944, inside its first and last
      // polyline pieces (about 0.011 of t each): the arch above it is the spline from
      // the one crossing to the other, as many pieces in order as the whole spline.
      ignore(sk.add_line(v(-1.0, 0.1), v(11.0, 0.1)))
    }
    find_profiles(sk)
  }
  let whole = lens(false)
  assert_eq(whole.length(), 1)
  let cut = lens(true)
  assert_eq(cut.length(), 2)
  let total = sum(cut.map(p => p.area))
  assert_true((total - whole[0].area).abs() < 1.0e-9 * whole[0].area)
}

///|
/// #6896: past the edge limit, the old single search dropped profiles silently. The limit
/// now holds per island, so many small islands are all found, and an island too large says
/// so.
test "profile_limit_holds_per_island_and_says_when_it_cuts_the_search_short" {
  let sk = @sketch.Sketch::new()
  for k in 0..<30 {
    let x = k.to_double() * 20.0
    rectangle(sk, x, 0.0, x + 10.0, 10.0)
  }
  let whole = searched(sk, 50, false)
  assert_true(whole.incomplete)
  assert_true(whole.profiles.length() < 30)
  let split = searched(sk, 50, true)
  assert_true(!split.incomplete)
  assert_eq(split.profiles.length(), 30)
  assert_same(split.profiles, searched(sk, MAX_PROFILE_EDGES, false).profiles)
  // One island past the limit: reported.
  let big = @sketch.Sketch::new()
  for k in 0..<30 {
    let x = k.to_double() * 10.0
    rectangle(big, x, 0.0, x + 10.0, 10.0)
  }
  assert_true(searched(big, 50, true).incomplete)
  assert_true(!find_profiles_checked(big).incomplete)
}

///|
/// A circle and an ellipse that touch at two points (the ellipse as wide as the circle and
/// taller). The ellipse takes part as chords, which run within their tolerance of the circle on
/// both sides of each touch and so crossed it twice a few hundredths apart, leaving four slivers
/// of a few 1e-6 that the drawing does not have. The drawing has three regions: the circle and
/// the two crescents between it and the ellipse.
test "tangent_touches_of_a_chorded_curve_leave_no_slivers" {
  let sk = @sketch.Sketch::new()
  let (r, a) = (3.1, 6.2)
  let o = v(1.0, 2.0)
  ignore(sk.add_circle(o, r, id="circle"))
  let c = sk.add_point(o)
  let m = sk.add_point(v(o.x, o.y + a))
  ignore(sk.add_curve(Ellipse(c~, m~, r~), id="ellipse"))
  let areas = find_profiles(sk).map(p => p.region.area())
  areas.sort()
  assert_eq(areas.length(), 3)
  // The circle is exact; the ellipse takes part as its fitted curve, so the two crescents
  // are equal and the three regions together hold to the ellipse's area within that fit.
  assert_true((areas[2] - PI * r * r).abs() < 1.0e-6)
  assert_true((areas[0] - areas[1]).abs() < 1.0e-9)
  let ellipse = PI * r * a
  assert_true((sum(areas) - ellipse).abs() < 1.0e-3 * ellipse)
}

///|
/// Loops along an ellipse hugged by its top's curvature circle keep the ellipse's exact curve.
test "an_ellipse_hugged_by_its_top_curvature_circle_keeps_its_exact_curve" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_point(v(0.0, 19.0))
  let m = sk.add_point(v(0.0, 33.0))
  let e = sk.add_curve(Ellipse(c~, m~, r=7.0))
  ignore(sk.add_circle(v(0.0, 29.5), 3.5))
  ignore(sk.add_circle(v(0.0, 19.0), 7.0))
  ignore(
    sk.add_arc(
      v(13.498971154260287, 29.333333333333037),
      v(3.4997332622520654, 29.45679012345668),
      v(5.5583998870771705, 23.25490196078415),
    ),
  )
  let e = sk.curves[e].id
  let along = find_profiles(sk).filter(p => p.outer_curves.contains(e))
  assert_true(along.length() >= 3)
  for p in along {
    let lines = p.region.outer.segs.filter(s => s is Line(..)).length()
    assert_true(lines <= 2)
    assert_true(widest_gap(p.region.outer) < 1.0e-9)
  }
}

///|
/// A closed contour with a micro-step between MERGE_TOL (1e-6) and the node-merge tolerance
/// (1e-5) used to keep the collapsed step as a zero-length self-loop (`u == v`), which broke
/// the half-edge face walk and dropped the entire profile.
test "micro_step_between_merge_tol_and_node_tol_keeps_enclosing_profile" {
  for step in [2.0e-6, 5.0e-6, 8.0e-6] {
    let sk = @sketch.Sketch::new()
    let ids = [
      v(0.0, 0.0),
      v(30.0, 0.0),
      v(30.0, 30.0),
      v(0.0, 30.0),
      v(0.0, 16.0),
      v(-step, 16.0),
      v(-step, 14.0),
      v(0.0, 14.0),
    ].map(p => sk.add_point(p))
    for i in 0..<ids.length() {
      ignore(sk.add_curve(Line(a=ids[i], b=ids[(i + 1) % ids.length()])))
    }
    let profiles = find_profiles(sk)
    assert_eq(profiles.length(), 1)
    assert_true((profiles[0].area - 900.0).abs() < 1.0e-3)
    assert_true(widest_gap(profiles[0].region.outer) < 1.0e-9)
  }
}
