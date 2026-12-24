// The tests of `solidcore-tess/src/mesher/uv.rs`, `division.rs` and `size.rs`, but for those
// that count evaluations, which this port doesn't count.

///|
const MANY : Int32 = 10000

///|
test "divides_the_turn_but_not_the_straight_direction" {
  let s = round_wall(4.0)
  let rules = chord_alone(0.01)
  let round = (0.0, TAU)
  let turn = divide(s, 1, round, (0.0, 1.0), rules, inf, MANY)
  assert_eq(divide(s, 0, (0.0, 1.0), round, rules, inf, MANY), [0.0, 1.0])
  // Chord sag r(1 - cos(θ/2)) ≤ 0.01 with r = 3 needs θ ≤ 0.163: at least 39 segments.
  assert_true(turn.length() >= 40 && turn.length() < 80)
  // With a longest side the straight direction is divided too: 4 mm in sides ≤ 0.5.
  assert_eq(divide(s, 0, (0.0, 1.0), round, rules, 0.5, MANY).length(), 9)
}

///|
/// A quarter of a cylinder as a rational quadratic spline (as SMLib holds a bend), its range
/// a rounding over π/2 as a boundary's pcurves give it: the quarter turn is read from the
/// surface, not the parameter, so at a tolerance above its sag it is one interval; and a whole
/// turn is still divided into quarters however coarse the tolerance.
test "a_quarter_turn_is_read_from_the_surface_not_the_parameter" {
  let w = 0.7071067811865476
  let q = FRAC_PI_2
  let s = net(([0.0, 0.0, 40.0, 40.0], [0.0, 0.0, 0.0, q, q, q]), 2, [
    (1.0, 0.0, 0.0, 1.0),
    (1.0, 0.0, 40.0, 1.0),
    (w, w, 0.0, w),
    (w, w, 40.0 * w, w),
    (0.0, 1.0, 0.0, 1.0),
    (0.0, 1.0, 40.0, 1.0),
  ])
  assert_eq(
    divide(s, 1, (-6.7e-13, q), (0.0, 40.0), chord_alone(3.0), inf, MANY),
    [-6.7e-13, q],
  )
  let whole = divide(
    round_wall(4.0),
    1,
    (0.0, TAU),
    (0.0, 1.0),
    chord_alone(100.0),
    inf,
    MANY,
  )
  assert_eq(whole.length(), 5)
}

///|
/// The first and last lines are the range's ends to the last bit: the boundary nodes sit on
/// them, and a line a rounding inside would be taken for an interior one (a drill point's
/// cone, where a0 + (a1 - a0) is not a1).
test "divides_with_the_ends_exactly" {
  let a0 = -1.010485317689877
  let a1 = 1.083909784703316
  let s = round_wall(4.0)
  let lines = divide(s, 1, (a0, a1), (0.0, 1.0), chord_alone(0.01), inf, MANY)
  assert_eq(lines[0], a0)
  assert_eq(lines[lines.length() - 1], a1)
  // The same lines checked again: nothing to split.
  let again = refine_lines(
    s,
    1,
    lines,
    (0.0, 1.0),
    chord_alone(0.01),
    inf,
    MANY,
  )
  assert_eq(again, lines)
}

///|
/// #35050: when a division reaches `max_lines`, breadth-first bisection distributes its lines
/// across the whole parameter range instead of spending all of them on the start.
test "capped_division_distributes_lines_across_the_whole_range" {
  let span = 40.3 * TAU
  let lines = divide(
    round_wall(4.0),
    1,
    (0.0, span),
    (0.0, 1.0),
    chord_alone(1.0e-4),
    inf,
    128,
  )
  assert_eq(lines.length(), 129)
  let quarters = [0, 0, 0, 0]
  for i, x in lines {
    assert_true(i == 0 || lines[i - 1] < x)
    quarters[(x / span * 4.0).to_int().min(3)] += 1
  }
  assert_true(quarters.all(n => n >= 24))
}

///|
/// A torus of radii 6 and 1.5: its section along u, its turn along v. The original's is a
/// revolution; here it is the exact rational net, over the same section parameters.
fn ring_torus() -> EvalSurface {
  let half = 0.7071067811865476
  let round = [
    (1.0, 0.0),
    (1.0, 1.0),
    (0.0, 1.0),
    (-1.0, 1.0),
    (-1.0, 0.0),
    (-1.0, -1.0),
    (0.0, -1.0),
    (1.0, -1.0),
    (1.0, 0.0),
  ]
  let ctrl = []
  for j, q in round {
    let wv = if j % 2 == 0 { 1.0 } else { half }
    for i, p in round {
      let w = (if i % 2 == 0 { 1.0 } else { half }) * wv
      let r = 6.0 + 1.5 * p.0
      ctrl.push((r * q.0 * w, r * q.1 * w, 1.5 * p.1 * w, w))
    }
  }
  let knots = (scale : Double) => {
    [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0].map(k => {
      k * scale
    })
  }
  net((knots(1.0), knots(TAU)), 9, ctrl)
}

///|
let ring_box : ParamBox = { u: (0.0, 1.0), v: (0.0, TAU), }

///|
/// The lines are those of both directions divided whole and thinned, whichever is divided
/// first: at a tolerance with a few lines a direction, with tens under the bound, and with a
/// grid past it.
test "a_division_is_as_both_directions_divided_and_thinned" {
  // Boundaries with more nodes along u, and along v.
  let by_u = points([(0.0, 0.0), (0.5, 0.0), (1.0, 0.0)])
  let by_v = points([(0.0, 0.0), (0.0, 3.0), (0.0, 6.0)])
  let s = ring_torus()
  for item in [(0.5, false), (1.0e-2, false), (2.0e-5, true)] {
    let (tol, bound) = item
    let rules = chord_alone(tol)
    let us = divide(s, 0, ring_box.u, ring_box.v, rules, inf, MAX_LINES)
    let vs = divide(s, 1, ring_box.v, ring_box.u, rules, inf, MAX_LINES)
    let (ku, kv) = thin_grid(us, vs, MAX_FACE_GRID)
    assert_eq(ku.length() != us.length() || kv.length() != vs.length(), bound)
    for pick in [(by_u, 1), (by_v, 0)] {
      let division = Division::new(s, ring_box, rules, inf)
      assert_eq(division.coarser(pick.0), pick.1)
      assert_eq(division.thin_to(pick.0, MAX_FACE_GRID), bound)
      assert_eq(division.along(0), ku)
      assert_eq(division.along(1), kv)
    }
  }
}

///|
/// A division asked for more lines than it may have stops at one more than that many, so the
/// grid is whole beside the number of lines that is never thinned.
test "a_division_has_at_most_one_line_more_than_its_bound" {
  let division = Division::new(
    ring_torus(),
    ring_box,
    chord_alone(1.0e-13),
    inf,
  )
  for d in 0..<2 {
    let n = division.along(d).length()
    assert_eq(n, MAX_LINES + 1)
    assert_true(n * (MAX_FACE_GRID / (MAX_LINES + 1)) <= MAX_FACE_GRID)
  }
}

///|
let thirty : Turn? = Some({ angle: PI / 6.0, floor: 0.0, })

///|
test "a_cylinder_is_sized_by_its_radius" {
  let s = round_wall(40.0)
  let near = (x : Double, want : Double) => (x - want).abs() < 0.01
  let least = MAX_LEN_FRACTION * MIN_LEN_FRACTION
  // A 20 mm body: sides from 1 mm (the floor, a quarter of the longest) to 4 mm.
  let (h, speed) = face_size(s, Rules::new(0.01, 20.0, thirty))
  // r = 3: 30° of turn is 1.57 mm; the 0.01 mm sag chord is √(8·3·0.01) = 0.49 mm, times the
  // aspect, unless that is under the floor.
  assert_true(near(h, (ASPECT * (8.0 * 3.0 * 0.01).sqrt()).fmax(20.0 * least)))
  assert_true((speed.x - 40.0).abs() < 1.0e-6 && (speed.y - 3.0).abs() < 1.0e-6)
  // Coarser: the turn limit governs.
  let (h, _) = face_size(s, Rules::new(0.5, 100.0, thirty))
  assert_true(near(h, (ASPECT * 3.0 * PI / 6.0).fmax(100.0 * least)))
  // Without a facet angle the sag alone: √(8·3·0.5) = 3.46 mm, four times along.
  let (h, _) = face_size(s, Rules::new(0.5, 100.0, None))
  assert_true(near(h, ASPECT * (8.0 * 3.0 * 0.5).sqrt()))
  // A turn that sags below its floor does not divide.
  let floored : Turn? = Some({ angle: PI / 6.0, floor: 1.0, })
  let (h, _) = face_size(s, Rules::new(0.5, 100.0, floored))
  assert_true(near(h, ASPECT * (8.0 * 3.0 * 0.5).sqrt()))
}

///|
test "a_flat_spline_is_planar_and_a_bent_one_is_not" {
  let line = [0.0, 0.0, 1.0, 1.0]
  let patch = (z : Double) => {
    net((line, line), 2, [
      (0.0, 0.0, 0.0, 1.0),
      (4.0, 0.0, 0.0, 1.0),
      (0.0, 3.0, 0.0, 1.0),
      (4.0, 3.0, z, 1.0),
    ])
  }
  assert_true(planar(patch(0.0)))
  assert_false(planar(patch(0.5)))
  let rules = Rules::new(0.01, 100.0, thirty)
  let (h, speed) = face_size(patch(0.0), rules)
  assert_eq(h, inf)
  assert_true((speed.x - 4.0).abs() < 1.0e-9 && (speed.y - 3.0).abs() < 1.0e-9)
  // The twisted patch (a hyperbolic paraboloid) has curvature: a smaller side.
  assert_true(face_size(patch(0.5), rules).0 < rules.max_len)
}

///|
test "a_tiny_radius_does_not_shrink_the_side_below_the_floor" {
  let s = turned_line(v3(0.05, 0.0, 0.0), v3(0.05, 0.0, 80.0))
  let rules = Rules::new(0.1, 100.0, thirty)
  let (h, _) = face_size(s, rules)
  assert_true((h - rules.max_len * MIN_LEN_FRACTION).abs() < 1.0e-9)
}

///|
test "a_plane_has_no_size_cap" {
  assert_eq(face_size(flat_plane(), Rules::new(0.01, 100.0, thirty)).0, inf)
}
