// The original's tests of plug welds, with their numbers
// (`crates/feature-weld/src/weld_plug_tests.rs`). Partial fills aren't here: no weld asks for one.

///|
const PLATE = 8.0

///|
const HOLE_AREA = 113.09733552923255

///|
let up_z : Vec3 = vec3(0.0, 0.0, 1.0)

///|
let x_way : Vec3 = vec3(1.0, 0.0, 0.0)

///|
fn cuboid(a : Vec3, b : Vec3) -> Part raise {
  block(a, b - a)
}

///|
fn less(a : Part, b : Part) -> Part raise {
  combined(a, b, Difference).unwrap()
}

///|
/// The part below: 60 x 60 x 5 under z = 0, `w` wide in x from -30.
fn lower(w : Double) -> Part raise {
  cuboid(vec3(-30.0, -30.0, -5.0), vec3(w - 30.0, 30.0, 0.0))
}

///|
/// The top part, 60 x 60 x 8 from `z` up, less the tools.
fn upper(z : Double, tools : Array[Part]) -> Part raise {
  let mut body = cuboid(vec3(-30.0, -30.0, z), vec3(30.0, 30.0, z + PLATE))
  for tool in tools {
    body = less(body, tool)
  }
  body
}

///|
/// Turned about z through these points of radius and height.
fn spun(points : Array[(Double, Double)]) -> Part raise {
  let n = points.length()
  turned_round(
    vec3(0.0, 0.0, 0.0),
    up_z,
    Array::makei(n, i => {
      let (a, b) = (points[i], points[(i + 1) % n])
      Line(a={ x: a.0, y: a.1, }, b={ x: b.0, y: b.1, })
    }),
  )
}

///|
fn cone(r0 : Double, z0 : Double, r1 : Double, z1 : Double) -> Part raise {
  spun([(0.0, z0), (r0, z0), (r1, z1), (0.0, z1)])
}

///|
fn round_hole() -> Part raise {
  cone(6.0, -1.0, 6.0, PLATE + 1.0)
}

///|
/// A stadium 40 long and 12 wide, through the top part.
fn stadium() -> Part raise {
  let bar = cuboid(vec3(-14.0, -6.0, -1.0), vec3(14.0, 6.0, PLATE + 1.0))
  let end = (x : Double) => {
    column(vec3(x, 0.0, 0.0), up_z, 6.0, -1.0, PLATE + 1.0)
  }
  combined(combined(bar, end(14.0), Union).unwrap(), end(-14.0), Union).unwrap()
}

///|
fn plugged(
  top : Part,
  below : Part,
  at : Vec3,
  way : Vec3,
  rise~ : Double = 0.0,
) -> (Part, Double?) raise {
  let wall = top.hits(at, way)[0].face
  match plug_weld(top, below, wall, { rise, }) {
    Fill(body~, gap~) => (body, gap)
    Short(why) => refuse(why)
  }
}

///|
fn is_volume(body : Part, want : Double) -> Unit raise {
  body.brep.validate_built()
  let got = volume(body)
  if (got - want).abs() > 1.0e-6 * want {
    fail("\{got}, not \{want}")
  }
}

///|
let inside_hole : Vec3 = vec3(0.0, 0.0, 4.0)

///|
fn cap_volume(h : Double) -> Double {
  PI * h * (3.0 * 36.0 + h * h) / 6.0
}

///|
fn frustum(h : Double, r0 : Double, r1 : Double) -> Double {
  PI * h / 3.0 * (r0 * r0 + r0 * r1 + r1 * r1)
}

///|
test "a round plug and a slot fill flush" {
  let (body, gap) = plugged(
    upper(0.0, [round_hole()]),
    lower(60.0),
    inside_hole,
    x_way,
  )
  is_volume(body, HOLE_AREA * PLATE)
  assert_true(gap is None)
  let slot = upper(0.0, [stadium()])
  is_volume(
    plugged(slot, lower(60.0), inside_hole, x_way).0,
    (28.0 * 12.0 + HOLE_AREA) * PLATE,
  )
}

///|
test "countersunk and counterbored holes are filled by their walls" {
  let sunk = upper(0.0, [cone(5.0, -1.0, 10.0, PLATE + 1.0)])
  is_volume(
    plugged(sunk, lower(60.0), inside_hole, x_way).0,
    frustum(PLATE, 5.5, 9.5),
  )
  let bored = upper(0.0, [round_hole(), cone(10.0, 5.0, 10.0, PLATE + 1.0)])
  is_volume(
    plugged(bored, lower(60.0), vec3(0.0, 0.0, 2.0), x_way).0,
    PI * (36.0 * 5.0 + 100.0 * 3.0),
  )
}

///|
test "convex and concave faces add and take the dome" {
  let h = 1.5
  let top = upper(0.0, [round_hole()])
  let round = (rise : Double) => {
    plugged(top, lower(60.0), inside_hole, x_way, rise~).0
  }
  is_volume(round(h), HOLE_AREA * PLATE + cap_volume(h))
  is_volume(round(-h), HOLE_AREA * PLATE - cap_volume(h))
  let area = 28.0 * 12.0 + HOLE_AREA
  let slot = upper(0.0, [stadium()])
  let long = (rise : Double) => {
    plugged(slot, lower(60.0), inside_hole, x_way, rise~).0
  }
  is_volume(long(h), area * PLATE + 2.0 / 3.0 * area * h)
  is_volume(long(-h), area * PLATE - 2.0 / 3.0 * area * h)
}

///|
test "an L-shaped slot fills flush but takes no dome" {
  let l = combined(
    cuboid(vec3(0.0, 0.0, -1.0), vec3(20.0, 6.0, PLATE + 1.0)),
    cuboid(vec3(0.0, 0.0, -1.0), vec3(6.0, 20.0, PLATE + 1.0)),
    Union,
  ).unwrap()
  let top = upper(0.0, [l])
  let at = vec3(3.0, 3.0, 4.0)
  is_volume(
    plugged(top, lower(60.0), at, x_way).0,
    (20.0 * 6.0 + 6.0 * 14.0) * PLATE,
  )
  for rise in [1.0, -1.0] {
    inspect(
      refusal_of(() => plugged(top, lower(60.0), at, x_way, rise~) |> ignore),
      content="the weld's face: the face's outline is not star-shaped about its centre, so the dome would fold over",
    )
  }
}

///|
test "a gap below is told and left open" {
  let top = upper(0.5, [cone(6.0, -1.0, 6.0, PLATE + 2.0)])
  let (body, gap) = plugged(top, lower(60.0), inside_hole, x_way)
  is_volume(body, HOLE_AREA * PLATE)
  assert_true(gap is Some(g) && like(g, 0.5))
}

///|
test "a floor that is short, not flat or in the part is refused" {
  let short = "the floor under the hole, face _ of the part below, does not reach under the whole hole"
  let why = (top : Part, below : Part) => {
    let text = refusal_of(() => {
      plugged(top, below, inside_hole, x_way) |> ignore
    })
    let out = StringBuilder()
    for c in text {
      if c is ('0'..<='9') {
        out.write_char('_')
      } else {
        out.write_char(c)
      }
    }
    out.to_string()
  }
  let plug = upper(0.0, [round_hole()])
  inspect(why(upper(0.0, [stadium()]), lower(40.0)), content=short)
  inspect(
    why(plug, less(lower(60.0), cone(3.0, -6.0, 3.0, 1.0))),
    content=short,
  )
  inspect(
    why(plug, spun([(0.0, -5.0), (30.0, -5.0), (30.0, -1.0), (0.0, 0.0)])),
    content="the floor under the hole, face _ of the part below, is not flat and square to the weld",
  )
  inspect(
    why(plug, cuboid(vec3(-30.0, -30.0, -4.5), vec3(30.0, 30.0, 0.5))),
    content="the part below reaches into the top part under the hole (face _ of the part below)",
  )
}

///|
test "holes that are none are refused" {
  let refused = (top : Part, at : Vec3, way : Vec3, rise : Double) => {
    refusal_of(() => plugged(top, lower(60.0), at, way, rise~) |> ignore)
  }
  let open = upper(0.0, [
    cuboid(vec3(10.0, -5.0, -1.0), vec3(40.0, 5.0, PLATE + 1.0)),
  ])
  let no_hole = "no hole at the pick"
  assert_true(
    refused(open, vec3(20.0, 0.0, 4.0), vec3(0.0, 1.0, 0.0), 0.0).has_prefix(
      no_hole,
    ),
  )
  let top = upper(0.0, [round_hole()])
  assert_true(
    refused(top, vec3(20.0, 20.0, 9.0), -up_z, 0.0).has_prefix(no_hole),
  )
  inspect(
    refused(top, inside_hole, x_way, -PLATE),
    content="the depth reaches 8 or past it",
  )
  inspect(
    refused(
      upper(0.0, [cone(6.0, -1.0, 6.0, 4.0)]),
      vec3(0.0, 0.0, 2.0),
      x_way,
      0.0,
    ),
    content="the hole has no single flat top face square to the weld",
  )
}

///|
test "a part with chamfered edges or leaning sides still has its top" {
  let disc = spun([
    (0.0, 0.0),
    (30.0, 0.0),
    (30.0, 6.0),
    (28.0, 8.0),
    (0.0, 8.0),
  ])
  is_volume(
    plugged(less(disc, round_hole()), lower(60.0), inside_hole, x_way).0,
    HOLE_AREA * PLATE,
  )
  let part = spun([(0.0, 0.0), (10.0, 0.0), (30.0, PLATE), (0.0, PLATE)])
  is_volume(
    plugged(
      less(part, cone(1.0, -0.5, 19.0, PLATE + 0.5)),
      lower(60.0),
      vec3(0.0, 0.0, 1.0),
      x_way,
    ).0,
    frustum(PLATE, 2.0, 18.0),
  )
}

///|
test "a counterbore from below is filled from the face the parts meet at" {
  let top = upper(0.0, [round_hole(), cone(10.0, -1.0, 10.0, 3.0)])
  let full = PI * (100.0 * 3.0 + 36.0 * 5.0)
  for
    pick in [
      (vec3(0.0, 0.0, 6.0), x_way),
      (vec3(0.0, 0.0, 1.5), x_way),
      (vec3(8.0, 0.0, 1.5), up_z),
    ] {
    let (body, gap) = plugged(top, lower(60.0), pick.0, pick.1)
    is_volume(body, full)
    assert_true(gap is None)
  }
  is_volume(
    plugged(top, lower(60.0), inside_hole, x_way, rise=1.5).0,
    full + cap_volume(1.5),
  )
}

///|
test "a tab standing in its slot is filled round" {
  let plate = less(
    cuboid(vec3(-50.0, -45.0, 34.0), vec3(50.0, 45.0, 40.0)),
    cuboid(vec3(-20.8, -3.8, 33.0), vec3(20.8, 3.8, 41.0)),
  )
  let tab = cuboid(vec3(-20.0, -3.0, 0.0), vec3(20.0, 3.0, 40.0))
  assert_eq(holes_over(plate, tab, None).length(), 1)
  let at = vec3(0.0, 0.0, 37.0)
  let side = vec3(0.0, -1.0, 0.0)
  let (body, gap) = plugged(plate, tab, at, side)
  is_volume(body, (41.6 * 7.6 - 40.0 * 6.0) * 6.0)
  assert_true(gap is None)
  assert_eq(body.brep.shells.length(), 1)
  for rise in [1.0, -1.0] {
    inspect(
      refusal_of(() => plugged(plate, tab, at, side, rise~) |> ignore),
      content="the weld's face: the face has holes, and a dome takes one outline",
    )
  }
}

///|
fn plug_settings(
  picks : Array[@weld.Pick],
  area~ : Array[@weld.Pick] = [],
  face~ : String = "flat",
) -> @weld.Settings {
  {
    ..@weld.Settings::default(),
    weld_type: "plug",
    face,
    size: { "h": 1.0 },
    picks: { "hole": picks, "area": area },
  }
}

///|
/// The face of a part a line from `at` along `way` meets first, picked there.
fn hit_pick(part : Part, at : Vec3, way : Vec3) -> @weld.Pick raise {
  let hit = part.hits(at, way)[0]
  on_part(part.name, hit.face, at + way.scale(hit.distance))
}

///|
fn called(name : String, part : Part) -> Part {
  Part::new(name, part.brep)
}

///|
/// Two plates, the upper one with round holes 12 across at these places along x.
fn two_plates(holes : Array[Double]) -> Array[Part] raise {
  [
    called(
      "top",
      upper(
        0.0,
        holes.map(x => column(vec3(x, 0.0, 0.0), up_z, 6.0, -1.0, 9.0)),
      ),
    ),
    called("below", lower(60.0)),
  ]
}

///|
/// The beads' places along x and their volumes.
fn placed_beads(
  settings : @weld.Settings,
  parts : Array[Part],
) -> Array[(Double, Double)] raise {
  let out = []
  for b in build(settings, parts).beads {
    let body = Part::new("", b)
    let (lo, hi) = body.bounds()
    out.push(((lo.x + hi.x) / 2.0, volume(body)))
  }
  out
}

///|
fn one_at(beads : Array[(Double, Double)], x : Double) -> Unit raise {
  guard beads is [(at, v)] else { fail("\{beads.length()} beads") }
  assert_true((at - x).abs() < 1.0e-6)
  assert_true((v - HOLE_AREA * PLATE).abs() < 1.0e-6 * v)
}

///|
test "a plug from its hole's rim, the plate's face or the part below" {
  let parts = two_plates([0.0])
  guard parts is [top, below, ..] else { fail("no plates") }
  let wall = hit_pick(top, inside_hole, x_way)
  let over = hit_pick(top, vec3(20.0, 20.0, 9.0), -up_z)
  let through = hit_pick(below, vec3(1.0, 2.0, 1.0), -up_z)
  let mut rim = None
  for i, e in top.edges() {
    if [wall, over].all(p => {
        e.0.any(f => p.index is Some(k) && k == f.to_uint64())
      }) {
      rim = Some(on_part("top", i, e.1[0], edge=true))
    }
  }
  for
    picks in [
      [wall],
      [rim.unwrap()],
      [over],
      [through],
      [over, through],
      [through, over],
    ] {
    one_at(placed_beads(plug_settings(picks), parts), 0.0)
  }
}

///|
test "of several holes the one picked, or each" {
  let parts = two_plates([-15.0, 15.0])
  guard parts is [top, below, ..] else { fail("no plates") }
  let wall = (x : Double) => hit_pick(top, vec3(x, 0.0, 4.0), x_way)
  let over = (x : Double) => hit_pick(top, vec3(x, 20.0, 9.0), -up_z)
  let through = hit_pick(below, vec3(15.0, 1.0, 1.0), -up_z)
  let at = (picks : Array[@weld.Pick]) => {
    placed_beads(plug_settings(picks), parts)
  }
  one_at(at([over(-10.0)]), -15.0)
  one_at(at([over(12.0)]), 15.0)
  one_at(at([over(-10.0), through]), 15.0)
  one_at(at([wall(15.0)]), 15.0)
  for picks in [[wall(-15.0), wall(15.0)], [over(-20.0), over(20.0)]] {
    let beads = at(picks)
    assert_eq(beads.length(), 2)
    assert_true((beads[0].0 + 15.0).abs() < 1.0e-6)
    assert_true((beads[1].0 - 15.0).abs() < 1.0e-6)
  }
  inspect(
    refusal_of(() => at([{ ..over(-10.0), face: None, }]) |> ignore),
    content="the weld's picks do not say where it goes: the plate has several holes: click the wall or the rim of the one to fill",
  )
}

///|
test "a plug takes the part down its hole, and not one too far" {
  let hole = cuboid(vec3(-10.0, -3.0, -1.0), vec3(10.0, 3.0, 9.0))
  let top = called("top", upper(0.0, [hole]))
  let wall = hit_pick(top, inside_hole, vec3(0.0, 1.0, 0.0))
  let below = (z : Double) => {
    called("below", cuboid(vec3(-30.0, -30.0, z - 5.0), vec3(30.0, 30.0, z)))
  }
  let beside = called(
    "beside",
    cuboid(vec3(10.5, -10.0, 8.0), vec3(20.0, 10.0, 12.0)),
  )
  let made = build(plug_settings([wall]), [top, beside, below(-1.5)])
  assert_eq(made.beads.length(), 1)
  guard made.notices is [PlugGap(gap)] else { fail("no gap told") }
  assert_true(like(gap, 1.5))
  let far = below(-3.0)
  let through = hit_pick(far, inside_hole, -up_z)
  inspect(
    refusal_of(() => {
      build(plug_settings([wall], area=[through]), [top, far]) |> ignore
    }),
    content="the parts are 3.0 mm apart; a plug or slot weld allows at most 2.0 mm (AWS D1.1:2000 5.22.1.1, faying surfaces of plug and slot welds)",
  )
  inspect(
    refusal_of(() => build(plug_settings([wall]), [top, below(-12.0)]) |> ignore),
    content="the parts are 12.0 mm apart; a plug or slot weld allows at most 2.0 mm (AWS D1.1:2000 5.22.1.1, faying surfaces of plug and slot welds)",
  )
}

///|
test "a plug through two holed plates goes down to the base" {
  let holed = (lo : Double, hi : Double) => {
    less(
      cuboid(vec3(-60.0, -40.0, lo), vec3(60.0, 40.0, hi)),
      column(vec3(0.0, 0.0, 0.0), up_z, 8.0, lo - 1.0, hi + 1.0),
    )
  }
  let base = cuboid(vec3(-60.0, -40.0, 0.0), vec3(60.0, 40.0, 10.0))
  let top = called("upper", holed(18.0, 24.0))
  let wall = hit_pick(top, vec3(0.0, 0.0, 21.0), x_way)
  let made = build(plug_settings([wall]), [
    top,
    called("lower", holed(10.0, 18.0)),
    called("base", base),
  ])
  guard made.beads is [bead] else { fail("no bead") }
  let bead = Part::new("", bead)
  is_volume(bead, PI * 64.0 * 14.0)
  let (lo, hi) = bead.bounds()
  assert_true(like(lo.z, 10.0) && like(hi.z, 24.0))
}

///|
test "a tab lower than its plate is covered, and takes a crown" {
  let plate = called(
    "plate",
    less(
      cuboid(vec3(-50.0, -45.0, 34.0), vec3(50.0, 45.0, 40.0)),
      cuboid(vec3(-20.3, -3.3, 33.0), vec3(20.3, 3.3, 41.0)),
    ),
  )
  let tab = called("tab", cuboid(vec3(-20.0, -3.0, 0.0), vec3(20.0, 3.0, 38.0)))
  let wall = hit_pick(plate, vec3(0.0, 0.0, 36.0), vec3(0.0, -1.0, 0.0))
  let fill = (face : String) => {
    let made = build(plug_settings([wall], face~), [plate, tab])
    guard made.beads is [bead] else { fail("no single bead") }
    assert_eq(bead.shells.length(), 1)
    volume(Part::new("", bead))
  }
  let flat = fill("flat")
  let want = 40.6 * 6.6 * 6.0 - 40.0 * 6.0 * 4.0
  assert_true((flat - want).abs() < 1.0e-6 * want)
  assert_true(fill("convex") > flat + 1.0)
}

///|
test "a dish in a hole that widens or has a step" {
  let cap = (r : Double, h : Double) => PI * h * (3.0 * r * r + h * h) / 6.0
  let sunk = upper(0.0, [cone(5.0, -1.0, 10.0, PLATE + 1.0)])
  is_volume(
    plugged(sunk, lower(60.0), inside_hole, x_way, rise=-1.5).0,
    frustum(PLATE, 5.5, 9.5) - cap(9.5, 1.5),
  )
  let bored = upper(0.0, [round_hole(), cone(10.0, 5.0, 10.0, PLATE + 1.0)])
  is_volume(
    plugged(bored, lower(60.0), vec3(0.0, 0.0, 2.0), x_way, rise=-4.0).0,
    PI * (36.0 * 5.0 + 100.0 * 3.0) - cap(10.0, 4.0),
  )
}

///|
/// The volume is the one SolidCraft 0.70.0 gives.
test "a dish that reaches a tab lower than its plate" {
  let plate = less(
    cuboid(vec3(-40.0, -30.0, 0.0), vec3(40.0, 30.0, 4.5)),
    cuboid(vec3(-15.0, -1.0, -1.0), vec3(25.0, 7.0, 5.5)),
  )
  let tab = cuboid(vec3(-14.0, 0.0, -40.0), vec3(24.0, 6.0, 2.25))
  let (body, _) = plugged(
    plate,
    tab,
    vec3(5.0, 3.0, 3.0),
    vec3(0.0, 1.0, 0.0),
    rise=-2.5,
  )
  let v = volume(body)
  assert_true((v - 401.4).abs() < 0.01)
}
