// `a_body_face_is_faired_with_its_edges_untouched_and_its_history_kept` of
// crates/kernel-solidcore/src/fair.rs.

///|
fn fair_options(
  iterations : Int64,
  tolerance : Double,
) -> @network.FairOptions raise {
  @network.FairOptions::new(1.0, iterations, false, tolerance)
}

///|
fn fair_stop(
  body : @brep.Brep,
  picked : Array[Int32],
  tolerance : Double,
) -> String raise {
  let opts = fair_options(1L, tolerance)
  try @surfaces.fair_faces(body, picked, opts) catch {
    Refused(why) => why
    e => fail("another failure: \{e.to_string()}")
  } noraise {
    _ => fail("not refused")
  }
}

///|
test "a_body_face_is_faired_with_its_edges_untouched_and_its_history_kept" {
  let knots = [0.0, 0.0, 0.0, 0.0, 1.0, 2.0, 3.0, 3.0, 3.0, 3.0]
  let along = i => (knots[i + 1] + knots[i + 2] + knots[i + 3]) / 3.0
  let smooth = Array::makei(6, i => {
    Array::makei(6, j => {
      ({ x: 20.0 * along(i), y: 15.0 * along(j), z: 0.0, } : @values.Vec3)
    })
  })
  let rough = smooth.map(r => r.copy())
  for b in [(2, 2, 3.0), (3, 3, -2.0), (2, 3, 1.5)] {
    let p = rough[b.0][b.1]
    rough[b.0][b.1] = { ..p, z: p.z + b.2, }
  }
  let body = net_built((3, 3), rough, knots=(knots, knots))
  let (made, report) = @surfaces.fair_faces(body, [0], fair_options(6L, 50.0))
  let faired = made.body
  // the body's edges and vertices are the very ones it had
  assert_true(faired.edges == body.edges)
  assert_true(faired.vertices == body.vertices)
  assert_eq(faired.faces.length(), 1)
  assert_true(
    made.faces is [{ origins: [Face(operand=0, face=0)], change: Modified, }],
  )
  assert_true(report.energy_after < 1.0e-9 * report.energy_before)
  // the surface is back on the plane, its boundary rows bit for bit as they were
  guard faired.faces[0].surface is Spline(points~, ..) else {
    fail("a B-spline face")
  }
  for i in 0..<6 {
    for j in 0..<6 {
      if i == 0 || i == 5 || j == 0 || j == 5 {
        assert_true(points[i][j] == rough[i][j])
      } else {
        assert_true(points[i][j].dist(smooth[i][j]) < 1.0e-6)
      }
    }
  }
  assert_eq(fair_stop(body, [7], 1.0), "no face 7: the body has 1")
  assert_eq(fair_stop(body, [], 1.0), "pick the faces to fair")
  // a face with no control points to fair is refused, by name
  let flat = @surfaces.extrude_sheet(
    @values.plane_xy,
    [[Line(a={ x: 0.0, y: 0.0, }, b={ x: 10.0, y: 0.0, })]],
    0.0,
    10.0,
  )
  assert_true(fair_stop(flat.body, [0], 1.0).contains("not a B-spline face"))
}
