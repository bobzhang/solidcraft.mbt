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

///|
/// A post on a plate of 220 by 220, `box` its size from (100, 100).
fn post_on_plate(
  thick : Double,
  size : (Double, Double, Double),
) -> Array[(String, @brep.Brep)] raise {
  [
    ("Plate", block([0.0, 0.0, -thick], [220.0, 220.0, 0.0])),
    (
      "Post",
      block([100.0, 100.0, 0.0], [100.0 + size.0, 100.0 + size.1, size.2]),
    ),
  ]
}

///|
fn weighed(b : @beads.Built) -> (Double, Int32) raise {
  b.beads.fold(init=(0.0, 0), (sum, bead) => {
    let m = @tess.measure(bead)
    (sum.0 + m.volume, sum.1 + @counts.merged(bead).faces)
  })
}

///|
test "a dipped bead runs round a foot's rounded corners in one body, as in the app" {
  let parts = post_on_plate(15.0, (39.0, 50.0, 42.0))
  let line = [edge("Post", parts[1].1, [100.0, 125.0, 0.0])]
  let s = fillet([("z", 5.8), ("h", 0.7)], line, edit=s => {
    ..s,
    face: "concave",
    all_around: true,
    corners: "rounded",
  })
  let made = built(s, parts)
  assert_eq(made.beads.length(), 1)
  let (volume, faces) = weighed(made)
  assert_true(near(volume, 2447.627343983485, 1.0e-5))
  assert_eq(faces, 13)
}

///|
test "a leg too long where beads meet at a corner is made three quarters, as in the app" {
  let parts = post_on_plate(16.0, (17.0, 40.0, 5.0))
  let (plate, post) = (parts[0].1, parts[1].1)
  let line = [
    edge("Post", post, [117.0, 120.0, 0.0]),
    face("Post", post, [0.0, 1.0, 0.0], [108.5, 140.0, 3.5]),
    face("Plate", plate, [0.0, 0.0, 1.0], [108.5, 149.0, 0.0]),
    edge("Post", post, [100.0, 120.0, 0.0]),
  ]
  let s = fillet([("a", 3.3), ("h", 0.3)], line, edit=s => {
    ..s,
    face: "concave",
    corners: "mitred",
  })
  let made = built(s, parts)
  assert_true(made.notices.any(n => n is SizeReduced(k) && k == 0.75))
  let (volume, faces) = weighed(made)
  assert_true(near(volume, 670.9789913059308, 1.0e-6))
  assert_eq(faces, 9)
}

///|
test "a corner between two walls picked for their feet is told when it gets no bead" {
  // the inside corner of an L: its feet are welded, the upright corner is not
  let plate = block([0.0, 0.0, -12.0], [220.0, 220.0, 0.0])
  let post = op(
    block([100.0, 100.0, 0.0], [151.0, 120.0, 21.0]),
    block([151.0, 100.0, 0.0], [181.0, 111.0, 21.0]),
    Union,
  )
  let line = [
    face("Post", post, [0.0, 1.0, 0.0], [166.0, 111.0, 14.7]),
    face("Plate", plate, [0.0, 0.0, 1.0], [166.0, 120.0, 0.0]),
    face("Post", post, [1.0, 0.0, 0.0], [151.0, 115.5, 14.7]),
    face("Plate", plate, [0.0, 0.0, 1.0], [160.0, 115.5, 0.0]),
  ]
  let s = fillet([("a", 4.3)], line, edit=s => { ..s, face: "flat", })
  let made = built(s, [("Plate", plate), ("Post", post)])
  let upright = made.beads.iter().any(b => box_of(b).1.z > 20.0)
  let left = made.notices.any(n => n is CornersLeft(1))
  assert_true(upright != left)
}

///|
/// A fillet of leg `z` all around the post, picked at its foot's edge near `at`.
fn round_the_post(
  parts : Array[(String, @brep.Brep)],
  at : Array[Double],
  z : Double,
  edit : (@weld.Settings) -> @weld.Settings,
) -> @beads.Built raise {
  let line = [edge("Post", parts[1].1, at)]
  built(
    fillet([("z", z)], line, edit=s => {
      edit({ ..s, face: "flat", all_around: true, })
    }),
    parts,
  )
}

///|
test "a tube is welded round its outside and its inside, as in the app" {
  let tube = op(
    block([100.0, 100.0, 0.0], [146.0, 142.0, 57.0]),
    block([104.0, 104.0, 0.0], [142.0, 138.0, 57.0]),
    Difference,
  )
  let parts = [
    ("Plate", block([0.0, 0.0, -13.0], [220.0, 220.0, 0.0])),
    ("Post", tube),
  ]
  let made = round_the_post(parts, [123.0, 142.0, 0.0], 6.2, s => {
    ..s,
    both_sides: true,
  })
  assert_eq(made.beads.length(), 2)
  assert_true(near(volume([made.beads[0]]), 3632.2964979815874, 1.0e-4))
  assert_true(near(volume([made.beads[1]]), 2449.909333333333, 1.0e-4))
}

///|
test "a solid post has no inside to weld" {
  let parts = post_on_plate(12.0, (30.0, 40.0, 25.0))
  let at = [115.0, 100.0, 0.0]
  let both = round_the_post(parts, at, 5.0, s => { ..s, both_sides: true, })
  assert_eq(both.beads.length(), 1)
  assert_true(both.notices.any(n => n is OtherSideNotBuilt(_)))
  let line = [edge("Post", parts[1].1, at)]
  let other = fillet([("z", 5.0)], line, edit=s => {
    ..s,
    all_around: true,
    side: "other",
  })
  assert_true(refusal(other, parts).contains("this part has no inside to weld"))
}

///|
test "a post flush with the plate's end gets a bead along each other side, as in the app" {
  let post = block([100.0, 100.0, 0.0], [120.0, 120.0, 31.0])
  let plate = block([0.0, 0.0, -8.0], [120.0, 220.0, 0.0])
  let made = round_the_post(
    [("Plate", plate), ("Post", post)],
    [110.0, 120.0, 0.0],
    6.6,
    s => s,
  )
  assert_eq(made.beads.length(), 3)
  for bead in made.beads {
    assert_true(near(volume([bead]), 435.6, 1.0e-6))
  }
  assert_true(made.notices is [AroundNotBuilt(_), AroundEndsFlush])
}
