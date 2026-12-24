// `solidcore-tess/src/curve.rs`: a free curve made drawable, by the same rules a body's edges
// are divided with. For a curve that bounds no face: a wire, a sketch line, a curve being
// modelled.

///|
/// Points of one edge over its interval, in its vertex order. The ends are the record's
/// vertices, so edges that share a vertex still meet there. `size` (`body_size`) sets a floor
/// on the chord tolerance.
pub fn edge_curve_points(
  b : @brep.Brep,
  edge : Int32,
  tolerance : @mesh.MeshTolerance,
  size : Double,
) -> Array[@values.Vec3] raise TessError {
  let (tol, turn) = tolerance_rules(tolerance, size)
  sample_edge(b, edge, Rules::new(tol, inf, turn), inf).points
}

///|
/// The points of `curve` over `interval` of its parameter, every chord within `tolerance` of
/// the curve (its chord, and its facet angle when it has one). A curve whose ends meet (within
/// the chord tolerance) starts from four segments, as a closed edge does.
pub fn curve_points(
  curve : @brep.Curve,
  interval : (Double, Double),
  tolerance : @mesh.MeshTolerance,
) -> Array[@values.Vec3] raise TessError {
  let (t0, t1) = interval
  if !(t0.is_finite() && t1.is_finite() && t1 > t0) {
    raise Invalid("curve points: interval [\{t0}, \{t1}]")
  }
  let eval = match CurveEval::of(curve) {
    Ok(c) => c
    Err(why) => raise Failed("curve points: \{why}")
  }
  let at = (t : Double) => {
    match eval.point(t) {
      Some(p) if p.is_finite() => p
      _ =>
        raise TessError::Failed(
          "curve points: the curve does not evaluate at t = \{t}",
        )
    }
  }
  let (tol, turn) = tolerance_rules(tolerance, 0.0)
  let front = at(t0)
  let back = at(t1)
  bisect_at(
    at,
    t => {
      match eval.derivs(t) {
        Some((_, d)) if d.is_finite() => Some(d)
        _ => None
      }
    },
    interval,
    (front, back),
    if front.dist(back) <= tol {
      4
    } else {
      1
    },
    { tol, max_len: inf, turn, },
    (_, _) => inf,
  ).points
}
