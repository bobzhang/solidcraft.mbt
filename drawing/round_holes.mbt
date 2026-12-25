// Ported from `bores` of crates/feature-holes/src/hole_stacks.rs: which edges are the rims of one
// round hole. Only the round holes are told, not the slots. How far a wall reaches along its axis
// is read from its edges' ends and middles, where the original reads its face's own parameters.

///|
const MAX_HOLE_FACES : Int32 = 20000

///|
/// The most partial walls that are compared with each other.
const MAX_LOOSE_WALLS : Int32 = 4096

///|
const HOLE_NEAR : Double = 1.0e-6

///|
const COAXIAL : Double = 1.0e-3

///|
/// How far a slot end's two sides may be from one diameter, in radians.
const SLOT_END : Double = 0.6

///|
/// How far past half a turn a wall reaches that isn't a slot's end.
const KEYWAY_OVER : Double = 0.1

///|
const HOLE_PARALLEL : Double = 1.0 - 1.0e-5

///|
/// One cylindrical wall of a hole.
priv struct HoleWall {
  point : Vec3
  axis : Vec3
  radius : Double
  mut reach : (Double, Double)
  /// From the axis to the middle of its opening, for what may be a slot's end.
  opening : Vec3?
  mut rims : Array[Int32]
  /// How far round it goes, in radians.
  covered : Double
  /// A part of a hole that a keyway interrupts.
  piece : Bool
}

///|
/// A countersink or a chamfer that may open a hole's end.
priv struct HoleCone {
  point : Vec3
  axis : Vec3
  radius : Double
  half_angle : Double
  reach : (Double, Double)
  rims : Array[Int32]
}

///|
fn frame_axis(frame : @brep.Frame) -> (Vec3, Vec3)? {
  guard frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) &&
    frame.origin.is_finite() &&
    axis.is_finite() else {
    return None
  }
  Some((frame.origin, axis))
}

///|
/// How often a face's loops use each edge, by the edge.
fn edge_uses(face : @brep.Face) -> Array[(Int32, Int32)] {
  let uses : Map[Int32, Int32] = Map([])
  for ring in face.loops {
    if ring is Edges(edges~) {
      for use_ in edges {
        uses[use_.edge] = uses.get(use_.edge).unwrap_or(0) + 1
      }
    }
  }
  let out = uses.to_array()
  out.sort()
  out
}

///|
/// The rims of each round hole of a body, as its edges' numbers. `points` gives an edge's start,
/// middle and end.
fn round_holes(
  brep : @brep.Brep,
  points : (Int32) -> (Vec3, Vec3, Vec3)?,
) -> Array[Array[Int32]] {
  if brep.faces.length() > MAX_HOLE_FACES {
    return []
  }
  let forward : Array[Bool?] = Array::make(brep.faces.length(), None)
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for of in faces {
        if of.face >= 0 && of.face < forward.length() {
          forward[of.face] = Some(of.forward)
        }
      }
    }
  }
  let walls = []
  let cones = []
  for i, face in brep.faces {
    guard face.surface is (Cylinder(frame~, ..) | Cone(frame~, ..)) &&
      forward[i] is Some(along) &&
      @hlr.form_turns(face) is Some(turns) &&
      along == turns &&
      frame_axis(frame) is Some((point, axis)) else {
      continue
    }
    match face.surface {
      Cylinder(frame~, radius~) =>
        if hole_wall(face, frame, point, axis, radius, points) is Some(wall) {
          walls.push(wall)
        }
      Cone(radius_at_origin~, half_angle~, ..) => {
        let uses = edge_uses(face)
        if finite(radius_at_origin) &&
          finite(half_angle) &&
          hole_reach(uses, point, axis, points) is Some(reach) {
          cones.push({
            point,
            axis,
            radius: radius_at_origin,
            half_angle,
            reach,
            rims: rims_round(uses, axis, points),
          })
        }
      }
      _ => ()
    }
  }
  for wall in walls {
    wall.through(cones)
  }
  paired(walls)
}

///|
/// The edges that run round `axis` at one height.
fn rims_round(
  uses : Array[(Int32, Int32)],
  axis : Vec3,
  points : (Int32) -> (Vec3, Vec3, Vec3)?,
) -> Array[Int32] {
  uses.filter_map(one => {
    if one.1 == 1 &&
      points(one.0) is Some((a, _, b)) &&
      (b - a).dot(axis).abs() <= HOLE_NEAR {
      Some(one.0)
    } else {
      None
    }
  })
}

///|
fn hole_reach(
  uses : Array[(Int32, Int32)],
  point : Vec3,
  axis : Vec3,
  points : (Int32) -> (Vec3, Vec3, Vec3)?,
) -> (Double, Double)? {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for one in uses {
    guard points(one.0) is Some((a, m, b)) else { return None }
    for p in [a, m, b] {
      let t = (p - point).dot(axis)
      lo = fmin(lo, t)
      hi = fmax(hi, t)
    }
  }
  if lo < hi {
    Some((lo, hi))
  } else {
    None
  }
}

///|
fn hole_wall(
  face : @brep.Face,
  frame : @brep.Frame,
  point : Vec3,
  axis : Vec3,
  radius : Double,
  points : (Int32) -> (Vec3, Vec3, Vec3)?,
) -> HoleWall? {
  if !finite(radius) || radius <= 0.0 {
    return None
  }
  let uses = edge_uses(face)
  let sides = []
  let mut rim : Vec3? = None
  for one in uses {
    guard points(one.0) is Some((a, m, b)) else { return None }
    if one.1 >= 2 {
      continue
    }
    let along = (b - a).dot(axis)
    if (b - a - axis.scale(along)).len() <= HOLE_NEAR {
      if along.abs() > HOLE_NEAR {
        sides.push(a)
      }
    } else if rim is None {
      rim = Some(m)
    }
  }
  guard hole_reach(uses, point, axis, points) is Some(reach) else {
    return None
  }
  let made = (covered : Double, piece : Bool, opening : Vec3?) => {
    point,
    axis,
    radius,
    reach,
    opening,
    rims: rims_round(uses, axis, points),
    covered,
    piece,
  }
  if uses.any(one => one.1 >= 2) {
    return Some(made(TAU, false, None))
  }
  let angle = (p : Vec3) => {
    let d = p - point
    @det.atan2(d.dot(frame.y_axis), d.dot(frame.x_axis))
  }
  let angles : Array[Double] = []
  for side in sides {
    let at = angle(side)
    if !angles
      .iter()
      .any(b => {
        let spread = rem_euclid(at - b, TAU)
        fmin(spread, TAU - spread) * radius <= HOLE_NEAR
      }) {
      angles.push(at)
    }
  }
  guard angles is [a, b] && rim is Some(mid) else { return None }
  let ccw = rem_euclid(b - a, TAU)
  let to_mid = rem_euclid(angle(mid) - a, TAU)
  let covered = if to_mid <= ccw { ccw } else { TAU - ccw }
  let spread = (a - b).abs()
  let delta = fmin(spread, TAU - spread)
  if (delta - PI).abs() > SLOT_END || covered > PI + KEYWAY_OVER {
    return if finite(covered) { Some(made(covered, true, None)) } else { None }
  }
  let radial = mid - point - axis.scale((mid - point).dot(axis))
  guard radial.normalized() is Some(radial) else { return None }
  Some(made(covered, false, Some(-radial)))
}

///|
/// Lets the wall go on through the cones that open out of its ends.
fn HoleWall::through(self : HoleWall, cones : Array[HoleCone]) -> Unit {
  for c in cones {
    if self.axis.dot(c.axis).abs() < HOLE_PARALLEL {
      continue
    }
    let off = c.point - self.point
    let along = off.dot(self.axis)
    if (off - self.axis.scale(along)).len() > COAXIAL {
      continue
    }
    let map = (x : Double) => {
      (c.point + c.axis.scale(x) - self.point).dot(self.axis)
    }
    let (m0, m1) = (map(c.reach.0), map(c.reach.1))
    let (lo, hi) = (fmin(m0, m1), fmax(m0, m1))
    let radius_at = (t : Double) => {
      let s = (self.point + self.axis.scale(t) - c.point).dot(c.axis)
      c.radius + s * @det.tan(c.half_angle)
    }
    let rim = fmax(HOLE_NEAR, self.radius * 2.0e-3)
    let (t0, t1) = self.reach
    if (radius_at(t0) - self.radius).abs() <= rim &&
      radius_at(lo) >= radius_at(t0) - rim &&
      (hi - t0).abs() <= COAXIAL &&
      lo < t0 {
      self.reach = (lo, t1)
      self.rims = [..self.rims, ..c.rims]
    } else if (radius_at(t1) - self.radius).abs() <= rim &&
      radius_at(hi) >= radius_at(t1) - rim &&
      (lo - t1).abs() <= COAXIAL &&
      hi > t1 {
      self.reach = (t0, hi)
      self.rims = [..self.rims, ..c.rims]
    }
  }
}

///|
/// Whether two partial walls are of one size and reach, and what lies between their axes.
fn HoleWall::beside(self : HoleWall, other : HoleWall) -> Vec3? {
  if (self.radius - other.radius).abs() > HOLE_NEAR ||
    self.axis.dot(other.axis).abs() < HOLE_PARALLEL {
    return None
  }
  let gap = other.point - self.point
  let along = gap.dot(self.axis)
  let (u0, u1) = if other.axis.dot(self.axis) >= 0.0 {
    other.reach
  } else {
    (-other.reach.1, -other.reach.0)
  }
  if (self.reach.0 - (u0 + along)).abs() <= COAXIAL &&
    (self.reach.1 - (u1 + along)).abs() <= COAXIAL {
    Some(gap - self.axis.scale(along))
  } else {
    None
  }
}

///|
/// The rims of the round holes the walls make: halves of one cylinder close into one, facing slot
/// ends are none, and the parts a keyway leaves of a wall are one together.
fn paired(walls : Array[HoleWall]) -> Array[Array[Int32]] {
  let out = []
  let loose = []
  for wall in walls {
    if wall.opening is None && !wall.piece {
      out.push(wall.rims)
    } else {
      loose.push(wall)
    }
  }
  if loose.length() > MAX_LOOSE_WALLS {
    return out
  }
  let used = Array::make(loose.length(), false)
  for i, a in loose {
    guard a.opening is Some(oa) && !used[i] else { continue }
    for j in (i + 1)..<loose.length() {
      if !used[j] &&
        loose[j].opening is Some(ob) &&
        oa.dot(ob) <= -0.9 &&
        a.beside(loose[j]) is Some(across) &&
        across.len() <= COAXIAL {
        used[i] = true
        used[j] = true
        out.push([..a.rims, ..loose[j].rims])
        break
      }
    }
  }
  for i, a in loose {
    guard a.opening is Some(oa) && !used[i] else { continue }
    for j in (i + 1)..<loose.length() {
      if !used[j] &&
        loose[j].opening is Some(ob) &&
        a.beside(loose[j]) is Some(across) &&
        across.normalized() is Some(dir) &&
        oa.dot(dir) >= 0.9 &&
        ob.dot(dir) <= -0.9 {
        used[i] = true
        used[j] = true
        break
      }
    }
  }
  for i, a in loose {
    if used[i] {
      continue
    }
    let members = [i]
    for j in (i + 1)..<loose.length() {
      if !used[j] &&
        a.beside(loose[j]) is Some(across) &&
        across.len() <= COAXIAL {
        members.push(j)
      }
    }
    let covered = members
      .iter()
      .fold(init=0.0, (sum, m) => sum + loose[m].covered)
    if covered <= PI + KEYWAY_OVER {
      continue
    }
    let rims = []
    for m in members {
      used[m] = true
      rims.append(loose[m].rims)
    }
    out.push(rims)
  }
  out
}
