// The solver's own tests that need only lines, circles and arcs and no
// continuation between dimension values, from `crates/sketch/src/tests.rs`.

///|
test "fully constrained rectangle" {
  let sk = @sketch.Sketch::new()
  let l = rect(sk, [v(0.3, -0.2), v(38.0, 1.0), v(41.0, 29.0), v(-1.0, 31.0)])
  let (a, _) = ends(sk, l[0])
  hold_all(sk, [
    Horizontal(l=l[0]),
    Horizontal(l=l[2]),
    Vertical(l=l[1]),
    Vertical(l=l[3]),
    Coincident(p=a, q=0),
  ])
  |> ignore
  sk.add_constraint(Length(l=l[0], value=40.0), param="d1") |> ignore
  sk.add_constraint(Length(l=l[1], value=30.0), param="d2") |> ignore
  let rep = solved(sk)
  assert_eq(rep.dof, 0)
  assert_true(rep.point_determined.all(d => d))
  let (p0, p1) = line_pts(sk, l[0])
  near2(p0, v(0.0, 0.0), 1.0e-7)
  near2(p1, v(40.0, 0.0), 1.0e-7)
  near2(line_pts(sk, l[1]).1, v(40.0, 30.0), 1.0e-7)
  // Change a dimension and re-solve.
  sk.constraints[5].set_value(55.0)
  solved(sk) |> ignore
  near2(line_pts(sk, l[0]).1, v(55.0, 0.0), 1.0e-7)
}

///|
test "equal circles tangent to parallel lines keep their freedom" {
  for length in [4.0, 40.0, 400.0, 4000.0] {
    let what = "\{length} mm"
    let sk = @sketch.Sketch::new()
    let start = sk.add_point(v(0.0, 0.0))
    let a = sk.add_line(v(0.0, 0.0), v(length, 0.0), a=start)
    let b = sk.add_line(v(0.0, 10.0), v(length, 10.5))
    let c = sk.add_circle(v(length * 0.25, 5.0), 4.8)
    let d = sk.add_circle(v(length * 0.75, 5.3), 4.5)
    hold_all(sk, [
      Fix(p=start),
      Parallel(a~, b~),
      Tangent(a=c, b=a),
      Tangent(a=c, b~),
      Tangent(a=d, b=a),
      Tangent(a=d, b~),
    ])
    |> ignore
    let before = solved(sk, what~)
    assert_eq(before.dof, 7, msg=what)
    let equal = sk.add_constraint(Equal(a=c, b=d))
    let after = solved(sk, what~)
    assert_eq(after.dof, before.dof, msg=what)
    assert_eq(after.redundant, [equal], msg=what)
    assert_eq(sk.determined_by(6), [1, 2, 3, 4, 5], msg=what)
  }
}

///|
test "under constrained reports dof" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(10.0, 1.0))
  sk.add_constraint(Horizontal(l~)) |> ignore
  let rep = solved(sk)
  assert_eq(rep.dof, 3)
  let (a, b) = line_pts(sk, l)
  near(a.y, b.y, 1.0e-9)
  // Minimal movement: the line moved by about half a unit each.
  near(a.y, 0.5, 0.05)
  near(b.y, 0.5, 0.05)
}

///|
/// A distance at its longest reads as fixing more than it does: the point slides
/// along its line while the line moves in, and what is dimensioned from the line
/// is not determined.
test "a distance at its longest leaves what hangs off it free" {
  fn build(q_at : @values.Vec2) -> (@sketch.Sketch, Int32) raise {
    let sk = @sketch.Sketch::new()
    let r = sk.add_line(v(q_at.x, -5.0), v(q_at.x, 5.0))
    let q = sk.add_point(q_at)
    let h = sk.add_line(v(0.0, 0.0), v(20.0, 0.0))
    let t = sk.add_point(v(q_at.x + 4.0, 0.0))
    let (h0, _) = ends(sk, h)
    hold_all(sk, [
      Coincident(p=h0, q=0),
      Horizontal(l=h),
      Vertical(l=r),
      PointOnCurve(p=q, c=r),
      Distance(p=0, q~, value=10.0),
      PointOnCurve(p=t, c=h),
      PointLineDistance(p=t, l=r, value=4.0),
    ])
    |> ignore
    (sk, t)
  }

  let (level, t) = build(v(10.0, 0.0))
  let at_longest = solved(level)
  let (slanted, _) = build(v(8.0, 6.0))
  let generic = solved(slanted)
  assert_eq(at_longest.dof, generic.dof)
  assert_false(generic.point_determined[t])
  assert_false(at_longest.point_determined[t])
}

///|
test "conflicting constraints fail and restore" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(10.0, 0.0))
  hold_all(sk, [Horizontal(l~), Vertical(l~), Length(l~, value=10.0)]) |> ignore
  let before = sk.copy()
  let rep = sk.solve()
  assert_eq(rep.status, Failed)
  assert_false(rep.failing.is_empty())
  assert_eq(sk.points, before.points)
}

///|
test "circles tangent equal concentric" {
  let sk = @sketch.Sketch::new()
  let c1 = sk.add_circle(v(0.0, 0.0), 5.0, c=0)
  let c2 = sk.add_circle(v(12.0, 1.0), 3.0)
  hold_all(sk, [
    Radius(c=c1, value=10.0),
    Equal(a=c1, b=c2),
    Tangent(a=c1, b=c2),
  ])
  |> ignore
  solved(sk) |> ignore
  near(radius(sk, c2), 10.0, 1.0e-7)
  near(len(center(sk, c2)), 20.0, 1.0e-7)
  let c3 = sk.add_circle(v(3.0, 3.0), 2.0)
  sk.add_constraint(Concentric(a=c3, b=c2)) |> ignore
  solved(sk) |> ignore
  near2(center(sk, c3), center(sk, c2), 1.0e-7)
}

///|
test "line tangent to circle and angles" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 10.0, c=0)
  let l = sk.add_line(v(-20.0, 12.0), v(20.0, 11.0))
  hold_all(sk, [Radius(c~, value=10.0), Tangent(a=l, b=c), Horizontal(l~)])
  |> ignore
  solved(sk) |> ignore
  near(line_pts(sk, l).0.y.abs(), 10.0, 1.0e-7)
  let m = sk.add_line(v(0.0, 0.0), v(10.0, 3.0), a=0)
  hold_all(sk, [
    Angle(a=l, b=m, value=PI / 6.0, flip=false),
    Length(l=m, value=8.0),
  ])
  |> ignore
  solved(sk) |> ignore
  let (p, q) = line_pts(sk, m)
  let (la, lb) = line_pts(sk, l)
  near(angle(q - p) - angle(lb - la), PI / 6.0, 1.0e-7)
  let n2 = sk.add_line(v(1.0, 1.0), v(2.0, 5.0))
  hold_all(sk, [Perpendicular(a=m, b=n2), Parallel(a=n2, b=n2)]) |> ignore
  solved(sk) |> ignore
  let (p2, q2) = line_pts(sk, n2)
  let a2 = angle(q2 - p2)
  assert_true(
    (a2 - (PI / 6.0 + HALF_PI)).abs() < 1.0e-6 ||
    (a2 - (PI / 6.0 - HALF_PI)).abs() < 1.0e-6,
    msg="\{a2}",
  )
}

///|
test "midpoint symmetry point on curve arc" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(-5.0, 0.0), v(5.0, 0.0))
  let p = sk.add_point(v(1.0, 1.0))
  let a = sk.add_arc(v(0.0, 0.0), v(4.0, 0.0), v(0.0, 4.0))
  let q = sk.add_point(v(3.0, 3.0))
  let s1 = sk.add_point(v(-2.0, 1.0))
  let s2 = sk.add_point(v(3.0, -1.5))
  let axis = sk.add_line(v(0.0, -10.0), v(0.0, 10.0))
  hold_all(sk, [
    Midpoint(p~, l~),
    Radius(c=a, value=6.0),
    PointOnCurve(p=q, c=a),
    Vertical(l=axis),
    Symmetric(p=s1, q=s2, l=axis),
  ])
  |> ignore
  solved(sk) |> ignore
  let (la, lb) = line_pts(sk, l)
  near2(at(sk, p), (la + lb).scale(0.5), 1.0e-7)
  near(radius(sk, a), 6.0, 1.0e-7)
  near(dist(at(sk, q), center(sk, a)), 6.0, 1.0e-7)
  let (ax, _) = line_pts(sk, axis)
  near(at(sk, s1).x + at(sk, s2).x, 2.0 * ax.x, 1.0e-7)
  near(at(sk, s1).y, at(sk, s2).y, 1.0e-7)
}

///|
test "hostile values rejected" {
  let sk = @sketch.Sketch::new()
  let nan = @double.not_a_number
  let inf = @double.infinity
  assert_true(refusal(() => sk.add_point(v(nan, 0.0))) is Some(_))
  assert_true(refusal(() => sk.add_circle(v(0.0, 0.0), -1.0)) is Some(_))
  assert_true(refusal(() => sk.add_circle(v(0.0, 0.0), inf)) is Some(_))
  refused(sk, Horizontal(l=99))
  refused(sk, Horizontal(l=-1))
  let c = sk.add_circle(v(0.0, 0.0), 1.0)
  refused(sk, Horizontal(l=c))
  refused(sk, Radius(c~, value=nan))
  refused(sk, Radius(c~, value=-2.0))
}

///|
/// Many independent rectangles: each is a component of its own. (The original
/// also bounds the time.)
test "large sketch solves" {
  let sk = @sketch.Sketch::new()
  for i in 0..<150 {
    let o = v(i.to_double() * 50.0, 0.0)
    let l = rect(sk, [o, o + v(40.0, 0.5), o + v(40.5, 30.0), o + v(-0.3, 30.2)])
    hold_all(sk, [
      Horizontal(l=l[0]),
      Horizontal(l=l[2]),
      Vertical(l=l[1]),
      Vertical(l=l[3]),
      Length(l=l[0], value=40.0),
      Length(l=l[1], value=30.0),
    ])
    |> ignore
  }
  assert_eq(solved(sk).dof, 300)
}

///|
/// Mirrored lines turned by an angle dimension keep their lengths. The original
/// also compares the times of 40 and 320 of them.
test "many line symmetries solve" {
  let sk = @sketch.Sketch::new()
  let axis = sk.add_line(v(0.0, 0.0), v(0.0, 1.0))
  let (a0, a1) = ends(sk, axis)
  hold_all(sk, [Fix(p=a0), Fix(p=a1)]) |> ignore
  let mirrored = []
  for i in 0..<40 {
    let y = 20.0 * i.to_double()
    let a = sk.add_line(v(-3.0, y), v(-3.0, y + 10.0))
    let b = sk.add_line(v(3.0, y), v(3.0, y + 10.0))
    mirrored.push(b)
    hold_all(sk, [
      Fix(p=ends(sk, a).0),
      Length(l=a, value=10.0),
      LineAngle(l=a, value=HALF_PI),
      SymmetricLines(a~, b~, l=axis),
    ])
    |> ignore
  }
  solved(sk) |> ignore
  let old = sk.driving_values()
  for c in sk.constraints {
    if c.kind is LineAngle(..) {
      c.set_value(deg(60.0))
    }
  }
  assert_true(sk.solve_after_value_edit(old).ok())
  for b in mirrored {
    let (p, q) = line_pts(sk, b)
    near(dist(p, q), 10.0, 1.0e-9)
  }
}

///|
test "long connected chain solves" {
  let sk = @sketch.Sketch::new()
  let mut prev = 0
  for i in 0..<300 {
    let p = sk.add_point(
      v((i + 1).to_double() * 10.0 + 0.3, if i % 2 == 0 { 0.4 } else { -0.2 }),
    )
    let l = sk.add_line_pts(prev, p)
    hold_all(sk, [Horizontal(l~), Length(l~, value=10.0)]) |> ignore
    prev = p
  }
  assert_eq(solved(sk).dof, 0)
}

///|
test "zero component dimensions keep independent rank" {
  for vertical in [false, true] {
    for value in [0.0, 0.5, 1.0] {
      let sk = @sketch.Sketch::new()
      let q = sk.add_point(if vertical { v(10.0, 3.0) } else { v(3.0, 10.0) })
      sk.add_constraint(
        if vertical {
          DistanceX(p=0, q~, value=10.0)
        } else {
          DistanceY(p=0, q~, value=10.0)
        },
      )
      |> ignore
      assert_eq(sk.solve().dof, 1)
      let id = sk.add_constraint(
        if vertical {
          DistanceY(p=0, q~, value~)
        } else {
          DistanceX(p=0, q~, value~)
        },
      )
      let report = solved(sk)
      assert_eq(report.dof, 0, msg="\{vertical}, \{value}")
      assert_false(report.redundant.contains(id))
      let ci = sk.constraints.length() - 1
      assert_eq(sk.constraints[ci].id, id)
      assert_true(sk.determined_by(ci).is_empty())
      near(sk.constraint_residual(ci).unwrap(), 0.0, 1.0e-6)
    }
  }
}

///|
/// A drag step that cannot succeed gives up once the iteration has stalled; a
/// solve whose report names the violated constraints iterates to the end.
test "a held solve that cannot succeed stops once it stalls" {
  let sk = @sketch.Sketch::new()
  let l = rect(sk, [v(-6.0, -20.0), v(23.5, -20.8), v(23.5, 0.0), v(-6.0, 0.0)])
  hold_all(sk, [
    Horizontal(l=l[0]),
    Horizontal(l=l[2]),
    Vertical(l=l[1]),
    Vertical(l=l[3]),
    Length(l=l[3], value=20.0),
    Perpendicular(a=l[2], b=l[3]),
  ])
  |> ignore
  let hold : @sketch.Hold = {
    points: sk.curves[l[1]].kind.point_ids(),
    radii: [],
  }
  let reference = positions(sk)
  fn iterations(analysis : @sketch.Analysis) -> Int32 raise {
    let moved = sk.copy()
    let rep = moved.solve_with(hold~, reference~, analysis~)
    assert_false(rep.ok())
    assert_eq(moved.points, sk.points)
    rep.iterations
  }

  let stalled = iterations(StatusOnly)
  assert_true(stalled < 100, msg="\{stalled} iterations")
  let full = iterations(Full)
  assert_true(full >= 500, msg="\{full} iterations")
}

///|
test "mirror axis does not drift when dimensioning mirrored geometry" {
  let sk = @sketch.Sketch::new()
  let axis = sk.add_line(v(50.0, 0.0), v(50.0, 100.0))
  let p = sk.add_point(v(25.0, 25.0))
  let q = sk.add_point(v(75.0, 25.0))
  hold_all(sk, [
    Symmetric(p~, q~, l=axis),
    Vertical(l=axis),
    PointLineDistance(p~, l=axis, value=25.0),
  ])
  |> ignore
  let before = line_pts(sk, axis)
  let t = sk.add_point(v(50.0, 100.0))
  sk.add_constraint(Distance(p~, q=t, value=10.0)) |> ignore
  sk.solve() |> ignore
  let after = line_pts(sk, axis)
  near2(after.0, before.0, 1.0e-6, what="axis moved")
  near2(after.1, before.1, 1.0e-6, what="axis moved")
}

///|
test "curves stop at the cap and circle radii are checked" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(10.0, 0.0))
  for r in [0.0, -1.0, @double.not_a_number, @double.infinity] {
    assert_true(
      refusal(() => sk.add_circle(v(0.0, 0.0), r, c=a)) is Some(_),
      msg="\{r}",
    )
  }
  let line = sk.curves[sk.add_line_pts(a, b)]
  let cap = @sketch.max_curves()
  for i in 1..<cap {
    sk.curves.push({ ..line, id: "filler\{i}", })
  }
  assert_eq(sk.curves.length(), cap)
  let points = sk.points.length()
  assert_true(refusal(() => sk.add_line_pts(a, b)) is Some(TooLarge))
  assert_true(
    refusal(() => sk.add_line(v(0.0, 5.0), v(5.0, 5.0))) is Some(TooLarge),
  )
  assert_true(
    refusal(() => sk.add_circle(v(0.0, 0.0), 1.0, c=a)) is Some(TooLarge),
  )
  assert_eq(sk.points.length(), points)
}

///|
/// The radius of an arc on the chord of its ends does not change, to first
/// order, as its centre leaves the chord. A radius dimension drives it all the
/// same.
test "a radius dimension on an exact half circle drives the sketch" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(20.0, 0.0))
  let (a, b) = ends(sk, l)
  let arc = sk.add_arc(v(10.0, 0.0), v(20.0, 0.0), v(0.0, 0.0))
  guard! sk.curves[arc].kind is Arc(c~, a=start, b=end)
  hold_all(sk, [
    Coincident(p=b, q=start),
    Coincident(p=a, q=end),
    Horizontal(l~),
    Length(l~, value=20.0),
  ])
  |> ignore
  // The half circle: the line's place and the centre's height are free.
  assert_eq(solved(sk).dof, 3)
  sk.add_constraint(Radius(c=arc, value=10.0)) |> ignore
  let rep = solved(sk)
  assert_eq(rep.dof, 2)
  assert_true(rep.redundant.is_empty())
  assert_eq(at(sk, c), v(10.0, 0.0))
  // Another radius moves the centre off the chord.
  sk.constraints[sk.constraints.length() - 1].set_value(12.0)
  assert_eq(solved(sk).dof, 2)
  near(radius(sk, arc), 12.0, 1.0e-7)
  assert_true(at(sk, c).y.abs() > 1.0e-6, msg="the centre stayed on the chord")
}

///|
/// LM stops once every residual is below its tolerance; the polish after it
/// leaves a line held perpendicular to a horizontal one exactly vertical.
test "a line perpendicular to an exact horizontal one is exactly vertical" {
  fn axis_end(off : Double, perpendicular : Bool) -> @values.Vec2 raise {
    let sk = @sketch.Sketch::new()
    let base = sk.add_line(v(0.0, 0.0), v(20.0, 0.0))
    let axis = sk.add_line(v(0.0, 0.0), v(0.0, -12.0))
    let (b0, b1) = ends(sk, base)
    let (a0, a1) = ends(sk, axis)
    let c0 = v(5.0 + off, -2.0 - off)
    let c1 = v(15.0 - off, -2.0 - off)
    let c2 = v(15.0 - off, -12.0 + off)
    let c3 = v(5.0 + off, -12.0 + off)
    let top = sk.add_line(c0, c1)
    let (top_start, top_end) = ends(sk, top)
    let right = sk.add_line(c1, c2, a=top_end)
    let bottom = sk.add_line(c2, c3, a=ends(sk, right).1)
    let (bottom_start, bottom_end) = ends(sk, bottom)
    let left = sk.add_line(c3, c0, a=bottom_end, b=top_start)
    hold_all(sk, [
      Coincident(p=b0, q=0),
      Coincident(p=a0, q=0),
      Horizontal(l=base),
      Distance(p=b0, q=b1, value=20.0),
      if perpendicular {
        Perpendicular(a=axis, b=base)
      } else {
        Vertical(l=axis)
      },
      Horizontal(l=top),
      Vertical(l=right),
      Horizontal(l=bottom),
      Vertical(l=left),
      PointLineDistance(p=top_start, l=axis, value=5.0),
      PointLineDistance(p=top_start, l=base, value=2.0),
      HorizontalPoints(p=bottom_end, q=a1),
      Equal(a=top, b=right),
      PointLineDistance(p=bottom_start, l=base, value=12.0),
    ])
    |> ignore
    assert_eq(solved(sk).dof, 0)
    at(sk, a1)
  }

  // Every residual below 64 units in the last place of the largest coordinate.
  let rounding = 12.0 * 20.0 * 64.0 * 2.220446049250313e-16
  for start in [(0.5, true), (0.5, false), (0.0, true)] {
    let end = axis_end(start.0, start.1)
    near(end.x, 0.0, rounding, what="x")
    near(end.y, -12.0, rounding, what="y")
  }
}

///|
/// The middle of an arc is halfway along it, not the middle of its chord.
test "a point at the middle of an arc sits halfway along it" {
  for turn in [(v(0.0, 10.0), 45.0), (v(0.0, -10.0), 135.0)] {
    let (end, middle) = turn
    let sk = @sketch.Sketch::new()
    let arc = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), end)
    sk.curves[arc].fixed = true
    let p = sk.add_point(v(3.0, 1.0))
    sk.add_constraint(Midpoint(p~, l=arc)) |> ignore
    let rep = solved(sk)
    near2(at(sk, p), from_angle(deg(middle)).scale(10.0), 1.0e-6)
    assert_true(rep.point_determined[p])
    assert_eq(rep.dof, 0)
  }
}

///|
test "a point at the middle of an arc follows its radius" {
  let sk = @sketch.Sketch::new()
  let arc = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(0.0, 10.0))
  let p = sk.add_point(v(7.0, 7.0))
  hold_all(sk, [Midpoint(p~, l=arc), Radius(c=arc, value=20.0)]) |> ignore
  solved(sk) |> ignore
  guard! sk.curves[arc].kind is Arc(c~, a~, b~)
  let centre = at(sk, c)
  let from = angle(at(sk, a) - centre)
  near(dist(centre, at(sk, a)), 20.0, 1.0e-6)
  let mut sweep = angle(at(sk, b) - centre) - from
  while sweep <= 0.0 {
    sweep += 2.0 * PI
  }
  near2(at(sk, p), centre + from_angle(from + sweep / 2.0).scale(20.0), 1.0e-5)
}

///|
test "a status only solve places the geometry as a full one" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(10.0, 3.0), a=0)
  sk.add_constraint(LineAngle(l~, value=0.5)) |> ignore
  let quick = sk.copy()
  let full = solved(sk)
  let status = quick.solve_with(analysis=StatusOnly)
  assert_true(status.ok())
  assert_eq(quick.points, sk.points)
  assert_eq(quick.curves, sk.curves)
  assert_eq(full.dof, 1)
  assert_eq(status.dof, 0)
  assert_true(status.point_determined.is_empty())
  assert_true(status.curve_determined.is_empty())
}

///|
test "signed dimensions validate kinds and values" {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 0.0), v(10.0, 10.0), a=0)
  refused(sk, ArcSweep(c=l, value=1.0))
  refused(sk, LineAngle(l~, value=@double.not_a_number))
  sk.add_constraint(LineAngle(l~, value=-PI / 4.0)) |> ignore
  solved(sk) |> ignore
  let (a, b) = line_pts(sk, l)
  near(angle(b - a), -PI / 4.0, 1.0e-7)
}

///|
/// 10,000 chained points are 20,000 unknowns in one component: the solve fails
/// instead of asking for the memory.
test "components too large to solve fail instead of allocating" {
  let sk = @sketch.Sketch::new()
  let mut previous = 0
  for i in 1..<10000 {
    let p = sk.add_point(v(0.001 * i.to_double(), 0.0))
    sk.constraints.push(
      @sketch.Constraint::of("k\{i}", Coincident(p=previous, q=p)),
    )
    previous = p
  }
  let before = sk.copy()
  let report = sk.solve()
  assert_eq(report.status, Failed)
  assert_eq(report.oversized, Some(19998))
  assert_eq(sk.points, before.points)
}

///|
test "many small components still solve" {
  let sk = @sketch.Sketch::new()
  for i in 0..<200 {
    let a = sk.add_point(v(i.to_double(), 0.0))
    let b = sk.add_point(v(i.to_double(), 5.0))
    sk.add_constraint(Vertical(l=sk.add_line_pts(a, b))) |> ignore
  }
  solved(sk) |> ignore
}
