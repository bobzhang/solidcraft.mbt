// The tests of `solidcore-tess/src/mesher/grid.rs`, and of its thinning in `mesher/tests.rs`.

///|
/// A unit square boundary with `k` nodes per side, counter-clockwise from (0, 0).
fn square_points(k : Int32) -> Array[@values.Vec2] {
  let f = (i : Int32) => i.to_double() / k.to_double()
  Array::makei(k, i => v2(f(i), 0.0)) +
  Array::makei(k, i => v2(1.0, f(i))) +
  Array::makei(k, i => v2(1.0 - f(i), 1.0)) +
  Array::makei(k, i => v2(0.0, 1.0 - f(i)))
}

///|
test "grid_and_strips_tile_the_box_exactly" {
  for
    item in [
      (1, [0.5], [0.5]),
      (5, [0.3, 0.6], [0.2, 0.4, 0.8]),
      (13, [0.5], [0.1, 0.9]),
    ] {
    let (k, us, vs) = item
    let b = square_points(k)
    guard! quad_of(b) is Some(q)
    guard! q.structured(b, us, vs) is Some(out)
    check_cover(b, [(0, b.length())], 1.0, out)
  }
}

///|
test "a_pole_side_is_a_two_node_chain" {
  // A triangle-like patch whose top side is a pole (two copies of one point in 3D).
  let b = points([(0.0, 0.0), (0.5, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
  guard! quad_of(b) is Some(q)
  guard! q.structured(b, [0.5], [0.5]) is Some(out)
  // One grid node, (0.5, 0.5), fanned to each of the five boundary segments.
  assert_eq(out.0, [v2(0.5, 0.5)])
  assert_eq(out.1.length(), 5)
  check_cover(b, [(0, 5)], 1.0, out)
}

///|
test "straight_faces_are_one_strip" {
  // Five nodes along the bottom, three along the top, single-segment ends.
  let b = points([
    (0.0, 0.0),
    (0.25, 0.0),
    (0.5, 0.0),
    (0.75, 0.0),
    (1.0, 0.0),
    (1.0, 1.0),
    (0.5, 1.0),
    (0.0, 1.0),
  ])
  guard! quad_of(b) is Some(q)
  guard! q.strip(b, 0) is Some(tris)
  assert_eq(tris.length(), 6)
  assert_true((covered(b, tris) - 1.0).abs() < 1.0e-12)
  // Transposed: the long sides run along v.
  let t = b.map(p => v2(p.y, p.x)).rev()
  guard! quad_of(t) is Some(q)
  guard! q.strip(t, 1) is Some(tris)
  assert_true((covered(t, tris) - 1.0).abs() < 1.0e-12)
  assert_true(q.strip(b, 0) is None || q.strip(t, 0) is None)
}

///|
/// A strip whose two long sides carry the same parameters (a cylinder wall along its axis)
/// takes the same diagonals when one side's nodes are off by rounding, either way: a copy moved
/// to another place meshes as the original (#16815).
test "a_strip_splits_its_quads_alike_when_its_nodes_are_off_by_rounding" {
  // Six nodes along the bottom and the same six along the top, single-segment ends.
  let k = 6
  let strip = (off : Double) => {
    let f = (i : Int32) => i.to_double() / (k - 1).to_double()
    let b = Array::makei(k, i => v2(f(i), 0.0)) +
      Array::makei(k, i => {
        // The top's inner nodes: its corners stay on the box.
        let inner = i > 0 && i < k - 1
        v2(f(k - 1 - i) + (if inner { off } else { 0.0 }), 1.0)
      })
    quad_of(b).unwrap().strip(b, 0).unwrap()
  }
  let exact = strip(0.0)
  assert_eq(exact.length(), 2 * (k - 1))
  assert_eq(strip(-1.0e-14), exact)
  assert_eq(strip(1.0e-14), exact)
}

///|
test "not_a_quad" {
  // A hole-like loop inside the box, and a five-cornered loop.
  assert_true(quad_of(points([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0)])) is None)
  assert_true(
    quad_of(
      points([(0.0, 0.0), (1.0, 0.0), (1.0, 0.5), (0.5, 1.0), (0.0, 1.0)]),
    )
    is None,
  )
}

///|
/// Thinning keeps a grid within its cap whatever the rounding, both ends of each direction,
/// and never fewer than two lines a direction (a cap below four points takes four).
test "thinned_grid_lines_stay_within_the_cap" {
  for
    item in [
      (1237, 122, 150000),
      (8192, 3, 1000),
      (3, 8192, 10),
      (2, 2, 1),
      (5000, 5000, 4),
    ] {
    let (nu, nv, cap) = item
    let (us, vs) = thin_grid(
      even_lines(0.0, 1.0, nu - 1),
      even_lines(0.0, 1.0, nv - 1),
      cap,
    )
    assert_true(us.length() * vs.length() <= cap.max(4))
    for lines in [us, vs] {
      assert_true(lines.length() >= 2)
      assert_eq(lines[0], 0.0)
      assert_eq(lines[lines.length() - 1], 1.0)
    }
  }
}
