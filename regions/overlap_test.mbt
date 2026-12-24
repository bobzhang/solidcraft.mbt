// Ported from `crates/sketch/src/tests.rs`: curves lying on one another, or nearly.
//
// The original's projected lines and circles are curves linked to other geometry; links are not
// ported, and here they are plain curves, which the profile search treats alike.

///|
/// A sketch of what `draw` draws with the line from `a` to `b` before or after it, and the
/// index of that line.
fn with_reference(
  first : Bool,
  a : @values.Vec2,
  b : @values.Vec2,
  draw : (@sketch.Sketch) -> Unit raise,
) -> (@sketch.Sketch, Int32) raise {
  let sk = @sketch.Sketch::new()
  if first {
    let reference = sk.add_line(a, b)
    draw(sk)
    (sk, reference)
  } else {
    draw(sk)
    (sk, sk.add_line(a, b))
  }
}

///|
/// #635: a side constrained onto a longer projected line lies on it only up to the solver's
/// round-off. Where they overlap they are one edge of the drawing, so the rectangle is still a
/// closed profile, and the curve that came first names that edge, as when the side lies on the
/// line exactly.
test "a_side_on_a_projected_line_still_closes_its_rectangle" {
  // Round-off left on the side's two ends (the first pair as solved in #635), and none.
  for
    y in [
      (1.6e-12, 2.2e-12),
      (2.2e-12, 1.6e-12),
      (-1.0e-12, 1.0e-12),
      (1.0e-12, -1.0e-12),
      (-3.0e-11, -1.0e-11),
      (-3.0e-10, 3.0e-10),
      (2.0e-10, 4.0e-10),
      (0.0, 0.0),
    ] {
    for reference_first in [true, false] {
      for ends in [(v(40.0, 0.0), v(-10.0, 0.0)), (v(-10.0, 0.0), v(40.0, 0.0))] {
        let mut sides = []
        let (sk, reference) = with_reference(reference_first, ends.0, ends.1, sk => {
          sides = polygon(sk, [
            v(5.0, y.0),
            v(25.0, y.1),
            v(25.0, 15.0),
            v(5.0, 15.0),
          ])
        })
        let ps = @regions.find_profiles(sk)
        assert_eq(ps.length(), 1)
        assert_near(ps[0].area, 300.0, 1.0e-6)
        let base = if reference_first { reference } else { sides[0] }
        let want = id_set(sk, [base, sides[1], sides[2], sides[3]])
        assert_eq(sorted_ids(ps[0].outer_curves), want)
        // Whole curves make a lasting identity; a piece of the reference cut at the corners
        // does not.
        let whole = if reference_first { None } else { Some((want, [])) }
        assert_eq(ps[0].whole_curve_boundaries(), whole)
      }
    }
  }
}

///|
/// A third curve meeting a side and the projected line under it would meet each a little apart:
/// a circle touching the line from inside the rectangle (it misses or crosses the side by the
/// round-off), and a line crossing both at a shallow angle (the crossings 3e-5 mm apart). It
/// meets both where it meets the first of them, so they still make one edge, whichever way the
/// side runs.
test "a_curve_meeting_a_side_on_a_projected_line_meets_both_at_once" {
  for y0 in [3.0e-10, -3.0e-10, 0.0] {
    for reference_first in [true, false] {
      for reversed in [false, true] {
        let corners = (x1 : Double) => {
          let (a, b) = if reversed { (x1, 5.0) } else { (5.0, x1) }
          [v(a, y0), v(b, y0), v(b, 15.0), v(a, 15.0)]
        }
        let (sk, _) = with_reference(
          reference_first,
          v(-10.0, 0.0),
          v(40.0, 0.0),
          sk => {
            ignore(polygon(sk, corners(25.0)))
            ignore(sk.add_circle(v(15.0, 5.0), 5.0))
          },
        )
        let areas = sorted_areas(sk)
        assert_eq(areas.length(), 2)
        assert_near(areas[0], 25.0 * PI, 1.0e-6)
        assert_near(areas[1], 300.0 - 25.0 * PI, 1.0e-6)
        let (sk, _) = with_reference(
          reference_first,
          v(-10.0, 0.0),
          v(440.0, 0.0),
          sk => {
            ignore(polygon(sk, corners(405.0)))
            // Through (200, 0), rising 1e-5 per mm: a sliver of 205 x 0.00205 / 2 under it.
            ignore(sk.add_line(v(0.0, -0.002), v(430.0, 0.0023)))
          },
        )
        let areas = sorted_areas(sk)
        assert_eq(areas.length(), 2)
        assert_near(areas[0], 0.210125, 1.0e-6)
        assert_near(areas[1], 6000.0 - 0.210125, 1.0e-6)
      }
    }
  }
}

///|
/// The same for drawn curves on drawn curves: two rectangles drawn side by side, the second's
/// side solved onto the first's; and a quarter disc whose arc is solved onto a projected circle.
test "curves_solved_onto_each_other_keep_the_regions_on_both_sides" {
  for
    x in [
      (1.0e-12, -1.0e-12),
      (-2.0e-12, -1.0e-12),
      (2.2e-12, 1.6e-12),
      (0.0, 0.0),
    ] {
    let sk = @sketch.Sketch::new()
    let a = polygon(sk, box_of(0.0, 0.0, 20.0, 15.0))
    let b = polygon(sk, [
      v(20.0 + x.0, 0.0),
      v(40.0, 0.0),
      v(40.0, 15.0),
      v(20.0 + x.1, 15.0),
    ])
    let ps = @regions.find_profiles(sk)
    assert_eq(ps.length(), 2)
    assert_true(ps.all(p => (p.area - 300.0).abs() < 1.0e-6))
    // The shared side is the first rectangle's (it was there first).
    assert_eq(sorted_ids(ps[0].outer_curves), id_set(sk, a))
    assert_eq(
      sorted_ids(ps[1].outer_curves),
      id_set(sk, [b[0], b[1], b[2], a[1]]),
    )
  }
  for d in [(1.0e-12, 2.0e-12), (-1.0e-12, -1.0e-12), (0.0, 0.0)] {
    for circle_first in [true, false] {
      let (dx, dr) = d
      let sk = @sketch.Sketch::new()
      let mut circle = 0
      if circle_first {
        circle = sk.add_circle(v(0.0, 0.0), 10.0)
      }
      let centre = v(dx, -dx)
      let c = sk.add_point(centre)
      let a = sk.add_point(v(10.0 + dr, 0.0))
      let b = sk.add_point(v(0.0, 10.0 + dr))
      let arc = sk.add_arc(
        centre,
        v(10.0 + dr, 0.0),
        v(0.0, 10.0 + dr),
        c~,
        a~,
        b~,
      )
      let l0 = sk.add_line_pts(c, a)
      let l1 = sk.add_line_pts(b, c)
      if !circle_first {
        circle = sk.add_circle(v(0.0, 0.0), 10.0)
      }
      let ps = @regions.find_profiles(sk)
      assert_eq(ps.length(), 2)
      guard! ps.filter(p => p.area < 100.0) is [quarter]
      assert_near(quarter.area, 25.0 * PI, 1.0e-6)
      // One piece each: round-off alone does not cut the arc where it crosses the circle.
      let rim = if circle_first { circle } else { arc }
      assert_eq(sorted_ids(quarter.outer_curves), id_set(sk, [rim, l0, l1]))
      guard! ps.filter(p => p.area > 100.0) is [rest]
      assert_near(rest.area, 75.0 * PI, 1.0e-6)
    }
  }
}

///|
/// The area two discs of radius `r` a distance `d` apart share.
fn lens(r : Double, d : Double) -> Double {
  2.0 * r * r * @det.acos(d / (2.0 * r)) -
  d / 2.0 * (4.0 * r * r - d * d).sqrt()
}

///|
/// What does not run along one path stays apart: a chord and an arc bulging past it by about
/// the merge tolerance still bound their thin region, and two whole circles further apart than
/// it are still cut where they cross, into a lens and two crescents. Closer than it, their
/// halves are one path: one disc.
test "near_overlaps_that_are_not_one_path_keep_their_regions" {
  let s = 1.5e-5
  let r = (25.0 + s * s) / (2.0 * s)
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(-5.0, 0.0))
  let b = sk.add_point(v(5.0, 0.0))
  let chord = sk.add_line_pts(a, b)
  let arc = arc_pts(sk, v(0.0, s - r), b, a)
  let ps = @regions.find_profiles(sk)
  assert_eq(ps.length(), 1)
  // Two thirds of chord times height, to well within the rounding of the area.
  assert_near(ps[0].area, 2.0 / 3.0 * 10.0 * s, 1.0e-8)
  assert_eq(sorted_ids(ps[0].outer_curves), id_set(sk, [chord, arc]))

  // The same with a free-form curve: a flat cubic (height s) over its chord. It takes part as
  // sampled pieces, one of them on the chord, but its exact curve bounds the region.
  let s = 8.0e-6
  let sk = @sketch.Sketch::new()
  let pts = [
    v(-5.0, 0.0),
    v(-5.0 / 3.0, 4.0 * s / 3.0),
    v(5.0 / 3.0, 4.0 * s / 3.0),
    v(5.0, 0.0),
  ].map(p => sk.add_point(p))
  ignore(sk.add_curve(@sketch.CurveKind::spline(pts, control=true, degree=3)))
  ignore(sk.add_line_pts(pts[3], pts[0]))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 1)
  assert_near(areas[0], 20.0 * s / 3.0, 1.0e-9)

  // An arc a little off a circle, more than the merge tolerance apart at its ends (so they
  // don't cut the circle): the two still cut each other where they cross, and no profile is
  // the uncut circle.
  let sk = @sketch.Sketch::new()
  let circle = sk.add_circle(v(0.0, 0.0), 10.0)
  let c = v(8.0e-6, 0.0)
  let r = 10.0 + 6.0e-6
  let p0 = on_circle(c, r, PI / 4.0)
  let p1 = on_circle(c, r, -PI / 4.0)
  let a0 = sk.add_point(p0)
  let a1 = sk.add_point(p1)
  let tip = sk.add_point(v(30.0, 0.0))
  ignore(arc_pts(sk, c, a0, a1))
  ignore(sk.add_line_pts(a1, tip))
  ignore(sk.add_line_pts(tip, a0))
  let ps = @regions.find_profiles(sk)
  let circle_id = sk.curves[circle].id
  for p in ps {
    assert_true(p.outer_curves != [circle_id])
    assert_true(p.whole_curve_boundaries() is None)
  }
  // Profiles don't overlap: together they cover the disc and the arc's region once, that is the
  // disc and the triangle to the tip less the disc's segment inside it (to within the slivers
  // between arc and circle).
  let beyond = 0.5 * cross(p0 - v(30.0, 0.0), p1 - v(30.0, 0.0)).abs() -
    50.0 * (PI / 2.0 - 1.0)
  assert_near(sum(areas_of(ps)), PI * 100.0 + beyond, 1.0e-2)
  let r = 10.0
  for one in [(1.0e-3, 3), (1.0e-4, 3), (8.0e-6, 1)] {
    let (d, regions) = one
    let sk = @sketch.Sketch::new()
    let first = sk.add_circle(v(0.0, 0.0), r)
    ignore(sk.add_circle(v(d, 0.0), r))
    let ps = @regions.find_profiles(sk)
    assert_eq(ps.length(), regions)
    let union = if regions == 1 {
      PI * r * r
    } else {
      2.0 * PI * r * r - lens(r, d)
    }
    assert_near(sum(areas_of(ps)), union, 1.0e-6)
    // Cut where they cross: no whole-circle identity.
    assert_true(ps.all(p => p.whole_curve_boundaries() is None))
    if regions == 1 {
      // The first circle's halves.
      let id = sk.curves[first].id
      assert_eq(ps[0].outer_curves, [id, id])
    }
  }
}

///|
/// Curves count as lying on one another only within the merge tolerance of the one carrying
/// them, not along a chain: an arc between two whole circles 1.6e-5 apart (each within 8e-6 of
/// it) does not stop the circles cutting each other where they cross.
test "curves_lying_on_one_another_do_not_chain_past_the_tolerance" {
  let (d, r) = (16.0e-6, 10.0)
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), r))
  ignore(sk.add_circle(v(d, 0.0), r))
  let c = v(d / 2.0, 0.0)
  ignore(
    sk.add_arc(c, on_circle(c, r, PI / 4.0), on_circle(c, r, 3.0 * PI / 4.0)),
  )
  // The discs' union once, not each disc whole.
  assert_near(sum(sorted_areas(sk)), 2.0 * PI * r * r - lens(r, d), 1.0e-6)

  // Two dividers of a square, each carried by a short line 8e-6 off it that does not reach
  // their crossing: they still cross at one node, and the square has four quarters.
  let sk = @sketch.Sketch::new()
  ignore(sk.add_line(v(-20.0, 0.0), v(-10.0, 0.0)))
  ignore(sk.add_line(v(0.0, -20.0), v(0.0, -10.0)))
  ignore(polygon(sk, box_of(-15.0, -15.0, 15.0, 15.0)))
  ignore(sk.add_line(v(-15.0, 8.0e-6), v(15.0, 8.0e-6)))
  ignore(sk.add_line(v(8.0e-6, -15.0), v(8.0e-6, 15.0)))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 4)
  assert_near(sum(areas), 900.0, 1.0e-6)
}

///|
/// Sketch 6 of #28810. `side_x` moves the right side onto the projected conics.
fn issue_28810_sketch(side_x : Double?) -> @sketch.Sketch raise {
  let xy = [
    v(94.2618179585591, 99.75620047360972),
    v(65.71120439569525, 135.2276132519692),
    v(69.18120075741885, 130.9164739128762),
    v(127.3923052212402, 177.7700559515196),
    v(73.07623493730576, 134.0515510630456),
    v(84.3625126781021, 120.0294280156036),
    v(57.09727341915589, 98.08388796412504),
    v(45.81099567824082, 112.1060110116835),
    v(78.09235837765966, 127.8194963752936),
    v(50.8271191187056, 105.8739563238076),
    v(65.71120439569526, 66.39144013348675),
    v(94.26181795855891, 66.39144013348675),
    v(96.00000000020866, 42.63932022526002),
    v(96.00000000004019, 66.66858199919234),
    v(96.00000000002659, 45.04821619181202),
    v(96.00000000023685, 87.4845057515612),
    v(96.00000000005379, 88.28894780657266),
    v(96.00000000041992, 65.00000000000003),
    v(96.00000000041992, 86.68006369654974),
    v(96.00000000041992, 65.00000000000001),
    v(96.00000000025092, 42.63932022520549),
    v(96.00000000041992, 44.87538820251668),
  ]
  if side_x is Some(x) {
    xy[0] = v(x, xy[0].y)
    xy[11] = v(x, xy[11].y)
  }
  let sk = @sketch.Sketch::new()
  // Counted from 1.
  let id = [0]
  for p in xy {
    id.push(sk.add_point(p))
  }
  for
    ends in [
      (1, 2),
      (3, 4),
      (5, 6),
      (6, 7),
      (7, 8),
      (8, 5),
      (9, 10),
      (11, 12),
      (1, 12),
      (11, 2),
    ] {
    let c = sk.add_line_pts(id[ends.0], id[ends.1])
    sk.curves[c].centerline = ends == (3, 4)
  }
  for
    c in [
      (13, 15, 14, 0.4186404614567351),
      (14, 17, 16, 0.4186404614567351),
      (16, 19, 18, 0.4186404614567351),
      (20, 22, 21, 0.4270509831238194),
    ] {
    let (a, apex, b, rho) = c
    ignore(sk.add_curve(Conic(a=id[a], b=id[b], apex=id[apex], rho~)))
  }
  sk
}

///|
/// #28810: Sketch 6's right side, dragged onto projected edges that are straight conics.
/// The outline around (80, 80) is one of the eight closed areas. It has to stay one after the
/// side lies on those conics, including a hair off them (the overlap tolerance). A conic that
/// actually bows off its chord still bounds the thin region under it.
test "a_side_on_projected_straight_conics_keeps_the_outline" {
  for x in [None, Some(96.0), Some(96.0 + 5.0e-6), Some(96.0 - 1.0e-6)] {
    let ps = @regions.find_profiles(issue_28810_sketch(x))
    assert_true(ps.any(p => p.area > 1.0 && p.contains(v(80.0, 80.0))))
  }

  // Height 8e-6, the flat cubic's bow: the strip between the conic and its chord is a region.
  let s = 8.0e-6
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(10.0, 0.0))
  let apex = sk.add_point(v(5.0, s))
  ignore(sk.add_curve(Conic(a~, b~, apex~, rho=0.5)))
  ignore(sk.add_line_pts(b, a))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 1)
  // A rational quadratic at rho 0.5 reaches 1/2 of the apex height. Area is (2/3)*chord*that
  // height.
  assert_near(areas[0], 2.0 / 3.0 * 10.0 * (s / 2.0), 1.0e-9)
}
