// New in this port: faces that wind round their cylinder more than once.

///|
/// The quarters of a circle of radius 5 round z that the ribbon's parameter v counts.
fn quarters(n : Int32) -> (Array[Double], Array[(Vec2, Double)]) {
  let knots = [0.0, 0.0, 0.0]
  let points = []
  let corner = (k : Int32) => {
    match k % 4 {
      0 => (v2(5.0, 0.0), v2(5.0, 5.0))
      1 => (v2(0.0, 5.0), v2(-5.0, 5.0))
      2 => (v2(-5.0, 0.0), v2(-5.0, -5.0))
      _ => (v2(0.0, -5.0), v2(5.0, -5.0))
    }
  }
  for k in 0..<n {
    let (on, off) = corner(k)
    points.push((on, 1.0))
    points.push((off, 0.5.sqrt()))
    let t = (k + 1).to_double()
    knots.push(t)
    knots.push(t)
  }
  points.push((corner(n).0, 1.0))
  knots.push(n.to_double())
  (knots, points)
}

///|
/// A curve on that cylinder that is at height `z + rise v`, from v = `from` to `to`.
fn winding(from : Int32, to : Int32, z : Double, rise : Double) -> @brep.Curve {
  let (_, points) = quarters(to)
  let start = from.to_double()
  let knots = [start, start, start, start]
  let homogeneous : Array[HPoint] = []
  for k in from..<to {
    let own = points[2 * k:2 * k + 3]
    let h = (i : Int32, z : Double) => {
      let (p, w) = own[i]
      ({ x: p.x * w, y: p.y * w, z: z * w, w, } : HPoint)
    }
    let z0 = z + rise * k.to_double()
    let z1 = z0 + rise
    if k == from {
      homogeneous.push(h(0, z0))
    }
    homogeneous.push((h(0, z1) + h(1, z0).scale(2.0)).scale(1.0 / 3.0))
    homogeneous.push((h(1, z1).scale(2.0) + h(2, z0)).scale(1.0 / 3.0))
    homogeneous.push(h(2, z1))
    let t = (k + 1).to_double()
    for _ in 0..<3 {
      knots.push(t)
    }
  }
  knots.push(to.to_double())
  RationalSpline(knots~, homogeneous~)
}

///|
/// A sheet two high that climbs its cylinder in three turns and a quarter, with a window over
/// the seam and one beside it.
fn ribbon() -> @brep.Brep {
  let (v_knots, points) = quarters(13)
  let row = (z : Double) => {
    points.map(p => {
      ({ x: p.0.x * p.1, y: p.0.y * p.1, z: z * p.1, w: p.1, } : HPoint)
    })
  }
  let vertices : Array[@brep.Vertex] = []
  let edges : Array[@brep.Edge] = []
  let loops : Array[@brep.Loop] = []
  // A loop round the (u, v) from `v0` to `v1` and from `z` to `z + high`, rising with v.
  let add = (
    v0 : Double,
    v1 : Double,
    z : Double,
    high : Double,
    rise : Double,
    outer : Bool,
  ) => {
    let (first, base) = (edges.length(), vertices.length())
    let (from, to) = (v0.floor().to_int(), v1.ceil().to_int())
    let at = (v : Double, u : Double) => {
      let c = CurveEval::of(winding(from, to, u - rise * v, rise))
      c.point(v).unwrap()
    }
    let corners = [
      (v0, z + rise * v0),
      (v0, z + rise * v0 + high),
      (v1, z + rise * v1 + high),
      (v1, z + rise * v1),
    ]
    for c in corners {
      vertices.push({ point: at(c.0, c.1), tolerance: 1.0e-6, })
    }
    let uses : Array[@brep.OrientedEdge] = []
    for k in 0..<4 {
      // Lines go up and the others with v.
      let forward = k < 2
      let (a, b) = if forward { (k, (k + 1) % 4) } else { ((k + 1) % 4, k) }
      let round = k % 2 == 1
      let interval = if round { (v0, v1) } else { (0.0, 1.0) }
      let (p, q) = (corners[a], corners[b])
      edges.push({
        curve: if round {
          winding(from, to, p.1 - rise * p.0, rise)
        } else {
          Line(start=at(p.0, p.1), end=at(q.0, q.1))
        },
        nurbs: None,
        interval,
        vertices: (base + a, base + b),
        tolerance: 1.0e-6,
        uses: [],
      })
      uses.push({
        edge: first + k,
        forward,
        pcurve: Spline(knots=[interval.0, interval.0, interval.1, interval.1], points=[
          v2(p.1, p.0),
          v2(q.1, q.0),
        ]),
      })
    }
    if !outer {
      uses.rev_in_place()
    }
    let uses = if outer {
      uses
    } else {
      uses.map(u => { ..u, forward: !u.forward, })
    }
    for position, u in uses {
      edges[u.edge].uses.push({
        face: 0,
        loop_: loops.length(),
        position,
        upper: !u.forward,
      })
    }
    loops.push(Edges(edges=uses))
  }
  add(0.0, 13.0, 0.0, 2.0, 1.0, true)
  add(3.5, 4.5, 4.7, 0.6, 0.0, false)
  add(5.0, 6.0, 6.3, 0.5, 0.0, false)
  {
    version: 4,
    tolerance: 1.0e-6,
    regions: [{ shells: [0], void_: false, }],
    shells: [Faces(faces=[{ face: 0, forward: true, }], wires=[])],
    faces: [
      {
        surface: RationalSpline(u_knots=[0.0, 0.0, 16.0, 16.0], v_knots~, homogeneous=[
          row(0.0),
          row(16.0),
        ]),
        nurbs: None,
        domain: ((0.0, 16.0), (0.0, 13.0)),
        loops,
      },
    ],
    edges,
    vertices,
  }
}

///|
test "a face is cut at each turn" {
  let b = ribbon()
  let (cut, became) = at_each_turn(analytic_rounds(b))
  debug_inspect(became, content="[[0, 1, 2, 3]]")
  debug_inspect(cut.faces.map(f => f.loops.length()), content="[1, 2, 1, 1]")
  assert_eq(cut.edges.length(), 24)
  assert_true(cut.edges.iter().all(e => e.uses.length() is (1 | 2)))
  // The whole face's colour is on every piece.
  let red = Color::rgb(1.0, 0.0, 0.0)
  let text = write([Part::new("r", b, faces=[(0, red)])])
  assert_eq(count(text, "=ADVANCED_FACE("), 4)
  assert_eq(count(text, "=CYLINDRICAL_SURFACE("), 1)
  assert_eq(count(text, "STYLED_ITEM("), 4)
  let area = 5.0 * (2.0 * 6.5 * 0.5 * TAU - (0.6 + 0.5) * FRAC_PI_2)
  let i = read_text(text)
  assert_true(near(@tess.measure(i.parts[0].body).area, area, 1.0e-6))
}

///|
test "a body with nothing to cut is written as it is" {
  for entry in every_body() {
    let rounds = analytic_rounds(without_empty_spans(entry.1))
    assert_true(physical_equal(at_each_turn(rounds).0, rounds))
  }
}

///|
test "a curve's empty ends" {
  let points = [0.0, 0.0, 1.0, 2.0].map(x => hpoint(v3(x, x * x, 0.0), 1.0))
  let step = 4.0e-15
  let (knots, ctrl) = without_empty_ends(
    [0.0, 0.0, 0.0, step, 1.0, 1.0, 1.0],
    points,
  ).unwrap()
  assert_eq(knots, [step, step, step, 1.0, 1.0, 1.0])
  assert_eq(ctrl.length(), 3)
  assert_true(
    without_empty_ends([0.0, 0.0, 0.0, 0.25, 1.0, 1.0, 1.0], points) is None,
  )
}
