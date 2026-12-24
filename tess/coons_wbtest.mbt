// The tests of `solidcore-tess/src/mesher/coons.rs`.

///|
/// Points of (u, v) in the plane z = 0.
fn flat_points(uv : Array[@values.Vec2]) -> Array[@values.Vec3] {
  uv.map(p => @values.Vec3::{ x: p.x, y: p.y, z: 0.0, })
}

///|
fn blend(b : Array[@values.Vec2], max_points : Int32, h : Double) -> Layout? {
  coons(b, flat_points(b), { x: 1.0, y: 1.0, }, max_points, h, None)
}

///|
/// A trapezoid (a strip with mitred ends), counter-clockwise, `k` nodes per side.
fn trapezoid(k : Int32) -> Array[@values.Vec2] {
  let corners = points([(0.0, 0.0), (10.0, 0.0), (8.0, 2.0), (2.0, 2.0)])
  let b = []
  for w in 0..<4 {
    let p = corners[w]
    let q = corners[(w + 1) % 4]
    for i in 0..<k {
      let f = i.to_double() / k.to_double()
      b.push(p + (q - p).scale(f))
    }
  }
  b
}

///|
test "trapezoid_is_tiled_exactly" {
  for k in [2, 5] {
    for reverse in [false, true] {
      let b = if reverse { trapezoid(k).rev() } else { trapezoid(k) }
      guard! blend(b, 10000, 1.0) is Some((extra, tris))
      assert_true((covered(b + extra, tris) - 16.0).abs() < 1.0e-9)
    }
  }
}

///|
/// Opposite sides with different node counts (20 against 4): the interior grid takes the
/// larger side's level (a tessellator's inner level), so the dense side meets it node for
/// node and the sparse side steps down to it through a transition row. Covered exactly,
/// nothing missing or doubled.
test "the_interior_level_is_the_larger_sides_and_the_sparser_side_steps_down" {
  // A 4 × 4 square: bottom in 20 segments, the other sides in 4.
  let b = Array::makei(20, k => v2(k.to_double() * 0.2, 0.0))
  for k in 0..<4 {
    b.push(v2(4.0, k.to_double()))
  }
  for k in 0..<4 {
    b.push(v2(4.0 - k.to_double(), 4.0))
  }
  for k in 0..<4 {
    b.push(v2(0.0, 4.0 - k.to_double()))
  }
  guard! blend(b, 10000, 1.0) is Some((extra, tris))
  // Level 20 along s (the bottom's), 4 along t: 19 × 3 interior points; plus the
  // transition row by the 4-segment top (√(4 · 20) ≈ 9 segments: 8 points).
  assert_eq(extra.length(), 19 * 3 + 8)
  // Every inner side shared by two triangles, every boundary side used once.
  check_cover(b, [(0, b.length())], 16.0, (extra, tris))
}

///|
test "five_corners_is_not_a_coons_patch" {
  let b = points([(0.0, 0.0), (1.0, 0.0), (1.0, 0.5), (0.5, 1.0), (0.0, 1.0)])
  assert_true(blend(b, 100, 1.0) is None)
}

///|
/// A planar strip with a fillet at one end and a chamfer at the other, in mm (a face of
/// robustness seed 33): its corners make the one-segment chamfer a side facing the long one,
/// and at some target sides the blend folds beside the chamfer. The transition row's end
/// triangles are turned like its zips, never to fit the blend, so a fold leaves a triangle
/// inverted and the blend is refused; any blend given covers the loop exactly once.
test "a_blend_folding_beside_a_short_side_is_refused_not_overlapped" {
  let b = points([
    (24.0, 3.015),
    (23.0, 4.4292),
    (16.6667, 4.4292),
    (10.3333, 4.4292),
    (4.0, 4.4292),
    (4.0, 3.015),
    (4.0002, 2.9836),
    (4.001, 2.952),
    (4.0023, 2.9201),
    (4.004, 2.888),
    (4.0064, 2.8556),
    (4.0092, 2.8231),
    (4.0127, 2.7905),
    (4.0167, 2.7577),
    (4.0213, 2.7248),
    (4.0265, 2.6919),
    (4.0322, 2.6589),
    (4.0386, 2.6259),
    (4.0456, 2.5929),
    (4.0532, 2.56),
    (4.0614, 2.5272),
    (4.0702, 2.4945),
    (4.0797, 2.4619),
    (4.0897, 2.4295),
    (4.1004, 2.3974),
    (4.1117, 2.3655),
    (4.1236, 2.3339),
    (4.1362, 2.3026),
    (4.1493, 2.2717),
    (4.163, 2.2412),
    (4.1773, 2.2111),
    (4.1922, 2.1814),
    (4.2076, 2.1523),
    (4.2236, 2.1237),
    (4.2402, 2.0956),
    (4.2573, 2.0681),
    (4.2748, 2.0412),
    (4.2929, 2.015),
    (4.3114, 1.9895),
    (4.3304, 1.9646),
    (4.3499, 1.9405),
    (4.3697, 1.9171),
    (4.3899, 1.8945),
    (4.4105, 1.8726),
    (4.4315, 1.8516),
    (4.4528, 1.8313),
    (4.4744, 1.8119),
    (4.4962, 1.7934),
    (4.5184, 1.7757),
    (4.5407, 1.7588),
    (4.5633, 1.7428),
    (4.586, 1.7277),
    (4.6089, 1.7135),
    (4.6319, 1.7001),
    (4.655, 1.6876),
    (4.6783, 1.676),
    (4.7015, 1.6653),
    (4.7248, 1.6554),
    (4.7482, 1.6464),
    (4.7715, 1.6382),
    (4.7948, 1.6309),
    (4.818, 1.6244),
    (4.8412, 1.6188),
    (4.8643, 1.6139),
    (4.8873, 1.6098),
    (4.9101, 1.6065),
    (4.9329, 1.604),
    (4.9554, 1.6022),
    (4.9778, 1.6012),
    (5.0, 1.6008),
    (11.3333, 1.6008),
    (17.6667, 1.6008),
    (24.0, 1.6008),
  ])
  let loop_area = polygon_area(b)
  for h in [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 3.0, 4.0, 6.0, 8.0] {
    guard blend(b, 100000, h) is Some((extra, tris)) else { continue }
    assert_true(
      (covered(b + extra, tris) - loop_area).abs() < 1.0e-9 * loop_area,
    )
    let seen = Map([])
    for t in tris {
      for s in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] {
        assert_false(seen.contains(s))
        seen[s] = ()
      }
    }
  }
}
