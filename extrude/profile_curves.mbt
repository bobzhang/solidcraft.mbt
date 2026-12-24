// Ported from crates/kernel-solidcore/src/smlib_sweeps.rs (`sheet_curves`, `curves`) and
// solidcore-kernel/src/primitive/primitive_creation/p3/sweeps.rs (`split`): the free-form
// curves of a profile as any sweep takes them.

///|
/// A free-form curve of a profile; the control points are multiplied by their weights, which
/// are all one unless `rational`.
pub(all) struct ProfileCurve {
  degree : Int32
  knots : Array[Double]
  points : Array[@geom.HPoint]
  rational : Bool
}

///|
/// The curves the closed chain `segs` on `plane` is swept as, in its order: the places in
/// `segs` of the segments under each and, for a free-form one, the curve. `joins(i)` tells
/// that segment `i`, free-form, carries on the one before it as one curve, which gets one
/// face where it bends smoothly. A line and an arc stay themselves.
pub fn profile_curves(
  plane : Plane,
  segs : Array[Seg2],
  joins : (Int32) -> Bool,
) -> Array[(Array[Int32], ProfileCurve?)] raise ExtrudeError {
  let pieces : Array[Piece] = segs.mapi((i, seg) => {
    seg,
    numbers: [i],
    joins: i > 0 &&
    free_form_degree(seg) is Some(d) &&
    segs.get(i - 1).bind(free_form_degree) == Some(d) &&
    joins(i),
  })
  let out = []
  for run in runs(broken_at_seams(plane, pieces)) {
    if run is [{ seg: Line(..) | Arc(..), numbers, .. }] {
      out.push((numbers, None))
      continue
    }
    let (curve, numbers) = run_curve(plane, run)
    for part in curve.wall_parts() {
      if part is Free({ degree, knots, points, rational, }) {
        let curve : ProfileCurve = { degree, knots, points, rational, }
        out.push((numbers, Some(curve)))
      }
    }
  }
  out
}
