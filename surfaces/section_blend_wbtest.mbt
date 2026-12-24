// The blend's parts against numbers worked out by hand.

///|
fn flat_frames(y : Double, leave : @values.Vec3) -> Array[BlendFrame] raise {
  point_frames([v3(0.0, y, 0.0), v3(4.0, y, 0.0), v3(10.0, y, 0.0)], leave)
}

///|
test "stations lie at even arc length" {
  let frames = flat_frames(0.0, v3(0.0, 1.0, 0.0))
  assert_eq(frames.length(), 41)
  for i, f in frames {
    assert_true((f.p.x - i.to_double() * 0.25).abs() < 1.0e-12)
  }
  // half a circle of radius 2, as a record's spline has it
  let half = (0.5 : Double).sqrt()
  let edge : @brep.Edge = {
    curve: RationalSpline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], homogeneous=[
      { x: 2.0, y: 0.0, z: 0.0, w: 1.0, },
      { x: 2.0 * half, y: 2.0 * half, z: 0.0, w: half, },
      { x: 0.0, y: 2.0, z: 0.0, w: 1.0, },
    ]),
    nurbs: None,
    interval: (0.0, 1.0),
    vertices: (0, 1),
    tolerance: 1.0e-7,
    uses: [],
  }
  let m = Measured::of(edge)
  assert_true((m.length - @det.acos(-1.0)).abs() < 1.0e-10)
  let (p, _) = curve_at(edge.curve, m.at_length(m.length / 3.0))
  assert_true((p.x - 3.0.sqrt()).abs() < 1.0e-9 && (p.y - 1.0).abs() < 1.0e-9)
}

///|
test "the shape of a cylinder along its round way" {
  let surface : @brep.Surface = Cylinder(
    frame={
      origin: v3(0.0, 0.0, 0.0),
      x_axis: v3(1.0, 0.0, 0.0),
      y_axis: v3(0.0, 1.0, 0.0),
    },
    radius=5.0,
  )
  let p = v3(5.0, 0.0, 0.0)
  let f = frame_on(surface, v2(0.0, 0.0), p, v3(0.3, 2.0, 0.0), true)
  // curvature 1/5 towards the axis, and it turns by 1/25 back along the way
  assert_true((f.leave - v3(0.0, 1.0, 0.0)).len() < 1.0e-12)
  assert_true((f.bend - v3(-0.2, 0.0, 0.0)).len() < 1.0e-12)
  assert_true((f.change - v3(0.0, -0.04, 0.0)).len() < 1.0e-12)
}

///|
test "sections run the way of the one before" {
  let a = flat_frames(0.0, v3(0.0, 1.0, 0.0))
  let b = flat_frames(5.0, v3(0.0, 1.0, 0.0)).rev()
  assert_eq(section_turns([a, b, b]), Some([false, true, true]))
  let (u, v, net) = blend_net([a, b.rev()], (0, 0), (0.0, 0.0))
  assert_eq(u, [0.0, 0.0, 1.0, 1.0])
  assert_eq((v.length(), net.length()), (45, 2))
  let made = net_sheet(u, v, net)
  assert_true((@tess.measure(made.body).area - 50.0).abs() < 1.0e-9)
}

///|
test "lengths in messages" {
  assert_eq(mm_text(20.0), "20.000")
  assert_eq(mm_text(1.23456), "1.235")
  assert_eq(mm_text(0.000123), "1.2e-4")
}
