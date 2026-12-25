// Ported from crates/feature-holes/src/hole_stacks.rs: the round holes and slots of a body, read
// from its exact faces.

///|
/// The most faces of a body that is read.
const MOST_BORE_FACES : Int32 = 20000

///|
/// Below this two ends of an edge share a height or a place round the axis.
const NEAR : Double = 1.0e-6

///|
/// Axes this close are one hole's.
const COAXIAL : Double = 1.0e-3

///|
const PARALLEL : Double = 1.0 - 1.0e-5

///|
/// The two sides of a slot's end lie this close to one diameter, in radians.
const SLOT_END : Double = 0.6

///|
/// A wall reaching this far past half a turn is a hole a keyway interrupts, not a slot's end.
const KEYWAY_OVER : Double = 0.1

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 2.0 * PI

///|
/// How long a slot is, end to end, and which way it runs.
pub struct Slot {
  length : Double
  along : @values.Vec3
}

///|
/// A round hole or a slot of one body.
pub struct Bore {
  /// On its axis; for a slot halfway between its ends.
  point : @values.Vec3
  axis : @values.Vec3
  d : Double
  /// Where its wall begins and ends along `axis` from `point`, countersinks and chamfers included.
  t : (Double, Double)
  slot : Slot?
  /// The faces of the body that make it, by number.
  faces : Array[Int32]
}

///|
/// A hole known otherwise than by the faces that make it; `slot` is its length and which way it
/// runs.
pub fn Bore::new(
  point : @values.Vec3,
  axis : @values.Vec3,
  d : Double,
  t : (Double, Double),
  slot? : (Double, @values.Vec3),
) -> Bore {
  let slot : Slot? = slot.map(s => { length: s.0, along: s.1, })
  { point, axis, d, t, slot, faces: [], }
}

///|
/// The inside of a cylinder: all the way round, or a part of it.
priv struct Wall {
  point : @values.Vec3
  axis : @values.Vec3
  radius : Double
  mut t : (Double, Double)
  /// From the axis to the middle of its opening, for what can be the end of a slot.
  opening : @values.Vec3?
  faces : Array[Int32]
  /// How far round it reaches.
  covered : Double
  /// Part of a hole that something interrupts: a hole only with the others beside it.
  piece : Bool
}

///|
/// The inside of a cone: a countersink or a chamfer, maybe.
priv struct Taper {
  point : @values.Vec3
  axis : @values.Vec3
  /// The radius at `point`, and how it grows along `axis`.
  at : Double
  slope : Double
  t : (Double, Double)
  face : Int32
}

///|
/// The round holes and slots of a body. A wall of half a turn or less that is no slot's end is
/// none: nothing it holds would stay in it.
pub fn bores(body : @brep.Brep) -> Array[Bore] raise Refused {
  if body.faces.length() > MOST_BORE_FACES {
    raise Refused("a body of more than \{MOST_BORE_FACES} faces")
  }
  let forward : Array[Bool?] = Array::make(body.faces.length(), None)
  for shell in body.shells {
    if shell is Faces(faces~, ..) {
      for of in faces {
        if of.face >= 0 && of.face < forward.length() {
          forward[of.face] = Some(of.forward)
        }
      }
    }
  }
  let walls = []
  let tapers = []
  for i, face in body.faces {
    guard forward[i] is Some(forward) else { continue }
    let round = cylinder_of(face)
    let (frame, slope) = match (round, face.surface) {
      (Some((frame, _)), _) => (frame, None)
      (_, Cone(frame~, half_angle~, ..)) => (frame, Some(@det.tan(half_angle)))
      _ => continue
    }
    guard frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) &&
      axis.is_finite() &&
      frame.origin.is_finite() else {
      continue
    }
    guard hollow(face, forward, frame.origin, axis) else { continue }
    guard heights(body, i, frame.origin, axis) is Some(t) else { continue }
    match (round, face.surface) {
      (Some((_, radius)), _) =>
        if radius.is_finite() &&
          radius > 0.0 &&
          wall(body, i, frame, axis, radius, t) is Some(w) {
          walls.push(w)
        }
      (_, Cone(radius_at_origin~, ..)) =>
        if slope is Some(slope) &&
          slope.is_finite() &&
          radius_at_origin.is_finite() {
          tapers.push({
            point: frame.origin,
            axis,
            at: radius_at_origin,
            slope,
            t,
            face: i,
          })
        }
      _ => ()
    }
  }
  for w in walls {
    w.through(tapers)
  }
  pair_walls(walls)
}

///|
/// The cylinder a face lies on, also where it is given as a spline, as scaling leaves one.
fn cylinder_of(face : @brep.Face) -> (@brep.Frame, Double)? {
  match face.surface {
    Cylinder(frame~, radius~) => return Some((frame, radius))
    Spline(..) | RationalSpline(..) => ()
    _ => return None
  }
  let surf = Surf::of(face) catch { _ => return None }
  let ((u0, u1), (v0, v1)) = face.domain
  let at = (i : Int32, j : Int32) => {
    let u = u0 + (u1 - u0) * (i.to_double() + 0.5) / 8.0
    let v = v0 + (v1 - v0) * (j.to_double() + 0.5) / 8.0
    guard surf.partials(u, v, 1) is Some(d) &&
      d[1][0].cross(d[0][1]).normalized() is Some(n) else {
      return None
    }
    Some((d[0][0], n))
  }
  // Two normals that differ show the axis, and where they cross it.
  guard at(0, 0) is Some((p, n)) else { return None }
  let mut other = None
  for place in [(3, 0), (0, 3), (1, 1)] {
    if at(place.0, place.1) is Some((q, m)) && n.cross(m).len() > 1.0e-3 {
      other = Some((q, m))
      break
    }
  }
  guard other is Some((q, m)) && n.cross(m).normalized() is Some(axis) else {
    return None
  }
  let across = m - n.scale(n.dot(m))
  guard across.normalized() is Some(y) else { return None }
  let s = (q - p).dot(y) / m.dot(y)
  let back = (q - p).dot(n) - s * m.dot(n)
  let origin = p + n.scale(back)
  let radius = back.abs()
  if !(radius > 0.0 && radius <= 1.0e6) {
    return None
  }
  for i in 0..<8 {
    for j in 0..<8 {
      guard at(i, j) is Some((p, n)) else { return None }
      let off = p - origin
      if n.dot(axis).abs() > 1.0e-7 ||
        ((off - axis.scale(off.dot(axis))).len() - radius).abs() > 0.1 * NEAR {
        return None
      }
    }
  }
  let x_axis = n
  Some(({ origin, x_axis, y_axis: axis.cross(x_axis), }, radius))
}

///|
/// Whether the material lies outside the turned face.
fn hollow(
  face : @brep.Face,
  forward : Bool,
  point : @values.Vec3,
  axis : @values.Vec3,
) -> Bool {
  let surf = Surf::of(face) catch { _ => return false }
  let ((u0, u1), (v0, v1)) = face.domain
  guard surf.partials(0.5 * (u0 + u1), 0.5 * (v0 + v1), 1) is Some(p) else {
    return false
  }
  let from = p[0][0] - point
  let out = p[1][0].cross(p[0][1]).dot(from - axis.scale(from.dot(axis)))
  if forward {
    out < 0.0
  } else {
    out > 0.0
  }
}

///|
/// Where the face of a cylinder or cone begins and ends along the axis from `point`.
fn heights(
  body : @brep.Brep,
  face : Int32,
  point : @values.Vec3,
  axis : @values.Vec3,
) -> (Double, Double)? {
  let of = body.faces[face]
  let surf = Surf::of(of) catch { _ => return None }
  let (u, v) = Trims::of(body, face).extent() catch { _ => of.domain }
  let height = (u : Double, v : Double) => {
    match surf.partials(u, v, 0) {
      Some(p) => (p[0][0] - point).dot(axis)
      None => 0.0 / 0.0
    }
  }
  // One of the parameters runs along the axis, the other round it.
  let middle = (0.5 * (u.0 + u.1), 0.5 * (v.0 + v.1))
  for
    ends in [
      (height(middle.0, v.0), height(middle.0, v.1)),
      (height(u.0, middle.1), height(u.1, middle.1)),
    ] {
    let (a, b) = ends
    if (b - a).is_finite() && (b - a).abs() > NEAR {
      return Some((a.fmin(b), a.fmax(b)))
    }
  }
  None
}

///|
fn wall(
  body : @brep.Brep,
  face : Int32,
  frame : @brep.Frame,
  axis : @values.Vec3,
  radius : Double,
  t : (Double, Double),
) -> Wall? {
  let point = frame.origin
  let uses : Map[Int32, Int32] = Map([])
  for l in body.faces[face].loops {
    if l is Edges(edges~) {
      for e in edges {
        uses[e.edge] = uses.get_or_default(e.edge, 0) + 1
      }
    }
  }
  let made = (covered : Double, piece : Bool, opening : @values.Vec3?) => {
    let w : Wall = {
      point,
      axis,
      radius,
      t,
      opening,
      faces: [face],
      covered,
      piece,
    }
    Some(w)
  }
  if uses.values().any(n => n >= 2) {
    // It meets itself: all the way round.
    return made(TAU, false, None)
  }
  let angle = (p : @values.Vec3) => {
    let d = p - point
    @det.atan2(d.dot(frame.y_axis), d.dot(frame.x_axis))
  }
  let turn = (x : Double) => x - (x / TAU).floor() * TAU
  // The angles of its sides, which run along the axis; two when it is part of a turn.
  let sides : Array[Double] = []
  let rims : Array[(@values.Vec3, @values.Vec3, @values.Vec3)] = []
  for e, _ in uses {
    guard body.edges.get(e) is Some(edge) else { return None }
    let at = (s : Double) => {
      match (curve_jet(edge.parameters(), s) catch { _ => None }) {
        Some(jet) if jet.0.is_finite() => Some(jet.0)
        _ => None
      }
    }
    let (s0, s1) = edge.interval
    guard at(s0) is Some(a) &&
      at(s1) is Some(b) &&
      at(0.5 * s0 + 0.5 * s1) is Some(middle) else {
      return None
    }
    let up = (b - a).dot(axis)
    if (b - a - axis.scale(up)).len() <= NEAR {
      if up.abs() > NEAR {
        let here = angle(a)
        let known = sides
          .iter()
          .any(o => {
            let apart = turn(here - o)
            apart.fmin(TAU - apart) * radius <= NEAR
          })
        if !known {
          sides.push(here)
        }
      }
    } else {
      rims.push((a, middle, b))
    }
  }
  guard sides is [a, b] && !rims.is_empty() else { return None }
  // One that runs from side to side, where there is one.
  let close = (x : Double, y : Double) => {
    let apart = turn(x - y)
    apart.fmin(TAU - apart) * radius <= COAXIAL
  }
  let rim = rims
    .iter()
    .find_first(r => {
      let (p, q) = (angle(r.0), angle(r.2))
      (close(p, a) && close(q, b)) || (close(p, b) && close(q, a))
    })
    .unwrap_or(rims[0]).1
  // The middle of a rim says which way round the wall is.
  let ccw = turn(b - a)
  let covered = if turn(angle(rim) - a) <= ccw { ccw } else { TAU - ccw }
  let spread = (a - b).abs()
  let apart = spread.fmin(TAU - spread)
  if (apart - PI).abs() > SLOT_END || covered > PI + KEYWAY_OVER {
    return made(covered, true, None)
  }
  let from = rim - point
  guard (from - axis.scale(from.dot(axis))).normalized() is Some(from) else {
    return None
  }
  made(covered, false, Some(-from))
}

///|
/// Lengthen the wall through the cones that open out of its ends.
fn Wall::through(self : Wall, tapers : Array[Taper]) -> Unit {
  for c in tapers {
    guard self.axis.dot(c.axis).abs() >= PARALLEL else { continue }
    let off = c.point - self.point
    guard (off - self.axis.scale(off.dot(self.axis))).len() <= COAXIAL else {
      continue
    }
    let height = (x : Double) => {
      (c.point + c.axis.scale(x) - self.point).dot(self.axis)
    }
    let (a, b) = (height(c.t.0), height(c.t.1))
    let (lo, hi) = (a.fmin(b), a.fmax(b))
    let radius = (t : Double) => {
      let s = (self.point + self.axis.scale(t) - c.point).dot(c.axis)
      c.at + s * c.slope
    }
    let rim = NEAR.fmax(self.radius * 2.0e-3)
    // A cone that narrows away is the bottom of the hole.
    let opens = (end : Double, far : Double) => {
      (radius(end) - self.radius).abs() <= rim &&
      radius(far) >= radius(end) - rim
    }
    let (t0, t1) = self.t
    if opens(t0, lo) && (hi - t0).abs() <= COAXIAL && lo < t0 {
      self.t = (lo, t1)
      self.faces.push(c.face)
    } else if opens(t1, hi) && (lo - t1).abs() <= COAXIAL && hi > t1 {
      self.t = (t0, hi)
      self.faces.push(c.face)
    }
  }
}

///|
/// The extent of `b` along the axis of `a`, from the point of `a`; and the way from the one axis
/// to the other.
fn Wall::beside(a : Wall, b : Wall) -> ((Double, Double), @values.Vec3)? {
  if a.axis.dot(b.axis).abs() < PARALLEL || (a.radius - b.radius).abs() > NEAR {
    return None
  }
  let gap = b.point - a.point
  let up = gap.dot(a.axis)
  let (t0, t1) = if b.axis.dot(a.axis) >= 0.0 { b.t } else { (-b.t.1, -b.t.0) }
  if (a.t.0 - (t0 + up)).abs() > COAXIAL || (a.t.1 - (t1 + up)).abs() > COAXIAL {
    return None
  }
  Some(((t0 + up, t1 + up), gap - a.axis.scale(up)))
}

///|
fn one_cylinder(a : Wall, b : Wall) -> Bool {
  a.beside(b) is Some((_, across)) && across.len() <= COAXIAL
}

///|
fn slot_of(a : Wall, b : Wall) -> Bore? {
  guard a.opening is Some(oa) &&
    b.opening is Some(ob) &&
    a.beside(b) is Some((_, across)) &&
    across.normalized() is Some(along) &&
    oa.dot(along) >= 0.9 &&
    ob.dot(along) <= -0.9 else {
    return None
  }
  Some({
    point: a.point + across.scale(0.5),
    axis: a.axis,
    d: 2.0 * a.radius,
    t: a.t,
    slot: Some({ length: across.len() + 2.0 * a.radius, along, }),
    faces: [..a.faces, ..b.faces],
  })
}

///|
/// The holes the walls make: halves that close into a round hole, ends that face each other
/// into a slot, pieces something interrupts, and whole walls.
fn pair_walls(walls : Array[Wall]) -> Array[Bore] {
  let out = []
  let used = Array::make(walls.length(), false)
  // Walls that belong together are of one size: only those near in size are compared.
  let sizes : Map[(Int64, Int64), Array[Int32]] = Map([])
  let size = (w : Wall) => {
    (
      (w.radius / (4.0 * NEAR)).floor().to_int64(),
      ((w.t.1 - w.t.0) / (4.0 * COAXIAL)).floor().to_int64(),
    )
  }
  let part = (w : Wall) => w.piece || w.opening is Some(_)
  for i, w in walls {
    if part(w) {
      sizes.get_or_init(size(w), () => []).push(i)
    }
  }
  let after = (i : Int32) => {
    let (r, l) = size(walls[i])
    let list = []
    for dr in -1L..<=1 {
      for dl in -1L..<=1 {
        if sizes.get((r + dr, l + dl)) is Some(others) {
          for j in others {
            if j > i && !used[j] {
              list.push(j)
            }
          }
        }
      }
    }
    list.sort()
    list
  }
  let round = (of : Array[Int32]) => {
    let a = walls[of[0]]
    let faces = []
    for i in of {
      used[i] = true
      faces.append(walls[i].faces)
    }
    out.push({
      point: a.point,
      axis: a.axis,
      d: 2.0 * a.radius,
      t: a.t,
      slot: None,
      faces,
    })
  }
  for i, a in walls {
    guard a.opening is Some(oa) && !used[i] else { continue }
    for j in after(i) {
      if walls[j].opening is Some(ob) &&
        oa.dot(ob) <= -0.9 &&
        one_cylinder(a, walls[j]) {
        round([i, j])
        break
      }
    }
  }
  for i, a in walls {
    guard a.opening is Some(_) && !used[i] else { continue }
    for j in after(i) {
      if slot_of(a, walls[j]) is Some(slot) {
        used[i] = true
        used[j] = true
        out.push(slot)
        break
      }
    }
  }
  for i, a in walls {
    guard part(a) && !used[i] else { continue }
    let group = [i, ..after(i).filter(j => one_cylinder(a, walls[j]))]
    let covered = group
      .iter()
      .fold(init=0.0, (sum, j) => sum + walls[j].covered)
    if covered > PI + KEYWAY_OVER {
      round(group)
    }
  }
  for i, w in walls {
    if !part(w) {
      round([i])
    }
  }
  for bore in out {
    bore.faces.sort()
  }
  out
}
