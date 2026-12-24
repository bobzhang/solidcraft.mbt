// Ported from solidcore/crates/solidcore-step/src/write/topology.rs (its first half): the
// record's curves, surfaces and pcurves as STEP's, exactly, and how their parameters map.

///|
fn unsupported(what : String) -> StepError {
  Refused("not supported yet: STEP export of \{what}")
}

///|
fn unit(a : Vec3, what : String) -> Vec3 raise StepError {
  match unit_or(a) {
    Some(u) => u
    None => raise Refused("a degenerate \{what}")
  }
}

///|
/// The record's surface parameters as the STEP surface's: `(u', v') = m · (u, v) + t`, `m`
/// by rows.
priv struct Affine2 {
  m : ((Double, Double), (Double, Double))
  t : (Double, Double)
}

///|
let same_parameters : Affine2 = { m: ((1.0, 0.0), (0.0, 1.0)), t: (0.0, 0.0), }

///|
fn Affine2::apply(self : Affine2, p : Vec2) -> Vec2 {
  let (a, b) = self.m
  @values.vec2(
    a.0 * p.x + a.1 * p.y + self.t.0,
    b.0 * p.x + b.1 * p.y + self.t.1,
  )
}

///|
/// Whether the record's natural normal is the STEP surface's.
fn Affine2::keeps_normal(self : Affine2) -> Bool {
  let (a, b) = self.m
  a.0 * b.1 - a.1 * b.0 > 0.0
}

///|
fn placement(f : @brep.Frame) -> Placement {
  { origin: f.origin, axis: f.x_axis.cross(f.y_axis), x: f.x_axis, }
}

///|
/// Homogeneous points as points and weights.
fn split_weights(
  h : Array[HPoint],
) -> (Array[Vec3], Array[Double]) raise StepError {
  let points = []
  let weights = []
  for p in h {
    guard p.w > 0.0 else { raise Refused("a non-positive rational weight") }
    points.push(@values.vec3(p.x / p.w, p.y / p.w, p.z / p.w))
    weights.push(p.w)
  }
  (points, weights)
}

///|
/// A record's curve as STEP's, and the shift from the record's parameter to STEP's: not zero
/// only for an ellipse whose first radius is the smaller, which is turned a quarter turn about
/// its normal, STEP's first semi-axis being the larger.
fn step_curve(c : @brep.Curve) -> (StepCurve, Double) raise StepError {
  match c {
    Line(start~, end~) => {
      let d = end - start
      (Line(origin=start, direction=unit(d, "line"), magnitude=d.len()), 0.0)
    }
    Circle(frame~, radius~) => (Circle(at=placement(frame), radius~), 0.0)
    Ellipse(frame~, radii=(a, b)) =>
      if a < b {
        let at = {
          origin: frame.origin,
          axis: frame.x_axis.cross(frame.y_axis),
          x: frame.y_axis,
        }
        (Ellipse(at~, major=b, minor=a), -FRAC_PI_2)
      } else {
        (Ellipse(at=placement(frame), major=a, minor=b), 0.0)
      }
    Polyline(points~) => (Polyline(points), 0.0)
    Spline(knots~, points~) => (Spline({ knots, points, weights: None, }), 0.0)
    RationalSpline(knots~, homogeneous~) => {
      let (points, w) = split_weights(homogeneous)
      (Spline({ knots, points, weights: Some(w), }), 0.0)
    }
    SurfaceIntersection(..) => raise unsupported("a traced intersection curve")
  }
}

///|
/// The plane `origin + u a + v b` on the orthonormal frame of `a` and its normal.
fn step_plane(
  origin : Vec3,
  a : Vec3,
  b : Vec3,
) -> (StepSurface, Affine2) raise StepError {
  let x = unit(a, "plane")
  let z = unit(a.cross(b), "plane")
  let y = z.cross(x)
  (
    Plane(at={ origin, axis: z, x, }),
    { m: ((a.dot(x), b.dot(x)), (a.dot(y), b.dot(y))), t: (0.0, 0.0), },
  )
}

///|
/// How far (relative to its scales) a revolution's placement may be from one that keeps it a
/// revolution, or from a similarity.
const SIMILAR : Double = 1.0e-9

///|
/// A record's curve mapped by the affine map of columns `l` and translation `t`: the same kind
/// on the same parameter. A conic stays one only under a similarity, whose scale is given.
fn placed_curve(
  c : @brep.Curve,
  l : (Vec3, Vec3, Vec3),
  t : Vec3,
  similarity : Double?,
) -> @brep.Curve raise StepError {
  let linear = (p : Vec3) => l.0.scale(p.x) + l.1.scale(p.y) + l.2.scale(p.z)
  let moved = (p : Vec3) => linear(p) + t
  let conic = (f : @brep.Frame) => {
    guard similarity is Some(k) else {
      raise unsupported("a revolution of a conic under a non-uniform placement")
    }
    (
      (
        {
          origin: moved(f.origin),
          x_axis: unit(linear(f.x_axis), "frame"),
          y_axis: unit(linear(f.y_axis), "frame"),
        } : @brep.Frame),
      k,
    )
  }
  match c {
    Line(start~, end~) => Line(start=moved(start), end=moved(end))
    Circle(frame~, radius~) => {
      let (frame, k) = conic(frame)
      Circle(frame~, radius=radius * k)
    }
    Ellipse(frame~, radii~) => {
      let (frame, k) = conic(frame)
      Ellipse(frame~, radii=(radii.0 * k, radii.1 * k))
    }
    Polyline(points~) => Polyline(points=points.map(moved))
    Spline(knots~, points~) => Spline(knots~, points=points.map(moved))
    RationalSpline(knots~, homogeneous~) => {
      let (points, w) = split_weights(homogeneous)
      RationalSpline(
        knots~,
        homogeneous=points.mapi((i, p) => hpoint(moved(p), w[i])),
      )
    }
    SurfaceIntersection(..) =>
      raise unsupported("a revolution of a traced intersection curve")
  }
}

///|
/// `profile` revolved about `origin` and `axis`, then placed by `matrix`: exact where the
/// placement maps revolutions about the axis onto revolutions.
fn step_revolution(
  profile : @brep.Curve,
  origin : Vec3,
  axis : Vec3,
  matrix : Array[HPoint],
  forward : Bool,
) -> (StepSurface, Affine2) raise StepError {
  guard matrix is [c0, c1, c2, c3] else {
    raise Refused("a placement of other than four columns")
  }
  let l = (c0.xyz(), c1.xyz(), c2.xyz())
  let t = c3.xyz()
  let linear = (p : Vec3) => l.0.scale(p.x) + l.1.scale(p.y) + l.2.scale(p.z)
  let k = unit(axis, "revolution axis")
  let e1 = unit(
    if k.x.abs() < 0.9 {
      k.cross(@values.vec3_x)
    } else {
      k.cross(@values.vec3_y)
    },
    "revolution axis",
  )
  let e2 = k.cross(e1)
  let (le1, le2, lk) = (linear(e1), linear(e2), linear(k))
  let (across, along) = (le1.len(), lk.len())
  let most = fmax(across, along)
  let near = (x : Double, y : Double) => (x - y).abs() <= SIMILAR * most
  guard across > 0.0 &&
    along > 0.0 &&
    near(le2.len(), across) &&
    near(le1.dot(le2) / most, 0.0) &&
    near(le1.dot(lk) / most, 0.0) &&
    near(le2.dot(lk) / most, 0.0) else {
    raise unsupported(
      "a revolution under a placement that does not keep it one",
    )
  }
  let turn = if l.0.cross(l.1).dot(l.2) > 0.0 { 1.0 } else { -1.0 }
  let similarity = if near(across, along) { Some(across) } else { None }
  let (profile, shift) = step_curve(placed_curve(profile, l, t, similarity))
  let surface = Revolution(
    profile~,
    origin=linear(origin) + t,
    axis=lk.scale(1.0 / along),
  )
  // The record's (u, v) is (profile, angle) when `forward`, else (angle, profile).
  let m = if forward {
    ((0.0, turn), (1.0, 0.0))
  } else {
    ((turn, 0.0), (0.0, 1.0))
  }
  (surface, { m, t: (0.0, shift), })
}

///|
/// Whether a torus' tube reaches its axis.
fn singular_torus(s : @brep.Surface, tolerance : Double) -> Bool {
  s is Torus(major_radius~, minor_radius~, ..) &&
  major_radius - minor_radius <= tolerance
}

///|
/// A record's surface as STEP's, and how the record's (u, v) map onto it.
fn step_surface(s : @brep.Surface) -> (StepSurface, Affine2) raise StepError {
  match s {
    Plane(origin~, u_axis~, v_axis~) => step_plane(origin, u_axis, v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      step_plane(origin, u_point - origin, v_point - origin)
    Cylinder(frame~, radius~) =>
      (Cylinder(at=placement(frame), radius~), same_parameters)
    Cone(frame~, radius_at_origin~, half_angle~) => {
      if half_angle == 0.0 {
        // STEP's angle must be above 0: the cylinder over the section, in the same (u, v).
        guard radius_at_origin > 0.0 else {
          raise unsupported("a cone of no angle and no radius")
        }
        return (
          Cylinder(at=placement(frame), radius=radius_at_origin),
          same_parameters,
        )
      }
      // A cone narrowing along z is the one widening along −z, turned over about x.
      let k = if half_angle < 0.0 { -1.0 } else { 1.0 }
      let p = placement(frame)
      (
        Cone(
          at={ ..p, axis: p.axis.scale(k), },
          radius=radius_at_origin,
          angle=half_angle.abs(),
        ),
        { m: ((k, 0.0), (0.0, k)), t: (0.0, 0.0), },
      )
    }
    Sphere(frame~, radius~) =>
      (Sphere(at=placement(frame), radius~), same_parameters)
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      if singular_torus(s, 0.0) {
        raise unsupported("a singular torus without its NURBS form")
      }
      (
        Torus(at=placement(frame), major=major_radius, minor=minor_radius),
        same_parameters,
      )
    }
    Spline(u_knots~, v_knots~, points~) => {
      guard Net::of(s) is Some(_) else {
        raise Refused("a B-spline whose knots do not fit its points")
      }
      (Spline({ u_knots, v_knots, points, weights: None, }), same_parameters)
    }
    RationalSpline(u_knots~, v_knots~, homogeneous~) => {
      guard Net::of(s) is Some(_) else {
        raise Refused("a B-spline whose knots do not fit its points")
      }
      let points = []
      let weights = []
      for row in homogeneous {
        let (p, w) = split_weights(row)
        points.push(p)
        weights.push(w)
      }
      (
        Spline({ u_knots, v_knots, points, weights: Some(weights), }),
        same_parameters,
      )
    }
    PlacedRevolution(profile~, origin~, axis~, matrix~, forward~) =>
      step_revolution(profile, origin, axis, matrix, forward)
    // Their faces are written as their NURBS form.
    BallPatch(..) => raise Refused("a ball patch without its NURBS form")
    Blend(..) => raise Refused("a blend without its NURBS form")
    Sweep(..) => raise Refused("a sweep without its NURBS form")
  }
}

///|
/// Whether a face is written as its NURBS form, with its pcurves: STEP has no surface for
/// what it is.
fn as_form(face : @brep.Face, tolerance : Double) -> Bool {
  face.nurbs is Some(_) &&
  (
    face.surface is (BallPatch(..) | Blend(..) | Sweep(..)) ||
    singular_torus(face.surface, tolerance)
  )
}

///|
/// For a face on its NURBS form, written as the analytic surface it is: only whether its
/// natural normal (the form's) is the STEP surface's carries over.
fn form_map(
  analytic : @brep.Surface,
  form : @brep.Surface,
  domain : ((Double, Double), (Double, Double)),
  map : Affine2,
) -> Affine2? {
  guard Net::of(form) is Some(net) &&
    net.derivs(0.5 * (domain.0.0 + domain.0.1), 0.5 * (domain.1.0 + domain.1.1))
    is Some((p, su, sv)) else {
    return None
  }
  let away = (f : @brep.Frame) => {
    let z = f.x_axis.cross(f.y_axis)
    let d = p - f.origin
    d - z.scale(d.dot(z))
  }
  let outward = match analytic {
    Cylinder(frame~, ..) | Cone(frame~, ..) => away(frame)
    Sphere(frame~, ..) => p - frame.origin
    Torus(frame~, major_radius~, ..) => {
      guard unit_or(away(frame)) is Some(r) else { return None }
      p - (frame.origin + r.scale(major_radius))
    }
    PlacedRevolution(profile~, origin~, axis~, matrix~, ..) => {
      guard matrix is [c0, c1, c2, c3] &&
        revolved_normal(profile, origin, axis, (c0, c1, c2, c3), p) is Some(n) else {
        return None
      }
      // (STEP's natural normal itself: angle first, then the profile)
      let along = su.cross(sv).dot(n)
      guard along.abs() > 0.0 else { return None }
      return Some({
        m: ((1.0, 0.0), (0.0, if along > 0.0 { 1.0 } else { -1.0 })),
        t: (0.0, 0.0),
      })
    }
    _ => return None
  }
  let along = su.cross(sv).dot(outward)
  guard along.abs() > 0.0 else { return None }
  let keeps = (along > 0.0) == map.keeps_normal()
  Some({
    m: ((1.0, 0.0), (0.0, if keeps { 1.0 } else { -1.0 })),
    t: (0.0, 0.0),
  })
}

///|
/// The normal (angle first, then the profile) that `profile` turned about its axis and placed
/// has at the point nearest to `p`.
fn revolved_normal(
  profile : @brep.Curve,
  origin : Vec3,
  axis : Vec3,
  placed : (HPoint, HPoint, HPoint, HPoint),
  p : Vec3,
) -> Vec3? {
  let (a, b, c, t) = (
    placed.0.xyz(),
    placed.1.xyz(),
    placed.2.xyz(),
    placed.3.xyz(),
  )
  let linear = (v : Vec3) => a.scale(v.x) + b.scale(v.y) + c.scale(v.z)
  guard unit_or(linear(axis)) is Some(k) else { return None }
  let o = linear(origin) + t
  let flat = (q : Vec3) => {
    let d = q - o
    let h = d.dot(k)
    ((d - k.scale(h)).len(), h)
  }
  let curve = CurveEval::of(profile)
  let (lo, hi) = match profile.natural() {
    Periodic => (0.0, TAU)
    Range(lo, hi) =>
      if lo.is_inf() || hi.is_inf() {
        // A line: where it is as far along the axis, or as far from it, as p.
        guard curve is Line(q, d) else { return None }
        let e = linear(q) + t
        let f = linear(d)
        let at = (p - e).dot(f) / f.dot(f)
        let reach = 2.0 + 2.0 * p.dist(o) / f.len()
        (at - reach, at + reach)
      } else {
        (lo, hi)
      }
  }
  let (r, h) = flat(p)
  let off = (s : Double) => {
    match curve.point(s) {
      Some(q) => {
        let (x, y) = flat(linear(q) + t)
        @det.hypot(x - r, y - h)
      }
      None => inf
    }
  }
  let (at, _) = least(off, lo, hi, 256)
  guard curve.derivs(at) is Some((q, d)) else { return None }
  let q = linear(q) + t
  let d = linear(d)
  let radial = q - o - k.scale((q - o).dot(k))
  guard unit_or(radial) is Some(e) &&
    unit_or(p - o - k.scale((p - o).dot(k))) is Some(here) else {
    return None
  }
  // The profile's direction there, turned to the half plane of p.
  let around = k.cross(e)
  let tangent = here.scale(d.dot(e)) +
    k.cross(here).scale(d.dot(around)) +
    k.scale(d.dot(k))
  Some(k.cross(here).cross(tangent))
}

///|
/// Where `f` is least between `lo` and `hi`: the best of `n` samples, then narrowed.
fn least(
  f : (Double) -> Double,
  lo : Double,
  hi : Double,
  n : Int32,
) -> (Double, Double) {
  let step = (hi - lo) / n.to_double()
  let mut at = lo
  let mut best = inf
  for i in 0..<(n + 1) {
    let t = lo + step * i.to_double()
    let d = f(t)
    if d < best {
      best = d
      at = t
    }
  }
  let mut a = fmax(lo, at - step)
  let mut b = fmin(hi, at + step)
  for _ in 0..<80 {
    let c = a + (b - a) * 0.381966011250105
    let d = b - (b - a) * 0.381966011250105
    if !(a < c && c < d && d < b) {
      break
    }
    if f(c) <= f(d) {
      b = d
    } else {
      a = c
    }
  }
  let m = 0.5 * (a + b)
  let fm = f(m)
  if fm < best {
    (m, fm)
  } else {
    (at, best)
  }
}
