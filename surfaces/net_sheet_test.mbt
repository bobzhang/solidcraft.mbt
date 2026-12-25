// The tests of `solidcore-ops/src/net_sheet_tests.rs` on what this package shows of a sheet.

///|
fn net_rows(
  rows : Array[Array[(Double, Double, Double)]],
) -> Array[Array[@values.Vec3]] {
  rows.map(r => r.map(p => { x: p.0, y: p.1, z: p.2, }))
}

///|
fn net_built(
  degree : (Int32, Int32),
  points : Array[Array[@values.Vec3]],
  knots? : (Array[Double], Array[Double]),
  weights? : Array[Array[Double]],
) -> @brep.Brep raise {
  match @surfaces.sheet_from_net(degree, points, knots?, weights?) {
    Sheet(made) => made.body
    Refusal(why) => fail("\{why.code}: \{why.words}")
  }
}

///|
fn net_code(
  degree : (Int32, Int32),
  points : Array[Array[@values.Vec3]],
  knots? : (Array[Double], Array[Double]),
  weights? : Array[Array[Double]],
) -> String raise {
  match @surfaces.sheet_from_net(degree, points, knots?, weights?) {
    Sheet(_) => "built"
    Refusal(why) => why.code
  }
}

///|
fn net_square() -> Array[Array[@values.Vec3]] {
  net_rows([[(0, 0, 0), (0, 10, 0)], [(10, 0, 0), (10, 10, 0)]])
}

///|
test "a plane net is its square bit for bit" {
  let p = net_square()
  let body = net_built((1, 1), p)
  @debug.assert_eq((body.edges.length(), body.vertices.length()), (4, 4))
  guard body.faces[0].surface is Spline(u_knots~, v_knots~, points~) else {
    fail("no plain spline")
  }
  assert_true(points == p)
  @debug.assert_eq((u_knots, v_knots), ([0, 0, 1, 1], [0, 0, 1, 1]))
}

///|
test "given knots are the face's knots" {
  let (x, z) = ([0.0, 1.5, 6.5, 10.0], [0.0, 0.0, 3.0, 10.0])
  let p = net_rows(Array::makei(4, i => [(x[i], 0.0, z[i]), (x[i], 5.0, z[i])]))
  let u = [0.0, 0, 0, 0.3, 1, 1, 1]
  let body = net_built((2, 1), p, knots=(u, [0, 0, 1, 1]))
  guard body.faces[0].surface is Spline(u_knots~, ..) else {
    fail("no plain spline")
  }
  @debug.assert_eq(u_knots, u)
}

///|
let net_half : Double = 0.7071067811865476

///|
test "a sphere octant has a pole and no edge there" {
  let r = 10.0
  let p = net_rows([
    [(r, 0, 0), (r, r, 0), (0, r, 0)],
    [(r, 0, r), (r, r, r), (0, r, r)],
    [(0, 0, r), (0, 0, r), (0, 0, r)],
  ])
  let w = [1.0, net_half, 1.0]
  let body = net_built((2, 2), p, weights=w.map(a => w.map(b => a * b)))
  @debug.assert_eq((body.edges.length(), body.vertices.length()), (3, 3))
}

///|
test "a crease is built" {
  let p = net_rows([
    [(0, 0, 0), (0, 4, 0)],
    [(5, 0, 0), (5, 4, 0)],
    [(5, 0, 5), (5, 4, 5)],
  ])
  let body = net_built((1, 1), p, knots=([0, 0, 0.5, 1, 1], [0, 0, 1, 1]))
  @debug.assert_eq((body.edges.length(), body.vertices.length()), (4, 4))
}

///|
test "unclamped knots are clamped to the same surface" {
  let x = [0.0, 6.0, 12.0, 30.0]
  let z = [0.0, 6.0, -6.0, 12.0]
  let p = net_rows(
    Array::makei(4, i => [(x[i], 0.0, z[i]), (x[i], 10.0, z[i])]),
  )
  let body = net_built(
    (3, 1),
    p,
    knots=(Array::makei(8, i => i.to_double()), [0, 0, 1, 1]),
  )
  guard body.faces[0].surface is Spline(u_knots~, points~, ..) else {
    fail("no plain spline")
  }
  @debug.assert_eq(u_knots, [3, 3, 3, 3, 4, 4, 4, 4])
  let mix = [
    [1.0 / 6.0, 4.0 / 6.0, 1.0 / 6.0, 0.0],
    [0.0, 2.0 / 3.0, 1.0 / 3.0, 0.0],
    [0.0, 1.0 / 3.0, 2.0 / 3.0, 0.0],
    [0.0, 1.0 / 6.0, 4.0 / 6.0, 1.0 / 6.0],
  ]
  for i, a in mix {
    let of = (v : Array[Double]) => {
      a[0] * v[0] + a[1] * v[1] + a[2] * v[2] + a[3] * v[3]
    }
    assert_true((points[i][0].x - of(x)).abs() < 1.0e-12)
    assert_true((points[i][0].z - of(z)).abs() < 1.0e-12)
  }
}

///|
test "a full circle net closes on one seam" {
  let ring = [
    (1.0, 0.0),
    (1.0, 1.0),
    (0.0, 1.0),
    (-1.0, 1.0),
    (-1.0, 0.0),
    (-1.0, -1.0),
    (0.0, -1.0),
    (1.0, -1.0),
    (1.0, 0.0),
  ]
  let p = net_rows(
    ring.map(a => {
      [(10.0 * a.0, 10.0 * a.1, 0.0), (10.0 * a.0, 10.0 * a.1, 20.0)]
    }),
  )
  let w = Array::makei(9, i => {
    if i % 2 == 0 {
      [1.0, 1.0]
    } else {
      [net_half, net_half]
    }
  })
  let u = [0.0, 0, 0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1, 1, 1]
  let body = net_built((2, 1), p, knots=(u, [0, 0, 1, 1]), weights=w)
  @debug.assert_eq((body.edges.length(), body.vertices.length()), (3, 2))
}

///|
test "a collapsed row is a pole" {
  let p = net_rows([[(0, 0, 0), (10, 0, 0)], [(0, 10, 0), (0, 10, 0)]])
  let body = net_built((1, 1), p)
  @debug.assert_eq((body.edges.length(), body.vertices.length()), (3, 3))
}

///|
test "refusals have their codes" {
  let square = net_square()
  let k = [0.0, 0, 1, 1]
  let big = net_rows(
    Array::makei(257, i => {
      Array::makei(256, j => (i.to_double(), j.to_double(), 0.0))
    }),
  )
  @debug.assert_eq(net_code((1, 1), big), "too_many_points")
  let long = net_rows(
    Array::makei(16385, i => {
      [(i.to_double(), 0.0, 0.0), (i.to_double(), 1.0, 0.0)]
    }),
  )
  @debug.assert_eq(net_code((1, 1), long), "too_many_points")
  @debug.assert_eq(net_code((2, 1), square), "count")
  @debug.assert_eq(net_code((0, 1), square), "degree")
  @debug.assert_eq(net_code((17, 1), square), "degree")
  let with_u = (u : Array[Double]) => Some((u, k))
  @debug.assert_eq(
    net_code((1, 1), square, knots?=with_u([0, 1, 1])),
    "knot_count",
  )
  @debug.assert_eq(
    net_code((1, 1), square, knots?=with_u([0, 1, 0.5, 1])),
    "knots",
  )
  @debug.assert_eq(
    net_code((1, 1), square, knots?=with_u([0, 0, 0, 0])),
    "empty_domain",
  )
  let far = net_rows([[(0, 0, 0), (0, 10, 0)], [(10, 0, 0), (10, 10, 1.0e10)]])
  @debug.assert_eq(net_code((1, 1), far), "point")
  let nan = net_rows([
    [(0, 0, 0), (@double.not_a_number, 10, 0)],
    [(10, 0, 0), (10, 10, 0)],
  ])
  @debug.assert_eq(net_code((1, 1), nan), "point")
  @debug.assert_eq(net_code((1, 1), square, weights=[[1, 1], [1, 0]]), "weight")
  @debug.assert_eq(net_code((1, 1), square, weights=[[1, 1]]), "ragged")
  let ragged = net_rows([[(0, 0, 0), (0, 10, 0)], [(10, 0, 0)]])
  @debug.assert_eq(net_code((1, 1), ragged), "ragged")
  let three = net_rows([
    [(0, 0, 0), (0, 4, 0)],
    [(5, 0, 0), (5, 4, 0)],
    [(9, 0, 0), (9, 4, 0)],
  ])
  @debug.assert_eq(
    net_code((1, 1), three, knots?=with_u([0, 0, 0.5, 0.5 + 1.0e-14, 1])),
    "knots_too_close",
  )
  @debug.assert_eq(
    net_code((1, 1), three, knots?=with_u([0, 0, 0.5, 0.5 + 1.0e-9, 1])),
    "knots_too_close",
  )
  let four = net_rows([
    [(0, 0, 0), (0, 4, 0)],
    [(3, 0, 0), (3, 4, 0)],
    [(6, 0, 0), (6, 4, 0)],
    [(9, 0, 0), (9, 4, 0)],
  ])
  @debug.assert_eq(
    net_code((1, 1), four, knots?=with_u([0, 0, 0.5, 0.5, 1, 1])),
    "split_knot",
  )
  let line = net_rows([[(0, 0, 0), (5, 0, 0)], [(10, 0, 0), (15, 0, 0)]])
  @debug.assert_eq(net_code((1, 1), line), "degenerate")
  let pinched = net_rows([
    [(0, 0, 0), (0, 10, 0)],
    [(5, 5, 0), (5, 5, 0)],
    [(10, 0, 0), (10, 10, 0)],
  ])
  @debug.assert_eq(net_code((1, 1), pinched), "internal_pole")
  let folded = net_rows([
    [(0, 0, 0), (0, 10, 0)],
    [(10, 0, 0), (10, 10, 0)],
    [(0, 0, 1), (0, 10, 1)],
  ])
  @debug.assert_eq(net_code((2, 1), folded), "invalid_sheet")
}

///|
test "knots kept apart are the face's" {
  let four = net_rows([
    [(0, 0, 0), (0, 4, 0)],
    [(3, 0, 0), (3, 4, 0)],
    [(6, 0, 0), (6, 4, 0)],
    [(9, 0, 0), (9, 4, 0)],
  ])
  let given = [0.0, 0, 0.5, 0.5 + 2.0e-8, 1, 1]
  let body = net_built((1, 1), four, knots=(given, [0, 0, 1, 1]))
  guard body.faces[0].surface is Spline(u_knots~, ..) else {
    fail("no plain spline")
  }
  @debug.assert_eq(u_knots, given)
}

///|
test "a long thin box has four sides and no pole" {
  let body = net_built(
    (1, 1),
    net_square(),
    knots=([0, 0, 0.01, 0.01], [0, 0, 1.0e5, 1.0e5]),
  )
  @debug.assert_eq((body.edges.length(), body.vertices.length()), (4, 4))
}

///|
/// A tube round z of radius 9 whose last row stands `off` the first (the app's answers).
fn open_tube(off : @values.Vec3) -> Array[Array[@values.Vec3]] {
  Array::makei(8, a => {
    Array::makei(2, b => {
      let turn = 2.0 * 3.141592653589793 * a.to_double() / 7.0
      let at : @values.Vec3 = {
        x: 9.0 * @det.cos(turn),
        y: if a == 7 {
          0.0
        } else {
          9.0 * @det.sin(turn)
        },
        z: b.to_double() * 8.0,
      }
      if a == 7 {
        { x: at.x + off.x, y: at.y + off.y, z: at.z + off.z, }
      } else {
        at
      }
    })
  })
}

///|
test "sides that lie on each other but close no seam are refused" {
  let refused = (off : @values.Vec3) => {
    match @surfaces.sheet_from_net((3, 1), open_tube(off)) {
      Refusal(r) => r.words
      Sheet(_) => ""
    }
  }
  let words = "the sheet fails the body check: Bad Surf Coincidence at Seam"
  for x in [1.0e-7, 1.1e-6, 1.2e-5] {
    assert_eq(refused({ x, y: 0.0, z: 0.0, }), words)
  }
  // Slid along the seam, they still share a stretch.
  assert_eq(refused({ x: 0.0, y: 0.0, z: 3.0, }), words)
  for x in [0.0, 5.0e-9, 3.0e-5, 1.0e-4] {
    assert_eq(refused({ x, y: 0.0, z: 0.0, }), "")
  }
}
