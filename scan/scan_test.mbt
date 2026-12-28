// Ported from the tests of `crates/feature-mesh-fit/src/scan_frame.rs`, `ops/scan_align.rs` and
// `crates/engine/src/cmd/scan_align.rs`.

///|
fn p(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn apart(a : @values.Vec3, b : @values.Vec3) -> Double {
  let d = a - b
  (d.x * d.x + d.y * d.y + d.z * d.z).sqrt()
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn refused(work : () -> Unit raise) -> String {
  try {
    work()
    "allowed"
  } catch {
    @scan.Refused(why) => why
    _ => "another error"
  }
}

///|
/// The place is a turn and a shift: right angles, no scale, not mirrored.
fn assert_rigid(m : @joints.Mat) -> Unit raise {
  let axes = [m.axis(0), m.axis(1), m.axis(2)]
  for i, a in axes {
    for j, b in axes {
      assert_true(
        (dot(a, b) - (if i == j { 1.0 } else { 0.0 })).abs() < 1.0e-12,
      )
    }
  }
  let (x, y, z) = (axes[0], axes[1], axes[2])
  let turned = x.x * (y.y * z.z - y.z * z.y) -
    x.y * (y.x * z.z - y.z * z.x) +
    x.z * (y.x * z.y - y.y * z.x)
  assert_true((turned - 1.0).abs() < 1.0e-12)
}

///|
test "a tilted scan is laid on the design's axes" {
  let own = @scan.Frame::new(
    p(125.5, -42.25, 88),
    x=p(0, 1, -0.5),
    z=p(1, 2, 3),
  )
  let at = (x : Double, y : Double, z : Double) => {
    own.origin + own.x.scale(x) + own.y.scale(y) + own.z.scale(z)
  }
  let samples = [at(10, 5, 0), at(30, 5, 0), at(30, 20, 0), at(10, 20, 0)]
  let plane = @scan.fit_plane(samples, 1.0e-6)
  assert_true(plane.planar && plane.samples == 4)
  assert_true(plane.rms < 1.0e-12 && plane.farthest < 1.0e-12)
  // The picks of the direction and the origin are off the plane.
  let made = @scan.align(
    plane,
    Between(at(2, -4, 3.5), at(17, -4, -1.2)),
    at(0, 0, 4.25),
    flip_normal=dot(plane.normal, own.z) < 0,
  )
  assert_true((made.off_plane - 4.25).abs() < 1.0e-12)
  assert_true(apart(made.source.origin, own.origin) < 1.0e-12)
  assert_rigid(made.place)
  assert_true(apart(made.place.point(own.origin), p(0, 0, 0)) < 1.0e-11)
  assert_true(apart(made.place.vector(own.z), p(0, 0, 1)) < 1.0e-12)
  assert_true(apart(made.place.vector(own.x), p(1, 0, 0)) < 1.0e-12)
  let moved = samples.map(q => made.place.point(q))
  for i, a in moved {
    assert_true(a.z.abs() < 1.0e-11)
    for j, b in moved {
      assert_true((apart(a, b) - apart(samples[i], samples[j])).abs() < 1.0e-11)
    }
  }
}

///|
test "points that aren't flat say how far off they are" {
  let samples = [
    p(-10, -10, 0.1),
    p(10, -10, -0.1),
    p(10, 10, 0.1),
    p(-10, 10, -0.1),
    p(0, 0, -0.5),
    p(0, 0, 0.2),
    p(5, -5, 0.15),
    p(-5, 5, 0.15),
  ]
  let fit = @scan.fit_plane(samples, 1.0e-3)
  assert_false(fit.planar)
  let off = samples.map(q => dot(fit.normal, q - fit.origin).abs())
  let farthest = off.iter().fold(init=0.0, (a, b) => Double::max(a, b))
  let squares = off.iter().fold(init=0.0, (sum, x) => sum + x * x)
  assert_true((fit.farthest - farthest).abs() < 1.0e-12)
  assert_true((fit.rms - (squares / 8).sqrt()).abs() < 1.0e-12)
  assert_true(fit.farthest > 0.4)
}

///|
test "turning the plane or the direction round never mirrors" {
  let plane = @scan.plane(p(1, 2, 3), p(0, 0, 1))
  for flip_normal in [false, true] {
    for flip_direction in [false, true] {
      let made = @scan.align(
        plane,
        Along(p(1, 0, 0)),
        p(1, 2, 3),
        flip_normal~,
        flip_direction~,
      )
      assert_rigid(made.place)
      let side = if flip_direction { -1.0 } else { 1.0 }
      assert_true(apart(made.place.point(p(2, 2, 3)), p(side, 0, 0)) < 1.0e-12)
    }
  }
}

///|
test "picks that give no frame are refused" {
  let up = @scan.plane(p(0, 0, 0), p(0, 0, 1))
  let align = (way : @scan.Direction) => {
    refused(() => @scan.align(up, way, p(0, 0, 0)) |> ignore)
  }
  let fit = (points : Array[@values.Vec3]) => {
    refused(() => @scan.fit_plane(points, 1.0e-6) |> ignore)
  }
  let nan = @double.not_a_number
  let line = "plane fit points are coincident or collinear"
  assert_eq(
    fit([p(0, 0, 0), p(1, 0, 0)]),
    "plane fit requires at least 3 points",
  )
  assert_eq(fit([p(1, 1, 1), p(1, 1, 1), p(1, 1, 1), p(1, 1, 1)]), line)
  assert_eq(fit([p(0, 0, 0), p(5, 0, 0), p(10, 0, 0)]), line)
  assert_eq(
    fit([p(0, 0, 0), p(1, 0, 0), p(0, nan, 0)]),
    "plane fit points must be finite",
  )
  assert_eq(
    fit([p(1.0e300, 0, 0), p(-1.0e300, 0, 0), p(0, 1.0e300, 0)]),
    "fitted plane is not finite",
  )
  assert_eq(
    align(Between(p(1, 2, 3), p(1, 2, 3))),
    "direction points are coincident or closer than tolerance",
  )
  let normal = "direction is normal or nearly normal to the primary plane"
  assert_eq(align(Along(p(0, 0, 5))), normal)
  assert_eq(align(Between(p(0, 0, 0), p(0, 0, 5))), normal)
  assert_eq(align(Along(p(0, 0, 0))), "direction vector must be non-zero")
  assert_eq(
    align(Along(p(nan, 0, 0))),
    "direction and plane normal must be finite",
  )
  assert_eq(
    refused(() => @scan.plane(p(0, 0, 0), p(0, 0, 0)) |> ignore),
    "plane normal must be non-zero",
  )
  assert_eq(
    refused(() => {
      @scan.align(up, Along(p(1, 0, 0)), p(0, 0, 0), tolerance=0) |> ignore
    }),
    "the tolerance must be a finite number in (0, 1000] mm",
  )
  assert_eq(
    refused(() => @scan.align(up, Along(p(1, 0, 0)), p(1.0e10, 0, 0)) |> ignore),
    "alignment transform exceeds supported numeric range",
  )
}

///|
test "a large tolerance takes a direction of any length" {
  let up = @scan.plane(p(0, 0, 0), p(0, 0, 1))
  let made = @scan.align(up, Along(p(50, 0, 0)), p(0, 0, 0), tolerance=2)
  assert_rigid(made.place)
}

///|
test "a scan that is placed already moves on from there" {
  let placed = @joints.Mat::from_columns([
    [0, 1, 0, 0],
    [-1, 0, 0, 0],
    [0, 0, 1, 0],
    [10, 20, 30, 1],
  ]).unwrap()
  let own = p(5, 0, 0)
  let world = placed.point(own)
  let made = @scan.align(
    @scan.plane(world, p(0, 0, 1)),
    Along(p(0, 1, 0)),
    world,
  )
  assert_true(apart(made.place.times(placed).point(own), p(0, 0, 0)) < 1.0e-12)
  // And onto another frame, the direction turned round.
  let made = @scan.align(
    @scan.plane(p(0, 0, 0), p(0, 0, 1)),
    Along(p(1, 0, 0)),
    p(30, 0, 0),
    flip_direction=true,
    target=@scan.Frame::new(p(5, 10, 2), x=p(0, 1, 0), z=p(0, 0, 1)),
  )
  assert_true(apart(made.place.point(p(30, 0, 0)), p(5, 10, 2)) < 1.0e-12)
  assert_true(apart(made.place.point(p(0, 0, 0)), p(5, 40, 2)) < 1.0e-12)
}

///|
test "several points stand for their middle" {
  let ring = [
    (20.0, 0.0),
    (14, 14),
    (0, 20),
    (-14, 14),
    (-20, 0),
    (-14, -14),
    (0, -20),
    (14, -14),
  ].map(q => p(50 + q.0, 30 + q.1, 0))
  assert_true(apart(@scan.middle(ring), p(50, 30, 0)) < 1.0e-9)
  let three = (ring[0] + ring[1] + ring[2]).over(3)
  assert_true(apart(@scan.middle(ring[:3]), three) < 1.0e-9)
  assert_eq(@scan.middle([ring[3]]), ring[3])
  assert_eq(
    refused(() => @scan.middle([]) |> ignore),
    "the origin needs one or more points",
  )
}
