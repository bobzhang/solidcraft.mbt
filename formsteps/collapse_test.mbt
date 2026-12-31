// Ported from the tests of collapsed sides and of Unweld in `crates/doc/src/forms.rs` and
// `crates/engine/src/cmd/forms_prototype.rs`.

///|
/// A sheet with one face in two halves, the point between them moved or not, and the two corners of the
/// left half's free side.
fn halved(detail : Bool) -> (@forms.Definition, (Int32, Int32)) raise {
  let base = @forms.Parameters::new(
    "plane",
    dimensions=(8, 8, 1),
    segments=(1, 1, 1),
  )
  let h = @forms.Hierarchy::new(base.build()).subdivide([0], (2, 1))
  let cage = h.evaluate()
  let h = if detail {
    let middle = h.controls
      .iter()
      .find_first(c => c.1 == 1 && cage.points[c.0].x.abs() < 1.0e-9)
      .unwrap()
    h.add_deltas([middle.0], [@values.vec3(0.125, 0, 0)])
  } else {
    h
  }
  let form = refined(base, h)
  let face = h.logical(cage).faces[1]
  (
    {
      ..form,
      placement: { ..form.placement, origin: @values.vec3(2, -3, 4), },
    },
    (face[3], face[0]),
  )
}

///|
test "a collapsed side makes a triangle and leaves the face beside it" {
  for detail in [false, true] {
    let (source, ends) = halved(detail)
    guard! source.hierarchy is Some(h)
    let collapsed = h.collapse_side(ends.0, ends.1)
    let made = @formsteps.convert(
      { ..source, hierarchy: Some(collapsed), },
      0.05,
    )
    assert_eq((made.body.faces.length(), made.body.edges.length()), (2, 6))
    assert_eq(sorted(made.roots), [1, 2])
    assert_true(!made.solid)
    made.body.validate()
    let old = @tess.measure(@formsteps.convert(source, 0.05).body).area
    assert_true(@tess.measure(made.body).area < old - 1.0)
    if !detail {
      let tip = @values.vec3(2.0 - 11.0 / 3.0, -3, 4)
      assert_true(
        made.body.vertices.any(v => {
          let d = v.point - tip
          d.x.abs() + d.y.abs() + d.z.abs() < 1.0e-8
        }),
      )
    }
  }
}

///|
test "a side beside finer faces collapses too" {
  let (source, ends) = halved(false)
  guard! source.hierarchy is Some(h)
  let h = h.subdivide([2], (2, 1))
  let fine = h.controls.iter().find_first(c => c.1 == 2).unwrap().0
  let h = h
    .add_deltas([fine], [@values.vec3(0.125, 0, 0)])
    .collapse_side(ends.0, ends.1)
  let made = @formsteps.convert(with_hierarchy(source, h), 0.05)
  assert_eq(sorted(made.roots), [1, 3, 4])
  assert_eq((made.body.faces.length(), made.body.edges.length()), (3, 9))
}

///|
test "Weld collapses a side, and an edit that bends the triangle is refused" {
  let (source, ends) = halved(false)
  let form = @forms.Form::new(source)
  let picked = vertices => ({ vertices, edges: [], faces: [], } : @forms.Picked)
  let neighbor = form.faces()[1][1]
  assert_true(
    refusal(() => form.use_tool(Weld, picked([ends.0, ends.1]))).contains(
      "must be tried",
    ),
  )
  assert_eq(form.history(), (0, 0))
  @formsteps.use_tool(form, Weld, picked([ends.0, ends.1]), tolerance=0.05)
  assert_eq(form.history(), (1, 0))
  assert_eq(form.faces()[1].length(), 3)
  assert_true(form.points() == @forms.Form::new(source).points())
  assert_true(form.is_control(form.faces()[1][0]))
  assert_true(!form.is_control(ends.0) && !form.is_control(ends.1))
  form.step_history(false)
  assert_eq(form.faces()[1].length(), 4)
  form.step_history(true)
  let at = form.points()[neighbor]
  let pull = (by : @values.Vec3) => {
    @formsteps.edit(form, tolerance=0.05, form => {
      form.set_points([neighbor], [at + by])
    })
  }
  let before = (form.revision(), form.history())
  assert_true(
    refusal(() => pull(@values.vec3(0, 0, 0.5))).contains("planar leaf"),
  )
  assert_eq((form.revision(), form.history()), before)
  assert_true(form.points()[neighbor] == at)
  pull(@values.vec3(0.125, 0, 0))
  assert_true(form.points()[neighbor] != at)
  assert_eq(form.history(), (2, 0))
  for
    tool in (
      [Bridge, Unweld, EraseAndFill, Thicken(1.0, true)] : Array[@forms.Tool]) {
    assert_true(
      refusal(() => @formsteps.use_tool(form, tool, picked([]))).contains(
        "before Collapse",
      ),
    )
  }
  assert_true(
    refusal(() => form.set_symmetry(Some(0))).contains("before Collapse"),
  )
  let done = @formsteps.finish(form)[0]
  assert_eq(done.made.body.edges.length(), 6)
}

///|
test "an edit that folds a new face is refused, and one that doesn't is kept" {
  let (open, edges) = sheet_with_holes([18])
  let (capped, face) = capped(open, edges[0])
  let form = @forms.Form::new(capped)
  let ids = form.faces()[face].copy()
  let center = form.surface_points()[ids[0]]
  let before = (form.revision(), form.history())
  assert_true(
    refusal(() => {
      @formsteps.edit(form, tolerance=0.05, form => {
        form.set_surface_points(ids, ids.map(_ => center))
      })
    }) !=
    "",
  )
  assert_eq((form.revision(), form.history()), before)
  @formsteps.edit(form, tolerance=0.05, form => {
    form.set_surface_points(
      ids,
      ids.map(id => form.surface_points()[id] + @values.vec3(0, 0, 0.05)),
    )
  })
  assert_eq(form.history(), (1, 0))
}

///|
/// A closed box refined and sculpted at its bottom and its top; its middle ring is 4 to 7.
fn two_ended() -> @forms.Definition raise {
  let points = []
  for z in [-5.0, 0.0, 5.0] {
    for p in [(-4.0, -4.0), (4.0, -4.0), (4.0, 4.0), (-4.0, 4.0)] {
      points.push(@values.vec3(p.0, p.1, z))
    }
  }
  let faces : Array[Array[Int32]] = []
  for ring in ([0, 4] : Array[Int32]) {
    for i in (0 : Int32)..<4 {
      let a = ring + i
      let b = ring + (i + 1) % 4
      faces.push([a, b, b + 4, a + 4])
    }
  }
  faces.push([3, 2, 1, 0])
  faces.push([8, 9, 10, 11])
  let h = @forms.Hierarchy::new(@forms.Cage::new(points, faces))
    .subdivide([8], (2, 2))
    .subdivide([9], (4, 4))
  let cage = h.evaluate()
  let centers = h.controls
    .filter(c => {
      c.1 == 1 && cage.points[c.0].x == 0.0 && cage.points[c.0].y == 0.0
    })
    .map(c => c.0)
  assert_eq(centers.length(), 2)
  let h = h.add_deltas(centers, [
    @values.vec3(0, 0, 0.25),
    @values.vec3(0, 0, 0.35),
  ])
  let form = refined(@forms.Parameters::new("box", dimensions=(8, 8, 10)), h)
  { ..form, placement: { ..form.placement, origin: @values.vec3(2, -3, 4), }, }
}

///|
test "a refined Form comes apart into two that keep their faces" {
  let source = two_ended()
  let whole = @formsteps.convert(source, 0.05)
  assert_true(whole.solid)
  let form = @forms.Form::new(source)
  form.freeze(Some({ vertices: [0, 4, 8], edges: [], faces: [], }), true)
  let ring : Array[(Int32, Int32)] = [(4, 5), (5, 6), (6, 7), (7, 4)]
  assert_true(
    refusal(() => @formsteps.unweld_parts(form, ring, separate=false) |> ignore).contains(
      "two separate Forms",
    ),
  )
  assert_true(
    refusal(() => form.unweld_parts(ring) |> ignore).contains("must be tried"),
  )
  assert_true(
    refusal(() => @formsteps.unweld_parts(form, ring[:3].to_owned()) |> ignore) !=
    "",
  )
  assert_true(form.parts().is_empty())
  guard! @formsteps.unweld_parts(form, ring, name="Upper", tolerance=0.05)
    is Some(_)
  let parts = form.parts()
  assert_eq(parts.length(), 1)
  assert_eq(form.definition().frozen, [0, 4])
  assert_eq(parts[0].definition.frozen, [4, 8])
  let made = @formsteps.finish(form)
  assert_eq(made.map(f => f.made.body.faces.length()), [8, 20])
  assert_true(made.all(f => !f.made.solid))
  let areas = made.map(f => @tess.measure(f.made.body).area)
  let area = @tess.measure(whole.body).area
  assert_true((areas[0] + areas[1] - area).abs() < 1.0e-6 * area)
  form.step_history(false)
  assert_true(form.parts().is_empty())
}
