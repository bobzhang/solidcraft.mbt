// Ported from the tests of refined Forms in `crates/engine/src/cmd/forms_prototype.rs` and
// `crates/doc/src/forms.rs`.

///|
fn refined(
  parameters : @forms.Parameters,
  hierarchy : @forms.Hierarchy,
) -> @forms.Definition raise {
  {
    ..form(parameters),
    cage: hierarchy.evaluate(),
    hierarchy: Some(hierarchy),
  }
}

///|
test "a box that is refined in a corner is a solid with a face for each it shows" {
  let base = parameters("box", 10, (2, 2, 1))
  let h = @forms.Hierarchy::new(base.build()).subdivide([0], (2, 2))
  let plain = @formsteps.convert(form(base), 0.05)
  let made = @formsteps.convert(refined(base, h), 0.05)
  assert_true(made.solid && made.trimmed_roots)
  // Beside the four parts the neighbours stay whole.
  let faces = base.build().faces.length()
  assert_eq(made.body.faces.length(), faces + 3)
  assert_eq(sorted(made.roots), Array::makei(faces + 3, i => i + 1))
  assert_eq(made.root_surfaces, faces)
  let (a, b) = (@tess.measure(plain.body), @tess.measure(made.body))
  assert_true((a.volume - b.volume).abs() < 0.1)
}

///|
test "logical regions run along the leaves, with a corner where a neighbour has one" {
  let base = parameters("face", 10, (2, 1, 1)).build()
  let h = @forms.Hierarchy::new(base).subdivide([0], (2, 2))
  let regions = h.cad_regions()
  assert_eq(regions.map(r => r.root), [1, 0, 0, 0, 0])
  assert_eq(regions.map(r => r.owner), [1, 2, 3, 4, 5])
  assert_eq(regions.map(r => r.wires.length()), [1, 1, 1, 1, 1])
  // The whole face has a fifth corner in the middle of the side that the parts touch.
  assert_eq(regions.map(r => r.wires[0].length()), [5, 4, 4, 4, 4])
  // Three of the parts as one: an L.
  let faces = h.logical(h.evaluate()).faces
  let between = (a : Int32, b : Int32) => {
    let shared = faces[a].filter(v => faces[b].contains(v))
    @cmp.minmax(shared[0], shared[1])
  }
  let l = h.dissolve_edges([between(2, 3), between(2, 4)])
  let regions = l.cad_regions()
  assert_eq(regions.map(r => r.owner), [1, 2, 5])
  assert_eq(regions[1].wires[0].length(), 8)
}

///|
test "a pulled point of a refined sheet lies on its patches" {
  let base = parameters("face", 20, (3, 3, 1))
  let h = @forms.Hierarchy::new(base.build()).subdivide([4], (2, 2))
  let cage = h.evaluate()
  let middle = {
    let mut at = -1
    for c in h.controls {
      if c.1 == 1 &&
        cage.points[c.0] is { x, y, .. } &&
        x.abs() + y.abs() < 1.0e-9 {
        at = c.0
      }
    }
    at
  }
  let open = @forms.Form::new(refined(base, h))
  let p = open.points()[middle]
  open.set_points([middle], [@values.vec3(p.x, p.y, p.z + 3)])
  let made = @formsteps.convert(open.definition(), 0.01)
  assert_true(!made.solid && made.trimmed_roots)
  assert_eq(sorted(made.roots), [0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12])
  assert_true(made.sampled_deviation <= 0.01)
  let plain = @formsteps.convert(form(base), 0.01)
  assert_true(
    @tess.measure(made.body).area > @tess.measure(plain.body).area + 0.1,
  )
}

///|
test "a crease on a refined level is an edge between its two faces" {
  let base = @forms.Parameters::new(
    "face",
    dimensions=(20, 20, 1),
    segments=(1, 1, 1),
  )
  let h = @forms.Hierarchy::new(base.build()).subdivide([0], (2, 1))
  let flat = h.evaluate()
  let roof = {
    ..flat,
    points: flat.points.map(p => @values.vec3(p.x, p.y, 8.0 - 0.8 * p.x.abs())),
  }
  let h = h.with_evaluator(roof)
  let seam = h.surface(h.evaluate(), 2).0.boundaries
    .iter()
    .find_first(b => b.1.all(p => p.x.abs() < 1.0e-12))
    .unwrap().0
  let form = @forms.Form::new(refined(base, h))
  form.use_tool(Crease(10), { vertices: [], edges: [seam], faces: [], })
  let edited = form.definition()
  let why = try edited.hierarchy.unwrap().fit_root_patches(0.01) catch {
    @forms.FormError(why) => why
  } noraise {
    _ => ""
  }
  assert_true(why.contains("local sharpness"))
  let made = @formsteps.convert(edited, 0.01)
  assert_true(!made.solid && !made.trimmed_roots)
  assert_eq(sorted(made.roots), [1, 2])
  let mut ridges = 0
  for e in made.body.edges {
    guard e.uses is [a, b] && made.roots[a.face] != made.roots[b.face] else {
      continue
    }
    ridges += 1
    guard e.curve is Spline(points~, ..) else { fail("a ridge with weights") }
    for p in points {
      assert_true(p.x.abs() < 1.0e-7 && (p.z - 8).abs() < 1.0e-7)
    }
  }
  assert_true(ridges > 0)
}
