// Cluster decomposition: the canonical bracket (no propagation order from the
// fixed points), its random family under large dimension edits, fans, a
// triconnected linkage left to the numerical solve, and hostile input. Ported
// from `crates/sketch/src/decompose_tests.rs` without its ignored measurement
// (`gap_counter`).

///|
fn known_points(sk : Sketch) -> Array[@values.Vec2?] {
  sk
  .fixed_points()
  .mapi((i, fixed) => if fixed { Some(sk.points[i].pos) } else { None })
}

///|
/// What the seed reads of `sk`, `reference` covering the points it has.
fn reading_from(sk : Sketch, reference : Array[@values.Vec2]) -> Reading {
  read_loci(
    sk,
    i => {
      match reference.get(i) {
        Some(p) => Some(p)
        None => sk.point(i)
      }
    },
    points_on_curves(sk),
    seed_radii(sk),
    [],
  )
}

///|
/// Every point's position in the ground cluster.
fn decompose_from(
  sk : Sketch,
  known : Array[@values.Vec2?],
  reference : Array[@values.Vec2],
) -> Array[@values.Vec2?] {
  let d = Decomposition::new(reading_from(sk, reference), known, true, MAX_WORK)
  Array::makei(sk.points.length(), i => d.pos(i))
}

///|
fn decompose_now(sk : Sketch) -> Array[@values.Vec2?] {
  decompose_from(sk, known_points(sk), current_points(sk))
}

///|
/// The graph of `sk` as it is, its known points as `known`.
fn graph_of(
  sk : Sketch,
  known : Array[@values.Vec2?],
  limit : Int64,
) -> Graph raise {
  graph_from(reading_from(sk, current_points(sk)), known, limit)
}

///|
fn graph_from(
  reading : Reading,
  known : Array[@values.Vec2?],
  limit : Int64,
) -> Graph raise {
  match Graph::build(reading, i => known.get(i).unwrap_or(None), limit) {
    Some(g) => g
    None => fail("no graph")
  }
}

///|
/// Every point of `ids` placed at its `want` position.
fn assert_placed(
  d : Array[@values.Vec2?],
  ids : Array[Int32],
  want : Array[@values.Vec2],
  tol~ : Double = 1.0e-9,
) -> Unit raise {
  for i, id in ids {
    guard d[id] is Some(at) else { fail("point \{id} unplaced") }
    assert_true(
      at.dist(want[i]) < tol,
      msg="point \{id}: \{show(at)} vs \{show(want[i])}",
    )
  }
}

///|
/// The sketch with the decomposed positions written in.
fn written_in(sk : Sketch, d : Array[@values.Vec2?]) -> Sketch {
  let out = sk.copy()
  for i, at in d {
    if at is Some(at) {
      out.points[i].pos = at
    }
  }
  out
}

///|
/// An orientation the edit must keep: the turn of three points, or which side of
/// the first point the second is on along an axis.
priv enum Keeps {
  KeepTurn(Int32, Int32, Int32)
  KeepSide(Int32, Int32, BondAxis)
}

///|
fn signature(checks : Array[Keeps], pos : Array[@values.Vec2]) -> Array[Bool] {
  checks.map(c => {
    match c {
      KeepTurn(a, b, c) => (pos[b] - pos[a]).cross(pos[c] - pos[a]) > 0.0
      KeepSide(p, q, axis) => axis.along(pos[q]) > axis.along(pos[p])
    }
  })
}

///|
/// Every check well away from degenerate (so "mirrored" is unambiguous).
fn clear_checks(
  checks : Array[Keeps],
  pos : Array[@values.Vec2],
  size : Double,
) -> Bool {
  checks.all(c => {
    match c {
      KeepTurn(a, b, c) => {
        let (u, v, w) = (pos[b] - pos[a], pos[c] - pos[a], pos[c] - pos[b])
        let edge = fmax(fmax(u.dot(u), v.dot(v)), w.dot(w))
        u.cross(v).abs() > 0.05 * edge &&
        fmin(fmin(u.len(), v.len()), w.len()) > 0.05 * size
      }
      KeepSide(p, q, axis) =>
        (axis.along(pos[q]) - axis.along(pos[p])).abs() > 0.05 * size
    }
  })
}

///|
priv struct EditCase {
  sk : Sketch
  /// The solution the edit asks for (keeps every check's orientation).
  target : Array[@values.Vec2]
  checks : Array[Keeps]
  size : Double
}

///|
/// How the bracket's datum (O1, O2) is held.
#derive(Debug)
priv enum Datum {
  /// O1 and O2 fixed.
  BothFixed
  /// O1 is the sketch origin; O2 on a horizontal line of given length from it.
  Level
  /// O1 fixed; O2 at a DistanceX and a DistanceY from it.
  Offsets
  /// O1 fixed, no O2; Q level with O1 (the rigid bracket turns about O1).
  Hinge
}

///|
let datums : Array[Datum] = [BothFixed, Level, Offsets, Hinge]

///|
/// The canonical bracket with random sizes: O1, O2 held; rigid triangle P Q R
/// (|PQ| |QR| |PR|); |O1P|, |O1R|, |O2Q|. No point has two placed neighbours. The
/// sketch starts at a random layout and its dimensions come from a second one with
/// the same orientations, every dimension changed by 0.5–2.5×.
fn bracket(rng : Lcg, datum : Datum, scale : Double) -> EditCase? raise {
  let size = 60.0 * scale
  let o1 = if datum is Level {
    v(0.0, 0.0)
  } else {
    let x = rng.range(-200.0, 200.0)
    v(x, rng.range(-200.0, 200.0)).scale(scale)
  }
  fn rnd() {
    let x = rng.range(-size, size)
    o1 + v(x, rng.range(-size, size))
  }

  fn away() {
    rng.range(0.1, 1.0) * size
  }

  // [O1, O2, P, Q, R]
  let l0 = [o1]
  for _ in 0..<4 {
    l0.push(rnd())
  }
  let l1 = [o1, l0[1]]
  for _ in 0..<3 {
    l1.push(rnd())
  }
  match datum {
    BothFixed => ()
    Level => {
      l0[1] = v(l0[1].x, o1.y)
      l1[1] = o1 + v(sign_of(l0[1].x - o1.x) * away(), 0.0)
    }
    Offsets => {
      let d = l0[1] - o1
      let x = sign_of(d.x) * away()
      l1[1] = o1 + v(x, sign_of(d.y) * away())
    }
    Hinge => {
      l0[3] = v(l0[3].x, o1.y)
      l1[3] = v(l1[3].x, o1.y)
    }
  }
  let pairs = [(2, 3), (3, 4), (2, 4), (0, 2), (0, 4)]
  let checks = [KeepTurn(2, 3, 4), KeepTurn(0, 2, 4)]
  if datum is Hinge {
    checks.push(KeepSide(0, 3, AxisX))
  } else {
    pairs.push((1, 3))
    checks.push(KeepTurn(0, 1, 3))
  }
  if datum is Level {
    pairs.push((0, 1))
  }
  fn ratio_ok(a : Double, b : Double) {
    b > 0.5 * a && b < 2.5 * a
  }

  let mut ok = pairs.all(p => {
      ratio_ok(l0[p.0].dist(l0[p.1]), l1[p.0].dist(l1[p.1]))
    }) &&
    clear_checks(checks, l0, size) &&
    clear_checks(checks, l1, size) &&
    signature(checks, l0) == signature(checks, l1)
  if datum is Offsets {
    let (d0, d1) = (l0[1] - o1, l1[1] - o1)
    ok = ok &&
      ratio_ok(d0.x.abs(), d1.x.abs()) &&
      ratio_ok(d0.y.abs(), d1.y.abs())
  }
  for a in 0..<5 {
    for b in (a + 1)..<5 {
      ok = ok &&
        l0[a].dist(l0[b]) > 0.05 * size &&
        l1[a].dist(l1[b]) > 0.05 * size
    }
  }
  if !ok {
    return None
  }
  let sk = Sketch::new()
  let ids = []
  for i, pos in l0 {
    ids.push(
      match (i, datum) {
        (0, Level) => 0
        (1, Hinge) => -1
        _ => sk.add_point(pos)
      },
    )
  }
  match datum {
    BothFixed => hold_all(sk, [Fix(p=ids[0]), Fix(p=ids[1])])
    Level => {
      let l = sk.add_line_pts(ids[0], ids[1])
      hold_all(sk, [Horizontal(l~), Length(l~, value=l1[0].dist(l1[1]))])
    }
    Offsets => {
      let d = l1[1] - l1[0]
      hold_all(sk, [
        Fix(p=ids[0]),
        DistanceX(p=ids[0], q=ids[1], value=d.x.abs()),
        DistanceY(p=ids[0], q=ids[1], value=d.y.abs()),
      ])
    }
    Hinge => hold_all(sk, [Fix(p=ids[0]), HorizontalPoints(p=ids[0], q=ids[3])])
  }
  for pair in pairs {
    let (a, b) = pair
    if (a, b) != (0, 1) {
      hold(sk, Distance(p=ids[a], q=ids[b], value=l1[a].dist(l1[b]))) |> ignore
    }
  }
  let target = current_points(sk)
  for i, id in ids {
    if id >= 0 {
      target[id] = l1[i]
    }
  }
  let checks = checks.map(c => {
    match c {
      KeepTurn(a, b, c) => KeepTurn(ids[a], ids[b], ids[c])
      KeepSide(a, b, axis) => KeepSide(ids[a], ids[b], axis)
    }
  })
  Some({ sk, target, checks, size, })
}

///|
let unit_polygons : Map[Int32, Array[@values.Vec2]] = Map([])

///|
/// The corners of a regular k-gon, made once: millions of fans are drawn from it.
fn unit_polygon(k : Int32) -> Array[@values.Vec2] {
  match unit_polygons.get(k) {
    Some(pts) => pts
    None => {
      let pts = Array::makei(k, i => {
        from_angle(i.to_double() / k.to_double() * TAU)
      })
      unit_polygons[k] = pts
      pts
    }
  }
}

///|
/// Fan-triangulated k-gon, v0 v1 fixed (dimensioned instead when not `anchored`:
/// the polygon floats), every other dimension scaled by `lo..hi`; only cases where
/// every fan triangle stays feasible.
fn fan(
  rng : Lcg,
  k : Int32,
  lo : Double,
  hi : Double,
  anchored : Bool,
) -> EditCase? raise {
  let pts = unit_polygon(k).map(u => {
    let r = rng.range(30.0, 40.0)
    v(r * u.x, r * u.y)
  })
  // The dimension between vertices i and i + 1, and that from vertex 0.
  let side = Array::make(k, 0.0)
  let spoke = Array::make(k, 0.0)
  for i in 1..<k {
    side[i] = pts[i].dist(pts[(i + 1) % k]) * rng.range(lo, hi)
  }
  for i in 2..<(k - 1) {
    spoke[i] = pts[0].dist(pts[i]) * rng.range(lo, hi)
  }
  spoke[1] = pts[0].dist(pts[1])
  spoke[k - 1] = side[k - 1]
  for i in 1..<(k - 1) {
    let (a, b, c) = (spoke[i], side[i], spoke[i + 1])
    if !(a + b > c * 1.02 && a + c > b * 1.02 && b + c > a * 1.02) {
      return None
    }
  }
  // The sketch is built only for feasible draws (most are rejected).
  let sk = Sketch::new()
  let ids = add_points(sk, pts)
  if anchored {
    hold_all(sk, [Fix(p=ids[0]), Fix(p=ids[1])])
  } else {
    hold(sk, Distance(p=ids[0], q=ids[1], value=spoke[1])) |> ignore
  }
  for i in 1..<k {
    hold(sk, Distance(p=ids[i], q=ids[(i + 1) % k], value=side[i])) |> ignore
  }
  for i in 2..<(k - 1) {
    hold(sk, Distance(p=ids[0], q=ids[i], value=spoke[i])) |> ignore
  }
  let checks = Array::makei(k - 2, i => KeepTurn(ids[0], ids[i + 1], ids[i + 2]))
  Some({ sk, target: [], checks, size: 40.0, })
}

///|
/// Two triangles joined by three links (triconnected, Owen §3.3.1 step 4): base 0
/// fixed, 0–1 horizontal; every other dimension scaled by 0.8–1.25×.
fn scaled_linkage(rng : Lcg) -> Sketch raise {
  let sk = Sketch::new()
  let ids = add_points(sk, linkage_true.map(p => v(p.0, p.1)))
  hold(sk, Fix(p=ids[0])) |> ignore
  let l = sk.add_line_pts(ids[0], ids[1])
  hold(sk, Horizontal(l~)) |> ignore
  for pair in linkage_pairs {
    let (p, q) = (ids[pair.0], ids[pair.1])
    let value = sk.points[p].pos.dist(sk.points[q].pos) * rng.range(0.8, 1.25)
    hold(sk, Distance(p~, q~, value~)) |> ignore
  }
  sk
}

///|
/// A case from `make`, retried until feasible.
fn sample_case(make : () -> EditCase? raise) -> EditCase raise {
  for _ in 0..<2_000_000 {
    if make() is Some(c) {
      return c
    }
  }
  fail("no feasible case in 2000000 draws")
}

///|
/// Points reachable by point-by-point construction from the fixed points (two loci
/// on placed points: circle, horizontal or vertical line).
fn propagation_places_all(sk : Sketch) -> Bool {
  let placed = sk.fixed_points()
  fn line_ends(l : Int32) -> (Int32, Int32)? {
    match sk.curves.get(l) {
      Some({ kind: Line(a~, b~), .. }) => Some((a, b))
      _ => None
    }
  }

  for ;; {
    let circles = Array::make(placed.length(), 0)
    let columns = Array::make(placed.length(), false)
    let rows = Array::make(placed.length(), false)
    let mut changed = false
    for c in sk.constraints {
      let (pair, kind) = match c.kind {
        Distance(p~, q~, ..) => (Some((p, q)), 0)
        Length(l~, ..) => (line_ends(l), 0)
        DistanceX(p~, q~, ..) | VerticalPoints(p~, q~) => (Some((p, q)), 1)
        DistanceY(p~, q~, ..) | HorizontalPoints(p~, q~) => (Some((p, q)), 2)
        Vertical(l~) => (line_ends(l), 1)
        Horizontal(l~) => (line_ends(l), 2)
        Coincident(p~, q~) => (Some((p, q)), 3)
        _ => (None, 0)
      }
      guard pair is Some((p, q)) else { continue }
      for way in [(p, q), (q, p)] {
        let (free, base) = way
        if placed[base] && !placed[free] {
          match kind {
            0 => circles[free] += 1
            1 => columns[free] = true
            2 => rows[free] = true
            _ => circles[free] += 2
          }
        }
      }
    }
    for i in 0..<placed.length() {
      let (c, x, y) = (circles[i], columns[i], rows[i])
      if !placed[i] && (c >= 2 || (c >= 1 && (x || y)) || (x && y)) {
        placed[i] = true
        changed = true
      }
    }
    if !changed {
      return placed.all(p => p)
    }
  }
}

///|
/// Same status, degrees of freedom and determined flags.
fn same_analysis(a : SolveReport, b : SolveReport) -> Bool {
  a.status == b.status &&
  a.dof == b.dof &&
  a.point_determined == b.point_determined &&
  a.curve_determined == b.curve_determined
}

///|
/// The numerical solver alone, from the sketch's positions; the sketch is kept.
fn lm_alone(sk : Sketch) -> SolveReport {
  seeded(false, () => sk.copy().solve())
}

///|
/// Fix the first two of `ids`, and hold the bracket's pairs at their distances in
/// `truth`.
fn hold_bracket(
  sk : Sketch,
  ids : Array[Int32],
  truth : Array[@values.Vec2],
) -> Unit raise {
  hold_all(sk, [Fix(p=ids[0]), Fix(p=ids[1])])
  for pair in [(2, 3), (3, 4), (2, 4), (0, 2), (0, 4), (1, 3)] {
    let (a, b) = pair
    hold(sk, Distance(p=ids[a], q=ids[b], value=truth[a].dist(truth[b])))
    |> ignore
  }
}

///|
/// O1 O2 fixed; rigid P Q R; |O1P| |O1R| |O2Q|.
let bracket_truth : Array[@values.Vec2] = [
  v(0.0, 0.0),
  v(60.0, 0.0),
  v(10.0, 30.0),
  v(45.0, 35.0),
  v(25.0, 55.0),
]

///|
test "canonical bracket is placed exactly" {
  let checks = [KeepTurn(2, 3, 4), KeepTurn(0, 2, 4), KeepTurn(0, 1, 3)]
  // At the solution, and with the free points 6 mm away as after an edit. The
  // shifted start reverses O1→P→R (nearly collinear), so its orientation-keeping
  // solution is a different one of the eight; it must still be exact.
  for shift in [v(0.0, 0.0), v(6.0, -6.0)] {
    let sk = Sketch::new()
    let ids = add_points(
      sk,
      bracket_truth.mapi((i, p) => if i < 2 { p } else { p + shift }),
    )
    hold_bracket(sk, ids, bracket_truth)
    assert_false(
      propagation_places_all(sk),
      msg="the canonical case has no propagation order",
    )
    let d = decompose_now(sk)
    let placed = []
    for id in ids {
      guard d[id] is Some(at) else { fail("point \{id} unplaced") }
      placed.push(at)
    }
    let start = ids.map(id => sk.points[id].pos)
    assert_eq(signature(checks, placed), signature(checks, start))
    if shift == v(0.0, 0.0) {
      assert_placed(d, ids, bracket_truth, tol=1.0e-12)
    }
    // Placed by the cluster solve: every point not known on entry (P Q R).
    let given = known_points(sk)
    for id in ids[2:] {
      assert_eq(given[id], None)
    }
    let rep = solve_both(written_in(sk, d))
    assert_true(rep.ok() && rep.dof == 0, msg=show(rep))
    assert_eq(rep.iterations, 0, msg="every constraint holds already")
  }
}

///|
/// The ground grows by propagation, never by the single-point merge: merging
/// clusters into it leaves it no nodes to try.
test "the ground has no nodes to grow" {
  let sk = Sketch::new()
  let ids = add_points(sk, bracket_truth)
  hold_bracket(sk, ids, bracket_truth)
  let g = graph_of(sk, known_points(sk), MAX_WORK)
  g.reduce()
  guard g.cluster(g.ground) is Some(ground) else { fail("no ground") }
  assert_true(
    ids.all(id => ground.pts.contains(id)),
    msg="the bracket reached the ground",
  )
  assert_eq(ground.fresh, [])
}

///|
test "bracket family keeps every triangle under large edits" {
  let rng : Lcg = { state: 7UL, }
  for datum in datums {
    for scale in [0.2, 1.0, 10.0] {
      for _ in 0..<40 {
        let what = "\{show(datum)} scale \{scale}"
        let case = sample_case(() => bracket(rng, datum, scale))
        assert_false(propagation_places_all(case.sk), msg=what)
        let d = decompose_now(case.sk)
        assert_placed(
          d,
          Array::makei(case.target.length(), i => i),
          case.target,
          tol=1.0e-9 * fmax(case.size, 1.0) * 10.0,
        )
        let s = written_in(case.sk, d)
        let rep = solve_both(s)
        assert_true(rep.ok() && rep.dof == 0, msg="\{what}: \{show(rep)}")
        assert_eq(rep.iterations, 0, msg=what)
        assert_eq(
          signature(case.checks, current_points(s)),
          signature(case.checks, current_points(case.sk)),
        )
        // The seed changes where the solver starts, never what it reports about
        // the sketch.
        let lm = lm_alone(case.sk)
        if lm.ok() {
          assert_true(same_analysis(lm, rep), msg="\{show(lm)} vs \{show(rep)}")
        }
      }
    }
  }
}

///|
/// Through `solve`, no hand-written seed: the decomposition inside the seed places
/// every point exactly, so the numerical solve has nothing to do and no
/// sub-triangle mirrors.
test "bracket family is solved exactly by solve" {
  let rng : Lcg = { state: 11UL, }
  for datum in datums {
    for scale in [0.2, 1.0, 10.0] {
      for _ in 0..<40 {
        let what = "\{show(datum)} scale \{scale}"
        let case = sample_case(() => bracket(rng, datum, scale))
        let sk = case.sk
        let before = signature(case.checks, current_points(sk))
        let rep = solve_both(sk)
        assert_true(rep.ok() && rep.dof == 0, msg="\{what}: \{show(rep)}")
        assert_eq(rep.iterations, 0, msg=what)
        assert_eq(signature(case.checks, current_points(sk)), before, msg=what)
        for i, t in case.target {
          let p = sk.points[i].pos
          assert_true(
            p.dist(t) < 1.0e-8 * fmax(case.size, 1.0),
            msg="\{what}: point \{i} \{show(p)} vs \{show(t)}",
          )
        }
      }
    }
  }
}

///|
test "fan family is solved exactly by solve" {
  let rng : Lcg = { state: 5UL, }
  for k in [6, 8, 12] {
    for _ in 0..<60 {
      let case = sample_case(() => fan(rng, k, 0.5, 2.5, true))
      let before = signature(case.checks, current_points(case.sk))
      let rep = solve_both(case.sk)
      assert_true(rep.ok() && rep.iterations == 0, msg="\{k}-gon: \{show(rep)}")
      assert_eq(signature(case.checks, current_points(case.sk)), before)
    }
  }
}

///|
test "fan family keeps every triangle" {
  let rng : Lcg = { state: 99UL, }
  for k in [4, 6, 8, 12] {
    for _ in 0..<60 {
      let case = sample_case(() => fan(rng, k, 0.5, 2.5, true))
      let d = decompose_now(case.sk)
      assert_true(d.all(p => p is Some(_)), msg="\{k}-gon: every point placed")
      let s = written_in(case.sk, d)
      let rep = solve_both(s)
      assert_true(rep.ok() && rep.iterations == 0, msg="\{k}-gon: \{show(rep)}")
      assert_eq(
        signature(case.checks, current_points(s)),
        signature(case.checks, current_points(case.sk)),
      )
    }
  }
}

///|
/// Mean position of the points.
fn centroid(pos : Array[@values.Vec2]) -> @values.Vec2 {
  let mut sum = v(0.0, 0.0)
  for p in pos {
    sum = sum + p
  }
  sum.over(pos.length().to_double())
}

///|
/// A fan with no fixed point is one rigid cluster that never reaches the ground: it
/// is placed by its reference pose (the least-squares rotation and translation onto
/// where it was), so no triangle mirrors, the solver has nothing left to do, the
/// rigid motion stays free (3 degrees of freedom) and the polygon moves no more
/// than the solver alone would move it.
test "floating fan family keeps every triangle" {
  let rng : Lcg = { state: 31UL, }
  for k in [4, 6, 8, 12] {
    for _ in 0..<60 {
      let case = sample_case(() => fan(rng, k, 0.5, 2.5, false))
      let start = current_points(case.sk)
      let lm = case.sk.copy()
      let lm_rep = seeded(false, () => lm.solve())
      let s = case.sk.copy()
      let rep = solve_both(s)
      assert_true(
        rep.ok() && rep.dof == 3 && rep.iterations == 0,
        msg="\{k}-gon: \{show(rep)}",
      )
      assert_eq(
        signature(case.checks, current_points(s)),
        signature(case.checks, start),
        msg="\{k}-gon mirrored",
      )
      if lm_rep.ok() {
        let from = centroid(start)
        let shift = centroid(current_points(s)).dist(from)
        let lm_shift = centroid(current_points(lm)).dist(from)
        assert_true(shift <= lm_shift + 1.0e-6, msg="\{shift} \{lm_shift}")
      }
    }
  }
}

///|
/// A rigid triangle pinned at one vertex is placed by its reference pose turned
/// about the pin, never reflected, and the turn stays free: a thin triangle (sides
/// 3.9, 2, 2) whose vertex is held and moved 5–40 mm in one jump, seeded on the
/// positions before the move.
test "a cluster pinned at one point turns about it" {
  let rng : Lcg = { state: 41UL, }
  for _ in 0..<200 {
    let sk = Sketch::new()
    let x = rng.range(-50.0, 50.0)
    let pin = v(x, rng.range(-50.0, 50.0))
    let u = from_angle(rng.range(0.0, TAU))
    let n = u.perp().scale(rng.sign())
    let ids = add_points(sk, [
      pin,
      pin + u.scale(3.9),
      pin + u.scale(1.95) + n.scale((4.0 - 1.95 * 1.95).sqrt()),
    ])
    hold_all(sk, [
      Distance(p=ids[0], q=ids[1], value=3.9),
      Distance(p=ids[1], q=ids[2], value=2.0),
      Distance(p=ids[2], q=ids[0], value=2.0),
    ])
    let checks = [KeepTurn(ids[0], ids[1], ids[2])]
    let reference = current_points(sk)
    let jump = from_angle(rng.range(0.0, TAU))
    let to = pin + jump.scale(rng.range(5.0, 40.0))
    sk.points[ids[0]].pos = to
    let rep = solve_both(sk, hold={ points: [ids[0]], radii: [], }, reference~)
    assert_true(rep.ok() && rep.dof == 1 && rep.iterations == 0, msg=show(rep))
    assert_eq(
      signature(checks, current_points(sk)),
      signature(checks, reference),
      msg="mirrored",
    )
    assert_eq(sk.points[ids[0]].pos, to)
    // Moved with the pin, not turned: the reference pose is kept about it.
    for i in 1..<3 {
      let was = reference[ids[i]] - reference[ids[0]]
      let now = sk.points[ids[i]].pos - to
      assert_true(was.dist(now) < 1.0e-9, msg="point \{i} turned")
    }
  }
}

///|
/// A rigid cluster whose reference pose breaks a relation to the placed points
/// (the top of the triconnected linkage, held by three links) is not floated: it
/// is left to the solver.
test "a floated pose that breaks a relation is left to the solver" {
  let rng : Lcg = { state: 3UL, }
  for _ in 0..<20 {
    let out = seed_of(scaled_linkage(rng))
    for i in 4..<7 {
      assert_eq(out.pos[i], None)
    }
  }
}

///|
test "triconnected linkage is left to the solver" {
  let rng : Lcg = { state: 3UL, }
  for _ in 0..<20 {
    let sk = scaled_linkage(rng)
    let d = decompose_now(sk)
    // The base triangle hangs off the fixed point and the horizontal line; the top
    // triangle and its three links are triconnected.
    for i in 1..<4 {
      assert_true(d[i] is Some(_))
    }
    for i in 4..<7 {
      assert_eq(d[i], None)
    }
    let rep = solve_both(written_in(sk, d))
    let lm = lm_alone(sk)
    if lm.ok() {
      assert_true(rep.ok() && same_analysis(lm, rep))
    }
  }
}

///|
test "branch follows the reference not the current geometry" {
  // Base fixed, apex currently above it; the reference (before a drag) has it
  // below.
  let sk = Sketch::new()
  let ids = add_points(sk, [v(0.0, 0.0), v(40.0, 0.0), v(20.0, 15.0)])
  let (a, b, c) = (ids[0], ids[1], ids[2])
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Distance(p=a, q=c, value=25.0),
    Distance(p=b, q=c, value=25.0),
  ])
  let reference = current_points(sk)
  reference[c] = v(20.0, -15.0)
  let d = decompose_from(sk, known_points(sk), reference)
  assert_placed(d, [c], [v(20.0, -15.0)], tol=1.0e-12)
  assert_placed(decompose_now(sk), [c], [v(20.0, 15.0)], tol=1.0e-12)
}

///|
test "rigid cluster with a horizontal edge is oriented" {
  // P fixed; triangle P Q R dimensioned; Q–R horizontal. Neither Q nor R has two
  // loci on placed points; the triangle turns about nothing until Q–R is level,
  // then translates onto P. Q is left of R in the reference, R below P.
  let sk = Sketch::new()
  let ids = add_points(sk, [v(10.0, 10.0), v(0.0, -21.0), v(31.0, -19.0)])
  hold(sk, Fix(p=ids[0])) |> ignore
  let truth = [v(10.0, 10.0), v(-2.0, -20.0), v(30.0, -20.0)]
  for pair in [(0, 1), (1, 2), (0, 2)] {
    let (a, b) = pair
    hold(sk, Distance(p=ids[a], q=ids[b], value=truth[a].dist(truth[b])))
    |> ignore
  }
  let l = sk.add_line_pts(ids[1], ids[2])
  hold(sk, Horizontal(l~)) |> ignore
  assert_false(propagation_places_all(sk))
  let d = decompose_now(sk)
  assert_placed(d, [ids[1], ids[2]], [truth[1], truth[2]], tol=1.0e-12)
  let rep = solve_both(written_in(sk, d))
  assert_true(rep.ok() && rep.iterations == 0, msg=show(rep))
}

///|
/// Point `i` of a hub's neighbours, 30 from it.
fn around_hub(i : Int32) -> @values.Vec2 {
  let t = i.to_double() * 0.0063
  v(-30.0 * @det.cos(t), -30.0 - 30.0 * @det.sin(t))
}

///|
fn strip_point(j : Int32) -> @values.Vec2 {
  v(j.to_double() * 5.0 + 7.0, (j % 2).to_double() * 8.0 + 4.0)
}

///|
test "a busy ground point does not exhaust the budget" {
  // 1000 points hang off the fixed hub by one distance each (they never merge); a
  // strip of triangles grows from the hub and a second fixed point. The strip is
  // placed.
  let sk = Sketch::new()
  let truth = [v(0.0, 0.0), v(10.0, 0.0)]
  let strip = add_points(sk, truth)
  hold_all(sk, [Fix(p=strip[0]), Fix(p=strip[1])])
  for i in 0..<1000 {
    let p = sk.add_point(around_hub(i))
    hold(sk, Distance(p=strip[0], q=p, value=30.0)) |> ignore
  }
  for j in 2..<200 {
    let t = strip_point(j)
    let p = sk.add_point(t + v(0.3, -0.2))
    for back in [1, 2] {
      hold(sk, Distance(p=strip[j - back], q=p, value=truth[j - back].dist(t)))
      |> ignore
    }
    strip.push(p)
    truth.push(t)
  }
  assert_placed(decompose_now(sk), strip, truth)
}

///|
/// A drag frame's decomposition stops at the frame budget where the full one goes
/// on; the frame's solve still solves, numerically.
test "a drag frame decomposes within its budget" {
  let sk = Sketch::new()
  let truth = [v(0.0, 0.0), v(10.0, 0.0)]
  let strip = add_points(sk, truth)
  hold_all(sk, [Fix(p=strip[0]), Fix(p=strip[1])])
  for i in 0..<1000 {
    let p = sk.add_point(around_hub(i))
    hold(sk, Distance(p=strip[0], q=p, value=30.0)) |> ignore
    let j = i + 2
    let at = strip_point(j)
    let p = sk.add_point(at + v(0.3, -0.2))
    for back in [1, 2] {
      hold(sk, Distance(p=strip[j - back], q=p, value=truth[j - back].dist(at)))
      |> ignore
    }
    strip.push(p)
    truth.push(at)
  }
  let reading = reading_from(sk, current_points(sk))
  let known = known_points(sk)
  fn work(limit : Int64) {
    Decomposition::new(reading, known, true, limit).work().0
  }

  let frame = work(FRAME_WORK)
  let full = work(MAX_WORK)
  assert_true(
    frame > FRAME_WORK / 2L && frame <= FRAME_WORK + FRAME_WORK / 100L,
    msg="frame work \{frame}",
  )
  assert_true(full > 10L * FRAME_WORK, msg="full work \{full}")
  let rep = sk.copy().solve_with(analysis=StatusOnly, budget=Budget::frame())
  assert_true(rep.ok())
}

///|
/// Wherever the budget runs out, the merge search stops within one point's scan of
/// it: a rigid triangle grows from a hub with thousands of relations, each one a
/// candidate.
test "growth stops at the budget" {
  let sk = Sketch::new()
  let ids = add_points(sk, [v(0.0, 0.0), v(10.0, 0.0), v(3.0, 8.0)])
  let (h, a, b) = (ids[0], ids[1], ids[2])
  dimension(sk, [(h, a, 1.0), (a, b, 1.0), (b, h, 1.0)])
  let n = 1000
  for i in 0..<n {
    let s = sk.add_point(from_angle(i.to_double() * 0.002).scale(20.0))
    hold(sk, Distance(p=h, q=s, value=20.0)) |> ignore
  }
  let reading = reading_from(sk, current_points(sk))
  let full = graph_from(reading, [], MAX_WORK)
  full.reduce()
  let total = full.work
  assert_true(total > 2L * n.to_int64(), msg="work \{total}")
  // One point's scan: the hub's relations, and what its candidates cost.
  let scan = n.to_int64() + 16L
  let step = if total / 60L > 1L { total / 60L } else { 1L }
  let mut limit = 1L
  while limit < total {
    let g = graph_from(reading, [], limit)
    g.reduce()
    assert_true(
      g.work - limit <= scan,
      msg="overshoot \{g.work - limit} past the budget",
    )
    limit += step
  }
}

///|
test "work is bounded on a star of oriented pairs" {
  // 20,000 points at a DistanceX and a DistanceY from one fixed point (the cluster
  // cap).
  let sk = Sketch::new()
  for i in 0..<MAX_CLUSTERS {
    let pos = v((i % 200).to_double() + 1.0, (i / 200).to_double() + 1.0)
    push_raw_point(sk, pos)
    hold_raw(sk, DistanceX(p=0, q=i + 1, value=pos.x))
    hold_raw(sk, DistanceY(p=0, q=i + 1, value=pos.y))
  }
  let g = graph_of(sk, known_points(sk), MAX_WORK)
  g.reduce()
  assert_true(g.work < MAX_WORK / 10L, msg="work \{g.work}")
  guard g.cluster(g.ground) is Some(ground) else { fail("no ground") }
  assert_eq(ground.pts.length(), MAX_CLUSTERS + 1)
  for i, p in ground.pts {
    assert_true(p.dist(sk.points[i].pos) < 1.0e-12)
  }
}

///|
/// A point pushed past the sketch's own size cap.
fn push_raw_point(sk : Sketch, pos : @values.Vec2) -> Unit {
  sk.points.push(SPoint::at("p\{sk.points.length()}", pos))
}

///|
test "orient tries every bond" {
  // P fixed; the rigid body P S Q R T: R coincides with Q in it (same distances to
  // P and S, same side), so the horizontal relation Q–R can't turn it; Q–T
  // horizontal does.
  let truth = [
    v(0.0, 0.0),
    v(12.0, 0.0),
    v(6.0, 8.0),
    v(6.0, 8.0),
    v(20.0, 8.0),
  ]
  let sk = Sketch::new()
  // [P, S, Q, R, T]
  let ids = add_points(
    sk,
    truth.mapi((i, t) => {
      v(t.x * 0.98 - t.y * 0.17, t.x * 0.17 + t.y * 0.98) +
      (if i == 3 { v(0.2, -0.1) } else { v(0.0, 0.0) })
    }),
  )
  hold(sk, Fix(p=ids[0])) |> ignore
  for pair in [(0, 1), (0, 2), (1, 2), (0, 3), (1, 3), (0, 4), (1, 4)] {
    let (a, b) = pair
    hold(sk, Distance(p=ids[a], q=ids[b], value=truth[a].dist(truth[b])))
    |> ignore
  }
  hold_all(sk, [
    HorizontalPoints(p=ids[2], q=ids[3]),
    HorizontalPoints(p=ids[2], q=ids[4]),
  ])
  assert_placed(decompose_now(sk), ids, truth)
}

///|
test "signs come from the constrained point not its coincident group" {
  // p fixed; q coincident with p but drawn 20 mm right of it; r 5 mm from q along
  // x and level with it, drawn left of q (right of p). r goes to q's left.
  let sk = Sketch::new()
  let ids = add_points(sk, [v(0.0, 0.0), v(20.0, 0.0), v(10.0, 1.0)])
  let (p, q, r) = (ids[0], ids[1], ids[2])
  hold_all(sk, [
    Fix(p~),
    Coincident(p~, q~),
    DistanceX(p=q, q=r, value=5.0),
    HorizontalPoints(p=q, q=r),
  ])
  let d = decompose_now(sk)
  assert_eq(d[q], Some(v(0.0, 0.0)))
  assert_eq(d[r], Some(v(-5.0, 0.0)))
}

///|
test "triangle turn comes from the constrained point" {
  // C (drawn below the base) is coincident with D (drawn above); the distances are
  // written on D, so the apex goes above.
  let sk = Sketch::new()
  let ids = add_points(sk, [
    v(0.0, 0.0),
    v(40.0, 0.0),
    v(20.0, -15.0),
    v(20.0, 15.0),
  ])
  let (a, b, c, d) = (ids[0], ids[1], ids[2], ids[3])
  hold_all(sk, [
    Fix(p=a),
    Fix(p=b),
    Coincident(p=c, q=d),
    Distance(p=a, q=d, value=25.0),
    Distance(p=b, q=d, value=25.0),
  ])
  assert_placed(decompose_now(sk), [c, d], [v(20.0, 15.0), v(20.0, 15.0)])
}

///|
test "hinge side comes from the constrained pivot" {
  // F and E fixed; G coincident with F but drawn at (−40, 0); the rigid triangle G
  // P Q is written on G and turns about F until Q is level with E. Q is drawn
  // right of G (left of F), so it lands right of the pin.
  let sk = Sketch::new()
  let ids = add_points(sk, [
    v(0.0, 0.0),
    v(5.0, 0.0),
    v(-40.0, 0.0),
    v(-30.0, 10.0),
    v(-20.0, 3.0),
  ])
  let (f, e, g) = (ids[0], ids[1], ids[2])
  let (p, q) = (ids[3], ids[4])
  hold_all(sk, [Fix(p=f), Fix(p=e), Coincident(p=f, q=g)])
  dimension(sk, [(g, p, 1.0), (g, q, 1.0), (p, q, 1.0)])
  hold(sk, HorizontalPoints(p=e, q~)) |> ignore
  let radius = sk.points[g].pos.dist(sk.points[q].pos)
  assert_placed(decompose_now(sk), [q], [v(radius, 0.0)])
}

///|
/// Two points C and C2 over a fixed base, each at 25 from one end of it.
fn split_apex() -> (Sketch, Int32, Int32) raise {
  let sk = Sketch::new()
  let ids = add_points(sk, [
    v(0.0, 0.0),
    v(40.0, 0.0),
    v(20.0, 10.0),
    v(21.0, 11.0),
  ])
  hold_all(sk, [
    Fix(p=ids[0]),
    Fix(p=ids[1]),
    Distance(p=ids[0], q=ids[2], value=25.0),
    Distance(p=ids[1], q=ids[3], value=25.0),
  ])
  (sk, ids[2], ids[3])
}

///|
test "zero distance joins points" {
  // C and C2 at distance zero carry one side each of the triangle on the fixed
  // base.
  let (sk, c, c2) = split_apex()
  hold(sk, Distance(p=c, q=c2, value=0.0)) |> ignore
  let d = decompose_now(sk)
  assert_eq(d[c], d[c2])
  assert_placed(d, [c], [v(20.0, 15.0)], tol=1.0e-12)
}

///|
test "coincident points and unreachable triangles" {
  // C is coincident with C2, which carries the second distance; the triangle
  // closes.
  let (sk, c, c2) = split_apex()
  hold(sk, Coincident(p=c, q=c2)) |> ignore
  let d = decompose_now(sk)
  assert_eq(d[c], d[c2])
  assert_placed(d, [c], [v(20.0, 15.0)], tol=1.0e-12)
  // Sides that can't meet: nothing placed, the solver reports the conflict.
  sk.constraints[3].set_value(5.0)
  let d = decompose_now(sk)
  assert_eq((d[c], d[c2]), (None, None))
}

///|
test "hostile input never panics" {
  let nan = @double.not_a_number
  let inf = @double.infinity
  let sk = Sketch::new()
  let ids = add_points(sk, [v(1.0, 1.0), v(5.0, 1.0), v(3.0, 4.0)])
  let (p, q, r) = (ids[0], ids[1], ids[2])
  let kinds : Array[ConstraintKind] = [
    Distance(p~, q=999, value=1.0),
    Distance(p~, q~, value=nan),
    Distance(p~, q=r, value=inf),
    Distance(p=q, q=r, value=-3.0),
    Distance(p~, q=p, value=2.0),
    Length(l=77, value=1.0),
    Horizontal(l=3),
    DistanceX(p~, q~, value=1.0e300),
    DistanceY(p~, q~, value=1.0e300),
    Coincident(p=999, q=p),
    Coincident(p~, q~),
    Coincident(p=q, q=p),
    Fix(p=12345),
    // Not in the original: an index here can be negative.
    Distance(p=-1, q~, value=1.0),
    Coincident(p=-1, q=p),
    Horizontal(l=-1),
  ]
  for kind in kinds {
    hold_raw(sk, kind)
  }
  let n = sk.points.length()
  let bad = v(nan, inf)
  let known : Array[Array[@values.Vec2?]] = [
    [],
    Array::make(n, Some(bad)),
    Array::make(n + 5, Some(v(0.0, 0.0))),
    [None, Some(v(1.0e300, -1.0e300))],
  ]
  for known in known {
    for reference in [[], Array::make(n, bad), [v(0.0, 0.0)]] {
      for at in decompose_from(sk, known, reference) {
        if at is Some(at) {
          assert_true(at.is_finite())
        }
      }
    }
  }
  // Every point coincident with its neighbour, all on the origin: one node,
  // nothing to do.
  let chain = Sketch::new()
  for i in 0..<200 {
    chain.add_point(v(i.to_double(), 0.0)) |> ignore
  }
  for i in 1..<chain.points.length() {
    hold_raw(chain, Coincident(p=i, q=i - 1))
  }
  for at in decompose_from(chain, known_points(chain), []) {
    assert_eq(at, Some(v(0.0, 0.0)))
  }
}

///|
/// Both readers of the constraints (propagation and decomposition) share one
/// validation: a dimension beyond the sketch's coordinate range is read by
/// neither.
test "oversized dimensions are read by neither" {
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(5.0, 1.0))
  hold(sk, Fix(p=a)) |> ignore
  hold_raw(sk, Distance(p=a, q=b, value=1.0e15))
  assert_eq(reading_from(sk, current_points(sk)).rels.length(), 0)
  let g = graph_of(sk, known_points(sk), MAX_WORK)
  assert_eq(g.clusters.length(), 1, msg="the ground only")
}

///|
test "large inputs are capped" {
  // More starting clusters than the cap: left to the solver untouched.
  let sk = Sketch::new()
  let n = 210
  for i in 0..<n {
    push_raw_point(sk, v(i.to_double(), (i * i % 17).to_double()))
  }
  for i in 0..<n {
    for j in (i + 1)..<n {
      hold_raw(sk, Distance(p=i, q=j, value=1.0 + (i + j).to_double()))
    }
  }
  assert_true(sk.constraints.length() > MAX_CLUSTERS)
  assert_true(
    decompose_now(sk).all(p => p is None),
    msg="no graph, nothing placed",
  )

  // A dense complete graph under the cap finishes (the merge loop is bounded).
  let sk = Sketch::new()
  let pts = Array::makei(60, i => {
    v(
      @det.sin(i.to_double() * 1.7) * 50.0,
      @det.cos(i.to_double() * 2.3) * 50.0,
    )
  })
  let ids = add_points(sk, pts)
  hold_all(sk, [Fix(p=ids[0]), Fix(p=ids[1])])
  for i in 0..<ids.length() {
    for j in (i + 1)..<ids.length() {
      hold(sk, Distance(p=ids[i], q=ids[j], value=pts[i].dist(pts[j])))
      |> ignore
    }
  }
  assert_placed(decompose_now(sk), ids, pts, tol=1.0e-6)
}
