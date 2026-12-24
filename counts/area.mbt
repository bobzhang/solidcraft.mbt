// Whether a face has any area. New for this port: the original asks its kernel's integrator
// for the area to one part in a hundred and compares it with at most 1e-18 mm², so only the
// order of magnitude matters. It is worked out here from the region the face's pcurves bound
// and how much the surface stretches it.

///|
/// The area of the polygon through the face's vertices: cheap, and a face whose corners span
/// an area is no zero-area face, so only the others need `face_area` (topo.rs).
fn polygon_area(b : @brep.Brep, face : @brep.Face) -> Double {
  let mut total = 0.0
  for lp in face.loops {
    guard lp is Edges(edges~) && edges.length() >= 3 else { continue }
    let corner = (i : Int32) => {
      let use_ = edges[i]
      let (start, end) = b.edges[use_.edge].vertices
      b.vertices[if use_.forward { start } else { end }].point
    }
    let p0 = corner(0)
    let mut sum = @values.vec3_zero
    let mut a = corner(1) - p0
    for i in 2..<edges.length() {
      let c = corner(i) - p0
      sum = sum + a.cross(c)
      a = c
    }
    total += sum.len() * 0.5
  }
  total
}

///|
/// The face's area, to its order of magnitude; infinite when it cannot be told, so such a
/// face is counted rather than dropped.
fn face_area(face : @brep.Face) -> Double {
  let ((u0, u1), (v0, v1)) = face.domain
  // Loops that wind round a closed surface, or shrink to a pole, bound a region their pcurves
  // alone do not close.
  let mut open = face.loops.is_empty()
  let mut region = 0.0
  for lp in face.loops {
    guard lp is Edges(edges~) else {
      open = true
      continue
    }
    guard loop_region(edges) is Some((area, gap)) else { return inf }
    region += area
    if gap > 1.0e-6 * ((u1 - u0).abs() + (v1 - v0).abs()) {
      open = true
    }
  }
  let surface = face.parameters()
  let mut stretch = 0.0
  for s in [0.21, 0.5, 0.83] {
    for t in [0.17, 0.5, 0.79] {
      guard surface_derivs(surface, u0 + (u1 - u0) * s, v0 + (v1 - v0) * t)
        is Some((_, su, sv)) else {
        return inf
      }
      stretch = fmax(stretch, su.cross(sv).len())
    }
  }
  let area = region.abs() * stretch
  if area.is_finite() && !(open && area < 1.0e-9) {
    area
  } else {
    inf
  }
}

///|
/// The signed area a loop's pcurves bound, its ends joined by straight lines, and the longest
/// of those. `None` for a pcurve that does not evaluate.
fn loop_region(edges : Array[@brep.OrientedEdge]) -> (Double, Double)? {
  let mut twice = 0.0
  let mut gap = 0.0
  let mut first : Vec3? = None
  let mut last = @values.vec3_zero
  let join = (a : Vec3, b : Vec3) => {
    twice += a.x * b.y - a.y * b.x
    gap = fmax(gap, a.dist(b))
  }
  for use_ in edges {
    let knots = match use_.pcurve {
      Spline(knots~, ..) | RationalSpline(knots~, ..) => knots
    }
    guard use_.pcurve.interval() is Some((t0, t1)) &&
      pcurve_derivs(use_.pcurve, t0) is Some((p0, _)) &&
      pcurve_derivs(use_.pcurve, t1) is Some((p1, _)) else {
      return None
    }
    let mut sum = 0.0
    let mut a = t0
    for k in knots {
      if !(k > a && k <= t1) {
        continue
      }
      let (mid, half) = (0.5 * (a + k), 0.5 * (k - a))
      for node in @nurbs.gauss_8 {
        guard pcurve_derivs(use_.pcurve, mid + half * node.0) is Some((p, d)) else {
          return None
        }
        sum += node.1 * half * (p.x * d.y - p.y * d.x)
      }
      a = k
    }
    let (from, to) = if use_.forward { (p0, p1) } else { (p1, p0) }
    twice += if use_.forward { sum } else { -sum }
    if first is None {
      first = Some(from)
    } else {
      join(last, from)
    }
    last = to
  }
  if first is Some(start) {
    join(last, start)
  }
  Some((twice * 0.5, gap))
}

///|
/// The parameters of a pcurve at `t` as x and y, and their derivative.
fn pcurve_derivs(curve : @brep.Curve2, t : Double) -> (Vec3, Vec3)? {
  match curve {
    Spline(knots~, points~) =>
      spline_derivs(knots, points, p => { x: p.x, y: p.y, z: 0.0, w: 1.0, }, t)
    RationalSpline(knots~, homogeneous~) =>
      spline_derivs(
        knots,
        homogeneous,
        p => { x: p.x, y: p.y, z: 0.0, w: p.z, },
        t,
      )
  }
}
