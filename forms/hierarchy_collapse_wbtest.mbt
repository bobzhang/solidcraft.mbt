// Ported from the tests of `crates/feature-forms/src/lib.rs` and `smooth.rs`.

///|
/// One face split in two, and the right half in two again.
fn split_plane() -> Hierarchy raise {
  Hierarchy::new(primitive("plane", 8.0, 1))
  .subdivide([0], (2, 1))
  .subdivide([2], (2, 1))
}

///|
test "a side collapses only where both its ends are of one free face" {
  let base = Hierarchy::new(primitive("plane", 8.0, 1))
  let plane = split_plane()
  let layout = plane.layout()
  let face = layout.faces[1]
  let (a, b, c, d) = (face[0], face[1], face[2], face[3])
  let made = plane.collapse_side(d, a)
  assert_true(plane.collapse_side(a, d).collapse == made.collapse)
  guard! made.collapse is Some(site)
  assert_eq((site.face, site.neighbor), (1, 3))
  assert_eq(site.boundary, [site.point, b, c])
  assert_eq(site.parameters, [(0.0, 0.5), (0.5, 0.0), (0.5, 1.0)])
  assert_true(layout.faces.all(f => !f.contains(site.point)))
  for pair in [(b, c), (a, 100000), (a, a), (a, c)] {
    assert_true(
      refusal(() => plane.collapse_side(pair.0, pair.1) |> ignore) != "",
    )
  }
  let across = base.subdivide([0], (2, 1)).subdivide([2], (1, 2))
  assert_true(refusal(() => across.collapse_side(a, d) |> ignore) != "")
}

///|
test "a collapsed side leaves the cage alone and is saved" {
  let source = split_plane()
  let raw = source.layout()
  let (a, b) = (raw.faces[1][3], raw.faces[1][0])
  let made = source.collapse_side(a, b)
  guard! made.collapse is Some(site)
  let layout = made.layout()
  assert_eq(layout.faces[1], site.boundary)
  assert_eq(layout.faces[3], raw.faces[3])
  let cage = made.evaluate()
  assert_true(cage.points == source.evaluate().points)
  assert_true(made.control(site.point) is Some(_))
  assert_true(!editable(Some(made), a) && !editable(Some(made), b))
  let (surface, logical) = made.surface(cage, 1)
  let edges = surface.boundaries.map(b => b.0)
  assert_true(edges.all(e => e.0 != a && e.1 != a && e.0 != b && e.1 != b))
  for e in site.diagonals() {
    assert_true(edges.contains(e) && layout.path(e.0, e.1) is None)
  }
  assert_eq(logical.faces[1], site.boundary)
  assert_true(
    !surface.mesh.tri_face.contains(1) && surface.mesh.tri_face.contains(3),
  )
  let x = @values.vec3(1, 0, 0)
  assert_true(
    refusal(() => made.add_deltas([a, b], [x, x]) |> ignore).contains(
      "collapsed endpoint",
    ),
  )
  let saved = made.to_json()
  let again = Hierarchy::of_json(@json.parse(saved.stringify()))
  assert_true(
    again.collapse == made.collapse && again.controls == made.controls,
  )
  assert_eq(again.layout().faces, layout.faces)
  // What it says has to be so.
  for
    forged in [
      { ..site, neighbor: 1, },
      { ..site, point: a, },
      { ..site, face: 3, },
      { ..site, endpoints: (site.endpoints.1, site.endpoints.0), },
    ] {
    assert_true(
      refusal(() => { ..made, collapse: Some(forged), }.layout() |> ignore) !=
      "",
    )
  }
  assert_true(refusal(() => made.materialize() |> ignore).contains("Collapse"))
  assert_true(
    refusal(() => {
      made.dissolve_edges([(site.boundary[1], site.boundary[2])]) |> ignore
    }) !=
    "",
  )
}

///|
test "damaged collapsed sides and detached leaves are refused" {
  let source = split_plane()
  let face = source.layout().faces[1]
  let text = source.collapse_side(face[3], face[0]).to_json().stringify()
  for
    change in [
      ("\"endpoints\":[", "\"endpoints\":[1,"),
      ("\"parameters\":[[0,", "\"parameters\":[[\"0\","),
      ("\"retained_neighbor\":3", "\"retained_neighbor\":-3"),
      ("\"retained_neighbor\":3", "\"other\":3"),
      ("\"site\":", "\"sites\":"),
    ] {
    assert_true(text.contains(change.0))
    let json = @json.parse(text.replace(old=change.0, new=change.1))
    assert_true(refusal(() => Hierarchy::of_json(json) |> ignore) != "")
  }
  for ids in [[1], [0, 0], [100], [-1]] {
    let bad = { ..source, detached_leaves: ids, }
    assert_true(refusal(() => bad.layout() |> ignore) != "")
  }
}

///|
test "the corners of a collapsed side stay when a Form is smoothed" {
  let free = split_plane()
  let face = free.layout().faces[1]
  let made = free.collapse_side(face[3], face[0])
  guard! made.collapse is Some(site)
  let cage = made.evaluate()
  let slide = (cage.points[face[3]] - cage.points[site.point]).scale(0.4)
  let open = { ..made, collapse: None, }
  for entry in [(open, true), (made, false)] {
    let slid = entry.0.add_deltas([site.point], [slide])
    let cage = slid.evaluate()
    let moved = slid.smooth(
      cage,
      cage.points,
      site.boundary.map(id => (id, 1.0)),
      Smooth,
      1.0,
      1,
    )
    assert_eq(!moved.is_empty(), entry.1)
  }
}

///|
test "a box that is refined at one end comes apart along the rim of that" {
  let source = Hierarchy::new(primitive("box", 10.0, 1)).subdivide([0], (2, 2))
  let layout = source.layout()
  let seam = []
  let uses = edge_uses(
    layout.faces.mapi((id, face) => {
      if source.leaves[id].root == 0 {
        face
      } else {
        []
      }
    }),
  )
  for k, row in uses {
    if row.length() == 1 {
      seam.push(ends(k))
    }
  }
  assert_eq(seam.length(), 8)
  assert_true(
    refusal(() => source.split_seam(seam[:7].to_owned()) |> ignore) != "",
  )
  let (a, b, rim) = source.split_seam(seam)
  assert_eq(rim.length(), 8)
  let seen = []
  for i, half in [a, b] {
    assert_true(half.evaluate().points == source.evaluate().points)
    let kept = half.layout()
    for id, face in kept.faces {
      if !face.is_empty() {
        assert_true(!seen.contains(id))
        seen.push(id)
        assert_eq(face, layout.faces[id])
      }
    }
    for pair in rim {
      let side = if i == 0 { pair.0 } else { pair.1 }
      assert_true(kept.path(side.edge.0, side.edge.1) is Some(_))
      let face = kept.faces[side.owner]
      let at = face.search(side.edge.0).unwrap()
      assert_eq(face[(at + 1) % face.length()], side.edge.1)
    }
    let edge = rim[0].0.edge
    assert_true(
      refusal(() => half.restore_deleted_holes([edge], [], false) |> ignore).contains(
        "detached by Unweld",
      ),
    )
    let again = Hierarchy::of_json(@json.parse(half.to_json().stringify()))
    assert_eq(again.detached_leaves, half.detached_leaves)
    assert_eq(again.layout().faces, kept.faces)
    let owner = (if i == 0 { rim[0].0 } else { rim[0].1 }).owner
    assert_true(
      refusal(() => { ..half, detached_leaves: [owner], }.layout() |> ignore) !=
      "",
    )
  }
  assert_eq(seen.length(), layout.faces.filter(f => !f.is_empty()).length())
}
