///|
let odd_numbers : Array[Double] = [
  @double.not_a_number, @double.infinity, @double.neg_infinity, 1.7976931348623157e308,
  -1.7976931348623157e308, 2.2250738585072014e-308, -1.0, 0.0, 1.0e-300, 1.0e300,
]

///|
/// Six straight teeth, 28 over 23 mm, 6 mm wide.
fn six_teeth() -> Outline raise Failure {
  let teeth : StraightTeeth = {
    teeth: 6,
    major_diameter: 28.0,
    minor_diameter: 23.0,
    tooth_width: 6.0,
    root_round: 0.0,
    tip: Plain,
  }
  teeth.outline(0.002)
}

///|
fn twenty_teeth() -> Outline raise Failure {
  {
    ..Numbers::new(Involute, Shaft, 20, 20.0),
    modul: Some(1.5),
    side_clearance: Some(0.06),
    tip_clearance: Some(0.2),
  }.plan().pair.shaft
}

///|
fn near(a : Point, b : Point) -> Bool {
  (a.x - b.x).abs() < 1.0e-9 && (a.y - b.y).abs() < 1.0e-9
}

///|
fn seg_ends(s : @values.Seg2) -> (Point, Point) {
  match s {
    Line(a~, b~) | Conic(a~, b~, ..) => (a, b)
    Arc(center~, radius~, start~, sweep~) => {
      let at = (angle : Double) => {
        let (s, c) = @det.sin_cos(angle)
        pt(center.x + radius * c, center.y + radius * s)
      }
      (at(start), at(start + sweep))
    }
    Cubic(p0~, p3~, ..) => (p0, p3)
    Bezier(points) => (points[0], points[points.length() - 1])
  }
}

///|
fn is_closed(segs : Array[@values.Seg2]) -> Bool {
  segs
  .mapi((i, s) => near(seg_ends(s).1, seg_ends(segs[(i + 1) % segs.length()]).0))
  .all(ok => ok)
}

///|
test "an angle belongs to the tooth whose top is nearest" {
  let pitch = TAU / 8.0
  for k in 0..<8 {
    let top = k.to_double() * pitch
    for by in [0.0, 0.4 * pitch, -0.4 * pitch, TAU, -TAU] {
      assert_eq(tooth_at(8, 0.0, top + by), k)
    }
    assert_eq(tooth_at(8, 0.3, top + 0.3), k)
  }
  assert_eq(tooth_at(8, 0.0, 0.6 * pitch), 1)
  assert_eq(tooth_at(8, 0.0, -0.6 * pitch), 7)
  assert_eq(tooth_at(0, 0.0, 1.0), 0)
  for h in odd_numbers {
    for k in [tooth_at(8, h, 1.0), tooth_at(8, 0.0, h)] {
      assert_true(k >= 0 && k < 8)
    }
  }
}

///|
test "an outline is one loop with its pieces in order" {
  for outline in [six_teeth(), twenty_teeth()] {
    let whole = outline.as_loop(0.0)
    assert_eq(whole.pieces.length(), outline.tooth.length() * outline.teeth)
    let mut next = 0
    for piece in whole.pieces {
      assert_eq(piece.first, next)
      next += piece.count
    }
    assert_eq(next, whole.segs.length())
    let tops = whole.pieces.filter(p => p.top)
    assert_true(tops.length() >= outline.teeth)
    let turned = outline.as_loop(0.25).pieces.filter(p => p.top)
    assert_true((turned[0].middle - tops[0].middle - 0.25).abs() < 1.0e-12)
    let free = whole.segs.filter_map(curve_end)
    assert_true(whole.joints.all(j => free.contains(j)))
    assert_true(is_closed(whole.segs))
  }
}

///|
test "the faces of a splined shaft and of a hub have their names" {
  let six = six_teeth()
  let names = six.as_loop(0.0).names("space", 6, 0.0)
  // Tooth 0 is at the angle 0, its space after it.
  let once : Array[String] = []
  for name in names {
    let whole = name.split(".").next().unwrap().to_owned()
    if !once.contains(whole) {
      once.push(whole)
    }
  }
  assert_eq(once.length(), 6 * six.tooth.length())
  debug_inspect(
    once.iter().take(8).to_array(),
    content=(
      #|[
      #|  "space5:flank:0",
      #|  "tip0",
      #|  "space0:flank:1",
      #|  "space0:root",
      #|  "space0:flank:0",
      #|  "tip1",
      #|  "space1:flank:1",
      #|  "space1:root",
      #|]
    ),
  )
  let many = twenty_teeth().as_loop(0.0)
  let names = many.names("space", 20, 0.0)
  assert_eq(Set::from_array(names).length(), names.length())
  debug_inspect(
    names.iter().take(12).to_array(),
    content=(
      #|[
      #|  "space19:fillet:0",
      #|  "space19:fillet:0.1",
      #|  "space19:flank:0",
      #|  "tip0",
      #|  "space0:flank:1",
      #|  "space0:fillet:1",
      #|  "space0:fillet:1.1",
      #|  "space0:root",
      #|  "space0:fillet:0",
      #|  "space0:fillet:0.1",
      #|  "space0:flank:0",
      #|  "tip1",
      #|]
    ),
  )
  // The whole turned by a tooth, and counted from there.
  let turned = twenty_teeth().as_loop(TAU / 20.0)
  assert_eq(turned.names("space", 20, TAU / 20.0), names)
}

///|
test "an outline that is no profile is refused" {
  let words = piece => why_not(() => add_segments(piece, [], []))
  debug_inspect(
    [
      words(Curve(points=[pt(1.0, 0.0), pt(0.0, 1.0)], role=Flank)),
      words(
        Spline(
          degree=3,
          knots=[],
          control=[pt(1.0, 0.0), pt(0.0, 1.0)],
          role=Flank,
        ),
      ),
    ],
    content=(
      #|[
      #|  "the spline's outline cannot be made into a profile: a curve of the outline was not fitted",
      #|  "the spline's outline cannot be made into a profile: the knots and control points do not describe a spline",
      #|]
    ),
  )
}

///|
test "the section of a cutter follows the space and keeps its arcs" {
  let outline = six_teeth()
  let (root, top) = outline.radii
  let space = outline.space_after(0.0, top + 0.5)
  assert_true(space.apart)
  let cut = space.cutter(root, 5.0, top + 0.5).unwrap()
  let segs = cut.section.segs
  assert_eq(segs.length(), space.floor.length() + 3)
  assert_eq(cut.section.names.length(), segs.length())
  let mut arcs = 0
  for i, piece in space.floor {
    if piece is Arc(centre~, radius~, start~, sweep~, ..) {
      arcs += 1
      assert_eq(segs[i], Arc(center=centre, radius~, start~, sweep~))
    }
  }
  assert_true(arcs > 0 && is_closed(segs))
  let last = segs.length() - 1
  assert_true(near(seg_ends(segs[last - 2]).0, space.before))
  assert_true(near(seg_ends(segs[last]).1, space.after))
  assert_true((cut.from.y + cut.to.y).abs() < 1.0e-9)
  let (s, c) = @det.sin_cos(cut.middle)
  assert_true(near(cut.axis_at, pt((root + 5.0) * c, (root + 5.0) * s)))
  assert_true(near(cut.axis_dir, pt(-s, c)))
}

///|
test "a space too wide for one cutter ends square" {
  let at = (r : Double, angle : Double) => {
    pt(@det.cos(angle) * r, @det.sin(angle) * r)
  }
  let half = PI / 2.0 + 0.6
  let space : SpaceSection = {
    floor: [
      Arc(
        centre=pt(0.0, 0.0),
        radius=10.0,
        start=half,
        sweep=-(PI + 1.2),
        role=Root,
      ),
    ],
    after: at(10.0, half),
    before: at(10.0, -half),
    apart: true,
  }
  assert_true(space.cutter(8.0, 5.0, 11.0) is None)
  let region = space.region(11.0)
  assert_eq(region.segs.length(), 4)
  assert_true(is_closed(region.segs))
  guard region.segs[2] is Arc(center~, radius~, sweep~, ..) else {
    fail("no arc")
  }
  assert_eq((center, radius), (pt(0.0, 0.0), 11.0))
  assert_true((sweep - (PI + 1.2)).abs() < 1.0e-12)
  assert_true(near(seg_ends(region.segs[3]).0, at(11.0, half)))
  let wide : SpaceSection = {
    floor: [],
    after: at(10.0, 0.05),
    before: at(10.0, 0.1),
    apart: true,
  }
  guard wide.region(12.0).segs[1] is Arc(sweep~, ..) else { fail("no arc") }
  assert_true((sweep - (TAU - 0.05)).abs() < 1.0e-12)
  debug_inspect(
    [
      why_not(() => ignore(space.region(9.0))),
      why_not(() => ignore({ ..wide, before: wide.after, }.region(11.0))),
    ],
    content=(
      #|[
      #|  "radius",
      #|  "the tops of two teeth meet: there is no space between them",
      #|]
    ),
  )
}

///|
test "the whole space of an involute shaft closes" {
  let outline = twenty_teeth()
  let (root, top) = outline.radii
  let space = outline.space_after(0.0, top + 0.5)
  let region = space.region(top + 0.5)
  let cut = space.cutter(root, 5.0, top + 0.5).unwrap().section
  assert_true(is_closed(region.segs) && is_closed(cut.segs))
  let floor = region.segs.length() - 3
  assert_eq(region.segs[:floor].to_owned(), cut.segs[:floor].to_owned())
  assert_eq(region.joints, cut.joints)
  assert_eq(region.names, cut.names)
  assert_eq(Set::from_array(region.names).length(), region.names.length())
}

///|
test "the section of a chamfer takes off the corner" {
  let chamfer : EndChamfer = {
    radius: 10.0,
    radial: 1.0,
    axial: 1.0,
    past: 0.0,
    flush: None,
  }
  let shaft = chamfer.section(0.1, outside=true).unwrap()
  assert_eq((shaft.points.length(), shaft.slope), (3, 2))
  for i, w in [pt(8.9, -0.1), pt(10.1, -0.1), pt(10.1, 1.1)] {
    assert_true(near(shaft.points[i], w))
  }
  let bore = chamfer.section(0.1, outside=false).unwrap()
  assert_eq((bore.points.length(), bore.slope), (3, 1))
  let neck = { ..chamfer, flush: Some(9.5), }
    .section(0.1, outside=true)
    .unwrap()
  assert_eq((neck.points.length(), neck.slope), (4, 2))
  assert_true(near(neck.points[0], pt(9.5, 0.0)))
  let bad : Array[EndChamfer] = [
    { ..chamfer, flush: Some(10.5), },
    { ..chamfer, radial: @double.not_a_number, },
    { ..chamfer, axial: 0.0, },
    { ..chamfer, radial: 10.5, },
  ]
  for bad in bad {
    assert_true(bad.section(0.1, outside=true) is None)
  }
  assert_true(chamfer.section(@double.infinity, outside=true) is None)
  for h in odd_numbers {
    let odd : EndChamfer = {
      radius: h,
      radial: h,
      axial: 1.0,
      past: h,
      flush: Some(h),
    }
    for outside in [true, false] {
      if odd.section(h, outside~) is Some(s) {
        assert_true(s.points.all(p => p.is_finite() && p.x > 0.0))
      }
    }
  }
}

///|
fn vec(x : Double, y : Double, z : Double) -> @values.Vec3 {
  { x, y, z, }
}

///|
/// A round face along z, 10 mm in radius and 30 mm long, about (1, 2).
let upright : RoundFace = {
  axis_point: { x: 1.0, y: 2.0, z: 0.0, },
  axis: { x: 0.0, y: 0.0, z: 1.0, },
  radius: 10.0,
  start: 0.0,
  end: 30.0,
}

///|
test "angle 0 follows the world's axes" {
  assert_eq(
    angle_zero(vec(0.0, 0.0, -2.0)),
    Some((vec(1.0, 0.0, 0.0), vec(0.0, 0.0, 2.0))),
  )
  assert_eq(
    angle_zero(vec(1.0, 0.0, 0.0)).map(a => a.0),
    Some(vec(0.0, 1.0, 0.0)),
  )
  assert_eq(
    angle_zero(vec(0.0, 1.0, 0.0)).map(a => a.0),
    Some(vec(0.0, 0.0, 1.0)),
  )
  let slant = vec(0.0, 0.6, 0.8)
  let x = angle_zero(slant).unwrap().0
  assert_true(x.dot(slant).abs() < 1.0e-15)
  assert_true((x.length() - 1.0).abs() < 1.0e-15)
  for bad in [@double.not_a_number, @double.infinity] {
    assert_true(angle_zero(vec(bad, 0.0, 1.0)) is None)
  }
}

///|
test "a seat has its end, its plane and the pick on the face" {
  assert_eq(upright.off(vec(13.0, 2.0, 40.0)), 2.0)
  assert_true(upright.nearer_start(vec(0.0, 0.0, 15.0)))
  assert_true(!upright.nearer_start(vec(0.0, 0.0, 16.0)))
  let pick = vec(1.0, 14.0, 25.0)
  let seat = upright.seat(pick, None).unwrap()
  assert_eq(seat.plane.origin, vec(1.0, 2.0, 30.0))
  assert_eq(seat.plane.x, vec(1.0, 0.0, 0.0))
  assert_eq(plane_normal(seat.plane), vec(0.0, 0.0, 1.0))
  assert_eq((seat.inward, seat.room), (-1.0, 30.0))
  assert_true((seat.at - vec(1.0, 12.0, 25.0)).length() < 1.0e-9)
  let seat = upright.seat(pick, Some(vec(1.0, 2.0, 0.0))).unwrap()
  assert_eq((seat.plane.origin, seat.inward), (vec(1.0, 2.0, 0.0), 1.0))
  let on_axis = vec(1.0, 2.0, 5.0)
  assert_eq(upright.seat(on_axis, None).unwrap().at, on_axis)
  let nan = @double.not_a_number
  let refused : Array[RoundFace] = [
    { ..upright, axis: vec(nan, 0.0, 1.0), },
    { ..upright, axis: vec(0.0, 0.0, 0.0), },
    { ..upright, end: 0.0, },
    { ..upright, radius: nan, },
    { ..upright, end: @double.infinity, },
  ]
  debug_inspect(
    refused.map(f => f.seat(vec(1.0, 0.0, 0.0), None)),
    content=(
      #|[
      #|  Err(NoDirection),
      #|  Err(NoPlane),
      #|  Err(NoSize),
      #|  Err(NoSize),
      #|  Err(NoSize),
      #|]
    ),
  )
}

///|
test "a start is looked for beside the rim, then on the axis" {
  assert_eq(upright.starts(vec(11.0, 2.0, 3.0), bore=false), [
    vec(6.0, 2.0, 0.0),
    vec(8.5, 2.0, 0.0),
    vec(10.0, 2.0, 0.0),
    vec(1.0, 2.0, 0.0),
  ])
  let bore = upright.starts(vec(11.0, 2.0, 29.0), bore=true)
  assert_eq((bore[0], bore[3]), (vec(16.0, 2.0, 30.0), vec(1.0, 2.0, 30.0)))
}

///|
/// A piece of a body turned about the axis of a seat: its stretch along it, and its inner and
/// outer radius at either end.
priv struct Turned {
  from : Double
  to : Double
  inner : (Double, Double)
  outer : (Double, Double)
}

///|
fn ring(from : Double, to : Double, hole : Double, outside : Double) -> Turned {
  { from, to, inner: (hole, hole), outer: (outside, outside), }
}

///|
/// Where between `lo` and `hi` a value running straight between its ends is above 0.
fn above_zero(
  lo : Double,
  hi : Double,
  a : Double,
  b : Double,
) -> (Double, Double)? {
  let z = lo + a / (a - b) * (hi - lo)
  match (a > 0.0, b > 0.0) {
    (true, true) => Some((lo, hi))
    (false, false) => None
    (true, _) => Some((lo, z))
    _ => Some((z, hi))
  }
}

///|
fn Turned::at(self : Turned, z : Double) -> (Double, Double) {
  let t = (z - self.from) / (self.to - self.from)
  let along = (ends : (Double, Double)) => ends.0 + (ends.1 - ends.0) * t
  (along(self.inner), along(self.outer))
}

///|
/// What of the piece is in a probe: its stretch and its radius.
fn Turned::met(self : Turned, p : Probe) -> (Double, Double, Double)? {
  let hole = p.inner.unwrap_or(0.0)
  let (lo, hi) = (larger(self.from, p.from), smaller(self.to, p.to))
  guard lo < hi &&
    above_zero(lo, hi, p.outer - self.at(lo).0, p.outer - self.at(hi).0)
    is Some((lo, hi)) &&
    lo < hi &&
    above_zero(lo, hi, self.at(lo).1 - hole, self.at(hi).1 - hole)
    is Some((lo, hi)) &&
    lo < hi else {
    return None
  }
  Some((lo, hi, smaller(larger(self.at(lo).1, self.at(hi).1), p.outer)))
}

///|
fn extent_of(pieces : Array[(Double, Double, Double)]) -> Extent {
  let first = pieces[0]
  let mut all : Extent = { low: first.0, high: first.1, across: first.2, }
  for p in pieces {
    all = {
      low: smaller(all.low, p.0),
      high: larger(all.high, p.1),
      across: larger(all.across, p.2),
    }
  }
  all
}

///|
fn body_extent(body : Array[Turned]) -> Extent {
  extent_of(body.map(t => (t.from, t.to, larger(t.outer.0, t.outer.1))))
}

///|
fn asks(body : Array[Turned]) -> (Probe) -> Met {
  p => {
    let met = body.filter_map(t => t.met(p))
    if met.is_empty() {
      Nothing
    } else {
      Part(extent_of(met))
    }
  }
}

///|
/// A round face of radius 10 that starts at 0 and runs 30 along z.
let at_zero : Seat = {
  plane: {
    origin: { x: 0.0, y: 0.0, z: 0.0, },
    x: { x: 1.0, y: 0.0, z: 0.0, },
    y: { x: 0.0, y: 1.0, z: 0.0, },
  },
  inward: 1.0,
  room: 30.0,
  at: { x: 10.0, y: 0.0, z: 15.0, },
}

///|
fn shaft_with(past : Array[Turned]) -> Array[Turned] {
  [ring(0.0, 30.0, 0.0, 10.0), ..past]
}

///|
fn hub_with(past : Array[Turned]) -> Array[Turned] {
  [ring(0.0, 30.0, 5.0, 20.0), ..past]
}

///|
fn end_of(
  body : Array[Turned],
  radius : Double,
  reach : Double,
  bore~ : Bool,
) -> End raise {
  let mut asked = 0
  let probe = asks(body)
  let end = at_zero.past_end(
    radius,
    reach,
    Some(body_extent(body)),
    p => {
      asked += 1
      probe(p)
    },
    bore~,
  )
  assert_true(asked <= MOST_PROBES)
  end
}

///|
fn about(a : Double, b : Double, by : Double) -> Bool {
  (a - b).abs() < by
}

///|
/// A cone past the end, from `rim` at its far end to the face's radius of 10.
fn taper(long : Double, rim : Double) -> Turned {
  { from: -long, to: 0.0, inner: (0.0, 0.0), outer: (rim, 10.0), }
}

///|
test "what lies past the end of a shaft's face" {
  // Nothing.
  let end = end_of(shaft_with([]), 10.0, 9.0, bore=false)
  assert_true(end.free && end.open && end.out && !end.step && !end.cone)
  assert_eq((end.end, end.through, end.run_out()), (0.0, 0.0, 0.0))
  assert_eq(end.run_past(0.1), 0.1)
  // A shoulder.
  let end = end_of(
    shaft_with([ring(-5.0, 0.0, 0.0, 15.0)]),
    10.0,
    9.0,
    bore=false,
  )
  assert_eq(end, End::shut(10.0))
  assert_eq((end.run_out(), end.run_past(0.1)), (0.0, 0.0))
  // A neck.
  let end = end_of(
    shaft_with([ring(-20.0, 0.0, 0.0, 6.0)]),
    10.0,
    9.0,
    bore=false,
  )
  assert_true(end.open && end.out && end.step && !end.free)
  assert_true(about(end.neck, 6.0, 1.0e-12) && end.through == 0.0)
  assert_eq(end.run_past(0.1), 0.0)
  // A chamfer: cuts to a radius of 9.5 come out half way along it.
  let end = end_of(shaft_with([taper(1.0, 9.0)]), 10.0, 9.5, bore=false)
  assert_true(end.open && end.out && end.cone && !end.step)
  assert_true(about(end.end, 1.0, 1.0e-12) && about(end.rim, 9.0, 1.0e-9))
  assert_true(about(end.through, 0.5, 1.0e-4))
  assert_true(about(end.run_out(), 1.0, 1.0e-12))
  assert_true(about(end.run_past(0.1), 1.1, 1.0e-12))
  // A long taper has no end of its own.
  let end = end_of(shaft_with([taper(40.0, 2.0)]), 10.0, 9.0, bore=false)
  assert_true(end.open && end.out && !end.cone && !end.step)
  assert_eq((end.end, end.rim), (0.0, 10.0))
  assert_true(about(end.through, 5.0, 1.0e-4))
}

///|
test "a round is told from a chamfer by its slope" {
  let n = 2000
  let r = (z : Double) => 9.0 + larger(1.0 - z * z, 0.0).sqrt()
  let pieces = Array::makei(n, i => {
    let z0 = -1.0 + i.to_double() / n.to_double()
    let z1 = -1.0 + (i + 1).to_double() / n.to_double()
    Turned::{ from: z0, to: z1, inner: (0.0, 0.0), outer: (r(z0), r(z1)), }
  })
  let end = end_of(shaft_with(pieces), 10.0, 9.5, bore=false)
  assert_true(end.open && end.out && !end.cone && !end.step)
  assert_true(about(end.end, 1.0, 1.0e-12))
  assert_true(end.rim > 9.1 && end.rim < 9.2)
  assert_true(about(end.through, 0.75.sqrt(), 1.0e-3))
}

///|
test "what lies past the end of a bore" {
  let end = end_of(hub_with([ring(-4.0, 0.0, 8.0, 20.0)]), 5.0, 5.5, bore=true)
  assert_true(end.open && end.out && end.step && !end.cone)
  let entry : Turned = {
    from: -1.0,
    to: 0.0,
    inner: (6.0, 5.0),
    outer: (20.0, 20.0),
  }
  let end = end_of(hub_with([entry]), 5.0, 5.5, bore=true)
  assert_true(end.open && end.out && end.cone && !end.step)
  assert_true(about(end.end, 1.0, 1.0e-12) && about(end.rim, 6.0, 1.0e-6))
  assert_true(about(end.through, 0.5, 1.0e-4))
  let end = end_of(hub_with([ring(-4.0, 0.0, 3.0, 20.0)]), 5.0, 5.5, bore=true)
  assert_eq(end, End::shut(5.0))
}

///|
test "a chamfer goes with a moved face along its cone" {
  let end = {
    ..End::shut(10.0),
    open: true,
    out: true,
    cone: true,
    end: 1.0,
    rim: 9.0,
  }
  assert_eq([12.0, 10.0, 9.5].map(to => end.carried(10.0, to)), [2.0, 0.0, -0.5])
  assert_eq({ ..end, rim: 12.0, }.carried(10.0, 8.0), 1.0)
  for
    none in [
      { ..end, cone: false, },
      { ..end, end: 0.0, },
      End::shut(10.0),
      { ..end, rim: 10.0, },
    ] {
    assert_eq(none.carried(10.0, 12.0), 0.0)
  }
  for bad in odd_numbers {
    assert_true(is_finite(end.carried(bad, 12.0)))
    assert_true(is_finite(end.carried(10.0, bad)))
    assert_true(is_finite({ ..end, end: bad, }.carried(10.0, 12.0)))
    assert_true(is_finite({ ..end, rim: bad, }.carried(10.0, 12.0)))
  }
}

///|
test "what stands over a stretch and beside a step" {
  let body = shaft_with([ring(-5.0, 0.0, 0.0, 15.0)])
  let all = body_extent(body)
  let over = (above, from, to) => {
    at_zero.stands_over(10.0, all, above, from, to, asks(body))
  }
  assert_eq(over(10.0, -5.0, 0.0), Some(15.0))
  assert_eq(over(10.0, 30.0, 35.0), Some(10.0))
  assert_eq(over(10.0, 0.0, 0.0), Some(10.0))
  assert_eq(over(16.0, -5.0, 0.0), Some(16.0))
  assert_eq(over(@double.not_a_number, -5.0, 0.0), None)
  assert_eq(at_zero.stands_over(10.0, all, 10.0, -5.0, 0.0, _ => Unread), None)
  let stepped = asks(hub_with([ring(-4.0, 0.0, 8.0, 20.0)]))
  assert_true(at_zero.beside_clear(5.0, 6.0, stepped))
  assert_true(!at_zero.beside_clear(5.0, 9.0, stepped))
  assert_true(!at_zero.beside_clear(5.0, 6.0, _ => Unread))
  let far = at_zero.far_end()
  assert_eq(far.plane.origin, vec(0.0, 0.0, 30.0))
  assert_eq((far.inward, far.room), (-1.0, 30.0))
  assert_eq(far.far_end().plane.origin, vec(0.0, 0.0, 0.0))
}

///|
test "odd numbers shut an end" {
  let body = shaft_with([taper(1.0, 9.0)])
  let all = body_extent(body)
  let shut = End::shut(10.0)
  assert_eq(at_zero.past_end(10.0, 9.0, None, _ => Unread, bore=false), shut)
  assert_eq(
    at_zero.past_end(10.0, 9.0, Some(all), _ => Unread, bore=false),
    shut,
  )
  for bad in odd_numbers {
    let mut asked = 0
    let probe = p => {
      asked += 1
      asks(body)(p)
    }
    for bore in [false, true] {
      ignore(at_zero.past_end(bad, 9.0, Some(all), probe, bore~))
      ignore(at_zero.past_end(10.0, bad, Some(all), probe, bore~))
      ignore(
        at_zero.past_end(10.0, 9.0, Some({ ..all, low: bad, }), probe, bore~),
      )
    }
    assert_true(asked <= 6 * MOST_PROBES)
    if !(is_finite(bad) && bad > 0.0) {
      let end = at_zero.past_end(bad, 9.0, Some(all), probe, bore=false)
      assert_true(!end.open && !end.out)
      assert_eq(at_zero.stands_over(bad, all, 10.0, -1.0, 0.0, probe), None)
      assert_true(at_zero.grow_block(bad, all, 1.0, 0.0, 0.0) is None)
    }
    if !is_finite(bad) {
      assert_true(at_zero.grow_block(10.0, all, bad, 0.0, 0.0) is None)
      assert_true(at_zero.grow_block(10.0, all, 1.0, bad, 0.0) is None)
    }
  }
}
