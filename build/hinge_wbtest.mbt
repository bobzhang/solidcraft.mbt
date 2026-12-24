// Tests of where a living hinge's slots go. Ported from
// `crates/feature-cell-grid/src/living_hinge/tests.rs`, and from the tests of `near.rs` and
// `spans.rs` beside it. The numbers are worked out by hand there.

///|
fn hinge_of(
  clip~ : HingeClip = RunOut,
  bridge~ : Double = 3.0,
  slot_length~ : Double = 20.0,
  row_spacing~ : Double = 1.5,
  margin~ : Double = 0.0,
) -> HingeSpec {
  { slot_length, bridge, row_spacing, slot_width: 0.2, margin, clip, }
}

///|
/// A plate's band `x` 0 to 60 along the slots by `y` 30 to 70 across the rows.
let hinge_band : GridBox = { x0: 0.0, x1: 60.0, y0: 30.0, y1: 70.0, }

///|
fn stretch(
  lo : Double,
  hi : Double,
  lo_open~ : Bool = true,
  hi_open~ : Bool = true,
) -> RowSpan {
  { lo, hi, lo_open, hi_open, lo_chain: None, hi_chain: None, }
}

///|
fn plan_band(spec : HingeSpec) -> HingePlan raise Failure {
  HingeLattice::centred(spec, hinge_band).plan_rows(
    spec,
    _ => [stretch(0.0, 60.0)],
    _ => [],
  )
}

///|
fn near9(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-9 * fmax(b.abs(), 1.0)
}

///|
fn HingePlan::cut_length(self : HingePlan) -> Double {
  let mut sum = 0.0
  for s in self.slots {
    sum += match (s.crossing, s.air_end()) {
      (Some(x), Some(true)) => s.a1 - x
      (Some(x), _) => x - s.a0
      _ => s.a1 - s.a0
    }
  }
  sum
}

///|
fn HingePlan::open_area(self : HingePlan) -> Double {
  let caps = (self.count(Whole) + self.count(Shortened)).to_double()
  let half = self.count(RunOut).to_double() / 2.0
  self.cut_length() * 0.2 + half_turn * 0.01 * (caps + half)
}

///|
fn HingePlan::rows(self : HingePlan) -> Int32 {
  let mut rows = 0
  for k, s in self.slots {
    if k == 0 || self.slots[k - 1].row != s.row {
      rows += 1
    }
  }
  rows
}

///|
fn HingePlan::row(
  self : HingePlan,
  row : Int64,
) -> Array[(Double, Double, SlotKind)] {
  self.slots.filter(s => s.row == row).map(s => (s.a0, s.a1, s.kind))
}

///|
fn same_slots(
  got : Array[(Double, Double, SlotKind)],
  want : Array[(Double, Double, SlotKind)],
) -> Bool {
  got.length() == want.length() &&
  got
  .mapi((k, g) => {
    near9(g.0, want[k].0) && near9(g.1, want[k].1) && g.2 == want[k].2
  })
  .all(ok => ok)
}

///|
fn same_reaches(got : Array[Reach], want : Array[Reach]) -> Bool {
  got.length() == want.length() &&
  got
  .mapi((k, g) => near9(g.0, want[k].0) && near9(g.1, want[k].1))
  .all(ok => ok)
}

///|
fn same_plan(a : HingePlan, b : HingePlan) -> Bool {
  a.left_out == b.left_out &&
  same_slots(
    a.slots.map(s => (s.a0, s.a1, s.kind)),
    b.slots.map(s => (s.a0, s.a1, s.kind)),
  ) &&
  a.slots.map(s => s.row) == b.slots.map(s => s.row)
}

///|
test "the lattice of a band is centred on it" {
  let lat = HingeLattice::centred(hinge_of(), hinge_band)
  assert_eq((lat.first, lat.last), (0, 26))
  assert_true(near9(lat.row_v(0), 30.5))
  assert_true(near9(lat.row_v(13), 50.0) && near9(lat.row_v(26), 69.5))
  assert_true(near9(lat.centre(13, 0), 30.0) && near9(lat.centre(13, -1), 7.0))
  assert_true(near9(lat.centre(0, 7), 41.5) && near9(lat.centre(0, 5), -4.5))
  assert_eq(lat.slots_meeting(13, 0.0, 60.0), (-1, 1))
  assert_eq(lat.slots_meeting(0, 0.0, 60.0), (5, 8))
}

///|
test "slots run out on alternate rows" {
  let plan = plan_band(hinge_of())
  assert_eq((plan.rows(), plan.slots.length(), plan.left_out), (27, 95, 0))
  assert_eq(
    (plan.count(Whole), plan.count(Shortened), plan.count(RunOut)),
    (41, 26, 28),
  )
  assert_true(near9(plan.cut_length(), 1366.0))
  assert_true((plan.open_area() - 275.744690).abs() < 1.0e-6)
  let odd = [
    (-1.4, 5.4, SlotKind::RunOut),
    (8.6, 28.4, Whole),
    (31.6, 51.4, Whole),
    (54.6, 61.4, RunOut),
  ]
  assert_true(same_slots(plan.row(0), odd) && same_slots(plan.row(26), odd))
  assert_true(
    same_slots(plan.row(13), [
      (1.4, 16.9, Shortened),
      (20.1, 39.9, Whole),
      (43.1, 58.6, Shortened),
    ]),
  )
}

///|
test "slots are shortened or only whole ones cut as asked" {
  let short = plan_band(hinge_of(clip=Shorten))
  assert_eq((short.slots.length(), short.left_out), (95, 0))
  assert_eq(
    (short.count(Whole), short.count(Shortened), short.count(RunOut)),
    (41, 54, 0),
  )
  assert_true(near9(short.cut_length(), 1326.8))
  assert_true((short.open_area() - 268.344513).abs() < 1.0e-6)
  let whole = plan_band(hinge_of(clip=Whole))
  assert_eq(
    (whole.slots.length(), whole.count(Whole), whole.left_out),
    (41, 41, 54),
  )
  assert_true(near9(whole.cut_length(), 811.8))
  assert_true((whole.open_area() - 163.648053).abs() < 1.0e-6)
}

///|
test "ends shorter than the bridge are left out" {
  let plan = plan_band(hinge_of(bridge=5.0))
  assert_eq((plan.slots.length(), plan.left_out), (67, 28))
  assert_eq(
    (plan.count(Whole), plan.count(Shortened), plan.count(RunOut)),
    (41, 0, 26),
  )
  assert_true(near9(plan.cut_length(), 1199.2))
  assert_true((plan.open_area() - 241.536460).abs() < 1.0e-6)
}

///|
test "closed ends keep the margin alone" {
  let spec = hinge_of()
  let plan = HingeLattice::centred(spec, hinge_band).plan_rows(
    spec,
    _ => [stretch(0.0, 60.0, lo_open=false, hi_open=false)],
    _ => [],
  )
  assert_eq(plan.count(RunOut), 0)
  assert_true(
    same_slots(plan.row(13), [
      (0.1, 16.9, Shortened),
      (20.1, 39.9, Whole),
      (43.1, 59.9, Shortened),
    ]),
  )
}

///|
fn hinge_refusal(spec : HingeSpec, b~ : GridBox = hinge_band) -> String {
  try {
    ignore(HingeLattice::centred(spec, b))
    "planned"
  } catch {
    e => e.message()
  }
}

///|
test "sizes that make no hinge are refused" {
  let refused = (spec : HingeSpec, what : String) => {
    hinge_refusal(spec).contains("living hinge: \{what} ")
  }
  let good = hinge_of()
  assert_true(refused({ ..good, row_spacing: 0.2, }, "row_spacing"))
  assert_true(
    refused({ ..good, slot_length: @double.not_a_number, }, "slot_length"),
  )
  assert_true(refused({ ..good, bridge: 0.0, }, "bridge"))
  assert_true(refused({ ..good, slot_width: 0.0, }, "slot_width"))
  assert_true(refused({ ..good, margin: -1.0, }, "margin"))
  assert_true(refused({ ..good, slot_length: 0.1, }, "slot_length"))
  let huge : GridBox = { x0: -1.0e6, x1: 1.0e6, y0: -1.0e6, y1: 1.0e6, }
  assert_true(
    hinge_refusal(good, b=huge).contains("lattice slots, more than the 100000"),
  )
  assert_true(hinge_refusal(good, b=hinge_box([])).contains("the area: "))
  try good.plan([hinge_rect(0.0, 30.0, 60.0, 70.0)], [], None) catch {
    e => assert_true(e.message().contains("the plate: "))
  } noraise {
    _ => fail("planned")
  }
}

///|
test "pieces a hair apart are pulled to the least material" {
  let spec = hinge_of()
  let plan = HingeLattice::centred(spec, hinge_band).plan_rows(
    spec,
    _ => {
      [stretch(0.0, 30.0, hi_open=false), stretch(30.05, 60.0, lo_open=false)]
    },
    _ => [],
  )
  assert_true(
    same_slots(plan.row(13), [
      (1.4, 16.9, Shortened),
      (20.1, 29.275, Shortened),
      (30.775, 39.9, Shortened),
      (43.1, 58.6, Shortened),
    ]),
  )
  assert_eq(plan.left_out, 0)
}

///|
fn HingePlan::middle(
  self : HingePlan,
  row : Int64,
) -> Array[(Double, Double, SlotKind)] {
  self.row(row).filter(e => e.0 > 8.0 && e.1 < 52.0)
}

///|
test "a keep-out splits and shortens the slots" {
  let spec = hinge_of()
  let plan = HingeLattice::centred(spec, hinge_band).plan_rows(
    spec,
    _ => [stretch(0.0, 60.0)],
    v => if 44.9 < v && v < 55.1 { [(24.9, 35.1)] } else { [] },
  )
  assert_eq(plan.slots.length(), 98)
  for row in [11L, 13, 15] {
    assert_true(
      same_slots(plan.middle(row), [
        (20.1, 24.9, Shortened),
        (35.1, 39.9, Shortened),
      ]),
    )
  }
  for row in [10L, 12, 14, 16] {
    assert_true(
      same_slots(plan.middle(row), [
        (8.6, 24.9, Shortened),
        (35.1, 51.4, Shortened),
      ]),
    )
  }
  for row in [9L, 17] {
    assert_true(plan.middle(row).all(e => e.2 is Whole))
  }
}

///|
/// A hole `x` 20 to 40 by `y` 46.5 to 53.5 in the plate, its spans and zones by hand.
fn holed_by_hand(spec : HingeSpec) -> HingePlan raise Failure {
  let rho = spec.edge_reach()
  let in_hole = (v : Double) => 46.5 < v && v < 53.5
  let side = (v : Double) => fmin((v - 46.5).abs(), (v - 53.5).abs())
  HingeLattice::centred(spec, hinge_band).plan_rows(
    spec,
    v => {
      if in_hole(v) {
        let clean = side(v) >= rho
        [stretch(0.0, 20.0, hi_open=clean), stretch(40.0, 60.0, lo_open=clean)]
      } else {
        [stretch(0.0, 60.0)]
      }
    },
    v => {
      let d = side(v)
      if in_hole(v) && d >= rho {
        [(20.0 - rho, 20.0 + rho), (40.0 - rho, 40.0 + rho)]
      } else if in_hole(v) {
        [(20.0 - rho, 40.0 + rho)]
      } else if d < rho {
        let reach = (rho * rho - d * d).sqrt()
        [(20.0 - reach, 40.0 + reach)]
      } else {
        []
      }
    },
  )
}

///|
fn hinge_rect(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Array[HingeEdge] {
  let p = [at2(x0, y0), at2(x1, y0), at2(x1, y1), at2(x0, y1)]
  Array::makei(4, k => HingeEdge::Line(p[k], p[(k + 1) % 4]))
}

///|
test "slots run out into a hole where it is crossed cleanly" {
  let spec = hinge_of()
  let plan = holed_by_hand(spec)
  assert_eq(plan.slots.length(), 92)
  for row in [12L, 14] {
    assert_true(
      same_slots(plan.middle(row), [(8.6, 21.4, RunOut), (38.6, 51.4, RunOut)]),
    )
  }
  let corner = (1.4 * 1.4 - 1.0).sqrt()
  for row in [10L, 16] {
    assert_true(
      same_slots(plan.middle(row), [
        (8.6, 20.0 - corner, Shortened),
        (40.0 + corner, 51.4, Shortened),
      ]),
    )
  }
  for row in [11L, 13, 15] {
    assert_true(plan.middle(row).is_empty())
  }
  // The same from the edges themselves.
  let got = spec.plan(
    [hinge_rect(0.0, 30.0, 60.0, 70.0)],
    [hinge_rect(0.0, 0.0, 60.0, 100.0), hinge_rect(20.0, 46.5, 40.0, 53.5)],
    None,
  )
  assert_true(same_plan(got, plan))
}

///|
test "a margin leaves the rows near a closed side no clean crossing" {
  let spec = hinge_of(margin=2.0)
  let reach = 2.1
  assert_true(near9(spec.edge_reach(), reach))
  let lat = HingeLattice::centred(spec, hinge_band)
  assert_eq(lat.last - lat.first, 25)
  let side = (v : Double) => fmin(v - 30.0, 70.0 - v)
  let by_hand = lat.plan_rows(
    spec,
    v => {
      let clean = side(v) >= reach
      [stretch(0.0, 60.0, lo_open=clean, hi_open=clean)]
    },
    v => {
      let d = side(v)
      if d < reach {
        let past = (reach * reach - d * d).sqrt()
        [(-past, 60.0 + past)]
      } else {
        []
      }
    },
  )
  assert_eq(
    (by_hand.rows(), by_hand.slots.length(), by_hand.left_out),
    (24, 72, 6),
  )
  assert_eq((by_hand.count(Whole), by_hand.count(RunOut)), (48, 24))
  assert_true(near9(by_hand.cut_length(), 1218.0))
  let got = spec.plan(
    [hinge_rect(0.0, 30.0, 60.0, 70.0)],
    [hinge_rect(0.0, 0.0, 60.0, 100.0)],
    None,
  )
  assert_true(same_plan(got, by_hand))
}

///|
test "a band turned with its plate gets the same slots" {
  let spec = hinge_of()
  let want = plan_band(spec)
  let turned = (x0 : Double, y0 : Double, x1 : Double, y1 : Double, a : Double) => {
    let ring : @values.Loop2 = {
      segs: grid_rect(x0, y0, x1, y1).segs.map(seg => {
        match seg {
          Line(a=p, b=q) =>
            @values.Seg2::Line(a=hinge_point(p, -a), b=hinge_point(q, -a))
          other => other
        }
      }),
    }
    ring
  }
  for degrees in [0.0, 30.0, -30.0, 120.0] {
    let a = degrees * half_turn / 180.0
    let got = spec.plan_loops(
      [turned(0.0, 30.0, 60.0, 70.0, a)],
      [turned(0.0, 0.0, 60.0, 100.0, a)],
      a,
      None,
    )
    assert_true(same_plan(got, want))
  }
  // Across the sketch's own axes.
  let got = spec.plan_loops(
    [grid_rect(30.0, 0.0, 70.0, 60.0)],
    [grid_rect(0.0, 0.0, 100.0, 60.0)],
    half_turn / 2.0,
    None,
  )
  assert_eq((got.rows(), got.slots.length(), got.left_out), (27, 95, 0))
  assert_eq(
    (got.count(Whole), got.count(Shortened), got.count(RunOut)),
    (41, 26, 28),
  )
}

///|
/// One row with a slot centred at `u`, over stretches open at both ends.
fn one_row(
  spec : HingeSpec,
  u : Double,
  spans : Array[(Double, Double)],
) -> HingePlan raise Failure {
  let lat = HingeLattice::anchored(
    spec,
    { x0: -30.0, x1: 90.0, y0: 0.0, y1: 3.0, },
    at2(u, 1.5),
  )
  assert_true(lat.first == 0 && lat.last == 0) catch {
    _ => raise Invalid("more rows than one")
  }
  let rho = spec.edge_reach()
  let zone = []
  for s in spans {
    zone.push((s.0 - rho, s.0 + rho))
    zone.push((s.1 - rho, s.1 + rho))
  }
  lat.plan_rows(spec, _ => spans.map(s => stretch(s.0, s.1)), _ => {
    joined_reaches(zone)
  })
}

///|
test "a slot over a hole is one piece and over a neck or a strip runs out once" {
  let spec = hinge_of()
  let check = (
    plan : HingePlan,
    want : Array[(Double, Double, SlotKind)],
    left_out : Int32,
  ) => {
    assert_true(same_slots(plan.row(0), want))
    assert_eq(plan.left_out, left_out)
  }
  check(
    one_row(spec, 31.45, [(0.0, 30.0), (32.9, 60.0)]),
    [(-1.4, 18.35, RunOut), (21.55, 41.35, Whole), (44.55, 61.4, RunOut)],
    0,
  )
  check(
    one_row(spec, 33.0, [(0.0, 30.0), (36.0, 60.0)]),
    [(1.4, 19.9, Shortened), (23.1, 42.9, Whole), (46.1, 61.4, RunOut)],
    0,
  )
  check(
    one_row(hinge_of(bridge=2.5), 2.0, [(0.0, 4.0), (20.0, 60.0)]),
    [(-1.35, 2.65, RunOut), (18.65, 34.4, RunOut), (37.1, 56.9, Whole)],
    1,
  )
  for case in [(4.0, -1.4, 8.6), (6.0, 1.4, 11.4), (5.0, -1.4, 8.6)] {
    let plan = one_row(spec, case.0, [(0.0, 10.0)])
    assert_true(same_slots(plan.row(0), [(case.1, case.2, RunOut)]))
  }
}

///|
test "slots shorter than the bridges are still cut" {
  let plan = plan_band(hinge_of(slot_length=10.0, bridge=12.0, row_spacing=3.0))
  assert_true(plan.count(Whole) > 0)
  for s in plan.slots {
    let long = s.a1 - s.a0 + 0.2
    match s.kind {
      Whole => assert_true(near9(long, 10.0))
      Shortened => assert_true(long >= 10.0 - 1.0e-9)
      RunOut => ()
    }
  }
}

///|
test "an edge reaches a row as far as its distance says" {
  let turn = half_turn / 180.0
  let edge = HingeEdge::Line(at2(0.0, -10.0), at2(0.0, 80.0))
  assert_true(same_reaches(edge.reach(50.0, 1.4), [(-1.4, 1.4)]))
  let (s, c) = @det.sin_cos(60.0 * turn)
  let slanted = HingeEdge::Line(
    at2(-10.0 * c, -10.0 * s),
    at2(10.0 * c, 10.0 * s),
  )
  assert_true(same_reaches(slanted.reach(0.0, 1.4), [(-1.4 / s, 1.4 / s)]))
  let side = HingeEdge::Line(at2(0.0, 30.0), at2(60.0, 30.0))
  let h = (0.9 * 1.9).sqrt()
  assert_true(same_reaches(side.reach(30.5, 1.4), [(-h, 60.0 + h)]))
  assert_true(side.reach(31.5, 1.4).is_empty())
  let arc = (x : Double, sweep : Double) => {
    HingeEdge::Arc(center=at2(x, 0.0), radius=5.0, start=0.0, sweep~)
  }
  assert_true(
    same_reaches(arc(10.0, @values.TAU).reach(0.0, 1.0), [
      (4.0, 6.0),
      (14.0, 16.0),
    ]),
  )
  let (far, near) = (27.0.sqrt(), 7.0.sqrt())
  assert_true(
    same_reaches(arc(0.0, half_turn).reach(3.0, 1.0), [
      (-far, -near),
      (near, far),
    ]),
  )
  let h = (0.5 * 1.5).sqrt()
  assert_true(
    same_reaches(arc(0.0, half_turn).reach(-0.5, 1.0), [
      (-5.0 - h, -5.0 + h),
      (5.0 - h, 5.0 + h),
    ]),
  )
  // A chord reaches further by how far its curve may be from it.
  let chord = HingeEdge::Chord(at2(0.0, 0.0), at2(10.0, 0.0))
  let q = 2.0 + GRID_CHORD
  let h = (q * q - 1.0).sqrt()
  assert_true(same_reaches(chord.reach(1.0, 2.0), [(-h, 10.0 + h)]))
}

///|
test "a zone shortens, splits and drops a centre line" {
  let left = (zone : Array[Reach]) => outside_zone(20.1, 39.9, zone)
  assert_true(same_reaches(left([(24.9, 35.1)]), [(20.1, 24.9), (35.1, 39.9)]))
  assert_true(same_reaches(left([(-1.0, 25.0)]), [(25.0, 39.9)]))
  assert_true(left([(10.0, 50.0)]).is_empty())
  assert_true(same_reaches(left([(40.0, 50.0)]), [(20.1, 39.9)]))
}

///|
test "a square crossing is clean and one at a corner or a slant is not" {
  let edge = HingeEdge::Line(at2(0.0, -10.0), at2(0.0, 80.0))
  let chain = edge.reach(50.0, 1.4)
  assert_true(clean_crossing(0.0, true, 1.4, chain, [0.0, 60.0], []))
  let side = HingeEdge::Line(at2(0.0, 50.5), at2(60.0, 50.5)).reach(50.0, 1.4)
  assert_false(clean_crossing(0.0, true, 1.4, chain, [0.0, 60.0], side))
  let (s, c) = @det.sin_cos(half_turn / 6.0)
  let slant = HingeEdge::Line(
    at2(-10.0 * c, 50.0 - 10.0 * s),
    at2(10.0 * c, 50.0 + 10.0 * s),
  ).reach(50.0, 1.4)
  assert_false(clean_crossing(0.0, true, 1.4, slant, [0.0], []))
}

///|
test "the zone joins closed sides and every edge of the plate" {
  let plate = [
    hinge_rect(0.0, 0.0, 60.0, 100.0),
    hinge_rect(20.0, 40.0, 23.0, 60.0),
  ]
  let closed = [HingeEdge::Line(at2(40.0, 30.0), at2(40.0, 70.0))]
  assert_true(
    same_reaches(row_zone(plate, closed, 50.0, 1.4, 2.1), [
      (-1.4, 1.4),
      (18.6, 21.4),
      (21.6, 24.4),
      (37.9, 42.1),
      (58.6, 61.4),
    ]),
  )
  assert_eq(row_zone(plate, [], 20.0, 1.4, 2.1).length(), 2)
}

///|
fn RowSpan::told(self : RowSpan) -> (Double, Double, Int32?, Int32?) {
  // An end is open just where its chain is known.
  let known = (open : Bool, chain : Int32?) => {
    if open == (chain is Some(_)) {
      chain
    } else {
      Some(-1)
    }
  }
  (
    self.lo,
    self.hi,
    known(self.lo_open, self.lo_chain),
    known(self.hi_open, self.hi_chain),
  )
}

///|
test "a row's spans are open at the plate's edge and closed inside it" {
  let plate = hinge_rect(0.0, 0.0, 60.0, 100.0)
  let band = [hinge_rect(0.0, 30.0, 60.0, 70.0)]
  assert_eq(row_spans(band, [plate], 50.0).map(s => s.told()), [
    (0.0, 60.0, Some(3), Some(1)),
  ])
  let holed = [plate, hinge_rect(25.0, 40.0, 35.0, 60.0)]
  let inner = [hinge_rect(10.0, 30.0, 50.0, 70.0)]
  assert_eq(row_spans(inner, holed, 50.0).map(s => s.told()), [
    (10.0, 25.0, None, Some(7)),
    (35.0, 50.0, Some(5), None),
  ])
  assert_eq(row_spans(inner, holed, 65.0).map(s => s.told()), [
    (10.0, 50.0, None, None),
  ])
  // Near a closed side the crossings are not clean.
  let sides = closed_edges(band, [plate])
  assert_eq(sides.length(), 2)
  for
    case in [
      (30.5, 1.4, 0.1, true),
      (50.0, 1.4, 0.1, true),
      (31.25, 2.1, 2.1, false),
      (32.75, 2.1, 2.1, true),
    ] {
    let (v, rho, reach, open) = case
    let spans = clean_ends(
      row_spans(band, [plate], v),
      [plate],
      sides,
      v,
      rho,
      reach,
    )
    guard! spans is [only]
    assert_eq((only.lo_open, only.hi_open), (open, open))
    assert_eq(only.lo_chain is Some(_), open)
  }
}

///|
test "chains end at corners and run through smooth joins" {
  assert_eq(
    edge_chains([hinge_rect(0.0, 0.0, 2.0, 1.0), hinge_rect(5.0, 5.0, 6.0, 6.0)]),
    [[0, 1, 2, 3], [4, 5, 6, 7]],
  )
  let cap = (x : Double, start : Double) => {
    HingeEdge::Arc(center=at2(x, 1.0), radius=1.0, start~, sweep=half_turn)
  }
  let stadium = [
    HingeEdge::Line(at2(0.0, 0.0), at2(4.0, 0.0)),
    cap(4.0, -half_turn / 2.0),
    Line(at2(4.0, 2.0), at2(0.0, 2.0)),
    cap(0.0, half_turn / 2.0),
  ]
  assert_eq(edge_chains([stadium, hinge_rect(9.0, 0.0, 10.0, 1.0)]), [
    [0, 0, 0, 0],
    [1, 2, 3, 4],
  ])
}

///|
test "a corner or an arc's end on the row keeps the inside right" {
  let corner = [(-1.0, 0.0), (0.0, -1.0), (1.0, 0.0), (0.0, 1.0)]
  let diamond = Array::makei(4, k => {
    let (a, b) = (corner[k], corner[(k + 1) % 4])
    HingeEdge::Line(at2(a.0, a.1), at2(b.0, b.1))
  })
  let plate = [hinge_rect(-10.0, -10.0, 10.0, 10.0)]
  let ends = (ring : Array[HingeEdge], v : Double) => {
    row_spans([ring], plate, v).map(s => (s.lo, s.hi))
  }
  assert_eq(ends(diamond, 0.0), [(-1.0, 1.0)])
  assert_eq(ends(diamond, 1.0), [])
  let arc = (start : Double, sweep : Double) => {
    HingeEdge::Arc(center=at2(0.0, 0.0), radius=5.0, start~, sweep~)
  }
  let disc = [arc(0.0, half_turn), arc(half_turn, half_turn)]
  assert_true(same_reaches(ends(disc, 3.0), [(-4.0, 4.0)]))
  assert_true(same_reaches(ends(disc, 0.0), [(-5.0, 5.0)]))
  assert_eq(ends(disc, 5.0), [])
  assert_true(same_reaches(ends([arc(0.0, -@values.TAU)], 3.0), [(-4.0, 4.0)]))
  let half = hinge_box([
    [
      Arc(center=at2(0.0, 0.0), radius=2.0, start=0.0, sweep=half_turn),
      Line(at2(-2.0, 0.0), at2(2.0, 0.0)),
    ],
  ])
  assert_true(near9(half.x0, -2.0) && near9(half.x1, 2.0))
  assert_true(near9(half.y0, 0.0) && near9(half.y1, 2.0))
}

///|
test "a loop becomes lines, arcs and chords that meet exactly" {
  let bent : @values.Loop2 = {
    segs: [
      Cubic(
        p0=at2(0.0, 0.0),
        p1=at2(1.0, 0.0),
        p2=at2(2.0, 0.0),
        p3=at2(3.0, 0.0),
      ),
      Arc(center=at2(1.5, 0.0), radius=1.5, start=0.0, sweep=half_turn),
    ],
  }
  guard! hinge_loop(bent, 0.0)
    is Some([Chord(first, _), .., Chord(_, last), Arc(radius~, ..)])
  assert_true(apart2(first, at2(0.0, 0.0)) < 1.0e-9 && near9(last.x, 3.0))
  assert_true(near9(radius, 1.5))
  // A closing line that misses the arc's ends by a rounding is moved onto them.
  let e = 1.0e-8
  let arc = @values.Seg2::Arc(
    center=at2(0.0, 0.0),
    radius=2.0,
    start=0.0,
    sweep=half_turn,
  )
  let closed = (a : @values.Vec2, b : @values.Vec2) => {
    hinge_loop({ segs: [arc, Line(a~, b~)], }, 0.0)
  }
  guard! closed(at2(-2.0 + e, e), at2(2.0 - e, -e)) is Some([_, Line(a, b)])
  assert_true(a == arc_place(at2(0.0, 0.0), 2.0, half_turn))
  assert_true(b == at2(2.0, 0.0))
  guard! closed(at2(-2.0, 0.5), at2(2.0, 0.0)) is Some([_, Line(a, _)])
  assert_true(a == at2(-2.0, 0.5))
}

///|
test "a slot's outline is a closed stadium" {
  let slot : HingeSlot = {
    row: 0,
    v: 5.0,
    a0: 0.0,
    a1: 10.0,
    kind: Whole,
    crossing: None,
  }
  let outer = slot.region(0.2).outer
  assert_eq(outer.segs.length(), 4)
  assert_true(@profile.Loop2Geom::is_closed(outer, 1.0e-12))
  let area = @profile.Loop2Geom::signed_area(outer)
  assert_true((area - (2.0 + half_turn * 0.01)).abs() < 1.0e-12)
}
