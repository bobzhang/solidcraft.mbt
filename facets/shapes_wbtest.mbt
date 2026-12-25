// The meshes and the numbers wanted are those of the tests of solidcore-meshfit's
// mesh_reconstruction/tests.rs for straight parts and cylinders.

///|
fn v2(x : Double, y : Double) -> Vec2 {
  @values.vec2(x, y)
}

///|
fn empty() -> Mesh {
  { points: [], triangles: [], }
}

///|
/// The area within some outlines, each point of it placed by `place`.
fn patch(
  mesh : Mesh,
  outlines : Array[Array[Vec2]],
  place : (Vec2) -> Vec3,
) -> Unit raise {
  let corners = []
  let ids = []
  for outline in outlines {
    let n = corners.length()
    corners.append(outline)
    ids.push(Array::makei(outline.length(), i => n + i))
  }
  guard filled(corners, ids) is Some(triangles) else { fail("not filled") }
  let n = mesh.points.length()
  for p in corners {
    mesh.points.push(place(p))
  }
  for t in triangles {
    mesh.triangles.push((n + t.0, n + t.1, n + t.2))
  }
}

///|
fn walls(mesh : Mesh, outline : Array[Vec2], hi : Double, open_ : Bool) -> Unit {
  let n = mesh.points.length()
  for p in outline {
    mesh.points.push(p3(p.x, p.y, 0.0))
    mesh.points.push(p3(p.x, p.y, hi))
  }
  let m = outline.length()
  for i in 0..<m {
    let k = (i + 1) % m
    if open_ && outline[i].y == 0.0 && outline[k].y == 0.0 {
      continue
    }
    let (a, b) = (n + 2 * i, n + 2 * k)
    mesh.triangles.push((a, b, b + 1))
    mesh.triangles.push((a, b + 1, a + 1))
  }
}

///|
fn straight(outlines : Array[Array[Vec2]], height : Double) -> Mesh raise {
  let mesh = empty()
  patch(mesh, outlines, p => p3(p.x, p.y, 0.0))
  patch(mesh, outlines, p => p3(p.x, p.y, height))
  for outline in outlines {
    walls(mesh, outline, height, false)
  }
  mesh
}

///|
fn rectangle(x : Double, y : Double, w : Double, d : Double) -> Array[Vec2] {
  [v2(x, y), v2(x + w, y), v2(x + w, y + d), v2(x, y + d)]
}

///|
fn ring(
  center : Vec2,
  radius : Double,
  count : Int32,
  phase : Double,
) -> Array[Vec2] {
  Array::makei(count, i => {
    let angle = (i.to_double() + phase) * 2.0 * PI / count.to_double()
    center + v2(@det.cos(angle), @det.sin(angle)).scale(radius)
  })
}

///|
fn single(p : Vec3) -> Vec3 {
  let f = (x : Double) => Float::from_double(x).to_double()
  p3(f(p.x), f(p.y), f(p.z))
}

///|
/// The mesh turned and moved, its corners as an STL file keeps them if `rough`.
fn placed(mesh : Mesh, angle : Double, by : Vec3, rough : Bool) -> Mesh {
  let n = p3(1.0, 2.0, 3.0).scale(1.0 / 14.0.sqrt())
  let (c, s) = (@det.cos(angle), @det.sin(angle))
  let points = mesh.points.map(p => {
    let q = p.scale(c) +
      n.cross(p).scale(s) +
      n.scale(n.dot(p) * (1.0 - c)) +
      by
    if rough {
      single(q)
    } else {
      q
    }
  })
  { points, triangles: mesh.triangles, }
}

///|
/// The solid of a mesh with this many cylinders, enclosing `volume`.
fn rounded(
  mesh : Mesh,
  cylinders : Int32,
  volume : Double,
  by : Double,
) -> Faceted raise {
  let found = solid(mesh.points, mesh.triangles, 0.05)
  assert_eq(found.round, cylinders)
  close(found.volume, volume, by)
  close(@tess.measure(found.body).volume, volume, by.fmax(1.0e-3))
  found
}

///|
fn notch() -> Array[Vec2] {
  let points = [v2(0.0, 0.0), v2(20.0, 0.0), v2(20.0, 12.0)]
  for i in 0..<=48 {
    let angle = -i.to_double() * PI / 48.0
    points.push(v2(10.0 + 4.0 * @det.cos(angle), 12.0 + 4.0 * @det.sin(angle)))
  }
  points.push(v2(0.0, 12.0))
  points
}

///|
/// Round steps, each layer's corners at angles of their own.
fn stepped(layers : Array[(Double, Double, Double)]) -> Mesh {
  let n = 96
  let mesh = empty()
  for layer in layers {
    for p in ring(v2(0.0, 0.0), layer.0, n, layer.2) {
      mesh.points.push(single(p3(p.x, p.y, layer.1)))
    }
  }
  for k in 0..<(layers.length() - 1) {
    for i in 0..<n {
      let (a, b) = (k * n + i, k * n + (i + 1) % n)
      mesh.triangles.push((a, b, b + n))
      mesh.triangles.push((a, b + n, a + n))
    }
  }
  let top = layers.length() - 1
  let middle = mesh.points.length()
  mesh.points.push(p3(0.0, 0.0, layers[0].1))
  mesh.points.push(p3(0.0, 0.0, layers[top].1))
  for i in 0..<n {
    let k = (i + 1) % n
    mesh.triangles.push((middle, k, i))
    mesh.triangles.push((middle + 1, top * n + i, top * n + k))
  }
  mesh
}

///|
fn two_steps() -> Mesh {
  stepped([(12.0, 0.0, 0.0), (12.0, 4.0, 0.3), (8.0, 4.0, 0.7), (8.0, 9.0, 0.1)])
}

///|
test "a hole in a plate is a cylinder, whichever way the mesh lies" {
  let outer = [
    v2(0.0, 0.0),
    v2(40.0, 0.0),
    v2(40.0, 20.0),
    v2(20.0, 20.0),
    v2(20.0, 30.0),
    v2(0.0, 30.0),
  ]
  let mesh = straight([outer, ring(v2(10.0, 10.0), 4.0, 96, 0.0)], 15.0)
  let moved = placed(mesh, 0.73, p3(31.0, -17.0, 9.0), false)
  let found = rounded(moved, 1, (1000.0 - PI * 16.0) * 15.0, 1.0e-6)
  assert_eq(found.body.faces.length(), 9)
  debug_inspect(found.said(), content="\"8 flat faces and 1 cylinder.\"")
}

///|
test "both ends may divide a hole and the sides their own way" {
  let corners = [
    v2(0.0, 0.0),
    v2(40.0, 0.0),
    v2(40.0, 20.0),
    v2(20.0, 20.0),
    v2(20.0, 30.0),
    v2(0.0, 30.0),
  ]
  let divided = (counts : Array[Int32]) => {
    let out = []
    for edge, n in counts {
      let (a, b) = (corners[edge], corners[(edge + 1) % 6])
      for i in 0..<n {
        let t = i.to_double() / n.to_double()
        out.push((a + (b - a).scale(t), (edge.to_double() + t) / 6.0))
      }
    }
    out
  }
  let circle = (n : Int32) => {
    ring(v2(10.0, 10.0), 4.0, n, 0.0).mapi((i, p) => {
      (p, i.to_double() / n.to_double())
    })
  }
  let (low, high) = (divided([11, 2, 3, 2, 2, 10]), divided([7, 2, 2, 2, 4, 7]))
  let (low_hole, high_hole) = (circle(64), circle(68))
  let mesh = empty()
  let only = (l : Array[(Vec2, Double)]) => l.map(p => p.0)
  patch(mesh, [only(low), only(low_hole)], p => p3(p.x, p.y, 0.0))
  patch(mesh, [only(high), only(high_hole)], p => p3(p.x, p.y, 15.0))
  for pair in [(low, high), (low_hole, high_hole)] {
    let (low, high) = pair
    let n = mesh.points.length()
    for p in low {
      mesh.points.push(p3(p.0.x, p.0.y, 0.0))
    }
    for p in high {
      mesh.points.push(p3(p.0.x, p.0.y, 15.0))
    }
    let (l, h) = (low.length(), high.length())
    let mut i = 0
    let mut j = 0
    while i < l || j < h {
      let next = (list : Array[(Vec2, Double)], k : Int32) => {
        if k >= list.length() {
          1.0 / 0.0
        } else if k + 1 == list.length() {
          1.0
        } else {
          list[k + 1].1
        }
      }
      let (a, b) = (n + i % l, n + l + j % h)
      if next(low, i) <= next(high, j) {
        i += 1
        mesh.triangles.push((a, n + i % l, b))
      } else {
        j += 1
        mesh.triangles.push((a, n + l + j % h, b))
      }
    }
  }
  let found = rounded(mesh, 1, (1000.0 - 16.0 * PI) * 15.0, 1.0e-6)
  assert_eq(found.body.faces.length(), 9)
}

///|
fn one_circle(found : Loop2, radius : Double) -> Unit raise {
  guard circle_of(found) is Some((c, r)) else { fail("not one circle") }
  close(c.len(), 0.0, 1.0e-9)
  close(r, radius, 1.0e-9)
}

///|
test "a coarse polygon is no circle" {
  let centre = v2(0.0, 0.0)
  assert_eq(fit_loop(ring(centre, 10.0, 6, 0.0), 1.0, 1.0e-6).segs.length(), 6)
  let points = ring(centre, 10.0, 16, 0.0)
  assert_eq(fit_loop(points, 0.001, 1.0e-6).segs.length(), 16)
  one_circle(fit_loop(points, 0.2, 1.0e-6), 10.0)
}

///|
test "a circle that would go through a near wall isn't fitted" {
  let outer = rectangle(-1.0, -1.0, 2.0, 2.0)
  let hole = ring(v2(0.0, 0.0), 1.02, 12, 0.5)
  let fitted = fit_loop(hole, 0.05, 1.0e-6)
  one_circle(fitted, 1.02)
  assert_true(apart([Loop2::polygon(outer), Loop2::polygon(hole)], 1.0e-6))
  assert_false(apart([Loop2::polygon(outer), fitted], 1.0e-6))
  let volume = (4.0 - 6.0 * 1.02 * 1.02 * @det.sin(PI / 6.0)) * 3.0
  made(straight([outer, hole], 3.0), 18, volume) |> ignore
}

///|
test "a notch keeps one round wall" {
  let found = rounded(
    straight([notch()], 5.0),
    1,
    (240.0 - 8.0 * PI) * 5.0,
    0.01,
  )
  assert_eq(found.body.faces.length(), 8)
}

///|
test "notched ribs across a plate" {
  let source = empty()
  let plate = rectangle(0.0, 0.0, 40.0, 28.0)
  patch(source, [plate], p => p3(p.x, p.y, 0.0))
  patch(
    source,
    [plate, rectangle(4.0, 4.0, 20.0, 4.0), rectangle(4.0, 20.0, 20.0, 4.0)],
    p => p3(p.x, p.y, 3.0),
  )
  walls(source, plate, 3.0, false)
  for y in [4.0, 20.0] {
    let rib = empty()
    patch(rib, [notch()], p => p3(p.x, p.y, 0.0))
    patch(rib, [notch()], p => p3(p.x, p.y, 4.0))
    walls(rib, notch(), 4.0, true)
    let n = source.points.length()
    for p in rib.points {
      source.points.push(p3(4.0 + p.x, y + p.z, 3.0 + p.y))
    }
    for t in rib.triangles {
      source.triangles.push((n + t.0, n + t.1, n + t.2))
    }
  }
  let volume = 3360.0 + 8.0 * (240.0 - 8.0 * PI)
  rounded(source, 2, volume, 0.1) |> ignore
  let moved = placed(source, 0.4, p3(11.0, -7.0, 5.0), true)
  rounded(moved, 2, volume, 0.1) |> ignore
}

///|
test "steps whose corners don't match are cylinders" {
  let found = rounded(two_steps(), 2, 896.0 * PI, 0.03)
  assert_true(found.body.faces.length() < 16)
  let moved = placed(two_steps(), 0.43, p3(13.0, -9.0, 7.0), true)
  rounded(moved, 2, 896.0 * PI, 0.03) |> ignore
}

///|
test "three steps cut one after another" {
  let mesh = stepped([
    (12.0, 0.0, 0.0),
    (12.0, 4.0, 0.3),
    (10.0, 4.0, 0.7),
    (10.0, 7.0, 0.1),
    (8.0, 7.0, 0.8),
    (8.0, 10.0, 0.2),
  ])
  let moved = placed(mesh, 0.43, p3(13.0, -9.0, 7.0), true)
  let found = rounded(moved, 3, 1068.0 * PI, 0.04)
  assert_true(found.body.faces.length() < 24)
}

///|
test "a corner knocked out of its circle keeps the facets" {
  let mesh = two_steps()
  let p = mesh.points[0]
  mesh.points[0] = p3(p.x + 0.4, p.y, p.z)
  let found = solid(mesh.points, mesh.triangles, 0.05)
  assert_eq(found.round, 0)
  close(found.volume, weld(mesh.points, mesh.triangles, 0.05).volume(), 1.0e-5)
}

///|
test "too many corners or holes for arcs keep the facets" {
  let up = p3(0.0, 0.0, 1.0)
  let mesh = straight([ring(v2(0.0, 0.0), 10.0, MAX_BOUNDARY + 1, 0.0)], 3.0)
  assert_true(
    weld(mesh.points, mesh.triangles, 0.05).extrusion(up, 0.05) is None,
  )
  let plate = (rows : Int32) => {
    let side = rows.to_double() * 4.0 + 2.0
    let outlines = [rectangle(0.0, 0.0, side, side)]
    for r in 0..<rows {
      for c in 0..<rows {
        outlines.push(
          rectangle(
            c.to_double() * 4.0 + 2.0,
            r.to_double() * 4.0 + 2.0,
            2.0,
            2.0,
          ),
        )
      }
    }
    let mesh = straight(outlines, 3.0)
    weld(mesh.points, mesh.triangles, 0.05)
  }
  guard plate(7).extrusion(up, 0.05) is Some((_, volume)) else {
    fail("no extrusion")
  }
  close(volume, (900.0 - 196.0) * 3.0, 1.0e-6)
  assert_true(plate(8).extrusion(up, 0.05) is None)
}

///|
test "a cap is filled about its holes" {
  let corners = [
    ..rectangle(0.0, 0.0, 10.0, 10.0),
    ..rectangle(3.0, 3.0, 4.0, 4.0),
  ]
  guard filled(corners, [[0, 1, 2, 3], [4, 5, 6, 7]]) is Some(triangles) else {
    fail("not filled")
  }
  assert_eq(triangles.length(), 8)
  let mut area = 0.0
  let uses : Map[Int64, Int32] = Map([])
  for t in triangles {
    let twice = turn(corners[t.0], corners[t.1], corners[t.2])
    assert_true(twice > 0.0)
    area += twice / 2.0
    for s in sides(t) {
      let e = edge(s.0, s.1)
      uses[e] = uses.get_or_default(e, 0) + 1
    }
  }
  close(area, 84.0, 1.0e-12)
  for first in [0, 4] {
    for i in 0..<4 {
      assert_eq(uses.get(edge(first + i, first + (i + 1) % 4)), Some(1))
    }
  }
}

///|
test "an axis keeps to the cuts that it all but runs along" {
  let x = p3(1.0, 0.0, 0.0)
  let z = p3(0.0, 0.0, 1.0)
  let way = (axis : Vec3, cuts : Array[Vec3]) => {
    guard along_cuts(axis, cuts, 10.0, 1.0e-6) is Some(way) else {
      fail("no way")
    }
    way
  }
  for sign in [-1.0, 1.0] {
    guard unit(z.scale(sign) + x.scale(1.0e-8)) is Some(noisy) else {
      fail("no direction")
    }
    for first in [z, -z] {
      close((way(x, [first, noisy]) - x).len(), 0.0, 1.0e-14)
      close((way(noisy, [first]) - z.scale(sign)).len(), 0.0, 1.0e-14)
    }
  }
  guard unit(x + z) is Some(oblique) else { fail("no direction") }
  close((way(oblique, [z]) - oblique).len(), 0.0, 1.0e-14)
}

///|
/// A block 60 long bored along x with radius 5 and along y with radius 4, the bores' axes meeting
/// if `crossing`.
fn bored(crossing : Bool, depth : Double, height : Double) -> Mesh raise {
  let mesh = empty()
  let (x_z, y_z) = if crossing {
    (height / 2.0, height / 2.0)
  } else {
    (8.0, 22.0)
  }
  let on = (angle : Double, x : Double) => {
    p3(x, depth / 2.0 + 5.0 * @det.cos(angle), x_z + 5.0 * @det.sin(angle))
  }
  // Each angle round the bore, with half the length of the opening there; below 0 for none.
  let angles = Array::makei(193, i => {
    let angle = i.to_double() * 2.0 * PI / 192.0
    let off = 5.0 * @det.sin(angle)
    (
      angle,
      if crossing && off.abs() < 4.0 {
        (16.0 - off * off).sqrt()
      } else {
        -1.0
      },
    )
  })
  if crossing {
    let tip = @det.asin(0.8)
    for angle in [tip, PI - tip, PI + tip, 2.0 * PI - tip] {
      angles.push((angle, 0.0))
    }
    angles.sort_by((a, b) => a.0.compare(b.0))
  }
  for i in 1..<angles.length() {
    let ((a, wa), (b, wb)) = (angles[i - 1], angles[i])
    let strips = if wa >= 0.0 && wb >= 0.0 {
      [
        [(a, 0.0), (b, 0.0), (b, 30.0 - wb), (a, 30.0 - wa)],
        [(a, 30.0 + wa), (b, 30.0 + wb), (b, 60.0), (a, 60.0)],
      ]
    } else {
      let strip = [(a, 0.0), (b, 0.0)]
      if wb >= 0.0 {
        strip.push((b, 30.0))
      }
      strip.push((b, 60.0))
      strip.push((a, 60.0))
      if wa >= 0.0 {
        strip.push((a, 30.0))
      }
      [strip]
    }
    for strip in strips {
      patch(mesh, [strip.map(p => v2(p.0 * 5.0, p.1))], p => on(p.x / 5.0, p.y))
    }
  }
  let round = angles[1:].to_owned()
  for x in [0.0, 60.0] {
    let hole = round.map(a => {
      let p = on(a.0, x)
      v2(p.y, p.z)
    })
    patch(mesh, [rectangle(0.0, 0.0, depth, height), hole], p => p3(x, p.x, p.y))
  }
  let tubes = []
  if crossing {
    for side in [(0.0, depth), (PI, 0.0)] {
      let opening = []
      for a in round {
        let turn = round_turn(a.0 - side.0 + PI) - PI
        if a.1 >= 0.0 && turn.abs() < PI / 2.0 {
          opening.push((turn, a.0, a.1))
        }
      }
      opening.sort_by((a, b) => a.0.compare(b.0))
      let rim = opening.map(o => on(o.1, 30.0 - o.2))
      for o in opening.rev() {
        if o.2 > 0.0 {
          rim.push(on(o.1, 30.0 + o.2))
        }
      }
      tubes.push((rim, [side.1]))
    }
  } else {
    let rim = ring(v2(30.0, y_z), 4.0, 96, 0.0).map(p => p3(p.x, 0.0, p.y))
    tubes.push((rim, [depth, 0.0]))
  }
  for tube in tubes {
    let (rim, ends) = tube
    let n = mesh.points.length()
    let m = rim.length()
    mesh.points.append(rim)
    mesh.points.append(rim.map(p => p3(p.x, ends[0], p.z)))
    for i in 0..<m {
      let k = (i + 1) % m
      mesh.triangles.push((n + i, n + k, n + m + k))
      mesh.triangles.push((n + i, n + m + k, n + m + i))
    }
    for y in ends {
      patch(
        mesh,
        [rectangle(0.0, 0.0, 60.0, height), rim.map(p => v2(p.x, p.z))],
        p => p3(p.x, y, p.y),
      )
    }
  }
  for z in [0.0, height] {
    patch(mesh, [rectangle(0.0, 0.0, 60.0, depth)], p => p3(p.x, p.y, z))
  }
  mesh
}

///|
/// What two round bores that cross at right angles have in common.
fn common(big : Double, small : Double) -> Double {
  let h = PI / 4000.0
  let mut sum = 0.0
  for i in 0..<=2000 {
    let u = i.to_double() * h
    let (s, c) = (small * @det.sin(u), small * @det.cos(u))
    let weight = if i == 0 || i == 2000 {
      1.0
    } else if i % 2 == 1 {
      4.0
    } else {
      2.0
    }
    sum += weight * c * c * (big * big - s * s).sqrt()
  }
  8.0 * sum * h / 3.0
}

///|
fn roughly(mesh : Mesh) -> Mesh {
  { points: mesh.points.map(single), triangles: mesh.triangles, }
}

///|
/// How far the volume of the bored block may be off with the corners of an STL file: three times
/// their own error over all its area.
let rough_volume : Double = 3.0 *
  3.0.sqrt() *
  60.0 *
  5.9604644775390625e-8 *
  (2.0 * 5400.0 + PI * 920.0)

///|
fn all_of(found : Faceted, want : (Int32, Int32, Int32)) -> Unit raise {
  let { faces, edges, vertices, .. } = found.body
  assert_eq((faces.length(), edges.length(), vertices.length()), want)
}

///|
test "a block bored along two axes" {
  let block = 72000.0 - PI * 25.0 * 60.0 - PI * 16.0 * 40.0
  all_of(rounded(bored(false, 40.0, 30.0), 2, block, 1.0e-6), (8, 18, 12))
  let mesh = bored(true, 40.0, 30.0)
  let volume = block + common(5.0, 4.0)
  all_of(rounded(mesh, 3, volume, 1.0e-6), (9, 21, 14))
  all_of(rounded(roughly(mesh), 3, volume, rough_volume), (9, 21, 14))
}

///|
test "bores along two axes whose seams meet" {
  let mesh = bored(true, 30.0, 40.0)
  let mesh = {
    points: mesh.points.map(p => p3(p.x, p.z, p.y)),
    triangles: mesh.triangles,
  }
  let volume = 72000.0 - PI * 25.0 * 60.0 - PI * 16.0 * 30.0 + common(5.0, 4.0)
  all_of(rounded(mesh, 3, volume, 1.0e-6), (9, 23, 15))
  all_of(rounded(roughly(mesh), 3, volume, rough_volume), (9, 23, 15))
}

///|
test "a groove across a bored block keeps the facets" {
  let groove = [v2(21.0, 30.0)]
  for i in 0..<=32 {
    let angle = -PI * i.to_double() / 32.0
    groove.push(v2(20.0 + @det.cos(angle), 29.0 + @det.sin(angle)))
  }
  groove.push(v2(19.0, 30.0))
  let section = [
    v2(0.0, 0.0),
    v2(40.0, 0.0),
    v2(40.0, 30.0),
    ..groove,
    v2(0.0, 30.0),
  ]
  let mesh = empty()
  for x in [0.0, 60.0] {
    patch(mesh, [section], p => p3(x, p.x, p.y))
  }
  for i in 1..<groove.length() {
    let (a, b) = (groove[i - 1], groove[i])
    let n = mesh.points.length()
    for p in [(a, 0.0), (b, 0.0), (b, 60.0), (a, 60.0)] {
      mesh.points.push(p3(p.1, p.0.x, p.0.y))
    }
    mesh.triangles.push((n, n + 1, n + 2))
    mesh.triangles.push((n, n + 2, n + 3))
  }
  for y in [0.0, 21.0] {
    patch(mesh, [rectangle(0.0, y, 60.0, 19.0)], p => p3(p.x, p.y, 30.0))
  }
  patch(mesh, [rectangle(0.0, 0.0, 60.0, 40.0)], p => p3(p.x, p.y, 0.0))
  let rim = ring(v2(30.0, 15.0), 4.0, 96, 0.0)
  let n = mesh.points.length()
  for y in [0.0, 40.0] {
    for p in rim {
      mesh.points.push(p3(p.x, y, p.y))
    }
  }
  for i in 0..<96 {
    let k = (i + 1) % 96
    mesh.triangles.push((n + i, n + k, n + 96 + k))
    mesh.triangles.push((n + i, n + 96 + k, n + 96 + i))
  }
  for y in [0.0, 40.0] {
    patch(mesh, [rectangle(0.0, 0.0, 60.0, 30.0), rim], p => p3(p.x, y, p.y))
  }
  let whole = weld(mesh.points, mesh.triangles, 0.05)
  for axis in [p3(1.0, 0.0, 0.0), p3(0.0, 1.0, 0.0)] {
    assert_true(whole.prism(axis, 0.05, walls=false) is Some(_))
  }
  assert_true(whole.crossed(0.05) is None)
  let found = solid(mesh.points, mesh.triangles, 0.05)
  assert_eq(found.round, 0)
  close(found.volume, whole.volume(), 1.0e-4)
}

///|
test "outlines that turn one way once" {
  let turns = (points : Array[Vec2]) => convex(Loop2::polygon(points), 1.0e-9)
  let square = rectangle(0.0, 0.0, 2.0, 2.0)
  assert_true(turns(square))
  assert_true(turns(square.rev()))
  let (a, b, c, d) = (square[0], square[1], square[2], square[3])
  assert_false(turns([a, b, v2(2.0, 1.0), v2(1.0, 1.0), v2(1.0, 2.0), d]))
  assert_false(turns([a, b, v2(3.0, 0.0), b, c, d]))
  assert_false(
    turns(
      Array::makei(5, i => {
        let angle = i.to_double() * 4.0 * PI / 5.0
        v2(@det.cos(angle), @det.sin(angle))
      }),
    ),
  )
  for sweep in [PI, -PI] {
    let slot : Loop2 = {
      segs: [
        Line(a~, b~),
        Arc(center=v2(2.0, 1.0), radius=1.0, start=-PI / 2.0, sweep~),
        Line(a=c, b=d),
        Arc(center=v2(0.0, 1.0), radius=1.0, start=PI / 2.0, sweep~),
      ],
    }
    assert_eq(convex(slot, 1.0e-9), sweep > 0.0)
  }
}
