// Ported from the unit tests of `crates/sketch/src/profiles.rs`: the sweeps, grids and trees
// against the plain scans they replaced.

///|
/// Reference O(L^2) `assemble`, the original's nested loops.
fn assemble_naive(
  sk : @sketch.Sketch,
  islands : Array[Island],
) -> Array[Profile] {
  let all : Array[Placed] = []
  for island, found in islands {
    for lp in found.loops {
      all.push({ lp, island, probe: lp.lp.segs[0].mid(), })
    }
  }
  stable_sort(all, (a, b) => a.lp.key.compare(b.lp.key))
  let kids_of : Array[Array[Int32]] = all.map(_ => [])
  for i, li in all {
    let mut best : (Double, Int32)? = None
    for j, lj in all {
      let aj = lj.lp.area
      if i == j ||
        (li.island == lj.island && li.lp.comp == lj.lp.comp) ||
        aj <= li.lp.area ||
        !lj.lp.bounds.contains(li.probe) ||
        (best is Some((ba, _)) && aj >= ba) {
        continue
      }
      if @profile.Loop2Geom::contains(lj.lp.lp, li.probe) {
        best = Some((aj, j))
      }
    }
    if best is Some((_, j)) {
      kids_of[j].push(i)
    }
  }
  let keyed = all.mapi((i, placed) => {
    let l = placed.lp
    let kids = without_repeated_loops(kids_of[i], all).0
    let region : @values.Region2 = {
      outer: l.lp.ccw(),
      holes: kids.map(k => all[k].lp.lp.ccw().reversed()),
    }
    let complete_holes = if kids.all(k => all[k].lp.complete is Some(_)) {
      let holes = kids.filter_map(k => all[k].lp.complete)
      stable_sort(holes, ids_cmp)
      Some(holes)
    } else {
      None
    }
    let mut first_curve = @int.MAX_VALUE
    for ci, c in sk.curves {
      if l.ids.contains(c.id) && ci < first_curve {
        first_curve = ci
      }
    }
    let p : Profile = {
      region,
      outer_curves: l.ids,
      outer_alternates: l.alternates,
      hole_curves: kids.map(k => all[k].lp.ids),
      area: region.area(),
      centroid: region.centroid(),
      complete_outer: l.complete,
      complete_holes,
      hull: None,
      outline: None,
    }
    (first_curve, p)
  })
  stable_sort(keyed, (a, b) => {
    let c = a.0.compare(b.0)
    if c != 0 {
      c
    } else {
      total_cmp(b.1.area, a.1.area)
    }
  })
  keyed.map(k => k.1)
}

///|
/// `assemble()`'s x-interval sweep and cached loop polylines match the naive nested loop
/// bit-for-bit on a 40x40 (1,600-hole) nested plate, multi-level nesting, equal-area ties,
/// and non-finite area fallback.
test "assemble_sweep_matches_naive_on_40x40_nested_plate_and_equal_area_ties" {
  let sk = @sketch.Sketch::new()
  let found : Array[Island] = []
  let push_loop = (lp : @values.Loop2, kind : Int32) => {
    let seq = found.length()
    let id = "c\{seq}"
    let idx = sk.add_circle(v(seq.to_double(), 0.0), 1.0, id~)
    found.push({
      loops: [IslandLoop::new(lp, [id], [], 0, Some([id]), (kind, idx, 0))],
      incomplete: false,
    })
    id
  }

  // Outer plate enclosing a 40x40 grid of 1,600 holes (alternating squares and circles).
  let plate_id = push_loop(rect_loop(0.0, 0.0, 400.0, 400.0), 1)
  let mut inner_parent_id = ""
  for row in 0..<40 {
    for col in 0..<40 {
      let cx = 5.0 + 10.0 * col.to_double()
      let cy = 5.0 + 10.0 * row.to_double()
      let id = if (row + col) % 2 == 0 {
        // Slight size jitter on some cells, exact repeats on others.
        let half = 3.0 + 0.01 * (col % 4).to_double()
        push_loop(rect_loop(cx - half, cy - half, cx + half, cy + half), 1)
      } else {
        push_loop(@values.Loop2::circle(v(cx, cy), 3.0), 0)
      }
      if row == 10 && col == 10 {
        inner_parent_id = id
      }
    }
  }
  // Multi-level nested island inside hole (10, 10) at (105, 105).
  let nested_id = push_loop(rect_loop(104.0, 104.0, 106.0, 106.0), 1)

  // Equal-area tie case: two distinct-component 30x20 rectangles (exact area 600) both
  // containing a 4x4 square inside their overlap. The smaller loop index must win.
  let tie_first_id = push_loop(rect_loop(420.0, 0.0, 450.0, 20.0), 1)
  let tie_second_id = push_loop(rect_loop(430.0, 0.0, 460.0, 20.0), 1)
  let tie_child_id = push_loop(rect_loop(438.0, 8.0, 442.0, 12.0), 1)
  let got = assemble(Drawing::of(sk), found)
  assert_same(got, assemble_naive(sk, found))
  let holes_of = (id : String) => {
    got.filter(p => p.outer_curves == [id])[0].hole_curves
  }
  assert_eq(holes_of(plate_id).length(), 1600)
  assert_eq(holes_of(inner_parent_id), [[nested_id]])
  assert_eq(holes_of(tie_first_id), [[tie_child_id]])
  assert_true(holes_of(tie_second_id).is_empty())

  // Non-finite area fallback path matches naive too.
  let nan_loop = IslandLoop::new(
    rect_loop(500.0, 0.0, 510.0, 10.0),
    ["nan"],
    [],
    0,
    None,
    (1, found.length(), 0),
  )
  let nan_loop = { ..nan_loop, area: @double.not_a_number, }
  found.push({ loops: [nan_loop], incomplete: false, })
  assert_same(assemble(Drawing::of(sk), found), assemble_naive(sk, found))
}

///|
/// Reference O(N^2) `without_repeats`, the original's linear scan.
fn without_repeats_naive(
  regions : Array[@values.Region2],
) -> Array[@values.Region2] {
  if regions.length() < 2 || regions.length() > 5000 {
    return regions
  }
  let keys = regions.map(r => {
    (r.outer.signed_area().abs(), r.outer.centroid(), perimeter(r.outer.segs))
  })
  let kept : Array[Int32] = []
  for i, r in regions {
    let (area, centroid, size) = keys[i]
    let tol = 1.0e-7 * (1.0 + size)
    let repeat = kept.any(k => {
      let (a, c, _) = keys[k]
      (a - area).abs() <= tol * (1.0 + size) &&
      c.dist(centroid) <= tol &&
      same_region(r, regions[k], tol)
    })
    if !repeat {
      kept.push(i)
    }
  }
  kept.map(i => regions[i])
}

///|
/// Reference O(S^2) `merge_regions`, the original's linear scans.
fn merge_regions_naive(
  regions : Array[@values.Region2],
) -> Array[@values.Region2] {
  let regions = without_repeats_naive(regions)
  let tol = ENDPOINT_JOIN_TOL
  let segs : Array[@values.Seg2] = []
  let loop_ids : Array[Int32] = []
  let mut next_loop_id = 0
  for r in regions {
    let loops = [r.outer.ccw(), ..r.holes.map(h => h.ccw().reversed())]
    for l in loops {
      for s in l.segs {
        segs.push(s)
        loop_ids.push(next_loop_id)
      }
      next_loop_id += 1
    }
  }
  let alive = segs.map(_ => true)
  let mut shared = false
  for pass in [(MERGE_TOL, false), (tol, true)] {
    let (end_tol, distinct_loops_only) = pass
    for i, a in segs {
      if !alive[i] {
        continue
      }
      for j in (i + 1)..<segs.length() {
        if alive[j] &&
          (!distinct_loops_only || loop_ids[i] != loop_ids[j]) &&
          same_seg(a, segs[j].reversed(), end_tol, MERGE_TOL) {
          alive[i] = false
          alive[j] = false
          shared = true
          break
        }
      }
    }
  }
  if !shared {
    return regions
  }
  let ends = []
  let rest = []
  for i, s in segs {
    if alive[i] {
      rest.push(s)
    } else {
      ends.append([s.start(), s.end()])
    }
  }
  let rejoin = (s : @values.Seg2, t : @values.Seg2) => {
    guard (s, t) is (Line(a~, b~), Line(a=b2, b=c)) else { return false }
    b.dist(b2) <= MERGE_TOL &&
    ends.any(e => e.dist(b) <= tol) &&
    (b - a).normalized() is Some(u) &&
    (c - b).normalized() is Some(v) &&
    u.dot(v) > 1.0 - 1.0e-12
  }
  let used = rest.map(_ => false)
  let loops : Array[@values.Loop2] = []
  for start in 0..<rest.length() {
    if used[start] {
      continue
    }
    let lp : Array[@values.Seg2] = []
    let mut cur = start
    let mut corner : @values.Vec2? = None
    for _ in 0..<=rest.length() {
      used[cur] = true
      let seg = match corner {
        Some(p) => started_at(rest[cur], p)
        None => rest[cur]
      }
      lp.push(seg)
      let end = seg.end()
      let close_dist = end.dist(rest[start].start())
      let mut best_next_dist = @double.infinity
      for k, s in rest {
        if !used[k] {
          best_next_dist = best_next_dist.fmin(s.start().dist(end))
        }
      }
      if close_dist <= tol &&
        lp.length() > 1 &&
        (close_dist <= MERGE_TOL || close_dist <= best_next_dist + MERGE_TOL) {
        lp[0] = started_at(lp[0], end)
        break
      }
      corner = Some(end)
      let next_tol = (best_next_dist + MERGE_TOL).fmin(tol)
      let leaving = []
      for k, s in rest {
        if !used[k] && s.start().dist(end) <= next_tol {
          leaving.push((s, k))
        }
      }
      match
        first_turn(
          (-seg.end_tangent()).angle(),
          curvature(seg.reversed()),
          chord(seg),
          leaving,
        ) {
        Some(k) => cur = k
        None => break
      }
    }
    if lp is [Line(..)] || lp[lp.length() - 1].end().dist(lp[0].start()) > tol {
      continue
    }
    let segs = rejoined(lp, rejoin)
    if area_about_start(segs).abs() > 1.0e-9 {
      loops.push({ segs, })
    }
  }
  let out = loops.filter(l => l.signed_area() > 0.0).map(solid)
  for h in loops {
    if h.signed_area() < 0.0 {
      let probe = h.segs[0].mid()
      let mut best = -1
      for k, r in out {
        if @profile.Loop2Geom::contains(r.outer, probe) &&
          (
            best < 0 ||
            total_cmp(r.outer.signed_area(), out[best].outer.signed_area()) < 0
          ) {
          best = k
        }
      }
      if best >= 0 {
        out[best].holes.push(h)
      }
    }
  }
  if out.is_empty() {
    regions
  } else {
    out
  }
}

///|
/// `merge_regions()` and `without_repeats()` match their naive O(N^2)/O(S^2) references
/// bit-for-bit on a 30x30 adjacent grid union, 1,000 disjoint regions with duplicates, and
/// hole-nesting with tangent-split shared edges.
test "merge_regions_and_without_repeats_match_naive_on_grid_disjoint_holes_and_duplicates" {
  // 1. 30x30 adjacent grid union (900 unit squares -> 1 rejoined 30x30 square).
  let grid_regions = []
  for row in 0..<30 {
    for col in 0..<30 {
      let (x, y) = (col.to_double(), row.to_double())
      grid_regions.push(solid(rect_loop(x, y, x + 1.0, y + 1.0)))
    }
  }
  let merged_grid = merge_regions(grid_regions)
  assert_eq(merged_grid, merge_regions_naive(grid_regions))
  assert_eq(merged_grid.length(), 1)
  assert_eq(merged_grid[0].outer.segs.length(), 4)
  assert_true((merged_grid[0].area() - 900.0).abs() < 1.0e-9)

  // 2. 1,000 disjoint regions + 50 exact and segment-rotated duplicates.
  let disjoint_with_dups = []
  for k in 0..<1000 {
    let x = k.to_double() * 5.0
    // Mix varying areas and repeated areas at different positions.
    let size = 1.0 + 0.01 * (k % 250).to_double()
    let outer = rect_loop(x, 0.0, x + size, size)
    disjoint_with_dups.push(solid(outer))
    if k % 20 == 0 {
      disjoint_with_dups.push(solid(rotated(outer, 2)))
    }
  }
  let got_unique = without_repeats(disjoint_with_dups)
  assert_eq(got_unique, without_repeats_naive(disjoint_with_dups))
  assert_eq(got_unique.length(), 1000)
  assert_eq(
    merge_regions(disjoint_with_dups),
    merge_regions_naive(disjoint_with_dups),
  )

  // 3. Hole-nesting + duplicates + tangent-split shared edges within ENDPOINT_JOIN_TOL.
  let mixed : Array[@values.Region2] = []
  // 4x4 ring of unit squares around a 2x2 central cavity [1, 3] x [1, 3].
  for row in 0..<4 {
    for col in 0..<4 {
      if row >= 1 && row <= 2 && col >= 1 && col <= 2 {
        continue
      }
      let (x, y) = (col.to_double(), row.to_double())
      mixed.push(solid(rect_loop(x, y, x + 1.0, y + 1.0)))
    }
  }
  // Duplicate of a ring cell with rotated segments.
  mixed.push(solid(rotated(rect_loop(0.0, 0.0, 1.0, 1.0), 1)))
  // Inner island inside the 2x2 cavity, itself having a circular hole.
  mixed.push({
    outer: rect_loop(1.2, 1.2, 2.8, 2.8),
    holes: [@values.Loop2::circle(v(2.0, 2.0), 0.4).reversed()],
  })
  // Outer enclosing frame with a hole that contains the entire 4x4 ring.
  mixed.push({
    outer: rect_loop(-2.0, -2.0, 6.0, 6.0),
    holes: [rect_loop(-1.0, -1.0, 5.0, 5.0).reversed()],
  })
  // Two adjacent squares with a 5e-5 mm corner split along the shared carrier (Pass 2).
  let eps = 5.0e-5
  mixed.push(solid(rect_loop(10.0, 0.0, 15.0, 5.0)))
  mixed.push(
    solid(
      @values.Loop2::polygon([
        v(15.0, eps),
        v(20.0, 0.0),
        v(20.0, 5.0),
        v(15.0, 5.0 - eps),
      ]),
    ),
  )
  let got_mixed = merge_regions(mixed)
  assert_eq(got_mixed, merge_regions_naive(mixed))
  // Expected: outer frame (with 1 hole), merged 4x4 ring (with 2x2 hole), inner island (with
  // circular hole), and merged 10x5 rectangle.
  assert_eq(got_mixed.length(), 4)
  assert_eq(got_mixed.filter(r => r.holes.length() == 1).length(), 3)
}

///|
/// The stand-in of tangency-labs/solidcore#3448 drawn directly: a ring (circles of radius 124
/// and 120) and 40 teeth, each a 6 x 30 rectangle from radius 90 to 120 turned by j/40 of a
/// turn, whose outer side touches the inner circle at its middle. Merged with the ring, every
/// tooth stays a region of its own beside it (the two touch only at points), the naive
/// reference turns the same way at the touching corner, and the areas are the closed forms: a
/// sliver between the side and the circle over a half side of 3 is
/// s = 3 * 120 - (1.5 * sqrt(120² - 9) + 120²/2 * asin(3/120)), the ring the annulus less 80
/// of them, a tooth its rectangle less two. Before, the round-off of the side's and the arc's
/// equal tangents chose the turn at that corner, and a tooth could merge with the ring into
/// one loop through the touching points.
test "a_ring_and_each_tooth_touching_it_at_points_merge_into_two_regions" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(@values.vec2_zero, 124.0))
  ignore(sk.add_circle(@values.vec2_zero, 120.0))
  for j in 0..<40 {
    let a = TAU * j.to_double() / 40.0
    let (sin, cos) = (@det.sin(a), @det.cos(a))
    let p = (x : Double, y : Double) => v(x * cos - y * sin, x * sin + y * cos)
    let c = [p(-3.0, 90.0), p(3.0, 90.0), p(3.0, 120.0), p(-3.0, 120.0)]
    for i in 0..<4 {
      ignore(sk.add_line(c[i], c[(i + 1) % 4]))
    }
  }
  let sliver = 3.0 * 120.0 -
    (1.5 * (120.0 * 120.0 - 9.0).sqrt() + 7200.0 * @det.asin(3.0 / 120.0))
  let ring_area = PI * (124.0 * 124.0 - 120.0 * 120.0) - 80.0 * sliver
  let tooth_area = 180.0 - 2.0 * sliver
  // The areas are sums of exact segment terms, a few hundred roundings of numbers below
  // 50,000 mm²; one sliver more or less is 2e-4 of a tooth and 1.2e-5 of the ring.
  let near = (a : Double, b : Double) => (a - b).abs() <= 1.0e-9 * b
  let ps = find_profiles(sk)
  let with_area = (a : Double) => ps.filter(p => near(p.area, a))
  let ring = with_area(ring_area)
  let teeth = with_area(tooth_area)
  assert_eq(
    (ring.length(), teeth.length(), with_area(sliver).length()),
    (1, 40, 80),
  )
  for tooth in teeth {
    let pair = [ring[0].region, tooth.region]
    let merged = merge_regions(pair)
    assert_eq(merged, merge_regions_naive(pair))
    let got = merged.map(r => (r.holes.length(), r.area()))
    got.sort_by((a, b) => total_cmp(a.1, b.1))
    guard! got is [(0, a), (1, b)]
    assert_true(near(a, tooth_area) && near(b, ring_area))
  }
}

///|
fn prune_dangling_edges_naive(
  n : Int32,
  edges : Array[Edge],
  alive : Array[Bool],
) -> Array[Int32] {
  while true {
    let deg = Array::make(n, 0)
    for i, e in edges {
      if alive[i] {
        deg[e.u] += 1
        deg[e.v] += 1
      }
    }
    let mut changed = false
    for i, e in edges {
      if alive[i] && (deg[e.u] < 2 || deg[e.v] < 2) {
        alive[i] = false
        changed = true
      }
    }
    if !changed {
      return deg
    }
  }
  []
}

///|
fn check_peel(
  n : Int32,
  ends : Array[(Int32, Int32)],
  init_alive : Array[Bool],
) -> (Array[Bool], Array[Int32]) raise {
  let seg = @values.Seg2::Line(a=@values.vec2_zero, b=v(1.0, 0.0))
  let edges = ends.map(e => plain_edge(seg, e.0, e.1))
  let got_alive = init_alive.copy()
  let want_alive = init_alive.copy()
  let got_deg = prune_dangling_edges(n, edges, got_alive)
  let want_deg = prune_dangling_edges_naive(n, edges, want_alive)
  assert_eq(got_alive, want_alive)
  assert_eq(got_deg, want_deg)
  (got_alive, got_deg)
}

///|
/// A rectangle corner's open zigzag: point `k` of it.
fn zigzag(k : Int32) -> @values.Vec2 {
  v(10.0 + k.to_double(), if k % 2 == 0 { 0.0 } else { 1.0 })
}

///|
test "kahn_peel_and_curve_end_index_match_naive_on_chains_self_loops_and_multi_edges" {
  // 1. Pure 50-segment open chain: everything peels away.
  let chain = Array::makei(50, i => (i, i + 1))
  let (alive, deg) = check_peel(51, chain, Array::make(50, true))
  assert_true(alive.all(a => !a))
  assert_true(deg.all(d => d == 0))

  // 2. Triangle + 20-edge dangling tail + branching tree.
  let tree = [(0, 1), (1, 2), (2, 0)]
  let mut prev = 0
  for next in 3..<23 {
    tree.push((prev, next))
    prev = next
  }
  tree.append([(10, 23), (23, 24), (10, 25)])
  let (alive, deg) = check_peel(26, tree, tree.map(_ => true))
  assert_eq(alive.filter(a => a).length(), 3)
  assert_eq(deg[:3].to_owned(), [2, 2, 2])
  assert_true(deg[3:].all(d => d == 0))

  // 3. Self-loops (alone, with dangling tail, double self-loop, and dead self-loop + tail).
  let self_edges = [
    (0, 0), // survives (deg 2)
    (1, 1), // survives (deg 2 after tail peels)
    (1, 2), // peels
    (2, 3), // peels
    (4, 4), // survives (deg 4)
    (4, 4), // survives
    (4, 5), // peels
    (6, 6), // starts dead
    (6, 7), // peels because (6, 6) is dead
  ]
  let self_init = [true, true, true, true, true, true, true, false, true]
  let (alive, deg) = check_peel(8, self_edges, self_init)
  assert_eq(alive, [true, true, false, false, true, true, false, false, false])
  assert_eq(deg, [2, 2, 0, 0, 4, 0, 0, 0])

  // 4. Multi-edges (alone, with tails on both ends, and with one dead copy).
  let multi_edges = [
    (0, 1), // survives
    (0, 1), // survives
    (0, 2), // peels
    (1, 3), // peels
    (4, 5), // survives initially, peels because twin starts dead
    (4, 5), // starts dead
  ]
  let multi_init = [true, true, true, true, true, false]
  let (alive, deg) = check_peel(6, multi_edges, multi_init)
  assert_eq(alive, [true, true, false, false, false, false])
  assert_eq(deg, [2, 2, 0, 0, 0, 0])

  // 5. CurveEndIndex linear (<= 16) and gridded (> 16) paths vs exact scan.
  let tol = MERGE_TOL * 10.0
  let small_ends = Array::makei(10, i => {
    v(i.to_double() * 0.5, -i.to_double() * 0.25)
  })
  let large_ends = Array::makei(64, i => {
    v((i.to_double() - 32.0) * 1.5, (i % 8).to_double() * tol * 10.0 - 0.001)
  })
  for ends in [small_ends, large_ends] {
    let idx = CurveEndIndex::new(ends, tol)
    for e in ends {
      for
        offset in [
          @values.vec2_zero,
          v(tol * 0.9, 0.0),
          v(0.0, -tol * 0.9),
          v(tol * 0.6, tol * 0.6),
          v(tol * 1.1, 0.0),
          v(0.0, tol * 1.1),
          v(tol * 3.0, -tol * 3.0),
        ] {
        let q = e + offset
        assert_eq(idx.contains(q), ends.any(p => p.dist(q) <= tol))
      }
    }
    assert_true(!idx.contains(v(@double.not_a_number, 0.0)))
    assert_true(!idx.contains(v(@double.infinity, 0.0)))
  }

  // 6. End-to-end sketches: rectangle + dangling chains (> 16 curve ends), self-loop circle,
  // and multi-edge lens.
  let sk = @sketch.Sketch::new()
  rectangle(sk, 0.0, 0.0, 10.0, 10.0)
  for k in 0..<30 {
    ignore(sk.add_line(zigzag(k), zigzag(k + 1)))
  }
  for k in 0..<20 {
    ignore(sk.add_line(v(k.to_double(), 25.0), v((k + 1).to_double(), 26.0)))
  }
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_true((ps[0].area - 100.0).abs() < 1.0e-9)

  // Self-loop: circle cut at one point by a dangling chain.
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(@values.vec2_zero, 5.0, id="c1"))
  ignore(sk.add_line(v(5.0, 0.0), v(10.0, 0.0)))
  ignore(sk.add_line(v(10.0, 0.0), v(15.0, 2.0)))
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_true((ps[0].area - 25.0 * PI).abs() < 1.0e-6)
  assert_true(ps[0].whole_curve_boundaries() is Some(_))

  // Multi-edge: two semicircle arcs sharing endpoints + dangling tail.
  let sk = @sketch.Sketch::new()
  ignore(sk.add_arc(@values.vec2_zero, v(1.0, 0.0), v(-1.0, 0.0)))
  ignore(sk.add_arc(@values.vec2_zero, v(-1.0, 0.0), v(1.0, 0.0)))
  ignore(sk.add_line(v(1.0, 0.0), v(3.0, 0.0)))
  ignore(sk.add_line(v(3.0, 0.0), v(5.0, 1.0)))
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_true((ps[0].area - PI).abs() < 1.0e-6)
}

///|
/// Part B of the original's ignored `perf_stress_text_counters_and_open_chain`: a closed
/// rectangle with an open chain of 2,000 segments on a corner.
test "a_long_open_chain_on_a_corner_leaves_the_rectangle" {
  let sk = @sketch.Sketch::new()
  rectangle(sk, 0.0, 0.0, 10.0, 10.0)
  for k in 0..<2000 {
    ignore(sk.add_line(zigzag(k), zigzag(k + 1)))
  }
  let ps = find_profiles(sk)
  assert_eq(ps.length(), 1)
  assert_true((ps[0].area - 100.0).abs() < 1.0e-6)
}

///|
/// The scan before #28648: every earlier loop of nearly equal area, nearest first. The kids it
/// keeps and how many pairs it compares.
fn repeats_by_scan(
  kids : Array[Int32],
  loops : Array[@values.Loop2],
  areas : Array[Double],
) -> (Array[Int32], Int32) {
  let mut calls = 0
  let by_area = kids.copy()
  stable_sort(by_area, (a, b) => total_cmp(areas[a], areas[b]))
  let dropped : @hashset.HashSet[Int32] = @hashset.HashSet([])
  for n, k in by_area {
    let size = perimeter(loops[k].segs)
    let tol = 1.0e-7 * (1.0 + size)
    for m in n>..0 {
      let j = by_area[m]
      if !((areas[k] - areas[j]).abs() <= tol * (1.0 + size)) {
        break
      }
      if dropped.contains(j) {
        continue
      }
      calls += 1
      if same_region(solid(loops[k].ccw()), solid(loops[j].ccw()), tol) {
        dropped.insert(if k > j { k } else { j })
        break
      }
    }
  }
  (kids.filter(k => !dropped.contains(k)), calls)
}

///|
/// The kids kept now and the old scan's, with the `same_region` calls of each. The original
/// also has a kid without a loop, which `without_repeated_loops` cannot be given here.
fn both_scans(
  kids : Array[Int32],
  loops : Array[@values.Loop2],
  areas : Array[Double],
) -> ((Array[Int32], Int32), (Array[Int32], Int32)) {
  let all = loops.mapi((i, l) => {
    let lp = {
      ..IslandLoop::new(l, [], [], 0, None, (1, i, 0)),
      area: areas[i],
    }
    Placed::{ lp, island: i, probe: @values.vec2_zero, }
  })
  (without_repeated_loops(kids, all), repeats_by_scan(kids, loops, areas))
}

///|
/// A loop of each kind of segment, about 4 wide, its corner at `at`.
fn copied_shape(kind : UInt64, at : @values.Vec2) -> @values.Loop2 {
  let p = (x : Double, y : Double) => at + v(x, y)
  let base = @values.Seg2::Line(a=p(0.0, 0.0), b=p(4.0, 0.0))
  match kind {
    0UL => rect_loop(at.x, at.y, at.x + 4.0, at.y + 4.0)
    1UL => @values.Loop2::circle(p(2.0, 2.0), 2.0)
    2UL =>
      {
        segs: [
          base,
          Cubic(p0=p(4.0, 0.0), p1=p(5.0, 3.0), p2=p(-1.0, 3.0), p3=p(0.0, 0.0)),
        ],
      }
    3UL =>
      {
        segs: [
          base,
          Conic(a=p(4.0, 0.0), apex=p(2.0, 3.0), b=p(0.0, 0.0), w=0.7),
        ],
      }
    _ =>
      {
        segs: [
          base,
          Bezier([
            p(4.0, 0.0),
            p(5.0, 2.0),
            p(2.0, 4.0),
            p(-1.0, 2.0),
            p(0.0, 0.0),
          ]),
        ],
      }
  }
}

///|
/// Random copies (fixed seed) of the five shapes on a 3 x 3 grid: the same, reversed or
/// started at another segment, moved by 0, 1/2, 1, just over 1 or 2 tolerances, in a
/// shuffled order.
test "random_copies_keep_the_same_kids_as_the_old_scan" {
  let mut s = 28648UL
  let next = (m : UInt64) => {
    s = s * 6364136223846793005UL + 1442695040888963407UL
    (s >> 33) % m
  }
  let mut kept = 0
  let mut dropped = 0
  for _ in 0..<200 {
    let loops : Array[@values.Loop2] = []
    let count = 2UL + next(30UL)
    for _ in 0UL..<count {
      let kind = next(5UL)
      let x = 10.0 * next(3UL).to_double()
      let at = v(x, 10.0 * next(3UL).to_double())
      let tol = 1.0e-7 * (1.0 + perimeter(copied_shape(kind, at).segs))
      let by = [0.0, 0.5, 1.0, 1.0 + 1.0e-9, 2.0][next(5UL).to_int()] * tol
      let l = copied_shape(kind, at + v(by, 0.0))
      loops.push(
        match next(3UL) {
          1UL => l.reversed()
          2UL => rotated(l, 1)
          _ => l
        },
      )
    }
    let areas = loops.map(l => l.signed_area().abs())
    let kids = Array::makei(loops.length(), i => i)
    for i in kids.length()>..1 {
      kids.swap(i, next(i.to_uint64() + 1UL).to_int())
    }
    let (got, want) = both_scans(kids, loops, areas)
    assert_eq(got.0, want.0)
    assert_true(got.1 <= want.1)
    kept += got.0.length()
    dropped += kids.length() - got.0.length()
  }
  assert_true(kept > 0 && dropped > 0)
}

///|
/// Copies at exactly the tolerance, three copies, empty and zero-size loops, points not
/// finite or huge, a conic of negative weight, an arc of negative radius, areas not finite.
test "edge_cases_keep_the_same_kids_as_the_old_scan" {
  let inf = @double.infinity
  let nan = @double.not_a_number
  let (zero, ex, ey) = (@values.vec2_zero, @values.vec2_x, @values.vec2_y)
  let sq = (x : Double) => rect_loop(x, 0.0, x + 4.0, 4.0)
  let tol = 1.0e-7 * 17.0
  let polygon = (p : Array[@values.Vec2]) => @values.Loop2::polygon(p)
  let tri = (a : @values.Vec2) => polygon([a, ex, ey])
  let conic = (w : Double) => @values.Loop2::{
    segs: [Line(a=zero, b=ex), Conic(a=ex, apex=ey, b=zero, w~)],
  }
  let arc = (radius : Double) => @values.Loop2::{
    segs: [Arc(center=v(5.0, 0.0), radius~, start=0.0, sweep=TAU)],
  }
  let empty = @values.Loop2::{ segs: [], }
  let point = polygon([zero, zero, zero])
  let huge = rect_loop(1.0e300, 0.0, 1.0000001e300, 1.0)
  let cases : Array[(Array[@values.Loop2], Array[Double]?)] = [
    (
      [
        sq(0.0),
        sq(tol),
        sq(tol * (1.0 + 1.0e-9)),
        sq(2.0 * tol),
        sq(0.0),
        sq(0.0),
      ],
      None,
    ),
    ([empty, empty, sq(0.0), empty], Some([0.0, 0.0, 0.0, 0.0])),
    ([point, point, sq(0.0)], None),
    (
      [tri(v(nan, 0.0)), tri(v(nan, 0.0)), tri(zero), tri(zero)],
      Some([0.5, 0.5, 0.5, 0.5]),
    ),
    ([tri(v(inf, 0.0)), tri(zero), tri(v(inf, 0.0))], Some([0.5, 0.5, 0.5])),
    ([huge, huge, sq(0.0)], None),
    ([huge, huge, sq(0.0)], Some([16.0, 16.0, 16.0])),
    (
      [conic(-0.5), conic(-0.5), conic(0.5), conic(0.5)],
      Some([0.25, 0.25, 0.25, 0.25]),
    ),
    (
      [arc(-2.0), arc(2.0), arc(-2.0), arc(nan), arc(nan)],
      Some([12.0, 12.0, 12.0, 12.0, 12.0]),
    ),
    (
      [sq(0.0), sq(0.0), sq(10.0), sq(0.0), sq(0.0)],
      Some([nan, 16.0, inf, 16.0, -nan]),
    ),
    ([sq(0.0), sq(0.0), sq(0.0)], Some([inf, inf, 16.0])),
  ]
  for one in cases {
    let (loops, areas) = one
    let areas = areas.unwrap_or(loops.map(l => l.signed_area().abs()))
    let kids = Array::makei(loops.length(), i => i)
    let (got, want) = both_scans(kids, loops, areas)
    assert_eq(got.0, want.0)
    let (got, want) = both_scans(kids.rev(), loops, areas)
    assert_eq(got.0, want.0)
  }
}

///|
/// 900 equal circles on a 30 x 30 grid and three drawn again reversed: the old scan
/// compared every pair, now only each copy with its own circle is compared.
test "a_grid_of_equal_holes_compares_only_the_copies" {
  let loops = Array::makei(900, i => {
    @values.Loop2::circle(
      v(10.0 * (i % 30).to_double(), 10.0 * (i / 30).to_double()),
      2.0,
    )
  })
  for i in [0, 450, 899] {
    loops.push(loops[i].reversed())
  }
  let areas = loops.map(l => l.signed_area().abs())
  let kids = Array::makei(loops.length(), i => i)
  let (got, want) = both_scans(kids, loops, areas)
  assert_eq(got.0, want.0)
  assert_eq(got.0, Array::makei(900, i => i))
  assert_true(got.1 * 10_000 <= want.1)
}
