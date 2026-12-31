///|
test "a wall on a side of a hole is sewn to the face beside it" {
  let form = @forms.Form::new(
    @forms.Definition::of(
      @forms.Parameters::new("face", dimensions=(20, 20, 1), segments=(4, 4, 1)),
    ),
  )
  let none : @forms.Picked = { vertices: [], edges: [], faces: [], }
  form.refine([5], (2, 2))
  let hole = form.faces()[16].copy()
  form.use_tool(DeleteFaces, { ..none, faces: [16], })
  let open = @formsteps.finish(form)[0].made
  assert_true(open.trimmed_roots)
  let mut found = 0
  for i, a in hole {
    let edge = (a, hole[(i + 1) % 4])
    let before = form.revision()
    @formsteps.edit(form, form => {
      form.drag_extrusion([], [edge], @values.vec3(0, 0, 2))
    })
    assert_true(form.revision() != before)
    let made = @formsteps.finish(form)[0].made
    made.body.validate()
    assert_eq(made.body.faces.length(), open.body.faces.length() + 1)
    assert_eq(made.body.edges.length(), open.body.edges.length() + 3)
    assert_eq(made.body.shells.length(), 1)
    assert_true(!made.solid && made.roots.contains(form.faces().length() - 1))
    let more = @tess.measure(made.body).area - @tess.measure(open.body).area
    assert_true((more - 5.0).abs() < 1.0e-6)
    found += 1
    form.step_history(false)
  }
  assert_eq(found, 4)
}
