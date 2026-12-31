// Ported from `crates/sketch/tests/cursor_target.rs`: where a linkage follows the pointer to is
// known exactly, and every shape on the way holds the constraints.

///|
/// A crank of 10 about the origin, a link of 40, and a rocker of 20 about (42, 0).
fn crank() -> (@sketch.Sketch, Int32, Int32) raise {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(-10, 0))
  let x = -10.0 + (1600.0 - 400.0 + 52.0 * 52.0) / 104.0
  let c = sk.add_point(v(x, -(1600.0 - (x + 10.0) * (x + 10.0)).sqrt()))
  let b = sk.add_point(v(42, 0))
  sk.points[b].fixed = true
  sk.add_constraint(Distance(p=0, q=a, value=10)) |> ignore
  sk.add_constraint(Distance(p=a, q=c, value=40)) |> ignore
  sk.add_constraint(Distance(p=c, q=b, value=20)) |> ignore
  assert_true(sk.solve().ok())
  (sk, a, c)
}

///|
fn holds_links(sk : @sketch.Sketch, a : Int32, c : Int32) -> Bool {
  let (pa, pc) = (sk.points[a].pos, sk.points[c].pos)
  (len(pa) - 10.0).abs() < 1.0e-9 &&
  (dist(pa, pc) - 40.0).abs() < 1.0e-9 &&
  (dist(pc, v(42, 0)) - 20.0).abs() < 1.0e-9
}

///|
/// The rocker's side of the line from the crank to its foot.
fn same_side(sk : @sketch.Sketch, a : Int32, c : Int32) -> Bool {
  let pa = sk.points[a].pos
  cross(v(42, 0) - pa, sk.points[c].pos - pa) < 0.0
}

///|
fn spots(sk : @sketch.Sketch) -> Array[@values.Vec2] {
  sk.points.map(p => p.pos)
}

///|
test "a place on a link follows without its length giving way" {
  for along in [0.2, 0.5, 0.8] {
    for far in [v(-10, 16), v(20, 0), v(1000, -1000)] {
      let (sk, a, c) = crank()
      let line = sk.add_line_pts(0, a)
      let target = far.scale(along)
      let mut good = true
      assert_true(
        sk.move_line_towards(line, v(along, 0), target, 1.25, (before, after) => {
          good = good &&
            holds_links(after, a, c) &&
            dist(after.points[a].pos.scale(along), target) <
            dist(before.points[a].pos.scale(along), target)
          same_side(after, a, c)
        }),
      )
      assert_true(good)
      let closest = target.scale(10.0 * along / len(target))
      assert_true(dist(sk.points[a].pos.scale(along), closest) < 1.0e-4)
      let before = spots(sk)
      for
        bad in [
          v(@double.not_a_number, 0),
          v(0.5, @double.infinity),
          v(1.0e300, 1.0e300),
        ] {
        assert_false(
          sk.move_line_towards(line, bad, target, 1.25, (_, _) => true),
        )
        assert_true(spots(sk) == before)
      }
    }
  }
}

///|
test "a crank follows the pointer all the way round, however far it is" {
  for radius in [1.0, 12.8, 28.3, 100.0, 1000.0] {
    for i in 0..<24 {
      let (sk, a, c) = crank()
      let way = from_angle(@values.TAU * i.to_double() / 24.0)
      let target = way.scale(radius)
      let mut good = true
      assert_true(
        sk.move_point_towards(a, target, 1.25, (before, after) => {
          good = good &&
            holds_links(after, a, c) &&
            dist(after.points[a].pos, target) <
            dist(before.points[a].pos, target)
          same_side(after, a, c)
        }),
      )
      assert_true(good)
      assert_true(dist(sk.points[a].pos, way.scale(10)) < 1.0e-4)
    }
  }
}

///|
test "a level line's end follows along it, and a refused shape is not kept" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_point(v(10, 0))
  let l = sk.add_line_pts(0, a)
  sk.add_constraint(Horizontal(l~)) |> ignore
  assert_true(sk.move_point_towards(a, v(20, 10), 2, (_, _) => true))
  assert_true(dist(sk.points[a].pos, v(20, 0)) < 1.0e-5)
  let before = spots(sk)
  assert_true(sk.move_point_towards(a, v(-20, 10), 2, (_, _) => false))
  assert_true(spots(sk) == before)
  for bad in [-1, 99, 2147483647] {
    assert_false(
      sk.move_point_towards(bad, @values.vec2_zero, 1, (_, _) => true),
    )
  }
  assert_false(
    sk.move_point_towards(a, v(@double.not_a_number, 0), 1, (_, _) => true),
  )
  assert_true(spots(sk) == before)
  sk.points[a].pos = v(@double.not_a_number, 0)
  assert_false(sk.move_point_towards(a, @values.vec2_zero, 1, (_, _) => true))
}

///|
test "turning back at the far side of the circle goes on" {
  let (sk, a, _) = crank()
  for target in [v(-10, 16), v(-10, -16), v(0, 25), v(0, -25)] {
    assert_true(sk.move_point_towards(a, target, 1.25, (_, _) => true))
    let nearest = target.scale(10.0 / len(target))
    assert_true(dist(sk.points[a].pos, nearest) < 1.0e-4)
  }
}

///|
test "a shape that only nearly solves is corrected first" {
  let (sk, a, _) = crank()
  sk.points[a].pos = sk.points[a].pos - v(1.0e-8, 0)
  let target = v(-10, 8)
  assert_true(sk.move_point_towards(a, target, 1.25, (_, _) => true))
  assert_true(dist(sk.points[a].pos, target.scale(10.0 / len(target))) < 1.0e-4)
  assert_true((len(sk.points[a].pos) - 10.0).abs() < 1.0e-9)
}

///|
test "the pointer on the pivot moves nothing" {
  let (sk, a, _) = crank()
  let before = sk.points[a].pos
  assert_true(sk.move_point_towards(a, @values.vec2_zero, 1.25, (_, _) => true))
  assert_true(dist(sk.points[a].pos, before) < 1.0e-5)
}

///|
test "a measuring dimension has its new value" {
  let (sk, a, _) = crank()
  sk.add_constraint(DistanceX(p=0, q=a, value=10)) |> ignore
  let k = sk.constraints[sk.constraints.length() - 1]
  k.driven = true
  assert_true(sk.move_point_towards(a, v(-10, 8), 1.25, (_, _) => true))
  let value = sk.constraints[sk.constraints.length() - 1].kind.value().unwrap()
  assert_true((value - sk.points[a].pos.x.abs()).abs() < 1.0e-6)
}

///|
test "the rocker comes to the ends of its swing" {
  let base = v(42, 0)
  let lo = -@det.acos(-1264.0 / 1680.0)
  let hi = -@det.acos(0.2)
  for angle in [-2.6, -2.1, -1.5, -1.1] {
    let (sk, a, c) = crank()
    let held = if angle < lo { lo } else if angle > hi { hi } else { angle }
    let target = base + from_angle(angle).scale(60)
    assert_true(
      sk.move_point_towards(c, target, 1.25, (_, after) => {
        same_side(after, a, c)
      }),
    )
    assert_true(
      dist(sk.points[c].pos, base + from_angle(held).scale(20)) < 1.0e-4,
    )
    assert_true(holds_links(sk, a, c))
  }
}

///|
test "without a budget nothing is tried" {
  let (sk, a, _) = crank()
  let before = spots(sk)
  let budget = @sketch.Budget::new(0L)
  let mut asked = false
  assert_false(
    sk.move_point_towards(
      a,
      v(-10, 16),
      1.25,
      (_, _) => {
        asked = true
        true
      },
      budget~,
    ),
  )
  assert_false(asked)
  assert_true(spots(sk) == before)
  assert_eq(budget.spent(), 0L)
  assert_true(budget.exhausted())
}

///|
test "a budget that runs out keeps the best shape found" {
  let target = v(-10, 16)
  let nearest = target.scale(10.0 / len(target))
  let mut stopped = false
  for work in [128L, 256L, 512L, 1024L, 2048L, 4096L, 8192L, 16384L] {
    let (sk, a, c) = crank()
    let was = spots(sk)
    let budget = @sketch.Budget::new(work)
    let mut calls = 0
    let mut good = true
    let moved = sk.move_point_towards(
      a,
      target,
      1.25,
      (_, after) => {
        calls += 1
        good = good && holds_links(after, a, c)
        true
      },
      budget~,
    )
    assert_true(good && budget.spent() <= work)
    if !moved {
      assert_true(spots(sk) == was)
      continue
    }
    assert_true((len(sk.points[a].pos) - 10.0).abs() < 1.0e-9)
    if calls > 0 &&
      budget.exhausted() &&
      dist(sk.points[a].pos, nearest) > 1.0e-4 {
      assert_true(dist(sk.points[a].pos, target) < dist(was[a], target))
      stopped = true
    }
  }
  assert_true(stopped)
}
