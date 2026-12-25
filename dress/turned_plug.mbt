// New in this port, not ported: drilled, countersunk and stepped holes as solids turned about their
// axis, as they are and grown by a shell's wall. Walls meet at an edge, but round the point of a
// drill the wall is a ball's, as in tip_ball.mbt.

///|
/// A hole turned about the axis through `origin`, a point of the face it is sunk in, whose way out
/// is `out`.
priv struct TurnedHole {
  origin : @values.Vec3
  out : @values.Vec3
  /// Its outline from that face on: how far from the axis, and how far out along it (so below 0).
  points : Array[(Double, Double)]
  /// The body's face between each two of those points.
  faces : Array[Int32]
  /// The flat face it starts in, and the one it comes out of, if it goes through.
  lids : (Int32, Int32?)
}

///|
/// The faces as a turned hole, or None where they are anything else.
fn Draft::turned_hole(
  self : Draft,
  faces : Array[Int32],
  lids : Array[Int32],
) -> TurnedHole? raise DressError {
  guard lids.length() is (1 | 2) &&
    lids.iter().all(i => at(self.faces, i).surface is Plane(..)) else {
    return None
  }
  let first = at(lids, 0)
  // the circle in which it leaves that face
  let mut mouth : Int32? = None
  for l in at(self.faces, first).loops {
    for q in l {
      let (a, b) = self.sides_of(q.edge)
      if faces.contains(if a == first { b } else { a }) {
        guard l is [_] && mouth is None else { return None }
        mouth = Some(q.edge)
      }
    }
  }
  guard mouth is Some(mouth) &&
    at(self.edges, mouth).curve is Circle(frame~, radius~) else {
    return None
  }
  let (_, out) = self.flat_face(first)
  let origin = frame.origin
  let points = [(radius, 0.0)]
  let along : Array[Int32] = []
  let mut edge = mouth
  let mut face = first
  let slack = 1.0e-9 * (1.0 + radius)
  while true {
    guard self.hoop(edge, origin, out) is Some(_) else { return None }
    let (a, b) = self.sides_of(edge)
    let next = if a == face { b } else { a }
    if lids.contains(next) {
      guard next != first && along.length() == faces.length() else {
        return None
      }
      return Some({
        origin,
        out,
        points,
        faces: along,
        lids: (first, Some(next)),
      })
    }
    guard next != face && faces.contains(next) && !along.contains(next) else {
      return None
    }
    face = next
    along.push(face)
    let rims : Array[Int32] = []
    let f = at(self.faces, face)
    for l in f.loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        if a != b && q.edge != edge {
          rims.push(q.edge)
        }
      }
    }
    let round = match f.surface {
      Plane(..) => self.flat_face(face).1.cross(out).len() < 1.0e-9
      Cylinder(frame~, ..) => {
        let axis = frame.x_axis.cross(frame.y_axis)
        let r = frame.origin - origin
        axis.cross(out).len() < 1.0e-9 &&
        (r - out.scale(r.dot(out))).len() < slack
      }
      _ =>
        match f.round_shape() {
          Some(Slope(center~, axis~, ..)) => {
            let r = center - origin
            axis.cross(out).len() < 1.0e-9 &&
            (r - out.scale(r.dot(out))).len() < slack
          }
          _ => false
        }
    }
    guard round else { return None }
    guard rims is [rim] else {
      guard rims.is_empty() && along.length() == faces.length() else {
        return None
      }
      // the bottom: flat, or the point of a cone
      let (r, z) = at(points, points.length() - 1)
      let end = match f.round_shape() {
        Some(Slope(center~, axis~, radius~, slope~)) => {
          guard slope.abs() > 1.0e-9 else { return None }
          (center - axis.scale(radius / slope) - origin).dot(out)
        }
        _ => {
          guard f.surface is Plane(..) else { return None }
          z
        }
      }
      guard r > slack && end <= z else { return None }
      points.push((0.0, end))
      return Some({ origin, out, points, faces: along, lids: (first, None), })
    }
    guard self.hoop(rim, origin, out) is Some(h) else { return None }
    points.push((h.radius, h.up))
    edge = rim
  }
  None
}

///|
/// The hole as a solid, its faces `wall` further into the material and its ends `past` outside the
/// faces it is sunk in; and the body's face each of its own is of, -1 for the ends.
fn TurnedHole::solid(
  self : TurnedHole,
  wall : Double,
  past : Double,
) -> (@brep.Brep, Array[Int32]) raise DressError {
  let no = () => {
    NotCovered("walls round a turned hole that leave no room for an edge")
  }
  let n = self.faces.length()
  // each piece of the outline moved out: a point of it and its way on
  let lines : Array[((Double, Double), (Double, Double))] = []
  for k in 0..<n {
    let (r0, z0) = at(self.points, k)
    let (r1, z1) = at(self.points, k + 1)
    let (dr, dz) = (r1 - r0, z1 - z0)
    let run = (dr * dr + dz * dz).sqrt()
    guard run > 1.0e-9 else { raise no() }
    let (dr, dz) = (dr / run, dz / run)
    lines.push(((r0 - dz * wall, z0 + dr * wall), (dr, dz)))
  }
  let level = (k : Int32, z : Double) => {
    let ((r0, z0), (dr, dz)) = at(lines, k)
    guard dz.abs() > 1.0e-9 else { raise no() }
    (r0 + dr * (z - z0) / dz, z)
  }
  let line = (a : (Double, Double), b : (Double, Double)) => {
    let s : @values.Seg2 = Line(a=v2(a.0, a.1), b=v2(b.0, b.1))
    s
  }
  let segs : Array[@values.Seg2] = []
  let of : Array[Int32] = []
  let add = (s : @values.Seg2, face : Int32) => {
    segs.push(s)
    of.push(face)
  }
  // (grown, it goes on straight from half a wall outside the face, not wider and wider)
  let mouth = level(0, 0.5 * wall)
  if past > 0.0 {
    add(line((0.0, past), (mouth.0, past)), -1)
    add(line((mouth.0, past), mouth), -1)
  } else {
    add(line((0.0, mouth.1), mouth), -1)
  }
  let mut here = mouth
  for k in 0..<n {
    let ((r0, z0), (dr, dz)) = at(lines, k)
    let end = if k + 1 < n {
      let ((r1, z1), (er, ez)) = at(lines, k + 1)
      let turn = dr * ez - dz * er
      guard turn.abs() > 1.0e-9 else { raise no() }
      let s = ((r1 - r0) * ez - (z1 - z0) * er) / turn
      (r0 + dr * s, z0 + dz * s)
    } else if self.lids.1 is Some(_) {
      let (_, z) = at(self.points, n)
      level(k, z - 0.5 * wall)
    } else if dz.abs() < 1.0e-9 {
      (0.0, z0)
    } else {
      // where the wall leaves the ball round the point
      let (_, z) = at(self.points, n)
      (-dz * wall, z + dr * wall)
    }
    guard (end.0 - here.0) * dr + (end.1 - here.1) * dz > 1.0e-6 &&
      end.0 > -1.0e-12 else {
      raise no()
    }
    add(line(here, end), at(self.faces, k))
    here = end
  }
  let last = at(self.points, n)
  if self.lids.1 is Some(_) {
    if past > 0.0 {
      add(line(here, (here.0, last.1 - past)), -1)
      here = (here.0, last.1 - past)
    }
    add(line(here, (0.0, here.1)), -1)
  } else if here.0 > 1.0e-9 {
    guard wall > 0.0 else { raise no() }
    let start = @det.atan2(here.1 - last.1, here.0)
    add(
      Arc(center=v2(0.0, last.1), radius=wall, start~, sweep=-0.5 * PI - start),
      at(self.faces, n - 1),
    )
    here = (0.0, last.1 - wall)
  }
  add(line((0.0, here.1), (0.0, if past > 0.0 { past } else { mouth.1 })), -1)
  let made = @primitives.revolve_region(
    { origin: self.origin, x: @geom.Vec3Geom::any_perp(self.out), y: self.out, },
    { outer: { segs, }, holes: [], },
    @values.vec2_zero,
    v2(0.0, 1.0),
    @values.TAU,
  ) catch {
    e => raise NotCovered(e.message())
  }
  let from = made.origins.map(o => {
    match o {
      Segment(loop_=0, segments=[k, ..]) => at(of, k)
      _ => -1
    }
  })
  (made.brep, from)
}
