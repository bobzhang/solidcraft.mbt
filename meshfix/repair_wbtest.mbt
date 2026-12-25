// The meshes and the numbers wanted are those of solidcore-faceted's repair_tests.rs.

///|
fn p3(x : Double, y : Double, z : Double) -> Vec3 {
  @values.vec3(x, y, z)
}

///|
priv struct Mesh {
  points : Array[Vec3]
  triangles : Array[Tri]
}

///|
/// Both meshes, the second with corners of its own, moved and, if asked, facing in.
fn Mesh::plus(
  self : Mesh,
  other : Mesh,
  by~ : Vec3 = p3(0.0, 0.0, 0.0),
  inwards~ : Bool = false,
) -> Mesh {
  let n = self.points.length()
  {
    points: [..self.points, ..other.points.map(p => p + by)],
    triangles: [
      ..self.triangles,
      ..other.triangles.map(t => {
        let t = renamed(t, c => c + n)
        if inwards {
          turned(t)
        } else {
          t
        }
      }),
    ],
  }
}

///|
fn block(lo : Vec3, hi : Vec3) -> Mesh {
  {
    points: [
      p3(lo.x, lo.y, lo.z),
      p3(hi.x, lo.y, lo.z),
      p3(hi.x, hi.y, lo.z),
      p3(lo.x, hi.y, lo.z),
      p3(lo.x, lo.y, hi.z),
      p3(hi.x, lo.y, hi.z),
      p3(hi.x, hi.y, hi.z),
      p3(lo.x, hi.y, hi.z),
    ],
    triangles: [
      (0, 2, 1),
      (0, 3, 2),
      (4, 5, 6),
      (4, 6, 7),
      (0, 1, 5),
      (0, 5, 4),
      (1, 2, 6),
      (1, 6, 5),
      (2, 3, 7),
      (2, 7, 6),
      (3, 0, 4),
      (3, 4, 7),
    ],
  }
}

///|
fn cube(lo : Double, hi : Double) -> Mesh {
  block(p3(lo, lo, lo), p3(hi, hi, hi))
}

///|
/// A prism round a circle, the triangles of its lower end first.
fn cylinder(sides : Int32, radius : Double, height : Double) -> Mesh {
  let points = [p3(0.0, 0.0, 0.0), p3(0.0, 0.0, height)]
  for i in 0..<sides {
    let a = 2.0 * PI * i.to_double() / sides.to_double()
    for z in [0.0, height] {
      points.push(p3(radius * @det.cos(a), radius * @det.sin(a), z))
    }
  }
  let low = (i : Int32) => 2 + 2 * (i % sides)
  let high = (i : Int32) => 3 + 2 * (i % sides)
  let triangles = Array::makei(sides, i => (0, low(i + 1), low(i)))
  for i in 0..<sides {
    triangles.push((1, high(i), high(i + 1)))
    triangles.push((low(i), low(i + 1), high(i + 1)))
    triangles.push((low(i), high(i + 1), high(i)))
  }
  { points, triangles, }
}

///|
/// A ball in rings of triangles, those round its lowest point first.
fn ball(rings : Int32, segments : Int32, radius : Double) -> Mesh {
  let points = [p3(0.0, 0.0, -radius), p3(0.0, 0.0, radius)]
  for r in 1..<rings {
    let polar = PI * r.to_double() / rings.to_double()
    for s in 0..<segments {
      let a = 2.0 * PI * s.to_double() / segments.to_double()
      points.push(
        p3(
          radius * @det.sin(polar) * @det.cos(a),
          radius * @det.sin(polar) * @det.sin(a),
          -radius * @det.cos(polar),
        ),
      )
    }
  }
  let at = (r : Int32, s : Int32) => 2 + (r - 1) * segments + s % segments
  let triangles = Array::makei(segments, s => (0, at(1, s + 1), at(1, s)))
  for r in 1..<(rings - 1) {
    for s in 0..<segments {
      triangles.push((at(r, s), at(r, s + 1), at(r + 1, s + 1)))
      triangles.push((at(r, s), at(r + 1, s + 1), at(r + 1, s)))
    }
  }
  for s in 0..<segments {
    triangles.push((1, at(rings - 1, s), at(rings - 1, s + 1)))
  }
  { points, triangles, }
}

///|
/// A tetrahedron with one very short edge.
fn needle(short : Double) -> Mesh {
  let mesh = {
    points: [
      p3(0.0, 0.0, 0.0),
      p3(short, 0.0, 0.0),
      p3(1.0, 0.001, 0.0),
      p3(0.0, 1.0, 1.0),
    ],
    triangles: [(0, 2, 1), (0, 1, 3), (0, 3, 2), (1, 2, 3)],
  }
  if mesh.volume() < 0.0 {
    { ..mesh, triangles: mesh.triangles.map(turned), }
  } else {
    mesh
  }
}

///|
fn Mesh::volume(self : Mesh) -> Double {
  enclosed(
    self.points,
    self.triangles,
    Array::makei(self.triangles.length(), i => i),
  ) /
  6.0
}

///|
/// The mesh repaired: closed, every edge run once each way, and enclosing this much.
fn mended(mesh : Mesh, volume : Double, by : Double) -> Repaired raise {
  let found = repair(mesh.points, mesh.triangles)
  let along = along(found.triangles)
  assert_eq(along.length(), 3 * found.triangles.length())
  assert_true(along.keys().all(s => along.contains((s.1, s.0))))
  let got = { points: found.points, triangles: found.triangles, }.volume()
  if !((got - volume).abs() <= by) {
    fail("\{got} is not \{volume}: \{found.said().unwrap_or("nothing done")}")
  }
  found
}

///|
fn why(mesh : Mesh) -> String raise {
  try repair(mesh.points, mesh.triangles) catch {
    Refused(why) => why
  } noraise {
    _ => fail("not refused")
  }
}

///|
test "a whole mesh stays as it is" {
  let mesh = block(p3(0.0, 0.0, 0.0), p3(10.0, 20.0, 30.0))
  let found = mended(mesh, 6000.0, 1.0e-9)
  assert_eq(found.points, mesh.points)
  assert_eq(found.triangles, mesh.triangles)
  assert_eq(found.said(), None)
}

///|
test "a missing face is filled" {
  let mesh = cube(0.0, 10.0)
  mesh.triangles.drain(2, 4) |> ignore
  inspect(
    mended(mesh, 1000.0, 1.0e-9).said().unwrap(),
    content="The mesh was repaired: 1 hole filled with 2 triangles.",
  )
  // A large thin plate.
  let mesh = block(p3(0.0, 0.0, 0.0), p3(10000.0, 10000.0, 0.005))
  mesh.triangles.drain(2, 4) |> ignore
  assert_eq(mended(mesh, 500000.0, 1.0e-3).report.added, 2)
}

///|
test "a missing end is filled in its plane, with its own corners" {
  for sides in [5, 24, 96, 400] {
    let mesh = cylinder(sides, 8.0, 15.0)
    let volume = mesh.volume()
    mesh.triangles.drain(0, sides) |> ignore
    let found = mended(mesh, volume, volume * 1.0e-12)
    assert_eq((found.report.filled, found.report.added), (1, sides - 2))
    assert_true(found.points.all(p => mesh.points.contains(p)))
  }
}

///|
test "a hole in a round wall is filled close to it" {
  let mesh = ball(24, 32, 10.0)
  let volume = mesh.volume()
  mesh.triangles.drain(0, 96) |> ignore
  let h = 10.0 * (1.0 - @det.cos(2.0 * PI / 24.0))
  let cap = PI * h * h * (30.0 - h) / 3.0
  assert_eq(mended(mesh, volume, cap).report.filled, 1)
}

///|
test "turned, doubled and split corners" {
  let mesh = cube(0.0, 10.0)
  for t in [1, 7] {
    mesh.triangles[t] = turned(mesh.triangles[t])
  }
  mesh.triangles.push(mesh.triangles[4])
  let n = mesh.points.length()
  for i in 4..<8 {
    mesh.points.push(mesh.points[i] + p3(3.0e-4, -2.0e-4, 1.0e-4))
  }
  mesh.triangles[2] = (n, n + 1, n + 2)
  mesh.triangles[3] = (n, n + 2, n + 3)
  assert_eq(mended(mesh, 1000.0, 1.0e-2).triangles.length(), 12)
  // A fin of two triangles that face each other.
  let mesh = cube(0.0, 10.0)
  mesh.points.push(p3(5.0, 5.0, 10.0))
  mesh.triangles.append([(4, 5, 8), (4, 8, 5)])
  assert_eq(mended(mesh, 1000.0, 1.0e-9).report.doubled, 2)
}

///|
test "loose scraps go, small parts and sheets don't" {
  let mesh = cube(0.0, 100.0).plus(cube(0.0, 1.0), by=p3(200.0, 0.0, 0.0))
  let n = mesh.points.length()
  mesh.points.append([
    p3(300.0, 0.0, 0.0),
    p3(301.0, 0.0, 0.0),
    p3(300.0, 1.0, 0.0),
    p3(310.0, 0.0, 0.0),
    p3(311.0, 0.0, 0.0),
    p3(311.0, 0.0, 1.0),
    p3(310.0, 0.0, 1.0),
  ])
  mesh.triangles.push((n, n + 1, n + 2))
  let found = mended(mesh, 1000001.0, 1.0e-6)
  assert_eq((found.triangles.length(), found.report.scraps), (24, 1))
  mesh.triangles.append([(n + 3, n + 4, n + 5), (n + 3, n + 5, n + 6)])
  let found = attempts(mesh.points, mesh.triangles)
  assert_eq(
    (found.triangles.length(), found.report.scraps, found.report.sheets),
    (26, 1, 1),
  )
  inspect(
    why(mesh),
    content="the repair could not close the mesh: 4 open edges and 0 edges of more than two triangles are left; one of its holes is the rim of a part that is flat, which may be a sheet or a solid too thin to tell",
  )
}

///|
test "sheets get no back" {
  let points = [
    p3(0.0, 0.0, 0.0),
    p3(1.0, 0.0, 0.0),
    p3(0.0, 1.0, 0.0),
    p3(5.0, 0.0, 0.0),
  ]
  let triangles = [(0, 1, 2), (1, 3, 2)]
  let tilted = points.map(p => {
    p3(1000.0, -2000.0, 3000.0) +
    p3(0.6, 0.0, 0.8).scale(p.x) +
    p3(0.48, 0.6, -0.36).scale(p.y)
  })
  for points in [points, tilted] {
    let found = attempts(points, triangles)
    assert_eq((found.triangles.length(), found.report.filled), (2, 0))
  }
  let square = [
    p3(0.0, 0.0, 0.0),
    p3(1.0, 0.0, 0.0),
    p3(1.0, 1.0, 0.0),
    p3(0.0, 1.0, 0.0),
  ]
  let found = attempts(square, [(0, 1, 2), (0, 2, 3)])
  assert_eq((found.triangles.length(), found.report.sheets), (2, 1))
  // Many small ones: none goes, or nothing would be left.
  let points = []
  let triangles = []
  for k in 0..<101 {
    let x = k.to_double() * 10.0
    points.append([p3(x, 0.0, 0.0), p3(x + 1.0, 0.0, 0.0), p3(x, 1.0, 0.0)])
    triangles.push((3 * k, 3 * k + 1, 3 * k + 2))
  }
  assert_eq(attempts(points, triangles).triangles.length(), 101)
  // A part all but flat whose triangles fold too stays as it is.
  let mesh = cube(0.0, 10.0)
  mesh.points.append([
    p3(20.0, 0.0, 0.0),
    p3(20.1, 0.0, 0.0),
    p3(20.0, 0.1, 0.0),
    p3(20.1, 0.1, 1.0e-15),
  ])
  mesh.triangles.append([(8, 11, 10), (8, 9, 11), (8, 10, 9)])
  let found = attempts(mesh.points, mesh.triangles)
  assert_eq(
    (found.triangles.length(), found.report.folds, found.report.sheets),
    (15, 0, 1),
  )
}

///|
test "two holes that meet in a corner" {
  let mesh = cube(0.0, 10.0)
  mesh.triangles.drain(2, 4) |> ignore
  mesh.points.append([
    p3(5.0, 5.0, 10.0),
    p3(5.0, 0.0, 10.0),
    p3(10.0, 5.0, 10.0),
    p3(5.0, 10.0, 10.0),
    p3(0.0, 5.0, 10.0),
  ])
  mesh.triangles.append([(9, 5, 10), (9, 10, 8), (12, 8, 11), (12, 11, 7)])
  assert_eq(mended(mesh, 1000.0, 1.0e-9).report.filled, 2)
  let onward : Map[Int32, Array[Int32]] = Map([])
  onward[0] = [1, 3]
  onward[1] = [2]
  onward[2] = [0]
  onward[3] = [4]
  onward[4] = [0]
  let found = loops(onward)
  assert_eq(found.length(), 2)
  assert_true(found.all(l => l.length() == 3))
}

///|
test "hollows stay hollows" {
  // Closed, and with a face missing.
  let inner = cube(10.0, 20.0)
  let outer = cube(0.0, 30.0)
  ignore(mended(outer.plus(inner, inwards=true), 26000.0, 1.0e-9))
  let open = { ..inner, triangles: inner.triangles[2:].to_owned(), }
  let holed = outer.plus(open, inwards=true)
  assert_eq(mended(holed, 26000.0, 1.0e-9).report.filled, 1)
  // The outer one inside out, or both facing out.
  let none = { points: [], triangles: [], }
  ignore(
    mended(
      none.plus(outer, inwards=true).plus(inner, inwards=true),
      26000.0,
      1.0e-9,
    ),
  )
  ignore(mended(outer.plus(inner), 28000.0, 1.0e-9))
  // A needle facing in: solid in the hollow, a hollow in the material.
  let small = needle(0.0005)
  let size = small.volume()
  assert_true(size > 0.0)
  let at = (x : Double) => p3(x, x, x)
  ignore(
    mended(holed.plus(small, by=at(14.0), inwards=true), 26000.0 + size, 1.0e-9),
  )
  ignore(
    mended(holed.plus(small, by=at(3.0), inwards=true), 26000.0 - size, 1.0e-9),
  )
  ignore(
    mended(
      outer.plus(cube(5.0, 25.0)).plus(small, by=at(14.0), inwards=true),
      35000.0 - size,
      1.0e-9,
    ),
  )
}

///|
test "a bore given as a shell of its own" {
  let tube = cylinder(64, 5.0, 10.0).plus(cylinder(64, 3.0, 10.0), inwards=true)
  for up in [0.0, 0.7, 0.7e-80] {
    let mesh = { ..tube, points: tube.points.map(p => p + p3(0.0, 0.0, up)), }
    ignore(mended(mesh, mesh.volume(), 1.0e-6))
  }
}

///|
test "shells on one surface keep their way" {
  let one = { points: [], triangles: [], }.plus(cube(0.0, 10.0), inwards=true)
  let two = one.plus(cube(0.0, 10.0), inwards=true)
  let triangles = two.triangles.copy()
  by_nesting(two.points, triangles, two.triangles, [], { spent: 0L, })
  assert_eq(triangles, two.triangles)
}

///|
/// A cube with a corner more on an edge of its top, which only the top meets, and a triangle of no
/// area between.
fn slit(along : Double) -> Mesh {
  let mesh = cube(0.0, 10.0)
  mesh.points.push(p3(10.0 * along, 0.0, 10.0))
  {
    ..mesh,
    triangles: [
      ..mesh.triangles.filter(t => t != (4, 5, 6)),
      (4, 8, 6),
      (8, 5, 6),
      (4, 5, 8),
    ],
  }
}

///|
test "slivers" {
  let found = mended(slit(0.5), 1000.0, 1.0e-9)
  assert_eq((found.report.slivers, found.report.merged), (1, 0))
  assert_true(found.triangles.all(t => sliver(found.points, t) is None))
  let found = mended(slit(0.0005), 1000.0, 1.0e-9)
  assert_eq(found.triangles.length(), 12)
  // Without the triangle between, the edge is split.
  let mesh = slit(0.5)
  mesh.triangles.pop() |> ignore
  assert_eq(mended(mesh, 1000.0, 1.0e-9).report.split, 1)
  // No corner goes further than ten micrometres, the first joining counted.
  assert_eq(mended(slit(0.00095), 1000.0, 1.0e-9).report.slivers, 1)
  let mesh = slit(0.00095)
  mesh.points.push(p3(0.0104, 0.0, 10.0))
  assert_eq(mended(mesh, 1000.0, 1.0e-9).report.slivers, 1)
  mesh.triangles[mesh.triangles.length() - 1] = (4, 5, 9)
  assert_eq(repair(mesh.points, mesh.triangles).report.slivers, 0)
  let mesh = slit(0.0005)
  let reach = Array::make(9, 0.0)
  reach[8] = 0.006
  let triangles = mesh.triangles.copy()
  assert_eq(remove_slivers(mesh.points, triangles, reach, []), 0)
  assert_eq(triangles, mesh.triangles)
}

///|
test "needles that would be lost stay" {
  let small = needle(0.005)
  let size = small.volume()
  assert_eq(mended(small, size, 1.0e-15).triangles.length(), 4)
  for at in [10.0, -10.0] {
    let mesh = small.plus(cube(at, at + 10.0))
    let found = mended(mesh, 1000.0 + size, 1.0e-9)
    assert_eq(found.triangles.length(), 16)
  }
  let small = needle(0.0005)
  let mesh = small.plus(cube(10.0, 20.0))
  ignore(mended(mesh, 1000.0 + small.volume(), 1.0e-9))
}

///|
test "a fold is laid flat" {
  let mesh = cube(0.0, 10.0)
  mesh.points.push(p3(15.0, 5.0, 10.0))
  let mesh = {
    ..mesh,
    triangles: [
      ..mesh.triangles.filter(t => t != (4, 5, 6) && t != (4, 6, 7)),
      (4, 5, 8),
      (5, 6, 8),
      (6, 7, 8),
      (7, 4, 8),
    ],
  }
  let found = mended(mesh, 1000.0, 1.0e-9)
  assert_eq((found.report.folds, found.triangles.length()), (1, 12))
}

///|
/// A box in another, both facing out, the inner one's top folded and some of its other triangles
/// turned.
fn folded(turn : Array[Int32], first : Bool) -> Mesh {
  let inner = cube(5.0, 25.0)
  inner.points.push(p3(30.0, 15.0, 25.0))
  let sides = inner.triangles.filter(t => t != (4, 5, 6) && t != (4, 6, 7))
  for i in turn {
    sides[i] = turned(sides[i])
  }
  let top = [(4, 5, 8), (5, 6, 8), (6, 7, 8), (7, 4, 8)]
  let triangles = if first { [..top, ..sides] } else { [..sides, ..top] }
  cube(0.0, 30.0).plus({ ..inner, triangles, })
}

///|
test "a fold laid flat keeps its vote" {
  for turn in [[0, 2, 4, 6, 8], [1, 3, 5, 7, 9]] {
    for first in [false, true] {
      let found = mended(folded(turn, first), 35000.0, 1.0e-9)
      assert_eq(found.report.folds, 1)
    }
  }
  ignore(mended(folded([0, 1, 2, 3, 4, 5], false), 19000.0, 1.0e-9))
}

///|
test "a ball damaged at random" {
  let whole = ball(24, 48, 20.0)
  let volume = whole.volume()
  for seed in 0..<24 {
    let mut state = seed.to_int64()
    let below = (n : Int32) => {
      state = state * 6364136223846793005L + 1442695040888963407L
      let high = (state >> 33) & 0x7FFFFFFFL
      (high % n.to_int64()).to_int()
    }
    let triangles = whole.triangles.copy()
    for _ in 0..<6 {
      let at = below(triangles.length())
      let take = 1 + below(3)
      triangles.drain(at, (at + take).min(triangles.length())) |> ignore
    }
    for _ in 0..<8 {
      let at = below(triangles.length())
      triangles[at] = turned(triangles[at])
    }
    for _ in 0..<4 {
      triangles.push(triangles[below(triangles.length())])
    }
    let found = mended({ ..whole, triangles, }, volume, volume * 0.01)
    assert_true(found.triangles.all(t => sliver(found.points, t) is None))
    assert_eq(found.report.merged, 0)
  }
}

///|
test "fills that would cross the mesh" {
  let points = [
    p3(0.0, 0.0, 0.0),
    p3(1.0, 0.0, 0.0),
    p3(1.0, 1.0, 0.0),
    p3(0.0, 1.0, 0.0),
  ]
  let edges : Map[Int64, Int32] = Map([])
  let work : Work = { spent: 0L, }
  let fill = () => least_bending(points, [0, 1, 2, 3], Map([]), edges, work)
  assert_eq(fill().length(), 2)
  edges[edge(0, 2)] = 2
  assert_true(fill().length() == 2 && fill().all(t => has(t, 1) && has(t, 3)))
  edges[edge(1, 3)] = 2
  assert_eq(fill(), [])
  // The one diagonal inside is taken.
  let points = [
    p3(0.0, 0.0, 0.0),
    p3(1.0, 1.0, 0.0),
    p3(2.0, 0.0, 0.0),
    p3(1.0, 3.0, 0.0),
  ]
  let hole = [0, 1, 2, 3]
  let taken : Map[Int64, Int32] = Map([])
  taken[edge(1, 3)] = 2
  let fill = least_bending(points, hole, Map([]), taken, work)
  assert_true(folds_over(points, hole, fill))
  assert_eq(by_ears(points, hole, taken, work), [])
  let fill = least_bending(points, hole, Map([]), Map([]), work)
  assert_true(fill.length() == 2 && !folds_over(points, hole, fill))
}

///|
test "large holes" {
  let points = Array::makei(400, i => p3(i.to_double() / 4.0, 0.0, 0.0))
  points.append([
    p3(100.0, 0.0, 0.0),
    p3(100.0, 100.0, 0.0),
    p3(50.1, 100.0, 0.0),
    p3(50.0, 10.0, 0.0),
    p3(49.9, 100.0, 0.0),
    p3(0.0, 100.0, 0.0),
  ])
  let hole = Array::makei(points.length(), i => i)
  let fill = by_ears(points, hole, Map([]), { spent: 0L, })
  assert_eq(fill.length(), points.length() - 2)
  let mut size = 0.0
  for t in fill {
    let twice = area(points, t).z
    assert_true(twice > 0.0)
    size += twice / 2.0
  }
  assert_true((size - (10000.0 - 9.0)).abs() < 1.0e-6)
  let points = Array::makei(513, i => {
    p3(1.0e8 + i.to_double() / 512.0, 1.0e8, 0.0)
  })
  points.append([p3(1.0e8 + 1.0, 1.0e8 + 1.0, 0.0), p3(1.0e8, 1.0e8 + 1.0, 0.0)])
  let hole = Array::makei(points.length(), i => i)
  assert_eq(by_ears(points, hole, Map([]), { spent: 0L, }).length(), 513)
}

///|
test "closed surfaces that touch themselves" {
  // Five cubes as one surface, two of them with only an edge in common.
  let cells = [(0, 0, 0), (1, 1, 0), (0, 0, 1), (0, 1, 1), (1, 1, 1)]
  let mesh : Mesh = { points: [], triangles: [], }
  for c in cells {
    let one = cube(0.0, 10.0)
    let by = p3(c.0.to_double(), c.1.to_double(), c.2.to_double()).scale(10.0)
    let beyond = [
      (c.0, c.1, c.2 - 1),
      (c.0, c.1, c.2 + 1),
      (c.0, c.1 - 1, c.2),
      (c.0 + 1, c.1, c.2),
      (c.0, c.1 + 1, c.2),
      (c.0 - 1, c.1, c.2),
    ]
    for side, next in beyond {
      if !cells.contains(next) {
        for t in [one.triangles[2 * side], one.triangles[2 * side + 1]] {
          let n = mesh.points.length()
          for i in corners(t) {
            mesh.points.push(one.points[i] + by)
          }
          mesh.triangles.push((n, n + 1, n + 2))
        }
      }
    }
  }
  inspect(
    why(mesh),
    content="the repair could not close the mesh: it is one closed surface that touches itself along one edge from (10, 10, 0) to (10, 10, 10), where four triangles meet; move the two parts apart there first",
  )
  // A plate with a square opening that a box above it plugs.
  let ring = (r : Double, z : Double) => {
    [p3(-r, -r, z), p3(r, -r, z), p3(r, r, z), p3(-r, r, z)]
  }
  let plate : Mesh = {
    points: [
      ..ring(15.0, 0.0),
      ..ring(15.0, 10.0),
      ..ring(5.0, 0.0),
      ..ring(5.0, 10.0),
    ],
    triangles: [],
  }
  for i in 0..<4 {
    let j = (i + 1) % 4
    for
      q in [
        (i, j, 4 + j, 4 + i),
        (8 + j, 8 + i, 12 + i, 12 + j),
        (4 + i, 4 + j, 12 + j, 12 + i),
        (j, i, 8 + i, 8 + j),
      ] {
      plate.triangles.push((q.0, q.1, q.2))
      plate.triangles.push((q.0, q.2, q.3))
    }
  }
  let both = plate.plus(block(p3(-5.0, -5.0, 10.0), p3(5.0, 5.0, 20.0)))
  inspect(
    why(both),
    content="the repair could not close the mesh: closed shells seem to share edges; take the shells apart first",
  )
}

///|
test "what is no mesh is refused" {
  let mesh = cube(0.0, 1.0)
  ignore(why({ ..mesh, triangles: [], }))
  ignore(why({ ..mesh, triangles: [(0, 1, 99)], }))
  ignore(why({ ..mesh, triangles: [(0, 1, -1)], }))
  for x in [0.0 / 0.0, 1.0 / 0.0, -1.0e300, 1.0e9] {
    let points = mesh.points.copy()
    points[3] = p3(1.0, x, 0.0)
    ignore(why({ ..mesh, points, }))
  }
  ignore(why({ ..mesh, triangles: Array::make(MAX_TRIANGLES + 1, (0, 1, 2)), }))
  // Nothing left.
  ignore(why({ ..mesh, triangles: [(0, 1, 1), (2, 2, 2)], }))
  ignore(why({ ..mesh, triangles: [(0, 1, 2), (0, 2, 1)], }))
}
