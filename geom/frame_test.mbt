// The tests of `frame.rs`.

///|
test "a z frame is proper, takes the shortest turn and keeps a given x" {
  let v = @values.vec3
  let o = @values.vec3_zero
  let s = 0.7071067811865476
  // Already +Z, a quarter turn onto +X, a half turn onto -Z, and an oblique axis.
  assert_eq(
    @geom.z_frame(v(0.0, 0.0, 2.0), None),
    (v(1.0, 0.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, 1.0)),
  )
  assert_eq(
    @geom.z_frame(v(3.0, 0.0, 0.0), None),
    (v(0.0, 0.0, -1.0), v(0.0, 1.0, 0.0), v(1.0, 0.0, 0.0)),
  )
  assert_eq(
    @geom.z_frame(v(0.0, 0.0, -1.0), None),
    (v(1.0, 0.0, 0.0), v(0.0, -1.0, 0.0), v(0.0, 0.0, -1.0)),
  )
  let oblique = @geom.z_frame(v(1.0, 1.0, 1.0), None)
  assert_true(@geom.proper_axes(oblique, 1.0e-12))
  // The shortest turn leaves Z × z where it is.
  let k = v(0.0, 0.0, 1.0).cross(oblique.2).normalized().unwrap()
  let turned = oblique.0.scale(k.x) +
    oblique.1.scale(k.y) +
    oblique.2.scale(k.z)
  assert_true(within(turned, k, 1.0e-12))
  // Just off -Z (2e-6 rad on x, 3e-6 rad on y), where 1 + c would cancel: still
  // proper, and its z is the z given.
  for z in [v(2.0e-6, 0.0, -1.0), v(0.0, 3.0e-6, -1.0)] {
    let near = @geom.z_frame(z, None)
    assert_true(@geom.proper_axes(near, 1.0e-12))
    let (_, unit_z) = @geom.vector_length_and_unit(z).unwrap()
    assert_true(within(near.2, unit_z, 1.0e-15))
  }
  // A given x: its part across z.
  let given = @geom.z_frame(v(0.0, 0.0, 1.0), Some(v(1.0, 1.0, 5.0)))
  assert_true(@geom.proper_axes(given, 1.0e-12))
  assert_true(
    (given.0.x - s).abs() < 1.0e-12 &&
    (given.0.y - s).abs() < 1.0e-12 &&
    given.0.z == 0.0,
  )
  let refused = (z, x) => {
    try @geom.z_frame(z, x) catch {
      e => Some(e)
    } noraise {
      _ => None
    }
  }
  let z = v(0.0, 0.0, 1.0)
  assert_eq(refused(o, None), Some(NoZ))
  assert_eq(refused(v(nan, 0.0, 1.0), None), Some(NoZ))
  assert_eq(refused(z, Some(o)), Some(NoX))
  assert_eq(refused(z, Some(v(0.0, 0.0, -3.0))), Some(XAlongZ))
}

///|
/// Whether each coordinate of `a` is less than `tol` from `b`'s.
fn within(a : @values.Vec3, b : @values.Vec3, tol : Double) -> Bool {
  (a.x - b.x).abs() < tol && (a.y - b.y).abs() < tol && (a.z - b.z).abs() < tol
}

///|
test "a frame is proper and keeps its first axis" {
  let v = @values.vec3
  let axes = @geom.proper_frame(v(2.0, 0.0, 0.0), v(1.0, 3.0, 0.0)).unwrap()
  assert_eq(axes, (v(1.0, 0.0, 0.0), v(0.0, 1.0, 0.0), v(0.0, 0.0, 1.0)))
  assert_true(@geom.proper_axes(axes, 1.0e-12))
  assert_false(@geom.proper_axes((axes.1, axes.0, axes.2), 1.0e-12))
  assert_eq(@geom.proper_frame(v(1.0, 0.0, 0.0), v(2.0, 0.0, 0.0)), None)
  assert_eq(@geom.proper_frame(v(1.0e-10, 0.0, 0.0), v(0.0, 1.0, 0.0)), None)
  assert_false(@geom.proper_axes(axes, 1.0))
}

///|
test "an ellipse has its major direction and the normal crossed with it" {
  let v = @values.vec3
  let c = v(1.0, 2.0, 3.0)
  assert_eq(
    @geom.ellipse_axes(c, v(1.0, 9.0, 3.0), v(0.0, 0.0, 2.0)),
    Some((v(0.0, 1.0, 0.0), v(-1.0, 0.0, 0.0), 7.0)),
  )
  assert_eq(@geom.ellipse_axes(c, c, v(0.0, 0.0, 1.0)), None)
  assert_eq(@geom.ellipse_axes(c, v(1.0, 9.0, 3.0), @values.vec3_zero), None)
}

///|
test "transport turns a perpendicular with its tangent" {
  let v = @values.vec3
  let x = @geom.transport(v(0.0, 1.0, 0.0), v(0.0, 0.0, 1.0), v(0.0, 1.0, 0.0))
  assert_true(x.dot(v(0.0, 0.0, -1.0)) > 1.0 - 1.0e-15)
  let refused = (u, a, b) => {
    try @geom.transport(u, a, b) catch {
      e => Some(e)
    } noraise {
      _ => None
    }
  }
  let z = v(0.0, 0.0, 1.0)
  assert_eq(refused(v(0.0, 1.0, 0.0), z, v(0.0, 0.0, -1.0)), Some(Reverses))
  assert_eq(refused(z, z, z), Some(LostPerpendicular))
  // New: their words.
  assert_eq(
    @geom.TransportRefused::Reverses.to_string(),
    "pipe path reverses direction",
  )
  assert_eq(
    @geom.TransportRefused::LostPerpendicular.to_string(),
    "pipe frame lost a perpendicular direction",
  )
}

///|
/// a = +Z turned by pi - eps about +Y onto b = (sin eps, 0, -cos eps). The turn takes
/// +X to (cos(pi - eps), 0, -sin(pi - eps)) = (b_z, 0, -b_x) and leaves +Y, so
/// u = (X + Y) / sqrt 2 goes to ((b_z, 0, -b_x) + Y) / sqrt 2, written from b's own
/// components. With 1 + a · b ~ eps² / 2 down to 1e-10, that sum keeps only ~6 digits
/// and the original's old form was off by up to ~1e-6; the |a × b|² / (1 - a · b) form
/// keeps it to rounding.
test "transport just short of reversing is the exact turn" {
  let v = @values.vec3
  let s = 0.7071067811865476
  let u = v(s, s, 0.0)
  let z = v(0.0, 0.0, 1.0)
  let mut worst = 0.0
  for i in 0..<200 {
    let eps = 1.5e-5 + i.to_double() * 1.3e-7
    let b = v(@det.sin(eps), 0.0, -@det.cos(eps)).normalized().unwrap()
    assert_true(z.dot(b) >= -1.0 + 1.0e-10)
    let carried = @geom.transport(u, z, b)
    let expected = v(s * b.z, s, -s * b.x).normalized().unwrap()
    worst = @geom.cmax(worst, carried.dist(expected))
    assert_true(carried.dot(b).abs() < 1.0e-15)
  }
  assert_true(worst < 1.0e-12, msg="worst \{worst}")
}
