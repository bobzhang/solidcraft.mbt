// Ported from the tests of `crates/feature-forms/src/edit.rs`.

///|
fn at(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn made(
  kind : String,
  segments : (Int32, Int32, Int32),
  size~ : Double = 40.0,
) -> Cage raise FormError {
  { ..Parameters::new(kind), segments, dimensions: (size, size, size), }.build()
}

///|
fn refusal(f : () -> Unit raise FormError) -> String {
  try f() catch {
    FormError(w) => w.replace(old="subdivision: ", new="")
  } noraise {
    _ => ""
  }
}

///|
/// The edges of `cage` whose two ends both pass `on`.
fn edges_where(
  cage : Cage,
  on : (@values.Vec3) -> Bool,
) -> Array[(Int32, Int32)] raise FormError {
  cage.edges().filter(e => on(cage.points[e.0]) && on(cage.points[e.1]))
}

///|
fn points_where(cage : Cage, on : (@values.Vec3) -> Bool) -> Array[Int32] {
  Array::makei(cage.points.length(), i => i).filter(v => on(cage.points[v]))
}

///|
/// The faces by where their points are, each from its smallest point, in order.
fn face_cycles(cage : Cage) -> Array[Array[(Double, Double, Double)]] {
  let out = cage.faces.map(f => {
    let c = f.map(v => {
      let p = cage.points[v]
      (p.x, p.y, p.z)
    })
    let mut first = 0
    for i, p in c {
      if p < c[first] {
        first = i
      }
    }
    Array::makei(c.length(), i => c[(i + first) % c.length()])
  })
  out.sort()
  out
}

///|
fn sorted_creases(cage : Cage) -> Array[(Int64, Double)] {
  let out = cage.edge_creases.map(c => (key(c.a, c.b), c.sharpness))
  out.sort()
  out
}

///|
/// Deleting points as the command does it, with `edges` picked as well.
fn delete_points(
  cage : Cage,
  edges : Array[(Int32, Int32)],
  points : Array[Int32],
) -> Cage raise FormError {
  cage.delete_edges(cage.with_edges_between(edges, points), points).cage
}

///|
/// What refuses to delete `points` that are every corner of a face.
fn enclosed(cage : Cage, points : Array[Int32]) -> String {
  for f in cage.faces {
    if f.all(v => points.contains(v)) {
      return "points \{f[0]}, \{f[1]}, \{f[2]} and \{f[3]} are the corners of one face, so all its edges would go while others at these points stay; pick those other edges too, or one loop at a time"
    }
  }
  ""
}

///|
test "extruding and taking off a face copy the creases to both rims" {
  let cage = made("face", (2, 1, 1))
  let seam = cage.faces[0].filter(v => cage.faces[1].contains(v))
  let cage = cage.with_creases([(seam[0], seam[1])], [seam[0]], 2.75)
  for
    pair in [
      (cage.extrude_faces([0], at(0, 0, 1)).cage, at(0, 0, 1)),
      (cage.unweld([0]).cage, at(0, 0, 0)),
    ] {
    let (edited, shift) = pair
    assert_eq(edited.edge_creases.length(), 2)
    assert_eq(edited.vertex_creases.length(), 2)
    let a = cage.points[seam[0]]
    let b = cage.points[seam[1]]
    for want in [(a, b), (a + shift, b + shift)] {
      assert_true(
        edited.edge_creases.any(c => {
          let p = edited.points[c.a]
          let q = edited.points[c.b]
          c.sharpness == 2.75 && ((p, q) == want || (q, p) == want)
        }),
      )
    }
    assert_true(edited.vertex_creases.all(c => c.sharpness == 2.75))
  }
}

///|
test "welding keeps the sharpest crease" {
  let cage = made("face", (1, 1, 1))
  guard! cage.faces[0] is [a, b, c, d]
  let marked = cage
    .with_creases([(c, d)], [b], 1.0)
    .with_creases([(b, c)], [c], 3.0)
    .with_creases([(d, a)], [], 2.0)
  let { cage: welded, kept, } = marked.weld([b, c])
  assert_eq(welded.faces[0].length(), 3)
  assert_eq(welded.edge_creases.length(), 2)
  let center = (cage.points[b] + cage.points[c]).over(2.0)
  guard! points_where(welded, p => p == center) is [mid]
  assert_true(welded.vertex_creases.contains({ vertex: mid, sharpness: 3.0, }))
  assert_true(
    welded.edge_creases.any(e => {
      (e.a == mid || e.b == mid) && e.sharpness == 1.0
    }),
  )
  assert_true(welded.edge_creases.any(e => e.sharpness == 2.0))
  let (low, high) = if b < c { (b, c) } else { (c, b) }
  assert_eq((kept[low], kept[high]), (mid, -1))
}

///|
test "a region at an opening isn't erased" {
  let cage = made("face", (3, 3, 1))
  assert_true(
    refusal(() => cage.erase_and_fill([0]) |> ignore).contains(
      "existing openings",
    ),
  )
  cage.erase_and_fill([4]) |> ignore
}

///|
test "taking apart at a seam and welding undo each other" {
  let cage = made("box", (1, 1, 1), size=2.0)
  let f = cage.faces[0]
  let seam = Array::makei(4, i => (f[i], f[(i + 1) % 4]))
  let cage = cage.with_creases([seam[0]], [seam[0].0], 2.5)
  let (a, b) = cage.split_seam(seam)
  let (a, b) = (a.cage, b.cage)
  assert_eq(a.faces.length() + b.faces.length(), 6)
  assert_eq(a.points.length() + b.points.length(), 12)
  assert_eq(a.boundary_loops()[0].length(), 4)
  assert_eq(b.boundary_loops()[0].length(), 4)
  let edge = (c : Cage) => {
    let r = c.boundary_loops()[0]
    (r[0], r[1])
  }
  let welded = a.weld_openings(b, edge(a), edge(b))
  assert_eq((welded.points.length(), welded.faces.length()), (8, 6))
  assert_true(welded.boundary_loops().is_empty())
  assert_eq(welded.edge_creases.map(c => c.sharpness), [2.5])
  assert_true(welded.points.all(p => cage.points.contains(p)))
  let both = a.disjoint_union(b)
  assert_eq((both.points.length(), both.faces.length()), (12, 6))
  assert_eq(both.boundary_loops().length(), 2)
  let moved = { ..b, points: b.points.map(p => p + at(0, 0, 0.4)), }
  let shifted = a.weld_openings(moved, edge(a), edge(moved))
  for v in a.boundary_loops()[0] {
    assert_true(
      shifted.points.any(p => p.dist(a.points[v] + at(0, 0, 0.2)) < 1.0e-12),
    )
  }
  assert_true(refusal(() => cage.split_seam([seam[0]]) |> ignore) != "")
  assert_true(refusal(() => a.split_seam(seam) |> ignore) != "")
  assert_true(
    refusal(() => a.weld_openings(b, (@int.MAX_VALUE, 0), edge(b)) |> ignore) !=
    "",
  )
}

///|
test "two sheets with the same corners aren't welded" {
  let cage = made("plane", (1, 1, 1))
  assert_eq(cage.faces.length(), 1)
  let opposite = cage.copy()
  opposite.faces[0].rev_in_place()
  let edge = (cage.faces[0][0], cage.faces[0][1])
  assert_true(
    refusal(() => cage.weld_openings(opposite, edge, edge) |> ignore).contains(
      "identical controls",
    ),
  )
}

///|
test "a loop cut in keeps four-sided faces and shares the sharpness out" {
  let cage = made("box", (1, 1, 1), size=2.0)
  let seed = cage.edges()[0]
  let cage = cage.with_creases([seed], [seed.0], 2.0)
  let (cut, seams) = cage.insert_edge_ring(seed, 0.5)
  assert_eq(seams.length(), 4)
  assert_eq((cut.points.length(), cut.faces.length()), (12, 10))
  assert_true(cut.faces.all(f => f.length() == 4))
  assert_true(cut.points[:8].to_owned() == cage.points)
  assert_eq(cut.edge_creases.map(c => c.sharpness), [2.0, 2.0])
  assert_true(cut.vertex_creases.any(c => c.vertex >= 8 && c.sharpness == 1.0))
  assert_true(cut.boundary_loops().is_empty())
  let nan = @double.not_a_number
  assert_true(refusal(() => cage.insert_edge_ring(seed, nan) |> ignore) != "")
  assert_true(
    refusal(() => cage.insert_edge_ring((@int.MAX_VALUE, 0), 0.5) |> ignore) !=
    "",
  )
}

///|
test "the ways to fill, and an extrusion erased" {
  let cylinder = {
    ..Parameters::new("cylinder"),
    segments: (1, 1, 1),
    dimensions: (10.0, 10.0, 10.0),
    radii: (5.0, 2.0),
  }.build()
  let caps = []
  for id, f in cylinder.faces {
    if f.all(v => cylinder.points[v].z > 4.9) {
      caps.push(id)
    }
  }
  let open = cylinder.delete_faces(caps).cage
  let ring = open.boundary_loops()[0]
  assert_eq(ring.length(), 8)
  let edge = (ring[0], ring[1])
  let star = open.fill_boundaries([edge], Automatic).cage
  let minimal = open.fill_boundaries([edge], Minimal).cage
  assert_eq(star.faces.length(), open.faces.length() + 4)
  assert_eq(minimal.faces.length(), open.faces.length() + 3)
  assert_eq(star.points.length(), open.points.length() + 1)
  assert_true(star.faces.all(f => f.length() == 4))
  assert_true(minimal.faces.all(f => f.length() == 4))
  assert_true(star.boundary_loops().is_empty())
  assert_true(
    refusal(() => open.fill_boundaries([edge], Single) |> ignore) != "",
  )
  let cube = made("box", (1, 1, 1), size=10.0)
  guard! cube.faces.search_by(f => f.all(v => cube.points[v].z < -4.9))
    is Some(bottom)
  let cage = cube.delete_faces([bottom]).cage
  let count = cage.faces.length()
  let raised = cage.extrude_faces([0], at(0, 0, 3)).cage
  let region = [0]
  for i in count..<raised.faces.length() {
    region.push(i)
  }
  let back = raised.erase_and_fill(region).cage
  assert_eq(back.faces.length(), count)
  assert_eq(back.points.length(), cage.points.length())
  assert_eq(back.boundary_loops().length(), 1)
  assert_true(back.points.all(p => cage.points.contains(p)))
}

///|
test "thickening with sharp rims and without" {
  let cage = made("face", (2, 2, 2), size=10.0)
  let sharp = cage.thicken(2.0, true).cage
  let smooth = cage.thicken(2.0, false).cage
  assert_eq((sharp.points.length(), sharp.faces.length()), (18, 16))
  assert_eq(sharp.edge_creases.length(), 16)
  assert_true(sharp.edge_creases.all(c => c.sharpness == 10.0))
  assert_true(sharp.boundary_loops().is_empty())
  assert_eq(sharp.limit_vertices()[0].z, 0.0)
  assert_true(smooth.limit_vertices()[0].z > 0.0)
  let cage = cage.with_creases([cage.edges()[0]], [0], 1.5)
  let thick = cage.thicken(-2.0, false).cage
  assert_eq(thick.edge_creases.map(c => c.sharpness), [1.5, 1.5])
  assert_eq(thick.vertex_creases.length(), 2)
  let mut low = 0.0
  for p in thick.limit_vertices() {
    if p.z < low {
      low = p.z
    }
  }
  assert_eq(low, -2.0)
}

///|
test "a bridge between openings of different sizes" {
  let a = made("face", (1, 1, 1), size=10.0)
  let b = made("face", (2, 2, 2), size=10.0)
  let n = a.points.length()
  for f in a.faces {
    f.rev_in_place()
  }
  a.points.append(b.points.map(p => p + at(0, 0, 4)))
  a.faces.append(b.faces.map(f => f.map(v => v + n)))
  assert_eq(a.boundary_loops().map(l => l.length()), [4, 8])
  assert_true(refusal(() => a.bridge(0, n) |> ignore) != "")
  let bridged = a.bridge(0, n, unequal=true)
  assert_eq(bridged.faces.length(), 11)
  assert_true(bridged.faces.all(f => f.length() == 4))
  assert_true(bridged.boundary_loops().is_empty())
  assert_true(!bridged.surface(2).mesh.triangles.is_empty())
}

///|
test "each edit leaves a surface, and its source as it was" {
  let c = made("box", (1, 1, 1))
  let raised = c.extrude_faces([0], at(0, 0, 5)).cage
  assert_eq(raised.faces.length(), 10)
  assert_true(raised.boundary_loops().is_empty())
  let hole = c.delete_faces([0]).cage
  assert_eq(hole.boundary_loops().length(), 1)
  let filled = hole.fill_hole(hole.boundary_loops()[0][0]).cage
  assert_true(filled.boundary_loops().is_empty())
  let first = c.edges()[0]
  let dissolved = c.dissolve_edge(first.0, first.1).cage
  assert_eq(dissolved.faces.length(), 5)
  assert_true(dissolved.faces.any(f => f.length() == 6))
  assert_true(!dissolved.surface(2).mesh.triangles.is_empty())
  let detached = c.unweld([0]).cage
  let rings = detached.boundary_loops()
  assert_eq(rings.length(), 2)
  let joined = detached.bridge(rings[0][0], rings[1][0])
  assert_true(joined.boundary_loops().is_empty())
  let plane = made("face", (1, 1, 1))
  let thick = plane.thicken(2.0, false).cage
  assert_eq(thick.faces.length(), 6)
  assert_true(thick.boundary_loops().is_empty())
  let pulled = plane.extrude_edges([plane.edges()[0]], at(0, 0, 5)).cage
  assert_eq(pulled.faces.length(), 2)
  assert_eq(c.faces.length(), 6)
  assert_true(
    refusal(() => c.extrude_faces([999], at(0, 0, 1)) |> ignore) != "",
  )
}

///|
test "without its middle loop, or the loop's points, a box is a plain one" {
  let source = made("box", (2, 1, 1))
  assert_eq((source.points.length(), source.faces.length()), (12, 10))
  let middle = edges_where(source, p => p.x == 0.0)
  assert_eq(middle.length(), 4)
  let result = source.delete_edges(middle, []).cage
  assert_eq((result.points.length(), result.faces.length()), (8, 6))
  assert_true(result.faces.all(f => f.length() == 4))
  assert_true(result.points == source.points.filter(p => p.x != 0.0))
  assert_eq(face_cycles(result), face_cycles(made("box", (1, 1, 1))))
  let points = points_where(source, p => p.x == 0.0)
  assert_eq(source.with_edges_between([], points), middle)
  assert_true(delete_points(source, [], points) == result)
  assert_true(delete_points(source, middle, points) == result)
  // One end by its points and the edges that lead away from them: the box becomes shorter.
  let end = points_where(source, p => p.x == -20.0)
  let away = source.edges().filter(e => end.contains(e.0) != end.contains(e.1))
  assert_eq((end.length(), away.length()), (4, 4))
  let shorter = delete_points(source, away, end)
  assert_true(shorter.points == source.points.filter(p => p.x != -20.0))
  assert_eq(shorter.faces.length(), 6)
  assert_true(shorter.boundary_loops().is_empty())
  assert_eq(
    refusal(() => delete_points(source, [], end) |> ignore),
    enclosed(source, end),
  )
}

///|
test "deleting a loop that was cut in gives the cage back" {
  let plain = {
    ..Parameters::new("box"),
    segments: (2, 2, 1),
    dimensions: (30.0, 20.0, 10.0),
  }.build()
  let seed = plain.edges()[0]
  let far = plain
    .edges()
    .filter(e => ![e.0, e.1].any(v => v == seed.0 || v == seed.1))[0]
  let source = plain
    .with_creases([seed], [seed.0], 2.5)
    .with_creases([far], [], 1.0)
  for fraction in [0.3, 0.5] {
    let (cut, seams) = source.insert_edge_ring(seed, fraction)
    assert_true(cut.points.length() > source.points.length())
    assert_true(cut.vertex_creases.length() > 1)
    let added = Array::makei(cut.points.length() - source.points.length(), i => {
      i + source.points.length()
    })
    for
      back in [cut.delete_edges(seams, []).cage, delete_points(cut, [], added)] {
      assert_true(back.points == source.points)
      assert_eq(face_cycles(back), face_cycles(source))
      assert_eq(sorted_creases(back), sorted_creases(source))
      assert_true(back.vertex_creases == source.vertex_creases)
    }
  }
}

///|
test "an open strip takes its rim points with it" {
  let strip = made("face", (2, 1, 1))
  assert_eq((strip.points.length(), strip.faces.length()), (6, 2))
  let seam = edges_where(strip, p => p.x == 0.0)
  assert_eq(seam.length(), 1)
  let result = strip.delete_edges(seam, []).cage
  assert_eq((result.points.length(), result.faces.length()), (4, 1))
  assert_true(result.points == strip.points.filter(p => p.x != 0.0))
  assert_eq(result.boundary_loops()[0].length(), 4)
  // Every inner edge of a 2 × 2 plane: the point in the middle goes with its last edge.
  let plane = made("face", (2, 2, 1))
  let rim = plane.boundary_loops().flatten()
  let centre = Array::makei(plane.points.length(), i => i).filter(v => {
      !rim.contains(v)
    })[0]
  let spokes = plane.edges().filter(e => e.0 == centre || e.1 == centre)
  let result = plane.delete_edges(spokes, []).cage
  assert_eq(face_cycles(result), face_cycles(made("face", (1, 1, 1))))
  let points = spokes.map(e => [e.0, e.1]).flatten()
  points.sort()
  points.dedup()
  assert_true(delete_points(plane, [], points) == result)
}

///|
test "a joined edge keeps the larger sharpness of its halves" {
  let source = made("box", (2, 1, 1))
  let id = (cage : Cage, p) => points_where(cage, q => q == p)[0]
  let a = id(source, at(-20, -20, 20))
  let m = id(source, at(0, -20, 20))
  let b = id(source, at(20, -20, 20))
  let c = id(source, at(-20, 20, -20))
  let n = id(source, at(0, 20, -20))
  let d = id(source, at(20, 20, -20))
  let marked = source
    .with_creases([(a, m)], [a], 1.5)
    .with_creases([(m, b)], [m], 3.0)
    .with_creases([(n, d)], [], 2.0)
    .with_creases([(c, n)], [], 0.0)
  let result = marked.delete_edges(edges_where(source, p => p.x == 0.0), []).cage
  let to = v => id(result, source.points[v])
  let expected = [(key(to(a), to(b)), 3.0), (key(to(c), to(d)), 2.0)]
  expected.sort()
  assert_eq(sorted_creases(result), expected)
  assert_true(result.vertex_creases == [{ vertex: to(a), sharpness: 1.5, }])
}

///|
test "what would not leave four-sided faces is refused" {
  let plane = made("face", (3, 3, 1))
  let rim = plane.boundary_loops().flatten()
  let on = v => rim.contains(v)
  let inner = plane.edges().filter(e => !on(e.0) && !on(e.1))[0]
  let outer = plane.edges().filter(e => on(e.0) && on(e.1))[0]
  let refused = (
    cage : Cage,
    edges : Array[(Int32, Int32)],
    points : Array[Int32],
  ) => refusal(() => cage.delete_edges(edges, points) |> ignore)
  assert_eq(refused(plane, [], []), "select edges or points to delete")
  // A triangle that the deletion does not touch stays as it is.
  let beside = made("box", (2, 1, 1))
  let middle = edges_where(beside, p => p.x == 0.0)
  let n = beside.points.length()
  beside.points.append([at(500, 0, 0), at(510, 0, 0), at(500, 10, 0)])
  beside.faces.push([n, n + 1, n + 2])
  let left = beside.delete_edges(middle, []).cage
  assert_eq(left.faces.length(), 7)
  assert_eq(left.faces.filter(f => f.length() == 3).length(), 1)
  let bad : Array[(Array[(Int32, Int32)], Array[Int32])] = [
    ([(@int.MAX_VALUE, 0)], []),
    ([(inner.0, inner.0)], []),
    ([inner, (inner.1, inner.0)], []),
    ([], [plane.points.length()]),
    ([], [inner.0, inner.0]),
  ]
  for pair in bad {
    assert_eq(
      refused(plane, pair.0, pair.1),
      "select distinct existing cage edges and points",
    )
  }
  let open = "edge \{outer.0}-\{outer.1} is on the Form's open boundary and has no second face to merge with; delete its face with Delete Faces"
  assert_eq(refused(plane, [outer], []), open)
  assert_eq(refused(plane, [outer], [outer.0, outer.1]), open)
  // Between two points with four edges each: both stay, and the two quads become a hexagon.
  assert_true(
    refused(plane, [inner], []).has_prefix(
      "this would leave a face with 6 sides at points ",
    ),
  )
  let keeps = (v, k) => {
    "point \{v} would keep \{k} of its edges; a point can go only when two or none stay"
  }
  assert_eq(refused(plane, [], [inner.0]), keeps(inner.0, 4))
  assert_eq(refused(plane, [inner], [inner.0, inner.1]), keeps(inner.0, 3))
  // A corner point of a sheet, by hand; a ridge of a box, whose ends are corners with three edges.
  let quad = Cage::new([at(0, 0, 0), at(1, 0, 0), at(1, 1, 0), at(0, 1, 0)], [
    [0, 1, 2, 3],
  ])
  assert_eq(
    refused(quad, [], [0]),
    "this would leave a face with 3 sides at points 1, 2 and 3; every changed face must end with four sides",
  )
  assert_true(
    refusal(() => delete_points(quad, [], [0, 1, 2, 3]) |> ignore).has_prefix(
      "edge 0-1 is on the Form's open boundary ",
    ),
  )
  let centre = Array::makei(plane.points.length(), i => i).filter(v => !on(v))
  assert_eq(refused(plane, [], centre), keeps(centre[0], 4))
  let boxed = Parameters::new("box").build()
  let ridge = edges_where(boxed, p => p.y == -20.0 && p.z == 20.0)
  assert_eq(ridge.length(), 2)
  assert_true(
    refused(boxed, ridge, []).has_prefix(
      "this would leave a face with 3 sides at points ",
    ),
  )
  // Only the middle loop of the box stays: the face on each side of it would have no corner.
  let only = boxed
    .edges()
    .filter(e => !(boxed.points[e.0].x == 0.0 && boxed.points[e.1].x == 0.0))
  assert_true(
    refused(boxed, only, []).has_prefix(
      "this would leave a face with 0 sides at points ",
    ),
  )
  assert_eq(
    named(Array::makei(10, i => i)),
    "points 0, 1, 2, 3, 4, 5, 6, 7 and 2 more",
  )
  // The edges between the eight outer faces: they would join into a ring round the middle one.
  let spokes = plane.edges().filter(e => on(e.0) != on(e.1))
  assert_eq(spokes.length(), 8)
  assert_eq(
    refused(plane, spokes, []),
    "the faces joined across these edges would surround another face or an opening; delete fewer edges",
  )
  // Seven faces of a 4 × 4 plane joined in a chain whose ends touch only at one corner.
  let wide = made("face", (4, 4, 1))
  let line = (of : (@values.Vec3) -> Double) => {
    let l = wide.points.map(of)
    l.sort()
    l.dedup()
    l
  }
  let xs = line(p => p.x)
  let ys = line(p => p.y)
  let id = (i : Int32, j : Int32) => {
    points_where(wide, p => p.x == xs[i] && p.y == ys[j])[0]
  }
  let chain = [
    (id(1, 1), id(2, 1)),
    (id(2, 0), id(2, 1)),
    (id(3, 0), id(3, 1)),
    (id(3, 1), id(4, 1)),
    (id(3, 2), id(4, 2)),
    (id(3, 2), id(3, 3)),
  ]
  assert_eq(
    refused(wide, chain, []),
    "the faces joined across these edges would meet at point \{id(2, 2)} without a shared edge; delete fewer edges",
  )
  // Two neighbouring loops by their points: the edges between them would go too.
  for kind in ["box", "face"] {
    let two = made(kind, (3, 1, 1))
    let columns = two.points.map(p => p.x)
    columns.sort()
    columns.dedup()
    let both = points_where(two, p => p.x == columns[1] || p.x == columns[2])
    assert_eq(
      refusal(() => delete_points(two, [], both) |> ignore),
      enclosed(two, both),
    )
  }
  // Three of the four inner edges of a 2 × 2 plane: the fourth would end inside the joined face.
  let small = made("face", (2, 2, 1))
  let rim = small.boundary_loops().flatten()
  let spokes = small
    .edges()
    .filter(e => !rim.contains(e.0) || !rim.contains(e.1))
  guard! spokes.pop() is Some(last)
  assert_eq(
    refused(small, spokes, []),
    "edge \{last.0}-\{last.1} would be left inside the merged face; delete it as well, or fewer edges",
  )
  // One edge of a plain box: its ends keep two edges each and go, so the faces beside them lose a corner.
  let cube = made("box", (1, 1, 1))
  let edges = cube.edges()
  assert_true(
    refused(cube, [edges[0]], []).has_prefix(
      "this would leave a face with 3 sides at points ",
    ),
  )
  assert_eq(
    refused(cube, edges, []),
    "deleting every edge of a closed piece would leave its merged face without a boundary",
  )
}

///|
test "rings and openings stay open" {
  // Three rings of a torus are still a torus; with two, both spans would use the same points.
  let torus = made("torus", (1, 1, 1))
  assert_eq((torus.points.length(), torus.faces.length()), (16, 16))
  let ring = (x : Double) => {
    edges_where(torus, p => p.y.abs() < 1.0e-9 && p.x * x > 0.0)
  }
  let one = torus.delete_edges(ring(1.0), []).cage
  assert_eq((one.points.length(), one.faces.length()), (12, 12))
  let both = ring(1.0)
  both.append(ring(-1.0))
  let why = refusal(() => torus.delete_edges(both, []) |> ignore)
  assert_true(why.has_prefix("points "))
  assert_true(
    why.has_suffix(
      " would be joined by two separate edges; keep at least one more loop between them",
    ),
  )
  // A sheet with the opening 0-1-2-3. Without points 1 and 3 both its sides would be one edge 0-2,
  // a valid cage in which the opening is gone.
  let sheet = Cage::new(
    [
      at(-2, 0, 0),
      at(0, 1, 0),
      at(2, 0, 0),
      at(0, -1, 0),
      at(3, 4, 0),
      at(0, 4, 0),
      at(-3, 4, 0),
      at(3, -4, 0),
      at(0, -4, 0),
      at(-3, -4, 0),
      at(6, 0, 0),
      at(-6, 0, 0),
    ],
    [
      [0, 1, 5, 6],
      [1, 2, 4, 5],
      [2, 3, 8, 7],
      [3, 0, 9, 8],
      [2, 7, 10, 4],
      [0, 6, 11, 9],
    ],
  )
  assert_eq(sheet.boundary_loops().length(), 2)
  assert_eq(
    refusal(() => sheet.delete_edges([(1, 5), (3, 8)], []) |> ignore),
    "points 0 and 2 would be joined by two separate edges; keep at least one more loop between them",
  )
  assert_eq(sheet.delete_edges([(1, 5)], []).cage.boundary_loops().length(), 2)
}
