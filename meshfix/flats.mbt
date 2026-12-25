// Ported from solidcore-faceted's faceted_exchange/repair.rs (`unfold`, `lay_flat`,
// `flat_pieces`, `remove_debris`): surfaces that fold back over themselves, sheets with a back of
// their own, and loose scraps.

///|
/// Whether a triangle lies in a plane.
fn lies_in(points : Array[Vec3], t : Tri, origin : Vec3, n : Vec3) -> Bool {
  let off = (c : Int32) => (points[c] - origin).dot(n).abs()
  off(t.0) <= SLIVER && off(t.1) <= SLIVER && off(t.2) <= SLIVER
}

///|
/// The pairs of triangles in one plane that face opposite ways across an edge.
fn folds(
  points : Array[Vec3],
  triangles : Array[Tri],
  along : Map[(Int32, Int32), Int32],
) -> Array[(Int32, Int32, Int64)] {
  let normals = triangles.map(t => direction(area(points, t)))
  let found = []
  for i, t in triangles {
    guard normals[i] is Some(n) else { continue }
    for s in sides(t) {
      if along.get((s.1, s.0)) is Some(j) &&
        normals[j] is Some(m) &&
        m.dot(n) < 0.0 &&
        lies_in(points, triangles[j], points[t.0], n) {
        found.push((i, j, edge(s.0, s.1)))
      }
    }
  }
  found
}

///|
const MOST_FOLD_RINGS : Int32 = 6

///|
const MOST_PATCH : Int32 = 256

///|
/// Where the surface folds back on itself in a plane, the flat patch round the fold is laid again
/// over its rim. Gives how many were.
fn unfold(
  points : Array[Vec3],
  triangles : Array[Tri],
  made : Array[(Tri, Tri)],
) -> Int32 {
  let mut unfolded = 0
  for _ in 0..<MOST_ROUNDS {
    let along = along(triangles)
    let folds = folds(points, triangles, along)
    if folds.is_empty() {
      break
    }
    let uses = edge_counts(triangles)
    let around = around(triangles)
    let taken = Array::make(triangles.length(), false)
    let added = []
    let known = unfolded
    for fold in folds {
      let (seed, other, between) = fold
      guard other > seed && uses.get_or_default(between, 0) == 2 && !taken[seed] else {
        continue
      }
      let t = triangles[seed]
      guard direction(area(points, t)) is Some(n) else { continue }
      // The patch grows ring by ring until it can be laid.
      let patch : Map[Int32, Unit] = Map([])
      patch[seed] = ()
      let mut fill : Array[Tri] = []
      for _ in 0..<MOST_FOLD_RINGS {
        let ring : Map[Int32, Unit] = Map([])
        for f, _ in patch {
          for s in sides(triangles[f]) {
            if along.get((s.1, s.0)) is Some(j) &&
              !patch.contains(j) &&
              !taken[j] &&
              lies_in(points, triangles[j], points[t.0], n) {
              ring[j] = ()
            }
          }
        }
        if ring.is_empty() || patch.length() + ring.length() > MOST_PATCH {
          break
        }
        for f, _ in ring {
          patch[f] = ()
        }
        fill = lay_flat(points, triangles, patch, uses, around)
        if !fill.is_empty() {
          break
        }
      }
      guard !fill.is_empty() else { continue }
      let mut facing = @values.vec3(0.0, 0.0, 0.0)
      for t in fill {
        facing = facing + area(points, t)
      }
      for f, _ in patch {
        taken[f] = true
        let t = triangles[f]
        let looks = area(points, t).dot(facing)
        guard looks != 0.0 && @values.is_finite(looks) else { continue }
        for new in fill {
          if sorted(new) != sorted(t) {
            made.push((t, if looks > 0.0 { new } else { turned(new) }))
          }
        }
      }
      added.append(fill)
      unfolded += 1
    }
    if unfolded == known {
      break
    }
    keep(triangles, i => !taken[i])
    triangles.append(added)
  }
  unfolded
}

///|
/// A flat patch that folds, laid again over its rim, or nothing where that can't be done: the rim
/// must be one loop, the corners inside it the patch's own, and every new edge new to the mesh.
fn lay_flat(
  points : Array[Vec3],
  triangles : Array[Tri],
  patch : Map[Int32, Unit],
  uses : Map[Int64, Int32],
  around : Map[Int32, Array[Int32]],
) -> Array[Tri] {
  let members = patch.keys().map(f => triangles[f]).collect()
  let mut total = @values.vec3(0.0, 0.0, 0.0)
  for t in members {
    total = total + area(points, t)
  }
  guard direction(total) is Some(n) &&
    members.any(t => area(points, t).dot(n) <= 0.0) else {
    return []
  }
  let inside = along(members)
  let next : Map[Int32, Int32] = Map([])
  let mut start = -1
  for t in members {
    for s in sides(t) {
      if !inside.contains((s.1, s.0)) {
        if next.contains(s.0) {
          return []
        }
        next[s.0] = s.1
        if start < 0 || s.0 < start {
          start = s.0
        }
      }
    }
  }
  guard next.length() >= 3 else { return [] }
  let rim = [start]
  let on : Map[Int32, Unit] = Map([])
  on[start] = ()
  while next.get(rim[rim.length() - 1]) is Some(at) && !on.contains(at) {
    on[at] = ()
    rim.push(at)
  }
  guard rim.length() == next.length() &&
    next.get(rim[rim.length() - 1]) is Some(end) &&
    end == start else {
    return []
  }
  for t in members {
    for c in corners(t) {
      if !on.contains(c) && around[c].any(f => !patch.contains(f)) {
        return []
      }
    }
  }
  guard across(n) is Some((u, v)) else { return [] }
  let base = points[start]
  let flat = rim.map(c => {
    let p = points[c] - base
    (p.dot(u), p.dot(v))
  })
  let count = rim.length()
  let fill = ears_in_plane(flat, (i, j) => {
    (i + 1) % count != j &&
    (j + 1) % count != i &&
    uses.contains(edge(rim[i], rim[j]))
  })
  let laid = fill.map(t => (rim[t.0], rim[t.1], rim[t.2]))
  for t in laid {
    for s in sides(t) {
      let on_rim = next.get(s.0) is Some(to) && to == s.1
      if !on_rim && uses.contains(edge(s.0, s.1)) {
        return []
      }
    }
  }
  laid
}

///|
/// How high a triangle stands on its longest side; nothing for one that runs clockwise.
fn height(
  a : (Double, Double),
  b : (Double, Double),
  c : (Double, Double),
) -> Double {
  let long = @det.hypot(b.0 - a.0, b.1 - a.1)
    .fmax(@det.hypot(c.0 - b.0, c.1 - b.1))
    .fmax(@det.hypot(a.0 - c.0, a.1 - c.1))
  let area = twice(a, b, c)
  if long > 0.0 && area > 0.0 {
    area / long
  } else {
    0.0
  }
}

///|
/// A polygon cut into triangles, the best shaped first, with no new side that isn't allowed.
/// Nothing when it can't be.
fn ears_in_plane(
  polygon : Array[(Double, Double)],
  forbidden : (Int32, Int32) -> Bool,
) -> Array[Tri] {
  let open = Array::makei(polygon.length(), i => i)
  let found = []
  while open.length() > 3 {
    let count = open.length()
    let mut best = 0.0
    let mut at = -1
    for k in 0..<count {
      let i = open[(k + count - 1) % count]
      let j = open[k]
      let l = open[(k + 1) % count]
      let (a, b, c) = (polygon[i], polygon[j], polygon[l])
      let h = height(a, b, c)
      guard h > best && !forbidden(i, l) else { continue }
      let blocked = open.any(m => {
        m != i &&
        m != j &&
        m != l &&
        twice(a, b, polygon[m]) >= 0.0 &&
        twice(b, c, polygon[m]) >= 0.0 &&
        twice(c, a, polygon[m]) >= 0.0
      })
      if !blocked {
        best = h
        at = k
      }
    }
    guard at >= 0 else { return [] }
    found.push(
      (open[(at + count - 1) % count], open[at], open[(at + 1) % count]),
    )
    open.remove(at) |> ignore
  }
  guard height(polygon[open[0]], polygon[open[1]], polygon[open[2]]) > 0.0 else {
    return []
  }
  found.push((open[0], open[1], open[2]))
  found
}

///|
/// How far off its plane a corner of a flat piece may be, for each unit of the largest number in
/// play: a few times the rounding of a number.
const ROUNDING : Double = 1.7763568394002505e-15

///|
/// Which triangles are in a piece that is flat up to the rounding of its numbers: a sheet doubled
/// onto its own back.
fn flat_pieces(points : Array[Vec3], triangles : Array[Tri]) -> Array[Bool] {
  let piece = pieces(triangles, _ => true)
  let largest = Array::make(triangles.length(), -1.0)
  let plane : Array[(Vec3, Vec3)?] = Array::make(triangles.length(), None)
  for i, t in triangles {
    let doubled = area(points, t)
    let size = doubled.dot(doubled)
    if direction(doubled) is Some(n) && size > largest[piece[i]] {
      largest[piece[i]] = size
      plane[piece[i]] = Some((points[t.0], n))
    }
  }
  let off = Array::make(triangles.length(), false)
  for i, t in triangles {
    guard plane[piece[i]] is Some((origin, n)) else { continue }
    for c in corners(t) {
      let p = points[c]
      let d = p - origin
      let mut size = d.len()
      for x in [p.x, p.y, p.z, origin.x, origin.y, origin.z] {
        size = size.fmax(x.abs())
      }
      if d.dot(n).abs() > ROUNDING * size {
        off[piece[i]] = true
      }
    }
  }
  piece.map(of => plane[of] is Some(_) && !off[of])
}

///|
/// An open piece with less than this part of the whole area is a loose scrap.
const DEBRIS_SHARE : Double = 0.01

///|
/// Open pieces that are small beside the rest taken out, but not one with a corner in `stay`, nor
/// all there are. Gives how many went.
fn remove_debris(
  points : Array[Vec3],
  triangles : Array[Tri],
  stay : Map[Int32, Unit],
) -> Int32 {
  let uses = edge_counts(triangles)
  if uses.values().all(n => n == 2) {
    return 0
  }
  let piece = pieces(triangles, _ => true)
  let areas = Array::make(triangles.length(), 0.0)
  let open = Array::make(triangles.length(), false)
  let mut total = 0.0
  for i, t in triangles {
    let size = area(points, t).len() / 2.0
    areas[piece[i]] += size
    total += size
    for s in sides(t) {
      if uses.get_or_default(edge(s.0, s.1), 0) != 2 {
        open[piece[i]] = true
      }
    }
  }
  for i, t in triangles {
    if stay.contains(t.0) || stay.contains(t.1) || stay.contains(t.2) {
      open[piece[i]] = false
    }
  }
  let share = DEBRIS_SHARE * total
  let goes = (of : Int32) => open[of] && areas[of] < share
  if piece.all(goes) {
    return 0
  }
  let mut count = 0
  for i, of in piece {
    if i == of && goes(of) {
      count += 1
    }
  }
  keep(triangles, i => !goes(piece[i]))
  count
}
