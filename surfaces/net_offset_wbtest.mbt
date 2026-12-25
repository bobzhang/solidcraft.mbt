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

///|
/// A quarter of a torus as a rational net, its meridian the whole circle: moved exactly, where a fit
/// would only be near.
test "a turned arc held as a net is moved exactly" {
  let half = 0.5.sqrt()
  let (major, minor) = (14.05, 2.83)
  let circle = (r : Double) => {
    [
      (major + r, 0.0, 1.0),
      (major + r, r, half),
      (major, r, 1.0),
      (major - r, r, half),
      (major - r, 0.0, 1.0),
      (major - r, -r, half),
      (major, -r, 1.0),
      (major + r, -r, half),
      (major + r, 0.0, 1.0),
    ]
  }
  let turns = [(1.0, 0.0, 1.0), (1.0, 1.0, half), (0.0, 1.0, 1.0)]
  let net = (r : Double) => {
    turns.map(t => {
      circle(r).map(p => hp(v3(p.0 * t.0, p.0 * t.1, p.1), p.2 * t.2))
    })
  }
  let round = [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0]
  let quarter_turn = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let whole = ((0.0, 1.0), (0.0, 1.0))
  let along : @brep.Surface = RationalSpline(
    u_knots=quarter_turn,
    v_knots=round,
    homogeneous=net(minor),
  )
  let across : @brep.Surface = RationalSpline(
    u_knots=round,
    v_knots=quarter_turn,
    homogeneous=@nurbs.transposed(net(minor)),
  )
  // the one's normal points in, the other's out
  for by in [0.3, -0.3] {
    let mut sum = 0.0
    for case in [(along, false), (across, true)] {
      let (surface, swapped) = case
      guard offset_net(surface, whole, by)
        is RationalSpline(u_knots~, v_knots~, homogeneous~) else {
        fail("not a rational net")
      }
      assert_eq(if swapped { u_knots } else { v_knots }, round)
      let rows = if swapped {
        @nurbs.transposed(homogeneous)
      } else {
        homogeneous
      }
      let r = plain(rows[0][0]).x - major
      sum += r
      assert_true(((r - minor).abs() - 0.3).abs() <= 1.0e-12)
      for i, row in net(r) {
        for j, h in row {
          assert_true(plain(rows[i][j]).dist(plain(h)) <= 1.0e-11)
          assert_true((rows[i][j].w - h.w).abs() <= 1.0e-12)
        }
      }
    }
    assert_true((sum - 2.0 * minor).abs() <= 1.0e-11)
  }
}
