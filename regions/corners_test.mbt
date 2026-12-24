// Ported from `crates/sketch/src/tests.rs`: arcs, circles and polygons that touch at a corner
// or cross next to one.

///|
/// A ring with rounded top corners of radius 6, its top at y = 6 and its bottom at y = `low`.
priv struct Ring {
  /// The end of the left side, at (0, 0), and of the right one, at (100, 0).
  left : Int32
  right : Int32
  /// The ends of the top line.
  right_top : Int32
  /// The left corner arc and the top line.
  corner : Int32
  top : Int32
}

///|
fn ring(sk : @sketch.Sketch, low : Double) -> Ring raise {
  let p = (x, y) => sk.add_point(v(x, y))
  let bl = p(0.0, low)
  let left = p(0.0, 0.0)
  let left_top = p(6.0, 6.0)
  let right_top = p(94.0, 6.0)
  let right = p(100.0, 0.0)
  let br = p(100.0, low)
  ignore(sk.add_line_pts(bl, left))
  let corner = arc_pts(sk, v(6.0, 0.0), left_top, left)
  let top = sk.add_line_pts(left_top, right_top)
  ignore(arc_pts(sk, v(94.0, 0.0), right, right_top))
  ignore(sk.add_line_pts(right, br))
  ignore(sk.add_line_pts(br, bl))
  { left, right, right_top, corner, top, }
}

///|
/// A band of rounded caps over the top of a ring (two arcs of radius 15 tangent to the ring's
/// sides, joined by a line). On the left the cap's arc and the ring's corner arc leave the ring's
/// side along one tangent, apart only by the solver's round-off; on the right the cap's arc ends
/// a hair short of the top line's end. Both corners must still close the band.
test "a_cap_whose_arcs_leave_a_ring_along_its_sides_closes_a_profile" {
  for lift in [1.0e-6, -1.0e-6] {
    let sk = @sketch.Sketch::new()
    let r = ring(sk, -100.0)
    // The cap: its left arc's centre a round-off off the ring's side, its right arc ending
    // 2e-5 along the top line from the line's end.
    let cap_left = sk.add_point(v(15.0, 15.0))
    let cap_right = sk.add_point(v(85.0, 15.0))
    let cap = arc_pts(sk, v(15.0, lift), cap_left, r.left)
    ignore(sk.add_line_pts(cap_right, cap_left))
    let short = v(85.0 + 2.0e-5, (225.0 - 4.0e-10).sqrt())
    ignore(sk.add_arc(v(85.0, 0.0), v(100.0, 0.0), short, a=r.right))
    let ps = @regions.find_profiles(sk)
    guard! ps.filter(p => p.outer_curves.contains(sk.curves[cap].id))
      is [band, ..]
    // The cap less the ring's rounded top: 70 x 15 + two quarter discs of 15 - (88 x 6 + two
    // of 6).
    let want = 70.0 * 15.0 + PI * 225.0 / 2.0 - (88.0 * 6.0 + PI * 36.0 / 2.0)
    assert_near(band.area, want, 1.0e-3)
    assert_true(ps.all(p => closed(p, 1.0e-6)))
  }
}

///|
/// Two corner arcs of one outline that leave their shared corner along one tangent: an arc of
/// radius 15 and one of radius 6 inside it, touching at the origin, with 1e-10 of round-off
/// between their ends there. The outline's corner stays at the origin. Joined at the two circles'
/// intersection instead, it moved about 4.5e-5 along the tangent, off the sketch's point, and
/// a join of the region onto a body with an edge at that point failed.
test "tangent_corner_arcs_keep_their_shared_corner" {
  let g = 1.0e-10
  let sk = @sketch.Sketch::new()
  let p = (x, y) => sk.add_point(v(x, y))
  let big_top = p(15.0, 15.0)
  let small_top = p(6.0, 6.0 + g)
  let right_low = p(30.0, 6.0 + g)
  let right_high = p(30.0, 15.0)
  ignore(sk.add_arc(v(15.0, 0.0), v(15.0, 15.0), v(0.0, 0.0), a=big_top))
  ignore(sk.add_arc(v(6.0, 0.0), v(6.0, 6.0 + g), v(-g, 0.0), a=small_top))
  ignore(sk.add_line_pts(small_top, right_low))
  ignore(sk.add_line_pts(right_low, right_high))
  ignore(sk.add_line_pts(right_high, big_top))
  let ps = @regions.find_profiles(sk)
  guard! ps.filter(p => p.outer_curves.length() == 5) is [band, ..]
  let mut corner = v(@double.infinity, 0.0)
  for s in band.region.outer.segs {
    let p = @profile.Seg2Geom::start(s)
    if p.x < corner.x {
      corner = p
    }
  }
  assert_true(corner.x.abs() < 1.0e-9 && corner.y.abs() < 1.0e-9)
  assert_true(closed(band, 1.0e-9))
}

///|
/// A ring with rounded top corners (radius 6) under two caps over one top line: a wide cap of
/// radius 15 and a narrow one of radius 9 resting on the ring's top line. At the top line's left
/// end both caps' arcs leave along the line, as a solved sketch leaves them: the wide arc's
/// tangent `tilt` rad down from the line, the narrow arc starting 2e-5 mm past the line's end,
/// as near the line's end as the wide arc's start, so it is neither's unique nearest end.
/// The region under the narrow cap must close, and so must the slivers between the caps.
test "two_caps_leaving_one_line_along_its_direction_each_close_a_profile" {
  for tilt in [0.0, 1.0e-7, 5.0e-6] {
    let sk = @sketch.Sketch::new()
    let p = (x, y) => sk.add_point(v(x, y))
    let r = ring(sk, -50.0)
    // The caps' top line at y = 15. On the right it runs 1.8e-4 mm past the narrow arc's
    // end, which lies on it, and the wide arc ends 1e-5 mm short of the line's end.
    let top_left = p(15.0, 15.0)
    let top_right = p(85.0 + 1.8e-4, 15.0)
    ignore(sk.add_line_pts(top_right, top_left))
    // On the wide arc (radius 15 about (85, 0)) 1.7e-4 mm right of its top.
    let wide_right = p(85.0 + 1.7e-4, 14.999999999036667)
    ignore(arc_pts(sk, v(85.0, 0.0), r.right, wide_right))
    let narrow_right = p(85.0, 15.0)
    ignore(arc_pts(sk, v(85.0, 6.0), r.right_top, narrow_right))
    // The wide arc on the left: its centre `d` right of and below the round one, so that it
    // still passes through the line's end and the ring's side top, with its tangent at the
    // line's end `tilt` down from the line. It starts at a point of its own on the line's end
    // (held there by a coincidence), as drawn in the app.
    let d = tilt * 15.0
    let wide_start = p(15.0, 15.0)
    ignore(arc_pts(sk, v(15.0 + d, -d), wide_start, r.left))
    // The narrow arc on the left starts 2e-5 mm past the line's end, on its line.
    let narrow_start = p(15.0 - 2.0e-5, 15.0)
    let narrow_end = p(6.0 - 2.0e-5, 6.0)
    let narrow = arc_pts(sk, v(15.0 - 2.0e-5, 6.0), narrow_start, narrow_end)
    let ps = @regions.find_profiles(sk)
    let ring_top = sk.curves[r.top].id
    let narrow = sk.curves[narrow].id
    guard! ps.filter(p => {
        p.outer_curves.contains(ring_top) && p.outer_curves.contains(narrow)
      })
      is [under, ..]
    // 70 x 9 and two quarter discs of radius 9 (the line past the narrow arc adds nothing).
    assert_near(under.area, 70.0 * 9.0 + PI * 81.0 / 2.0, 1.0e-3)
    // The ring, the region under the narrow cap and the two slivers between the caps.
    assert_eq(ps.length(), 4)
    assert_true(ps.all(p => closed(p, 1.0e-6)))
  }
}

///|
/// A ring with a rounded corner of radius 6 under a cap of radius 15, and a circle of radius 9
/// whose top touches the cap's arc and top line where they meet and whose left point is the
/// ring's corner (the user's sketch, with the circle's centre `e` higher and its radius `e`
/// smaller, and the cap's arc leaving its line `tilt` rad down, as solved). The circle has no
/// end at that corner, so the two regions there, between the cap's arc, the ring's corner and
/// the circle, and the circle above the ring, must close.
test "circle_touching_two_caps_corner_closes_the_regions_there" {
  // `above`: the circle's area above the ring's top line, half its disc of radius 9 - e and
  // the strip e high under its centre (precomputed).
  for
    one in [
      (0.0, 0.0, 127.23450247038662),
      (8.0e-5, 0.0, 127.2336805209291),
      (8.0e-5, 5.5e-6, 127.2336805209291),
    ] {
    let (e, tilt, above) = one
    let sk = @sketch.Sketch::new()
    let r = ring(sk, -50.0)
    let top_left = sk.add_point(v(15.0, 15.0))
    let top_right = sk.add_point(v(85.0, 15.0))
    ignore(sk.add_line_pts(top_right, top_left))
    let d = tilt * 15.0
    let cap = arc_pts(sk, v(15.0 + d, -d), top_left, r.left)
    ignore(arc_pts(sk, v(85.0, 0.0), r.right, top_right))
    let circle = sk.add_circle(v(15.0, 6.0 + e), 9.0 - e)
    let ps = @regions.find_profiles(sk)
    let id = (c : Int32) => sk.curves[c].id
    let has = (p : @regions.Profile, curves : Array[Int32]) => {
      curves.all(c => p.outer_curves.contains(id(c)))
    }
    assert_true(ps.any(p => has(p, [cap, r.corner, circle])))
    // The circle above and below the ring's top line, each bounded by those two alone.
    let halves = ps.filter(p => {
      has(p, [r.top, circle]) &&
      p.outer_curves.all(c => c == id(r.top) || c == id(circle))
    })
    assert_eq(halves.length(), 2)
    assert_true(halves.any(p => (p.area - above).abs() < 1.0e-3))
    // The ring less the circle, the circle's two halves, the regions left and right of it.
    assert_eq(ps.length(), 5)
  }
}

///|
/// The profile at a point.
fn profile_at(
  ps : Array[@regions.Profile],
  p : @values.Vec2,
) -> @regions.Profile {
  guard! @regions.profile_at_point(ps, p) is Some(i)
  ps[i]
}

///|
/// A circle just inside a hexagon's corners (a hex socket drawn with a circle nearly through its
/// corners, #20661): the circle crosses each side twice, close to the corner. The sketch keeps
/// the central region and a sliver at each corner, so a point at the centre finds a profile.
test "circle_just_inside_hexagon_corners_keeps_the_regions" {
  // A hexagon 2 mm across flats: corners at its circumradius 1.1547 (2 / sqrt 3, to 7 places).
  let big = 1.1547005
  let half = 0.57735027
  for gap in [0.0, 2.0e-4, 5.0e-4, 1.0e-3] {
    let sk = @sketch.Sketch::new()
    ignore(
      polygon(sk, [
        v(big, 0.0),
        v(half, 1.0),
        v(-half, 1.0),
        v(-big, 0.0),
        v(-half, -1.0),
        v(half, -1.0),
      ]),
    )
    ignore(sk.add_circle(v(0.0, 0.0), big - gap))
    let ps = @regions.find_profiles(sk)
    ignore(profile_at(ps, v(0.0, 0.0)))
    let slivers = ps.filter(p => p.area < 1.0e-3).length()
    assert_eq(slivers, if gap == 0.0 { 0 } else { 6 })
  }
}

///|
/// A regular polygon whose corners lie a few nanometres off a circle of radius 10 on its centre
/// (#31100): the circle's inside is the polygon and the circle segments beyond its sides, each a
/// hole of the region around them. Each side bounds the polygon and a segment, so both loops
/// carry it alike and the holes merge into the circle, as they do with the corners exactly on it;
/// the corners close on the circle, so the polygon is the one inscribed in it, of area
/// n/2 · 10² · sin(2π/n). With the corners 100 nm out (radius 10.0001) they are past the join
/// tolerance and stay where they are drawn: the hole is the circle and the polygon together, the
/// circle plus n corner caps of R r sin φ - r² φ each, where φ = π/n - acos(R cos(π/n) / r) is the
/// angle from a corner to where its sides cross the circle.
test "polygon_corners_a_hair_off_a_circle_share_their_sides_with_the_segments" {
  let r = 10.0
  for
    one in [
      (16, 10.0),
      (16, 10.000003),
      (16, 9.999997),
      (16, 10.000001),
      (16, 10.00001),
      (4, 10.000003),
      (4, 9.999997),
      (6, 10.000003),
      (8, 10.000003),
      (8, 9.999997),
      (16, 10.0001),
    ] {
    let (sides, radius) = one
    let sk = @sketch.Sketch::new()
    ignore(polygon(sk, box_of(-25.0, -20.0, 25.0, 20.0)))
    ignore(sk.add_circle(v(0.0, 0.0), r))
    let n = sides.to_double()
    ignore(
      polygon(
        sk,
        Array::makei(sides, i => {
          on_circle(v(0.0, 0.0), radius, HALF_PI + 2.0 * PI * i.to_double() / n)
        }),
      ),
    )
    let ps = @regions.find_profiles(sk)
    let plate = profile_at(ps, v(20.0, 0.0))
    guard! @regions.merge_regions([plate.region]) is [{ holes: [hole], .. }]
    let hole = -@profile.Loop2Geom::signed_area(hole)
    let want = if radius > 10.00005 {
      let phi = PI / n - @det.acos(radius * @det.cos(PI / n) / r)
      PI * r * r + n * (radius * r * @det.sin(phi) - r * r * phi)
    } else {
      PI * r * r
    }
    assert_near(hole, want, 1.0e-9)
    if (radius - r).abs() <= 3.0e-6 {
      let inscribed = n / 2.0 * r * r * @det.sin(2.0 * PI / n)
      assert_near(profile_at(ps, v(0.0, 0.0)).area, inscribed, 1.0e-9)
    }
  }
}

///|
/// A circle crossing a hexagon's sides a hair from their corners (#20992): a hexagon of apothem
/// 1 mm and a concentric circle just short of its corners. The sketch has thirteen regions (the
/// centre, a sliver at each corner and a segment outside each side), and the centre one is found,
/// as for a circle well inside the corners.
test "circle_crossing_hexagon_sides_near_the_corners_finds_every_region" {
  // The corners of a regular hexagon of apothem 1, at radius 2/sqrt(3) = 1.1547005383792515.
  let big = 1.1547005383792515
  let half = 0.5773502691896258
  for radius in [1.1, 1.1545, 1.15469] {
    let sk = @sketch.Sketch::new()
    ignore(
      polygon(sk, [
        v(big, 0.0),
        v(half, 1.0),
        v(-half, 1.0),
        v(-big, 0.0),
        v(-half, -1.0),
        v(half, -1.0),
      ]),
    )
    ignore(sk.add_circle(v(0.0, 0.0), radius))
    let ps = @regions.find_profiles(sk)
    assert_eq(ps.length(), 13)
    let areas = areas_of(ps)
    areas.sort()
    // The centre region is the largest.
    assert_near(profile_at(ps, v(0.0, 0.0)).area, areas[12], 1.0e-12)
  }
}

///|
/// A thin region drawn on its own that touches another outline at one point stays a region, from
/// outside the outline or from inside it (#22630): it touches at its own corner, the end of its
/// curves, where a fold of one outline back across itself (above) touches where two curves cross.
test "a_thin_region_touching_an_outline_at_one_corner_stays_a_region" {
  let w = 1.5e-5
  // Outside the square, at the square's corner.
  let sk = @sketch.Sketch::new()
  ignore(polygon(sk, box_of(0.0, 0.0, 10.0, 10.0)))
  ignore(polygon(sk, [v(0.0, 0.0), v(0.0, -w), v(-1.0, -w), v(-1.0, 0.0)]))
  let areas = sorted_areas(sk)
  assert_eq(areas.length(), 2)
  assert_near(areas[0], w, 1.0e-10)
  assert_near(areas[1], 100.0, 1.0e-9)
  // Inside the square, its corner on the middle of the square's bottom side: a hole in the
  // square's region that touches its outline, and a region of its own.
  let d = w / 2.0.sqrt()
  let sk = @sketch.Sketch::new()
  ignore(polygon(sk, box_of(0.0, 0.0, 10.0, 10.0)))
  ignore(
    polygon(sk, [v(5.0, 0.0), v(6.0, 1.0), v(6.0 - d, 1.0 + d), v(5.0 - d, d)]),
  )
  let areas = sorted_areas(sk)
  let thin = 2.0.sqrt() * w
  assert_eq(areas.length(), 2)
  assert_near(areas[0], thin, 1.0e-10)
  assert_near(areas[1], 100.0 - thin, 1.0e-9)
}
