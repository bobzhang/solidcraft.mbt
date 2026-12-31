// Ported from the tests of `solidcore/crates/solidcore-forms/src/form_cage/smooth.rs` and of
// `crates/feature-forms/src/smooth.rs`.

///|
/// A flat grid of `columns` by `rows` points, 10 mm apart, numbered row by row from the origin.
fn grid(columns : Int32, rows : Int32) -> Cage {
  let points = []
  for row in 0..<rows {
    for column in 0..<columns {
      points.push(at(10.0 * column.to_double(), 10.0 * row.to_double(), 0))
    }
  }
  let faces = []
  for row in 0..<(rows - 1) {
    for column in 0..<(columns - 1) {
      let first = row * columns + column
      faces.push([first, first + 1, first + columns + 1, first + columns])
    }
  }
  Cage::new(points, faces)
}

///|
/// The point of the ring of radius 20 at height `z`, `turns` of a full turn from +X.
fn on_ring(turns : Double, z : Double) -> @values.Vec3 {
  at(20.0 * @det.cos(TAU * turns), 20.0 * @det.sin(TAU * turns), z)
}

///|
/// A tube of `sides` faces about Z, open at both ends: the ring 0..sides at z = 0 and the ring
/// above it at z = 5, both of radius 20.
fn open_tube(sides : Int32) -> Cage {
  let points = []
  for z in [0.0, 5.0] {
    for k in 0..<sides {
      points.push(on_ring(k.to_double() / sides.to_double(), z))
    }
  }
  let faces = Array::makei(sides, side => {
    let next = (side + 1) % sides
    [side, next, sides + next, sides + side]
  })
  Cage::new(points, faces)
}

///|
fn full(moving : Array[Int32]) -> Array[(Int32, Double)] {
  moving.map(id => (id, 1.0))
}

///|
/// The points after a run on one level.
fn weighed(
  cage : Cage,
  creased : Array[(Int32, Int32)],
  moving : Array[(Int32, Double)],
  mode : Smoothing,
  strength : Double,
  iterations : Int32,
) -> Array[@values.Vec3] raise FormError {
  let out = cage.points.copy()
  let level : SmoothLevel = { faces: cage.faces, creased, moving, }
  for m in smooth_levels(cage.points, [level], mode, strength, iterations) {
    out[m.0] = m.1
  }
  out
}

///|
/// As `weighed` with every listed point at weight 1.
fn one(
  cage : Cage,
  creased : Array[(Int32, Int32)],
  moving : Array[Int32],
  mode : Smoothing,
  strength : Double,
  iterations : Int32,
) -> Array[@values.Vec3] raise FormError {
  weighed(cage, creased, full(moving), mode, strength, iterations)
}

///|
fn close(
  actual : @values.Vec3,
  x : Double,
  y : Double,
  z : Double,
) -> Unit raise Error {
  if !((actual - at(x, y, z)).length() < 1.0e-12) {
    fail("\{actual} is not \{at(x, y, z)}")
  }
}

///|
/// How far `point` lies from the closed line through `line`, and how far along the line the nearest
/// place on it is.
fn on_line(
  line : Array[@values.Vec3],
  point : @values.Vec3,
) -> (Double, Double) {
  let mut before = 0.0
  let mut nearest = (@double.infinity, 0.0)
  for k, from in line {
    let edge = line[(k + 1) % line.length()] - from
    let part = (point - from).dot(edge) / edge.dot(edge)
    let part = if part < 0.0 { 0.0 } else if part > 1.0 { 1.0 } else { part }
    let off = (point - from - edge.scale(part)).length()
    if off < nearest.0 {
      nearest = (off, before + edge.length() * part)
    }
    before += edge.length()
  }
  nearest
}

///|
let modes : Array[Smoothing] = [Smooth, EvenOut]

///|
test "a lifted point steps toward the average of its neighbours" {
  let cage = grid(3, 3)
  cage.points[4] = at(10, 10, 6)
  // The neighbours 1, 3, 5 and 7 average to (10, 10, 0).
  close(one(cage, [], [4], Smooth, 1, 1)[4], 10, 10, 0)
  close(one(cage, [], [4], Smooth, 0.5, 1)[4], 10, 10, 3)
  close(one(cage, [], [4], Smooth, 0.5, 2)[4], 10, 10, 1.5)
  // The weight scales the strength, and only the point that moved comes back.
  let run = moving => {
    let level : SmoothLevel = { faces: cage.faces, creased: [], moving, }
    smooth_levels(cage.points, [level], Smooth, 1, 1)
  }
  assert_eq(run([(4, 0.5), (0, 1), (1, 1)]), [(4, at(10, 10, 3))])
  // A weight of 0 holds it.
  assert_eq(run([(4, 0)]), [])
}

///|
test "every step reads the positions of the step before in any order" {
  let cage = grid(4, 3)
  cage.points[5] = at(10, 10, 6)
  for moving in [[5, 6], [6, 5]] {
    // 5 goes to the average of 1, 4, 6 and 9; 6 still sees 5 at 6 mm: 6 / 4.
    let once = one(cage, [], moving, Smooth, 1, 1)
    close(once[5], 10, 10, 0)
    close(once[6], 20, 10, 1.5)
    // Second step: 5 sees 6 at 1.5 mm, 6 sees 5 at 0.
    let twice = one(cage, [], moving, Smooth, 1, 2)
    close(twice[5], 10, 10, 0.375)
    close(twice[6], 20, 10, 0)
  }
}

///|
test "a point can rest in one step and move in the next" {
  let cage = grid(5, 3)
  cage.points[6] = at(10, 10, 8)
  // 8 has no lifted neighbour in the first step; 7 rises to 8 / 4 and lifts it in the second.
  let once = one(cage, [], [6, 7, 8], Smooth, 1, 1)
  assert_eq([once[6].z, once[7].z, once[8].z], [0.0, 2.0, 0.0])
  let twice = one(cage, [], [6, 7, 8], Smooth, 1, 2)
  assert_eq([twice[6].z, twice[7].z, twice[8].z], [0.5, 0.0, 0.5])
}

///|
test "the finest ripple flips at full strength and is gone at half" {
  // A closed cage of 4 by 4 faces that wraps around both ways, every other point 1 mm high and the
  // others 1 mm low: the four neighbours of a point lie on the other side.
  let high = (k : Int32) => if (k / 4 + k % 4) % 2 == 0 { 1.0 } else { -1.0 }
  let id = (row, column) => row % 4 * 4 + column % 4
  let cage = Cage::new(
    Array::makei(16, k => at(0, 0, high(k))),
    Array::makei(16, k => {
      let row = k / 4
      let column = k % 4
      [
        id(row, column),
        id(row + 1, column),
        id(row + 1, column + 1),
        id(row, column + 1),
      ]
    }),
  )
  let heights = (strength, iterations) => {
    one(cage, [], Array::makei(16, i => i), Smooth, strength, iterations).map(p => {
      p.z
    })
  }
  // A full step lands on the average of the neighbours: the ripple flips, and flips back.
  assert_eq(heights(1, 1), Array::makei(16, k => -high(k)))
  assert_eq(heights(1, 2), Array::makei(16, high))
  // Half a step takes it out.
  assert_eq(heights(0.5, 1), Array::make(16, 0.0))
}

///|
test "a rim point off the line slides on the given rim and does not rise" {
  // A sheet of 20 by 20 mm. 1 on its rim lies 1 mm from the corner 0 and 0.5 mm off the rim: above
  // the sheet, or outside it in its plane. The rim as given goes √1.25 to 1 and 17 times as far on
  // to the corner 2, so the middle of the corners lies 8 of those 17 parts beyond 1, where 9/17 of
  // the 0.5 mm are left.
  let ways : Array[(@values.Vec3, Smoothing)] = [
    (at(0, 0, 0.5), Smooth),
    (at(0, -0.5, 0), EvenOut),
  ]
  for way in ways {
    let (off, mode) = way
    let cage = grid(3, 3)
    cage.points[1] = at(1, 0, 0) + off
    let ends = (strength, iterations, parts : Double) => {
      let left = off.scale(1.0 - parts / 17.0)
      close(
        one(cage, [], [1], mode, strength, iterations)[1],
        1.0 + 19.0 * parts / 17.0,
        left.y,
        left.z,
      )
    }
    // Half strength goes 4 parts, to x = 93/17 and 13/34 mm off the rim, and 2 more on the same
    // edge in a second step.
    ends(0.5, 1, 4)
    ends(0.5, 2, 6)
    // It ends in the middle, however strong and however often.
    ends(1, 1, 8)
    ends(1, 100, 8)
    ends(0.5, 100, 8)
  }
}

///|
test "two lifted rim points side by side do not rise" {
  // The rim 0..6 along X, 4 at 20 mm and 5 at 30. 2 and 3 stand 0.5 mm high, 1 mm inside 1 and 4.
  let cage = grid(6, 3)
  for i, p in [at(11, 0, 0.5), at(19, 0, 0.5), at(20, 0, 0), at(30, 0, 0)] {
    cage.points[2 + i] = p
  }
  let run = (mode, strength, times) => {
    one(cage, [], [1, 2, 3, 4], mode, strength, times)
  }
  // Along the given rim, 1 to 4 lie at 10, 10 + w, 18 + w and 18 + 2w, with w = √1.25 for a flank,
  // between 0 and 28 + 2w. Half a step toward the middle of its neighbours takes 1 back by
  // (10 - w) / 4 and 2 on by 2 - w / 4 along the top; 3 and 4 mirror them.
  let w = 1.25.sqrt() / 4.0
  let once = run(Smooth, 0.5, 1)
  close(once[1], 7.5 + w, 0, 0)
  close(once[2], 13.0 - w, 0, 0.5)
  close(once[3], 17.0 + w, 0, 0.5)
  close(once[4], 22.5 - w, 0, 0)
  // No point ends above the given rim, however strong and however often.
  for tried in [(0.5, 100), (1.0, 1), (1.0, 100)] {
    assert_true(run(EvenOut, tried.0, tried.1).all(p => p.z <= 0.5))
  }
}

///|
test "a straight rim stays straight and its points keep their order" {
  // Two rims of six points along X; the inner points of the lower one bunch up at its ends.
  let cage = grid(6, 2)
  for pair in [(1, 2.0), (2, 3.0), (3, 31.0), (4, 49.0)] {
    cage.points[pair.0] = at(pair.1, 0, 0)
  }
  let run = (moving, strength, iterations) => {
    weighed(cage, [], moving, Smooth, strength, iterations)
  }
  let lower = (ended : Array[@values.Vec3], xs : Array[Double]) => {
    for i, x in xs {
      close(ended[i], x, 0, 0)
    }
  }
  let all = full(Array::makei(12, i => i))
  // Every point steps to the middle of its neighbours of the step before.
  let once = run(all, 1, 1)
  lower(once, [0, 1.5, 16.5, 26, 40.5, 50])
  assert_true(once[6:] == cage.points[6:])
  for iterations in [2, 3, 50] {
    let later = run(all, 1, iterations)
    for i in 0..<6 {
      assert_true(later[i].y == 0.0 && later[i].z == 0.0)
      assert_true(i == 0 || later[i - 1].x < later[i].x)
    }
  }
  // Half steps settle on the even spacing.
  let even = run(all, 0.5, 100)
  for i in 0..<6 {
    assert_true((even[i].x - 10.0 * i.to_double()).abs() < 0.01)
  }
  // A run ends at a point that is not moving. With 1 and 2 only, 3 holds at 31: they step to
  // (0 + 3) / 2 and (2 + 31) / 2, then to (0 + 16.5) / 2 and (1.5 + 31) / 2.
  lower(run([(1, 1), (2, 1)], 1, 2), [0, 8.25, 16.25, 31, 49, 50])
  // A weight scales the steps of its point. 2 at half weight goes half the way to 16.5, then half
  // the way from there to 16.25; 1 follows to 9.75 / 2.
  lower(run([(1, 1), (2, 0.5)], 1, 2), [0, 4.875, 13, 31, 49, 50])
  // A corner of the sheet has rim edges only and stays, wherever it is.
  cage.points[0] = at(3, 2, 1)
  assert_eq(one(cage, [], [0], Smooth, 1, 3), cage.points)
}

///|
test "a closed rim slides on its given edges and around its first point" {
  let cage = open_tube(8)
  let all = Array::makei(16, i => i)
  let run = (strength, times) => {
    one(cage, [], all, Smooth, strength, times)[8:].to_owned()
  }
  // An even ring is at rest.
  assert_true(run(1, 5) == cage.points[8:].to_owned())
  // 8, the first point of the upper rim, slid a fifth of a step toward 9: its edge from 15 spans 54
  // degrees and is 40 sin 27° long, its edge to 9 40 sin 18°. It steps half the difference back
  // along the edge from 15, across where the rim begins.
  cage.points[8] = on_ring(0.2 / 8.0, 5)
  let back = 40.0 * @det.sin(27.0 * PI / 180.0)
  let ahead = 40.0 * @det.sin(18.0 * PI / 180.0)
  let stepped = cage.points[8] +
    (cage.points[15] - cage.points[8]).scale((back - ahead) / 2.0 / back)
  close(run(1, 1)[0], stepped.x, stepped.y, stepped.z)
  // Every point of the upper rim slid by up to 0.175 of a step, on the flat ring and on one that
  // rises and falls by 3 mm twice around. Neither turns by more than 58 degrees.
  for saddle in [0.0, 3.0] {
    for k in 0..<8 {
      let slid = 0.35 * ((k * 7 + 3) % 5).to_double() / 4.0
      let turns = (k.to_double() + slid - 0.175) / 8.0
      let rise = saddle * @det.cos(2.0 * TAU * turns)
      cage.points[8 + k] = on_ring(turns, 5.0 + rise)
    }
    let rim = cage.points[8:].to_owned()
    let mut length = 0.0
    for k in 0..<8 {
      length += (rim[(k + 1) % 8] - rim[k]).length()
    }
    for tried in [(0.5, 1), (0.3, 7), (1.0, 100), (0.5, 100)] {
      // Each point ends on an edge of the given rim, and they keep their order around it: where
      // they lie falls back once, at the start of the rim.
      let ended = run(tried.0, tried.1).map(p => on_line(rim, p))
      assert_true(ended.all(e => e.0 < 1.0e-9))
      let gaps = Array::makei(8, k => ended[(k + 1) % 8].1 - ended[k].1)
      assert_eq(gaps.filter(g => g < 0.0).length(), 1)
      // Half steps settle on an even spacing along the given rim.
      if tried == (0.5, 100) {
        assert_true(
          gaps.all(g => (wrapped(g, length) - length / 8.0).abs() < 1.0e-5),
        )
      }
    }
    // The strength can be dragged: a step is at most half the rim long, under 75 mm, so five steps
    // at strengths 1e-6 apart end at most 5 * 75e-6 mm apart.
    for i in 1..<50 {
      let strength = i.to_double() / 50.0
      let here = run(strength, 5)
      let there = run(strength + 1.0e-6, 5)
      for k, p in here {
        assert_true((p - there[k]).length() < 3.75e-4)
      }
    }
  }
}

///|
test "a point where the rim turns by more than 75 degrees is a corner and stays" {
  // 1 at 10 mm on the rim from 0; 2 lies 5 mm from it where the rim has turned upward.
  let cage = grid(3, 3)
  let bent = (degrees : Double) => {
    let angle = degrees * PI / 180.0
    at(10.0 + 5.0 * @det.cos(angle), 0, 5.0 * @det.sin(angle))
  }
  for mode in modes {
    cage.points[2] = bent(74.9)
    // 0 is 10 mm away and 2 is 5: half the difference toward 0.
    close(one(cage, [], [1], mode, 1, 1)[1], 7.5, 0, 0)
    for degrees in [75.1, 90.0, 180.0] {
      cage.points[2] = bent(degrees)
      assert_eq(one(cage, [], [1], mode, 1, 3), cage.points)
    }
  }
  // A hole of two faces in a sheet of 4 by 3. Its rim 6, 7, 8, 13, 12, 11 turns by 90 degrees at 6,
  // 8, 13 and 11. 7 on its long side, 13 mm from 6 and 7 from 8, steps to the middle. The corners
  // stay, though 6 and 8 have a nearer and a farther neighbour.
  let sheet = grid(5, 4)
  let faces = sheet.faces.filter(f => !f.contains(7) || !f.contains(12))
  assert_eq(faces.length(), 10)
  sheet.points[7] = at(23, 10, 0)
  let moving = full([6, 7, 8, 13, 12, 11])
  assert_eq(
    smooth_levels(sheet.points, [{ faces, creased: [], moving, }], Smooth, 1, 1),
    [(7, at(20, 10, 0))],
  )
}

///|
test "crease points step only along the crease and its ends stay" {
  let cage = grid(3, 3)
  // A crease through 3, 4 and 5. 4 lies 18.5 from 3 and 10 from 5 (17.5 and 8 along, 6 up). 3 and 5
  // are on the rim and stay: 4 steps toward 3 by half the difference, 4.25, which leaves it 14.25
  // of 18.5 away.
  cage.points[4] = at(17.5, 10, 6)
  cage.points[5] = at(25.5, 10, 0)
  for mode in modes {
    close(
      one(cage, [(3, 4), (5, 4)], [4], mode, 1, 1)[4],
      17.5 * 14.25 / 18.5,
      10,
      6.0 * 14.25 / 18.5,
    )
    // A crease that ends at 4, three creases that meet there, and a crease that ends on the rim
    // at 1.
    for creased in [[(3, 4)], [(3, 4), (4, 5), (1, 4)]] {
      assert_eq(one(cage, creased, [4, 1], mode, 1, 2), cage.points)
    }
  }
  // Without a crease it is an interior point: 1 and 7 at x = 10, 3 at 0 and 5 at 25.5.
  close(one(cage, [], [4], Smooth, 1, 1)[4], 11.375, 10, 0)
  // A crease 4, 5, 6, 7 that goes 10 mm along, 5 mm up a slope and 16 mm along. In a full step 5
  // comes back to 15 / 2 and 6 goes on to (10 + 31) / 2 of the 31 mm; in the next 5 goes to
  // 20.5 / 2, a quarter of a millimetre up the slope where it is given, and 6 comes back to
  // (7.5 + 31) / 2.
  let cage = grid(4, 3)
  cage.points[6] = at(14, 10, 3)
  cage.points[7] = at(30, 10, 3)
  let creased = [(4, 5), (5, 6), (6, 7)]
  for mode in modes {
    let once = one(cage, creased, [5, 6], mode, 1, 1)
    close(once[5], 7.5, 10, 0)
    close(once[6], 19.5, 10, 3)
    let twice = one(cage, creased, [5, 6], mode, 1, 2)
    close(twice[5], 10.2, 10, 0.15)
    close(twice[6], 18.25, 10, 3)
  }
}

///|
test "even out takes only the part of the step along the cage" {
  let cage = grid(3, 3)
  // The ring around 4 lies in z = 0, so the cage normal at 4 is Z wherever 4 is.
  cage.points[4] = at(10, 10, 6)
  assert_eq(one(cage, [], [4], EvenOut, 1, 1), cage.points)
  cage.points[4] = at(13, 10, 6)
  close(one(cage, [], [4], EvenOut, 1, 1)[4], 10, 10, 6)
  close(one(cage, [], [4], EvenOut, 0.5, 1)[4], 11.5, 10, 6)
}

///|
test "a star point with three edges steps like any interior point" {
  // A cube of side 2 about the origin; 0 is the corner (1, 1, 1), pulled out to (2, 1, 1).
  let cage = Cage::new(
    [
      at(2, 1, 1),
      at(-1, 1, 1),
      at(-1, -1, 1),
      at(1, -1, 1),
      at(1, 1, -1),
      at(-1, 1, -1),
      at(-1, -1, -1),
      at(1, -1, -1),
    ],
    [
      [0, 1, 2, 3],
      [7, 6, 5, 4],
      [0, 3, 7, 4],
      [1, 5, 6, 2],
      [0, 4, 5, 1],
      [3, 2, 6, 7],
    ],
  )
  // Its neighbours 1, 3 and 4 average to (1/3, 1/3, 1/3).
  let third = 1.0 / 3.0
  close(one(cage, [], [0], Smooth, 1, 1)[0], third, third, third)
  // The six points around it are the same after a turn about (1, 1, 1), so that is the cage normal.
  // The step (-5/3, -2/3, -2/3) has -√3 of it: what is left is (-2/3, 1/3, 1/3).
  let left = 4.0 * third
  close(one(cage, [], [0], EvenOut, 1, 1)[0], left, left, left)
}

///|
test "a point with no cage normal stays and rim points in one place slide apart" {
  let cage = grid(3, 3)
  // Every point but 4 on the X axis: the faces around 4 have no area.
  for id, p in cage.points {
    cage.points[id] = at(p.x, if id == 4 { 5 } else { 0 }, 0)
  }
  assert_eq(one(cage, [], [4], EvenOut, 1, 4), cage.points)
  // Smooth needs no normal: 1 at (10, 0), 3 at (0, 0), 5 at (20, 0) and 7 at (10, 0).
  close(one(cage, [], [4], Smooth, 1, 1)[4], 10, 0, 0)
  // A rim point in one place with a neighbour slides away from it: 1 on 0, and 2 at 20 mm.
  cage.points[1] = cage.points[0]
  close(one(cage, [], [1], Smooth, 1, 1)[1], 10, 0, 0)
  // 2 and 3 in one place with 4, the end of their rim of 40 mm, and 1 at 10 mm: 1 slides to
  // (0 + 40) / 2 and 2 to (10 + 40) / 2. 3 has no way to go.
  let wide = grid(5, 3)
  wide.points[2] = wide.points[4]
  wide.points[3] = wide.points[4]
  let ended = one(wide, [], [1, 2, 3], Smooth, 1, 1)
  for i, x in [0.0, 20.0, 25.0, 40.0, 40.0] {
    close(ended[i], x, 0, 0)
  }
  // Neither has a point with both neighbours in its place, nor a closed rim in one place.
  cage.points[2] = cage.points[0]
  assert_eq(one(cage, [], [1], Smooth, 1, 1), cage.points)
  let ring = open_tube(8)
  for k in 8..<16 {
    ring.points[k] = at(0, 0, 5)
  }
  let all = Array::makei(16, i => i)
  assert_eq(one(ring, [], all, Smooth, 1, 3), ring.points)
}

///|
test "a point of a refined cage finds its neighbours in its own level" {
  // Two faces side by side, the right one refined once. Level 0 is the six points 0..6 of
  // `grid(3, 2)`; level 1 is the grid of half the spacing, with the points 6..15 added.
  let { points, faces: coarse, .. } = grid(3, 2)
  points.append([
    at(5, 0, 0),
    at(15, 0, 0),
    at(0, 5, 0),
    at(5, 5, 0),
    at(10, 5, 0),
    at(15, 5, 0),
    at(20, 5, 0),
    at(5, 10, 0),
    at(15, 10, 0),
  ])
  let fine = [
    [0, 6, 9, 8],
    [6, 1, 10, 9],
    [1, 7, 11, 10],
    [7, 2, 12, 11],
    [8, 9, 13, 3],
    [9, 10, 4, 13],
    [10, 11, 14, 4],
    [11, 12, 5, 14],
  ]
  let run = (low, high, mode, iterations) => {
    let levels : Array[SmoothLevel] = [
      { faces: coarse, creased: [], moving: full(low), },
      { faces: fine, creased: [], moving: full(high), },
    ]
    smooth_levels(points, levels, mode, 1, iterations)
  }
  // 10 lies on the side of the unrefined face. Its level has four neighbours, 9 inside that face
  // among them, and they average to where it is. So do 0 and 2 for the rim point 1, though 7 on the
  // refined side is nearer than 0.
  for mode in modes {
    assert_eq(run([1, 4], [10, 11, 7], mode, 3), [])
  }
  // 7 slid toward 1 on the refined side: 1 still rests in the middle of 0 and 2, the rim neighbours
  // of its level. Between 6 and 7 it would step to x = 10.5.
  points[7] = at(16, 0, 0)
  assert_eq(run([1], [], Smooth, 1), [])
  points[7] = at(15, 0, 0)
  // Lifted, 10 comes down to the average of 1, 4, 9 and 11. 4 lies on the rim of level 0 in the
  // middle of 3 and 5, and stays.
  points[10] = at(10, 5, 3)
  assert_eq(run([4], [10], Smooth, 1), [(10, at(10, 5, 0))])
  // 1 slid along the rim comes back to the middle of 0 and 2, and 10 sees it 2 mm aside.
  points[1] = at(12, 0, 0)
  assert_eq(run([1], [10], Smooth, 1), [(1, at(10, 0, 0)), (10, at(10.5, 5, 0))])
  // 7 slid too: it steps to the middle of 1, as given, and 2, and 1 still moves in its own level.
  points[7] = at(17, 0, 0)
  assert_eq(run([1], [7], Smooth, 1), [(1, at(10, 0, 0)), (7, at(16, 0, 0))])
  // A point moves in one level only.
  assert_true(
    refusal(() => {
      let _ = run([1], [1], Smooth, 1)
    }) !=
    "",
  )
}

///|
fn smooth_refusal(
  points : Array[@values.Vec3],
  levels : Array[SmoothLevel],
  strength~ : Double = 1.0,
  iterations~ : Int32 = 1,
  mode~ : Smoothing = EvenOut,
) -> String {
  refusal(() => {
    let _ = smooth_levels(points, levels, mode, strength, iterations)
  }).replace(old="form cage: invalid input: ", new="")
}

///|
test "hostile input to smoothing is refused" {
  let { points, faces, .. } = grid(3, 3)
  let on = moving => ({ faces, creased: [], moving, } : SmoothLevel)
  let middle = on([(4, 1)])
  assert_eq(smooth_refusal(points, [middle], iterations=100), "")
  for iterations in [0, 101, @int.MAX_VALUE, -1] {
    assert_eq(
      smooth_refusal(points, [middle], iterations~),
      "iterations must be 1 to 100",
    )
  }
  for strength in [0.0, -0.5, 1.5, @double.not_a_number, @double.infinity] {
    assert_eq(
      smooth_refusal(points, [middle], strength~),
      "strength must be above 0 and at most 1",
    )
  }
  for weight in [-0.1, 2.0, @double.not_a_number] {
    assert_eq(
      smooth_refusal(points, [on([(4, weight)])]),
      "give each point a weight from 0 to 1",
    )
  }
  for moving in [full([9, 4]), full([4, 4]), full([-1])] {
    assert_eq(
      smooth_refusal(points, [on(moving)]),
      "a point to smooth is not in the cage or is listed twice",
    )
  }
  for face in [[], [0, 1], [0, 1, 1, 3], [0, 1, 9], [0, 1, -1]] {
    let level : SmoothLevel = { faces: [face], creased: [], moving: full([1]), }
    assert_true(smooth_refusal(points, [level]) != "")
  }
  // The most faces, and one more.
  let many = Array::make(MAX_FACES, [0, 1, 4])
  let level : SmoothLevel = { faces: many, creased: [], moving: full([4]), }
  assert_eq(smooth_refusal(points, [level]), "")
  many.push([0, 1, 4])
  assert_eq(smooth_refusal(points, [level]), "smoothing cage budget exceeded")
  // As many creases as a level may have face corners, and one more, which is refused whatever its
  // edges are: here they are no edges of the cage.
  let creased = Array::make(MAX_CORNERS, (0, 8))
  let level : SmoothLevel = { faces, creased, moving: full([4]), }
  assert_eq(smooth_refusal(points, [level]), "")
  creased.push((0, 8))
  assert_eq(smooth_refusal(points, [level]), "smoothing cage budget exceeded")
  // 24 faces that go 3 334 times around three points have 240 048 corners, 48 too many.
  let wound = Array::makei(10002, i => [0, 1, 4][i % 3])
  let turns = (count : Int32) => {
    (
      { faces: Array::make(count, wound), creased: [], moving: full([4]), } :
      SmoothLevel)
  }
  assert_eq(smooth_refusal(points, [turns(23)]), "")
  assert_eq(
    smooth_refusal(points, [turns(24)]),
    "smoothing needs faces of three or more points within the cage budget",
  )
  let far = points.copy()
  far[8] = at(@double.infinity, 20, 0)
  assert_true(smooth_refusal(far, [middle]) != "")
  assert_true(
    smooth_refusal([], [{ faces: [], creased: [], moving: [], }]) != "",
  )
  let crowd = Array::make(MAX_POINTS + 1, at(0, 0, 0))
  assert_true(smooth_refusal(crowd, [middle]) != "")
  // A sheet 0.2 mm wide that ends 0.1 mm inside the coordinate budget and falls by its width toward
  // it. Its middle point, lifted 1 mm, has the normal of the sheet: half of its step straight down
  // is along the sheet, 0.5 mm outward.
  let sheet = Array::makei(9, id => {
    let across = 0.1 * (id % 3).to_double()
    at(99999.7 + across, points[id].y, 0.1 - across)
  })
  sheet[4] = { ..sheet[4], z: 1.0, }
  assert_eq(smooth_refusal(sheet, [on([(4, 0.2)])]), "")
  assert_eq(
    smooth_refusal(sheet, [middle]),
    "smoothed points exceed the Form coordinate budget",
  )
  // A Form has five levels at most.
  let still = on([])
  assert_eq(smooth_refusal(points, Array::make(5, still)), "")
  assert_true(smooth_refusal(points, Array::make(6, still)) != "")
}

///|
test "the largest cage is smoothed and larger work is refused" {
  // 173 by 173 quads are 29 929 faces, the most a cage may have, on 30 276 points. An interior
  // point counts 4 neighbours and 4 faces of 4 corners: 59 168 000 in all.
  let { points, faces, .. } = grid(174, 174)
  assert_true(faces.length() <= MAX_FACES && faces.length() + 174 > MAX_FACES)
  let level : SmoothLevel = {
    faces,
    creased: [],
    moving: full(Array::makei(points.length(), i => i)),
  }
  // Nothing moves in a flat, even cage.
  assert_eq(smooth_levels(points, [level], EvenOut, 1, 100), [])
  // Faces of 32 points: 1 099 strips between 1 100 columns of 16 points. A point off the rim counts
  // 2 neighbours and 2 faces of 32 corners, one on the rim nothing: 1 098 * 14 * 66 = 1 014 552 in
  // each iteration.
  let { points, .. } = grid(1100, 16)
  let faces = Array::makei(1099, strip => {
    [
      ..Array::makei(16, row => row * 1100 + strip),
      ..Array::makei(16, i => (15 - i) * 1100 + strip + 1),
    ]
  })
  let level : SmoothLevel = {
    faces,
    creased: [],
    moving: full(Array::makei(points.length(), i => i)),
  }
  assert_eq(smooth_refusal(points, [level], iterations=98), "")
  assert_eq(
    smooth_refusal(points, [level], iterations=99),
    "smoothing work budget exceeded; select fewer points or iterations",
  )
  // Smooth reads no faces.
  assert_eq(smooth_refusal(points, [level], iterations=100, mode=Smooth), "")
}

///|
test "creases of an unrefined Form guide and hold its points" {
  let flat = made("plane", (4, 4, 4))
  let above = (x : Double, y : Double) => {
    first_where(flat, p => (p.x - x).abs() < 1.0e-9 && (p.y - y).abs() < 1.0e-9)
  }
  let row = [-20.0, -10.0, 0.0, 10.0].map(x => (above(x, 0), above(x + 10.0, 0)))
  let centre = above(0, 0)
  flat.points[centre] = at(4.4, 0, 4.2)
  let run = (cage : Cage) => {
    cage.smooth(cage.points, [(centre, 1)], Smooth, 1, 1)
  }
  // No crease: to the average of the four neighbours.
  assert_eq(run(flat), [(centre, at(0, 0, 0))])
  // On a crease along X, sharp or faint, it lies 15 mm from its crease neighbour (-10, 0) and 7
  // from (10, 0). It slides half the difference, 4 mm, back toward the first: to 11/15 of the way
  // from there.
  for sharpness in [10.0, 0.5] {
    guard run(flat.with_creases(row, [], sharpness)) is [(id, to)] else {
      fail("one point moves")
    }
    assert_eq(id, centre)
    let part = 11.0 / 15.0
    assert_true(to.dist(at(-10.0 + 14.4 * part, 0, 4.2 * part)) < 1.0e-9)
  }
  // A sharp point stays.
  assert_eq(run(flat.with_creases([], [centre], 10)), [])
}
