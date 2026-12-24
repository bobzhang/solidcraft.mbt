// The ridges and points are tests of the original (solidcore-ops/tests/blend.rs:
// `blends_taking_a_polygon_top_whole_at_its_limit_build_its_ridge_or_apex` and
// `a_face_at_its_limit_gives_no_radius_to_edges_asked_another`; crates/engine/src/tests/
// blend_fit.rs: `a_reduced_top_round_at_half_the_width_saved_by_0_69_0_keeps_its_size`). The
// others are new in this port, with volumes in closed form; that SolidCraft's app builds such
// bodies, and with these counts, was asked of it.

///|
fn block_with(size : @values.Vec3) -> @brep.Brep raise {
  @primitives.make_box(v3(0.0, 0.0, 0.0), size).brep
}

///|
/// The middles of a block's edges, those at its top first, then its uprights and its bottom's.
fn block_edges(s : @values.Vec3) -> Array[@values.Vec3] {
  let level = (z : Double) => {
    [
      v3(0.5 * s.x, 0.0, z),
      v3(s.x, 0.5 * s.y, z),
      v3(0.5 * s.x, s.y, z),
      v3(0.0, 0.5 * s.y, z),
    ]
  }
  let up = 0.5 * s.z
  let uprights = [
    v3(0.0, 0.0, up),
    v3(s.x, 0.0, up),
    v3(s.x, s.y, up),
    v3(0.0, s.y, up),
  ]
  [..level(s.z), ..uprights, ..level(0.0)]
}

///|
fn same_to(got : Double, want : Double, part : Double) -> Unit raise {
  guard (got - want).abs() <= part * want.abs() else {
    fail("\{got}, want \{want}")
  }
}

///|
fn kernel_counts(b : @brep.Brep) -> (Int32, Int32, Int32) {
  (b.faces.length(), b.edges.length(), b.vertices.length())
}

///|
/// Four top edges of a block rounded at half its width: the round's volume at its limit.
fn roof_round(s : @values.Vec3) -> Double {
  let (l, w, h) = (s.x, s.y, s.z)
  let r = 0.5 * w
  l * w * (h - r) + PI * r * r * (l - w) / 2.0 + 8.0 * r * r * r / 3.0
}

///|
test "blends that take a block's top whole build its ridge or its point" {
  // the block, whether rounded, its counts, and how far under the limit besides a billionth
  let cases : Array[(@values.Vec3, Bool, (Int32, Int32, Int32), Array[Double])] = [
    (v3(30.0, 20.0, 15.0), false, (9, 17, 10), [1.0e-6, 1.0e-5, 3.0e-5]),
    (v3(30.0, 20.0, 15.0), true, (9, 17, 10), [1.0e-6, 1.0e-5]),
    (v3(30.0, 30.0, 20.0), false, (9, 16, 9), [1.0e-6, 1.0e-5]),
    (v3(30.0, 30.0, 20.0), true, (9, 16, 9), [1.0e-6, 1.0e-5]),
  ]
  for c in cases {
    let (s, round, counts, under) = c
    let top = EdgePicks::at(block_edges(s)[:4].to_owned())
    let limit = 0.5 * s.y
    let sizes = [
      limit * (1.0 - 1.0e-9),
      limit,
      limit * (1.0 + 1.0e-9),
      ..under.map(d => limit - d),
    ]
    for size in sizes {
      let body = block_with(s)
      let made = if round {
        fillet(body, top, size).body
      } else {
        chamfer(body, top, size).body
      }
      let q = if size < limit { size } else { limit }
      let want = if round {
        roof_round(s)
      } else {
        s.x * s.y * s.z - q * q * (s.x + s.y) + 4.0 * q * q * q / 3.0
      }
      assert_eq(kernel_counts(made), counts)
      same_to(measure(made).0, want, 1.0e-8)
    }
  }
}

///|
test "a top round of half the width is not reduced" {
  let s = v3(30.0, 20.0, 15.0)
  for r in [10.0, 9.999999] {
    let made = fillet_to_fit(
      block_with(s),
      EdgePicks::at(block_edges(s)[:4].to_owned()),
      r,
    )
    same_to(measure(made.body).0, roof_round(s), 1.0e-6)
    assert_eq(made.warning, "")
  }
}

///|
test "a rib and a slot rounded by half their width" {
  let s = v3(30.0, 5.2, 12.0)
  let e = block_edges(s)
  let r = 2.6
  let rib = fillet(block_with(s), EdgePicks::at([e[0], e[2]]), r).body
  same_to(
    measure(rib).0,
    30.0 * (5.2 * 12.0 - (2.0 - 0.5 * PI) * r * r),
    1.0e-12,
  )
  assert_eq(kernel_counts(rib), (7, 15, 10))
  // sizes that aren't alike, one after the other
  let one = chamfer(block_with(s), EdgePicks::at([e[0]]), 1.7).body
  let both = chamfer(one, EdgePicks::at([e[2]]), 3.5).body
  same_to(
    measure(both).0,
    30.0 * (5.2 * 12.0 - 0.5 * (1.7 * 1.7 + 3.5 * 3.5)),
    1.0e-12,
  )
  let block = block_with(v3(30.0, 20.0, 12.0))
  let slot = @primitives.make_box(v3(-1.0, 7.0, 5.0), v3(32.0, 5.2, 8.0)).brep
  let (cut, _) = combined(block, slot, Difference)
  let floor = EdgePicks::at([v3(15.0, 7.0, 5.0), v3(15.0, 12.2, 5.0)])
  let made = fillet(cut, floor, r).body
  same_to(
    measure(made).0,
    30.0 * (20.0 * 12.0 - 5.2 * 7.0 + (2.0 - 0.5 * PI) * r * r),
    1.0e-12,
  )
}

///|
/// A square tube 30 wide, `w` thick on three sides and `u` on the fourth, 14 high.
fn square_tube(
  w : Double,
  u : Double,
) -> (@brep.Brep, Array[@values.Vec3]) raise {
  let s = v3(30.0, 30.0, 14.0)
  let size = v3(30.0 - 2.0 * w, 30.0 - w - u, 16.0)
  let hole = @primitives.make_box(v3(w, w, -1.0), size).brep
  let (body, _) = combined(block_with(s), hole, Difference)
  let (x, y) = (w + 0.5 * size.x, w + 0.5 * size.y)
  let edges = [
    ..block_edges(s)[:4].to_owned(),
    v3(x, w, 14.0),
    v3(30.0 - w, y, 14.0),
    v3(x, 30.0 - u, 14.0),
    v3(w, y, 14.0),
  ]
  (body, edges)
}

///|
test "the rim of a tube rounded by half its wall" {
  // the outer round's corners give back what the inner round's take twice
  let w = 3.0
  let r = 1.5
  let (body, edges) = square_tube(w, w)
  let made = fillet(body, EdgePicks::at(edges), r).body
  let ring = 4.0 * (30.0 - w) * (w * 14.0 - (2.0 - 0.5 * PI) * r * r)
  same_to(measure(made).0, ring, 1.0e-12)
  // where one wall is thicker some of the top is left over it
  let (body, edges) = square_tube(w, 5.0)
  let made = chamfer(body, EdgePicks::at(edges), r).body
  let flat = made.faces
    .iter()
    .filter(f => {
      f.surface is Plane(..) &&
      f.loops
      .iter()
      .all(l => {
        l is Edges(edges~) &&
        edges
        .iter()
        .all(q => {
          (made.vertices[made.edges[q.edge].vertices.0].point.z - 14.0).abs() <
          1.0e-9
        })
      })
    })
    .count()
  assert_eq(flat, 1)
  let whole = 14.0 * (900.0 - 24.0 * 22.0)
  let outer = 0.5 * r * r * 120.0 - 4.0 * r * r * r / 3.0
  let inner = 0.5 * r * r * 2.0 * (24.0 + 22.0) + 4.0 * r * r * r / 3.0
  same_to(measure(made).0, whole - outer - inner, 1.0e-12)
}

///|
test "the rim of a round tube rounded by half its wall" {
  let cylinder = (z : Double, r : Double, h : Double) => {
    @primitives.make_cylinder(v3(0.0, 0.0, z), v3(0.0, 0.0, 1.0), r, h).brep
  }
  let (body, _) = combined(
    cylinder(0.0, 9.0, 15.0),
    cylinder(-1.0, 6.5, 17.0),
    Difference,
  )
  let rims = EdgePicks::at([v3(9.0, 0.0, 15.0), v3(6.5, 0.0, 15.0)])
  let r = 1.25
  let want = 2.0 * PI * 7.75 * (2.5 * (15.0 - r) + 0.5 * PI * r * r)
  same_to(measure(fillet(body, rims, r).body).0, want, 1.0e-12)
  // and made to fit
  let fitted = fillet_to_fit(body, rims, 2.0)
  same_to(measure(fitted.body).0, want, 1.0e-12)
  assert_eq(
    fitted.warning,
    "the radius is reduced to 1.25 mm, the largest that fits these edges",
  )
}

///|
test "all edges of a plate rounded by half its thickness" {
  // a slab with a half round all about it
  let s = v3(4.0, 18.0, 12.0)
  let r = 2.0
  let made = fillet(block_with(s), EdgePicks::at(block_edges(s)), r).body
  // every point within r of the rectangle that is left of its middle
  let (a, b) = (14.0, 8.0)
  let want = 2.0 * r * a * b + PI * r * r * (a + b) + 4.0 / 3.0 * PI * r * r * r
  same_to(measure(made).0, want, 1.0e-12)
  let shown = @counts.merged(made)
  assert_eq((shown.faces, shown.edges, shown.vertices), (14, 28, 16))
}

///|
test "where balls would take a face whole there is no round" {
  let none = (body : @brep.Brep, at_ : Array[@values.Vec3], r : Double) => {
    let made = Some(fillet(body, EdgePicks::at(at_), r)) catch { _ => None }
    assert_true(made is None)
  }
  let cube = v3(8.0, 8.0, 8.0)
  none(block_with(cube), block_edges(cube), 4.0)
  let post = v3(8.0, 8.0, 14.0)
  none(block_with(post), block_edges(post), 4.0)
  none(block_with(post), block_edges(post)[:8].to_owned(), 4.0)
  // a pocket's floor: valleys
  let (pocket, _) = combined(
    block_with(v3(30.0, 24.0, 14.0)),
    @primitives.make_box(v3(3.0, 8.0, 8.0), v3(24.0, 6.0, 7.0)).brep,
    Difference,
  )
  let floor = [
    v3(15.0, 8.0, 8.0),
    v3(15.0, 14.0, 8.0),
    v3(3.0, 11.0, 8.0),
    v3(27.0, 11.0, 8.0),
  ]
  none(pocket, floor, 3.0)
  assert_true(
    measure(fillet(pocket, EdgePicks::at(floor), 2.9).body).0 >
    measure(pocket).0,
  )
  // past half, by a little and by more
  let s = v3(30.0, 5.2, 12.0)
  let e = block_edges(s)
  for r in [2.6001, 3.0] {
    none(block_with(s), [e[0], e[2]], r)
  }
}
