// Linked designs placed once more, and links to another file. Ported from
// `crates/engine/src/cmd/component_relink_tests.rs`.

///|
fn standing(x : Double, y : Double, z : Double) -> @joints.Mat {
  @joints.Mat::from_columns([
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 1.0, 0.0, 0.0],
    [0.0, 0.0, 1.0, 0.0],
    [x, y, z, 1.0],
  ]).unwrap()
}

///|
fn is_grounded(model : @build.Model, occurrence : UInt64) -> Bool raise {
  guard! @json.parse(@utf8.decode(model.save()))
    is Object({ "occurrences": Array(all), .. })
  all.any(o => {
    o is Object({ "id": Number(id, ..), "grounded": True, .. }) &&
    id == occurrence.to_double()
  })
}

///|
test "a reused design is free where it is asked for" {
  let files = Files(Map([]))
  plate(files, "part.sc", 30)
  let again = (
    model : @build.Model,
    place : @joints.Mat,
    active : UInt64,
    parent : UInt64?,
  ) => {
    @components.insert_design(
      model,
      { component: active, path: [], },
      files.read("part.sc"),
      path="part.sc",
      place~,
      parent?,
      reuse=true,
    )
  }
  let model = empty()
  for n in 0..<2 {
    let made = again(model, standing(n.to_double() * 20.0, 0, 0), 0, None)
    assert_false(is_grounded(model, made.occurrence))
    assert_eq(model.features().length(), 1)
  }
  let model = empty()
  let first = files.insert(model, "part.sc", at=(20.0, 0.0, 0.0))
  assert_true(is_grounded(model, first.occurrence))
  let made = again(model, standing(40, 5, 7), 0, None)
  assert_eq(made.component, first.component)
  assert_eq(boxes(model), [[20, 0, 0, 30, 20, 30], [40, 5, 7, 50, 25, 37]])
  // The place counts from the parent, which stands turned here.
  let (parent, stands) = @components.create(
    model,
    @components.Active::design(),
    name="Parent",
  )
  @components.move_occurrence(model, stands, {
    by: (100.0, 0.0, 0.0),
    axis: (0.0, 0.0, 1.0),
    angle: @math.PI / 2.0,
    origin: (0.0, 0.0, 0.0),
  })
  again(model, standing(40, 5, 7), 0, Some(parent)) |> ignore
  assert_true(boxes(model).contains([75, 40, 7, 95, 50, 37]))
  let before = model.save()
  for bad in [9999UL, first.component] {
    let refused = try {
      again(model, standing(40, 5, 7), 0, Some(bad)) |> ignore
      false
    } catch {
      _ => true
    }
    assert_true(refused)
    assert_eq(model.save(), before)
  }
}

///|
test "a link to a moved file changes every placement at once" {
  let files = Files(Map([]))
  plate(files, "old.sc", 30)
  plate(files, "moved.sc", 45)
  let model = empty()
  let first = files.insert(model, "old.sc")
  @components.copy_occurrence(
    model,
    @components.Active::design(),
    first.occurrence,
    by=(70.0, 30.0, 10.0),
  )
  |> ignore
  let out = @components.relink(
    model,
    first.component,
    "moved.sc",
    files.read("moved.sc"),
  )
  assert_eq(out.said, [])
  assert_eq(boxes(model), [[0, 0, 0, 10, 20, 45], [70, 30, 10, 80, 50, 55]])
  let again = @build.Model::open(model.save())
  assert_eq(@components.linked_file(again, first.component), "moved.sc")
  assert_eq(boxes(again), boxes(model))
}

///|
test "a file that can't be linked leaves the design as it is" {
  let files = Files(Map([]))
  plate(files, "source.sc", 30)
  files.0["empty.sc"] = empty().save()
  files.0["corrupt.sc"] = b"not a design"
  let model = empty()
  let part = files.insert(model, "source.sc").component
  let before = model.save()
  for
    bad in [
      (part, "   ", "source.sc"),
      (part, "source.step", "source.sc"),
      (part, "empty.sc", "empty.sc"),
      (part, "corrupt.sc", "corrupt.sc"),
      (0UL, "source.sc", "source.sc"),
      (77UL, "source.sc", "source.sc"),
    ] {
    let refused = try {
      @components.relink(model, bad.0, bad.1, files.read(bad.2)) |> ignore
      false
    } catch {
      _ => true
    }
    assert_true(refused)
    assert_eq(model.save(), before)
  }
}

///|
test "a relink keeps the joints and says to check them" {
  let files = Files(Map([]))
  plate(files, "original.sc", 30)
  plate(files, "replacement.sc", 45)
  let model = empty()
  let part = files.insert(model, "original.sc")
  @components.ground(model, part.occurrence, false)
  let point = (o : UInt64) => {
    model.joint_side(
      Elsewhere(o, AtPoint(point=@values.vec3(0, 0, 0), z=None, x=None)),
    )
  }
  model.create_joint(
    @joints.NewJoint::new(Rigid, point(0), point(part.occurrence)),
  )
  |> ignore
  let joints = () => model.joints().joints.map(j => (j.id, j.a, j.b))
  let before = joints()
  let same = @components.relink(
    model,
    part.component,
    "identical.sc",
    files.read("original.sc"),
  )
  assert_eq(same.said, [])
  let other = @components.relink(
    model,
    part.component,
    "replacement.sc",
    files.read("replacement.sc"),
  )
  assert_eq(other.said, [
    "the linked geometry changed; check this component's joints, even when the solver reports no error",
  ])
  assert_eq(joints().map(j => j.1.to_json()), before.map(j => j.1.to_json()))
  assert_eq(joints().map(j => j.2.to_json()), before.map(j => j.2.to_json()))
}

///|
test "the links and whether their designs changed" {
  let files = Files(Map([]))
  plate(files, "a.sc", 30)
  plate(files, "b.sc", 45)
  let model = empty()
  let a = files.insert(model, "a.sc", structure=true)
  let b = files.insert(model, "b.sc")
  let seen = () => {
    @components.links(model, path => files.0.get(path)).map(l => {
      (l.component, l.path, l.structure, l.changed)
    })
  }
  assert_eq(seen(), [
    (a.component, "a.sc", true, Some(false)),
    (b.component, "b.sc", false, Some(false)),
  ])
  // Another layout of the same design is no change; another height is.
  files.0["a.sc"] = b" " + files.read("a.sc") + b"\n"
  plate(files, "b.sc", 50)
  assert_eq(seen().map(l => l.3), [Some(false), Some(true)])
  files.0.remove("a.sc")
  assert_eq(seen().map(l => l.3), [None, Some(true)])
}
