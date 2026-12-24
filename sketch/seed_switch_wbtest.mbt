// Tests that turn the constructive seed off, or read what it constructed or how
// much the numerical solve worked, from `crates/sketch/src/tests.rs`,
// `continuation_tests.rs`, `circle_edge_tests.rs` and `line_circle_tests.rs`.

///|
fn assert_solved(rep : SolveReport, what~ : String = "") -> Unit raise {
  assert_true(rep.ok(), msg="\{what}: \{show(rep)}")
}

///|
/// Set the value of constraint `k` and solve from the values before.
fn edit_value(sk : Sketch, k : Int32, value : Double) -> SolveReport {
  let old = sk.driving_values()
  sk.constraints[k].set_value(value)
  sk.solve_after_value_edit(old)
}

///|
test "zero distance matches coincident" {
  for on in [false, true] {
    for fixed in [false, true] {
      for value in [0.0, 1.0e-12] {
        let sk = Sketch::new()
        let p = if fixed { 0 } else { sk.add_point(v(2.0, 3.0)) }
        let q = sk.add_point(sk.points[p].pos)
        let equivalent = sk.copy()
        let id = sk.add_constraint(Distance(p~, q~, value~))
        equivalent.add_constraint(Coincident(p~, q~)) |> ignore
        let report = seeded(on, () => sk.solve())
        let expected = seeded(on, () => equivalent.solve())
        assert_solved(report)
        assert_solved(expected)
        assert_eq(report.dof, if fixed { 0 } else { 2 })
        assert_eq(report.dof, expected.dof)
        assert_eq(report.point_determined, expected.point_determined)
        assert_false(report.redundant.contains(id))
        assert_true(sk.determined_by(0).is_empty())
        assert_true(sk.points[q].pos.dist(equivalent.points[q].pos) < 1.0e-8)
        sk.add_constraint(Coincident(p~, q~)) |> ignore
        let again = seeded(on, () => sk.solve())
        assert_eq(again.redundant.length(), 1)
        assert_eq(sk.determined_by(1), [0])
      }
    }
  }
}

///|
test "zero distance to line matches point on line" {
  for on in [false, true] {
    for value in [0.0, 1.0e-12] {
      for start in [v(2.0, 2.0), v(3.0, 1.0)] {
        let sk = Sketch::new()
        let l = sk.add_line(v(1.0, 1.0), v(4.0, 4.0))
        sk.curves[l].fixed = true
        let p = sk.add_point(start)
        let equivalent = sk.copy()
        let id = sk.add_constraint(PointLineDistance(p~, l~, value~))
        equivalent.add_constraint(PointOnCurve(p~, c=l)) |> ignore
        let report = seeded(on, () => sk.solve())
        let expected = seeded(on, () => equivalent.solve())
        assert_solved(report)
        assert_solved(expected)
        assert_eq(report.dof, 1)
        assert_eq(report.dof, expected.dof)
        assert_eq(report.point_determined, expected.point_determined)
        assert_false(report.redundant.contains(id))
        assert_true(sk.determined_by(0).is_empty())
        assert_true(sk.points[p].pos.dist(equivalent.points[p].pos) < 1.0e-8)
        sk.add_constraint(PointOnCurve(p~, c=l)) |> ignore
        let again = seeded(on, () => sk.solve())
        assert_eq(again.redundant.length(), 1)
        assert_eq(sk.determined_by(1), [0])
      }
    }
  }
}

///|
test "zero distance edits preserve dimension rank" {
  let slant = v(1.0, -1.0).over(2.0.sqrt())
  for on in [false, true] {
    for point_line in [false, true] {
      for which, direction in [v(1.0, 0.0), v(0.0, 1.0), slant] {
        let sk = Sketch::new()
        let p = sk.add_point(direction.scale(5.0))
        let kind : ConstraintKind = if point_line {
          let along = direction.perp().scale(10.0)
          let l = sk.add_line(along.scale(-1.0), along)
          sk.curves[l].fixed = true
          PointLineDistance(p~, l~, value=5.0)
        } else {
          Distance(p=0, q=p, value=5.0)
        }
        let id = sk.add_constraint(kind)
        sk.add_constraint(
          match which {
            0 => HorizontalPoints(p=0, q=p)
            1 => VerticalPoints(p=0, q=p)
            _ => {
              let l = sk.add_line(direction.scale(-10.0), direction.scale(10.0))
              sk.curves[l].fixed = true
              PointOnCurve(p~, c=l)
            }
          },
        )
        |> ignore
        for value in [5.0, 0.0, 5.0] {
          let what = "\{on} \{point_line} \{which} \{value}"
          let report = seeded(on, () => edit_value(sk, 0, value))
          assert_solved(report, what~)
          assert_eq(report.dof, 0, msg=what)
          assert_true(report.point_determined[p])
          assert_false(report.redundant.contains(id))
          assert_true(sk.determined_by(0).is_empty())
          assert_true(sk.constraint_residual(0).unwrap_or(1.0) < 1.0e-6)
          assert_true((sk.points[p].pos.len() - value).abs() < 1.0e-6, msg=what)
        }
      }
    }
  }
}

///|
/// A horizontal or vertical distance edited from 0 to a positive value moves the
/// point off the axis again, on the side the dimension measures towards.
test "component distance edited from zero opens again" {
  for on in [false, true] {
    for vertical in [false, true] {
      let sk = Sketch::new()
      let q = sk.add_point(v(3.0, 4.0))
      let dx : ConstraintKind = DistanceX(p=0, q~, value=3.0)
      let dy : ConstraintKind = DistanceY(p=0, q~, value=4.0)
      let id = sk.add_constraint(if vertical { dy } else { dx })
      sk.add_constraint(if vertical { dx } else { dy }) |> ignore
      let edited = sk.constraints.length() - 2
      for value in [0.0, 0.5, 0.0, 3.0] {
        let what = "\{on} \{vertical} \{value}"
        let report = seeded(on, () => edit_value(sk, edited, value))
        assert_solved(report, what~)
        assert_eq(report.dof, 0, msg=what)
        assert_false(report.redundant.contains(id))
        assert_true(sk.constraint_residual(edited).unwrap_or(1.0) < 1.0e-6)
        let p = sk.points[q].pos
        assert_true(
          ((if vertical { p.y } else { p.x }) - value).abs() < 1.0e-6,
          msg=what,
        )
      }
    }
  }
}

///|
/// A length of zero holds the line's two ends together.
test "zero length keeps the line constrained" {
  for on in [false, true] {
    let sk = Sketch::new()
    let a = sk.add_point(v(0.0, 0.0))
    let b = sk.add_point(v(10.0, 0.0))
    let l = sk.add_line_pts(a, b)
    sk.add_constraint(Fix(p=a)) |> ignore
    let id = sk.add_constraint(Length(l~, value=0.0))
    let report = seeded(on, () => sk.solve())
    assert_solved(report)
    assert_eq(report.dof, 0)
    assert_false(report.redundant.contains(id))
    assert_true(sk.points[b].pos.dist(v(0.0, 0.0)) < 1.0e-6)
  }
}

///|
test "cancelled solve stops and restores" {
  fn build() -> Sketch raise {
    let sk = Sketch::new()
    let ps = add_points(sk, [
      v(0.3, -0.2),
      v(38.0, 1.0),
      v(41.0, 29.0),
      v(-1.0, 31.0),
    ])
    let l = []
    for i in 0..<4 {
      l.push(sk.add_line_pts(ps[i], ps[(i + 1) % 4]))
    }
    hold_all(sk, [
      Horizontal(l=l[0]),
      Horizontal(l=l[2]),
      Vertical(l=l[1]),
      Vertical(l=l[3]),
      Length(l=l[0], value=40.0),
      Length(l=l[1], value=30.0),
    ])
    sk
  }

  let token = CancelToken::new()
  token.cancel()
  let sk = build()
  let before = sk.copy()
  let rep = seeded(false, () => within(token, () => sk.solve()))
  assert_eq(rep.status, Failed)
  assert_eq(rep.iterations, 0)
  assert_eq(sk.points, before.points)
  let sk = build()
  let rep = seeded(false, () => sk.solve())
  assert_solved(rep)
  assert_true(rep.iterations > 0)
}

///|
/// Cancelled at a fixed point of its work, a solve stops there with its geometry
/// as it was.
test "cancel stops a solve part way" {
  let sk = Sketch::new()
  let mut prev = 0
  let mut last = 0
  for i in 0..<400 {
    let p = sk.add_point(
      v((i + 1).to_double() * 10.0 + 0.3, if i % 2 == 0 { 0.4 } else { -0.2 }),
    )
    last = sk.add_line_pts(prev, p)
    hold_all(sk, [Horizontal(l=last), Length(l=last, value=10.0)])
    prev = p
  }
  hold(sk, Vertical(l=last)) |> ignore
  let free = seeded(false, () => sk.copy().solve())
  assert_true(free.iterations > 2, msg="\{free.iterations}")
  let before = sk.copy()
  let token = CancelToken::after_polls(2000)
  let rep = seeded(false, () => within(token, () => sk.solve()))
  assert_eq(rep.status, Failed)
  assert_true(
    rep.iterations < free.iterations,
    msg="\{rep.iterations} iterations cancelled, \{free.iterations} not",
  )
  assert_eq(sk.points, before.points)
}

///|
/// One value edit on a large chained linkage (20 copies 60 mm apart, the first
/// fixed, each joined to the one before by two distances) does a bounded amount of
/// numerical work, and either solves keeping its orientation or is refused with
/// the geometry unchanged.
test "a value edit on a large sketch spends a bounded amount of solver work" {
  let sk = Sketch::new()
  let mut prev : Array[Int32] = []
  for i in 0..<20 {
    let row = add_points(
      sk,
      linkage_true.map(p => v(p.0 + 60.0 * i.to_double(), p.1)),
    )
    if i == 0 {
      hold(sk, Fix(p=row[0])) |> ignore
    }
    let l = sk.add_line_pts(row[0], row[1])
    hold(sk, Horizontal(l~)) |> ignore
    if i > 0 {
      dimension(sk, [(prev[1], row[0], 1.0), (prev[4], row[3], 1.0)])
    }
    dimension(sk, linkage_pairs.map(p => (row[p.0], row[p.1], 1.0)))
    prev = row
  }
  let old = sk.driving_values()
  assert_solved(sk.copy().solve())
  let new = [54.0, 59.0, 72.0, 31.0, 78.0, 76.0, 33.0, 61.0, 82.0]
  let n = sk.constraints.length()
  for j, d in new {
    sk.constraints[n - 9 + j].set_value(d)
  }
  let before = current_points(sk)
  lm_work.val = 0L
  let report = sk.solve_edited(old, Full, None, 4_000_000_000L)
  // About twice what it takes in the original.
  assert_true(lm_work.val <= 250_000L, msg="work \{lm_work.val}")
  assert_true(sk.points.all(p => p.pos.is_finite()))
  assert_true(
    report.keeps_orientation() || (!report.ok() && current_points(sk) == before),
    msg=show(report),
  )
}

///|
/// A circle of radius `r` at `centre`, its radius set by a dimension; the circle
/// and its centre point.
fn dimensioned_circle(
  sk : Sketch,
  centre : @values.Vec2,
  r : Double,
  fixed : Bool,
) -> (Int32, Int32) raise {
  let c = sk.add_circle(centre, r)
  let ci = centre_of(sk, c)
  hold(sk, Radius(c~, value=r)) |> ignore
  if fixed {
    hold(sk, Fix(p=ci)) |> ignore
  }
  (c, ci)
}

///|
fn assert_seeded_at(sk : Sketch, p : Int32, want : @values.Vec2) -> Unit raise {
  let out = seed_of(sk)
  assert_true(
    out.placed_by[p] is Some(how) && how.anchors(),
    msg=show(out.placed_by[p]),
  )
  assert_true(
    out.pos[p] is Some(at) && at.dist(want) < 1.0e-9,
    msg=show(out.pos[p]),
  )
}

///|
/// With a radius known and the other coordinate set, the seed places the point or
/// the centre exactly, before the numerical solve runs.
test "the seed places points and circles at a distance from an edge" {
  // The point 5 right of the centre and 8 from the edge: 13 from the centre, so 12
  // above it.
  let sk = Sketch::new()
  let (c, ci) = dimensioned_circle(sk, v(20.0, 15.0), 5.0, true)
  let p = sk.add_point(v(24.0, 26.0))
  hold_all(sk, [
    DistanceX(p=ci, q=p, value=5.0),
    PointCircleDistance(
      p~,
      c~,
      value=8.0,
      inside=false,
      far=false,
      axis=Aligned,
    ),
  ])
  assert_seeded_at(sk, p, v(25.0, 27.0))
  let rep = solve_both(sk)
  assert_true(rep.ok() && rep.dof == 0, msg=show(rep))
  assert_true(sk.points[p].pos.dist(v(25.0, 27.0)) < 1.0e-9)
  // Circles apart by 4, radii 5 and 3: the free centre 12 along the level line.
  let sk = Sketch::new()
  let (a, ca) = dimensioned_circle(sk, v(0.0, 0.0), 5.0, true)
  let (b, cb) = dimensioned_circle(sk, v(20.0, 0.0), 3.0, false)
  hold_all(sk, [
    HorizontalPoints(p=ca, q=cb),
    CircleCircleDistance(a~, b~, value=4.0, circles=Apart, axis=Aligned),
  ])
  assert_seeded_at(sk, cb, v(12.0, 0.0))
}

///|
/// 17 along x from the circle's far edge at x = 15, at the 40 the other dimension
/// gives it.
test "the seed places a point along x from the far edge" {
  let sk = Sketch::new()
  let (c, ci) = dimensioned_circle(sk, v(20.0, 15.0), 5.0, true)
  let p = sk.add_point(v(30.0, 41.0))
  hold_all(sk, [
    DistanceY(p=ci, q=p, value=25.0),
    PointCircleDistance(
      p~,
      c~,
      value=17.0,
      inside=false,
      far=true,
      axis=Horizontal,
    ),
  ])
  assert_seeded_at(sk, p, v(32.0, 40.0))
  let rep = solve_both(sk)
  assert_true(rep.ok() && rep.dof == 0, msg=show(rep))
}

///|
/// With the centre's x set too, the seed places the centre exactly: its offset
/// line from the dimension crosses the line of its x.
test "the seed places a circle at a distance from a line" {
  for
    case in [
      (v(20.0, 15.0), false, 7.0, v(20.0, 12.0)),
      (v(20.0, 3.0), true, 4.0, v(20.0, 1.0)),
    ] {
    let (drawn, inside, value, want) = case
    let sk = Sketch::new()
    let l = sk.add_line(v(0.0, 0.0), v(40.0, 0.0))
    let (a, b) = ends_of(sk, l)
    hold_all(sk, [Fix(p=a), Fix(p=b)])
    let (c, ci) = dimensioned_circle(sk, drawn, 5.0, false)
    hold_all(sk, [
      DistanceX(p=a, q=ci, value=20.0),
      LineCircleDistance(l~, c~, value~, inside~, far=false),
    ])
    assert_seeded_at(sk, ci, want)
    let rep = solve_both(sk)
    assert_true(rep.ok() && rep.dof == 0, msg=show(rep))
    assert_true(sk.points[ci].pos.dist(want) < 1.0e-9)
  }
}
