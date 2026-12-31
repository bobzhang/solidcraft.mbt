// Sketches solved after their links moved. Ported from `crates/sketch/src/link_side_tests.rs`; the first
// tests of that file are in `links_test.mbt`.

///|
fn follow_line(a : (Double, Double), b : (Double, Double)) -> Array[LinkGeom] {
  [Line(@values.vec2(a.0, a.1), @values.vec2(b.0, b.1))]
}

///|
fn upright_wall(x : Double) -> Array[LinkGeom] {
  follow_line((x, -50.0), (x, 50.0))
}

///|
fn level_wall(y : Double) -> Array[LinkGeom] {
  follow_line((-50.0, y), (50.0, y))
}

///|
/// A link to a curve or point of another sketch.
fn follow_to(sk : Sketch, geom : Array[LinkGeom]) -> String raise {
  let source : Json = match geom {
    [Point(_)] => { "type": "sketch_point", "sketch": 1, "point": "r" }
    _ => { "type": "sketch_curve", "sketch": 1, "curve": "rail" }
  }
  link_to(sk, geom, source~)
}

///|
fn put_link(sk : Sketch, id : String, geom : Array[LinkGeom]) -> Unit raise {
  assert_true(
    !sk.update_link(id, geom).rebuilt,
    msg="the link keeps its points",
  )
}

///|
fn line_ends(sk : Sketch, l : Int32) -> (Int32, Int32) raise {
  guard sk.curves[l].kind is Line(a~, b~) else { fail("a line") }
  (a, b)
}

///|
fn reach(sk : Sketch, l : Int32) -> Vec2 raise {
  let (a, b) = line_ends(sk, l)
  sk.points[b].pos - sk.points[a].pos
}

///|
fn hold(sk : Sketch, kinds : Array[@sketch.ConstraintKind]) -> Unit raise {
  for kind in kinds {
    sk.add_constraint(kind) |> ignore
  }
}

///|
/// What a rebuild does with a stored sketch when `change` moves its links and may set new values: solved
/// from where it was stored and, where that fails or turns something over, walked there. Also whether a walk
/// was tried, and got there.
fn followed_from(
  stored : Sketch,
  change : (Sketch) -> Unit raise,
) -> (Sketch, @sketch.SolveReport, Bool?) raise {
  let sk = stored.copy()
  change(sk)
  let values = stored.driving_values()
  let report = sk.solve_after_value_edit(
    values,
    reference?=sk.positions_in(stored),
  )
  let flips = if report.ok() { sk.flips_from_stored(stored) } else { [] }
  if report.keeps_orientation() && flips.is_empty() {
    return (sk, report, None)
  }
  match sk.solve_after_link_move(stored, values) {
    Some(walked) => (sk, walked, Some(true))
    None => (sk, report, Some(false))
  }
}

///|
fn follow_links(
  stored : Sketch,
  change : (Sketch) -> Unit raise,
) -> Sketch raise {
  let (sk, report, walked) = followed_from(stored, change)
  assert_true(report.keeps_orientation() && report.failing.is_empty())
  assert_true(walked != Some(false), msg="the walk did not get there")
  sk
}

///|
test "stored positions are matched by the ids of the points" {
  let v = @values.vec2
  let stored = Sketch::new()
  let link = follow_to(stored, follow_line((0.0, 50.0), (80.0, 50.0)))
  let p = stored.add_point(v(40.0, 45.0), id="p")
  assert_true(stored.positions_in(stored) is None)
  let sk = stored.copy()
  sk.update_link(link, follow_line((0.0, 20.0), (80.0, 20.0))) |> ignore
  assert_eq(sk.positions_in(stored), Some(stored.points.map(q => q.pos)))
  // An outline of another shape is built anew. Its ends are the old ones, moved; its corner is new.
  let sk = stored.copy()
  let bent = [
    ..follow_line((0.0, 20.0), (40.0, 30.0)),
    ..follow_line((40.0, 30.0), (80.0, 20.0)),
  ]
  assert_true(sk.update_link(link, bent).rebuilt)
  guard! sk.point_index("p") is Some(now)
  assert_true(now != p)
  sk.points[now].pos = v(60.0, 45.0)
  guard! sk.positions_in(stored) is Some(was)
  assert_eq(was[now], v(40.0, 45.0))
  let places = sk.link_points(link).map(i => (sk.points[i].pos, was[i]))
  places.sort_by((a, b) => a.0.x.compare(b.0.x))
  assert_eq(places, [
    (v(0.0, 20.0), v(0.0, 50.0)),
    (v(40.0, 30.0), v(40.0, 30.0)),
    (v(80.0, 20.0), v(80.0, 50.0)),
  ])
}

///|
test "a point a distance along a linked line keeps its side" {
  let v = @values.vec2
  let slant = (a : Double, b : Double) => follow_line((0.0, a), (80.0, b))
  for mirrored_on in [false, true] {
    let sk = Sketch::new()
    let link = follow_to(sk, slant(10.0, 50.0))
    let rail = sk.link_curves(link)[0]
    let a = sk.add_point(v(20.0, 20.0))
    let h = sk.add_point(v(23.0, 21.5))
    if mirrored_on {
      // `a` mirrors `b`, on the rail, across a line square to the rail at x 10.
      let b = sk.add_point(v(0.5, 10.0))
      let mh = sk.add_line(v(10.0, 15.0), v(5.5, 24.0))
      let (m, _) = line_ends(sk, mh)
      hold(sk, [
        PointOnCurve(p=b, c=rail),
        PointOnCurve(p=m, c=rail),
        Perpendicular(a=mh, b=rail),
        Length(l=mh, value=10.0),
        DistanceX(p=0, q=m, value=10.0),
        DistanceX(p=0, q=b, value=0.5),
        Symmetric(p=b, q=a, l=mh),
      ])
    } else {
      hold(sk, [PointOnCurve(p=a, c=rail), DistanceX(p=0, q=a, value=20.0)])
    }
    hold(sk, [PointOnCurve(p=h, c=rail)])
    let span = sk.add_constraint(Distance(p=a, q=h, value=3.0))
    assert_true(sk.solve().ok())
    let ahead = (sk : Sketch) => {
      dot(reach(sk, rail), sk.points[h].pos - sk.points[a].pos)
    }
    assert_true(ahead(sk) > 0.0)
    assert_true((dist(sk.points[h].pos, sk.points[a].pos) - 3.0).abs() < 1.0e-9)
    let stored = sk.copy()
    // The same 3 mm back past `a`: solved as it is, and told apart only by the side.
    let back = stored.copy()
    back.points[h].pos = back.points[a].pos.scale(2.0) - back.points[h].pos
    assert_true(back.solve().ok() && ahead(back) < 0.0)
    assert_true(back.flips_from_stored(stored).contains(span))
    // Walked there, `h` stays ahead of `a` along the rail.
    for to in [(300.0, 260.0), (-40.0, 400.0), (2000.0, 1990.0)] {
      let sk = stored.copy()
      sk.update_link(link, slant(to.0, to.1)) |> ignore
      guard! sk.solve_after_link_move(stored, stored.driving_values())
        is Some(report)
      assert_true(report.keeps_orientation())
      assert_true(ahead(sk) > 0.0 && sk.flips_from_stored(stored).is_empty())
    }
  }
}

///|
/// An ellipse (12 by 10) centred where two linked walls cross, its major axis ending on a third linked line;
/// a line from its centre to it parallel to the upright wall; and a chord 5 from the centre square to that.
/// Drawn with the line up the wall and the chord pointing left.
priv struct Bore {
  sk : Sketch
  links : Array[String]
  centre : Int32
  line : Int32
  chord : Int32
  parallel : String
  square : String
}

///|
fn bore() -> Bore raise {
  let v = @values.vec2
  let sk = Sketch::new()
  let links = [upright_wall(0.0), level_wall(0.0), upright_wall(12.0)].map(geom => {
    follow_to(sk, geom)
  })
  let walls = links.map(id => sk.link_curves(id)[0])
  let (r, w, t) = (walls[0], walls[1], walls[2])
  let centre = sk.add_point(v(0.0, 0.0))
  let m = sk.add_point(v(12.0, 0.0))
  let e = sk.add_curve(Ellipse(c=centre, m~, r=10.0))
  hold(sk, [
    PointOnCurve(p=centre, c=r),
    PointOnCurve(p=centre, c=w),
    PointOnCurve(p=m, c=t),
    PointOnCurve(p=m, c=w),
    Radius(c=e, value=10.0),
  ])
  let line = sk.add_line(v(0.0, 0.0), v(0.0, 10.0))
  let (l0, l1) = line_ends(sk, line)
  hold(sk, [Coincident(p=l0, q=centre), PointOnCurve(p=l1, c=e)])
  let parallel = sk.add_constraint(Parallel(a=line, b=r))
  let chord = sk.add_line(v(8.0, 5.0), v(-8.0, 5.0))
  let (k0, k1) = line_ends(sk, chord)
  hold(sk, [PointOnCurve(p=k0, c=e), PointOnCurve(p=k1, c=e)])
  let square = sk.add_constraint(Perpendicular(a=chord, b=r))
  hold(sk, [PointLineDistance(p=centre, l=chord, value=5.0)])
  assert_true(sk.solve().ok())
  let bore = { sk, links, centre, line, chord, parallel, square, }
  bore.check_turn(sk, true)
  bore
}

///|
/// The line is 10 long and the chord as long as it has to be; whether they point as they were drawn.
fn Bore::check_turn(self : Bore, sk : Sketch, as_drawn : Bool) -> Unit raise {
  let (_, top) = line_ends(sk, self.line)
  let up = dist(sk.points[self.centre].pos, sk.points[top].pos)
  assert_true((up - 10.0).abs() < 1.0e-6)
  let chord = reach(sk, self.chord)
  assert_true((len(chord) - 2.4 * 75.0.sqrt()).abs() < 1.0e-6)
  assert_eq(reach(sk, self.line).y > 0.0, as_drawn)
  assert_eq(chord.x < 0.0, as_drawn)
}

///|
fn Bore::place(self : Bore, sk : Sketch, x : Double, y : Double) -> Unit raise {
  put_link(sk, self.links[0], upright_wall(x))
  put_link(sk, self.links[1], level_wall(y))
  put_link(sk, self.links[2], upright_wall(x + 12.0))
}

///|
/// Turned half round the centre, both solve every constraint and every side is kept: only which way each
/// points along the linked line tells the two apart.
test "a line parallel or square to a linked line keeps its sense when the link moves far" {
  let bore = bore()
  let stored = bore.sk
  let turned = stored.copy()
  let c = turned.points[bore.centre].pos
  for l in [bore.line, bore.chord] {
    let (a, b) = line_ends(turned, l)
    for p in [a, b] {
      turned.points[p].pos = c.scale(2.0) - turned.points[p].pos
    }
  }
  assert_true(turned.solve().ok())
  bore.check_turn(turned, false)
  let flips = turned.flips_from_stored(stored)
  assert_true(flips.contains(bore.parallel) && flips.contains(bore.square))
  // A turned sense asks for the walk; it isn't a turn that a walk which fails has to report.
  assert_true(turned.side_flips_from_stored(stored).is_empty())
  for
    to in [
      (0.0, 1000.0),
      (30.0, 40.0),
      (0.0, 15.0),
      (-108.0, 213.7),
      (-240.0, 0.0),
      (0.0, -100.0),
    ] {
    let sk = follow_links(stored, sk => bore.place(sk, to.0, to.1))
    bore.check_turn(sk, true)
    assert_true(sk.flips_from_stored(stored).is_empty())
  }
}

///|
test "a value edit with the links moved keeps the senses of the value edit" {
  let v = @values.vec2
  let bore = bore()
  for to in [(0.0, 0.0), (0.0, 1000.0), (30.0, 40.0)] {
    let sk = follow_links(bore.sk, sk => {
      for k in sk.constraints {
        match k.kind {
          Radius(value~, ..) | PointLineDistance(value~, ..) =>
            k.set_value(value * 0.6)
          _ => ()
        }
      }
      if to != (0.0, 0.0) {
        bore.place(sk, to.0, to.1)
      }
    })
    let line = reach(sk, bore.line)
    assert_true((len(line) - 6.0).abs() < 1.0e-6)
    assert_true(line.y > 0.0 && reach(sk, bore.chord).x < 0.0)
  }
  // An ellipse lifted along a linked rail, with a line from its centre to it parallel to the rail: wherever
  // the value edit alone takes that line, it gets there with the rail moved as well.
  let sk = Sketch::new()
  let link = follow_to(sk, upright_wall(0.0))
  let r = sk.link_curves(link)[0]
  let c = sk.add_point(v(0.0, 1.0))
  let m = sk.add_point(v(12.0, 1.0))
  let e = sk.add_curve(Ellipse(c~, m~, r=10.0))
  hold(sk, [PointOnCurve(p=c, c=r)])
  let lift = sk.add_constraint(DistanceY(p=0, q=c, value=1.0))
  hold(sk, [
    HorizontalPoints(p=c, q=m),
    DistanceX(p=c, q=m, value=12.0),
    Radius(c=e, value=10.0),
  ])
  let l = sk.add_line(v(0.0, 1.0), v(0.0, 11.0), a=c)
  let (_, l1) = line_ends(sk, l)
  hold(sk, [PointOnCurve(p=l1, c=e), Parallel(a=l, b=r)])
  assert_true(sk.solve().ok())
  let stored = sk.copy()
  let up = (sk : Sketch) => sk.points[l1].pos.y - sk.points[c].pos.y
  for value in [20.0, 1000.0] {
    let lifted = (sk : Sketch) => {
      for k in sk.constraints {
        if k.id == lift {
          k.set_value(value)
        }
      }
    }
    let alone = stored.copy()
    lifted(alone)
    assert_true(
      alone.solve_after_value_edit(stored.driving_values()).keeps_orientation(),
    )
    let sk = follow_links(stored, sk => {
      lifted(sk)
      put_link(sk, link, upright_wall(5.0))
    })
    assert_true((sk.points[c].pos.y - value).abs() < 1.0e-9)
    assert_true((up(sk) - up(alone)).abs() < 1.0e-6)
  }
}

///|
/// A line drawn between two linked points, and a line from the centre of an ellipse to it held parallel to
/// that line: the sketch, the two links and points, and the end of the parallel line.
fn between_points() -> (Sketch, Array[String], Array[Int32], Int32) raise {
  let v = @values.vec2
  let sk = Sketch::new()
  let links = [v(-20.0, 0.0), v(-20.0, 40.0)].map(at => {
    follow_to(sk, [Point(at)])
  })
  let at = links.map(id => sk.link_points(id)[0])
  let g = sk.add_line(v(-20.0, 0.0), v(-20.0, 40.0))
  let (g0, g1) = line_ends(sk, g)
  hold(sk, [Coincident(p=g0, q=at[0]), Coincident(p=g1, q=at[1])])
  let m = sk.add_point(v(12.0, 0.0))
  hold(sk, [Fix(p=m)])
  let e = sk.add_curve(Ellipse(c=0, m~, r=10.0))
  hold(sk, [Radius(c=e, value=10.0)])
  let l = sk.add_line(v(0.0, 0.0), v(0.0, 10.0), a=0)
  let (_, l1) = line_ends(sk, l)
  hold(sk, [PointOnCurve(p=l1, c=e), Parallel(a=l, b=g)])
  assert_true(sk.solve().ok())
  assert_true(dist(sk.points[l1].pos, v(0.0, 10.0)) < 1.0e-6)
  (sk, links, at, l1)
}

///|
/// Where the second point is after turning so many degrees round the first.
fn turned_end(degrees : Double) -> Vec2 {
  let turn = (90.0 + degrees) * @values.TAU / 360.0
  @values.vec2(-20.0 + 40.0 * @det.cos(turn), 40.0 * @det.sin(turn))
}

///|
test "a line parallel to a line between linked points follows them turned or swapped" {
  let v = @values.vec2
  let (stored, links, at, l1) = between_points()
  let sense = (sk : Sketch) => {
    dot(
      sk.points[at[1]].pos - sk.points[at[0]].pos,
      sk.points[l1].pos - sk.points[0].pos,
    )
  }
  for degrees in [30.0, 100.0, 150.0, 177.0] {
    let sk = follow_links(stored, sk => {
      put_link(sk, links[1], [Point(turned_end(degrees))])
    })
    assert_true(sense(sk) > 0.0)
  }
  // Swapped, it comes back end for end, and the parallel line, which keeps its place, is no flip.
  for low in [0.0, 1000.0] {
    let (sk, report, walked) = followed_from(stored, sk => {
      put_link(sk, links[0], [Point(v(-20.0, low + 40.0))])
      put_link(sk, links[1], [Point(v(-20.0, low))])
    })
    assert_true(sk.flips_from_stored(stored).is_empty())
    assert_true(report.keeps_orientation() && walked is None)
    assert_true(dist(sk.points[l1].pos, v(0.0, 10.0)) < 1.0e-6)
  }
}

///|
/// From the positions alone a near swap and a rotation look the same, so a threshold decides, about 2.6°
/// short of half round.
test "a line between linked points turned nearly half round is a rotation up to end for end" {
  let v = @values.vec2
  let (stored, links, at, l1) = between_points()
  let sense = (sk : Sketch) => {
    dot(
      sk.points[at[1]].pos - sk.points[at[0]].pos,
      sk.points[l1].pos - sk.points[0].pos,
    )
  }
  let (sk, report, walked) = followed_from(stored, sk => {
    put_link(sk, links[1], [Point(turned_end(177.0))])
  })
  assert_true(report.keeps_orientation() && report.failing.is_empty())
  assert_true(walked == Some(true) && sense(sk) > 0.0)
  let centre = v(-20.0, 20.0)
  let askew = (skew : Double) => {
    let turn = (180.0 + skew) * @values.TAU / 360.0
    let (s, c) = (@det.sin(turn), @det.cos(turn))
    [v(-20.0, 0.0), v(-20.0, 40.0)].map(at => {
      let d = at - centre
      centre + v(c * d.x - s * d.y, s * d.x + c * d.y)
    })
  }
  for to in [[v(-20.0, 0.0), turned_end(178.0)], askew(1.0), askew(-1.0)] {
    let (sk, report, walked) = followed_from(stored, sk => {
      for i, id in links {
        put_link(sk, id, [Point(to[i])])
      }
    })
    assert_true(report.keeps_orientation() && report.failing.is_empty())
    assert_true(walked is None && sense(sk) < 0.0)
    assert_true(sk.points[l1].pos.y > 9.0)
  }
}

///|
/// Where the linked corners cross over, the sides go through zero length and come back end for end: the only
/// solution, not a flip.
test "a rectangle between linked points that cross follows them" {
  let v = @values.vec2
  let stored = Sketch::new()
  let (p, q) = (v(0.0, 0.0), v(40.0, 20.0))
  let links = [p, q].map(at => follow_to(stored, [Point(at)]))
  let held = links.map(id => stored.link_points(id)[0])
  let corners = [p, v(q.x, p.y), q, v(p.x, q.y)].map(at => stored.add_point(at))
  let sides = Array::makei(4, i => {
    stored.add_line_pts(corners[i], corners[(i + 1) % 4])
  })
  hold(stored, [
    Coincident(p=corners[0], q=held[0]),
    Coincident(p=corners[2], q=held[1]),
    Horizontal(l=sides[0]),
    Perpendicular(a=sides[0], b=sides[1]),
    Parallel(a=sides[0], b=sides[2]),
    Parallel(a=sides[1], b=sides[3]),
  ])
  assert_true(stored.solve().ok())
  for
    move_ in [
      (p, v(25.0, 20.0)),
      (p, v(-30.0, 20.0)),
      (p, v(-40.0, 20.0)),
      (p, v(-500.0, 20.0)),
      (p, v(-0.001, 20.0)),
      (p, v(40.0, -20.0)),
      (p, v(-30.0, -20.0)),
      (v(50.0, 0.0), v(10.0, 20.0)),
      (v(100.0, 0.0), v(0.0, 20.0)),
      (v(-10.0, 0.0), v(-60.0, 20.0)),
    ] {
    let (p, q) = move_
    let sk = follow_links(stored, sk => {
      put_link(sk, links[0], [Point(p)])
      put_link(sk, links[1], [Point(q)])
    })
    for i, at in [p, v(q.x, p.y), q, v(p.x, q.y)] {
      assert_true(dist(sk.points[corners[i]].pos, at) < 1.0e-6)
    }
  }
}

///|
/// The point crossing the edge turns the dropped line end for end through zero length. Moved together with
/// the circle far away, which needs the walk to keep the tangent on its side, the walk gets there too.
test "a line dropped square from a linked point follows it across its edge" {
  let v = @values.vec2
  let circle = (y : Double) => ([Circle(v(0.0, y), 3.0)] : Array[LinkGeom])
  let sk = Sketch::new()
  let round = follow_to(sk, circle(0.0))
  let c = sk.link_curves(round)[0]
  let centre = sk.link_points(round)[0]
  let l = sk.add_line(v(-20.0, 3.0), v(20.0, 3.0))
  let (la, _) = line_ends(sk, l)
  hold(sk, [
    Horizontal(l~),
    Tangent(a=l, b=c),
    DistanceX(p=la, q=centre, value=20.0),
    Length(l~, value=40.0),
  ])
  let edge = follow_to(sk, follow_line((100.0, 0.0), (200.0, 0.0)))
  let g = sk.link_curves(edge)[0]
  let point = follow_to(sk, [Point(v(150.0, 30.0))])
  let r = sk.link_points(point)[0]
  let f = sk.add_point(v(150.0, 0.0))
  let e = sk.add_point(v(150.0, 30.0))
  let dropped = sk.add_line_pts(f, e)
  hold(sk, [
    PointOnCurve(p=f, c=g),
    Coincident(p=e, q=r),
    Perpendicular(a=dropped, b=g),
  ])
  assert_true(sk.solve().ok())
  let stored = sk.copy()
  for
    to in [
      (0.0, v(150.0, -30.0)),
      (0.0, v(170.0, -5.0)),
      (0.0, v(120.0, -300.0)),
      (100.0, v(150.0, -20.0)),
      (-100.0, v(150.0, -20.0)),
      (2000.0, v(150.0, -20.0)),
    ] {
    let (y, at) = to
    let place = (sk : Sketch) => {
      if y != 0.0 {
        sk.update_link(round, circle(y)) |> ignore
      }
      put_link(sk, point, [Point(at)])
    }
    let sk = follow_links(stored, place)
    assert_true(dist(sk.points[f].pos, v(at.x, 0.0)) < 1.0e-6)
    assert_true((sk.points[la].pos.y - (y + 3.0)).abs() < 1.0e-6)
    if y != 0.0 {
      let walked = stored.copy()
      place(walked)
      guard! walked.solve_after_link_move(stored, stored.driving_values())
        is Some(report)
      assert_true(report.keeps_orientation())
    }
  }
}

///|
/// Held 5 outside or inside a linked circle by the distance between circles one in the other.
test "a circle held from a linked circle keeps its side when that one grows" {
  let v = @values.vec2
  let border = (r : Double) => ([Circle(v(0.0, 0.0), r)] : Array[LinkGeom])
  for side in [1.0, -1.0] {
    let mut stored = Sketch::new()
    let link = follow_to(stored, border(25.0))
    let b = stored.link_curves(link)[0]
    let ring = stored.add_circle(v(0.0, 0.0), 25.0 + 5.0 * side)
    guard! (stored.curves[b].kind, stored.curves[ring].kind)
      is (Circle(c=bc, ..), Circle(c=rc, ..))
    hold(stored, [
      Coincident(p=bc, q=rc),
      CircleCircleDistance(a=ring, b~, value=5.0, circles=Nested, axis=Aligned),
    ])
    assert_true(stored.solve().ok())
    for r in [30.0, 25.0, 40.0, 20.0, 30.5, 10.5, 50.0] {
      let sk = follow_links(stored, sk => {
        sk.update_link(link, border(r)) |> ignore
      })
      guard! sk.curves[ring].kind is Circle(r=got, ..)
      assert_true((got - (r + 5.0 * side)).abs() < 1.0e-6)
      stored = sk
    }
  }
}
