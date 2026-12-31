// Ported from the tests of `crates/feature-forms/src/lib.rs` and
// `crates/engine/src/cmd/forms_prototype.rs`.

///|
test "a loop is asked for along the edge the way it is given" {
  let h = Hierarchy::new(grid_of((40, 40, 40), (1, 1, 1))).split_at([
    { parent: 0, axis: 1, coordinate: 3, },
  ])
  guard h.sided_leaves().iter().find_first(leaf => leaf.id == 1) is Some(leaf) else {
    fail("no leaf")
  }
  let segment = leaf.sides[3][0]
  assert_true((segment.uv.0.1, segment.uv.1.1) == (0, 3))
  let edge = segment.edge
  let forward = h.aligned_loop(edge, 1.0 / 3.0)
  let reversed = h.aligned_loop((edge.1, edge.0), 2.0 / 3.0)
  assert_true(forward.cuts == [{ parent: 1, axis: 1, coordinate: 1, }])
  assert_true(forward.cuts == reversed.cuts)
  assert_true(h.split_at(forward.cuts) == h.split_at(reversed.cuts))
  // An odd extent has no middle on the grid.
  assert_true(refusal(() => h.aligned_loop_from_leaf(1, 1) |> ignore) != "")
}

///|
test "a loop at a quarter goes round a box refined on one side" {
  let cage = Parameters::new("box", segments=(1, 1, 1)).build()
  let h = Hierarchy::new(cage).subdivide([0], (2, 2))
  let c = h.leaf_corners()[4]
  let plan = h.aligned_loop((c[0], c[1]), 0.25)
  let reversed = h.aligned_loop((c[1], c[0]), 0.75)
  let cuts = (l : Array[LeafCut]) => {
    let l = l.copy()
    l.sort_by((a, b) => a.parent.compare(b.parent))
    l.map(c => (c.parent, c.axis, c.coordinate))
  }
  let expected = [(1, 0, 4), (3, 1, 4), (4, 0, 4), (6, 0, 4), (8, 0, 4)]
  assert_eq(cuts(plan.cuts), expected)
  assert_eq(cuts(reversed.cuts), expected)
  assert_true(plan.points.all(p => p.existing is None))
  assert_eq(plan.points.length(), 5)
  let after = h.split_at(plan.cuts)
  assert_true(after == h.split_at(reversed.cuts))
  assert_eq(after.leaves.iter().filter(leaf => leaf.active).count(), 14)
  assert_true(after.evaluate() == h.evaluate().refined(1))
  // Five points with two edges of the loop each.
  let ids = after.loop_vertices(plan.points)
  ids.sort()
  ids.dedup()
  assert_eq(ids.length(), 5)
  let degree = Array::make(5, 0)
  for p in after.layout().paths {
    let (a, b) = ends(p.0)
    if ids.search(a) is Some(i) && ids.search(b) is Some(j) {
      degree[i] += 1
      degree[j] += 1
    }
  }
  assert_eq(degree, [2, 2, 2, 2, 2])
}

///|
test "a loop ends at a deleted face and leaves the others as they are" {
  let h = Hierarchy::new(grid_of((16, 4, 1), (4, 1, 1)))
    .subdivide([3], (2, 2))
    .delete_faces([1])
  let c = h.leaf_corners()[0]
  let seed = (c[3], c[0])
  let plan = h.aligned_loop(seed, 0.5)
  assert_true(plan.cuts == [{ parent: 0, axis: 1, coordinate: 8, }])
  let after = h.split_at(plan.cuts)
  for i in 1..<h.leaves.length() {
    assert_true(after.leaves[i] == h.leaves[i])
  }
  assert_true(after.evaluate() == h.evaluate())
  assert_eq(
    after.leaves.iter().filter(leaf => leaf.root >= 2).count(),
    h.leaves.iter().filter(leaf => leaf.root >= 2).count(),
  )
  assert_true(
    refusal(() => h.aligned_loop(seed, 1.0 / 32.0) |> ignore).contains(
      "in steps of 1/16",
    ),
  )
  assert_true(
    refusal(() => {
      h.split_at([
        { parent: 0, axis: 1, coordinate: 8, },
        { parent: 0, axis: 1, coordinate: 4, },
      ])
      |> ignore
    }) !=
    "",
  )
}

///|
/// Refined twice all over, with a point moved at each level.
fn nested(kind : String) -> Form raise {
  let form = Form::new(
    Definition::of(
      Parameters::new(kind, dimensions=(10, 10, 10), segments=(1, 1, 1)),
    ),
    levels=0,
  )
  for level in 1..<3 {
    let faces = []
    for id, face in form.logical.faces {
      if !face.is_empty() {
        faces.push(id)
      }
    }
    form.refine(faces, (2, 2))
    let controls = form.hierarchy().controls
    let vertex = found(
      controls.iter().find_first(c => c.1 == level).map(c => c.0),
    )
    form.set_points([vertex], [
      form.points()[vertex] +
      @values.vec3(0.03, -0.02, 0.04).scale(level.to_double()),
    ])
    if level == 1 {
      form.use_tool(Crease(0.3), Picked::new(vertices=[0]))
    }
  }
  form
}

///|
fn first_edge(form : Form) -> (Int32, Int32) raise {
  guard form.logical.faces.iter().find_first(f => !f.is_empty())
    is Some([a, b, ..]) else {
    fail("no face")
  }
  (a, b)
}

///|
test "a loop on a refined Form keeps every edit made before" {
  for kind in ["box", "face"] {
    for fraction in [0.3, 0.5, 0.7] {
      let form = nested(kind)
      let seed = first_edge(form)
      let before = form.definition()
      guard before.hierarchy is Some(old) else { fail("not refined") }
      let steps = form.history().0
      let ends_of = form.insert_loop(seed, fraction)
      assert_false(ends_of.is_empty())
      let after = form.definition()
      guard after.hierarchy is Some(h) else { fail("not refined") }
      assert_eq(form.history().0, steps + 1)
      assert_true(h.base == old.base)
      assert_true(h.sharpness == old.sharpness)
      assert_true(old.controls.all(c => h.controls.contains(c)))
      for level, details in old.details {
        assert_true(details.all(d => h.details[level].contains(d)))
      }
      for id, leaf in old.leaves {
        let now = h.leaves[id]
        assert_true(now.root == leaf.root && now.domain == leaf.domain)
        assert_true(leaf.active || !now.active)
      }
      form.step_history(false)
      assert_true(form.definition() == before)
      form.step_history(true)
      assert_true(form.definition() == after)
      assert_true(Definition::of_json(after.to_json()) == after)
    }
  }
}

///|
test "a loop is the same from either end of its edge" {
  for kind in ["box", "face"] {
    let one = nested(kind)
    let other = nested(kind)
    let (a, b) = first_edge(one)
    ignore(one.insert_loop((a, b), 0.3))
    ignore(other.insert_loop((b, a), 0.7))
    assert_true(one.hierarchy().leaves == other.hierarchy().leaves)
    for i, p in one.points() {
      assert_true(p.dist(other.points()[i]) < 1.0e-8)
    }
  }
}

///|
test "where faces of other sizes meet, a loop is only cut on their grid" {
  for symmetric in [false, true] {
    let form = Form::new(
      Definition::of(Parameters::new("box", segments=(1, 1, 1))),
      levels=0,
    )
    if symmetric {
      form.set_symmetry(Some(0))
    }
    form.refine([0], (2, 2))
    guard form.logical.faces.iter().find_first(f => f.length() > 4)
      is Some([a, b, ..]) else {
      fail("no face beside finer ones")
    }
    let before = form.definition()
    let history = form.history()
    assert_true(
      refusal(() => form.insert_loop((a, b), 0.3) |> ignore).contains(
        "can only cut this edge in steps of 1/",
      ),
    )
    for q in [((99999, 99998), 0.5), ((a, b), 0.0), ((a, b), 1.0)] {
      assert_true(refusal(() => form.insert_loop(q.0, q.1) |> ignore) != "")
    }
    assert_true(form.definition() == before)
    assert_true(form.history() == history)
    if symmetric {
      guard before.symmetry is Some(symmetry) else { fail("no symmetry") }
      let mut met = 0
      for k in sorted_keys(edge_uses(form.logical.faces)) {
        let edge = ends(k)
        if symmetry.partners[edge.0] == edge.1 {
          met += 1
          assert_true(
            refusal(() => form.insert_loop(edge, 0.25) |> ignore).contains(
              "crosses the mirror plane",
            ),
          )
          ignore(form.insert_loop(edge, 0.5))
          form.step_history(false)
        }
      }
      assert_true(met > 0)
    } else {
      for step in 1..<8 {
        ignore(form.insert_loop((a, b), step.to_double() / 8.0))
        form.step_history(false)
      }
    }
  }
}

///|
test "loops and points past the limits change nothing" {
  let points = []
  for x in 0..<257 {
    points.push(@values.vec3(x.to_double(), 0, 0))
    points.push(@values.vec3(x.to_double(), 1, 0))
  }
  let strip = Cage::new(
    points,
    Array::makei(256, x => [2 * x, 2 * x + 2, 2 * x + 3, 2 * x + 1]),
  )
  let plain = Definition::of(Parameters::new("face", segments=(1, 1, 1)))
  let form = Form::new(
    { ..plain, cage: strip, hierarchy: Some(Hierarchy::new(strip)), },
    levels=0,
  )
  assert_true(
    refusal(() => form.insert_loop((0, 1), 0.5) |> ignore).contains(
      "256 unique",
    ),
  )
  assert_true(
    refusal(() => form.insert_points(Array::make(33, ((0, 1), 0.5))) |> ignore).contains(
      "2..32",
    ),
  )
  assert_true(form.history() == (0, 0))
  let form = Form::new(plain, levels=0)
  form.refine([0], (16, 16))
  let seed = first_edge(form)
  assert_true(
    refusal(() => form.insert_loop(seed, 0.5) |> ignore).contains(
      "depth budget",
    ),
  )
  assert_true(form.history() == (1, 0))
}
