// The meshes and the numbers wanted are those of the faceted tests of solidcore-meshfit's
// mesh_reconstruction/tests.rs.

///|
fn p3(x : Double, y : Double, z : Double) -> Vec3 {
  @values.vec3(x, y, z)
}

///|
fn close(got : Double, want : Double, by : Double) -> Unit raise {
  if !((got - want).abs() <= by) {
    fail("\{got} is not \{want}")
  }
}

///|
/// The mesh as a solid of its facets, also where straight parts would do.
fn as_facets(
  points : ArrayView[Vec3],
  triangles : ArrayView[(Int32, Int32, Int32)],
  tolerance : Double,
) -> Faceted raise Refused {
  weld(points, triangles, tolerance).solid()
}

///|
/// The solid of a mesh, measured, with this many faces.
fn made(mesh : Mesh, faces : Int32, volume : Double) -> Faceted raise {
  let found = as_facets(mesh.points, mesh.triangles, 0.05)
  assert_eq(found.body.faces.length(), faces)
  close(found.volume, volume, 1.0e-6)
  close(@tess.measure(found.body).volume, volume, 1.0e-6)
  found
}

///|
fn refusal(mesh : Mesh, tolerance~ : Double = 0.05) -> String raise {
  try as_facets(mesh.points, mesh.triangles, tolerance) catch {
    Refused(why) => why
  } noraise {
    _ => fail("not refused")
  }
}

///|
/// A triangle turned to face away from a point.
fn outward(
  points : Array[Vec3],
  t : (Int32, Int32, Int32),
  inside : Vec3,
) -> (Int32, Int32, Int32) {
  let (a, b, c) = (points[t.0], points[t.1], points[t.2])
  let middle = (a + b + c).scale(1.0 / 3.0)
  if (b - a).cross(c - a).dot(middle - inside) < 0.0 {
    (t.0, t.2, t.1)
  } else {
    t
  }
}

///|
/// Flat faces, each with its own corners and fanned from the first.
fn polyhedron(faces : Array[Array[Vec3]], inside : Vec3) -> Mesh {
  let points = []
  let triangles = []
  for face in faces {
    let n = points.length()
    points.append(face)
    for i in 1..<(face.length() - 1) {
      triangles.push(outward(points, (n, n + i, n + i + 1), inside))
    }
  }
  { points, triangles, }
}

///|
fn octahedron(r : Double) -> Mesh {
  let round = [
    p3(r, 0.0, 0.0),
    p3(0.0, r, 0.0),
    p3(-r, 0.0, 0.0),
    p3(0.0, -r, 0.0),
  ]
  let faces = []
  for z in [-r, r] {
    for i in 0..<4 {
      faces.push([p3(0.0, 0.0, z), round[i], round[(i + 1) % 4]])
    }
  }
  polyhedron(faces, p3(0.0, 0.0, 0.0))
}

///|
fn block(at : Vec3, x : Double, y : Double, z : Double) -> Mesh {
  let c = (i : Int32) => {
    at +
    p3(
      if i % 2 == 1 {
        x
      } else {
        0.0
      },
      if i / 2 % 2 == 1 {
        y
      } else {
        0.0
      },
      if i / 4 == 1 {
        z
      } else {
        0.0
      },
    )
  }
  let faces = [
    [0, 1, 3, 2],
    [4, 5, 7, 6],
    [0, 1, 5, 4],
    [2, 3, 7, 6],
    [0, 2, 6, 4],
    [1, 3, 7, 5],
  ].map(f => f.map(c))
  polyhedron(faces, at + p3(x / 2.0, y / 2.0, z / 2.0))
}

///|
fn Mesh::plus(self : Mesh, other : Mesh, turned~ : Bool = false) -> Mesh {
  let n = self.points.length()
  {
    points: [..self.points, ..other.points],
    triangles: [
      ..self.triangles,
      ..other.triangles.map(t => {
        if turned {
          (t.0 + n, t.2 + n, t.1 + n)
        } else {
          (t.0 + n, t.1 + n, t.2 + n)
        }
      }),
    ],
  }
}

///|
test "each flat of a mesh is one face" {
  ignore(made(octahedron(10.0), 8, 4000.0 / 3.0))
  ignore(made(block(p3(0.0, 0.0, 0.0), 20.0, 10.0, 5.0), 6, 1000.0))
  // A block with a corner cut off three times over.
  let faces = [
    [(0, 0, 0), (20, 0, 0), (20, 10, 0), (10, 20, 0), (0, 20, 0)],
    [(0, 0, 0), (0, 0, 20), (0, 10, 20), (0, 20, 10), (0, 20, 0)],
    [(0, 0, 0), (20, 0, 0), (20, 0, 10), (10, 0, 20), (0, 0, 20)],
    [(20, 0, 0), (20, 10, 0), (20, 0, 10)],
    [(0, 20, 0), (10, 20, 0), (0, 20, 10)],
    [(0, 0, 20), (10, 0, 20), (0, 10, 20)],
    [
      (20, 10, 0),
      (10, 20, 0),
      (0, 20, 10),
      (0, 10, 20),
      (10, 0, 20),
      (20, 0, 10),
    ],
  ].map(f => f.map(p => p3(p.0.to_double(), p.1.to_double(), p.2.to_double())))
  ignore(made(polyhedron(faces, p3(5.0, 5.0, 5.0)), 7, 4000.0))
  // Inside out as a whole, it is turned.
  let turned = { points: [], triangles: [], }.plus(
    octahedron(10.0),
    turned=true,
  )
  ignore(made(turned, 8, 4000.0 / 3.0))
}

///|
test "edges keep the corners on them" {
  let mesh : Mesh = { points: [], triangles: [], }
  let o = p3(0.0, 0.0, 0.0)
  let (x, y, z) = (p3(20.0, 0.0, 0.0), p3(0.0, 10.0, 0.0), p3(0.0, 0.0, 4.0))
  for face in [(o, y, x), (z, x, y), (o, z, y), (x, y, z), (o, x, z), (y, z, x)] {
    let (o, u, v) = face
    let n = mesh.points.length()
    for
      at in [
        (0.0, 0.0),
        (0.5, 0.0),
        (1.0, 0.0),
        (1.0, 0.5),
        (1.0, 1.0),
        (0.5, 1.0),
        (0.0, 1.0),
        (0.0, 0.5),
        (0.5, 0.5),
      ] {
      mesh.points.push(o + u.scale(at.0) + v.scale(at.1))
    }
    for i in 0..<8 {
      mesh.triangles.push((n + 8, n + i, n + (i + 1) % 8))
    }
  }
  let found = made(mesh, 6, 800.0)
  assert_eq(found.body.edges.length(), 24)
  assert_eq(found.body.vertices.length(), 20)
}

///|
test "hollows and separate pieces" {
  let hollow = octahedron(10.0).plus(octahedron(2.0), turned=true)
  let mesh = hollow.plus({
    ..octahedron(3.0),
    points: octahedron(3.0).points.map(p => p + p3(30.0, 0.0, 0.0)),
  })
  let found = made(mesh, 24, 4.0 / 3.0 * (1000.0 - 8.0 + 27.0))
  assert_eq((found.pieces, found.hollows), (2, 1))
  inspect(
    found.said(),
    content="24 flat faces in 2 separate pieces and 1 hollow inside: the mesh's own facets, those in one plane joined. What was round stays in flat strips.",
  )
  assert_eq(found.body.regions.map(r => (r.shells.length(), r.void_)), [
    (2, false),
    (2, false),
    (1, true),
    (1, false),
  ])
  // A part that is inside out but in no other.
  let beside = octahedron(10.0).plus(
    {
      ..octahedron(3.0),
      points: octahedron(3.0).points.map(p => p + p3(30.0, 0.0, 0.0)),
    },
    turned=true,
  )
  assert_true(refusal(beside).contains("inside out"))
}

///|
let tetrahedron : Array[Vec3] = [
  p3(0.0, 0.0, 0.0),
  p3(10.0, 0.0, 0.0),
  p3(0.0, 10.0, 0.0),
  p3(0.0, 0.0, 10.0),
]

///|
test "slivers and fins go without opening the mesh" {
  // An edge that one face has whole and the other in two, with a sliver between.
  let points = [..tetrahedron, p3(5.0, 0.0, 0.0)]
  let triangles = [(0, 2, 1), (0, 3, 2), (1, 2, 3), (0, 4, 3), (4, 1, 3)]
  assert_true(refusal({ points, triangles, }).contains("isn't closed"))
  let whole : Mesh = { points, triangles: [..triangles, (0, 1, 4)], }
  let body = made(whole, 4, 1000.0 / 6.0).body
  assert_eq((body.edges.length(), body.vertices.length()), (7, 5))
  // The long side of one sliver is a short side of the other.
  let points = [
    ..tetrahedron.map(p => p.scale(0.4)),
    p3(1.0, 0.0, 0.0),
    p3(2.0, 0.0, 0.0),
  ]
  let triangles = [
    (0, 2, 1),
    (0, 3, 2),
    (1, 2, 3),
    (0, 4, 3),
    (4, 5, 3),
    (5, 1, 3),
  ]
  for slivers in [[(0, 1, 5), (0, 5, 4)], [(0, 5, 4), (0, 1, 5)]] {
    ignore(
      made({ points, triangles: [..triangles, ..slivers], }, 4, 64.0 / 6.0),
    )
  }
  // A fin goes; a triangle there twice is a fault.
  let points = [..tetrahedron, p3(5.0, 3.0, 3.0)]
  let triangles = [(0, 2, 1), (0, 1, 3), (0, 3, 2), (1, 2, 3)]
  ignore(
    made(
      { points, triangles: [..triangles, (0, 1, 4), (1, 0, 4)], },
      4,
      1000.0 / 6.0,
    ),
  )
  let twice : Mesh = { points, triangles: [..triangles, (0, 1, 4), (0, 1, 4)], }
  assert_true(refusal(twice).contains("isn't closed"))
}

///|
test "faces that fold back stay apart" {
  // The base is a triangle less a smaller one, given as both.
  let points = [
    p3(0.0, 0.0, 0.0),
    p3(5.0, 8.0, 0.0),
    p3(10.0, 0.0, 0.0),
    p3(5.0, 2.0, 0.0),
    p3(5.0, 4.0, 6.0),
  ]
  let triangles = [
    (0, 2, 3),
    (0, 1, 2),
    (1, 0, 4),
    (2, 1, 4),
    (3, 2, 4),
    (0, 3, 4),
  ]
  ignore(made({ points, triangles, }, 6, 60.0))
}

///|
/// A block with an edge cut off by `w`.
fn thin(w : Double) -> Mesh {
  let end = (x : Double) => {
    [
      p3(x, 0.0, 0.0),
      p3(x, 10.0, 0.0),
      p3(x, 10.0, 10.0 - w),
      p3(x, 10.0 - w, 10.0),
      p3(x, 0.0, 10.0),
    ]
  }
  let (a, b) = (end(0.0), end(10.0))
  let faces = [a, b]
  for i in 0..<5 {
    faces.push([a[i], b[i], b[(i + 1) % 5], a[(i + 1) % 5]])
  }
  polyhedron(faces, p3(5.0, 5.0, 5.0))
}

///|
test "a very narrow face is one, but not one as good as a line" {
  let w = 5.0e-6
  let found = made(thin(w), 7, 1000.0 - 5.0 * w * w)
  close(@tess.measure(found.body).volume, 1000.0, 1.0e-8)
  // No wider than the tolerance: said, not made.
  assert_true(
    refusal(thin(1.2e-6), tolerance=1.0e-6).contains("good as a line"),
  )
}

///|
/// The block of 10 on corners 0 to 7 with `more` corners, its top being `top`.
fn topped(more : Array[Vec3], top : Array[(Int32, Int32, Int32)]) -> Mesh {
  let ten = 10.0
  {
    points: [
      p3(0.0, 0.0, 0.0),
      p3(ten, 0.0, 0.0),
      p3(ten, ten, 0.0),
      p3(0.0, ten, 0.0),
      p3(0.0, 0.0, ten),
      p3(ten, 0.0, ten),
      p3(ten, ten, ten),
      p3(0.0, ten, ten),
      ..more,
    ],
    triangles: [
      (0, 2, 1),
      (0, 3, 2),
      (0, 1, 5),
      (0, 5, 4),
      (1, 2, 6),
      (1, 6, 5),
      (2, 3, 7),
      (2, 7, 6),
      (3, 0, 4),
      (3, 4, 7),
      ..top,
    ],
  }
}

///|
/// A top with a diamond of two needles that share their long side; two of its corners are `h` off
/// that side and `up` above and below the top.
fn diamond(h : Double, up~ : Double = 0.0) -> Mesh {
  topped(
    [
      p3(2.0, 5.0, 10.0),
      p3(4.0, 5.0 + h, 10.0 + up),
      p3(8.0, 5.0, 10.0),
      p3(6.0, 5.0 - h, 10.0 - up),
    ],
    [
      (4, 8, 7),
      (4, 5, 11),
      (4, 11, 8),
      (5, 6, 10),
      (5, 10, 11),
      (7, 8, 9),
      (7, 9, 6),
      (6, 9, 10),
      (8, 10, 9),
      (8, 11, 10),
    ],
  )
}

///|
test "needles stay only where they close the mesh" {
  for h in [1.0e-7, 1.0e-6, 1.0e-3] {
    let found = made(diamond(h), 6, 1000.0)
    // The solid can be worked on.
    let cutter = block(p3(3.0, 4.0, 9.0), 2.0, 2.0, 2.0)
    let cut = @boolean.boolean(
      found.body,
      as_facets(cutter.points, cutter.triangles, 0.05).body,
      Difference,
    )
    guard cut.body is Some(cut) else { fail("nothing left") }
    close(@tess.measure(cut).volume, 996.0, 1.0e-6)
  }
  // Lifted out of the top they are strips as good as lines, or, further, faces.
  ignore(refusal(diamond(0.0, up=5.0e-8)))
  ignore(refusal(diamond(0.0, up=1.0e-6)))
  ignore(
    as_facets(diamond(0.0, up=1.0e-3).points, diamond(0.0).triangles, 0.05),
  )
  // One on a side that is closed without it goes, also twice or with its fin.
  let on = p3(5.0, 5.0 + 1.0e-7, 10.0)
  let top = [(4, 5, 6), (4, 6, 7)]
  for extra in [[(4, 6, 8)], [(4, 6, 8), (6, 4, 8)]] {
    ignore(made(topped([on], [..top, ..extra]), 6, 1000.0))
  }
  let off = p3(5.0 - 5.0e-7, 5.0 + 5.0e-7, 10.0)
  ignore(
    made(
      topped([off], [(4, 5, 6), (4, 8, 7), (8, 6, 7), (4, 6, 8), (4, 6, 8)]),
      6,
      1000.0,
    ),
  )
}

///|
/// Walls between a lower and an upper outline, given by corners of both: from and to below, from
/// and to above.
fn sheared(
  top : Array[(Double, Double)],
  bottom : Array[(Double, Double)],
  top_triangles : Array[(Int32, Int32, Int32)],
  bottom_triangles : Array[(Int32, Int32, Int32)],
  walls : Array[(Int32, Int32, Int32, Int32)],
) -> Mesh {
  let n = bottom.length()
  let points = bottom.map(p => p3(p.0, p.1, 0.0))
  points.append(top.map(p => p3(p.0, p.1, 4.0)))
  let triangles = bottom_triangles.map(t => (t.0, t.2, t.1))
  for w in walls {
    triangles.push((w.0, w.1, n + w.3))
    triangles.push((w.0, n + w.3, n + w.2))
  }
  triangles.append(top_triangles.map(t => (n + t.0, n + t.1, n + t.2)))
  { points, triangles, }
}

///|
test "a face whose loops meet in a corner is split" {
  // A hole that touches the outline above.
  let one = sheared(
    [
      (0.0, 0.0),
      (10.0, 0.0),
      (2.0, 5.0),
      (10.0, 10.0),
      (0.0, 10.0),
      (7.0, 7.0),
      (5.0, 2.0),
    ],
    [
      (0.0, 0.0),
      (10.0, 0.0),
      (10.0, 10.0),
      (0.0, 10.0),
      (6.0, 3.0),
      (8.0, 8.0),
      (3.0, 6.0),
      (1.0, 1.0),
    ],
    [(0, 1, 6), (1, 3, 6), (3, 5, 6), (3, 4, 5), (4, 2, 5), (4, 0, 2)],
    [
      (0, 1, 7),
      (1, 4, 7),
      (1, 2, 4),
      (2, 5, 4),
      (2, 3, 5),
      (3, 6, 5),
      (3, 7, 6),
      (3, 0, 7),
    ],
    [
      (0, 1, 0, 1),
      (7, 6, 0, 2),
      (1, 2, 1, 3),
      (2, 3, 3, 4),
      (3, 0, 4, 0),
      (6, 5, 2, 5),
      (5, 4, 5, 6),
      (4, 7, 6, 0),
    ],
  )
  ignore(made(one, 11, 316.0))
  // Two holes that touch each other and the outline above.
  let two = sheared(
    [
      (0.0, 0.0),
      (12.0, 0.0),
      (12.0, 12.0),
      (0.0, 12.0),
      (8.0, 1.0),
      (6.0, 4.0),
      (4.0, 6.0),
      (1.0, 8.0),
    ],
    [
      (0.0, 0.0),
      (12.0, 0.0),
      (12.0, 12.0),
      (0.0, 12.0),
      (9.0, 2.0),
      (7.0, 5.0),
      (4.5, 7.5),
      (1.5, 9.5),
      (1.0, 1.0),
      (0.5, 1.5),
    ],
    [
      (0, 1, 4),
      (1, 2, 4),
      (2, 5, 4),
      (2, 6, 5),
      (0, 5, 6),
      (2, 3, 6),
      (3, 7, 6),
      (3, 0, 7),
    ],
    [
      (0, 1, 8),
      (1, 4, 8),
      (1, 2, 4),
      (2, 5, 4),
      (2, 6, 5),
      (8, 5, 6),
      (8, 6, 9),
      (0, 8, 9),
      (2, 3, 6),
      (3, 7, 6),
      (3, 9, 7),
      (3, 0, 9),
    ],
    [
      (0, 1, 0, 1),
      (8, 5, 0, 5),
      (9, 7, 0, 7),
      (1, 2, 1, 2),
      (2, 3, 2, 3),
      (3, 0, 3, 0),
      (5, 4, 5, 4),
      (4, 8, 4, 0),
      (7, 6, 7, 6),
      (6, 9, 6, 0),
    ],
  )
  let found = as_facets(two.points, two.triangles, 0.05)
  close(@tess.measure(found.body).volume, 472.0, 1.0e-6)
}

///|
test "far from the origin" {
  let far = block(p3(1.0e9, 0.0, 0.0), 10.0, 10.0, 10.0)
  let found = as_facets(far.points, far.triangles, 0.05)
  assert_eq((found.body.faces.length(), found.volume), (6, 1000.0))
}

///|
test "what isn't a closed mesh is refused with where" {
  let open : Mesh = {
    points: [p3(0.0, 0.0, 0.0), p3(1.0, 0.0, 0.0), p3(0.0, 1.0, 0.0)],
    triangles: [(0, 1, 2)],
  }
  inspect(
    refusal(open),
    content="the mesh isn't closed: 3 edges have a triangle on one side only, one of them at (0, 0, 0)",
  )
  let whole = block(p3(0.0, 0.0, 0.0), 10.0, 10.0, 10.0)
  let twice : Mesh = {
    ..whole,
    triangles: [..whole.triangles, whole.triangles[0]],
  }
  assert_true(refusal(twice).contains("3 edges have more than two triangles"))
  ignore(refusal({ ..open, triangles: [(0, 1, 7)], }))
  ignore(refusal({ ..open, triangles: [(0, 1, -1)], }))
  ignore(refusal({ points: [], triangles: [], }))
  for tolerance in [0.0 / 0.0, 1.0 / 0.0, -1.0, 0.0, 2.0] {
    try solid(whole.points, whole.triangles, tolerance) catch {
      Refused(_) => ()
    } noraise {
      _ => fail("not refused")
    }
  }
  for x in [0.0 / 0.0, 1.0 / 0.0, 1.0e300, 1.0e30] {
    ignore(refusal({ points: [p3(x, 0.0, 0.0)], triangles: [], }))
    ignore(refusal({ ..open, points: [p3(x, 0.0, 0.0), ..open.points], }))
  }
  let line : Mesh = {
    points: [p3(0.0, 0.0, 0.0), p3(1.0, 0.0, 0.0), p3(2.0, 0.0, 0.0)],
    triangles: [(0, 1, 2)],
  }
  assert_true(refusal(line).contains("no triangle of any area"))
}

///|
/// The points of a mesh joined at a corner of each, `by` further on.
fn beside(a : Mesh, b : Mesh, by : Vec3) -> Mesh {
  let n = a.points.length()
  {
    points: [..a.points, ..b.points.map(p => p + by)],
    triangles: [
      ..a.triangles,
      ..b.triangles.map(t => (t.0 + n, t.1 + n, t.2 + n)),
    ],
  }
}

///|
/// SolidCraft names the faces of a converted mesh by their numbers: checked there with sketches on
/// each of them.
test "the faces of one part are in the original's order" {
  let whole = block(p3(0.0, 0.0, 0.0), 10.0, 20.0, 30.0)
  let found = solid(whole.points, whole.triangles, 0.05)
  assert_true(found.parts && found.in_order)
  let middles = Array::makei(found.body.faces.length(), f => {
    let ends = []
    for e in found.body.edges {
      if e.uses.iter().any(u => u.face == f) {
        ends.push(found.body.vertices[e.vertices.0].point)
        ends.push(found.body.vertices[e.vertices.1].point)
      }
    }
    let at = ends
      .fold(init=p3(0.0, 0.0, 0.0), (a, b) => a + b)
      .scale(1.0 / ends.length().to_double())
    "\{at.x} \{at.y} \{at.z}"
  })
  inspect(
    middles.join("\n"),
    content=(
      #|0 10 15
      #|10 10 15
      #|5 10 0
      #|5 20 15
      #|5 10 30
      #|5 0 15
    ),
  )
  // Parts put together aren't.
  let two = beside(whole, whole, p3(40.0, 0.0, 0.0))
  assert_true(!solid(two.points, two.triangles, 0.05).in_order)
}
