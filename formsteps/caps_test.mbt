// Ported from the tests of new faces over openings in `crates/doc/src/forms.rs`.

///|
/// The Form with the opening at an edge closed by a new face, whose number is returned.
fn capped(
  form : @forms.Definition,
  edge : (Int32, Int32),
) -> (@forms.Definition, Int32) raise {
  guard! form.hierarchy is Some(h)
  let next = h.reserve_quad_cap([edge], [])
  let caps = next.validated_quad_caps()
  ({ ..form, hierarchy: Some(next), }, caps[caps.length() - 1].0.face)
}

///|
fn with_hierarchy(
  form : @forms.Definition,
  h : @forms.Hierarchy,
) -> @forms.Definition raise {
  { ..form, cage: h.evaluate(), hierarchy: Some(h), }
}

///|
fn owned(made : @formsteps.Conversion, face : Int32) -> Int32 {
  made.roots.iter().filter(r => r == face).count()
}

///|
/// The refusal's words, or none.
fn refusal(run : () -> Unit raise) -> String {
  try run() catch {
    @forms.FormError(why) => why
    _ => "?"
  } noraise {
    _ => ""
  }
}

///|
/// A sheet of 8 x 8 faces with some deleted, of which one side each is returned.
fn sheet_with_holes(
  holes : Array[Int32],
) -> (@forms.Definition, Array[(Int32, Int32)]) raise {
  let base = @forms.Parameters::new(
    "face",
    dimensions=(64, 64, 1),
    segments=(8, 8, 1),
  )
  let h = @forms.Hierarchy::new(base.build()).subdivide([0], (2, 2))
  let faces = h.logical(h.evaluate()).faces
  let edges = holes.map(f => (faces[f][0], faces[f][1]))
  (refined(base, h.delete_faces(holes)), edges)
}

///|
test "a new face is sewn into a refined sheet and leaves what was deleted" {
  let base = @forms.Parameters::new(
    "face",
    dimensions=(8, 8, 1),
    segments=(4, 4, 1),
  )
  let first = @forms.Hierarchy::new(base.build())
  let h = first.subdivide([0], (2, 2))
  let faces = h.logical(h.evaluate()).faces
  let children = faces[first.leaves.length():].to_owned()
  let middle = children[0]
    .iter()
    .find_first(v => children.iter().all(f => f.contains(v)))
    .unwrap()
  let h = h.add_deltas([middle], [@values.vec3(0, 0, 0.01)])
  let ring = faces[10]
  let open = {
    ..refined(base, h.delete_faces([10])),
    placement: {
      ..@forms.Definition::of(base).placement,
      origin: @values.vec3(2, -3, 4),
    },
  }
  let before = @formsteps.convert(open, 0.05)
  let (form, face) = capped(open, (ring[1], ring[2]))
  let made = @formsteps.convert(form, 0.05)
  assert_true(!made.solid && made.trimmed_roots)
  assert_eq(owned(made, face), 1)
  assert_eq(owned(made, 10), 0)
  assert_eq(sorted(made.roots), sorted([..before.roots, face]))
  assert_eq(made.root_surfaces, before.root_surfaces + 1)
  made.body.validate()
  // The opening was the only hole: only the four sides of the sheet are free.
  let free = (b : @brep.Brep) => {
    b.edges.iter().filter(e => e.uses.length() == 1).count()
  }
  assert_eq(free(before.body), free(made.body) + 4)
  assert_true(
    (@tess.measure(made.body).area - @tess.measure(before.body).area - 4.0).abs() <
    0.5,
  )
}

///|
test "a new face over an opening with round corners out of a plane" {
  let base = @forms.Parameters::new(
    "face",
    dimensions=(64, 64, 1),
    segments=(8, 8, 1),
  )
  let cage = base.build()
  let ring = cage.faces[18]
  let edge = (ring[0], ring[1])
  let h = @forms.Hierarchy::new(cage.delete_faces([18]).cage).subdivide(
    [0],
    (2, 2),
  )
  let (sides, _) = h.quad_cap_rim([edge], [])
  let h = h.add_deltas([sides[0].edge.0], [@values.vec3(0, 0, 0.05)])
  let (form, face) = capped(refined(base, h), edge)
  let made = @formsteps.convert(form, 0.05)
  assert_true(owned(made, face) > 1)
  made.body.validate()
  // A second one, whose removal leaves the first.
  let faces = h.logical(h.evaluate()).faces
  let next = (faces[44][0], faces[44][1])
  guard! form.hierarchy is Some(h)
  let (both, second) = capped(
    { ..form, hierarchy: Some(h.delete_faces([44])), },
    next,
  )
  let made = @formsteps.convert(both, 0.05)
  assert_true(owned(made, face) > 1)
  assert_eq(owned(made, second), 1)
}

///|
test "two new faces, and either goes on its own" {
  let (open, edges) = sheet_with_holes([18, 45])
  let (one, first) = capped(open, edges[0])
  let (both, second) = capped(one, edges[1])
  let made = @formsteps.convert(both, 0.05)
  assert_eq((owned(made, first), owned(made, second)), (1, 1))
  assert_eq((owned(made, 18), owned(made, 45)), (0, 0))
  guard! both.hierarchy is Some(h)
  for pair in [(first, second), (second, first)] {
    let made = @formsteps.convert(
      { ..both, hierarchy: Some(h.delete_faces([pair.0])), },
      0.05,
    )
    assert_eq((owned(made, pair.0), owned(made, pair.1)), (0, 1))
  }
}

///|
test "two new faces close a box, and it opens again without either" {
  let base = parameters("box", 20, (1, 1, 1))
  let cage = base.build()
  let far = cage.faces
    .search_by(f => f.iter().all(v => !cage.faces[0].contains(v)))
    .unwrap()
  let edges = [0, far].map(f => (cage.faces[f][0], cage.faces[f][1]))
  let h = @forms.Hierarchy::new(cage).delete_faces([0, far])
  let (one, first) = capped(refined(base, h), edges[0])
  assert_true(!@formsteps.convert(one, 0.05).solid)
  let (both, second) = capped(one, edges[1])
  let made = @formsteps.convert(both, 0.05)
  assert_true(made.solid)
  assert_eq(made.roots.length(), 6)
  assert_eq((owned(made, first), owned(made, second)), (1, 1))
  assert_true(@tess.measure(made.body).volume > 1000.0)
  guard! both.hierarchy is Some(h)
  let made = @formsteps.convert(
    { ..both, hierarchy: Some(h.delete_faces([first])), },
    0.05,
  )
  assert_true(!made.solid)
}

///|
test "erase and fill puts a new face in the place of fine ones" {
  let base = @forms.Parameters::new(
    "face",
    dimensions=(8, 8, 1),
    segments=(4, 4, 1),
  )
  let h = @forms.Hierarchy::new(base.build()).subdivide([10], (4, 4))
  let selected = []
  for i, leaf in h.leaves {
    if leaf.active && leaf.root == 10 {
      selected.push(i)
    }
  }
  let middle = h.leaf_corners()[selected[5]][2]
  let h = h.add_deltas([middle], [@values.vec3(0, 0, 0.25)])
  let before = refined(base, h)
  let old = @tess.measure(@formsteps.convert(before, 0.05).body)
  let next = h.erase_and_cap(selected)
  let face = next.validated_quad_caps()[0].0.face
  let made = @formsteps.convert({ ..before, hierarchy: Some(next), }, 0.05)
  assert_eq(owned(made, face), 1)
  assert_true(selected.iter().all(f => owned(made, f) == 0))
  // Flatter than the fine faces were.
  assert_true(@tess.measure(made.body).area < old.area - 1.0e-4)
}

///|
test "a new face that would fold is refused in words" {
  let (open, edges) = sheet_with_holes([18])
  guard! open.hierarchy is Some(h)
  let (sides, _) = h.quad_cap_rim([edges[0]], [])
  // A corner of the opening is pulled past the opposite one.
  let h = h.add_deltas([sides[0].edge.0], [@values.vec3(30, 30, 0)])
  let (form, _) = capped(with_hierarchy(open, h), edges[0])
  assert_eq(
    refusal(() => @formsteps.convert(form, 0.05) |> ignore),
    "quad cap has no conservative regularity certificate",
  )
}
