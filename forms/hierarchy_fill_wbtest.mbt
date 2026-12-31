// Ported from the tests of `crates/feature-forms/src/lib.rs`.

///|
/// The face of a box that has no point of its first face.
fn far_face(cage : Cage) -> Int32 raise {
  found(cage.faces.search_by(f => !f.any(v => cage.faces[0].contains(v))))
}

///|
fn openings(h : Hierarchy) -> Array[Array[Int32]] raise {
  let owners = h.layout().owners
  h.evaluate().boundary_loops_where(cell => owners[cell] >= 0)
}

///|
test "a face over an opening has its sides from the lowest point against the faces beside it" {
  let cage = primitive("box", 10, 1)
  let opposite = far_face(cage)
  let h = Hierarchy::new(cage).subdivide([opposite], (2, 2))
  let corners = h.layout().faces[0]
  let mut least = 0
  for i, v in corners {
    if v < corners[least] {
      least = i
    }
  }
  let expected = Array::makei(4, i => corners[(least + i) % 4])
  let trimmed = h.delete_faces([0])
  let (sides, closes) = trimmed.quad_cap_rim([(expected[0], expected[1])], [])
  assert_true(closes)
  let layout = trimmed.layout()
  for i, side in sides {
    let (a, b) = (expected[i], expected[(i + 1) % 4])
    assert_true(side.edge == (a, b))
    let face = layout.faces[side.owner]
    assert_true(face[(found(face.search(b)) + 1) % face.length()] == a)
    assert_true(layout.path(a, b) is Some([_, _, _]))
  }
  assert_true(sides == trimmed.quad_cap_rim([], [expected[3]]).0)
  let mut inside = (0, 0)
  for p in layout.paths {
    if !sides.any(s => key(s.edge.0, s.edge.1) == p.0) {
      inside = ends(p.0)
    }
  }
  assert_true(
    refusal(() => {
      trimmed.quad_cap_rim([(expected[0], expected[1]), inside], []) |> ignore
    }) !=
    "",
  )
  assert_true(
    refusal(() => trimmed.quad_cap_rim([], [2147483647]) |> ignore) != "",
  )
  assert_true(trimmed.evaluate() == h.evaluate())
  // An opening that was there from the beginning.
  let open = Hierarchy::new(h.base.delete_faces([0]).cage).subdivide(
    [opposite - 1],
    (2, 2),
  )
  let rim = open.evaluate().boundary_loops()[0]
  let vertex = found(rim.iter().find_first(v => open.control(v) is Some(_)))
  assert_true(open.restore_deleted_holes([], [vertex], false) is None)
  assert_true(open.quad_cap_rim([], [vertex]).1)
}

///|
test "the numbers of faces over openings are never used again" {
  let base = primitive("box", 10, 1)
  let opposite = far_face(base)
  let a = (base.faces[0][0], base.faces[0][1])
  let b = (base.faces[opposite][0], base.faces[opposite][1])
  let h = Hierarchy::new(base).delete_faces([0, opposite])
  let one = h.reserve_quad_cap([a], [])
  let first = h.leaves.length()
  assert_false(one.validated_quad_caps()[0].1)
  let second = one.leaves.length()
  let two = one.reserve_quad_cap([b], [])
  let both = two.validated_quad_caps()
  assert_eq(both.map(cap => cap.0.face), [first, second])
  assert_true(both.all(cap => cap.1))
  assert_true(
    refusal(() => two.reserve_quad_cap([b], []) |> ignore).contains(
      "already belongs to a quad cap",
    ),
  )
  let reopened = two.delete_faces([second])
  assert_false(reopened.validated_quad_caps()[0].1)
  let third = reopened.leaves.length()
  assert_true(third > second)
  let reopened = reopened.reserve_quad_cap([b], []).delete_faces([first])
  let layout = reopened.layout()
  assert_true(layout.faces[first].is_empty())
  assert_true(layout.faces[second].is_empty())
  assert_eq(layout.faces[third].length(), 4)
  assert_true(Hierarchy::of_json(reopened.to_json()) == reopened)
  assert_true(Hierarchy::of_json(two.to_json()) == two)
  let other = @json.parse(
    two.to_json().stringify().replace(old="\"quad_cap\":", new="\"other\":"),
  )
  assert_true(refusal(() => Hierarchy::of_json(other) |> ignore) != "")
  for
    broken in [
      { ..two, quad_caps: two.quad_caps.rev(), },
      { ..two, quad_caps: [two.quad_caps[0]], },
      { ..two, retired_quad_caps: [first], },
      { ..two, retired_quad_caps: [0], },
      { ..reopened, retired_quad_caps: [first, first], },
      {
        ..two,
        quad_caps: [
          { ..two.quad_caps[0], sides: two.quad_caps[1].sides, },
          two.quad_caps[1],
        ],
      },
    ] {
    assert_true(refusal(() => broken.layout() |> ignore) != "")
  }
}

///|
test "an opening whose new face was taken away can be filled or closed again" {
  let cage = primitive("box", 10, 1)
  let opposite = far_face(cage)
  let h = Hierarchy::new(cage).subdivide([opposite], (2, 2))
  let raw = h.layout()
  let edge = (raw.faces[0][0], raw.faces[0][1])
  let hole = h.delete_faces([0])
  let first = hole.leaves.length()
  let capped = hole.reserve_quad_cap([edge], [])
  let sides = capped.quad_caps[0].sides
  assert_true(
    refusal(() => capped.delete_faces([first, opposite]) |> ignore).contains(
      "select only the quad cap face",
    ),
  )
  let removed = capped.delete_faces([first])
  let layout = removed.layout()
  assert_true(layout.faces[:first].to_owned() == hole.layout().faces)
  assert_true(layout.faces[first].is_empty())
  assert_true(layout.owners == hole.layout().owners)
  assert_true(removed.evaluate() == capped.evaluate())
  assert_true(removed.controls == capped.controls)
  assert_true(refusal(() => removed.delete_faces([first]) |> ignore) != "")
  assert_true(removed.quad_cap_rim([edge], []).0 == sides)
  guard removed.restore_deleted_holes([edge], [], true) is Some(restored) else {
    fail("nothing was put back")
  }
  assert_true(restored.layout().faces[0] == raw.faces[0])
  assert_true(restored.layout().faces[first].is_empty())
  let child = found(
    removed.leaves.search_by(leaf => leaf.active && leaf.root == opposite),
  )
  let finer = removed.subdivide([child], (2, 2))
  let second = finer.leaves.length()
  assert_true(second > first + 1)
  let again = finer.reserve_quad_cap([edge], [])
  assert_true(again.quad_caps == [{ face: second, sides, }])
  assert_true(again.layout().faces[first].is_empty())
  assert_eq(again.layout().faces[second].length(), 4)
}

///|
test "faces inside of others are replaced by one with four sides" {
  let old = Hierarchy::new(grid_of((12, 12, 12), (6, 6, 1)))
  let source = old.subdivide([28], (4, 4)).delete_faces([7])
  let selected = []
  for id, leaf in source.leaves {
    if leaf.active && leaf.root == 28 {
      selected.push(id)
    }
  }
  assert_eq(selected.length(), 16)
  let center = source.leaf_corners()[selected[5]][2]
  let source = source.add_deltas([center], [@values.vec3(0, 0, 0.25)])
  let layout = source.layout()
  let before = openings(source)
  assert_eq(before.length(), 2)
  for
    faces in [
      [0],
      [8],
      [15, 16],
      [2147483647],
      [selected[0], selected[0]],
      [..selected, 10],
    ] {
    assert_true(refusal(() => source.erase_and_cap(faces) |> ignore) != "")
  }
  let replaced = source.erase_and_cap(selected)
  guard replaced.validated_quad_caps() is [(cap, false)] else {
    fail("one new face")
  }
  assert_eq(cap.face, source.leaves.length())
  assert_true(replaced.evaluate() == source.evaluate())
  assert_true(replaced.details == source.details)
  let next = replaced.layout()
  assert_true(next.faces[7].is_empty())
  assert_true(selected.all(id => next.faces[id].is_empty()))
  assert_true(next.faces[cap.face].all(v => source.base.faces[28].contains(v)))
  for cell, owner in layout.owners {
    assert_eq(
      next.owners[cell],
      if selected.contains(owner) {
        -1
      } else {
        owner
      },
    )
  }
  let reopened = replaced.delete_faces([cap.face])
  let after = openings(reopened)
  assert_eq(after.length(), before.length() + 1)
  assert_true(before.all(rim => after.contains(rim)))
  guard reopened.restore_deleted_holes([cap.sides[0].edge], [], false)
    is Some(restored) else {
    fail("nothing was put back")
  }
  assert_true(restored.evaluate() == source.evaluate())
  assert_true(restored.layout().owners == layout.owners)
  assert_true(restored.layout().faces[cap.face].is_empty())
}

///|
test "deleted faces come back as they were divided, beside a dissolved edge" {
  let h = Hierarchy::new(grid_of((40, 40, 40), (4, 4, 1))).subdivide(
    [5],
    (2, 2),
  )
  let parent = h.leaves.length() - 4
  let first = h.leaves.length()
  let h = h.subdivide([parent], (2, 2))
  let uses = edge_uses(h.layout().faces)
  let mut seam = (0, 0)
  for k, at in uses {
    if at == [14, 15] {
      seam = ends(k)
    }
  }
  let h = h.dissolve_edges([seam])
  assert_true(h.leaves[15].active && h.layout().faces[15].is_empty())
  let children = Array::makei(h.leaves.length() - first, i => first + i)
  let deleted = h.delete_faces(children)
  let rims = openings(deleted)
  assert_eq(rims.length(), 2)
  let (hole, outer) = if rims[0].length() < rims[1].length() {
    (rims[0], rims[1])
  } else {
    (rims[1], rims[0])
  }
  let seed = found(hole.iter().find_first(v => deleted.control(v) is Some(_)))
  let outside = found(
    outer.iter().find_first(v => deleted.control(v) is Some(_)),
  )
  assert_true(deleted.restore_deleted_holes([], [outside], false) is None)
  assert_true(
    refusal(() => {
      deleted.restore_deleted_holes([], [seed, outside], false) |> ignore
    }).contains("mix original free edges"),
  )
  let around : Map[Int64, Unit] = Map([])
  for i, v in hole {
    around[key(v, hole[(i + 1) % hole.length()])] = ()
  }
  let edge = ends(
    deleted.layout().paths
    .iter()
    .find_first(p => all_free(p.1, around))
    .unwrap().0,
  )
  assert_true(
    refusal(() => {
      deleted.restore_deleted_holes([edge], [outside], false) |> ignore
    }) !=
    "",
  )
  guard deleted.restore_deleted_holes([edge], [seed], false) is Some(filled) else {
    fail("nothing was put back")
  }
  assert_true(filled == h)
  assert_false(filled.leaves[parent].active)
  let ambiguous = {
    ..deleted,
    leaves: [..deleted.leaves, deleted.leaves[first]],
  }
  assert_true(
    refusal(() => ambiguous.restore_deleted_holes([], [seed], false) |> ignore) !=
    "",
  )
  let id = children[children.length() - 1]
  let face = h.layout().faces[id]
  assert_eq(face.length(), 4)
  guard h.delete_faces([id]).restore_deleted_holes([], [face[0]], true)
    is Some(one) else {
    fail("nothing was put back")
  }
  assert_true(one == h)
}

///|
test "openings are filled only when the body can be made, as one step" {
  let form = Form::new(
    Definition::of(Parameters::new("box", segments=(2, 2, 2))),
  )
  form.refine([0], (2, 2))
  let whole = form.definition()
  let last = form.logical.faces.length() - 1
  let corner = form.logical.faces[last][0]
  form.use_tool(DeleteFaces, Picked::new(faces=[last]))
  let open = form.definition()
  let history = form.history()
  let pick = Picked::new(vertices=[corner])
  assert_true(
    refusal(() => form.use_tool(FillHole(Automatic), pick)).contains(
      "must be tried",
    ),
  )
  assert_true(
    refusal(() => {
      form.use_tool(FillHole(Automatic), pick, fitted=_ => deny("no body"))
    }) ==
    "no body",
  )
  assert_true(
    refusal(() => form.use_tool(FillHole(Minimal), pick, fitted=_ => ())).contains(
      "supports Automatic, Single and New cap",
    ),
  )
  assert_true(form.history() == history)
  assert_true(form.definition() == open)
  form.use_tool(FillHole(Single), pick, fitted=_ => ())
  assert_true(form.definition().hierarchy == whole.hierarchy)
  form.step_history(false)
  form.use_tool(NewCap, pick, fitted=_ => ())
  guard form.definition().hierarchy is Some(h) && h.has_quad_cap() else {
    fail("no new face")
  }
  assert_true(refusal(() => form.set_symmetry(Some(0))).contains("derived cap"))
  assert_true(
    refusal(() => {
      form.use_tool(ExtrudeFaces(@values.vec3(0, 0, 1)), Picked::new(faces=[1]))
    }).contains("derived cap"),
  )
}
