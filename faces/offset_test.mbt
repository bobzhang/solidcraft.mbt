// Offset Face on bodies with closed forms, many of them the original's
// (crates/kernel-solidcore/src/modify_history_tests.rs, delete_face.rs).

///|
fn moved(
  b : @brep.Brep,
  picks : Array[(Double, Double, Double)],
  d : Double,
) -> @faces.Edited raise {
  let list = picks.map(p => pick(b, p.0, p.1, p.2))
  @faces.offset_faces(b, list, d)
}

///|
fn not_moved(
  b : @brep.Brep,
  picks : Array[(Double, Double, Double)],
  d : Double,
) -> String raise {
  let list = picks.map(p => pick(b, p.0, p.1, p.2))
  refusal(() => @faces.offset_faces(b, list, d))
}

///|
/// An L 40 × 30 whose legs are 15 wide, 20 high.
fn ell() -> @brep.Brep raise {
  prism(
    [
      (0.0, 0.0),
      (40.0, 0.0),
      (40.0, 15.0),
      (15.0, 15.0),
      (15.0, 30.0),
      (0.0, 30.0),
    ],
    0.0,
    20.0,
  )
}

///|
test "a flat face moved" {
  let r = moved(ell(), [(5.0, 5.0, 20.0)], 3.0)
  check(r, 825.0 * 23.0, counts=(8, 18, 12))
  // every face is one of the body's
  let seen = r.faces.map(l => {
    assert_eq(l.length(), 1)
    l[0]
  })
  seen.sort()
  assert_eq(seen, [0, 1, 2, 3, 4, 5, 6, 7])
  check(moved(ell(), [(5.0, 5.0, 20.0)], -3.0), 825.0 * 17.0, faces=8)
  // the wall at the inner corner
  check(
    moved(ell(), [(30.0, 15.0, 10.0)], 2.0),
    (825.0 + 50.0) * 20.0,
    counts=(8, 18, 12),
  )
  ignore(not_moved(ell(), [(5.0, 5.0, 20.0)], -20.0))
  ignore(not_moved(ell(), [(5.0, 5.0, 20.0)], -25.0))
}

///|
test "a slanted wall moved runs along its neighbours" {
  // a wedge 20 wide: x from 0 to 30 at the bottom and 20 at z 10
  let b = slab([(0.0, 0.0), (30.0, 0.0), (20.0, 10.0), (0.0, 10.0)], 0.0, 20.0)
  let d = 2.0.sqrt()
  check(moved(b, [(25.0, 10.0, 5.0)], d), 20.0 * 270.0, counts=(6, 12, 8))
  check(moved(b, [(25.0, 10.0, 5.0)], -d), 20.0 * 230.0, counts=(6, 12, 8))
}

///|
test "a hole's diameter and a boss's changed" {
  let p = block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
  let hole = cut(p, rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 4.0, 12.0))
  let area = (r : Double) => 3800.0 - 2.0 * PI * r * r + 20.0 * PI * r
  for d in [1.0, -1.0, -3.0, 2.5] {
    // out of the material is into the hole
    let r = 4.0 - d
    check(
      moved(hole, [(24.0, 15.0, 5.0)], d),
      12000.0 - 10.0 * PI * r * r,
      area=area(r),
      faces=7,
    )
  }
  let boss = join(p, rod((20.0, 15.0, 5.0), (0.0, 0.0, 1.0), 4.0, 15.0))
  for d in [1.0, -1.0] {
    let r = 4.0 + d
    check(
      moved(boss, [(24.0, 15.0, 15.0)], d),
      12000.0 + 10.0 * PI * r * r,
      area=3800.0 + 20.0 * PI * r,
      faces=8,
    )
  }
  // a hole closed or a boss pared to nothing
  ignore(not_moved(hole, [(24.0, 15.0, 5.0)], 4.0))
  ignore(not_moved(boss, [(24.0, 15.0, 15.0)], -4.0))
}

///|
test "a blind hole's floor and a countersink's faces moved" {
  let p = block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
  let blind = cut(p, rod((20.0, 15.0, 4.0), (0.0, 0.0, 1.0), 5.0, 8.0))
  check(
    moved(blind, [(20.0, 15.0, 4.0)], -2.0),
    12000.0 - 25.0 * PI * 8.0,
    faces=8,
  )
  // onto the underside, or out through it, SolidCraft's app refuses
  check(
    moved(blind, [(20.0, 15.0, 4.0)], -3.999),
    12000.0 - 25.0 * PI * 9.999,
    faces=8,
  )
  for d in [-4.0, -6.0] {
    ignore(not_moved(blind, [(20.0, 15.0, 4.0)], d))
  }
  // the wall under a chamfer: the cone meets it lower
  let cone = chamfered_hole(5.0, 10.0, 1.0)
  let ring = (r : Double) => {
    PI * (r * r * (10.0 - (6.0 - r))) +
    PI * (6.0 - r) / 3.0 * (36.0 + 6.0 * r + r * r)
  }
  for d in [0.5, -0.5, 2.0] {
    let r = 5.0 - d
    check(moved(cone, [(25.0, 15.0, 4.0)], d), 12000.0 - ring(r), faces=8)
  }
}

///|
test "a countersink's seat moves past its tip" {
  // the block 40 × 30 × 16, a hole of 2, a well of 4 up to z 1.5, a 45° seat between
  let root = 2.0.sqrt()
  let whole = 19200.0 - 64.0 * PI
  let seat = (r : Double) => {
    PI * (r - 2.0) / 3.0 * (r * r + 2.0 * r + 4.0) - 4.0 * PI * (r - 2.0)
  }
  let before = whole - 54.0 * PI - seat(4.0)
  for o in [(0.0, 0.0), (123.4, -57.3)] {
    let (x, y) = o
    let b = block((x - 20.0, y - 15.0, -3.0), (x + 20.0, y + 15.0, 13.0))
    let b = cut(b, rod((x, y, -5.0), (0.0, 0.0, 1.0), 2.0, 20.0))
    let b = cut(b, rod((x, y, -3.0), (0.0, 0.0, 1.0), 4.0, 4.5))
    let tool = @primitives.revolve_region(
        { origin: at3(x, y, 0.0), x: ground.x, y: up, },
        {
          outer: @values.Loop2::polygon([
            @values.vec2(0.0, 1.5),
            @values.vec2(4.0, 1.5),
            @values.vec2(2.0, 3.5),
            @values.vec2(0.0, 3.5),
          ]),
          holes: [],
        },
        @values.vec2(0.0, 0.0),
        @values.vec2(0.0, 1.0),
        2.0 * PI,
      ).brep
    let b = cut(b, tool)
    close_to(@tess.measure(b).volume, before, "before")
    for d in [1.0, 1.4, 1.5, 2.0, 3.0] {
      check(moved(b, [(x, y + 3.0, 2.5)], d), before + 12.0 * PI * d * root)
    }
    // the original goes on past where the well's wall is used up; here that is refused
    ignore(not_moved(b, [(x, y + 3.0, 2.5)], 3.5))
  }
}

///|
test "a ring's walls and end moved" {
  let ring = (h : Double) => {
    cut(
      rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 50.0, h),
      rod((0.0, 0.0, -1.0), (0.0, 0.0, 1.0), 25.0, h + 2.0),
    )
  }
  for h in [0.1, 0.2, 1.0] {
    let b = ring(h)
    let outer = (50.0, 0.0, 0.5 * h)
    let bore = (-25.0, 0.0, 0.5 * h)
    check(moved(b, [outer], 0.45), PI * (50.45 * 50.45 - 625.0) * h, faces=4)
    check(
      moved(b, [outer, bore], 0.45),
      PI * (50.45 * 50.45 - 24.55 * 24.55) * h,
      faces=4,
    )
  }
  let tube = cut(
    rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 3.5, 200.0),
    rod((0.0, 0.0, -1.0), (0.0, 0.0, 1.0), 1.75, 202.0),
  )
  check(
    moved(tube, [(2.625, 0.0, 200.0)], 4.0),
    PI * (3.5 * 3.5 - 1.75 * 1.75) * 204.0,
    faces=4,
  )
}

///|
test "faces with rounds beside them" {
  let b = rounded(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0)),
    [at3(20.0, 30.0, 20.0)],
    5.0,
  )
  let lost = 25.0 * (1.0 - PI / 4.0)
  // the round follows the face, its radius kept
  for d in [2.0, -2.0] {
    check(
      moved(b, [(20.0, 10.0, 20.0)], d),
      40.0 * (30.0 * (20.0 + d) - lost),
      faces=7,
    )
    check(
      moved(b, [(20.0, 30.0, 8.0)], d),
      40.0 * ((30.0 + d) * 20.0 - lost),
      faces=7,
    )
    // the round's own end
    check(
      moved(b, [(40.0, 10.0, 8.0)], d),
      (40.0 + d) * (600.0 - lost),
      faces=7,
    )
  }
  // a boss on a plate with a round at its foot
  let boss = join(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 5.0)),
    rod((20.0, 15.0, 0.0), (0.0, 0.0, 1.0), 5.0, 13.0),
  )
  let foot = rounded(boss, [at3(25.0, 15.0, 5.0)], 1.0)
  let was = @tess.measure(foot).volume
  check(moved(foot, [(20.0, 15.0, 13.0)], 2.0), was + 50.0 * PI, faces=9)
}

///|
test "a floor moved past a bore counts the bore once" {
  // a pocket 14 × 10, its floor at z 5, over a bore of 1 at z 2.5 along the block
  let bore = rod((-1.0, 25.0, 2.5), (1.0, 0.0, 0.0), 1.0, 62.0)
  let b = cut(pocketed(), bore)
  check(moved(b, [(24.0, 25.0, 5.0)], -4.5), 60000.0 - 140.0 * 19.5 - PI * 46.0)
  // two pockets at once
  let two = cut(
    cut(
      cut(
        block((0.0, 0.0, 0.0), (60.0, 50.0, 20.0)),
        block((10.0, 20.0, 5.0), (20.0, 30.0, 35.0)),
      ),
      block((40.0, 20.0, 5.0), (50.0, 30.0, 35.0)),
    ),
    bore,
  )
  check(
    moved(two, [(15.0, 25.0, 5.0), (45.0, 25.0, 5.0)], -4.5),
    60000.0 - 3000.0 - 900.0 - 40.0 * PI,
  )
}

///|
test "distances and faces that make no sense are refused" {
  let b = ell()
  for d in [@double.not_a_number, @double.infinity, 1.0e30] {
    ignore(refusal(() => @faces.offset_faces(b, [0], d)))
  }
  for list in [[], [8], [-1]] {
    ignore(refusal(() => @faces.offset_faces(b, list, 1.0)))
  }
}

///|
test "faces of one surface go together, pieces split on purpose don't" {
  let b = block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
  let s = @faces.split_faces(
      b,
      [pick(b, 20.0, 15.0, 10.0)],
      Plane({ origin: at3(10.0, 0.0, 0.0), x: ground.y, y: up, }),
    ).body
  let half = pick(s, 5.0, 15.0, 10.0)
  let r = @faces.offset_faces(s, [half], 2.0)
  check(r, 14400.0, faces=6)
  assert_eq(r.added.length(), 1)
  let r = @faces.offset_faces(
    s,
    [half],
    2.0,
    apart=Array::makei(s.faces.length(), i => i),
  )
  check(r, 12600.0, counts=(8, 18, 12))
}

///|
/// The part of a round of 2 over a circle of 0.4 whose middle is `off` from the wall, up to
/// `cap` (`under_round` of offset_over_features.rs).
fn under_round(off : Double, cap : Double) -> Double {
  let n = 20000
  let step = PI / n.to_double()
  let mut sum = 0.0
  for i in 0..<n {
    let a = (i.to_double() + 0.5) * step
    let t = off - 0.4 * @det.cos(a)
    let height = if t < 2.0 {
      2.0 - (4.0 - (2.0 - t) * (2.0 - t)).sqrt()
    } else {
      0.0
    }
    let height = if height < cap { height } else { cap }
    sum += 2.0 * 0.4 * 0.4 * @det.sin(a) * @det.sin(a) * height * step
  }
  sum
}

///|
test "a round that follows a wall over a pin or a hole keeps it" {
  // a_round_that_follows_a_wall_over_a_pin_or_a_hole_keeps_it: a block 20 × 30 × 12 with a wall
  // 9 tall along its back, a pin or a hole of 0.4 in front of it, the wall's foot rounded by 2
  let circle = PI * 0.16
  for kind in ["pin 6", "pin 0.3", "hole 4", "through"] {
    let walled = join(
      block((0.0, -30.0, 0.0), (20.0, 0.0, 12.0)),
      block((0.0, -10.0, 12.0), (20.0, 0.0, 21.0)),
    )
    let made = match kind {
      "pin 6" =>
        join(walled, rod((10.0, -12.45, 10.0), (0.0, 0.0, 1.0), 0.4, 8.0))
      "pin 0.3" =>
        join(walled, rod((10.0, -12.45, 10.0), (0.0, 0.0, 1.0), 0.4, 2.3))
      "hole 4" =>
        cut(walled, rod((10.0, -12.45, 8.0), (0.0, 0.0, 1.0), 0.4, 5.0))
      _ => cut(walled, rod((10.0, -12.45, -1.0), (0.0, 0.0, 1.0), 0.4, 14.0))
    }
    let b = rounded(made, [at3(1.0, -10.0, 12.0)], 2.0)
    for d in [0.6, 1.0, 1.4, 1.8] {
      let off = 2.45 - d
      let bare = 7200.0 + 180.0 * (10.0 + d) + (1.0 - PI / 4.0) * 80.0
      let want = bare +
        (match kind {
          "pin 6" => circle * 6.0 - under_round(off, 6.0)
          "pin 0.3" => circle * 0.3 - under_round(off, 0.3)
          "hole 4" => -circle * 4.0 - under_round(off, 1.0e9)
          _ => -circle * 12.0 - under_round(off, 1.0e9)
        })
      let r = moved(b, [(1.0, -10.0, 18.0)], d)
      check(r, want)
    }
    // a_move_that_would_lose_a_pin_is_refused_and_names_it: its far side just at the round's edge
    if kind == "pin 6" {
      assert_eq(
        not_moved(b, [(1.0, -10.0, 18.0)], 2.45 + 0.4 - 2.0),
        "a fillet that follows the moved face would remove the boss at (10.000, -12.450, 12.000) and cannot be built round it yet: move the face less, or make the boss after moving it",
      )
    }
    // a_low_pin_the_round_covers_whole_is_inside_it
    if kind == "pin 0.3" {
      check(
        moved(b, [(1.0, -10.0, 18.0)], 2.0),
        7200.0 + 180.0 * 12.0 + (1.0 - PI / 4.0) * 80.0,
      )
    }
  }
}

///|
/// A bore under a counterbore narrowed by its whole length, not only near its mouth.
test "a counterbored hole's bore narrowed" {
  let b = block((0.0, 0.0, 0.0), (30.0, 20.0, 29.0))
  let b = cut(b, rod((14.0, 9.0, -1.0), (0.0, 0.0, 1.0), 2.5, 40.0))
  let b = cut(b, rod((14.0, 9.0, -1.0), (0.0, 0.0, 1.0), 5.0, 3.0))
  let pi = PI
  for by in [1.5, -1.0] {
    let r = 2.5 - by
    check(
      moved(b, [(16.5, 9.0, 12.0)], by),
      30.0 * 20.0 * 29.0 - pi * (25.0 * 2.0 + r * r * 27.0),
      area=2.0 * (600.0 + 870.0 + 580.0) -
        pi * (25.0 + r * r) +
        2.0 * pi * (5.0 * 2.0 + r * 27.0) +
        pi * (25.0 - r * r),
      counts=(9, 18, 12),
    )
  }
}

///|
/// A ball about a box's corner: its poles lie on the box's edge and outside it, where the
/// loop of the ball's face runs through one.
test "a ball about a corner grown and shrunk" {
  let b = join(
    block((0.0, 0.0, 0.0), (23.0, 42.0, 25.0)),
    ball((0.0, 42.0, 0.0), 8.0),
  )
  let pi = PI
  let s = -8.0 / 3.0.sqrt()
  for by in [1.0, 3.0, -2.0] {
    let r = 8.0 + by
    check(
      moved(b, [(s, 42.0 - s, s)], by),
      23.0 * 42.0 * 25.0 + 7.0 / 6.0 * pi * r * r * r,
      area=2.0 * (23.0 * 42.0 + 42.0 * 25.0 + 23.0 * 25.0) -
        0.75 * pi * r * r +
        3.5 * pi * r * r,
      counts=(7, 16, 11),
    )
  }
}

///|
/// A wall or a gap moved to no thickness at all is gone, by the count: the wall over a pocket, and
/// a slot. (SolidCraft's app refuses both, the first for want of room it can show, the second as its
/// kernel fails its own check.) The wall beside the slot, which ends at the same faces as the slot
/// does, is refused as it is there; all three are built 1 mm before.
test "a face moved right onto the back of another" {
  let b = block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0))
  let pocket = cut(b, block((10.0, 7.0, 0.0), (30.0, 23.0, 12.0)))
  let slot = cut(b, block((10.0, -5.0, 8.0), (16.0, 35.0, 20.0)))
  ignore(not_moved(slot, [(0.0, 15.0, 15.0)], -10.0))
  for
    case in [
      (pocket, (5.0, 5.0, 20.0), -7.0, 11760.0, 5084.0, (11, 24, 16)),
      (slot, (10.0, 15.0, 15.0), 5.0, 23640.0, 5896.0, (10, 24, 16)),
      (slot, (0.0, 15.0, 15.0), -9.0, 16440.0, 4876.0, (10, 24, 16)),
    ] {
    let (body, at, d, volume, area, counts) = case
    check(moved(body, [at], d), volume, area~, counts~)
  }
  check(
    moved(slot, [(10.0, 15.0, 15.0)], 6.0),
    24000.0,
    area=5200.0,
    counts=(6, 12, 8),
  )
  check(
    moved(pocket, [(5.0, 5.0, 20.0)], -8.0),
    (1200.0 - 320.0) * 12.0,
    area=2.0 * 880.0 + (140.0 + 72.0) * 12.0,
    counts=(10, 24, 16),
  )
}

///|
/// `a_pocket_floor_that_breaks_through_keeps_a_separate_piece` of the original's
/// transform_face_through_saved.rs without its cube: a pocket's floor moved past the ceiling of one
/// from below that lies behind its corner, 6 down (58068). Where that lies behind the whole
/// floor, SolidCraft's app refuses it.
test "a pocket's floor breaks through into one below" {
  let b = cut(
    block((0.0, 0.0, 0.0), (60.0, 50.0, 20.0)),
    block((16.0, 15.0, 8.0), (26.0, 25.0, 38.0)),
  )
  let corner = cut(b, block((22.0, 12.0, -1.0), (30.0, 18.0, 3.0)))
  check(
    moved(corner, [(25.0, 24.0, 8.0)], -6.0),
    58068.0,
    area=11166.0,
    counts=(16, 42, 28),
  )
  check(
    moved(corner, [(25.0, 24.0, 8.0)], -7.9),
    57900.8,
    area=11215.4,
    counts=(16, 42, 28),
  )
  // one behind all of it
  inspect(
    not_moved(
      cut(b, block((10.0, 10.0, -1.0), (40.0, 40.0, 3.0))),
      [(25.0, 24.0, 8.0)],
      -6.0,
    ),
    content="offset faces: the face may move in too far: no room could be shown inside the body behind it; try a smaller distance",
  )
}

///|
/// A top lowered onto a slot's ceiling, or past it. SolidCraft's app refuses both.
test "a top lowered to a slot's ceiling and past it is refused" {
  let b = block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0))
  let slot = cut(b, block((12.0, -5.0, 8.0), (20.0, 35.0, 14.0)))
  check(
    moved(slot, [(5.0, 5.0, 20.0)], -5.0),
    16560.0,
    area=5244.0,
    counts=(10, 24, 16),
  )
  inspect(
    not_moved(slot, [(5.0, 5.0, 20.0)], -6.0),
    content="offset faces: the walls would meet along a line (between a hole and the side, for example), which leaves no solid there; use a thinner or thicker wall, or move the feature",
  )
  ignore(not_moved(slot, [(5.0, 5.0, 20.0)], -7.0))
}

///|
/// A hollow widened until its rim just touches the box's lower edge: the front face would hang
/// together in one point.
test "a hollow's rim moved onto an edge is refused" {
  let b = cut(
    block((0.0, 0.0, 0.0), (60.0, 44.0, 27.0)),
    ball((38.5, 0.0, 15.0), 13.0),
  )
  let s = 13.0 / 3.0.sqrt()
  let at = [(38.5 - s, s, 15.0 + s)]
  inspect(
    not_moved(b, at, -2.0),
    content="not supported yet: a move that ends just touching another edge",
  )
  ignore(moved(b, at, -1.5))
  ignore(moved(b, at, -2.5))
}

///|
/// The area two circles of radius `a` and `b` cover, `d` apart and crossing: both discs less
/// their lens.
fn two_discs(a : Double, b : Double, d : Double) -> Double {
  let half = (r : Double, q : Double) => {
    @det.acos((d * d + r * r - q * q) / (2.0 * d * r))
  }
  let u = half(a, b)
  let v = half(b, a)
  PI * (a * a + b * b) -
  a * a * (u - @det.sin(u) * @det.cos(u)) -
  b * b * (v - @det.sin(v) * @det.cos(v))
}

///|
/// Ported from crates/engine/src/tests/offset_two_bosses_saved.rs.
test "a_plates_top_beside_two_close_bosses_moves_with_both_rounds" {
  for at in [(0.0, 6.0), (6.0, 0.0)] {
    let base = block((-40.0, -40.0, 0.0), (40.0, 40.0, 20.0))
    let up = (0.0, 0.0, 1.0)
    let one = join(base, rod((0.0, 0.0, 20.0), up, 8.0, 10.0))
    let both = join(one, rod((at.0, at.1, 20.0), up, 3.0, 10.0))
    let plate = rounded(
      both,
      [at3(-8.0 * at.0 / 6.0, -8.0 * at.1 / 6.0, 20.0)],
      0.9,
    )
    let before = @counts.merged(plate)
    let volume = @tess.measure(plate).volume
    for d in [0.5, -0.5, 2.0] {
      let r = @faces.offset_faces(plate, [pick(plate, -39.0, -39.0, 20.0)], d)
      r.body.validate()
      let want = volume + d * (6400.0 - two_discs(8.0, 3.0, 6.0))
      let made = @tess.measure(r.body).volume
      assert_true((made - want).abs() < 1.0e-7 * want)
      let after = @counts.merged(r.body)
      assert_eq(
        (after.faces, after.edges, after.vertices),
        (before.faces, before.edges, before.vertices),
      )
      // no face comes or goes
      let from = r.faces.map(l => {
        assert_eq(l.length(), 1)
        l[0]
      })
      from.sort()
      assert_eq(from, Array::makei(plate.faces.length(), i => i))
    }
  }
}

///|
test "a face whose foot's round runs past its edge doesn't move" {
  // a boss beside the plate's edge, its foot's round cut off there: what is left of the round
  // touches the plate in two pieces
  let boss = join(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)),
    rod((20.0, 6.5, 10.0), (0.0, 0.0, 1.0), 5.0, 12.0),
  )
  let foot = rounded(boss, [at3(15.0, 6.5, 10.0)], 2.5)
  for d in [1.0, -1.0] {
    assert_eq(
      not_moved(foot, [(37.0, 27.0, 10.0)], d),
      "not supported yet: SMLib offset faces: a blend on a moved face has its contact line in pieces: it cannot be taken off and put back",
    )
  }
  // the boss's top does
  let was = @tess.measure(foot).volume
  check(moved(foot, [(20.0, 6.5, 22.0)], 1.0), was + 25.0 * PI, faces=9)
}

///|
/// A flat face moved in as far as a wall that faces the other way, or past it: SolidCraft refuses
/// both, though the wall between them is all that goes.
test "a face moved onto a wall that faces the other way" {
  let block = block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0))
  let tube = cut(
    block,
    @primitives.make_box(at3(2.0, 2.0, -1.0), at3(36.0, 26.0, 30.0)).brep,
  )
  let cup = cut(
    block,
    @primitives.make_box(at3(2.0, 2.0, 2.0), at3(36.0, 26.0, 30.0)).brep,
  )
  let pocket = cut(
    block,
    @primitives.make_box(at3(10.0, 5.0, 12.0), at3(28.0, 20.0, 30.0)).brep,
  )
  let slot = cut(
    block,
    @primitives.make_box(at3(10.0, -1.0, -1.0), at3(28.0, 20.0, 30.0)).brep,
  )
  let step = cut(
    block,
    @primitives.make_box(at3(38.0, -1.0, 10.0), at3(10.0, 40.0, 30.0)).brep,
  )
  let touch = "the walls would meet along a line"
  for
    case in [
      (tube, (40.0, 15.0, 10.0), 4380.0),
      (cup, (40.0, 15.0, 10.0), 6252.0),
      (pocket, (40.0, 15.0, 6.0), 18620.0),
      (slot, (40.0, 15.0, 10.0), 12460.0),
    ] {
    let (body, at, less) = case
    check(moved(body, [at], -1.5), less)
    assert_true(not_moved(body, [at], -2.0).contains(touch))
    ignore(not_moved(body, [at], -2.5))
  }
  assert_true(not_moved(tube, [(38.0, 15.0, 10.0)], -2.0).contains(touch))
  // one that comes to lie in the plane of a wall that faces the same way is made
  check(moved(step, [(40.0, 15.0, 4.0)], -2.0), 22800.0, counts=(6, 12, 8))
  // the walls beside it aslant: a three-sided tube, 1 thick
  let outer = [(19.0, -10.0), (31.0, -5.0), (25.0, 10.0)]
  let tube = cut(prism(outer, 0.0, 10.0), prism(inset(outer, 1.0), -1.0, 11.0))
  let side = (22.0, 0.0, 5.0)
  ignore(moved(tube, [side], -0.5))
  assert_true(not_moved(tube, [side], -1.0).contains(touch))
}

///|
/// A three-sided outline given counter-clockwise, `d` further in.
fn inset(p : Array[(Double, Double)], d : Double) -> Array[(Double, Double)] {
  let side = i => {
    let (a, b) = (p[i % 3], p[(i + 1) % 3])
    let (x, y) = (b.0 - a.0, b.1 - a.1)
    let l = (x * x + y * y).sqrt()
    (-y / l, x / l, (-y * a.0 + x * a.1) / l + d)
  }
  [0, 1, 2].map(i => {
    let (a, b, c) = side(i + 2)
    let (e, f, g) = side(i)
    let w = a * f - b * e
    ((c * f - b * g) / w, (a * g - c * e) / w)
  })
}

///|
test "a round side moved out until the notch in it opens through the top" {
  // The volume is the cylinder's less an integral of lenses; past 13.6 the notch's edge would
  // run on over the top's own, and the app refuses too.
  let notch = @primitives.make_cone(
      at3(30.0, 0.5, 4.0),
      at3(0.0, 0.0, 1.0),
      8.0,
      2.5,
      8.5,
    ).brep
  let body = cut(rod((15.0, 11.5, 0.0), (0.0, 0.0, 1.0), 11.5, 9.0), notch)
  let side = [(3.5, 11.5, 4.0)]
  check(moved(body, side, 2.0), 5117.7288720067, faces=5)
  for d in [2.5, 3.495] {
    assert_true(
      not_moved(body, side, d).contains(
        "a move by which one edge of a face runs over another",
      ),
    )
  }
}

///|
test "a cone's top moved up until the hole beside its middle is outside it" {
  let cone = @primitives.make_cone(
      at3(0.0, 0.0, 0.0),
      at3(0.0, 0.0, 1.0),
      13.54,
      7.777,
      11.3,
    ).brep
  let body = cut(cone, rod((5.407, 0.0, -1.0), (0.0, 0.0, 1.0), 1.05, 60.0))
  let top = [(-3.8885, 1.0, 11.3)]
  // the hole keeps clear of the rim: the taller cone less the hole
  let r = 7.777 - 5.763 / 11.3
  let whole = PI /
    3.0 *
    12.3 *
    (13.54 * 13.54 + 13.54 * r + r * r - 3.0 * 1.05 * 1.05)
  check(moved(body, top, 1.0), whole)
  // past the rim it opens in the side: the taller cone made at once and drilled
  let taller = d => {
    let r = 7.777 - 5.763 / 11.3 * d
    let cone = @primitives.make_cone(
        at3(0.0, 0.0, 0.0),
        at3(0.0, 0.0, 1.0),
        13.54,
        r,
        11.3 + d,
      ).brep
    cut(cone, rod((5.407, 0.0, -1.0), (0.0, 0.0, 1.0), 1.05, 60.0))
  }
  for d in [5.0, 6.8] {
    let made = moved(body, top, d)
    let direct = @tess.measure(taller(d))
    check(made, direct.volume, area=direct.area, faces=4)
    inspect(made.body.edges.length(), content="9")
  }
  check(moved(body, top, 6.8), 4877.6554909082)
}

///|
test "a top moved up until two countersinks in it run into each other is refused" {
  let plate = block((0.0, 0.0, 0.0), (40.0, 26.0, 12.0))
  let sink = x => {
    @primitives.make_cone(
      at3(x, 13.0, 7.0),
      at3(0.0, 0.0, 1.0),
      2.0,
      22.0,
      40.0,
    ).brep
  }
  // 4.5 round each at the top and 10 apart: they touch once it is 1 higher
  let body = cut(cut(plate, sink(15.0)), sink(25.0))
  let ring = d => {
    PI /
    3.0 *
    (5.0 + d) *
    (4.0 + 2.0 * (4.5 + 0.5 * d) + (4.5 + 0.5 * d) * (4.5 + 0.5 * d))
  }
  let top = [(1.0, 1.0, 12.0)]
  check(moved(body, top, 0.8), 40.0 * 26.0 * 12.8 - 2.0 * ring(0.8), faces=10)
  assert_true(
    not_moved(body, top, 2.0).contains("one edge of a face runs over another"),
  )
}
