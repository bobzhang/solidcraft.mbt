///|
/// The largest circle inside a region, which bounds how far a taper can go.
test "inradius of rectangles, circles and rings" {
  let near = (a : Double, b : Double) => {
    close(a, b, 1.0e-3 * (if b > 1.0 { b } else { 1.0 }))
  }
  let rect = @values.Loop2::polygon([
    v(0.0, 0.0),
    v(10.0, 0.0),
    v(10.0, 4.0),
    v(0.0, 4.0),
  ])
  assert_true(near(solid(rect).inradius(1.0e-3), 2.0))
  assert_true(near(rect.inradius(1.0e-3), 2.0))
  assert_true(near(solid(circle(v(3.0, -2.0), 5.0)).inradius(1.0e-4), 5.0))
  // A ring 10 to 6: the material is 4 wide (radius 2); the hole alone has radius 6.
  let ring : @values.Region2 = {
    outer: circle(zero, 10.0),
    holes: [circle(zero, 6.0).reversed()],
  }
  assert_true(near(ring.inradius(1.0e-4), 2.0))
  assert_true(near(ring.holes[0].inradius(1.0e-4), 6.0))
  assert_eq(solid({ segs: [], }).inradius(1.0e-3), 0.0)
}

///|
test "regions are apart only when nothing meets or holds another" {
  let gap = 1.0e-3
  let apart = regions => @profile.regions_apart(regions, gap)
  let sq = (x, y, size) => solid(square(x, y, size))
  // Side by side, a millimetre apart.
  assert_true(apart([sq(0.0, 0.0, 5.0), sq(6.0, 0.0, 5.0)]))
  // Touching along a side, or at a corner, or closer than the gap: not apart.
  assert_false(apart([sq(0.0, 0.0, 5.0), sq(5.0, 0.0, 5.0)]))
  assert_false(apart([sq(0.0, 0.0, 5.0), sq(5.0, 5.0, 5.0)]))
  assert_false(apart([sq(0.0, 0.0, 5.0), sq(5.0005, 0.0, 5.0)]))
  // Overlapping, or one inside another: not apart.
  assert_false(apart([sq(0.0, 0.0, 5.0), sq(3.0, 3.0, 5.0)]))
  assert_false(apart([sq(0.0, 0.0, 10.0), sq(2.0, 2.0, 2.0)]))
  // Inside another's hole, clear of its edge: apart (a letter in the middle of an
  // O).
  let ring : @values.Region2 = {
    outer: square(0.0, 0.0, 10.0),
    holes: [square(2.0, 2.0, 6.0).reversed()],
  }
  assert_true(apart([ring, sq(4.0, 4.0, 2.0)]))
  // Filling the hole: its edge is the hole's.
  assert_false(apart([ring, sq(2.0, 2.0, 6.0)]))
  // Curved boundaries: two circles a little apart, then touching.
  let disc = x => solid(circle(v(x, 0.0), 1.0))
  assert_true(apart([disc(0.0), disc(2.01)]))
  assert_false(apart([disc(0.0), disc(2.0)]))
  // Nothing to compare, and nonsense gaps.
  assert_true(apart([]) && apart([sq(0.0, 0.0, 1.0)]))
  assert_false(
    @profile.regions_apart([sq(0.0, 0.0, 1.0), sq(5.0, 0.0, 1.0)], nan),
  )
}

///|
type Triangle = (@values.Vec2, @values.Vec2, @values.Vec2)

///|
/// IEEE 754's total order.
fn total(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// The triangles of `r` by testing every edge against every slab.
fn every_edge(r : @values.Region2, tol : Double) -> Array[Triangle] {
  let edges = []
  for l in r.loops() {
    for edge in l.polyline(tol).edges() {
      let (a, b) = edge
      if (a.y - b.y).abs() > 1.0e-12 {
        edges.push(if a.y < b.y { (a, b) } else { (b, a) })
      }
    }
  }
  let heights = []
  for e in edges {
    heights.push(e.0.y)
    heights.push(e.1.y)
  }
  heights.sort_by(total)
  let ys = [heights[0]]
  for y in heights {
    if (y - ys[ys.length() - 1]).abs() >= 1.0e-12 {
      ys.push(y)
    }
  }
  let x_at = (e : (@values.Vec2, @values.Vec2), y : Double) => {
    e.0.x + (y - e.0.y) / (e.1.y - e.0.y) * (e.1.x - e.0.x)
  }
  let out = []
  for i in 1..<ys.length() {
    let (y0, y1) = (ys[i - 1], ys[i])
    let ym = (y0 + y1) * 0.5
    // (No two edges of these outlines cross a slab's middle at one place, so the
    // order of equals does not matter here.)
    let span = edges.filter(e => e.0.y <= ym && e.1.y >= ym)
    span.sort_by((a, b) => total(x_at(a, ym), x_at(b, ym)))
    for k in 0..<(span.length() / 2) {
      let (l, r) = (span[2 * k], span[2 * k + 1])
      let (a, b) = (v(x_at(l, y0), y0), v(x_at(r, y0), y0))
      let (c, d) = (v(x_at(r, y1), y1), v(x_at(l, y1), y1))
      out.push((a, b, c))
      out.push((a, c, d))
    }
  }
  out
}

///|
/// The sweep visits only the edges crossing each slab; it must give the triangles
/// that testing every edge against every slab gives, for a finely sampled ring too.
test "the triangulation sweep matches every edge against every slab" {
  let comb = @values.Loop2::polygon([
    v(0.0, 0.0),
    v(9.0, 0.0),
    v(9.0, 6.0),
    v(7.0, 2.0),
    v(5.0, 7.0),
    v(3.0, 2.5),
    v(1.0, 6.0),
  ])
  let ring : @values.Region2 = {
    outer: circle(zero, 45.0),
    holes: [circle(zero, 40.0).reversed()],
  }
  let holed : @values.Region2 = {
    outer: comb,
    holes: [circle(v(4.5, 1.2), 0.6).reversed()],
  }
  for pair in [(holed, 1.0e-3), (ring, 1.0e-4)] {
    let (r, tol) = pair
    let tris = r.triangulate(tol)
    assert_true(tris.length() > 100)
    assert_true(tris == every_edge(r, tol))
  }
}

///|
/// A plate with two round holes and a triangular one, and a disc, at random points
/// (fixed seed), at each loop's polyline corners and on its segments, at the holes'
/// centres, and at points that are not finite or huge.
test "a prepared region answers as its loops' polylines do" {
  let regions : Array[@values.Region2] = [
    {
      outer: square(0.0, 0.0, 40.0),
      holes: [
        circle(v(10.0, 10.0), 3.0),
        circle(v(25.0, 15.0), 2.5),
        @values.Loop2::polygon([v(30.0, 22.0), v(36.0, 22.0), v(33.0, 27.0)]),
      ],
    },
    solid(circle(v(5.0, 5.0), 4.0)),
  ]
  let mut seed = 29950UL
  let unit = () => {
    seed = seed * 6364136223846793005UL + 1442695040888963407UL
    (seed >> 11).to_double() / 9007199254740992.0
  }
  let points = []
  for _ in 0..<400 {
    let x = 50.0 * unit() - 5.0
    points.push(v(x, 50.0 * unit() - 5.0))
  }
  for r in regions {
    for l in r.loops() {
      points.append(l.polyline(1.0e-3).items)
      for s in l.segs {
        for t in [0.0, 0.25, 0.5] {
          points.push(s.point_at(t))
        }
      }
    }
  }
  points.append([
    v(10.0, 10.0),
    v(25.0, 15.0),
    v(nan, 1.0),
    v(inf, 1.0),
    v(1.0e300, 1.0),
  ])
  let mut inside = 0
  for r in regions {
    let prepared = r.prepared()
    for p in points {
      let want = r.outer.polyline(1.0e-3).contains(p) &&
        !r.holes.any(h => h.polyline(1.0e-3).contains(p))
      assert_eq(prepared.contains(p), want)
      assert_eq(r.contains(p), want)
      if want {
        inside += 1
      }
    }
  }
  assert_true(inside > 50, msg="\{inside}")
}

///|
test "triangulated area" {
  let r : @values.Region2 = {
    outer: @values.Loop2::polygon([
      v(0.0, 0.0),
      v(10.0, 0.0),
      v(10.0, 8.0),
      v(5.0, 3.0),
      v(0.0, 8.0),
    ]),
    holes: [circle(v(3.0, 1.5), 1.0).reversed()],
  }
  let tris = r.triangulate(1.0e-3)
  let mut area = 0.0
  for t in tris {
    let (a, b, c) = t
    let twice = (b - a).cross(c - a).abs()
    area += twice * 0.5
    let m = (a + b + c).over(3.0)
    assert_true(twice < 1.0e-12 || r.contains(m))
  }
  // The circle is a polyline within the tolerance, so the areas agree to about that.
  assert_true(close(area, r.area(), 1.0e-3 * r.area()))
}

///|
test "areas" {
  let sq = @values.Loop2::polygon([
    v(0.0, 0.0),
    v(4.0, 0.0),
    v(4.0, 3.0),
    v(0.0, 3.0),
  ])
  assert_true(close(sq.signed_area(), 12.0, 1.0e-12))
  assert_true(close(sq.reversed().signed_area(), -12.0, 1.0e-12))
  let c = circle(v(5.0, 5.0), 2.0)
  assert_true(close(c.signed_area(), PI * 4.0, 1.0e-9))
  assert_true(c.is_closed(1.0e-9))
  let r : @values.Region2 = {
    outer: circle(zero, 10.0),
    holes: [circle(zero, 5.0).reversed()],
  }
  assert_true(close(r.area(), PI * 75.0, 1.0e-9))
  assert_true(r.contains(r.interior_point()))
  assert_true(sq.contains(v(1.0, 1.0)) && !sq.contains(v(5.0, 1.0)))
  assert_true(sq.centroid().dist(v(2.0, 1.5)) < 1.0e-9)
}

///|
/// A profile far from the origin has the area and centre it has at the origin: they
/// are summed about a point of the loop, not about the origin, whose terms are the
/// distance squared (and cubed) and round away a small loop's digits.
test "areas and centres far from the origin" {
  for far in [0.0, 1.0e3, 1.0e5, 1.0e7] {
    let o = v(far, 0.7 * far)
    let outer = square(o.x, o.y, 10.0)
    let plate : @values.Region2 = {
      outer,
      holes: [square(o.x + 2.0, o.y + 2.0, 2.0).reversed()],
    }
    let ring = circle(o + v(5.0, 5.0), 5.0)
    let tiny = square(o.x, o.y, 0.01)
    assert_true(close(outer.signed_area(), 100.0, 1.0e-6), msg="\{far}")
    assert_true(close(tiny.signed_area(), 1.0e-4, 1.0e-8), msg="\{far}")
    assert_true(close(ring.signed_area(), 25.0 * PI, 1.0e-6), msg="\{far}")
    assert_true(close(plate.area(), 96.0, 1.0e-6), msg="\{far}")
    let middle = v(5.0, 5.0)
    assert_true((outer.centroid() - o).dist(middle) < 1.0e-6, msg="\{far}")
    assert_true((ring.centroid() - o).dist(middle) < 1.0e-6, msg="\{far}")
    // (100 * 5 - 4 * 3) / 96 on each axis.
    let want = 488.0 / 96.0
    assert_true(
      (plate.centroid() - o).dist(v(want, want)) < 1.0e-6,
      msg="\{far}",
    )
  }
}
