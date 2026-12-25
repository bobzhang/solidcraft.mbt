// The tests of `solidcore-tess/src/mesher/cdt.rs` that apply: this port has neither the unions
// and clipped regions, nor the display guides.

///|
/// Nothing asked of a fill but the loops' own triangles.
fn plain_fill() -> Fill {
  { seeds: [], refine: None, shape: false, flat: None, lenient: false, }
}

///|
/// The triangles of `cdt` by their points' indices, `of` naming each vertex's point, sorted.
fn named_triangles(cdt : Cdt, of : Array[Int32]) -> Array[Array[Int32]] {
  let out = []
  for t in 0..<cdt.triangles() {
    if cdt.real(t) {
      let (a, b, c) = cdt.corners(t)
      let ids = [of[a], of[b], of[c]]
      ids.sort()
      out.push(ids)
    }
  }
  out.sort()
  out
}

///|
/// #33085: a long thin strip's boundary, 5 000 points in its order along the loop (one long
/// side, then the other back), goes in along a Hilbert curve and gives the very triangles the
/// loop order gives. The points are moved off any common circle by a fixed scatter, so the
/// strip has one Delaunay triangulation and the two orders must agree on every triangle; the
/// order only changes the work (Guibas, Knuth and Sharir 1992, §2.1).
test "a_long_strip_inserted_along_a_hilbert_curve_keeps_the_loop_orders_triangles" {
  let mut seed = 12345UL
  let scatter = () => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    ((seed >> 33).to_double() / 4294967295.0 - 0.5) * 1.0e-3
  }
  let strip = []
  for i in 0..<2500 {
    let x = i.to_double() * 0.1 + scatter()
    strip.push(v2(x, scatter()))
  }
  for i = 2499; i >= 0; i = i - 1 {
    let x = i.to_double() * 0.1 + scatter()
    strip.push(v2(x, 0.5 + scatter()))
  }
  assert_true(strip.length() >= SPREAD_ORDER)
  guard! spread_vertices(strip) is Some((spread, handles))
  let one = Cdt::new()
  let in_order = strip.map(p => one.insert(p).unwrap())
  assert_eq(spread.vertices(), strip.length())
  // The long list really goes in out of its order.
  let mut moved = 0
  for i, h in handles {
    if h != i {
      moved += 1
    }
  }
  assert_true(moved > strip.length() / 2)
  let by = (hs : Array[Int32]) => {
    let of = Array::make(hs.length(), -1)
    for i, h in hs {
      of[h] = i
    }
    of
  }
  let a = named_triangles(spread, by(handles))
  let b = named_triangles(one, by(in_order))
  assert_eq(a.length(), b.length())
  assert_true(a == b)
}

///|
test "square_with_a_hole_keeps_its_boundary" {
  let b = points([
    (0.0, 0.0),
    (1.0, 0.0),
    (1.0, 1.0),
    (0.0, 1.0),
    (0.4, 0.4),
    (0.4, 0.6),
    (0.6, 0.6),
    (0.6, 0.4),
  ])
  let loops = [(0, 4), (4, 8)]
  let sag : Sag = {
    eval: q => Some((v3(q.x, q.y, 0.0), Some(v3(0.0, 0.0, 1.0)))),
    tol: 1.0e-3,
    h: 0.1,
    turn: None,
    scale: v2(2.0, 1.0),
  }
  for refine in [None, Some((sag, 2000))] {
    let seeds = points([(0.2, 0.2), (0.5, 0.5)])
    guard! triangulate(b, loops, {
        seeds,
        refine,
        shape: true,
        flat: None,
        lenient: false,
      })
      is Some(out)
    // No added point on the boundary: boundary segments stay whole.
    check_cover(b, loops, 0.96, out)
  }
}

///|
test "crossing_loops_are_refused_unless_lenient" {
  let b = points([(0.0, 0.0), (1.0, 1.0), (1.0, 0.0), (0.0, 1.0)])
  assert_true(triangulate(b, [(0, 4)], plain_fill()) is None)
  // Lenient, the crossing side is left out and what the rest encloses is filled.
  guard! triangulate(b, [(0, 4)], { ..plain_fill(), lenient: true, })
    is Some((_, tris))
  assert_true(!tris.is_empty())
}

///|
/// The smallest angle of any triangle, in degrees.
fn smallest_angle(uv : Array[@values.Vec2], tris : Array[Triangle]) -> Double {
  min_angle(uv, ([], tris), unit) * 180.0 / PI
}

///|
/// A disc's rim alone triangulates into fans of slivers; shaped, every triangle keeps the
/// angle, the rim stays whole and the points added stay within the bound.
test "a_flat_disc_keeps_its_rim_and_has_no_slivers" {
  let n = 128
  let rim = circle_points((0.0, 0.0), 10.0, n, true)
  guard! triangulate(rim, [(0, n)], plain_fill()) is Some((_, bare))
  assert_true(smallest_angle(rim, bare) < 5.0)
  let flat : Flat = { min_angle: 15.0, max_points: n, min_area: 1.0e-6, }
  guard! triangulate(rim, [(0, n)], { ..plain_fill(), flat: Some(flat), })
    is Some(out)
  assert_true(out.0.length() <= n)
  check_cover(rim, [(0, n)], 100.0 * round_area(n), out)
  assert_true(smallest_angle(rim + out.0, out.1) >= 15.0 - 1.0e-9)
}

///|
test "lattice_seeds_are_equilateral_and_clear_of_the_boundary" {
  let outer = points([(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0)])
  let hole = points([(4.0, 4.0), (4.0, 6.0), (6.0, 6.0), (6.0, 4.0)])
  let seeds = lattice(
    { u: (0.0, 10.0), v: (0.0, 10.0), },
    unit,
    [outer[:], hole[:]],
    unit,
  )
  assert_false(seeds.is_empty())
  for p in seeds {
    for poly in [outer, hole] {
      for k in 0..<4 {
        assert_true(segment_distance(p, poly[k], poly[(k + 1) % 4]) >= 0.5)
      }
    }
  }
  // Nearest neighbours one side apart, six of them in the open.
  let mut most = 0
  for p in seeds {
    let mut near = 0
    for q in seeds {
      let d = @det.hypot(q.x - p.x, q.y - p.y)
      assert_true(p == q || d > 1.0 - 1.0e-9)
      if (d - 1.0).abs() < 1.0e-9 {
        near += 1
      }
    }
    most = most.max(near)
  }
  assert_eq(most, 6)
}

///|
test "coordinates_that_underflow_are_taken_as_zero" {
  // A parameter that is zero in exact arithmetic, left at 1e-300 by projection.
  let b = points([(1.0e-300, 0.0), (1.0, -1.0e-310), (1.0, 1.0), (0.0, 1.0)])
  guard! triangulate(b, [(0, 4)], plain_fill()) is Some((extra, tris))
  assert_true(extra.is_empty())
  assert_eq(tris.length(), 2)
}

///|
test "refine_sag_evaluates_each_interior_edge_once" {
  let b = points([(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)])
  let seeds = []
  for i in 1..<4 {
    for j in 1..<4 {
      seeds.push(v2(i.to_double() * 0.25, j.to_double() * 0.25))
    }
  }
  let mut evals = 0
  let sag : Sag = {
    eval: q => {
      evals += 1
      Some((v3(q.x, q.y, 0.0), Some(v3(0.0, 0.0, 1.0))))
    },
    tol: 1.0e-3,
    h: 10.0,
    turn: None,
    scale: unit,
  }
  guard! triangulate(b, [(0, 4)], {
      seeds,
      refine: Some((sag, 200)),
      shape: false,
      flat: None,
      lenient: false,
    })
    is Some((extra, tris))
  assert_true((covered(b + extra, tris) - 1.0).abs() < 1.0e-12)
  // Every interior edge borders 2 faces; the 4 boundary edges border 1 face.
  let interior = (3 * tris.length() - 4) / 2
  assert_true(interior > 10)
  // Each vertex once, each face centroid once and each interior edge once.
  assert_eq(evals, b.length() + extra.length() + tris.length() + interior)
}

///|
/// The exact signs where doubles alone give the wrong one (this port's own predicates).
test "predicates are exact" {
  // Points on one line whose products round apart.
  let e = 2.220446049250313e-16
  assert_eq(orient(0.5, 0.5, 12.0, 12.0, 24.0, 24.0), 0.0)
  assert_true(orient(0.5 + e, 0.5, 12.0, 12.0, 24.0, 24.0) < 0.0)
  assert_true(orient(0.5, 0.5 + e, 12.0, 12.0, 24.0, 24.0) > 0.0)
  // Four points on one circle, and one moved a rounding off it either way.
  let on = (x : Double) => in_circle(1.0, 0.0, 0.0, 1.0, -1.0, 0.0, 0.0, x)
  assert_eq(on(-1.0), 0.0)
  assert_true(on(-1.0 + e) > 0.0)
  assert_true(on(-1.0 - 2.0 * e) < 0.0)
}
