// `solidcore-tess/src/mesher/size.rs`: the target triangle size. One side length per face, so
// triangles come out about equilateral and as small as the surface needs. A flat face has no
// size: any triangulation of its boundary is exact. An edge takes the smaller size of its two
// faces, so a curved face and its flat neighbour meet at the same spacing.

///|
/// Longest side, as a fraction of the body's extent.
const MAX_LEN_FRACTION : Double = 1.0 / 5.0

///|
/// Longest side relative to the side the curvature asks for.
const ASPECT : Double = 2.0

///|
/// Shortest side the aspect limit may ask for, as a fraction of the longest side.
const MIN_LEN_FRACTION : Double = 1.0 / 4.0

///|
/// Curvature samples per parameter direction.
const SAMPLES : Int32 = 9

///|
/// Most segments a face's boundary may get from the facet angle: past it, the
/// face's curved edges are sampled again at twice the angle.
const MAX_ANGLE_BOUNDARY : Int32 = 4096

///|
/// How often the angle is doubled for a crowded face before only the chord
/// tolerance is left.
const MAX_RELAX : Int32 = 4

///|
/// The most one facet may turn (radians). The angle divides only where a facet
/// would sag more than `floor` (mm).
priv struct Turn {
  angle : Double
  floor : Double
}

///|
/// Whether a facet that turns `angle` and sags `sag` must be divided.
fn Turn::exceeds(self : Turn, angle : Double, sag : Double) -> Bool {
  sag > self.floor && angle > self.angle
}

///|
/// The angle doubled `level` times; from level `MAX_RELAX`, or past half a turn,
/// no angle at all.
fn Turn::relaxed(self : Turn, level : Int32) -> Turn? {
  let angle = self.angle * (1 << level.min(MAX_RELAX)).to_double()
  if level == 0 || (level < MAX_RELAX && angle < PI) {
    Some({ angle, floor: self.floor, })
  } else {
    None
  }
}

///|
/// The chord tolerance, the longest side and the facet angle of one body.
priv struct Rules {
  tol : Double
  max_len : Double
  turn : Turn?
}

///|
/// Rules for a body of extent `extent`.
fn Rules::new(tol : Double, extent : Double, turn : Turn?) -> Rules {
  let max_len = if extent.is_finite() && extent > 0.0 {
    extent * MAX_LEN_FRACTION
  } else {
    inf
  }
  { tol, max_len: max_len.fmax(tol), turn, }
}

///|
/// The side length for a curvature `k` (1/mm): the chord sags at most the
/// tolerance across it, and the normal turns at most the facet angle where that
/// turn sags above its floor.
fn Rules::for_curvature(self : Rules, k : Double) -> Double {
  if !(k.is_finite() && k > 0.0) {
    return self.max_len
  }
  let r = 1.0 / k
  let mut across = (8.0 * r * self.tol).sqrt()
  if self.turn is Some(t) && r * (1.0 - @det.cos(0.5 * t.angle)) > t.floor {
    across = across.fmin(r * t.angle)
  }
  let aspect = ASPECT * across
  self.max_len.fmin(aspect.fmax(self.max_len * MIN_LEN_FRACTION)).fmax(self.tol)
}

///|
/// The body's extent: twice the largest distance of a point from the points'
/// centroid, over its vertices and each edge's points at a quarter, a half and
/// three quarters of its interval. It doesn't change when the body is turned.
fn body_extent(b : @brep.Brep) -> Double {
  let points = b.vertices.map(v => v.point)
  for e in b.edges {
    guard CurveEval::of(e.parameters()) is Ok(curve) else { continue }
    let (t0, t1) = e.interval
    for i in 1..<4 {
      if curve.point(t0 + (t1 - t0) * i.to_double() / 4.0) is Some(p) {
        points.push(p)
      }
    }
  }
  let points = points.filter(p => p.is_finite())
  if points.is_empty() {
    return 0.0
  }
  let c = points
    .fold(init=@values.vec3_zero, (a, p) => a + p)
    .scale(1.0 / points.length().to_double())
  2.0 * points.fold(init=0.0, (m, p) => m.fmax(p.dist(c)))
}

///|
/// A face's target side length and the surface's mean speed along u and v (mm
/// per parameter unit), from samples over the surface's parameter box.
fn face_size(s : EvalSurface, rules : Rules) -> (Double, @values.Vec2) {
  if s is Plane(_, du, dv) {
    return (inf, { x: du.len(), y: dv.len(), })
  }
  let dom = s.domain()
  guard dom.range is (Some(ru), Some(rv)) else {
    return (rules.max_len, { x: 1.0, y: 1.0, })
  }
  let flat = planar(s)
  // A flat spline: no curvature to look for, only the speeds.
  let samples = if flat { 3 } else { SAMPLES }
  let normal = (u : Double, v : Double) => {
    match s.derivs(u, v) {
      Some((p, su, sv)) =>
        match su.cross(sv).normalized() {
          Some(n) => Some((p, n, su.len(), sv.len()))
          None => None
        }
      None => None
    }
  }
  let step = [((ru.1 - ru.0) * 1.0e-3, 0.0), (0.0, (rv.1 - rv.0) * 1.0e-3)]
  let mut k_max = 0.0
  let mut speed_u = 0.0
  let mut speed_v = 0.0
  let mut count = 0
  for i in 0..<samples {
    for j in 0..<samples {
      // Cell centres, clear of the box edges.
      let u = ru.0 + (ru.1 - ru.0) * (i.to_double() + 0.5) / samples.to_double()
      let v = rv.0 + (rv.1 - rv.0) * (j.to_double() + 0.5) / samples.to_double()
      guard normal(u, v) is Some((p, n, along_u, along_v)) else { continue }
      speed_u += along_u
      speed_v += along_v
      count += 1
      if samples < SAMPLES {
        continue
      }
      // How fast the normal turns per mm, along u and along v.
      for d in step {
        guard normal(u + d.0, v + d.1) is Some((q, m, _, _)) else { continue }
        let ds = p.dist(q)
        if ds > 0.0 {
          k_max = k_max.fmax((m - n).len() / ds)
        }
      }
    }
  }
  let mean = (x : Double) => {
    let x = if count > 0 { x / count.to_double() } else { 1.0 }
    if x.is_finite() && x > 0.0 {
      x
    } else {
      1.0
    }
  }
  let size = if flat { inf } else { rules.for_curvature(k_max) }
  (size, { x: mean(speed_u), y: mean(speed_v), })
}

///|
/// The last of the largest by `size` (Rust's `max_by`).
fn[T] last_largest(items : Array[T], size : (T) -> Double) -> T? {
  let mut best = None
  let mut most = 0.0
  for x in items {
    let s = size(x)
    if best is None || total_cmp(s, most) >= 0 {
      best = Some(x)
      most = s
    }
  }
  best
}

///|
/// A spline surface whose control points lie in one plane, with positive
/// weights: the surface lies in that plane.
fn planar(s : EvalSurface) -> Bool {
  guard s is Nurbs(form) else { return false }
  if form.ctrl.iter().any(h => !(h.w > 0.0)) {
    return false
  }
  let pts = form.ctrl.map(h => @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w))
  guard pts.get(0) is Some(a) else { return false }
  let size = pts.fold(init=0.0, (m, p) => m.fmax(p.dist(a)))
  // The two points that span the widest triangle with the first give the plane.
  guard last_largest(pts, p => p.dist(a)) is Some(b) else { return false }
  let crosses = pts.map(p => (b - a).cross(p - a))
  guard last_largest(crosses, n => n.len()) is Some(n) &&
    n.normalized() is Some(n) else {
    return false
  }
  size > 0.0 && pts.iter().all(p => (p - a).dot(n).abs() <= 1.0e-9 * size)
}
