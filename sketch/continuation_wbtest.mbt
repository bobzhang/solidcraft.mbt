// The parts of dimension stepping, from `continuation_unit_tests` in
// `crates/sketch/src/solver.rs`.

///|
fn radians(d : Double) -> Double {
  d * (PI / 180.0)
}

///|
test "angles step the short way round" {
  let line = LineAngle(l=0, value=0.0)
  let (old, new) = (radians(179.0), radians(-179.0))
  let half = value_at(line, old, new, 0.5)
  assert_true((half - radians(180.0)).abs() < 1.0e-12)
  let first = value_at(line, old, new, 1.0 / SUBSTEPS.to_double())
  assert_true((first - old).abs() < radians(2.0) / 32.0)
  assert_eq(value_at(line, old, new, 1.0), new)
  let distance = Distance(p=0, q=1, value=0.0)
  assert_eq(value_at(distance, 10.0, 20.0, 0.5), 15.0)
}

///|
test "a sweep changing sign is not stepped" {
  let sweep = ArcSweep(c=0, value=0.0)
  assert_false(steppable(sweep, 1.0, -1.0))
  assert_true(steppable(sweep, 1.0, 2.0))
  assert_true(steppable(LineAngle(l=0, value=0.0), 3.0, -3.0))
}

///|
test "only clear orientations are kept" {
  let sk = Sketch::new()
  let a = sk.add_point(@values.vec2(0.0, 0.0))
  let b = sk.add_point(@values.vec2(40.0, 0.0))
  let c = sk.add_point(@values.vec2(20.0, 1.0e-6))
  let turn = Turn(a, b, c)
  fn signs() {
    let s = sk.at_rest()
    (s.orientation(turn), s.reference_orientation(turn))
  }

  assert_eq(signs(), (Some(1.0), None))
  sk.points[c].pos = @values.vec2(20.0, 0.1)
  assert_eq(signs(), (Some(1.0), Some(1.0)))
  // A side much smaller than its dimension is no reference either.
  sk.points[c].pos = @values.vec2(1.0e-6, 5.0)
  assert_eq(sk.at_rest().reference_orientation(SideX(a, c, 20.0)), None)
}

///|
test "offsets have a side" {
  let sk = Sketch::new()
  let p = sk.add_point(@values.vec2(0.0, 0.0))
  let q = sk.add_point(@values.vec2(10.0, 5.0))
  let r = sk.add_point(@values.vec2(0.0, 10.0))
  let l = sk.add_line(@values.vec2(-5.0, -5.0), @values.vec2(5.0, -5.0))
  let checks = [
    SideX(p, q, 10.0),
    SideY(p, q, 5.0),
    OfLine(q, l, 10.0),
    Turn(p, q, r),
  ]
  let before = checks.map(o => sk.at_rest().orientation(o))
  assert_true(before.all(s => s is Some(_)))
  // Mirrored through p and below the line: all of them flip.
  sk.points[q].pos = @values.vec2(-10.0, -15.0)
  for i, o in checks {
    let after = sk.at_rest().orientation(o)
    assert_true(after is Some(_) && after != before[i])
  }
  sk.points[q].pos = @values.vec2(0.0, -5.0)
  assert_eq(sk.at_rest().orientation(OfLine(q, l, 10.0)), None)
}

///|
test "an edit stops when its work runs out" {
  let sk = Sketch::new()
  let p = sk.add_point(@values.vec2(3.0, 4.0))
  sk.add_constraint(Distance(p=0, q=p, value=5.0)) |> ignore
  for left in [0L, 1L, 50L, 500L] {
    let at = sk.copy()
    at.constraints[0].set_value(8.0)
    let budget = Budget::full().for_edit(left)
    let rep = solve_sensed(
      at,
      Hold::none(),
      None,
      Full,
      edited={ old: [Some(5.0)], },
      budget~,
    )
    assert_true(rep.ok() || at.points[p].pos == sk.points[p].pos)
    assert_true(budget.numeric_left.unwrap_or(-1L) >= 0L)
  }
}
