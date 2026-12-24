// Ported from `crates/sketch/src/tests.rs`: profiles bounded by splines.

///|
/// An open control-point spline over points of its own.
fn control_spline(
  sk : @sketch.Sketch,
  controls : Array[@values.Vec2],
  degree : Int32,
  id? : String,
) -> Int32 raise {
  let pts = controls.map(p => sk.add_point(p))
  sk.add_curve(@sketch.CurveKind::spline(pts, control=true, degree~), id?)
}

///|
/// Free-form curves stay exact in profiles: a degree-5 spline closed by a line, and a fit spline
/// cut in two by a line through it (each side gets an exact sub-curve ending on the line).
test "exact_profiles_for_high_degree_and_cut_free_form_curves" {
  // Degree 5 over six points, closed by a line.
  let sk = @sketch.Sketch::new()
  let s = control_spline(
    sk,
    [
      v(0.0, 0.0),
      v(4.0, 10.0),
      v(10.0, 12.0),
      v(16.0, 12.0),
      v(22.0, 10.0),
      v(26.0, 0.0),
    ],
    5,
  )
  let (first, last) = ends_of(sk, s)
  ignore(sk.add_line_pts(last, first))
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_true(
    ps[0].region.outer.segs.any(s => s is Bezier(p) && p.length() == 6),
  )
  assert_true(widest_gap(ps[0].region.outer) < 1.0e-9)
  // A fit spline arch over a base line, cut by a vertical line at x = 10.
  let sk = @sketch.Sketch::new()
  let pts = [v(0.0, 0.0), v(6.0, 9.0), v(14.0, 9.0), v(20.0, 0.0)].map(p => {
    sk.add_point(p)
  })
  ignore(sk.add_curve(@sketch.CurveKind::spline(pts, control=false, degree=3)))
  ignore(sk.add_line_pts(pts[3], pts[0]))
  ignore(sk.add_line(v(10.0, -5.0), v(10.0, 20.0)))
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 2)
  let whole = sum(areas_of(ps))
  for p in ps {
    let segs = p.region.outer.segs
    assert_true(widest_gap(p.region.outer) < 1.0e-9)
    // No polyline pieces are left.
    assert_true(
      segs.all(s => !(s is Line(..)) || @profile.Seg2Geom::length(s) > 1.0),
    )
    // The crossing lies on the line x = 10.
    assert_true(
      segs.any(s => {
        s is Cubic(p0~, p3~, ..) &&
        ((p0.x - 10.0).abs() < 1.0e-9 || (p3.x - 10.0).abs() < 1.0e-9)
      }),
    )
  }
  // Same total area as the uncut arch.
  ignore(sk.curves.pop())
  let uncut = sum(sorted_areas(sk))
  assert_near(whole, uncut, 1.0e-6 * uncut)
}

///|
/// The region part of the original's test of this name.
test "a_degree_nine_control_spline_stays_exact_and_closes_a_profile_exactly" {
  // A G4 blend curve is one degree-9 Bézier; a sketch keeps it as a control spline whose exact
  // piece is that Bézier, and profile measurement must keep using the curve, not its chords.
  let sk = @sketch.Sketch::new()
  let bump = [
    v(0.0, 0.0),
    v(1.5, 4.0),
    v(3.0, 7.0),
    v(5.0, 9.5),
    v(7.5, 11.0),
    v(12.5, 11.0),
    v(15.0, 9.5),
    v(17.0, 7.0),
    v(18.5, 4.0),
    v(20.0, 0.0),
  ]
  let s = control_spline(sk, bump, 9)
  guard! sk.exact_pieces(s) is [exact]
  guard! exact is Bezier(p)
  assert_eq(p.length(), 10)
  let l = sk.add_line(v(-5.0, 0.0), v(-2.0, 1.0))
  assert_true(sk.exact_pieces(l) is [Line(..)])
  // Close the loop: the region's area is the shoelace integral of the exact pieces, which a fine
  // sampling of the piece reproduces (a chord approximation would miss the bump's sagitta).
  let (first, last) = ends_of(sk, s)
  ignore(sk.add_line_pts(last, first))
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  let n = 20_000
  let at = (i : Int32) => {
    @profile.Seg2Geom::point_at(exact, i.to_double() / n.to_double())
  }
  let mut sampled = 0.0
  for i in 0..<n {
    sampled += 0.5 * cross(at(i), at(i + 1))
  }
  sampled -= 0.5 * cross(v(20.0, 0.0), v(0.0, 0.0))
  assert_near(ps[0].area, sampled.abs(), 1.0e-5)
  // The region is not its chord.
  assert_true((ps[0].area - 100.0).abs() > 1.0e-3)
  // The curve itself, not chords of it, bounds the region.
  assert_true(ps[0].region.outer.segs.any(s => s is Bezier(_)))
  assert_eq(ps[0].region.outer.segs.length(), 2)
}

///|
/// #18208: a circle, two lines from its centre out through it, and a control point spline that
/// starts and ends on the circle where the lines cross it, leaving it almost along it. The
/// spline's first end lies on the circle 3e-5 from where a line crosses it: both meet the circle,
/// at points of their own, and the circle's inside is the two sectors between the lines, not one
/// undivided disc.
test "a_spline_ending_where_two_lines_cross_a_circle_does_not_stop_the_cut" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 2.08, id="c1"))
  ignore(
    control_spline(
      sk,
      [
        v(-1.727760430510585, 1.1581208460545203),
        v(-1.7704551754195035, 1.094427793845791),
        v(-1.8602686108707067, 0.9619954455824853),
        v(-2.0082668311785956, 0.7482309290893508),
        v(-2.219918047810436, 0.42227985400531376),
        v(-2.4408969965995033, -0.09621730104241367),
        v(-2.5360940677424186, -0.7532678214689044),
        v(-2.4340454808767036, -1.5175745701115857),
        v(-2.0845665468250067, -2.3055516872134776),
        v(-1.4616201843226249, -3.0142984576608765),
        v(-0.5691438973918427, -3.545842586159598),
        v(0.5535051037034185, -3.8351698654996227),
        v(1.8252405439979082, -3.876806028057485),
        v(3.1374196092359834, -3.7063066966936202),
        v(4.367267459489966, -3.3826441317751934),
        v(5.391205060448057, -2.970995008891002),
        v(6.098209331164398, -2.525713439011632),
        v(6.403442080233015, -2.0733146725545795),
        v(6.262610660565516, -1.5949276792607097),
        v(5.661213970461664, -1.0413092615229984),
        v(4.604324454961728, -0.3477302113751667),
        v(3.406490096727586, 0.37153166754270006),
        v(2.3171321631198345, 1.02664386274606),
        v(1.5071019575283753, 1.5177797574350105),
        v(1.0811389357099106, 1.7769464262380543),
      ],
      5,
      id="s1",
    ),
  )
  ignore(
    sk.add_line(
      v(0.0, 0.0),
      v(-2.3016510816076967, 1.5428434089881773),
      id="l1",
    ),
  )
  ignore(
    sk.add_line(v(0.0, 0.0), v(1.440261156344587, 2.367194814046595), id="l2"),
  )
  let areas = sorted_areas(sk)
  // The two sectors and the band between the circle and the spline.
  assert_eq(areas.length(), 3)
  // The sectors' areas in mm² as the issue reports them for the circle and the two lines alone
  // (87.5° and the rest of the disc of radius 2.08, given to four decimals). On main the disc
  // stays whole, one profile of 13.5918.
  for want in [3.3029, 10.2889] {
    assert_true(areas.any(a => (a - want).abs() < 1.0e-4))
  }
}

///|
/// A loose spline that ends at a corner of a loop, tangent to the loop's arc there and bending
/// a little less than it, so that it hugs the arc from outside: its sampled chords cut inside
/// the circle and "cross" the arc a few thousandths from the corner, where the spline itself
/// only touches it. That crossing is no cut, and the turn at the corner follows the spline's own
/// tangent and bend, not its chord's: the loop is the arc and the two lines, with no hairline
/// piece of the spline in it (the extrude of such a profile was not a closed solid).
test "a_loose_spline_tangent_to_an_arc_at_a_corner_leaves_the_loop_whole" {
  let sk = @sketch.Sketch::new()
  let (o, corner, top) = (v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0))
  ignore(sk.add_arc(o, corner, top, id="a1"))
  ignore(sk.add_line(top, o, id="l1"))
  ignore(sk.add_line(o, corner, id="l2"))
  // A cubic Bézier along the circle of radius 12.5 about (-2.5, 0), which touches the arc's
  // circle from outside at the corner, from 40 degrees down to the corner.
  let (c, r, sweep) = (v(-2.5, 0.0), 12.5, 40.0 * (PI / 180.0))
  let k = 4.0 / 3.0 * @det.tan(sweep / 4.0) * r
  let from = on_circle(c, r, sweep)
  let tangent = (a : Double) => v(-@det.sin(a), @det.cos(a))
  ignore(
    control_spline(
      sk,
      [
        from,
        from - tangent(sweep).scale(k),
        corner + tangent(0.0).scale(k),
        corner,
      ],
      3,
      id="s1",
    ),
  )
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_eq(@regions.distinct_curves(ps[0].outer_curves), ["a1", "l1", "l2"])
  assert_near(ps[0].area, 25.0 * PI, 1.0e-6)
  for seg in ps[0].region.outer.segs {
    // No hairline piece.
    assert_true(
      dist(@profile.Seg2Geom::start(seg), @profile.Seg2Geom::end(seg)) > 1.0,
    )
  }
}

///|
/// An outline that folds back on itself for a few micrometres (an imported SVG's coast, #22630):
/// two cubics cross a hair from the end they share, leaving a lobe 3.6 µm round and 6e-6 mm wide
/// on average. Neither the outline's region nor any region of its own keeps it: a face bounded
/// by it would have two coincident edges, which the kernel refuses, and extruded alone it is no
/// closed solid.
test "an_outline_folding_back_for_micrometres_has_no_spur_and_no_lobe_region" {
  let sk = @sketch.Sketch::new()
  // The curves s193, s194 and s195 of the reporter's sketch, closed by two lines clear of them.
  let start = sk.add_point(v(-4.40374, -7.86433))
  let mut end = start
  for
    controls in [
      [v(-4.52194, -7.73448), v(-3.75452, -7.79009), v(-3.69260, -7.70315)],
      [v(-3.72686, -7.75118), v(-3.68916, -7.45021), v(-3.67333, -7.49464)],
      [v(-3.78961, -7.16718), v(-4.31691, -7.50127), v(-4.44598, -7.18056)],
    ] {
    let pts = [end, ..controls.map(p => sk.add_point(p))]
    ignore(sk.add_curve(@sketch.CurveKind::spline(pts, control=true, degree=3)))
    end = pts[3]
  }
  let far = sk.add_point(v(-5.5, -7.5))
  ignore(sk.add_line_pts(end, far))
  ignore(sk.add_line_pts(far, start))
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  // The outline passes each of its corners once: no stretch out to the fold and back.
  let starts = ps[0].region.outer.segs.map(s => @profile.Seg2Geom::start(s))
  for i, p in starts {
    for j in (i + 1)..<starts.length() {
      assert_true(dist(p, starts[j]) > 1.0e-6)
    }
  }
  assert_true(ps[0].area > 0.5)
}
