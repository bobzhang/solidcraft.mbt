// `solidcore-hlr/src/hlr/surface.rs`: surfaces of the faces of a body with a parameter chart,
// inversion, ray intersection and analytic recognition. Planes are closed form; revolutions are
// reduced to their 2D profile (revolution.mbt); spline surfaces use Newton iterations seeded from a
// sample grid (patch.mbt). Records' surfaces are unbounded: a cylinder, cone, sphere, torus or
// revolution gets its chart's bounds from its face.

///|
/// A surface with its chart.
priv enum S3 {
  Plane(o~ : Vec3, u~ : Vec3, v~ : Vec3, n~ : Vec3)
  Rev(Rev)
  Nurbs(Patch)
}

///|
/// What a surface is, when it is a quadric or torus regardless of its record.
priv enum AnalyticSurface {
  Plane
  /// A point on the axis, unit axis, radius.
  Cylinder(p~ : Vec3, a~ : Vec3, r~ : Double)
  /// Apex, unit axis (opening direction), half angle.
  Cone(apex~ : Vec3, a~ : Vec3, half~ : Double)
  Sphere(c~ : Vec3, r~ : Double)
  Torus(c~ : Vec3, a~ : Vec3, major~ : Double, minor~ : Double)
  Other
}

///|
/// Where a ray meets a surface: how far along it, where on the chart, and whether it only touches.
priv struct Hit {
  lam : Double
  uv : Pair
  grazing : Bool
}

///|
/// The distance of `q` from the axis through `o` along the unit `a`, and its height on it.
fn radius_height(q : Vec3, o : Vec3, a : Vec3) -> Pair {
  let w = q - o
  let h = w.dot(a)
  ((w - a.scale(h)).len(), h)
}

///|
/// Distance from `q` to the whole surface (a cone's nappe near `q`); infinite for planes and other
/// surfaces, which are not checked this way.
fn AnalyticSurface::distance(self : AnalyticSurface, q : Vec3) -> Double {
  match self {
    Cylinder(p~, a~, r~) => (radius_height(q, p, a).0 - r).abs()
    Cone(apex~, a~, half~) => {
      let (rho, h) = radius_height(q, apex, a)
      (rho * @det.cos(half) - h * @det.sin(half)).abs()
    }
    Sphere(c~, r~) => (q.dist(c) - r).abs()
    Torus(c~, a~, major~, minor~) => {
      let (rho, h) = radius_height(q, c, a)
      (@det.hypot(rho - major, h) - minor).abs()
    }
    Plane | Other => infinity
  }
}

///|
/// The distance of a point from the whole of a record's surface.
fn gap_to(surface : @brep.Surface) -> ((Vec3) -> Double) raise HlrError {
  let flat = (o : Vec3, u : Vec3, v : Vec3) => {
    match u.cross(v).normalized() {
      Some(n) => (q : Vec3) => (q - o).dot(n).abs()
      None => (_ : Vec3) => infinity
    }
  }
  let whole = (an : AnalyticSurface) => (q : Vec3) => an.distance(q)
  match surface {
    Plane(origin~, u_axis~, v_axis~) => flat(origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      flat(origin, u_point - origin, v_point - origin)
    Cylinder(frame~, radius~) => {
      let (o, _, _, z) = axes(frame)
      whole(Cylinder(p=o, a=z, r=radius))
    }
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let (o, _, _, z) = axes(frame)
      let apex = o - z.scale(radius_at_origin / @det.tan(half_angle))
      if half_angle > 0.0 {
        whole(Cone(apex~, a=z, half=half_angle))
      } else {
        whole(Cone(apex~, a=-z, half=-half_angle))
      }
    }
    Sphere(frame~, radius~) => whole(Sphere(c=frame.origin, r=radius))
    BallPatch(center~, radius~) => whole(Sphere(c=center, r=radius))
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      let (o, _, _, z) = axes(frame)
      whole(Torus(c=o, a=z, major=major_radius, minor=minor_radius))
    }
    Spline(..) | RationalSpline(..) => {
      let patch = patch_of(surface)
      q => {
        match patch.inverse(q, None) {
          Some(uv) => patch.point(uv).dist(q)
          None => infinity
        }
      }
    }
    PlacedRevolution(..) | Blend(..) | Sweep(..) =>
      raise Unsupported("surface intersection curve")
  }
}

///|
/// A unit vector square to `a`.
fn perp(a : Vec3) -> Vec3 {
  a.any_perp().normalized().unwrap_or(vec3(1.0, 0.0, 0.0))
}

///|
/// A frame's origin and its three axes.
fn axes(f : @brep.Frame) -> (Vec3, Vec3, Vec3, Vec3) {
  (f.origin, f.x_axis, f.y_axis, f.x_axis.cross(f.y_axis))
}

///|
/// The plane through `o` along `u` and `v`.
fn plane_chart(o : Vec3, u : Vec3, v : Vec3) -> S3 raise HlrError {
  match u.cross(v).normalized() {
    Some(n) => Plane(o~, u~, v~, n~)
    None => raise Unsupported("degenerate plane")
  }
}

///|
/// The patch of a record's spline surface.
fn patch_of(surface : @brep.Surface) -> Patch raise HlrError {
  match surface {
    Spline(u_knots~, v_knots~, points~) =>
      Patch::new(
        u_knots,
        v_knots,
        points.map(r => r.map(p => HPoint::weighted(p, 1.0))),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      Patch::new(u_knots, v_knots, homogeneous)
    _ => raise Unsupported("spline surface")
  }
}

///|
/// The chart of a face: its surface, in its own parameters where it is a plane or a spline and in
/// angle and height (angle and angle) where it is a cylinder, cone, sphere or torus, over the part
/// its NURBS form spans. A ball corner has no (u, v) of its own: its chart is its NURBS form, the
/// patch, on the sphere `ball_sphere` reads from its label.
fn S3::of_face(face : HlrFace) -> S3 raise HlrError {
  let surface = match (face.surface, face.nurbs) {
    (BallPatch(..), Some(patch)) => patch
    (BallPatch(..), None) => raise Invalid("ball patch without its form")
    (label, _) => label
  }
  match surface {
    Plane(origin~, u_axis~, v_axis~) => plane_chart(origin, u_axis, v_axis)
    // Parameter (1, 0) at `u_point`, (0, 1) at `v_point`.
    PlaneThrough(origin~, u_point~, v_point~) =>
      plane_chart(origin, u_point - origin, v_point - origin)
    Spline(..) | RationalSpline(..) => Nurbs(patch_of(surface))
    PlacedRevolution(..) => placed_revolution(face)
    Blend(..) | Sweep(..) => raise Unsupported("surface chart")
    label => S3::bounded(label, form_box(face, label))
  }
}

///|
/// A cylinder, cone, sphere or torus over `(angle, along)`: `along` the height on the frame's axis
/// of a cylinder or cone, the latitude of a sphere, a torus's tube angle from the frame (its tube
/// start counted in).
fn S3::bounded(s : @brep.Surface, range : (Pair, Pair)) -> S3 raise HlrError {
  let (angle, along) = range
  let rev = match s {
    Cylinder(frame~, radius~) => {
      let (o, x, _, z) = axes(frame)
      let at = (h : Double) => o + x.scale(radius) + z.scale(h)
      Rev::new(o, z, Some(x), Line(a=at(along.0), b=at(along.1)), angle)
    }
    Cone(frame~, radius_at_origin~, half_angle~) => {
      let (o, x, _, z) = axes(frame)
      let at = (h : Double) => {
        let r = radius_at_origin + h * @det.tan(half_angle)
        o + x.scale(r) + z.scale(h)
      }
      Rev::new(o, z, Some(x), Line(a=at(along.0), b=at(along.1)), angle)
    }
    Sphere(frame~, radius~) => {
      let (o, x, _, z) = axes(frame)
      Rev::new(
        o,
        z,
        Some(x),
        Arc(o~, x~, y=z, r=(radius, radius), range=along),
        angle,
      )
    }
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      let (o, x, _, z) = axes(frame)
      Rev::new(
        o,
        z,
        Some(x),
        Arc(
          o=o + x.scale(major_radius),
          x~,
          y=z,
          r=(minor_radius, minor_radius),
          range=along,
        ),
        angle,
      )
    }
    _ => raise Unsupported("surface chart")
  }
  Rev(rev)
}

///|
/// The recognised quadric or torus as a revolution chart: closed-form inversion and exact points
/// for trimming, whatever record the face was stored as. `h` bounds the axial extent of cylinders
/// and cones (the face's boundary along the axis); `toward` points from a sphere's centre to the
/// face.
fn S3::from_analytic(an : AnalyticSurface, h : Pair, toward : Vec3) -> S3? {
  let rev = turned(an, h, toward) catch { _ => None }
  match rev {
    Some(rev) => Some(Rev(rev))
    None => None
  }
}

///|
/// The recognised surface as a revolution (`S3::from_analytic`).
fn turned(an : AnalyticSurface, h : Pair, toward : Vec3) -> Rev? raise HlrError {
  let turn = (0.0, TAU)
  let rev = match an {
    Cylinder(p~, a~, r~) => {
      let e1 = perp(a)
      let at = (x : Double) => p + e1.scale(r) + a.scale(x)
      Rev::new(p, a, Some(e1), Line(a=at(h.0), b=at(h.1)), turn)
    }
    Cone(apex~, a~, half~) => {
      let e1 = perp(a)
      let at = (x : Double) => apex + a.scale(x) + e1.scale(x * @det.tan(half))
      Rev::new(
        apex,
        a,
        Some(e1),
        Line(a=at(h.0.fmax(0.0)), b=at(h.1.fmax(0.0))),
        turn,
      )
    }
    Sphere(c~, r~) => {
      // An axis square to the patch's direction keeps the poles off the patch.
      let a = perp(toward)
      let e1 = match toward.normalized() {
        Some(e) => e
        None => perp(a)
      }
      Rev::new(
        c,
        a,
        Some(e1),
        Arc(o=c, x=e1, y=a, r=(r, r), range=(-FRAC_PI_2, FRAC_PI_2)),
        turn,
      )
    }
    Torus(c~, a~, major~, minor~) => {
      let e1 = perp(a)
      Rev::new(
        c,
        a,
        Some(e1),
        Arc(
          o=c + e1.scale(major),
          x=e1,
          y=a,
          r=(minor, minor),
          range=(0.0, TAU),
        ),
        turn,
      )
    }
    Plane | Other => return None
  }
  Some(rev)
}

///|
/// A box that contains the whole surface for certain: the control-point hull of a spline (weights
/// are positive), the turned profile's hull for a revolution; `None` for planes.
fn S3::bound(self : S3) -> (Vec3, Vec3)? {
  match self {
    Plane(..) => None
    Nurbs(n) => hull_box(n.s.ctrl)
    Rev(r) => r.bound()
  }
}

///|
/// Silhouette curves of a revolution for direction `d`, traced along the profile: polylines of
/// exact points with their chord deviation, and exact curves where the silhouette is one.
fn S3::rev_silhouette(self : S3, d : Vec3) -> Array[(C3, Double)] {
  match self {
    Rev(r) => r.silhouette(d)
    _ => []
  }
}

///|
/// A spline patch whose control points all lie in one plane (to `tol` of its size) as that plane;
/// the convex hull property puts the whole patch in it.
fn S3::flat(self : S3, tol : Double) -> S3? {
  guard self is Nurbs(n) else { return None }
  let pts = n.s.ctrl.map(h => h.xyz().over(h.w))
  guard pts.get(0) is Some(o) else { return None }
  // The last of the furthest, as the original's search gives.
  let far = (key : (Vec3) -> Double) => {
    let mut best = pts[0]
    for p in pts {
      if total_cmp(key(p), key(best)) >= 0 {
        best = p
      }
    }
    best
  }
  let p1 = far(p => p.dist(o))
  guard (p1 - o).normalized() is Some(u) else { return None }
  let p2 = far(p => (p - o).cross(u).len())
  guard u.cross(p2 - o).normalized() is Some(nrm) else { return None }
  let size = (p1 - o).len()
  if pts.all(p => (p - o).dot(nrm).abs() <= tol * size) {
    Some(Plane(o~, u~, v=nrm.cross(u), n=nrm))
  } else {
    None
  }
}

///|
fn S3::domain(self : S3) -> (Pair, Pair) {
  match self {
    Plane(..) => {
      let all = (@double.neg_infinity, infinity)
      (all, all)
    }
    Rev(r) => (r.theta, r.dom)
    Nurbs(n) => n.dom
  }
}

///|
fn S3::periods(self : S3) -> (Double?, Double?) {
  match self {
    Rev(r) =>
      (
        if r.theta.1 - r.theta.0 >= TAU - 1.0e-9 {
          Some(TAU)
        } else {
          None
        },
        if r.closed {
          Some(r.dom.1 - r.dom.0)
        } else {
          None
        },
      )
    _ => (None, None)
  }
}

///|
fn S3::point(self : S3, uv : Pair) -> Vec3 {
  match self {
    Plane(o~, u~, v~, ..) => o + u.scale(uv.0) + v.scale(uv.1)
    Rev(r) => r.point(uv)
    Nurbs(n) => n.point(uv)
  }
}

///|
fn S3::partials(self : S3, uv : Pair) -> (Vec3, Vec3) {
  match self {
    Plane(u~, v~, ..) => (u, v)
    _ => {
      let d = self.domain()
      let periods = self.periods()
      let fd = (k : Int32) => {
        let (d0, d1) = pick(d, k)
        let h = (d1 - d0) * 1.0e-6
        let x = pick(uv, k)
        let turns = !(pick(periods, k) is None)
        let lo = if turns { x - h } else { (x - h).fmax(d0) }
        let hi = if turns { x + h } else { (x + h).fmin(d1) }
        if hi - lo <= 0.0 {
          vec3_zero
        } else {
          (self.point(with_entry(uv, k, hi)) - self.point(with_entry(uv, k, lo))).over(
            hi - lo,
          )
        }
      }
      (fd(0), fd(1))
    }
  }
}

///|
/// The chart normal `Su x Sv`, unit, or `None` at a singular point.
fn S3::normal(self : S3, uv : Pair) -> Vec3? {
  match self {
    Plane(n~, ..) => Some(n)
    _ => {
      let (su, sv) = self.partials(uv)
      su.cross(sv).normalized()
    }
  }
}

///|
/// Chart coordinates of a point on (or very near) the surface. `hint` guides spline Newton
/// iterations and the choice of periodic branch.
fn S3::inverse(self : S3, p : Vec3, hint : Pair?) -> Pair? {
  match self {
    Plane(o~, u~, v~, ..) => {
      let w = p - o
      let uu = u.dot(u)
      let uv = u.dot(v)
      let vv = v.dot(v)
      let det = uu * vv - uv * uv
      if det.abs() <= 1.0e-300 {
        return None
      }
      let bu = w.dot(u)
      let bv = w.dot(v)
      Some(((bu * vv - bv * uv) / det, (bv * uu - bu * uv) / det))
    }
    Rev(r) => Some(r.inverse(p, hint))
    Nurbs(n) => n.inverse(p, hint)
  }
}

///|
/// Ray hits along unit `d` from `p0` with `lam` in `range` (the face's box along the ray).
fn S3::ray(
  self : S3,
  p0 : Vec3,
  d : Vec3,
  range : Pair,
  out : Array[Hit],
) -> Unit {
  match self {
    Plane(o~, n~, ..) => {
      let nd = n.dot(d)
      if nd.abs() < 1.0e-12 {
        return
      }
      let lam = n.dot(o - p0) / nd
      if lam >= range.0 && lam <= range.1 {
        if self.inverse(p0 + d.scale(lam), None) is Some(uv) {
          out.push({ lam, uv, grazing: nd.abs() < 1.0e-6, })
        }
      }
    }
    Rev(r) => r.ray(p0, d, range, out)
    Nurbs(n) => n.ray(p0, d, range, out)
  }
}

///|
/// Ray hits using the recognised analytic form when there is one (closed form for quadrics, a
/// sampled distance for tori), else the record's own intersection.
fn S3::ray_as(
  self : S3,
  an : AnalyticSurface,
  p0 : Vec3,
  d : Vec3,
  range : Pair,
  out : Array[Hit],
) -> Unit {
  let lams = match an {
    Cylinder(p~, a~, r~) => {
      let v = d - a.scale(d.dot(a))
      let w = p0 - p
      let w = w - a.scale(w.dot(a))
      let along = v.dot(v)
      let roots = quadratic(along, 2.0 * v.dot(w), w.dot(w) - r * r)
      // A ray within 1e-7 of the axis' direction runs along the wall: where it crosses is rounding.
      if along <= 1.0e-14 {
        roots.map(root => (root.0, true))
      } else {
        roots
      }
    }
    Cone(apex~, a~, half~) => {
      let w = p0 - apex
      let c2 = @det.powi(@det.cos(half), 2)
      let da = d.dot(a)
      let wa = w.dot(a)
      quadratic(
        da * da - c2,
        2.0 * (da * wa - c2 * d.dot(w)),
        wa * wa - c2 * w.dot(w),
      ).filter(root => (w + d.scale(root.0)).dot(a) >= 0.0)
    }
    Sphere(c~, r~) => {
      let w = p0 - c
      quadratic(1.0, 2.0 * d.dot(w), w.dot(w) - r * r)
    }
    Torus(c~, a~, major~, minor~) =>
      torus_roots(p0 - c, d, a, major, minor, range)
    Plane | Other => {
      self.ray(p0, d, range, out)
      return
    }
  }
  for root in lams {
    let (lam, grazing) = root
    if lam >= range.0 && lam <= range.1 {
      // The analytic surface extends past this record's domain: keep hits on it only.
      let p = p0 + d.scale(lam)
      if self.inverse(p, None) is Some(uv) &&
        self.point(uv).dist(p) <= 1.0e-7 * (1.0 + p.len()) {
        out.push({ lam, uv, grazing, })
      }
    }
  }
}

///|
/// Which analytic surface this is, checked at sample points to `tol` relative to its size.
fn S3::analytic(self : S3, tol : Double) -> AnalyticSurface {
  match self {
    Plane(..) => Plane
    Rev(r) => r.analytic(tol)
    Nurbs(n) => n.analytic(tol)
  }
}

///|
/// Real roots of `a x^2 + b x + c`, a double root flagged as grazing.
fn quadratic(a : Double, b : Double, c : Double) -> Array[(Double, Bool)] {
  let scale = b * b + (a * c).abs()
  if a.abs() <= 1.0e-14 * (1.0 + b.abs()) {
    return if b.abs() > 1.0e-300 { [(-c / b, false)] } else { [] }
  }
  let disc = b * b - 4.0 * a * c
  if disc < -1.0e-12 * scale {
    return []
  }
  if disc <= 1.0e-12 * scale {
    return [(-b / (2.0 * a), true)]
  }
  // Numerically stable pair.
  let q = -0.5 * (b + sign_of(b) * disc.sqrt())
  [(q / a, false), (c / q, false)]
}

///|
/// Roots of the torus along a ray, by sampling and bisection; dips that touch zero without a sign
/// change are grazing.
fn torus_roots(
  w : Vec3,
  d : Vec3,
  a : Vec3,
  big : Double,
  small : Double,
  range : Pair,
) -> Array[(Double, Bool)] {
  // Signed distance from the tube: distance to the centre circle less the tube radius, computed
  // directly (no quartic), so a thin tube on a large ring keeps its precision.
  let g = (l : Double) => {
    let p = w + d.scale(l)
    let z = p.dot(a)
    let rho = (p - a.scale(z)).len()
    @det.hypot(rho - big, z) - small
  }
  // Sample only where the ray is inside the shell |z| <= r, R - r <= rho <= R + r, in steps of a
  // quarter of the tube radius. The shell is padded: a crossing exactly on its surface must fall
  // strictly inside a sampled piece.
  let m = 0.5 * small + 1.0e-9 * big
  let z0 = w.dot(a)
  let dz = d.dot(a)
  let mut span = range
  if dz.abs() > 1.0e-300 {
    let l0 = (-small - m - z0) / dz
    let l1 = (small + m - z0) / dz
    span = (span.0.fmax(l0.fmin(l1)), span.1.fmin(l0.fmax(l1)))
  } else if z0.abs() > small + m {
    return []
  }
  // rho^2 along the ray: |w_perp + l d_perp|^2.
  let wp = w - a.scale(z0)
  let dp = d - a.scale(dz)
  let qa = dp.dot(dp)
  let qb = 2.0 * wp.dot(dp)
  let qc = wp.dot(wp)
  // Where rho^2 <= r2.
  let within = (r2 : Double) => {
    if qa <= 1.0e-300 {
      return if qc <= r2 {
        Some((@double.neg_infinity, infinity))
      } else {
        None
      }
    }
    let disc = qb * qb - 4.0 * qa * (qc - r2)
    if disc >= 0.0 {
      Some(((-qb - disc.sqrt()) / (2.0 * qa), (-qb + disc.sqrt()) / (2.0 * qa)))
    } else {
      None
    }
  }
  guard within(@det.powi(big + small + m, 2)) is Some(outer) else { return [] }
  span = (span.0.fmax(outer.0), span.1.fmin(outer.1))
  if !(span.1 > span.0) {
    return []
  }
  // Remove the inside of the inner radius, leaving up to two pieces.
  let mut pieces = [span]
  if big > small + m {
    if within(@det.powi(big - small - m, 2)) is Some(inner) {
      pieces = [(span.0, span.1.fmin(inner.0)), (span.0.fmax(inner.1), span.1)]
    }
  }
  // |g| is 1-Lipschitz along the ray: two samples whose values share a sign and add up to more than
  // their distance cannot have a crossing between them. Other pairs are halved down to a thousandth
  // of the tube radius, so a shallow cut through the tube is still found.
  let fine = 1.0e-3 * small
  let out : Array[(Double, Bool)] = []
  for piece in pieces {
    let (s0, s1) = piece
    if !(s1 > s0) {
      continue
    }
    let n = clamp_to(((s1 - s0) / (0.25 * small)).ceil(), 8.0, 1000000.0).to_int()
    let at = (i : Int32) => s0 + (s1 - s0) * i.to_double() / n.to_double()
    let vals = Array::makei(n + 1, i => g(at(i)))
    let stack = []
    for i = n - 1; i >= 0; i = i - 1 {
      stack.push((at(i), at(i + 1), vals[i], vals[i + 1]))
    }
    let mut budget = 1000000
    while stack.pop() is Some((lo0, hi0, ga, gb)) {
      budget -= 1
      if budget <= 0 {
        break
      }
      if ga != 0.0 && gb != 0.0 && sign_of(ga) != sign_of(gb) {
        let mut lo = lo0
        let mut hi = hi0
        let mut glo = ga
        for _ in 0..<80 {
          let mid = 0.5 * (lo + hi)
          let gm = g(mid)
          if sign_of(gm) == sign_of(glo) {
            lo = mid
            glo = gm
          } else {
            hi = mid
          }
        }
        out.push((0.5 * (lo + hi), false))
        continue
      }
      if ga.abs() + gb.abs() > hi0 - lo0 {
        continue
      }
      let m = 0.5 * (lo0 + hi0)
      let gm = g(m)
      if hi0 - lo0 <= fine {
        // Close to the tube without crossing it: a touch when it is a dip inside the shell.
        if gm > 0.0 &&
          gm <= ga &&
          gm <= gb &&
          lo0 > s0 &&
          hi0 < s1 &&
          gm < 1.0e-4 * small.fmax(1.0e-9 * big) {
          out.push((m, true))
        }
        continue
      }
      stack.push((m, hi0, gm, gb))
      stack.push((lo0, m, ga, gm))
    }
  }
  stable_sort(out, (x, y) => total_cmp(x.0, y.0))
  dedup_by(out, (x, y) => (x.0 - y.0).abs() <= fine && x.1 == y.1)
}

///|
/// The sphere a ball corner lies on, as its label gives it: its definition, never recognised from
/// samples of its patch. `None` for every other face.
fn ball_sphere(face : HlrFace) -> AnalyticSurface? raise HlrError {
  guard face.surface is BallPatch(center~, radius~) else { return None }
  if !(center.is_finite() && radius.is_finite() && radius > 0.0) {
    raise Invalid("ball patch sphere")
  }
  Some(Sphere(c=center, r=radius))
}

///|
/// Steps per direction when a face's NURBS form is read back onto its label: along a direction that
/// turns (at most a turn, in rational quarter arcs) each step stays well within half a turn.
const FORM_STEPS : Int32 = 16

///|
/// The angle `x` on the turn nearest `near`.
fn unwrapped(x : Double, near : Double) -> Double {
  x + TAU * @values.round_half_away((near - x) / TAU)
}

///|
/// A cylinder, cone, sphere or torus face's box on its label (`S3::bounded`): where its form's points
/// over its domain lie on the label's frame, whichever way round the form runs.
fn form_box(
  face : HlrFace,
  label : @brep.Surface,
) -> (Pair, Pair) raise HlrError {
  let frame = match label {
    Cylinder(frame~, ..)
    | Cone(frame~, ..)
    | Sphere(frame~, ..)
    | Torus(frame~, ..) => frame
    _ => raise Unsupported("surface chart")
  }
  let (o, x, y, z) = axes(frame)
  let turns = label is Torus(..)
  let (angle, second) = sampled_box(face, turns, p => {
    let w = p - o
    let a = w.dot(x)
    let b = w.dot(y)
    let rho = @det.hypot(a, b)
    let along = match label {
      Sphere(..) => @det.atan2(w.dot(z), rho)
      Torus(major_radius~, ..) => @det.atan2(w.dot(z), rho - major_radius)
      _ => w.dot(z)
    }
    (rho, @det.atan2(b, a), along)
  })
  if !(second.0 < second.1) {
    raise Invalid("surface form domain")
  }
  if turns && second.1 - second.0 >= TAU - 1.0e-9 {
    (angle, (second.0, second.0 + TAU))
  } else {
    (angle, second)
  }
}

///|
/// The range of the angle about the axis and of a second coordinate over a form's points on a grid of
/// the face's domain; `at` gives a point's distance from the axis, angle and second coordinate, the
/// second an angle too when `turns`. Angles are unwrapped from point to point, row after row, so a
/// face that goes round comes to one turn. On the axis (a pole, an apex) there is no angle.
fn sampled_box(
  face : HlrFace,
  turns : Bool,
  at : (Vec3) -> (Double, Double, Double),
) -> (Pair, Pair) raise HlrError {
  guard face.nurbs is Some(form) else {
    raise Invalid("analytic surface without its form")
  }
  let net = match form {
    Spline(u_knots~, v_knots~, points~) =>
      Net::new(
        u_knots,
        v_knots,
        points.map(r => r.map(p => HPoint::weighted(p, 1.0))),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      Net::new(u_knots, v_knots, homogeneous)
    _ => None
  }
  guard net is Some(net) else { raise Invalid("surface form") }
  let (du, dv) = face.domain
  let step = (d : Pair, k : Int32) => {
    d.0 + (d.1 - d.0) * k.to_double() / FORM_STEPS.to_double()
  }
  let samples = []
  let mut widest = 0.0
  for j in 0..<(FORM_STEPS + 1) {
    for i in 0..<(FORM_STEPS + 1) {
      guard net.eval(step(du, i), step(dv, j)) is Some(p) else {
        raise Invalid("surface form")
      }
      let s = at(p)
      widest = widest.fmax(s.0)
      samples.push(s)
    }
  }
  let mut angle = (infinity, @double.neg_infinity)
  let mut second = (infinity, @double.neg_infinity)
  // Each row starts next to the start of the one before.
  let mut row_a : Double? = None
  let mut row_s : Double? = None
  for j in 0..<(FORM_STEPS + 1) {
    let mut last_a = row_a
    let mut last_s = row_s
    for i in 0..<(FORM_STEPS + 1) {
      let (rho, a, s) = samples[j * (FORM_STEPS + 1) + i]
      if rho > 1.0e-6 * widest {
        let a = match last_a {
          Some(l) => unwrapped(a, l)
          None => a
        }
        angle = (angle.0.fmin(a), angle.1.fmax(a))
        last_a = Some(a)
        if i == 0 || row_a is None {
          row_a = Some(a)
        }
      }
      let s = match last_s {
        Some(l) if turns => unwrapped(s, l)
        _ => s
      }
      second = (second.0.fmin(s), second.1.fmax(s))
      last_s = Some(s)
      if i == 0 {
        row_s = Some(s)
      }
    }
  }
  if !(angle.0 < angle.1) {
    raise Invalid("surface form domain")
  }
  (angle, second)
}

///|
/// How far a rotation may be from orthonormal (per entry of RᵀR − I) and its determinant from 1.
const ORTHONORMAL : Double = 1.0e-9

///|
/// The rigid motion of an affine matrix (columns 0–2 the images of x, y and z, column 3 the
/// translation) as its columns, or `None` when its linear part scales, shears or reflects.
fn rigid_columns(m : Array[HPoint]) -> (Vec3, Vec3, Vec3, Vec3)? {
  guard m is [c0, c1, c2, c3] else { return None }
  if m.any(c => !c.is_finite()) ||
    c0.w != 0.0 ||
    c1.w != 0.0 ||
    c2.w != 0.0 ||
    c3.w != 1.0 {
    return None
  }
  let columns = [c0.xyz(), c1.xyz(), c2.xyz()]
  for i, ci in columns {
    for j, cj in columns {
      let want = if i == j { 1.0 } else { 0.0 }
      if (ci.dot(cj) - want).abs() > ORTHONORMAL {
        return None
      }
    }
  }
  let det = columns[0].dot(columns[1].cross(columns[2]))
  if (det - 1.0).abs() <= ORTHONORMAL {
    Some((columns[0], columns[1], columns[2], c3.xyz()))
  } else {
    None
  }
}

///|
/// The angle at parameter `s` of a conic's form, on its frame's quarter grid.
fn form_angle(s : Double) -> Double {
  let q = s.floor()
  let u = s - q
  let eighth = PI / 8.0
  q * FRAC_PI_2 + 2.0 * (@det.atan((2.0 * u - 1.0) * @det.tan(eighth)) + eighth)
}

///|
/// A placed revolution's chart. Its placement must be rigid: then it is a revolution of the placed
/// profile about the placed axis. Any other (which may scale it unevenly) is refused. The profile's
/// range is `domain` along it: its own parameter, a conic's on its form's quarter grid.
fn placed_revolution(face : HlrFace) -> S3 raise HlrError {
  guard face.surface
    is PlacedRevolution(profile~, origin~, axis~, matrix~, forward~) else {
    raise Unsupported("surface chart")
  }
  guard rigid_columns(matrix) is Some((cx, cy, cz, shift)) else {
    raise Unsupported("placed revolution surface")
  }
  let along = if forward { face.domain.0 } else { face.domain.1 }
  let conic = profile is (Circle(..) | Ellipse(..))
  let range = if conic {
    (form_angle(along.0), form_angle(along.1))
  } else {
    along
  }
  if conic && !(range.1 - range.0 <= TAU * (1.0 + 1.0e-9)) {
    raise Invalid("revolution profile range")
  }
  let direction = (d : Vec3) => cx.scale(d.x) + cy.scale(d.y) + cz.scale(d.z)
  let point = (p : Vec3) => direction(p) + shift
  let curve = C3::bounded(profile, range).placed(point, direction)
  let o = point(origin)
  guard direction(axis).normalized() is Some(a) else {
    raise Unsupported("zero revolution axis")
  }
  let start = curve.at(curve.domain().0) - o
  let e1 = match (start - a.scale(start.dot(a))).normalized() {
    Some(e) => e
    None => perp(a)
  }
  let e2 = a.cross(e1)
  let (angle, _) = sampled_box(face, false, p => {
    let w = p - o
    let h = w.dot(a)
    let radial = w - a.scale(h)
    (radial.len(), @det.atan2(radial.dot(e2), radial.dot(e1)), h)
  })
  Rev(Rev::new(o, a, Some(e1), curve, angle))
}
