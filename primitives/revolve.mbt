// Ported from solidcore-kernel/src/primitive/primitive_creation/p3/sweeps.rs
// (`create_rotational_sweep`) and sweep/analytic_revolution.rs: a closed profile of lines and
// arcs turned a whole turn about an axis in its plane.

///|
/// The unit direction from the axis to `p`; `None` within `tol` of the axis.
fn radial_of(base : Vec3, axis : Vec3, p : Vec3, tol : Double) -> Vec3? {
  let foot = base + times(axis, axial_of(base, axis, p))
  let v = p - foot
  let length = @geom.vector_length(v)
  if length > tol {
    Some(over(v, length))
  } else {
    None
  }
}

///|
/// How far `p` is from the axis (`line_point_distance`).
fn axis_distance(base : Vec3, axis : Vec3, p : Vec3) -> Double {
  dist(base + times(axis, axial_of(base, axis, p)), p)
}

///|
/// Whether the curve lies in the half plane of `x` through the axis (`in_half_plane`).
fn in_half_plane(
  c : EdgeCurve,
  base : Vec3,
  x : Vec3,
  y : Vec3,
  tol : Double,
) -> Bool {
  let span = c.span()
  for i in 0..<9 {
    let p = c.eval(span.at(i.to_double() / 8.0)) - base
    if p.dot(y).abs() > tol || p.dot(x) < -tol {
      return false
    }
  }
  true
}

///|
/// An angle taken into [0, 360).
fn turn_into_range(degrees : Double) -> Double {
  let a = degrees % 360.0
  let a = if a < 0.0 { a + 360.0 } else { a }
  if 360.0 - a <= 360.0 * EFF_ZERO {
    0.0
  } else {
    a
  }
}

///|
/// The angles round a tube of an arc from `start` through `sweep` degrees.
fn tube_range(start : Double, sweep : Double) -> Span {
  let lo = turn_into_range(start)
  let hi = lo + sweep
  if hi <= 360.0 * (1.0 + EFF_ZERO) {
    { lo, hi: fmin(hi, 360.0), }
  } else {
    { lo: lo - 360.0, hi: hi - 360.0, }
  }
}

///|
/// The cylinder, cone, sphere or torus a line or an arc turns into, and whether its v runs
/// from the curve's end (`analytic_revolution`). The original also compares it with the
/// spline surface of revolution, which these agree with by construction.
fn turned_surface(
  c : EdgeCurve,
  base : Vec3,
  axis : Vec3,
  degrees : Double,
  axis_tol : Double,
) -> (Turned, Bool)? {
  let (start, end) = c.ends()
  let size = fmax(
    fmax(@geom.max_dimension(start), @geom.max_dimension(end)),
    @geom.max_dimension(base),
  )
  let tol = fmin(axis_tol, 1.0e-9 * (1.0 + size))
  match c {
    Straight(_) => {
      let start_dist = axis_distance(base, axis, start)
      let end_dist = axis_distance(base, axis, end)
      let start_h = axial_of(base, axis, start)
      let end_h = axial_of(base, axis, end)
      let height = end_h - start_h
      if height.abs() <= tol {
        return None
      }
      let far = if start_dist >= end_dist { start } else { end }
      guard radial_of(base, axis, far, tol) is Some(x) else { return None }
      let y = axis.cross(x)
      if !in_half_plane(c, base, x, y, tol) {
        return None
      }
      let falls = height < 0.0
      let (low, bottom, top) = if falls {
        (end_h, end_dist, start_dist)
      } else {
        (start_h, start_dist, end_dist)
      }
      let cylinder = (start_dist - end_dist).abs() <= tol
      if !cylinder && height.abs() < EFF_ZERO_SQRT {
        return None
      }
      let frame : Placement = { origin: base + times(axis, low), x, y, }
      cone_face(frame, bottom, top, height.abs(), degrees, cylinder).map(f => {
        (f, falls)
      })
    }
    Round(ring) => {
      let sweep = ring.arc.length()
      if !(sweep > 0.0 && sweep <= 360.0 * (1.0 + EFF_ZERO)) {
        return None
      }
      let center = ring.frame.origin
      let center_dist = axis_distance(base, axis, center)
      let own = if center_dist <= fmax(tol, axis_tol) {
        turned_sphere(c, ring, base, axis, degrees, tol, axis_tol)
      } else {
        turned_torus(c, ring, base, axis, degrees, tol, axis_tol)
      }
      // an arc whose centre lies past the axis turns into no torus of the record's
      match own {
        Some(f) => Some(f)
        None => turned_curve(c, base, axis, degrees, axis_tol)
      }
    }
    Free(_) => turned_curve(c, base, axis, degrees, axis_tol)
  }
}

///|
/// The free surface a curve turns into.
fn turned_curve(
  c : EdgeCurve,
  base : Vec3,
  axis : Vec3,
  degrees : Double,
  axis_tol : Double,
) -> (Turned, Bool)? {
  // the frame's x points to the start, or past it where the curve starts on the axis
  let off = (t : Double) => {
    radial_of(base, axis, c.eval(c.span().at(t)), axis_tol)
  }
  guard (match off(0.0) {
      Some(x) => Some(x)
      None => off(0.45)
    })
    is Some(x) else {
    return None
  }
  let origin = base + times(axis, axial_of(base, axis, c.ends().0))
  let frame : Placement = { origin, x, y: axis.cross(x), }
  turned_face(Swept, frame, degrees, c).map(f => (f, false))
}

///|
/// The sphere through an arc's ends with its centre on the axis.
fn turned_sphere(
  c : EdgeCurve,
  ring : Ring,
  base : Vec3,
  axis : Vec3,
  degrees : Double,
  tol : Double,
  axis_tol : Double,
) -> (Turned, Bool)? {
  let (start, end) = c.ends()
  guard radial_of(base, axis, c.eval(c.span().at(0.5)), tol) is Some(x) else {
    return None
  }
  let y = axis.cross(x)
  if !in_half_plane(c, base, x, y, tol) {
    return None
  }
  let rises = ring.frame.z().dot(-y) > 0.0
  let axial = (p : Vec3) => (p - base).dot(axis)
  let across = (p : Vec3) => {
    let d = p - base
    @geom.vector_length(d - times(axis, d.dot(axis)))
  }
  let middle = axial(ring.frame.origin)
  let (a0, a1) = (axial(start) - middle, axial(end) - middle)
  let (r0, r1) = (across(start), across(end))
  let h = if (a1 - a0).abs() > axis_tol {
    0.5 * (a0 + a1) + 0.5 * (r1 - r0) * (r1 + r0) / (a1 - a0)
  } else {
    0.0
  }
  let center = base + times(axis, middle + h)
  let (a0, a1) = (a0 - h, a1 - h)
  let radius = 0.5 * ((a0 * a0 + r0 * r0).sqrt() + (a1 * a1 + r1 * r1).sqrt())
  let latitude = (a : Double, r : Double) => {
    if r < axis_tol {
      if a < 0.0 {
        -90.0
      } else {
        90.0
      }
    } else {
      @det.atan2(a, r) * (180.0 / PI)
    }
  }
  let (l0, l1) = (latitude(a0, r0), latitude(a1, r1))
  let lo = if l0 < l1 { l0 } else { l1 }
  let hi = if l0 > l1 { l0 } else { l1 }
  if hi - lo <= EFF_ZERO {
    return None
  }
  sphere_face(Placement::new(center, x, y), radius, { lo, hi, }, degrees).map(f => {
    (f, !rises)
  })
}

///|
fn turned_torus(
  c : EdgeCurve,
  ring : Ring,
  base : Vec3,
  axis : Vec3,
  degrees : Double,
  tol : Double,
  axis_tol : Double,
) -> (Turned, Bool)? {
  let (start, end) = c.ends()
  let center = ring.frame.origin
  let radius = ring.radius
  guard radial_of(base, axis, center, tol) is Some(x) else { return None }
  let y = axis.cross(x)
  if !in_half_plane(c, base, x, y, tol) {
    return None
  }
  let origin = base + times(axis, axial_of(base, axis, center))
  let angle = (p : Vec3) => {
    let d = p - center
    @det.atan2(d.dot(axis), d.dot(x)) * (180.0 / PI)
  }
  let rises = ring.frame.z().dot(-y) > 0.0
  let tube = tube_range(
    angle(if rises { start } else { end }),
    ring.arc.length(),
  )
  let center_dist = axis_distance(base, axis, center)
  // a circle that touches the axis closes the hole
  let major = if (center_dist - radius).abs() <= axis_tol {
    radius
  } else {
    center_dist
  }
  torus_face(Placement::new(origin, x, y), major, radius, tube, degrees).map(f => {
    (f, !rises)
  })
}

///|
/// A lone circle touching the axis turned to start at the contact
/// (`tangent_circle_at_axis`).
fn circle_at_axis(c : EdgeCurve, base : Vec3, axis : Vec3) -> EdgeCurve {
  guard c is Round(ring) &&
    (ring.arc.length() - 360.0).abs() <= EFF_ZERO &&
    ring.radius is radius else {
    return c
  }
  let center = ring.frame.origin
  let normal = ring.frame.z()
  let toward = base + times(axis, axial_of(base, axis, center)) - center
  let gap = @geom.vector_length(toward) - radius
  let fit = fmin(BODY_TOL, 1.0e-9 * (1.0 + radius))
  if !(gap >= 0.0 && gap <= fit) ||
    normal.dot(axis).abs() > EFF_ZERO ||
    normal.dot(toward).abs() > fit ||
    axis_distance(base, axis, c.ends().0) <= fit {
    return c
  }
  guard @geom.vector_unit(toward - times(normal, normal.dot(toward))) is Some(x) else {
    return c
  }
  Round(
    Ring::arc(Placement::new(center, x, normal.cross(x)), radius, {
      lo: 0.0,
      hi: 360.0,
    }),
  )
}

///|
/// The flat ring or disc a line square to the axis turns into, `None` where it is not one.
fn Work::turned_flat(
  self : Work,
  c : EdgeCurve,
  origin : FaceOrigin,
  base : Vec3,
  axis : Vec3,
) -> Bool {
  let collapse = BODY_TOL / (4.0 * 2.0.sqrt())
  let (start, end) = c.ends()
  let start_dist = axis_distance(base, axis, start)
  let end_dist = axis_distance(base, axis, end)
  let v = end - start
  let length = @geom.vector_length(v)
  let v = over(v, length)
  let scale = fmax(fmax(start_dist, end_dist), fmax(length, EFF_ZERO_SQRT))
  let angle_tol = BODY_TOL / scale * (180.0 / PI)
  let angle = @geom.vector_angle_between(v, axis, 1.0e-24).unwrap_or(0.0)
  if !((angle - PI / 2.0).abs() < angle_tol * (PI / 180.0)) {
    return false
  }
  let zero = EFF_ZERO *
    (1.0 + fmax(@geom.max_dimension(start), @geom.max_dimension(end)))
  let center = base + times(axis, axial_of(base, axis, start))
  let outward = end_dist > start_dist
  let v = if start_dist > end_dist { -v } else { v }
  let frame = Placement::new(center, v, axis.cross(v))
  let circles = []
  for r in [start_dist, end_dist] {
    if r > zero && r >= collapse {
      circles.push(Round(Ring::arc(frame, r, { lo: 0.0, hi: 360.0, })))
    }
  }
  guard cap_plane(circles.map(c => [c])) is Some(plane) else { return false }
  let up = plane.x.cross(plane.y).dot(axis) > 0.0
  // the widest first; a hole's loop runs the other way
  let ordered = if start_dist > end_dist { circles } else { circles.rev() }
  let loops = ordered.mapi((i, c) => {
    [(c, (i == 0) == up, Flat(plane).drop_curve(c))]
  })
  self.add_face(origin, Flat(plane), outward == up, loops, true)
  true
}

///|
/// The body the profile turns into: closed loops, the outer one counter-clockwise about the
/// direction the turn starts in, or `against` it.
fn turn_whole(
  profile : Array[(EdgeCurve, FaceOrigin)],
  base : Vec3,
  axis : Vec3,
  against : Bool,
  own_sides : Bool,
) -> Solid? {
  let collapse = BODY_TOL / (4.0 * 2.0.sqrt())
  let work = Work::new(against~, own_sides~)
  for item in profile {
    let (c, origin) = item
    let (start, end) = c.ends()
    let start_dist = axis_distance(base, axis, start)
    let end_dist = axis_distance(base, axis, end)
    let mut c = c
    if c is Straight(_) {
      if dist(start, end) < EFF_ZERO {
        return None
      }
      let (near, far) = (start_dist < collapse, end_dist < collapse)
      if near && far {
        continue
      }
      if work.turned_flat(c, origin, base, axis) {
        continue
      }
      if near != far {
        // the end is the cone's apex
        let onto = (p : Vec3) => base + times(axis, axial_of(base, axis, p))
        let (a, b) = if near { (onto(start), end) } else { (start, onto(end)) }
        if a != start || b != end {
          guard LineCurve::segment(a, b) is Some(line) else { return None }
          c = Straight(line)
        }
      }
    }
    if c is Free(_) {
      c = with_pole(c, base, axis)
    }
    if profile.length() == 1 {
      c = circle_at_axis(c, base, axis)
    }
    guard turned_surface(c, base, axis, 360.0, BODY_TOL) is Some((face, falls)) else {
      return None
    }
    work.natural_face(origin, face, falls)
  }
  work.finish()
}
