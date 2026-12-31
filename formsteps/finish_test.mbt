// Ported from the tests of `crates/doc/src/forms.rs`.

///|
fn parameters(
  kind : String,
  size : Double,
  segments : (Int32, Int32, Int32),
) -> @forms.Parameters {
  @forms.Parameters::new(kind, dimensions=(size, size, size), segments~)
}

///|
fn form(
  parameters : @forms.Parameters,
  cage? : @forms.Cage,
) -> @forms.Definition raise {
  let definition = @forms.Definition::of(parameters)
  match cage {
    Some(cage) => { ..definition, cage, }
    None => definition
  }
}

///|
fn sorted(roots : Array[Int32]) -> Array[Int32] {
  let out = roots.copy()
  out.sort()
  out.dedup()
  out
}

///|
test "a basic extruded face finishes as a solid" {
  let base = @forms.Parameters::new("box")
  let cage = base.build().extrude_faces([0], @values.vec3(8, 0, 0)).cage
  let made = @formsteps.convert(form(base, cage~), 0.01)
  assert_true(made.solid && made.sampled_deviation <= 0.01)
  assert_eq(made.roots.length(), made.body.faces.length())
  assert_eq(sorted(made.roots), Array::makei(28, i => i))
  assert_true(@tess.measure(made.body).volume > 0)
}

///|
test "a sphere within a tight tolerance keeps a face for each of the cage" {
  let definition = form(parameters("sphere", 10, (4, 4, 2)))
  let made = @formsteps.convert(definition, 0.01)
  assert_true(made.solid)
  assert_eq(made.body.shells.length(), 1)
  let n = definition.cage.faces.length()
  assert_eq(made.body.faces.length(), n)
  assert_eq(sorted(made.roots), Array::makei(n, i => i))
  assert_true(made.sampled_deviation <= 0.01)
}

///|
test "a box of the cage is a solid and a plane stays open" {
  for kind in ["box", "plane"] {
    let made = @formsteps.convert(form(parameters(kind, 10, (1, 1, 1))), 0.05)
    assert_eq(made.solid, kind == "box")
    let size = @tess.measure(made.body)
    if made.solid {
      assert_true(size.volume > 0)
      assert_eq(made.body.faces.length(), 6)
    } else {
      assert_true(size.area > 0)
    }
  }
}

///|
test "a thickened sheet with sharp edges is a solid of that height" {
  let base = parameters("face", 10, (2, 2, 2))
  let cage = base.build().thicken(2, true).cage
  let made = @formsteps.convert(form(base, cage~), 0.02)
  assert_true(made.solid)
  let volume = @tess.measure(made.body).volume
  inspect(volume > 100 && volume < 201, content="true")
}

///|
test "the box of a Form is that of its surface" {
  // The surface of a cube's cage reaches half as far as the cage.
  let (low, high) = @formsteps.bounds(
    form(parameters("box", 40, (1, 1, 1))),
    0.01,
  )
  let cube = form(parameters("box", 40, (1, 1, 1)))
  let mut most = 0.0
  for patch in cube.cage.fit_patches(0.01).patches {
    for i in 0..<=200 {
      for j in 0..<=200 {
        let p = patch.eval(i.to_double() / 200, j.to_double() / 200)
        for x in [p.x, p.y, p.z] {
          most = @cmp.maximum(most, x)
        }
      }
    }
  }
  for x in [-low.x, -low.y, -low.z, high.x, high.y, high.z] {
    assert_true((x - most).abs() < 1.0e-6)
  }
}

///|
fn lowest(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @values.vec3(
    @cmp.minimum(a.x, b.x),
    @cmp.minimum(a.y, b.y),
    @cmp.minimum(a.z, b.z),
  )
}

///|
fn highest(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  lowest(a.scale(-1), b.scale(-1)).scale(-1)
}

///|
/// The largest of its coordinates.
fn size(v : @values.Vec3) -> Double {
  @cmp.maximum(v.x.abs(), @cmp.maximum(v.y.abs(), v.z.abs()))
}

///|
test "a placed Form lies where it was put" {
  let base = parameters("face", 10, (1, 1, 1))
  let cage = base.build().with_creases([], [0, 1, 2, 3], 10)
  let placed = {
    ..form(base, cage~),
    placement: {
      origin: @values.vec3(30, 40, 50),
      axes: (
        @values.vec3(1, 0, 0),
        @values.vec3(0, 0, 1),
        @values.vec3(0, -1, 0),
      ),
    },
  }
  let made = @formsteps.convert(placed, 0.01)
  assert_true(!made.solid && made.body.regions.length() == 1)
  let mesh = @tess.tessellate(made.body, Display(Fine))
  let mut low = mesh.positions[0]
  let mut high = low
  for p in mesh.positions {
    low = lowest(low, p)
    high = highest(high, p)
  }
  let middle = (low + high).scale(0.5) - @values.vec3(30, 40, 50)
  assert_true(size(middle) < 1.0e-9)
  assert_true(size(high - low - @values.vec3(10, 0, 10)) < 1.0e-8)
  assert_true(mesh.normals.iter().all(n => n.y < -1 + 1.0e-9))
}

///|
test "a face with more corners after a dissolved edge keeps its number" {
  let base = @forms.Parameters::new("box", dimensions=(10, 10, 10))
  let cage = base.build()
  let used = v => cage.faces.iter().filter(f => f.contains(v)).count()
  guard cage.edges().iter().find_first(e => used(e.0) == 4 && used(e.1) == 4)
    is Some((a, b)) else {
    fail("no such edge")
  }
  let cage = cage.dissolve_edge(a, b).cage
  assert_eq(cage.faces.length(), 23)
  let made = @formsteps.convert(form(base, cage~), 0.05)
  assert_true(made.solid)
  assert_eq(made.roots.length(), made.body.faces.length())
  assert_eq(sorted(made.roots), Array::makei(23, i => i))
  assert_true(made.roots.iter().filter(r => r == 22).count() > 1)
}

///|
test "a sculpted open Form keeps its faces' numbers and its tolerance" {
  for picked in [2, 4] {
    let base = parameters("face", 10, (2, 2, 2))
    let cage = base.build()
    let points = cage.points.copy()
    points[picked] = { ..points[picked], z: 2, }
    let cage = { ..cage, points, }
    let made = @formsteps.convert(form(base, cage~), 0.05)
    assert_eq(made.sampled_deviation, cage.fit_patches(0.05).sampled_deviation)
    assert_true(made.sampled_deviation <= 0.05 && !made.solid)
    assert_eq(made.body.faces.length(), 20)
    assert_eq(made.roots.length(), 20)
    assert_eq(sorted(made.roots), [0, 1, 2, 3])
    let mesh = @tess.tessellate(made.body, Display(Fine))
    assert_true(mesh.positions.iter().any(p => p.z > 0.1))
  }
}

///|
test "a sphere of more than a thousand patches is one solid" {
  let made = @formsteps.convert(form(parameters("sphere", 40, (6, 6, 1))), 0.05)
  assert_eq(made.roots.length(), 1104)
  assert_true(made.solid && made.sampled_deviation <= 0.05)
  assert_eq(made.body.shells.length(), 1)
  let pi = 3.141592653589793
  let ball = 4.0 / 3.0 * pi * 8000.0
  let band = 4.0 * pi * 20.05 * 20.05 * 0.05
  let volume = @tess.measure(made.body).volume
  assert_true((volume - ball).abs() <= 2.0 * band)
}

///|
test "parts whose rims run together close, though they share no corner" {
  let base = parameters("box", 10, (1, 1, 1))
  let cage = base.build().unweld([0]).cage
  let made = @formsteps.convert(form(base, cage~), 0.05)
  assert_true(!made.solid)
  assert_eq(made.body.faces.length(), 6)
  assert_eq(made.body.edges.length(), 12)
  assert_eq(made.body.regions.length(), 2)
  assert_eq(sorted(made.roots), Array::makei(6, i => i))
}

///|
test "a Form turned inside out at one end is refused" {
  let base = parameters("box", 10, (1, 1, 1))
  let cage = base.build()
  let points = cage.points.map(p => {
    if p.z > 0 {
      @values.vec3(-0.6 * p.x, p.y, p.z)
    } else {
      p
    }
  })
  let why = try
    @formsteps.convert(form(base, cage={ ..cage, points, }), 0.05)
  catch {
    @forms.FormError(why) => why
    _ => "another error"
  } noraise {
    _ => ""
  }
  inspect(
    why,
    content="Forms CAD solid failed validation: much of it is turned inside out, where it crosses itself",
  )
}
