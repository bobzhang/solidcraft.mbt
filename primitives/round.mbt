// Ported from solidcore-kernel/src/surface/{cone,sphere,torus,surf_of_revolution} and
// nurbs/b_spline_surface/p2.rs (`create_surf_of_revolution_with_line_vector`): the faces a
// turned profile sweeps, with the NURBS form each is parameterised on.

///|
/// What a turned face is.
priv enum Kind {
  Cylinder(radius~ : Double)
  Cone(radius~ : Double, half_angle~ : Double)
  Sphere(radius~ : Double)
  Torus(major~ : Double, minor~ : Double)
  /// What a free-form curve sweeps.
  Swept
}

///|
/// A tensor net, `rows[i][j]` with i along u.
priv struct Net {
  u_degree : Int32
  v_degree : Int32
  u_knots : Array[Double]
  v_knots : Array[Double]
  rows : Array[Array[HPoint]]
}

///|
/// A turned face: u goes round the axis, v along the profile, unless `swapped`.
priv struct Turned {
  kind : Kind
  frame : Placement
  /// How far it goes round from the frame's x axis.
  degrees : Double
  net : Net
  /// The line or circle that is turned, from the frame's x axis.
  profile : EdgeCurve
  polar : Polar
  swapped : Bool
}

///|
/// The surface a profile sweeps through `degrees` about the axis. The parameter round the
/// axis is the length along the first ring where `by_length`.
fn revolution_net(
  profile : Nurb,
  origin : Vec3,
  axis : Vec3,
  degrees : Double,
  by_length : Bool,
) -> Net? {
  guard @geom.vector_unit(axis) is Some(axis) else { return None }
  let polygon = profile.control_polygon()
  let mut widest = 0.0
  for p in polygon {
    let v = p - origin
    let r = @geom.vector_length(v - times(axis, v.dot(axis)))
    if finite(r) {
      widest = fmax(widest, r)
    }
  }
  let rounding = 8.0 * 2.220446049250313e-16 * widest
  let ring = (p : Vec3) => {
    let zero = fmax(EFF_ZERO * (1.0 + @geom.max_dimension(p)), rounding)
    let t = (p - origin).dot(axis)
    let center = origin + times(axis, t)
    let x = p - center
    let radius = @geom.vector_length(x)
    if radius < zero {
      None
    } else {
      let x = over(x, radius)
      Some((center, x, axis.cross(x), radius))
    }
  }
  let mut first : Nurb? = None
  for p in polygon {
    if ring(p) is Some((center, x, y, radius)) {
      let c = arc_nurb(
        Placement::new(center, x, y),
        radius,
        0.0,
        degrees,
        1.0e-6,
      )
      first = Some(if by_length { c.by_arc_length() } else { c })
      break
    }
  }
  guard first is Some(first) else { return None }
  let columns = polygon.mapi((j, p) => {
    let w = if profile.rational { profile.point(j).w } else { 1.0 }
    let points = match ring(p) {
      None => first.points.map(_ => p)
      Some((center, x, y, radius)) => {
        let y = @geom.unit_or_z(y)
        arc_nurb(Placement::new(center, x, y), radius, 0.0, degrees, 1.0e-6).polygon()
      }
    }
    points.mapi((i, q) => {
      let own = first.point(i).w
      weighted(q, if profile.rational { own * w } else { own })
    })
  })
  Some({
    u_degree: 2,
    v_degree: profile.degree,
    u_knots: first.knots,
    v_knots: profile.knots,
    rows: Array::makei(first.points.length(), i => {
      columns.map(c => c.get(i).unwrap_or(@geom.hpoint_zero))
    }),
  })
}

///|
fn Net::u(self : Net) -> Span {
  { lo: at(self.u_knots, 0), hi: at(self.u_knots, self.u_knots.length() - 1), }
}

///|
fn Net::v(self : Net) -> Span {
  { lo: at(self.v_knots, 0), hi: at(self.v_knots, self.v_knots.length() - 1), }
}

///|
/// The boundary ring at the start or the end of v.
fn Net::ring(self : Net, end : Bool) -> Nurb {
  {
    degree: self.u_degree,
    knots: self.u_knots,
    points: self.rows.map(row => {
      row
      .get(if end { row.length() - 1 } else { 0 })
      .unwrap_or(@geom.hpoint_zero)
    }),
    rational: true,
  }
}

///|
/// The boundary along the profile at the start or the end of u.
fn Net::rib(self : Net, end : Bool) -> Nurb {
  let points = self.rows
    .get(if end { self.rows.length() - 1 } else { 0 })
    .unwrap_or([])
  {
    degree: self.v_degree,
    knots: self.v_knots,
    points,
    rational: points.iter().any(q => q.w != 1.0),
  }
}

///|
fn Net::transposed(self : Net) -> Net {
  let columns = self.rows.get(0).map_or(0, r => r.length())
  {
    u_degree: self.v_degree,
    v_degree: self.u_degree,
    u_knots: self.v_knots,
    v_knots: self.u_knots,
    rows: Array::makei(columns, j => {
      self.rows.map(r => r.get(j).unwrap_or(@geom.hpoint_zero))
    }),
  }
}

///|
/// The curve along the profile at a `v` inside the net.
fn Net::ring_at(self : Net, v : Double) -> Nurb {
  let (span, weights) = basis(self.v_knots, self.v_degree, v)
  let points = self.rows.map(row => {
    let mut q : HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
    for j, b in weights {
      let p = row.get(span - self.v_degree + j).unwrap_or(@geom.hpoint_zero)
      q = {
        x: q.x + b * p.x,
        y: q.y + b * p.y,
        z: q.z + b * p.z,
        w: q.w + b * p.w,
      }
    }
    q
  })
  { degree: self.u_degree, knots: self.u_knots, points, rational: true, }
}

///|
/// Whether the curve is one point (`is_degenerate` to `EFF_ZERO`).
fn Nurb::is_point(self : Nurb) -> Bool {
  let first = self.first()
  self.polygon().iter().all(p => dist(p, first) <= EFF_ZERO)
}

///|
/// A circular edge: the circle, and the NURBS curve it is parameterised on.
priv struct Ring {
  frame : Placement
  radius : Double
  /// The angles it goes through from the frame's x axis, degrees.
  arc : Span
  nurb : Nurb
}

///|
fn Ring::arc(frame : Placement, radius : Double, arc : Span) -> Ring {
  { frame, radius, arc, nurb: circle_nurb(frame, radius, arc), }
}

///|
/// A cone's radius at a height: exactly the one at its origin where it does not open.
fn cone_radius(radius : Double, half_angle : Double, height : Double) -> Double {
  if half_angle == 0.0 {
    radius + half_angle * height
  } else {
    radius + @det.tan(half_angle) * height
  }
}

///|
/// The ring at the start or the end of the profile as a circle about the frame's axis, its
/// centre and radius averaged over three of its points (`cone_iso_curve`).
fn ring_of(nurb : Nurb, frame : Placement, arc : Span) -> Ring {
  let { origin, x, y, } = frame
  let z = frame.z()
  let from = nurb.first()
  let to = nurb.last()
  let mid = nurb.evaluate(nurb.span().mid())
  let offset = (
      (mid - origin).dot(z) + (from - origin).dot(z) + (to - origin).dot(z)
    ) /
    3.0
  let center = origin + times(z, offset)
  let radius = (
      @geom.vector_length(from - center) +
      @geom.vector_length(mid - center) +
      @geom.vector_length(to - center)
    ) /
    3.0
  { frame: Placement::new(center, x, y), radius, arc, nurb, }
}

///|
/// The same circle as a sphere and a torus make it: centred at the height of its first point
/// (`iso_curve` of surface/{sphere,torus}.rs).
fn parallel_of(nurb : Nurb, frame : Placement, arc : Span) -> Ring {
  let { origin, x, y, } = frame
  let z = frame.z()
  let from = nurb.first()
  let center = origin + times(z, (from - origin).dot(z))
  let radius = @geom.vector_length(from - center)
  { frame: Placement::new(center, x, y), radius, arc, nurb, }
}

///|
/// The angles of an iso circle's ends, inside the angles `whole` of its surface.
fn iso_arc(nurb : Nurb, frame : Placement, whole : Span) -> Span {
  let z = frame.x.cross(frame.y)
  let angle = (p : Vec3) => {
    let a = ccw_angle(z, frame.x, p - frame.origin) * 180.0 / PI
    whole.within_turn(a, -1.0).value
  }
  let (a, b) = (angle(nurb.first()), angle(nurb.last()))
  let on_seam = (a : Double) => {
    (a - whole.lo).abs() <= 1.0e-10 * 361.0 ||
    (a - whole.hi).abs() <= 1.0e-10 * 361.0
  }
  if (whole.length() - 360.0).abs() <= ANGLE_ZERO && on_seam(a) && on_seam(b) {
    whole
  } else if a < b {
    { lo: a, hi: b, }
  } else {
    { lo: b, hi: a, }
  }
}

///|
fn Turned::turn(self : Turned) -> Span {
  { lo: 0.0, hi: self.degrees, }
}

///|
/// The ring at the start or the end of the profile; `None` where it is a point.
fn Turned::ring(self : Turned, end : Bool) -> EdgeCurve? {
  let nurb = self.net.ring(end)
  if nurb.is_point() {
    return None
  }
  Some(Round(self.ring_on(nurb)))
}

///|
fn Turned::ring_on(self : Turned, nurb : Nurb) -> Ring {
  match self.kind {
    Cylinder(..) | Cone(..) => ring_of(nurb, self.frame, self.turn())
    _ => parallel_of(nurb, self.frame, self.turn())
  }
}

///|
/// The edge along the profile at the start or the end of the turn.
fn Turned::seam(self : Turned, end : Bool) -> EdgeCurve {
  let rib = self.net.rib(end)
  match (self.kind, self.profile) {
    (Cylinder(..) | Cone(..), _) => Straight(self.straight_seam(rib))
    (Sphere(radius~), Round(profile)) => {
      let z = self.frame.z()
      let mid = rib.evaluate(rib.span().at(0.5)) - self.frame.origin
      let x = @geom.unit_or_z(z.cross(mid.cross(z)))
      let frame = Placement::new(self.frame.origin, x, z)
      Round({ frame, radius, arc: iso_arc(rib, frame, profile.arc), nurb: rib, })
    }
    (Torus(major~, minor~), Round(profile)) => {
      let { origin, .. } = self.frame
      let z = self.frame.z()
      let across = (p : Vec3) => z.cross((p - origin).cross(z))
      let mut probe = rib.first()
      let mut x = across(probe)
      let mut length = @geom.vector_length(x)
      if length < EFF_ZERO_SQRT {
        probe = rib.evaluate(rib.span().at(0.5))
        x = across(probe)
        length = @geom.vector_length(x)
      }
      if length >= EFF_ZERO_SQRT {
        let off = (side : Double) => {
          let center = origin + times(x, side * major / length)
          (@geom.vector_length(probe - center) - minor).abs()
        }
        if off(-1.0) < off(1.0) {
          x = -x
        }
      }
      let x = over(x, length)
      let frame = Placement::new(origin + times(x, major), x, z)
      Round({
        frame,
        radius: minor,
        arc: iso_arc(rib, frame, profile.arc),
        nurb: rib,
      })
    }
    _ => Free(rib)
  }
}

///|
/// The straight edge along a cylinder or cone, measured by height.
fn Turned::straight_seam(self : Turned, rib : Nurb) -> LineCurve {
  let z = self.frame.z()
  let from = rib.first()
  let to = rib.last()
  let v = to - from
  let length = @geom.vector_length(v)
  let scale = length / v.dot(z)
  let v = over(v, length)
  let { origin, .. } = self.frame
  let span : Span = { lo: (from - origin).dot(z), hi: (to - origin).dot(z), }
  let point = from - times(v, scale * span.lo)
  let knots = rib.span()
  { ..LineCurve::new(point, v, scale, span), start: from, end: to, knots, }
}

///|
/// The face `profile` sweeps about the frame's z, with its angles measured on a ring wide
/// enough to hold them (`rebuild_polar_converter_from`, `converter_circle`).
fn turned_face(
  kind : Kind,
  frame : Placement,
  degrees : Double,
  profile : EdgeCurve,
) -> Turned? {
  let (nurb, by_length) = match profile {
    Straight(line) => {
      let angle = @geom.vector_angle_between(line.vector, frame.z(), 1.0e-24).unwrap_or(
          PI,
        ) *
        180.0 /
        PI
      (line.nurb(), angle <= 0.001 || angle >= 179.999)
    }
    Round(ring) => (ring.nurb, false)
    Free(c) => (c, false)
  }
  guard revolution_net(nurb, frame.origin, frame.z(), degrees, by_length)
    is Some(net) else {
    return None
  }
  let turn : Span = { lo: 0.0, hi: degrees, }
  let on = (nurb : Nurb) => {
    match kind {
      Cylinder(..) | Cone(..) => ring_of(nurb, frame, turn)
      _ => parallel_of(nurb, frame, turn)
    }
  }
  let first = net.ring(false)
  let size = @geom.max_dimension(frame.origin)
  let ring = if first.is_point() {
    on(net.ring_at(net.v().at(0.45)))
  } else {
    let near = on(first)
    match kind {
      Sphere(radius~) => {
        let reach = radius / near.radius
        let size = size + radius
        if near.radius < radius &&
          EPSILON * size * reach * reach > 10.0 * EFF_ZERO * (1.0 + size) {
          on(net.ring_at(net.v().at(0.5)))
        } else {
          near
        }
      }
      Cone(..) => {
        let far = net.ring(true)
        if far.is_point() {
          near
        } else {
          let wide = on(far)
          let size = @geom.max_dimension(near.frame.origin)
          if wide.radius > near.radius &&
            EPSILON * size * (wide.radius / near.radius) >
            10.0 * EFF_ZERO * (1.0 + size + wide.radius) {
            wide
          } else {
            near
          }
        }
      }
      _ => near
    }
  }
  Some({
    kind,
    frame,
    degrees,
    net,
    profile,
    polar: Polar::new(ring),
    swapped: false,
  })
}

///|
/// The cylinder of `radius` about the frame's z from its origin to `height`.
fn cylinder_face(
  frame : Placement,
  radius : Double,
  height : Double,
) -> Turned? {
  // made unit here and again by the line
  let z = @geom.unit_or_z(frame.x.cross(frame.y))
  let line = LineCurve::new(frame.origin + times(frame.x, radius), z, 1.0, {
    lo: 0.0,
    hi: height,
  })
  turned_face(Cylinder(radius~), frame, 360.0, Straight(line))
}

///|
/// The cone, or the cylinder where `cylinder`, from the radius `low` at the frame's origin to
/// `high` at `height` (`Cone::new_bounded`).
fn cone_face(
  frame : Placement,
  low : Double,
  high : Double,
  height : Double,
  degrees : Double,
  cylinder : Bool,
) -> Turned? {
  let frame = Placement::new(frame.origin, frame.x, frame.y)
  let high = if cylinder { low } else { high }
  let diff = high - low
  let mut half = 0.0
  if diff.abs() > EFF_ZERO {
    half = @det.atan2(diff, height) * 180.0 / PI
    let radius = (degrees : Double) => {
      cone_radius(low, degrees * (PI / 180.0), height)
    }
    if high >= 0.0 {
      let rounded = half
      for _ in 0..<16 {
        if radius(half) >= 0.0 {
          break
        }
        half = next_up(half)
      }
      let top = radius(half)
      if !(top >= 0.0 && (top - high).abs() <= EFF_ZERO_SQRT * (1.0 + low.abs())) {
        half = rounded
      }
    }
  }
  let z = @geom.unit_or_z(frame.x.cross(frame.y))
  let v = times(z, height) + times(frame.x, diff)
  let length = @geom.vector_length(v)
  let line = LineCurve::new(
    frame.origin + times(frame.x, low),
    over(v, length),
    length / height,
    { lo: 0.0, hi: height, },
  )
  let kind : Kind = if cylinder {
    Cylinder(radius=low)
  } else {
    Cone(radius=low, half_angle=half * (PI / 180.0))
  }
  turned_face(kind, frame, degrees, Straight(line))
}

///|
/// The next number above a finite one.
fn next_up(x : Double) -> Double {
  if x == 0.0 {
    return 4.9406564584124654e-324
  }
  let bits = x.reinterpret_as_int64()
  (if x > 0.0 { bits + 1L } else { bits - 1L }).reinterpret_as_double()
}

///|
/// The sphere between two latitudes, degrees (`Sphere::new`).
fn sphere_face(
  frame : Placement,
  radius : Double,
  latitudes : Span,
  degrees : Double,
) -> Turned? {
  if !(radius > EFF_ZERO) {
    return None
  }
  let { origin, x, y, } = frame
  let circle = Placement::new(origin, x, x.cross(y))
  let profile = Ring::arc(circle, radius, latitudes)
  turned_face(Sphere(radius~), frame, degrees, Round(profile))
}

///|
/// The torus between two angles round its tube, degrees (`Torus::new`).
fn torus_face(
  frame : Placement,
  major : Double,
  minor : Double,
  tube : Span,
  degrees : Double,
) -> Turned? {
  if !(minor > EFF_ZERO) {
    return None
  }
  let { origin, x, y, } = frame
  let circle = Placement::new(origin + times(x, major), x, x.cross(y))
  let profile = Ring::arc(circle, minor, tube)
  turned_face(Torus(major~, minor~), frame, degrees, Round(profile))
}
