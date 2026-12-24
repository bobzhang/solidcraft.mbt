///|
/// The mesh of a box from `lo` to `hi`.
fn box_mesh(lo : @values.Vec3, hi : @values.Vec3) -> PlacedMesh {
  let p = Array::makei(8, i => {
    @values.vec3(
      if (i & 1) == 0 {
        lo.x
      } else {
        hi.x
      },
      if (i & 2) == 0 {
        lo.y
      } else {
        hi.y
      },
      if (i & 4) == 0 {
        lo.z
      } else {
        hi.z
      },
    )
  })
  let sides = [
    (0, 2, 3, 1),
    (4, 5, 7, 6),
    (0, 1, 5, 4),
    (2, 6, 7, 3),
    (0, 4, 6, 2),
    (1, 3, 7, 5),
  ]
  let triangles = []
  for s in sides {
    triangles.push(Triangle::{ a: p[s.0], b: p[s.1], c: p[s.2], })
    triangles.push(Triangle::{ a: p[s.0], b: p[s.2], c: p[s.3], })
  }
  { triangles, bounds: @geom.Aabb3::from_iter(p.iter()), tree: None, }
}

///|
test "the gap of two boxes" {
  let v = (x : Double, y : Double, z : Double) => @values.vec3(x, y, z)
  let one = box_mesh(v(0, 0, 0), v(10, 10, 10))
  let gap = (other : PlacedMesh, limit : Double) => {
    let work : Work = { spent: 0.0, }
    let there = mesh_gap(one, other, limit, work).map(g => g.0)
    let back = mesh_gap(other, one, limit, work).map(g => g.0)
    assert_eq(there, back)
    there
  }
  let far = @double.infinity
  // Face to face, edge to edge and corner to corner.
  assert_eq(gap(box_mesh(v(13, 2, 2), v(15, 8, 8)), far), Some(3.0))
  assert_eq(gap(box_mesh(v(13, 14, 0), v(15, 20, 10)), far), Some(5.0))
  assert_eq(gap(box_mesh(v(11, 12, 12), v(15, 20, 15)), far), Some(3.0))
  // Farther than asked for, touching, crossing, and one inside the other.
  assert_eq(gap(box_mesh(v(13, 2, 2), v(15, 8, 8)), 2.0), None)
  assert_eq(gap(box_mesh(v(10, 2, 2), v(15, 8, 8)), far), Some(0.0))
  assert_eq(gap(box_mesh(v(5, 2, 2), v(15, 8, 8)), far), Some(0.0))
  assert_eq(gap(box_mesh(v(2, 2, 2), v(8, 8, 8)), 1.0), Some(0.0))
}

///|
test "the tree finds every box that passes" {
  let boxes = Array::makei(200, i => {
    let x = (i * 37 % 200).to_double()
    @geom.Aabb3::{ min: @values.vec3(x, 0, 0), max: @values.vec3(x + 1, 1, 1), }
  })
  let found = []
  Tree::new(boxes).visit(b => b.min.x <= 20.0, i => {
    if boxes[i].min.x <= 20.0 {
      found.push(boxes[i].min.x)
    }
  })
  found.sort()
  assert_eq(found, Array::makei(21, i => i.to_double()))
}
