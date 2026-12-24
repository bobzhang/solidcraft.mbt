// Joining what was drawn to the points it landed on, from `connect_points` in
// `crates/engine/src/cmd/sketch.rs`.

///|
/// Points closer than this are one place to a drawing command (mm).
const CONNECT_TOL : Double = 1.0e-6

///|
/// The points from index `first` on that lie on an older one are merged into it, or where one
/// of the two has to stay itself (the origin, a fixed or projected point), held on it. The
/// ids of the constraints that do that.
pub fn connect_new(
  sk : @sketch.Sketch,
  first : Int32,
) -> Array[String] raise Refused {
  let out = []
  // From the last on, so that the indices still to come stay right.
  for q = sk.points.length() - 1; q >= first; q = q - 1 {
    if sk.points[q].exprs is Some(_) {
      continue
    }
    let mut on = None
    for p in 0..<first {
      if at_point(sk, p).dist(at_point(sk, q)) < CONNECT_TOL {
        on = Some(p)
        break
      }
    }
    guard on is Some(p) else { continue }
    if merge_points(sk, p, q) is Some(_) {
      continue
    }
    let tied = sk.constraints.any(c => {
      c.kind is Coincident(p=a, q=b) &&
      ((a == p && b == q) || (a == q && b == p))
    })
    if !tied {
      out.push(add_c(sk, Coincident(p~, q~)))
    }
  }
  out
}
