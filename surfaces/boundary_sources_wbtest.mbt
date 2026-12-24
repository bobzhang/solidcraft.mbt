// The original's tests of the curves of a network
// (solidcore/crates/solidcore-kernel/src/nurbs/network/sources.rs). Left out: the curve known
// only as where two surfaces meet, which is not followed here.

///|
fn near_to(a : @values.Vec3?, b : @values.Vec3, tol : Double) -> Bool {
  a is Some(a) && a.dist(b) <= tol
}

///|
fn line_piece(a : @values.Vec3, b : @values.Vec3) -> BnetPiece {
  { curve: Line(start=a, end=b), interval: (0.0, 1.0), }
}

///|
test "a chain of two lines runs by length" {
  let chain = bnet_chain(
    [
      line_piece(v3(0, 0, 0), v3(10, 0, 0)),
      line_piece(v3(10, 0, 0), v3(10, 5, 0)),
    ],
    sketch=true,
  )
  assert_true(near_to((chain.point)(0.5), v3(7.5, 0, 0), 1.0e-12))
  assert_true(near_to((chain.point)(0.8), v3(10, 2, 0), 1.0e-12))
  assert_true(near_to((chain.point)(1.0), v3(10, 5, 0), 1.0e-12))
  assert_true(chain.joints is [j] && (j - 10.0 / 15.0).abs() < 1.0e-12)
  guard chain.sharpest_joint is Some((at, angle)) else { fail("no joint") }
  assert_true(near_to(Some(at), v3(10, 0, 0), 1.0e-12))
  assert_true((angle - PI / 2.0).abs() < 1.0e-12)
}

///|
test "a half circle has a joint at its quarter" {
  let w = 0.5.sqrt()
  let half : BnetPiece = {
    curve: RationalSpline(knots=[0, 0, 0, 0.5, 0.5, 1, 1, 1], homogeneous=[
      { x: 1.0, y: 0.0, z: 0.0, w: 1.0, },
      { x: w, y: w, z: 0.0, w, },
      { x: 0.0, y: 1.0, z: 0.0, w: 1.0, },
      { x: -w, y: w, z: 0.0, w, },
      { x: -1.0, y: 0.0, z: 0.0, w: 1.0, },
    ]),
    interval: (0.0, 1.0),
  }
  let chain = bnet_chain([half], sketch=true)
  assert_true(chain.joints is [j] && (j - 0.5).abs() < 1.0e-9)
  assert_true(near_to((chain.point)(0.25), v3(w, w, 0), 1.0e-12))
  assert_true(near_to((chain.point)(0.75), v3(-w, w, 0), 1.0e-12))
}

///|
test "a conic of a body is followed as the spline of its arcs" {
  let frame : @brep.Frame = {
    origin: v3(1, 2, 3),
    x_axis: v3(0, 1, 0),
    y_axis: v3(0, 0, 1),
  }
  let piece = BnetPiece::of(Ellipse(frame~, radii=(5.0, 3.0)), (4.0, 0.5))
  let ellipse : @brep.Curve = Ellipse(frame~, radii=(5.0, 3.0))
  assert_eq(piece.breaks().length(), 2)
  assert_true(near_to(piece.along(0.0), curve_at(ellipse, 4.0).0, 1.0e-12))
  assert_true(near_to(piece.along(1.0), curve_at(ellipse, 0.5).0, 1.0e-12))
  for i in 0..<=20 {
    guard piece.along(i.to_double() / 20.0) is Some(p) else { fail("\{i}") }
    let (y, z) = ((p.y - 2.0) / 5.0, (p.z - 3.0) / 3.0)
    assert_true((y * y + z * z - 1.0).abs() < 1.0e-12 && p.x == 1.0)
  }
}

///|
test "a piece takes its tangent on its own side of a knot" {
  let curve : @brep.Curve = Spline(knots=[0, 0, 0.5, 1, 1], points=[
    v3(0, 0, 0),
    v3(1, 0, 0),
    v3(1, 1, 0),
  ])
  let way = (interval, at_end) => {
    ({ curve, interval, } : BnetPiece).tangent(at_end).bind(bnet_unit)
  }
  for at_end in [false, true] {
    assert_true(near_to(way((0.5, 0.0), at_end), v3(-1, 0, 0), 1.0e-9))
  }
  assert_true(near_to(way((0.0, 0.5), true), v3(1, 0, 0), 1.0e-9))
  assert_true(near_to(way((0.5, 1.0), false), v3(0, 1, 0), 1.0e-9))
  assert_true(near_to(way((1.0, 0.5), true), v3(0, -1, 0), 1.0e-9))
}

///|
test "sketch chains meet end to end and are capped" {
  let why = (pieces : Array[BnetPiece]) => {
    try bnet_chain(pieces, sketch=true) catch {
      BnetSource::Apart => "apart"
      BnetSource::Count => "count"
      _ => "other"
    } noraise {
      _ => "made"
    }
  }
  assert_eq(
    why([
      line_piece(v3(0, 0, 0), v3(10, 0, 0)),
      line_piece(v3(10, 1.0e-3, 0), v3(10, 5, 0)),
    ]),
    "apart",
  )
  let many = Array::makei(BNET_CHAIN_CURVES + 1, i => {
    line_piece(v3(i.to_double(), 0, 0), v3(i.to_double() + 1.0, 0, 0))
  })
  assert_eq(why(many), "count")
  let edges = bnet_chain(many, sketch=false)
  let end = (BNET_CHAIN_CURVES + 1).to_double()
  assert_true(near_to((edges.point)(1.0), v3(end, 0, 0), 1.0e-9))
  assert_eq(edges.joints.length(), BNET_CHAIN_CURVES)
}

///|
test "pieces refuse an interval that is no number" {
  let curve : @brep.Curve = Line(start=v3(0, 0, 0), end=v3(1, 0, 0))
  let nan = @double.not_a_number
  for interval in [(nan, 1.0), (0.0, nan), (0.0, @double.infinity)] {
    let refused = try BnetPiece::of(curve, interval) catch {
      BnetSource::NotEvaluated => true
      _ => false
    } noraise {
      _ => false
    }
    assert_true(refused)
  }
}

///|
test "a polyline of collinear points is their line" {
  let line = bnet_polyline([v3(0, 0, 0), v3(1, 0, 0), v3(3, 0, 0), v3(6, 0, 0)])
  for t in [0.0, 0.1, 0.5, 0.9, 1.0] {
    assert_true(near_to((line.point)(t), v3(6.0 * t, 0, 0), 1.0e-12))
  }
  let refused = try
    bnet_polyline([v3(0, 0, 0), v3(@double.not_a_number, 0, 0)])
  catch {
    BnetSource::NotFinite => true
    _ => false
  } noraise {
    _ => false
  }
  assert_true(refused)
}

///|
test "many points are thinned evenly by length" {
  let points = Array::makei(1000, i => v3(i.to_double(), 0, 0))
  let thin = bnet_resample(points, BNET_WIRE_POINTS)
  assert_eq(thin.length(), BNET_WIRE_POINTS)
  for i, p in thin {
    assert_true((p.x - 999.0 * i.to_double() / 399.0).abs() < 1.0e-9)
  }
}

///|
test "the frame of a plane" {
  let f = bnet_faces([
    {
      edge: line_piece(v3(0, 0, 0), v3(10, 0, 0)),
      surface: Plane(origin=v3(0, 0, 0), u_axis=v3(1, 0, 0), v_axis=v3(0, 1, 0)),
      trim: Spline(knots=[0, 0, 1, 1], points=[v2(0, 0), v2(10, 0)]),
      along: false,
    },
  ])
  guard f(v3(5, 0, 0), v3(1, 0, 0)) is Some(frame) else { fail("no frame") }
  assert_true(near_to(Some(frame.normal), v3(0, 0, 1), 1.0e-12))
  assert_true(near_to(Some(frame.outward), v3(0, 1, 0), 1.0e-12))
  let (tt, tb, bb) = frame.form
  assert_true(tt.abs() < 1.0e-12 && tb.abs() < 1.0e-12 && bb.abs() < 1.0e-12)
}

///|
test "the frame of a cylinder" {
  let f = bnet_faces([
    {
      edge: line_piece(v3(0, 10, 0), v3(10, 10, 0)),
      surface: Cylinder(
        frame={ origin: v3(0, 0, 0), x_axis: v3(0, 1, 0), y_axis: v3(0, 0, 1), },
        radius=10.0,
      ),
      trim: Spline(knots=[0, 0, 1, 1], points=[v2(0, 0), v2(0, 10)]),
      along: true,
    },
  ])
  for x in [1.0, 5.0, 9.0] {
    guard f(v3(x, 10, 0), v3(1, 0, 0)) is Some(frame) else { fail("\{x}") }
    assert_true(near_to(Some(frame.normal), v3(0, 1, 0), 1.0e-9))
    assert_true(near_to(Some(frame.outward), v3(0, 0, 1), 1.0e-9))
    let (tt, tb, bb) = frame.form
    assert_true(tt.abs() < 1.0e-9 && tb.abs() < 1.0e-9)
    assert_true((bb + 0.1).abs() < 1.0e-9)
  }
}

///|
test "the frame of a sphere is refused at its pole" {
  // the quarter of a quarter turn of a meridian: a biquadratic net round the pole at the top
  let w = 0.5.sqrt()
  let ring = (r : Double, z : Double, k : Double) => {
    let p = (x : Double, y : Double, w : Double) => {
      (
        { x: x * r * w * k, y: y * r * w * k, z: z * w * k, w: w * k, } :
        @geom.HPoint)
    }
    [p(1, 0, 1), p(1, 1, w), p(0, 1, 1)]
  }
  let rows = [ring(10, 0, 1), ring(10, 10, w), ring(0, 10, 1)]
  let surface : @brep.Surface = RationalSpline(
    u_knots=[0, 0, 0, 1, 1, 1],
    v_knots=[0, 0, 0, 1, 1, 1],
    // u round the axis, v up the meridian
    homogeneous=Array::makei(3, i => Array::makei(3, j => rows[j][i])),
  )
  let f = bnet_faces([
    {
      edge: BnetPiece::of(
        Circle(
          frame={
            origin: v3(0, 0, 0),
            x_axis: v3(1, 0, 0),
            y_axis: v3(0, 0, 1),
          },
          radius=10.0,
        ),
        (0.0, PI / 2.0),
      ),
      surface,
      trim: Spline(knots=[0, 0, PI / 2.0, PI / 2.0], points=[v2(0, 0), v2(0, 1)]),
      along: false,
    },
  ])
  let mid = v3(10.0 * w, 0, 10.0 * w)
  guard f(mid, v3(-w, 0, w)) is Some(frame) else { fail("no frame") }
  assert_true((frame.normal.dot(mid.scale(0.1)).abs() - 1.0).abs() < 1.0e-9)
  assert_true(f(v3(0, 0, 10), v3(-1, 0, 0)) is None)
}
