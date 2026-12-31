// The original's tests of beads that meet at a corner, with their numbers
// (`solidcore/crates/solidcore-ops/tests/bead.rs`, `crates/feature-weld/src/weld_build_tests.rs`).

///|
const QUARTER = 1.5707963267948966

///|
/// The corners told of a bead: where, how they are turned, whether a mitre fits.
fn corners_of(b : @beads.Built) -> Array[(Vec3, String, Bool)] {
  b.notices.filter_map(n => {
    match n {
      Corner(at~, corners~, swaps~) => Some((at, corners, swaps))
      _ => None
    }
  })
}

///|
/// A block of 20 on a plate, its feet from (40, 40) to (60, 60) at 10.
fn block_on_plate() -> Array[(String, @brep.Brep)] raise {
  [
    ("plate", block([0.0, 0.0, 0.0], [100.0, 100.0, 10.0])),
    ("block", block([40.0, 40.0, 10.0], [60.0, 60.0, 30.0])),
  ]
}

///|
test "beads round an outside corner wrap by default and mitre when asked" {
  let parts = block_on_plate()
  let whole = op(parts[0].1, parts[1].1, Union)
  let z = 6.0
  let along = z * z * 20.0
  for one in [false, true] {
    let (parts, name) = if one {
      ([("part", whole)], "part")
    } else {
      (parts, "block")
    }
    let body = parts[parts.length() - 1].1
    let line = [
      edge(name, body, [50.0, 40.0, 10.0]),
      edge(name, body, [40.0, 50.0, 10.0]),
    ]
    for
      way in [
        ("", along + z * z / 2.0 * (z / 3.0) * QUARTER, "wrapped"),
        ("mitred", along + z * z * z / 3.0, "mitred"),
      ] {
      let s = fillet([("z", z)], line, edit=s => {
        ..flat_by_leg(s),
        corners: way.0,
      })
      let got = built(s, parts)
      assert_eq(got.beads.length(), 1)
      assert_true(near(volume(got.beads), way.1, 1.0e-6 * way.1))
      assert_true(
        corners_of(got) is [(at, corners, true)] &&
        corners == way.2 &&
        near(at.x, 40.0, 1.0e-9) &&
        near(at.y, 40.0, 1.0e-9),
      )
    }
  }
}

///|
test "single outside corners meet as asked and are told" {
  let parts = block_on_plate()
  let body = parts[1].1
  let line = [
    edge("block", body, [50.0, 40.0, 10.0]),
    edge("block", body, [60.0, 50.0, 10.0]),
    edge("block", body, [50.0, 60.0, 10.0]),
    edge("block", body, [40.0, 50.0, 10.0]),
  ]
  let z = 6.0
  let s = fillet([("z", z)], line, edit=s => {
    ..flat_by_leg(s),
    corners_at: [{ at: at([60.0, 60.0, 10.0]), corners: "mitred", }],
  })
  let got = built(s, parts)
  assert_eq(got.beads.length(), 1)
  let wrap = z * z / 2.0 * (z / 3.0) * QUARTER
  let want = 4.0 * z * z / 2.0 * 20.0 + 3.0 * wrap + z * z * z / 3.0
  assert_true(near(volume(got.beads), want, 1.0e-6 * want))
  let corners = corners_of(got)
  assert_eq(corners.length(), 4)
  assert_true(corners.all(c => c.2))
  assert_true(
    corners.filter(c => c.1 == "mitred") is [(at, _, _)] &&
    near(at.x, 60.0, 1.0e-9) &&
    near(at.y, 60.0, 1.0e-9),
  )
}

///|
test "a fillet on edges meeting at outside corners closes the corners" {
  // SM47 (B7)
  let plate = block([-20.0, -20.0, -2.0], [40.0, 30.0, 0.0])
  let cover = block([0.0, 0.0, 0.0], [20.0, 10.0, 8.0])
  let line = [
    edge("cover", cover, [10.0, 0.0, 0.0]),
    edge("cover", cover, [20.0, 5.0, 0.0]),
    edge("cover", cover, [10.0, 10.0, 0.0]),
    edge("cover", cover, [0.0, 5.0, 0.0]),
  ]
  let s = fillet([("a", 1.4)], line, edit=s => { ..s, face: "flat", })
  let got = built(s, [("cover", cover), ("plate", plate)])
  let v = volume(got.beads)
  assert_eq(got.beads.length(), 1)
  assert_true(v >= 118.6 && v < 140.0)
}

///|
test "beads that meet at an inside corner are joined as they are" {
  let plate = block([0.0, 0.0, 0.0], [100.0, 100.0, 10.0])
  let long = block([40.0, 40.0, 10.0], [60.0, 80.0, 30.0])
  let wide = block([40.0, 40.0, 10.0], [80.0, 60.0, 30.0])
  let part = op(op(plate, long, Union), wide, Union)
  let z = 6.0
  let line = [
    edge("part", part, [60.0, 70.0, 10.0]),
    edge("part", part, [70.0, 60.0, 10.0]),
  ]
  let s = fillet([("z", z)], line, edit=flat_by_leg)
  let got = built(s, [("part", part)])
  assert_eq(got.beads.length(), 1)
  assert_true(corners_of(got).is_empty())
  // two runs of 20, what both fill counted once
  let want = z * z / 2.0 * 40.0 - z * z * z / 3.0
  assert_true(near(volume(got.beads), want, 1.0e-6 * want))
}

///|
test "a fillet all around a web shorter than its base runs round its ends" {
  let solid = block([-4.0, -10.0, 8.0], [4.0, 10.0, 40.0])
  let hollow = block([-2.0, -8.0, 7.0], [2.0, 8.0, 41.0])
  let base = block([-30.0, -20.0, 0.0], [30.0, 20.0, 8.0])
  for web in [solid, op(solid, hollow, Difference)] {
    let faces = [
      face("web", web, [1.0, 0.0, 0.0], [4.0, 0.0, 20.0]),
      face("base", base, [0.0, 0.0, 1.0], [15.0, 0.0, 8.0]),
    ]
    let foot = [edge("web", web, [4.0, 0.0, 8.0])]
    for
      case in [
        (faces, ("z", 4.0), 4.0),
        (foot, ("a", 3.0), 3.0 * 1.4142135623730951),
      ] {
      let (line, size, z) = case
      let s = fillet([size], line, edit=s => {
        ..s,
        face: "flat",
        all_around: true,
      })
      let got = built(s, [("web", web), ("base", base)])
      assert_eq(got.beads.length(), 1)
      let (lo, hi) = box_of(got.beads[0])
      assert_true(near(lo.x, -4.0 - z, 1.0e-3) && near(hi.x, 4.0 + z, 1.0e-3))
      assert_true(near(lo.y, -10.0 - z, 1.0e-3) && near(hi.y, 10.0 + z, 1.0e-3))
      assert_true(near(lo.z, 8.0, 1.0e-3) && near(hi.z, 8.0 + z, 1.0e-3))
      let want = z * z / 2.0 * 56.0 + 4.0 * z * z / 2.0 * (z / 3.0) * QUARTER
      assert_true(near(volume(got.beads), want, 1.0e-6 * want))
    }
  }
}

///|
/// A fillet a3 all around `post` standing at z 0, picked by the foot edges at `picks`: one bead,
/// its volume about its section times the foot's length.
fn wraps_round_the_foot(
  post : @brep.Brep,
  picks : Array[Array[Double]],
  perimeter : Double,
) -> Unit raise {
  let plate = block([-60.0, -60.0, -8.0], [60.0, 60.0, 0.0])
  let line = []
  for p in picks {
    line.push(edge("post", post, p))
  }
  let s = fillet([("a", 3.0)], line, edit=s => {
    ..s,
    face: "flat",
    all_around: true,
  })
  let got = built(s, [("post", post), ("plate", plate)])
  assert_eq(got.beads.length(), 1)
  let v = volume(got.beads)
  assert_true(v > 0.85 * 9.0 * perimeter && v < 1.4 * 9.0 * perimeter)
}

///|
test "all around an octagon post wraps its foot in one body" {
  // F7 (case b)
  let corner = (k : Int32) => {
    let t = ((k % 8).to_double() + 0.5) * QUARTER / 2.0
    let (s, c) = @det.sin_cos(t)
    ({ x: 20.0 * c, y: 20.0 * s, } : @values.Vec2)
  }
  let corners = []
  let middles = []
  for k in 0..<8 {
    let (a, b) = (corner(k), corner(k + 1))
    corners.push(a)
    middles.push([(a.x + b.x) / 2.0, (a.y + b.y) / 2.0, 0.0])
  }
  let plane : @values.Plane = {
    origin: vec3(0.0, 0.0, 0.0),
    x: vec3(1.0, 0.0, 0.0),
    y: vec3(0.0, 1.0, 0.0),
  }
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon(corners),
    holes: [],
  }
  let post = @extrude.extrude_region(plane, region, 0.0, 40.0).brep
  let half = QUARTER / 4.0
  let perimeter = 8.0 * 40.0 * @det.sin(half)
  wraps_round_the_foot(post, [[0.0, -20.0 * @det.cos(half), 0.0]], perimeter)
  wraps_round_the_foot(post, middles, perimeter)
}

///|
test "all around a post too low for its size wraps its foot smaller" {
  // F7
  let post = block([-10.0, -10.0, 0.0], [10.0, 10.0, 2.0])
  let plate = block([-60.0, -60.0, -8.0], [60.0, 60.0, 0.0])
  let s = fillet([("a", 3.0)], [edge("post", post, [0.0, -10.0, 0.0])], edit=s => {
    ..s,
    face: "flat",
    all_around: true,
  })
  let got = built(s, [("post", post), ("plate", plate)])
  assert_eq(got.beads.length(), 1)
  assert_true(got.notices.any(n => n is SizeReduced(_)))
}
