// The test of `arc_fit.rs` that looks inside: at the proof (`follows`).

///|
/// The proof refuses an arc that does not follow the curve: bulged by twice the
/// tolerance, turned out of the curve's plane about its chord, run on past the curve's
/// end or stopped short of it, and one turning the other way; it takes the arc itself,
/// and one off by half the tolerance. A line is refused for a curve that lies on it but
/// turns back on the way.
test "the proof refuses an arc that is off" {
  let tol = 1.0e-3
  let v = @values.vec3
  let z = @values.vec3_z
  // A 0.4 rad arc of radius 50 as a rational quadratic, and the arcs through its ends
  // whose middle is `bulge` further out, their plane turned by `tilt` about the chord.
  let half = 0.2
  let (sin, cos) = (@det.sin, @det.cos)
  let on = (s : Double, r : Double) => v(r * cos(s), r * sin(s), 0.0)
  let from = on(-half, 50.0)
  let to = on(half, 50.0)
  let curve = [
    HPoint::weighted(from, 1.0),
    HPoint::weighted(v(50.0 / cos(half), 0.0, 0.0), cos(half)),
    HPoint::weighted(to, 1.0),
  ]
  let arc = (bulge : Double, tilt : Double) => {
    let sagitta = 50.0 * (1.0 - cos(half)) + bulge
    let reach = 50.0 * sin(half)
    let radius = (reach * reach + sagitta * sagitta) / (2.0 * sagitta)
    let out = v(cos(tilt), 0.0, sin(tilt))
    let middle = (from + to).scale(0.5)
    PathSpan::Arc(
      a=from,
      center=middle + out.scale(sagitta - radius),
      axis=v(-sin(tilt), 0.0, cos(tilt)),
      angle=2.0 * @det.asin(reach / radius),
    )
  }
  assert_true(follows(curve, arc(0.0, 0.0), tol), msg="the arc itself")
  assert_true(follows(curve, arc(0.5 * tol, 0.0), tol), msg="half off")
  assert_false(follows(curve, arc(2.0 * tol, 0.0), tol), msg="bulged")
  assert_false(follows(curve, arc(-2.0 * tol, 0.0), tol), msg="flattened")
  // Its middle stands 0.997 out from its chord: 5e-4 of that is half the tolerance.
  assert_true(follows(curve, arc(0.0, 5.0e-4), tol), msg="tilted a little")
  assert_false(follows(curve, arc(0.0, 3.0e-3), tol), msg="tilted")
  let turned = (axis, angle) => {
    PathSpan::Arc(a=from, center=@values.vec3_zero, axis~, angle~)
  }
  assert_false(follows(curve, turned(z, 0.41), tol), msg="past its end")
  assert_false(follows(curve, turned(z, 0.39), tol), msg="short of its end")
  assert_false(
    follows(curve, turned(z.scale(-1.0), 0.4), tol),
    msg="the other way round",
  )
  let along_x = (xs : Array[Double]) => {
    xs.map(x => HPoint::weighted(v(x, 0.0, 0.0), 1.0))
  }
  let line = PathSpan::Line(a=@values.vec3_zero, b=v(10.0, 0.0, 0.0))
  assert_false(
    follows(along_x([0.0, 20.0, -10.0, 10.0]), line, tol),
    msg="turning back",
  )
  assert_true(
    follows(along_x([0.0, 2.0, 3.0, 10.0]), line, tol),
    msg="running on",
  )
}

///|
/// New: a list with no coefficients, or one, is cut, stepped and multiplied without
/// indexing past it, and no controls follow nothing.
test "short coefficient lists are taken" {
  assert_eq(bernstein_cut([], 0.5), ([], []))
  assert_eq(bernstein_cut([3.0], 0.5), ([3.0], [3.0]))
  assert_eq(bernstein_cut([1.0, 3.0], 0.25), ([1.0, 1.5], [1.5, 3.0]))
  assert_eq(coefficient_steps([]), [])
  // (1 - t + 2 t)^2 at degree 2: 1, 2, 4.
  assert_eq(bernstein_product([1.0, 2.0], [1.0, 2.0]), [1.0, 2.0, 4.0])
  let line = PathSpan::Line(a=@values.vec3_zero, b=@values.vec3_x)
  assert_false(follows([], line, 1.0))
  assert_eq((binom(5, 2), binom(5, 6), binom(0, 0)), (10.0, 0.0, 1.0))
}
