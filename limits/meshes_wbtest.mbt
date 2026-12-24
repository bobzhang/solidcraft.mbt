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

///|
/// A mesh turned about z through the origin by an angle in degrees.
fn PlacedMesh::turned(self : PlacedMesh, angle : Double) -> PlacedMesh {
  let (sin, cos) = (@det.sin(radians(angle)), @det.cos(radians(angle)))
  let turn = (p : @values.Vec3) => {
    @values.vec3(p.x * cos - p.y * sin, p.x * sin + p.y * cos, p.z)
  }
  let triangles = self.triangles.map(t => Triangle::{
    a: turn(t.a),
    b: turn(t.b),
    c: turn(t.c),
  })
  let points = triangles.map(t => [t.a, t.b, t.c]).flatten()
  { triangles, bounds: @geom.Aabb3::from_iter(points.iter()), tree: None, }
}

///|
test "the volume two boxes share" {
  let v = (x : Double, y : Double, z : Double) => @values.vec3(x, y, z)
  let share = (a : PlacedMesh, b : PlacedMesh, wanted : Double) => {
    for pair in [(a, b), (b, a)] {
      let (volume, off) = shared_volume(pair.0, pair.1)
      if (volume - wanted).abs() > off + 1.0e-9 * wanted {
        println("\{volume} is not \{wanted}")
        return false
      }
    }
    true
  }
  let one = box_mesh(v(0, 0, 0), v(10, 10, 10))
  assert_true(share(one, box_mesh(v(5, 2, 2), v(15, 8, 8)), 180))
  assert_true(share(one, box_mesh(v(2, 2, 2), v(8, 8, 8)), 216))
  assert_true(share(one, box_mesh(v(-5, -5, 9), v(15, 15, 30)), 100))
  assert_true(share(one, box_mesh(v(10, 2, 2), v(15, 8, 8)), 0))
  assert_true(share(one, box_mesh(v(2, 2, 10), v(8, 8, 18)), 0))
  assert_true(share(one, box_mesh(v(12, 2, 2), v(15, 8, 8)), 0))
  // An eighth of a turn cuts off four corners, each a right triangle of height 5 * sqrt 2 - 5.
  let square = box_mesh(v(-5, -5, 0), v(5, 5, 10))
  let height = 5.0 * 2.0.sqrt() - 5.0
  let wanted = 1000.0 - 4.0 * height * height * 10.0
  assert_true(share(square, square.turned(45), wanted))
  // A door of 100 x 4 x 50 turned a little into its frame.
  let door = box_mesh(v(0, 0, 0), v(100, 4, 50))
  let frame = box_mesh(v(0, -10, 0), v(100, 0, 50))
  for angle in [1.0e-6, 0.001, 0.01, 0.04, 0.05, 1.0] {
    let turn = radians(angle)
    // A right triangle of legs 100 and 100 * tan, less its tip past the end of the frame.
    let tan = @det.sin(turn) / @det.cos(turn)
    let tip = 100.0 / @det.cos(turn) - 100.0
    let wanted = 50.0 * (5000.0 * tan - tip * tip / tan / 2.0)
    assert_true(share(door.turned(-angle), frame, wanted))
  }
  assert_true(share(door, frame, 0))
}
