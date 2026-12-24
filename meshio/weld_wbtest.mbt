///|
let tetrahedron : Array[@mesh.Triangle] = [
  (0, 2, 1),
  (0, 1, 3),
  (1, 2, 3),
  (2, 0, 3),
]

///|
fn sides_of(t : @mesh.Triangle) -> Array[(UInt32, UInt32)] {
  [(t.0, t.1), (t.1, t.2), (t.2, t.0)]
}

///|
fn side_uses(tris : Array[@mesh.Triangle]) -> Map[(UInt32, UInt32), Int32] {
  let uses = Map([])
  for t in tris {
    for side in sides_of(t) {
      uses[side] = uses.get(side).unwrap_or(0) + 1
    }
  }
  uses
}

///|
/// Every side used once each way.
fn is_manifold(tris : Array[@mesh.Triangle]) -> Bool {
  let uses = side_uses(tris)
  for side, n in uses {
    if n != 1 || uses.get((side.1, side.0)) != Some(1) {
      return false
    }
  }
  true
}

///|
/// The weld as it was before the open-side vertices were binned on a grid: every
/// open side looks at every open-side vertex. The reference the grid's result
/// must equal.
fn weld_all_pairs(
  positions : Array[@values.Vec3],
  triangles : Array[@mesh.Triangle],
  tags : Array[UInt32],
  eps : Double,
) -> Welded {
  let verts : Array[@values.Vec3] = []
  let remap = []
  for p in positions {
    // The original looks in a grid cell by cell; with vertices this far apart
    // for their distance at most one can match.
    let mut found = None
    for i, q in verts {
      if distance(q, p) <= eps {
        found = Some(i)
        break
      }
    }
    match found {
      Some(i) => remap.push(i.reinterpret_as_uint())
      None => {
        remap.push(verts.length().reinterpret_as_uint())
        verts.push(p)
      }
    }
  }
  let tris = []
  let kept_tags = []
  for k, t in triangles {
    let name = (i : UInt32) => remap[i.reinterpret_as_int()]
    let (a, b, c) = (name(t.0), name(t.1), name(t.2))
    if a != b && b != c && c != a {
      tris.push((a, b, c))
      kept_tags.push(tags[k])
    }
  }
  let mut kept = cancel_folds(tris, kept_tags)
  for _ in 0..<8 {
    let half = side_uses(kept.0)
    let open = []
    for side, _ in half {
      if !half.contains((side.1, side.0)) {
        open.push(side)
      }
    }
    let candidates = []
    for side in open {
      candidates.append([side.0, side.1])
    }
    candidates.sort()
    candidates.dedup()
    let splits : Map[(UInt32, UInt32), Array[UInt32]] = Map([])
    for side in open {
      let pa = verts[side.0.reinterpret_as_int()]
      let d = verts[side.1.reinterpret_as_int()] - pa
      let l2 = dot(d, d)
      if !(l2 > 0.0) {
        continue
      }
      let on = []
      for v in candidates {
        if v != side.0 && v != side.1 {
          let p = verts[v.reinterpret_as_int()]
          let t = dot(p - pa, d) / l2
          if t > 1.0e-9 &&
            t < 1.0 - 1.0e-9 &&
            distance(pa + d.scale(t), p) <= eps * 4.0 {
            on.push((t, v))
          }
        }
      }
      if !on.is_empty() {
        on.sort()
        splits[side] = on.map(at => at.1)
      }
    }
    if splits.is_empty() {
      break
    }
    let next = []
    let next_tags = []
    for k, t in kept.0 {
      let tag = kept.1[k]
      let (a, b, c) = t
      let mut split = false
      for turned in [(a, b, c), (b, c, a), (c, a, b)] {
        let (from, to, apex) = turned
        guard splits.get((from, to)) is Some(on) else { continue }
        let mut prev = from
        for v in [..on, to] {
          if prev != v && v != apex && apex != prev {
            next.push((prev, v, apex))
            next_tags.push(tag)
          }
          prev = v
        }
        split = true
        break
      }
      if !split {
        next.push(t)
        next_tags.push(tag)
      }
    }
    kept = (next, next_tags)
  }
  let (triangles, tags) = cancel_folds(kept.0, kept.1)
  { positions: verts, triangles, tags, lines: [], }
}

///|
/// The grid search of the T-junctions splits as the all-pairs search did, in the
/// same order: on a cube whose six faces are meshed apart at six resolutions
/// (every edge of the cube a row of T-junctions, split over several passes),
/// with every vertex moved by a fraction of the weld distance and a few broken
/// triangles. (The original also welds a plate the kernel cut holes in.)
test "weld grid splits as the all pairs search" {
  let eps = 1.0e-5
  let positions = []
  let triangles = []
  let x = @values.vec3(10.0, 0.0, 0.0)
  let y = @values.vec3(0.0, 10.0, 0.0)
  let z = @values.vec3(0.0, 0.0, 10.0)
  let faces = [
    (origin, y, x, 7U),
    (z, x, y, 11U),
    (origin, x, z, 13U),
    (y, z, x, 17U),
    (origin, z, y, 19U),
    (x, y, z, 23U),
  ]
  let mut seed = 0x2545_f491_4f6c_dd1dUL
  let jitter = () => {
    seed = seed * 6_364_136_223_846_793_005UL + 1_442_695_040_888_963_407UL
    ((seed >> 11).to_double() / 9007199254740992.0 - 0.5) * 0.4 * eps
  }
  for face in faces {
    let (o, u, v, n) = face
    let base = positions.length().reinterpret_as_uint()
    for j in 0U..<=n {
      for i in 0U..<=n {
        let p = o +
          u.scale(i.to_double() / n.to_double()) +
          v.scale(j.to_double() / n.to_double())
        let (dx, dy, dz) = (jitter(), jitter(), jitter())
        positions.push(p + @values.vec3(dx, dy, dz))
      }
    }
    let at = (i : UInt32, j : UInt32) => base + j * (n + 1) + i
    for j in 0U..<n {
      for i in 0U..<n {
        triangles.push((at(i, j), at(i + 1, j), at(i + 1, j + 1)))
        triangles.push((at(i, j), at(i + 1, j + 1), at(i, j + 1)))
      }
    }
  }
  let k = positions.length().reinterpret_as_uint()
  positions.append([
    @values.vec3(@double.not_a_number, 0.0, 0.0),
    @values.vec3(@double.infinity, 1.0, 0.0),
    @values.vec3(5.0, 5.0, 20.0),
  ])
  triangles.append([(k, 0, 1), (k + 1, 0, 1), (k + 2, k + 2, 0), (k + 2, 0, 1)])
  let tags = Array::makei(triangles.length(), t => {
    t.reinterpret_as_uint() * 7 + 1
  })
  let grid = weld(positions, triangles, eps, tags~)
  let pairs = weld_all_pairs(positions, triangles, tags, eps)
  assert_true(grid.positions.map(bits) == pairs.positions.map(bits))
  assert_true(grid.triangles == pairs.triangles)
  assert_true(grid.tags == pairs.tags)
  // The cube's edges must be split.
  assert_true(grid.triangles.length() > triangles.length())
}

///|
/// A face's sliver triangles thinner than the weld distance collapse onto their
/// neighbours when welded, leaving a fold. The weld drops each fold, so a closed
/// body stays closed and manifold; a copy running the same way is kept.
test "weld drops folds left by collapsed slivers" {
  let positions = [origin, @values.vec3_x, @values.vec3_y, @values.vec3_z]
  // On its face (1, 2, 3), a sliver strip: two triangles on points a hair off
  // the face's corners, which weld onto them as one triangle, once each way.
  let hair = @values.vec3(1.0e-9, -1.0e-9, 1.0e-9)
  let slivers = [
    ..positions,
    @values.vec3_x + hair,
    @values.vec3_y + hair,
    @values.vec3_z + hair,
  ]
  let triangles = [..tetrahedron, (4, 5, 6), (4, 6, 5)]
  let w = weld(slivers, triangles, 1.0e-7, tags=[10, 11, 12, 13, 14, 15])
  assert_eq(w.positions.length(), 4)
  // The fold is gone, the tetrahedron kept as it was, with its tags.
  assert_true(w.triangles == tetrahedron)
  assert_true(is_manifold(w.triangles))
  assert_true(w.tags == [10, 11, 12, 13])
  // A copy running the same way is not a fold: it stays.
  let w = weld(positions, [..tetrahedron, (1, 2, 3)], 1.0e-7)
  assert_eq(w.triangles.length(), 5)
  // A fold along a side with a T-junction: the face (1, 2, 3) is meshed as two
  // triangles through the middle of side 1-2, so the face (0, 2, 1) must be
  // split there. A fold on (1, 2, 0) makes side 2-1 look matched; dropped only
  // at the end, it would leave that side unsplit and the mesh open.
  let w = weld(
    [
      ..positions,
      @values.vec3(0.5, 0.5, 0.0),
      @values.vec3_x + hair,
      @values.vec3_y + hair,
      hair,
    ],
    [
      (0, 2, 1),
      (0, 1, 3),
      (1, 4, 3),
      (4, 2, 3),
      (2, 0, 3),
      (5, 6, 7),
      (5, 7, 6),
    ],
    1.0e-7,
  )
  assert_eq(w.positions.length(), 5)
  assert_true(is_manifold(w.triangles))
}

///|
/// A fold that a split makes is dropped before the next T-junction search: the
/// piece (0, 3, 2) of triangle (0, 1, 2), split at 3 on its side 0-1, runs the
/// other way round from a sliver (0, 2, 3). While both stand, side 0-2 looks
/// matched, so triangle (2, 0, 7) is not split at 4, which lies on that side.
test "weld drops a fold made by a split before the next search" {
  let positions = [
    origin,
    @values.vec3(2.0, 0.0, 0.0),
    @values.vec3(0.5, 1.0, 0.0),
    @values.vec3(1.0, 0.0, 0.0),
    @values.vec3(0.25, 0.5, 0.0),
    @values.vec3(-1.0, 1.0, 0.0),
    @values.vec3(1.0, -1.0, 0.0),
    @values.vec3(-1.0, 0.5, 0.0),
  ]
  let w = weld(
    positions,
    [
      (0, 1, 2),
      (0, 2, 3),
      (0, 4, 5),
      (4, 2, 5),
      (1, 3, 6),
      (3, 0, 6),
      (2, 0, 7),
    ],
    1.0e-7,
  )
  // No side used one way only has an end of such a side lying inside it.
  let uses = side_uses(w.triangles)
  let open = []
  for side, _ in uses {
    if !uses.contains((side.1, side.0)) {
      open.push(side)
    }
  }
  assert_false(open.is_empty())
  for side in open {
    let pa = w.positions[side.0.reinterpret_as_int()]
    let d = w.positions[side.1.reinterpret_as_int()] - pa
    for other in open {
      let p = w.positions[other.0.reinterpret_as_int()]
      let s = dot(p - pa, d) / dot(d, d)
      assert_false(
        s > 1.0e-9 && s < 1.0 - 1.0e-9 && distance(pa + d.scale(s), p) < 1.0e-9,
      )
    }
  }
}

///|
/// A body far from the origin welds without leaving the range of the grid's
/// cell indices; so do sizes at the ends of the number range.
test "weld survives extreme coordinates" {
  let o = @values.vec3(1.0e12, 0.0, 0.0)
  let positions = [
    o,
    o + @values.vec3(0.1, 0.0, 0.0),
    o + @values.vec3(0.0, 0.1, 0.0),
    o + @values.vec3(0.0, 0.0, 0.1),
  ]
  let w = weld(positions, tetrahedron, 1.0e-7)
  assert_eq(w.positions.length(), 4)
  assert_eq(w.triangles.length(), 4)
  for scale in [1.0e300, 1.0e150, 1.0e9, 1.0e-300] {
    let points = [
      origin,
      @values.vec3(scale, 0.0, 0.0),
      @values.vec3(0.0, scale, 0.0),
      @values.vec3(scale / 2.0, 0.0, 0.0),
    ]
    for eps in [1.0e-7, 1.0, 1.0e300, 0.0, -1.0, @double.not_a_number] {
      weld(points, [(0, 1, 2), (3, 0, 2)], eps) |> ignore
    }
  }
}

///|
/// At zero distance equal coordinates merge (`-0` and `0` too) without
/// collapsing close distinct vertices; degenerate triangles go, folds cancel and
/// tracked lines follow.
test "weld at zero distance merges exact bits and cancels folds" {
  let nearly = @values.vec3(1.0e-12, 0.0, 0.0)
  let zero = @values.vec3(-0.0, 0.0, -0.0)
  let positions = [
    origin, zero, nearly, @values.vec3_x, @values.vec3_y, @values.vec3_x, @values.vec3_z,
  ]
  let w = weld(
    positions,
    [(0, 1, 4), (0, 3, 4), (2, 5, 6), (1, 6, 4), (0, 4, 6)],
    0.0,
    tags=[1, 10, 20, 30, 40],
    lines=[
      [zero, origin, nearly, @values.vec3_x],
      [@values.vec3(9.0, 0.0, 0.0)],
    ],
  )
  assert_eq(w.positions.length(), 5)
  assert_eq(w.triangles.length(), 2)
  assert_true(w.tags == [10, 20])
  assert_eq(w.lines[0].length(), 3)
  assert_true(w.lines[1].is_empty())
  let at = (i : UInt32) => w.positions[i.reinterpret_as_int()]
  assert_false(at(w.lines[0][0]) == at(w.lines[0][1]))
  assert_true(at(w.triangles[1].0) == nearly)
}

///|
test "weld t-junction split skips degenerate pieces at the third vertex" {
  let positions = [
    @values.vec3(0.0, 0.0, 0.0),
    @values.vec3(2.0, 0.0, 0.0),
    // A sliver vertex within 4 eps of side 0-1.
    @values.vec3(1.0, 0.02, 0.0),
    @values.vec3(0.0, 1.0, 0.0),
    @values.vec3(2.0, 1.0, 0.0),
    @values.vec3(1.0, 3.0, 0.0),
    // A split vertex within 4 eps of side 3-4.
    @values.vec3(1.0, 1.02, 0.0),
    @values.vec3(1.0, 5.0, 0.0),
    @values.vec3(3.0, 5.0, 0.0),
  ]
  let w = weld(
    positions,
    [(0, 1, 2), (3, 4, 5), (6, 7, 8)],
    0.01,
    tags=[7, 8, 9],
    lines=[[positions[3], positions[4]], [positions[4], positions[3]]],
  )
  assert_true(w.triangles.all(t => t.0 != t.1 && t.1 != t.2 && t.2 != t.0))
  assert_eq(w.triangles.length(), w.tags.length())
  assert_eq(w.tags.filter(t => t == 7).length(), 1)
  assert_eq(w.tags.filter(t => t == 8).length(), 2)
  assert_true(w.tags.contains(9))
  // A line along the split side takes the new vertex, whichever way it runs.
  assert_true(w.lines == [[3, 6, 4], [4, 6, 3]])
  // A mesh near (1e8, 1e8, 1e8) at a small retry distance keeps distinct
  // vertices separate.
  let far = @values.vec3(1.0e8, 1.0e8, 1.0e8)
  let w = weld(
    [
      far,
      far + @values.vec3(1.0, 0.0, 0.0),
      far + @values.vec3(0.0, 1.0, 0.0),
      far + @values.vec3(2.0, 0.0, 0.0),
      far + @values.vec3(2.0, 0.0, 1.0e-5),
      far + @values.vec3(3.0, 0.0, 0.0),
      far + @values.vec3(2.0, 1.0, 0.0),
    ],
    [(0, 1, 2), (4, 5, 6)],
    1.0e-11,
  )
  assert_eq(w.positions.length(), 7)
  assert_eq(w.triangles.length(), 2)
}

///|
/// The parts of the original's `exports_preserve_closure…` test that need no
/// document: `size` stands for its 10 × 20 × 30 body's.
test "welds preserve closure across thin gaps and single precision folds" {
  let body_eps = weld_distance(length(@values.vec3(10.0, 20.0, 30.0)))
  let note = (m : Welded, as_f32 : Bool) => {
    mesh_topology_note(m.positions, m.triangles, as_f32~, require_closed=true)
  }
  let raw = (positions, triangles) => Welded::{
    positions,
    triangles,
    tags: [],
    lines: [],
  }
  // (a) Disjoint tetrahedra so close that only exact welding keeps them apart.
  let gap = 1.0e-7 * body_eps
  let positions = [
    origin,
    @values.vec3_x,
    @values.vec3_y,
    @values.vec3_z,
    @values.vec3(0.0, -gap, 0.0),
    @values.vec3(1.0, -gap, 0.0),
    @values.vec3(0.0, -1.0, 0.0),
    @values.vec3(0.0, -1.0, -1.0),
  ]
  let triangles = [
    ..tetrahedron,
    ..tetrahedron.map(t => (t.0 + 4, t.1 + 4, t.2 + 4)),
  ]
  for as_f32 in [false, true] {
    let w = weld_closed(
      positions,
      triangles,
      body_eps,
      require_closed=true,
      as_f32~,
    )
    assert_true(w.note is None)
    assert_eq(w.mesh.positions.length(), 8)
    assert_eq(w.mesh.triangles.length(), 8)
    assert_true(note(w.mesh, as_f32) is None)
  }
  let text = obj([("B", @mesh.Mesh::new(positions~, triangles~))])
  assert_eq(count_lines(text, "v "), 8)
  assert_eq(count_lines(text, "f "), 8)

  // (b) A closed polyhedron with a flange thinner than a float's step: closed in
  // double precision, not when rounded, and clean once the folds cancel.
  let (x0, x1, x2) = (20.0, 30.0 - 1.0e-7, 30.0)
  let p = []
  for y in [0.0, 10.0] {
    p.append([
      @values.vec3(x0, y, 0.0),
      @values.vec3(x2, y, 0.0),
      @values.vec3(x2, y, 10.0),
      @values.vec3(x2, y, 15.0),
      @values.vec3(x1, y, 15.0),
      @values.vec3(x1, y, 10.0),
      @values.vec3(x0, y, 10.0),
    ])
  }
  let t : Array[@mesh.Triangle] = [
    (0, 1, 2),
    (0, 2, 5),
    (0, 5, 6),
    (2, 3, 4),
    (2, 4, 5),
    (7, 9, 8),
    (7, 12, 9),
    (7, 13, 12),
    (9, 11, 10),
    (9, 12, 11),
  ]
  for e in 0U..<7U {
    let next = (e + 1) % 7
    let (a, b, a2, b2) = (e, next, e + 7, next + 7)
    if e == 4 {
      // The diagonal of the opposite flange wall, so rounding cancels both.
      t.append([(a, b2, b), (a, a2, b2)])
    } else {
      t.append([(a, a2, b), (a2, b2, b)])
    }
  }
  assert_true(note(raw(p, t), false) is None)
  assert_true(note(raw(p, t), true) is Some(_))
  let w = weld_closed(p, t, body_eps, require_closed=true, as_f32=true)
  assert_true(w.note is None)
  assert_false(w.mesh.triangles.is_empty())
  assert_true(note(w.mesh, true) is None)

  // (c) An inverted triangle in an otherwise closed mesh is caught.
  let corners = positions[:4].to_owned()
  let inverted : Array[@mesh.Triangle] = [
    (0, 1, 2),
    (0, 1, 3),
    (1, 2, 3),
    (2, 0, 3),
  ]
  inspect(
    note(raw(corners, inverted), false).unwrap_or(""),
    content="the mesh written is not a clean closed surface: 3 sides shared by two triangles facing opposite ways (inverted winding); a vertex of the first is at (0, 0, 0). Slicers will report or repair it",
  )

  // (d) A tetrahedron smaller than the weld distance is saved by a finer one.
  let small = corners.map(v => v.scale(0.005))
  let w = weld_closed(
    small,
    tetrahedron,
    0.01,
    require_closed=true,
    as_f32=false,
  )
  assert_true(w.note is None)
  assert_eq(w.mesh.positions.length(), 4)
  assert_eq(w.mesh.triangles.length(), 4)
  assert_true(w.distance < 0.01)

  // (f) A defect that stays is reported by the OBJ export of a checked body.
  let open = @mesh.Mesh::new(
    positions=corners,
    triangles=inverted[:3].to_owned(),
  )
  let files = obj_files(
    [
      {
        name: "OpenSolid",
        mesh: open,
        color: None,
        require_closed: Some(true),
      },
    ],
    "",
  )
  assert_eq(files.warnings.length(), 1)
  assert_true(files.warnings[0].has_prefix("OpenSolid: the mesh written"))
}

///|
fn count_lines(text : String, prefix : String) -> Int32 {
  let mut n = 0
  for line in text.split("\n") {
    if line.has_prefix(prefix) {
      n += 1
    }
  }
  n
}
