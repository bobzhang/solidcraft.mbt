// Ported from the tests of `crates/feature-forms/src/lib.rs`, `primitives.rs` and
// `solidcore/crates/solidcore-forms/src/form_subdivision.rs`, `form_cage.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dist, dot, length}

///|
fn v(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
/// What refuses `f`, "" when nothing does.
fn why(f : () -> Unit raise @forms.FormError) -> String {
  try f() catch {
    @forms.FormError(w) => w
  } noraise {
    _ => ""
  }
}

///|
fn close(a : @values.Vec3, b : @values.Vec3, by : Double) -> Bool {
  a.dist(b) < by
}

///|
test "a cube's stencil, and its closed surface" {
  let c = @forms.primitive("box", 2, 1)
  assert_eq(
    (c.points.length(), c.faces.length(), c.edges().length()),
    (8, 6, 12),
  )
  let r = c.refined(1)
  r.validate()
  assert_eq((r.points.length(), r.faces.length()), (26, 24))
  for i in 0..<8 {
    assert_true(close(r.points[i], c.points[i].scale(5.0 / 9.0), 1.0e-12))
  }
  let mesh = c.surface(3).mesh
  for t in mesh.triangles {
    let at = (i : UInt32) => mesh.positions[i.reinterpret_as_int()]
    let (a, b, d) = (at(t.0), at(t.1), at(t.2))
    assert_true((b - a).cross(d - a).dot(a + b + d) > 0.0)
  }
}

///|
test "the boundary stays a curve of its own, and moving a cage moves its surface" {
  let c = @forms.primitive("plane", 2, 1)
  assert_true(close(c.refined(1).points[0], v(-0.75, -0.75, 0), 1.0e-12))
  let moved = (p : @values.Vec3) => p.scale(2) + v(3, 4, 5)
  for kind in ["box", "sphere", "plane"] {
    for spans in 1..<=4 {
      let c = @forms.primitive(kind, 30, spans)
      let a = c.refined(2).points
      let b = @forms.Cage::new(c.points.map(moved), c.faces).refined(2).points
      for i, p in a {
        assert_true(close(moved(p), b[i], 1.0e-10))
      }
    }
  }
}

///|
test "creases soften, and those for good stay" {
  let c = @forms.primitive("box", 2, 1)
  let edges = c.edges()
  let finite = c.with_creases([edges[0]], [], 1.5)
  let once = finite.refined(1)
  assert_eq(once.edge_creases.map(e => e.sharpness), [0.5, 0.5])
  assert_true(finite.refined(2).edge_creases.is_empty())
  assert_true(finite.limit_vertices().all(p => p.is_finite()))
  let sharp = c.with_creases(edges, [], 10)
  let thrice = sharp.refined(3).points
  assert_true(Array::makei(8, i => thrice[i]) == c.points)
  assert_true(sharp.limit_vertices() == c.points)
  assert_eq(
    why(() => c.with_creases([(0, 2147483647)], [], 2) |> ignore),
    "subdivision: invalid or duplicate edge crease",
  )
  let incident = edges.filter(e => e.0 == 0 || e.1 == 0)
  let half = c.with_creases(incident, [], 0.5).refined(1)
  let smooth = c.refined(1)
  assert_true(
    close(half.points[0], (smooth.points[0] + c.points[0]).scale(0.5), 1.0e-12),
  )
  // One sharp edge that ends in a smooth point.
  let dart = c.with_creases([incident[0]], [], 10)
  let a = dart.limit_vertices()
  let b = dart.refined(1).limit_vertices()
  for i, p in a {
    assert_true(close(p, b[i], 1.0e-10))
  }
}

///|
test "a quad's step, with corners half sharp" {
  let c = @forms.Cage::new([v(0, 0, 0), v(2, 0, 0), v(2, 2, 0), v(0, 2, 0)], [
    [0, 1, 2, 3],
  ])
  assert_true(
    c.refined(1).points ==
    [
      v(0.25, 0.25, 0),
      v(1.75, 0.25, 0),
      v(1.75, 1.75, 0),
      v(0.25, 1.75, 0),
      v(1, 0, 0),
      v(2, 1, 0),
      v(1, 2, 0),
      v(0, 1, 0),
      v(1, 1, 0),
    ],
  )
  let corner = (s : Double) => c.with_creases([], [0], s).refined(1).points[0]
  assert_true(corner(0.5) == v(0.125, 0.125, 0))
  assert_true(corner(10) == v(0, 0, 0))
  assert_eq([0.5, 1.5, 10.0].map(@forms.decay_sharpness), [0, 0.5, 10])
}

///|
test "two creases of different sharpness at a point" {
  let c = @forms.primitive("box", 2, 1)
  let at = c.edges().filter(e => e.0 == 0 || e.1 == 0)
  let c = c.with_creases([at[0]], [], 0.25).with_creases([at[1]], [], 0.75)
  assert_true(
    close(
      c.refined(1).points[0],
      v(-47.0 / 72.0, -47.0 / 72.0, 7.0 / 9.0),
      1.0e-14,
    ),
  )
}

///|
test "a step's faces" {
  let c = @forms.Cage::new([v(0, 0, 0), v(1, 0, 0), v(0, 1, 0)], [[0, 1, 2]])
  assert_eq(c.refined(1).faces, [[0, 3, 6, 5], [1, 4, 6, 3], [2, 5, 6, 4]])
  assert_eq(c.limit_vertices().length(), 3)
}

///|
test "cages that are no surface, and those too large, are refused" {
  let c = @forms.primitive("box", 40, 2)
  let broken = (f : (@forms.Cage) -> Unit) => {
    let c = c.copy()
    f(c)
    why(() => c.validate())
  }
  assert_eq(
    broken(c => c.faces[0][0] = 2147483647),
    "subdivision: invalid vertex",
  )
  assert_eq(broken(c => c.faces[0][0] = -1), "subdivision: invalid vertex")
  assert_eq(
    broken(c => c.faces.push(c.faces[0].copy())),
    "subdivision: repeated vertex or duplicate face",
  )
  assert_eq(
    broken(c => c.faces[0].rev_in_place()),
    "subdivision: nonmanifold edge or inconsistent winding",
  )
  assert_eq(
    broken(c => c.points[0] = v(@double.not_a_number, 0, 0)),
    "subdivision: coordinates must be finite and within 100000 mm",
  )
  assert_eq(
    broken(c => c.points.push(v(0, 0, 0))),
    "subdivision: unused or nonmanifold vertex",
  )
  assert_eq(
    why(() => c.refined(5) |> ignore),
    "subdivision: subdivision level budget exceeded",
  )
  assert_eq(why(() => c.refined(-1) |> ignore) == "", false)
  assert_true(c == @forms.primitive("box", 40, 2))
  // Two faces that meet in a point only.
  let bow = @forms.primitive("plane", 2, 1)
  bow.points.append([v(2, 0, 0), v(2, 2, 0), v(0, 2, 0)])
  bow.faces.push([0, 4, 5, 6])
  assert_eq(
    why(() => bow.validate()),
    "subdivision: unused or nonmanifold vertex",
  )
}

///|
test "every primitive is a surface with its outside out" {
  for
    kind in [
      "box", "plane", "face", "quadball", "sphere", "cylinder", "torus", "tube",
      "pipe",
    ] {
    let c = @forms.Parameters::new(kind, segments=(1, 1, 1)).build()
    let m = c.surface(2).mesh
    assert_true(m.positions.all(p => p.is_finite()))
    if kind is ("plane" | "face" | "pipe") {
      continue
    }
    let volume = m.triangles.fold(init=0.0, (sum, t) => {
      let at = (i : UInt32) => m.positions[i.reinterpret_as_int()]
      sum + at(t.0).dot(at(t.1).cross(at(t.2))) / 6.0
    })
    assert_true(volume > 0.0, msg=kind)
  }
}

///|
test "a box's sizes are its own, and radii that can't be are refused" {
  let c = @forms.Parameters::new(
    "box",
    dimensions=(10, 20, 30),
    segments=(2, 3, 4),
  ).build()
  assert_eq(c.faces.length(), 2 * (2 * 3 + 3 * 4 + 4 * 2))
  for p in c.points {
    assert_true(p.x.abs() <= 5.0 && p.y.abs() <= 10.0 && p.z.abs() <= 15.0)
  }
  let said = (p : @forms.Parameters) => why(() => p.build() |> ignore)
  assert_eq(
    said(@forms.Parameters::new("tube", radii=(5, 8))),
    "subdivision: form cage: invalid input: tube requires 0 < inner radius < outer radius",
  )
  assert_true(
    said(@forms.Parameters::new("box", radii=(@double.not_a_number, 1))) != "",
  )
  assert_true(
    said(@forms.Parameters::new("box", path=[v(@double.infinity, 0, 0)])) != "",
  )
  assert_eq(
    said(@forms.Parameters::new("cone")),
    "subdivision: unknown Forms primitive",
  )
  assert_true(
    said(@forms.Parameters::new("pipe", path=[v(0, 0, 0), v(0, 0, 0)])) != "",
  )
  assert_eq(
    said(
      @forms.Parameters::new("pipe", path=[v(0, 0, 0), v(0, 0, 9), v(0, 0, 0)]),
    ),
    "subdivision: form cage: invalid input: pipe path reverses direction",
  )
}

///|
test "the caps of a cylinder stay inside it and its rim is even" {
  for sides in [1, 2, 4, 8] {
    let c = @forms.Parameters::new(
      "cylinder",
      dimensions=(6, 6, 5),
      segments=(sides, 3, 1),
    ).build()
    let angles = []
    for p in c.points {
      let r = (p.x * p.x + p.y * p.y).sqrt()
      assert_true(r <= 3.0 + 1.0e-10)
      if (p.z - 2.5).abs() < 1.0e-10 && (r - 3.0).abs() < 1.0e-10 {
        let a = @det.atan2(p.y, p.x)
        angles.push(if a < -1.0e-12 { a + 6.283185307179586 } else { a })
      }
    }
    angles.sort()
    assert_eq(angles.length(), 8 * sides)
    let even = 6.283185307179586 / angles.length().to_double()
    for i in 1..<angles.length() {
      assert_true((angles[i] - angles[i - 1] - even).abs() < 1.0e-10)
    }
  }
}

///|
test "a ball from a cube has the cube's faces" {
  for spans in 1..<=4 {
    let ball = @forms.radial_box(2, spans)
    let cube = @forms.primitive("box", 2, spans)
    assert_eq(ball.faces, cube.faces)
    for i, p in ball.points {
      assert_true((p.length() - 1.0).abs() < 1.0e-14)
      assert_true(p.cross(cube.points[i]).length() < 1.0e-14)
      assert_true(p.dot(cube.points[i]) > 0.0)
    }
  }
}
