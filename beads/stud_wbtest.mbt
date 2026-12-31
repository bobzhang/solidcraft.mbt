// The original's tests of stud welds, with their numbers
// (`crates/feature-weld/src/weld_stud_tests.rs`).

///|
/// A collar's volume, its outside integrated finely.
fn collar_volume(d : Double, c : Collar) -> Double {
  let (r, ro, h) = (d / 2.0, c.outer / 2.0, c.height)
  let w = ro - r
  let height = (rho : Double) => {
    if w < h {
      let at = (ro * ro - r * r - h * h) / (2.0 * w)
      let round = ro - at
      (round * round - (rho - at) * (rho - at)).max(0.0).sqrt()
    } else {
      let k = (h * h - w * w) / (2.0 * h)
      let round = h - k
      k + (round * round - (rho - r) * (rho - r)).max(0.0).sqrt()
    }
  }
  let n = 200000
  let step = w / n.to_double()
  let f = (i : Int32) => {
    let rho = r + step * i.to_double()
    2.0 * PI * rho * height(rho)
  }
  let mut sum = f(0) + f(n)
  for i in 1..<n {
    sum += f(i) * (if i % 2 == 1 { 4.0 } else { 2.0 })
  }
  sum * step / 3.0
}

///|
fn stud_settings(
  picks : Map[String, Array[@weld.Pick]],
  process? : String,
) -> @weld.Settings {
  {
    ..@weld.Settings::default(),
    weld_type: "stud",
    process,
    size: { "d": 10.0 },
    picks,
  }
}

///|
fn on_part(
  name : String,
  index : Int32,
  at : Vec3,
  edge~ : Bool = false,
) -> @weld.Pick {
  {
    point: None,
    edge: if edge {
      Some(at)
    } else {
      None
    },
    face: if edge {
      None
    } else {
      Some(at)
    },
    body: Some(name),
    index: Some(index.to_uint64()),
    name: None,
    from_edges: None,
    source: None,
  }
}

///|
/// A plate with its top at z = 0, and a stud 10 across standing with its foot at `foot`.
fn stud_scene(foot : Double, lean~ : Double = 0.0) -> Array[Part] raise {
  let up = vec3(@det.sin(lean), 0.0, @det.cos(lean))
  [
    Part::new(
      "plate",
      @primitives.make_box(vec3(-15.0, -15.0, -4.0), vec3(30.0, 30.0, 4.0)).brep,
    ),
    Part::new(
      "stud",
      @primitives.make_cylinder(vec3(0.0, 0.0, foot), up, 5.0, 14.0).brep,
    ),
  ]
}

///|
fn top_pick(parts : Array[Part], x : Double) -> @weld.Pick raise {
  let face = parts[0].face_at(vec3(10.0, 10.0, 0.0)).unwrap()
  on_part("plate", face, vec3(x, 0.0, 0.0))
}

///|
fn foot_pick(parts : Array[Part], foot : Double) -> @weld.Pick raise {
  for i, e in parts[1].brep.edges {
    if e.curve is Circle(frame~, ..) && (frame.origin.z - foot).abs() < 0.5 {
      return on_part("stud", i, parts[1].rim(i)[0], edge=true)
    }
  }
  fail("no foot")
}

///|
fn side_pick(parts : Array[Part]) -> @weld.Pick raise {
  let at = vec3(5.0, 0.0, 7.0)
  on_part("stud", parts[1].face_at(at).unwrap(), at)
}

///|
test "a stud's collar follows ISO 13918 for drawn arc" {
  let of = (d : Double, process : String?) => {
    let c = Collar::of(d, process)
    (c.outer, c.height)
  }
  let same = (a : (Double, Double), b : (Double, Double)) => {
    (a.0 - b.0).abs() < 1.0e-12 && (a.1 - b.1).abs() < 1.0e-12
  }
  assert_true(same(of(10.0, None), (13.0, 4.0)))
  assert_true(same(of(14.6, None), (18.5, 6.0)))
  assert_true(same(of(16.0, None), (21.0, 7.0)))
  assert_true(same(of(11.0, None), (14.5, 4.5)))
  assert_true(same(of(20.0, Some("783")), (26.25, 8.75)))
  assert_true(same(of(3.0, None), (4.25, 2.0)))
  assert_true(same(of(10.0, Some("784")), (11.5, 1.5)))
  assert_true(same(of(10.0, Some("785")), (11.5, 1.5)))
  assert_true(same(of(10.0, Some("786")), (10.5, 0.5)))
}

///|
test "a collar is its profile revolved" {
  let cases : Array[(Double, Collar)] = [
    (10.0, Collar::of(10.0, None)),
    (6.0, Collar::of(6.0, None)),
    (16.0, Collar::of(16.0, Some("784"))),
    (8.0, Collar::of(8.0, Some("786"))),
    (10.0, { outer: 20.0, height: 1.0, }),
  ]
  for one in cases {
    let body = collar_ring(vec3(1.0, 2.0, 3.0), up_axis, one.0, one.1)
    body.brep.validate_built()
    let want = collar_volume(one.0, one.1)
    assert_true((body.volume() - want).abs() < 1.0e-6 * want)
  }
  assert_true(
    refusal_of(() => {
      ignore(
        collar_ring(vec3(0.0, 0.0, 0.0), up_axis, 10.0, {
          outer: 10.0,
          height: 1.0,
        }),
      )
    }) !=
    "",
  )
}

///|
test "a collar is the same from the foot's edge, the side and a point" {
  let parts = stud_scene(0.0)
  let want = collar_volume(10.0, Collar::of(10.0, None))
  let top = top_pick(parts, 0.0)
  for
    picks in [
      { "ring": [foot_pick(parts, 0.0)], "point": [top] },
      { "ring": [side_pick(parts)], "point": [top] },
      { "ring": [side_pick(parts)] },
      { "ring": [foot_pick(parts, 0.0)] },
      { "point": [top] },
      { "ring": [top] },
      {
        "point": [
          { ..top, face: None, body: None, index: None, point: top.face, },
        ],
      },
    ] {
    let made = build(stud_settings(picks), parts)
    assert_true(made.notices.is_empty())
    guard made.beads is [bead] else { fail("not one collar") }
    let v = Part::new("", bead).volume()
    assert_true((v - want).abs() < 1.0e-6 * want)
  }
}

///|
test "a foot off its face is bridged by the collar, and refused past it" {
  let laid = (foot : Double, side : Bool) => {
    let parts = stud_scene(foot)
    let pick = if side { side_pick(parts) } else { foot_pick(parts, foot) }
    build(
      stud_settings({ "ring": [pick], "point": [top_pick(parts, 0.0)] }),
      parts,
    ).notices
  }
  for side in [false, true] {
    assert_true(laid(0.05, side).is_empty())
    guard laid(0.6, side) is [StudGap(by)] else { fail("no gap") }
    assert_true((by - 0.6).abs() < 1.0e-9)
    guard laid(-0.5, side) is [StudSunk(by)] else { fail("not sunk") }
    assert_true((by - 0.5).abs() < 1.0e-9)
    assert_true(
      refusal_of(() => ignore(laid(4.5, side))).has_prefix(
        "the stud's foot stands 4.5 off the face, more than the collar bridges: move it down by at least 0.5000",
      ),
    )
  }
}

///|
test "studs that don't stand on the face are refused" {
  let parts = stud_scene(0.0)
  let at = (x : Double) => {
    refusal_of(() => {
      ignore(build(stud_settings({ "point": [top_pick(parts, x)] }), parts))
    })
  }
  assert_eq(
    at(30.0),
    "the stud's foot lies outside the face: pick the face it stands on",
  )
  assert_true((fitting(at(12.0)) - 6.0).abs() < 1.0e-6)
  let top = top_pick(parts, 0.0)
  let picks = {
    "ring": [{ ..top, body: Some("plate"), }],
    "area": [
      on_part(
        "stud",
        side_pick(parts).index.unwrap().to_int(),
        vec3(5.0, 0.0, 7.0),
      ),
    ],
  }
  assert_eq(
    refusal_of(() => ignore(build(stud_settings(picks), parts))),
    "the picked side face is not the round foot of a stud: pick its foot edge or its round side",
  )
}

///|
test "a leaning stud's collar goes round its axis, with a note" {
  let lean = 2.0 * PI / 180.0
  let parts = stud_scene(0.0, lean~)
  let picks = {
    "ring": [foot_pick(parts, 0.0)],
    "point": [top_pick(parts, 0.0)],
  }
  guard build(stud_settings(picks), parts).notices is [StudTilted(degrees)] else {
    fail("no note")
  }
  assert_true((degrees - 2.0).abs() < 1.0e-9)
}

///|
test "several studs have a collar each" {
  let parts = stud_scene(0.0)
  let fixed = (x : Double) => {
    ..top_pick(parts, 0.0),
    face: None,
    body: None,
    index: None,
    point: Some(vec3(x, 0.0, 0.0)),
  }
  let made = build(stud_settings({ "point": [fixed(-8.0), fixed(8.0)] }), parts)
  assert_eq(made.beads.length(), 2)
}
