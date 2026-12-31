// Ported from the tests of `crates/feature-forms/src/edit.rs` and
// `crates/engine/src/cmd/forms_prototype.rs`.

///|
/// A sheet of 16 faces, one of them in four with the first of these deleted, and a side of that hole
/// that a face of the same root has beside it.
fn holed(lift : Double) -> (Hierarchy, TrimSide) raise {
  let plane = Parameters::new(
    "face",
    dimensions=(20, 20, 1),
    segments=(4, 4, 1),
  ).build()
  let deleted = plane.faces.length()
  let h = Hierarchy::new(plane).subdivide([5], (2, 2))
  let face = h.layout().faces[deleted]
  let points = h.evaluate().points
  let inner = face
    .iter()
    .find_first(v => {
      h.control(v) == Some(1) &&
      points[v].x.abs() > 1.0 &&
      points[v].y.abs() > 1.0
    })
    .unwrap()
  let h = h
    .add_deltas([inner], [@values.vec3(0, 0, lift)])
    .delete_faces([deleted])
  for i, a in face {
    let edge = (a, face[(i + 1) % 4])
    let sides = h.trim_sides([edge]) catch { _ => continue }
    if sides[0].root == 5 {
      return (h, sides[0])
    }
  }
  fail("no side")
}

///|
test "a wall on a side of a hole is on the patch and leaves the cage alone" {
  let (h, side) = holed(0.6)
  let cage = h.evaluate()
  let layout = h.layout()
  let fit = h.fit_root_patches(0.05)
  let skin = fit.patches[5]
  let delta = @values.vec3(0.25, -0.2, 2.0)
  let wall = { side, delta, }.patch(skin)
  let ((a, b), _) = wall.domain()
  let (begin, end) = side.uv
  let middle = wall.eval((a + b) * 0.5, 0.0)
  let head = skin.eval(begin.0, begin.1)
  let tail = skin.eval(end.0, end.1)
  assert_true(middle.dist((head + tail).scale(0.5)) > 1.0e-3)
  for i in 0..<=16 {
    let t = i.to_double() / 16.0
    let foot = skin.eval(
      end.0 + (begin.0 - end.0) * t,
      end.1 + (begin.1 - end.1) * t,
    )
    for v in [0.0, 0.25, 0.5, 1.0] {
      let p = wall.eval(a + (b - a) * t, v)
      assert_true(p.dist(foot + delta.scale(v)) < 1.0e-10)
    }
  }
  let face = layout.faces[side.owner]
  let at = face.search(side.edge.0).unwrap()
  assert_eq(face[(at + 1) % face.length()], side.edge.1)
  let back = (side.edge.1, side.edge.0)
  assert_true(h.trim_sides([back]) == [side])
  assert_true(refusal(() => h.trim_sides([back, side.edge]) |> ignore) != "")
  let rim = cage.boundary_loops()[0]
  let free = layout.paths
    .iter()
    .find_first(p => p.1.all(v => rim.contains(v)))
    .unwrap().0
  assert_true(refusal(() => h.trim_sides([ends(free)]) |> ignore) != "")
  for
    far in [
      @values.vec3(0, 0, 200000),
      @values.vec3_zero,
      @values.vec3(0, 0, @double.not_a_number),
    ] {
    assert_true(
      refusal(() => { side, delta: far, }.patch(skin) |> ignore) != "",
    )
  }
}

///|
test "a wall keeps the weights of a round patch" {
  let row = [
    @values.vec3(1, 0, 0),
    @values.vec3(1, 1, 0),
    @values.vec3(0, 1, 0),
  ]
  let points = [..row, ..row.map(p => p + @values.vec3(0, 0, 1))]
  let w = 0.5.sqrt()
  let skin = @nurbs.NurbsSurface::new(
    (2, 1),
    ([0.0, 0.0, 0.0, 1.0, 1.0, 1.0], [0.0, 0.0, 1.0, 1.0]),
    points,
    [1.0, w, 1.0, 1.0, w, 1.0],
  )
  let wall = {
    side: { edge: (0, 1), owner: 0, root: 0, uv: ((0.25, 0.5), (0.75, 0.5)), },
    delta: @values.vec3(0, 0, 2),
  }.patch(skin)
  assert_true(wall.homogeneous().iter().any(p => p.w < 1.0))
  for t in [0.25, 0.35, 0.5, 0.65, 0.75] {
    let foot = skin.eval(1.0 - t, 0.5)
    assert_true(wall.eval(t, 0.0).dist(foot) < 1.0e-12)
    assert_true(wall.eval(t, 1.0).dist(foot + @values.vec3(0, 0, 2)) < 1.0e-12)
  }
}

///|
test "the rim of a wall can be moved and the wall is saved" {
  let (h, side) = holed(0.0)
  let edge = side.edge
  let cage = h.evaluate()
  let (skin, logical) = h.surface(cage, 1)
  let owner = logical.faces.length()
  let first : Int32 = cage.points.length()
  let delta = @values.vec3(0, 0, 2)
  let (made, rim) = h.extend_edges([edge], delta)
  assert_eq(rim, [(first, first + 1)])
  assert_true(made.evaluate().points == cage.points)
  let (shown, faces) = made.surface(cage, 1)
  let count = skin.mesh.positions.length()
  assert_true(shown.mesh.positions[:count] == skin.mesh.positions[:])
  let count = skin.mesh.triangles.length()
  assert_true(shown.mesh.triangles[:count] == skin.mesh.triangles[:])
  assert_true(
    shown.mesh.tri_face[count:]
    .iter()
    .all(id => id.reinterpret_as_int() == owner),
  )
  assert_eq(faces.faces[owner], [edge.1, edge.0, first, first + 1])
  assert_true(shown.vertices[first] == shown.vertices[edge.0] + delta)
  assert_true(shown.vertices[first + 1] == shown.vertices[edge.1] + delta)
  let moved = made.move_trim_rim(@values.vec3(0, 0, 1))
  let (again, _) = moved.surface(cage, 2)
  assert_true(
    again.vertices[first].dist(shown.vertices[first] + @values.vec3(0, 0, 1)) <
    1.0e-10,
  )
  assert_true(refusal(() => moved.subdivide([5], (2, 2)) |> ignore) != "")
  assert_true(
    refusal(() => {
      moved.extrude_edges([edge], delta, symmetry=Symmetry::new(cage, 0))
      |> ignore
    }).contains("source topology"),
  )
  let without = moved.delete_faces([owner])
  assert_true(!without.has_trim_wall() && without.leaves == h.leaves)
  let text = moved.to_json().stringify()
  let saved = Hierarchy::of_json(@json.parse(text))
  assert_true(saved.trim_wall == moved.trim_wall)
  assert_eq(saved.surface(cage, 1).1.faces, moved.surface(cage, 1).1.faces)
  let forged = {
    ..moved,
    trim_wall: Some({ side: { ..side, root: 999, }, delta, }),
  }
  assert_true(refusal(() => forged.validated_trim_wall() |> ignore) != "")
  for
    change in [
      ("\"attachment\":", "\"attached\":"),
      ("\"uv\":[[", "\"uv\":[[0],["),
      ("\"delta\":[0,0,3]", "\"delta\":[0,3]"),
    ] {
    assert_true(text.contains(change.0))
    let json = @json.parse(text.replace(old=change.0, new=change.1))
    assert_true(refusal(() => Hierarchy::of_json(json) |> ignore) != "")
  }
}

///|
test "smoothing leaves the rim of a wall to the Form" {
  let form = Form::new(
    Definition::of(
      Parameters::new("face", dimensions=(20, 20, 1), segments=(4, 4, 1)),
    ),
    levels=1,
  )
  let none : Picked = { vertices: [], edges: [], faces: [], }
  form.refine([5], (2, 2))
  let (_, side) = holed(0.0)
  form.use_tool(DeleteFaces, { ..none, faces: [16], })
  form.drag_extrusion([], [side.edge], @values.vec3(0, 0, 2))
  let wall : Int32 = form.definition.cage.points.length()
  assert_eq(form.extruded_edges(), [(wall, wall + 1)])
  assert_true(form.points().length() == wall + 2 && form.is_control(wall))
  form.drag_extrusion(
    [],
    [side.edge],
    @values.vec3(0, 0, 2.5),
    checkpoint=false,
  )
  let up = () => form.points()[wall] - form.points()[side.edge.0]
  assert_true(up() == @values.vec3(0, 0, 2.5))
  // Both points of the rim go where one is put.
  form.set_points([wall], [form.points()[wall] - @values.vec3(0, 0, 0.5)])
  assert_true(up().dist(@values.vec3(0, 0, 2)) < 1.0e-9)
  let id = nearest_to(form.points()[:wall].to_owned(), @values.vec3(5, 5, 0))
  form.set_points([id], [@values.vec3(5, 5, 4)])
  form.smooth([], Smooth, strength=1.0)
  assert_true(form.points()[id].z < 2.0)
  assert_true(up().dist(@values.vec3(0, 0, 2)) < 1.0e-9)
  let state = (form.revision, form.points())
  assert_true(
    refusal(() => form.smooth([(wall, 1.0), (wall + 1, 1.0)], Smooth)).contains(
      "nothing moves",
    ),
  )
  assert_true((form.revision, form.points()) == state)
  assert_true(refusal(() => form.set_symmetry(Some(0))).contains("trim wall"))
  assert_true(
    refusal(() => {
      form.set_points([wall, id], [@values.vec3_zero, @values.vec3_zero])
    }) !=
    "",
  )
}

///|
test "a wall needs a seam that runs across its direction all the way" {
  let seam : Array[@geom.HPoint] = [
    (0.0, 0.0),
    (2.0, 1.0),
    (1.0, 2.0),
    (4.0, 3.0),
  ].map(p => { x: p.0, y: p.1, z: 0.0, w: 1.0, })
  let why = (delta : @values.Vec3) => {
    check_transverse(seam, delta)
    "taken"
  }
  let said = (delta : @values.Vec3) => {
    why(delta) catch {
      FormError(why) => why
    }
  }
  inspect(said(@values.vec3(1.0, 0.0, 0.0)), content="taken")
  inspect(
    said(@values.vec3(0.0, 1.0, 0.0)),
    content="subdivision: form cage: invalid input: trim extrusion needs a regular transverse seam",
  )
  inspect(
    said(@values.vec3(4.0, 3.0, 0.0)),
    content="subdivision: form cage: invalid input: trim extrusion runs along the seam",
  )
}
