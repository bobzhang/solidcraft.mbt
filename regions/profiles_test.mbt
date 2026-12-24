// Ported from `crates/sketch/src/tests.rs`: the profiles of sketches of lines, circles and
// arcs.

///|
test "profiles_rectangle_with_hole_and_split" {
  let sk = @sketch.Sketch::new()
  ignore(polygon(sk, box_of(0.0, 0.0, 40.0, 30.0)))
  ignore(sk.add_circle(v(20.0, 15.0), 5.0))
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 2)
  guard! ps.filter(p => p.region.holes.length() == 1) is [big]
  assert_near(big.area, 1200.0 - PI * 25.0, 1.0e-6)
  guard! ps.filter(p => p.region.holes.is_empty()) is [disc]
  assert_near(disc.area, PI * 25.0, 1.0e-6)
  assert_eq(big.hole_curves.length(), 1)

  // A line across the rectangle, its top and bottom sides split where it ends, makes two
  // regions.
  let sk = @sketch.Sketch::new()
  let sides = polygon(sk, [
    v(0.0, 0.0),
    v(10.0, 0.0),
    v(40.0, 0.0),
    v(40.0, 30.0),
    v(10.0, 30.0),
    v(0.0, 30.0),
  ])
  ignore(sk.add_line_pts(ends_of(sk, sides[1]).0, ends_of(sk, sides[4]).0))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 2)
  assert_near(areas[0], 300.0, 1.0e-9)
  assert_near(areas[1], 900.0, 1.0e-9)
}

///|
test "profile_with_arcs_and_construction_ignored" {
  // Slot: two lines and two half arcs.
  let sk = @sketch.Sketch::new()
  let p = box_of(0.0, 0.0, 20.0, 10.0)
  let ids = p.map(q => sk.add_point(q))
  ignore(sk.add_line_pts(ids[0], ids[1]))
  ignore(sk.add_arc(v(20.0, 5.0), p[1], p[2], a=ids[1], b=ids[2]))
  ignore(sk.add_line_pts(ids[2], ids[3]))
  ignore(sk.add_arc(v(0.0, 5.0), p[3], p[0], a=ids[3], b=ids[0]))
  let c = sk.add_line(v(-5.0, -5.0), v(30.0, 20.0))
  sk.curves[c].construction = true
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_near(ps[0].area, 200.0 + PI * 25.0, 1.0e-6)
  assert_eq(ps[0].outer_curves.length(), 4)
}

///|
test "profiles_join_unconstrained_nearby_line_arc_endpoints" {
  let sk = @sketch.Sketch::new()
  let bottom_left = sk.add_point(v(0.0, 0.0))
  let bottom_right = sk.add_point(v(20.0, 0.0))
  let start = v(20.00004, 5.0 - (25.0 - 0.00004 * 0.00004).sqrt())
  let arc_start = sk.add_point(start)
  let center = sk.add_point(v(20.0, 5.0))
  let top_right = sk.add_point(v(20.0, 10.0))
  let top_left = sk.add_point(v(0.0, 10.0))
  let left_center = sk.add_point(v(0.0, 5.0))
  ignore(sk.add_line_pts(bottom_left, bottom_right))
  ignore(
    sk.add_arc(
      v(20.0, 5.0),
      start,
      v(20.0, 10.0),
      c=center,
      a=arc_start,
      b=top_right,
    ),
  )
  ignore(sk.add_line_pts(top_right, top_left))
  ignore(
    sk.add_arc(
      v(0.0, 5.0),
      v(0.0, 10.0),
      v(0.0, 0.0),
      c=left_center,
      a=top_left,
      b=bottom_left,
    ),
  )
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_true(closed(ps[0], 1.0e-6))
  assert_near(ps[0].area, 200.0 + PI * 25.0, 1.0e-6)
}

///|
/// An arc about `c` between two points of the sketch.
fn arc_pts(
  sk : @sketch.Sketch,
  c : @values.Vec2,
  a : Int32,
  b : Int32,
) -> Int32 raise {
  sk.add_arc(c, sk.points[a].pos, sk.points[b].pos, a~, b~)
}

///|
/// #14512: the reporter's sketch, a Ø3 circle cut off by three lines that touch it. Splitting the
/// circle at the 135-degree line, which touches it at 225 degrees, left two arcs of 0.00003 and
/// 0.00001 mm next to the corner. With them the sketch had no profile at all.
test "profiles_ignore_near_zero_arcs_left_by_a_split_at_a_touching_line" {
  let sk = @sketch.Sketch::new()
  let centre = v(0.0, 0.0)
  let p = (x, y) => sk.add_point(v(x, y))
  let bottom_left = p(-0.6213203435596425, -1.5)
  let bottom_right = p(0.6213203435596425, -1.5)
  let right = p(1.0606601717798214, -1.0606601717798212)
  let corner = p(-1.0606821956789731, -1.060638147870911)
  let sliver = p(-1.0606633888849604, -1.0606569546649243)
  let sliver_end = p(-1.060656954688482, -1.0606633888614028)
  ignore(sk.add_line_pts(bottom_left, bottom_right))
  ignore(sk.add_line_pts(bottom_right, right))
  ignore(sk.add_line_pts(bottom_left, corner))
  ignore(arc_pts(sk, centre, right, corner))
  ignore(arc_pts(sk, centre, corner, sliver))
  ignore(arc_pts(sk, centre, sliver, sliver_end))

  // The 270-degree sector and the polygon from the centre through the four line ends.
  let r = 1.5
  let polygon = 1.8639610306789276
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_near(ps[0].area, 0.75 * PI * r * r + polygon, 1.0e-6)
}

///|
/// The end plate of #14256: an outline whose 25 mm arc meets a horizontal and a vertical line
/// tangentially, each joint held by two "point on curve" constraints instead of one shared point.
/// The solver leaves the arc's ends on the lines only to its 1e-9 mm residual, which along the
/// tangent puts them 5e-5 mm and 2.25e-4 mm from the lines' ends. The horizontal line is raised
/// by `lift`.
fn tangent_joint_end_plate(lift : Double) -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  let knee = (50.0 * 50.0 - 11.125 * 11.125).sqrt()
  let point = (x, y) => sk.add_point(v(x, y))
  let top_left = point(-14.0, 90.0)
  let top_right = point(14.0, 90.0)
  let shoulder = point(14.0, 48.0)
  let knee = point(knee, 11.125)
  let right_top = point(90.0, 11.125)
  let right_bottom = point(90.0, -11.125)
  let step_bottom = point(25.0, -11.125)
  let step_top = point(25.0, 0.0)
  let arc_start = point(24.999999999949498, 5.025035674136865e-5)
  let arc_end = point(0.0002252128472149822, 24.999999999324313)
  let ledge_right = point(0.0, 25.0 + lift)
  let ledge_left = point(-14.0, 25.0 + lift)
  ignore(sk.add_line_pts(top_left, top_right))
  ignore(sk.add_line_pts(top_right, shoulder))
  ignore(arc_pts(sk, v(0.0, 0.0), knee, shoulder))
  ignore(sk.add_line_pts(right_top, knee))
  ignore(sk.add_line_pts(right_bottom, right_top))
  ignore(sk.add_line_pts(step_bottom, right_bottom))
  ignore(sk.add_line_pts(step_top, step_bottom))
  ignore(arc_pts(sk, v(0.0, 0.0), arc_start, arc_end))
  ignore(sk.add_line_pts(ledge_left, ledge_right))
  ignore(sk.add_line_pts(top_left, ledge_left))
  sk
}

///|
test "profiles_join_line_and_arc_ends_that_lie_on_each_other_at_a_tangent_joint" {
  let ps = @regions.find_profiles(tangent_joint_end_plate(0.0))
  assert_eq(ps.length(), 1)
  assert_true(closed(ps[0], 1.0e-9))
  assert_eq(ps[0].outer_curves.length(), 10)
  // The polygon through the corners, plus the segment the 50 mm arc adds, less the quarter
  // disc's segment the 25 mm arc takes away.
  let knee = (50.0 * 50.0 - 11.125 * 11.125).sqrt()
  let corners = [
    v(25.0, -11.125),
    v(90.0, -11.125),
    v(90.0, 11.125),
    v(knee, 11.125),
    v(14.0, 48.0),
    v(14.0, 90.0),
    v(-14.0, 90.0),
    v(-14.0, 25.0),
    v(0.0, 25.0),
    v(25.0, 0.0),
  ]
  let n = corners.length()
  let polygon = sum(
    Array::makei(n, i => cross(corners[i], corners[(i + 1) % n])),
  )
  let segment = (r : Double, sweep : Double) => {
    r * r / 2.0 * (sweep - @det.sin(sweep))
  }
  let area = polygon / 2.0 +
    segment(50.0, @det.atan2(48.0, 14.0) - @det.atan2(11.125, knee)) -
    segment(25.0, HALF_PI)
  assert_near(ps[0].area, area, 1.0e-6)

  // Raised 1e-5 mm, the line's end is off the arc's circle and the arc's end off the line:
  // the 2.5e-4 mm gap is a real one and the outline stays open.
  assert_true(
    @regions.find_profiles(tangent_joint_end_plate(1.0e-5)).is_empty(),
  )
}

///|
test "profiles_split_at_crossings_and_touch_points" {
  // A line across a circle: two half discs.
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 10.0))
  ignore(sk.add_line(v(-15.0, 0.0), v(15.0, 0.0)))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 2)
  for a in areas {
    assert_near(a, PI * 50.0, 1.0e-6)
  }
  // Belt: two circles joined by two tangent lines whose ends sit on the circles.
  let b = @sketch.Sketch::new()
  let c1 = b.add_circle(v(0.0, 0.0), 20.0, c=0)
  let c2 = b.add_circle(v(50.0, 0.0), 10.0)
  let l1 = b.add_line(v(3.0, 19.0), v(47.0, 13.0))
  let l2 = b.add_line(v(1.0, -22.0), v(44.0, -8.0))
  for l in [l1, l2] {
    let (start, end) = ends_of(b, l)
    ignore(b.add_constraint(PointOnCurve(p=start, c=c1)))
    ignore(b.add_constraint(PointOnCurve(p=end, c=c2)))
  }
  for l in [l1, l2] {
    for c in [c1, c2] {
      ignore(b.add_constraint(Tangent(a=l, b=c)))
    }
  }
  ignore(b.add_constraint(Radius(c=c1, value=20.0)))
  ignore(b.add_constraint(Radius(c=c2, value=10.0)))
  assert_true(b.solve().ok())
  // Two discs and the band between them.
  let areas = sorted_areas(b)
  assert_eq(areas.length(), 3)
  assert_true(sum(areas) > PI * 500.0)
}

///|
/// Two lines cutting the same circle close three regions even when their crossings are close.
test "close_parallel_chords_split_a_circle_into_three_profiles" {
  let radius = 10.0
  let half_width = 0.0001
  let half_chord = (radius * radius - half_width * half_width).sqrt()
  let strip = 2.0 *
    (radius * radius * @det.asin(half_width / radius) + half_width * half_chord)
  let cap = (PI * radius * radius - strip) / 2.0
  for angle in [0.0, PI / 4.0, PI / 2.0] {
    let along = v(@det.cos(angle), @det.sin(angle))
    let across = v(-along.y, along.x)
    for ends in [(13.0, 13.0), (half_chord, 13.0), (half_chord, half_chord)] {
      for
        sides in [
          [-half_width, half_width],
          [-half_width, half_width, -half_width],
        ] {
        let sk = @sketch.Sketch::new()
        ignore(sk.add_circle(v(0.0, 0.0), radius))
        for side in sides {
          let midpoint = across.scale(side)
          ignore(
            sk.add_line(
              midpoint - along.scale(ends.0),
              midpoint + along.scale(ends.1),
            ),
          )
        }
        let areas = sorted_areas(sk)
        assert_eq(areas.length(), 3)
        for i, want in [strip, cap, cap] {
          assert_near(areas[i], want, 1.0e-8)
        }
      }
    }
  }
}

///|
/// Two chords that cross just outside the circle still bound three closed regions inside it.
test "chords_crossing_just_outside_a_circle_keep_its_three_regions" {
  let sk = @sketch.Sketch::new()
  let radius = 10.0
  let gap = 0.0001 // Ten times the profile graph's node merge tolerance.
  let x = radius + gap
  ignore(sk.add_circle(v(0.0, 0.0), radius))
  // Draw the two lines in opposite directions so the crossing outside the circle comes
  // before the crossing on the circle on one line and after it on the other.
  ignore(sk.add_line(v(x - 20.0, -20.0), v(x + 2.0, 2.0)))
  ignore(sk.add_line(v(x + 2.0, -2.0), v(x - 20.0, 20.0)))
  let ps = @regions.find_profiles(sk)
  let areas = areas_of(ps.filter(p => p.centroid.x < radius))
  assert_eq(areas.length(), 3)
  // The two lines and the short circular arc also enclose a small region outside the disc.
  // Its area is bounded by the triangle with height less than sqrt(2) times the gap.
  guard! ps.filter(p => !(p.centroid.x < radius)) is [outside]
  assert_true(outside.area > 0.0 && outside.area < 2.0 * gap * gap)
  let disc = PI * radius * radius
  let d = x / 2.0.sqrt()
  let cap = radius * radius * @det.acos(d / radius) -
    d * (radius * radius - d * d).sqrt()
  assert_near(sum(areas), disc, 1.0e-8)
  areas.sort()
  for i, want in [cap, cap, disc - 2.0 * cap] {
    assert_near(areas[i], want, 1.0e-8)
  }
  for p in ps {
    assert_true(widest_gap(p.region.outer) < 1.0e-8)
  }
}

///|
/// Curves made tangent by the solver touch within rounding noise, either side of exact (#588):
/// the touch still splits them. Lines running past their tangent points close the band between
/// two circles, and a square's side tangent to a circle closes the square off from the disc.
test "solver_tangencies_split_profiles" {
  // Two fixed circles and two free lines, longer than the band, made tangent to both.
  for one in [(15.0, 8.0, 40.0), (20.0, 10.0, 50.0), (7.3, 7.3, 21.1)] {
    let (r1, r2, d) = one
    let b = @sketch.Sketch::new()
    let c1 = b.add_circle(v(0.0, 0.0), r1)
    let c2 = b.add_circle(v(d, 0.0), r2)
    let l1 = b.add_line(v(-r1, r1 + 2.0), v(d + r2 + 5.0, r2 - 1.0))
    let l2 = b.add_line(v(-r1, -r1 - 2.0), v(d + r2 + 5.0, 1.0 - r2))
    for c in [c1, c2] {
      guard! b.curves[c].kind is Circle(c=p, ..)
      ignore(b.add_constraint(Fix(p~)))
    }
    ignore(b.add_constraint(Radius(c=c1, value=r1)))
    ignore(b.add_constraint(Radius(c=c2, value=r2)))
    for l in [l1, l2] {
      for c in [c1, c2] {
        ignore(b.add_constraint(Tangent(a=l, b=c)))
      }
    }
    assert_true(b.solve().ok())
    let areas = sorted_areas(b)
    // The band: the trapezoid between the tangent points less the circular segments the
    // circles take from it (as exact sums: the hull less the two discs).
    let alpha = @det.asin((r1 - r2) / d)
    let tangent_len = (d * d - (r1 - r2) * (r1 - r2)).sqrt()
    let hull = r1 * r1 * (PI / 2.0 + alpha) +
      r2 * r2 * (PI / 2.0 - alpha) +
      (r1 + r2) * tangent_len
    assert_eq(areas.length(), 3)
    assert_near(sum(areas), hull, 1.0e-6 * hull)
  }
  // A square tangent to a circle inside it and outside it, the circle placed by the solver.
  for one in [(true, v(5.0, 6.3)), (false, v(5.0, 16.7))] {
    let (inside, centre) = one
    let s = @sketch.Sketch::new()
    let sides = box_of(0.0, 0.0, 10.0, 10.0)
    let lines = Array::makei(4, k => s.add_line(sides[k], sides[(k + 1) % 4]))
    for k in 0..<4 {
      let p = ends_of(s, lines[k]).1
      let q = ends_of(s, lines[(k + 1) % 4]).0
      ignore(s.add_constraint(Coincident(p~, q~)))
      ignore(s.add_constraint(Fix(p~)))
    }
    let c = s.add_circle(centre, 3.7)
    ignore(s.add_constraint(Radius(c~, value=3.7)))
    ignore(s.add_constraint(Tangent(a=lines[2], b=c)))
    assert_true(s.solve().ok())
    let disc = PI * 3.7 * 3.7
    let want = if inside { [disc, 100.0 - disc] } else { [disc, 100.0] }
    want.sort()
    let areas = sorted_areas(s)
    assert_eq(areas.length(), 2)
    for i, w in want {
      assert_near(areas[i], w, 1.0e-6)
    }
  }
}

///|
test "open_line_preserves_whole_boundary_only_when_it_does_not_divide_the_region" {
  for one in [(v(5.0, 5.0), 1), (v(15.0, 5.0), 2)] {
    let (end, profile_count) = one
    let sk = @sketch.Sketch::new()
    let sides = polygon(sk, box_of(0.0, 0.0, 10.0, 10.0))
    ignore(sk.add_line(v(-5.0, 5.0), end))
    let ps = @regions.find_profiles(sk)
    assert_eq(ps.length(), profile_count)
    if profile_count == 1 {
      assert_eq(ps[0].whole_curve_boundaries(), Some((id_set(sk, sides), [])))
    } else {
      assert_true(ps.all(p => p.whole_curve_boundaries() is None))
    }
  }
}

///|
/// #755: a line drawn through a junction of a loop, but 2e-5 off it, still splits the loop. The
/// junction lies on the loop's two curves only, so it cuts neither of them where the line
/// crosses, and that crossing, next to the junction, was taken for one already cut there: the
/// line crossed the loop without meeting it, and the sketch had no profiles at all.
test "profiles_line_passing_next_to_a_junction_splits_the_loop" {
  let o = v(0.0, 0.0)
  // A slot: half circles of radius 1 round (0, 0) and (-5, 0), joined by the lines y = 1 and
  // y = -1, which meet the arcs tangentially at (0, 1) and (0, -1).
  let sk = @sketch.Sketch::new()
  let right = sk.add_arc(o, v(0.0, -1.0), v(0.0, 1.0))
  let left = sk.add_arc(v(-5.0, 0.0), v(-5.0, 1.0), v(-5.0, -1.0))
  let (r0, r1) = ends_of(sk, right)
  let (l0, l1) = ends_of(sk, left)
  ignore(sk.add_line_pts(r1, l0))
  ignore(sk.add_line_pts(l1, r0))
  // Lines from (0, 0) through the junctions to an arc of radius 2. The upper one is turned by
  // 2e-5 rad, so it passes 2e-5 from (0, 1) and crosses the line y = 1 next to it.
  let top = on_circle(o, 2.0, HALF_PI + 2.0e-5)
  let bottom = v(0.0, -2.0)
  ignore(sk.add_line(o, top))
  ignore(sk.add_line(o, bottom))
  ignore(sk.add_arc(o, bottom, top))
  let areas = sorted_areas(sk)
  // The right half disc, the band round it out to radius 2, and the rest of the slot.
  assert_eq(areas.length(), 3)
  for i, want in [HALF_PI, HALF_PI * (4.0 - 1.0), 10.0 + HALF_PI] {
    assert_near(areas[i], want, 1.0e-3)
  }
}

///|
/// A line ending 2e-5 from a corner, next to a crossing there: the corner, where the side of the
/// square meets the long line, stays a cut of the long line, and the square stays a profile.
test "profiles_crossing_next_to_a_corner_keeps_the_corner" {
  let sk = @sketch.Sketch::new()
  let p = box_of(1.0, 0.0, 2.0, 1.0).map(q => sk.add_point(q))
  // The square's base is part of a longer line, which its sides end on.
  ignore(sk.add_line(v(0.0, 0.0), v(3.0, 0.0)))
  ignore(sk.add_line_pts(p[1], p[2]))
  ignore(sk.add_line_pts(p[2], p[3]))
  ignore(sk.add_line_pts(p[3], p[0]))
  // A line hanging across the long one, 2e-5 from the square's corner (1, 0).
  ignore(sk.add_line(v(1.0 - 2.0e-5, -0.5), v(1.0 - 2.0e-5, 0.5)))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 1)
  assert_near(areas[0], 1.0, 1.0e-9)
}

///|
/// A line across a rectangle, and a stray line ending on it 1e-3 from where it crosses the
/// rectangle's side: both the crossing and that end cut the long line, and the rectangle is
/// split into its two halves.
test "profiles_crossing_next_to_a_stray_end_still_splits" {
  let sk = @sketch.Sketch::new()
  ignore(polygon(sk, box_of(0.0, -1.0, 1.0, 1.0)))
  ignore(sk.add_line(v(-1.0, 0.0), v(2.0, 0.0)))
  ignore(sk.add_line(v(0.00099998, 0.0000099), v(0.3, 0.6)))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 2)
  for a in areas {
    assert_near(a, 1.0, 1.0e-9)
  }
}

///|
/// A line whose own end overshoots a crossing line by 2e-5, with a rectangle standing on it 1e-3
/// further on: the crossing next to that end gives way to the rectangle's corner, which still
/// cuts the line, and the rectangle stays a profile.
test "profiles_crossing_next_to_an_overshooting_end_keeps_the_corner_beside_it" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(-2.0e-5, 0.0), v(3.0, 0.0)))
  ignore(sk.add_line(v(0.0, -0.5), v(0.0, 0.5)))
  let x = 0.00099999
  let p = [v(x, 0.0000099), v(x, 1.0), v(2.0, 1.0), v(2.0, 0.0)].map(q => {
    sk.add_point(q)
  })
  for i in 1..<4 {
    ignore(sk.add_line_pts(p[i - 1], p[i]))
  }
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 1)
  assert_near(areas[0], 2.0 - x, 1.0e-4)
}

///|
/// #10521: a circle drawn twice inside a ring is one hole of the ring, not two. The ring between
/// the outer circles keeps the area of the disc less that hole once.
test "a_circle_drawn_twice_is_one_hole" {
  for twin_radius in [1.6, 1.6 + 8.9e-11, 1.6 - 8.9e-11] {
    let b = @sketch.Sketch::new()
    let o = v(0.0, 0.0)
    let inner = b.add_circle(o, 1.6)
    let twin = b.add_circle(o, twin_radius)
    let middle = b.add_circle(o, 3.25)
    let outer = b.add_circle(o, 4.0)
    let ps = @regions.find_profiles(b)
    let disc = (r : Double) => PI * r * r
    let of_ = (c : Int32) => {
      guard! ps.filter(p => p.outer_curves == [b.curves[c].id]) is [p, ..]
      p
    }
    assert_near(of_(inner).area, disc(1.6), 1.0e-6)
    assert_near(of_(twin).area, disc(1.6), 1.0e-6)
    // The ring around the twins has one hole: 33.18 - 8.04.
    let ring = of_(middle)
    assert_eq(ring.hole_curves.length(), 1)
    assert_near(ring.area, disc(3.25) - disc(1.6), 1.0e-6)
    assert_near(of_(outer).area, disc(4.0) - disc(3.25), 1.0e-6)
  }
}

///|
/// A short piece with no other piece beside it is a gap, not a point (#14520 review): a square
/// whose top-left ends miss by 0.00003 splits its left side where the top line ends, and the
/// 0.00003 piece left above that stays open, as the import's tighter join tolerance asked.
test "profiles_keep_a_lone_short_piece_open" {
  let sk = @sketch.Sketch::new()
  let p = (x, y) => sk.add_point(v(x, y))
  let bottom_left = p(0.0, 0.0)
  let bottom_right = p(10.0, 0.0)
  let right_bottom = p(10.00005, 0.0)
  let top_right = p(10.0, 10.0)
  let top_left = p(0.0, 10.0)
  let left_top = p(0.0, 10.00003)
  let left_bottom = p(0.0, 0.00004)
  ignore(sk.add_line_pts(bottom_left, bottom_right))
  ignore(sk.add_line_pts(right_bottom, top_right))
  ignore(sk.add_line_pts(top_right, top_left))
  ignore(sk.add_line_pts(left_top, left_bottom))
  assert_true(@regions.find_profiles(sk).is_empty())
}

///|
/// Not from the original's `tests.rs`: which profile a list of curves picks.
test "a_profile_is_picked_by_the_curves_around_it" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 10.0, id="c"))
  ignore(sk.add_line(v(-15.0, 0.0), v(15.0, 0.0), id="l"))
  ignore(sk.add_line(v(-15.0, 5.0), v(15.0, 5.0), id="m"))
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 3)
  let pick = (ids : Array[String]) => {
    Ok(@regions.profile_by_curves(ps, ids)) catch {
      e => Err(e)
    }
  }
  // The band between the lines has two pieces of the circle, the caps one each.
  guard! pick(["m", "l", "c"]) is Ok(band)
  assert_true(ps[band].contains(v(0.0, 2.5)))
  guard! pick(["m", "c"]) is Ok(cap)
  assert_true(ps[cap].contains(v(0.0, 7.0)))
  assert_eq(pick(["l", "m"]), Err(Missing))
  assert_eq(pick([]), Err(Missing))
  // Both halves of a circle cut by a line.
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 10.0, id="c"))
  ignore(sk.add_line(v(-15.0, 0.0), v(15.0, 0.0), id="l"))
  let ps = @regions.find_profiles(sk)
  let picked = Ok(@regions.profile_by_curves(ps, ["c", "l"])) catch {
    e => Err(e)
  }
  assert_eq(picked, Err(@regions.CurvePick::Ambiguous(2)))
  // A side drawn on an earlier line is named after that line, and still picks the profile.
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(-10.0, 0.0), v(40.0, 0.0), id="edge"))
  let sides = polygon(sk, box_of(5.0, 0.0, 25.0, 15.0))
  let ps = @regions.find_profiles(sk)
  assert_true(ps[0].outer_curves.contains("edge"))
  assert_eq(@regions.profile_by_curves(ps, id_set(sk, sides)), 0)
}
