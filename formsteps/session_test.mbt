// Ported from the tests of `crates/engine/src/cmd/forms_prototype.rs`.

///|
/// A cube of 10 mm with one corner pulled out.
fn sculpted(levels : Int32) -> @forms.Form raise {
  let form = @forms.Form::new(form(parameters("box", 10, (1, 1, 1))), levels~)
  let p = form.points()[0]
  form.set_points([0], [@values.vec3(p.x - 1, p.y + 0.4, p.z + 0.2)])
  form
}

///|
/// The cube as `x` long.
fn sized(x : Double) -> @forms.Parameters {
  @forms.Parameters::new("box", dimensions=(x, 10, 10), segments=(1, 1, 1))
}

///|
fn size_of(form : @forms.Form) -> (@values.Vec3, @values.Vec3) raise {
  let (low, high) = @formsteps.bounds(form.definition(), 0.02)
  (high - low, (high + low).scale(0.5))
}

///|
test "the dimensions of a sculpted Form are those of its surface, however it is shown" {
  let results = []
  for levels in [0, 3] {
    let form = sculpted(levels)
    let before = form.definition()
    let (size, middle) = size_of(form)
    let undo = form.history().0
    @formsteps.resize(form, sized(14), tolerance=0.02)
    let (now, at) = size_of(form)
    assert_true((now.x - 14).abs() <= 0.02)
    assert_true(
      (now.y - size.y).abs() <= 0.04 && (now.z - size.z).abs() <= 0.04,
    )
    assert_true((at.x - middle.x).abs() <= 0.04)
    assert_eq(form.history().0, undo + 1)
    results.push(form.definition())
    form.step_history(false)
    assert_true(form.definition() == before)
    form.step_history(true)
    assert_true(form.definition() == results[results.length() - 1])
  }
  assert_true(results[0] == results[1])
}

///|
test "the dimensions of a placed Form run along its own axes" {
  let form = sculpted(1)
  form.transform(
    @geom.Matrix::of_axes(
      @values.vec3(0, 1, 0),
      @values.vec3(-1, 0, 0),
      @values.vec3(0, 0, 1),
      @values.vec3(30, -20, 8),
    ),
  )
  let before = form.definition()
  @formsteps.resize(form, sized(14), tolerance=0.02)
  assert_true(form.definition().placement == before.placement)
  assert_true((size_of(form).0.x - 14).abs() <= 0.02)
  let body = @formsteps.convert(form.definition(), 0.02).body
  let mut low = @values.vec3(1.0e9, 1.0e9, 1.0e9)
  let mut high = low.scale(-1)
  for p in @tess.tessellate(body, Display(Fine)).positions {
    low = lowest(low, p)
    high = highest(high, p)
  }
  assert_true((high.y - low.y - 14).abs() <= 0.05)
  assert_true((high.x - low.x - 14).abs() > 1)
}

///|
test "dimensions that can't be had leave the Form as it is" {
  let form = sculpted(1)
  let before = (form.definition(), form.history())
  let refused = (f : () -> Unit raise @forms.FormError) => {
    try f() catch {
      _ => true
    } noraise {
      _ => false
    }
  }
  assert_true(refused(() => @formsteps.resize(form, sized(1.0e20))))
  assert_true(refused(() => @formsteps.resize(form, sized(14), tolerance=0)))
  assert_true(form.definition() == before.0 && form.history() == before.1)
}

///|
test "a solid Form with an opening is refused, and one as a surface is not" {
  let form = @forms.Form::new(form(parameters("box", 20, (1, 1, 1))))
  form.set_result(Some(Solid))
  let done = @formsteps.finish(form)
  assert_true(done.length() == 1 && done[0].made.solid)
  form.use_tool(DeleteFaces, { vertices: [], edges: [], faces: [0], })
  let why = try @formsteps.finish(form) catch {
    @forms.FormError(why) => why
  } noraise {
    _ => ""
  }
  assert_eq(
    why, "a solid Form needs a closed cage: fill its openings, or set Result to Surface",
  )
  form.set_result(Some(Surface))
  assert_true(!@formsteps.finish(form)[0].made.solid)
  form.step_history(false)
  form.set_result(Some(Surface))
  let done = @formsteps.finish(form)
  assert_true(!done[0].made.solid)
  assert_eq(done[0].made.body.regions.length(), 1)
}
