///|
let limits : @mesh.MeshBufferLimits = {
  positions: 3,
  triangles: 1,
  edges: 2,
  stations: 3,
  faces: 8,
  unowned_face: None,
}

///|
let zero : @values.Vec3 = @values.vec3_zero

///|
let x : @values.Vec3 = @values.vec3_x

///|
let y : @values.Vec3 = @values.vec3_y

///|
let z : @values.Vec3 = @values.vec3_z

///|
fn fixture() -> @mesh.Mesh {
  @mesh.Mesh::new(
    positions=[zero, x, y],
    normals=[z, z, z],
    triangles=[(0, 1, 2)],
    tri_face=[7],
    edges=[[zero, x], [y]],
    seams=[true],
    smooth_edges=[false, true],
    sharp_edges=[true],
    edge_faces=[[6, 7], [7]],
  )
}

///|
/// The original counts capacities; this port lengths, at the same item sizes.
test "heap bytes counts every list" {
  let expected = 6 * 24 + 12 + 4 + (2 * 24 + 3 * 24) + (2 * 24 + 3 * 4) + 4
  assert_eq(fixture().heap_bytes(), expected.to_int64())
  assert_eq(@mesh.Mesh::new().heap_bytes(), 0L)
}

///|
test "triangle sides lists each side once" {
  let a = zero
  let b = x
  let c = @values.vec3(1.0, 1.0, 0.0)
  let d = y
  let mesh = @mesh.Mesh::new(positions=[a, b, c, a, c, d, a, a, b], triangles=[
    (0, 1, 2),
    (3, 4, 5),
    (6, 7, 8),
    (0, 1, 99),
  ])
  let sides = mesh.triangle_sides()
  // The square's four sides and its diagonal.
  assert_eq(sides.length(), 5)
  assert_true(sides.any(s => s == (c, a) || s == (a, c)))
}

///|
test "display buffer limits check each count and preserve optional metadata" {
  let mesh = fixture()
  assert_true(mesh.buffers_within(limits))
  for
    tight in [
      { ..limits, positions: 2, },
      { ..limits, triangles: 0, },
      { ..limits, edges: 1, },
      { ..limits, stations: 2, },
      { ..limits, faces: 7, },
    ] {
    assert_false(mesh.buffers_within(tight))
  }
  let optional = fixture()
  optional.seams.clear()
  optional.smooth_edges.clear()
  optional.sharp_edges.clear()
  optional.edge_faces.clear()
  assert_true(optional.buffers_within(limits))
  assert_true(
    @mesh.Mesh::new().buffers_within({
      positions: 0,
      triangles: 0,
      edges: 0,
      stations: 0,
      faces: 0,
      unowned_face: None,
    }),
  )
  // Geometric regularity is not a buffer property.
  optional.triangles[0] = (0, 0, 0)
  assert_true(optional.buffers_within(limits))
}

///|
test "display buffer limits refuse nonfinite indices and malformed metadata" {
  for defect in 0..<13 {
    let mesh = fixture()
    match defect {
      0 => mesh.positions[1] = { ..x, x: @double.not_a_number, }
      1 => mesh.normals[1] = { ..z, y: @double.infinity, }
      2 => mesh.edges[0][1] = { ..x, z: @double.neg_infinity, }
      3 => mesh.normals.pop() |> ignore
      4 => mesh.triangles[0] = (0, 1, 3)
      5 => mesh.tri_face.clear()
      6 => mesh.tri_face[0] = 8
      7 => mesh.seams.append([false, false])
      8 => mesh.smooth_edges.push(false)
      9 => mesh.sharp_edges.append([false, false])
      10 => mesh.edge_faces.push([])
      11 => mesh.edge_faces[0].push(6)
      _ => mesh.edge_faces[0][1] = 8
    }
    assert_false(mesh.buffers_within(limits), msg="defect \{defect}")
  }
}

///|
test "display buffer limits require explicit whole surface label permission" {
  let mesh = fixture()
  let unowned = 0xFFFF_FFFFU
  mesh.tri_face[0] = unowned
  mesh.edge_faces[0][1] = unowned
  assert_false(mesh.buffers_within(limits))
  let permitted = { ..limits, unowned_face: Some(unowned), }
  assert_true(mesh.buffers_within(permitted))
  mesh.tri_face[0] = 8
  assert_false(mesh.buffers_within(permitted))
  mesh.tri_face[0] = unowned
  mesh.edge_faces[0][1] = 8
  assert_false(mesh.buffers_within(permitted))
}

///|
/// The part of the original's `display_edge_masks…` test (crates/geom) that
/// needs no `surface_patch`.
test "edge masks keep identity" {
  let mesh = @mesh.Mesh::new(
    edges=[[zero, z], [zero, z]],
    edge_faces=[[0, 1], [1, 2]],
    seams=[true, true],
    smooth_edges=[true, false],
  )
  assert_false(mesh.shaded_edge_visible(0))
  mesh.smooth_edges[0] = false
  mesh.sharp_edges.append([true, false])
  assert_true(mesh.shaded_edge_visible(0))
  assert_true(mesh.edge_pickable(0))
  assert_false(mesh.edge_pickable(1))
  assert_eq(mesh.edges.length(), 2)
  assert_true(mesh.face_edges(1) == [0, 1])
  mesh.display_only_edges = true
  assert_true(mesh.edge_visible(0))
  assert_false(mesh.edge_pickable(0))
  // An index past every list: an edge nothing is said of is drawn.
  assert_true(mesh.edge_visible(99))
}

///|
suberror Stop

///|
test "remap faces keeps, relabels and drops, or changes nothing" {
  let mesh = @mesh.Mesh::new()
  mesh.push_triangle((0, 1, 2), 4)
  mesh.push_triangle((2, 1, 3), 5)
  mesh.push_triangle((3, 1, 4), 4)
  assert_eq(mesh.faces_with_triangles(), 2)
  let failed = try {
    mesh.remap_faces(f => if f == 5 { raise Stop } else { Some(0) })
    false
  } catch {
    _ => true
  }
  assert_true(failed)
  assert_true(mesh.tri_face == [4, 5, 4])
  mesh.remap_faces(f => if f == 4 { Some(9) } else { None })
  assert_true(mesh.tri_face == [9, 9])
  assert_true(mesh.triangles == [(0, 1, 2), (3, 1, 4)])
  assert_eq(mesh.triangle_count(), 2)
  assert_eq(mesh.triangle_indices().length(), 2)
}

///|
test "flat lit compares normals in single precision" {
  let mesh = @mesh.Mesh::new(
    normals=[z, @values.vec3(-0.0, 1.0e-60, 1.0 + 1.0e-12), z, x],
    triangles=[(0, 1, 2)],
  )
  assert_true(mesh.is_flat_lit())
  mesh.triangles.push((0, 1, 3))
  assert_false(mesh.is_flat_lit())
  // Corners without normals are alike.
  assert_true(@mesh.Mesh::new(triangles=[(0, 1, 2)]).is_flat_lit())
}

///|
test "json holds what the original saves" {
  let mesh = fixture()
  let json = ToJson::to_json(mesh)
  json_inspect(json, content={
    "positions": [[0, 0, 0], [1, 0, 0], [0, 1, 0]],
    "normals": [[0, 0, 1], [0, 0, 1], [0, 0, 1]],
    "triangles": [[0, 1, 2]],
    "tri_face": [7],
    "edges": [[[0, 0, 0], [1, 0, 0]], [[0, 1, 0]]],
    "seams": [true],
    "edge_faces": [[6, 7], [7]],
  })
  let back : @mesh.Mesh = @json.from_json(json)
  mesh.smooth_edges.clear()
  mesh.sharp_edges.clear()
  assert_true(back == mesh)
  let bad : @mesh.Mesh? = Some(@json.from_json({ "positions": [] })) catch {
    _ => None
  }
  assert_true(bad is None)
}

///|
test "tolerances" {
  assert_true(@mesh.MeshTolerance::chord(0.1) == { chord: 0.1, angle: None, })
  assert_true(
    @mesh.MeshTolerance::display_of(200.0) ==
    { chord: 0.2, angle: Some(@mesh.DISPLAY_ANGLE), },
  )
  assert_true(
    @mesh.MeshTolerance::display_of(@double.not_a_number).chord == 1.0e-3,
  )
  assert_true(@mesh.MeshTolerance::export_of(1.0).chord == 1.0e-3)
  let (_, none) = @mesh.MeshTolerance::chord(0.1).key()
  assert_eq(none, 0xFFFF_FFFF_FFFF_FFFFUL)
}
