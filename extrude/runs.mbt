// Ported from crates/kernel-solidcore/src/smlib_sweeps.rs (`curve`, `curves`) and
// solidcore-sweep/src/prism/profile.rs (`curve_on_frame`): the drawn pieces as curves.

///|
/// The pieces grouped into the runs that are swept as one curve.
fn runs(pieces : Array[Piece]) -> Array[Array[Piece]] {
  let out : Array[Array[Piece]] = []
  for p in pieces {
    if p.joins && out.last() is Some(run) {
      run.push(p)
    } else {
      out.push([p])
    }
  }
  out
}

///|
/// The curve of a run of pieces on `plane`, with the drawn segments under it.
fn run_curve(
  plane : Plane,
  run : Array[Piece],
) -> (EdgeCurve, Array[Int32]) raise ExtrudeError {
  let numbers = []
  for p in run {
    for n in p.numbers {
      if !numbers.contains(n) {
        numbers.push(n)
      }
    }
  }
  numbers.sort()
  let curve = match run {
    [{ seg: Line(a~, b~), .. }] => {
      let (a, b) = (plane.to_world(a), plane.to_world(b))
      guard distance(b, a) > 1.0e-9 && LineCurve::segment(a, b) is Some(line) else {
        raise Failed("SMLib extrude: the segment's ends are not proved apart")
      }
      Straight(line)
    }
    [{ seg: Arc(center~, radius~, start~, sweep~), .. }] => {
      if !(sweep.abs() <= 2.0 * PI * (1.0 + 1.0e-9)) {
        raise Failed("SMLib extrude: an arc turns more than once")
      }
      let sweep = ({ lo: -2.0 * PI, hi: 2.0 * PI, } : Span).clamp(sweep)
      let n = plane.normal()
      let (axis, from) = if sweep >= 0.0 { (n, start) } else { (-n, -start) }
      guard Round::arc(
          plane.to_world(center),
          axis,
          plane.x,
          radius,
          from,
          from + sweep.abs(),
        )
        is Some(arc) else {
        raise Failed("SMLib extrude: radius or sweep out of range")
      }
      Circular(arc)
    }
    _ => Free(free_run(plane, run))
  }
  (curve, numbers)
}
