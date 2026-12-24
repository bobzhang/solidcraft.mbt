// Ported from solidcore-kernel/src/primitive/primitive_creation: the faces of a sweep,
// before they are stitched into one body.

///|
/// A solid's record, and where each of its faces came from, in the record's order.
pub(all) struct Solid {
  brep : @brep.Brep
  origins : Array[FaceOrigin]
}

///|
fn Work::natural_face(
  self : Work,
  origin : FaceOrigin,
  face : Turned,
  outward : Bool,
) -> Unit {
  let u = face.net.u()
  let v = face.net.v()
  let side = (a : (Double, Double), b : (Double, Double), knots : Span) => {
    uv_line({ x: a.0, y: a.1, }, { x: b.0, y: b.1, }, knots)
  }
  let items = [(face.seam(false), false, side((u.lo, v.lo), (u.lo, v.hi), v))]
  if face.ring(false) is Some(ring) {
    items.push((ring, true, side((u.lo, v.lo), (u.hi, v.lo), u)))
  }
  items.push((face.seam(true), true, side((u.hi, v.lo), (u.hi, v.hi), v)))
  if face.ring(true) is Some(ring) {
    items.push((ring, false, side((u.lo, v.hi), (u.hi, v.hi), u)))
  }
  self.add_face(origin, Turned(face), outward, [items], false)
}

///|
/// The circle's frame turned from within rounding of square to the sweep to square to it.
/// The original's check that the turned circle stays on the profile holds for every circle
/// `seam_circle` makes: its frame is off by rounding only.
fn square_to_sweep(circle : Ring, direction : Vec3) -> Placement? {
  let frame = circle.frame
  if frame.z() == direction {
    return Some(frame)
  }
  let start = circle.nurb.first()
  let origin = frame.origin +
    direction.scale((start - frame.origin).dot(direction))
  Placement::about(origin, direction, frame.x)
}

///|
/// The cylinder a full circle sweeps along `direction`.
fn sweep_circle(circle : Ring, direction : Vec3, distance : Double) -> Solid? {
  let work = Work::new()
  guard square_to_sweep(circle, direction) is Some(frame) &&
    cylinder_face(frame, circle.radius, distance) is Some(wall) else {
    return None
  }
  work.natural_face(Named("side"), wall, true)
  let far = Round(circle).moved(times(direction, distance))
  for item in [(Round(circle), "bottom", false), (far, "top", true)] {
    let (curve, name, outward) = item
    guard cap_plane([[curve]]) is Some(plane) else { return None }
    work.add_face(
      Named(name),
      Flat(plane),
      outward,
      [[(curve, true, Flat(plane).drop_curve(curve))]],
      true,
    )
  }
  work.finish()
}

///|
fn Work::finish(self : Work) -> Solid? {
  self.glue_vertices()
  let starts = self.glue_edges()
  let shells : Array[Int32] = []
  for face in self.faces {
    if !shells.contains(face.shell) {
      shells.push(face.shell)
    }
  }
  let order = []
  for i, shell in shells {
    let mut start : (Int32, Bool)? = None
    for at in starts {
      if self.faces.get(at.0) is Some(face) && face.shell == shell {
        start = Some(at)
      }
    }
    guard start is Some(start) else { return None }
    // a ring in a hole of the profile is stitched as a solid, then made a cavity
    order.push(self.face_order(start, i == 0))
  }
  self.record(order, true)
}

///|
/// A line's wall: u along the line, v along the sweep.
fn line_wall(line : LineCurve, direction : Vec3, distance : Double) -> Flat {
  let v = line.end - line.start
  Flat::new(
    line.start,
    @geom.unit_or_z(v),
    direction,
    @geom.vector_length(v),
    distance,
  )
}

///|
/// A flat face bounded by its own rectangle (`create_natural_uv_trim_curves`).
fn Work::rectangle_face(
  self : Work,
  origin : FaceOrigin,
  face : Flat,
  outward : Bool,
) -> Unit {
  let { u, v, .. } = face
  let sides = [
    ((u.lo, v.lo), (u.lo, v.hi), v, false),
    ((u.lo, v.lo), (u.hi, v.lo), u, true),
    ((u.hi, v.lo), (u.hi, v.hi), v, true),
    ((u.lo, v.hi), (u.hi, v.hi), u, false),
  ]
  let items = []
  for side in sides {
    let (a, b, knots, along) = side
    guard LineCurve::segment(face.point(a.0, a.1), face.point(b.0, b.1))
      is Some(line) else {
      continue
    }
    let trim = uv_line({ x: a.0, y: a.1, }, { x: b.0, y: b.1, }, knots)
    items.push((Straight(line), along, trim))
  }
  self.add_face(origin, Flat(face), outward, [items], false)
}

///|
/// The straight sweep of a closed loop of lines, counter-clockwise about `direction`.
fn sweep_lines(
  corners : ArrayView[Vec3],
  direction : Vec3,
  distance : Double,
  names : ArrayView[FaceOrigin],
  caps : (FaceOrigin, FaceOrigin),
) -> Solid? {
  let work = Work::new()
  let n = corners.length()
  let near = []
  for i, a in corners {
    guard corners.get((i + 1) % n) is Some(b) &&
      LineCurve::segment(a, b) is Some(line) &&
      names.get(i) is Some(name) else {
      return None
    }
    near.push(Straight(line))
    work.rectangle_face(name, line_wall(line, direction, distance), true)
  }
  let far = near.map(c => c.moved(direction.scale(distance)))
  for item in [(near, caps.0, false), (far, caps.1, true)] {
    let (curves, name, outward) = item
    guard cap_plane([curves]) is Some(plane) else { return None }
    work.add_face(
      name,
      Flat(plane),
      outward,
      [curves.map(c => (c, true, Flat(plane).drop_curve(c)))],
      true,
    )
  }
  work.finish()
}
