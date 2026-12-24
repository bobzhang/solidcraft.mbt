///|
test "cubic tensor reproduces an affine patch and keeps axis order" {
  let parameter = [0.0, 0.25, 0.75, 1.0]
  let p = (u : Double, v : Double) => @values.vec3(u, 2.0 * v, 3.0 * u - v)
  let samples = []
  for u in parameter {
    for v in parameter {
      samples.push(p(u, v))
    }
  }
  let fit = @nurbs.interpolate_cubic_tensor(samples, parameter, s => s)
  assert_eq(fit.knots, [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0])
  assert_eq(fit.controls.length(), 16)
  for i, control in fit.controls {
    let want = p((i % 4).to_double() / 3.0, (i / 4).to_double() / 3.0)
    let gap = (control[0] - want.x) * (control[0] - want.x) +
      (control[1] - want.y) * (control[1] - want.y) +
      (control[2] - want.z) * (control[2] - want.z)
    assert_true(gap < 1.0e-24)
  }
  let refused = try {
    @nurbs.interpolate_curve([0.0, 0.0, 1.0], [[0.0], [0.0], [0.0]], 2)
    |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(refused)
}

///|
/// Nine points on evenly spaced parameters, of degree 5 to 9, on [0, 1] and on a
/// range a thousand times shorter. Each end-derivative row is scaled by the
/// parameter step once per derivative level; scaling it again for the levels
/// before (step^(k(k+1)/2) at level k) left the degree-9 rows below the solve's
/// pivot floor and refused the fit.
test "a closed fit of high odd degree on a short range is solved" {
  let points = Array::makei(9, i => {
    [i.to_double(), (3 * i % 5).to_double() - 2.0]
  })
  for degree in [5, 7, 9] {
    for scale in [1.0, 1.0e-3] {
      let parameters = Array::makei(10, i => scale * i.to_double() / 9.0)
      let fit = @nurbs.interpolate_closed_curve(parameters, points, degree)
      let count = fit.controls.length()
      assert_eq(count, points.length() + degree)
      for i, t in parameters {
        let p = points[i % 9]
        let span = @nurbs.span_of(fit.knots, degree, count, t)
        guard! @nurbs.basis_ders(fit.knots, span, degree, t)
          is Some((values, _))
        let at = [0.0, 0.0]
        for j in 0..<(degree + 1) {
          let c = fit.controls[span - degree + j]
          at[0] += values[j] * c[0]
          at[1] += values[j] * c[1]
        }
        let gap = (at[0] - p[0]).abs() + (at[1] - p[1]).abs()
        assert_true(gap < 1.0e-9, msg="degree \{degree}, scale \{scale}, \{t}")
      }
    }
  }
}

///|
/// Not the original's: what its types rule out (points of unlike sizes, or of
/// none) is refused, in every fit, as unbounded data is.
test "points of unlike sizes are refused" {
  let said = (f : () -> @nurbs.Interpolated raise @nurbs.InterpolationInvalid) => {
    try {
      f() |> ignore
      ""
    } catch {
      e => e.to_string()
    }
  }
  let want = "spline interpolation: invalid input: interpolation requires bounded finite data at each parameter"
  for points in [[[0.0, 1.0], [1.0], [2.0, 2.0]], [[], [], []]] {
    assert_eq(
      said(() => @nurbs.interpolate_curve([0.0, 1.0, 2.0], points, 2)),
      want,
    )
    assert_eq(
      said(() => {
        @nurbs.interpolate_closed_curve([0.0, 1.0, 2.0, 3.0], points, 3)
      }),
      want,
    )
  }
  assert_true(
    said(() => @nurbs.interpolate_curve([0.0, 1.0], [[0.0], [1.0]], -7)) != "",
  )
}
