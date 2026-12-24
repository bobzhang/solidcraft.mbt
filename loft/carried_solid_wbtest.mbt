// After solidcore-ops/tests/swept_volume.rs (`a_torus_carried_along_a_line_keeps_its_holes_track`)
// and crates/kernel-solidcore/src/swept_volume.rs (`a_box_slid_aslant_through_the_interface`,
// whose union is made in `build`: here its parts are measured).

///|
fn volume_in(b : @brep.Brep) -> Double raise {
  @tess.measure(b).volume
}

///|
test "a torus carried along a line keeps its hole's track" {
  let cases = [
    (3.0, 1.0, v3(9.0, 0.0, 0.0)),
    (3.0, 1.0, v3(0.0, -9.0, 0.0)),
    (3.0, 1.0, v3(-5.4, 7.2, 0.0)),
    (1.862, 0.514, v3(3.84, 0.0, 0.0)),
  ]
  for c in cases {
    let (big, r, by) = c
    let l = by.len()
    let ring = @primitives.make_torus(v3(0.0, 0.0, 0.0), big, r)
    guard torus_slid(ring.brep, by) is Some(solid) else { fail("no torus") }
    let volume = 4.0 * big * r * l +
      PI * r * r * l +
      PI * (2.0 * big * big * r + PI * big * r * r + 4.0 / 3.0 * r * r * r)
    let area = 4.0 * big * l +
      2.0 * PI * r * l +
      PI * (2.0 * big * big + 2.0 * PI * big * r + 4.0 * r * r)
    let m = @tess.measure(solid.brep)
    assert_true((m.volume - volume).abs() <= 1.0e-9 * volume)
    assert_true((m.area - area).abs() <= 1.0e-9 * area)
    assert_eq(solid.brep.faces.length(), 6)
    assert_eq(solid.brep.edges.length(), 12)
    assert_eq(solid.brep.vertices.length(), 8)
    assert_true(solid.brep.edges.iter().all(e => e.uses.length() == 2))
    edges_on_faces(solid.brep)
  }
}

///|
test "a torus slid less than its width or out of its plane is refused" {
  let ring = @primitives.make_torus(v3(0.0, 0.0, 0.0), 3.0, 1.0).brep
  for by in [v3(2.5, 0.0, 0.0), v3(0.0, 0.0, 4.0), v3(6.0, 0.0, 3.0)] {
    let said = try torus_slid(ring, by) catch {
      Unsupported(_) => true
      _ => false
    } noraise {
      _ => false
    }
    assert_true(said)
  }
}

///|
test "the sides of a box that lead sweep prisms" {
  let box = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 6.0, 4.0)).brep
  let aslant = leading_prisms(box, v3(8.0, 5.0, 3.0))
  assert_eq(aslant.length(), 3)
  let mut sum = volume_in(box)
  for p in aslant {
    sum = sum + volume_in(p)
  }
  assert_true((sum - 812.0).abs() < 1.0e-9 * 812.0)
  assert_eq(leading_prisms(box, v3(0.0, 0.0, -7.0)).length(), 1)
}

///|
test "a round bar and a ball slide into a stadium and a capsule" {
  let base = v3(1.0, 2.0, 3.0)
  let bar = @primitives.make_cylinder(base, axis_z, 3.0, 5.0).brep
  guard round_slid(bar, v3(0.0, 4.0, 0.0)) is Some([stadium]) else {
    fail("no stadium")
  }
  let due = 5.0 * (9.0 * PI + 24.0)
  assert_true((volume_in(stadium) - due).abs() < 1.0e-9 * due)
  // along its axis it is its end that leads
  assert_true(round_slid(bar, v3(0.0, 0.0, 4.0)) is None)
  guard leading_prisms(bar, v3(0.0, 0.0, 4.0)) is [on] else { fail("no end") }
  assert_true((volume_in(on) - 36.0 * PI).abs() < 1.0e-9 * 36.0 * PI)
  let ball = @primitives.make_sphere(base, 3.0).brep
  guard round_slid(ball, v3(4.0, 0.0, 0.0)) is Some([a, b]) else {
    fail("no capsule")
  }
  let due = 36.0 * PI + 36.0 * PI
  assert_true((volume_in(a) + volume_in(b) - due).abs() < 1.0e-9 * due)
}

///|
test "a slide that moves nothing is refused" {
  let box = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(1.0, 1.0, 1.0)).brep
  for by in [v3(0.0, 0.0, 0.0), v3(@double.not_a_number, 0.0, 1.0)] {
    let said = try leading_prisms(box, by) catch {
      Invalid(why) => why
      _ => ""
    } noraise {
      _ => ""
    }
    assert_eq(said, "swept volume: the motion moves nothing or is not finite")
  }
}

///|
test "a sweep without its ends is an open sheet of its walls" {
  let solid = sweep_along(up(0.0), box_loop(10.0, 10.0), rising(40.0))
  let sheet = uncapped(solid)
  assert_eq(sheet.brep.faces.length(), 4)
  assert_eq(sheet.origins.length(), 4)
  let open = sheet.brep.edges.filter(e => e.uses.length() == 1)
  assert_eq(open.length(), 8)
  assert_eq(sheet.brep.edges.length(), 12)
  edges_on_faces(sheet.brep)
}
