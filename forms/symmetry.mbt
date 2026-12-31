// A cage that stays the same on both sides of a plane, or round an axis. The partner of each
// point is found when symmetry is turned on and kept while the cage is changed. Ported from
// `crates/feature-forms/src/symmetry.rs` and `topology_tools.rs`.

///|
/// How far a point may lie from where its partner says.
const PARTNER_TOLERANCE : Double = 2.0e-6

///|
/// A direction this close to a coordinate axis is that axis.
const AXIS_NORMAL : Double = 1.0e-12

///|
/// A plane or an axis this close to the origin goes through it.
const AXIS_OFFSET : Double = 1.0e-9

///|
/// `sectors` equal sectors round an axis.
#derive(Eq)
pub(all) struct Circular {
  /// The point of the axis nearest the origin.
  point : @values.Vec3
  direction : @values.Vec3
  sectors : Int32
}

///|
#derive(Eq)
pub(all) struct Symmetry {
  /// The coordinate axis that the plane stands on, or the largest component of `normal` or of the
  /// direction of `circular`.
  axis : Int32
  /// How far the plane lies from the origin along its normal.
  origin : Double
  /// The normal of a plane that stands on no coordinate axis.
  normal : @values.Vec3?
  /// Where each point is carried to; itself for one on the plane or the axis.
  partners : Array[Int32]
  /// The axis that the cage repeats round, instead of a plane.
  circular : Circular?
}

///|
fn own_axis(axis : Int32) -> @values.Vec3? {
  match axis {
    0 => Some(@values.vec3(1, 0, 0))
    1 => Some(@values.vec3(0, 1, 0))
    2 => Some(@values.vec3(0, 0, 1))
    _ => None
  }
}

///|
/// The mirror about the plane across a coordinate axis, `origin` along it.
pub fn Symmetry::new(
  cage : Cage,
  axis : Int32,
  origin~ : Double = 0.0,
) -> Symmetry raise FormError {
  { axis, origin, normal: None, partners: [], circular: None, }.rederive(cage)
}

///|
/// The symmetry with partners that are known, written the simplest way.
pub fn Symmetry::of(
  map : @geom.SymmetryMap,
  partners : Array[Int32],
) -> Symmetry {
  let direction = match map {
    Mirror(plane) => plane.normal()
    Circular(turn) => turn.direction()
  }
  let along = [direction.x, direction.y, direction.z]
  let mut axis = 0
  for i in 1..<3 {
    if along[i].abs() > along[axis].abs() {
      axis = i
    }
  }
  let sense = if along[axis] < 0.0 { -1.0 } else { 1.0 }
  let mut aligned = true
  for i, a in along {
    aligned = aligned && (i == axis || a.abs() <= AXIS_NORMAL)
  }
  match map {
    Mirror(plane) => {
      let offset = if plane.offset().abs() <= AXIS_OFFSET {
        0.0
      } else {
        plane.offset()
      }
      if aligned {
        // The sum makes a negative zero a zero.
        {
          axis,
          origin: offset * sense + 0.0,
          normal: None,
          partners,
          circular: None,
        }
      } else {
        {
          axis,
          origin: offset,
          normal: Some(direction),
          partners,
          circular: None,
        }
      }
    }
    Circular(turn) => {
      let turn = if turn.point().len() <= AXIS_OFFSET {
        turn.at(@values.vec3(0, 0, 0))
      } else {
        turn
      }
      let own = own_axis(axis).unwrap_or(direction).scale(sense)
      let turn = match
        @geom.CircularAxis::new(turn.point(), own, turn.sectors()) {
        Some(simple) if aligned => simple
        _ => turn
      }
      let circular = Some(Circular::{
        point: turn.point(),
        direction: turn.direction(),
        sectors: turn.sectors(),
      })
      { axis, origin: 0.0, normal: None, partners, circular, }
    }
  }
}

///|
/// The plane or the axis.
pub fn Symmetry::map(self : Symmetry) -> @geom.SymmetryMap raise FormError {
  let unit = (v : @values.Vec3) => (v.len() - 1.0).abs() <= 1.0e-9
  let map = match (own_axis(self.axis), self.circular, self.normal) {
    (Some(_), Some(c), None) if unit(c.direction) =>
      @geom.CircularAxis::new(c.point, c.direction, c.sectors).map(a => {
        @geom.SymmetryMap::Circular(a)
      })
    (Some(own), None, normal) => {
      let normal = normal.unwrap_or(own)
      if unit(normal) {
        @geom.MirrorPlane::new(normal, self.origin).map(p => {
          @geom.SymmetryMap::Mirror(p)
        })
      } else {
        None
      }
    }
    _ => None
  }
  match map {
    Some(map) => map
    None => refuse("invalid symmetry plane")
  }
}

///|
fn Symmetry::has_map(self : Symmetry) -> Bool {
  try self.map() catch {
    FormError(_) => false
  } noraise {
    _ => true
  }
}

///|
/// Which plane through the origin this mirrors about: 0 YZ, 1 XZ, 2 XY.
pub fn Symmetry::own_plane(self : Symmetry) -> Int32? {
  if self.normal is None && self.origin == 0.0 && self.circular is None {
    Some(self.axis)
  } else {
    None
  }
}

///|
/// Which axis through the origin this repeats round, in that axis' own sense: 0 X, 1 Y, 2 Z.
pub fn Symmetry::own_axis(self : Symmetry) -> Int32? {
  match (self.circular, own_axis(self.axis)) {
    (Some(c), Some(own)) if c.point == @values.vec3(0, 0, 0) &&
      c.direction == own => Some(self.axis)
    _ => None
  }
}

///|
/// How many steps from partner to partner lead back.
pub fn Symmetry::order(self : Symmetry) -> Int32 {
  match self.circular {
    Some(c) => c.sectors
    None => 2
  }
}

///|
/// The partner of a point.
pub fn Symmetry::image(
  self : Symmetry,
  vertex : Int32,
) -> Int32 raise FormError {
  match self.partners.get(vertex) {
    Some(v) if vertex >= 0 => v
    _ => refuse("invalid symmetry partner")
  }
}

///|
/// A point and its copies, each once, from partner to partner.
pub fn Symmetry::orbit(
  self : Symmetry,
  vertex : Int32,
) -> Array[Int32] raise FormError {
  let out = [vertex]
  let mut v = self.image(vertex)
  while v != vertex {
    if out.length() >= self.order() {
      refuse("invalid symmetry partner")
    }
    out.push(v)
    v = self.image(v)
  }
  out
}

///|
/// Find the partners again in a cage that was changed.
pub fn Symmetry::rederive(
  self : Symmetry,
  cage : Cage,
) -> Symmetry raise FormError {
  cage.validate()
  let map = self.map()
  let cell = (c : Double) => (c / PARTNER_TOLERANCE).floor().to_int64()
  let lookup : Map[(Int64, Int64, Int64), Array[Int32]] = Map([])
  for i, p in cage.points {
    let at = (cell(p.x), cell(p.y), cell(p.z))
    match lookup.get(at) {
      Some(bucket) => {
        if bucket.any(id => cage.points[id] == p) {
          refuse("symmetry cannot distinguish coincident cage vertices")
        }
        if bucket.length() >= 32 {
          refuse("too many cage vertices in one symmetry tolerance cell")
        }
        bucket.push(i)
      }
      None => lookup[at] = [i]
    }
  }
  let partners = []
  for p in cage.points {
    let q = map.point(p, 1)
    if !q.is_finite() {
      refuse("invalid reflected control point")
    }
    let (x, y, z) = (cell(q.x), cell(q.y), cell(q.z))
    let mut best = -1
    let mut least = @double.infinity
    for dx in -1L..<=1L {
      for dy in -1L..<=1L {
        for dz in -1L..<=1L {
          for i in lookup.get((x + dx, y + dy, z + dz)).unwrap_or([]) {
            let d = cage.points[i].dist(q)
            if d <= PARTNER_TOLERANCE && (d < least || (d == least && i < best)) {
              best = i
              least = d
            }
          }
        }
      }
    }
    if best < 0 {
      refuse("no matching symmetry partner")
    }
    partners.push(best)
  }
  let out = { ..self, partners, }
  out.validate(cage)
  out
}

///|
/// Where the partner of a point belongs.
pub fn Symmetry::reflect(
  self : Symmetry,
  p : @values.Vec3,
) -> @values.Vec3 raise FormError {
  self.map().point(p, 1)
}

///|
fn sorted_corners(face : Array[Int32]) -> Array[Int32] {
  let out = face.copy()
  out.sort()
  out
}

///|
/// The faces selected and their copies, in order. A face without points isn't one.
pub fn Symmetry::mirror_face_selection(
  self : Symmetry,
  faces : Array[Array[Int32]],
  selected : Array[Int32],
) -> Array[Int32] raise FormError {
  let lookup : Map[Array[Int32], Int32] = Map([])
  for id, f in faces {
    if !f.is_empty() {
      lookup[sorted_corners(f)] = id
    }
  }
  let out = selected.copy()
  for id in selected {
    guard faces.get(id) is Some(face) && id >= 0 && !face.is_empty() else {
      refuse("select an existing logical face")
    }
    let mut copy = face
    for _ in 1..<self.order() {
      copy = copy.map(v => self.image(v))
      match lookup.get(sorted_corners(copy)) {
        Some(other) => out.push(other)
        None => refuse("logical face has no matching mirrored region")
      }
    }
  }
  out.sort()
  out.dedup()
  out
}

///|
/// Refuse partners that don't fit the cage or don't lead back to where they start.
pub fn Symmetry::validate(self : Symmetry, cage : Cage) -> Unit raise FormError {
  let n = self.partners.length()
  if !self.has_map() || n != cage.points.length() {
    refuse("invalid saved symmetry")
  }
  let seen = Array::make(n, false)
  for start in 0..<n {
    let mut v = start
    let mut steps = 0
    while true {
      if v < 0 || v >= n {
        refuse("invalid saved symmetry partner")
      }
      if seen[v] {
        break
      }
      seen[v] = true
      v = self.partners[v]
      steps += 1
    }
    if v != start || (steps > 1 && steps != self.order()) {
      refuse("invalid saved symmetry partner")
    }
  }
}

///|
/// Refuse a saved record that isn't this cage's. A circular one must be the cage's own symmetry; a
/// mirror is taken by its partners alone.
pub fn Symmetry::validate_record(
  self : Symmetry,
  cage : Cage,
) -> Unit raise FormError {
  if self.circular is Some(_) {
    self.validate_reflection(cage)
  } else {
    self.validate(cage)
  }
}

///|
/// The loop from its lowest point.
fn canonical_cycle(face : Array[Int32]) -> Array[Int32] {
  let mut first = 0
  for i, v in face {
    if v < face[first] {
      first = i
    }
  }
  turned(face, first)
}

///|
/// Refuse unless points, faces and creases are the same after a step.
pub fn Symmetry::validate_reflection(
  self : Symmetry,
  cage : Cage,
) -> Unit raise FormError {
  self.validate(cage)
  let map = self.map()
  let mirror = map is Mirror(_)
  let must = if mirror { "be mirrored" } else { "repeat around the axis" }
  for i, j in self.partners {
    if !(map.point(cage.points[i], 1).dist(cage.points[j]) <= PARTNER_TOLERANCE) {
      refuse("control positions must \{must}")
    }
  }
  let faces : Map[Array[Int32], Unit] = Map([])
  for f in cage.faces {
    faces[canonical_cycle(f)] = ()
  }
  for f in cage.faces {
    let copy = f.map(v => self.image(v))
    if mirror {
      if copy == f {
        // A face in the plane.
        continue
      }
      copy.rev_in_place()
    }
    if !faces.contains(canonical_cycle(copy)) {
      refuse("cage topology must \{must}")
    }
  }
  let corners : Map[Int32, Double] = Map([])
  for c in cage.vertex_creases {
    corners[c.vertex] = c.sharpness
  }
  for c in cage.vertex_creases {
    if corners.get(self.image(c.vertex)).unwrap_or(0.0) != c.sharpness {
      refuse("vertex creases must \{must}")
    }
  }
  let edges : Map[Int64, Double] = Map([])
  for c in cage.edge_creases {
    edges[key(c.a, c.b)] = c.sharpness
  }
  for c in cage.edge_creases {
    let at = key(self.image(c.a), self.image(c.b))
    if edges.get(at).unwrap_or(0.0) != c.sharpness {
      refuse("edge creases must \{must}")
    }
  }
}

///|
/// Add to the places that points are to go to those of their copies. Several copies that are
/// moved meet in the middle, and a point on the plane or the axis stays on it.
pub fn Symmetry::constrain(
  self : Symmetry,
  cage : Cage,
  targets : Map[Int32, @values.Vec3],
) -> Unit raise FormError {
  self.validate(cage)
  let map = self.map()
  let given = targets.copy()
  for i, p in given {
    let orbit = self.orbit(i)
    if orbit.any(v => v > i && given.contains(v)) {
      continue
    }
    let target = if orbit.length() == 1 {
      map.project(p)
    } else {
      let copies = []
      for k, v in orbit {
        if given.get(v) is Some(q) {
          copies.push((k, q))
        }
      }
      map.mean(copies).unwrap_or(p)
    }
    for k, v in orbit {
      targets[v] = map.point(target, k)
    }
  }
}

///|
/// As `insert_edge_ring`, and the mirror image of the ring unless it is its own.
pub fn Cage::insert_mirrored_edge_ring(
  self : Cage,
  seed : (Int32, Int32),
  fraction : Double,
  symmetry : Symmetry,
) -> (Cage, Array[(Int32, Int32)]) raise FormError {
  let (first, seams) = self.insert_edge_ring(seed, fraction)
  let own = try symmetry.rederive(first) catch {
    FormError(_) => false
  } noraise {
    _ => true
  }
  if own {
    return (first, seams)
  }
  // The ring only adds points at the end, so the partners hold in `first` too.
  let (low, high) = if seed.0 < seed.1 { seed } else { (seed.1, seed.0) }
  let a = symmetry.image(low)
  let b = symmetry.image(high)
  let edges = first.topology()
  let has = (a, b) => edges.edge(a, b) is Some(_)
  let ((a, b), fraction) = if has(a, b) {
    ((a, b), fraction)
  } else {
    // The ring crosses the plane and comes back against its own direction. It has cut this edge at
    // `fraction` from `b`; the image belongs at `fraction` from `a`, in the longer part.
    let mut cut = self.points.length()
    while cut < first.points.length() && !(has(a, cut) && has(b, cut)) {
      cut += 1
    }
    if cut == first.points.length() {
      refuse("missing inserted endpoint")
    }
    if fraction < 0.5 {
      ((a, cut), fraction / (1.0 - fraction))
    } else {
      ((b, cut), (1.0 - fraction) / fraction)
    }
  }
  let (out, seams) = first.insert_edge_ring(
    (a, b),
    if a < b {
      fraction
    } else {
      1.0 - fraction
    },
  )
  let again = symmetry.rederive(out)
  // The second ring may have cut new edges of the first, so those of the first are the images.
  let keys : Map[Int64, Unit] = Map([])
  for e in seams {
    keys[key(e.0, e.1)] = ()
    keys[key(again.image(e.0), again.image(e.1))] = ()
  }
  let seams = sorted_keys(keys).map(ends)
  // The sharpness of a point must be exactly its image's.
  let sharpness : Map[Int32, Double] = Map([])
  for c in out.vertex_creases {
    sharpness[c.vertex] = c.sharpness
  }
  let vertex_creases = out.vertex_creases.map(c => {
    let from = @cmp.minimum(again.image(c.vertex), c.vertex)
    { ..c, sharpness: sharpness.get(from).unwrap_or(c.sharpness), }
  })
  ({ ..out, vertex_creases, }, seams)
}
