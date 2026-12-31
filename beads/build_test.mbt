// The original's own tests of straight fillets, with their numbers
// (`crates/feature-weld/src/weld_build_tests.rs`).

///|
using @values {type Vec3, vec3}

///|
fn block(lo : Array[Double], hi : Array[Double]) -> @brep.Brep raise {
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon([
      { x: lo[0], y: lo[1], },
      { x: hi[0], y: lo[1], },
      { x: hi[0], y: hi[1], },
      { x: lo[0], y: hi[1], },
    ]),
    holes: [],
  }
  let plane : @values.Plane = {
    origin: vec3(0.0, 0.0, 0.0),
    x: vec3(1.0, 0.0, 0.0),
    y: vec3(0.0, 1.0, 0.0),
  }
  @extrude.extrude_region(plane, region, lo[2], hi[2]).brep
}

///|
fn op(a : @brep.Brep, b : @brep.Brep, op : @boolean.Op) -> @brep.Brep raise {
  @boolean.boolean(a, b, op).body.unwrap()
}

///|
fn at(p : Array[Double]) -> Vec3 {
  vec3(p[0], p[1], p[2])
}

///|
/// The face of `body` nearest `p` whose normal there runs along `n`, picked at `p`.
fn face(
  name : String,
  body : @brep.Brep,
  n : Array[Double],
  p : Array[Double],
) -> @weld.Pick raise {
  let caster = @boolean.Caster::new(body)
  let mut best = -1
  let mut least = 1.0e9
  for i, d in @faces.Nearness::of(body).distances(at(p)) {
    let m = caster.outward(i, at(p))
    if (m.x * n[0] + m.y * n[1] + m.z * n[2]).abs() > 0.99 && d < least {
      least = d
      best = i
    }
  }
  assert_true(least < 0.1)
  {
    ..no_pick(),
    face: Some(at(p)),
    body: Some(name),
    index: Some(best.to_uint64()),
  }
}

///|
fn no_pick() -> @weld.Pick {
  {
    point: None,
    edge: None,
    face: None,
    body: None,
    index: None,
    name: None,
    from_edges: None,
    source: None,
  }
}

///|
/// The edge of `body` through `q`, picked there.
fn edge(
  name : String,
  body : @brep.Brep,
  q : Array[Double],
) -> @weld.Pick raise {
  let mut best = -1
  let mut least = 1.0e9
  for i, e in body.edges {
    let (a, b) = (
      body.vertices[e.vertices.0].point,
      body.vertices[e.vertices.1].point,
    )
    let (d, v) = (b - a, at(q) - a)
    let l = d.x * d.x + d.y * d.y + d.z * d.z
    let t = ((v.x * d.x + v.y * d.y + v.z * d.z) / l).clamp(min=0.0, max=1.0)
    let r = v - d.scale(t)
    let far = (r.x * r.x + r.y * r.y + r.z * r.z).sqrt()
    if far < least {
      least = far
      best = i
    }
  }
  assert_true(least < 1.0e-3)
  {
    ..no_pick(),
    edge: Some(at(q)),
    body: Some(name),
    index: Some(best.to_uint64()),
  }
}

///|
fn fillet(
  size : Array[(String, Double)],
  line : Array[@weld.Pick],
  edit~ : (@weld.Settings) -> @weld.Settings = s => s,
) -> @weld.Settings raise {
  let s = edit({
    ..@weld.Settings::default(),
    weld_type: "fillet",
    size: Map::from_array(size),
    picks: { "line": line },
  })
  @weld.Settings::read(s.to_json())
}

///|
fn parts_of(parts : Array[(String, @brep.Brep)]) -> Array[@beads.Part] {
  parts.map(p => @beads.Part::new(p.0, p.1))
}

///|
fn built(
  s : @weld.Settings,
  parts : Array[(String, @brep.Brep)],
) -> @beads.Built raise {
  @beads.build(s, parts_of(parts))
}

///|
fn refusal(
  s : @weld.Settings,
  parts : Array[(String, @brep.Brep)],
) -> String raise {
  try built(s, parts) catch {
    @beads.Refusal::Refused(_) as e => e.message()
    @beads.Refusal::TooLarge(..) as e => e.message()
    @beads.Refusal::NotCovered(_) as e => e.message()
    e => raise e
  } noraise {
    b => "built \{b.beads.length()}"
  }
}

///|
fn volume(beads : Array[@brep.Brep]) -> Double raise {
  let mut sum = 0.0
  for b in beads {
    sum += @boolean.measure(b).0
  }
  sum
}

///|
fn box_of(b : @brep.Brep) -> (Vec3, Vec3) {
  let mut lo = b.vertices[0].point
  let mut hi = lo
  for v in b.vertices {
    let p = v.point
    lo = vec3(lo.x.min(p.x), lo.y.min(p.y), lo.z.min(p.z))
    hi = vec3(hi.x.max(p.x), hi.y.max(p.y), hi.z.max(p.z))
  }
  (lo, hi)
}

///|
fn near(a : Double, b : Double, tol : Double) -> Bool {
  (a - b).abs() <= tol
}

///|
fn tee() -> Array[(String, @brep.Brep)] raise {
  [
    ("Web", block([-4.0, -20.0, 8.0], [4.0, 20.0, 40.0])),
    ("Base", block([-30.0, -20.0, 0.0], [30.0, 20.0, 8.0])),
  ]
}

///|
fn tee_line(parts : Array[(String, @brep.Brep)]) -> Array[@weld.Pick] raise {
  [
    face("Web", parts[0].1, [1.0, 0.0, 0.0], [-4.0, -15.0, 20.0]),
    face("Base", parts[1].1, [0.0, 0.0, 1.0], [-15.0, -15.0, 8.0]),
  ]
}

///|
fn flat_by_leg(s : @weld.Settings) -> @weld.Settings {
  { ..s, face: "flat", size_by_leg: true, }
}

///|
fn told(b : @beads.Built) -> Array[@beads.Told] {
  b.notices.filter_map(n => n.told())
}

///|
test "a fillet over a hole under its toe names the part" {
  let parts = tee()
  let base = op(
    parts[1].1,
    block([-9.0, -5.0, -1.0], [-5.0, 5.0, 9.0]),
    Difference,
  )
  let parts = [parts[0], ("Base", base)]
  let s = fillet([("z", 5.0)], tee_line(parts), edit=flat_by_leg)
  assert_eq(refusal(s, parts), "built 1")
  guard told(built(s, parts)) is [hole] else { fail("not one notice") }
  assert_eq(hole.code, "hole_under_toe")
  assert_eq(hole.words, [("part", "Base")])
  assert_eq(hole.values, [("joint", 1.0)])
}

///|
test "a concave fillet short of its throat is told" {
  let parts = tee()
  let s = fillet([("z", 4.5), ("h", 0.5)], tee_line(parts), edit=s => {
    ..s,
    face: "concave",
    size_by_leg: true,
  })
  guard told(built(s, parts)) is [short] else { fail("not one notice") }
  assert_eq(short.code, "concavity_past_standard")
  guard short.values is [("joint", 1.0), ("throat", t), ("size", z)] else {
    fail("other values")
  }
  assert_true(near(t, 4.5 / 2.0.sqrt() - 0.5, 1.0e-6))
  assert_true(near(z, 4.5 / 2.0.sqrt(), 1.0e-6))
  assert_true(short.words[0].1.contains("ISO 5817"))
  let own = { ..s, tolerances: { "concavity": 0.6 }, }
  assert_true(told(built(own, parts)).is_empty())
}

///|
test "a fillet tells a pick it does not read" {
  let parts = tee()
  let s = fillet([("z", 5.0)], tee_line(parts), edit=s => {
    let picks = s.picks.copy()
    picks["hole"] = [
      face("Base", parts[1].1, [1.0, 0.0, 0.0], [30.0, 0.0, 4.0]),
    ] catch {
      _ => []
    }
    { ..s, picks, size_by_leg: true, }
  })
  assert_true(built(s, parts).notices.contains(PicksSkipped(1)))
}

///|
test "blended toes run out over both parts" {
  let web = block([-4.0, -20.0, 8.0], [4.0, 20.0, 40.0])
  let weld = (base : @brep.Brep, o : Double) => {
    let line = [
      face("Web", web, [1.0, 0.0, 0.0], [-4.0, -15.0, 20.0]),
      face("Base", base, [0.0, 0.0, 1.0], [-10.0, -15.0, 8.0]),
    ]
    let s = fillet([("z", 5.0)], line, edit=s => {
      ..flat_by_leg(s),
      blend_toes: true,
      overlap: Some(o),
    })
    (s, [("Web", web), ("Base", base)])
  }
  let (z, o) = (5.0, 2.0)
  let (s, parts) = weld(block([-30.0, -20.0, 0.0], [30.0, 20.0, 8.0]), o)
  let r = o * (2.0.sqrt() + 1.0)
  let corner = 0.5 * o * r * (1.0 - 1.0 / 2.0.sqrt())
  let sliver = 0.5 * r * r * (3.141592653589793 / 4.0 - 1.0 / 2.0.sqrt())
  let want = (0.5 * z * z + 2.0 * (corner - sliver)) * 40.0
  let got = volume(built(s, parts).beads)
  assert_true(near(got, want, 1.0e-6 * want))
  let short = block([-12.0, -20.0, 0.0], [30.0, 20.0, 8.0])
  let (s, parts) = weld(short, 3.0)
  assert_eq(refusal(s, parts), "built 1")
  let (s, parts) = weld(short, 3.4)
  assert_true(refusal(s, parts).contains("blended toes"))
}

///|
test "a fillet on both sides of a web, picked on its four faces" {
  let parts = tee()
  let line = [
    face("Web", parts[0].1, [1.0, 0.0, 0.0], [-4.0, 0.0, 20.0]),
    face("Base", parts[1].1, [0.0, 0.0, 1.0], [-15.0, 0.0, 8.0]),
    face("Web", parts[0].1, [1.0, 0.0, 0.0], [4.0, 0.0, 20.0]),
    face("Base", parts[1].1, [0.0, 0.0, 1.0], [15.0, 0.0, 8.0]),
  ]
  let s = fillet([("z", 5.0)], line, edit=s => { ..s, face: "convex", })
  assert_eq(built(s, parts).beads.length(), 2)
}

///|
test "a fillet in the corner seam of one folded part" {
  let base = block([0.0, 0.0, 0.0], [60.0, 60.0, 2.0])
  let front = block([2.14, 0.0, 2.0], [60.0, 2.0, 40.0])
  let side = block([0.0, 2.14, 2.0], [2.0, 60.0, 40.0])
  let tray = op(op(base, front, Union), side, Union)
  let line = [
    face("tray", tray, [0.0, 1.0, 0.0], [20.0, 2.0, 20.0]),
    face("tray", tray, [1.0, 0.0, 0.0], [2.0, 20.0, 20.0]),
  ]
  let s = fillet([("z", 3.0)], line)
  let beads = built(s, [("tray", tray)]).beads
  assert_true(!beads.is_empty())
  for bead in beads {
    let (lo, hi) = box_of(bead)
    assert_true(lo.x > 1.9 && lo.y > 1.9 && hi.x < 6.0 && hi.y < 6.0)
    assert_true(hi.z - lo.z > 30.0)
  }
}

///|
test "a fillet asked by its throat keeps it in a 60 degree corner" {
  // the web cut square to the base, as the leaning one is where they meet
  let base = block([-30.0, -20.0, -8.0], [30.0, 20.0, 0.0])
  let lean = 3.141592653589793 / 6.0
  let (h, c) = (0.5, 3.0.sqrt() / 2.0)
  let foot = 4.0 / c
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon([
      { x: -foot, y: 0.0, },
      { x: foot, y: 0.0, },
      { x: foot + 40.0 * h / c, y: 40.0, },
      { x: -foot + 40.0 * h / c, y: 40.0, },
    ]),
    holes: [],
  }
  let web = @extrude.extrude_region(
      {
        origin: vec3(0.0, 0.0, 0.0),
        x: vec3(1.0, 0.0, 0.0),
        y: vec3(0.0, 0.0, 1.0),
      },
      region,
      -20.0,
      20.0,
    ).brep
  let line = [
    face("web", web, [c, 0.0, -h], [foot + 10.0 * h / c, 0.0, 10.0]),
    face("base", base, [0.0, 0.0, 1.0], [15.0, 0.0, 0.0]),
  ]
  let s = fillet([("a", 3.0), ("h", 1.0)], line, edit=s => {
    ..s,
    face: "flat",
  })
  guard built(s, [("web", web), ("base", base)]).beads is [bead] else {
    fail("not one bead")
  }
  let half = (3.141592653589793 / 2.0 - lean) / 2.0
  let d = vec3(@det.cos(half), 0.0, @det.sin(half))
  let from = vec3(foot, 0.0, 0.0) - d.scale(0.5)
  let far = @boolean.Caster::new(bead)
    .hits(from, d)
    .fold(init=0.0, (m, h) => m.max(h.distance))
  assert_true(near(far - 0.5, 3.0, 0.02))
}

///|
test "both sides on an edge to edge corner never build one bead twice" {
  let plate = block([0.0, 0.0, 0.0], [120.0, 70.0, 10.0])
  let upright = block([0.0, 70.0, 10.0], [120.0, 80.0, 70.0])
  let line = [edge("upright", upright, [60.0, 70.0, 10.0])]
  let s = fillet([("a", 5.0)], line, edit=s => { ..s, both_sides: true, })
  inspect(
    refusal(s, [("upright", upright), ("plate", plate)]),
    content=(
      #|built 1
    ),
  )
}

///|
test "crossing fillets stop at the webs and merge in each corner" {
  let plate = block([0.0, 0.0, -10.0], [200.0, 200.0, 0.0])
  let x_web = block([0.0, 95.0, 0.0], [200.0, 105.0, 50.0])
  let low = block([95.0, 0.0, 0.0], [105.0, 95.0, 50.0])
  let high = block([95.0, 105.0, 0.0], [105.0, 200.0, 50.0])
  let parts = [
    ("plate", plate),
    ("x web", x_web),
    ("y low", low),
    ("y high", high),
  ]
  let picks = [
    edge("x web", x_web, [50.0, 95.0, 0.0]),
    edge("x web", x_web, [50.0, 105.0, 0.0]),
    edge("y low", low, [95.0, 50.0, 0.0]),
    edge("y low", low, [105.0, 50.0, 0.0]),
    edge("y high", high, [95.0, 150.0, 0.0]),
    edge("y high", high, [105.0, 150.0, 0.0]),
  ]
  let merged = built(fillet([("a", 5.0)], picks), parts).beads
  let apart = built(
      fillet([("a", 5.0)], picks, edit=s => { ..s, merge_crossing: false, }),
      parts,
    ).beads
  assert_eq(merged.length(), 4)
  assert_true(apart.length() >= 6)
  for bead in merged {
    for part in parts {
      let inside = match @boolean.boolean(bead, part.1, Intersection).body {
        Some(b) => volume([b])
        None => 0.0
      }
      assert_true(inside < 1.0e-3 * volume([bead]))
    }
  }
}

///|
test "two edges of a gusset in one fillet build both" {
  let plate = block([0.0, 0.0, -10.0], [200.0, 200.0, 0.0])
  let post = block([90.0, 90.0, 0.0], [110.0, 110.0, 200.0])
  let gusset = block([110.0, 97.0, 0.0], [150.0, 103.0, 60.0])
  let line = [
    edge("gusset", gusset, [110.0, 97.0, 30.0]),
    edge("gusset", gusset, [130.0, 97.0, 0.0]),
  ]
  let weld = built(fillet([("a", 5.0)], line), [
    ("gusset", gusset),
    ("post", post),
    ("plate", plate),
  ])
  assert_true(!weld.notices.any(n => n is PicksSkipped(_)))
  assert_true(volume(weld.beads) > 2000.0)
}

///|
test "a fillet takes the size it is given by" {
  let parts = tee()
  let by = (by_leg : Bool) => {
    let line = [
      face("Web", parts[0].1, [1.0, 0.0, 0.0], [4.0, 0.0, 20.0]),
      face("Base", parts[1].1, [0.0, 0.0, 1.0], [15.0, 0.0, 8.0]),
    ]
    let s = fillet([("a", 5.0), ("z", 5.0)], line, edit=s => {
      ..s,
      face: "flat",
      size_by_leg: by_leg,
    })
    volume(built(s, parts).beads)
  }
  assert_true(near(by(true), 500.0, 1.0e-6))
  assert_true(near(by(false), 1000.0, 1.0e-6))
}

///|
test "a fillet from the edge where two parts meet" {
  let parts = tee()
  parts.push(("far", block([100.0, 0.0, 0.0], [110.0, 10.0, 10.0])))
  let line = [edge("Web", parts[0].1, [4.0, 0.0, 8.0])]
  assert_eq(built(fillet([("a", 3.0)], line), parts).beads.length(), 1)
}

///|
test "a fillet larger than its thinner part builds and says so" {
  let web = block([-4.0, -20.0, 10.0], [4.0, 20.0, 60.0])
  let base = block([-40.0, -20.0, 0.0], [40.0, 20.0, 10.0])
  let parts = [("web", web), ("base", base)]
  let line = [
    face("web", web, [1.0, 0.0, 0.0], [4.0, 0.0, 30.0]),
    face("base", base, [0.0, 0.0, 1.0], [20.0, 0.0, 10.0]),
  ]
  let of = (z : Double) => {
    built(fillet([("z", z)], line, edit=s => { ..s, face: "flat", }), parts).notices
  }
  inspect(of(6.0).filter_map(n => n.text()).join("\n"), content="")
  assert_true(of(9.0).contains(LargerThanParts(legs=9.0, thinner=8.0)))
  // past the single pass size it is laid in passes, and still says so
  let thick = of(12.0)
  assert_true(thick.contains(LargerThanParts(legs=12.0, thinner=8.0)))
  assert_true(thick.contains(PassLayout([1, 2])))
}

///|
test "a fillet from one face of a web under a plate is on the side asked" {
  let web = block([-4.0, -20.0, 0.0], [4.0, 20.0, 32.0])
  let plate = block([-30.0, -20.0, 32.0], [30.0, 20.0, 40.0])
  let parts = [("web", web), ("plate", plate)]
  let one = (pick : @weld.Pick, side : String) => {
    fillet([("a", 3.0)], [pick], edit=s => { ..s, side, })
  }
  let on_web = face("web", web, [1.0, 0.0, 0.0], [4.0, 0.0, 20.0])
  guard built(one(on_web, "arrow"), parts).beads is [near_] else { fail("one") }
  let (lo, hi) = box_of(near_)
  assert_true(lo.x > 4.0 - 1.0e-6 && hi.z < 32.0 + 1.0e-6)
  guard built(one(on_web, "other"), parts).beads is [far] else { fail("one") }
  let (_, hi) = box_of(far)
  assert_true(hi.x < -4.0 + 1.0e-6 && hi.z < 32.0 + 1.0e-6)
  let top = face("plate", plate, [0.0, 0.0, 1.0], [15.0, 0.0, 40.0])
  inspect(
    refusal(one(top, "arrow"), parts),
    content=(
      #|the weld's picks do not say where it goes: a fillet needs an edge, or the two faces that meet in its corner
    ),
  )
}

///|
test "a fillet on a bar's top stops with the shorter flange beside it" {
  let bar = block([0.0, -6.0, 0.0], [150.0, 0.0, 15.0])
  let flange = block([0.0, 0.0, 4.0], [50.0, 2.0, 40.0])
  let line = [
    face("bar", bar, [0.0, 0.0, 1.0], [75.0, -3.0, 15.0]),
    face("flange", flange, [0.0, -1.0, 0.0], [25.0, 0.0, 27.0]),
  ]
  let s = fillet([("z", 3.0)], line, edit=s => { ..s, face: "flat", })
  let beads = built(s, [("bar", bar), ("flange", flange)]).beads
  assert_true(near(volume(beads), 225.0, 1.0e-3))
  let (lo, hi) = box_of(beads[0])
  assert_true(near(lo.x, 0.0, 1.0e-6) && near(hi.x, 50.0, 1.0e-6))
}

///|
test "no fillet across an open window, nor at another face's foot" {
  let plate = op(
    block([0.0, 0.0, 0.0], [100.0, 100.0, 2.0]),
    block([20.0, 20.0, -1.0], [80.0, 60.0, 3.0]),
    Difference,
  )
  let footed = op(plate, block([30.0, 20.0, 0.0], [70.0, 26.0, 2.0]), Union)
  let sheet = op(footed, block([30.0, 24.0, 2.0], [70.0, 26.0, 20.0]), Union)
  let line = [
    face("sheet", sheet, [0.0, 1.0, 0.0], [50.0, 26.0, 12.0]),
    face("sheet", sheet, [0.0, 0.0, 1.0], [50.0, 80.0, 2.0]),
  ]
  inspect(
    refusal(fillet([("a", 2.0)], line), [("sheet", sheet)]),
    content=(
      #|the weld's picks do not say where it goes: a fillet needs an edge, or the two faces that meet in its corner
    ),
  )
  let plate = block([0.0, 0.0, -2.0], [100.0, 40.0, 0.0])
  let wall = op(
    block([0.0, 20.0, 4.0], [100.0, 22.0, 40.0]),
    block([45.0, 22.0, 0.0], [55.0, 30.0, 40.0]),
    Union,
  )
  let line = [
    face("wall", wall, [0.0, -1.0, 0.0], [20.0, 20.0, 20.0]),
    face("plate", plate, [0.0, 0.0, 1.0], [20.0, 5.0, 0.0]),
  ]
  inspect(
    refusal(fillet([("a", 2.0)], line), [("wall", wall), ("plate", plate)]),
    content=(
      #|gap 4.00 mm is past ISO 5817:2023 Table 1 row 3.2 (617) (0.70): close it by 3.30 mm
    ),
  )
}

///|
test "a fillet over a bevelled T sits on the groove" {
  // the stem's foot bevelled away on the side welded
  let base = block([0.0, -40.0, -12.0], [120.0, 52.0, 0.0])
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon([
      { x: 0.0, y: 0.0, },
      { x: 2.0, y: 0.0, },
      { x: 12.0, y: 10.0, },
      { x: 12.0, y: 60.0, },
      { x: 0.0, y: 60.0, },
    ]),
    holes: [],
  }
  let stem = @extrude.extrude_region(
      {
        origin: vec3(0.0, 0.0, 0.0),
        x: vec3(0.0, 1.0, 0.0),
        y: vec3(0.0, 0.0, 1.0),
      },
      region,
      0.0,
      120.0,
    ).brep
  let line = [
    face("stem", stem, [0.0, 1.0, 0.0], [60.0, 12.0, 30.0]),
    face("base", base, [0.0, 0.0, 1.0], [60.0, 30.0, 0.0]),
  ]
  let s = fillet([("a", 5.0), ("h", 1.0)], line, edit=s => {
    ..s,
    face: "flat",
  })
  guard built(s, [("stem", stem), ("base", base)]).beads is [bead] else {
    fail("not one bead")
  }
  let (lo, hi) = box_of(bead)
  let leg = 5.0 * 2.0.sqrt()
  assert_true(near(lo.y, 12.0, 1.0e-6) && near(lo.z, 0.0, 1.0e-6))
  assert_true(near(lo.x, 0.0, 1.0e-6) && near(hi.x, 120.0, 1.0e-6))
  assert_true(near(hi.y - 12.0, leg, 1.0e-6) && near(hi.z, leg, 1.0e-6))
  assert_true(near(volume([bead]), leg * leg / 2.0 * 120.0, 0.01))
}

///|
test "the other side of an upright on a plate's end is refused" {
  let plate = block([0.0, 0.0, 0.0], [120.0, 70.0, 10.0])
  let upright = block([0.0, 60.0, 10.0], [120.0, 70.0, 80.0])
  let parts = [("plate", plate), ("upright", upright)]
  let line = [edge("upright", upright, [60.0, 60.0, 10.0])]
  let other = fillet([("a", 5.0)], line, edit=s => { ..s, side: "other", })
  assert_true(refusal(other, parts).has_prefix("No other side here"))
  let both = fillet([("a", 5.0)], line, edit=s => { ..s, both_sides: true, })
  let got = built(both, parts)
  assert_eq(got.beads.length(), 1)
  assert_true(got.notices.any(n => n is OtherSideNotBuilt(_)))
}

///|
test "a plate picked beyond the end of its web is welded along the web" {
  let base = block([0.0, 0.0, 0.0], [100.0, 60.0, 10.0])
  let web = block([0.0, 26.0, 10.0], [40.0, 34.0, 50.0])
  let parts = [("Base", base), ("Web", web)]
  for y in [26.0, 25.9999963, 20.0] {
    let line = [face("Base", base, [0.0, 0.0, 1.0], [60.0, y, 10.0])]
    let one = built(fillet([("z", 5.0)], line, edit=flat_by_leg), parts)
    assert_true(near(volume(one.beads), 500.0, 1.0e-6))
    let other = built(
      fillet([("z", 5.0)], line, edit=s => { ..flat_by_leg(s), side: "other", }),
      parts,
    )
    assert_true(near(volume(other.beads), 500.0, 1.0e-6))
    let both = built(
      fillet([("z", 5.0)], line, edit=s => {
        ..flat_by_leg(s),
        both_sides: true,
      }),
      parts,
    )
    assert_eq(both.beads.length(), 2)
    assert_true(both.notices.is_empty())
  }
  // Nearest to the web's end: along that.
  let line = [face("Base", base, [0.0, 0.0, 1.0], [60.0, 30.0, 10.0])]
  let end = built(fillet([("z", 5.0)], line, edit=flat_by_leg), parts)
  assert_true(near(volume(end.beads), 100.0, 1.0e-6))
}

///|
test "a leg that runs off its face is not built" {
  let plate = block([0.0, 0.0, 0.0], [120.0, 40.0, 10.0])
  let web = block([0.0, 8.0, 10.0], [120.0, 18.0, 60.0])
  let line = [edge("web", web, [60.0, 8.0, 10.0])]
  let leg = (z : Double) => {
    fillet([("z", z)], line, edit=s => { ..s, size_by_leg: true, })
  }
  let parts = [("web", web), ("plate", plate)]
  inspect(
    refusal(leg(15.0), parts),
    content=(
      #|size z 15 does not fit this joint: the largest that fits is 7.8
    ),
  )
  assert_eq(refusal(leg(7.8), parts), "built 1")
}

///|
test "a bead behind something that stands behind the wall says so" {
  // a wall on a plate, and a rib behind it at x 41 to 47
  let wall = op(
    block([0.0, 65.0, 0.0], [92.0, 69.0, 22.0]),
    block([41.0, 69.0, 0.0], [47.0, 108.0, 36.0]),
    Union,
  )
  let plate = block([0.0, 0.0, -8.0], [129.0, 127.0, 0.0])
  let parts = [("plate", plate), ("wall", wall)]
  let picked = (x : Double) => {
    let line = [
      face("wall", wall, [0.0, 1.0, 0.0], [x, 65.0, 18.0]),
      face("plate", plate, [0.0, 0.0, 1.0], [x, 56.0, 0.0]),
    ]
    built(
      fillet([("z", 5.0)], line, edit=s => { ..s, both_sides: true, }),
      parts,
    )
  }
  let told = (made : @beads.Built) => {
    made.notices.filter_map(n => {
      if n is BehindMore(..) {
        n.text()
      } else {
        None
      }
    })
  }
  let behind = picked(44.0)
  assert_eq(behind.beads.length(), 2)
  guard told(behind) is [said] else { fail("not one note") }
  inspect(
    said,
    content=(
      #|joint 1: something stands behind the point picked, so the other side's bead lies 43.00 mm behind it and not along the wall's own back (4.00 mm): pick the joint where nothing stands behind it
    ),
  )
  assert_eq(told(picked(10.0)).length(), 0)
}

///|
fn texts(made : @beads.Built) -> Array[String] {
  made.notices.filter_map(n => n.text())
}

///|
/// The web's side and the base's top, picked at `y`.
fn side_and_top(
  web : @brep.Brep,
  base : @brep.Brep,
  y : Double,
) -> @weld.Settings raise {
  let line = [
    face("web", web, [1.0, 0.0, 0.0], [45.0, y, 30.0]),
    face("base", base, [0.0, 0.0, 1.0], [30.0, y, 10.0]),
  ]
  fillet([("z", 6.0)], line, edit=flat_by_leg)
}

///|
test "one straight joint is laid as one prism, over a gap in it, too" {
  // the app's answers at 07c0cabe: only its general builder tells of ends and gaps
  let web = block([45.0, 0.0, 10.0], [55.0, 100.0, 60.0])
  let base = block([0.0, 0.0, 0.0], [100.0, 100.0, 10.0])
  let long = block([45.0, -20.0, 10.0], [55.0, 120.0, 60.0])
  let slot = op(base, block([40.0, 30.0, -1.0], [60.0, 50.0, 11.0]), Difference)
  let cope = op(web, block([44.0, 30.0, 9.0], [56.0, 50.0, 20.0]), Difference)
  for pair in [(long, base), (web, slot), (cope, base)] {
    let (web, base) = pair
    let made = built(side_and_top(web, base, 10.0), [
      ("web", web),
      ("base", base),
    ])
    assert_true(near(volume(made.beads), 1800.0, 1.0e-6))
    assert_eq(texts(made), [])
  }
}

///|
test "a hole across the joint is told only where the original finds its faces" {
  // the app's answers at 07c0cabe; the joint is looked at each tenth of its 108 mm
  let post = block([0.0, 89.0, 0.0], [108.0, 92.0, 46.0])
  let plate = block([0.0, 0.0, -3.0], [113.0, 121.0, 0.0])
  let holed = (lo : Array[Double], hi : Array[Double]) => {
    let plate = op(plate, block(lo, hi), Difference)
    let line = [
      face("post", post, [0.0, 1.0, 0.0], [52.4, 89.0, 22.78]),
      face("plate", plate, [0.0, 0.0, 1.0], [52.4, 70.6, 0.0]),
    ]
    let made = built(fillet([("z", 5.3)], line, edit=flat_by_leg), [
      ("plate", plate),
      ("post", post),
    ])
    assert_true(near(volume(made.beads), 1516.86, 1.0e-6))
    told(made).any(n => n.code == "hole_under_toe")
  }
  assert_true(holed([35.0, 85.0, -20.0], [39.0, 90.0, 0.5]))
  assert_false(holed([31.0, 85.0, -20.0], [37.0, 90.0, 0.5]))
  assert_true(holed([31.0, 84.0, -20.0], [37.0, 88.0, 0.5]))
}

///|
test "a wall picked beyond the plate is welded where the plate comes nearest" {
  // the app's answers at 07c0cabe: a post over the notch of a plate
  let plate = op(
    block([0.0, 0.0, -20.0], [100.0, 100.0, 0.0]),
    block([-1.0, 50.0, -21.0], [60.0, 101.0, 1.0]),
    Difference,
  )
  let post = block([30.0, 20.0, 0.0], [36.0, 90.0, 30.0])
  for y in [48.0, 52.0, 60.0, 70.0] {
    let line = [face("post", post, [1.0, 0.0, 0.0], [30.0, y, 6.0])]
    let made = built(
      fillet([("z", 5.0)], line, edit=s => { ..s, face: "flat", }),
      [("plate", plate), ("post", post)],
    )
    assert_true(near(volume(made.beads), 374.9999, 1.0e-4))
    let (lo, hi) = box_of(made.beads[0])
    assert_true(near(lo.y, 20.0, 1.0e-6) && near(hi.y, 49.99999, 1.0e-6))
  }
}

///|
test "a fillet that needs more room than its face has is made smaller" {
  // the app's answer at 07c0cabe : legs of 6 beside the end of a thin post
  let plate = block([0.0, 0.0, -10.0], [47.0, 97.0, 0.0])
  let post = block([0.0, 0.0, 0.0], [52.0, 4.0, 47.0])
  let line = [
    edge("post", post, [26.3, 0.0, 0.0]),
    edge("post", post, [26.3, 4.0, 0.0]),
  ]
  let made = built(
    fillet([("z", 6.0), ("h", 0.79)], line, edit=s => {
      ..s,
      size_by_leg: true,
    }),
    [("plate", plate), ("post", post)],
  )
  assert_true(near(volume(made.beads), 319.3772357027695, 1.0e-6))
  assert_true(texts(made).any(t => t.contains("drawn at 50 % of it")))
  assert_true(texts(made).any(t => t.has_prefix("1 of the picks name no")))
}

///|
test "a rib picked on both walls gets both beads though its foot ends at the plate's rim" {
  // the app's volumes; which of the two it finds hangs on the order of the edges
  let plate = op(
    block([0.0, 0.0, -3.0], [70.0, 81.0, 0.0]),
    block([19.0, 48.0, 0.0], [70.0, 58.0, 11.0]),
    Union,
  )
  let top = [0.0, 0.0, 1.0]
  let line = [
    face("Plate", plate, [0.0, 1.0, 0.0], [42.7, 48.0, 5.14]),
    face("Plate", plate, top, [42.7, 30.3, 0.0]),
    face("Plate", plate, [0.0, 1.0, 0.0], [42.7, 58.0, 5.14]),
    face("Plate", plate, top, [42.7, 62.8, 0.0]),
  ]
  let made = built(fillet([("z", 5.0), ("h", 0.29)], line), [("Plate", plate)])
  assert_eq(made.beads.length(), 2)
  for bead in made.beads {
    assert_true(near(volume([bead]), 707.3144548682587, 1.0e-6))
  }
}
