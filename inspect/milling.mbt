// Ported from crates/feature-fabrication/src/machinability.rs: what a milling cutter can and can't
// do to a body, from its exact faces and edges: the inside corners a round cutter leaves, the
// faces it reaches from no setup, walls too thin to hold and gaps too narrow to enter. A setup is
// the way to the side the cutter comes from.
//
// A face is reached from a setup when no part of it turns away from the cutter and a line from
// inside it that way meets nothing. Only planes and cylinders are judged for it. Such a line
// isn't tried against tubes and splines: where one may be in the way nothing is proven.

///|
/// The most faces of a body that is read, setups, and faces × faces × setups lines are sent for.
const MOST_MILLED_FACES : Int32 = 20000

///|
const MOST_SETUPS : Int32 = 64

///|
const MOST_SHADOW_WORK : Int64 = 2000000L

///|
/// The most pairs of flat faces compared, and places tried on them.
const MOST_WALL_PAIRS : Int64 = 100000000L

///|
const MOST_WALL_PLACES : Int32 = 400000

///|
/// Two directions this close are one, either way round.
const ALONG_SETUP : Double = 1.0 - 1.0e-9

///|
/// Nearer than this, in mm, is one level; and as far as a place may be off a face it is on.
const LEVEL : Double = 1.0e-6

///|
/// How far off a face a line from it starts.
const LINE_OFF : Double = 1.0e-3

///|
/// Flat faces at a smaller angle, by the product of their normals, are one surface.
const CREASE : Double = 1.0e-3

///|
/// Places tried along each side of what two walls share.
const WALL_GRID : Int32 = 5

///|
/// An inside corner of some radius along a setup.
pub struct MilledRound {
  face : Int32
  radius : Double
  /// The first setup its axis runs along, by number.
  setup : Int32
  depth : Double
  at : @values.Vec3
}

///|
/// An inside corner without a radius along a setup, between two flat faces.
pub struct SharpCorner {
  edge : Int32
  faces : (Int32, Int32)
  setup : Int32
  length : Double
  at : @values.Vec3
}

///|
/// Two flat faces with material between them, or air.
pub struct WallPair {
  faces : (Int32, Int32)
  apart : Double
  /// The first setup a cutter gets between them from; none for a wall.
  setup : Int32?
  at : @values.Vec3
}

///|
/// What a cutter finds on one body, by the numbers of its faces and edges.
pub struct Milling {
  /// The setups as unit vectors.
  setups : Array[@values.Vec3]
  /// Whether it is known what is in the way of what.
  shadows : Bool
  walls_checked : Bool
  gaps_checked : Bool
  rounds : Array[MilledRound]
  corners : Array[SharpCorner]
  /// The faces reached from no setup, each with a point of its outline.
  undercuts : Array[(Int32, @values.Vec3)]
  /// The faces that aren't judged, with the kind of surface.
  unjudged : Array[(Int32, String, @values.Vec3?)]
  walls : Array[WallPair]
  gaps : Array[WallPair]
}

///|
/// How a face turns: a flat one, or a cylinder with the material inside (1) or outside (-1).
priv enum Facing {
  Level(@values.Vec3)
  Round(@values.Vec3, @values.Vec3, Double, Double)
}

///|
priv struct Mill {
  body : @brep.Brep
  setups : Array[@values.Vec3]
  /// Whether the body uses each face along the normal of its surface; none where unknown.
  forward : Array[Bool?]
  /// The surfaces a line is tried against, by their own names.
  labels : Array[Surf?]
  /// Points along each edge, and each face's outline.
  samples : Array[Array[@values.Vec3]]
  outlines : Array[Array[@values.Vec3]]
  kits : Map[Int32, FaceKit?]
  /// Places all over the net of a face.
  wide : Map[Int32, Array[((Double, Double), @values.Vec3)]]
  mut failed : Bool
}

///|
/// The inside corners, undercuts, walls thinner than `least_wall` and gaps up to `most_gap` of a
/// body, by these setups.
pub fn milling(
  body : @brep.Brep,
  setups : Array[@values.Vec3],
  least_wall~ : Double,
  most_gap~ : Double,
) -> Milling raise Refused {
  if setups.is_empty() || setups.length() > MOST_SETUPS {
    raise Refused("Give 1 to \{MOST_SETUPS} setups.")
  }
  let setups = setups.map(s => {
    guard s.is_finite() && s.normalized() is Some(s) && s.is_finite() else {
      raise Refused("A setup needs a direction.")
    }
    s
  })
  if !(least_wall >= 0.0 && least_wall <= 1.0e6) ||
    !(most_gap >= 0.0 && most_gap <= 2.0e6) {
    raise Refused("A wall and a gap must be from 0 to 1000000 mm.")
  }
  if body.faces.length() > MOST_MILLED_FACES {
    raise Refused("The body has more than \{MOST_MILLED_FACES} faces.")
  }
  let mill = Mill::of(body, setups)
  let n = body.faces.length().to_int64()
  let shadows = n * n * setups.length().to_int64() <= MOST_SHADOW_WORK
  let reach = mill.reach(shadows)
  let slabs = mill.slabs()
  let (walls, walls_checked) = mill.thin(slabs, least_wall)
  let (gaps, gaps_checked) = mill.gaps(slabs, reach, most_gap)
  let undercuts = []
  let unjudged = []
  for f, row in reach {
    let at = middle_of(mill.outlines[f])
    match (row, at) {
      (Some(row), Some(at)) =>
        if !row.iter().any(x => x.0) {
          undercuts.push((f, at))
        }
      (None, _) => unjudged.push((f, surface_kind(body.faces[f].surface), at))
      _ => ()
    }
  }
  {
    setups,
    shadows: shadows && !mill.failed,
    walls_checked,
    gaps_checked,
    rounds: mill.rounds(reach),
    corners: mill.corners(reach),
    undercuts,
    unjudged,
    walls,
    gaps,
  }
}

///|
fn surface_kind(surface : @brep.Surface) -> String {
  match surface {
    Plane(..) | PlaneThrough(..) => "plane"
    Cylinder(..) => "cylinder"
    Cone(..) => "cone"
    Sphere(..) | BallPatch(..) => "sphere"
    Torus(..) => "torus"
    Spline(..) | RationalSpline(..) => "spline"
    PlacedRevolution(..) => "revolution"
    Blend(..) => "blend"
    Sweep(..) => "sweep"
  }
}

///|
fn Mill::of(body : @brep.Brep, setups : Array[@values.Vec3]) -> Mill {
  let labels = body.faces.map(face => {
    match face.surface {
      BallPatch(center~, radius~) =>
        Some(
          Turned(
            o=center,
            x=@values.vec3_x,
            y=@values.vec3_y,
            z=@values.vec3_z,
            outline=Round(out=0.0, radius~, from=0.0),
          ),
        )
      Torus(..) | Spline(..) | RationalSpline(..) => None
      surface => Some(Surf::from(surface)) catch { _ => None }
    }
  })
  let samples = body.edges.map(points_along)
  let outlines = body.faces.map(face => {
    let out = []
    for l in face.loops {
      match l {
        Edges(edges~) =>
          for used in edges {
            if samples.get(used.edge) is Some(points) {
              out.append(points)
            }
          }
        Vertex(vertex~) =>
          if body.vertices.get(vertex) is Some(v) && v.point.is_finite() {
            out.push(v.point)
          }
      }
    }
    out
  })
  let forward = out_of_material(body, labels)
  {
    body,
    setups,
    forward,
    labels,
    samples,
    outlines,
    kits: Map([]),
    wide: Map([]),
    failed: false,
  }
}

///|
/// For each face whether the normal of the surface it is named by, not of the NURBS form it may
/// be written on, points out of the material; none where that can't be told.
pub fn outward_faces(body : @brep.Brep) -> Array[Bool?] {
  out_of_material(
    body,
    body.faces.map(face => {
      if face.nurbs is None {
        None
      } else {
        Some(Surf::from(face.surface)) catch {
          _ => None
        }
      }
    }),
  )
}

///|
/// `labels` are the surfaces the faces are named by, needed where a face has a NURBS form.
fn out_of_material(body : @brep.Brep, labels : Array[Surf?]) -> Array[Bool?] {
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
  for i, face in body.faces {
    if forward[i] is Some(way) && face.nurbs is Some(_) {
      forward[i] = labels[i]
        .bind(label => against(face, label))
        .map(turned => way != turned)
    }
  }
  forward
}

///|
/// Whether the surface a face is written by turns the other way than the one it is named by.
fn against(face : @brep.Face, label : Surf) -> Bool? {
  let written = Surf::of(face) catch { _ => return None }
  let ((u0, u1), (v0, v1)) = face.domain
  for at in [0.5, 0.31, 0.73] {
    if written.partials(u0 + (u1 - u0) * at, v0 + (v1 - v0) * at, 1) is Some(d) &&
      label.nearest(d[0][0], (0.0, 0.0)) is Some(uv) &&
      label.partials(uv.0, uv.1, 1) is Some(e) &&
      d[1][0].cross(d[0][1]).normalized() is Some(a) &&
      e[1][0].cross(e[0][1]).normalized() is Some(b) {
      return Some(a.dot(b) < 0.0)
    }
  }
  None
}

///|
/// Points along an edge within a thousandth of a millimetre of it.
fn points_along(edge : @brep.Edge) -> Array[@values.Vec3] {
  let curve = edge.parameters()
  let at = (t : Double) => {
    match (curve_jet(curve, t) catch { _ => None }) {
      Some((p, d, _)) if p.is_finite() => Some((p, d))
      _ => None
    }
  }
  let (t0, t1) = edge.interval
  guard at(t0) is Some((p0, d0)) && at(t1) is Some((p1, d1)) else { return [] }
  if curve is Line(..) {
    return [p0, p1]
  }
  let out = [p0]
  let turn = @det.cos(TAU / 20.0)
  let work = [(t0, p0, d0, t1, p1, d1, 0)]
  while work.pop() is Some((a, pa, da, b, pb, db, depth)) {
    let m = 0.5 * (a + b)
    guard at(m) is Some((pm, dm)) else { return [] }
    let chord = pb - pa
    let off = if chord.len() > 0.0 {
      (pm - pa).cross(chord).len() / chord.len()
    } else {
      (pm - pa).len()
    }
    let bent = match (da.normalized(), db.normalized()) {
      (Some(x), Some(y)) => x.dot(y) < turn
      _ => true
    }
    if (off > 1.0e-3 || bent || (depth == 0 && chord.len() <= 1.0e-3)) &&
      depth < 16 &&
      out.length() + work.length() < 4096 {
      work.push((m, pm, dm, b, pb, db, depth + 1))
      work.push((a, pa, da, m, pm, dm, depth + 1))
    } else {
      out.push(pb)
    }
  }
  out
}

///|
/// Whether a curve runs along one line.
fn is_straight(curve : @brep.Curve) -> Bool {
  let along = (points : Array[@values.Vec3]) => {
    let far = points.fold(init=points[0], (far, p) => {
      if (p - points[0]).len() > (far - points[0]).len() {
        p
      } else {
        far
      }
    })
    match (far - points[0]).normalized() {
      Some(way) =>
        points.iter().all(p => (p - points[0]).cross(way).len() <= 1.0e-9)
      None => false
    }
  }
  match curve {
    Line(..) => true
    Spline(points~, ..) => !points.is_empty() && along(points)
    RationalSpline(homogeneous~, ..) =>
      !homogeneous.is_empty() &&
      homogeneous.iter().all(h => h.w > 0.0) &&
      along(homogeneous.map(h => h.xyz().scale(1.0 / h.w)))
    _ => false
  }
}

///|
fn mean_of(points : Array[@values.Vec3]) -> @values.Vec3? {
  if points.is_empty() {
    return None
  }
  let sum = points.fold(init=@values.vec3_zero, (a, b) => a + b)
  Some(sum.scale(1.0 / points.length().to_double()))
}

///|
/// The one of the points nearest the middle of them all.
fn middle_of(points : Array[@values.Vec3]) -> @values.Vec3? {
  guard mean_of(points) is Some(mean) else { return None }
  let mut best = points[0]
  for p in points {
    if (p - mean).len() < (best - mean).len() {
      best = p
    }
  }
  Some(best)
}

///|
fn Mill::facing(self : Mill, f : Int32) -> Facing? {
  guard self.forward[f] is Some(forward) && self.labels[f] is Some(label) else {
    return None
  }
  let side = if forward { 1.0 } else { -1.0 }
  match label {
    Flat(_, x, y) =>
      x.cross(y).normalized().map(n => Facing::Level(n.scale(side)))
    Turned(o~, z~, outline=Straight(at~, slope=0.0), ..) if self.body.faces[f].surface
      is Cylinder(..) &&
      at.is_finite() &&
      at > 0.0 &&
      o.is_finite() => z.normalized().map(z => Facing::Round(o, z, at, side))
    _ => None
  }
}

///|
/// The normal out of the material at a point of the face.
fn Facing::normal(self : Facing, p : @values.Vec3) -> @values.Vec3? {
  match self {
    Level(n) => Some(n)
    Round(o, z, _, side) => {
      let from = p - o
      (from - z.scale(from.dot(z))).normalized().map(n => n.scale(side))
    }
  }
}

///|
/// Whether a point of the face's surface lies on the face; none where that can't be told.
fn Mill::holds(self : Mill, f : Int32, p : @values.Vec3) -> Bool? {
  let face = self.body.faces[f]
  guard self.kits.get_or_init(f, () => FaceKit::of(self.body, f)) is Some(kit) else {
    return None
  }
  let from = (seeds : Array[((Double, Double), @values.Vec3)]) => {
    let mut best = seeds[0]
    for s in seeds {
      if (s.1 - p).len() < (best.1 - p).len() {
        best = s
      }
    }
    if kit.surf.nearest(p, best.0) is Some(uv) &&
      kit.surf.partials(uv.0, uv.1, 0) is Some(d) &&
      (d[0][0] - p).len() <= LEVEL {
      Some(uv)
    } else {
      None
    }
  }
  let found = match from(kit.seeds) {
    Some(uv) => uv
    None => {
      guard kit.surf is Net(net) else { return Some(false) }
      if net_box(face.parameters()) is Some(box) &&
        box.grown(LEVEL + 1.0e-8 * (box.hi - box.lo).len()).away(p) > 0.0 {
        return Some(false)
      }
      // The net may go on past the face: look from all over it. A search that finds nothing
      // still proves nothing.
      let seeds = self.wide.get_or_init(f, () => net.places())
      guard !seeds.is_empty() && from(seeds) is Some(uv) else { return None }
      uv
    }
  }
  if !face.loops.iter().any(l => l is Edges(_)) {
    return if face.surface is (Sphere(..) | Torus(..)) {
      Some(true)
    } else {
      None
    }
  }
  Some(!(kit.standing(found) is Beyond))
}

///|
/// Places spread over the whole net.
fn Net::places(self : Net) -> Array[((Double, Double), @values.Vec3)] {
  let out = []
  let ((u0, u1), (v0, v1)) = (self.range(0), self.range(1))
  for i in 0..<24 {
    for j in 0..<12 {
      let u = u0 + (u1 - u0) * ((i.to_double() + 0.5) / 24.0)
      let v = v0 + (v1 - v0) * ((j.to_double() + 0.5) / 12.0)
      if Net(self).partials(u, v, 0) is Some(d) {
        out.push(((u, v), d[0][0]))
      }
    }
  }
  out
}

///|
/// A box the whole surface lies in, for a tube or a spline.
fn net_box(surface : @brep.Surface) -> Box3? {
  let mut box = no_box
  let add = (p : @values.Vec3) => box = box.join(p, p)
  match surface {
    Torus(frame~, major_radius~, minor_radius~, ..) => {
      let far = major_radius.abs() + minor_radius.abs()
      box = box.join(frame.origin, frame.origin).grown(far)
    }
    Spline(points~, ..) => points.each(row => row.each(add))
    RationalSpline(homogeneous~, ..) => {
      if homogeneous.iter().any(row => row.iter().any(h => !(h.w > 0.0))) {
        return None
      }
      homogeneous.each(row => row.each(h => add(h.xyz().scale(1.0 / h.w))))
    }
    _ => return None
  }
  if box.lo.is_finite() && box.hi.is_finite() {
    Some(box)
  } else {
    None
  }
}

///|
/// How far along the line the plane or round surface is met, its touching places too; none of
/// a tube or spline.
fn Surf::struck(
  self : Surf,
  o : @values.Vec3,
  d : @values.Vec3,
) -> Array[Double]? {
  let roots = (a : Double, b : Double, c : Double) => {
    if a.abs() <= 1.0e-300 {
      return if b.abs() > 1.0e-300 { [-c / b] } else { [] }
    }
    let within = b * b - 4.0 * a * c
    if !(within >= 0.0) {
      return []
    }
    let q = -0.5 * (b + (if b >= 0.0 { within.sqrt() } else { -within.sqrt() }))
    if q.abs() > 1.0e-300 {
      [q / a, c / q]
    } else {
      [q / a]
    }
  }
  match self {
    Flat(p, x, y) => {
      let n = x.cross(y)
      let by = n.dot(d)
      if by.abs() <= 1.0e-15 * n.len() {
        Some([])
      } else {
        Some([(p - o).dot(n) / by])
      }
    }
    Turned(o=from, z~, outline=Straight(at~, slope~), ..) => {
      let w = o - from
      let (h, dh) = (w.dot(z), d.dot(z))
      let (across, way) = (w - z.scale(h), d - z.scale(dh))
      let (r, dr) = (at + h * slope, dh * slope)
      Some(
        roots(
          way.dot(way) - dr * dr,
          2.0 * (across.dot(way) - r * dr),
          across.dot(across) - r * r,
        ).filter(t => slope == 0.0 || r + dr * t >= 0.0),
      )
    }
    Turned(o=from, outline=Round(out=0.0, radius~, ..), ..) => {
      let w = o - from
      Some(roots(d.dot(d), 2.0 * w.dot(d), w.dot(w) - radius * radius))
    }
    _ => None
  }
}

///|
/// The faces the line from `o` meets up to `far`, nearest first, and whether there may be one
/// more that it can't be tried against.
fn Mill::line(
  self : Mill,
  o : @values.Vec3,
  d : @values.Vec3,
  far : Double,
) -> (Array[(Double, Int32)], Bool) {
  let met = []
  let mut untried = false
  for f, face in self.body.faces {
    guard self.labels[f] is Some(label) && label.struck(o, d) is Some(ts) else {
      match net_box(face.parameters()) {
        Some(box) => {
          let pad = LEVEL +
            1.0e-8 * (box.hi - box.lo).len().fmax(box.hi.len()).fmax(o.len())
          if box.along(o, d, pad) is Some((from, _)) && from <= far + pad {
            untried = true
          }
        }
        None => untried = true
      }
      continue
    }
    for t in ts {
      if t > LEVEL && t <= far {
        match self.holds(f, o + d.scale(t)) {
          Some(true) => met.push((t, f))
          Some(false) => ()
          None => untried = true
        }
      }
    }
  }
  met.sort_by((a, b) => a.0.compare(b.0))
  (met, untried)
}

///|
/// A place inside the face and the normal there.
fn Mill::inside_place(
  self : Mill,
  f : Int32,
  facing : Facing,
) -> (@values.Vec3, @values.Vec3)? {
  let points = self.outlines[f]
  guard mean_of(points) is Some(mean) else { return None }
  match facing {
    Level(n) => {
      let tries = [mean]
      for i, p in points {
        if i < 16 {
          tries.push((mean + p).scale(0.5))
        }
      }
      for q in tries {
        if self.holds(f, q) is Some(true) && self.on_plane(f, q) {
          return Some((q, n))
        }
      }
      None
    }
    Round(o, z, radius, side) => {
      let from = mean - o
      let h = from.dot(z)
      guard (from - z.scale(h)).normalized() is Some(out) else { return None }
      let q = o + z.scale(h) + out.scale(radius)
      if self.holds(f, q) is Some(true) {
        Some((q, out.scale(side)))
      } else {
        None
      }
    }
  }
}

///|
/// Whether the point is in the plane of a flat face.
fn Mill::on_plane(self : Mill, f : Int32, p : @values.Vec3) -> Bool {
  match self.labels[f] {
    Some(Flat(o, x, y)) =>
      match x.cross(y).normalized() {
        Some(n) => (p - o).dot(n).abs() <= LEVEL
        None => false
      }
    _ => true
  }
}

///|
/// For each face and setup whether it is reached, and whether that is proven; none for a face
/// that isn't judged.
fn Mill::reach(self : Mill, shadows : Bool) -> Array[Array[(Bool, Bool)]?] {
  let lowest = self.setups.map(d => {
    let mut low = 1.0 / 0.0
    for points in self.samples {
      for p in points {
        low = low.fmin(p.dot(d))
      }
    }
    low
  })
  Array::makei(self.body.faces.length(), f => {
    let points = self.outlines[f]
    guard !points.is_empty() && self.facing(f) is Some(facing) else {
      return None
    }
    let sight = if shadows { self.inside_place(f, facing) } else { None }
    let row = []
    for i, d in self.setups {
      let mut least = 1.0 / 0.0
      for p in points {
        if facing.normal(p) is Some(n) {
          least = least.fmin(n.dot(d))
        }
      }
      if !least.is_finite() {
        return None
      }
      let under = facing is Level(n) &&
        n.dot(d) <= -ALONG_SETUP &&
        points[0].dot(d) <= lowest[i] + LEVEL
      if under {
        row.push((true, true))
      } else if least < -1.0e-6 {
        row.push((false, false))
      } else {
        match sight {
          Some((q, n)) => {
            let (met, untried) = self.line(q + n.scale(LINE_OFF), d, 1.0 / 0.0)
            if untried {
              self.failed = true
              row.push((true, false))
            } else {
              row.push((met.is_empty(), met.is_empty()))
            }
          }
          None => row.push((true, false))
        }
      }
    }
    Some(row)
  })
}

///|
fn Mill::setup_along(self : Mill, way : @values.Vec3) -> Int32? {
  self.setups.search_by(d => way.dot(d).abs() >= ALONG_SETUP)
}

///|
/// Whether some setup that doesn't run along `way` is proven to reach all of these faces, so that
/// a flat cutter from there cuts them.
fn Mill::cleared(
  self : Mill,
  way : @values.Vec3,
  reach : Array[Array[(Bool, Bool)]?],
  faces : Array[Int32],
) -> Bool {
  for i, d in self.setups {
    if way.dot(d).abs() < ALONG_SETUP &&
      faces.iter().all(f => reach[f] is Some(row) && row[i].1) {
      return true
    }
  }
  false
}

///|
fn Mill::rounds(
  self : Mill,
  reach : Array[Array[(Bool, Bool)]?],
) -> Array[MilledRound] {
  let out = []
  for f, face in self.body.faces {
    guard self.facing(f) is Some(Round(o, axis, radius, -1.0)) else { continue }
    // One that meets itself goes all the way round.
    let seen : Map[Int32, Bool] = Map([])
    let mut closed = false
    for l in face.loops {
      if l is Edges(edges~) {
        for used in edges {
          closed = closed || seen.contains(used.edge)
          seen[used.edge] = true
        }
      }
    }
    guard !closed &&
      self.setup_along(axis) is Some(setup) &&
      !self.cleared(axis, reach, [f]) &&
      middle_of(self.outlines[f]) is Some(at) else {
      continue
    }
    let mut lo = 1.0 / 0.0
    let mut hi = -1.0 / 0.0
    for p in self.outlines[f] {
      let h = (p - o).dot(axis)
      lo = lo.fmin(h)
      hi = hi.fmax(h)
    }
    if hi - lo > LEVEL {
      out.push({ face: f, radius, setup, depth: hi - lo, at, })
    }
  }
  out
}

///|
/// A flat face at the straight edge `e`: its normal, and the way from the edge into it.
fn Mill::beside_edge(
  self : Mill,
  f : Int32,
  e : Int32,
  way : @values.Vec3,
) -> (@values.Vec3, @values.Vec3)? {
  guard self.facing(f) is Some(Level(out)) else { return None }
  let mut used = None
  for l in self.body.faces[f].loops {
    if l is Edges(edges~) {
      for u in edges {
        if u.edge == e {
          if used is Some(_) {
            return None
          }
          used = Some(u.forward)
        }
      }
    }
  }
  guard used is Some(used) else { return None }
  // A loop has the face on its left, seen against the normal of the surface it is written on.
  let mut forward = true
  for shell in self.body.shells {
    if shell is Faces(faces~, ..) {
      for of in faces {
        if of.face == f {
          forward = of.forward
        }
      }
    }
  }
  let natural = if forward { out } else { -out }
  let along = if used { way } else { -way }
  natural.cross(along).normalized().map(into => (out, into))
}

///|
fn Mill::corners(
  self : Mill,
  reach : Array[Array[(Bool, Bool)]?],
) -> Array[SharpCorner] {
  let out = []
  for e, edge in self.body.edges {
    guard edge.uses is [a, b] &&
      a.face != b.face &&
      is_straight(edge.parameters()) &&
      self.samples[e] is [start, end] &&
      (end - start).normalized() is Some(way) &&
      self.setup_along(way) is Some(setup) &&
      self.beside_edge(a.face, e, way) is Some(at_a) &&
      self.beside_edge(b.face, e, way) is Some(at_b) else {
      continue
    }
    // Each leans to where the other faces.
    if at_a.1.dot(at_b.0) > CREASE &&
      at_b.1.dot(at_a.0) > CREASE &&
      !self.cleared(way, reach, [a.face, b.face]) {
      out.push({
        edge: e,
        faces: (a.face, b.face),
        setup,
        length: (end - start).len(),
        at: (start + end).scale(0.5),
      })
    }
  }
  out
}

///|
/// A flat face, by its normal out of the material and a point of it.
priv struct Slab {
  face : Int32
  normal : @values.Vec3
  point : @values.Vec3
}

///|
fn Mill::slabs(self : Mill) -> Array[Slab] {
  let out = []
  for f in 0..<self.body.faces.length() {
    if self.outlines[f] is [point, ..] && self.facing(f) is Some(Level(normal)) {
      out.push({ face: f, normal, point, })
    }
  }
  out
}

///|
/// Where two parallel flat faces lie over each other: two ways square to them and the range
/// along each.
fn Mill::shared(
  self : Mill,
  a : Slab,
  b : Slab,
) -> (@values.Vec3, @values.Vec3, (Double, Double), (Double, Double))? {
  let side = if a.normal.x.abs() < 0.9 {
    @values.vec3_x
  } else {
    @values.vec3_y
  }
  guard a.normal.cross(side).normalized() is Some(u) &&
    a.normal.cross(u).normalized() is Some(v) else {
    return None
  }
  let range = (way : @values.Vec3) => {
    let one = (f : Int32) => {
      let mut lo = 1.0 / 0.0
      let mut hi = -1.0 / 0.0
      for p in self.outlines[f] {
        lo = lo.fmin(p.dot(way))
        hi = hi.fmax(p.dot(way))
      }
      (lo, hi)
    }
    let (p, q) = (one(a.face), one(b.face))
    (p.0.fmax(q.0), p.1.fmin(q.1))
  }
  let (along_u, along_v) = (range(u), range(v))
  if along_u.1 - along_u.0 > LEVEL && along_v.1 - along_v.0 > LEVEL {
    Some((u, v, along_u, along_v))
  } else {
    None
  }
}

///|
/// The place (i, j) of the grid over what two faces share, in the plane of the first.
fn grid_place(
  a : Slab,
  over : (@values.Vec3, @values.Vec3, (Double, Double), (Double, Double)),
  i : Int32,
  j : Int32,
) -> @values.Vec3 {
  let (u, v, along_u, along_v) = over
  let part = (r : (Double, Double), k : Int32) => {
    r.0 + (r.1 - r.0) * ((k.to_double() + 0.5) / WALL_GRID.to_double())
  }
  a.point +
  u.scale(part(along_u, i) - a.point.dot(u)) +
  v.scale(part(along_v, j) - a.point.dot(v))
}

///|
/// The walls thinner than `least`, and whether all were looked at.
fn Mill::thin(
  self : Mill,
  slabs : Array[Slab],
  least : Double,
) -> (Array[WallPair], Bool) {
  let n = slabs.length().to_int64()
  if n * (n - 1L) / 2L > MOST_WALL_PAIRS {
    return ([], false)
  }
  let out = []
  let mut tried = 0
  for i, a in slabs {
    for j in (i + 1)..<slabs.length() {
      let b = slabs[j]
      if a.normal.dot(b.normal) > -ALONG_SETUP {
        continue
      }
      let apart = a.normal.dot(a.point) - a.normal.dot(b.point)
      if !(apart > LEVEL && apart < least) {
        continue
      }
      guard self.shared(a, b) is Some(over) else { continue }
      let found = {
        let mut found = None
        for k in 0..<(WALL_GRID * WALL_GRID) {
          tried += 1
          if tried > MOST_WALL_PLACES {
            return ([], false)
          }
          let p = grid_place(a, over, k / WALL_GRID, k % WALL_GRID)
          if self.holds(a.face, p) is Some(true) &&
            self.holds(b.face, p - a.normal.scale(apart)) is Some(true) {
            found = Some(p - a.normal.scale(0.5 * apart))
            break
          }
        }
        found
      }
      if found is Some(at) {
        out.push({ faces: (a.face, b.face), apart, setup: None, at, })
      }
    }
  }
  (out, true)
}

///|
/// The gaps up to `most` between flat walls a cutter gets between, and whether all were looked
/// at with nothing in doubt.
fn Mill::gaps(
  self : Mill,
  slabs : Array[Slab],
  reach : Array[Array[(Bool, Bool)]?],
  most : Double,
) -> (Array[WallPair], Bool) {
  if most <= LEVEL {
    return ([], true)
  }
  let out = []
  let mut sure = true
  let mut pairs = 0L
  let mut tried = 0
  // From the middle out.
  let order = [2, 1, 3, 0, 4]
  for i, a in slabs {
    // What a line from each place of this wall meets, for all the walls across.
    let known : Map[
      (Double, Double, Double),
      (Bool, (Array[(Double, Int32)], Bool)?),
    ] = Map([])
    for j in (i + 1)..<slabs.length() {
      let b = slabs[j]
      pairs += 1L
      if pairs > MOST_WALL_PAIRS {
        return ([], false)
      }
      if a.normal.dot(b.normal) > -ALONG_SETUP {
        continue
      }
      let apart = a.normal.dot(b.point) - a.normal.dot(a.point)
      if !(apart > LEVEL && apart <= most) {
        continue
      }
      let mut setup = None
      for s, d in self.setups {
        if a.normal.dot(d).abs() <= 1.0e-6 &&
          reach[a.face] is Some(at_a) &&
          at_a[s].0 &&
          reach[b.face] is Some(at_b) &&
          at_b[s].0 {
          setup = Some(s)
          break
        }
      }
      guard setup is Some(_) && self.shared(a, b) is Some(over) else {
        continue
      }
      let mut found = None
      let mut doubt = false
      for k in 0..<(WALL_GRID * WALL_GRID) {
        tried += 1
        if tried > MOST_WALL_PLACES {
          return ([], false)
        }
        let p = grid_place(a, over, order[k / WALL_GRID], order[k % WALL_GRID])
        let key = (p.x, p.y, p.z)
        let (on, seen) = match known.get(key) {
          Some(x) => x
          None => {
            let x = (self.holds(a.face, p) is Some(true), None)
            known[key] = x
            x
          }
        }
        if !on || !(self.holds(b.face, p + a.normal.scale(apart)) is Some(true)) {
          continue
        }
        let (met, untried) = match seen {
          Some(seen) => seen
          None => {
            let seen = self.line(p, a.normal, most)
            known[key] = (on, Some(seen))
            seen
          }
        }
        let blocked = met
          .iter()
          .any(m => m.1 != a.face && m.1 != b.face && m.0 < apart - LEVEL)
        if blocked {
          continue
        }
        if untried && self.line(p, a.normal, apart).1 {
          doubt = true
          continue
        }
        found = Some(p + a.normal.scale(0.5 * apart))
        break
      }
      match found {
        Some(at) => out.push({ faces: (a.face, b.face), apart, setup, at, })
        None => if doubt { sure = false }
      }
    }
  }
  (out, sure)
}
