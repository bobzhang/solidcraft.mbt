// New in this port, not ported: shells round drilled holes whose wall meets another wall. The volumes
// and areas are SolidCraft's.

///|
test "a drilled hole whose wall runs into the floor's" {
  let body = block_of(55.474513, 44.984352, 15.458395)
  let body = hole(body, {
      position: v3(26.313613, 25.54338, 15.458395),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 5.493979,
      depth: Some(12.357685),
      kind: Drilled(tip_angle=90.0 * PI / 180.0),
    }).body
  let made = shell(
    body,
    FacePicks::at([v3(0.0, 14.994784, 5.152798)]),
    0.903473,
  )
  measures("sy", made.body, 6635.2383162, 14785.6815067, 1.0e-9)
}

///|
test "a drilled boss with a wall as thick as its own" {
  let body = block_of(54.682485, 43.472622, 16.928669)
  let body = combined(
      body,
      cylinder(
        v3(17.9943, 21.320385, 15.928669),
        v3(0.0, 0.0, 1.0),
        5.087339,
        7.0,
      ),
      Union,
    ).0
  let body = hole(body, {
      position: v3(17.9943, 21.320385, 22.928669),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 3.292056,
      depth: Some(13.477563),
      kind: Drilled(tip_angle=90.0 * PI / 180.0),
    }).body
  let made = shell(body, FacePicks::at([v3(1.5, 1.5, 0.0)]), 1.894874)
  measures("sy", made.body, 10545.7741672, 11292.3595514, 1.0e-9)
}

///|
test "a hole that widens on its way through" {
  let body = block_of(51.090072, 43.89515, 16.648566)
  let body = less(
    body,
    @primitives.make_cone(
      v3(28.539592, 15.489382, -1.0),
      v3(0.0, 0.0, 1.0),
      1.675418,
      3.350836,
      18.648566,
    ).brep,
  )
  let made = shell(
    body,
    FacePicks::at([v3(0.0, 14.631717, 5.549522)]),
    1.135116,
  )
  measures("tv", made.body, 7707.20211431, 13708.8503623, 1.0e-9)
}

///|
test "two drilled holes whose walls meet" {
  let body = block_of(45.575366, 38.565504, 14.507759)
  let body = hole(body, {
      position: v3(13.0, 20.52054, 14.507759),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 5.866201,
      depth: Some(12.897167),
      kind: Drilled(tip_angle=135.0 * PI / 180.0),
    }).body
  let body = hole(body, {
      position: v3(21.716666, 20.52054, 14.507759),
      direction: v3(0.0, 0.0, -1.0),
      diameter: 4.692961,
      depth: Some(11.60745),
      kind: Drilled(tip_angle=135.0 * PI / 180.0),
    }).body
  let made = shell(body, FacePicks::at([v3(0.0, 12.855168, 4.83592)]), 0.896938)
  measures("tv", made.body, 5019.96322192, 11248.5654896, 1.0e-9)
}

///|
/// A hole of a wide part and a narrow one on below it, both round, from the height `top`.
fn stepped_hole(
  body : @brep.Brep,
  top : (Double, Double, Double),
  wide : (Double, Double),
  narrow : (Double, Double),
) -> @brep.Brep raise {
  let mut body = body
  for w in [wide, narrow] {
    body = less(
      body,
      cylinder(
        v3(top.0, top.1, top.2 - w.1),
        v3(0.0, 0.0, 1.0),
        w.0 / 2.0,
        w.1 + 1.0,
      ),
    )
  }
  body
}

///|
test "walls round two holes that run into each other by a hair" {
  // (random designs: the app's volumes, areas and counts)
  let body = less(
    block_of(60.0, 40.0, 24.52),
    cylinder(v3(26.0, 20.0, 9.21719), v3(0.0, 0.0, 1.0), 4.1791575, 30.0),
  )
  let body = stepped_hole(
    body,
    (32.259787, 11.947507, 24.52),
    (5.074467, 7.083943),
    (3.318, 11.714694),
  )
  let made = shell(body, FacePicks::at([v3(57.0, 37.0, 0.0)]), 1.749)
  measures("xb16", made.body, 13128.6110609, 15354.8081925, 1.0e-8)
  assert_eq(counted(made.body), (23, 45, 30))
  let body = stepped_hole(
    block_of(60.0, 40.0, 19.32),
    (26.0, 20.0, 19.32),
    (9.320543, 4.237106),
    (5.074, 25.0),
  )
  let body = stepped_hole(
    body,
    (37.646883, 17.402601, 19.32),
    (6.566446, 1.217138),
    (4.388, 9.61244),
  )
  let made = shell(body, FacePicks::at([v3(57.0, 37.0, 0.0)]), 1.995)
  measures("xb56", made.body, 12666.0377377, 13128.3193537, 1.0e-8)
  assert_eq(counted(made.body), (26, 51, 34))
}

///|
test "counterbored holes in a round body, one with a rounded mouth" {
  // f151111 of the port's own designs: the app's volume, area and counts
  let mut body = cylinder(v3(25.0, 21.0, 0.0), v3(0.0, 0.0, 1.0), 21.0, 20.0)
  body = stepped_hole(body, (18.0, 24.0, 20.0), (7.0, 2.0), (4.0, 30.0))
  body = fillet(body, EdgePicks::at([v3(21.5, 24.0, 20.0)]), 1.0).body
  for x in [28.0, 38.0] {
    body = stepped_hole(body, (x, 24.0, 20.0), (7.0, 2.0), (4.0, 30.0))
  }
  let made = shell(body, FacePicks::at([]), 2.0)
  measures("f151111", made.body, 11317.5099624, 11237.7931353, 3.0e-8)
  assert_eq(counted(made.body), (24, 47, 31))
}

///|
test "a round body is no hole" {
  let body = Draft::of(cylinder(v3(5.0, 1.0, 0.0), v3(0.0, 0.0, 1.0), 9.0, 7.0))
  assert_eq(body.turned_holes().length(), 0)
}

///|
test "walls that overlap and have no edge in common are refused" {
  let mut body = block_of(60.0, 40.0, 20.0)
  for x in [20.0, 32.0] {
    body = less(body, cylinder(v3(x, 20.0, -1.0), v3(0.0, 0.0, 1.0), 3.0, 30.0))
  }
  let holes = Draft::of(body).turned_holes()
  assert_eq(holes.length(), 2)
  let made = shell(body, FacePicks::at([]), 2.0)
  let with_width = (r : Double) => holes.map(h => (h, [(r, 1.0), (r, -21.0)]))
  walls_meet(made.body, made.faces, with_width(5.9), [], 2.0)
  walls_meet(made.body, made.faces, with_width(6.1), [], 2.0) catch {
    NotCovered(_) => return
    e => fail("\{e}")
  }
  fail("not refused")
}

///|
fn ball_out(
  body : @brep.Brep,
  center : @values.Vec3,
  radius : Double,
) -> @brep.Brep raise {
  less(body, @primitives.make_sphere(center, radius).brep)
}

///|
test "hollows deeper than half a ball" {
  // f151631 and random designs: the app's volumes, areas and counts
  let body = ball_out(block_of(60.0, 40.0, 10.0), v3(20.0, 16.0, 9.5), 7.0)
  let made = shell(body, FacePicks::at([v3(50.5, 31.5, 0.0)]), 2.5)
  measures("f151631", made.body, 10004.2864669, 8503.42917353, 1.0e-9)
  assert_eq(counted(made.body), (13, 28, 20))
  // two whose walls meet, in a block open at a side
  let body = ball_out(
    block_of(60.0, 40.0, 16.65),
    v3(25.0, 20.0, 12.554081),
    6.612362,
  )
  let body = ball_out(body, v3(18.663073, 8.807969, 15.436071), 3.550677)
  let made = shell(body, FacePicks::at([v3(60.0, 20.0, 8.325)]), 1.594)
  measures("xd06", made.body, 11703.7628154, 14859.6175972, 2.0e-9)
  assert_eq(counted(made.body), (15, 35, 26))
  // beside a hole, all closed
  let body = ball_out(
    block_of(60.0, 40.0, 18.7),
    v3(25.0, 20.0, 16.876372),
    6.361749,
  )
  let body = less(
    body,
    cylinder(v3(23.465878, 10.277716, -1.0), v3(0.0, 0.0, 1.0), 2.6082265, 30.0),
  )
  let made = shell(body, FacePicks::at([]), 2.033)
  measures("xd27", made.body, 16416.9377215, 16148.9143325, 2.0e-9)
  assert_eq(counted(made.body), (16, 37, 26))
}

///|
test "a surface's points along a line at one u or v are the ones asked for singly" {
  let surface = @brep.Surface::Spline(
    u_knots=[0.0, 0.0, 0.0, 1.0, 2.0, 2.0, 2.0],
    v_knots=[0.0, 0.0, 1.0, 1.0],
    points=[
      [v3(0.0, 0.0, 0.0), v3(0.1, 5.0, 1.0)],
      [v3(2.0, 0.3, 1.0), v3(2.0, 5.5, 0.2)],
      [v3(4.0, 0.1, -1.0), v3(4.5, 5.0, 0.7)],
      [v3(7.0, 0.0, 0.4), v3(6.0, 5.1, 0.9)],
    ],
  )
  let (go_v, at_u) = along_u(surface)
  let (go_u, at_v) = lines_of_v(surface)
  for line in [0.1, 0.7, 0.4] {
    go_v(line)
    go_u(2.0 * line)
    for k, x in [0.05, 0.3, line, 0.95] {
      assert_eq(at_u(2.0 * x), surface_at(surface, 2.0 * x, line))
      // (a place more or less than on the line before)
      if k != 1 || line > 0.5 {
        assert_eq(at_v(x), surface_at(surface, 2.0 * line, x))
      }
    }
  }
}
