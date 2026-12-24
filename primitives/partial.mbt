// Ported from solidcore-kernel/src/primitive/primitive_creation/p3/sweeps.rs
// (`create_partial_rotational_sweep`), sweep/topology_sweep/engine.rs and
// sweep/rotational_sweep_geometry.rs: a profile turned part of a whole turn, with caps.

///|
/// The plane carried by a motion (`Plane::transform`): found again from its corners.
fn Flat::carried(self : Flat, by : Placement) -> Flat? {
  let corner = (u, v) => by.matrix_point(self.point(u, v))
  let { u, v, .. } = self
  plane_of_corners(
    corner(u.lo, v.lo),
    corner(u.hi, v.lo),
    corner(u.lo, v.hi),
    corner(u.hi, v.hi),
  )
}

///|
/// The straight or free-form curve with an end that lies closer than the tolerance to the
/// axis put on it (`ends_on_axis`).
fn with_pole(c : EdgeCurve, base : Vec3, axis : Vec3) -> EdgeCurve {
  if c is Round(_) {
    return c
  }
  let (start, end) = c.ends()
  if c is Free(curve) {
    let n = curve.points.length()
    return Free({
      ..curve,
      points: curve.points.mapi((i, q) => {
        let p = if i == 0 { start } else { end }
        let d = axis_distance(base, axis, p)
        if (i == 0 || i == n - 1) && d > 0.0 && d < BODY_TOL {
          weighted(base + times(axis, axial_of(base, axis, p)), q.w)
        } else {
          q
        }
      }),
    })
  }
  let (a, b) = (
    axis_distance(base, axis, start),
    axis_distance(base, axis, end),
  )
  if (a < BODY_TOL) == (b < BODY_TOL) {
    return c
  }
  let onto = (p : Vec3, d : Double) => {
    if d > 0.0 && d < BODY_TOL {
      base + times(axis, axial_of(base, axis, p))
    } else {
      p
    }
  }
  let (p, q) = (onto(start, a), onto(end, b))
  if p == start && q == end {
    return c
  }
  match LineCurve::segment(p, q) {
    Some(line) => Straight(line)
    None => c
  }
}

///|
/// The sector a line square to the axis sweeps, as a face of a plane wide enough for the
/// control points of its arcs.
fn Work::sector(
  self : Work,
  origin : FaceOrigin,
  c : EdgeCurve,
  line : LineCurve,
  base : Vec3,
  axis : Vec3,
  degrees : Double,
) -> Bool {
  let (start, end) = c.ends()
  let foot = (p : Vec3) => base + times(axis, axial_of(base, axis, p))
  let (near, far) = (foot(start), foot(end))
  if dist(near, far) > BODY_TOL {
    return false
  }
  guard revolution_net(line.nurb(), base, axis, degrees, false) is Some(net) else {
    return false
  }
  let center = times(near + far, 0.5)
  let outgoing = dist(near, start) < dist(far, end)
  let x = if outgoing { end - far } else { start - near }
  let y = @geom.unit_or_z(axis).cross(x)
  let (xx, yy) = (x.dot(x), y.dot(y))
  let mut reach = 0.0
  for row in net.rows {
    for q in row {
      let d = euclid(q, true) - center
      for r in [(d.dot(x) / xx).abs(), (d.dot(y) / yy).abs()] {
        if r > reach {
          reach = r
        }
      }
    }
  }
  let swell = if reach > 1.1 { 1.1 * reach } else { 1.1 }
  let (x, y) = (times(x, swell), times(y, swell))
  guard plane_of_corners(
      center - x - y,
      center - x + y,
      center + x - y,
      center + x + y,
    )
    is Some(plane) else {
    return false
  }
  // the net runs round and then along the line, the plane y and then x
  let flips = !outgoing
  let ring = (end : Bool) => {
    let nurb = net.ring(end)
    if nurb.is_point() {
      None
    } else {
      Some(Free(nurb))
    }
  }
  let seams = [net.rib(false), net.rib(true)].map(n => {
    LineCurve::segment(n.first(), n.last()).map(l => Straight(l))
  })
  guard seams is [Some(seam0), Some(seam1)] else { return false }
  let surface = Flat(plane)
  let items = []
  let add = (c : EdgeCurve?, along : Bool) => {
    if c is Some(c) {
      items.push((c, along, surface.drop_curve(c)))
    }
  }
  add(Some(seam0), flips)
  add(ring(flips), true)
  add(Some(seam1), !flips)
  add(ring(!flips), false)
  self.add_face(origin, surface, flips, [items], false)
  true
}

///|
/// The body the loops of `profile` turn into through `degrees`, less than a whole turn: the
/// caps, then the face each curve sweeps. The outer loop is the first, and runs
/// counter-clockwise about the direction the turn starts in, a hole the other way; or all `against` that.
fn turn_partly(
  profile : Array[Array[(EdgeCurve, FaceOrigin)]],
  base : Vec3,
  axis : Vec3,
  degrees : Double,
  against : Bool,
  own_sides : Bool,
) -> Solid? {
  let work = Work::new(first_stays=true, against~, own_sides~)
  let loops = profile.map(row => row.map(item => item.0))
  guard cap_plane(loops) is Some(near) else { return None }
  let still : Placement = { origin: vec_zero, x: vec_x, y: vec_y, }
  let turn = still.turned(degrees * PI / 180.0, base, axis)
  guard near.carried(turn) is Some(far) else { return None }
  let cap = (
    origin : FaceOrigin,
    plane : Flat,
    outward : Bool,
    loops : Array[Array[EdgeCurve]],
  ) => {
    let surface = Flat(plane)
    work.add_face(
      origin,
      surface,
      outward,
      loops.map(row => row.map(c => (c, true, surface.drop_curve(c)))),
      true,
    )
  }
  cap(StartCap, near, false, loops)
  let corners = work.vertices.length()
  cap(EndCap, far, true, loops.map(row => row.map(c => c.carried(turn))))
  for i in 0..<corners {
    if work.vertices.get(i) is Some(from) &&
      work.vertices.get(corners + i) is Some(to) {
      to.point = turn.point(from.point)
    }
  }
  for row in profile {
    let n = row.length()
    for i in 0..<n {
      guard row.get((i + n - 1) % n) is Some((c, origin)) else { continue }
      let (start, end) = c.ends()
      if c is Straight(_) {
        if axis_distance(base, axis, start) < BODY_TOL &&
          axis_distance(base, axis, end) < BODY_TOL {
          continue
        }
      }
      let c = with_pole(c, base, axis)
      if c is Straight(line) && perpendicular(axis, end - start) {
        guard work.sector(origin, c, line, base, axis, degrees) else {
          return None
        }
        continue
      }
      guard turned_surface(c, base, axis, degrees, BODY_TOL)
        is Some((face, falls)) else {
        return None
      }
      work.natural_face(origin, face, falls)
    }
  }
  work.glue_vertices()
  guard work.glue_edges().last() is Some(start) else { return None }
  let mut same = 0
  for face in work.faces {
    if !face.outward {
      same += 1
    }
  }
  let facing = work.faces.length() - same > same
  work.record([work.face_order(start, true)], facing)
}

///|
/// Square to within rounding (`is_perpendicular_to` at `SM_EFF_ZERO_DEG`).
fn perpendicular(a : Vec3, b : Vec3) -> Bool {
  let angle = @geom.vector_angle_between(a, b, 1.0e-24).unwrap_or(0.0)
  (angle - PI / 2.0).abs() < EFF_ZERO_DEG * (PI / 180.0)
}

///|
/// The curve cut where it meets the axis away from its ends (`split_curves_on_axis`): a whole
/// circle starts there instead, and stays one curve.
fn EdgeCurve::cut_on_axis(
  self : EdgeCurve,
  base : Vec3,
  axis : Vec3,
) -> Array[EdgeCurve] {
  guard self is Round({ frame, radius, arc, .. } as ring) else { return [self] }
  let center = frame.origin
  let foot = base + times(axis, axial_of(base, axis, center))
  let gap = dist(foot, center)
  if gap > radius + BODY_TOL {
    return [self]
  }
  let half = if gap >= radius - BODY_TOL {
    0.0
  } else {
    (radius * radius - gap * gap).sqrt()
  }
  let (start, end) = self.ends()
  let cuts : Array[Double] = []
  for side in (if half > 0.0 { [-half, half] } else { [0.0] }) {
    let p = foot + times(axis, side)
    let { value, inside, .. } = arc.within_turn(ring.angle_of(p), -1.0)
    if inside && dist(p, start) > BODY_TOL && dist(p, end) > BODY_TOL {
      cuts.push(value)
    }
  }
  cuts.sort()
  guard cuts is [first, ..] else { return [self] }
  let stops = if dist(start, end) <= BODY_TOL {
    [..cuts, first + 360.0]
  } else {
    [arc.lo, ..cuts, arc.hi]
  }
  let pieces = []
  for i in 1..<stops.length() {
    let (lo, hi) = (stops[i - 1], stops[i])
    if hi - lo == 360.0 {
      // the frame turned, so that the circle still runs from 0 to 360
      let a = lo * PI / 180.0
      let (cos, sin) = (@det.cos(a), @det.sin(a))
      let turned = Placement::new(
        center,
        frame.x.scale(cos) + frame.y.scale(sin),
        frame.y.scale(cos) - frame.x.scale(sin),
      )
      pieces.push(Round(Ring::arc(turned, radius, { lo: 0.0, hi: 360.0, })))
    } else {
      pieces.push(Round(Ring::arc(frame, radius, { lo, hi, })))
    }
  }
  pieces
}
