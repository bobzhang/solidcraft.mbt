// Dimension edits from a solved state, from `crates/sketch/src/continuation_tests.rs`:
// a linkage of two triangles joined by three links under random edits, with every
// edit refused or failed shown to have no better answer. One test of the original
// is not here: that of remembered runs, which the port does not have. That of the
// solver's work is in `seed_switch_wbtest.mbt`.

///|
/// The linkage solved: the base triangle 0 1 2 (0 fixed, 0–1 level), the top one
/// 3 4 5, and the links 0–3, 1–4 and 2–5.
let layout : FixedArray[(Double, Double)] = [
  (0.0, 0.0),
  (40.0, 0.0),
  (18.0, 30.0),
  (8.0, 55.0),
  (52.0, 48.0),
  (30.0, 80.0),
]

///|
let pairs : FixedArray[(Int32, Int32)] = [
  (0, 1),
  (1, 2),
  (2, 0),
  (3, 4),
  (4, 5),
  (5, 3),
  (0, 3),
  (1, 4),
  (2, 5),
]

///|
/// The linkage with every distance made `lo` to `hi` times as long, and the values
/// it was solved for. With `lines`, each side of a triangle is a line of its own.
fn linkage(
  rng : Lcg,
  lo : Double,
  hi : Double,
  lines : Bool,
) -> (@sketch.Sketch, Map[String, Double]) raise {
  let sk = @sketch.Sketch::new()
  let ids = []
  for p in layout {
    ids.push(sk.add_point(v(p.0, p.1)))
  }
  sk.add_constraint(Fix(p=ids[0])) |> ignore
  let l = sk.add_line_pts(ids[0], ids[1])
  sk.add_constraint(Horizontal(l~)) |> ignore
  for k, pair in pairs {
    let (a, b) = pair
    let (pa, pb) = (at(sk, ids[a]), at(sk, ids[b]))
    if lines && k < 6 {
      let l = sk.add_line(pa, pb)
      let (s, e) = ends(sk, l)
      hold_all(sk, [
        Coincident(p=s, q=ids[a]),
        Coincident(p=e, q=ids[b]),
        Length(l~, value=dist(pa, pb)),
      ])
      |> ignore
    } else {
      sk.add_constraint(Distance(p=ids[a], q=ids[b], value=dist(pa, pb)))
      |> ignore
    }
  }
  let old = sk.driving_values()
  for c in sk.constraints {
    if c.kind.value() is Some(value) {
      c.set_value(value * rng.range(lo, hi))
    }
  }
  (sk, old)
}

///|
fn distances(sk : @sketch.Sketch) -> Array[Double] {
  sk.constraints.iter().filter_map(c => c.kind.value()).collect()
}

///|
fn set_distances(sk : @sketch.Sketch, d : Array[Double]) -> Unit {
  let mut i = 0
  for c in sk.constraints {
    if c.kind.value() is Some(_) && i < d.length() {
      c.set_value(d[i])
      i += 1
    }
  }
}

///|
fn cross(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
/// Which way both triangles turn (point `i` of the layout is `i + 1` here).
fn turns(sk : @sketch.Sketch) -> (Bool, Bool) {
  fn p(i : Int32) {
    at(sk, i + 1)
  }

  (cross(p(1) - p(0), p(2) - p(0)) > 0.0, cross(p(4) - p(3), p(5) - p(3)) > 0.0)
}

///|
/// Where two circles cross; `None` when they miss by more than rounding.
fn circles(
  c0 : @values.Vec2,
  r0 : Double,
  c1 : @values.Vec2,
  r1 : Double,
) -> FixedArray[@values.Vec2]? {
  let d = dist(c0, c1)
  let a = (r0 * r0 - r1 * r1 + d * d) / (2.0 * d)
  let h2 = r0 * r0 - a * a
  if h2 < -1.0e-9 * r0 * r0 {
    return None
  }
  let u = (c1 - c0).scale(1.0 / d)
  let m = c0 + u.scale(a)
  let h = (if h2 > 0.0 { h2 } else { 0.0 }).sqrt()
  Some([m + perp(u).scale(h), m - perp(u).scale(h)])
}

///|
/// Whether the linkage can have the distances `d` at all, by branch and bound over
/// the angle of link 0–3 and the turn of the top triangle: a cell whose middle
/// misses the other two links by more than the points can move within it holds no
/// solution. `keep`: only with the triangles turning so. `near`: only with every
/// point within a distance of a layout.
fn feasible(
  d : Array[Double],
  keep : (Bool, Bool)?,
  near : (Array[@values.Vec2], Double)?,
) -> Bool {
  let (d01, d12, d20) = (d[0], d[1], d[2])
  let (d34, d45, d53) = (d[3], d[4], d[5])
  let (d03, d14, d25) = (d[6], d[7], d[8])
  let zero = v(0.0, 0.0)
  let q4 = v(d34, 0.0)
  guard circles(zero, d53, q4, d45) is Some(tops) else { return false }
  let lip = d03 + (if d34 > d53 { d34 } else { d53 })
  fn far(i : Int32, at : @values.Vec2, slack : Double) -> Bool {
    near is Some((layout, r)) && dist(layout[i], at) > r + slack
  }

  for s1 in [1.0, -1.0] {
    let p1 = v(s1 * d01, 0.0)
    guard circles(zero, d20, p1, d12) is Some(p2s) else { return false }
    for p2 in p2s {
      if (keep is Some(k) && (cross(p1, p2) > 0.0) != k.0) ||
        far(1, p1, 0.0) ||
        far(2, p2, 0.0) {
        continue
      }
      for q5 in tops {
        if keep is Some(k) && (cross(q4, q5) > 0.0) != k.1 {
          continue
        }
        fn miss(phi : Double, theta : Double, w : Double) -> Double {
          let (s, c) = (@det.sin(theta), @det.cos(theta))
          let p3 = from_angle(phi).scale(d03)
          let p4 = p3 + v(q4.x * c - q4.y * s, q4.x * s + q4.y * c)
          let p5 = p3 + v(q5.x * c - q5.y * s, q5.x * s + q5.y * c)
          if far(3, p3, lip * w) || far(4, p4, lip * w) || far(5, p5, lip * w) {
            return @double.infinity
          }
          let m = (dist(p1, p4) - d14).abs()
          let n = (dist(p2, p5) - d25).abs()
          if m > n {
            m
          } else {
            n
          }
        }

        let n = 64
        let w0 = PI / n.to_double()
        let stack = []
        for i in 0..<n {
          for j in 0..<n {
            stack.push(
              ((2 * i + 1).to_double() * w0, (2 * j + 1).to_double() * w0, w0),
            )
          }
        }
        while stack.pop() is Some((phi, theta, w)) {
          if miss(phi, theta, w) > lip * w * (1.0 + 1.0e-9) + 1.0e-12 {
            continue
          }
          if w < 1.0e-10 {
            return true
          }
          let h = w / 2.0
          stack.push((phi - h, theta - h, h))
          stack.push((phi - h, theta + h, h))
          stack.push((phi + h, theta - h, h))
          stack.push((phi + h, theta + h, h))
        }
      }
    }
  }
  false
}

///|
/// The distances `t` of the way from old to new.
fn along(old : Array[Double], new : Array[Double], t : Double) -> Array[Double] {
  old.mapi((i, o) => o + t * (new[i] - o))
}

///|
#derive(Debug)
priv struct Count {
  mut one_jump_failed : Int32
  mut one_jump_folded : Int32
  /// Solved only with a triangle turned over, and named for it.
  mut refused : Int32
  mut failed : Int32
  /// Of those: the new values have no solution at all, or only mirrored ones, or
  /// the sketch's own solution ends on the way to them.
  mut infeasible : Int32
  mut only_mirrored : Int32
  mut branch_ends : Int32
  /// None of these: the old and new distances.
  unexplained : Array[(Array[Double], Array[Double])]
}

///|
/// Follow the values from old to new in 4096 steps: how far it gets and the layout
/// a step before, or `None` when it arrives.
fn fine_path(
  sk : @sketch.Sketch,
  old : Array[Double],
  new : Array[Double],
) -> (Double, Array[@values.Vec2])? {
  let s = sk.copy()
  for i, p in layout {
    s.points[i + 1].pos = v(p.0, p.1)
  }
  let before = turns(s)
  for k in 1..<=4096 {
    let t = k.to_double() / 4096.0
    let last = positions(s)[1:].to_owned()
    set_distances(s, along(old, new, t))
    if !s.solve_with(analysis=StatusOnly).ok() || turns(s) != before {
      return Some((t, last))
    }
  }
  None
}

///|
/// `n` random edits: the edit must solve with both triangles turning as before,
/// say which it turned over, or fail and leave the layout.
fn run_family(
  seed : UInt64,
  n : Int32,
  lo : Double,
  hi : Double,
  lines : Bool,
) -> Count raise {
  let rng = { state: seed, }
  let count = {
    one_jump_failed: 0,
    one_jump_folded: 0,
    refused: 0,
    failed: 0,
    infeasible: 0,
    only_mirrored: 0,
    branch_ends: 0,
    unexplained: [],
  }
  for _ in 0..<n {
    let (sk, old) = linkage(rng, lo, hi, lines)
    let before = turns(sk)
    let (jump, cont) = (sk.copy(), sk.copy())
    let a = jump.solve()
    let b = cont.solve_after_value_edit(old)
    if !a.ok() {
      count.one_jump_failed += 1
    } else if turns(jump) != before {
      count.one_jump_folded += 1
    } else {
      assert_eq(positions(jump), positions(cont))
    }
    if b.keeps_orientation() {
      assert_eq(turns(cont), before)
      continue
    }
    if b.folded.is_empty() {
      count.failed += 1
      assert_eq(positions(cont), positions(sk))
    } else {
      count.refused += 1
      assert_true(b.ok() && turns(cont) != before)
      let dims = sk.constraints.filter(c => c.kind.value() is Some(_))
      assert_true(
        b.folded.all(id => dims.any(c => c.id == id) && b.failing.contains(id)),
      )
    }
    let new = distances(sk)
    let old = sk.constraints.iter().filter_map(c => old.get(c.id)).collect()
    if !feasible(new, None, None) {
      count.infeasible += 1
    } else if !feasible(new, Some(before), None) {
      count.only_mirrored += 1
    } else if fine_path(sk, old, new) is Some((t, last)) &&
      !feasible(along(old, new, t), Some(before), Some((last, 1.0))) {
      count.branch_ends += 1
    } else {
      count.unexplained.push((old, new))
    }
  }
  count
}

///|
fn layout_distances() -> Array[Double] {
  pairs
  .iter()
  .map(p => {
    let (a, b) = (layout[p.0], layout[p.1])
    dist(v(a.0, a.1), v(b.0, b.1))
  })
  .collect()
}

///|
test "feasibility check agrees with the layout" {
  let d = layout_distances()
  assert_true(feasible(d, None, None))
  let long = d.copy()
  long[7] = 500.0
  assert_false(feasible(long, None, None))
  let flat = d.copy()
  flat[0] = flat[1] + flat[2] + 1.0
  assert_false(feasible(flat, None, None))
}

///|
test "linkage edits are solved by continuation or refused with reason" {
  let c = run_family(2026, 40, 0.8, 1.25, false)
  assert_true(
    c.unexplained.is_empty() &&
    c.branch_ends > 0 &&
    c.failed + c.refused < c.one_jump_failed + c.one_jump_folded,
    msg=@debug.to_string(c),
  )
}

///|
test "larger linkage edits with lines are solved or refused with reason" {
  let c = run_family(7, 40, 0.5, 2.5, true)
  assert_true(
    c.unexplained.is_empty() && c.refused > 0,
    msg=@debug.to_string(c),
  )
}

///|
test "edits from an unsolved state are not continued" {
  let rng = { state: 2026, }
  let mut tried = 0
  for _ in 0..<200 {
    let (sk, old) = linkage(rng, 0.8, 1.25, false)
    let wrong = Map([])
    for k, x in old {
      wrong[k] = x * 1.1
    }
    let (a, b) = (sk.copy(), sk.copy())
    let (ra, rb) = (a.solve(), b.solve_after_value_edit(wrong))
    if ra.ok() {
      continue
    }
    tried += 1
    assert_eq(rb.continuations, 0)
    assert_true(rb.folded.is_empty())
    assert_eq(positions(a), positions(b))
  }
  assert_true(tried > 0)
}

///|
test "unchanged values solve as without old values" {
  let rng = { state: 1, }
  for _ in 0..<20 {
    let (sk, _) = linkage(rng, 0.8, 1.25, true)
    let current = sk.driving_values()
    let (a, b) = (sk.copy(), sk.copy())
    let (ra, rb) = (a.solve(), b.solve_after_value_edit(current))
    assert_eq(
      (ra.status, ra.iterations, ra.dof),
      (rb.status, rb.iterations, rb.dof),
    )
    assert_eq(rb.continuations, 0)
    assert_eq(positions(a), positions(b))
  }
}

///|
test "hostile old values never panic" {
  let rng = { state: 3, }
  let (sk, old) = linkage(rng, 0.5, 2.5, false)
  fn all(x : Double) {
    old.map((_, _) => x)
  }

  let unknown = Map([])
  for i in 0..<20 {
    unknown["nope\{i}"] = 1.0
  }
  for
    bad in [
      Map([]),
      all(@double.not_a_number),
      all(@double.infinity),
      all(-1.0e300),
      all(0.0),
      unknown,
      old,
    ] {
    let s = sk.copy()
    let rep = s.solve_after_value_edit(bad)
    assert_true(!rep.max_residual.is_inf() && !rep.max_residual.is_nan())
    for p in positions(s) {
      assert_true(p.x - p.x + (p.y - p.y) == 0.0)
    }
  }
}

///|
test "an edit continuation cannot reach is solved in steps" {
  let new = [54.0, 59.0, 72.0, 31.0, 78.0, 76.0, 33.0, 61.0, 82.0]
  let (sk, old) = linkage({ state: 1, }, 1.0, 1.0, false)
  set_distances(sk, new)
  let before = turns(sk)
  assert_false(sk.copy().solve().ok())
  let report = sk.solve_after_value_edit(old)
  assert_true(report.keeps_orientation(), msg=@debug.to_string(report))
  assert_eq(turns(sk), before)
  for i, pair in pairs {
    near(dist(at(sk, pair.0 + 1), at(sk, pair.1 + 1)), new[i], 1.0e-6)
  }
}

///|
fn index_of(sk : @sketch.Sketch, id : String) -> Int32 raise {
  for i, c in sk.constraints {
    if c.id == id {
      return i
    }
  }
  fail("no constraint \{id}")
}

///|
/// Change one value and solve.
fn edit(sk : @sketch.Sketch, c : Int32, value : Double) -> @sketch.SolveReport {
  let old = sk.driving_values()
  sk.constraints[c].set_value(value)
  sk.solve_after_value_edit(old)
}

///|
test "an axis distance edited through zero keeps its side" {
  let sk = @sketch.Sketch::new()
  let o = sk.add_point(v(0.0, 0.0))
  let p = sk.add_point(v(-10.0, -5.0))
  sk.add_constraint(Fix(p=o)) |> ignore
  let dx = sk.add_constraint(DistanceX(p=o, q=p, value=10.0))
  let dy = sk.add_constraint(DistanceY(p=o, q=p, value=5.0))
  solved(sk) |> ignore
  let (dx, dy) = (index_of(sk, dx), index_of(sk, dy))
  for
    step in [
      (dy, 0.0, v(-10.0, 0.0)),
      (dy, 5.0, v(-10.0, -5.0)),
      (dx, 0.0, v(0.0, -5.0)),
      (dx, 4.0, v(-4.0, -5.0)),
    ] {
    let (c, value, want) = step
    assert_true(edit(sk, c, value).ok())
    near(at(sk, p).x, want.x, 1.0e-6)
    near(at(sk, p).y, want.y, 1.0e-6)
  }
}

///|
test "an aligned point distance edited through zero keeps its side" {
  for vertical in [true, false] {
    let sk = @sketch.Sketch::new()
    let o = sk.add_point(v(0.0, 0.0))
    let drawn = if vertical { v(0.0, -5.0) } else { v(-5.0, 0.0) }
    let p = sk.add_point(drawn)
    hold_all(sk, [
      Fix(p=o),
      if vertical {
        VerticalPoints(p=o, q=p)
      } else {
        HorizontalPoints(p=o, q=p)
      },
    ])
    |> ignore
    let c = index_of(sk, sk.add_constraint(Distance(p=o, q=p, value=5.0)))
    solved(sk) |> ignore
    for step in [(0.0, v(0.0, 0.0)), (5.0, drawn)] {
      let (value, want) = step
      assert_true(edit(sk, c, value).ok())
      near(at(sk, p).x, want.x, 1.0e-6)
      near(at(sk, p).y, want.y, 1.0e-6)
    }
  }
}

///|
test "a line length edited to zero and back parts its ends" {
  for horizontal in [false, true] {
    let sk = @sketch.Sketch::new()
    let o = sk.add_point(v(0.0, 0.0))
    let l = sk.add_line(v(0.0, 0.0), v(-6.0, 3.0), a=o)
    let (_, end) = ends(sk, l)
    sk.add_constraint(Fix(p=o)) |> ignore
    if horizontal {
      sk.add_constraint(Horizontal(l~)) |> ignore
    }
    let c = index_of(sk, sk.add_constraint(Length(l~, value=5.0)))
    solved(sk) |> ignore
    for value in [0.0, 5.0, 7.0] {
      let rep = edit(sk, c, value)
      assert_true(rep.ok(), msg="\{horizontal} \{value}")
      near(len(at(sk, end)), value, 1.0e-6)
      assert_true(!horizontal || at(sk, end).y.abs() < 1.0e-6)
    }
    // A plain solve opens ends that meet too.
    sk.points[end].pos = v(0.0, 0.0)
    sk.constraints[c].set_value(4.0)
    solved(sk) |> ignore
    near(len(at(sk, end)), 4.0, 1.0e-6)
  }
}

///|
/// Two hexagons on circles at the ends of a line made four times as long at once.
test "a large edit moves hexagons on a line's ends instead of squeezing their sides" {
  let sk = @sketch.Sketch::new()
  let axis = sk.add_line(v(50.0, 0.0), v(-50.0, 0.0))
  hold_all(sk, [
    Midpoint(p=0, l=axis),
    Length(l=axis, value=100.0),
    Horizontal(l=axis),
  ])
  |> ignore
  let (start, end) = ends(sk, axis)
  let sides = []
  for place in [(-50.0, end), (50.0, start)] {
    let (x, on) = place
    let c = sk.add_circle(v(x, 0.0), 8.0)
    guard! sk.curves[c].kind is Circle(c=middle, ..)
    hold_all(sk, [Coincident(p=on, q=middle), Radius(c~, value=8.0)]) |> ignore
    let corners = []
    for k in 0..<6 {
      let a = PI / 3.0 * (k + 4).to_double()
      corners.push(sk.add_point(v(x, 0.0) + from_angle(a).scale(8.0)))
    }
    let lines = []
    for k in 0..<6 {
      lines.push(sk.add_line_pts(corners[k], corners[(k + 1) % 6]))
    }
    for k in 0..<5 {
      sk.add_constraint(Equal(a=lines[k], b=lines[k + 1])) |> ignore
    }
    for p in corners {
      sk.add_constraint(PointOnCurve(p~, c~)) |> ignore
    }
    sk.add_constraint(Horizontal(l=lines[3])) |> ignore
    sides.append(lines)
  }
  solved(sk) |> ignore
  let old = sk.driving_values()
  for c in sk.constraints {
    if c.kind is Length(..) {
      c.set_value(400.0)
    }
  }
  let rep = sk.solve_after_value_edit(old)
  assert_true(rep.ok(), msg=@debug.to_string(rep))
  for l in sides {
    let (a, b) = line_pts(sk, l)
    near(dist(a, b), 8.0, 1.0e-6, what="side \{l}")
  }
}

///|
/// `k` linkages 60 mm apart, the first fixed, each joined to the one before by two
/// distances.
fn chained(k : Int32) -> (@sketch.Sketch, Map[String, Double]) raise {
  let sk = @sketch.Sketch::new()
  let ids : Array[Array[Int32]] = []
  for i in 0..<k {
    let dx = 60.0 * i.to_double()
    let row = []
    for p in layout {
      row.push(sk.add_point(v(p.0 + dx, p.1)))
    }
    if i == 0 {
      sk.add_constraint(Fix(p=row[0])) |> ignore
    }
    let l = sk.add_line_pts(row[0], row[1])
    sk.add_constraint(Horizontal(l~)) |> ignore
    let joined = []
    if i > 0 {
      let prev = ids[i - 1]
      joined.push((prev[1], row[0]))
      joined.push((prev[4], row[3]))
    }
    for pair in pairs {
      joined.push((row[pair.0], row[pair.1]))
    }
    for pair in joined {
      let (p, q) = pair
      sk.add_constraint(Distance(p~, q~, value=dist(at(sk, p), at(sk, q))))
      |> ignore
    }
    ids.push(row)
  }
  let old = sk.driving_values()
  (sk, old)
}

///|
fn set_last_copy(sk : @sketch.Sketch, new : Array[Double]) -> Unit {
  let n = sk.constraints.length()
  for j, d in new {
    sk.constraints[n - 9 + j].set_value(d)
  }
}

///|
test "small value edits solve as before" {
  let new = [54.0, 59.0, 72.0, 31.0, 78.0, 76.0, 33.0, 61.0, 82.0]
  let (sk, old) = chained(1)
  solved(sk.copy()) |> ignore
  set_last_copy(sk, new)
  let report = sk.solve_after_value_edit(old)
  assert_true(report.keeps_orientation(), msg=@debug.to_string(report))
  for i, pair in pairs {
    near(dist(at(sk, pair.0 + 1), at(sk, pair.1 + 1)), new[i], 1.0e-6)
  }
}

///|
test "a small edit on a large sketch still solves" {
  for k in [40, 80] {
    let (sk, old) = chained(k)
    solved(sk.copy()) |> ignore
    let n = sk.constraints.length()
    let new = Array::makei(9, j => {
      sk.constraints[n - 9 + j].kind.value().unwrap_or(0.0) * 1.02
    })
    set_last_copy(sk, new)
    let report = sk.solve_after_value_edit(old)
    assert_true(report.keeps_orientation(), msg="\{k}")
    let base = 1 + 6 * (k - 1)
    for i, pair in pairs {
      near(dist(at(sk, base + pair.0), at(sk, base + pair.1)), new[i], 1.0e-6)
    }
  }
}

///|
test "nested circles keep their radius order after diameter edits" {
  for swap in [false, true] {
    for dimension_first in [false, true] {
      for drive_inner in [false, true] {
        let sk = @sketch.Sketch::new()
        let outer = sk.add_circle(v(0.0, 0.0), 20.0, c=0)
        let inner = sk.add_circle(v(0.0, 0.0), 10.0, c=0)
        let (a, b) = if swap { (inner, outer) } else { (outer, inner) }
        let wall : @sketch.ConstraintKind = CircleCircleDistance(
          a~,
          b~,
          value=10.0,
          circles=Nested,
          axis=Aligned,
        )
        let diameter : @sketch.ConstraintKind = if drive_inner {
          Diameter(c=inner, value=20.0)
        } else {
          Diameter(c=outer, value=40.0)
        }
        let kinds = if dimension_first {
          [diameter, wall]
        } else {
          [wall, diameter]
        }
        hold_all(sk, kinds) |> ignore
        assert_true(sk.solve().keeps_orientation())
        let di = if dimension_first { 0 } else { 1 }
        let diameters = if drive_inner {
          [50.0, 6.0, 100.0, 20.0]
        } else {
          [24.0, 200.0, 40.0, 30.0]
        }
        for diameter in diameters {
          let rep = edit(sk, di, diameter)
          assert_true(
            rep.keeps_orientation(),
            msg="\{swap} \{dimension_first} \{drive_inner} \{diameter}",
          )
          let want = if drive_inner {
            diameter / 2.0
          } else {
            diameter / 2.0 - 10.0
          }
          near(radius(sk, inner), want, 1.0e-6)
          near(radius(sk, outer) - 10.0, want, 1.0e-6)
        }
      }
    }
  }
}

///|
/// A circle tangent to two lines, inside their angle, when a new dimension moves
/// the end of one of them.
test "adding a length dimension keeps a tangent circle inside the angle" {
  let sk = @sketch.Sketch::new()
  let bottom_left = sk.add_point(v(0.0, 0.0))
  let top_left = sk.add_point(v(0.0, 200.0))
  let top_mid = sk.add_point(v(35.0, 200.0))
  let bottom_right = sk.add_point(v(71.24, 0.0))
  sk.add_line_pts(bottom_left, top_left) |> ignore
  sk.add_line_pts(top_left, top_mid) |> ignore
  let diagonal = sk.add_line_pts(top_mid, bottom_right)
  let bottom = sk.add_line_pts(bottom_left, bottom_right)
  hold_all(sk, [
    Fix(p=bottom_left),
    VerticalPoints(p=bottom_left, q=top_left),
    HorizontalPoints(p=top_left, q=top_mid),
    HorizontalPoints(p=bottom_left, q=bottom_right),
    Distance(p=bottom_left, q=top_left, value=200.0),
  ])
  |> ignore
  let centre = sk.add_point(v(59.27, 10.0))
  let c = sk.add_circle(v(59.27, 10.0), 10.0, c=centre)
  hold_all(sk, [
    Radius(c~, value=10.0),
    Tangent(a=bottom, b=c),
    Tangent(a=diagonal, b=c),
  ])
  |> ignore
  solved(sk) |> ignore
  assert_true(at(sk, centre).x < 71.24)
  let old = sk.driving_values()
  sk.add_constraint(Distance(p=bottom_left, q=bottom_right, value=60.0))
  |> ignore
  let rep = sk.solve_after_value_edit(old)
  assert_true(rep.ok(), msg=@debug.to_string(rep))
  assert_true(at(sk, centre).x < 60.0, msg="\{at(sk, centre).x}")
}
