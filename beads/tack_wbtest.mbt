// Ported from `crates/feature-weld/src/weld_tack_tests.rs` and the tack tests of
// `weld_build_tests.rs`.

///|
const TACK : Double = 20.0

///|
fn tack_block(
  a : (Double, Double, Double),
  b : (Double, Double, Double),
) -> Part raise {
  cuboid(vec3(a.0, a.1, a.2), vec3(b.0, b.1, b.2))
}

///|
fn named(name : String, part : Part) -> Part {
  Part::new(name, part.brep)
}

///|
fn face_holding(part : Part, p : Vec3) -> Int32 raise Refusal {
  let d = part.distances(p)
  let mut best = 0
  for i, x in d {
    if x < d[best] - 1.0e-9 {
      best = i
    }
  }
  best
}

///|
fn noted(notes : Array[(Int32, TackNote)]) -> String {
  notes
  .map(note => {
    let what = match note.1 {
      Cut(to) => "cut to \{to}"
      Overlapping => "overlaps"
      Moved(by) => "moved \{by}"
      Bridged(gap) => "bridges \{gap}"
    }
    "\{note.0} \{what}"
  })
  .join(", ")
}

///|
/// The box round a body as it is drawn, its round faces included.
fn drawn_box(b : Part) -> (Vec3, Vec3) raise {
  let points = @tess.tessellate(b.brep, Display(Normal)).positions
  let mut lo = points[0]
  let mut hi = points[0]
  for p in points {
    lo = vec3(lo.x.min(p.x), lo.y.min(p.y), lo.z.min(p.z))
    hi = vec3(hi.x.max(p.x), hi.y.max(p.y), hi.z.max(p.z))
  }
  (lo, hi)
}

///|
/// A quarter of a tack's ellipsoid.
fn quarter_dome(long : Double) -> Double {
  PI * (long / 2.0) * TACK_RADIUS * TACK_RADIUS / 3.0
}

///|
fn assert_close(got : Double, want : Double, what : String) -> Unit raise {
  if (got - want).abs() > 1.0e-6 * want.abs().max(1.0) {
    fail("\{what}: \{got} against \{want}")
  }
}

///|
fn refused_with(f : () -> Unit raise Refusal) -> String {
  try {
    f()
    "built"
  } catch {
    why => why.message()
  }
}

///|
/// A plate 200 long and a stem `thick` thick standing `lift` over it, the joint at the stem's -y
/// face.
fn tack_tee(thick : Double, lift : Double) -> (Part, Part) raise {
  (
    tack_block((-100.0, -30.0, -8.0), (100.0, 30.0, 0.0)),
    tack_block((-100.0, -thick / 2.0, lift), (100.0, thick / 2.0, 40.0 + lift)),
  )
}

///|
fn tee_faces(
  parts : (Part, Part),
  thick : Double,
) -> ((Part, Int32), (Part, Int32)) raise Refusal {
  (
    (parts.0, face_holding(parts.0, vec3(0.0, -20.0, 0.0))),
    (parts.1, face_holding(parts.1, vec3(0.0, -thick / 2.0, 20.0))),
  )
}

///|
fn joint_on(
  parts : (Part, Part),
  thick : Double,
  y : Double,
  z : Double,
) -> TackJoint raise Refusal {
  {
    path: [Straight(vec3(-100.0, y, z), vec3(100.0, y, z))],
    faces: tee_faces(parts, thick),
  }
}

///|
/// The contact between two parts whose run's middle is `middle`.
fn contact_at(a : Part, b : Part, middle : Vec3) -> Contact raise {
  for c in contacts(a, b, REACH) {
    if length((c.run.0 + c.run.1).scale(0.5) - middle) < 1.0e-6 {
      return c
    }
  }
  fail("no joint there")
}

///|
test "length and pitch start at the joint's start" {
  let (spans, notes) = tack_spans(200.0, Pitch(length=TACK, pitch=50.0))
  assert_eq(spans, [(0.0, 20.0), (50.0, 70.0), (100.0, 120.0), (150.0, 170.0)])
  assert_true(notes.is_empty())
  let (spans, _) = tack_spans(170.0, Pitch(length=TACK, pitch=50.0))
  assert_eq(spans.last(), Some((150.0, 170.0)))
}

///|
test "count and length run from end to end, one tack in the middle" {
  let (spans, notes) = tack_spans(200.0, Count(count=4, length=TACK))
  assert_eq(spans, [(0.0, 20.0), (60.0, 80.0), (120.0, 140.0), (180.0, 200.0)])
  assert_true(notes.is_empty())
  let (spans, _) = tack_spans(200.0, Count(count=1, length=TACK))
  assert_eq(spans, [(90.0, 110.0)])
}

///|
test "a joint shorter than a tack, tacks that overlap, a rounded pitch" {
  let (spans, notes) = tack_spans(15.0, Pitch(length=TACK, pitch=50.0))
  assert_eq(spans, [(0.0, 15.0)])
  assert_eq(noted(notes), "0 cut to 15")
  let (spans, notes) = tack_spans(50.0, Pitch(length=TACK, pitch=10.0))
  assert_eq(spans.length(), 4)
  assert_eq(noted(notes), "0 overlaps, 1 overlaps, 2 overlaps, 3 overlaps")
  let (_, notes) = spans_within(200.0, [(150.0, 170.0), (30.0, 50.0)])
  assert_true(notes.is_empty())
  let (spans, notes) = spans_within(300.0, [
    (0.0, 100.0),
    (200.0, 210.0),
    (50.0, 60.0),
  ])
  assert_eq(spans, [(0.0, 100.0), (200.0, 210.0), (50.0, 60.0)])
  assert_eq(noted(notes), "0 overlaps, 2 overlaps")
  let (spans, notes) = tack_spans(
    10000.0,
    Pitch(length=1.0e-6, pitch=10000.000005),
  )
  assert_eq(spans, [(0.0, 1.0e-6)])
  assert_true(notes.is_empty())
}

///|
test "spans out of range are refused" {
  let cases : Array[(Double, TackPlacement)] = [
    (200.0, Pitch(length=TACK, pitch=0.0)),
    (200.0, Pitch(length=@double.not_a_number, pitch=50.0)),
    (200.0, Pitch(length=TACK, pitch=1.0e-9)),
    (200.0, Count(count=0, length=TACK)),
    (-1.0, Count(count=2, length=TACK)),
  ]
  for one in cases {
    assert_not_eq(refused_with(() => ignore(tack_spans(one.0, one.1))), "built")
  }
}

///|
test "tacks on a T joint are quarter domes" {
  let parts = tack_tee(8.0, 0.0)
  let joint = joint_on(parts, 8.0, -4.0, 0.0)
  let tacks = tack_weld(joint, Pitch(length=TACK, pitch=50.0))
  assert_eq(tacks.bodies.length(), 4)
  for b in tacks.bodies {
    assert_close(b.volume(), quarter_dome(TACK), "a tack")
  }
  assert_true(tacks.notes.is_empty())
  // a thin stem doesn't let it through to its far side
  let thin = tack_tee(2.0, 0.0)
  let tacks = tack_weld(
    joint_on(thin, 2.0, -1.0, 0.0),
    Count(count=1, length=TACK),
  )
  assert_close(tacks.bodies[0].volume(), quarter_dome(TACK), "by a thin stem")
  // a longer tack is longer, not higher
  for long in [10.0, 30.0] {
    let tacks = tack_weld(joint, Count(count=1, length=long))
    assert_close(tacks.bodies[0].bounds().1.z, TACK_RADIUS, "its height")
  }
}

///|
fn butt_plates(gap : Double) -> (Part, Part) raise {
  (
    tack_block((-50.0, -30.0, -8.0), (-gap / 2.0, 30.0, 0.0)),
    tack_block((gap / 2.0, -30.0, -8.0), (50.0, 30.0, 0.0)),
  )
}

///|
test "a dome turned at once is the ellipsoid cut by the planes and the parts" {
  let tee = joint_on(tack_tee(8.0, 0.0), 8.0, -4.0, 0.0)
  let (a, b) = butt_plates(0.0)
  let butt : TackJoint = {
    path: [Straight(vec3(0.0, -30.0, 0.0), vec3(0.0, 30.0, 0.0))],
    faces: (
      (a, face_holding(a, vec3(-10.0, 0.0, 0.0))),
      (b, face_holding(b, vec3(10.0, 0.0, 0.0))),
    ),
  }
  for one in [(tee, 30.0), (butt, 20.0)] {
    let (joint, s) = one
    let (at, along) = TackPath::new(joint.path).at(s)
    let (turned, _) = tack_dome(joint, 0, at, along, TACK, true)
    let (cut, _) = tack_dome(joint, 0, at, along, TACK, false)
    assert_close(turned.volume(), cut.volume(), "volume")
    let (p, q) = (drawn_box(turned), drawn_box(cut))
    assert_true(length(p.0 - q.0) < 0.05 && length(p.1 - q.1) < 0.05)
  }
  let tacks = tack_weld(butt, Count(count=1, length=TACK))
  assert_close(tacks.bodies[0].volume(), 2.0 * quarter_dome(TACK), "a butt's")
}

///|
test "a tack across a root gap is the slab of the dome between the faces" {
  let g = 2.0
  let (a, b) = butt_plates(g)
  let joint : TackJoint = {
    path: [Straight(vec3(0.0, -30.0, 0.0), vec3(0.0, 30.0, 0.0))],
    faces: (
      (a, face_holding(a, vec3(-g / 2.0, 0.0, -4.0))),
      (b, face_holding(b, vec3(g / 2.0, 0.0, -4.0))),
    ),
  }
  let tacks = tack_weld(joint, Count(count=1, length=TACK))
  let r = TACK_RADIUS
  assert_close(
    tacks.bodies[0].volume(),
    PI * (TACK / 2.0) * r * (g - g * g * g / (12.0 * r * r)),
    "the tack in the gap",
  )
}

///|
test "a point off the joint is moved onto it, one too far refused" {
  let joint = joint_on(tack_tee(8.0, 0.0), 8.0, -4.0, 0.0)
  let tacks = tack_weld(
    joint,
    Points(length=TACK, points=[vec3(0.0, -6.0, 0.0), vec3(95.0, -4.0, 0.0)]),
  )
  assert_eq(noted(tacks.notes), "0 moved 2, 1 cut to 15")
  assert_close(tacks.bodies[0].volume(), quarter_dome(TACK), "the moved tack")
  assert_close(tacks.bodies[1].volume(), quarter_dome(15.0), "the cut tack")
  inspect(
    refused_with(() => {
      ignore(
        tack_weld(joint, Points(length=TACK, points=[vec3(0.0, -30.0, 0.0)])),
      )
    }),
    content="point 0 lies 26 from the joint, farther than a tack is long; pick it nearer the joint",
  )
}

///|
test "tacks follow a rod standing on a plate" {
  let plate = tack_block((-40.0, -40.0, -8.0), (40.0, 40.0, 0.0))
  let rod = column(vec3(0.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0), 10.0, 0.0, 30.0)
  let joint : TackJoint = {
    path: [
      Round(
        centre=vec3(0.0, 0.0, 0.0),
        x=vec3(1.0, 0.0, 0.0),
        y=vec3(0.0, 1.0, 0.0),
        radius=10.0,
        from=0.0,
        to=PI,
      ),
    ],
    faces: (
      (plate, face_holding(plate, vec3(30.0, 30.0, 0.0))),
      (rod, face_holding(rod, vec3(0.0, 10.0, 15.0))),
    ),
  }
  let tacks = tack_weld(joint, Count(count=3, length=10.0))
  assert_eq(tacks.bodies.length(), 3)
  let flat = quarter_dome(10.0)
  for b in tacks.bodies {
    assert_true(b.volume() > flat && b.volume() < 1.5 * flat)
  }
  for side in [-1.0, 1.0] {
    let (s, c) = (@det.sin(side * 0.4), @det.cos(side * 0.4))
    let on = vec3(-10.0 * s, 10.0 * c, 1.0)
    let by = vec3(-10.05 * s, 10.05 * c, 1.0)
    assert_true(tacks.bodies[1].distances(on).any(d => d < 1.0e-3))
    assert_true(tacks.bodies[1].inside(by))
  }
}

///|
test "free-form and broken paths are refused" {
  let faces = joint_on(tack_tee(8.0, 0.0), 8.0, -4.0, 0.0).faces
  let one : TackPlacement = Count(count=1, length=TACK)
  let line = (a, b) => Straight(vec3(a, -4.0, 0.0), vec3(b, -4.0, 0.0))
  inspect(
    refused_with(() => {
      ignore(tack_weld({ path: [line(-10.0, 0.0), Free], faces, }, one))
    }),
    content="piece 1 of the joint is a free-form curve: tacks along it are not built yet",
  )
  inspect(
    refused_with(() => {
      ignore(
        tack_weld({ path: [line(-50.0, 0.0), line(1.0, 50.0)], faces, }, one),
      )
    }),
    content="joint pieces that do not meet end to end",
  )
}

///|
test "tacks on a joint found are those on its drawn path" {
  let parts = tack_tee(8.0, 0.0)
  let c = contact_at(parts.0, parts.1, vec3(0.0, -4.0, 0.0))
  let tacks = tack_weld(
    tack_joint_of([parts.0, parts.1], c),
    Count(count=3, length=TACK),
  )
  assert_eq(tacks.bodies.length(), 3)
  for b in tacks.bodies {
    assert_close(b.volume(), quarter_dome(TACK), "a found tack")
  }
  let (a, b) = butt_plates(0.0)
  let c = contact_at(a, b, vec3(0.0, 0.0, 0.0))
  let tacks = tack_weld(tack_joint_of([a, b], c), Count(count=1, length=TACK))
  assert_close(tacks.bodies[0].volume(), 2.0 * quarter_dome(TACK), "a butt's")
}

///|
test "tacks bridge a gap with a note, whether the joint is found or drawn" {
  let parts = tack_tee(8.0, 1.0)
  let three : TackPlacement = Count(count=3, length=TACK)
  let c = contact_at(parts.0, parts.1, vec3(0.0, -4.0, 1.0))
  let found = tack_weld(tack_joint_of([parts.0, parts.1], c), three)
  assert_eq(found.bodies.length(), 3)
  for i, note in found.notes {
    guard note is (at, Bridged(gap)) else { fail("another note") }
    assert_eq(at, i)
    assert_close(gap, 1.0, "the gap")
  }
  for b in found.bodies {
    let (lo, hi) = drawn_box(b)
    assert_true(lo.z.abs() < 1.0e-6 && hi.z > 2.0 && hi.y <= -4.0 + 1.0e-6)
    assert_eq(made_lumps(b).length(), 1)
  }
  assert_true(found.bodies[1].inside(vec3(0.0, -4.5, 0.5)))
  for z in [1.0, 0.0] {
    let drawn = tack_weld(joint_on(parts, 8.0, -4.0, z), three)
    for i, b in drawn.bodies {
      assert_close(b.volume(), found.bodies[i].volume(), "a drawn path's")
    }
  }
}

///|
test "a tack bridges a butt joint's gap evenly" {
  let (a, b) = butt_plates(1.0)
  let c = contact_at(a, b, vec3(-0.5, 0.0, 0.0))
  let tacks = tack_weld(tack_joint_of([a, b], c), Count(count=1, length=TACK))
  guard tacks.notes is [(0, Bridged(gap))] else { fail("no gap told") }
  assert_close(gap, 1.0, "the gap")
  let (lo, hi) = tacks.bodies[0].bounds()
  assert_true((lo.x + hi.x).abs() < 1.0e-6)
}

///|
test "a gap wider than a tack, or a part reaching into the other, is refused" {
  let one : TackPlacement = Count(count=1, length=TACK)
  let far = tack_tee(8.0, 10.0)
  inspect(
    refused_with(() => ignore(tack_weld(joint_on(far, 8.0, -4.0, 10.0), one))),
    content="at tack 1 the parts stand 10.00 mm apart (negative: one reaches into the other); a tack bridges at most 4.24 mm: close the gap",
  )
  let sunk = tack_tee(8.0, -1.0)
  let c = contact_at(sunk.0, sunk.1, vec3(0.0, -4.0, -1.0))
  inspect(
    refused_with(() => {
      ignore(tack_weld(tack_joint_of([sunk.0, sunk.1], c), one))
    }),
    content="at tack 1 the parts stand -1.00 mm apart (negative: one reaches into the other); a tack bridges at most 4.24 mm: close the gap",
  )
  // drawn on the faces it is the tack in the corner they show
  let tacks = tack_weld(joint_on(sunk, 8.0, -4.0, 0.0), one)
  assert_true(tacks.notes.is_empty())
  assert_close(tacks.bodies[0].volume(), quarter_dome(TACK), "the corner shown")
}

///|
test "the gap is the parts' distance wherever the path is drawn" {
  let parts = tack_tee(8.0, 3.0)
  let one : TackPlacement = Count(count=1, length=TACK)
  let off = tack_weld(joint_on(parts, 8.0, -10.0, 1.5), one)
  guard off.notes is [(0, Bridged(gap))] else { fail("no gap told") }
  assert_close(gap, 3.0, "the gap")
  let at_corner = tack_weld(joint_on(parts, 8.0, -4.0, 0.0), one)
  assert_close(
    off.bodies[0].volume(),
    at_corner.bodies[0].volume(),
    "the tack drawn off the corner",
  )
}

///|
/// A pick of a face by a point of it, or of an edge.
fn tack_pick(
  parts : Array[Part],
  name : String,
  p : Vec3,
  edge : Bool,
) -> @weld.Pick raise Refusal {
  guard parts.iter().find_first(part => part.name == name) is Some(part) else {
    refuse("no such part")
  }
  let index = if edge {
    part.edge_at(p).unwrap_or(0)
  } else {
    face_holding(part, p)
  }
  {
    point: None,
    edge: if edge {
      Some(p)
    } else {
      None
    },
    face: if edge {
      None
    } else {
      Some(p)
    },
    body: Some(name),
    index: Some(index.to_uint64()),
    name: None,
    from_edges: None,
    source: None,
  }
}

///|
fn tack_settings(
  mode : String,
  size : Array[(String, Double)],
  picks : Array[@weld.Pick],
  group~ : String = "line",
  side~ : String = "arrow",
  skip~ : Array[Int32] = [],
) -> @weld.Settings {
  let usual = @weld.Settings::default()
  {
    ..usual,
    weld_type: "tack",
    tack_mode: mode,
    size: Map::from_array(size),
    picks: Map::from_array([(group, picks)]),
    side,
    sections: skip.map(number => {
      number: number.reinterpret_as_uint(),
      other_side: false,
      start: None,
      length: None,
      ends: None,
      last_end: None,
      skip: true,
    }),
  }
}

///|
test "tacks go round a tube and along a rod lying on a plate" {
  let plate = named(
    "plate",
    tack_block((-40.0, -40.0, -8.0), (40.0, 40.0, 0.0)),
  )
  let up = vec3(0.0, 0.0, 1.0)
  let o = vec3(0.0, 0.0, 0.0)
  let tube = named(
    "tube",
    combined(
      column(o, up, 20.0, 0.0, 40.0),
      column(o, up, 16.0, -1.0, 41.0),
      Difference,
    ).unwrap(),
  )
  let tacks = (parts : Array[Part], name, on, flat) => {
    let picks = [
      tack_pick(parts, name, on, false),
      tack_pick(parts, "plate", flat, false),
    ]
    build(tack_settings("count", [("l", 6.0), ("n", 4.0)], picks), parts).beads
  }
  let round = tacks(
    [tube, plate],
    "tube",
    vec3(20.0, 0.0, 20.0),
    vec3(30.0, 0.0, 0.0),
  )
  assert_eq(round.length(), 4)
  let turns = []
  for b in round {
    let (lo, hi) = Part::new("", b).bounds()
    turns.push(@det.atan2(lo.y + hi.y, lo.x + hi.x))
  }
  turns.sort()
  for i in 0..<4 {
    let gap = turns[(i + 1) % 4] - turns[i]
    let gap = if gap < 0.0 { gap + 2.0 * PI } else { gap }
    assert_true((gap - PI / 2.0).abs() < 0.02)
  }
  let rod = named(
    "rod",
    column(vec3(-30.0, 0.0, 10.0), vec3(1.0, 0.0, 0.0), 10.0, 0.0, 60.0),
  )
  let along = tacks(
    [rod, plate],
    "rod",
    vec3(0.0, 8.660254037844386, 5.0),
    vec3(0.0, 15.0, 0.0),
  )
  assert_eq(along.length(), 4)
  for b in along {
    let (lo, hi) = Part::new("", b).bounds()
    assert_true(lo.x > -30.000001 && hi.x < 30.000001 && lo.z > -1.0e-6)
  }
}

///|
test "tacks go round a pipe joint with a gap" {
  let x = vec3(1.0, 0.0, 0.0)
  let pipe = (name, from) => {
    let o = vec3(from, 0.0, 0.0)
    named(
      name,
      combined(
        column(o, x, 20.0, 0.0, 39.0),
        column(o, x, 16.0, -1.0, 40.0),
        Difference,
      ).unwrap(),
    )
  }
  let parts = [pipe("a", -40.0), pipe("b", 1.0)]
  for group in ["line", "groove"] {
    let made = build(
      tack_settings(
        "count",
        [("l", 15.0), ("n", 3.0)],
        [tack_pick(parts, "a", vec3(-1.0, 0.0, 18.0), false)],
        group~,
      ),
      parts,
    )
    assert_eq(made.beads.length(), 3)
    let gaps = made.notices.filter(n => {
      n is TackGap(gap~, ..) && (gap - 2.0).abs() < 1.0e-6
    })
    assert_eq(gaps.length(), 3)
    for b in made.beads {
      let (lo, hi) = Part::new("", b).bounds()
      // across the gap from one pipe onto the other, out of the skin
      assert_true(lo.x < -1.0 && hi.x > 1.0)
    }
  }
}

///|
test "tacks build from their record, some left out" {
  let parts = [
    named("plate", tack_block((-50.0, -30.0, -8.0), (50.0, 30.0, 0.0))),
    named("stem", tack_block((-50.0, -4.0, 0.0), (50.0, 4.0, 40.0))),
  ]
  let picks = [
    tack_pick(parts, "plate", vec3(0.0, -20.0, 0.0), false),
    tack_pick(parts, "stem", vec3(0.0, -4.0, 20.0), false),
  ]
  let size = [("l", 10.0), ("n", 3.0)]
  assert_eq(build(tack_settings("count", size, picks), parts).beads.length(), 3)
  assert_eq(
    build(tack_settings("count", size, picks, skip=[2]), parts).beads.length(),
    2,
  )
  inspect(
    refused_with(() => {
      ignore(build(tack_settings("count", size, picks, skip=[1, 2, 3]), parts))
    }),
    content="the weld's picks do not say where it goes: every tack is left out: untick one in Instances to skip",
  )
}

///|
test "tacks lie on the side asked for" {
  let span = (parts, picks, side) => {
    let made = build(
      tack_settings("pitch", [("l", 15.0), ("e", 40.0)], picks, side~),
      parts,
    )
    let mut lo = vec3(1.0e9, 1.0e9, 1.0e9)
    let mut hi = -lo
    for b in made.beads {
      let (p, q) = Part::new("", b).bounds()
      lo = vec3(lo.x.min(p.x), lo.y.min(p.y), lo.z.min(p.z))
      hi = vec3(hi.x.max(q.x), hi.y.max(q.y), hi.z.max(q.z))
    }
    (lo, hi)
  }
  let parts = [
    named("a", tack_block((-40.0, 0.0, 0.0), (-1.0, 120.0, 6.0))),
    named("b", tack_block((1.0, 0.0, 0.0), (40.0, 120.0, 6.0))),
  ]
  let picks = [tack_pick(parts, "a", vec3(-1.0, 60.0, 2.9), false)]
  assert_true(span(parts, picks, "arrow").0.z >= 6.0 - 1.0e-6)
  assert_true(span(parts, picks, "other").1.z <= 1.0e-6)
  // an upright on a plate's edge: the corner, or under the upright
  let parts = [
    named("flat", tack_block((0.0, -70.0, 0.0), (120.0, 0.0, 8.0))),
    named("upright", tack_block((0.0, 0.0, 8.0), (120.0, 8.0, 68.0))),
  ]
  let picks = [tack_pick(parts, "upright", vec3(60.0, 0.0, 8.0), true)]
  let (lo, hi) = span(parts, picks, "arrow")
  assert_true(hi.y <= 1.0e-6 && lo.z >= 8.0 - 1.0e-6)
  let (lo, hi) = span(parts, picks, "other")
  assert_true(lo.y >= -1.0e-6 && hi.z <= 8.0 + 1.0e-6)
  // behind the web of a T
  let parts = [
    named("web", tack_block((-4.0, -20.0, 8.0), (4.0, 20.0, 40.0))),
    named("base", tack_block((-30.0, -20.0, 0.0), (30.0, 20.0, 8.0))),
  ]
  let picks = [tack_pick(parts, "web", vec3(-4.0, 0.0, 20.0), false)]
  assert_true(span(parts, picks, "arrow").1.x <= -4.0 + 1.0e-6)
  assert_true(span(parts, picks, "other").0.x >= 4.0 - 1.0e-6)
}

///|
/// A block between two corners given in a frame.
fn framed_block(frame : Plane, a : Vec3, b : Vec3) -> Part raise {
  extruded(
    frame,
    polygon([
      { x: a.x, y: a.y, },
      { x: b.x, y: a.y, },
      { x: b.x, y: b.y, },
      { x: a.x, y: b.y, },
    ]),
    a.z,
    b.z,
  )
}

///|
test "a tack stays at its place where the gap widens along the joint" {
  // the stem's lower edge rises 1 in 4 along x, 3 above the plate in the middle; square to it the
  // plate is 3 sqrt(17) / 4 away
  let root = 17.0.sqrt()
  let (c, s) = (4.0 / root, 1.0 / root)
  let stem = framed_block(
    { origin: vec3(0.0, 0.0, 3.0), x: vec3(c, 0.0, s), y: vec3(0.0, 1.0, 0.0), },
    vec3(-11.0, -4.0, 0.0),
    vec3(11.0, 4.0, 40.0),
  )
  let plate = tack_block((-100.0, -30.0, -8.0), (100.0, 30.0, 0.0))
  let joint : TackJoint = {
    path: [Straight(vec3(-10.0, -4.0, 0.5), vec3(10.0, -4.0, 5.5))],
    faces: (
      (plate, face_holding(plate, vec3(0.0, -20.0, 0.0))),
      (stem, face_holding(stem, vec3(0.0, -4.0, 20.0))),
    ),
  }
  let tacks = tack_weld(joint, Count(count=1, length=10.0))
  guard tacks.notes is [(0, Bridged(gap))] else { fail("no gap told") }
  assert_close(gap, 3.0 * root / 4.0, "the gap")
  assert_eq(made_lumps(tacks.bodies[0]).length(), 1)
  assert_true(tacks.bodies[0].inside(vec3(1.0, -4.5, 0.5)))
}

///|
test "tacks follow the parts turned and moved" {
  // 37 degrees about (1, 2, 3)
  let angle = 37.0 * PI / 180.0
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  let axis = vec3(1.0, 2.0, 3.0).scale(1.0 / 14.0.sqrt())
  let turn = (v : Vec3) => {
    v.scale(c) + cross(axis, v).scale(s) + axis.scale(dot(axis, v) * (1.0 - c))
  }
  let place = (v : Vec3) => turn(v) + vec3(10.0, -20.0, 5.0)
  let frame : Plane = {
    origin: place(vec3(0.0, 0.0, 0.0)),
    x: turn(vec3(1.0, 0.0, 0.0)),
    y: turn(vec3(0.0, 1.0, 0.0)),
  }
  for lift in [0.0, 1.0] {
    let here = tack_tee(8.0, lift)
    let there = (
      framed_block(frame, vec3(-100.0, -30.0, -8.0), vec3(100.0, 30.0, 0.0)),
      framed_block(
        frame,
        vec3(-100.0, -4.0, lift),
        vec3(100.0, 4.0, 40.0 + lift),
      ),
    )
    let middle = vec3(0.0, -4.0, lift)
    let two : TackPlacement = Count(count=2, length=TACK)
    let a = tack_weld(
      tack_joint_of([here.0, here.1], contact_at(here.0, here.1, middle)),
      two,
    )
    let b = tack_weld(
      tack_joint_of(
        [there.0, there.1],
        contact_at(there.0, there.1, place(middle)),
      ),
      two,
    )
    assert_eq(b.bodies.length(), 2)
    assert_eq(b.notes.length(), a.notes.length())
    // the middle of each body's corners; the joint may run the other way there
    let middle_of = (body : Part) => {
      let points = body.brep.vertices.map(v => v.point)
      let mut sum = vec3(0.0, 0.0, 0.0)
      for p in points {
        sum = sum + p
      }
      sum.scale(1.0 / points.length().to_double())
    }
    for body in a.bodies {
      let at = place(middle_of(body))
      assert_true(b.bodies.any(t => length(middle_of(t) - at) < 1.0e-6))
    }
    for i, body in a.bodies {
      assert_close(b.bodies[i].volume(), body.volume(), "a moved tack")
    }
  }
}
