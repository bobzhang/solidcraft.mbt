// Ported from the tests of `solidcore/crates/solidcore-kernel/src/geom/affine_fit.rs`.

///|
let corners : Array[@values.Vec3] = [
  at(0, 0, 0),
  at(1, 0, 0),
  at(0, 1, 0),
  at(0, 0, 1),
]

///|
test "a determinant that only rounding makes positive is no proper map" {
  let x = at(100000003, 100000004, 100000006).over(4096)
  let y = at(100000000, 100000001, 100000002).over(4096)
  assert_true(fit_between(corners, [at(0, 0, 0), x, y, x + y]) is None)
}

///|
test "rigid and affine fits keep the order of the points" {
  let from = [..corners, at(2, 3, 4)]
  let near = (map : @geom.Matrix, to : Array[@values.Vec3]) => {
    for i, p in from {
      assert_true(map.apply_point(p).dist(to[i]) < 1.0e-12)
    }
  }
  let turn = @geom.Matrix::rotation(at(4, -3, 1), at(1, 0, 1), 0.7) catch {
    _ => fail("no turn")
  }
  let to = from.map(p => turn.apply_point(p))
  guard fit_between(from, to) is Some(Rigid(map)) else { fail("not rigid") }
  near(map, to)
  let stretch = @geom.Matrix::of_axes(
    at(2, 0.1, 0),
    at(0, 3, 0),
    at(0, 0, 4),
    at(1, 0, 0),
  )
  let to = from.map(p => stretch.apply_point(p))
  guard fit_between(from, to) is Some(Affine(map)) else { fail("not affine") }
  near(map, to)
  to[4] = to[4] + at(0.01, 0, 0)
  assert_true(fit_between(from, to) is None)
  assert_true(fit_between(from, from.map(p => at(-p.x, p.y, p.z))) is None)
}

///|
test "a fit in a plane goes on to a proper normal and refuses a collapsed plane" {
  let from = [at(0, 0, 0), at(1, 0, 0), at(0, 1, 0), at(1, 1, 0)]
  let to = from.map(p => at(p.x * 2, 3, -p.y * 8))
  guard fit_between(from, to) is Some(Affine(map)) else { fail("not affine") }
  let up = map.apply_point(at(0, 0, 1)) - map.apply_point(at(0, 0, 0))
  assert_true(up.dist(at(0, 4, 0)) < 1.0e-12)
  for i, p in from {
    assert_true(map.apply_point(p).dist(to[i]) < 1.0e-12)
  }
  assert_true(fit_between(from, from.map(p => at(p.x, 0, 0))) is None)
  let nowhere = at(@double.not_a_number, 0, 0)
  assert_true(fit_between(from, from.map(_ => nowhere)) is None)
}
