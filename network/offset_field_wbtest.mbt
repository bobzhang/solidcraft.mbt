// The tests of solidcore/crates/solidcore-kernel/src/nurbs/offset_field_tests.rs.

///|
/// A wing-like panel: 7 by 7 points of a bicubic sheet, cambered across x and twisted along y, on knots
/// spaced unevenly each way.
fn wing() -> TensorNet {
  {
    degree: (3, 3),
    knots: (
      [0.0, 0.0, 0.0, 0.0, 0.2, 0.45, 0.7, 1.0, 1.0, 1.0, 1.0],
      [0.0, 0.0, 0.0, 0.0, 0.3, 0.5, 0.8, 1.0, 1.0, 1.0, 1.0],
    ),
    points: net_of(7, 7, (i, j) => {
      let chord = i.to_double() / 6.0
      let span = j.to_double() / 6.0
      let scale = 1.0 - 0.45 * span
      let camber = 0.12 * @det.sin(3.141592653589793 * chord) * scale
      let twist = 0.08 * span * (chord - 0.3)
      (
        100.0 * chord * scale + 20.0 * span,
        300.0 * span,
        100.0 * (camber + twist),
      )
    }),
    rational: false,
  }
}

///|
fn held_all(rows : Int32) -> Locks {
  { u_min: rows, u_max: rows, v_min: rows, v_max: rows, }
}

///|
fn sheet_at(s : TensorNet, u : Double, v : Double) -> @values.Vec3 raise {
  guard s.point_at(u, v) is Some(p) else { fail("no point at \{u}, \{v}") }
  p
}

///|
/// The derivatives up to the second order each way: `[k][l]` is k along u and l along v.
fn sheet_derivs(
  s : TensorNet,
  u : Double,
  v : Double,
) -> Array[Array[@values.Vec3]] raise {
  let line = (k : Array[Double], p : Int32, t : Double) => {
    guard @nurbs.basis_derivatives(k[:], p, k.length() - p - 1, t, 2) is Some(b) else {
      fail("off the domain")
    }
    b
  }
  let (iu, bu) = line(s.knots.0, s.degree.0, u)
  let (iv, bv) = line(s.knots.1, s.degree.1, v)
  Array::makei(3, k => {
    Array::makei(3, l => {
      let mut q = v3(0.0, 0.0, 0.0)
      for i, a in bu {
        for j, b in bv {
          q = q + s.points[iu + i][iv + j].xyz().scale(a[k] * b[l])
        }
      }
      q
    })
  })
}

///|
fn steps_of(n : Int32) -> Array[Double] {
  Array::makei(n + 1, k => k.to_double() / n.to_double())
}

///|
/// A displacement of every point no lock holds, mostly along z.
fn bump(s : TensorNet, locks : Locks) -> Array[((Int32, Int32), @values.Vec3)] {
  let (rows, cols) = s.count()
  let moves = []
  for i in 0..<rows {
    for j in 0..<cols {
      if !locks.holds((i, j), (rows, cols)) {
        let k = ((i * 7 + j * 3) % 5).to_double()
        moves.push(((i, j), v3(0.4 * k, -0.3, 6.0 - k)))
      }
    }
  }
  moves
}

///|
test "a field made on a surface gives back its moved net exactly" {
  let s = wing()
  let moves = [((3, 2), v3(0.0, 0.0, 5.0)), ((2, 1), v3(1.0, -2.0, 0.5))]
  let out = OffsetField::from_moves(s, moves, Locks::none()).apply(s)
  assert_true(
    out.count() == s.count() && out.degree == s.degree && out.knots == s.knots,
  )
  for i, row in s.points {
    for j, a in row {
      let mut want = a.xyz()
      for m in moves {
        if m.0 == (i, j) {
          want = want + m.1
        }
      }
      let d = out.points[i][j].xyz() - want
      assert_true(d.x.abs() < 1.0e-12 && d.y.abs() < 1.0e-12)
      assert_true(d.z.abs() < 1.0e-12)
    }
  }
}

///|
/// Applied to the surface refined and raised, and to the surface moved and on another box, the result
/// is still `S(u, v) + D(u, v)` at every point.
test "a field follows the surface after its net changes upstream" {
  let s = wing()
  let field = OffsetField::from_moves(s, bump(s, held_all(1)), held_all(1))
  let displaced = field.apply(s)
  // the same shape on another net: a new knot and a knot doubled in u, one degree more in v
  let other = s.onto(
    (3, 4),
    (
      [0.0, 0.0, 0.0, 0.0, 0.2, 0.33, 0.45, 0.7, 0.8, 1.0, 1.0, 1.0, 1.0],
      [
        0.0, 0.0, 0.0, 0.0, 0.0, 0.3, 0.3, 0.5, 0.5, 0.8, 0.8, 1.0, 1.0, 1.0, 1.0,
        1.0,
      ],
    ),
  )
  assert_eq(other.count(), (9, 11))
  let again = field.apply(other)
  for u in steps_of(10) {
    for v in steps_of(10) {
      assert_true(sheet_at(other, u, v).dist(sheet_at(s, u, v)) < 1.0e-9)
      assert_true(
        sheet_at(again, u, v).dist(sheet_at(displaced, u, v)) < 1.0e-9,
      )
    }
  }
  // a point of the surface moved, on [2, 7] x [-1, 3]
  let points = s.points.map(r => r.copy())
  points[4][3] = { ..points[4][3], z: points[4][3].z + 9.0, }
  let moved : TensorNet = {
    ..s,
    points,
    knots: (knots_over(s.knots.0, 2.0, 7.0), knots_over(s.knots.1, -1.0, 3.0)),
  }
  let alone : TensorNet = {
    degree: field.degree,
    knots: field.knots,
    points: field.vectors.map(r => r.map(d => @geom.HPoint::weighted(d, 1.0))),
    rational: false,
  }
  let out = field.apply(moved)
  for a in steps_of(10) {
    for b in steps_of(10) {
      let (u, v) = (2.0 + 5.0 * a, -1.0 + 4.0 * b)
      let want = sheet_at(moved, u, v) + sheet_at(alone, a, b)
      assert_true(sheet_at(out, u, v).dist(want) < 1.0e-9)
    }
  }
}

///|
test "a wing edited with G2 locked sides keeps its border continuity" {
  let s = wing()
  let locks = held_all(3)
  let out = OffsetField::from_moves(s, bump(s, locks), locks).apply(s)
  assert_true(sheet_at(out, 0.5, 0.5).dist(sheet_at(s, 0.5, 0.5)) > 1.0)
  for t in steps_of(20) {
    for uv in [(0.0, t), (1.0, t), (t, 0.0), (t, 1.0)] {
      let a = sheet_derivs(s, uv.0, uv.1)
      let b = sheet_derivs(out, uv.0, uv.1)
      for k in 0..<3 {
        for l in 0..<3 {
          assert_true(a[k][l].dist(b[k][l]) < 1.0e-9 * (1.0 + a[k][l].len()))
        }
      }
    }
  }
}

///|
test "each lock keeps its own order and no more" {
  let s = wing()
  for rows in [1, 2] {
    let locks = { ..Locks::none(), u_min: rows, }
    let out = OffsetField::from_moves(s, bump(s, locks), locks).apply(s)
    let mut changed_next = false
    for v in steps_of(20) {
      let (a, b) = (sheet_derivs(s, 0.0, v), sheet_derivs(out, 0.0, v))
      for k in 0..<rows {
        assert_true(a[k][0].dist(b[k][0]) < 1.0e-9 * (1.0 + a[k][0].len()))
      }
      if a[rows][0].dist(b[rows][0]) > 1.0e-6 {
        changed_next = true
      }
    }
    assert_true(changed_next)
  }
}

///|
fn field_refused(make : () -> Unit raise FieldError) -> Bool {
  try make() catch {
    _ => true
  } noraise {
    _ => false
  }
}

///|
test "moves of held points, rational surfaces and bad input are refused" {
  let s = wing()
  let up = v3(0.0, 0.0, 1.0)
  let makes = (at : (Int32, Int32), by : @values.Vec3, locks : Locks) => {
    !field_refused(() => OffsetField::from_moves(s, [(at, by)], locks) |> ignore)
  }
  for at in [(0, 2), (1, 2), (6, 2), (5, 2), (3, 0), (3, 1), (3, 6), (3, 5)] {
    assert_false(makes(at, up, held_all(2)))
  }
  assert_true(makes((3, 3), up, held_all(2)))
  assert_false(makes((7, 0), up, Locks::none()))
  assert_false(makes((3, 2), v3(@double.not_a_number, 0.0, 1.0), Locks::none()))
  // a rational surface takes a field only on the net it was made on
  let rational = { ..s, rational: true, }
  let refined = rational.onto(
    (3, 3),
    ([0.0, 0.0, 0.0, 0.0, 0.2, 0.45, 0.6, 0.7, 1.0, 1.0, 1.0, 1.0], s.knots.1),
  )
  let field = OffsetField::from_moves(rational, [((3, 2), up)], Locks::none())
  assert_true(field_refused(() => field.apply(refined) |> ignore))
  let broken = {
    ..field,
    knots: (
      field.knots.0[:field.knots.0.length() - 1].to_owned(),
      field.knots.1,
    ),
  }
  assert_true(field_refused(() => broken.apply(s) |> ignore))
  assert_true(OffsetField::from_moves(s, [], Locks::none()).is_zero())
}

///|
/// A quarter of a cylinder of radius 10 and height 20 on its exact form, its top row moved out by half
/// the radius: a quarter of a cone's rim of radius 15, the bottom where it was.
test "a rational net takes its points moved with their weights" {
  let w = 0.5.sqrt()
  let round = [(10.0, 0.0, 1.0), (10.0, 10.0, w), (0.0, 10.0, 1.0)]
  let s : TensorNet = {
    degree: (2, 1),
    knots: ([0.0, 0.0, 0.0, 1.0, 1.0, 1.0], [0.0, 0.0, 1.0, 1.0]),
    points: round.map(p => {
      Array::makei(2, j => {
        @geom.HPoint::weighted(v3(p.0, p.1, 20.0 * j.to_double()), p.2)
      })
    }),
    rational: true,
  }
  let moves = round.mapi((i, p) => ((i, 1), v3(0.5 * p.0, 0.5 * p.1, 0.0)))
  let field = OffsetField::from_moves(s, moves, { ..Locks::none(), v_min: 1, })
  assert_true(field.on_net(s))
  let edited = field.apply(s)
  assert_true(edited.rational)
  for u in steps_of(20) {
    let (bottom, top) = (sheet_at(edited, u, 0.0), sheet_at(edited, u, 1.0))
    let r2 = (p : @values.Vec3) => p.x * p.x + p.y * p.y
    assert_true((r2(bottom) - 100.0).abs() < 1.0e-10)
    assert_true(bottom.z.abs() < 1.0e-12)
    assert_true((r2(top) - 225.0).abs() < 1.0e-10)
    assert_true((top.z - 20.0).abs() < 1.0e-12)
    let was = sheet_at(s, u, 1.0)
    assert_true((top.x - 1.5 * was.x).abs() < 1.0e-12)
    assert_true((top.y - 1.5 * was.y).abs() < 1.0e-12)
  }
  assert_true(moved_sides(s, edited) == (true, true, false, true))
}
