// Whether two free-form faces lie on one surface of revolution. Ported from
// solidcore-kernel/src/query/same_surface.rs (`same_revolution` and its helpers) and
// surface/face_surface.rs (`meridian_direction`, `transform_record_curve`).
//
// Two steps of the original lean on parts of its kernel that are not ported, and are done
// another way here:
//  - a rational spline is recognised as a revolution (`recognise_placed_revolution`) by reading
//    its rows as circular arcs about one axis, as the original does, and checking every row
//    against that axis to `ARC_ROUNDING` of the net's size, where the original bounds the
//    rounding of its evaluations;
//  - two meridians whose control nets differ are compared (`proved_together`) at points along
//    both, where the original proves the distance between them.

///|
/// How far a net's rows may lie off the arcs of a revolution, of the net's size.
const ARC_ROUNDING : Double = 1.0e-11

///|
/// A surface of revolution: its profile, a point of its axis and the unit axis; `forward` when
/// the profile runs along u, the angle along v.
priv struct Revolution {
  profile : @brep.Curve
  origin : Vec3
  axis : Vec3
  forward : Bool
}

///|
/// Whether two revolved surfaces lie on the same surface of revolution with the same outward
/// side (`a_out`, `b_out`: the face's normal is the surface's own) within `tol`: axes in one
/// line over the profiles' reach, meridians, each measured from its own axis, that run
/// together within what is left of the tolerance, and agreeing normals.
fn same_revolution(
  a : @brep.Surface,
  a_out : Bool,
  b : @brep.Surface,
  b_out : Bool,
  tol : Double,
) -> Bool {
  guard tol.is_finite() && tol >= 0.0 else { return false }
  guard resolve_revolution(a) is Some((ra, a_flips)) &&
    resolve_revolution(b) is Some((rb, b_flips)) else {
    return false
  }
  let a_out = a_out != a_flips
  let b_out = b_out != b_flips
  let axis_dot = ra.axis.dot(rb.axis)
  if !(axis_dot.abs() > 1.0 - 1.0e-9) {
    return false
  }
  let axis_flipped = axis_dot < 0.0
  let axis_a = ra.axis
  let axis_b = if axis_flipped { -rb.axis } else { rb.axis }
  // Each profile is measured in its own axis's meridian half-plane, so radial distances come
  // from each revolution's true axis, and the gap between the axes is bounded over the
  // profiles' reach rather than at an arbitrary point of an axis.
  guard meridian_direction(ra.origin, axis_a, ra.profile) is Some(e_a) else {
    return false
  }
  let y_a = axis_a.cross(e_a)
  guard meridian_bounds(ra.origin, axis_a, e_a, y_a, ra.profile, tol)
    is Some((ha0, ha1, ra_max)) else {
    return false
  }
  guard meridian_direction(rb.origin, axis_b, rb.profile) is Some(e_b) else {
    return false
  }
  let y_b = axis_b.cross(e_b)
  guard meridian_bounds(rb.origin, axis_b, e_b, y_b, rb.profile, tol)
    is Some((hb0, hb1, rb_max)) else {
    return false
  }
  guard (axis_a + axis_b).normalized() is Some(axis_mid) else { return false }
  let o_a = ra.origin + axis_a.scale(0.5 * (ha0 + ha1))
  let o_b = rb.origin + axis_b.scale(0.5 * (hb0 + hb1))
  let o_mid = (o_a + o_b).scale(0.5)
  let mut h_min = inf
  let mut h_max = -inf
  for
    p in [
      ra.origin + axis_a.scale(ha0),
      ra.origin + axis_a.scale(ha1),
      rb.origin + axis_b.scale(hb0),
      rb.origin + axis_b.scale(hb1),
    ] {
    let h = (p - o_mid).dot(axis_mid)
    h_min = fmin(h_min, h)
    h_max = fmax(h_max, h)
  }
  let axis_point = (o : Vec3, axis : Vec3, h : Double) => {
    let off = (o - o_mid).dot(axis_mid)
    o + axis.scale((h - off) / axis.dot(axis_mid))
  }
  let apart = (h : Double) => {
    axis_point(o_a, axis_a, h).dist(axis_point(o_b, axis_b, h))
  }
  let axis_drift = fmax(apart(h_min), apart(h_max)) +
    axis_a.cross(axis_b).len() * fmax(ra_max, rb_max)
  if !(axis_drift.is_finite() && axis_drift <= tol) {
    return false
  }
  let meridian_tol = fmax(tol - axis_drift, 0.0)
  // Both profiles in one half-plane about one axis, their radii and heights kept.
  let seed = if axis_mid.x.abs() < 0.9 {
    @values.vec3_x
  } else {
    @values.vec3_y
  }
  guard (seed - axis_mid.scale(seed.dot(axis_mid))).normalized() is Some(x_ref) else {
    return false
  }
  let y_ref = axis_mid.cross(x_ref)
  let to_canonical = (
    o : Vec3,
    axis : Vec3,
    e : Vec3,
    y_m : Vec3,
    profile : @brep.Curve,
  ) => {
    let base = axis_point(o, axis, 0.0)
    let turn = (v : Vec3) => {
      x_ref.scale(v.dot(e)) +
      y_ref.scale(v.dot(y_m)) +
      axis_mid.scale(v.dot(axis))
    }
    transform_curve(profile, p => o_mid + turn(p - base), turn)
  }
  guard to_canonical(o_a, axis_a, e_a, y_a, ra.profile) is Some(ca) &&
    to_canonical(o_b, axis_b, e_b, y_b, rb.profile) is Some(cb) &&
    natural_interval(ca) is Some(ia) &&
    natural_interval(cb) is Some(ib) else {
    return false
  }
  guard curve_point(ca, ia.0) is Some(a0) &&
    curve_point(ca, ia.1) is Some(a1) &&
    curve_point(cb, ib.0) is Some(b0) &&
    curve_point(cb, ib.1) is Some(b1) else {
    return false
  }
  let same_way = (a_out == b_out) ==
    ((ra.forward == rb.forward) != axis_flipped)
  let ends_match = if same_way {
    a0.dist(b0) <= meridian_tol && a1.dist(b1) <= meridian_tol
  } else {
    a0.dist(b1) <= meridian_tol && a1.dist(b0) <= meridian_tol
  }
  if !ends_match {
    return false
  }
  if a0.dist(a1) <= meridian_tol {
    guard curve_derivs(ca, 0.5 * (ia.0 + ia.1)) is Some((_, da)) &&
      curve_derivs(cb, 0.5 * (ib.0 + ib.1)) is Some((_, db)) else {
      return false
    }
    let aligned = da.dot(db)
    if (same_way && !(aligned > 0.0)) || (!same_way && !(aligned < 0.0)) {
      return false
    }
  }
  same_control_net(ca, cb, same_way, meridian_tol) ||
  (
    runs_within(ca, ia, cb, ib, meridian_tol) &&
    runs_within(cb, ib, ca, ia, meridian_tol)
  )
}

///|
/// `surface` as a revolution in space, and whether that one's normal is against its own.
fn resolve_revolution(surface : @brep.Surface) -> (Revolution, Bool)? {
  match surface {
    PlacedRevolution(profile~, origin~, axis~, matrix~, forward~) =>
      match placed(origin, axis, matrix, profile) {
        Some((origin, axis, profile)) =>
          Some(({ profile, origin, axis, forward, }, false))
        None => None
      }
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      for along_u in [true, false] {
        if recognise(u_knots, v_knots, homogeneous, along_u) is Some(found) {
          break Some(found)
        }
      } nobreak {
        None
      }
    _ => None
  }
}

///|
/// A revolution's origin, axis and profile moved by its rigid placement; `None` for one that
/// is not rigid. Its rows are read as the original's comparison reads them.
fn placed(
  origin : Vec3,
  axis : Vec3,
  matrix : Array[HPoint],
  profile : @brep.Curve,
) -> (Vec3, Vec3, @brep.Curve)? {
  guard matrix is [m0, m1, m2, m3] && matrix.iter().all(r => r.is_finite()) else {
    return None
  }
  let c0 = @values.vec3(m0.x, m1.x, m2.x)
  let c1 = @values.vec3(m0.y, m1.y, m2.y)
  let c2 = @values.vec3(m0.z, m1.z, m2.z)
  let t = @values.vec3(m0.w, m1.w, m2.w)
  let rigid = (c0.len2() - 1.0).abs() < 1.0e-9 &&
    (c1.len2() - 1.0).abs() < 1.0e-9 &&
    (c2.len2() - 1.0).abs() < 1.0e-9 &&
    c0.dot(c1).abs() < 1.0e-9 &&
    c0.dot(c2).abs() < 1.0e-9 &&
    c1.dot(c2).abs() < 1.0e-9 &&
    c0.cross(c1).dot(c2) > 1.0 - 1.0e-9 &&
    m3.x.abs() < 1.0e-12 &&
    m3.y.abs() < 1.0e-12 &&
    m3.z.abs() < 1.0e-12 &&
    (m3.w - 1.0).abs() < 1.0e-12
  if !rigid {
    return None
  }
  let turn = (v : Vec3) => c0.scale(v.x) + c1.scale(v.y) + c2.scale(v.z)
  let move_ = (p : Vec3) => turn(p) + t
  guard turn(axis).normalized() is Some(axis) &&
    transform_curve(profile, move_, turn) is Some(profile) else {
    return None
  }
  Some((move_(origin), axis, profile))
}

///|
/// The revolution a rational net is, its sweep along u (`along_u`) or v, and whether that
/// one's normal is against the net's.
fn recognise(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[HPoint]],
  along_u : Bool,
) -> (Revolution, Bool)? {
  guard net.get(0) is Some(first) && !first.is_empty() else { return None }
  if net.iter().any(r => r.length() != first.length()) {
    return None
  }
  // The control points along the sweep, for each one of the generator.
  let (sweep, along, lines) = if along_u {
    (
      u_knots,
      v_knots,
      Array::makei(first.length(), j => net.map(row => row[j])),
    )
  } else {
    (v_knots, u_knots, net)
  }
  guard spline_degree(sweep, lines[0].length()) is Some(2) &&
    spline_degree(along, lines.length()) is Some(degree) else {
    return None
  }
  // Each line as quadratic Bézier arcs, and the arc with the largest control triangle.
  let arcs : Array[Array[Array[HPoint]]] = []
  let mut size = 0.0
  let mut best : (Double, Vec3, Vec3)? = None
  for line in lines {
    let pieces = @nurbs.NurbsCurve::from_homogeneous(2, sweep, line).pieces() catch {
      _ => return None
    }
    let row = pieces.map(p => p.ctrl())
    for arc in row {
      guard arc is [c0, c1, c2] else { return None }
      size = fmax(size, fmax(c0.xyz().len() / c0.w, c2.xyz().len() / c2.w))
      if arc_circle(c0, c1, c2) is Some((centre, axis, area)) &&
        (best is None || (best is Some((most, _, _)) && area > most)) {
        best = Some((area, centre, axis))
      }
    }
    arcs.push(row)
  }
  guard best is Some((_, centre, axis)) else { return None }
  let eps = ARC_ROUNDING * (1.0 + size)
  guard turns_about(arcs, centre, axis, eps) else { return None }
  // The generator, where the sweep starts.
  let start = arcs.map(row => row[0][0])
  let (knots, start) = @nurbs.clamped(degree, along, start) catch {
    _ => return None
  }
  let profile : @brep.Curve = RationalSpline(knots~, homogeneous=start)
  // Which way the net's own normal points, against that of angle × profile.
  let s = sweep[2]
  let t = 0.5 * (along[degree] + along[lines.length()])
  let (u, v) = if along_u { (s, t) } else { (t, s) }
  guard net_derivs(u_knots, v_knots, net, p => p, u, v) is Some((p, du, dv)) &&
    curve_derivs(profile, t) is Some((_, d)) &&
    du.cross(dv).normalized() is Some(own) &&
    axis.cross(p - centre).cross(d).normalized() is Some(turned) else {
    return None
  }
  let agree = own.dot(turned)
  if !(agree.abs() > 0.99) {
    return None
  }
  Some(({ profile, origin: centre, axis, forward: false, }, agree < 0.0))
}

///|
/// Whether every row of arcs turns about the axis through `centre` by the same angles at the
/// same parameters, at most once round.
fn turns_about(
  arcs : Array[Array[Array[HPoint]]],
  centre : Vec3,
  axis : Vec3,
  eps : Double,
) -> Bool {
  // The row furthest from the axis: its directions are the angles all are held to.
  let radial = (h : HPoint) => {
    let d = h.xyz().scale(1.0 / h.w) - centre
    let along = d.dot(axis)
    (d - axis.scale(along), along)
  }
  let mut widest = arcs[0]
  let mut reach = 0.0
  for row in arcs {
    let r = radial(row[0][0]).0.len()
    if r > reach {
      reach = r
      widest = row
    }
  }
  if !(reach > eps) {
    return false
  }
  let mut turned = 0.0
  for i, held in widest {
    let r = radial(held[0]).0.len()
    let from = radial(held[0]).0.scale(1.0 / r)
    let to = radial(held[2]).0.scale(1.0 / r)
    let half = held[1].w / (held[0].w * held[2].w).sqrt()
    if !(half.abs() < 1.0) {
      return false
    }
    turned += 2.0 * @det.acos(half)
    for row in arcs {
      guard row.get(i) is Some([c0, c1, c2]) else { return false }
      let (r0, h0) = radial(c0)
      let (r1, h1) = radial(c1)
      let (r2, h2) = radial(c2)
      let r = r0.dot(from)
      // The middle control point, where the tangents at the two ends meet.
      let corner = (from + to).scale(r / (1.0 + from.dot(to)))
      let level = (h1 - h0).abs() <= eps && (h2 - h0).abs() <= eps
      let round = r0.dist(from.scale(r)) <= eps &&
        r2.dist(to.scale(r)) <= eps &&
        r1.dist(corner) <= eps * fmax(1.0, 1.0 / half.abs())
      let paced = (c1.w * held[0].w - held[1].w * c0.w).abs() <=
        ARC_ROUNDING * c0.w * held[0].w &&
        (c2.w * held[0].w - held[2].w * c0.w).abs() <=
        ARC_ROUNDING * c0.w * held[0].w
      if !(level && round && paced) {
        return false
      }
    }
    // The weight is that of the arc the corner makes.
    if (half - ((1.0 + from.dot(to)) * 0.5).sqrt()).abs() > 1.0e-9 {
      return false
    }
  }
  turned <= TAU + 1.0e-6
}

///|
/// The centre, axis and doubled control triangle's area of a rational quadratic Bézier arc,
/// counter-clockwise about the axis: wide arcs read the centre from the tangent at the start,
/// shallow ones from the chord and the middle weight. `None` for a degenerate triangle.
fn arc_circle(c0 : HPoint, c1 : HPoint, c2 : HPoint) -> (Vec3, Vec3, Double)? {
  let (w0, w1, w2) = (c0.w, c1.w, c2.w)
  if !(w0 * w2 > 0.0 && w1.is_finite() && w1 != 0.0) {
    return None
  }
  let p0 = c0.xyz().scale(1.0 / w0)
  let p1 = c1.xyz().scale(1.0 / w1)
  let p2 = c2.xyz().scale(1.0 / w2)
  let leg = p1 - p0
  let chord = p2 - p0
  let cross = leg.cross(chord)
  let area = cross.len()
  guard leg.normalized() is Some(tangent) &&
    chord.normalized() is Some(across) &&
    cross.normalized() is Some(normal) else {
    return None
  }
  let sine = tangent.cross(across).len()
  let mid = (p0 + p2).scale(0.5)
  let bisector = normal.cross(across)
  let (centre, radius) = if sine >= 0.25 {
    let radius = leg.len() * tangent.dot(across) / sine
    let raw = p0 + normal.cross(tangent).scale(radius)
    (mid + bisector.scale((raw - mid).dot(bisector)), radius)
  } else {
    let cos_half = w1 / (w0 * w2).sqrt()
    let sin_half = ((1.0 - cos_half) * (1.0 + cos_half)).sqrt()
    if !(sin_half.is_finite() && sin_half > 0.0) {
      return None
    }
    let radius = chord.len() / (2.0 * sin_half)
    (mid + bisector.scale(radius * cos_half.abs()), radius)
  }
  if !(centre.is_finite() &&
    normal.is_finite() &&
    radius.is_finite() &&
    radius > 0.0 &&
    area.is_finite() &&
    area > 0.0) {
    return None
  }
  Some((centre, if w1 * w0 < 0.0 { -normal } else { normal }, area))
}

///|
/// The points that hold a profile: its ends or controls, or a conic's centre and the ends of
/// its axes. `None` for a weight that is not positive, and for a traced intersection.
fn hull_points(profile : @brep.Curve) -> Array[Vec3]? {
  let conic = (f : @brep.Frame, rx : Double, ry : Double) => {
    let (o, x, y) = (f.origin, f.x_axis.scale(rx), f.y_axis.scale(ry))
    Some([o, o + x, o - x, o + y, o - y])
  }
  match profile {
    Line(start~, end~) => Some([start, end])
    Circle(frame~, radius~) => conic(frame, radius, radius)
    Ellipse(frame~, radii~) => conic(frame, radii.0, radii.1)
    Polyline(points~) | Spline(points~, ..) => Some(points)
    RationalSpline(homogeneous~, ..) =>
      if homogeneous.iter().all(h => h.w.is_finite() && h.w > 0.0) {
        Some(
          homogeneous.map(h => @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)),
        )
      } else {
        None
      }
    SurfaceIntersection(..) => None
  }
}

///|
/// The unit radial direction of the profile's meridian plane about the axis.
fn meridian_direction(
  origin : Vec3,
  axis : Vec3,
  profile : @brep.Curve,
) -> Vec3? {
  guard hull_points(profile) is Some(points) else { return None }
  let mut best = @values.vec3_zero
  let mut most = 0.0
  for p in points {
    let d = p - origin
    let r = d - axis.scale(d.dot(axis))
    let sq = r.len2()
    if sq.is_finite() && sq > most {
      best = r
      most = sq
    }
  }
  if most > 1.0e-18 {
    best.normalized()
  } else {
    None
  }
}

///|
/// Where the profile lies along the axis and how far from it it reaches; `None` for one off
/// the meridian half-plane (`e`, `axis`) by more than `tol`.
fn meridian_bounds(
  origin : Vec3,
  axis : Vec3,
  e : Vec3,
  y_m : Vec3,
  profile : @brep.Curve,
  tol : Double,
) -> (Double, Double, Double)? {
  guard hull_points(profile) is Some(points) else { return None }
  let mut h_min = inf
  let mut h_max = -inf
  let mut r_max = 0.0
  for p in points {
    let d = p - origin
    let away = d.dot(e)
    if !(d.is_finite() && d.dot(y_m).abs() <= tol && away >= -tol) {
      return None
    }
    let h = d.dot(axis)
    h_min = fmin(h_min, h)
    h_max = fmax(h_max, h)
    r_max = fmax(r_max, away)
  }
  if h_min.is_finite() && h_max.is_finite() && r_max.is_finite() {
    Some((h_min, h_max, r_max))
  } else {
    None
  }
}

///|
/// The curve moved by a rigid map of points and of vectors.
fn transform_curve(
  curve : @brep.Curve,
  point : (Vec3) -> Vec3,
  vector : (Vec3) -> Vec3,
) -> @brep.Curve? {
  let frame = (f : @brep.Frame) => @brep.Frame::{
    origin: point(f.origin),
    x_axis: vector(f.x_axis),
    y_axis: vector(f.y_axis),
  }
  match curve {
    Line(start~, end~) => Some(Line(start=point(start), end=point(end)))
    Circle(frame=f, radius~) => Some(Circle(frame=frame(f), radius~))
    Ellipse(frame=f, radii~) => Some(Ellipse(frame=frame(f), radii~))
    Polyline(points~) => Some(Polyline(points=points.map(point)))
    Spline(knots~, points~) => Some(Spline(knots~, points=points.map(point)))
    RationalSpline(knots~, homogeneous~) =>
      match hull_points(curve) {
        Some(points) =>
          Some(
            RationalSpline(
              knots~,
              homogeneous=homogeneous.mapi((i, h) => {
                let p = point(points[i])
                { x: p.x * h.w, y: p.y * h.w, z: p.z * h.w, w: h.w, }
              }),
            ),
          )
        None => None
      }
    SurfaceIntersection(..) => None
  }
}

///|
fn natural_interval(c : @brep.Curve) -> (Double, Double)? {
  match c {
    Line(..) => Some((0.0, 1.0))
    Circle(..) | Ellipse(..) => Some((0.0, TAU))
    Polyline(points~) if points.length() >= 2 =>
      Some((0.0, (points.length() - 1).to_double()))
    Spline(knots~, ..) | RationalSpline(knots~, ..) =>
      if knots is [lo, .., hi] && lo.is_finite() && hi.is_finite() && lo < hi {
        Some((lo, hi))
      } else {
        None
      }
    _ => None
  }
}

///|
/// The knots, on [0, 1], and the control points and weights of a meridian.
fn unpacked(c : @brep.Curve) -> (Array[Double], Array[(Vec3, Double)])? {
  let unit = (knots : Array[Double]) => {
    guard natural_interval(c) is Some((lo, hi)) else { return None }
    Some(knots.map(t => (t - lo) / (hi - lo)))
  }
  match c {
    Line(start~, end~) =>
      Some(([0.0, 0.0, 1.0, 1.0], [(start, 1.0), (end, 1.0)]))
    Spline(knots~, points~) =>
      match unit(knots) {
        Some(k) => Some((k, points.map(p => (p, 1.0))))
        None => None
      }
    RationalSpline(knots~, homogeneous~) =>
      match (unit(knots), hull_points(c)) {
        (Some(k), Some(points)) =>
          Some((k, points.mapi((i, p) => (p, homogeneous[i].w))))
        _ => None
      }
    _ => None
  }
}

///|
/// Whether two meridians have the same (or reversed) knots, control points within `tol` and
/// weights in the same ratios: then they surely run together.
fn same_control_net(
  a : @brep.Curve,
  b : @brep.Curve,
  same_way : Bool,
  tol : Double,
) -> Bool {
  guard unpacked(a) is Some((ka, pa)) && unpacked(b) is Some((kb, pb)) else {
    return false
  }
  if !same_way {
    kb.rev_in_place()
    for i in 0..<kb.length() {
      kb[i] = 1.0 - kb[i]
    }
    pb.rev_in_place()
  }
  if ka.length() != kb.length() || pa.length() != pb.length() || pa.is_empty() {
    return false
  }
  let mut knots_off = 0.0
  for i, k in ka {
    knots_off = fmax(knots_off, (k - kb[i]).abs())
  }
  if !(knots_off.is_finite() && knots_off <= 1.0e-12) {
    return false
  }
  let (p0, wa0) = pa[0]
  let wb0 = pb[0].1
  if !(wa0 > 0.0 && wb0 > 0.0) {
    return false
  }
  let mut points_off = 0.0
  let mut weights_off = 0.0
  let mut span = 0.0
  for i, held in pa {
    let (p, wa) = held
    let (q, wb) = pb[i]
    let (ra, rb) = (wa / wa0, wb / wb0)
    let least = fmin(ra, rb)
    if !(least.is_finite() && least > 0.0) {
      return false
    }
    points_off = fmax(points_off, p.dist(q))
    weights_off = fmax(weights_off, (ra - rb).abs() / least)
    span = fmax(fmax(span, p.dist(p0)), q.dist(p0))
  }
  let degree = (ka.length() - pa.length() - 1).max(1).to_double()
  let budget = span * (2.0 * weights_off + degree * knots_off)
  budget.is_finite() && points_off.is_finite() && points_off + budget <= tol
}

///|
/// Whether every sampled point of `a` lies within `tol` of `b`.
fn runs_within(
  a : @brep.Curve,
  ia : (Double, Double),
  b : @brep.Curve,
  ib : (Double, Double),
  tol : Double,
) -> Bool {
  let samples = (c : @brep.Curve) => {
    match c {
      Spline(points~, ..) | Polyline(points~) => 8 * points.length() + 32
      RationalSpline(homogeneous~, ..) => 8 * homogeneous.length() + 32
      _ => 64
    }
  }
  let at = (i : (Double, Double), k : Double, n : Int32) => {
    i.0 + (i.1 - i.0) * k / n.to_double()
  }
  let m = samples(b)
  let marks = []
  for k in 0..<=m {
    guard curve_point(b, at(ib, k.to_double(), m)) is Some(p) else {
      return false
    }
    marks.push(p)
  }
  let n = samples(a)
  for k in 0..<=n {
    guard curve_point(a, at(ia, k.to_double(), n)) is Some(p) else {
      return false
    }
    let mut near = 0
    for i, q in marks {
      if p.dist(q) < p.dist(marks[near]) {
        near = i
      }
    }
    // Then the least distance beside that mark, by thirds.
    let away = (x : Double) => {
      match curve_point(b, at(ib, x, m)) {
        Some(q) => p.dist(q)
        None => inf
      }
    }
    let mut lo = (near - 1).max(0).to_double()
    let mut hi = (near + 1).min(m).to_double()
    let mut least = p.dist(marks[near])
    for _ in 0..<80 {
      if least <= tol {
        break
      }
      let third = (hi - lo) / 3.0
      let (x, y) = (lo + third, hi - third)
      let (dx, dy) = (away(x), away(y))
      least = fmin(least, fmin(dx, dy))
      if dx < dy {
        hi = y
      } else {
        lo = x
      }
    }
    if !(least <= tol) {
      return false
    }
  }
  true
}
