// The holes that parts are seated in, from a point on a wall or a rim. Ported from the picking
// half of crates/engine/src/cmd/parts.rs, `wall_point` of cad_geom's cylinder.rs, and
// `cylinder_between_rims` and `cone_face` of crates/kernel-solidcore/src/topo.rs.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, len, normalized}

///|
fn failed(e : Error) -> @timeline.Refused {
  Refused(@timeline.said(e))
}

///|
/// A round wall between two round rims.
priv struct Round {
  face : Int32
  at : @values.Vec3
  axis : @values.Vec3
  radius : Double
  start : Double
  end : Double
  internal : Bool
}

///|
/// A body where the design shows it, as holes are looked for in it.
priv struct Solid {
  title : String
  path : Array[UInt64]
  brep : @brep.Brep
  /// The names its design keeps for the faces.
  names : Array[String]
  /// Which faces have the material behind them, as their surfaces run; none where that can't be
  /// told.
  forward : Array[Bool?]
  edges : Array[Array[Int32]]
  size : Double
  low : @values.Vec3
  high : @values.Vec3
  /// The points of the edges, as they are asked for.
  points : Map[Int32, Array[@values.Vec3]]
  mut caster : @boolean.Caster?
}

///|
fn Solid::of(shown : @build.Shown) -> Solid? {
  guard shown.brep is Some(brep) &&
    !shown.sheet &&
    shown.bounds() is Some((low, high)) else {
    return None
  }
  let edges = brep.faces.map(face => {
    let of = []
    for l in face.loops {
      if l is Edges(edges~) {
        for used in edges {
          if !of.contains(used.edge) {
            of.push(used.edge)
          }
        }
      }
    }
    of
  })
  Some({
    title: shown.title,
    path: shown.path,
    brep,
    names: shown.faces.map(f => f.name),
    forward: @inspect.outward_faces(brep),
    edges,
    size: (high - low).len(),
    low,
    high,
    points: Map([]),
    caster: None,
  })
}

///|
/// Every solid of the design, where it stands.
fn solids(model : @build.Model) -> Array[Solid] {
  model.bodies().filter_map(b => Solid::of(b))
}

///|
/// How near a pick on what is drawn is to what it is on.
fn Solid::near(self : Solid) -> Double {
  most(self.size * 1.0e-3, 1.0e-3)
}

///|
fn Solid::holds(self : Solid, p : @values.Vec3, reach : Double) -> Bool {
  p.x >= self.low.x - reach &&
  p.x <= self.high.x + reach &&
  p.y >= self.low.y - reach &&
  p.y <= self.high.y + reach &&
  p.z >= self.low.z - reach &&
  p.z <= self.high.z + reach
}

///|
/// What to say where a body can't be asked about its faces: no answer isn't a no.
fn Solid::unread(self : Solid, e : Error) -> @timeline.Refused {
  Refused("the faces of `\{self.title}` can't be read: \{@timeline.said(e)}")
}

///|
/// Which of the points are in the body; none where one of them lies on its skin.
fn Solid::inside(
  self : Solid,
  points : Array[@values.Vec3],
) -> Array[Bool]? raise @timeline.Refused {
  Some(@boolean.contains(self.brep, points)) catch {
    Ambiguous(_) => None
    e => raise self.unread(e)
  }
}

///|
/// Whether `p` is on a face, or within `near` of it.
fn Solid::on(
  self : Solid,
  face : Int32,
  p : @values.Vec3,
  near : Double,
) -> Bool raise @timeline.Refused {
  try {
    let caster = match self.caster {
      Some(caster) => caster
      None => {
        let caster = @boolean.Caster::new(self.brep)
        self.caster = Some(caster)
        caster
      }
    }
    caster.on_face(face, p, near)
  } catch {
    e => raise self.unread(e)
  }
}

///|
/// Whether a point is in the air. One on the skin isn't.
fn Solid::outside(
  self : Solid,
  p : @values.Vec3,
) -> Bool raise @timeline.Refused {
  // The middle of a blind hole's floor lies on it: a little to each side tells it from air.
  let step = most(self.size * 1.0e-7, 1.0e-6)
  let around = [
    p,
    p + @values.vec3(step, 0, 0),
    p - @values.vec3(step, 0, 0),
    p + @values.vec3(0, step, 0),
    p - @values.vec3(0, step, 0),
    p + @values.vec3(0, 0, step),
    p - @values.vec3(0, 0, step),
  ]
  self.inside(around) is Some(inside) && !inside.contains(true)
}

///|
/// The circle an edge lies on: its centre, its axis and its radius.
fn Solid::circle(
  self : Solid,
  edge : Int32,
) -> (@values.Vec3, @values.Vec3, Double)? {
  let mut curve = self.brep.edges[edge].curve
  while curve is SurfaceIntersection(leader~, ..) {
    curve = leader
  }
  guard curve is Circle(frame~, radius~) else { return None }
  guard frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
    return None
  }
  Some((frame.origin, axis, radius))
}

///|
/// A face as a cylinder between round rims across its axis.
fn Solid::round(self : Solid, face : Int32) -> Round? {
  guard self.brep.faces.get(face)
    is Some({ surface: Cylinder(frame~, radius~), .. }) &&
    frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
    return None
  }
  let mut start = @double.infinity
  let mut end = @double.neg_infinity
  for edge in self.edges[face] {
    if self.circle(edge) is Some((centre, across, _)) &&
      axis.dot(across).abs() > 1.0 - 1.0e-9 {
      let along = (centre - frame.origin).dot(axis)
      start = least(start, along)
      end = most(end, along)
    }
  }
  if end > start {
    Some({
      face,
      at: frame.origin,
      axis,
      radius,
      start,
      end,
      internal: self.forward[face] is Some(false),
    })
  } else {
    None
  }
}

///|
/// The points of an edge, close enough for how far it reaches.
fn Solid::along_edge(
  self : Solid,
  edge : Int32,
) -> Array[@values.Vec3] raise @timeline.Refused {
  if self.points.get(edge) is Some(points) {
    return points
  }
  let points = @tess.edge_curve_points(
    self.brep,
    edge,
    { chord: most(self.size * 1.0e-6, 1.0e-5), angle: Some(0.05), },
    self.size,
  ) catch {
    e => raise self.unread(e)
  }
  self.points[edge] = points
  points
}

///|
/// A face as a cylinder as far as its edges reach, whatever they are.
fn Solid::cylinder(
  self : Solid,
  face : Int32,
) -> Round? raise @timeline.Refused {
  if self.round(face) is Some(round) {
    return Some(round)
  }
  guard self.brep.faces.get(face)
    is Some({ surface: Cylinder(frame~, radius~), .. }) &&
    frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
    return None
  }
  let mut start = @double.infinity
  let mut end = @double.neg_infinity
  for edge in self.edges[face] {
    for p in self.along_edge(edge) {
      let along = (p - frame.origin).dot(axis)
      start = least(start, along)
      end = most(end, along)
    }
  }
  if end > start {
    Some({
      face,
      at: frame.origin,
      axis,
      radius,
      start,
      end,
      internal: self.forward[face] is Some(false),
    })
  } else {
    None
  }
}

///|
/// How far `p` is from a face.
fn Solid::distance(
  self : Solid,
  face : Int32,
  p : @values.Vec3,
) -> Double raise @timeline.Refused {
  let far = self.size + (p - self.low).len()
  let mut nearest = @double.infinity
  if self.on(face, p, far) {
    // The foot of `p` is on the face: the least reach that gets there is the distance.
    let mut low = 0.0
    let mut high = far
    for _ in 0..<60 {
      let middle = (low + high) / 2.0
      if self.on(face, p, middle) {
        high = middle
      } else {
        low = middle
      }
    }
    nearest = high
  }
  for edge in self.edges[face] {
    let points = self.along_edge(edge)
    for i in 1..<points.length() {
      let (a, b) = (points[i - 1], points[i])
      let along = b - a
      let long = along.dot(along)
      let t = if long > 0.0 {
        least(most((p - a).dot(along) / long, 0.0), 1.0)
      } else {
        0.0
      }
      nearest = least(nearest, (p - a - along.scale(t)).len())
    }
  }
  nearest
}

///|
/// The cylinder that `p` is nearest to, where no other face is nearer.
fn Solid::nearest_cylinder(
  self : Solid,
  p : @values.Vec3,
) -> Round? raise @timeline.Refused {
  let mut best : (Double, Round?)? = None
  let near = self.size * 0.05
  let eps = most(self.size * 1.0e-12, 1.0e-12)
  for face in 0..<self.brep.faces.length() {
    let d = self.distance(face, p)
    if d > near {
      continue
    }
    let round = self.cylinder(face)
    let off = match round {
      Some(round) => least(d, round.off(p))
      None => d
    }
    let better = match best {
      None => true
      Some((least, had)) =>
        off < least - eps ||
        ((off - least).abs() <= eps && had is None && round is Some(_))
    }
    if better {
      best = Some((off, round))
    }
  }
  best.bind(b => b.1)
}

///|
/// How far along the axis `p` is, and how far from the axis.
fn Round::place(self : Round, p : @values.Vec3) -> (Double, Double) {
  let v = p - self.at
  let along = v.dot(self.axis)
  (along, (v - self.axis.scale(along)).len())
}

///|
fn Round::point(self : Round, along : Double) -> @values.Vec3 {
  self.at + self.axis.scale(along)
}

///|
/// The point of the wall beside `p`, kept off the rims.
fn Round::beside(self : Round, p : @values.Vec3) -> @values.Vec3? {
  let (along, off) = self.place(p)
  if off <= 1.0e-12 {
    return None
  }
  let long = self.end - self.start
  let margin = least(long * 0.01, 1.0e-3)
  let inset = least(long, 1.0) * 0.1
  let on = if along > self.start + margin && along < self.end - margin {
    along
  } else {
    least(most(along, self.start + inset), self.end - inset)
  }
  let out = p - self.point(along)
  Some(self.point(on) + out.scale(self.radius / off))
}

///|
/// Whether `p` is on the wall, or within `near` of it.
fn Round::has(self : Round, p : @values.Vec3, near : Double) -> Bool {
  let (along, off) = self.place(p)
  (off - self.radius).abs() <= near &&
  along >= self.start - near &&
  along <= self.end + near
}

///|
/// How far `p` is from the wall.
fn Round::off(self : Round, p : @values.Vec3) -> Double {
  let (along, off) = self.place(p)
  let past = most(most(self.start - along, along - self.end), 0.0)
  let out = off - self.radius
  (out * out + past * past).sqrt()
}

///|
/// Where a part is seated in a hole.
priv struct HoleWall {
  /// A point of the hole's wall, a little in from the rim that was picked.
  at : @values.Vec3
  /// The point of the hole's axis level with it.
  seat : @values.Vec3
  axis : @values.Vec3?
  ends : (@values.Vec3, @values.Vec3)?
  /// The picked end opens into the air, not onto the floor of a blind hole.
  open : Bool
  /// 0 where the pick is on no hole.
  radius : Double
}

///|
fn HoleWall::flat(p : @values.Vec3) -> HoleWall {
  { at: p, seat: p, axis: None, ends: None, open: true, radius: 0.0, }
}

///|
fn Solid::wall(
  self : Solid,
  round : Round,
  q : @values.Vec3,
) -> HoleWall raise @timeline.Refused {
  let (along, _) = round.place(q)
  let end = if along - round.start < round.end - along {
    round.start
  } else {
    round.end
  }
  {
    at: q,
    seat: round.point(along),
    axis: Some(round.axis),
    ends: Some((round.point(round.start), round.point(round.end))),
    open: self.outside(round.point(end)),
    radius: round.radius,
  }
}

///|
/// Whether both seat a part in one hole: at one point, or on one axis with walls that meet.
fn HoleWall::same_hole(self : HoleWall, other : HoleWall) -> Bool {
  if (self.seat - other.seat).len() < 1.0e-3 {
    return true
  }
  guard self.axis is Some(a) &&
    other.axis is Some(b) &&
    self.ends is Some((e0, e1)) &&
    other.ends is Some((f0, f1)) &&
    a.cross(b).len() < 1.0e-6 &&
    (other.seat - self.seat).cross(a).len() < 1.0e-3 else {
    return false
  }
  let along = (p : @values.Vec3) => (p - self.seat).dot(a)
  let (e0, e1, f0, f1) = (along(e0), along(e1), along(f0), along(f1))
  least(e0, e1) <= most(f0, f1) + 1.0e-3 &&
  least(f0, f1) <= most(e0, e1) + 1.0e-3
}

///|
/// The hole nearest to a pick, each counted once.
fn nearest_hole(
  hits : Array[(Double, HoleWall, Solid)],
) -> (HoleWall, Solid)? raise @timeline.Refused {
  let nearest = hits.fold(init=@double.infinity, (d, hit) => least(d, hit.0))
  let tied : Array[(HoleWall, Solid)] = []
  for hit in hits {
    let (d, wall, solid) = hit
    if d > nearest + 1.0e-6 {
      continue
    }
    match tied.search_by(t => t.0.same_hole(wall)) {
      Some(i) => if !tied[i].0.open && wall.open { tied[i] = (wall, solid) }
      None => tied.push((wall, solid))
    }
  }
  if tied.length() > 1 {
    refuse(
      "ambiguous `at` pick: equidistant from multiple holes (select the hole face or edge)",
    )
  }
  tied.get(0)
}

///|
/// The hole at a point on or by its wall or rim.
fn hole_at(
  solids : Array[Solid],
  p : @values.Vec3,
) -> (HoleWall, Solid)? raise @timeline.Refused {
  let hits = []
  let close = []
  for solid in solids {
    let near = solid.near()
    if !solid.holds(p, 2.0 + near) {
      continue
    }
    let mut found = false
    let mut curved = false
    let mut any = false
    for face in 0..<solid.brep.faces.length() {
      guard solid.brep.faces[face].surface is Cylinder(..) else { continue }
      any = true
      match solid.round(face) {
        Some(round) =>
          if round.has(p, near) &&
            round.beside(p) is Some(q) &&
            solid.on(face, q, near) {
            hits.push((round.off(p), solid.wall(round, q), solid))
            found = true
          }
        // One that ends in a slanted or a curved face.
        None => curved = true
      }
    }
    if !found &&
      curved &&
      solid.nearest_cylinder(p) is Some(round) &&
      round.has(p, near) &&
      round.beside(p) is Some(q) {
      hits.push((round.off(p), solid.wall(round, q), solid))
    }
    if any {
      close.push(solid)
    }
  }
  if !hits.is_empty() {
    return nearest_hole(hits)
  }
  // A pick on the flat face beside a rim: a step to a side finds the wall.
  for step in [0.2, 0.5, 1.0, 2.0] {
    for solid in close {
      for
        way in [
          @values.vec3(0, 0, -1),
          @values.vec3(0, 0, 1),
          @values.vec3(1, 0, 0),
          @values.vec3(-1, 0, 0),
          @values.vec3(0, 1, 0),
          @values.vec3(0, -1, 0),
        ] {
        let q = p + way.scale(step)
        for face in 0..<solid.brep.faces.length() {
          if solid.cylinder(face) is Some(round) {
            let (along, off) = round.place(q)
            if (off - round.radius).abs() < 1.0e-3 &&
              along > round.start &&
              along < round.end &&
              solid.on(face, q, 1.0e-3) {
              return Some((solid.wall(round, q), solid))
            }
          }
        }
      }
    }
  }
  None
}

///|
/// The hole under a countersink: the wall that meets the narrow rim of a cone cut into the body.
fn Solid::under_countersink(self : Solid, face : Int32) -> Round? {
  guard self.brep.faces.get(face) is Some({ surface: Cone(..), .. }) &&
    self.forward[face] is Some(false) else {
    return None
  }
  let rims = self.edges[face].filter_map(e => self.circle(e).map(c => (e, c.2)))
  let wide = rims.fold(init=0.0, (r, rim) => most(r, rim.1))
  for rim in rims {
    let (edge, radius) = rim
    let near = most(self.brep.edges[edge].tolerance, self.brep.tolerance)
    if radius + near >= wide {
      continue
    }
    for used in self.brep.edges[edge].uses {
      if used.face != face &&
        self.round(used.face) is Some(round) &&
        round.internal &&
        (round.radius - radius).abs() <= near {
        return Some(round)
      }
    }
  }
  None
}

///|
/// Whether `p` lies on a cone, or within `near` of it, up to its rims.
fn Solid::on_cone(
  self : Solid,
  face : Int32,
  p : @values.Vec3,
  near : Double,
) -> Double? {
  guard self.brep.faces[face].surface
    is Cone(frame~, radius_at_origin~, half_angle~) &&
    frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
    return None
  }
  let v = p - frame.origin
  let along = v.dot(axis)
  let out = (v - axis.scale(along)).len()
  let tan = @det.tan(half_angle)
  let off = (out - (radius_at_origin + along * tan)) * @det.cos(half_angle)
  let mut low = @double.infinity
  let mut high = @double.neg_infinity
  for edge in self.edges[face] {
    if self.circle(edge) is Some((centre, _, _)) {
      let t = (centre - frame.origin).dot(axis)
      low = least(low, t)
      high = most(high, t)
    }
  }
  let past = most(most(low - along, along - high), 0.0)
  let d = (off * off + past * past).sqrt()
  if d <= near {
    Some(d)
  } else {
    None
  }
}

///|
/// For a countersunk head: the hole under the countersink that `p` is on.
fn countersink_at(
  solids : Array[Solid],
  p : @values.Vec3,
) -> (HoleWall, Solid)? raise @timeline.Refused {
  let hits = []
  for solid in solids {
    let near = solid.near()
    if !solid.holds(p, near) {
      continue
    }
    for face in 0..<solid.brep.faces.length() {
      if solid.brep.faces[face].surface is Cone(..) &&
        solid.on_cone(face, p, near) is Some(d) &&
        solid.under_countersink(face) is Some(round) &&
        round.beside(p) is Some(q) {
        hits.push((d, solid.wall(round, q), solid))
      }
    }
  }
  nearest_hole(hits)
}

///|
/// The outward normal of a flat face.
fn Solid::normal(self : Solid, face : Int32) -> @values.Vec3? {
  let (u, v) = match self.brep.faces.get(face) {
    Some({ surface: Plane(u_axis~, v_axis~, ..), .. }) => (u_axis, v_axis)
    Some({ surface: PlaneThrough(origin~, u_point~, v_point~), .. }) =>
      (u_point - origin, v_point - origin)
    _ => return None
  }
  guard self.forward[face] is Some(forward) else { return None }
  u.cross(v).normalized().map(n => if forward { n } else { n.scale(-1.0) })
}

///|
/// The body nearest to a point, one that the point is in first; of two as near, the one placed
/// earlier.
fn body_near(
  solids : Array[Solid],
  p : @values.Vec3,
) -> Solid? raise @timeline.Refused {
  if solids.length() == 1 {
    return Some(solids[0])
  }
  let inside = (v : Double, low : Double, high : Double) => {
    least(most(v, low), high)
  }
  let list = solids.map(s => {
    let c = @values.vec3(
      inside(p.x, s.low.x, s.high.x),
      inside(p.y, s.low.y, s.high.y),
      inside(p.z, s.low.z, s.high.z),
    )
    ((p - c).len(), s)
  })
  list.sort_by((a, b) => {
    let order = a.0.compare(b.0)
    if order == 0 {
      earlier(a.1.path, b.1.path)
    } else {
      order
    }
  })
  let mut best : (Double, Solid)? = None
  for item in list {
    let (bound, solid) = item
    if best is Some((d, _)) && bound > d + 1.0e-9 {
      break
    }
    let within = bound == 0.0 && solid.inside([p]) is Some([true])
    let d = if within {
      0.0
    } else {
      (0)
      .until(solid.brep.faces.length())
      .fold(init=@double.infinity, (d, face) => {
        least(d, solid.distance(face, p))
      })
    }
    let better = match best {
      None => true
      Some((had, before)) =>
        d < had - 1.0e-9 ||
        (d <= had + 1.0e-9 && earlier(solid.path, before.path) < 0)
    }
    if better {
      best = Some((d, solid))
    }
  }
  best.map(b => b.1)
}

///|
/// The order of two places of components.
fn earlier(a : Array[UInt64], b : Array[UInt64]) -> Int32 {
  for i, id in a {
    guard b.get(i) is Some(other) else { return 1 }
    if id != other {
      return id.compare(other)
    }
  }
  a.length().compare(b.length())
}

///|
/// Whether a flat face with the outward normal `n` lies in a plane through `p`.
fn Solid::flat_through(
  self : Solid,
  p : @values.Vec3,
  n : @values.Vec3,
) -> Bool {
  for face in 0..<self.brep.faces.length() {
    let origin = match self.brep.faces[face].surface {
      Plane(origin~, ..) => origin
      PlaneThrough(origin~, ..) => origin
      _ => continue
    }
    if self.normal(face) is Some(m) &&
      m.dot(n) > 1.0 - 1.0e-9 &&
      (p - origin).dot(m).abs() <= 1.0e-6 {
      return true
    }
  }
  false
}

///|
/// A face or an edge of a body and a point on it, as a page picks them.
priv struct Picked {
  body : String
  edge : Bool
  index : Int32
  point : @values.Vec3
}

///|
fn Picked::faces(self : Picked, solid : Solid) -> Array[Int32] {
  if !self.edge {
    return [self.index]
  }
  let out = []
  if solid.brep.edges.get(self.index) is Some(edge) {
    for used in edge.uses {
      if !out.contains(used.face) {
        out.push(used.face)
      }
    }
  }
  out
}

///|
/// The wall of the hole a pick is on, and its face. A pick on a countersink means the hole under
/// it.
fn Solid::picked_wall(
  self : Solid,
  pick : Picked,
  inner~ : Bool,
) -> (HoleWall, Int32)? raise @timeline.Refused {
  let near = most(self.near(), 1.0e-6)
  if pick.edge {
    guard pick.index >= 0 &&
      pick.index < self.brep.edges.length() &&
      self.circle(pick.index) is Some((centre, axis, radius)) else {
      return None
    }
    let v = pick.point - centre
    if v.dot(axis).abs() > near || (v.len() - radius).abs() > near {
      return None
    }
  }
  let faces = pick.faces(self)
  let mut round = None
  for face in faces {
    if self.under_countersink(face) is Some(under) &&
      self.on_cone(face, pick.point, near) is Some(_) {
      round = Some(under)
      break
    }
  }
  if round is None {
    for face in faces {
      if self.round(face) is Some(r) &&
        (r.internal || !inner) &&
        r.has(pick.point, near) &&
        r.beside(pick.point) is Some(q) &&
        self.on(face, q, near) {
        round = Some(r)
        break
      }
    }
  }
  guard round is Some(round) else { return None }
  let (along, off) = round.place(pick.point)
  if off <= 1.0e-12 {
    return None
  }
  let inset = least(round.end - round.start, 1.0) * 0.1
  let on = least(most(along, round.start + inset), round.end - inset)
  let out = pick.point - round.point(along)
  let q = round.point(on) + out.scale(round.radius / off)
  Some((self.wall(round, q), round.face))
}

///|
/// The mouth of a hole that opens on a curved face: its outermost point on the axis, and the way
/// out of it.
fn Solid::curved_mouth(
  self : Solid,
  pick : Picked,
) -> (HoleWall, @values.Vec3)? raise @timeline.Refused {
  let near = most(self.near(), 1.0e-6)
  for face in pick.faces(self) {
    guard self.brep.faces.get(face) is Some({ surface: Cylinder(..), .. }) &&
      self.on(face, pick.point, near) &&
      self.cylinder(face) is Some(round) else {
      continue
    }
    // A wall opened along its length by another face, or one that goes only part of the way
    // round, is no hole.
    let opened = self.edges[face]
      .iter()
      .any(edge => {
        let edge = self.brep.edges[edge]
        edge.curve is Line(..) && edge.uses.iter().any(u => u.face != face)
      })
    if opened {
      continue
    }
    let (u, v, _) = @geom.z_frame(round.axis, None) catch { _ => continue }
    let middle = round.point((round.start + round.end) / 2.0)
    if [u, v, u.scale(-1.0), v.scale(-1.0)].any(r => {
        !self.on(face, middle + r.scale(round.radius), near)
      }) {
      continue
    }
    // A hole has air inside its wall and material behind it.
    let behind = least(0.05 / round.radius, 0.01)
    guard self.inside([
        middle + u.scale(round.radius * (1.0 - behind)),
        middle + u.scale(round.radius * (1.0 + behind)),
      ])
      is Some([false, true]) else {
      continue
    }
    let (along, _) = round.place(pick.point)
    let mut mouth = None
    for side in [(round.start, -1.0), (round.end, 1.0)] {
      let (end, way) = side
      let beyond = [0.0, 0.75, 1.1, 1.5].map(radii => {
        round.point(end + way * round.radius * radii)
      })
      // A drill point leaves the centre of its rim in air too, with material a little further on.
      guard self.inside(beyond) is Some(inside) && !inside.contains(true) else {
        continue
      }
      let off = (end - along).abs()
      if !(mouth is Some((had, _, _)) && had <= off) {
        mouth = Some((off, end, way))
      }
    }
    if mouth is Some((_, end, way)) {
      let seat = round.point(end)
      return Some(
        (
          {
            at: seat,
            seat,
            axis: Some(round.axis),
            ends: Some((round.point(round.start), round.point(round.end))),
            open: true,
            radius: round.radius,
          },
          round.axis.scale(way),
        ),
      )
    }
  }
  None
}

///|
/// Where a pick seats a part: in a hole, or on a flat face with its outward normal.
fn Solid::seat_of(
  self : Solid,
  pick : Picked,
) -> (HoleWall, @values.Vec3?)? raise @timeline.Refused {
  if self.picked_wall(pick, inner=false) is Some((wall, _)) {
    return Some((wall, None))
  }
  if self.curved_mouth(pick) is Some((wall, out)) {
    return Some((wall, Some(out)))
  }
  let faces = pick.faces(self)
  let near = most(self.near(), 1.0e-6)
  for face in faces {
    if self.normal(face) is Some(n) && self.on(face, pick.point, near) {
      return Some((HoleWall::flat(pick.point), Some(n)))
    }
  }
  None
}
