// Sections of meshes without shading. Ported from `crates/engine/src/cmd/sketch_project_tests.rs`.

///|
/// A prism of this outline, 30 tall, with a fan about `middle` at each end.
fn prism(
  outline : Array[(Double, Double)],
  middle : (Double, Double),
) -> @meshcut.Cutter raise {
  let n = outline.length()
  let points = []
  for z in [0.0, 30.0] {
    for p in outline {
      points.push(@values.vec3(p.0, p.1, z))
    }
  }
  points.push(@values.vec3(middle.0, middle.1, 0))
  points.push(@values.vec3(middle.0, middle.1, 30))
  let triangles = []
  for k in 0..<n {
    let j = (k + 1) % n
    triangles.push((k, j, n + j))
    triangles.push((k, n + j, n + k))
    triangles.push((2 * n, j, k))
    triangles.push((2 * n + 1, n + k, n + j))
  }
  @meshcut.Cutter::new(@trimesh.Source::new("Mesh", points, triangles).body())
}

///|
fn at_height(z : Double) -> @values.Plane {
  {
    origin: @values.vec3(0, 0, z),
    x: @values.vec3(1, 0, 0),
    y: @values.vec3(0, 1, 0),
  }
}

///|
fn polygon(n : Int32) -> Array[(Double, Double)] {
  Array::makei(n, k => {
    let a = k.to_double() * 6.283185307179586 / n.to_double()
    (7 * @det.cos(a), 7 * @det.sin(a))
  })
}

///|
fn apart(p : @values.Vec2, q : @values.Vec2) -> Double {
  @det.hypot(p.x - q.x, p.y - q.y)
}

///|
/// Whether every line and arc ends where another curve does.
fn ends_meet(curves : Array[@meshcut.Curve]) -> Bool {
  let ends = []
  for i, c in curves {
    match c {
      Line(a, b) | Arc(_, a, b) => {
        ends.push((i, a))
        ends.push((i, b))
      }
      Circle(_, _) => ()
    }
  }
  ends.all(e => ends.any(f => e.0 != f.0 && apart(e.1, f.1) < 1.0e-9))
}

///|
test "a mesh without shading is round only where its facets follow a round closely" {
  guard! prism(polygon(48), (0, 0)).section(at_height(10)) is [Circle(c, r)]
  assert_true((r - 7).abs() < 1.0e-6)
  assert_true(c.x.abs() < 1.0e-6 && c.y.abs() < 1.0e-6)
  for n in [12, 8] {
    let curves = prism(polygon(n), (0, 0)).section(at_height(10))
    assert_eq(curves.length(), n)
    let corners = polygon(n)
    for c in curves {
      guard! c is Line(a, b)
      for end in [a, b] {
        assert_true(corners.any(p => apart(end, { x: p.0, y: p.1, }) < 1.0e-9))
      }
    }
    assert_true(ends_meet(curves))
  }
}

///|
test "a section closes where two rounds meet" {
  let outline = [(0.0, 0.0)]
  let arc = (x : Double, y : Double, r : Double, from : Double) => {
    for k in 0..<20 {
      let a = (from + 4.5 * k.to_double()) * (3.141592653589793 / 180)
      outline.push((x + r * @det.cos(a), y + r * @det.sin(a)))
    }
  }
  arc(30, 3, 3, -90)
  arc(27, 3, 6, 0)
  outline.push((27, 9))
  outline.push((0, 9))
  let curves = prism(outline, (15, 4.5)).section(at_height(10))
  assert_true(ends_meet(curves))
  for want in [3.0, 6.0] {
    assert_true(
      curves.any(c => c is Arc(c, a, _) && (apart(c, a) - want).abs() < 0.01),
    )
  }
}

///|
test "a plane beside the mesh cuts nothing, and one on its end or a side its outline" {
  let block = prism([(0, 0), (10, 0), (10, 20), (0, 20)], (5, 10))
  assert_eq(block.section(at_height(-1)).length(), 0)
  assert_eq(block.section(at_height(31)).length(), 0)
  assert_eq(block.section(at_height(15)).length(), 4)
  for z in [0.0, 30.0] {
    let curves = block.section(at_height(z))
    assert_eq(curves.length(), 4)
    assert_true(ends_meet(curves))
  }
}
