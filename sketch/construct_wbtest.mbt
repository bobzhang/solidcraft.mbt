// The constructive seed: branches kept on dimension edits, no freezing of points
// that keep a degree of freedom, drags, and hostile input. Ported from
// `crates/sketch/src/construct_tests.rs`.

///|
fn orientation_of(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
) -> Double {
  sign_of((b - a).cross(c - a))
}

///|
/// Fan-triangulated k-gon (diagonals from vertex 0), vertices 0 and 1 fixed,
/// every other dimension scaled by a factor in `lo..hi`; only edits where every
/// fan triangle still exists are kept, so a solution that keeps every
/// orientation always exists. Returns (failed, mirrored) over 500 edits.
fn fan_edits(
  rnd : Lcg,
  k : Int32,
  lo : Double,
  hi : Double,
  on : Bool,
) -> (Int32, Int32) raise {
  let mut failed = 0
  let mut mirrored = 0
  let mut kept = 0
  let turns = Array::makei(k, i => {
    from_angle(i.to_double() / k.to_double() * TAU)
  })
  while kept < 500 {
    let at = turns.map(u => {
      let r = 30.0 + rnd.next() * 10.0
      v(r * u.x, r * u.y)
    })
    fn orient(at : Array[@values.Vec2]) {
      Array::makei(k - 2, i => orientation_of(at[0], at[i + 1], at[i + 2]))
    }

    // The dimension between vertices i and i + 1, and that from vertex 0.
    let side = Array::make(k, 0.0)
    let spoke = Array::make(k, 0.0)
    for i in 1..<k {
      side[i] = at[i].dist(at[(i + 1) % k]) * (lo + rnd.next() * (hi - lo))
    }
    spoke[1] = at[0].dist(at[1])
    for i in 2..<k {
      spoke[i] = at[0].dist(at[i]) * (lo + rnd.next() * (hi - lo))
    }
    spoke[k - 1] = side[k - 1]
    let mut feasible = true
    for i in 1..<(k - 1) {
      let (a, b, c) = (spoke[i], side[i], spoke[i + 1])
      feasible = feasible &&
        a + b > c * 1.02 &&
        a + c > b * 1.02 &&
        b + c > a * 1.02
    }
    if !feasible {
      continue
    }
    kept += 1
    // The sketch is built only for feasible draws: most are rejected.
    let sk = Sketch::new()
    let ids = add_points(sk, at)
    hold_all(sk, [Fix(p=ids[0]), Fix(p=ids[1])])
    for i in 1..<k {
      hold(sk, Distance(p=ids[i], q=ids[(i + 1) % k], value=side[i])) |> ignore
    }
    for i in 2..<(k - 1) {
      hold(sk, Distance(p=ids[0], q=ids[i], value=spoke[i])) |> ignore
    }
    let rep = seeded(on, () => sk.solve())
    if !rep.ok() {
      failed += 1
    } else if orient(ids.map(i => sk.points[i].pos)) != orient(at) {
      mirrored += 1
    }
  }
  (failed, mirrored)
}

///|
let fan_scales : Array[(Double, Double)] = [(0.9, 1.15), (0.7, 1.6), (0.5, 2.5)]

///|
/// Rows of (lo, k, failed, mirrored).
fn fan_table(on : Bool) -> Array[(Double, Int32, Int32, Int32)] raise {
  let rnd : Lcg = { state: 99UL, }
  let out = []
  for scale in fan_scales {
    for k in [4, 5, 6, 8, 12] {
      let (failed, mirrored) = fan_edits(rnd, k, scale.0, scale.1, on)
      out.push((scale.0, k, failed, mirrored))
    }
  }
  out
}

///|
test "fan polygons keep every triangle on dimension edits" {
  let table = fan_table(true)
  assert_true(table.all(row => row.2 == 0 && row.3 == 0), msg=show(table))
}

///|
/// The measurement the seed is judged against: without it, the numerical solve
/// mirrors fan triangles.
test "fan polygons mirror without the seed" {
  let table = fan_table(false)
  assert_true(
    table.iter().any(r => r.0 == 0.5 && r.1 == 12 && r.3 > 100),
    msg=show(table),
  )
}

///|
/// Base fixed, apex near the base, both sides edited; also far from the origin.
fn triangle_edits(on : Bool) -> Array[(Double, Int32, Int32)] raise {
  let rnd : Lcg = { state: 99UL, }
  let out = []
  for off in [0.0, 1.0e4, 1.0e6] {
    let mut flips = 0
    let mut fails = 0
    for _ in 0..<2000 {
      let o = v(off, off)
      let sk = Sketch::new()
      let a = sk.add_point(o)
      let b = sk.add_point(o + v(40.0, 0.0))
      let x = 5.0 + rnd.next() * 30.0
      let c = sk.add_point(o + v(x, 0.05 + rnd.next() * 3.0))
      hold_all(sk, [Fix(p=a), Fix(p=b)])
      let pc = sk.points[c].pos
      hold_all(sk, [
        Distance(p=a, q=c, value=pc.dist(o)),
        Distance(p=b, q=c, value=pc.dist(o + v(40.0, 0.0))),
      ])
      let (r1, r2) = for ;; {
        let r1 = 5.0 + rnd.next() * 60.0
        let r2 = 5.0 + rnd.next() * 60.0
        if r1 + r2 > 41.0 && (r1 - r2).abs() < 39.0 {
          break (r1, r2)
        }
      }
      sk.constraints[2].set_value(r1)
      sk.constraints[3].set_value(r2)
      if !seeded(on, () => sk.solve()).ok() {
        fails += 1
      } else if sk.points[c].pos.y < off {
        flips += 1
      }
    }
    out.push((off, flips, fails))
  }
  out
}

///|
test "triangle edits keep the apex side far from the origin" {
  for row in triangle_edits(true) {
    assert_eq((row.1, row.2), (0, 0), msg="offset \{row.0}")
  }
}

///|
let linkage_true : Array[(Double, Double)] = [
  (0.0, 0.0),
  (40.0, 0.0),
  (18.0, 30.0),
  (8.0, 55.0),
  (52.0, 48.0),
  (30.0, 80.0),
]

///|
let linkage_pairs : Array[(Int32, Int32)] = [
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
/// Two triangles joined by three links: no point beyond the first triangle has
/// two loci on placed points, so the seed must leave them to the numerical solve
/// (projecting each onto its one locus would freeze a point that still has a
/// degree of freedom).
fn linked_triangles() -> (Sketch, Array[Int32]) raise {
  let sk = Sketch::new()
  let ids = []
  for i, p in linkage_true {
    let at = if i == 0 {
      v(p.0, p.1)
    } else {
      v(
        p.0 + 1.5 * ((i * 7 % 5).to_double() - 2.0),
        p.1 - 1.2 * ((i * 3 % 4).to_double() - 1.5),
      )
    }
    ids.push(sk.add_point(at))
  }
  hold(sk, Fix(p=ids[0])) |> ignore
  let l = sk.add_line_pts(ids[0], ids[1])
  hold(sk, Horizontal(l~)) |> ignore
  for pair in linkage_pairs {
    let (a, b) = pair
    let (ta, tb) = (linkage_true[a], linkage_true[b])
    hold(
      sk,
      Distance(p=ids[a], q=ids[b], value=v(ta.0, ta.1).dist(v(tb.0, tb.1))),
    )
    |> ignore
  }
  (sk, ids)
}

///|
/// The linkage with every distance scaled by 0.5–2.5×.
fn edited_linkage(rnd : Lcg) -> Sketch raise {
  let (sk, _) = linked_triangles()
  for c in sk.constraints {
    if c.kind.value() is Some(value) {
      c.set_value(value * (0.5 + rnd.next() * 2.0))
    }
  }
  sk
}

///|
/// Pinning the base triangle exactly can leave the numerical solve stuck on the
/// rest where the plain start solves; the solve then falls back to the plain
/// start, so the seed never loses a solution.
test "edited linkages never fail where the plain start solves" {
  let rnd : Lcg = { state: 7UL, }
  let lost = []
  for i in 0..<500 {
    let sk = edited_linkage(rnd)
    let on = seeded(true, () => sk.copy().solve()).ok()
    let off = seeded(false, () => sk.copy().solve()).ok()
    if off && !on {
      lost.push(i)
    }
  }
  assert_eq(lost, [])
}

///|
/// An edited linkage (case 28 of the family above) where the solve from the
/// seeded start alone fails and the plain start solves.
test "edited linkage the seeded start alone cannot solve" {
  let (sk, _) = linked_triangles()
  let values = [
    46.108603805595436, 66.03877723361462, 44.29474034815241, 49.872556594908566,
    70.62035270311223, 42.30949365900061, 95.95247718421143, 62.63491114263336, 39.69273507189351,
  ]
  let mut k = 0
  for c in sk.constraints {
    if c.kind.value() is Some(_) {
      c.set_value(values[k])
      k += 1
    }
  }
  assert_eq(k, 9)
  let rep = solve_both(sk)
  assert_true(rep.ok(), msg=show(rep))
}

///|
test "triconnected linkage still solves exactly" {
  let (sk, ids) = linked_triangles()
  let s = seed_of(sk)
  assert_eq(s.placed_by[ids[0]], Some(Given))
  assert_true(crossed(s.placed_by[ids[1]]))
  assert_true(crossed(s.placed_by[ids[2]]))
  for p in ids[3:] {
    assert_eq(s.placed_by[p], None, msg="point \{p} has one locus only")
  }
  let rep = solve_both(sk)
  assert_true(rep.ok(), msg=show(rep))
  assert_eq(rep.dof, 0)
  for c in sk.constraints {
    if c.kind is Distance(p~, q~, value~) {
      let error = (sk.points[p].pos.dist(sk.points[q].pos) - value).abs()
      assert_true(error < 1.0e-9, msg="\{error}")
    }
  }
}

///|
/// n×n grid, origin fixed, every row and column edge horizontal or vertical with
/// a distance, started ±1 mm off.
fn grid(n : Int32) -> Sketch raise {
  let sk = Sketch::new()
  let rnd : Lcg = { state: 12345UL, }
  let id = []
  for r in 0..<n {
    let row = []
    for c in 0..<n {
      let j = if r == 0 && c == 0 {
        v(0.0, 0.0)
      } else {
        let x = rnd.next() * 2.0 - 1.0
        v(x, rnd.next() * 2.0 - 1.0)
      }
      row.push(sk.add_point(v(c.to_double() * 10.0, r.to_double() * 10.0) + j))
    }
    id.push(row)
  }
  hold(sk, Fix(p=id[0][0])) |> ignore
  for r in 0..<n {
    for c in 0..<(n - 1) {
      let (p, q) = (id[r][c], id[r][c + 1])
      let l = sk.add_line_pts(p, q)
      hold_all(sk, [Horizontal(l~), Distance(p~, q~, value=10.0)])
    }
  }
  for c in 0..<n {
    for r in 0..<(n - 1) {
      let (p, q) = (id[r][c], id[r + 1][c])
      let l = sk.add_line_pts(p, q)
      hold_all(sk, [Vertical(l~), Distance(p~, q~, value=10.0)])
    }
  }
  sk
}

///|
test "grid from a perturbed start is constructed whole" {
  let sk = grid(20)
  let s = seed_of(sk)
  // Point 0 is the sketch origin, point 1 the fixed grid corner.
  assert_eq(s.placed_by[1], Some(Given))
  for i in 2..<s.placed_by.length() {
    assert_true(crossed(s.placed_by[i]), msg="\{i}")
  }
  let rep = solve_both(sk)
  assert_true(rep.ok(), msg=show(rep))
  assert_eq(rep.dof, 0)
  for i in 1..<sk.points.length() {
    let want = v(
      ((i - 1) % 20).to_double() * 10.0,
      ((i - 1) / 20).to_double() * 10.0,
    )
    assert_true(sk.points[i].pos.dist(want) < 1.0e-9, msg="\{i}")
  }
}

///|
/// Every grid point is constructed from two loci that cross and its rows hold
/// there: the numerical solve gets no unknown, and the rank analysis eliminates
/// them all.
test "constructed grid leaves nothing to the numerical solve" {
  let sk = grid(20)
  let whole = sk.copy()
  lm_vars.val = 0
  let rep = seeded(true, () => whole.solve())
  assert_eq(lm_vars.val, 0)
  assert_true(
    rep.ok() && rep.dof == 0 && rep.point_determined.all(d => d),
    msg=show(rep),
  )
  // Without the seed it solves all of them, to the same outcome.
  let plain = sk.copy()
  let without = seeded(false, () => plain.solve())
  assert_eq(lm_vars.val, 2 * (20 * 20 - 1))
  assert_eq(without.status, rep.status)
  assert_eq(without.dof, rep.dof)
  assert_eq(without.point_determined, rep.point_determined)
  for i, a in whole.points {
    assert_true(a.pos.dist(plain.points[i].pos) < 1.0e-6)
  }
}

///|
/// A point the construction cannot place (one locus only) is all the numerical
/// solve iterates on: the constructed grid it hangs off stays where the seed put
/// it, as constants.
test "the numerical solve iterates on what the construction leaves" {
  let sk = grid(8)
  let corner = sk.points.length() - 1
  let q = sk.add_point(sk.points[corner].pos + v(7.0, 0.0))
  hold(sk, Distance(p=corner, q~, value=5.0)) |> ignore
  lm_vars.val = 0
  let rep = seeded(true, () => sk.copy().solve())
  assert_eq(lm_vars.val, 2, msg="only the hanging point")
  assert_true(rep.ok() && rep.dof == 1, msg=show(rep))
  assert_true(!rep.point_determined[q] && rep.point_determined[corner])
  // The outcome is the one of the unseeded solve, which iterates on every point.
  solve_both(sk) |> ignore
}

///|
/// A pinned solve that fails is followed by one whole-component solve, from where
/// the component would have started without the seed: never again from the seeded
/// start it failed from. Here the hanging point is held at two distances from one
/// corner.
test "a failed pinned solve is retried once" {
  let sk = grid(4)
  let corner = sk.points.length() - 1
  let q = sk.add_point(sk.points[corner].pos + v(7.0, 0.0))
  hold_all(sk, [
    Distance(p=corner, q~, value=5.0),
    Distance(p=corner, q~, value=9.0),
  ])
  lm_runs.val = 0
  let rep = seeded(true, () => sk.copy().solve())
  assert_false(rep.ok(), msg=show(rep))
  assert_eq(lm_runs.val, 2, msg="the pinned solve and the unseeded retry")
}

///|
/// Move point `q` to `to` holding it, as a drag does; `reference` from before the
/// move. The sketch after it, and whether it solved.
fn drag(
  sk : Sketch,
  q : Int32,
  to : @values.Vec2,
  with_reference : Bool,
  on~ : Bool = true,
) -> Sketch {
  let before = current_points(sk)
  let t = sk.copy()
  t.points[q].pos = to
  let hold : Hold = { points: [q], radii: [], }
  let reference = if with_reference { Some(before) } else { None }
  let rep = seeded(on, () => t.solve_with(hold~, reference?))
  if rep.ok() {
    t
  } else {
    sk
  }
}

///|
test "dragging a base across and back returns to the start" {
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(40.0, 0.0))
  let c = sk.add_point(v(20.0, 15.0))
  hold_all(sk, [
    Fix(p=a),
    Distance(p=a, q=c, value=25.0),
    Distance(p=b, q=c, value=25.0),
  ])
  let start = sk.points[c].pos
  fn side_of(sk : Sketch) {
    orientation_of(sk.points[a].pos, sk.points[b].pos, sk.points[c].pos)
  }

  for with_reference in [true, false] {
    let t = drag(sk, b, v(-40.0, 0.0), with_reference)
    assert_eq(t.points[b].pos, v(-40.0, 0.0))
    // Measured on the moved base, the apex has already changed side: only the
    // reference knows which side it was on.
    if with_reference {
      assert_eq(side_of(t), side_of(sk), msg="the apex kept its side")
    }
    let t = drag(t, b, v(40.0, 0.0), with_reference)
    assert_eq(t.points[b].pos, v(40.0, 0.0))
    assert_true(t.points[c].pos.dist(start) < 1.0e-7)
  }
}

///|
/// Two-link arm: shoulder fixed, hand held at the cursor, one-jump drags along
/// paths clear of the arm's singular poses. The links are dimensioned, or
/// (`equal`) the upper arm is and the forearm is held equal to it. Returns elbow
/// flips over 1000 drags, seeded and on the reference.
fn elbow_flips(equal : Bool) -> Int32 raise {
  let rnd : Lcg = { state: 11UL, }
  let (a, b) = if equal { (25.0, 25.0) } else { (30.0, 20.0) }
  let (lo, hi) = (a - b + 3.0, a + b - 3.0)
  let mut flips = 0
  let mut kept = 0
  while kept < 1000 {
    let th1 = rnd.next() * TAU
    let bend = 0.4 + rnd.next() * 2.2
    let bend = bend * rnd.sign()
    let v2 = from_angle(th1).scale(a)
    let v3 = v2 + from_angle(th1 + bend).scale(b)
    let tr = lo + rnd.next() * (hi - lo)
    let to = from_angle(rnd.next() * TAU).scale(tr)
    let mut clear = true
    for i in 0..<=100 {
      let r = (v3 + (to - v3).scale(i.to_double() / 100.0)).len()
      clear = clear && r >= lo && r <= hi
    }
    if !clear {
      continue
    }
    kept += 1
    let sk = Sketch::new()
    let p1 = sk.add_point(v(0.0, 0.0))
    let p2 = sk.add_point(v2)
    let p3 = sk.add_point(v3)
    hold(sk, Fix(p=p1)) |> ignore
    let upper = sk.add_line_pts(p1, p2)
    let fore = sk.add_line_pts(p2, p3)
    hold_all(
      sk,
      if equal {
        [Length(l=upper, value=a), Equal(a=upper, b=fore)]
      } else {
        [Distance(p=p1, q=p2, value=a), Distance(p=p2, q=p3, value=b)]
      },
    )
    fn side_of(sk : Sketch) {
      orientation_of(sk.points[p1].pos, sk.points[p3].pos, sk.points[p2].pos)
    }

    if side_of(drag(sk, p3, to, true)) != side_of(sk) {
      flips += 1
    }
  }
  flips
}

///|
test "one jump drag keeps the elbow with the reference" {
  assert_eq(elbow_flips(false), 0)
}

///|
/// The forearm's length comes from an Equal to the dimensioned upper arm: the
/// seed reads it, so a one-jump drag keeps the elbow too.
test "one jump drag keeps an equal linked elbow" {
  assert_eq(elbow_flips(true), 0)
}

///|
/// A fillet in a corner: L1 horizontal from a fixed end, arc tangent to L1 and
/// L2, radius 5.
fn corner_fillet() -> (Sketch, Int32, Int32, Int32) raise {
  let sk = Sketch::new()
  let l1 = sk.add_line(v(40.0, 0.0), v(5.0, 0.0))
  let (s1, e1) = ends_of(sk, l1)
  let l2 = sk.add_line(v(0.0, 5.0), v(0.0, 80.0))
  let (s2, e2) = ends_of(sk, l2)
  let arc = sk.add_arc(v(5.0, 5.0), v(0.0, 5.0), v(5.0, 0.0), a=s2, b=e1)
  let c = centre_of(sk, arc)
  hold_all(sk, [
    Fix(p=s1),
    Horizontal(l=l1),
    Radius(c=arc, value=5.0),
    Tangent(a=l1, b=arc),
    Tangent(a=l2, b=arc),
  ])
  (sk, c, e2, s2)
}

///|
test "solved fillet stays put and stays in its corner while dragged" {
  let (sk, c, e2, s2) = corner_fillet()
  let before = current_points(sk)
  assert_true(solve_both(sk).ok())
  for i, p in sk.points {
    assert_true(p.pos.dist(before[i]) < 1.0e-9, msg="\{p.id} moved")
  }
  fn inside(sk : Sketch) {
    let cc = sk.points[c].pos
    let s = sk.points[s2].pos
    let e = sk.points[e2].pos
    cc.y > 0.0 && (e - s).cross(cc - s) < 0.0
  }

  for to in [v(-30.0, 75.0), v(20.0, 75.0), v(-60.0, 40.0), v(0.0, 80.0)] {
    for with_reference in [false, true] {
      let mut t = sk.copy()
      for k in 1..<=10 {
        let from = t.points[e2].pos
        let at = from + (to - from).scale(k.to_double() / 10.0)
        t = drag(t, e2, at, with_reference)
        assert_true(inside(t), msg="centre left the corner")
      }
    }
  }
}

///|
test "hostile input neither panics nor changes the report" {
  let nan = @double.not_a_number
  let inf = @double.infinity
  let cases : Array[(Sketch, Int32, Int32, Int32) -> Unit] = [
    (sk, _a, _b, _l) => sk.constraints[1].set_value(nan),
    (sk, _a, _b, _l) => sk.constraints[2].set_value(inf),
    (sk, _a, _b, _l) => sk.constraints[3].set_value(1.0e300),
    (sk, _a, _b, _l) => sk.constraints[2].set_value(-4.0),
    (sk, _a, _b, _l) => sk.constraints[3].set_value(0.0),
    (sk, _a, b, _l) => sk.points[b].pos = v(nan, 1.0),
    (sk, a, _b, _l) => sk.points[a].pos = v(inf, 0.0),
    (sk, _a, b, _l) => sk.points[b].pos = v(1.0e300, -1.0e300),
    (sk, _a, b, _l) => hold_raw(sk, Distance(p=b, q=999, value=3.0)),
    (sk, a, _b, _l) => hold_raw(sk, DistanceX(p=a, q=2147483647, value=3.0)),
    (sk, _a, _b, _l) => hold_raw(sk, Horizontal(l=77)),
    (sk, _a, b, _l) => hold_raw(sk, Coincident(p=b, q=b)),
    (sk, _a, _b, l) => hold_raw(sk, Length(l~, value=nan)),
    (sk, a, b, _l) => hold_raw(sk, DistanceY(p=a, q=b, value=-inf)),
    // Not in the original: an index here can be negative.
    (sk, _a, b, _l) => hold_raw(sk, Distance(p=b, q=-1, value=3.0)),
  ]
  for i, case in cases {
    let sk = Sketch::new()
    let a = sk.add_point(v(10.0, 0.0))
    let b = sk.add_point(v(5.0, 8.0))
    let l = sk.add_line_pts(0, a)
    hold_all(sk, [
      Horizontal(l~),
      Distance(p=0, q=a, value=10.0),
      Distance(p=0, q=b, value=9.0),
      Distance(p=a, q=b, value=9.0),
    ])
    case(sk, a, b, l)
    let mask = given_points(sk)
    mask.push(true)
    let s = seed_with(
      sk,
      mask,
      Some([v(nan, 0.0)]),
      false,
      points_on_curves(sk),
    )
    for p in s.pos {
      if p is Some(p) {
        assert_true(p.is_finite(), msg="case \{i}")
      }
    }
    let n = sk.points.length()
    let references : Array[Array[@values.Vec2]?] = [
      None,
      Some([v(0.0, 0.0)]),
      Some(Array::make(n, v(nan, inf))),
      Some(Array::make(n + 3, v(0.0, 0.0))),
    ]
    for reference in references {
      let hold : Hold = { points: [2147483647], radii: [2147483647], }
      solve_both(sk.copy(), hold~, reference?) |> ignore
    }
  }
}

///|
/// A point whose second anchor is placed after it was first examined (it comes
/// earlier in the point list than that anchor) is examined again and placed.
test "points out of dependency order are seeded" {
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let d = sk.add_point(v(-10.0, 25.0))
  let b = sk.add_point(v(40.0, 0.0))
  let c = sk.add_point(v(20.0, 15.0))
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Distance(p=a, q=c, value=26.0),
    Distance(p=b, q=c, value=26.0),
    Distance(p=a, q=d, value=28.0),
    Distance(p=c, q=d, value=30.0),
  ])
  let s = seed_of(sk)
  assert_true(crossed(s.placed_by[c]), msg=show(s))
  assert_eq(s.placed_by[d], Some(TwoLoci(a~, b=c, transversal=true)))
}

///|
/// Tangency and concentricity are judged on the loci's own size, not on how far
/// from the origin they are.
test "far from the origin a flat triangle still has two branches" {
  // Apex 0.05 mm above a 40 mm base, 1e5 mm from the origin.
  let o = v(1.0e5, 1.0e5)
  let sk = Sketch::new()
  let a = sk.add_point(o)
  let b = sk.add_point(o + v(40.0, 0.0))
  let c = sk.add_point(o + v(20.0, 0.05))
  let r = v(20.0, 0.05).len()
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Distance(p=a, q=c, value=r),
    Distance(p=b, q=c, value=r),
  ])
  let s = seed_of(sk)
  assert_eq(s.placed_by[c], Some(TwoLoci(a~, b~, transversal=true)))
  assert_true(
    s.pos[c] is Some(p) && p.dist(o + v(20.0, 0.05)) < 1.0e-6,
    msg=show(s.pos[c]),
  )

  // Circles about centres 1 mm apart, 1e6 mm from the origin, are not
  // concentric.
  let o = v(1.0e6, 1.0e6)
  let sk = Sketch::new()
  let a = sk.add_point(o)
  let b = sk.add_point(o + v(1.0, 0.0))
  let c = sk.add_point(o + v(0.4, -9.0))
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Distance(p=a, q=c, value=10.0),
    Distance(p=b, q=c, value=10.0),
  ])
  let s = seed_of(sk)
  assert_eq(s.placed_by[c], Some(TwoLoci(a~, b~, transversal=true)))
  assert_true(
    s.pos[c] is Some(p) && p.dist(o + v(0.5, -(100.0 - 0.25).sqrt())) < 1.0e-6,
    msg=show(s.pos[c]),
  )
}

///|
/// Loci that only touch leave the point where it was: the solve is exactly the
/// unseeded one.
test "touching loci are left to the numerical solve" {
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(40.0, 0.0))
  let c = sk.add_point(v(18.0, 3.0))
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Distance(p=a, q=c, value=15.0),
    Distance(p=b, q=c, value=25.0),
  ])
  let s = seed_of(sk)
  assert_eq(s.placed_by[c], Some(TwoLoci(a~, b~, transversal=false)))
  assert_solves_as_unseeded(sk)
}

///|
fn assert_solves_as_unseeded(sk : Sketch) -> Unit raise {
  let on = sk.copy()
  let off = sk.copy()
  let with_seed = on.solve()
  let without = seeded(false, () => off.solve())
  assert_eq(on.points, off.points)
  assert_eq(with_seed.status, without.status)
  assert_eq(with_seed.iterations, without.iterations)
}

///|
/// The canonical bracket (Owen's articulation-pair case) behind a row–column
/// point, with a point on top: O2 is placed by propagation (level with O1, under
/// F), P Q R only by the decomposition (none has two placed neighbours), and S by
/// propagation again (level with P, under Q: relations the decomposition does not
/// combine). Returns the sketch and [O1, F, O2, P, Q, R, S].
fn bracket_chain() -> (Sketch, Array[Int32]) raise {
  let truth = [
    v(0.0, 0.0),
    v(60.0, 40.0),
    v(60.0, 0.0),
    v(10.0, 30.0),
    v(45.0, 35.0),
    v(25.0, 55.0),
    v(45.0, 30.0),
  ]
  let sk = Sketch::new()
  let ids = []
  for i, t in truth {
    // The free points start a few mm off, as after an edit.
    let off = if i < 2 {
      v(0.0, 0.0)
    } else {
      v(1.5 * (i.to_double() - 4.0), 1.0 - 0.5 * i.to_double())
    }
    ids.push(sk.add_point(t + off))
  }
  let (o1, f, o2, p) = (ids[0], ids[1], ids[2], ids[3])
  let (q, s) = (ids[4], ids[6])
  hold_all(sk, [
    Fix(p=o1),
    Fix(p=f),
    HorizontalPoints(p=o1, q=o2),
    VerticalPoints(p=f, q=o2),
    HorizontalPoints(p~, q=s),
    VerticalPoints(p=q, q=s),
  ])
  for pair in [(3, 4), (4, 5), (3, 5), (0, 3), (0, 5), (2, 4)] {
    let (a, b) = pair
    hold(sk, Distance(p=ids[a], q=ids[b], value=truth[a].dist(truth[b])))
    |> ignore
  }
  (sk, ids)
}

///|
test "propagation and decomposition interleave" {
  let (sk, ids) = bracket_chain()
  let out = seed_of(sk)
  for x in ids[:2] {
    assert_eq(out.placed_by[x], Some(Given))
  }
  assert_true(crossed(out.placed_by[ids[2]]), msg=show(out))
  for x in ids[3:6] {
    assert_eq(out.placed_by[x], Some(Clustered), msg="point \{x}")
  }
  assert_eq(
    out.placed_by[ids[6]],
    Some(TwoLoci(a=ids[3], b=ids[4], transversal=true)),
  )
  let rep = solve_both(sk)
  assert_true(rep.ok() && rep.dof == 0, msg=show(rep))
  assert_eq(rep.iterations, 0, msg="every point constructed exactly")
}

///|
/// A cluster that only fits at a touching intersection is not merged: its points
/// are left to the numerical solve, as a touching pair of loci is.
test "touching cluster merges are left to the numerical solve" {
  // P fixed; rigid triangle P Q R; Q–R at a DistanceX. Equal to |QR|, it holds
  // only with Q–R level: turning the triangle onto it is a tangency.
  fn build(dx : Double) -> (Sketch, Int32, Int32) raise {
    let sk = Sketch::new()
    let ids = add_points(sk, [v(10.0, 10.0), v(0.0, -21.0), v(31.0, -17.0)])
    hold(sk, Fix(p=ids[0])) |> ignore
    let truth = [v(10.0, 10.0), v(-2.0, -20.0), v(30.0, -20.0)]
    for pair in [(0, 1), (1, 2), (0, 2)] {
      let (a, b) = pair
      hold(sk, Distance(p=ids[a], q=ids[b], value=truth[a].dist(truth[b])))
      |> ignore
    }
    hold(sk, DistanceX(p=ids[1], q=ids[2], value=dx)) |> ignore
    (sk, ids[1], ids[2])
  }

  let (sk, q, r) = build(32.0)
  let out = seed_of(sk)
  assert_eq((out.placed_by[q], out.placed_by[r]), (None, None))
  assert_solves_as_unseeded(sk)
  // Shorter: the triangle turns onto it at a crossing and is placed.
  let (sk, q, r) = build(31.0)
  let out = seed_of(sk)
  assert_eq(
    (out.placed_by[q], out.placed_by[r]),
    (Some(Clustered), Some(Clustered)),
  )
}

///|
/// The seed does not depend on the order of the constraints.
fn assert_order_does_not_matter(sk : Sketch, what : String) -> Unit raise {
  let forward = seed_of(sk)
  sk.constraints = sk.constraints.rev()
  assert_eq(seed_of(sk), forward, msg=what)
  let n = sk.constraints.length()
  let kinds = sk.constraints
  sk.constraints = Array::makei(n, i => kinds[(i + n / 3) % n])
  assert_eq(seed_of(sk), forward, msg=what)
}

///|
test "seed is independent of constraint order" {
  assert_order_does_not_matter(grid(6), "grid")
  assert_order_does_not_matter(linked_triangles().0, "linkage")
  assert_order_does_not_matter(bracket_chain().0, "bracket")
}

///|
/// A reference taken before points were appended covers the points it has; one
/// longer than the point list is ignored.
test "short reference covers its points and long one is ignored" {
  fn hand_moved(extra : Int32) -> (Double, Double) raise {
    let sk = Sketch::new()
    let p1 = sk.add_point(v(0.0, 0.0))
    let p2 = sk.add_point(v(0.0, 30.0))
    let p3 = sk.add_point(v(20.0, 30.0))
    hold_all(sk, [
      Fix(p=p1),
      Distance(p=p1, q=p2, value=30.0),
      Distance(p=p2, q=p3, value=20.0),
    ])
    fn side_of() {
      orientation_of(sk.points[p1].pos, sk.points[p3].pos, sk.points[p2].pos)
    }

    let reference = current_points(sk)
    let start = side_of()
    sk.add_point(v(5.0, 5.0)) |> ignore
    sk.points[p3].pos = v(-20.0, 30.0)
    for _ in 0..<extra {
      reference.push(v(0.0, 0.0))
    }
    let hold : Hold = { points: [p3], radii: [], }
    assert_true(solve_both(sk, hold~, reference~).ok())
    (start, side_of())
  }

  // Shorter than the sketch (a point appended since): the elbow keeps its side.
  let (start, after) = hand_moved(0)
  assert_eq(after, start)
  // Longer than the sketch: ignored, the orientation comes from the moved hand.
  let (start, after) = hand_moved(5)
  assert_not_eq(after, start)
}

///|
/// Propagation placing a point the second bracket hangs on extends the graph: one
/// build.
test "the decomposition graph is reused across rounds" {
  // `bracket_chain` with a second bracket on S (placed by propagation after the
  // first decomposition) and Q: P' Q' R' rigid, |S P'|, |S R'|, |Q Q'|.
  let (sk, chain) = bracket_chain()
  let truth = [v(70.0, 20.0), v(85.0, 40.0), v(65.0, 50.0)]
  let ids = add_points(sk, truth.map(t => t + v(1.0, -1.5)))
  let (s, q) = (chain[6], chain[4])
  let (at_s, at_q) = (v(45.0, 30.0), v(45.0, 35.0))
  hold_all(sk, [
    Distance(p=ids[0], q=ids[1], value=truth[0].dist(truth[1])),
    Distance(p=ids[1], q=ids[2], value=truth[1].dist(truth[2])),
    Distance(p=ids[0], q=ids[2], value=truth[0].dist(truth[2])),
    Distance(p=s, q=ids[0], value=at_s.dist(truth[0])),
    Distance(p=s, q=ids[2], value=at_s.dist(truth[2])),
    Distance(p=q, q=ids[1], value=at_q.dist(truth[1])),
  ])
  let builds = graph_builds.val
  let out = seed_of(sk)
  assert_eq(graph_builds.val - builds, 1, msg="one graph for both rounds")
  for x in ids {
    assert_eq(out.placed_by[x], Some(Clustered), msg="point \{x}")
  }
  let rep = solve_both(sk)
  assert_true(rep.ok() && rep.dof == 0 && rep.iterations == 0, msg=show(rep))
}

///|
/// A long chain of dimensioned links hanging off a fixed point: every free point
/// keeps a degree of freedom and no cluster of three points is rigid, so no graph
/// is built.
test "no graph is built where the decomposition can place nothing" {
  let sk = Sketch::new()
  let mut prev = sk.add_point(v(0.0, 0.0))
  hold(sk, Fix(p=prev)) |> ignore
  for i in 1..<300 {
    let p = sk.add_point(v(i.to_double() * 10.0, (i % 3).to_double()))
    hold(sk, Distance(p=prev, q=p, value=10.0)) |> ignore
    prev = p
  }
  let builds = graph_builds.val
  let out = seed_of(sk)
  assert_eq(graph_builds.val - builds, 0)
  // The sketch's origin and the fixed end are given.
  for i in 2..<out.placed_by.length() {
    assert_eq(out.placed_by[i], None)
  }
}

///|
/// A dimensioned rectangle 10 high at `o`, floating.
fn add_rectangle(sk : Sketch, o : @values.Vec2, width : Double) -> Unit raise {
  let ps = add_points(sk, [
    o,
    o + v(20.0, 0.0),
    o + v(20.0, 10.0),
    o + v(0.0, 10.0),
  ])
  for i in 0..<4 {
    let l = sk.add_line_pts(ps[i], ps[(i + 1) % 4])
    hold_all(
      sk,
      if i % 2 == 0 {
        [Horizontal(l~), Length(l~, value=width)]
      } else {
        [Vertical(l~), Length(l~, value=10.0)]
      },
    )
  }
}

///|
/// Dimensioned rectangles that float (no fixed point) are oriented clusters.
/// Solved, they hold at their reference and no graph is built; after a width edit
/// the edited one is floated by its reference pose (it keeps its centre) and the
/// others are left alone.
test "floating rectangles are placed by their reference pose" {
  let sk = Sketch::new()
  for k in 0..<50 {
    add_rectangle(sk, v(k.to_double() * 30.0, 100.0), 20.0)
  }
  let builds = graph_builds.val
  let out = seed_of(sk)
  assert_eq(graph_builds.val - builds, 0)
  for i in 1..<out.placed_by.length() {
    assert_eq(out.placed_by[i], None)
  }
  // The first rectangle made 26 wide (bottom and top).
  sk.constraints[1].set_value(26.0)
  sk.constraints[5].set_value(26.0)
  let out = seed_of(sk)
  assert_eq(graph_builds.val - builds, 1)
  // Past the sketch's origin: the first rectangle 3 wider on each side; the
  // others, already at their reference pose, are left alone.
  for i in 1..<sk.points.length() {
    if i <= 4 {
      let p = sk.points[i].pos
      assert_eq(out.placed_by[i], Some(Float), msg="point \{i}")
      let want = p + v(if p.x > 10.0 { 3.0 } else { -3.0 }, 0.0)
      assert_true(
        out.pos[i] is Some(at) && at.dist(want) < 1.0e-9,
        msg="point \{i}",
      )
    } else {
      assert_eq(out.placed_by[i], None, msg="point \{i}")
    }
  }
  let rep = solve_both(sk)
  assert_true(rep.ok() && rep.dof == 100 && rep.iterations == 0, msg=show(rep))
}

///|
/// Readings of one pair that disagree are left to the numerical solve, whatever
/// the order of the constraints.
test "conflicting readings of one pair do not depend on order" {
  let (sk, ids) = bracket_chain()
  let (p, q) = (ids[3], ids[4])
  hold_all(sk, [Distance(p~, q~, value=25.0), Distance(p~, q~, value=30.0)])
  let forward = seed_of(sk)
  sk.constraints = sk.constraints.rev()
  assert_eq(seed_of(sk), forward)
  // Neither end is seeded by a cluster, nor floated with one (P with the triangle
  // O1 P R).
  for x in [p, q] {
    assert_false(
      forward.placed_by[x] is Some(Clustered | Float),
      msg="point \{x}",
    )
  }
}

///|
/// A cluster placement must hold every relation of the point, as a propagated one
/// does.
test "inconsistent offsets are not placed" {
  // B: 30 right of A, 40 above it, and 60 from it (50 would hold). C hangs off A
  // and B.
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(31.0, 39.0))
  let c = sk.add_point(v(60.0, 0.0))
  hold_all(sk, [
    Fix(p=a),
    DistanceX(p=a, q=b, value=30.0),
    DistanceY(p=a, q=b, value=40.0),
    Distance(p=a, q=b, value=60.0),
    Distance(p=a, q=c, value=60.0),
    Distance(p=b, q=c, value=50.0),
  ])
  let out = seed_of(sk)
  assert_eq((out.placed_by[b], out.placed_by[c]), (None, None))
}

///|
/// A given point is a constant for the solve: never placed, even when out of
/// range.
test "given points are never placed" {
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(40.0, 50.0))
  hold_all(sk, [Fix(p=a), Fix(p=b)])
  let g = sk.points.length()
  sk.points.push(SPoint::at("far", v(2.0e9, 0.0), fixed=true))
  let d = sk.add_point(v(20.0, 30.0))
  // Level with A, under B: the row and the column cross at (40, 0), no branch to
  // pick.
  hold_raw(sk, HorizontalPoints(p=a, q=g))
  hold_raw(sk, VerticalPoints(p=b, q=g))
  hold_raw(sk, Distance(p=g, q=d, value=30.0))
  hold_raw(sk, Distance(p=a, q=d, value=36.0))
  assert_true(given_points(sk)[g])
  let out = seed_of(sk)
  assert_eq((out.pos[g], out.placed_by[g]), (None, None))
  assert_eq(out.placed_by[d], None, msg="nothing is built on it")
}

///|
/// A component the seed did not move is solved once, also when it fails: the
/// plain-start retry only runs where the seed moved the start.
test "an unseeded failing component is not solved twice" {
  // A triangle the seed places, and two free points held 10 and 20 apart.
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(40.0, 0.0))
  let c = sk.add_point(v(21.0, 14.0))
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Distance(p=a, q=c, value=25.0),
    Distance(p=b, q=c, value=25.0),
  ])
  fn pair(sk : Sketch) -> Unit raise {
    let p = sk.add_point(v(100.0, 0.0))
    let q = sk.add_point(v(130.0, 7.0))
    hold_all(sk, [Distance(p~, q~, value=10.0), Distance(p~, q~, value=20.0)])
  }

  pair(sk)
  let alone = Sketch::new()
  pair(alone)
  let pair_alone = seeded(false, () => alone.solve())
  let with_seed = sk.solve()
  assert_true(!with_seed.ok() && !pair_alone.ok())
  assert_true(pair_alone.iterations > 0)
  assert_eq(
    with_seed.iterations,
    pair_alone.iterations,
    msg="the triangle takes none, the pair is solved once",
  )
}

///|
/// Distances between pairs of points, each its current length times `scale`.
fn dimension(sk : Sketch, pairs : Array[(Int32, Int32, Double)]) -> Unit raise {
  for pair in pairs {
    let (p, q, scale) = pair
    let value = sk.points[p].pos.dist(sk.points[q].pos) * scale
    hold(sk, Distance(p~, q~, value~)) |> ignore
  }
}

///|
/// A floated pose is a guess at free motion: it seeds the solver but nothing is
/// built on it. Two triangles pinned at fixed P and Q, both edited, joined by two
/// links (no freedom left): B is not built on A's guess (and then rejected
/// against it), it is floated too.
test "a floated pose anchors nothing" {
  let sk = Sketch::new()
  let a = add_points(sk, [v(0.0, 0.0), v(10.0, 5.0), v(5.0, 12.0)])
  let b = add_points(sk, [v(40.0, 0.0), v(30.0, 5.0), v(35.0, 12.0)])
  hold_all(sk, [Fix(p=a[0]), Fix(p=b[0])])
  for t in [a, b] {
    dimension(sk, [(t[0], t[1], 1.0), (t[1], t[2], 1.1), (t[2], t[0], 1.0)])
  }
  dimension(sk, [(a[1], b[1], 1.0), (a[2], b[2], 1.0)])
  let out = seed_of(sk)
  for x in [a[1], a[2], b[1], b[2]] {
    assert_eq(out.placed_by[x], Some(Float), msg="point \{x}")
  }
  let rep = solve_both(sk)
  assert_true(rep.ok() && rep.dof == 0, msg=show(rep))
}

///|
/// A float is pinned only at a point the seed accepted: the bracket's P is
/// constructed by the decomposition but breaks a midpoint the decomposition does
/// not combine with it, so it is not accepted, and the edited triangle hanging
/// off P is not floated about the rejected position.
test "floats are pinned only at accepted points" {
  let sk = Sketch::new()
  let ids = add_points(sk, [
    v(0.0, 0.0),
    v(60.0, 0.0),
    v(10.0, 30.0),
    v(45.0, 35.0),
    v(25.0, 55.0),
  ])
  let (o1, o2, p, q) = (ids[0], ids[1], ids[2], ids[3])
  let r = ids[4]
  hold_all(sk, [Fix(p=o1), Fix(p=o2)])
  dimension(sk, [
    (p, q, 1.0),
    (q, r, 1.0),
    (p, r, 1.0),
    (o1, p, 1.0),
    (o1, r, 1.0),
    (o2, q, 1.0),
  ])
  let qr = sk.add_line_pts(q, r)
  hold(sk, Midpoint(p~, l=qr)) |> ignore
  let t = add_points(sk, [v(5.0, 40.0), v(0.0, 33.0)])
  dimension(sk, [(p, t[0], 1.0), (t[0], t[1], 1.2), (t[1], p, 1.0)])
  let out = seed_of(sk)
  assert_eq(out.placed_by[p], None)
  for x in t {
    assert_eq(out.placed_by[x], None, msg="point \{x}")
  }
}

///|
/// An edit to a floating triangle read only through a tie (a point's distance
/// from a line) still floats it.
test "a tie that misses floats its cluster" {
  let sk = Sketch::new()
  let ids = add_points(sk, [v(0.0, 0.0), v(20.0, 0.0), v(10.0, 8.0)])
  let (a, b, c) = (ids[0], ids[1], ids[2])
  let l = sk.add_line_pts(a, b)
  dimension(sk, [(a, b, 1.0), (b, c, 1.0)])
  hold(sk, PointLineDistance(p=c, l~, value=10.0)) |> ignore
  let out = seed_of(sk)
  for x in ids {
    assert_eq(out.placed_by[x], Some(Float), msg="point \{x}")
  }
  let rep = solve_both(sk)
  assert_true(rep.ok() && rep.dof == 3 && rep.iterations == 0, msg=show(rep))
}

///|
/// A drag step moves only held points: a floating part it does not reach (here
/// one that can't be solved) builds no graph on any frame.
test "a drag builds no graph for a floating part it does not reach" {
  let sk = Sketch::new()
  let t = add_points(sk, [v(100.0, 0.0), v(101.0, 0.0), v(100.5, 0.5)])
  hold_all(sk, [
    Distance(p=t[0], q=t[1], value=1.0),
    Distance(p=t[1], q=t[2], value=1.0),
    Distance(p=t[2], q=t[0], value=5.0),
  ])
  let o = sk.add_point(v(0.0, 0.0))
  let d = sk.add_point(v(10.0, 0.0))
  hold_all(sk, [Fix(p=o), Distance(p=o, q=d, value=10.0)])
  let builds = graph_builds.val
  let mut at = sk
  for k in 1..<=8 {
    at = drag(at, d, from_angle(k.to_double() * 0.1).scale(10.0), true)
  }
  assert_eq(graph_builds.val - builds, 0)
}

///|
/// Solved floating parts are where their reference pose puts them: an edit
/// elsewhere floats none of them, and they cost the decomposition little more
/// than its graph.
test "solved floating parts are not floated" {
  let sk = Sketch::new()
  for k in 0..<1000 {
    add_rectangle(
      sk,
      v((k % 40).to_double() * 30.0, 100.0 + (k / 40).to_double() * 20.0),
      20.0,
    )
  }
  let floating = sk.points.length()
  // The canonical bracket (O1 O2 fixed, rigid P Q R; no propagation order),
  // edited.
  let o = v(0.0, -100.0)
  let ids = add_points(sk, [
    o,
    o + v(60.0, 0.0),
    o + v(10.0, 30.0),
    o + v(45.0, 35.0),
    o + v(25.0, 55.0),
  ])
  hold_all(sk, [Fix(p=ids[0]), Fix(p=ids[1])])
  dimension(sk, [
    (ids[2], ids[3], 1.1),
    (ids[3], ids[4], 1.0),
    (ids[2], ids[4], 1.0),
    (ids[0], ids[2], 1.0),
    (ids[0], ids[4], 1.0),
    (ids[1], ids[3], 1.0),
  ])
  let out = seed_of(sk)
  for x in ids[2:] {
    assert_eq(out.placed_by[x], Some(Clustered), msg="point \{x}")
  }
  for i in 1..<floating {
    assert_eq(out.placed_by[i], None)
  }
  assert_true(last_work.val < 1_000_000L, msg="\{last_work.val}")
}

///|
/// An arc whose centre is put on the origin follows it: the seed places the
/// centre, and the ends, which nothing else constrains, start carried along
/// instead of left behind (from there the numerical solve would turn them).
test "an arc follows its constructed centre" {
  let sk = Sketch::new()
  let arc = sk.add_arc(v(1.0, 1.0), v(1.0, 7.0), v(1.0, -5.0))
  let c = centre_of(sk, arc)
  let (a, b) = ends_of(sk, arc)
  hold(sk, Coincident(p=c, q=0)) |> ignore
  assert_true(solve_both(sk, hold={ points: [0], radii: [], }).ok())
  for want in [(c, v(0.0, 0.0)), (a, v(0.0, 6.0)), (b, v(0.0, -6.0))] {
    assert_true(
      sk.points[want.0].pos.dist(want.1) < 1.0e-9,
      msg=show(sk.points[want.0].pos),
    )
  }
}
