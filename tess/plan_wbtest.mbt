// The tests of `solidcore-tess/src/mesher/tests.rs` on one face's plan.

///|
/// Seeds on a motorcycle trace start at the spacing of the boundary it leaves and grow
/// geometrically to the spacing at its other end (here 0.1 to 1 over 5 mm).
test "trace_seeds_grade_from_one_end_to_the_other" {
  let on = (x : Double, sa : Double) => {
    graded(v2(0.0, 0.0), v2(x, 0.0), sa, 1.0, 10.0, unit, (_, _) => true)
  }
  let all = [0.0, ..on(5.0, 0.1), 1.0].map(f => f * 5.0)
  let sizes = Array::makei(all.length() - 1, i => all[i + 1] - all[i])
  assert_true((sizes[0] - 0.1).abs() < 0.03)
  assert_true((sizes[sizes.length() - 1] - 1.0).abs() < 0.3)
  for i in 1..<sizes.length() {
    assert_true(sizes[i] >= sizes[i - 1] - 1.0e-12)
  }
  // Equal ends: even; a segment no longer than its spacing: no seeds.
  assert_eq(on(4.0, 1.0).length(), 3)
  assert_true(on(0.5, 1.0).is_empty())
}

///|
/// Graded seeds are the same bits on every target.
test "graded_seeds_are_the_same_bits_on_every_target" {
  let t = graded(v2(0.0, 0.0), v2(5.0, 0.0), 0.1, 1.0, 10.0, unit, (_, _) => {
    true
  })
  assert_eq(t.map(f => f.reinterpret_as_uint64()), [
    0x3f961cf894ac39f2UL, 0x3fa899d48bcc66ddUL, 0x3fb498a9edfea717UL, 0x3fbec241824fce60UL,
    0x3fc59a9a65999c0dUL, 0x3fcd3a9c3571b335UL, 0x3fd348e8d06d3496UL, 0x3fd90186556a240bUL,
    0x3fe001d6d8f664b0UL, 0x3fe44cc2280669f5UL, 0x3fe98eef35ad3d36UL,
  ])
}

///|
/// Boundary nodes at the very same (u, v) are one vertex to the triangulation: two holes that
/// touch at a vertex they share bound a face the triangles follow, though each hole has its own
/// copy of the node.
test "loops_touching_at_a_shared_vertex_bound_the_face" {
  let uvs = points([
    (0.0, 0.0),
    (4.0, 0.0),
    (4.0, 4.0),
    (0.0, 4.0),
    (1.0, 1.0),
    (1.0, 3.0),
    (2.0, 2.0),
    (2.0, 2.0),
    (3.0, 3.0),
    (3.0, 1.0),
  ])
  let ranges = [(0, 4), (4, 7), (7, 10)]
  guard! triangulate(uvs, ranges, plain_fill()) is Some((_, triangles))
  assert_true(closed_boundary(ranges, flat_points(uvs), uvs, triangles))
}

///|
/// A face meeting itself along a line: its loop runs up the slit and back down it, with the
/// face on both sides. The iso-line grid's band beside the slit is the face on either side of
/// it, and the triangles follow the slit both ways and cover the whole square.
test "a_slit_in_a_trimmed_face_has_the_face_on_both_sides" {
  // The square [0, 8] × [0, 4], its loop starting at the slit's tip (3, 1) up to the top,
  // round the square and back down the slit.
  let uvs = []
  let run = (from : Int32, to : Int32, at : (Double) -> @values.Vec2) => {
    let step = if to >= from { 1 } else { -1 }
    for k = from; k != to + step; k = k + step {
      uvs.push(at(k.to_double()))
    }
  }
  run(1, 4, k => v2(3.0, k))
  run(2, 0, k => v2(k, 4.0))
  run(3, 0, k => v2(0.0, k))
  run(1, 8, k => v2(k, 0.0))
  run(1, 4, k => v2(8.0, k))
  run(7, 3, k => v2(k, 4.0))
  run(3, 2, k => v2(3.0, k))
  let ranges = [(0, uvs.length())]
  let made = traces(uvs, ranges, unit, 0.0)
  guard! cut_grid(
      uvs,
      ranges,
      even_lines(0.0, 8.0, 16),
      even_lines(0.0, 4.0, 8),
      made,
      unit,
    )
    is Some((extra, triangles))
  assert_true(closed_boundary(ranges, flat_points(uvs), uvs, triangles))
  assert_true((covered(uvs + extra, triangles) - 32.0).abs() < 1.0e-12)
}

///|
/// An S-shaped surface (its middle an inflection on the chord), straight across, meshed as fans
/// with one triangle flat on the chord across its middle (A, B at the sides, C a hair above the
/// chord a third along). The flat triangle splits the chord, and refinement ends within its
/// budget with no sliver.
test "sag_refinement_across_an_inflection_ends_without_slivers" {
  let ctrl = []
  for j in 0..<2 {
    for i, z in [0.0, 4.0, -4.0, 0.0] {
      ctrl.push((10.0 * i.to_double(), 10.0 * j.to_double(), z, 1.0))
    }
  }
  let s = net(
    ([0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0], [0.0, 0.0, 1.0, 1.0]),
    4,
    ctrl,
  )
  let n = 6
  let uv = []
  for v in [0.0, 1.0] {
    for i in 0..<=n {
      uv.push(v2(i.to_double() / n.to_double(), v))
    }
  }
  let bottom = 0
  let top = n + 1
  let (a, b, c) = (2 * n + 2, 2 * n + 3, 2 * n + 4)
  uv.append(points([(0.0, 0.5), (1.0, 0.5), (1.0 / 3.0, 0.5 + 1.0e-3)]))
  let tris : Array[Triangle] = [(a, bottom, bottom + 1)]
  for i in 1..<n {
    tris.push((a, bottom + i, bottom + i + 1))
  }
  tris.push((a, bottom + n, b))
  tris.push((a, b, c))
  tris.push((c, b, top + n))
  for i = n - 1; i >= 0; i = i - 1 {
    tris.push((c, top + i + 1, top + i))
  }
  tris.push((c, top, a))
  let start = uv.length()
  refine_curved(s, 0.5, Poles::new(s, 1.0e-9), [], uv, tris, 20000, [])
  |> ignore
  assert_true(uv.length() - start < 1000)
  for t in tris {
    let (p, q, r) = (uv[t.0], uv[t.1], uv[t.2])
    let longest = @det.hypot(p.x - q.x, p.y - q.y)
      .fmax(@det.hypot(q.x - r.x, q.y - r.y))
      .fmax(@det.hypot(r.x - p.x, r.y - p.y))
    assert_true(twice_area(uv, t) > 1.0e-6 * longest * longest)
  }
}

///|
/// The two triangles are flat on the support in (u, v), but their held vertices are above it.
/// Subdividing their shared side cannot repair the boundary displacement.
test "sag_refinement_keeps_a_displaced_flat_boundary_without_splitting" {
  let corners = points([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
  let fixed = corners.map(q => v3(q.x, q.y, 0.05))
  let uv = corners.copy()
  let triangles : Array[Triangle] = [(0, 1, 2), (0, 2, 3)]
  let s = flat_plane()
  let (pos, capped, _) = refine_curved(
    s,
    0.01,
    Poles::new(s, 0.05),
    fixed,
    uv,
    triangles,
    64,
    [(0, 4)],
  )
  assert_false(capped)
  assert_eq(uv, corners)
  assert_eq(pos, fixed)
  assert_eq(triangles, [(0, 1, 2), (0, 2, 3)])
}

///|
/// A sheet curved across (a parabola 20 wide, 3.2 high at a tenth in from either side) and two
/// triangles standing on a chord across the curve: their corners on the surface, their planes
/// across it, so they count far more than the area under them. The flip lays them along the
/// sheet, on the straight side along it.
test "triangles_standing_across_a_curved_sheet_are_flipped_along_it" {
  let ctrl = []
  for j in 0..<2 {
    for i, z in [5.0, -5.0, 5.0] {
      ctrl.push((10.0 * i.to_double() - 10.0, 10.0 * j.to_double(), z, 1.0))
    }
  }
  let s = net(([0.0, 0.0, 0.0, 1.0, 1.0, 1.0], [0.0, 0.0, 1.0, 1.0]), 3, ctrl)
  let uv = points([(0.1, 0.5), (0.9, 0.5), (0.5, 0.52), (0.5, 0.48)])
  let pos = uv.map(q => at(s, q))
  let tris : Array[Triangle] = [(0, 1, 2), (1, 0, 3)]
  let area = () => {
    tris
    .iter()
    .fold(init=0.0, (sum, t) => {
      sum + (pos[t.1] - pos[t.0]).cross(pos[t.2] - pos[t.0]).len() / 2.0
    })
  }
  let before = area()
  flip_curved(s, 0.1, Poles::new(s, 1.0e-9), pos, uv, tris, None)
  let sides = sides_of(tris)
  assert_true(sides.contains(side_key(2, 3)))
  assert_false(sides.contains(side_key(0, 1)))
  assert_true(area() < 0.5 * before)
}

///|
/// #33085: a flank turned round its axis (a cone near flat) bounded outside by a circle of
/// radius 3. A side of 0.4 rad of that circle has its chord 0.060 mm inside the circle, across
/// the face, so a node inside the face closer to the circle than that lies beyond the chord, and
/// the triangle on the side turns over against the surface. That side, and only it, is asked to
/// be halved; with the node clear of the chord (0.1 mm in), nothing is.
test "a_boundary_side_whose_chord_passes_a_node_inside_is_asked_to_be_halved" {
  let s = turned_line(v3(2.0, 0.0, 0.0), v3(3.0, 0.0, 0.05))
  // u along the profile (radius 2 + u), v the angle; the side from angle 0 to 0.4 on radius 3.
  let a = at(s, v2(1.0, 0.0))
  let b = at(s, v2(1.0, 0.4))
  let asked = (inner : Double) => {
    turned_sides(s, [a, b], points([(1.0, 0.0), (1.0, 0.4), (inner, 0.2)]), [
      (0, 1, 2),
    ])
  }
  // Radius 2.99, beyond the chord at 3 cos 0.2 = 2.940: the side is asked to be halved.
  let sides = asked(0.99)
  assert_eq(sides.length(), 1)
  assert_true(sides[0] == (a, b) || sides[0] == (b, a))
  // Radius 2.9, short of the chord: the triangle keeps its turn, and nothing is asked.
  assert_true(asked(0.9).is_empty())
}

///|
/// #20804: `closed_boundary` accepts balanced exterior slits (opposite boundary sides of a thin
/// face snapped onto one polyline with zero triangles on either side) while rejecting missing
/// triangles beside interior slits and unbalanced multi-run boundary sides.
test "closed_boundary_allows_exterior_slits_and_rejects_broken_interior_slits" {
  let closed = (ps : Array[(Double, Double)], tris : Array[Triangle]) => {
    let uvs = points(ps)
    closed_boundary([(0, uvs.length())], flat_points(uvs), uvs, tris)
  }
  // 1. Exterior slit whisker attached to a closed triangulated quad.
  let whisker = [
    (0.0, 0.0),
    (2.0, 0.0),
    (2.0, 1.0),
    (3.0, 1.0),
    (4.0, 1.0),
    (3.0, 1.0),
    (2.0, 1.0),
    (0.0, 2.0),
  ]
  assert_true(closed(whisker, [(0, 1, 2), (0, 2, 7)]))
  // Missing interior triangle beside an exterior slit leaves interior edge (0, 2) with m=1.
  assert_false(closed(whisker, [(0, 1, 2)]))
  // 2. Purely collapsed thin face: loop runs out along a polyline and back to the start.
  assert_true(closed([(0.0, 0.0), (1.0, 0.0), (2.0, 0.0), (1.0, 0.0)], []))
  // 3. Interior slit valid with both sides covered, rejected if adjacent interior triangles
  // drop out.
  let slit = [
    (0.0, 0.0),
    (2.0, 0.0),
    (2.0, 1.0),
    (2.0, 2.0),
    (2.0, 1.0),
    (2.0, 0.0),
    (4.0, 0.0),
    (4.0, 4.0),
    (0.0, 4.0),
  ]
  assert_true(
    closed(slit, [
      (0, 1, 2),
      (0, 2, 3),
      (0, 3, 8),
      (3, 7, 8),
      (3, 4, 7),
      (4, 6, 7),
      (1, 6, 4),
    ]),
  )
  // Drop both triangles beside slit segment (2, 3), leaving non-boundary edges with m=1.
  assert_false(
    closed(slit, [(0, 1, 2), (0, 2, 8), (3, 7, 8), (4, 6, 7), (1, 6, 4)]),
  )
  // 4. Unbalanced repeated boundary segment (same direction twice: fwd=2, bwd=0).
  assert_false(
    closed(
      [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (0.0, 0.0), (1.0, 0.0), (0.0, -1.0)],
      [(0, 1, 2), (0, 5, 1)],
    ),
  )
}

///|
/// `n` parameters from `from` towards `to`, without the end.
fn side(
  n : Int32,
  from : (Double, Double),
  to : (Double, Double),
) -> Array[@values.Vec2] {
  Array::makei(n, k => {
    let f = k.to_double() / n.to_double()
    v2(from.0 + f * (to.0 - from.0), from.1 + f * (to.1 - from.1))
  })
}

///|
/// Clamped knots of degree `p` for `n` control points, even inside.
fn clamped_knots(p : Int32, n : Int32) -> Array[Double] {
  let inner = n - p - 1
  Array::make(p + 1, 0.0) +
  Array::makei(inner, i => (i + 1).to_double() / (inner + 1).to_double()) +
  Array::make(p + 1, 1.0)
}

///|
/// A thread's crest: a rounded band 0.6 mm wide across `u` (quadratic, three rows) wound two
/// turns of pitch 5 about z at a radius of 45 mm along `v` (cubic), cut off at both ends
/// obliquely as a plane across the thread cuts it. In (u, v) scaled to millimetres it is about
/// 0.6 by 570 mm, with corners of about 1° and 179°: no box, no four corners, and no room for a
/// point of its own, while its division across has lines inside. Planned at both tolerances:
/// within a bound of what its sampled boundary needs, and within the tolerance.
test "a_threads_crest_cut_off_obliquely_is_not_cut_into_patches" {
  let turns = 2.0
  let nv = 129
  let ctrl = []
  for j in 0..<nv {
    let t = j.to_double() / (nv - 1).to_double()
    let a = TAU * turns * t
    for profile in [(0.0, -0.3), (0.25, 0.0), (0.0, 0.3)] {
      let r = 45.0 + profile.0
      ctrl.push(
        (r * @det.cos(a), r * @det.sin(a), 5.0 * turns * t + profile.1, 1.0),
      )
    }
  }
  let s = net(([0.0, 0.0, 0.0, 1.0, 1.0, 1.0], clamped_knots(3, nv)), 3, ctrl)
  // The loop counter-clockwise in (u, v): each end cut across the band over 45° of the turns.
  let cut = 45.0 / (360.0 * turns)
  let (a, b) = (0.02, 0.98)
  let uvs = side(24, (0.0, a), (1.0, a + cut)) +
    side(320, (1.0, a + cut), (1.0, b)) +
    side(24, (1.0, b), (0.0, b - cut)) +
    side(320, (0.0, b - cut), (0.0, a))
  let size = 2.0 * 45.0 * 2.0.sqrt()
  for spec in [chord_of(0.05), Display(Normal)] {
    let (chord, turn) = tolerance_rules(spec.tolerance(size), size)
    let rules = Rules::new(chord, size, turn)
    // The original never asks a boundary to be halved here, as its boundary isn't an edge's.
    guard! plan_loop(s, uvs, rules, may_split=false) is Planned(plan)
    assert_true(
      !plan.triangles.is_empty() && plan.triangles.length() <= 20 * plan.fixed,
    )
    assert_true(worst_sag(s, plan) <= chord)
  }
}

///|
/// A dense periodic wavy B-spline face (361 x 12 control points, 24 circumferential ripples)
/// trimmed by 12 interior holes plans cleanly at display tolerance with exact boundary coverage.
test "dense_trimmed_periodic_bspline_face_plans_at_display_tolerance" {
  let (nu, nv) = (361, 12)
  let ctrl = []
  for j in 0..<nv {
    let q = j.to_double() / (nv - 1).to_double()
    for i in 0..<nu {
      let t = TAU * (i.to_double() / (nu - 1).to_double())
      let r = 10.0 +
        0.4 * @det.sin(24.0 * t + 0.6 * q) +
        0.3 * @det.sin(3.0 * t + 0.2 * q)
      ctrl.push((r * @det.cos(t), r * @det.sin(t), 30.0 * q, 1.0))
    }
  }
  let s = net((clamped_knots(3, nu), clamped_knots(3, nv)), nu, ctrl)
  let size = 40.0
  let (chord, turn) = tolerance_rules(
    Spec::Display(Normal).tolerance(size),
    size,
  )
  let rules = Rules::new(chord, size, turn)
  let outer = side(360, (0.0, 0.0), (1.0, 0.0)) +
    side(24, (1.0, 0.0), (1.0, 1.0)) +
    side(360, (1.0, 1.0), (0.0, 1.0)) +
    side(24, (0.0, 1.0), (0.0, 0.0))
  let loops = [outer]
  // 12 radial holes evenly spaced around u, clockwise in (u, v).
  for h in 0..<12 {
    let cu = (h.to_double() + 0.5) / 12.0
    let cv = if h % 2 == 0 { 0.35 } else { 0.65 }
    loops.push(
      Array::makei(24, k => {
        let a = -TAU * (k.to_double() / 24.0)
        v2(cu + 0.022 * @det.cos(a), cv + 0.05 * @det.sin(a))
      }),
    )
  }
  let boundary : Boundary = {
    loops: loops.map(uv => UvLoop::{ uv, pts: uv.map(q => at(s, q)), }),
    segments: [],
    reach: 0.0,
  }
  guard! plan_face(
      "face 0 (spline)",
      s,
      boundary,
      rules,
      face_size(s, rules),
      false,
    )
    is Planned(plan)
  let holes = 12.0 * round_area(24) * 0.022 * 0.05
  assert_true((covered(plan.uv, plan.triangles) - (1.0 - holes)).abs() < 1.0e-9)
}

///|
/// A layout that takes its lines from the boundary's nodes reads no division of the face: a
/// quarter of a cylinder wall (radius 3, its axis along u) meshed on a grid lined up with its
/// rims' nodes, on one lined up both ways, and as a blend of four sides, is divided along its
/// axis alone (three lines, so no grid is too large), never round its turn. (The original counts
/// the divisions its face made; here the layout is run on a division, whose lines are kept.)
test "a_face_is_divided_only_along_the_directions_its_layout_reads" {
  let s = round_wall(4.0)
  let q = FRAC_PI_2
  let square = [(0.0, 0.0), (1.0, 0.0), (1.0, q), (0.0, q)]
  let mitred = [(0.0, 0.0), (1.0, 0.3), (1.0, q), (0.0, 1.2)]
  for item in [(square, [1, 12]), (square, [4, 12]), (mitred, [4, 12])] {
    let (corners, segments) = item
    let uv = []
    for k in 0..<4 {
      uv.append(side(segments[k % 2], corners[k], corners[(k + 1) % 4]))
    }
    let rules = Rules::new(0.01, 40.0, None)
    let (h, _) = face_size(s, rules)
    let speed = face_size(s, rules).1
    let bbox = ParamBox::of(uv)
    let division = Division::new(s, bbox, rules, h)
    assert_false(division.thin_to(uv, MAX_STRUCTURED_GRID))
    // The box takes the grid; the mitred quarter is no box, and takes the blend.
    let layout = match quad_of(uv) {
      Some(quad) => grid_layout(s, uv, quad, division, bbox, rules, h)
      None => {
        let fine = (a, b) => fine_between(s, rules, h, a, b)
        let pts = uv.map(p => at(s, p))
        coons(uv, pts, speed, MAX_FACE_GRID, h, Some(fine))
      }
    }
    assert_eq(quad_of(uv) is Some(_), corners == square)
    assert_true(layout is Some(_))
    assert_true(division.lines[0] is Some(_))
    assert_true(division.lines[1] is None)
  }
}
