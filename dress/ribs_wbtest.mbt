// New in this port, not ported: chamfers under ribs, against what SolidCraft's app (0.70.0) gives.

///|
/// A block from the origin with boxes and posts put on it.
fn with_ribs(
  size : @values.Vec3,
  ribs : Array[(@values.Vec3, @values.Vec3)],
  posts~ : Array[(@values.Vec3, Double)] = [],
) -> @brep.Brep raise {
  let mut body = @primitives.make_box(v3(0.0, 0.0, 0.0), size).brep
  for p in posts {
    let post = @primitives.make_cylinder(p.0, v3(0.0, 0.0, 1.0), p.1, 5.0).brep
    body = combined(body, post, Union).0
  }
  for r in ribs {
    body = combined(body, @primitives.make_box(r.0, r.1).brep, Union).0
  }
  body
}

///|
test "a chamfer under ribs that begin within its band" {
  for
    case in [
      // f462002, f462046
      (
        v3(20.0, 9.0, 10.0),
        [(v3(11.5, 0.827, 9.0), v3(0.67, 8.173, 4.0))],
        [],
        1.3,
        1799.52773,
        976.7713726217,
        13,
      ),
      (
        v3(21.0, 13.0, 10.0),
        [(v3(11.0, 1.319, 9.0), v3(1.23, 11.681, 4.0))],
        [],
        2.4,
        2712.62289,
        1270.84162354,
        13,
      ),
      // three ribs, and a rib beside a free post with flat sides (vi-across3-02, vi-beside-02)
      (
        v3(24.469722, 16.074821, 10.336707),
        [
          (v3(5.210895, 0.567457, 9.336707), v3(1.117406, 15.507364, 3.323824)),
          (v3(9.91481, 1.642275, 9.336707), v3(2.002341, 14.432546, 6.930094)),
          (v3(15.146609, 1.63683, 9.336707), v3(1.129067, 14.437991, 3.881658)),
        ],
        [],
        2.292867,
        4260.20048866,
        1956.61128003,
        25,
      ),
      (
        v3(30.661164, 20.313592, 9.616715),
        [
          (v3(6.0, 0.481097, 8.616715), v3(1.5, 19.832495, 5.0)),
          (v3(16.0, 1.381458, 8.616715), v3(1.017291, 1.017291, 5.0)),
        ],
        [],
        1.939771,
        6055.10909377,
        2379.94200204,
        19,
      ),
      // one with a round nose (vi-nose-09)
      (
        v3(38.875955, 22.982678, 10.814801),
        [(v3(13.234766, 1.200553, 9.814801), v3(2.201106, 21.782125, 5.0))],
        [(v3(14.335319, 1.200553, 9.814801), 1.100553)],
        2.627673,
        9727.91535693,
        3265.15907691,
        13,
      ),
    ] {
    let (size, ribs, posts, d, volume, area, faces) = case
    let body = with_ribs(size, ribs, posts~)
    let made = chamfer(body, at_points([(2.0, 0.0, size.z)]), d).body
    let (v, a) = measure(made)
    // (their sizes are rounded to six places here)
    assert_true((v - volume).abs() < 1.0e-6 * volume)
    assert_true((a - area).abs() < 1.0e-6 * area)
    assert_eq(made.faces.length(), faces)
  }
}

///|
/// The original refuses these.
test "a chamfer under a rib along it, and a round under one across it" {
  let along = with_ribs(v3(39.0, 17.0, 9.0), [
    (v3(0.0, 0.84, 8.0), v3(14.7, 0.64, 5.0)),
  ])
  refused_too_large(() => chamfer(along, at_points([(37.0, 0.0, 9.0)]), 1.06))
  let across = with_ribs(v3(20.0, 9.0, 10.0), [
    (v3(11.5, 0.827, 9.0), v3(0.67, 8.173, 4.0)),
  ])
  refused_too_large(() => fillet(across, at_points([(2.0, 0.0, 10.0)]), 1.3))
}
