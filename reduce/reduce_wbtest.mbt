// The meshes and the numbers wanted are those of the tests of solidcore-faceted's mesh_reduce.rs
// and mesh_reduce/.

///|
fn p3(x : Double, y : Double, z : Double) -> Vec3 {
  @values.vec3(x, y, z)
}

///|
fn tris(list : ArrayView[Int32]) -> Array[Corners] {
  Array::makei(list.length() / 3, i => {
    (list[3 * i], list[3 * i + 1], list[3 * i + 2])
  })
}

///|
fn why(run : () -> Unit raise Refused) -> String raise {
  try run() catch {
    Refused(why) => why
  } noraise {
    _ => fail("not refused")
  }
}

///|
fn close(got : Double, want : Double, by : Double) -> Unit raise {
  if !((got - want).abs() <= by) {
    fail("\{got} is not \{want}")
  }
}

///|
/// A flat square of n by n squares.
fn grid(n : Int32) -> (Array[Vec3], Array[Corners]) {
  let points = []
  for y in 0..<=n {
    for x in 0..<=n {
      points.push(p3(x.to_double(), y.to_double(), 0.0))
    }
  }
  let out = []
  for y in 0..<n {
    for x in 0..<n {
      let a = y * (n + 1) + x
      out.push((a, a + 1, a + n + 2))
      out.push((a, a + n + 2, a + n + 1))
    }
  }
  (points, out)
}

///|
fn area(made : Reduced) -> Double raise {
  let mut sum = 0.0
  for t in made.triangles {
    let (a, b, c) = (made.points[t.0], made.points[t.1], made.points[t.2])
    let twice = (b - a).cross(c - a).z
    assert_true(twice > 0.0)
    sum += twice / 2.0
  }
  sum
}

///|
fn volume(points : Array[Vec3], triangles : Array[Corners]) -> Double {
  triangles.fold(init=0.0, (sum, t) => {
    sum + points[t.0].dot(points[t.1].cross(points[t.2])) / 6.0
  })
}

///|
/// A cube of n by n by n whose sides are such squares.
fn cube(n : Int32) -> (Array[Vec3], Array[Corners]) {
  let points = []
  let known : Map[(Int32, Int32, Int32), Int32] = Map([])
  let out = []
  for axis in 0..<3 {
    for side in [0, n] {
      for i in 0..<n {
        for j in 0..<n {
          let vertex = (di : Int32, dj : Int32) => {
            let (u, v) = (i + di, j + dj)
            let p = match axis {
              0 => (side, u, v)
              1 => (v, side, u)
              _ => (u, v, side)
            }
            known.get_or_init(p, () => {
              points.push(p3(p.0.to_double(), p.1.to_double(), p.2.to_double()))
              points.length() - 1
            })
          }
          let a = vertex(0, 0)
          let b = vertex(1, 0)
          let c = vertex(1, 1)
          let d = vertex(0, 1)
          if side == n {
            out.push((a, b, c))
            out.push((a, c, d))
          } else {
            out.push((a, d, c))
            out.push((a, c, b))
          }
        }
      }
    }
  }
  (points, out)
}

///|
/// A tetrahedron one edge of which is divided at its middle on one side only, and the triangle
/// without an area that holds it together.
let split_points : Array[Vec3] = [
  p3(0.0, 0.0, 0.0),
  p3(2.0, 0.0, 0.0),
  p3(0.0, 2.0, 0.0),
  p3(0.0, 0.0, 2.0),
  p3(1.0, 0.0, 0.0),
]

///|
let split_triangles : Array[Corners] = [
  (0, 2, 1),
  (0, 4, 3),
  (4, 1, 3),
  (0, 3, 2),
  (1, 2, 3),
  (0, 1, 4),
]

///|
test "triangles without an area don't matter" {
  let (points, triangles) = grid(4)
  let clean = reduce(points, triangles, 9)
  let n = points.length()
  let points = [
    ..points,
    p3(8.0, 0.0, 0.0),
    p3(9.0, 0.0, 0.0),
    p3(10.0, 0.0, 0.0),
  ]
  for extra in [(n, n + 1, n + 2), (1, 0, 2)] {
    let made = reduce(points, [..triangles, extra], 9)
    assert_eq(made, { ..clean, given: clean.given + 1, flat: 1, })
  }
  // One that is only thin stays.
  points[n + 2] = p3(10.0, 0.00001, 0.0)
  let made = reduce(points, [..triangles, (n, n + 1, n + 2)], 9)
  assert_true(made.points.contains(points[n + 2]))
  assert_eq(made.flat, 0)
  // Two in a row over the border.
  points[n] = p3(-1.0, 0.0, 0.0)
  let made = reduce(points, [..triangles, (1, 0, 2), (2, 0, n)], 9)
  assert_eq(made, { ..clean, given: clean.given + 2, flat: 2, })
}

///|
test "meshes that are refused" {
  let (points, triangles) = grid(4)
  let n = points.length()
  let line = [p3(0.0, 0.0, 0.0), p3(1.0, 0.0, 0.0), p3(2.0, 0.0, 0.0)]
  debug_inspect(
    why(() => reduce(line, [(0, 1, 2)], 1) |> ignore),
    content="\"none of the triangles has an area\"",
  )
  let tiny = [
    ..points,
    p3(0.0, 0.0, 1.0),
    p3(1.0e-170, 0.0, 1.0),
    p3(0.0, 1.0e-170, 1.0),
  ]
  debug_inspect(
    why(() => reduce(tiny, [..triangles, (n, n + 1, n + 2)], 9) |> ignore),
    content="\"the triangle at (0, 0, 1) is too small to tell which way it faces\"",
  )
  debug_inspect(
    why(() => reduce(points, [(0, 1, 99)], 0) |> ignore),
    content="\"triangle 1 doesn't have three corners\"",
  )
  debug_inspect(
    why(() => reduce(points, triangles, 0, normals=[]) |> ignore),
    content="\"the shading doesn't fit the mesh\"",
  )
  debug_inspect(
    why(() => reduce(points, [(0, 1, 5), (0, 1, 6)], 0) |> ignore),
    content="\"the edge at (0, 0, 0) has two triangles that face opposite ways\"",
  )
  debug_inspect(
    why(() => reduce(points, [(0, 1, 5), (5, 1, 0)], 0) |> ignore),
    content="\"the triangle at (0, 0, 0) is there twice, facing opposite ways\"",
  )
  let fin = [
    p3(0.0, 0.0, 0.0),
    p3(1.0, 0.0, 0.0),
    p3(0.0, 1.0, 0.0),
    p3(0.0, 0.0, 1.0),
    p3(0.0, -1.0, 0.0),
  ]
  debug_inspect(
    why(() => reduce(fin, [(0, 1, 2), (1, 0, 3), (0, 1, 4)], 0) |> ignore),
    content="\"the edge at (0, 0, 0) has 3 triangles\"",
  )
  let nowhere = [p3(0.0 / 0.0, 0.0, 0.0), ..fin[1:]]
  debug_inspect(
    why(() => reduce(nowhere, [(0, 1, 2)], 0) |> ignore),
    content="\"a corner of the mesh isn't anywhere\"",
  )
}

///|
test "a closed mesh faces outward again once triangles went" {
  let points = [..split_points[:4], p3(4.0, 0.0, 0.0)]
  let inward = tris([0, 1, 2, 0, 3, 1, 0, 2, 3, 1, 3, 2, 0, 1, 4])
  let made = reduce(points, inward, 1)
  assert_true(made.closed)
  assert_eq(made.flat, 1)
  assert_eq(made.triangles, inward[:4].to_owned())
  assert_eq(
    made.outward().triangles,
    tris([0, 2, 1, 0, 1, 3, 0, 3, 2, 1, 2, 3]),
  )
  // Without anything gone it stays as it was given.
  let made = reduce(points[:4], inward[:4], 1)
  assert_eq(made.outward(), made)
  // Nothing inside.
  let flat = [..split_points[:3], p3(0.5, 0.5, 0.0)]
  let made = { ..made, points: flat, twice: 1, }
  debug_inspect(
    why(() => made.outward() |> ignore),
    content="\"the mesh encloses nothing, so it can't be told what is inside\"",
  )
}

///|
test "a triangle that holds a closed mesh together is cut out" {
  let open_ = topology(split_points, split_triangles[:5], None)
  assert_false(open_.closed)
  let whole = topology(split_points, split_triangles, None)
  assert_true(whole.closed)
  assert_eq(
    whole.work.triangles,
    tris([0, 2, 4, 0, 4, 3, 4, 1, 3, 0, 3, 2, 1, 2, 3, 2, 1, 4]),
  )
  let made = reduce(split_points, split_triangles, 4)
  assert_true(made.closed)
  assert_eq((made.flat, made.twice), (1, 0))
  close(volume(made.points, made.triangles), 8.0 / 6.0, 1.0e-12)
  // Another one elsewhere just goes.
  let points = [
    ..split_points,
    p3(8.0, 0.0, 0.0),
    p3(9.0, 0.0, 0.0),
    p3(10.0, 0.0, 0.0),
  ]
  let made = reduce(points, [..split_triangles, (5, 6, 7)], 4)
  assert_true(made.closed)
  assert_eq(made.flat, 2)
  assert_false(made.points.contains(points[6]))
  close(volume(made.points, made.triangles), 8.0 / 6.0, 1.0e-12)
}

///|
test "several that hold it together only jointly" {
  let points = [
    p3(0.0, 0.0, 0.0),
    p3(8.0, 0.0, 0.0),
    p3(0.0, 8.0, 0.0),
    p3(0.0, 0.0, 8.0),
    p3(2.0, 0.0, 0.0),
    p3(4.0, 0.0, 0.0),
    p3(16.0, 0.0, 0.0),
    p3(17.0, 0.0, 0.0),
    p3(18.0, 0.0, 0.0),
  ]
  let triangles = tris([
    0, 2, 1, 0, 4, 3, 4, 5, 3, 5, 1, 3, 0, 3, 2, 1, 2, 3, 0, 1, 4, 4, 1, 5, 6, 7,
    8,
  ])
  let whole = topology(points, triangles, None)
  assert_true(whole.closed)
  assert_eq(
    whole.work.triangles[:8].to_owned(),
    tris([
      0, 2, 4, 0, 4, 3, 4, 5, 3, 5, 1, 3, 0, 3, 2, 1, 2, 3, 4, 2, 5, 2, 1, 5,
    ]),
  )
  let made = reduce(points, triangles, 5)
  assert_true(made.closed)
  assert_eq(made.flat, 3)
  close(volume(made.points, made.triangles), 512.0 / 6.0, 1.0e-9)
  // One that waits for the one after it.
  let points = [..split_points, p3(0.5, 0.0, 0.0)]
  let triangles = tris([
    0, 2, 1, 0, 5, 3, 5, 4, 3, 4, 1, 3, 0, 3, 2, 1, 2, 3, 0, 4, 5, 0, 1, 4,
  ])
  let whole = topology(points, triangles, None)
  assert_true(whole.closed)
  assert_eq(
    whole.work.triangles,
    tris([
      0, 2, 5, 0, 5, 3, 5, 4, 3, 4, 1, 3, 0, 3, 2, 1, 2, 3, 2, 4, 5, 2, 1, 4,
    ]),
  )
  let made = reduce(points, triangles, 8)
  assert_true(made.closed)
  assert_eq(made.flat, 2)
  close(volume(made.points, made.triangles), 8.0 / 6.0, 1.0e-12)
  // Two that have only each other on their long sides.
  let triangles = tris([
    0, 4, 3, 4, 1, 3, 1, 5, 2, 5, 0, 2, 0, 3, 2, 1, 2, 3, 0, 1, 4, 1, 0, 5,
  ])
  debug_inspect(
    why(() => reduce(points, triangles, 4) |> ignore),
    content="\"a triangle without an area at (0, 0, 0) holds the mesh together\"",
  )
}

///|
test "in an open mesh, too" {
  let points = [
    p3(0.0, 0.0, 64.0),
    p3(24.0, 24.0, 64.0),
    p3(64.0, 64.0, 64.0),
    p3(48.0, 48.0, 64.0),
    p3(0.0, 64.0, 64.0),
  ]
  // Three beside one triangle hold nothing together.
  let made = reduce(points, tris([0, 1, 2, 0, 3, 1, 0, 2, 4, 1, 3, 2]), 3)
  assert_false(made.closed)
  assert_eq((made.flat, made.triangles.length()), (3, 1))
  close(area(made), 2048.0, 0.0)
  // Two along the middle of a square do.
  let points = [
    p3(0.0, 0.0, 0.0),
    p3(8.0, 0.0, 0.0),
    p3(0.0, 8.0, 0.0),
    p3(0.0, -8.0, 0.0),
    p3(2.0, 0.0, 0.0),
    p3(4.0, 0.0, 0.0),
    p3(8.0, 8.0, 0.0),
    p3(8.0, -8.0, 0.0),
  ]
  let triangles = tris([
    0, 2, 1, 2, 6, 1, 0, 4, 3, 4, 5, 3, 5, 1, 3, 3, 1, 7, 0, 1, 4, 4, 1, 5,
  ])
  let made = reduce(points, triangles, 4)
  assert_false(made.closed)
  assert_eq(made.flat, 2)
  let back = { ..made, triangles: made.triangles.map(t => (t.0, t.2, t.1)), }
  close(area(back), 128.0, 1.0e-12)
}

///|
test "the shading where a triangle is cut" {
  let most = 1.7976931348623157e308
  let down = p3(0.0, 0.0, -1.0)
  let normals : Array[FixedArray[Vec3]] = Array::makei(6, _ => {
    [down, down, down]
  })
  normals[0] = [p3(most, 0.0, 1.0), down, p3(-most, 0.0, 1.0)]
  let whole = topology(split_points, split_triangles, Some(normals))
  assert_true(whole.closed)
  guard whole.work.normals is Some(list) else { fail("no shading") }
  let up = p3(0.0, 0.0, 1.0)
  assert_eq(list[0], [p3(most, 0.0, 1.0), down, up])
  assert_eq(list[5], [down, p3(-most, 0.0, 1.0), up])
}

///|
test "a flat square keeps its border and its area" {
  let (points, triangles) = grid(8)
  let made = reduce(points, triangles, 80)
  assert_true(made.triangles.length() >= 80 && made.triangles.length() < 128)
  assert_true(made.points.length() < points.length())
  assert_eq(area(made), 64.0)
  for p in points {
    if p.x == 0.0 || p.x == 8.0 || p.y == 0.0 || p.y == 8.0 {
      assert_true(made.points.contains(p))
    }
  }
  assert_true(made.off(points, triangles) <= 2.0e-5)
  let tilted = points.map(p => p3(p.x + p.y, p.x - p.y, p.x + 2.0 * p.y))
  let made = reduce(tilted, triangles, 80)
  assert_true(made.triangles.length() < 128)
  for p in made.points {
    assert_true(tilted.contains(p))
  }
  let bent = points.map(p => {
    let wave = 0.001 * ((p.x + p.y).to_int() % 2).to_double()
    p3(p.x, p.y, 0.01 * (p.x * p.x + p.y * p.y) + wave)
  })
  let made = reduce(bent, triangles, 80)
  assert_true(made.triangles.length() >= 80 && made.triangles.length() < 128)
  let off = made.off(bent, triangles)
  assert_true(off > 0.001 && off < 0.1)
}

///|
let fan_points : Array[Vec3] = [
  p3(0.0, 0.0, 0.0),
  p3(2.0, 0.0, 0.0),
  p3(2.0, 2.0, 0.0),
  p3(0.0, 2.0, 0.0),
  p3(1.0, 1.0, 0.0),
]

///|
let fan : Array[Corners] = [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4)]

///|
test "a fan goes, its corners keep their shading" {
  let shade = [
    p3(0.0, 0.0, 1.0),
    p3(0.6, 0.0, 0.8),
    p3(0.0, 0.6, 0.8),
    p3(-0.6, 0.0, 0.8),
    p3(0.0, -0.6, 0.8),
  ]
  let of = (t : Corners) => {
    ([shade[t.0], shade[t.1], shade[t.2]] : FixedArray[Vec3])
  }
  let made = reduce(fan_points, fan, 2, normals=fan.map(of))
  assert_eq(made.triangles.length(), 2)
  assert_eq(made.points, fan_points[:4].to_owned())
  assert_eq(area(made), 4.0)
  assert_eq(made.normals, Some(made.triangles.map(of)))
  // The last step may take one more than asked for.
  assert_eq(reduce(fan_points, fan, 3).triangles.length(), 2)
  let points = [
    ..fan_points,
    p3(4.0, 0.0, 0.0),
    p3(6.0, 0.0, 0.0),
    p3(4.0, 1.0, 0.0),
  ]
  let made = reduce(points, [..fan, (5, 6, 7)], 4)
  assert_eq(made.triangles.length(), 3)
  assert_eq(area(made), 5.0)
  assert_false(made.closed)
}

///|
test "seams of the shading stay" {
  let (points, triangles) = grid(5)
  let normals : Array[FixedArray[Vec3]] = triangles.mapi((i, _) => {
    let n = (k : Int32) => p3((3 * i + k).to_double(), 0.0, 1.0)
    ([n(0), n(1), n(2)] : FixedArray[Vec3])
  })
  let made = reduce(points, triangles, 0, normals~)
  assert_eq(made.triangles, triangles)
  assert_eq(made.normals, Some(normals))
  let up = p3(0.0, 0.0, 1.0)
  let normals : Array[FixedArray[Vec3]] = Array::makei(4, _ => [up, up, up])
  normals[0][1] = p3(0.6, 0.0, 0.8)
  assert_eq(reduce(fan_points, fan, 2, normals~).triangles, fan)
  // Another length is no seam.
  normals[0][1] = up
  normals[0][2] = p3(0.0, 0.0, 2.0)
  assert_eq(reduce(fan_points, fan, 2, normals~).triangles.length(), 2)
}

///|
test "corners within a straight edge go along it" {
  let n = 8
  let (points, triangles) = cube(n)
  let made = reduce(points, triangles, 12)
  assert_true(made.closed)
  assert_true(made.triangles.length() < 12 * (n - 1) + 8 - 2)
  close(volume(made.points, made.triangles), 512.0, 1.0e-9)
  for k in 0..<8 {
    let at = (bit : Int32) => if (k & bit) != 0 { 8.0 } else { 0.0 }
    assert_true(made.points.contains(p3(at(1), at(2), at(4))))
  }
  for p in made.points {
    assert_true([p.x, p.y, p.z].iter().any(x => x == 0.0 || x == 8.0))
  }
  assert_true(made.off(points, triangles) <= 2.0e-5)
}

///|
test "an edge that turns at a corner keeps it" {
  let (sides, rings) = (16, 6)
  let points = []
  for k in 0..<=rings {
    for i in 0..<sides {
      let a = 6.283185307179586 * i.to_double() / 16.0
      points.push(p3(10.0 * @det.cos(a), 10.0 * @det.sin(a), k.to_double()))
    }
  }
  let at = (k : Int32, i : Int32) => k * sides + i % sides
  let triangles = []
  for k in 0..<rings {
    for i in 0..<sides {
      triangles.push((at(k, i), at(k, i + 1), at(k + 1, i + 1)))
      triangles.push((at(k, i), at(k + 1, i + 1), at(k + 1, i)))
    }
  }
  let bottom = points.length()
  points.push(p3(0.0, 0.0, 0.0))
  points.push(p3(0.0, 0.0, 6.0))
  for i in 0..<sides {
    triangles.push((bottom, at(0, i + 1), at(0, i)))
    triangles.push((bottom + 1, at(rings, i), at(rings, i + 1)))
  }
  let made = reduce(points, triangles, 4)
  assert_true(made.triangles.length() < triangles.length())
  for i in 0..<sides {
    assert_true(made.points.contains(points[at(0, i)]))
    assert_true(made.points.contains(points[at(rings, i)]))
  }
  close(volume(made.points, made.triangles), volume(points, triangles), 1.0e-9)
}

///|
test "a cube with a sealed crack stays closed" {
  let (points, triangles) = cube(4)
  let (a, b, c) = triangles[0]
  let m = points.length()
  points.push((points[a] + points[b]).scale(0.5))
  let triangles = [..triangles[1:], (a, m, c), (m, b, c), (a, b, m)]
  let made = reduce(points, triangles, 97)
  assert_true(made.closed)
  assert_eq((made.given, made.flat), (194, 1))
  assert_true(made.triangles.length() < 194)
  close(volume(made.points, made.triangles), 64.0, 1.0e-9)
}

///|
test "triangles given twice go first" {
  let (points, triangles) = cube(1)
  let made = reduce(points, [..triangles, triangles[11]], 6)
  assert_eq((made.given, made.twice, made.triangles), (13, 1, triangles))
  let corners = [p3(0.0, 0.0, 0.0), p3(2.0, 0.0, 0.0), p3(0.0, 2.0, 0.0)]
  let shade = [p3(0.0, 0.0, 1.0), p3(1.0, 0.0, 1.0), p3(0.0, 1.0, 1.0)]
  let of = (t : Corners) => {
    ([shade[t.0], shade[t.1], shade[t.2]] : FixedArray[Vec3])
  }
  let three = tris([2, 0, 1, 0, 1, 2, 1, 2, 0])
  let made = reduce(corners, three, 3, normals=three.map(of))
  assert_eq(made.triangles, [(2, 0, 1)])
  assert_eq(made.normals, Some([of((2, 0, 1))]))
  let up = p3(0.0, 0.0, 1.0)
  let normals : Array[FixedArray[Vec3]] = [
    [up, up, up],
    [p3(1.0, 0.0, 1.0), up, up],
  ]
  debug_inspect(
    why(() => reduce(corners, three[1:], 1, normals~) |> ignore),
    content="\"the triangle at (0, 0, 0) is there twice, shaded in two ways\"",
  )
  // What is left is as if it had never been there.
  let (points, triangles) = grid(2)
  let clean = reduce(points, triangles, 4)
  assert_true(clean.triangles.length() < 8)
  let made = reduce(points, [..triangles, triangles[0]], 4)
  assert_eq(made, { ..clean, given: 9, twice: 1, })
  // Corners in one place with numbers of their own aren't one corner.
  let made = reduce([..corners, ..corners], [(0, 1, 2), (3, 4, 5)], 1)
  assert_eq(made.triangles.length(), 2)
}

///|
test "what stays where it is" {
  let triangles = tris([
    0, 1, 4, 0, 4, 3, 1, 2, 5, 1, 5, 4, 3, 4, 7, 3, 7, 6, 4, 5, 8, 4, 8, 7,
  ])
  let points = Array::makei(9, i => {
    p3((i % 3).to_double(), (i / 3).to_double(), 0.0)
  })
  let found = topology(points, triangles, None)
  assert_eq(found.fixed, FixedArray::makei(9, i => i != 4))
  for y in 0..<3 {
    points[3 * y + 2] = p3(2.0, y.to_double(), 1.0)
  }
  let found = topology(points, triangles, None)
  assert_eq(found.fixed, FixedArray::makei(9, i => i != 4))
  assert_eq((found.before[4], found.after[4]), (1, 7))
  let up = p3(0.0, 0.0, 1.0)
  assert_true(same_way(up, p3(0.0, 0.0, 2.0)))
  assert_false(same_way(up, p3(0.0, 0.0, -1.0)))
  assert_false(same_way(p3(0.0, 0.0, 0.0), p3(0.0, 0.0, 0.0)))
  assert_false(same_way(p3(0.0 / 0.0, 0.0, 1.0), up))
}

///|
test "the signs are exact" {
  let mut state = 0x123456789abcdef0UL
  let next = () => {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    (state >> 32).to_int().to_double() / 1.0e8
  }
  let point = () => {
    let x = next()
    let y = next()
    p3(x, y, next())
  }
  for _ in 0..<500 {
    let (a, b, c, d) = (point(), point(), point(), point())
    for axis in 0..<3 {
      assert_eq(turn(a, b, c, axis), exact_turn(a, b, c, axis))
    }
    assert_eq(side(a, b, c, d), exact_side(a, b, c, d))
  }
  // Corners as files have them, many of them in one plane or line.
  let coarse = () => {
    let x = (next() * 0.3).round() / 8.0
    let y = (next() * 0.3).round() / 8.0
    p3(x + 1000.0, y, (x + 2.0 * y) * 0.5 + (next() * 0.04).round() / 1024.0)
  }
  let mut told = 0
  let mut none = 0
  for _ in 0..<3000 {
    let (a, b, c, d) = (coarse(), coarse(), coarse(), coarse())
    let want = exact_side(a, b, c, d)
    assert_eq(side(a, b, c, d), want)
    assert_eq(whole_side(a, b, c, d), want)
    if want == 0 {
      none += 1
    }
    for axis in 0..<3 {
      assert_eq(turn(a, b, c, axis), exact_turn(a, b, c, axis))
    }
    let (a, b, c, d) = (point(), point(), point(), point())
    let got = whole_side(a, b, c, d)
    if got != 2 {
      told += 1
      assert_eq(got, exact_side(a, b, c, d))
    }
  }
  assert_true(none > 50 && none < 2950)
  assert_true(told < 3000)
  let a = p3(0.0, 0.0, 0.0)
  let b = p3(1.0, 1.0, 0.0)
  let c = p3(2.0, 2.0 + 4.440892098500626e-16, 0.0)
  assert_eq(turn(a, b, c, 2), 1)
  assert_eq(turn(a, b, p3(2.0, 2.0, 0.0), 2), 0)
  assert_eq(side(a, b, c, p3(1.0, 1.0, 2.220446049250313e-16)), 1)
  assert_eq(side(a, b, c, p3(3.0, 3.0, 0.0)), 0)
  assert_eq(filtered(0.0, 0.0, 1.0e-14), 0)
  assert_eq(filtered(0.0, 2.0, 1.0e-14), 2)
}

///|
fn tri(ids : FixedArray[Int32], at : FixedArray[Vec3]) -> Tri {
  { ids, at, seen: -1, }
}

///|
test "which triangles cross" {
  let a = tri([0, 1, 2], [
    p3(0.0, 0.0, 0.0),
    p3(2.0, 0.0, 0.0),
    p3(0.0, 2.0, 0.0),
  ])
  let check = (ids : FixedArray[Int32], at : FixedArray[Vec3], want : Bool) => {
    assert_eq(conflicts(a, tri(ids, at)), want)
    assert_eq(conflicts(tri(ids, at), a), want)
  }
  let (o, x) = (a.at[0], a.at[1])
  // Along a common edge.
  check([1, 0, 3], [x, o, p3(0.0, -2.0, 0.0)], false)
  check([1, 0, 3], [x, o, p3(1.0, 1.0, 0.0)], true)
  check([1, 0, 3], [x, o, p3(0.0, 0.0, 1.0)], false)
  check([0, 1, 3], [o, x, p3(1.0, 0.0, 0.0)], true)
  // The same number in two places.
  check([0, 1, 3], [o, p3(2.1, 0.0, 0.0), p3(0.0, -1.0, 0.0)], true)
  // At a common corner.
  check([0, 3, 4], [o, p3(-1.0, 0.0, 0.0), p3(0.0, -1.0, 0.0)], false)
  // Apart, or not.
  let far : FixedArray[Int32] = [3, 4, 5]
  let flat = (x0 : Double, y0 : Double, z : Double, s : Double) => {
    ([p3(x0, y0, z), p3(x0 + s, y0, z), p3(x0, y0 + s, z)] : FixedArray[Vec3])
  }
  check(far, flat(0.25, 0.25, 0.0, 0.25), true)
  check(far, flat(3.0, 0.0, 0.0, 1.0), false)
  check(far, flat(0.0, 0.0, 0.1, 2.0), false)
  check(far, flat(0.2, 0.2, 1.0e-8, 0.8), false)
  check(
    far,
    [p3(0.2, 0.2, -1.0e-8), p3(1.0, 0.2, 1.0e-8), p3(0.2, 1.0, 1.0e-8)],
    true,
  )
  check(far, [p3(0.5, 0.5, -1.0), p3(0.5, 0.5, 1.0), p3(1.0, 0.5, 1.0)], true)
  check(far, [o, p3(-1.0, 0.0, 0.0), p3(0.0, -1.0, 0.0)], true)
  check(far, [o, o, o], true)
}

///|
test "how bad a point is for a plane" {
  let zero = no_quadric()
  let of = (a : Vec3, b : Vec3, c : Vec3) => {
    guard quadric(a, b, c) is Some(q) else { fail("none") }
    q
  }
  let q = of(p3(0.0, 0.0, 2.0), p3(3.0, 0.0, 2.0), p3(0.0, 2.0, 2.0))
  assert_eq(cost_at(q, zero, p3(1.0, 1.0, 2.0)), 0.0)
  assert_eq(cost_at(q, zero, p3(1.0, 1.0, 6.0)), 48.0)
  assert_eq(cost_at(q, q, p3(1.0, 1.0, 6.0)), 96.0)
  let line = (y : Double) => {
    quadric(p3(0.0, 0.0, 0.0), p3(1.0, 0.0, 0.0), p3(2.0, y, 0.0)) is None
  }
  assert_true(line(0.0))
  assert_true(line(0.0 / 0.0))
  assert_true(cost_at(q, q, p3(1.0 / 0.0, 0.0, 0.0)) < 0.0)
}

///|
test "how far two meshes are apart" {
  // A tent over a square, against the square.
  let tent = fan_points.copy()
  tent[4] = p3(1.0, 1.0, 0.5)
  let flat : Reduced = {
    points: fan_points,
    triangles: [(0, 1, 2), (0, 2, 3)],
    normals: None,
    given: 2,
    twice: 0,
    flat: 0,
    closed: false,
    stopped: false,
  }
  let off = flat.off(tent, fan)
  assert_true(off >= 0.5 && off <= 0.506)
  // The farthest point is within a triangle: the middle of the square is under the crease.
  let crease = [(0, 1, 3), (1, 2, 3)]
  let points = fan_points[:4].to_owned()
  points[1] = p3(2.0, 0.0, 1.0)
  points[3] = p3(0.0, 2.0, 1.0)
  let off = { ..flat, points, }.off(points, crease)
  // The middle is 1 below a slope of (1/2, 1/2).
  assert_true(off >= 0.8164 && off <= 0.8247)
}

///|
test "corners in one place get one number" {
  let (points, triangles) = cube(3)
  let loose = triangles
    .iter()
    .flat_map(t => [points[t.0], points[t.1], points[t.2]].iter())
    .to_array()
  let (some, all) = weld(triangles.length(), i => loose[i])
  assert_eq(some.length(), points.length())
  for i, t in all {
    assert_eq(
      [some[t.0], some[t.1], some[t.2]],
      loose[3 * i:3 * i + 3].to_owned(),
    )
  }
  let (one, _) = weld(1, i => p3(if i == 1 { -0.0 } else { 0.0 }, 0.0, 0.0))
  assert_eq(one.length(), 1)
}
