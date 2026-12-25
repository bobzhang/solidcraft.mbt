// New in this port, not ported.

///|
/// A wall 10 high over a cubic from (0, 0) to (30, 0).
fn wavy_wall() -> @brep.Surface {
  let across = [(0.0, 0.0), (10.0, 6.0), (20.0, -6.0), (30.0, 0.0)]
  Spline(
    u_knots=[0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0],
    v_knots=[0.0, 0.0, 1.0, 1.0],
    points=across.map(p => [v3(p.0, p.1, 0.0), v3(p.0, p.1, 10.0)]),
  )
}

///|
test "a spline wall moved, with its parameters and its sides" {
  let wall = wavy_wall()
  let domain = ((0.0, 1.0), (0.0, 1.0))
  for d in [1.5, -1.5] {
    let moved = offset_net(wall, domain, d)
    let side = net_side(moved, domain, v2(0.0, 1.0), v2(1.0, 1.0), (0.0, 2.0))
    for k in 0..<41 {
      let u = k.to_double() / 40.0
      for v in [0.0, 0.37, 1.0] {
        let (p, a, b) = surface_at(wall, u, v)
        let n = a.cross(b)
        let true_ = p + n.scale(d / n.len())
        assert_true(surface_at(moved, u, v).0.dist(true_) <= 1.0e-5)
      }
      let top = surface_at(moved, u, 1.0).0
      assert_true(curve_at(side, 2.0 * u).0.dist(top) <= 1.0e-9)
    }
  }
}

///|
test "a spline wall moved by more than it curves, or in part, is not covered" {
  let refused = (make : () -> @brep.Surface raise SurfacesError) => {
    let made = Some(make()) catch {
      NotCovered(_) => None
      _ => Some(wavy_wall())
    }
    made is None
  }
  let whole = ((0.0, 1.0), (0.0, 1.0))
  assert_true(refused(() => offset_net(wavy_wall(), whole, 60.0)))
  assert_true(
    refused(() => offset_net(wavy_wall(), ((0.0, 0.5), (0.0, 1.0)), 1.0)),
  )
  let bad = Some(offset_net(wavy_wall(), whole, @double.not_a_number)) catch {
    _ => None
  }
  assert_true(bad is None)
}
