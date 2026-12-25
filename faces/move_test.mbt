// Transform Face and Draft on bodies with closed forms. The cases are the original's
// (crates/kernel-solidcore/src/modify_history_tests.rs and tests.rs).

///|
let still : @values.Vec3 = @values.vec3(0.0, 0.0, 0.0)

///|
/// A block 60 × 50 × 20 with a 14 × 10 pocket whose floor is at z 5.
fn pocketed() -> @brep.Brep raise {
  cut(
    block((0.0, 0.0, 0.0), (60.0, 50.0, 20.0)),
    block((17.0, 20.0, 5.0), (31.0, 30.0, 35.0)),
  )
}

///|
/// The pocket's floor shifted by (`side`, 0, `by`), then turned about y at its middle.
fn sunk(
  b : @brep.Brep,
  by : Double,
  side~ : Double = 0.0,
  turn~ : Double = 0.0,
) -> @faces.Edited raise {
  let floor = pick(b, 24.0, 25.0, 5.0)
  @faces.transform_face(
    b,
    floor,
    at3(side, 0.0, by),
    at3(24.0, 25.0, 5.0),
    ground.y,
    turn,
  )
}

///|
test "a face raised, slid and turned" {
  let b = block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0))
  let top = pick(b, 20.0, 15.0, 20.0)
  let o = at3(20.0, 15.0, 20.0)
  check(
    @faces.transform_face(b, top, at3(0.0, 0.0, 2.0), o, up, 0.0),
    1200.0 * 22.0,
    counts=(6, 12, 8),
  )
  // slid along itself nothing changes
  let r = @faces.transform_face(b, top, at3(1.0, 0.0, 0.0), o, up, 0.0)
  assert_true(r.body == b)
  assert_eq(r.faces, [[0], [1], [2], [3], [4], [5]])
  // turned about its middle line the height there stays
  check(
    @faces.transform_face(b, top, still, o, ground.y, 0.2),
    24000.0,
    counts=(6, 12, 8),
  )
  // about an edge, up at x 40
  check(
    @faces.transform_face(b, top, still, at3(0.0, 0.0, 20.0), ground.y, -0.2),
    24000.0 + 30.0 * 800.0 * @det.tan(0.2),
    counts=(6, 12, 8),
  )
  // sideways as well as up is only up, a turned one's own way counts
  check(
    @faces.transform_face(b, top, at3(3.0, 1.0, 2.0), o, up, 0.0),
    1200.0 * 22.0,
    counts=(6, 12, 8),
  )
  for axis in [still, at3(@double.not_a_number, 0.0, 0.0)] {
    ignore(refusal(() => @faces.transform_face(b, top, still, o, axis, 0.2)))
  }
  ignore(
    refusal(() => {
      @faces.transform_face(b, top, at3(@double.infinity, 0.0, 0.0), o, up, 0.0)
    }),
  )
  ignore(refusal(() => @faces.transform_face(b, 6, still, o, up, 1.0)))
}

///|
test "a hole's wall moved sideways and turned" {
  let b = cut(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0)),
    rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 4.0, 12.0),
  )
  let wall = pick(b, 24.0, 15.0, 5.0)
  let o = at3(20.0, 15.0, 5.0)
  let r = @faces.transform_face(b, wall, at3(5.0, 3.0, 0.0), o, up, 0.0)
  check(r, 12000.0 - 160.0 * PI, faces=7)
  let wall = pick(r.body, 29.0, 18.0, 5.0)
  match r.body.faces[wall].surface {
    Cylinder(frame~, ..) => {
      close_to(frame.origin.x, 25.0, "x")
      close_to(frame.origin.y, 18.0, "y")
    }
    _ => fail("not a cylinder")
  }
  // aslant the hole is longer
  let r = @faces.transform_face(
    b,
    pick(b, 24.0, 15.0, 5.0),
    still,
    o,
    ground.y,
    0.3,
  )
  check(r, 12000.0 - 160.0 * PI / @det.cos(0.3), faces=7)
}

///|
test "a pocket's floor moved out through the underside leaves a hole" {
  let b = pocketed()
  for
    c in [
      (-4.5, 57270.0, 11),
      (-5.0, 57200.0, 10),
      (-5.5, 57200.0, 10),
      (-9.0, 57200.0, 10),
    ] {
    for side in [0.0, 3.0] {
      let r = sunk(b, c.0, side~)
      check(r, c.1, faces=c.2)
      assert_true(r.faces.all(l => l.length() == 1))
    }
  }
  // a round one
  let round = cut(
    block((0.0, 0.0, 0.0), (60.0, 50.0, 20.0)),
    rod((24.0, 25.0, 5.0), (0.0, 0.0, 1.0), 5.0, 20.0),
  )
  for by in [-5.0, -5.5] {
    check(sunk(round, by), 60000.0 - 500.0 * PI)
  }
  // its floor's edge rounded: a bead of the round stays in the corner
  let bead = rounded(b, [at3(24.0, 20.0, 5.0)], 1.5)
  let ledge = 14.0 * (7.5 + (1.0 - PI / 4.0) * 2.25)
  for by in [-5.0, -5.5] {
    check(sunk(bead, by), 57200.0 + ledge)
  }
}

///|
test "a floor moved or turned past a bore" {
  let bore = rod((-1.0, 25.0, 2.5), (1.0, 0.0, 0.0), 1.0, 62.0)
  let bored = cut(pocketed(), bore)
  check(sunk(bored, -4.5), 60000.0 - 140.0 * 19.5 - PI * 46.0)
  let two = PI / 90.0
  ignore(refusal(() => sunk(bored, -4.2, turn=two)))
  check(sunk(bored, -0.5, turn=two), 60000.0 - 140.0 * 15.5 - PI * 60.0)
  check(sunk(pocketed(), -4.2, turn=two), 60000.0 - 140.0 * 19.2)
}

///|
test "a turned floor keeps its height at the middle, through the underside it is refused" {
  check(sunk(pocketed(), -1.0, turn=0.2), 60000.0 - 140.0 * 16.0)
  ignore(refusal(() => sunk(pocketed(), -9.0, turn=0.2)))
  // partly through: the original cuts it there; here that is refused or right
  let slope = @det.tan(0.2)
  let low = 7.0 * slope - 0.5
  let want = 60000.0 - 140.0 * 19.5 + 10.0 * low * low / (2.0 * slope)
  check(sunk(pocketed(), -4.5, turn=0.2), want)
}

///|
test "a hollow under a floor is not left as the part" {
  let c = block((0.0, 0.0, 0.0), (60.0, 50.0, 20.0))
  let pocket = cut(c, block((16.44, 10.52, 4.36), (30.3, 21.91, 34.0)))
  let hollow = ball((24.49, 16.685, 2.18), 0.45)
  let bore = rod((29.79, -1.0, 4.03), (0.0, 1.0, 0.0), 0.91, 52.0)
  let middle = at3(23.37, 16.215, 4.36)
  let turn = 8.64 * PI / 180.0
  for b in [cut(pocket, bore), cut(cut(pocket, bore), hollow)] {
    let floor = pick(b, 27.37, 16.215, 4.36)
    ignore(
      refusal(() => {
        @faces.transform_face(
          b,
          floor,
          at3(0.0, 0.0, -5.95),
          middle,
          ground.y,
          turn,
        )
      }),
    )
  }
  let b = cut(pocket, hollow)
  let r = @faces.transform_face(
    b,
    pick(b, 23.37, 16.215, 4.36),
    at3(0.0, 0.0, -1.0),
    middle,
    ground.y,
    0.05,
  )
  check(
    r,
    60000.0 - 13.86 * 11.39 * 16.64 - 4.0 / 3.0 * PI * 0.45 * 0.45 * 0.45,
  )
}

///|
test "a boss's top moved onto the block or into a plate over it" {
  let base = block((0.0, 0.0, 0.0), (60.0, 50.0, 20.0))
  let b = join(base, block((17.0, 20.0, 20.0), (31.0, 30.0, 26.0)))
  let o = at3(24.0, 25.0, 26.0)
  let top = pick(b, 24.0, 25.0, 26.0)
  check(@faces.transform_face(b, top, at3(0.0, 0.0, -6.0), o, up, 0.0), 60000.0)
  let post = block((50.0, 0.0, 20.0), (60.0, 50.0, 30.0))
  let lid = block((0.0, 0.0, 30.0), (60.0, 50.0, 34.0))
  let c = join(join(b, post), lid)
  let was = 77840.0
  let top = pick(c, 24.0, 25.0, 26.0)
  for m in [(3.0, 420.0), (4.0, 560.0), (6.0, 560.0), (10.0, 840.0)] {
    check(
      @faces.transform_face(c, top, at3(0.0, 0.0, m.0), o, up, 0.0),
      was + m.1,
    )
  }
}

///|
let five : Double = PI / 36.0

///|
fn leaned(
  b : @brep.Brep,
  picks : Array[(Double, Double, Double)],
  height : Double,
  angle : Double,
) -> @faces.Edited raise {
  let list = picks.map(p => pick(b, p.0, p.1, p.2))
  @faces.draft_faces(b, list, at3(0.0, 0.0, height), up, up, angle)
}

///|
test "a side drafted leans about its line on the neutral plane" {
  let b = block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0))
  let side = [(40.0, 15.0, 10.0)]
  let wedge = 6000.0 * @det.tan(five)
  check(leaned(b, side, 0.0, five), 24000.0 - wedge, counts=(6, 12, 8))
  check(leaned(b, side, 0.0, -five), 24000.0 + wedge, counts=(6, 12, 8))
  check(leaned(b, side, 20.0, five), 24000.0 + wedge, counts=(6, 12, 8))
  check(leaned(b, side, 10.0, five), 24000.0, counts=(6, 12, 8))
  // all four: a frustum
  let four = [
    (40.0, 15.0, 10.0),
    (0.0, 15.0, 10.0),
    (20.0, 0.0, 10.0),
    (20.0, 30.0, 10.0),
  ]
  let t = @det.tan(five)
  check(
    leaned(b, four, 0.0, five),
    24000.0 - 2.0 * 70.0 * t * 200.0 + 4.0 * t * t * 8000.0 / 3.0,
    counts=(6, 12, 8),
  )
  // the wall of the L at its inner corner
  let r = leaned(ell(), [(40.0, 7.0, 10.0)], 0.0, five)
  check(r, 16500.0 - 200.0 * 15.0 * t, counts=(8, 18, 12))
}

///|
test "a rod and a hole drafted" {
  let t = @det.tan(five)
  let cone = (a : Double, b : Double, h : Double) => {
    PI * h * (a * a + a * b + b * b) / 3.0
  }
  let r = leaned(
    rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 5.0, 10.0),
    [(5.0, 0.0, 5.0)],
    0.0,
    five,
  )
  check(r, cone(5.0, 5.0 - 10.0 * t, 10.0), faces=3)
  // and back
  let r = leaned(r.body, [(4.6, 0.0, 5.0)], 0.0, -five)
  check(r, 250.0 * PI, faces=3)
  let hole = cut(
    block((0.0, 0.0, 0.0), (60.0, 60.0, 25.0)),
    rod((30.0, 30.0, -1.0), (0.0, 0.0, 1.0), 10.0, 27.0),
  )
  check(
    leaned(hole, [(40.0, 30.0, 12.5)], 25.0, five),
    90000.0 - cone(10.0, 10.0 - 25.0 * t, 25.0),
    faces=7,
  )
  // a rod that would close
  let thin = rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 100.0)
  ignore(
    refusal(() => leaned(thin, [(10.0, 0.0, 50.0)], 0.0, 6.0 * PI / 180.0)),
  )
}

///|
test "a pocket with round ends drafted" {
  let slot = @extrude.extrude_region(
      ground,
      {
        outer: {
          segs: [
            line2((25.0, 20.0), (55.0, 20.0)),
            Arc(
              center=@values.vec2(55.0, 30.0),
              radius=10.0,
              start=-PI / 2.0,
              sweep=PI,
            ),
            line2((55.0, 40.0), (25.0, 40.0)),
            Arc(
              center=@values.vec2(25.0, 30.0),
              radius=10.0,
              start=PI / 2.0,
              sweep=PI,
            ),
          ],
        },
        holes: [],
      },
      15.0,
      30.0,
    ).brep
  let b = cut(block((0.0, 0.0, 0.0), (80.0, 60.0, 25.0)), slot)
  let r = leaned(
    b,
    [
      (15.0, 30.0, 20.0),
      (40.0, 20.0, 20.0),
      (65.0, 30.0, 20.0),
      (40.0, 40.0, 20.0),
    ],
    25.0,
    five,
  )
  // at depth z the walls stand z tan 5° farther in
  let t = @det.tan(five)
  let pocket = 6000.0 -
    3000.0 * t +
    PI * (1000.0 - 1000.0 * t + 1000.0 * t * t / 3.0)
  check(r, 120000.0 - pocket, faces=11)
}

///|
test "a pocket drafted on a body with a round far off" {
  let b = rounded(
    cut(
      block((0.0, 0.0, 0.0), (80.0, 60.0, 25.0)),
      block((25.0, 20.0, 15.0), (55.0, 40.0, 30.0)),
    ),
    [at3(40.0, 0.0, 0.0)],
    2.0,
  )
  let r = leaned(
    b,
    [
      (25.0, 30.0, 20.0),
      (40.0, 20.0, 20.0),
      (55.0, 30.0, 20.0),
      (40.0, 40.0, 20.0),
    ],
    25.0,
    five,
  )
  let t = @det.tan(five)
  let pocket = 6000.0 - 100.0 * t * 50.0 + 4.0 * t * t * 1000.0 / 3.0
  check(r, 120000.0 - 80.0 * (4.0 - PI) - pocket, faces=12)
}

///|
test "a floor between drafted walls" {
  let walls = [(17.0, 25.0, 12.0), (31.0, 25.0, 12.0)]
  let drafted = leaned(pocketed(), walls, 20.0, 0.1).body
  ignore(refusal(() => sunk(drafted, -5.5)))
  let r = sunk(drafted, -4.0)
  // the walls stand (20 − z) tan 0.1 in from the pocket's mouth
  let t = @det.tan(0.1)
  let h = 19.0
  check(r, 60000.0 - 10.0 * (14.0 * h - t * h * h), faces=11)
}

///|
let through : String = "the face would pass through another face of the body; try a smaller distance or angle"

///|
/// Both of a pocket's side walls drafted 6° about z 20.
fn drawn(b : @brep.Brep) -> @brep.Brep raise {
  leaned(b, [(17.0, 25.0, 12.0), (31.0, 25.0, 12.0)], 20.0, PI / 30.0).body
}

///|
test "a turned or drafted floor past a bore, a hollow or a slot is refused" {
  let two = PI / 90.0
  let p = pocketed()
  let bored = cut(p, rod((-1.0, 25.0, 2.5), (1.0, 0.0, 0.0), 1.0, 62.0))
  let hollow = cut(p, ball((24.0, 25.0, 2.5), 1.5))
  let slot = cut(p, block((18.0, -1.0, 3.0), (20.0, 51.0, 4.0)))
  let side = cut(p, block((-1.0, 21.5, 3.0), (22.0, 23.5, 4.0)))
  for
    c in [
      (bored, -4.2, two),
      (drawn(bored), -4.5, 0.0),
      (drawn(bored), -5.0, 0.0),
      (slot, -4.0, two),
      (side, -4.0, two),
      (hollow, -4.5, 0.0),
    ] {
    assert_eq(refusal(() => sunk(c.0, c.1, turn=c.2)), through)
  }
  // short of them, or with neither there
  let volume = (r : @faces.Edited) => {
    r.body.validate()
    @tess.measure(r.body).volume
  }
  // a pocket between drawn walls, h deep
  let t = @det.tan(PI / 30.0)
  let pocket = (h : Double) => 10.0 * (14.0 * h - t * h * h)
  let hole = 60.0 * PI
  let globe = 4.5 * PI
  for
    c in [
      (bored, -0.5, two, 60000.0 - 140.0 * 15.5 - hole),
      (drawn(bored), -1.0, 0.0, 60000.0 - pocket(16.0) - hole),
      (hollow, -0.5, 0.0, 60000.0 - 140.0 * 15.5 - globe),
      (p, -4.2, two, 60000.0 - 140.0 * 19.2),
      (drawn(p), -4.5, 0.0, 60000.0 - pocket(19.5)),
      (slot, -0.5, two, 60000.0 - 140.0 * 15.5 - 100.0),
      (p, -4.0, two, 60000.0 - 140.0 * 19.0),
      (drawn(p), -5.0, 0.0, 60000.0 - pocket(20.0)),
    ] {
    close_to(volume(sunk(c.0, c.1, turn=c.2)), c.3, "past nothing")
  }
}

///|
test "a floor between walls that lean the same way slides as it goes" {
  let lean = @det.atan(0.5)
  let want = 60000.0 - 140.0 * 19.5 - 12.5 * PI
  for lean in [lean, -lean] {
    let one = leaned(pocketed(), [(17.0, 25.0, 12.0)], 5.0, lean).body
    let pocket = leaned(one, [(31.0, 25.0, 12.0)], 5.0, -lean).body
    close_to(@tess.measure(pocket).volume, 57900.0, "the pocket")
    let mut built = 0
    for x in [17.7, 30.3] {
      let b = cut(pocket, rod((x, -1.0, 1.5), (0.0, 1.0, 0.0), 0.5, 52.0))
      let r = Some(sunk(b, -4.5)) catch {
        @faces.FacesError::Refused(s) => {
          assert_eq(s, through)
          None
        }
        e => raise e
      }
      if r is Some(r) {
        check(r, want)
        built = built + 1
      }
    }
    assert_eq(built, 1)
  }
}

///|
test "drafts that make no sense are refused" {
  let b = block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0))
  let side = pick(b, 40.0, 15.0, 10.0)
  let top = pick(b, 20.0, 15.0, 20.0)
  let o = still
  let ask = (f : Int32, n : @values.Vec3, p : @values.Vec3, a : Double) => {
    refusal(() => @faces.draft_faces(b, [f], o, n, p, a))
  }
  let words = "draft angle must be between −90° and 90°, and not 0°"
  for a in [0.0, PI / 2.0, -PI / 2.0, @double.not_a_number] {
    assert_eq(ask(side, up, up, a), words)
  }
  assert_eq(ask(side, up, still, 0.1), "pull direction")
  assert_eq(ask(side, still, up, 0.1), "neutral plane")
  assert_eq(
    ask(side, ground.x, up, 0.1),
    "the neutral plane is parallel to the pull direction",
  )
  ignore(ask(top, up, up, 0.1))
}

///|
test "a floor drafted about its own edge" {
  let b = cut(
    block((0.0, 0.0, 0.0), (60.0, 50.0, 20.0)),
    block((17.0, 20.0, 5.0), (31.0, 30.0, 45.0)),
  )
  let floor = pick(b, 24.0, 25.0, 5.0)
  let along = at3(1.0, 0.0, 0.0)
  let lean = (fall : Double) => {
    @faces.draft_faces(
      b,
      [floor],
      at3(17.0, 0.0, 0.0),
      along,
      along,
      @det.atan2(fall, 14.0),
    )
  }
  // 14 along and 10 across, down by 3 at the far end
  check(lean(3.0), 57900.0 - 210.0, counts=(11, 24, 16))
  // through the underside from x 24 on
  check(lean(10.0), 57900.0 - 10.0 * (17.5 + 35.0))
  // just on the underside nothing is left under its end
  assert_true(refusal(() => lean(5.0)).contains("just touching another face"))
}

///|
test "the halves of a round wall are drafted together" {
  // the seam of the second bore is left in the wall
  let slot = cut(
    cut(
      cut(
        block((0.0, 0.0, 0.0), (60.0, 40.0, 20.0)),
        block((20.0, 14.0, 8.0), (40.0, 26.0, 28.0)),
      ),
      rod((20.0, 20.0, 8.0), (0.0, 0.0, 1.0), 6.0, 20.0),
    ),
    rod((40.0, 20.0, 8.0), (0.0, 0.0, 1.0), 6.0, 20.0),
  )
  let r = leaned(
    slot,
    [
      (30.0, 14.0, 14.0),
      (30.0, 26.0, 14.0),
      (14.0, 20.0, 14.0),
      (46.0, 20.0, 14.0),
    ],
    20.0,
    five,
  )
  // the slot is 20 between its ends' middles and 12 deep
  let t = 12.0 * @det.tan(five)
  let pocket = 2880.0 - 240.0 * t + 12.0 * PI * (36.0 - 6.0 * t + t * t / 3.0)
  check(r, 48000.0 - pocket, counts=(11, 24, 16))
}

///|
test "how far a point is from each face" {
  let b = cut(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0)),
    rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 5.0, 30.0),
  )
  let top = pick(b, 2.0, 2.0, 20.0)
  let hole = pick(b, 25.0, 15.0, 10.0)
  close_to(@faces.distances(b, at3(43.0, 34.0, 20.0))[top], 5.0, "to a corner")
  let near = @faces.distances(b, at3(30.0, 15.0, 10.0))
  close_to(near[top], 10.0, "to the top")
  close_to(near[hole], 5.0, "to the hole")
  let p = @faces.point_inside(b, top)
  assert_eq(@faces.distances(b, p)[top] < 1.0e-9, true)
  let none = @faces.point_inside(b, 99) catch { _ => at3(-1.0, -1.0, -1.0) }
  assert_eq(none, at3(-1.0, -1.0, -1.0))
  let none = @faces.distances(b, at3(0.0 / 0.0, 0.0, 0.0)) catch { _ => [] }
  assert_eq(none.length(), 0)
}

///|
test "a body made ready once gives the distances of asking anew" {
  let b = cut(
    block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0)),
    rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 5.0, 30.0),
  )
  let ready = @faces.Nearness::of(b)
  for
    p in [
      at3(43.0, 34.0, 20.0),
      at3(30.0, 15.0, 10.0),
      at3(25.0, 15.0, 20.0),
      at3(-3.0, 4.0, 6.0),
    ] {
    assert_eq(ready.distances(p), @faces.distances(b, p))
  }
  let none = ready.distances(at3(0.0 / 0.0, 0.0, 0.0)) catch { _ => [] }
  assert_eq(none.length(), 0)
}
