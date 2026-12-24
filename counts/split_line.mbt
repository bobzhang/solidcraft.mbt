// Ported from crates/kernel-solidcore/src/heal.rs: whether an edge lies along the lines a face
// was split along on purpose.

///|
fn line_tol(line : Array[Vec3]) -> Double {
  let mut longest = 0.0
  for i in 1..<line.length() {
    longest = fmax(longest, line[i - 1].dist(line[i]))
  }
  1.0e-6 * (1.0 + longest) +
  (if line.length() > 2 { longest * 0.1 } else { 0.0 })
}

///|
fn point_on_line(q : Vec3, line : Array[Vec3], tol : Double) -> Bool {
  for i in 1..<line.length() {
    if q.dist_to_segment(line[i - 1], line[i]) <= tol {
      return true
    }
  }
  false
}

///|
/// Do the points lie along the lines faces were split along on purpose (polylines; chords of a
/// curved line sag by under a tenth of their length)? Every point must lie on some line in
/// `keep`, not necessarily all on the same one: an edge can run along several of them.
fn on_split_line(pts : Array[Vec3], keep : ArrayView[Array[Vec3]]) -> Bool {
  guard pts.get(0) is Some(first) else { return false }
  keep.iter().any(line => point_on_line(first, line, line_tol(line))) &&
  pts
  .iter()
  .all(q => keep.iter().any(line => point_on_line(q, line, line_tol(line))))
}
