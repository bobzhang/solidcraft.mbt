// Where the paired points of a cage go. Ported from
// `solidcore/crates/cad-geom/src/cage_symmetry/settling.rs`.

///|
/// Points of a group this close to the plane or the axis would end in one place.
const APART : Double = 2.0e-6

///|
/// An edge that turns this far round the axis runs across it.
const ACROSS : Double = 2.356194490192345

///|
/// Why the points can't be settled, with the number of groups.
priv enum Unsettled {
  /// They end on the plane or the axis, or on the wrong side of the plane.
  Unplaced(Int32)
  /// The cage folds where these groups were placed by their neighbours.
  Folds(Int32)
}

///|
/// A point and its copies, from partner to partner.
fn group_of(partners : Array[Int32], first : Int32) -> Array[Int32] {
  let out = [first]
  let mut v = partners[first]
  while v != first {
    out.push(v)
    v = partners[v]
  }
  out
}

///|
/// All groups, each from its first point on.
fn groups_of(partners : Array[Int32]) -> Array[Array[Int32]] {
  let seen = Array::make(partners.length(), false)
  let out = []
  for first, done in seen {
    if !done {
      let group = group_of(partners, first)
      for v in group {
        seen[v] = true
      }
      out.push(group)
    }
  }
  out
}

///|
/// The places that are symmetric. A point on the plane or the axis goes onto it, any other group
/// to the middle of its `kept` copies. When that is on the wrong side of the plane, or on the
/// axis, the kept copy has strayed; its neighbours place it instead.
fn settled(
  cage : Cage,
  map : @geom.SymmetryMap,
  pairing : Pairing,
  kept : Array[Bool],
) -> Result[Array[@values.Vec3], Unsettled] {
  let placed = (v : Int32, p : @values.Vec3) => {
    match map {
      Mirror(plane) =>
        if pairing.upper[v] {
          plane.height(p) > APART
        } else {
          plane.height(p) < -APART
        }
      Circular(_) => map.distance(p) > APART
    }
  }
  let out : Array[@values.Vec3?] = Array::make(cage.points.length(), None)
  let spread = (group : Array[Int32], p : @values.Vec3) => {
    for k, v in group {
      out[v] = Some(map.point(p, k))
    }
  }
  let mut strays = []
  for group in groups_of(pairing.partners) {
    if group is [v] {
      spread(group, map.project(cage.points[v]))
      continue
    }
    // From the first kept copy on.
    let first = group.search_by(v => kept[v]).unwrap_or(0)
    let group = turned(group, first)
    let copies = []
    for k, v in group {
      if kept[v] {
        copies.push((k, cage.points[v]))
      }
    }
    match map.mean(copies) {
      Some(p) if placed(group[0], p) => spread(group, p)
      _ => strays.push(group)
    }
  }
  let strayed = strays.length()
  while !strays.is_empty() {
    let left = []
    for group in strays {
      let mut place = None
      for k in 0..<map.order() {
        if beside(out, cage, map, pairing, group, k) is Some(p) &&
          placed(group[0], p) {
          place = Some(p)
          break
        }
      }
      match place {
        Some(p) => spread(group, p)
        None => left.push(group)
      }
    }
    if left.length() == strays.length() {
      return Err(Unplaced(left.length()))
    }
    strays = left
  }
  let points = Array::makei(out.length(), v => out[v].unwrap_or(cage.points[v]))
  if strayed > 0 && folded(cage, map, pairing.partners, points) {
    return Err(Folds(strayed))
  }
  Ok(points)
}

///|
/// Where copy `k` of a group puts its first point: carried back, and moved as the neighbours'
/// carried-back copies have to move to where those are settled. Of their moves the one nearest to
/// all others counts, so one neighbour that was pulled away doesn't.
fn beside(
  out : Array[@values.Vec3?],
  cage : Cage,
  map : @geom.SymmetryMap,
  pairing : Pairing,
  group : Array[Int32],
  k : Int32,
) -> @values.Vec3? {
  if k >= group.length() {
    return None
  }
  let partners = pairing.partners
  let back = (v : Int32) => map.point(cage.points[v], map.order() - k)
  let moves = []
  for w in pairing.neighbours[group[0]] {
    if partners[w] != w && out[w] is Some(to) {
      let mut copy = w
      for _ in 0..<k {
        copy = partners[copy]
      }
      moves.push(to - back(copy))
    }
  }
  let mut by = None
  let mut least = @double.infinity
  for a in moves {
    let mut apart = 0.0
    for b in moves {
      apart += a.dist(b)
    }
    if by is None || apart < least {
      by = Some(a)
      least = apart
    }
  }
  by.map(by => back(group[k]) + by)
}

///|
/// Whether a face points the other way than every copy of it did, an edge runs across the axis, or
/// the axis passes through a face that isn't its own copy. A face whose corners are the copies of
/// one point is a regular polygon round the axis wherever that point is: it can't fold. Faces
/// aren't tested against each other, so copies that overlap elsewhere aren't found.
fn folded(
  cage : Cage,
  map : @geom.SymmetryMap,
  partners : Array[Int32],
  after : Array[@values.Vec3],
) -> Bool {
  let area = (points : Array[@values.Vec3], face : Array[Int32]) => {
    @geom.Ring::new(face.map(v => points[v])).area_vector()
  }
  let axis = match map {
    Circular(axis) => Some(axis)
    Mirror(_) => None
  }
  let turn = (axis : @geom.CircularAxis, p, q) => {
    wrapped(axis.angle(p) - axis.angle(q) + PI, TAU) - PI
  }
  let across = (p, q) => {
    axis is Some(axis) &&
    axis.sectors() > 2 &&
    map.distance(p) > APART &&
    map.distance(q) > APART &&
    turn(axis, p, q).abs() > ACROSS
  }
  let regular = (face : Array[Int32]) => {
    axis is Some(_) &&
    face.length() == map.order() &&
    group_of(partners, face[0]).filter(v => face.contains(v)).length() ==
    face.length()
  }
  // The axis passes through the face clear of its edges: its corners lead once round the axis.
  // Every copy then passes through the same point of the axis, so the face has to be its own.
  let pierced = (face : Array[Int32]) => {
    guard axis is Some(axis) else { return false }
    let out = (p : @values.Vec3) => p - map.project(p)
    let mut round = 0.0
    for i, v in face {
      let p = after[v]
      let q = after[face[(i + 1) % face.length()]]
      if !(@values.vec3(0, 0, 0).dist_to_segment(out(p), out(q)) > APART) {
        return false
      }
      round += turn(axis, q, p)
    }
    round.abs() > PI && !face.all(v => face.contains(partners[v]))
  }
  cage.faces.any(face => {
    let now = area(after, face)
    let mut copy = face
    let mut over = true
    for k in 0..<map.order() {
      let before = map.vector(area(cage.points, copy), map.order() - k)
      copy = copy.map(v => partners[v])
      // A mirror reverses the corners of the copy.
      let sign = if k == 1 && axis is None { -1.0 } else { 1.0 }
      if !(before.dot(now) * sign < 0.0) {
        over = false
        break
      }
    }
    if over && !regular(face) {
      return true
    }
    for i, v in face {
      if across(after[v], after[face[(i + 1) % face.length()]]) {
        return true
      }
    }
    pierced(face)
  })
}
