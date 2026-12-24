// `arc_plane.rs`: a circular arc in space and a plane: whether a sampled polyline
// spans the arc, and whether the arc lies in a plane and which way round it runs
// there.

///|
/// Whether a polyline from `first` to `last` runs from the arc's `start` to its
/// `end`: each end within `tol` of the arc's.
pub fn samples_span_arc(
  first : @values.Vec3,
  last : @values.Vec3,
  start : @values.Vec3,
  end : @values.Vec3,
  tol : Double,
) -> Bool {
  first.dist(start) <= tol && last.dist(end) <= tol
}

///|
/// How a circular arc (`center`, `normal`, `radius`, running counter-clockwise about
/// `normal`) lies in the plane `n·p = off` (`n` a unit normal). `Some(reversed)` when
/// it lies in it: its radius finite and longer than `tol`, its centre within `tol` of
/// the plane and its normal within `ang_tol_deg` degrees of `n` either way;
/// `reversed` when its normal points against `n`, so the arc runs clockwise seen
/// along `n` (its ends swap for a counter-clockwise arc in the plane). `None`
/// otherwise.
pub fn arc_sense_in_plane(
  center : @values.Vec3,
  normal : @values.Vec3,
  radius : Double,
  n : @values.Vec3,
  off : Double,
  tol : Double,
  ang_tol_deg : Double,
) -> Bool? {
  let fits = radius.is_finite() &&
    radius > tol &&
    (n.dot(center) - off).abs() <= tol
  let (parallel, against) = parallel_sense(normal, n, ang_tol_deg, EFF_ZERO_SQ)
  if fits && parallel {
    against
  } else {
    None
  }
}
