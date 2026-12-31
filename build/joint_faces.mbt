// The faces and edges joints sit on: a face found again by its name, its middle, the round ends
// of a wall and the faces they open on. Ported from `crates/doc/src/joints_face.rs`,
// `joints_edge.rs`, and `cylinder_between_rims` and `cone_face` of
// `crates/kernel-solidcore/src/topo.rs`.
//
// A wall all round is one face to the original and two halves here: a `Patch` is all of them.

///|
/// The model as joints look things up on it: the bodies as the marker has them.
priv struct Seats {
  run : Run
  finder : FaceFinder
  /// How many features aren't rolled back.
  marker : Int32
}

///|
/// A face as the original has it.
priv struct Patch {
  body : Int32
  table : EdgeTable
  /// Its halves here, in order.
  faces : Array[Int32]
}

///|
/// A face a joint is on.
priv struct Seat {
  patch : Patch
  /// The pieces the face named is in now, the patch among them; empty for a whole face.
  pieces : Array[Patch]
}

///|
/// A cylinder or a cone between its ends. For a cone `at` is the apex, the axis runs into the
/// cone, and `half` is its half angle.
priv struct RoundWall {
  at : @values.Vec3
  axis : @values.Vec3
  radius : Double
  start : Double
  end : Double
  half : Double?
}

///|
/// An end of a wall: where along its axis, and which way is out.
type End = (Double, Double)

///|
/// The round end an origin takes.
priv struct RoundEnd {
  centre : @values.Vec3
  z : @values.Vec3
  radius : Double
}

///|
fn Seats::new(run : Run, bodies : Array[Body], marker : Int32) -> Seats {
  let run = { ..run, bodies, }
  let f : Feature = {
    id: 0,
    name: "the joints",
    kind: "joint",
    component: 0,
    suppressed: false,
    body_names: [],
    fields: Map([]),
  }
  { run, finder: { run, f, tables: Map([]), plain: false, }, marker, }
}

///|
/// The component's own bodies, in the model's order (`component_bodies`).
fn Seats::bodies(
  self : Seats,
  component : UInt64,
) -> Array[Int32] raise Failure {
  let out = []
  let moved = object_in(self.run.document.root.get("body_offsets"))
  for i, body in self.run.bodies {
    if body.component != component {
      continue
    }
    if moved.contains(body.name) {
      raise NotCovered("a joint on a body that was moved on its own")
    }
    if body.differs() {
      raise NotCovered(
        "a joint on `\{body.name}`, which isn't rebuilt as SolidCraft makes it,",
      )
    }
    out.push(i)
  }
  out
}

///|
fn Seats::patch(
  self : Seats,
  body : Int32,
  face : Int32,
) -> Patch raise Failure {
  let table = self.finder.table(body)
  let faces = match analytic_of(table.brep.faces[face].surface) {
    Some(Flat(_, _)) => [face]
    _ => self.finder.halves(body, face)
  }
  faces.sort()
  { body, table, faces, }
}

///|
/// Every face of a body, each once.
fn Seats::patches(self : Seats, body : Int32) -> Array[Patch] raise Failure {
  let out : Array[Patch] = []
  for i in 0..<self.finder.table(body).faces.length() {
    if !out.any(p => p.faces.contains(i)) {
      out.push(self.patch(body, i))
    }
  }
  out
}

///|
fn Patch::name(self : Patch) -> String {
  self.table.faces[self.faces[0]].name
}

///|
fn Patch::surface(self : Patch) -> Analytic? {
  analytic_of(self.table.brep.faces[self.faces[0]].surface)
}

///|
fn Patch::same(self : Patch, other : Patch) -> Bool {
  self.body == other.body && self.faces[0] == other.faces[0]
}

///|
/// How far a point is from it.
fn Patch::distance(self : Patch, far : Array[Double]) -> Double {
  self.faces
  .iter()
  .fold(init=@double.infinity, (d, i) => {
    match far.get(i) {
      Some(x) => fmin(d, x)
      None => d
    }
  })
}

///|
/// The faces across its edges, each with the edge.
fn Patch::beside(self : Patch) -> Array[(Int32, Int32)] {
  let out = []
  for e, sides in self.table.sides {
    if sides.any(f => self.faces.contains(f)) {
      for f in sides {
        if !self.faces.contains(f) {
          out.push((f, e))
        }
      }
    }
  }
  out
}

///|
/// Which way a flat face faces: out of the material.
fn Patch::plane(self : Patch) -> (@values.Vec3, @values.Vec3)? {
  let face = self.faces[0]
  guard flat_side(self.table.brep.faces[face].surface) is Some((at, n)) else {
    return None
  }
  for shell in self.table.brep.shells {
    if shell is Faces(faces~, ..) {
      for used in faces {
        if used.face == face {
          return Some((at, if used.forward { n } else { -n }))
        }
      }
    }
  }
  Some((at, n))
}

///|
/// A flat face's middle, the way it faces and its area. A face with holes has the middle of its
/// outline: a hole cut into it, moved or suppressed leaves the joint where it is.
fn Patch::middle(
  self : Patch,
) -> (@values.Vec3, @values.Vec3, Double)? raise Failure {
  guard self.plane() is Some((_, n)) else { return None }
  let (area, centre) = @tess.face_centre(self.table.brep, self.faces[0]) catch {
    e => raise NotCovered("measuring a face (\{e.message()})")
  }
  Some((self.outline_centre(centre, n).unwrap_or(centre), n, area))
}

///|
/// The middle of the area the outer boundary of a flat face with holes encloses
/// (`outline_centre`).
fn Patch::outline_centre(
  self : Patch,
  centroid : @values.Vec3,
  n : @values.Vec3,
) -> @values.Vec3? {
  guard plane_from_normal(centroid, n) is Some(plane) else { return None }
  let loops : Array[Array[@values.Vec2]] = []
  let mut count = 0
  for l in self.table.brep.faces[self.faces[0]].loops {
    guard l is Edges(edges~) else { continue }
    count += 1
    let ring = []
    for used in edges {
      let edge = self.table.brep.edges[used.edge]
      let (t0, t1) = edge.interval
      let steps = if edge.parameters() is Line(..) { 1 } else { 16 }
      for k in 0..<steps {
        let part = k.to_double() / steps.to_double()
        let t = if used.forward {
          t0 + (t1 - t0) * part
        } else {
          t1 - (t1 - t0) * part
        }
        ring.push(plane.to_local(curve_point(edge, t)))
      }
    }
    if !ring.is_empty() {
      loops.push(ring)
    }
  }
  if count < 2 || loops.length() < 2 {
    return None
  }
  let mut best = 0.0
  let mut centre = @values.vec3_zero
  let q = fmax(fmax(self.table.size, 1.0e-9) * 1.0e-9, 1.0e-12)
  for ring in loops {
    let (area, middle) = ring_centre(ring)
    // Of loops as large the original takes the last.
    if area.abs() >= best {
      best = area.abs()
      centre = plane.to_world(middle)
    }
  }
  if best > q * q {
    Some(centre)
  } else {
    None
  }
}

///|
/// A polygon's area, signed, and the middle of it.
fn ring_centre(ring : Array[@values.Vec2]) -> (Double, @values.Vec2) {
  let zero = ring[0]
  let mut twice = 0.0
  let mut x = 0.0
  let mut y = 0.0
  for i in 0..<ring.length() {
    let a = ring[i] - zero
    let b = ring[(i + 1) % ring.length()] - zero
    let c = a.x * b.y - a.y * b.x
    twice += c
    x += (a.x + b.x) * c
    y += (a.y + b.y) * c
  }
  if twice == 0.0 {
    return (0.0, zero)
  }
  let k = 1.0 / (3.0 * twice)
  (0.5 * twice, { x: zero.x + x * k, y: zero.y + y * k, })
}

///|
fn gone_face(name : String) -> Failure {
  Invalid(
    "joint origin: the face `\{name}` no longer exists (edit the joint to pick again)",
  )
}

///|
/// The face called `name` on the component's bodies, nearest `pick` where several have it
/// (`named_face`).
fn Seats::named(
  self : Seats,
  component : UInt64,
  pick : @values.Vec3,
  name : String,
) -> Seat raise Failure {
  let bodies = self.bodies(component)
  let mut best : (Double, Seat)? = None
  let take = (seat : Seat, d : Double) => {
    if !(best is Some((other, _)) && other <= d) {
      best = Some((d, seat))
    }
  }
  let several = []
  for b in bodies {
    match self.finder.among([b], name, pick) {
      At(_, i) => {
        let patch = self.patch(b, i)
        let d = if bodies.length() == 1 {
          0.0
        } else {
          patch.distance(face_distances(patch.table.brep, pick))
        }
        take({ patch, pieces: [], }, d)
      }
      Several => several.push(b)
      Gone => ()
    }
  }
  if best is Some((_, seat)) {
    return seat
  }
  for b in several {
    if self.piece(b, name, pick) is Some((seat, d)) {
      take(seat, d)
    }
  }
  if best is Some((_, seat)) {
    return seat
  }
  match self.finder.locate(None, name, pick) {
    At(b, i) => {
      let body = self.run.bodies[b]
      if body.component != component &&
        object_in(self.run.document.root.get("links")).contains(
          "\{body.component}",
        ) {
        raise gone_face(name)
      }
      if body.differs() {
        raise NotCovered("a joint on `\{body.name}`, which isn't rebuilt yet,")
      }
      { patch: self.patch(b, i), pieces: [], }
    }
    _ => {
      if self.run.unsure || self.finder.unsure(name) {
        raise NotCovered("finding the face `\{elided(name)}` again")
      }
      raise gone_face(name)
    }
  }
}

///|
/// The piece of a face in pieces now that the point is on, else the nearest of them where all
/// are flat and in one plane (`split_face_piece_on`).
fn Seats::piece(
  self : Seats,
  body : Int32,
  name : String,
  p : @values.Vec3,
) -> (Seat, Double)? raise Failure {
  if name.contains("#") {
    return None
  }
  let table = self.finder.table(body)
  let pieces : Array[Patch] = []
  for i in 0..<table.faces.length() {
    if table.level(i, name) is Some(level) &&
      level.exactly() &&
      !pieces.any(q => q.faces.contains(i)) {
      pieces.push(self.patch(body, i))
    }
  }
  if pieces.length() < 2 {
    return None
  }
  let far = face_distances(table.brep, p)
  let on = pieces.filter(q => q.distance(far) <= on_reach(table.size))
  match on {
    [one] => return Some(({ patch: one, pieces, }, one.distance(far)))
    [_, _, ..] => return None
    [] => ()
  }
  guard pieces[0].plane() is Some(first) &&
    pieces.all(q => q.plane() is Some(own) && in_plane(first, own, table.size)) else {
    return None
  }
  let mut near = pieces[0]
  for q in pieces {
    if q.distance(far) < near.distance(far) {
      near = q
    }
  }
  Some(({ patch: near, pieces, }, near.distance(far)))
}

///|
/// Whether two planes are one, facing the same way, over a body of this size.
fn in_plane(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
  size : Double,
) -> Bool {
  a.1.dot(b.1) > 0.0 &&
  a.1.cross(b.1).len() * size <= 1.0e-6 &&
  (b.0 - a.0).dot(a.1).abs() <= 1.0e-6
}

///|
/// The middle of a named flat face and the way it faces: over all its pieces in the plane of the
/// one it was found on (`NamedFace::plane`).
fn Seat::middle(self : Seat) -> (@values.Vec3, @values.Vec3)? raise Failure {
  guard self.patch.middle() is Some((c, n, _)) else { return None }
  if self.pieces.length() > 1 && self.patch.plane() is Some(found) {
    let mut sum = @values.vec3_zero
    let mut whole = 0.0
    for q in self.pieces {
      if q.plane() is Some(own) &&
        (q.same(self.patch) || in_plane(found, own, q.table.size)) &&
        q.middle() is Some((c, _, area)) {
        sum = sum + c.scale(area)
        whole += area
      }
    }
    if whole > 0.0 && @values.is_finite(whole) {
      return Some((sum.scale(1.0 / whole), n))
    }
  }
  Some((c, n))
}

///|
/// The circle an edge runs round, by its middle and axis (`edge_circle` of `surface_kind.rs`).
fn EdgeTable::circle(
  self : EdgeTable,
  edge : Int32,
) -> (@values.Vec3, @values.Vec3)? {
  let edge = self.brep.edges[edge]
  if edge.curve is Line(..) {
    return None
  }
  let line = edge_circle(edge) catch {
    _ => return circle_through(edge, self.size)
  }
  Some((line.origin, line.dir))
}

///|
/// The circle through 25 points of a curve that isn't written as one (`circle_through`).
fn circle_through(
  edge : @brep.Edge,
  size : Double,
) -> (@values.Vec3, @values.Vec3)? {
  let tol = fmax(size * 1.0e-7, 1.0e-9) * 100.0
  let (t0, t1) = edge.interval
  let s = Array::makei(25, i => {
    curve_point(edge, t0 + (t1 - t0) * i.to_double() / 24.0)
  })
  let closed = (s[0] - s[24]).len() <= tol
  let (a, b, c) = if closed {
    (s[6], s[12], s[18])
  } else {
    (s[0], s[12], s[24])
  }
  let (u, v) = (b - a, c - a)
  let w = u.cross(v)
  if !(w.dot(w) > u.dot(u) * v.dot(v) * 1.0e-16) {
    return None
  }
  let centre = a +
    (v.scale(u.dot(u)) - u.scale(v.dot(v)))
    .cross(w)
    .scale(1.0 / (2.0 * w.dot(w)))
  guard @geom.directed_unit(w) is Some(axis) else { return None }
  let radius = (centre - a).len()
  if !(radius > tol && @values.is_finite(radius)) ||
    s.any(p => {
      ((p - centre).len() - radius).abs() > tol ||
      (p - centre).dot(axis).abs() > tol
    }) {
    return None
  }
  Some((centre, axis))
}

///|
/// The edges a face has, those between its halves too.
fn Patch::edges(self : Patch) -> Array[Int32] {
  let out = []
  for e, sides in self.table.sides {
    if sides.any(f => self.faces.contains(f)) {
      out.push(e)
    }
  }
  out
}

///|
/// The face as a round wall whose ends are circles: a cylinder, or a cone (`own_round`).
fn Patch::wall(self : Patch) -> RoundWall? {
  match self.surface() {
    Some(Round(at, axis, radius)) => {
      let mut start = @double.infinity
      let mut end = @double.neg_infinity
      for e in self.edges() {
        if self.table.circle(e) is Some((centre, dir)) &&
          axis.dot(dir).abs() > 1.0 - 1.0e-9 {
          let along = (centre - at).dot(axis)
          start = fmin(start, along)
          end = fmax(end, along)
        }
      }
      if end > start {
        Some({ at, axis, radius, start, end, half: None, })
      } else {
        None
      }
    }
    Some(Pointed(at, axis, half)) => {
      guard self.cone_wall(at, axis, half) is Some(wall) else { return None }
      if wall.ends(self.table.size).is_empty() {
        None
      } else {
        Some(wall)
      }
    }
    _ => None
  }
}

///|
/// A cone from its apex, and how far along it the face runs (`cone_face`).
fn Patch::cone_wall(
  self : Patch,
  apex : @values.Vec3,
  axis : @values.Vec3,
  half : Double,
) -> RoundWall? {
  if !(half > 1.0e-6 && half < @values.TAU / 4.0 - 1.0e-6) {
    return None
  }
  let cos = @det.cos(half)
  let tol = fmax(self.table.size * 1.0e-4, 1.0e-3)
  let mut start = @double.infinity
  let mut end = @double.neg_infinity
  let note = (s : Double) => {
    if @values.is_finite(s) {
      start = fmin(start, s)
      end = fmax(end, s)
    }
  }
  for e in self.edges() {
    let edge = self.table.brep.edges[e]
    if self.table.circle(e) is Some((centre, _)) {
      let s = (centre - apex).len()
      if (apex + axis.scale(s) - centre).len() <= tol {
        note(s)
        continue
      }
    }
    let (t0, t1) = edge.interval
    for k in 0..<=4 {
      let p = curve_point(edge, t0 + (t1 - t0) * (k.to_double() / 4.0))
      note((p - apex).len() * cos)
    }
  }
  for f in self.faces {
    for l in self.table.brep.faces[f].loops {
      match l {
        Vertex(vertex~) =>
          if self.table.brep.vertices.get(vertex) is Some(v) {
            note((v.point - apex).len() * cos)
          }
        Edges(edges~) =>
          for used in edges {
            for p in self.table.ends(used.edge) {
              note((p - apex).len() * cos)
            }
          }
      }
    }
  }
  if !(@values.is_finite(start) && @values.is_finite(end) && end > 1.0e-9) {
    return None
  }
  let radius = end * @det.tan(half)
  if @values.is_finite(radius) && radius > 1.0e-9 {
    Some({ at: apex, axis, radius, start, end, half: Some(half), })
  } else {
    None
  }
}

///|
/// The ends that are circles: a pointed cone has only its larger one (`valid_ends`).
fn RoundWall::ends(self : RoundWall, size : Double) -> Array[End] {
  guard self.half is Some(half) else {
    return [(self.start, -1.0), (self.end, 1.0)]
  }
  let tol = fmax(size * 1.0e-6, 1.0e-6)
  let tan = @det.tan(half)
  let out = []
  if self.start * tan > tol && (self.end - self.start).abs() > tol {
    out.push((self.start, -1.0))
  }
  if self.end * tan > tol {
    out.push((self.end, 1.0))
  }
  out
}

///|
fn RoundWall::point(self : RoundWall, along : Double) -> @values.Vec3 {
  self.at + self.axis.scale(along)
}

///|
fn RoundWall::at_end(self : RoundWall, end : End) -> RoundEnd {
  {
    centre: self.point(end.0),
    z: self.axis.scale(end.1),
    radius: match self.half {
      Some(half) => (end.0 * @det.tan(half)).abs()
      None => self.radius
    },
  }
}

///|
/// The end nearer the pick along the axis. As near to both, the start of the axis turned towards
/// +x, else +y, else +z (`end_by_pick`).
fn RoundWall::end_near(
  self : RoundWall,
  pick : @values.Vec3,
  size : Double,
) -> End {
  if self.half is Some(_) && self.ends(size) is [only] {
    return only
  }
  let s = (pick - self.at).dot(self.axis)
  let to_start = (s - self.start).abs()
  let to_end = (self.end - s).abs()
  let reversed = self.axis.x + self.axis.y * 1.0e-3 + self.axis.z * 1.0e-6 < 0.0
  if to_start < to_end || (to_start == to_end && !reversed) {
    (self.start, -1.0)
  } else {
    (self.end, 1.0)
  }
}

///|
/// The face across the rim at `at` (`rim_neighbour`).
fn Patch::across_rim(self : Patch, wall : RoundWall, at : Double) -> Int32? {
  let tolerance = fmax(self.table.size * 1.0e-9, 1.0e-9)
  for pair in self.beside() {
    if self.table.circle(pair.1) is Some((centre, _)) &&
      ((centre - wall.at).dot(wall.axis) - at).abs() <= tolerance {
      return Some(pair.0)
    }
  }
  None
}

///|
/// How well a saved name names a face, one told apart only by faces that have changed since
/// counted as a piece (`face_name_match`).
fn EdgeTable::match_of(self : EdgeTable, i : Int32, name : String) -> Level? {
  if name.has_prefix("?") {
    return None
  }
  match self.level(i, name) {
    Some(Stem) if self.face_resuffixed(name) == Some(self.faces[i].name) =>
      Some(Piece)
    level => level
  }
}

///|
/// The name of the one face a piece's name still means when some of the faces around it changed
/// (`unique_resuffixed_on_body`). Unlike `unique_resuffixed`, the halves of a round face are one.
fn EdgeTable::face_resuffixed(self : EdgeTable, name : String) -> String? {
  if !name.contains("#[") {
    return None
  }
  let stems = []
  for i in 0..<self.faces.length() {
    match self.level(i, name) {
      Some(level) if level.exactly() => return None
      Some(Stem) => stems.push(i)
      _ => ()
    }
  }
  let several = Set::from_iter(stems.iter().map(i => self.faces[i].name)).length() >
    1
  let mut found : (String, Int32, Int32)? = None
  for i in stems {
    if self.overlap(i, name, several) is Some((n, of)) && n > 0 {
      let own = self.faces[i].name
      if found is Some((other, _, _)) && other != own {
        return None
      }
      found = Some((own, n, of))
    }
  }
  match found {
    Some((own, n, of)) if n * 2 >= of => Some(own)
    _ => None
  }
}

///|
/// The end whose rim meets the face called `name` better than the other's does (`end_named`).
fn Patch::end_named(self : Patch, wall : RoundWall, name : String) -> End? {
  let how = (at : Double) => {
    match self.across_rim(wall, at) {
      Some(f) => self.table.match_of(f, name)
      None => None
    }
  }
  match wall.ends(self.table.size) {
    [only] => if how(only.0) is Some(_) { Some(only) } else { None }
    [start, end] => better(start, how(start.0), end, how(end.0))
    _ => None
  }
}

///|
fn better(start : End, s : Level?, end : End, e : Level?) -> End? {
  match (s, e) {
    (Some(s), Some(e)) if s == e => None
    (Some(s), Some(e)) => Some(if s > e { start } else { end })
    (Some(_), None) => Some(start)
    (None, Some(_)) => Some(end)
    (None, None) => None
  }
}

///|
/// The end of the wall that meets the face called `name`, or did before a chamfer or a fillet
/// was put on its rim (`end_by_name`).
fn Patch::end_by_name(
  self : Patch,
  wall : RoundWall,
  name : String,
) -> End? raise Failure {
  if self.end_named(wall, name) is Some(end) {
    return Some(end)
  }
  if wall.half is Some(_) {
    return None
  }
  let find = (end : End) => {
    let mut best : (Level, Double)? = None
    for pair in self.past_bevels(wall, end) {
      if self.table.match_of(pair.0, name) is Some(level) &&
        !(best is Some((other, _)) && other >= level) {
        best = Some((level, pair.1))
      }
    }
    best
  }
  let (s, e) = (find((wall.start, -1.0)), find((wall.end, 1.0)))
  let at = (x : (Level, Double)?) => {
    match x {
      Some((_, t)) => t
      None => 0.0
    }
  }
  better((at(s), -1.0), s.map(x => x.0), (at(e), 1.0), e.map(x => x.0))
}

///|
/// Whether a face is a chamfer, a countersink or a fillet about the wall's axis.
fn EdgeTable::bevels(
  self : EdgeTable,
  face : Int32,
  wall : RoundWall,
) -> Bool raise Failure {
  let about = (at : @values.Vec3, axis : @values.Vec3) => {
    let d = at - wall.at
    ((axis - wall.axis).len() <= 1.0e-3 || (axis + wall.axis).len() <= 1.0e-3) &&
    (d - wall.axis.scale(d.dot(wall.axis))).len() <= self.near()
  }
  let turns = () => {
    let own : Patch = { body: 0, table: self, faces: [face], }
    own
    .edges()
    .any(e => self.circle(e) is Some((centre, axis)) && about(centre, axis))
  }
  match self.brep.faces[face].surface {
    // A ball rolled round an axis touches along circles about it: a torus.
    Blend(definition~) =>
      definition is { "exact_round": { "class": "Circle", .. }, .. } && turns()
    Spline(..) | RationalSpline(..) => {
      if turns() {
        raise NotCovered("a joint on a rim beside a free-form face")
      }
      false
    }
    surface =>
      match analytic_of(surface) {
        Some(Pointed(at, axis, _)) => about(at, axis)
        // A turned barrel's side is no fillet.
        Some(Ring(at, axis, major, _)) => major >= 0.0 && about(at, axis)
        _ => false
      }
  }
}

///|
/// How near two places along an axis are the same.
fn EdgeTable::near(self : EdgeTable) -> Double {
  fmax(self.size * 1.0e-5, 1.0e-3)
}

///|
/// The faces past one or two bevels at an end of a wall, each with the place where the wall's
/// axis meets it (`bevel_end_faces`).
fn Patch::past_bevels(
  self : Patch,
  wall : RoundWall,
  end : End,
) -> Array[(Int32, Double)] raise Failure {
  let table = self.table
  let at_point = wall.point(end.0)
  let mut frontier = []
  for pair in self.beside() {
    if table.bevels(pair.0, wall) &&
      table.circle(pair.1) is Some((centre, _)) &&
      (centre - at_point).len() <= table.near() &&
      !frontier.contains(pair.0) {
      frontier.push(pair.0)
    }
  }
  if frontier.is_empty() &&
    self.across_rim(wall, end.0) is Some(other) &&
    table.bevels(other, wall) {
    frontier.push(other)
  }
  let seen = [..self.faces, ..frontier]
  let out : Array[(Int32, Double)] = []
  for _ in 0..<2 {
    let next = []
    for bevel in frontier {
      let own : Patch = { body: self.body, table, faces: [bevel], }
      for pair in own.beside() {
        let adj = pair.0
        if seen.contains(adj) {
          continue
        }
        if table.bevels(adj, wall) {
          seen.push(adj)
          next.push(adj)
        } else if !out.any(o => o.0 == adj) &&
          own.meets(wall, end, adj) is Some(t) {
          out.push((adj, t))
        }
      }
    }
    if next.is_empty() {
      break
    }
    frontier = next
  }
  out
}

///|
/// Where the wall's axis meets the face `adj` across this bevel, outward from the end
/// (`axial_at_end_face`).
fn Patch::meets(
  self : Patch,
  wall : RoundWall,
  end : End,
  adj : Int32,
) -> Double? {
  let table = self.table
  let tol = table.near()
  let from = wall.point(end.0)
  let out = wall.axis.scale(end.1)
  for pair in self.beside() {
    if pair.0 == adj &&
      table.circle(pair.1) is Some((centre, axis)) &&
      ((axis - wall.axis).len() <= 1.0e-3 || (axis + wall.axis).len() <= 1.0e-3) {
      let shift = (centre - from).len()
      if (from + out.scale(shift) - centre).len() <= tol {
        return Some(end.0 + end.1 * shift)
      }
    }
  }
  guard flat_side(table.brep.faces[adj].surface) is Some((point, n)) else {
    return None
  }
  let height = (p : @values.Vec3) => (p - point).dot(n)
  let s0 = height(from).abs()
  if s0 <= tol {
    return Some(end.0)
  }
  let s1 = height(from + out).abs()
  let rate = if height(from) * height(from + out) > 0.0 {
    s0 - s1
  } else {
    s0 + s1
  }
  if rate <= 1.0e-6 {
    return None
  }
  let shift = s0 / rate
  if shift >= -tol &&
    shift <= table.size &&
    height(from + out.scale(shift)).abs() <= tol {
    Some(end.0 + end.1 * shift)
  } else {
    None
  }
}

///|
/// The round end an origin on the face called `face` takes: where its rim meets the face called
/// `end`, else the one nearer the pick (`round_of`, `named_round`).
fn Seats::round_end(
  self : Seats,
  component : UInt64,
  pick : @values.Vec3,
  face : String?,
  end : String?,
) -> RoundEnd raise Failure {
  let mut pick = pick
  if face is Some(name) {
    let patch = self.named(component, pick, name).patch
    match patch.wall() {
      Some(wall) => {
        let by_name = match end {
          // Up to version 21 another face may have had this name: the pick tells.
          Some(name) if patch.table.faces.any(face => face.was(name)) => {
            let near = wall.end_near(pick, patch.table.size)
            guard ((pick - wall.at).dot(wall.axis) - near.0).abs() <=
              on_reach(patch.table.size) else {
              raise NotCovered("finding the face `\{elided(name)}` again")
            }
            Some(near)
          }
          Some(name) => patch.end_by_name(wall, name)
          None => None
        }
        return wall.at_end(
          by_name.unwrap_or(wall.end_near(pick, patch.table.size)),
        )
      }
      None =>
        if patch.surface() is Some(Round(_, _, _)) {
          raise NotCovered("a joint at the slanted end of a round face")
        }
    }
    // Another face, as the flat one inside a rim: the round one beside its nearest point.
    pick = patch.nearest_point(pick)
  }
  // The cylinder at the pick (`cylinder_face_at`), of the bodies' the one it is least off.
  let mut found : (Double, RoundWall)? = None
  for b in self.bodies(component) {
    let table = self.finder.table(b)
    let far = face_distances(table.brep, pick)
    let nearest = far.iter().fold(init=@double.infinity, (a, d) => fmin(a, d))
    if nearest > table.size * 0.05 {
      continue
    }
    let near = on_reach(table.size)
    let eps = fmax(table.size * 1.0e-12, 1.0e-12)
    let mut best : (Double, RoundWall?)? = None
    for q in self.patches(b) {
      let d = q.distance(far)
      if d > nearest + near {
        continue
      }
      let wall = match (q.surface(), q.wall()) {
        (Some(Round(_, _, _)), None) =>
          raise NotCovered("a joint at the slanted end of a round face")
        (Some(Round(_, _, _)), wall) => wall
        _ => None
      }
      let off = match wall {
        Some(wall) => fmin(d, wall.off(pick))
        None => q.exact_distance(pick, d)
      }
      let better = match best {
        None => true
        Some((least, one)) =>
          off < least - eps ||
          ((off - least).abs() <= eps && one is None && wall is Some(_))
      }
      if better {
        best = Some((off, wall))
      }
    }
    if best is Some((_, Some(wall))) {
      let d = pick - wall.at
      let off = ((d - wall.axis.scale(d.dot(wall.axis))).len() - wall.radius).abs()
      if !(found is Some((least, _)) && least <= off) {
        found = Some((off, wall))
      }
    }
  }
  if found is Some((_, wall)) {
    let s = (pick - wall.at).dot(wall.axis)
    return wall.at_end(
      if (s - wall.start).abs() <= (wall.end - s).abs() {
        (wall.start, -1.0)
      } else {
        (wall.end, 1.0)
      },
    )
  }
  if self.cone_end(component, pick) is Some(end) {
    return end
  }
  raise Invalid("joint origin: no cylindrical face there")
}

///|
/// The rim nearest the pick of the cone it is on (`cone_round_at`).
fn Seats::cone_end(
  self : Seats,
  component : UInt64,
  pick : @values.Vec3,
) -> RoundEnd? raise Failure {
  let mut best : (Double, RoundEnd)? = None
  for b in self.bodies(component) {
    let size = self.finder.table(b).size
    for q in self.patches(b) {
      guard q.surface() is Some(Pointed(_, _, _)) &&
        q.wall() is Some({ half: Some(half), .. } as wall) else {
        continue
      }
      let (cos, sin) = (@det.cos(half), @det.sin(half))
      let w = pick - wall.at
      let out = w - wall.axis.scale(w.dot(wall.axis))
      if !(out.len() > 1.0e-12) {
        continue
      }
      let line = wall.axis.scale(cos) + out.scale(sin / out.len())
      let on = wall.at + line.scale(fmax(w.dot(line), 0.0))
      let along = gap(on, wall.at) * cos
      let off = if along >= wall.start && along <= wall.end {
        gap(on, pick)
      } else {
        let kept = fmin(fmax(along, wall.start), wall.end)
        gap(
          if along > 1.0e-12 {
            wall.at + (on - wall.at).scale(kept / along)
          } else {
            wall.point(kept)
          },
          pick,
        )
      }
      if off <= on_reach(size) && !(best is Some((least, _)) && least <= off) {
        let mut near : (Double, End)? = None
        for end in wall.ends(size) {
          let d = (along - end.0).abs()
          if !(near is Some((least, _)) && least <= d) {
            near = Some((d, end))
          }
        }
        if near is Some((_, end)) {
          best = Some((off, wall.at_end(end)))
        }
      }
    }
  }
  best.map(b => b.1)
}

///|
/// How far a point is from a cylinder between its ends (`off_cylinder_face`).
fn RoundWall::off(self : RoundWall, p : @values.Vec3) -> Double {
  let d = p - self.at
  let along = d.dot(self.axis)
  let radial = ((d - self.axis.scale(along)).len() - self.radius).abs()
  radial + fmax(fmax(self.start - along, along - self.end), 0.0)
}

///|
/// The point of the face nearest `p`: `p` itself where it is on the face, else its foot on a flat
/// one, or on a straight or round edge of it.
fn Patch::nearest_point(
  self : Patch,
  p : @values.Vec3,
) -> @values.Vec3 raise Failure {
  let far = self.distance(face_distances(self.table.brep, p))
  let tol = fmax(self.table.size * 1.0e-9, 1.0e-9)
  if far <= tol {
    return p
  }
  for q in self.feet(p) {
    if (gap(q, p) - far).abs() <= tol {
      return q
    }
  }
  raise NotCovered("a joint on a round end whose face has moved away")
}

///|
/// The distance to a flat face, measured `d` on its mesh, whose rims stand a little inside
/// the round edges: that of the foot it was measured to.
fn Patch::exact_distance(self : Patch, p : @values.Vec3, d : Double) -> Double {
  if self.plane() is None {
    return d
  }
  let mut best = (self.table.size * 2.0e-3, d)
  for q in self.feet(p) {
    let off = gap(q, p)
    if (off - d).abs() < best.0 {
      best = ((off - d).abs(), off)
    }
  }
  best.1
}

///|
/// The feet of a point on the plane of a flat face and on its straight and round edges.
fn Patch::feet(self : Patch, p : @values.Vec3) -> Array[@values.Vec3] {
  let tol = fmax(self.table.size * 1.0e-9, 1.0e-9)
  let tries = []
  if self.plane() is Some((at, normal)) {
    tries.push(p - normal.scale((p - at).dot(normal)))
  }
  for e in self.edges() {
    match self.table.brep.edges[e].curve {
      Line(start~, end~) => {
        let d = end - start
        let t = fmin(fmax((p - start).dot(d) / d.dot(d), 0.0), 1.0)
        tries.push(start + d.scale(t))
      }
      Circle(frame~, radius~) => {
        let n = frame.x_axis.cross(frame.y_axis)
        let w = p - frame.origin
        let out = w - n.scale(w.dot(n))
        if out.len() > tol {
          tries.push(frame.origin + out.scale(radius / out.len()))
        }
      }
      _ => ()
    }
  }
  tries
}

///|
/// The middle of the flat face nearest the pick, and the way it faces (`nearest_plane`).
fn Seats::nearest_plane(
  self : Seats,
  component : UInt64,
  pick : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  let mut best : (Double, Patch, @values.Vec3)? = None
  for b in self.bodies(component) {
    let table = self.finder.table(b)
    for i in 0..<table.faces.length() {
      let patch : Patch = { body: b, table, faces: [i], }
      guard patch.plane() is Some((_, n)) else { continue }
      let (_, c) = @tess.face_centre(table.brep, i) catch {
        e => raise NotCovered("measuring a face (\{e.message()})")
      }
      let d = (pick - c).dot(n).abs() + 1.0e-3 * (pick - c).len()
      if !(best is Some((other, _, _)) && other <= d) {
        best = Some((d, patch, n))
      }
    }
  }
  guard best is Some((_, patch, _)) && patch.middle() is Some((c, n, _)) else {
    raise Invalid("joint origin: no planar face there")
  }
  (c, n)
}

///|
/// The name of the face at the pick; `round` prefers a wall where faces meet at a rim
/// (`face_name_at`).
fn Seats::face_at(
  self : Seats,
  component : UInt64,
  pick : @values.Vec3,
  round : Bool,
) -> Patch? raise Failure {
  let mut best : (Double, Patch)? = None
  for b in self.bodies(component) {
    let table = self.finder.table(b)
    let far = face_distances(table.brep, pick)
    let tol = on_reach(table.size)
    let near = far.iter().fold(init=@double.infinity, (a, d) => fmin(a, d))
    if near > tol * 5.0 {
      continue
    }
    for q in self.patches(b) {
      let d = q.distance(far)
      if d <= tol * 5.0 && d <= near + tol {
        let wall = q.surface() is Some(Round(_, _, _) | Pointed(_, _, _))
        let score = d - (if round && wall { tol } else { 0.0 })
        if !(best is Some((other, _)) && other <= score) {
          best = Some((score, q))
        }
      }
    }
  }
  best.map(x => x.1)
}

///|
/// The round ends centred at a point, best first (`round_ends_at`): each a face's name, and that
/// of the face it ends on.
fn Seats::ends_at(
  self : Seats,
  component : UInt64,
  centre : @values.Vec3,
  axis : @values.Vec3?,
) -> Array[(String, String?)] raise Failure {
  let found : Array[(Int32, Double, Bool, Bool, (String, String?))] = []
  for b in self.bodies(component) {
    let table = self.finder.table(b)
    let tol = on_reach(table.size)
    for q in self.patches(b) {
      guard q.wall() is Some(wall) else { continue }
      let along = (centre - wall.at).dot(wall.axis)
      let radial = (centre - wall.point(along)).len()
      if !(radial <= tol) {
        continue
      }
      let cone = wall.half is Some(_)
      for end in wall.ends(table.size) {
        let tier = match axis {
          None => 0
          Some(want) => {
            let cos = wall.axis.scale(end.1).dot(want) / want.len()
            if cos > 1.0 - 1.0e-9 {
              0
            } else if cos < -(1.0 - 1.0e-9) {
              1
            } else {
              2
            }
          }
        }
        let off = radial + (along - end.0).abs()
        if off <= tol {
          let on = q.across_rim(wall, end.0).map(f => table.faces[f].name)
          found.push((tier, off, false, cone, (q.name(), on)))
        }
        if !cone {
          for pair in q.past_bevels(wall, end) {
            let off = radial + (along - pair.1).abs()
            if off <= tol {
              found.push(
                (
                  tier,
                  off,
                  true,
                  false,
                  (q.name(), Some(table.faces[pair.0].name)),
                ),
              )
            }
          }
        }
      }
    }
  }
  let least = [@double.infinity, @double.infinity, @double.infinity]
  for x in found {
    least[x.0] = fmin(least[x.0], x.1)
  }
  let key = (x : (Int32, Double, Bool, Bool, (String, String?))) => {
    let close = x.1 <= least[x.0] + 1.0e-9
    let bit = (on : Bool, n : Int32) => if on { n } else { 0 }
    x.0 * 8 + bit(!close, 4) + bit(close && x.2, 2) + bit(close && x.3, 1)
  }
  let order = Array::makei(found.length(), i => i)
  order.sort_by((i, k) => {
    let (a, b) = (found[i], found[k])
    let by = key(a).compare(key(b))
    if by != 0 {
      return by
    }
    let by = a.1.compare(b.1)
    if by != 0 {
      by
    } else {
      i.compare(k)
    }
  })
  order.map(i => found[i].4)
}
