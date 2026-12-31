// Ported from the tests of `crates/feature-forms/src/edit.rs` and `lib.rs`.

///|
fn grid_of(
  dimensions : (Double, Double, Double),
  segments : (Int32, Int32, Int32),
) -> Cage raise FormError {
  Parameters::new("face", dimensions~, segments~).build()
}

///|
/// The finest cage moved as the answer of `vertex` says when it is moved by `delta`.
fn check_answer(
  hierarchy : Hierarchy,
  vertex : Int32,
  delta : @values.Vec3,
) -> Hierarchy raise {
  let before = hierarchy.evaluate()
  let answer = hierarchy.basis(vertex)
  let moved = hierarchy.add_deltas([vertex], [delta])
  let after = moved.evaluate()
  for i, p in before.points {
    assert_true(
      after.points[i].dist(p + delta.scale(answer.points[i].x)) < 1.0e-10,
    )
  }
  moved
}

///|
/// The edges that only one face has.
fn free_edges(cage : Cage) -> Map[Int64, Unit] {
  let out : Map[Int64, Unit] = Map([])
  for k, at in edge_uses(cage.faces) {
    if at.length() == 1 {
      out[k] = ()
    }
  }
  out
}

///|
fn all_free(path : Array[Int32], free : Map[Int64, Unit]) -> Bool {
  for i in 1..<path.length() {
    if !free.contains(key(path[i - 1], path[i])) {
      return false
    }
  }
  true
}

///|
fn found(at : Int32?) -> Int32 raise {
  guard at is Some(at) else { fail("not found") }
  at
}

///|
test "a face is extruded at its level and refined after it" {
  let plane = grid_of((20, 20, 1), (4, 4, 1))
  let roots = plane.faces.length()
  let source = Hierarchy::new(plane).subdivide([5], (2, 2))
  let old_layout = source.layout()
  let old_cage = source.evaluate()
  let selected = roots
  let displacement = @values.vec3(0, 0, 3)
  let hierarchy = source.extrude_faces([selected], displacement)
  let layout = hierarchy.layout()
  let cage = hierarchy.evaluate()
  assert_true(hierarchy.base == plane)
  assert_eq(hierarchy.depth, source.depth)
  assert_eq(cage.faces.length(), old_cage.faces.length() + 4)
  assert_eq(hierarchy.leaves.length(), source.leaves.length() + 4)
  for i, owner in old_layout.owners {
    assert_eq(layout.owners[i], owner)
  }
  assert_true(layout.faces[15] == old_layout.faces[15])
  let cap = layout.faces[selected][0]
  assert_true(cap >= old_cage.points.length())
  assert_true(
    cage.points[cap] ==
    old_cage.points[old_layout.faces[selected][0]] + displacement,
  )
  let delta = @values.vec3(0.2, 0, 0)
  check_answer(hierarchy, old_layout.faces[15][0], delta) |> ignore
  let hierarchy = check_answer(hierarchy, cap, delta)
  let other = selected + 3
  let before_other = hierarchy.layout()
  let hierarchy = hierarchy.extrude_faces([other], displacement)
  let other_cap = hierarchy.layout().faces[other][0]
  assert_true(other_cap != before_other.faces[other][0])
  let hierarchy = check_answer(hierarchy, other_cap, delta)
  let after = hierarchy.evaluate()
  let wall = source.leaves.length()
  let refined = hierarchy.subdivide([wall], (2, 1))
  assert_eq(refined.depth, source.depth + 1)
  assert_false(refined.leaves[wall].active)
  assert_true(refined.evaluate() == after.refined(1))
  refined.layout() |> ignore
  let marked = hierarchy
    .with_evaluator(after.with_creases([], [other_cap], 10))
    .subdivide([wall], (2, 1))
  assert_true(marked.evaluate() != refined.evaluate())
  let reopened = Hierarchy::of_json(@json.parse(refined.to_json().stringify()))
  assert_true(reopened == refined)
  assert_true(reopened.evaluate() == refined.evaluate())
}

///|
test "each wall of an extruded edge is a face of its own; edges inside can't be extruded" {
  let hierarchy = Hierarchy::new(grid_of((20, 20, 1), (4, 4, 1))).subdivide(
    [5],
    (2, 2),
  )
  let source = hierarchy.evaluate()
  let old_layout = hierarchy.layout()
  let free = free_edges(source)
  let at = found(
    old_layout.paths.search_by(p => {
      p.1.length() == 3 &&
      p.1.all(v => source.points[v].x < -8.0) &&
      all_free(p.1, free)
    }),
  )
  let (edge, path) = old_layout.paths[at]
  let delta = @values.vec3(0, 0, 3)
  let (extruded, front) = hierarchy.extrude_edges([ends(edge)], delta)
  let result = extruded.evaluate()
  let layout = extruded.layout()
  let points = source.points.length()
  let faces = source.faces.length()
  assert_eq(front.length(), 2)
  assert_eq(result.points.length(), points + 3)
  assert_true(result.points[:points].to_owned() == source.points)
  assert_true(result.faces[:faces].to_owned() == source.faces)
  assert_true(layout.owners[:faces].to_owned() == old_layout.owners)
  assert_true(
    layout.owners[faces:].to_owned() ==
    [hierarchy.leaves.length(), hierarchy.leaves.length() + 1],
  )
  for pair in front {
    assert_true(layout.path(pair.0, pair.1) == Some([pair.0, pair.1]))
    for cap in [pair.0, pair.1] {
      assert_true(
        path.any(old => result.points[cap] == source.points[old] + delta),
      )
    }
  }
  // The surface far away stays as it was.
  let far = found(
    source.faces.search_by(f => f.all(v => source.points[v].x > 7.0)),
  )
  let before = source.surface(2)
  let after = result.surface(2)
  let of_far = (s : SurfacePreview) => {
    let out = []
    for i, t in s.mesh.triangles {
      if s.mesh.tri_face[i].reinterpret_as_int() == far {
        for v in [t.0, t.1, t.2] {
          out.push(s.mesh.positions[v.reinterpret_as_int()])
        }
      }
    }
    out
  }
  let (a, b) = (of_far(before), of_far(after))
  assert_true(a.length() > 0 && a.length() == b.length())
  for i, p in a {
    assert_true(p.dist(b[i]) < 1.0e-10)
  }
  let wall = hierarchy.leaves.length()
  let extruded = check_answer(extruded, points, @values.vec3(0, 0.2, 0))
  let after = extruded.evaluate()
  let extruded = extruded.subdivide([wall], (2, 1))
  assert_true(extruded.evaluate() == after.refined(1))
  let reopened = Hierarchy::of_json(@json.parse(extruded.to_json().stringify()))
  assert_true(reopened == extruded)
  reopened.layout() |> ignore
  let trimmed = hierarchy.delete_faces([0])
  let boundary = trimmed.layout()
  let uses = edge_uses(boundary.faces)
  let at = found(
    boundary.paths.search_by(p => {
      let mut inside = uses.get(p.0) is Some([_])
      for i in 1..<p.1.length() {
        if free.contains(key(p.1[i - 1], p.1[i])) {
          inside = false
        }
      }
      inside
    }),
  )
  assert_true(
    refusal(() => {
      trimmed.extrude_edges([ends(boundary.paths[at].0)], delta) |> ignore
    }).contains("true free evaluator edge"),
  )
}

///|
test "separate regions are extruded as images, joined ones along the plane" {
  let plane = grid_of((16, 12, 1), (4, 3, 1))
  let base_symmetry = Symmetry::new(plane, 0)
  let seed = found(
    plane.faces.search_by(f => f.all(v => plane.points[v].x >= 4.0)),
  )
  let roots = base_symmetry.mirror_face_selection(plane.faces, [seed])
  let count = plane.faces.length()
  let h = Hierarchy::new(plane).subdivide(roots, (2, 2))
  let cage = h.evaluate()
  let symmetry = Symmetry::new(cage, 0)
  let old = h.layout()
  let mut positive = -1
  for id, f in old.faces {
    if positive < 0 && id >= count && f.all(v => cage.points[v].x > 3.5) {
      positive = id
    }
  }
  let pair = symmetry.mirror_face_selection(old.faces, [positive])
  assert_eq(pair.length(), 2)
  let negative = if pair[0] == positive { pair[1] } else { pair[0] }
  let delta = @values.vec3(1.5, 0, 3)
  let edited = h.extrude_faces([positive], delta, symmetry~)
  let after = edited.evaluate()
  let layout = edited.layout()
  assert_true(edited.base == h.base)
  assert_eq(after.faces.length(), cage.faces.length() + 8)
  assert_eq(edited.leaves.length(), h.leaves.length() + 8)
  assert_true(layout.owners[:old.owners.length()].to_owned() == old.owners)
  let mirrored = Symmetry::new(after, 0)
  mirrored.validate_reflection(after)
  for side in [(positive, delta), (negative, @values.vec3(-1.5, 0, 3))] {
    let cell = found(old.owners.search(side.0))
    for k, new in after.faces[cell] {
      assert_true(
        after.points[new] == cage.points[cage.faces[cell][k]] + side.1,
      )
    }
  }
  assert_true(
    mirrored.partners[:cage.points.length()].to_owned() == symmetry.partners,
  )
  let saved = edited.to_json().stringify()
  assert_true(saved.contains("face_offsets"))
  let reopened = Hierarchy::of_json(@json.parse(saved))
  assert_true(reopened.evaluate() == after)
  assert_true(reopened.layout().faces == layout.faces)
  let touching = found(
    old.faces.search_by(f => {
      !f.is_empty() &&
      f.any(v => symmetry.partners[v] == v) &&
      f.any(v => cage.points[v].x > 0.0) &&
      f.all(v => cage.points[v].x >= 0.0)
    }),
  )
  let pair = symmetry.mirror_face_selection(old.faces, [touching])
  assert_eq(pair.length(), 2)
  let seam = h.extrude_faces([touching], delta, symmetry~)
  assert_true(seam == h.extrude_faces(pair, @values.vec3(0, 0, 3)))
  let seam_cage = seam.evaluate()
  Symmetry::new(seam_cage, 0).validate_reflection(seam_cage)
  assert_true(
    refusal(() => {
      h.extrude_faces([touching], @values.vec3(1, 0, 0), symmetry~) |> ignore
    }).contains("along the plane"),
  )
  let odd = Parameters::new("face", segments=(3, 2, 1)).build()
  let symmetry = Symmetry::new(odd, 0)
  let face = found(
    odd.faces.search_by(f => {
      f.any(v => odd.points[v].x < 0.0) && f.any(v => odd.points[v].x > 0.0)
    }),
  )
  assert_true(symmetry.mirror_face_selection(odd.faces, [face]) == [face])
  let h = Hierarchy::new(odd)
  assert_true(
    h.extrude_faces([face], delta, symmetry~) ==
    h.extrude_faces([face], @values.vec3(0, 0, 3)),
  )
}

///|
test "edges are extruded as images; a path at the plane stays joined" {
  let plane = grid_of((16, 12, 1), (4, 3, 1))
  let seed = found(
    plane.faces.search_by(f => f.all(v => plane.points[v].x >= 4.0)),
  )
  let roots = Symmetry::new(plane, 0).mirror_face_selection(plane.faces, [seed])
  let hierarchy = Hierarchy::new(plane).subdivide(roots, (2, 2))
  let before = hierarchy.evaluate()
  let symmetry = Symmetry::new(before, 0)
  let layout = hierarchy.layout()
  let free = free_edges(before)
  let at = found(
    layout.paths.search_by(p => {
      all_free(p.1, free) && p.1.all(v => before.points[v].x >= 3.5)
    }),
  )
  let (edge, path) = layout.paths[at]
  let delta = @values.vec3(1.5, 0, 3)
  let (extruded, front) = hierarchy.extrude_edges(
    [ends(edge)],
    delta,
    symmetry~,
  )
  let after = extruded.evaluate()
  let points = before.points.length()
  let faces = before.faces.length()
  assert_true(after.points[:points].to_owned() == before.points)
  assert_true(after.faces[:faces].to_owned() == before.faces)
  assert_eq(front.length(), 2 * (path.length() - 1))
  assert_eq(after.faces.length(), faces + front.length())
  assert_eq(after.points.length(), points + 2 * path.length())
  let new_symmetry = Symmetry::new(after, 0)
  new_symmetry.validate_reflection(after)
  for v in path {
    let cap = found(after.points.search(before.points[v] + delta))
    assert_true(
      after.points[new_symmetry.partners[cap]] ==
      before.points[symmetry.partners[v]] + @values.vec3(-1.5, 0, 3),
    )
  }
  let saved = extruded.to_json().stringify()
  assert_true(saved.contains("edge_offsets"))
  assert_true(Hierarchy::of_json(@json.parse(saved)).evaluate() == after)
  assert_true(
    refusal(() => {
      hierarchy.extrude_edges(
        [ends(edge)],
        @values.vec3(1, 0, 1.0e6),
        symmetry~,
      )
      |> ignore
    }) !=
    "",
  )
  let at = found(
    layout.paths.search_by(p => {
      all_free(p.1, free) &&
      p.1.any(v => symmetry.partners[v] == v) &&
      p.1.any(v => before.points[v].x > 0.0)
    }),
  )
  let seam = ends(layout.paths[at].0)
  assert_true(
    refusal(() => {
      hierarchy.extrude_edges([seam], @values.vec3(1, 0, 0), symmetry~)
      |> ignore
    }) !=
    "",
  )
  let image = (symmetry.partners[seam.0], symmetry.partners[seam.1])
  let joined = hierarchy.extrude_edges([seam], delta, symmetry~)
  assert_true(
    joined == hierarchy.extrude_edges([seam, image], @values.vec3(0, 0, 3)),
  )
}

///|
test "leaves keep the surface, and details of each level stay with it" {
  let cage = made("box", (1, 1, 1), size=10)
  let h = Hierarchy::new(cage).subdivide([0], (2, 1))
  assert_eq(h.depth, 1)
  let layout = h.layout()
  assert_eq(layout.faces.filter(f => !f.is_empty()).length(), 7)
  assert_true(layout.faces[0].is_empty())
  assert_true(layout.faces[1:6].iter().any(f => f.length() > 4))
  assert_true(h.evaluate() == cage.refined(1))
  let (surface, _) = h.surface(h.evaluate(), 2)
  assert_true(surface.mesh.positions == cage.surface(3).mesh.positions)
  // An end of the edge that divides the face.
  let a = h.locations().find(0, 8, 0, "seam")
  let h = h.subdivide([6], (2, 2))
  assert_eq(h.depth, 2)
  assert_true(h.leaves[7].active)
  assert_true(h.evaluate() == cage.refined(2))
  let edited = check_answer(h, a, at(0, 0, 1))
  assert_true(
    Hierarchy::of_json(@json.parse(edited.to_json().stringify())) == edited,
  )
  assert_true(refusal(() => h.subdivide([0], (2, 2)) |> ignore) != "")
  assert_true(refusal(() => h.subdivide([7], (3, 2)) |> ignore) != "")
  let leaves = h.leaves.copy()
  leaves[7] = { ..leaves[7], domain: (10, 0, 0, 16), }
  assert_true(refusal(() => { ..h, leaves, }.layout() |> ignore) != "")
}

///|
test "moves of points that can't be picked or aren't finite are refused" {
  let h = Hierarchy::new(made("box", (1, 1, 1), size=10))
  let (x, y, z) = (at(1, 0, 0), at(0, 1, 0), at(0, 0, 1))
  let large = at(1.7976931348623157e308, 0, 0)
  for
    bad in [
      ([0, 2147483647], [z, x]),
      ([0, 1], [z, at(@double.not_a_number, 0, 0)]),
      ([0, 0], [large, large]),
      ([0, 1], [z]),
    ] {
    assert_true(refusal(() => h.add_deltas(bad.0, bad.1) |> ignore) != "")
  }
  let moved = h.add_deltas([0, 0], [x, y]).evaluate()
  assert_true(moved.points[0] == h.base.points[0] + x + y)
}

///|
test "a damaged refinement is refused in words" {
  let h = Hierarchy::new(grid_of((20, 20, 1), (4, 4, 1)))
    .subdivide([5], (2, 2))
    .extrude_faces([16], at(0, 0, 3))
  let h = h.with_evaluator(h.evaluate().with_creases([], [30], 3))
  let good = h.to_json().stringify()
  assert_true(Hierarchy::of_json(@json.parse(good)) == h)
  let op = h.extrusions[0]
  let bad : Array[Hierarchy] = [
    { ..h, depth: 4, },
    { ..h, depth: 1000000000, },
    { ..h, depth: -1, },
    { ..h, details: [], },
    { ..h, leaves: [], },
    { ..h, leaves: h.leaves.map(l => { ..l, root: l.root + 1000000, }), },
    { ..h, leaves: h.leaves.map(l => { ..l, root: 0, }), },
    { ..h, controls: [], },
    { ..h, controls: h.controls.rev(), },
    { ..h, controls: [(100000, 0)], },
    { ..h, dissolved_edges: [(0, 100000)], },
    { ..h, sharpness: [{ level: 9, edges: [], vertices: [], }], },
    { ..h, extrusions: [{ ..op, level: 9, }], },
    { ..h, extrusions: [{ ..op, first_vertex: 3, }], },
    { ..h, extrusions: [{ ..op, cells: [], }], },
    { ..h, extrusions: [{ ..op, cells: [[100000]], }], },
    { ..h, extrusions: [{ ..op, cells: [[1, 1]], }], },
    { ..h, extrusions: [{ ..op, cells: [[0, 63]], }], },
    { ..h, extrusions: [{ ..op, face_offsets: [op.delta, op.delta], }], },
    {
      ..h,
      extrusions: [{ ..op, details: [{ vertex: -1, delta: op.delta, }], }],
    },
    { ..h, extrusions: Array::make(33, op), },
  ]
  for i, h in bad {
    let why = refusal(() => {
      h.evaluate() |> ignore
      h.layout() |> ignore
    })
    check(why != "", "\{i}")
  }
  for
    pair in [
      ("\"depth\":1", "\"depth\":1.5"),
      ("\"active\":true", "\"active\":1"),
      ("\"controls\":{", "\"controls\":{\"x\":0,"),
      ("\"controls\":{", "\"controls\":{\"99999999999999999999\":0,"),
      ("\"first_vertex\"", "\"last_vertex\""),
      ("\"domain\":[", "\"domain\":[1,"),
      ("\"base\"", "\"quad_cap\":{\"id\":1},\"base\""),
    ] {
    let text = good.replace(old=pair.0, new=pair.1)
    assert_true(text != good)
    let json = @json.parse(text)
    check(refusal(() => Hierarchy::of_json(json) |> ignore) != "", pair.1)
  }
}

///|
test "deleted parts of a face take their triangles away and nothing else" {
  let h = Hierarchy::new(made("box", (2, 2, 2), size=10))
  let divided = h.subdivide([0], (2, 1))
  let leaf = found(divided.leaves.search_by(l => l.active && l.root == 0))
  let removed = divided.delete_faces([leaf])
  let cage = removed.evaluate()
  assert_true(cage == divided.evaluate())
  let layout = removed.layout()
  assert_eq(layout.faces.filter(f => !f.is_empty()).length(), 24)
  let missing = layout.owners.filter(o => o < 0).length()
  assert_eq(missing, 2)
  let a = divided.surface(cage, 1).0.mesh
  let b = removed.surface(cage, 1).0.mesh
  assert_true(a.positions == b.positions)
  assert_eq(a.triangles.length() - b.triangles.length(), missing * 8)
  let all = []
  for id, f in layout.faces {
    if !f.is_empty() {
      all.push(id)
    }
  }
  assert_true(refusal(() => removed.delete_faces(all) |> ignore) != "")
  assert_true(refusal(() => removed.delete_faces([2147483647]) |> ignore) != "")
}

///|
test "a point between joined faces can no longer be picked" {
  let base = Parameters::new("face", segments=(2, 2, 1)).build()
  let center = found(base.points.search(at(0, 0, 0)))
  let seams = base.edges().filter(e => e.0 == center || e.1 == center)
  let h = Hierarchy::new(base).dissolve_edges(seams)
  assert_true(h.control(center) is None)
  let faces = h.layout().faces
  assert_eq(faces.filter(f => !f.is_empty()).length(), 1)
  assert_false(faces.any(f => f.contains(center)))
  assert_true(h.evaluate() == base)
}
