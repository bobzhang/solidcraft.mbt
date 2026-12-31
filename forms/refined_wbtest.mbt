// Ported from the tests of refined Forms in
// `crates/engine/src/cmd/forms_prototype/freeze_tests.rs`.

///|
test "a refined drag holds the frozen points that it would carry along" {
  let form = started("face", (2, 2, 1), dimensions=(10, 10, 1), levels=1)
  form.refine([0], (2, 2))
  guard form.definition.hierarchy is Some(h) else { fail("not refined") }
  // A coarse point and a finer one that follows it.
  let mut best = (0, 0, 0.0)
  for c in h.controls {
    if c.1 == 0 {
      let basis = h.basis(c.0)
      for v in h.controls {
        if v.1 == 1 && basis.points[v.0].x >= best.2 {
          best = (c.0, v.0, basis.points[v.0].x)
        }
      }
    }
  }
  let (coarse, fine, follows) = best
  assert_true(follows > 0.1)
  let target = form.surface_points()[coarse]
  let start = form.points()[fine]
  let free = form.copy()
  free.set_surface_points([coarse], [target + at(0, 0, 1)])
  assert_true(free.points()[fine].dist(start) > 0.05)
  form.hold([fine])
  let undos = form.undos()
  for step in [(1.0, true), (2.0, false)] {
    let to = target + at(0, 0, step.0)
    form.set_surface_points([coarse], [to], checkpoint=step.1)
    assert_true(form.points()[fine] == start)
    assert_true(form.surface_points()[coarse].dist(to) < 1.0e-7)
  }
  assert_eq(form.undos(), undos + 1)
}

///|
test "refining a curved cage keeps the surface and the frozen points" {
  let (form, middle, left, _) = square()
  form.set_points([middle], lifted(form, [middle], 4))
  form.hold([left, middle])
  let before = form.points()
  let surface = form.surface_points()
  form.refine([0], (2, 2))
  guard form.definition.hierarchy is Some(h) else { fail("not refined") }
  assert_true(form.definition.frozen == closure([left, middle], None))
  for id in [left, middle] {
    assert_true(h.evaluate_at(0).points[id].dist(before[id]) < 1.0e-9)
    assert_true(form.surface_points()[id].dist(surface[id]) < 1.0e-9)
  }
  // The finer cage shows the lifted point at 9/16 of its lift.
  let shown = form.points()
  assert_true((shown[middle].dist(before[middle]) - 1.75).abs() < 1.0e-9)
  assert_true(shown[left].dist(before[left]) < 1.0e-9)
}

///|
test "a frozen point goes along when a bridge makes a refined Form plain" {
  // One refined face with a corner cell deleted, and a separate face 4 mm above it.
  let parameters = Parameters::new(
    "face",
    dimensions=(10, 10, 10),
    segments=(1, 1, 1),
  )
  let cage = parameters.build()
  let other = { ..parameters, segments: (2, 2, 2), }.build()
  let offset = cage.points.length()
  let points = cage.points.copy()
  points.append(other.points.map(p => p + at(0, 0, 4)))
  let faces = cage.faces.map(f => f.rev())
  faces.append(other.faces.map(f => f.map(v => v + offset)))
  let h = Hierarchy::new(Cage::new(points, faces)).subdivide([0], (2, 2))
  let cell = found(h.layout().faces.search_by(f => f.contains(0)))
  let h = h.delete_faces([cell])
  let far = points.length() - 1
  let { cage: plain, kept, } = h.materialize()
  // Point 0 is no longer used, so every later one moves down one number.
  assert_eq(kept[0], -1)
  assert_eq(kept[far], far - 1)
  let seeds = []
  for l in plain.boundary_loops() {
    seeds.push(found(kept.search(l[0])))
  }
  let form = Form::new(
    {
      ..Definition::of(parameters),
      cage: h.evaluate(),
      hierarchy: Some(h),
      frozen: [far],
    },
    levels=1,
  )
  let before = form.points()[far]
  form.use_tool(Bridge, Picked::new(vertices=seeds))
  assert_true(form.definition.hierarchy is None)
  assert_eq(form.definition.frozen, [far - 1])
  assert_true(form.points()[far - 1] == before)
}

///|
test "extruding with symmetry moves the image, and later positions replace the first" {
  let form = started("box", (2, 2, 2), dimensions=(20, 20, 20))
  form.set_symmetry(Some(0))
  let before = form.points()
  let face = found(
    form
    .faces()
    .search_by(f => {
      f.all(v => before[v].z > 9.0) && f.any(v => before[v].x > 9.0)
    }),
  )
  let undos = form.undos()
  form.drag_extrusion([face], [], at(0, 0, 2))
  form.drag_extrusion([face], [], at(0, 3, 5), checkpoint=false)
  assert_eq(form.undos(), undos + 1)
  let direct = started("box", (2, 2, 2), dimensions=(20, 20, 20))
  direct.set_symmetry(Some(0))
  direct.use_tool(ExtrudeFaces(at(0, 3, 5)), Picked::new(faces=[face]))
  assert_true(direct.definition == form.definition)
  let { cage, symmetry, .. } = form.definition
  guard symmetry is Some(symmetry) else { fail("no symmetry") }
  symmetry.validate_reflection(cage)
  assert_true(form.definition.is_closed())
  let reopened = Definition::of_json(
    @json.parse(form.definition.to_json().stringify()),
  )
  assert_true(reopened == form.definition)
  Form::new(reopened) |> ignore
  // A point of the cap takes its image along.
  let corners = form.faces()[face]
  let cap = corners[found(corners.search_by(v => symmetry.partners[v] != v))]
  let image = symmetry.partners[cap]
  let (p, q) = (form.points()[cap], form.points()[image])
  form.set_points([cap], [p + at(1, 0, 1)])
  near(form.points()[cap], p + at(1, 0, 1), 1.0e-9)
  near(form.points()[image], q + at(-1, 0, 1), 1.0e-9)
  form.step_history(false)
  form.step_history(false)
  assert_true(form.definition.hierarchy is None && form.points() == before)
  form.step_history(true)
  assert_true(form.definition == direct.definition)
}
