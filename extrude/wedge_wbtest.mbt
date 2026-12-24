///|
/// Volume by the corners of the flat faces, and the counts of faces, edges and vertices.
fn wedge_sum(brep : @brep.Brep) -> (Double, Int32, Int32, Int32) {
  let mut volume = 0.0
  for face in brep.faces {
    for l in face.loops {
      guard l is Edges(edges~) else { continue }
      let points = edges.map(u => {
        let e = brep.edges[u.edge]
        brep.vertices[if u.forward { e.vertices.0 } else { e.vertices.1 }].point
      })
      for i in 1..<(points.length() - 1) {
        volume = volume + points[0].dot(points[i].cross(points[i + 1])) / 6.0
      }
    }
  }
  (volume, brep.faces.length(), brep.edges.length(), brep.vertices.length())
}

///|
test "wedges are closed, face outward and have the volume of a prismatoid" {
  let v = @values.vec3
  let near = (a : Double, b : Double) => (a - b).abs() < 1.0e-9 * b
  // A frustum: h/6 (A + 4 M + B), with M the section half way up.
  let whole = wedge(v(1.0, 2.0, 3.0), v(10.0, 6.0, 8.0), (2.0, 7.0), (1.0, 5.0))
  whole.validate()
  let (volume, f, e, n) = wedge_sum(whole)
  assert_true(near(volume, 80.0 + 4.0 * 7.5 * 6.0 + 20.0))
  assert_eq((f, e, n), (6, 12, 8))
  // One span collapsed: five faces.
  let ridge = wedge(v(0.0, 0.0, 0.0), v(10.0, 6.0, 8.0), (4.0, 4.0), (0.0, 8.0))
  ridge.validate()
  let (volume, f, e, n) = wedge_sum(ridge)
  assert_true(near(volume, 240.0))
  assert_eq((f, e, n), (5, 9, 6))
  // A top past the box flares outward.
  let flared = wedge(
    v(0.0, 0.0, 0.0),
    v(10.0, 6.0, 8.0),
    (-1.0, 12.0),
    (0.0, 8.0),
  )
  flared.validate()
  assert_true(near(wedge_sum(flared).0, 552.0))
}

///|
test "wedges that are none are refused" {
  let v = @values.vec3
  let refusal = (size : Vec3, x : (Double, Double), z : (Double, Double)) => {
    try wedge(v(0.0, 0.0, 0.0), size, x, z) catch {
      Invalid(why) => why
      Failed(why) => "failed: " + why
    } noraise {
      _ => "made"
    }
  }
  let size = v(10.0, 6.0, 8.0)
  let bad = "\{OP_WEDGE}: non-positive size or unordered top span"
  assert_eq(refusal(v(0.0, 6.0, 8.0), (0.0, 1.0), (0.0, 1.0)), bad)
  assert_eq(refusal(size, (2.0, 1.0), (0.0, 1.0)), bad)
  assert_eq(refusal(size, (0.0, 0.0 / 0.0), (0.0, 1.0)), bad)
  assert_eq(
    refusal(size, (2.0, 2.0), (1.0, 1.0)),
    "\{OP_WEDGE}: both top spans collapsed: an apex, not a wedge",
  )
}
