// Ported from `seen_holes`, `start_level`, `blind_depth`, `is_alike` and `count_copies` of
// crates/doc/src/drawing/hole_callout.rs and from crates/feature-holes/src/bore_copies.rs: the
// holes of one Hole feature, read from the faces they left on the bodies.

///|
/// How far, relative to 1 and the length, two lengths of a hole may differ and be one.
const SAME_LENGTH : Double = 1.0e-6

///|
/// How far apart, relative to 1 and the radius, two axes may be and be one.
const ONE_AXIS : Double = 1.0e-4

///|
/// How far apart, in radians, two half angles of a cone may be and be one.
const SAME_CONE : Double = 1.0e-9

///|
/// The sine of the most two axes may be out of parallel (0.0256°).
const PARALLEL_SINE : Double = 4.468042739139343e-4

///|
/// How far past touching, relative to the radii together, bores still run into each other.
const TANGENT : Double = 1.0e-6

///|
/// Which part of a hole's tool a face comes from.
#derive(Eq)
priv enum HolePart {
  Bore
  Counterbore
  Countersink
}

///|
/// What a face of a hole, or one beside it, lies on.
priv enum HoleSurface {
  Round(Vec3, Vec3, Double)
  /// Its apex, the way it widens and its half angle.
  Cone(Vec3, Vec3, Double)
  /// A point and the way out of the material.
  Flat(Vec3, Vec3)
  Ball(Vec3, Double)
  /// Its centre, its axis and the radii of the ring and the tube.
  Ring(Vec3, Vec3, Double, Double)
}

///|
/// The surface of a hole's face as the hole sees it: depths are below where the hole starts.
priv enum HoleShape {
  Wall(Double)
  Tip(Double, Double, Bool)
  Floor(Double, Bool)
}

///|
priv struct SeenFace {
  part : HolePart
  shape : HoleShape?
  /// How it is bounded: for each boundary, the runs against the hole's own faces and against
  /// others, and whether a seam closes it.
  loops : Array[(Int32, Int32, Bool)]
}

///|
/// A round wall of a hole: its radius and how far along the axis its edges reach.
priv struct SeenWall {
  radius : Double
  span : (Double, Double)?
}

///|
priv enum HoleReach {
  Through
  /// The levels of the floor and of where the axis meets the face the hole starts on.
  Blind(Double, Double)
  Unread(String)
}

///|
/// A hole as a body has it.
priv struct SeenHole {
  /// Its body's place in the list.
  body : Int32
  /// What its faces' names have for its sketch point, and for the copy it is.
  point : String
  copy : String
  on : Vec3
  dir : Vec3
  /// Its bore's own.
  frame : @brep.Frame
  /// The bore first.
  walls : Array[SeenWall]
  reach : HoleReach
  /// Where a hole that isn't blind starts, and which way it opens, when a recess tells.
  start : (Double, Double)?
  faces : Array[SeenFace]
  /// Whether it breaks through a round wall parallel to it.
  through_wall : Bool
}

///|
fn same_length(a : Double, b : Double) -> Bool {
  (a - b).abs() <= SAME_LENGTH * (1.0 + fmax(a.abs(), b.abs()))
}

///|
/// 1 where two directions are parallel, -1 where they are against each other; None otherwise.
fn sense(a : Vec3, b : Vec3) -> Double? {
  let (la, lb) = (a.len(), b.len())
  if !(la > 1.0e-12 && lb > 1.0e-12) ||
    !(a.cross(b).len() < PARALLEL_SINE * la * lb) {
    return None
  }
  Some(if a.dot(b) < 0.0 { -1.0 } else { 1.0 })
}

///|
/// How far `p` is from the line through `on` along the unit `dir`.
fn from_axis(on : Vec3, dir : Vec3, p : Vec3) -> Double {
  let v = p - on
  (v - dir.scale(v.dot(dir))).len()
}

///|
fn coaxial(on : Vec3, dir : Vec3, p : Vec3, axis : Vec3, r : Double) -> Bool {
  sense(axis, dir) is Some(_) && from_axis(on, dir, p) <= ONE_AXIS * (1.0 + r)
}

///|
/// Which way each face of a body is used by its shell.
fn face_ways(brep : @brep.Brep) -> Array[Bool?] {
  let ways : Array[Bool?] = Array::make(brep.faces.length(), None)
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for of in faces {
        if of.face >= 0 && of.face < ways.length() {
          ways[of.face] = Some(of.forward)
        }
      }
    }
  }
  ways
}

///|
fn hole_surface(face : @brep.Face, forward : Bool?) -> HoleSurface? {
  match face.surface {
    Cylinder(frame~, radius~) =>
      frame_axis(frame).map(at => Round(at.0, at.1, radius))
    Cone(frame~, radius_at_origin~, half_angle~) => {
      guard frame_axis(frame) is Some((origin, axis)) else { return None }
      let (axis, half) = if half_angle < 0.0 {
        (-axis, -half_angle)
      } else {
        (axis, half_angle)
      }
      if !(half > 1.0e-9 && half < PI / 2.0 - 1.0e-9) {
        return None
      }
      Some(
        Cone(origin - axis.scale(radius_at_origin / @det.tan(half)), axis, half),
      )
    }
    Sphere(frame~, radius~) => Some(Ball(frame.origin, radius))
    BallPatch(center~, radius~) => Some(Ball(center, radius))
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      frame_axis(frame).map(at => Ring(at.0, at.1, major_radius, minor_radius))
    Plane(origin~, u_axis~, v_axis~) =>
      flat_surface(origin, u_axis.cross(v_axis), forward)
    PlaneThrough(origin~, u_point~, v_point~) =>
      flat_surface(origin, (u_point - origin).cross(v_point - origin), forward)
    _ => None
  }
}

///|
fn flat_surface(origin : Vec3, normal : Vec3, forward : Bool?) -> HoleSurface? {
  guard normal.normalized() is Some(normal) && forward is Some(forward) else {
    return None
  }
  Some(Flat(origin, if forward { normal } else { -normal }))
}

///|
/// How far along the axis, and how far out from it, the ends of the faces' edges reach.
fn faces_extent(
  brep : @brep.Brep,
  faces : Array[Int32],
  on : Vec3,
  dir : Vec3,
) -> ((Double, Double), Double)? {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let mut out = 0.0
  for f in faces {
    for use_ in edge_uses(brep.faces[f]) {
      let (a, b) = brep.edges[use_.0].vertices
      for v in [a, b] {
        guard brep.vertices.get(v) is Some(vertex) else { continue }
        let t = (vertex.point - on).dot(dir)
        lo = fmin(lo, t)
        hi = fmax(hi, t)
        out = fmax(out, from_axis(on, dir, vertex.point))
      }
    }
  }
  if lo <= hi {
    Some(((lo, hi), out))
  } else {
    None
  }
}

///|
/// How a face of a hole is bounded, as the hole's faces `group` see it (`face_loops`).
fn hole_loops(
  brep : @brep.Brep,
  face : Int32,
  group : Array[Int32],
) -> Array[(Int32, Int32, Bool)] {
  let out = []
  for ring in brep.faces[face].loops {
    let marks : Array[(Int32, Int32)?] = []
    if ring is Edges(edges~) {
      for use_ in edges {
        let uses = brep.edges[use_.edge].uses
        let others = uses.filter(u => u.face != face).map(u => u.face)
        others.sort()
        marks.push(
          if others.is_empty() && uses.length() > 1 {
            None
          } else {
            match others.filter(f => group.contains(f)) {
              [g, ..] => Some((0, g))
              [] => Some((1, others.get(0).unwrap_or(-1)))
            }
          },
        )
      }
    }
    let seam = marks.search_by(m => m is None)
    let turned = match seam {
      Some(k) => [..marks[k + 1:], ..marks[:k + 1]]
      None => marks
    }
    let chains : Array[Array[(Int32, Int32)]] = [[]]
    for mark in turned {
      match mark {
        None => chains.push([])
        Some(run) => {
          let last = chains[chains.length() - 1]
          if last.last() != Some(run) {
            last.push(run)
          }
        }
      }
    }
    for chain in chains {
      if chain.is_empty() {
        continue
      }
      if chain.length() > 1 && chain[0] == chain[chain.length() - 1] {
        ignore(chain.pop())
      }
      let own = chain.filter(run => run.0 == 0).length()
      out.push((own, chain.length() - own, seam is Some(_)))
    }
  }
  out.sort()
  out
}

///|
/// The part of a hole's tool that a face's name tells of, its sketch point's part and its copy's;
/// None for a face of another feature or none of a hole's walls and floors.
fn hole_role(name : String, feature : UInt64) -> (HolePart, String, String)? {
  guard name.strip_prefix("F\{feature}:") is Some(role) else { return None }
  let (head, copy) = match role.split_once("@") {
    Some((head, copy)) => (head, copy)
    None => (role, "")
  }
  let copy = match copy.split_once("#") {
    Some((copy, _)) => copy
    None => copy
  }
  let mut point = ""
  let mut part = head
  for tag in ["point:", "point-digest:"] {
    if head.strip_prefix(tag) is Some(rest) &&
      rest.split_once(":") is Some((id, after)) {
      point = "\{tag}\{id}:"
      part = after
    }
  }
  // The mouth of a copy's tool has no name of the hole's in the original.
  if part == "bore:top" && copy != "" {
    return None
  }
  let part : HolePart = if part.has_prefix("bore:") {
    Bore
  } else if part.has_prefix("cbore:") {
    Counterbore
  } else if part.has_prefix("csink:") {
    Countersink
  } else {
    return None
  }
  Some((part, point, copy.to_owned()))
}

///|
/// Why a hole that has no floor of its own and yet stops isn't read.
const HOLE_STOPS : String = "the callout of a hole whose depth can't be read from its faces"

///|
/// The hole itself; refused when it has no floor of its own and yet doesn't run out of its body: its
/// floor became part of another face, which has another feature's name.
fn SeenHole::check_open(
  self : SeenHole,
  brep : @brep.Brep,
  ends : Map[String, DrillEnd],
) -> SeenHole raise DrawingError {
  guard self.reach is Through else { return self }
  let unsure = NotYet(HOLE_STOPS)
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for w in self.walls {
    guard w.span is Some((a, b)) else { raise unsure }
    lo = fmin(lo, fmin(a, b))
    hi = fmax(hi, fmax(a, b))
  }
  guard finite(lo) && finite(hi) else { raise unsure }
  let slack = 1.0e-5 * (1.0 + hi - lo)
  let middle = self.on + self.dir.scale((lo + hi) * 0.5)
  let caster = @boolean.Caster::new(brep) catch { _ => raise unsure }
  // Where its drill stops, on its axis now.
  let end = if self.copy == "" { ends.get(self.point) } else { None }
  let end = end.bind(e => {
    if from_axis(self.on, self.dir, e.end) <= ONE_AXIS &&
      sense(e.down, self.dir) is Some(_) {
      return Some((e.end, e.down))
    }
    guard carried(e.frame, self.frame, e.end) is Some(end) &&
      carried(e.frame, self.frame, e.end + e.down) is Some(next) &&
      from_axis(self.on, self.dir, end) <= ONE_AXIS else {
      return None
    }
    Some((end, next - end))
  })
  for way in [self.dir, -self.dir] {
    let hits = caster.hits(middle, way) catch { _ => raise unsure }
    for hit in hits {
      if hit.distance >= 0.0 && hit.distance <= (hi - lo) * 0.5 + slack {
        if end is Some((end, down)) &&
          (middle + way.scale(hit.distance) - end).dot(down) >= -slack {
          continue
        }
        raise unsure
      }
    }
  }
  self
}

///|
/// How far a hole's drill goes when it was made: the place on its axis, the way down, and the frame
/// of its bore then.
priv struct DrillEnd {
  end : Vec3
  down : Vec3
  frame : @brep.Frame
}

///|
/// The holes of a feature in some bodies.
priv struct SeenHoles {
  holes : Array[SeenHole]
  /// Those that can't be read, by their point and copy, and why.
  unread : Array[(String, String, String)]
}

///|
/// The holes of Hole feature `feature` in these bodies. `ends` has, by sketch point, how far its
/// drill went: a hole closed there or past it still counts as through.
fn seen_holes(
  bodies : Array[@build.Body],
  feature : UInt64,
  ends~ : Map[String, DrillEnd] = Map([]),
) -> SeenHoles {
  let holes = []
  let unread = []
  for at, body in bodies {
    guard body.shape.brep is Some(brep) else { continue }
    let groups : Map[(String, String), Array[(Int32, HoleSurface, HolePart)]] = Map([],
    )
    let bores = Set([])
    let mut ways : Array[Bool?]? = None
    for i, name in body.shape.faces {
      guard hole_role(name.name, feature) is Some((part, point, copy)) &&
        i < brep.faces.length() else {
        continue
      }
      let ways = match ways {
        Some(ways) => ways
        None => {
          let made = face_ways(brep)
          ways = Some(made)
          made
        }
      }
      bores.insert(i)
      guard hole_surface(brep.faces[i], ways[i]) is Some(surface) else {
        unread.push(
          (point, copy, "a face of a bore lies on no plane, cylinder or cone"),
        )
        continue
      }
      groups.get_or_init((point, copy), () => []).push((i, surface, part))
    }
    guard ways is Some(ways) else { continue }
    for key, faces in groups {
      holes.push(
        seen_hole(brep, ways, at, key, faces, bores).check_open(brep, ends),
      ) catch {
        Invalid(why) | NotYet(why) => unread.push((key.0, key.1, why))
      }
    }
  }
  { holes, unread, }
}

///|
const BESIDE_ROUND : String = "the callout of a hole that starts beside a rounded edge"

///|
fn seen_hole(
  brep : @brep.Brep,
  ways : Array[Bool?],
  body : Int32,
  key : (String, String),
  faces : Array[(Int32, HoleSurface, HolePart)],
  bores : Set[Int32],
) -> SeenHole raise DrawingError {
  let rounds = faces.filter_map(f => {
    match f.1 {
      Round(p, axis, r) => Some((f.0, p, axis, r))
      _ => None
    }
  })
  rounds.sort_by((a, b) => {
    match a.3.compare(b.3) {
      0 => a.0.compare(b.0)
      by => by
    }
  })
  guard rounds is [(first, on, dir, radius), ..] &&
    brep.faces[first].surface is Cylinder(frame~, ..) else {
    raise Invalid(
      "a bore has no wall of its own: a copy joined it to another bore",
    )
  }
  let pieces : Array[(Double, Array[Int32])] = []
  for one in rounds {
    if !coaxial(on, dir, one.1, one.2, one.3) {
      continue
    }
    match pieces.search_by(p => same_length(p.0, one.3)) {
      Some(k) => pieces[k].1.push(one.0)
      None => pieces.push((one.3, [one.0]))
    }
  }
  let extent = (faces : Array[Int32]) => faces_extent(brep, faces, on, dir)
  let walls = pieces.map(p => { radius: p.0, span: extent(p.1).map(e => e.0), })
  let of = (which : (HolePart) -> Bool) => {
    faces.filter(f => which(f.2)).map(f => f.0)
  }
  if extent(of(p => p == Countersink)) is Some((span, out)) {
    walls.push({ radius: out, span: Some(span), })
  }
  // A floor lies across the axis; one that faces down the bore is a ceiling and is tried last.
  let floors = faces.filter_map(f => {
    guard f.2 == Bore else { return None }
    let way = match f.1 {
      Flat(_, n) => sense(n, dir)
      Cone(_, axis, _) => sense(axis, dir)
      _ => None
    }
    way.map(way => (way, f.0, f.1))
  })
  floors.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      by => by
    }
  })
  let group = faces.map(f => f.0)
  let mut reach : HoleReach = Through
  let mut why = None
  for floor in floors {
    let (level, up) = match floor.2 {
      Flat(p, n) => ((p - on).dot(dir), n)
      Cone(apex, axis, half) =>
        ((apex + axis.scale(radius / @det.tan(half)) - on).dot(dir), axis)
      _ => continue
    }
    guard sense(up, dir) is Some(up) else { continue }
    let start = start_level(
      brep, ways, group, bores, on, dir, radius, level, up,
    ) catch {
      NotYet(_) as e => raise e
      Invalid(said) => {
        if why is None {
          why = Some(said)
        }
        continue
      }
    }
    reach = Blind(level, start)
    break
  }
  if reach is Through && why is Some(why) {
    reach = Unread(why)
  }
  let start = match reach {
    Blind(floor, start) =>
      Some((start, if start >= floor { 1.0 } else { -1.0 }))
    Unread(_) => None
    Through => {
      let recess = of(p => p != Bore)
      match (extent(recess), extent(of(p => p == Bore))) {
        (Some((r, _)), Some((w, _))) => {
          let up = if r.0 + r.1 >= w.0 + w.1 { 1.0 } else { -1.0 }
          let deepest = if up > 0.0 { r.0 } else { r.1 }
          let level = Some(
            start_level(brep, ways, recess, bores, on, dir, radius, deepest, up),
          ) catch {
            NotYet(_) as e => raise e
            _ => None
          }
          level.map(level => (level, up))
        }
        _ => None
      }
    }
  }
  {
    body,
    point: key.0,
    copy: key.1,
    on,
    dir,
    frame,
    walls,
    reach,
    start,
    faces: faces.map(f => {
      part: f.2,
      shape: f.1.shape(on, dir, start),
      loops: hole_loops(brep, f.0, group),
    }),
    through_wall: faces_beside(brep, group, bores)
    .iter()
    .any(f => {
      hole_surface(brep.faces[f], ways[f]) is Some(Round(_, axis, _)) &&
      sense(axis, dir) is Some(_)
    }),
  }
}

///|
/// The surface in the hole's own frame (`shape_of`).
fn HoleSurface::shape(
  self : HoleSurface,
  on : Vec3,
  dir : Vec3,
  start : (Double, Double)?,
) -> HoleShape? {
  match self {
    Round(p, axis, r) =>
      if coaxial(on, dir, p, axis, r) {
        Some(Wall(r))
      } else {
        None
      }
    Cone(apex, axis, half) => {
      guard sense(axis, dir) is Some(way) &&
        from_axis(on, dir, apex) <= ONE_AXIS &&
        start is Some((level, up)) else {
        return None
      }
      Some(Tip(half, (level - (apex - on).dot(dir)) * up, way * up > 0.0))
    }
    Flat(p, n) => {
      guard sense(n, dir) is Some(way) && start is Some((level, up)) else {
        return None
      }
      Some(Floor((level - (p - on).dot(dir)) * up, way * up > 0.0))
    }
    Ball(_) | Ring(_) => None
  }
}

///|
fn HoleShape::same(self : HoleShape, other : HoleShape) -> Bool {
  match (self, other) {
    (Wall(a), Wall(b)) => same_length(a, b)
    (Tip(a, p, u), Tip(b, q, v)) =>
      (a - b).abs() <= SAME_CONE && same_length(p, q) && u == v
    (Floor(p, u), Floor(q, v)) => same_length(p, q) && u == v
    _ => false
  }
}

///|
/// The faces beside a hole's that none of its feature's bores made.
fn faces_beside(
  brep : @brep.Brep,
  group : Array[Int32],
  bores : Set[Int32],
) -> Set[Int32] {
  let beside = Set([])
  for f in group {
    for use_ in edge_uses(brep.faces[f]) {
      for u in brep.edges[use_.0].uses {
        if !bores.contains(u.face) {
          beside.insert(u.face)
        }
      }
    }
  }
  beside
}

///|
/// The level on the axis where a hole starts: of the surfaces beside its faces, the nearest
/// meeting with the axis past `deepest`, going `up`. They must agree.
fn start_level(
  brep : @brep.Brep,
  ways : Array[Bool?],
  group : Array[Int32],
  bores : Set[Int32],
  on : Vec3,
  dir : Vec3,
  radius : Double,
  deepest : Double,
  up : Double,
) -> Double raise DrawingError {
  let mut start : Double? = None
  for f in faces_beside(brep, group, bores) {
    if brep.faces[f].surface is Blend(_) {
      // The original reads a round's ring from its definition.
      raise NotYet(BESIDE_ROUND)
    }
    guard hole_surface(brep.faces[f], ways[f]) is Some(surface) else {
      raise Invalid(
        "the face a hole starts on lies on no plane, cylinder, sphere or cone",
      )
    }
    let mut hit : Double? = None
    for t in surface.levels(on, dir) {
      let past = (t - deepest) * up
      if past > 1.0e-6 * (1.0 + radius) &&
        (match hit {
          Some(h) => past < (h - deepest) * up
          None => true
        }) {
        hit = Some(t)
      }
    }
    guard hit is Some(hit) else { continue }
    match start {
      Some(t) if (t - hit).abs() > 1.0e-6 * (1.0 + t.abs()) =>
        raise Invalid("could not tell which face the hole starts on")
      _ => start = Some(hit)
    }
  }
  match start {
    Some(level) => level
    None => raise Invalid("no face starts the hole beside it")
  }
}

///|
/// Whether a copy is the hole again: both through or both blind, and face for face on the same
/// surfaces and bounded alike.
fn SeenHole::is_alike(self : SeenHole, own : SeenHole) -> Bool {
  if !((self.reach, own.reach)
    is ((Through, Through) | (Blind(_, _), Blind(_, _)))) ||
    self.faces.length() != own.faces.length() {
    return false
  }
  let used = Array::make(self.faces.length(), false)
  for f in own.faces {
    let mut found = false
    for k, g in self.faces {
      if !used[k] &&
        g.part == f.part &&
        g.loops == f.loops &&
        g.shape is Some(a) &&
        f.shape is Some(b) &&
        a.same(b) {
        used[k] = true
        found = true
        break
      }
    }
    if !found {
      return false
    }
  }
  true
}

///|
/// Whether a hole still has the sizes `own` had: its walls, and how deep its floors and recesses
/// lie below its start, wherever other cuts have notched it.
fn SeenHole::same_sizes(self : SeenHole, own : SeenHole) -> Bool {
  let among = (these : Array[SeenFace], those : Array[SeenFace]) => {
    these
    .iter()
    .all(f => {
      those
      .iter()
      .any(g => {
        g.part == f.part &&
        g.shape is Some(a) &&
        f.shape is Some(b) &&
        a.same(b)
      })
    })
  }
  among(self.faces, own.faces) && among(own.faces, self.faces)
}

///|
/// Whether two holes have one callout: both go through, or both as deep, with the same sizes.
fn SeenHole::reads_as(self : SeenHole, other : SeenHole) -> Bool {
  (match (self.reach, other.reach) {
    (Through, Through) | (Blind(_, _), Blind(_, _)) => true
    _ => false
  }) &&
  self.same_sizes(other)
}

///|
/// How two bores stand to each other.
priv enum BoreRelation {
  Apart
  OneHole
  RunTogether
}

///|
/// The stretch of the wall's axis that the hole has there, a bore that goes through having all.
fn SeenHole::stretch(self : SeenHole, k : Int32) -> (Double, Double)? {
  match self.reach {
    Blind(a, b) if k == 0 => Some((fmin(a, b), fmax(a, b)))
    _ if k > 0 => self.walls[k].span
    _ => None
  }
}

///|
/// Wall `i` of `a` and wall `j` of `b` (`bore_copies::relate`).
fn relate(a : SeenHole, i : Int32, b : SeenHole, j : Int32) -> BoreRelation {
  guard sense(a.dir, b.dir) is Some(_) else { return Apart }
  let (ra, rb) = (a.walls[i].radius, b.walls[j].radius)
  let apart = from_axis(a.on, a.dir, b.on)
  if !(apart < (ra + rb) * (1.0 + TANGENT) || apart <= ONE_AXIS * (1.0 + ra)) {
    return Apart
  }
  let one = a.stretch(i)
  let other = b
    .stretch(j)
    .map(s => {
      let at = (t : Double) => (b.on + b.dir.scale(t) - a.on).dot(a.dir)
      (fmin(at(s.0), at(s.1)), fmax(at(s.0), at(s.1)))
    })
  let shared = match (one, other) {
    (Some((a0, a1)), Some((b0, b1))) =>
      fmin(a1, b1) - fmax(a0, b0) > 1.0e-6 * (1.0 + ra)
    _ => true
  }
  if apart <= ONE_AXIS * (1.0 + ra) {
    return match (one, other) {
      (None, None) => OneHole
      (Some(_), Some(_)) if shared => OneHole
      _ => Apart
    }
  }
  if shared {
    RunTogether
  } else {
    Apart
  }
}

///|
/// Whether two holes are one, by their bores. Raises where a wall of one runs into the other's.
fn SeenHole::is_hole(
  self : SeenHole,
  other : SeenHole,
) -> Bool raise DrawingError {
  let together = "two of the feature's bores run into each other, so they are no longer separate holes"
  match relate(self, 0, other, 0) {
    OneHole => return true
    RunTogether => raise Invalid(together)
    Apart => ()
  }
  for i in 0..<self.walls.length() {
    for j in 0..<other.walls.length() {
      if (i > 0 || j > 0) && relate(self, i, other, j) is RunTogether {
        raise Invalid(together)
      }
    }
  }
  false
}

///|
/// The copies patterns and mirrors made of `own`'s feature that read as it does, and those that
/// read otherwise. One on another hole is no new hole.
fn copies_of(
  own : SeenHole,
  seen : Array[SeenHole],
) -> (Int32, Int32) raise DrawingError {
  if own.reach is Unread(why) {
    raise Invalid("the hole's own depth could not be read: \{why}")
  }
  let known = Array::make(seen.length(), false)
  let earlier : Array[Array[Int32]] = Array::makei(seen.length(), _ => [])
  for a in 0..<seen.length() {
    for b in (a + 1)..<seen.length() {
      if seen[a].is_hole(seen[b]) {
        match (seen[a].copy == "", seen[b].copy == "") {
          (false, true) => known[a] = true
          (true, false) => known[b] = true
          (false, false) => earlier[b].push(a)
          _ => ()
        }
      }
    }
  }
  let counted = Array::make(seen.length(), false)
  let mut alike = 0
  let mut unlike = 0
  for i, s in seen {
    if s.copy == "" || known[i] || earlier[i].any(c => counted[c]) {
      continue
    }
    counted[i] = true
    if s.is_alike(own) {
      alike += 1
    } else {
      unlike += 1
    }
  }
  (alike, unlike)
}
