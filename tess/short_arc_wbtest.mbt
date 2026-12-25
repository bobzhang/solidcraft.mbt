// New in this port, not ported: how much work the integrals round a flat face take.

///|
/// How often the integrals round an arc of radius 0.3 that turns by `turn`, 45 mm from where they
/// are taken about, look at it.
fn looks_at_arc(turn : Double) -> Int32 raise TessError {
  // The arc as the rational quadratic its record holds.
  let far = @values.vec3(33.0, 31.0, 1.5)
  let at = (a : Double, r : Double) => {
    let (s, c) = @det.sin_cos(0.7 + a)
    far + @values.vec3(0.3 * r * c, 0.3 * r * s, 0.0)
  }
  let w = @det.cos(turn / 2.0)
  let h = (p : @values.Vec3, w : Double) => {
    ({ x: p.x * w, y: p.y * w, z: p.z * w, w, } : @geom.HPoint)
  }
  let long = 0.3 * turn
  guard CurveEval::of(
      RationalSpline(knots=[0.0, 0.0, 0.0, long, long, long], homogeneous=[
        h(at(0.0, 1.0), 1.0),
        h(at(turn / 2.0, 1.0 / w), w),
        h(at(turn, 1.0), 1.0),
      ]),
    )
    is Ok(curve) else {
    raise Failed("the arc")
  }
  let mut looks = 0
  let about = @values.vec3_zero
  let scale = edge_scale(curve, [0.0, long], about, MOMENTS)
  let part = Moments::new(MOMENTS)
  integrate(
    (t, w, out) => {
      looks += 1
      if curve.derivs(t) is Some((p, d)) {
        flat_term(p, d, @values.vec3_x, @values.vec3_y, w, out)
      }
    },
    0.0,
    long,
    scale,
    AGREE,
    part,
    0,
  )
  |> ignore
  looks
}

///|
/// Rounding alone is more than the size of such an arc allows, and the rules never agreed: each
/// was halved to the end, at 655,340 looks, and a grid of Voronoi cells took two minutes.
test "a short arc far from the body's middle is measured at once" {
  for turn in [1.0, 1.0e-2, 1.0e-4, 1.0e-6, 1.0e-8] {
    let looks = looks_at_arc(turn)
    assert_true(looks <= 60, msg="\{turn}: \{looks}")
  }
}
