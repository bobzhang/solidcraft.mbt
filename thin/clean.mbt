// Whether a wall built from its own sides is sound, and which walls stand clear of each other.
// Ported from `chords_cross`, `chord_distance`, `outline_is_clean`, `arc_polyline_stray`,
// `touching_groups` and `keep_walls_apart` of `crates/sketch/src/thin.rs`. The original's sorted
// index of a chain's segments and its sweep over the walls' boxes only save time: here each is
// tried in turn.

///|
/// Whether segments `ab` and `cd` cross, each strictly between the other's ends.
fn chords_cross(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Bool {
  let side = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    (q - p).cross(r - p)
  }
  let d1 = side(c, d, a)
  let d2 = side(c, d, b)
  let d3 = side(a, b, c)
  let d4 = side(a, b, d)
  ((d1 > 0.0 && d2 < 0.0) || (d1 < 0.0 && d2 > 0.0)) &&
  ((d3 > 0.0 && d4 < 0.0) || (d3 < 0.0 && d4 > 0.0))
}

///|
/// The distance between segments `ab` and `cd` (0 where they cross).
fn chord_distance(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Double {
  if chords_cross(a, b, c, d) {
    return 0.0
  }
  let to = (p : @values.Vec2, s : @values.Vec2, e : @values.Vec2) => {
    let v = e - s
    let len2 = v.len2()
    let t = if len2 > 0.0 {
      clamp((p - s).dot(v) / len2, 0.0, 1.0)
    } else {
      0.0
    }
    p.dist(s + v.scale(t))
  }
  fmin(fmin(fmin(to(a, c, d), to(b, c, d)), to(c, a, b)), to(d, a, b))
}

///|
/// A chord of an outline: its ends, its loop, and where along the loop it starts and ends.
priv struct Chord {
  a : @values.Vec2
  b : @values.Vec2
  ring : Int32
  from : Double
  to : Double
}

///|
/// Whether a chain's wall built from its two sides is a sound outline: it runs the right way
/// round, every offset keeps its distance from the chain, and no two parts of it cross or come
/// within `CLEAR_GAP` of each other. `sides` are the left and right side with the wall's
/// thickness there.
fn outline_is_clean(
  chain : Chain,
  region : @values.Region2,
  sides : Array[(Side, Double)],
) -> Bool {
  let outer = region.outer.signed_area()
  if !(outer > 1.0e-10 && region.area() > 1.0e-10) {
    return false
  }
  for hole in region.holes {
    let area = hole.signed_area()
    if !(area < 0.0 && -area < outer) ||
      !(hole.segs is [s, ..] && region.outer.contains(s.start())) {
      return false
    }
  }
  // Clearance: a side that folded through the wall, or was cut at the wrong crossing, comes
  // nearer the chain than the wall is thick.
  let near = chain.segs.map(s => (s, s.bounds()))
  for entry in sides {
    let (side, d) = entry
    let least = d - 10.0 * FIT_TOL
    if least <= 0.0 {
      continue
    }
    for k, piece in side.pieces {
      if !side.offset[k] {
        continue
      }
      for t in [0.1, 0.3, 0.5, 0.7, 0.9] {
        let p = piece.point_at(t)
        if !p.is_finite() ||
          near.any(x => {
            x.1.inflated(d + 1.0e-3).contains(p) &&
            x.0.point_at(x.0.closest_param(p)).dist(p) < least
          }) {
          return false
        }
      }
    }
  }
  // Crossings and near-touches, on chords within `FIT_TOL` of the outline.
  let chords : Array[Chord] = []
  let lengths = []
  for ring, lp in region.loops() {
    let mut along = 0.0
    for seg in lp.segs {
      let pts = seg.polyline(FIT_TOL)
      for i in 0..<(pts.length() - 1) {
        let a = pts[i]
        let b = pts[i + 1]
        let len = a.dist(b)
        if len.is_nan() || len.is_inf() {
          return false
        }
        if len > 0.0 {
          chords.push({ a, b, ring, from: along, to: along + len, })
          along += len
        }
      }
    }
    lengths.push(along)
  }
  stable_sort(chords, (a, b) => {
    total_cmp(fmin(a.a.x, a.b.x), fmin(b.a.x, b.b.x))
  })
  let mut work = 0
  for i, one in chords {
    let right = fmax(one.a.x, one.b.x) + CLEAR_GAP
    let low = fmin(one.a.y, one.b.y) - CLEAR_GAP
    let high = fmax(one.a.y, one.b.y) + CLEAR_GAP
    for k in (i + 1)..<chords.length() {
      let other = chords[k]
      if fmin(other.a.x, other.b.x) > right {
        break
      }
      work += 1
      if work > MAX_CHECK_WORK {
        return false
      }
      if fmin(other.a.y, other.b.y) > high || fmax(other.a.y, other.b.y) < low {
        continue
      }
      // How far apart along their loop (the shorter way round).
      let along = if one.ring == other.ring {
        let (first, second) = if one.from <= other.from {
          (one, other)
        } else {
          (other, one)
        }
        fmin(second.from - first.to, lengths[one.ring] - second.to + first.from)
      } else {
        @double.infinity
      }
      if along <= 0.0 {
        // One follows the other: they share an end.
        continue
      }
      let meet = if along <= CLEAR_SKIP {
        chords_cross(one.a, one.b, other.a, other.b)
      } else {
        chord_distance(one.a, one.b, other.a, other.b) <= CLEAR_GAP
      }
      if meet {
        return false
      }
    }
  }
  true
}

///|
/// How far a region's polylines may stray from its arcs, however fine a tolerance they are asked
/// for.
fn arc_polyline_stray(region : @values.Region2) -> Double {
  let mut most = 0.0
  for l in region.loops() {
    for s in l.segs {
      guard s is Arc(..) else { continue }
      let pts = s.polyline(0.0)
      let n = (if pts.length() < 2 { 1 } else { pts.length() - 1 }).to_double()
      for i in 0..<(pts.length() - 1) {
        let mid = pts[i].lerp(pts[i + 1], 0.5)
        most = fmax(most, s.point_at((i.to_double() + 0.5) / n).dist(mid))
      }
    }
  }
  most
}

///|
/// Leaves only walls that stand clear of every other chain's wall built from their own sides:
/// chains whose walls could reach each other are built that way only when all of them are and no
/// two of their walls come within `CLEAR_GAP` of each other. The rest are cleared, for the union
/// to build together.
fn keep_walls_apart(
  chains : Array[Chain],
  direct : Array[@values.Region2?],
  thickness : Double,
) -> Unit {
  let n = chains.length()
  if n < 2 || direct.length() != n {
    return
  }
  let reach = chains.map(c => {
    c.segs
    .fold(init=@geom.aabb2_empty, (all, s) => all.union(s.bounds()))
    .inflated(MITRE_LIMIT * thickness + 2.0e-3)
  })
  // Boxes are in one group when they meet, directly or through others.
  let group = Array::makei(n, k => k)
  let root = (k : Int32) => {
    let mut at = k
    while group[at] != at {
      group[at] = group[group[at]]
      at = group[at]
    }
    at
  }
  let pairs = []
  for i in 0..<n {
    for j in (i + 1)..<n {
      if reach[i].meets(reach[j]) {
        pairs.push((i, j))
        let a = root(i)
        let b = root(j)
        if a != b {
          group[b] = a
        }
      }
    }
  }
  let together = Array::make(n, false)
  for k, wall in direct {
    if wall is None {
      together[root(k)] = true
    }
  }
  let strays : Array[Double?] = Array::make(n, None)
  let stray = (k : Int32, wall : @values.Region2) => {
    match strays[k] {
      Some(s) => s
      None => {
        let s = arc_polyline_stray(wall)
        strays[k] = Some(s)
        s
      }
    }
  }
  for pair in pairs {
    let (i, j) = pair
    let g = root(i)
    if !together[g] && direct[i] is Some(a) && direct[j] is Some(b) {
      together[g] = !@profile.regions_apart(
        [a, b],
        CLEAR_GAP + stray(i, a) + stray(j, b),
      )
    }
  }
  for k in 0..<n {
    if together[root(k)] {
      direct[k] = None
    }
  }
}
