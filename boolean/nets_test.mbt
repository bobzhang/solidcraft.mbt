// Not a port: lofted bodies against everything else. The cases carry SolidCraft's own numbers
// for the same designs, as its web app measured them; the random ones are checked by what
// must hold, with the lofts' own formulas for what is inside.

///|
/// A loft through sections at heights, each a polygon's corners about a middle.
fn lofted(
  sections : Array[(@values.Vec3, Array[(Double, Double)])],
) -> @brep.Brep raise {
  @loft.loft(
    sections.map(s => {
      @loft.Profile::new({ origin: s.0, x: still.x, y: still.y, }, {
        outer: @values.Loop2::polygon(
          s.1.map(p => ({ x: p.0, y: p.1, } : @values.Vec2)),
        ),
        holes: [],
      })
    }),
  ).brep
}

///|
fn sides(a : Double, b : Double) -> Array[(Double, Double)] {
  [(-a, -b), (a, -b), (a, b), (-a, b)]
}

///|
fn turned(p : Array[(Double, Double)], th : Double) -> Array[(Double, Double)] {
  let (s, c) = @det.sin_cos(th)
  p.map(q => (c * q.0 - s * q.1, s * q.0 + c * q.1))
}

///|
test "a twisted loft, as the app has it" {
  let t = as_body(
    lofted([
      (at(0.0, 0.0, 0.0), sides(10.0, 8.0)),
      (at(3.0, 1.0, 20.0), turned(sides(6.0, 7.0), 0.4)),
    ]),
  )
  inspect(
    app(
      t,
      block(at(-30.0, -30.0, 8.0), at(60.0, 60.0, 30.0)),
      Difference,
      2254.30919263,
      1116.07304802,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      block(at(2.5, -30.0, -5.0), at(60.0, 60.0, 40.0)),
      Difference,
      2658.05374468,
      1250.6041691,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      rod(at(1.0, -30.0, 9.0), still.y, 3.0, 60.0),
      Difference,
      4280.05733739,
      1960.63608715,
    ),
    content="7 15 10",
  )
  inspect(
    app(
      t,
      rod(at(1.0, 2.0, -5.0), still.z, 3.0, 40.0),
      Union,
      5267.95597488,
      2112.89713953,
    ),
    content="10 18 12",
  )
}

///|
test "a loft through three sections, as the app has it" {
  let t = as_body(
    lofted([
      (at(0.0, 0.0, 0.0), sides(10.0, 8.0)),
      (at(3.0, 1.0, 12.0), sides(6.0, 7.0)),
      (at(-2.0, 0.0, 25.0), sides(9.0, 5.0)),
    ]),
  )
  inspect(
    app(
      t,
      block(at(-30.0, -30.0, 8.0), at(60.0, 60.0, 30.0)),
      Difference,
      2007.42880479,
      1060.10618397,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      block(at(2.5, -30.0, -5.0), at(60.0, 60.0, 40.0)),
      Difference,
      2692.24069793,
      1487.19873269,
    ),
    content="6 12 8",
  )
  inspect(
    app(
      t,
      rod(at(1.0, -30.0, 9.0), still.y, 3.0, 60.0),
      Difference,
      4454.72737506,
      2191.72667221,
    ),
    content="7 15 10",
  )
  inspect(
    app(
      t,
      rod(at(1.0, 2.0, -5.0), still.z, 3.0, 40.0),
      Union,
      5292.6607631,
      2255.72651973,
    ),
    content="10 20 13",
  )
}

///|
/// A twisted loft of a polygon, with the formula of its inside: level sections are the
/// polygons between.
fn Rng::twist(self : Rng) -> Body raise {
  let n = self.whole(3, 5).to_int()
  let h = self.between(5.0, 12.0)
  let ring = (r : Double, th : Double) => {
    Array::makei(n, i => {
      let (s, c) = @det.sin_cos(th + 2.0 * PI * i.to_double() / n.to_double())
      (r * c, r * s)
    })
  }
  let th = self.between(0.0, 1.0)
  let low = ring(self.between(3.0, 6.0), th)
  let high = ring(self.between(3.0, 6.0), th + self.between(-0.6, 0.6))
  let (dx, dy) = (self.between(-2.0, 2.0), self.between(-2.0, 2.0))
  let foot = at(0.0, 0.0, -0.5 * h)
  {
    brep: lofted([(foot, low), (at(dx, dy, 0.5 * h), high)]),
    depth: p => {
      let v = p.z / h + 0.5
      let v = if v < 0.0 { 0.0 } else if v > 1.0 { 1.0 } else { v }
      let mut d = least(p.z + 0.5 * h, 0.5 * h - p.z)
      let q = low.mapi((i, a) => {
        (a.0 + v * (high[i].0 + dx - a.0), a.1 + v * (high[i].1 + dy - a.1))
      })
      for i, a in q {
        let b = q[(i + 1) % n]
        let (x, y) = (b.0 - a.0, b.1 - a.1)
        d = least(
          d,
          (x * (p.y - a.1) - y * (p.x - a.0)) / (x * x + y * y).sqrt(),
        )
      }
      d
    },
    text: "twist(\{n}|\{h})",
  }
}

///|
test "random lofts in general position" {
  let any = (rng : Rng) => {
    if rng.next() < 0.7 {
      rng.twist().moved(rng.motion(3.0))
    } else {
      rng.free(true)
    }
  }
  inspect(pairs(21, 40, any), content="40 right, 0 wrong, 0 refused")
}

///|
test "damaged rings and lofts are refused or give a sound body" {
  let rng = { state: 8, }
  let t = ring(at(2.0, 2.0, 0.0), 4.0, 1.5)
  let l = as_body(
    lofted([
      (at(0.0, 0.0, -3.0), sides(4.0, 3.0)),
      (at(1.0, 0.0, 4.0), turned(sides(2.0, 3.0), 0.3)),
    ]),
  )
  let a = block(at(0.0, 0.0, -2.0), at(9.0, 9.0, 4.0))
  let whole = [
    t,
    l,
    a,
    as_body(run(t, a, Difference)),
    as_body(run(l, a, Difference)),
  ]
  let json = whole.map(b => b.brep.to_json())
  let mut read = 0
  let mut made = 0
  for _ in 0..<400 {
    let k = (rng.next() * 5.0).to_int()
    let mut j = json[k]
    for _ in 0..<(1 + (rng.next() * 2.0).to_int()) {
      j = rng.damage(j)
    }
    let b = @brep.Brep::from_json(j) catch { _ => continue }
    read += 1
    let other = whole[(rng.next() * 5.0).to_int()].brep
    let r = @boolean.boolean(
      b,
      other,
      if rng.next() < 0.5 {
        Union
      } else {
        Difference
      },
    ) catch {
      _ => continue
    }
    if r.body is Some(b) {
      b.validate()
      let (v, _) = @boolean.measure(b)
      assert_true(v > 0.0)
      made += 1
    }
  }
  assert_true(read > 80 && made > 10, msg="\{read} read, \{made} made")
}

///|
/// A loft through round sections, whose wall closes on itself at a seam.
fn Rng::funnel(self : Rng) -> @brep.Brep raise {
  let n = self.whole(2, 3).to_int()
  let h = self.between(6.0, 12.0)
  @loft.loft(
    Array::makei(n, i => {
      let c = at(
        self.between(-1.5, 1.5),
        self.between(-1.5, 1.5),
        h * i.to_double() / (n - 1).to_double(),
      )
      let (s, k) = @det.sin_cos(self.between(0.0, 6.0))
      let r = self.between(2.0, 5.0)
      @loft.Profile::new(
        { origin: c, x: @values.vec3(k, s, 0.0), y: @values.vec3(-s, k, 0.0), },
        { outer: @values.Loop2::circle({ x: 0.0, y: 0.0, }, r), holes: [], },
      )
    }),
  ).brep
}

///|
/// Whether every piece measures the same by its edges as by its faces' own parameters, to
/// within the 1e-6 its curves are good to: a curve on the wrong side of a seam shows in the
/// second alone.
fn agree(b : @brep.Brep) -> Bool raise {
  for l in @boolean.lumps(b) {
    let (v, a) = @boolean.measure(l.brep)
    let m = @tess.measure(l.brep)
    if (m.volume - v).abs() > 1.0e-6 * (v.abs() + 2.0 * a) ||
      (m.area - a).abs() > 4.0e-6 * (a + 1.0) {
      return false
    }
  }
  true
}

///|
/// A plane that leans a little, across the middle of a funnel: its cut is one ring.
fn Rng::across(self : Rng) -> Motion {
  let (s, c) = @det.sin_cos(self.between(-0.3, 0.3))
  let (t, d) = @det.sin_cos(self.between(0.0, 6.0))
  {
    x: @values.vec3(c * d, c * t, s),
    y: @values.vec3(-t, d, 0.0),
    z: @values.vec3(-s * d, -s * t, c),
    at: @values.vec3(0.0, 0.0, 3.0),
  }
}

///|
test "walls that close on themselves, crossing and cut across" {
  let rng = { state: 77, }
  let mut made = 0
  for i in 0..<10 {
    let a = rng.funnel()
    // one lying across the first, at half its height
    let m : Motion = {
      x: still.y,
      y: still.z,
      z: still.x,
      at: @values.vec3(-5.0, rng.between(-1.0, 1.0), rng.between(2.0, 5.0)),
    }
    let b = if i % 2 == 0 {
      as_body(rng.funnel()).moved(m)
    } else {
      rod(at(0.0, 0.0, 0.0), still.z, rng.between(0.5, 3.0), 12.0).moved(m)
    }
    for op in [@boolean.Union, Difference, Intersection] {
      if @boolean.boolean(a, b.brep, op).body is Some(r) {
        assert_true(agree(r), msg="crossing \{i}")
        made += 1
      }
    }
    // cut across, then a slab over a part of the ring
    let m = rng.across()
    let tool = block(at(-40.0, -40.0, -40.0), at(80.0, 80.0, 40.0)).moved(m)
    let slab = block(at(-20.0, -20.0, 0.0), at(20.5, 40.0, 2.0)).moved(m)
    guard! @boolean.boolean(a, tool.brep, Intersection).body is Some(low)
    guard! @boolean.boolean(low, slab.brep, Union).body is Some(r)
    assert_true(agree(low) && agree(r), msg="across \{i}")
    made += 1
  }
  inspect(made, content="40")
}

///|
test "a block under a twisted loft on the same square" {
  // each side of the block touches the twisted wall above it at the middle of their edge,
  // where the crossing of the two surfaces crosses itself
  for turn in [0.2, 0.5, -0.4] {
    for tilt in [still, { state: 5, }.motion(4.0)] {
      let twist = as_body(
        lofted([
          (at(0.0, 0.0, 0.0), sides(5.0, 5.0)),
          (at(0.0, 0.0, 10.0), turned(sides(5.0, 5.0), turn)),
        ]),
      )
      let block = block(at(-5.0, -5.0, -10.0), at(10.0, 10.0, 10.0))
      let v = 1000.0 + @boolean.measure(twist.brep).0
      let whole = run(twist.moved(tilt), block.moved(tilt), Union)
      assert_eq(
        (whole.faces.length(), whole.edges.length(), whole.vertices.length()),
        (10, 20, 12),
      )
      assert_near(@boolean.measure(whole).0, v, 1.0e-6)
      assert_true(agree(whole))
    }
  }
}

///|
/// A coil of three turns about the z axis, 20 across and 6 a turn, or a steep piece of one;
/// `position` 1 has it on that cylinder's outside, -1 on its inside.
fn spring(
  section : @dress.CoilShape,
  steep : Bool,
  position~ : Int32 = 0,
) -> Body raise {
  as_body(
    @dress.coil({
      base: at(0.0, 0.0, 0.0),
      axis: still.z,
      reversed: false,
      diameter: 20.0,
      pitch: if steep {
        25.0
      } else {
        6.0
      },
      turns: if steep {
        1.3
      } else {
        3.0
      },
      section_size: if steep {
        4.0
      } else {
        2.2
      },
      section,
      position,
      start_angle: 0.0,
      clockwise: false,
      square_ends: false,
    }).body,
  )
}

///|
test "coils on, in and across round and flat walls, as the app has them" {
  let post = rod(at(0.0, 0.0, -3.0), still.z, 10.0, 26.0)
  let across = rod(at(-20.0, 1.0, 8.0), at(1.0, 0.0, 0.0), 5.0, 40.0)
  let slab = block(at(-14.0, -3.0, -4.0), at(30.0, 20.0, 14.0))
  let cases : Array[
    (Body, Body, @boolean.Op, Double, Double, (Int32, Int32, Int32)),
  ] = [
    (
      post,
      spring(Circular, true),
      Union,
      8862.2063365,
      2769.19511141,
      (6, 12, 8),
    ),
    (
      post,
      spring(Square, false),
      Difference,
      7737.07040496,
      2615.05107115,
      (18, 48, 32),
    ),
    (
      post,
      spring(Triangle, false),
      Difference,
      8072.51561882,
      2452.07491683,
      (17, 40, 25),
    ),
    (
      across,
      spring(Square, false),
      Union,
      3923.27019401,
      2790.19507843,
      (23, 63, 42),
    ),
    (
      slab,
      spring(Square, false),
      Union,
      8965.72737594,
      3619.87816991,
      (20, 54, 36),
    ),
    // (round wire, which touches the post along a line)
    (
      post,
      spring(Circular, false, position=-1),
      Difference,
      7530.42628056,
      3432.37327395,
      (6, 9, 6),
    ),
    (
      post,
      spring(Circular, false, position=1),
      Union,
      8963.492839596,
      3718.32245544,
      (6, 6, 6),
    ),
  ]
  for i, c in cases {
    let body = run(c.0, c.1, c.2)
    let (v, a) = @boolean.measure(body)
    assert_near(v / c.3, 1.0, 1.0e-8)
    assert_near(a / c.4, 1.0, 1.0e-6)
    let mut faces = 0
    let mut edges = 0
    let mut vertices = 0
    for lump in @boolean.lumps(body) {
      let n = @counts.merged(lump.brep)
      faces += n.faces
      edges += n.edges
      vertices += n.vertices
    }
    assert_eq((i, faces, edges, vertices), (i, c.5.0, c.5.1, c.5.2))
    assert_true(agree(body))
  }
}

///|
/// A solid turned about the x axis: one cubic from the axis to the axis, as points (x, distance
/// from the axis), and so one face with a seam from pole to pole.
fn egg(points : Array[(Double, Double)]) -> Body {
  let half = 0.5.sqrt()
  let rows : Array[Array[@geom.HPoint]] = []
  for i in 0..<9 {
    // a circle's points, every other one the corner between two
    let k = i % 8
    let c = [1.0, 1.0, 0.0, -1.0, -1.0, -1.0, 0.0, 1.0][k]
    let s = [0.0, 1.0, 1.0, 1.0, 0.0, -1.0, -1.0, -1.0][k]
    let w = if i % 2 == 1 { half } else { 1.0 }
    rows.push(
      points.map(p => { x: p.0 * w, y: c * p.1 * w, z: s * p.1 * w, w, }),
    )
  }
  let turn = [0.0, 0.0, 0.0, 1.0, 1.0, 2.0, 2.0, 3.0, 3.0, 4.0, 4.0, 4.0]
  let knots = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let along = (u : Double) => {
    @brep.Curve2::Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[
      { x: u, y: 0.0, },
      { x: u, y: 1.0, },
    ])
  }
  let seam : @brep.Curve = Spline(
    knots~,
    points=points.map(p => at(p.0, p.1, 0.0)),
  )
  as_body({
    version: 5,
    tolerance: 2.0e-5,
    regions: [{ shells: [0], void_: false, }, { shells: [0], void_: false, }],
    shells: [Faces(faces=[{ face: 0, forward: true, }], wires=[])],
    faces: [
      {
        surface: RationalSpline(u_knots=turn, v_knots=knots, homogeneous=rows),
        nurbs: None,
        domain: ((0.0, 4.0), (0.0, 1.0)),
        loops: [
          Edges(edges=[
            { edge: 0, forward: true, pcurve: along(4.0), },
            { edge: 0, forward: false, pcurve: along(0.0), },
          ]),
        ],
      },
    ],
    edges: [
      {
        curve: seam,
        nurbs: None,
        interval: (0.0, 1.0),
        vertices: (0, 1),
        tolerance: 2.0e-5,
        uses: [
          { face: 0, loop_: 0, position: 0, upper: false, },
          { face: 0, loop_: 0, position: 1, upper: true, },
        ],
      },
    ],
    vertices: [
      { point: at(points[0].0, 0.0, 0.0), tolerance: 2.0e-5, },
      { point: at(points[3].0, 0.0, 0.0), tolerance: 2.0e-5, },
    ],
  })
}

///|
/// Volumes and areas of the lumps of a result, least first, and all its counts merged.
fn told(
  body : @brep.Brep,
) -> (Array[(Double, Double)], (Int32, Int32, Int32)) raise {
  let sizes = []
  let mut faces = 0
  let mut edges = 0
  let mut vertices = 0
  for lump in @boolean.lumps(body) {
    sizes.push(@boolean.measure(lump.brep))
    let n = @counts.merged(lump.brep)
    faces += n.faces
    edges += n.edges
    vertices += n.vertices
  }
  sizes.sort_by((a, b) => a.0.compare(b.0))
  (sizes, (faces, edges, vertices))
}

///|
test "eggs with smooth ends and with corners, cut at, through and by their poles" {
  let x = still.x
  let z = still.z
  let blunt = egg([(0.0, 0.0), (0.0, 10.0), (24.0, 12.0), (24.0, 0.0)])
  let sharp = egg([(0.0, 0.0), (4.0, 8.0), (18.0, 12.0), (24.0, 0.0)])
  let ahead = egg([(9.0, 0.0), (13.0, 8.0), (27.0, 12.0), (33.0, 0.0)])
  let half = block(at(-3.0, 0.0, -15.0), at(40.0, 20.0, 30.0))
  // the app's numbers
  let cases : Array[
    (
      Body,
      Body,
      @boolean.Op,
      Array[Double],
      Array[Double],
      (Int32, Int32, Int32),
    ),
  ] = [
    (blunt, half, Difference, [1761.08708181], [890.565366853], (2, 1, 1)),
    (
      blunt,
      rod(at(-4.0, 1.0, 0.0), x, 3.0, 40.0),
      Intersection,
      [654.673030822],
      [483.13878317],
      (3, 7, 6),
    ),
    (
      blunt,
      ball(at(0.0, 1.0, 0.0), 4.0),
      Difference,
      [3425.19140188],
      [1163.81805172],
      (2, 2, 2),
    ),
    (
      blunt,
      block(at(-2.0, -3.0, -3.0), at(5.0, 6.0, 6.0)),
      Union,
      [3613.40815259],
      [1218.39468012],
      (6, 14, 10),
    ),
    (
      blunt,
      block(at(-3.0, -1.0, -20.0), at(40.0, 2.0, 40.0)),
      Difference,
      [1445.74799077, 1445.74799077],
      [821.335573377, 821.33557296],
      (4, 2, 2),
    ),
    // (the rod's side goes through the corner, along the axis)
    (
      sharp,
      rod(at(-4.0, 1.0, 0.0), x, 1.0, 20.0),
      Union,
      [2548.03314649],
      [953.282263218],
      (3, 5, 4),
    ),
    // (the rod's side only touches the corner)
    (
      sharp,
      rod(at(5.0, 0.0, -20.0), z, 5.0, 40.0),
      Intersection,
      [644.645126959],
      [404.366874628],
      (2, 2, 2),
    ),
    (sharp, half, Difference, [1266.69015793], [721.164990224], (2, 1, 1)),
    (sharp, ahead, Difference, [1511.8069526], [947.343178049], (2, 3, 3)),
    (
      sharp,
      rod(at(0.0, 0.0, -20.0), z, 3.0, 40.0),
      Union,
      [3625.7883564],
      [1660.71847715],
      (4, 8, 6),
    ),
  ]
  for i, c in cases {
    let body = run(c.0, c.1, c.2)
    let (sizes, counts) = told(body)
    assert_eq((i, sizes.length()), (i, c.3.length()))
    for k, s in sizes {
      assert_near(s.0 / c.3[k], 1.0, 1.0e-8)
      assert_near(s.1 / c.4[k], 1.0, 1.0e-7)
    }
    assert_eq((i, counts), (i, c.5))
    assert_true(agree(body))
  }
}

///|
/// Ends in a spike, as the corner of a round that sweeps its turn does. The numbers are
/// integrals along the profile, worked out apart from this package.
test "a spike along the axis, cut along, across and near its tip" {
  let needle = egg([(0.0, 0.0), (4.0, 9.0), (16.0, 0.0), (24.0, 0.0)])
  let above = (d : Double) => block(at(-3.0, d, -15.0), at(40.0, 20.0, 30.0))
  let whole = @boolean.measure(needle.brep)
  assert_near(whole.0 / 523.4790958781607, 1.0, 1.0e-9)
  assert_near(whole.1 / 362.1567239117425, 1.0, 1.0e-9)
  let cases = [
    (
      rod(at(-4.0, 0.0, 0.0), still.x, 1.5, 40.0),
      @boolean.Op::Difference,
      397.10093851487505,
      475.99001917289183,
    ),
    (above(0.7), Intersection, 188.0894337333858, 247.30503009815075),
    (above(0.05), Intersection, 256.3417308658139, 286.3882811464169),
    (above(0.005), Intersection, 261.19955415446447, 288.8145797329325),
    (above(0.001), Intersection, 261.6315480459757, 289.0258216477011),
    (
      block(at(20.0, -9.0, -9.0), at(9.0, 18.0, 18.0)),
      Intersection,
      0.8578527414869712,
      6.084076741633762,
    ),
  ]
  for c in cases {
    let body = run(needle, c.0, c.1)
    let (v, a) = @boolean.measure(body)
    assert_near(v / c.2, 1.0, 1.0e-8)
    assert_near(a / c.3, 1.0, 1.0e-7)
    assert_true(agree(body))
  }
  // where it is thinner than the search can tell, it is refused
  let near = try
    @boolean.boolean(needle.brep, above(1.0e-4).brep, Difference)
  catch {
    @boolean.NotCovered(why) =>
      why.contains(
        "corner near (24, 0, 0) where that is less than 0.001 mm thick",
      )
    _ => false
  } noraise {
    _ => false
  }
  assert_true(near)
}

///|
test "a plane that only touches an egg at its end takes nothing" {
  let blunt = egg([(0.0, 0.0), (0.0, 10.0), (24.0, 12.0), (24.0, 0.0)])
  let sharp = egg([(0.0, 0.0), (4.0, 8.0), (18.0, 12.0), (24.0, 0.0)])
  let wall = block(at(-3.0, -9.0, -9.0), at(3.0, 18.0, 18.0))
  for e in [blunt, sharp] {
    let (v, a) = @boolean.measure(e.brep)
    let (w, b) = @boolean.measure(run(e, wall, Difference))
    assert_near(w, v, 1.0e-9)
    assert_near(b, a, 1.0e-9)
    assert_true(@boolean.boolean(e.brep, wall.brep, Intersection).body is None)
  }
}

///|
/// An M10 shaft 8 long about the z axis, its thread modelled right through: crest and root
/// wind round it in one face each, between two flanks.
fn screw() -> Body raise {
  let shaft = @primitives.make_cylinder(at(0.0, 0.0, 0.0), still.z, 5.0, 8.0).brep
  guard shaft.faces.search_by(f => f.surface is Cylinder(..)) is Some(wall) else {
    fail("no round wall")
  }
  let h = 1.5 * 3.0.sqrt() / 2.0
  as_body(
    @dress.cut_groove(shaft, wall, {
      origin: at(0.0, 0.0, 0.0),
      axis: still.z,
      across: at(0.0, 1.0, 0.0),
      left: false,
      lead: 1.5,
      starts: 1,
      from: -1.5,
      to: 9.5,
      crest: 5.0,
      crest_half: 0.5 * 1.5 * 7.0 / 8.0,
      root: 5.0 - 5.0 * h / 8.0,
      root_half: 0.5 * 1.5 / 4.0,
      internal: false,
      ends: (Through(2.25), Through(2.25)),
      joined: true,
    }).body,
  )
}

///|
test "a modelled thread cut, bored and joined, as the app has it" {
  let screw = screw()
  let cases : Array[(Body, @boolean.Op, Double, Double, (Int32, Int32, Int32))] = [
    // its top off, and its half
    (
      block(at(-10.0, -10.0, 5.1), at(20.0, 20.0, 20.0)),
      Difference,
      332.221806105,
      368.06465184,
      (6, 12, 8),
    ),
    (
      block(at(-10.0, 0.3, -1.0), at(20.0, 20.0, 20.0)),
      Difference,
      283.171210685,
      340.022967018,
      (27, 75, 50),
    ),
    // a hole across it
    (
      rod(at(-10.0, 0.2, 4.1), at(1.0, 0.0, 0.0), 1.2, 20.0),
      Difference,
      480.428649335,
      555.536782892,
      (17, 51, 34),
    ),
    // a collar round it
    (
      rod(at(0.0, 0.0, 3.0), still.z, 7.0, 2.0),
      Union,
      698.725263502,
      675.583774364,
      (13, 27, 18),
    ),
    // a cone that its flanks wind round more than once
    (
      as_body(
        @primitives.make_cone(at(0.0, 0.0, 4.75), still.z, 3.5, 5.25, 2.5).brep,
      ),
      Difference,
      332.281680636 + 48.8561479313,
      443.521545381 + 165.250877028,
      (13, 27, 18),
    ),
  ]
  for i, c in cases {
    let body = run(screw, c.0, c.1)
    let (v, a) = @boolean.measure(body)
    assert_near(v / c.2, 1.0, 1.0e-8)
    // (the app's shaft has 1e-7 less area to begin with)
    assert_near(a / c.3, 1.0, 3.0e-7)
    let mut faces = 0
    let mut edges = 0
    let mut vertices = 0
    for lump in @boolean.lumps(body) {
      let n = @counts.merged(lump.brep)
      faces += n.faces
      edges += n.edges
      vertices += n.vertices
    }
    assert_eq((i, faces, edges, vertices), (i, c.4.0, c.4.1, c.4.2))
    assert_true(agree(body))
  }
}

///|
test "a thin wall between two lofts of many patches, open at both ends" {
  // (two nets of hundreds of patches, side by side all over)
  let loft = (less : Double, over : Double) => {
    let n = 40
    let m = 10
    @loft.loft(
      Array::makei(m, k => {
        let z = -over +
          (12.0 + 2.0 * over) * k.to_double() / (m - 1).to_double()
        let p = Array::makei(n, i => {
          let th = 2.0 * PI * i.to_double() / n.to_double()
          let r = 9.0 * (1.0 + 0.1 * @det.cos(3.0 * th + 0.05 * z)) - less
          let (s, c) = @det.sin_cos(th)
          ({ x: r * c, y: r * s, } : @values.Vec2)
        })
        // a cubic through the points, with the tangents of their neighbours
        let segs = Array::makei(n, i => {
          let (o, a) = (p[(i + n - 1) % n], p[i])
          let (b, q) = (p[(i + 1) % n], p[(i + 2) % n])
          @values.Seg2::Cubic(
            p0=a,
            p1={ x: a.x + (b.x - o.x) / 6.0, y: a.y + (b.y - o.y) / 6.0, },
            p2={ x: b.x - (q.x - a.x) / 6.0, y: b.y - (q.y - a.y) / 6.0, },
            p3=b,
          )
        })
        @loft.Profile::new(
          { origin: at(0.0, 0.0, z), x: still.x, y: still.y, },
          { outer: { segs, }, holes: [], },
        )
      }),
    ).brep
  }
  let whole = as_body(loft(0.0, 0.0))
  for less in [0.5] {
    let core = as_body(loft(less, 1.0))
    let wall = run(whole, core, Difference)
    let plug = run(whole, core, Intersection)
    let v = (a : @brep.Brep) => @boolean.measure(a).0
    assert_near(v(wall) + v(plug), v(whole.brep), 1.0e-7 * v(whole.brep))
    // (its mean height by its girth, nearly)
    assert_near(v(wall), 12.0 * less * PI * (18.0 - less), 0.05 * v(wall))
    assert_eq(wall.shells.length(), 1)
  }
}

///|
test "a plane that touches an apple in a circle about its hollow takes nothing" {
  // x = 48 t² - 40 t³ is most at t = 0.8, 5.76 from the axis
  let apple = egg([(0.0, 0.0), (0.0, 12.0), (16.0, 12.0), (8.0, 0.0)])
  let top = 10.24
  let (v, a) = @boolean.measure(apple.brep)
  let wall = block(at(top, -15.0, -15.0), at(10.0, 30.0, 30.0))
  let (w, b) = @boolean.measure(run(apple, wall, Difference))
  assert_near(w / v, 1.0, 1.0e-12)
  assert_near(b / a, 1.0, 1.0e-12)
  let within = (length : Double) => {
    told(
      run(
        apple,
        rod(at(-1.0, 0.0, 0.0), still.x, 7.0, length + 1.0),
        Intersection,
      ),
    )
  }
  let (touched, counts) = within(top)
  let (long, others) = within(20.0)
  assert_eq(touched.length(), 1)
  assert_near(touched[0].0 / long[0].0, 1.0, 1.0e-10)
  assert_near(touched[0].1 / long[0].1, 1.0, 1.0e-10)
  assert_eq(counts, others)
}

///|
/// A plate 2 thick whose lower side is one spline: from y=-1 up to y=0 at x=3 like a cube,
/// straight along y=0 to x=6, and up to y=1 at x=10 like a cube again. What of it is below y=0
/// is 0.75 in area, and what is missing above is 1.
fn flat_for_a_while() -> Body raise {
  let v = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let cubic = (p0, p1, p2, p3) => @values.Seg2::Cubic(p0~, p1~, p2~, p3~)
  let line = (a, b) => @values.Seg2::Line(a~, b~)
  let segs = [
    cubic(v(0.0, -1.0), v(1.0, 0.0), v(2.0, 0.0), v(3.0, 0.0)),
    cubic(v(3.0, 0.0), v(4.0, 0.0), v(5.0, 0.0), v(6.0, 0.0)),
    cubic(
      v(6.0, 0.0),
      v(6.0 + 4.0 / 3.0, 0.0),
      v(6.0 + 8.0 / 3.0, 0.0),
      v(10.0, 1.0),
    ),
    line(v(10.0, 1.0), v(10.0, 3.0)),
    line(v(10.0, 3.0), v(0.0, 3.0)),
    line(v(0.0, 3.0), v(0.0, -1.0)),
  ]
  as_body(
    @extrude.extrude_region(
      @values.plane_xy,
      { outer: { segs, }, holes: [], },
      0.0,
      2.0,
      one_curve=(a, b) => a is Cubic(..) && b is Cubic(..),
    ).brep,
  )
}

///|
/// The stretch in the block's side becomes a part of what the block leaves there, as in the
/// app (`f901599` of the random designs is one such plate, 7 faces too).
test "a spline side that lies in a plane for part of its way" {
  let plate = flat_for_a_while()
  assert_eq(plate.brep.faces.length(), 6)
  let low = block(at(-1.0, -4.0, -1.0), at(12.0, 4.0, 4.0))
  let slot = block(at(-1.0, -4.0, 0.5), at(12.0, 4.0, 1.0))
  let part = block(at(4.0, -4.0, -1.0), at(1.0, 4.0, 4.0))
  let out = []
  for
    x in [
      (low, @boolean.Op::Difference, 58.0),
      (low, Union, 250.0),
      (low, Intersection, 1.5),
      (slot, Difference, 58.75),
      (slot, Union, 48.0 + 59.5 - 0.75),
      (part, Union, 16.0 + 59.5),
    ] {
    let r = run(plate, x.0, x.1)
    assert_near(@boolean.measure(r).0, x.2, 1.0e-9 * x.2)
    out.push(counts(r))
  }
  inspect(
    out.join(", "),
    content="7 17 12 1 1, 12 29 20 1 1, 5 9 6 1 1, 9 23 16 1 1, 13 35 24 1 1, 14 32 20 1 1",
  )
}

///|
/// The flat faces that look along y written as nets over their own domains, as a sweep leaves
/// its flat sides.
fn as_nets(b : @brep.Brep) -> @brep.Brep raise {
  let mut n = 0
  let faces = b.faces.map(f => {
    guard f.surface is Plane(origin~, u_axis~, v_axis~) &&
      u_axis.y.abs() + v_axis.y.abs() < 1.0e-9 else {
      return f
    }
    n += 1
    let ((u0, u1), (v0, v1)) = f.domain
    let points = [u0, u1].map(u => {
      [v0, v1].map(v => origin + (u_axis.scale(u) + v_axis.scale(v)))
    })
    {
      ..f,
      surface: Spline(
        u_knots=[u0, u0, u1, u1],
        v_knots=[v0, v0, v1, v1],
        points~,
      ),
      nurbs: None,
    }
  })
  assert_eq(n, 2)
  { ..b, faces, }
}

///|
/// Lofts with straight sides at y = 8 and y = -8, written as nets: what lies flush with them, is
/// cut into them or stands on them. (The numbers are the app's for the lofts, and the faces that
/// stay apart are as with its sweeps, whose flat sides are nets.)
test "the flat sides of a loft are planes to other bodies" {
  let make = (x : Double, y : Double, w : Double, d : Double) => {
    let b = as_nets(
      lofted([
        (at(x, y, 0.0), sides(w, d)),
        (at(x + 3.0, y, 12.0), sides(0.6 * w, d)),
        (at(x - 2.0, y, 25.0), sides(0.9 * w, d)),
      ]),
    )
    as_body(b)
  }
  let t = make(0.0, 0.0, 10.0, 8.0)
  let bar = block(at(-20.0, 0.0, 5.0), at(40.0, 8.0, 6.0))
  let pin = rod(at(2.0, 8.0, 10.0), still.y, 3.0, 4.0)
  let bore = rod(at(2.0, 8.0, 10.0), -still.y, 3.0, 4.0)
  inspect(app(t, bar, Union, 6996.50152012, 2944.62305266), content="14 36 24")
  inspect(app(bar, t, Union, 6996.50152012, 2944.62305266), content="14 36 24")
  inspect(
    app(t, bar, Difference, 5076.50152012, 2325.86994464),
    content="10 24 16",
  )
  inspect(app(t, pin, Union, 5831.80467054, 2283.27327262), content="8 15 10")
  inspect(
    app(t, bore, Difference, 5605.60999948, 2283.27327262),
    content="8 15 10",
  )
}

///|
/// Two flat sides in one plane, both nets, become one face where one net holds the other's side
/// or where an earlier cut has left a side short of an end of its net, and stay two else. (The
/// rule is the app's, asked with two sweeps along one path; the sizes here are plain.)
test "flat nets in one plane join as the app joins them" {
  let make = (c : @values.Vec3, s : @values.Vec3) => {
    as_body(as_nets(block(c, s).brep))
  }
  let a = make(at(0.0, 0.0, 0.0), at(6.0, 4.0, 9.0))
  // side by side for a part, and end to end
  let over = make(at(4.0, 2.0, 0.0), at(5.0, 2.0, 9.0))
  inspect(app(a, over, Union, 270.0, 294.0), content="9 21 14")
  let next = make(at(6.0, 2.0, 0.0), at(3.0, 2.0, 9.0))
  inspect(app(a, next, Union, 270.0, 294.0), content="9 21 14")
  // one that reaches past the other on both sides
  let long = make(at(-1.0, 2.0, 0.0), at(8.0, 2.0, 9.0))
  inspect(app(a, long, Union, 252.0, 272.0), content="10 24 16")
  // the first cut off at the top before
  let low = as_body(
    run(a, block(at(-9.0, -9.0, 5.0), at(30.0, 30.0, 9.0)), Difference),
  )
  inspect(app(low, over, Union, 190.0, 246.0), content="10 24 16")
}

///|
/// A slanted part joined with its own mirror image: its walls cross those of the image right
/// through their middles, where alone they were once compared and taken for the same.
test "a tapered part crosses its mirror image" {
  let tapered = (way : Double) => {
    // (the image's corners the other way round)
    let shape = (a : Double) => {
      let p = [(-a, -3.0 * way), (a, -3.0 * way), (0.0, 3.0 * way)]
      if way < 0.0 {
        p.rev_in_place()
      }
      p
    }
    as_body(
      lofted([(at(0.0, 0.0, 0.0), shape(3.0)), (at(0.0, 0.0, 10.0), shape(4.0))]),
    )
  }
  let (a, b) = (tapered(1.0), tapered(-1.0))
  let whole = run(a, b, Union)
  let (v, s) = @boolean.measure(whole)
  assert_near(v, 315.0, 1.0e-6)
  assert_near(s, 342.315855327, 1.0e-5)
  inspect(
    "\{whole.faces.length()} \{whole.edges.length()} \{whole.vertices.length()}",
    content="8 18 12",
  )
  let common = run(a, b, Intersection)
  // each is 210
  assert_near(@boolean.measure(common).0, 105.0, 1.0e-6)
  assert_near(@boolean.measure(run(a, b, Difference)).0, 105.0, 1.0e-6)
}
