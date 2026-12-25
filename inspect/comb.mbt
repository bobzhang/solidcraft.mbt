// Ported from crates/kernel-solidcore/src/curvature_comb.rs (`edge_comb`, `iso_comb`) and
// crates/engine/src/cmd/sketch_inspect.rs (`inspect.curvature_comb`).

///|
/// A place on a curve and the curvature there: its direction is the way the curve bends, its
/// length 1/radius, in 1/mm.
pub struct Tooth {
  at : @values.Vec3
  curvature : @values.Vec3
}

///|
/// The teeth of one curve, drawn from `foot` to `tip`, away from the bend.
pub struct Comb {
  teeth : Array[(@values.Vec3, @values.Vec3)]
  max_curvature : Double
  /// None for a straight curve.
  min_radius : Double?
}

///|
/// The point, first and second derivative of an edge's curve.
fn curve_jet(
  curve : @brep.Curve,
  t : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? raise Refused {
  let round = (frame : @brep.Frame, a : Double, b : Double) => {
    let (s, c) = @det.sin_cos(t)
    let (x, y) = (frame.x_axis.scale(a), frame.y_axis.scale(b))
    let out = x.scale(c) + y.scale(s)
    Some((frame.origin + out, y.scale(c) - x.scale(s), -out))
  }
  let zero = @values.vec3(0.0, 0.0, 0.0)
  match curve {
    Line(start~, end~) =>
      Some((start + (end - start).scale(t), end - start, zero))
    Circle(frame~, radius~) => round(frame, radius, radius)
    Ellipse(frame~, radii~) => round(frame, radii.0, radii.1)
    Polyline(points~) => {
      let n = points.length()
      if n < 2 {
        return None
      }
      let i = if t <= 0.0 { 0 } else { t.to_int() }
      let i = if i > n - 2 { n - 2 } else { i }
      let step = points[i + 1] - points[i]
      let f = (t - i.to_double()).fmax(0.0).fmin(1.0)
      Some((points[i] + step.scale(f), step, zero))
    }
    Spline(knots~, points~) =>
      spline_jet(knots, points.map(p => @geom.HPoint::weighted(p, 1.0)), t)
    RationalSpline(knots~, homogeneous~) => spline_jet(knots, homogeneous, t)
    SurfaceIntersection(..) =>
      raise Refused("the edge is only known as where two faces meet")
  }
}

///|
fn spline_jet(
  knots : Array[Double],
  points : Array[@geom.HPoint],
  t : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? raise Refused {
  let n = points.length()
  let degree = knots.length() - n - 1
  if degree < 1 || degree > @nurbs.MAX_SPLINE_DEGREE || n <= degree {
    raise Refused("the edge's curve is not sound")
  }
  guard functions(knots, degree, n, t, 2) is Some((first, b)) else {
    return None
  }
  let d = Array::makei(3, i => {
    let mut sum = @geom.hpoint_zero
    for k in 0..<=degree {
      sum = sum + points[first + k].scale(b[i][k])
    }
    sum
  })
  let w = d[0].w
  if !(w > 0.0) {
    return None
  }
  let p = d[0].xyz().scale(1.0 / w)
  let p1 = (d[1].xyz() - p.scale(d[1].w)).scale(1.0 / w)
  let p2 = (d[2].xyz() - p1.scale(2.0 * d[1].w) - p.scale(d[2].w)).scale(
    1.0 / w,
  )
  Some((p, p1, p2))
}

///|
fn check_density(density : Int32) -> Unit raise Refused {
  if density < 2 || density > 2000 {
    raise Refused("A comb has 2 to 2000 teeth.")
  }
}

///|
/// The teeth along an edge, at even steps of its curve; none where it has no tangent.
pub fn edge_teeth(
  body : @brep.Brep,
  edge : Int32,
  density? : Int32 = 40,
) -> Array[Tooth] raise Refused {
  check_density(density)
  guard body.edges.get(edge) is Some(e) else {
    raise Refused("the body has no edge \{edge}")
  }
  let curve = e.parameters()
  let (t0, t1) = e.interval
  let steps = if e.vertices.0 == e.vertices.1 { density } else { density - 1 }
  let out = []
  for k in 0..<density {
    let t = t0 + (t1 - t0) * k.to_double() / steps.to_double()
    guard curve_jet(curve, t) is Some((at, d1, d2)) &&
      d1.normalized() is Some(tangent) else {
      continue
    }
    let curvature = (d2 - tangent.scale(d2.dot(tangent))).scale(
      1.0 / d1.dot(d1),
    )
    if at.is_finite() && curvature.is_finite() {
      out.push({ at, curvature })
    }
  }
  out
}

///|
/// The teeth along each isocurve of a face: how the face bends along it, across the face.
pub fn face_teeth(
  body : @brep.Brep,
  face : Int32,
  count? : Int32 = 4,
  density? : Int32 = 40,
) -> Array[Array[Tooth]] raise Refused {
  check_density(density)
  let lines = isocurves(body, face, count~)
  let surf = Surf::of(body.faces[face])
  lines.map(line => {
    let out = []
    for k in 0..<density {
      let s = line.span.0 +
        (line.span.1 - line.span.0) *
        k.to_double() /
        (density - 1).to_double()
      let (u, v) = if line.along_u { (s, line.fixed) } else { (line.fixed, s) }
      guard surf.partials(u, v, 2) is Some(d) else { continue }
      let (run, bend) = if line.along_u {
        (d[1][0], d[2][0])
      } else {
        (d[0][1], d[0][2])
      }
      let speed = run.dot(run)
      guard d[1][0].cross(d[0][1]).normalized() is Some(n) && speed > 0.0 else {
        continue
      }
      let curvature = n.scale(n.dot(bend) / speed)
      if curvature.is_finite() {
        out.push({ at: d[0][0], curvature })
      }
    }
    out
  })
}

///|
/// The combs as they are drawn, all at one scale, and that scale: `scale` mm for a curvature of
/// 1/mm, or the longest tooth a fifth of the size of them all, times `length`.
pub fn drawn_combs(
  curves : Array[Array[Tooth]],
  scale? : Double,
  length? : Double = 1.0,
) -> (Array[Comb], Double) raise Refused {
  if scale is Some(s) && !(s.is_finite() && s > 0.0) {
    raise Refused("The scale of a comb must be more than 0.")
  }
  if !(length >= 0.01 && length <= 100.0) {
    raise Refused("The length of a comb must be 0.01 to 100.")
  }
  let mut most = 0.0
  let inf = 1.0 / 0.0
  let mut lo = @values.vec3(inf, inf, inf)
  let mut hi = @values.vec3(-inf, -inf, -inf)
  for teeth in curves {
    for t in teeth {
      most = most.fmax(t.curvature.len())
      lo = @values.vec3(
        lo.x.fmin(t.at.x),
        lo.y.fmin(t.at.y),
        lo.z.fmin(t.at.z),
      )
      hi = @values.vec3(
        hi.x.fmax(t.at.x),
        hi.y.fmax(t.at.y),
        hi.z.fmax(t.at.z),
      )
    }
  }
  let size = (hi - lo).len()
  let auto = if most > 1.0e-12 && size.is_finite() {
    0.2 * size / most
  } else {
    1.0
  }
  let scale = scale.unwrap_or(auto * length)
  let combs = curves.map(teeth => {
    let mut most = 0.0
    for t in teeth {
      most = most.fmax(t.curvature.len())
    }
    {
      teeth: teeth.map(t => (t.at, t.at - t.curvature.scale(scale))),
      max_curvature: most,
      min_radius: if most > 1.0e-12 {
        Some(1.0 / most)
      } else {
        None
      },
    }
  })
  (combs, scale)
}

///|
/// The smallest radius of an edge, of 400 places along it, and where; none for a straight one.
pub fn edge_min_radius(
  body : @brep.Brep,
  edge : Int32,
) -> (Double, @values.Vec3)? raise Refused {
  let mut best : (Double, @values.Vec3)? = None
  let mut most = 1.0e-9
  for t in edge_teeth(body, edge, density=400) {
    let k = t.curvature.len()
    if k > most {
      most = k
      best = Some((1.0 / k, t.at))
    }
  }
  best
}
