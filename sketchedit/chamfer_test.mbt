// Chamfers, ported from `crates/engine/src/cmd/sketch_modify_tests.rs` and
// `sketch_corner_tests.rs`.

///|
fn cut_all(
  sk : @sketch.Sketch,
  corners : Array[@sketchedit.Corner],
  d : Double,
  second : @sketchedit.Second,
) -> @sketchedit.Cornered raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.chamfer(sk, corners, d, second~)
  })
  assert_true(report.ok())
  out
}

///|
fn refused_cut(
  sk : @sketch.Sketch,
  corners : Array[@sketchedit.Corner],
  d : Double,
  second : @sketchedit.Second,
) -> String raise {
  why(sk, sk => ignore(@sketchedit.chamfer(sk, corners, d, second~)))
}

///|
let every_corner : Array[@sketchedit.Corner] = [
  At("l1.start"),
  At("l1.end"),
  At("l2.end"),
  At("l3.end"),
]

///|
test "chamfers_cut_several_corners" {
  for
    case in (
      [
        (4.0, Equal, 8.0, 12.5),
        (2.0, Distance(6.0), 6.0, 15.0),
        (3.0, Angle(45.0), 4.5, 12.5),
      ] : Array[(Double, @sketchedit.Second, Double, Double)]) {
    let (d, second, cut, cut_at_5) = case
    let sk = @sketch.Sketch::new()
    let l = rectangle(sk, v(0.0, 0.0), v(40.0, 30.0))
    ignore(hold(sk, Coincident(p=ends(sk, l[0]).0, q=0)))
    ignore(hold(sk, Length(l=l[0], value=40.0)))
    ignore(hold(sk, Length(l=l[1], value=30.0)))
    let f = cut_all(sk, every_corner, d, second)
    assert_eq((f.curves.length(), f.dimensions.length()), (4, 8))
    assert_eq(sk.curves.length(), 8)
    assert_eq(dof(sk), 0)
    assert_true(close(areas(sk)[0], 1200.0 - 4.0 * cut))
    // The first distance of every corner is one parameter in the original; for an equal chamfer
    // both are.
    let mut firsts = f.dimensions
    if second != Equal {
      firsts = []
      for i, id in f.dimensions {
        if i % 2 == 0 {
          firsts.push(id)
        }
      }
    }
    drive(sk, firsts, 5.0)
    assert_true(close(areas(sk)[0], 1200.0 - 4.0 * cut_at_5))
  }
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(40.0, 30.0)))
  ignore(cut_all(sk, [Between("l1", "l2"), At("l3.end")], 4.0, Equal))
  assert_true(close(areas(sk)[0], 1200.0 - 16.0))
  // Two lines that do not meet yet, beside a corner they already make.
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(0.0, 0.0), v(10.0, 0.0))
  let b = line(sk, v(20.0, 5.0), v(20.0, 20.0))
  ignore(sk.add_line_pts(ends(sk, b).1, sk.add_point(v(0.0, 20.0))))
  assert_eq(
    refused_cut(sk, [between(sk, a, b), At("l1.end")], 4.0, Equal),
    "a corner is listed twice",
  )
  let f = cut_all(sk, [between(sk, a, b), At("l2.end")], 4.0, Equal)
  assert_eq(f.curves.length(), 2)
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(40.0, 30.0)))
  assert_true(refused_cut(sk, every_corner, 20.0, Equal).contains("too large"))
  assert_eq(
    refused_cut(sk, [At("l1.end"), At("l2.start")], 4.0, Equal),
    "a corner is listed twice",
  )
  ignore(refused_cut(sk, [], 1.0, Equal))
}

///|
test "chamfers_keep_input_dimensions" {
  for fixed in [false, true] {
    for
      case in (
        [
          (Equal, 3.0, 5.0, 12.5),
          (Distance(4.0), 4.0, 6.0, 15.0),
          (Angle(30.0), PI / 6.0, PI / 4.0, 12.5),
        ] : Array[(@sketchedit.Second, Double, Double, Double)]) {
      let (second, value, edit, cut) = case
      let sk = @sketch.Sketch::new()
      let l = rectangle(sk, v(0.0, 0.0), v(30.0, 20.0))
      ignore(hold(sk, Coincident(p=ends(sk, l[0]).0, q=0)))
      if fixed {
        ignore(hold(sk, Length(l=l[0], value=30.0)))
        ignore(hold(sk, Length(l=l[1], value=20.0)))
      }
      let f = cut_all(sk, [Between("l1", "l2")], 3.0, second)
      assert_eq(dof(sk), if fixed { 0 } else { 2 })
      guard! f.dimensions is [one, two]
      let of = id => {
        sk.constraints
        .filter(c => c.id == id)
        .get(0)
        .bind(c => c.kind.value())
        .unwrap_or(-1.0)
      }
      assert_true(close(of(one), 3.0) && close(of(two), value))
      if fixed {
        if second == Equal {
          drive(sk, [one, two], 5.0)
        } else {
          drive(sk, [one], 5.0)
          drive(sk, [two], edit)
        }
        assert_true(close(areas(sk)[0], 600.0 - cut))
      }
    }
  }
}

///|
test "chamfer_angle_dimensions_follow_line_directions" {
  let c = v(10.0, 10.0)
  let half = (3.0 : Double).sqrt() / 2.0
  // The other line's direction, and the angle between the two.
  let ways = [
    (v(0.5, half), PI / 3.0),
    (v(0.0, 1.0), PI / 2.0),
    (v(-0.5, half), 2.0 * PI / 3.0),
  ]
  for way in ways {
    for below in [false, true] {
      for turn in 0..<8 {
        let u = v(1.0, 0.0)
        let w = if below { v(way.0.x, -way.0.y) } else { way.0 }
        let sk = @sketch.Sketch::new()
        let draw = (far, back) => {
          if back {
            line(sk, far, c)
          } else {
            line(sk, c, far)
          }
        }
        let a = draw(c + u.scale(30.0), turn % 2 == 1)
        let b = draw(c + w.scale(30.0), turn / 2 % 2 == 1)
        for l in [a, b] {
          let (p, q) = ends(sk, l)
          ignore(hold(sk, Fix(p~)))
          ignore(hold(sk, Fix(p=q)))
        }
        let swap = turn / 4 == 1
        let (a, b, u, w) = if swap { (b, a, w, u) } else { (a, b, u, w) }
        let f = cut_all(sk, [between(sk, a, b)], 3.0, Angle(30.0))
        assert_eq(dof(sk), 0)
        guard! f.dimensions is [distance, angle]
        for size in [(3.0, 30.0), (5.0, 40.0)] {
          let (d, degrees) = size
          let turn = degrees * PI / 180.0
          drive(sk, [distance], d)
          drive(sk, [angle], turn)
          let (p, q) = places(sk, index(sk, f.curves[0]))
          let sin = (x : Double) => @geom.from_angle(x).y
          let second = d * sin(turn) / sin(PI - way.1 - turn)
          assert_true(near(p, c + u.scale(d)))
          assert_true(near(q, c + w.scale(second)))
        }
      }
    }
  }
}

///|
test "a_chamfer_where_two_lines_lie_in_line_is_refused" {
  for far in [10.0, 30.0] {
    let sk = @sketch.Sketch::new()
    let a = line(sk, v(0.0, 0.0), v(0.0, 20.0))
    let b = line(sk, v(0.0, far), v(0.0, 20.0))
    ignore(hold(sk, Coincident(p=ends(sk, a).1, q=ends(sk, b).1)))
    let corner = between(sk, a, b)
    assert_eq(refused_cut(sk, [corner], 2.0, Equal), "the lines are parallel")
    assert_eq(refused_round(sk, corner, 2.0), "the lines are parallel")
  }
}

///|
test "a_chamfer_distance_of_zero_or_less_is_refused_as_not_positive" {
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(10.0, 10.0)))
  for
    case in (
      [
        (0.0, Equal, "distance"),
        (-1.0, Equal, "distance"),
        (0.0, Distance(2.0), "distance"),
        (2.0, Distance(0.0), "distance2"),
        (2.0, Distance(-3.0), "distance2"),
        (0.0, Angle(45.0), "distance"),
      ] : Array[(Double, @sketchedit.Second, String)]) {
    assert_eq(
      refused_cut(sk, [At("l1.end")], case.0, case.1),
      "`\{case.2}` must be positive",
    )
  }
  assert_eq(
    refused_cut(sk, [At("l1.end")], 25.0, Equal),
    "too large for these lines",
  )
}

///|
test "a_chamfer_cuts_a_corner_of_two_arcs_and_keeps_arc_dimensions_whole" {
  // The circles through (90, 0), (95, -5), (100, 0) and (100, 0), (105, 2), (110, 0): the second
  // is centred at (105, y) with 25 + y² = (2 - y)², so y = -5.25.
  let sk = @sketch.Sketch::new()
  let a = sk.add_arc(v(95.0, 0.0), v(90.0, 0.0), v(100.0, 0.0))
  let b = sk.add_arc(
    v(105.0, -5.25),
    v(110.0, 0.0),
    v(100.0, 0.0),
    b=ends(sk, a).1,
  )
  let corner = v(100.0, 0.0)
  let f = cut_all(sk, [between(sk, a, b)], 2.0, Distance(3.0))
  let (p, q) = places(sk, index(sk, f.curves[0]))
  assert_true((p.dist(corner) - 2.0).abs() < 1.0e-9)
  assert_true((q.dist(corner) - 3.0).abs() < 1.0e-9)
  assert_true((p.dist(v(95.0, 0.0)) - 5.0).abs() < 1.0e-9)
  assert_true((q.dist(v(105.0, -5.25)) - 7.25).abs() < 1.0e-9)
  assert_true(near(places(sk, a).1, p) && near(places(sk, b).1, q))
  assert_eq(count_at(sk, corner), 0)
  assert_true(f.dimensions.is_empty())
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 20.0), v(0.0, 10.0))
  let a = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0), b=ends(sk, l).1)
  ignore(hold(sk, ArcLength(c=a, value=PI * 5.0)))
  assert_true(
    refused_cut(sk, [between(sk, l, a)], 2.0, Equal).contains(
      "measures how far `a1` runs",
    ),
  )
}

///|
test "chamfer_two_lines_drawn_to_meet_at_a_point" {
  let sk = @sketch.Sketch::new()
  let a = line(sk, v(0.0, 0.0), v(40.0, 0.0))
  let b = line(sk, v(40.0, 0.0), v(40.0, 30.0))
  ignore(hold(sk, Coincident(p=ends(sk, b).0, q=ends(sk, a).1)))
  let f = cut_all(sk, [At("l1.end")], 5.0, Equal)
  let (p, q) = places(sk, index(sk, f.curves[0]))
  assert_true(near(p, v(35.0, 0.0)) && near(q, v(40.0, 5.0)))
}

///|
test "a_chamfer_reaches_the_corner_symmetric_to_the_one_it_cuts" {
  let sk = @sketch.Sketch::new()
  let l = symmetric_plate(sk)
  let f = cut_all(sk, [At("l1.start")], 5.0, Equal)
  assert_eq((f.curves.length(), f.virtual_corners.length()), (2, 2))
  let (a, b) = places(sk, l[0])
  assert_true(near(a, v(-15.0, 0.0)) && near(b, v(15.0, 0.0)))
  assert_true(near(places(sk, l[1]).0, v(20.0, 5.0)))
  assert_true(near(places(sk, l[3]).1, v(-20.0, 5.0)))
  let area = areas(sk)
  assert_true(area.length() == 1 && close(area[0], 775.0))
}
