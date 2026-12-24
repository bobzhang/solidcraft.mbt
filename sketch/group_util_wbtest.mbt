// Shared by the tests of groups. As in the original's tests, `solve_group`
// repeats each solve of a sketch with groups with every member kept in the solve,
// and holds the outcome to be the same.

///|
fn vec(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn unit_at(a : Double) -> @values.Vec2 {
  vec(@det.cos(a), @det.sin(a))
}

///|
fn line_ends(sk : Sketch, l : Int32) -> (Int32, Int32) raise {
  match sk.curves[l].kind {
    Line(a~, b~) => (a, b)
    _ => fail("curve \{l} is no line")
  }
}

///|
fn line_at(sk : Sketch, l : Int32) -> (@values.Vec2, @values.Vec2) raise {
  let (a, b) = line_ends(sk, l)
  (sk.points[a].pos, sk.points[b].pos)
}

///|
fn line_length(sk : Sketch, l : Int32) -> Double raise {
  let (a, b) = line_at(sk, l)
  a.dist(b)
}

///|
fn point_named(sk : Sketch, id : String) -> Int32 raise {
  sk.point_index(id).unwrap_or_error(Failure("no point \{id}"))
}

///|
fn curve_named(sk : Sketch, id : String) -> Int32 raise {
  sk.curve_index(id).unwrap_or_error(Failure("no curve \{id}"))
}

///|
fn radius_now(sk : Sketch, c : Int32) -> Double raise {
  sk.radius(c).unwrap_or_error(Failure("curve \{c} has no radius"))
}

///|
fn is_near(a : Double, b : Double, tol : Double) -> Unit raise {
  assert_true((a - b).abs() < tol, msg="\{a} should be \{b}")
}

///|
fn is_at(
  a : @values.Vec2,
  b : @values.Vec2,
  tol : Double,
  what~ : String = "",
) -> Unit raise {
  assert_true(
    a.dist(b) < tol,
    msg="\{what}: (\{a.x}, \{a.y}) should be (\{b.x}, \{b.y})",
  )
}

///|
/// A rectangle of four lines sharing corner points.
fn corners_rect(
  sk : Sketch,
  p : Array[@values.Vec2],
) -> Array[Int32] raise SketchError {
  let c = p.map(at => sk.add_point(at))
  [
    sk.add_line_pts(c[0], c[1]),
    sk.add_line_pts(c[1], c[2]),
    sk.add_line_pts(c[2], c[3]),
    sk.add_line_pts(c[3], c[0]),
  ]
}

///|
/// A 40 × 20 rectangle at (10, 5) held by horizontals, verticals and two lengths,
/// and a circle of radius 5 at its centre: the sides and the circle.
fn group_profile(sk : Sketch) -> (Array[Int32], Int32) raise SketchError {
  let l = corners_rect(sk, [
    vec(10.0, 5.0),
    vec(50.0, 5.0),
    vec(50.0, 25.0),
    vec(10.0, 25.0),
  ])
  sk.add_constraint(Horizontal(l=l[0])) |> ignore
  sk.add_constraint(Horizontal(l=l[2])) |> ignore
  sk.add_constraint(Vertical(l=l[1])) |> ignore
  sk.add_constraint(Vertical(l=l[3])) |> ignore
  sk.add_constraint(Length(l=l[0], value=40.0)) |> ignore
  sk.add_constraint(Length(l=l[1], value=20.0)) |> ignore
  let c = sk.add_circle(vec(30.0, 15.0), 5.0)
  sk.add_constraint(Radius(c~, value=5.0)) |> ignore
  (l, c)
}

///|
fn curve_ids(sk : Sketch, curves : Array[Int32]) -> Array[String] {
  curves.map(c => sk.curves[c].id)
}

///|
/// `group_profile` as one group: the sketch, its sides, circle and what was made.
fn profile_group(
  scale : GroupScale,
  on_corner~ : Bool = false,
  name? : String,
) -> (Sketch, Array[Int32], Int32, GroupMade) raise {
  let sk = Sketch::new()
  let (l, c) = group_profile(sk)
  let origin = if on_corner { Some(line_ends(sk, l[0]).0) } else { None }
  let made = sk.make_group(curve_ids(sk, l + [c]), scale, origin?, name?)
  (sk, l, c, made)
}

///|
fn member_points(sk : Sketch) -> Array[Int32] raise {
  let out = []
  for p in sk.groups[0].points {
    out.push(point_named(sk, p.0))
  }
  out
}

///|
/// Every distance between two of these points.
fn spans(sk : Sketch, pts : Array[Int32]) -> Array[Double] {
  let out = []
  for a in pts {
    for b in pts {
      out.push(sk.points[a].pos.dist(sk.points[b].pos))
    }
  }
  out
}

///|
/// A closed polyline of `n` points round a wavy circle, made one group.
fn polyline_group(
  n : Int32,
  scale : GroupScale,
) -> (Sketch, GroupMade, Array[Int32]) raise SketchError {
  let sk = Sketch::new()
  let pts = []
  for i in 0..<n {
    let t = i.to_double() / n.to_double() * @values.TAU
    let r = 40.0 + 3.0 * @det.sin(7.0 * t)
    pts.push(sk.add_point(vec(60.0 + r * @det.cos(t), 25.0 + r * @det.sin(t))))
  }
  let lines = []
  for i in 0..<n {
    lines.push(sk.add_line_pts(pts[i], pts[(i + 1) % n]))
  }
  let made = sk.make_group(curve_ids(sk, lines), scale)
  (sk, made, pts)
}

///|
/// Run `f` with every group member kept in the solve.
fn[T] members_kept_in(f : () -> T raise) -> T raise {
  let was = keep_members_in.val
  keep_members_in.val = true
  defer {
    keep_members_in.val = was
  }
  f()
}

///|
/// The points a plain solve leaves out, ascending.
fn left_out_points(sk : Sketch) -> Array[Int32] {
  let lay = layout(sk, Hold::none())
  let (equations, constant) = build_equations(sk, lay, points_on_curves(sk))
  let mask = carry(sk, lay, equations, constant).2.point_mask(
    sk.points.length(),
  )
  let out = []
  for i, left in mask {
    if left {
      out.push(i)
    }
  }
  out
}

///|
/// Does the solve that keeps every member in have a component too large for the
/// checks of redundancy and of a pose nearby.
fn kept_in_skips_checks(sk : Sketch, hold : Hold) -> Bool {
  let lay = layout(sk, hold)
  let (equations, _) = build_equations(sk, lay, points_on_curves(sk))
  let parent = join_unknowns(equations.filter(e => !e.vars.is_empty()), lay.n)
  let size = Array::make(lay.n, 0)
  for v in 0..<lay.n {
    size[@union_find.find(parent, v)] += 1
  }
  size.any(s => s > MAX_REDUNDANCY_VARS)
}

///|
fn sorted_ids(ids : Array[String]) -> Array[String] {
  let ids = ids.copy()
  ids.sort()
  ids
}

///|
/// Solve, and hold the outcome to be the one with every group member kept in.
fn solve_group(
  sk : Sketch,
  hold~ : Hold = Hold::none(),
  reference? : Array[@values.Vec2],
  analysis~ : Analysis = Full,
) -> SolveReport raise {
  if sk.groups.is_empty() || keep_members_in.val || sk.points.length() > 1000 {
    return sk.solve_with(hold~, reference?, analysis~)
  }
  let whole = sk.copy()
  let without = members_kept_in(() => {
    whole.solve_with(hold~, reference?, analysis~)
  })
  let rep = sk.solve_with(hold~, reference?, analysis~)
  // The larger problem may fail where the smaller one solves.
  if (rep.ok() && !without.ok()) || without.oversized is Some(_) {
    return rep
  }
  assert_eq(rep.status, without.status)
  assert_eq(sorted_ids(rep.failing), sorted_ids(without.failing))
  assert_eq(sorted_ids(rep.folded), sorted_ids(without.folded))
  if !without.ok() {
    return rep
  }
  assert_eq(rep.dof, without.dof)
  if !kept_in_skips_checks(sk, hold) {
    assert_eq(rep.point_determined, without.point_determined)
    assert_eq(rep.curve_determined, without.curve_determined)
    assert_eq(rep.redundant, without.redundant)
  }
  if rep.dof == 0 && !rep.point_determined.is_empty() {
    for i, p in sk.points {
      is_at(p.pos, whole.points[i].pos, 1.0e-7, what="point \{i} kept in")
    }
  }
  rep
}

///|
fn solves(sk : Sketch, dof? : Int32) -> SolveReport raise {
  let rep = solve_group(sk)
  assert_true(rep.ok(), msg=@debug.to_string(rep))
  if dof is Some(dof) {
    assert_eq(rep.dof, dof, msg=@debug.to_string(rep))
  }
  rep
}

///|
/// Why `f` was refused.
fn why(f : () -> Unit raise SketchError) -> String raise {
  try f() catch {
    Unknown(s) | Duplicate(s) | Invalid(s) => s
    WrongKind(a, b) => "\{a}: \{b}"
    TooLarge => "too large"
  } noraise {
    _ => fail("was not refused")
  }
}
