// Whole bodies, against distances known by formula.

///|
fn solid(made : @primitives.Solid) -> @between.Solid raise {
  @between.Solid::of(made.brep)
}

///|
test "how near two bodies come, over all their faces" {
  let block = solid(@primitives.make_box(v(0, 0, 0), v(40, 30, 10)))
  let near = (other : @primitives.Solid, expected : Double) => {
    let other = solid(other)
    guard block.nearest(other, 100) is Some((d, p, q, exact)) else {
      fail("nothing")
    }
    close(d, expected)
    let way = q - p
    close((way.x * way.x + way.y * way.y + way.z * way.z).sqrt(), expected)
    assert_true(exact)
    guard other.nearest(block, 100) is Some((back, _, _, _)) else {
      fail("nothing")
    }
    close(back, expected)
    assert_true(block.nearest(other, expected * 0.99) is None)
    assert_false(block.holds(other))
    assert_false(other.holds(block))
  }
  near(@primitives.make_sphere(v(17.3, 11.1, 25), 4), 11)
  near(@primitives.make_sphere(v(43, 11.1, 14), 4), 1)
  near(@primitives.make_sphere(v(42, 33, 16), 4), 3)
  near(@primitives.make_cylinder(v(-20, -10, 5), v(1, 0, 0), 5, 100), 5)
  // Beyond a corner of the block, 9 and 12 away.
  near(@primitives.make_box(v(49, 42, 0), v(60, 60, 10)), 15)
}

///|
test "bodies in contact, crossing, and one inside the other" {
  let block = solid(@primitives.make_box(v(0, 0, 0), v(40, 30, 10)))
  let on_top = solid(@primitives.make_box(v(5, 5, 10), v(8, 8, 20)))
  assert_true(block.nearest(on_top, 1) is Some((0.0, _, _, true)))
  let across = solid(@primitives.make_box(v(5, 5, 5), v(8, 8, 20)))
  assert_true(block.mesh_gap(across, 0) is Some(0.0))
  let inside = solid(@primitives.make_sphere(v(20, 15, 5), 2))
  assert_true(block.holds(inside))
  assert_false(inside.holds(block))
  assert_true(block.mesh_gap(inside, 1) is None)
  assert_true(block.has(v(1, 1, 1)))
  assert_false(block.has(v(1, 1, 11)))
  // In the hole of a ring, and in the ring.
  let ring = solid(@primitives.make_torus(v(0, 0, 0), 30, 8))
  assert_false(ring.holds(solid(@primitives.make_sphere(v(0, 0, 0), 2))))
  assert_true(ring.holds(solid(@primitives.make_sphere(v(0, 30, 0), 2))))
  assert_true(ring.has(v(-25, 0, 1)))
  assert_false(ring.has(v(-20, 0, 1)))
}
