// `crates/sketch/src/profiles.rs`: joining the ends of lines and arcs that lie a little
// apart (`merge_nearby_endpoints`).

///|
/// The line or circle a profile line or arc lies on, from its exact geometry.
priv enum Carrier {
  Line(a~ : @values.Vec2, b~ : @values.Vec2)
  Circle(c~ : @values.Vec2, r~ : Double)
}

///|
fn Carrier::of(d : Drawing, ci : Int32) -> Carrier? {
  match d.curves.get(ci) {
    Some({ kind: Line(a~, b~), .. }) =>
      match d.two_points(a, b) {
        Some((a, b)) if a.dist(b) > MERGE_TOL => Some(Line(a~, b~))
        _ => None
      }
    Some({ kind: Arc(c~, a~, b~), .. }) =>
      match d.arc(c, a, b) {
        Some(Arc(center~, radius~, ..)) if center.is_finite() &&
          is_finite(radius) => Some(Circle(c=center, r=radius))
        _ => None
      }
    _ => None
  }
}

///|
fn Carrier::distance(self : Carrier, p : @values.Vec2) -> Double {
  match self {
    Line(a~, b~) => {
      let d = b - a
      (d.cross(p - a) / d.len().fmax(1.0e-12)).abs()
    }
    Circle(c~, r~) => (p.dist(c) - r).abs()
  }
}

///|
/// Whether the end `p` of a curve lying on `pc` and the end `q` of another curve lying on
/// `qc` meet where the two curves touch: each end lies on the other's line or circle. Two
/// lines never meet this way (an end slides freely along a line it lies on, so ends on a
/// common line can be genuinely apart), nor do two arcs of one circle.
fn ends_on_each_other(
  p : @values.Vec2,
  pc : Carrier,
  q : @values.Vec2,
  qc : Carrier,
) -> Bool {
  let distinct = match (pc, qc) {
    (Line(..), Line(..)) => false
    (Circle(c~, r~), Circle(c=c2, r=r2)) =>
      !same_circle(c, r, c2, r2, MERGE_TOL)
    _ => true
  }
  distinct &&
  qc.distance(p) <= ON_CARRIER_TOL &&
  pc.distance(q) <= ON_CARRIER_TOL
}

///|
/// The ends of an island's lines and arcs, with the points they end at numbered from 0 in
/// the order of the sketch. (The original keeps a list as long as the sketch's points for
/// every island; numbering an island's own keeps many islands linear.)
priv struct IslandEnds {
  points : Array[@values.Vec2]
  /// (point, curve), the point by its number here.
  ends : Array[(Int32, Int32)]
  /// The number here of a point of the sketch.
  number : Map[Int32, Int32]
}

///|
/// The two ends of each line and arc of `island` that can bound a profile.
fn IslandEnds::of(d : Drawing, island : Array[Int32]) -> IslandEnds {
  let ends = []
  for ci in island {
    if d.curves.get(ci)
      is Some({ kind: Line(a~, b~) | Arc(a~, b~, ..), drawn: true, .. }) {
      ends.push((a, ci))
      ends.push((b, ci))
    }
  }
  let ids = ends.map(e => e.0)
  ids.sort()
  let number = Map([])
  let points = []
  for id in ids {
    if !number.contains(id) && d.point(id) is Some(p) {
      number[id] = points.length()
      points.push(p)
    }
  }
  let known = []
  for e in ends {
    if number.get(e.0) is Some(k) {
      known.push((k, e.1))
    }
  }
  { points, ends: known, number, }
}

///|
/// The nearest other end of an end: how far, and which (none when two are as near).
priv struct Nearest {
  mut distance : Double
  mut other : Int32?
}

///|
/// Joins line and arc ends that lie close together: within `ENDPOINT_JOIN_TOL`, or within
/// `TANGENT_JOIN_TOL` where each end lies on the other curve (`ends_on_each_other`).
/// Returns false when there were too many ends close together to look at them all (nothing
/// is joined then).
fn merge_nearby_endpoints(
  d : Drawing,
  island : IslandEnds,
  groups : Array[Int32],
  max_edges : Int32,
) -> Bool {
  let tol = TANGENT_JOIN_TOL
  let carriers : Map[Int32, Carrier?] = Map([])
  // Per curve: its first two ends and how many it has; a curve with exactly two connects
  // them.
  let curve_ends : Map[Int32, (Int32, Int32, Int32)] = Map([])
  for e in island.ends {
    let (point, curve) = e
    match curve_ends.get(curve) {
      None => {
        carriers[curve] = Carrier::of(d, curve)
        curve_ends[curve] = (point, point, 1)
      }
      Some((a, b, count)) =>
        curve_ends[curve] = (a, if count == 1 { point } else { b }, count + 1)
    }
  }
  let connected : @hashset.HashSet[(Int32, Int32)] = @hashset.HashSet([])
  for _, e in curve_ends {
    if e.2 == 2 {
      connected.insert(ordered(e.0, e.1))
    }
  }
  // Each cell's ends seen so far: every point once, with the curves that end at it, so
  // that a point many curves share skips its own ends in one step instead of one per pair
  // of them.
  let grid : Map[(Int64, Int64), Array[(Int32, Array[Int32])]] = Map([])
  let slot : Map[Int32, Array[Int32]] = Map([])
  let joins : Map[(Int32, Int32), Double] = Map([])
  let mut checks = 0L
  let limit = max_edges.to_int64() * 16L
  let check_limit = if limit < 16L { 16L } else { limit }
  for e in island.ends {
    let (point_index, curve_index) = e
    let point = island.points[point_index]
    if !point.is_finite() {
      continue
    }
    let (cx, cy) = cell_of(point, tol)
    for dx in -1L..<=1L {
      for dy in -1L..<=1L {
        guard grid.get((cx + dx, cy + dy)) is Some(candidates) else { continue }
        for candidate in candidates {
          let (other_index, other_curves) = candidate
          if other_index == point_index {
            continue
          }
          // One check per other curve end, as when each was its own entry.
          checks += other_curves.length().to_int64()
          if checks > check_limit {
            return false
          }
          let other = island.points[other_index]
          let distance = point.dist(other)
          let touching = () => {
            guard carriers.get(curve_index) is Some(Some(pc)) else {
              return false
            }
            other_curves.any(other_curve => {
              curve_index != other_curve &&
              carriers.get(other_curve) is Some(Some(qc)) &&
              ends_on_each_other(point, pc, other, qc)
            })
          }
          if distance <= ENDPOINT_JOIN_TOL || (distance <= tol && touching()) {
            let pair = ordered(point_index, other_index)
            joins[pair] = match joins.get(pair) {
              Some(best) => best.fmin(distance)
              None => distance
            }
          }
        }
      }
    }
    match slot.get(point_index) {
      Some(curves) => curves.push(curve_index)
      None => {
        let curves = [curve_index]
        slot[point_index] = curves
        grid.add_to((cx, cy), (point_index, curves))
      }
    }
  }
  join_unique_nearest(island.points.length(), joins, connected, groups)
  true
}

///|
fn ordered(a : Int32, b : Int32) -> (Int32, Int32) {
  if a <= b {
    (a, b)
  } else {
    (b, a)
  }
}

///|
/// Joins the pairs of `joins` that are each other's unique nearest end, then the third ends
/// at one corner.
fn join_unique_nearest(
  n : Int32,
  joins : Map[(Int32, Int32), Double],
  connected : @hashset.HashSet[(Int32, Int32)],
  groups : Array[Int32],
) -> Unit {
  let nearest : Array[Nearest] = Array::makei(n, _ => {
    distance: @double.infinity,
    other: None,
  })
  let tie_tolerance = MERGE_TOL * 1.0e-6
  let consider = (point : Int32, other : Int32, distance : Double) => {
    let best = nearest[point]
    if distance < best.distance - tie_tolerance {
      best.distance = distance
      best.other = Some(other)
    } else if (distance - best.distance).abs() <= tie_tolerance {
      best.other = None
    }
  }
  for pair, distance in joins {
    consider(pair.0, pair.1, distance)
    consider(pair.1, pair.0, distance)
  }
  // A third end at a corner (a line's end and two caps' arcs leaving it along the line) is
  // nobody's unique nearest end, and left out it cuts the other two curves a hair from the
  // corner. When every end it could join is already one corner, it joins that corner; an end
  // near two separate corners still stays open.
  let candidates : Array[Array[Int32]] = Array::makei(n, _ => [])
  for pair, _ in joins {
    if connected.contains(pair) {
      continue
    }
    let (a, b) = pair
    if nearest[a].other == Some(b) && nearest[b].other == Some(a) {
      @union_find.union(groups, a, b)
    }
    candidates[a].push(b)
    candidates[b].push(a)
  }
  for _ in 0..<4 {
    let mut joined = false
    for point, others in candidates {
      if others.length() < 2 {
        continue
      }
      let root = @union_find.find(groups, point)
      let first = @union_find.find(groups, others[0])
      if first != root && others.all(o => @union_find.find(groups, o) == first) {
        @union_find.union(groups, point, first)
        joined = true
      }
    }
    if !joined {
      break
    }
  }
}
