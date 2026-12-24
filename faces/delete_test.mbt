// Delete Face on bodies with closed forms. The cases are the original's
// (crates/kernel-solidcore/src/delete_face.rs, its tests), the bodies made by this port.

///|
fn brick() -> @brep.Brep raise {
  block((0.0, 0.0, 0.0), (40.0, 30.0, 20.0))
}

///|
fn plate() -> @brep.Brep raise {
  block((0.0, 0.0, 0.0), (40.0, 30.0, 10.0))
}

///|
test "a round or a bevel of an edge deleted gives the edge back" {
  let edge = [at3(20.0, 30.0, 20.0)]
  let a = 2.0 * (1200.0 + 800.0 + 600.0)
  check(
    deleted(rounded(brick(), edge, 5.0), [(20.0, 28.5, 18.5)]),
    24000.0,
    area=a,
    counts=(6, 12, 8),
  )
  check(
    deleted(bevelled(brick(), edge, 4.0), [(20.0, 28.0, 18.0)]),
    24000.0,
    area=a,
    counts=(6, 12, 8),
  )
}

///|
test "a hole or a boss deleted leaves the plate" {
  let area = 2.0 * (1200.0 + 400.0 + 300.0)
  let through = cut(
    plate(),
    rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 4.0, 12.0),
  )
  check(
    deleted(through, [(24.0, 15.0, 5.0)]),
    12000.0,
    area~,
    counts=(6, 12, 8),
  )
  let blind = cut(plate(), rod((20.0, 15.0, 4.0), (0.0, 0.0, 1.0), 3.0, 12.0))
  check(
    deleted(blind, [(23.0, 15.0, 7.0), (20.0, 15.0, 4.0)]),
    12000.0,
    area~,
    counts=(6, 12, 8),
  )
  let boss = join(plate(), rod((20.0, 15.0, 5.0), (0.0, 0.0, 1.0), 3.0, 10.0))
  check(
    deleted(boss, [(23.0, 15.0, 12.0), (20.0, 15.0, 15.0)]),
    12000.0,
    area~,
    counts=(6, 12, 8),
  )
}

///|
test "faces whose gap the neighbours can't close are refused" {
  inspect(
    not_deleted(brick(), [(20.0, 15.0, 20.0)]),
    content="the neighbouring faces do not close the gap",
  )
  inspect(
    not_deleted(brick(), [
      (0.0, 15.0, 10.0),
      (40.0, 15.0, 10.0),
      (20.0, 0.0, 10.0),
      (20.0, 30.0, 10.0),
    ]),
    content="the neighbouring faces do not close the gap",
  )
  inspect(
    not_deleted(rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 20.0), [
      (10.0, 0.0, 10.0),
    ]),
    content="the neighbouring faces do not close the gap",
  )
}

///|
test "grooves are filled" {
  // a V along y, 10 wide and 10 deep, in the top of a 20 × 20 × 20 block: 8000 less 1000
  let vee = slab(
    [
      (0.0, 0.0),
      (20.0, 0.0),
      (20.0, 20.0),
      (15.0, 20.0),
      (10.0, 10.0),
      (5.0, 20.0),
      (0.0, 20.0),
    ],
    0.0,
    20.0,
  )
  close_to(@tess.measure(vee).volume, 7000.0, "grooved")
  check(
    deleted(vee, [(12.5, 10.0, 15.0), (7.5, 10.0, 15.0)]),
    8000.0,
    area=2400.0,
    counts=(6, 12, 8),
  )
  // two square ones in the top of the brick's plate
  let grooved = cut(
    cut(plate(), block((8.0, -1.0, 6.0), (12.0, 31.0, 11.0))),
    block((25.0, -1.0, 6.0), (29.0, 31.0, 11.0)),
  )
  close_to(@tess.measure(grooved).volume, 12000.0 - 960.0, "grooved")
  check(
    deleted(grooved, [
      (8.0, 15.0, 8.0),
      (12.0, 15.0, 8.0),
      (10.0, 15.0, 6.0),
      (25.0, 15.0, 8.0),
      (29.0, 15.0, 8.0),
      (27.0, 15.0, 6.0),
    ]),
    12000.0,
    counts=(6, 12, 8),
  )
}

///|
test "a boss's foot round or its top round deleted" {
  let base = block((0.0, 0.0, 0.0), (40.0, 30.0, 5.0))
  let boss = join(base, rod((20.0, 15.0, 0.0), (0.0, 0.0, 1.0), 5.0, 13.0))
  let whole = 6000.0 + 200.0 * PI
  let area = 3100.0 + 80.0 * PI
  let foot = rounded(boss, [at3(25.0, 15.0, 5.0)], 1.0)
  let q = 1.0 - 0.5.sqrt()
  check(deleted(foot, [(25.0 + q, 15.0, 5.0 + q)]), whole, area~, faces=8)
  let top = rounded(boss, [at3(25.0, 15.0, 13.0)], 1.0)
  check(deleted(top, [(25.0 - q, 15.0, 13.0 - q)]), whole, area~, faces=8)
  // the same a hundred times smaller
  let small = join(
    block((0.0, 0.0, 0.0), (0.4, 0.3, 0.05)),
    rod((0.2, 0.15, 0.0), (0.0, 0.0, 1.0), 0.05, 0.13),
  )
  let foot = rounded(small, [at3(0.25, 0.15, 0.05)], 0.01)
  check(
    deleted(foot, [(0.25 + 0.01 * q, 0.15, 0.05 + 0.01 * q)]),
    0.006 + 0.0002 * PI,
    faces=8,
  )
}

///|
fn chamfered_hole(
  r : Double,
  thick : Double,
  c : Double,
  floor~ : Double = -1.0,
) -> @brep.Brep raise {
  let p = cut(
    block((0.0, 0.0, 0.0), (40.0, 30.0, thick)),
    rod((20.0, 15.0, floor), (0.0, 0.0, 1.0), r, thick - floor + 1.0),
  )
  bevelled(p, [at3(20.0 + r, 15.0, thick)], c)
}

///|
test "a hole's chamfer deleted leaves the plain hole" {
  let p = chamfered_hole(3.0, 5.0, 1.0)
  check(deleted(p, [(23.5, 15.0, 4.5)]), 6000.0 - 45.0 * PI, faces=7)
  let p = chamfered_hole(10.0, 5.0, 1.0)
  check(deleted(p, [(30.5, 15.0, 4.5)]), 6000.0 - 500.0 * PI, faces=7)
}

///|
test "the wall under a hole's chamfer deleted: the cone runs on to its tip or the bottom" {
  // to the tip: a cone of radius and depth r + 1
  check(
    deleted(chamfered_hole(3.0, 5.0, 1.0), [(23.0, 15.0, 2.0)]),
    6000.0 - 64.0 * PI / 3.0,
    faces=7,
  )
  // through the bottom: radii 11 and 6, 5 high
  check(
    deleted(chamfered_hole(10.0, 5.0, 1.0), [(30.0, 15.0, 2.0)]),
    6000.0 - 1115.0 * PI / 3.0,
    faces=7,
  )
  let thick = chamfered_hole(10.0, 20.0, 1.0)
  let coned = deleted(thick, [(30.0, 15.0, 10.0)])
  check(coned, 24000.0 - 1331.0 * PI / 3.0, faces=7)
  let thin = deleted(chamfered_hole(10.0, 10.0, 1.0), [(30.0, 15.0, 5.0)])
  check(thin, 12000.0 - 1330.0 * PI / 3.0, faces=7)
  // and then the cone too
  check(deleted(thin.body, [(28.0, 15.0, 7.0)]), 12000.0, counts=(6, 12, 8))
  check(deleted(coned.body, [(28.0, 15.0, 17.0)]), 24000.0, counts=(6, 12, 8))
  // wider at the top than the plate is thick
  check(
    deleted(chamfered_hole(10.0, 5.0, 3.0), [(30.0, 15.0, 1.0)]),
    6000.0 - 5.0 * PI * (169.0 + 104.0 + 64.0) / 3.0,
    faces=7,
  )
}

///|
test "a blind hole's wall and floor deleted under its chamfer" {
  for floor in [4.0, 8.0] {
    let p = chamfered_hole(3.0, 10.0, 1.0, floor~)
    check(
      deleted(p, [(23.0, 15.0, 0.5 * (floor + 9.0)), (20.0, 15.0, floor)]),
      12000.0 - 64.0 * PI / 3.0,
      faces=7,
    )
  }
  let p = chamfered_hole(10.0, 5.0, 1.0, floor=1.0)
  check(
    deleted(p, [(30.0, 15.0, 2.5), (20.0, 15.0, 1.0)]),
    6000.0 - 5.0 * PI * (121.0 + 66.0 + 36.0) / 3.0,
    faces=7,
  )
}

///|
test "walls between two ledges are refused" {
  // a counterbore's
  let stepped = cut(
    cut(plate(), rod((20.0, 15.0, -1.0), (0.0, 0.0, 1.0), 3.0, 12.0)),
    rod((20.0, 15.0, 6.0), (0.0, 0.0, 1.0), 6.0, 5.0),
  )
  let words = not_deleted(stepped, [(26.0, 15.0, 8.0)])
  assert_true(
    words.contains("do not close the gap") || words.contains("not supported"),
  )
  // a chamfered boss's
  let boss = bevelled(
    join(plate(), rod((20.0, 15.0, 5.0), (0.0, 0.0, 1.0), 6.0, 15.0)),
    [at3(26.0, 15.0, 20.0)],
    1.0,
  )
  let words = not_deleted(boss, [(26.0, 15.0, 15.0)])
  assert_true(
    words.contains("do not close the gap") || words.contains("not supported"),
  )
}

///|
test "a post's chamfer deleted" {
  let post = bevelled(
    rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 30.0),
    [at3(10.0, 0.0, 30.0)],
    2.0,
  )
  check(
    deleted(post, [(9.0, 0.0, 29.0)]),
    3000.0 * PI,
    area=800.0 * PI,
    faces=3,
  )
  ignore(not_deleted(post, [(10.0, 0.0, 15.0)]))
}

///|
test "a cross hole and a flat of a shaft deleted" {
  let shaft = rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 10.0, 40.0)
  let holed = cut(shaft, rod((-20.0, 0.0, 20.0), (1.0, 0.0, 0.0), 2.0, 40.0))
  check(
    deleted(holed, [(0.0, 2.0, 20.0)]),
    4000.0 * PI,
    area=1000.0 * PI,
    faces=3,
  )
  for x in [8.0, -3.0, -8.0] {
    let flat = cut(shaft, block((x, -20.0, -1.0), (30.0, 20.0, 41.0)))
    check(
      deleted(flat, [(x, 0.0, 20.0)]),
      4000.0 * PI,
      area=1000.0 * PI,
      faces=3,
    )
  }
}

///|
test "a flat of a boss deleted, and one of two" {
  let base = block((0.0, 0.0, 0.0), (40.0, 30.0, 5.0))
  let boss = join(base, rod((20.0, 15.0, 0.0), (0.0, 0.0, 1.0), 5.0, 13.0))
  let flat = cut(boss, block((24.0, 0.0, 5.0), (41.0, 30.0, 20.0)))
  check(
    deleted(flat, [(24.0, 15.0, 9.0)]),
    6000.0 + 200.0 * PI,
    area=3100.0 + 80.0 * PI,
    faces=8,
  )
}

///|
test "a ball's foot round deleted: the ball grows back to the plate" {
  // a ball of 3 about z 1 on a disc of 8, 2 thick, the round of 1 centred 4 out and 1 up
  let foot = turned([
    line2((0.0, -2.0), (8.0, -2.0)),
    line2((8.0, -2.0), (8.0, 0.0)),
    line2((8.0, 0.0), (4.0, 0.0)),
    Arc(
      center=@values.vec2(4.0, 1.0),
      radius=1.0,
      start=-PI / 2.0,
      sweep=-PI / 2.0,
    ),
    Arc(center=@values.vec2(0.0, 1.0), radius=3.0, start=0.0, sweep=PI / 2.0),
    line2((0.0, 4.0), (0.0, -2.0)),
  ])
  let x = 4.0 - 3.0.sqrt() / 2.0
  check(deleted(foot, [(x, 0.0, 0.5)]), 464.0 * PI / 3.0, area=176.0 * PI)
}

///|
test "growing takes in what the picked faces can't go without" {
  let p = block((0.0, 0.0, 0.0), (60.0, 40.0, 10.0))
  // a blind hole's wall alone: its floor
  let blind = cut(p, rod((30.0, 20.0, 4.0), (0.0, 0.0, 1.0), 5.0, 10.0))
  let wall = [(35.0, 20.0, 7.0)]
  ignore(not_deleted(blind, wall))
  let r = deleted(blind, wall, grow=true)
  check(r, 24000.0, counts=(6, 12, 8))
  assert_eq(r.added, [pick(blind, 30.0, 20.0, 4.0)])
  // a square boss's top or side, a pin's top, a pocket's wall or floor: all of it
  let boss = join(p, block((20.0, 10.0, 5.0), (30.0, 20.0, 18.0)))
  for q in [(25.0, 15.0, 18.0), (30.0, 15.0, 14.0)] {
    let r = deleted(boss, [q], grow=true)
    check(r, 24000.0, counts=(6, 12, 8))
    assert_eq(r.added.length(), 4)
  }
  let pin = join(p, rod((20.0, 10.0, 5.0), (0.0, 0.0, 1.0), 3.0, 13.0))
  let r = deleted(pin, [(20.0, 10.0, 18.0)], grow=true)
  check(r, 24000.0, counts=(6, 12, 8))
  assert_eq(r.added.length(), 1)
  let pocket = cut(p, block((20.0, 10.0, 4.0), (30.0, 20.0, 18.0)))
  for q in [(25.0, 15.0, 4.0), (30.0, 15.0, 7.0)] {
    let r = deleted(pocket, [q], grow=true)
    check(r, 24000.0, counts=(6, 12, 8))
    assert_eq(r.added.length(), 4)
  }
}

///|
test "a hole into a wall not healed leaves the body open" {
  let r = @faces.delete_faces(
    brick(),
    [pick(brick(), 20.0, 15.0, 20.0)],
    heal=false,
  )
  assert_eq(r.body.faces.length(), 5)
  close_to(@tess.measure(r.body).area, 5200.0 - 1200.0, "area")
}

///|
test "what isn't a face of the body is refused" {
  let b = brick()
  for list in [[], [6], [-1]] {
    ignore(refusal(() => @faces.delete_faces(b, list)))
  }
}

///|
/// The leaning side would meet the opposite one 320 mm up, far from the face deleted: the
/// original takes only corners within the deleted faces' box grown by its diagonal.
test "flat neighbours that meet far off don't close a gap" {
  let lean = 27.0 * @det.tan(5.0 * PI / 180.0)
  let b = prism(
    [(0.0, 0.0), (28.0, 0.0), (28.0 - lean, 27.0), (0.0, 27.0)],
    0.0,
    31.0,
  )
  inspect(
    not_deleted(b, [(10.0, 27.0, 15.0)]),
    content="the gap left by face 1 cannot close: no neighbouring plane extends across it",
  )
}

///|
/// A boss half over a box's edge, its side alone picked: its bottom would keep no edge and its
/// top one straight one. The original takes nothing along then.
test "a boss over the edge isn't taken along by its side" {
  let b = join(
    block((0.0, 0.0, 0.0), (25.0, 29.0, 24.0)),
    rod((17.0, 12.0, -8.0), (0.0, 0.0, 1.0), 12.0, 9.0),
  )
  let side = pick(b, 29.0, 12.0, -4.0)
  inspect(
    refusal(() => @faces.delete_faces(b, [side], grow=true)),
    content="the neighbouring faces do not close the gap",
  )
}

///|
/// The original runs planes, cylinders and cones on into a gap, a ball or a ring only where a
/// round is taken off.
test "a notch or a boss beside a ball is refused in the original's words" {
  let post = join(
    rod((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), 13.5, 26.0),
    rod((4.0, -13.5, 6.0), (0.0, 0.0, 1.0), 6.0, 40.0),
  )
  let post = combined(post, ball((8.5, -0.5, 26.0), 14.0), Intersection)
  assert_true(
    not_deleted(post, [(9.5, -11.1, 22.0)]).contains(
      "a sphere: no round or chamfer could be taken off with this selection",
    ),
  )
  let notch = cut(
    ball((0.0, 0.0, 0.0), 15.0),
    rod((13.0, 0.0, -30.0), (0.0, 0.0, 1.0), 4.0, 60.0),
  )
  assert_true(
    not_deleted(notch, [(9.0, 0.0, 0.0)]).contains(
      "a sphere: to remove a tangent chain of rounds, select all the round faces.",
    ),
  )
}

///|
/// What the app (0.70.0) does with a dent or a flat of a ball.
test "dents and flats of a ball" {
  let b = ball((0.0, 0.0, 0.0), 15.0)
  let v = 4500.0 * PI
  let a = 900.0 * PI
  // away from the ball's seam, at x > 0 and y = 0
  let dent = cut(b, ball((3.0, 15.0, 2.0), 6.0))
  check(deleted(dent, [(2.7, 9.2, 1.8)]), v, area=a)
  let flat = cut(b, block((-20.0, -20.0, 12.0), (20.0, 20.0, 32.0)))
  check(deleted(flat, [(0.0, 0.0, 12.0)]), v, area=a)
  // two flats, one or both taken off: the original closes one boundary loop only
  let lens = cut(flat, block((-20.0, -20.0, -32.0), (20.0, 20.0, -12.0)))
  let one = 13741.3262668
  let r = deleted(lens, [(0.0, 0.0, -12.0)])
  assert_true((@tess.measure(r.body).volume - one).abs() < 1.0e-6)
  let r = deleted(lens, [(0.0, 0.0, 12.0)])
  assert_true((@tess.measure(r.body).volume - one).abs() < 1.0e-6)
  assert_true(
    not_deleted(lens, [(0.0, 0.0, 12.0), (0.0, 0.0, -12.0)]).contains(
      "a sphere: healing this selection requires planar neighbours to close the gap.",
    ),
  )
  let words = "a sphere: to remove a tangent chain of rounds, select all the round faces."
  // into the ball's own edge, or its seam
  let low = cut(b, block((-50.0, -50.0, -50.0), (50.0, 50.0, 0.0)))
  let low = cut(low, rod((0.0, 15.0, -30.0), (0.0, 0.0, 1.0), 3.0, 60.0))
  assert_true(not_deleted(low, [(0.0, 12.0, 1.0)]).contains(words))
  let pole = cut(b, ball((0.0, 0.0, 15.0), 6.0))
  assert_true(not_deleted(pole, [(0.0, 0.0, 9.0)]).contains(words))
}
