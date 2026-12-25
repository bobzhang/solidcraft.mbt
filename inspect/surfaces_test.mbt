// The numbers wanted are those of the tests of crates/kernel-solidcore/src/curvature_comb.rs,
// continuity.rs and iso.rs, and of crates/engine/src/cmd/sketch_inspect.rs.

///|
let v3 : (Double, Double, Double) -> @values.Vec3 = @values.vec3

///|
fn near(a : Double, b : Double, by : Double) -> Bool {
  (a - b).abs() <= by
}

///|
/// Knots of a clamped cubic with these breaks.
fn cubic(breaks : Array[Double]) -> Array[Double] {
  let (first, last) = (breaks[0], breaks[breaks.length() - 1])
  [first, first, first, ..breaks, last, last, last]
}

///|
fn whole(n : Int32) -> Array[Double] {
  Array::makei(n + 1, k => k.to_double())
}

///|
/// One spline face, z = f(x) + 0.05 (y − 4)² over `trim` and 0 to 8, where f has one control
/// off nought for each of `bumps`, by the number of its break. Where the breaks round a bump
/// are h apart the sharpest curvature is 2a/h², at its middle, y = 4, z = 2a/3.
fn graph(
  breaks : Array[Double],
  bumps : Array[(Int32, Double)],
  trim : (Double, Double),
) -> @brep.Brep {
  let (ku, kv) = (cubic(breaks), cubic(whole(8)))
  let mean = (k : Array[Double], i : Int32) => {
    (k[i + 1] + k[i + 2] + k[i + 3]) / 3.0
  }
  let xs = Array::makei(ku.length() - 4, i => {
    let mut high = 0.0
    for b in bumps {
      if b.0 + 1 == i {
        high += b.1
      }
    }
    (mean(ku, i), high)
  })
  let ys = Array::makei(kv.length() - 4, j => {
    let (p, q, r) = (kv[j + 1] - 4.0, kv[j + 2] - 4.0, kv[j + 3] - 4.0)
    (mean(kv, j), 0.05 * (p * q + q * r + r * p) / 3.0)
  })
  let along_x = (y : (Double, Double)) => {
    @brep.Curve::Spline(knots=ku, points=xs.map(x => v3(x.0, y.0, x.1 + y.1)))
  }
  let along_y = (x : Double) => {
    @brep.Curve::Spline(knots=kv, points=ys.map(y => v3(x, y.0, y.1)))
  }
  let (x0, x1) = trim
  let y1 = 8.0
  let edge = (
    curve : @brep.Curve,
    interval : (Double, Double),
    vertices : (Int32, Int32),
  ) => {
    (
      { curve, nurbs: None, interval, vertices, tolerance: 1.0e-6, uses: [], } :
      @brep.Edge)
  }
  let line = (
    t : (Double, Double),
    from : (Double, Double),
    to : (Double, Double),
  ) => {
    @brep.Curve2::Spline(knots=[t.0, t.0, t.1, t.1], points=[
      { x: from.0, y: from.1, },
      { x: to.0, y: to.1, },
    ])
  }
  let points = xs.map(x => ys.map(y => v3(x.0, y.0, x.1 + y.1)))
  let vertex = (x : Double, y : Double) => {
    ({ point: v3(x, y, 0.8), tolerance: 1.0e-7, } : @brep.Vertex)
  }
  {
    version: @brep.VERSION,
    tolerance: 1.0e-7,
    regions: [{ shells: [0], void_: false, }],
    shells: [Faces(faces=[{ face: 0, forward: true, }], wires=[])],
    faces: [
      {
        surface: Spline(u_knots=ku, v_knots=kv, points~),
        nurbs: None,
        domain: ((x0, x1), (0.0, y1)),
        loops: [
          Edges(edges=[
            {
              edge: 0,
              forward: true,
              pcurve: line((x0, x1), (x0, 0.0), (x1, 0.0)),
            },
            {
              edge: 1,
              forward: true,
              pcurve: line((0.0, y1), (x1, 0.0), (x1, y1)),
            },
            {
              edge: 2,
              forward: false,
              pcurve: line((x0, x1), (x0, y1), (x1, y1)),
            },
            {
              edge: 3,
              forward: false,
              pcurve: line((0.0, y1), (x0, 0.0), (x0, y1)),
            },
          ]),
        ],
      },
    ],
    edges: [
      edge(along_x(ys[0]), trim, (0, 1)),
      edge(along_y(x1), (0.0, y1), (1, 2)),
      edge(along_x(ys[ys.length() - 1]), trim, (3, 2)),
      edge(along_y(x0), (0.0, y1), (0, 3)),
    ],
    vertices: [vertex(x0, 0.0), vertex(x1, 0.0), vertex(x1, y1), vertex(x0, y1)],
  }
}

///|
fn reads(
  body : @brep.Brep,
  want : Double,
  x : Double,
  z : Double,
) -> Unit raise {
  guard @inspect.face_min_radius(body, 0) is Some((r, at)) else {
    fail("no radius")
  }
  assert_true(near(r, want, 1.0e-6 * want))
  assert_true((at - v3(x, 4.0, z)).len() < 1.0e-5)
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{len}

///|
test "the tighter of two bends is read, and not one the outline cuts away" {
  let bumps = [(21, 0.5), (44, 1.0 / 3.0)]
  reads(graph(whole(64), bumps, (0.0, 64.0)), 1.0, 21.0, 1.0 / 3.0)
  reads(graph(whole(64), bumps, (30.0, 64.0)), 1.5, 44.0, 2.0 / 9.0)
  reads(graph(whole(64), bumps, (0.0, 30.0)), 1.0, 21.0, 1.0 / 3.0)
}

///|
test "a bend in short spans is read" {
  let breaks = [
    0.0, 1.0, 2.0, 3.0, 4.0, 4.31, 4.34, 4.37, 4.4, 4.43, 5.0, 6.0, 7.0, 8.0, 9.0,
    10.0, 11.0, 12.0, 13.0, 14.0, 15.0, 16.0,
  ]
  let short = 0.5 * 0.03 * 0.03
  let body = graph(breaks, [(7, short), (17, 1.0 / 3.0)], (0.0, 16.0))
  reads(body, 1.0, 4.37, 2.0 * short / 3.0)
}

///|
test "the radius of a ball is not taken at its poles; a plane has none" {
  let ball = @primitives.make_sphere(v3(100.0, 0.0, 50.0), 10.0).brep
  for face in 0..<ball.faces.length() {
    guard @inspect.face_min_radius(ball, face) is Some((r, _)) else {
      fail("none")
    }
    assert_true(near(r, 10.0, 1.0e-8))
  }
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 10.0, 10.0)).brep
  assert_true(@inspect.face_min_radius(block, 0) is None)
}

///|
test "the radius of a ring is its tube's or, where that is smaller, its inside's" {
  let radius = (major : Double, minor : Double) => {
    let ring = @primitives.make_torus(v3(0.0, 0.0, 0.0), major, minor).brep
    guard @inspect.face_min_radius(ring, 0) is Some((r, at)) else {
      fail("none")
    }
    (r, at)
  }
  assert_true(near(radius(10.0, 2.0).0, 2.0, 1.0e-9))
  let (r, at) = radius(10.0, 7.0)
  assert_true(near(r, 3.0, 1.0e-6))
  assert_true(near(at.z, 0.0, 1.0e-3))
}

///|
fn rounded_box() -> @brep.Brep raise {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 10.0, 10.0)).brep
  let picks = @dress.EdgePicks::at([v3(10.0, 10.0, 5.0)])
  @dress.fillet(block, picks, 4.0).body
}

///|
test "the edges of a box are right angles without a gap" {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 10.0, 10.0)).brep
  let out = @inspect.continuity(block)
  assert_eq(out.seams.length(), 12)
  assert_eq((out.skipped, out.unmeasured), (0, 0))
  for s in out.seams {
    assert_true(s.worst[0].value < 1.0e-6)
    assert_true(near(s.worst[1].value, 90.0, 1.0e-9))
    assert_true(s.worst[2].value < 1.0e-9)
    assert_true(s.verdict is Sharp && s.order is Some(0))
    assert_eq(s.stations.length(), 33)
    assert_true(near(s.length, 10.0, 1.0e-9))
  }
}

///|
test "a round meets the faces beside it with a jump of one over its radius" {
  let out = @inspect.continuity(rounded_box())
  assert_eq(out.seams.length(), 15)
  let tangent = out.seams.filter(s => s.worst[1].value < 0.01)
  assert_eq(tangent.length(), 2)
  for s in tangent {
    assert_true(s.worst[0].value < 1.0e-6)
    assert_true(near(s.worst[2].value, 0.25, 1.0e-6))
    assert_true(s.verdict is CurvatureJump && s.order is Some(1))
    assert_true(s.worst[3].value < 1.0e-9 && s.worst[4].value < 1.0e-9)
  }
  assert_eq(out.seams.filter(s => s.verdict is Sharp).length(), 13)
}

///|
let xy : @values.Plane = {
  origin: v3(0.0, 0.0, 0.0),
  x: v3(1.0, 0.0, 0.0),
  y: v3(0.0, 1.0, 0.0),
}

///|
/// A straight wall that runs on into `next` from the origin.
fn wall_into(next : @values.Seg2, end : @values.Vec2) -> @brep.Brep raise {
  let at = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let outer : @values.Loop2 = {
    segs: [
      Line(a=at(-20.0, 0.0), b=at(0.0, 0.0)),
      next,
      Line(a=end, b=at(-20.0, 20.0)),
      Line(a=at(-20.0, 20.0), b=at(-20.0, 0.0)),
    ],
  }
  @extrude.extrude_region(xy, { outer, holes: [], }, 0.0, 3.0).brep
}

///|
test "a wall into a curve that starts straight" {
  let at = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let tangent = (body : @brep.Brep) => {
    let seams = @inspect.continuity(body).seams.filter(s => {
      s.worst[1].value < 0.01
    })
    assert_eq(seams.length(), 1)
    seams[0]
  }
  // dκ/ds of the cubic at its start is 2/900.
  let end = at(30.0, 10.0)
  let s = tangent(
    wall_into(
      Cubic(p0=at(0.0, 0.0), p1=at(10.0, 0.0), p2=at(20.0, 0.0), p3=end),
      end,
    ),
  )
  assert_true(s.worst[2].value < 1.0e-9)
  assert_true(near(s.worst[3].value, 2.0 / 900.0, 1.0e-9))
  assert_true(s.order is Some(2) && s.verdict is Smooth)
  // d²κ/ds² of the quartic at its start is 3/2000.
  let end = at(20.0, 10.0)
  let body = wall_into(
    Bezier([at(0.0, 0.0), at(5.0, 0.0), at(10.0, 0.0), at(15.0, 0.0), end]),
    end,
  )
  let s = tangent(body)
  assert_true(s.worst[2].value < 1.0e-9 && s.worst[3].value < 1.0e-9)
  assert_true(near(s.worst[4].value, 3.0 / 2000.0, 1.0e-9))
  assert_true(s.order is Some(3))
  let loose = { ..@inspect.SeamLimits::usual(), rate: 1.0e-2, }
  let out = @inspect.continuity(body, edges=[s.edge], limits=loose)
  assert_true(out.seams[0].order is Some(4))
}

///|
test "what can't be measured is refused" {
  let block = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 10.0, 10.0)).brep
  let told = (run : () -> Unit raise) => {
    try run() catch {
      e => e.to_string()
    } noraise {
      _ => "-"
    }
  }
  let nan = 0.0 / 0.0
  let why = [
    told(() => ignore(@inspect.continuity(block, samples=2))),
    told(() => ignore(@inspect.continuity(block, samples=258))),
    told(() => ignore(@inspect.continuity(block, edges=[999]))),
    told(() => {
      let limits = { ..@inspect.SeamLimits::usual(), gap: nan, }
      ignore(@inspect.continuity(block, limits~))
    }),
    told(() => ignore(@inspect.isocurves(block, 0, count=0))),
    told(() => ignore(@inspect.isocurves(block, 77))),
    told(() => ignore(@inspect.edge_teeth(block, 0, density=1))),
    told(() => ignore(@inspect.edge_teeth(block, 99))),
    told(() => ignore(@inspect.height_map([], direction=v3(0.0, 0.0, 0.0)))),
  ]
  json_inspect(why, content=[
    "An edge is measured at 3 to 257 places.", "An edge is measured at 3 to 257 places.",
    "The body has no edge 999.", "Each tolerance must be 0 or more.", "The number of curves each way must be 1 to 100.",
    "the body has no face 77", "A comb has 2 to 2000 teeth.", "the body has no edge 99",
    "The direction must be a direction other than 0, 0, 0.",
  ])
}

///|
test "isocurves stay on a face and stop at its outline" {
  let ball = @primitives.make_sphere(v3(0.0, 0.0, 0.0), 10.0).brep
  let lines = @inspect.isocurves(ball, 0, count=5)
  assert_eq(lines.filter(l => l.along_u).length(), 5)
  assert_eq(lines.filter(l => !l.along_u).length(), 5)
  for l in lines {
    assert_true(l.points.iter().all(p => near(p.len(), 10.0, 1.0e-6)))
    if !l.along_u {
      assert_true(near(l.points[0].z.abs(), 10.0, 1.0e-6))
    }
  }
  // A box with a hole through it: the lines of the top stop at the hole.
  let at = (x : Double, y : Double) => ({ x, y, } : @values.Vec2)
  let corners = [
    at(-10.0, -10.0),
    at(10.0, -10.0),
    at(10.0, 10.0),
    at(-10.0, 10.0),
  ]
  let outer : @values.Loop2 = {
    segs: Array::makei(4, i => Line(a=corners[i], b=corners[(i + 1) % 4])),
  }
  let hole : @values.Loop2 = {
    segs: [
      Arc(center=at(0.0, 0.0), radius=4.0, start=0.0, sweep=-6.283185307179586),
    ],
  }
  let plate = @extrude.extrude_region(xy, { outer, holes: [hole], }, 0.0, 3.0).brep
  let mut rims = 0
  for f in 0..<plate.faces.length() {
    if plate.faces[f].loops.length() != 2 {
      continue
    }
    let lines = @inspect.isocurves(plate, f, count=3)
    // The middle line each way is cut in two.
    assert_eq(lines.length(), 8)
    for l in lines {
      for p in l.points {
        assert_true(@det.hypot(p.x, p.y) > 4.0 - 1.0e-9)
        if near(@det.hypot(p.x, p.y), 4.0, 1.0e-9) {
          rims += 1
        }
      }
    }
  }
  assert_eq(rims, 8)
}

///|
test "combs are the curvature itself, at one scale" {
  let rod = @primitives.make_cylinder(
      v3(0.0, 0.0, 0.0),
      v3(0.0, 0.0, 1.0),
      6.0,
      30.0,
    ).brep
  let round = (0)
    .until(rod.edges.length())
    .filter(i => rod.edges[i].vertices.0 == rod.edges[i].vertices.1)
    .to_array()
  let teeth = @inspect.edge_teeth(rod, round[0], density=7)
  assert_eq(teeth.length(), 7)
  for t in teeth {
    assert_true(near(t.curvature.len(), 1.0 / 6.0, 1.0e-9))
    assert_true(near(@det.hypot(t.at.x, t.at.y), 6.0, 1.0e-9))
  }
  let mut wall = 0
  for f in 0..<rod.faces.length() {
    if rod.faces[f].surface is Cylinder(..) {
      wall = f
    }
  }
  let curves = @inspect.face_teeth(rod, wall, count=3, density=9)
  let (combs, scale) = @inspect.drawn_combs(curves, scale=12.0)
  assert_eq((combs.length(), scale), (6, 12.0))
  let rings = combs.filter(c => c.min_radius is Some(_))
  assert_eq(rings.length(), 3)
  for c in rings {
    assert_true(near(c.min_radius.unwrap(), 6.0, 1.0e-9))
    for t in c.teeth {
      // Outwards, 12 × 1/6 long.
      assert_true(near((t.1 - t.0).len(), 2.0, 1.0e-9))
      assert_true(near(@det.hypot(t.1.x, t.1.y), 8.0, 1.0e-9))
    }
  }
  let (_, auto) = @inspect.drawn_combs(curves)
  let (_, longer) = @inspect.drawn_combs(curves, length=3.0)
  assert_true(near(longer, 3.0 * auto, 1.0e-9))
}

///|
test "a mesh's draft, curvature and what a tool reaches" {
  let body = rounded_box()
  let mesh = @tess.tessellate(body, Display(Normal))
  let draft = @inspect.draft(mesh)
  let bends = @inspect.curvature_map(body, mesh)
  for i in 0..<mesh.triangles.length() {
    let flat = body.faces[mesh.face_of_triangle[i]].surface is Plane(..)
    for c in 0..<3 {
      let want = if flat { 0.0 } else { 0.25 }
      assert_true(bends[3 * i + c] is Some(b) && near(b, want, 1.0e-6))
      let n = mesh.normals[3 * i + c].z
      assert_true(
        near(draft[3 * i + c], @det.asin(n) * 180.0 / 3.141592653589793, 1.0e-6),
      )
    }
  }
  // A plate over a block: under it nothing is reached.
  let plate = @tess.tessellate(
    @primitives.make_box(v3(0.0, 0.0, 20.0), v3(5.0, 10.0, 2.0)).brep,
    Display(Normal),
  )
  let block = @tess.tessellate(
    @primitives.make_box(v3(0.0, 0.0, 0.0), v3(10.0, 10.0, 10.0)).brep,
    Display(Normal),
  )
  guard @inspect.height_map([plate, block]) is Some(map) else { fail("empty") }
  let up = v3(0.0, 0.0, 1.0)
  assert_eq(map.reaches(v3(7.0, 5.0, 10.0), up), true)
  assert_eq(map.reaches(v3(2.0, 5.0, 10.0), up), false)
  assert_eq(map.reaches(v3(2.0, 5.0, 22.0), up), true)
  assert_eq(map.reaches(v3(7.0, 5.0, 0.0), -up), false)
  assert_eq(map.reaches(v3(10.0, 5.0, 5.0), v3(1.0, 0.0, 0.0)), false)
  let reached = @inspect.accessibility(block, map)
  let mut some = 0
  for i, t in block.triangles {
    for c, k in [t.0, t.1, t.2] {
      if reached[3 * i + c] {
        some += 1
        let p = block.positions[k]
        assert_true(near(p.x, 10.0, 1.0e-9) && near(p.z, 10.0, 1.0e-9))
      }
    }
  }
  assert_true(some > 0)
  assert_true(
    near(@inspect.usual_radius([plate, block]), 300.0.sqrt() / 10.0, 1.0e-9),
  )
}
