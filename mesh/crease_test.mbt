///|
const THETA : Double = 0.5235987755982988

///|
fn degrees(d : Double) -> Double {
  d * (3.141592653589793 / 180.0)
}

///|
fn far_apart(a : @values.Vec3, b : @values.Vec3) -> Double {
  let d = a - b
  (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
}

///|
/// Two triangles that share the side on the x axis and turn by `THETA` there.
fn fold() -> @mesh.Mesh {
  @mesh.Mesh::new(
    positions=[zero, x, y, @values.vec3(0.0, -@det.cos(THETA), @det.sin(THETA))],
    triangles=[(0, 1, 2), (1, 0, 3)],
  )
}

///|
test "crease normals respect angles, groups and duplicate vertex seams" {
  let mesh = fold()
  let flat = mesh.crease_corner_normals(degrees(20.0))
  assert_true(far_apart(flat[0].0, z) < 1.0e-12)
  assert_true(
    far_apart(flat[1].1, @values.vec3(0.0, @det.sin(THETA), @det.cos(THETA))) <
    1.0e-12,
  )
  let smooth = mesh.crease_corner_normals(degrees(40.0))
  let half = THETA / 2.0
  let expected = @values.vec3(0.0, @det.sin(half), @det.cos(half))
  assert_true(far_apart(smooth[0].0, expected) < 1.0e-12)
  assert_true(smooth[0].0 == smooth[1].1)
  assert_true(mesh.crease_corner_normals(1.0, groups=[1, 2]) == flat)
  assert_true(mesh.crease_corner_normals(1.0, groups=[0, 0]) == flat)
  assert_true(mesh.crease_corner_normals(1.0, groups=[7, 7]) == smooth)
  let p = mesh.positions
  let split = @mesh.Mesh::new(positions=[p[0], p[1], p[2], p[1], p[0], p[3]], triangles=[
    (0, 1, 2),
    (3, 4, 5),
  ])
  assert_true(split.crease_corner_normals(1.0) == smooth)
  let refusal = (angle, groups : ArrayView[UInt32]) => {
    try {
      mesh.crease_corner_normals(angle, groups~) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  let bad = "invalid mesh smoothing angle or group count"
  assert_eq(refusal(@double.not_a_number, [1, 1]), bad)
  assert_eq(refusal(1.0, [1]), bad)
  let cube = @mesh.Mesh::new(positions=cube_points(), triangles=cube_triangles)
  let normals = cube.crease_corner_normals(degrees(45.0))
  for i, t in cube.triangles {
    guard! cube.tri(t) is Some((a, b, c))
    guard! @mesh.faceted_area_properties([a, b, c], [(0, 1, 2)], () => false)
      is Some((_, _, Some(face)))
    let (n0, n1, n2) = normals[i]
    for n in [n0, n1, n2] {
      assert_true(far_apart(n, face) < 1.0e-12)
    }
  }
}

///|
test "crease normals skip degenerate faces without breaking valid fans" {
  let mesh = fold()
  let expected = mesh.crease_corner_normals(degrees(40.0))
  // Repeated indices, coincident vertices and distinct collinear vertices all
  // touch the healthy pair's shared edge. None may break that smoothing fan.
  mesh.positions.append([x, x.scale(2.0)])
  mesh.triangles.append([(0, 1, 1), (0, 1, 4), (0, 1, 5)])
  for
    normals in [
      mesh.crease_corner_normals(degrees(40.0)),
      mesh.crease_corner_normals(degrees(40.0), groups=[7, 7, 7, 7, 7]),
    ] {
    assert_true(normals[:2] == expected[:])
    for corner in normals[2:] {
      assert_true(corner == (z, z, z))
    }
    for t in normals {
      for n in [t.0, t.1, t.2] {
        assert_true(n.is_finite() && (far_apart(n, zero) - 1.0).abs() < 1.0e-12)
      }
    }
  }
  let refusal = () => {
    try {
      mesh.crease_corner_normals(1.0) |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  mesh.triangles.push((0, 1, 0xFFFF_FFFF))
  assert_true(refusal().contains("index is missing"))
  mesh.triangles.pop() |> ignore
  mesh.positions[0] = @values.vec3(@double.infinity, 0.0, 0.0)
  assert_true(refusal().contains("non-finite"))
}
