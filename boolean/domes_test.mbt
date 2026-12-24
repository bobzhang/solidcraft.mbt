// Not a port: domed bodies against everything else. The cases carry SolidCraft's own numbers
// for the same designs, as its web app measured them.

///|
/// A straight outline's knots and points.
fn stroke(
  a : (Double, Double),
  b : (Double, Double),
) -> (Array[Double], Array[(Double, Double, Double)]) {
  ([0.0, 0.0, 1.0, 1.0], [(a.0, a.1, 1.0), (b.0, b.1, 1.0)])
}

///|
/// The outline of a slot about the origin, in one piece: half circles of radius `b` about
/// `(±a, 0)`, as points and weights.
fn slot(
  a : Double,
  b : Double,
) -> (Array[Double], Array[(Double, Double, Double)]) {
  let w = 0.5.sqrt()
  let points : Array[(Double, Double, Double)] = []
  let add = (x : Double, y : Double, w : Double) => points.push((x, y, w))
  add(-a, -b, 1.0)
  add(0.0, -b, 1.0)
  add(a, -b, 1.0)
  add(a + b, -b, w)
  add(a + b, 0.0, 1.0)
  add(a + b, b, w)
  add(a, b, 1.0)
  add(0.0, b, 1.0)
  add(-a, b, 1.0)
  add(-a - b, b, w)
  add(-a - b, 0.0, 1.0)
  add(-a - b, -b, w)
  add(-a, -b, 1.0)
  (
    [
      0.0, 0.0, 0.0, 1.0, 1.0, 1.5, 1.5, 2.0, 2.0, 3.0, 3.0, 3.5, 3.5, 4.0, 4.0,
      4.0,
    ],
    points,
  )
}

///|
/// What is under a dome of a height over an outline about the origin, at height `z`: a face
/// for each run of the outline, all with a corner at the apex, and the flat below.
fn button(
  runs : Array[(Array[Double], Array[(Double, Double, Double)])],
  z : Double,
  high : Double,
) -> Body raise {
  let n = runs.length()
  let half = 0.5.sqrt()
  let near = 2.0e-5
  let line = (a : (Double, Double), b : (Double, Double), t : Double) => {
    @brep.Curve2::Spline(knots=[0.0, 0.0, t, t], points=[
      { x: a.0, y: a.1, },
      { x: b.0, y: b.1, },
    ])
  }
  let hom = (x : Double, y : Double, z : Double, w : Double) => {
    ({ x: x * w, y: y * w, z: z * w, w, } : @geom.HPoint)
  }
  let quarter = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let up = (p : (Double, Double, Double)) => {
    [
      hom(p.0, p.1, z, p.2),
      hom(p.0, p.1, z + high, p.2 * half),
      hom(0.0, 0.0, z + high, p.2),
    ]
  }
  // edges: the rims, then the lines up from where each starts
  let faces : Array[@brep.Face] = []
  let edges : Array[@brep.Edge] = []
  let vertices : Array[@brep.Vertex] = []
  let floor = []
  for i, r in runs {
    let (knots, points) = r
    let top = knots[knots.length() - 1]
    vertices.push({ point: at(points[0].0, points[0].1, z), tolerance: near, })
    edges.push({
      curve: RationalSpline(
        knots~,
        homogeneous=points.map(p => hom(p.0, p.1, z, p.2)),
      ),
      nurbs: None,
      interval: (0.0, top),
      vertices: (i, (i + 1) % n),
      tolerance: near,
      uses: [
        { face: i, loop_: 0, position: 0, upper: false, },
        { face: n, loop_: 0, position: n - 1 - i, upper: true, },
      ],
    })
    faces.push({
      surface: RationalSpline(
        u_knots=knots,
        v_knots=quarter,
        homogeneous=points.map(up),
      ),
      nurbs: None,
      domain: ((0.0, top), (0.0, 1.0)),
      loops: [
        Edges(edges=[
          { edge: i, forward: true, pcurve: line((0.0, 0.0), (top, 0.0), top), },
          {
            edge: n + (i + 1) % n,
            forward: true,
            pcurve: line((top, 0.0), (top, 1.0), 1.0),
          },
          {
            edge: n + i,
            forward: false,
            pcurve: line((0.0, 0.0), (0.0, 1.0), 1.0),
          },
        ]),
      ],
    })
  }
  for i, r in runs {
    edges.push({
      curve: RationalSpline(knots=quarter, homogeneous=up(r.1[0])),
      nurbs: None,
      interval: (0.0, 1.0),
      vertices: (i, n),
      tolerance: near,
      uses: [
        { face: (i + n - 1) % n, loop_: 0, position: 1, upper: false, },
        { face: i, loop_: 0, position: 2, upper: true, },
      ],
    })
  }
  vertices.push({ point: at(0.0, 0.0, z + high), tolerance: near, })
  // the floor looks down: x is the plane's v
  for i in 0..<n {
    let k = n - 1 - i
    let (knots, points) = runs[k]
    floor.push(
      (
        {
          edge: k,
          forward: false,
          pcurve: RationalSpline(
            knots~,
            homogeneous=points.map(p => @values.vec3(p.1 * p.2, p.0 * p.2, p.2)),
          ),
        } : @brep.OrientedEdge),
    )
  }
  faces.push({
    surface: Plane(origin=at(0.0, 0.0, z), u_axis=still.y, v_axis=still.x),
    nurbs: None,
    domain: ((-100.0, 100.0), (-100.0, 100.0)),
    loops: [Edges(edges=floor)],
  })
  // (numbered as a record's edges and corners are)
  let body : @brep.Brep = {
    version: 5,
    tolerance: near,
    regions: [{ shells: [0], void_: false, }, { shells: [0], void_: false, }],
    shells: [
      Faces(faces=Array::makei(n + 1, face => { face, forward: true, }), wires=[]),
    ],
    faces,
    edges,
    vertices,
  }
  as_body(@boolean.part(body, [1]).brep)
}

///|
/// A column with a dome on top: its outline a polygon, or a slot.
fn domed(
  corners : Array[(Double, Double)],
  round : (Double, Double),
  tall : Double,
  high : Double,
) -> Body raise {
  let v = (p : (Double, Double)) => ({ x: p.0, y: p.1, } : @values.Vec2)
  let n = corners.length()
  let (outline, runs) = if n > 0 {
    (
      @values.Loop2::polygon(corners.map(v)),
      corners.mapi((i, p) => stroke(p, corners[(i + 1) % n])),
    )
  } else {
    let (a, b) = round
    (
      (
        {
          segs: [
            Line(a=v((-a, -b)), b=v((a, -b))),
            Arc(center=v((a, 0.0)), radius=b, start=-0.5 * PI, sweep=PI),
            Line(a=v((a, b)), b=v((-a, b))),
            Arc(center=v((-a, 0.0)), radius=b, start=0.5 * PI, sweep=PI),
          ],
        } : @values.Loop2),
      [slot(a, b)],
    )
  }
  let column = as_body(
    @extrude.extrude_region(
      { origin: at(0.0, 0.0, 0.0), x: still.x, y: still.y, },
      { outer: outline, holes: [], },
      0.0,
      tall,
      one_curve=(_, _) => false,
    ).brep,
  )
  as_body(run(column, button(runs, tall, high), Union))
}

///|
test "domes over slots, cut, bored and joined, as the app has them" {
  let (x, y, z) = (still.x, still.y, still.z)
  let aslant = at(0.5.sqrt(), 0.0, 0.5.sqrt())
  let cases : Array[
    (
      (Double, Double, Double, Double),
      Body,
      @boolean.Op,
      Double,
      Double,
      String,
    ),
  ] = [
    (
      (12.5, 7.0, 5.5, 5.0),
      rod(at(1.0, 1.0, -20.0), z, 1.0, 60.0),
      Difference,
      4418.67297247,
      1764.85918653,
      "7 16 11",
    ),
    (
      (10.0, 6.5, 10.5, 3.0),
      block(at(-3.25, -40.0, 10.5), at(2.5, 80.0, 40.0)),
      Difference,
      4832.69097583,
      1765.45654416,
      "11 24 15",
    ),
    (
      (10.5, 4.0, 10.5, 1.0),
      rod(at(-40.0, 0.0, 11.0), x, 1.5, 80.0),
      Union,
      2877.0999242,
      1685.12336815,
      "11 23 15",
    ),
    (
      (13.0, 4.5, 12.0, 12.0),
      rod(at(6.5, -40.0, 24.0), y, 4.0, 80.0),
      Difference,
      5868.19820079,
      2119.48653669,
      "7 14 10",
    ),
    (
      (9.0, 6.0, 5.5, 12.0),
      block(at(-40.0, -40.0, 11.5), at(80.0, 80.0, 30.0)),
      Difference,
      3620.07069082,
      1416.52318894,
      "7 14 9",
    ),
    (
      (6.0, 6.5, 10.5, 12.0),
      block(at(0.0, 1.0, 10.5), at(40.0, 40.0, 40.0)),
      Difference,
      4881.3872288,
      1752.56301842,
      "9 20 13",
    ),
    (
      (13.5, 9.0, 12.0, 5.0),
      rod(at(-12.0, 0.0, 4.5), aslant, 2.0, 40.0),
      Intersection,
      221.482376979,
      251.144259863,
      "3 5 4",
    ),
  ]
  for c in cases {
    let (a, b, tall, high) = c.0
    assert_eq(app(domed([], (a, b), tall, high), c.1, c.2, c.3, c.4), c.5)
  }
}

///|
test "domes over polygons, bored, cut and joined, as the app has them" {
  let sheets = domed(sides(12.0, 4.5), (0.0, 0.0), 11.0, 12.0)
  inspect(
    app(
      sheets,
      rod(at(0.0, 0.0, 17.0), still.z, 3.5, 60.0),
      Difference,
      3912.86043103,
      1698.58138387,
    ),
    content="11 23 14",
  )
  inspect(
    app(
      domed(sides(8.5, 9.0), (0.0, 0.0), 6.5, 8.0),
      rod(at(0.5, -40.0, 10.5), still.y, 1.5, 80.0),
      Union,
      4077.17329387,
      1945.1334995,
    ),
    content="13 22 13",
  )
  inspect(
    app(
      domed(sides(10.0, 6.0), (0.0, 0.0), 12.0, 1.0),
      ball(at(0.0, 1.0, 13.0), 1.5),
      Difference,
      3033.0921008,
      1266.75413497,
    ),
    content="10 22 14",
  )
  let s = 5.196152
  let six = [
    (6.0, 0.0),
    (3.0, s),
    (-3.0, s),
    (-6.0, 0.0),
    (-3.0, -s),
    (3.0, -s),
  ]
  inspect(
    app(
      domed(six, (0.0, 0.0), 9.5, 12.0),
      block(at(-1.5, -1.5, 15.5), at(3.0, 3.0, 6.0)),
      Difference,
      1585.58429174,
      861.426233218,
    ),
    content="18 42 26",
  )
}

///|
test "domes against domes that share their apex, as the app has them" {
  // the crossing passes the apex by ways that no single form of either tells
  let none : Array[(Double, Double)] = []
  let wedge = (w : Double, d : Double) => [(-w, -d), (w, -d), (0.0, 2.0 * d)]
  let two = (a : Body, b : Body, up : Double, turn : Double) => {
    let (s, c) = @det.sin_cos(turn * PI / 180.0)
    (
      a,
      b.moved({
        x: at(c, s, 0.0),
        y: at(-s, c, 0.0),
        z: still.z,
        at: at(0.0, 0.0, up),
      }),
    )
  }
  let (a, b) = two(
    domed(none, (9.0, 9.0), 9.5, 0.5),
    domed(none, (9.0, 8.0), 8.0, 0.5),
    1.5,
    90.0,
  )
  inspect(app(a, b, Union, 7363.7946305, 2588.49407384), content="14 29 17")
  let (a, b) = two(
    domed(none, (12.0, 7.5), 5.0, 1.0),
    domed(wedge(6.0, 7.0), (0.0, 0.0), 6.0, 1.0),
    -1.0,
    90.0,
  )
  inspect(app(a, b, Intersection, 714.0, 544.58042491), content="7 12 7")
  let (a, b) = two(
    domed(none, (14.0, 7.5), 10.0, 1.0),
    domed(wedge(8.0, 7.0), (0.0, 0.0), 9.0, 1.0),
    1.0,
    30.0,
  )
  inspect(app(a, b, Union, 6535.35849471, 2367.47200935), content="18 37 21")
  let (a, b) = two(
    domed(wedge(9.0, 6.5), (0.0, 0.0), 11.5, 12.0),
    domed(sides(10.0, 5.5), (0.0, 0.0), 9.0, 12.0),
    2.5,
    45.0,
  )
  inspect(
    app(a, b, Difference, 1068.10333983, 1388.29107829),
    content="17 36 19",
  )
}

///|
test "domed columns against themselves" {
  // the dome of one runs into the wall of the other along the rim they share
  let columns = [
    domed([], (6.0, 4.0), 3.0, 5.0),
    domed(sides(8.0, 4.0), (0.0, 0.0), 3.0, 5.0),
  ]
  for a in columns {
    let (v, s) = @boolean.measure(a.brep)
    for op in [@boolean.Op::Union, Intersection] {
      let b = run(a, a, op)
      let (w, t) = @boolean.measure(b)
      assert_near(w, v, 1.0e-9 * v)
      assert_near(t, s, 1.0e-9 * s)
      assert_eq(b.faces.length(), a.brep.faces.length())
    }
    assert_true(@boolean.boolean(a.brep, a.brep, Difference).body is None)
  }
}

///|
test "a dome halved through its apex, and put together again" {
  // under it lies two thirds of what is under the lid (a quarter ellipse, x² over the height)
  let cap = button([slot(9.0, 5.0)], 2.0, 6.0)
  let whole = 2.0 / 3.0 * 6.0 * (180.0 + 25.0 * PI)
  let (v, area) = @boolean.measure(cap.brep)
  assert_near(v, whole, 1.0e-9 * whole)
  for turn in [0.0, 0.3, 1.0, 0.5 * PI] {
    let (s, c) = @det.sin_cos(turn)
    let side = block(at(0.0, -40.0, -40.0), at(80.0, 80.0, 80.0)).moved({
      x: at(c, s, 0.0),
      y: at(-s, c, 0.0),
      z: still.z,
      at: at(0.0, 0.0, 0.0),
    })
    let one = as_body(run(cap, side, Difference))
    let two = as_body(run(cap, side, Intersection))
    for h in [one, two] {
      assert_near(@boolean.measure(h.brep).0, 0.5 * whole, 1.0e-8 * whole)
      assert_true(agree(h.brep))
    }
    let again = run(one, two, Union)
    let (w, b) = @boolean.measure(again)
    assert_near(w, whole, 1.0e-8 * whole)
    assert_near(b, area, 1.0e-7 * area)
    assert_eq(again.faces.length(), 2)
  }
}

///|
test "damaged domes are refused or give a sound body" {
  let rng = { state: 77, }
  let whole = button([slot(9.0, 5.0)], 2.0, 6.0).brep.to_json()
  let tool = block(at(-3.0, -3.0, 5.0), at(20.0, 20.0, 9.0))
  let mut read = 0
  for _ in 0..<120 {
    let brep = @brep.Brep::from_json(rng.damage(whole)) catch { _ => continue }
    read += 1
    let out = @boolean.boolean(brep, tool.brep, Difference) catch {
      _ => continue
    }
    if out.body is Some(b) {
      b.validate()
      assert_true(@boolean.measure(b).0 > 0.0)
    }
  }
  assert_true(read > 15, msg="\{read} read")
}
