// Ported from solidcore-meshfit's mesh_reconstruction/curves.rs: outlines whose round parts are
// circles that some flat face of the whole mesh shows, however the triangles divide them here.

///|
priv struct Circle {
  center : Vec2
  radius : Double
}

///|
/// The outlines of the mesh's flat faces at one height above the plane.
fn Mesh::section(
  self : Mesh,
  plane : Plane,
  height : Double,
  near : Double,
) -> Array[Array[Vec2]]? {
  let axis = plane.normal()
  let on = self.points.map(p => (p.dot(axis) - height).abs() <= near * 3.0)
  let edges : Map[Int64, Int32] = Map([])
  for t in self.triangles {
    if on[t.0] && on[t.1] && on[t.2] {
      for s in sides(t) {
        let e = edge(s.0, s.1)
        edges[e] = edges.get_or_default(e, 0) + 1
      }
    }
  }
  let beside : Map[Int32, Array[Int32]] = Map([])
  for e, count in edges {
    if count == 2 {
      continue
    }
    if count != 1 {
      return None
    }
    let (a, b) = ((e >> 32).to_int(), (e & 0xFFFFFFFFL).to_int())
    for way in [(a, b), (b, a)] {
      match beside.get(way.0) {
        Some(list) => list.push(way.1)
        None => beside[way.0] = [way.1]
      }
    }
  }
  if beside.is_empty() || beside.length() > MAX_BOUNDARY {
    return None
  }
  let rim : Rim = Map([])
  for v, list in beside {
    guard list is [a, b] && a != b else { return None }
    rim[v] = (a.min(b), a.max(b))
  }
  guard chains(rim, self.points.map(p => plane.to_local(p))) is Some(out) &&
    out.length() <= MAX_LOOPS else {
    return None
  }
  Some(out)
}

///|
/// The circles on the mesh's flat faces across the axis, seen along it.
fn Mesh::circles(
  self : Mesh,
  axis : Vec3,
  tolerance : Double,
  near : Double,
) -> Array[Circle] {
  guard across(@values.vec3(0.0, 0.0, 0.0), axis) is Some(plane) else {
    return []
  }
  let heights = self.points.map(p => p.dot(axis))
  let levels = []
  for t in self.triangles {
    let (a, b, c) = (heights[t.0], heights[t.1], heights[t.2])
    if a.fmax(b).fmax(c) - a.fmin(b).fmin(c) <= near * 3.0 {
      levels.push((a + b + c) / 3.0)
    }
  }
  levels.sort()
  let kept : Array[Double] = []
  for h in levels {
    if !(kept.last() is Some(last) && h - last <= near * 3.0) {
      kept.push(h)
    }
  }
  let out : Array[Circle] = []
  if kept.length() > 64 {
    return out
  }
  for height in kept {
    guard self.section(plane, height, near) is Some(outlines) else { continue }
    for points in outlines {
      for s in fit_loop(points, tolerance, near).segs {
        if s is Arc(center~, radius~, ..) &&
          !out.any(c => {
            c.center.dist(center) <= near * 10.0 &&
            (c.radius - radius).abs() <= near * 10.0
          }) {
          out.push({ center, radius, })
          if out.length() > 128 {
            return []
          }
        }
      }
    }
  }
  out
}

///|
/// Some corners in order as an arc of the circle, if they are on it.
fn Circle::arc(
  self : Circle,
  points : ArrayView[Vec2],
  tolerance : Double,
  near : Double,
) -> Seg2? {
  guard points.length() >= 5 else { return None }
  let { center, radius, } = self
  let mut loose = 0.0
  for p in points {
    loose = loose.fmax((p.dist(center) - radius).abs())
  }
  let loose = loose + near * 10.0
  guard loose <= tolerance &&
    sweep_of(points, center, radius, loose, tolerance) is Some(sweep) else {
    return None
  }
  Some(Arc(center~, radius~, start=angle_of(points[0] - center), sweep~))
}

///|
/// Where two sides meet, near the corner given.
fn joint(a : Seg2, b : Seg2, near : Vec2, tolerance : Double) -> Vec2? {
  match (a, b) {
    (Line(..), Line(..)) => return Some(near)
    (Arc(center=c, radius=r, ..), Arc(center=d, radius=s, ..)) if c.dist(d) <
      1.0e-7 &&
      (r - s).abs() < 1.0e-7 => {
      guard (near - c).normalized() is Some(way) else { return None }
      return Some(c + way.scale(r))
    }
    _ => ()
  }
  let mut best = None
  for p in crossings(a, b) {
    if p.dist(near) <= tolerance &&
      !(best is Some(q) && near.dist(q) <= p.dist(near)) {
      best = Some(p)
    }
  }
  best
}

///|
/// The outline through some corners, its round parts on the circles given.
fn fitted(
  points : Array[Vec2],
  circles : Array[Circle],
  tolerance : Double,
  near : Double,
) -> Loop2 {
  let plain = fit_loop(points, tolerance, near)
  if points.length() < 5 || circles.is_empty() {
    return plain
  }
  let points = straight_corners(points, near)
  let n = points.length()
  let ring = from_sharpest(points)
  for circle in circles {
    if circle.arc(ring, tolerance, near)
      is Some(Arc(center~, radius~, sweep~, ..)) &&
      (sweep.abs() - 2.0 * PI).abs() < 1.0e-5 {
      return Loop2::circle(center, radius)
    }
  }
  let mut at = 0
  let mut work = 0
  let segs = []
  let corners = []
  while at < n {
    let mut best : (Int32, Seg2)? = None
    for circle in circles {
      for end in (at + 4)..<=n {
        work += (end - at + 1) * 2
        if work > 4_000_000 {
          return plain
        }
        guard circle.arc(ring[at:end + 1], tolerance, near) is Some(arc) else {
          break
        }
        if !(best is Some(old) && old.0 >= end) {
          best = Some((end, arc))
        }
      }
    }
    corners.push(ring[at])
    if best is Some((end, arc)) {
      segs.push(arc)
      at = end
    } else {
      segs.push(Line(a=ring[at], b=ring[at + 1]))
      at += 1
    }
  }
  let m = segs.length()
  let joints = []
  for i, corner in corners {
    guard joint(segs[(i + m - 1) % m], segs[i], corner, tolerance) is Some(p) else {
      return plain
    }
    joints.push(p)
  }
  let out = []
  for i, s in segs {
    let (a, b) = (joints[i], joints[(i + 1) % m])
    if s is Arc(center~, radius~, sweep~, ..) {
      let (start, end) = (angle_of(a - center), angle_of(b - center))
      let sweep = if sweep > 0.0 {
        round_turn(end - start)
      } else {
        -round_turn(start - end)
      }
      out.push(Seg2::Arc(center~, radius~, start~, sweep~))
    } else {
      out.push(Seg2::Line(a~, b~))
    }
  }
  { segs: out, }
}

///|
/// Whether the corners given, and all between them, are on one of the walls seen from above.
fn on_walls(
  points : ArrayView[Vec2],
  walls : Array[Seg2],
  tolerance : Double,
) -> Bool {
  walls.any(wall => {
    match wall {
      Line(a~, b~) => points.iter().all(p => off_line(a, b, p) <= tolerance)
      Arc(center~, radius~, start~, sweep~) => {
        if points.iter().any(p => p.dist(center) > radius + tolerance) ||
          off_all(points, center) < radius - tolerance {
          return false
        }
        let mut turn = 0.0
        for s in walls {
          if s is Arc(center=c, radius=r, sweep=w, ..) &&
            c.dist(center) < 1.0e-8 &&
            (r - radius).abs() < 1.0e-8 {
            turn += w.abs()
          }
        }
        if turn >= 2.0 * PI - 1.0e-8 {
          return true
        }
        if points.iter().any(p => wall.distance_to(p) > tolerance) {
          return false
        }
        let slack = tolerance / radius.fmax(tolerance)
        let mut least = 1.0 / 0.0
        let mut most = -1.0 / 0.0
        for p in points {
          let from = angle_of(p - center) - start
          let mut angle = round_turn(if sweep > 0.0 { from } else { -from })
          if angle > 2.0 * PI - slack {
            angle -= 2.0 * PI
          }
          if angle < -slack || angle > sweep.abs() + slack {
            return false
          }
          least = least.fmin(angle)
          most = most.fmax(angle)
        }
        most - least <= PI / 6.0 + slack
      }
      _ => false
    }
  })
}

///|
/// How far a point is from a side or a triangle; 0 inside it.
fn off_all(points : ArrayView[Vec2], from : Vec2) -> Double {
  let n = points.length()
  let mut least = 1.0 / 0.0
  let mut left = 0
  let mut right = 0
  for i, a in points {
    let b = points[(i + 1) % n]
    least = least.fmin(off_line(a, b, from))
    let turn = (b - a).cross(from - a)
    if turn >= 0.0 {
      left += 1
    }
    if turn <= 0.0 {
      right += 1
    }
  }
  if n == 3 && (left == 3 || right == 3) && left + right < 6 {
    0.0
  } else {
    least
  }
}

///|
/// As `extrusion`, its round walls on the circles given, however the triangles divide them.
fn Mesh::round_extrusion(
  self : Mesh,
  axis : Vec3,
  tolerance : Double,
  circles : Array[Circle],
) -> (@brep.Brep, Double)? {
  guard !circles.is_empty() else { return None }
  let (lo, hi) = reach(self.points, axis)
  let size = extent(self.points)
  let near = near_for(size, tolerance)
  guard hi - lo > near &&
    across(axis.scale(lo), axis) is Some(plane) &&
    self.section(plane, lo, near) is Some(lower) &&
    self.section(plane, hi, near) is Some(upper) &&
    lower.length() == upper.length() else {
    return None
  }
  let a = lower.map(c => fitted(c, circles, tolerance, near))
  let b = upper.map(c => fitted(c, circles, tolerance, near))
  let count = (loops : Array[Loop2]) => {
    loops.fold(init=0, (n, lp) => n + lp.segs.length())
  }
  let loops = if count(a) <= count(b) { a } else { b }
  let walls = loops.iter().flat_map(lp => lp.segs.iter()).to_array()
  if walls.length() > 128 ||
    self.triangles.length().to_int64() * walls.length().to_int64() > 4_000_000L {
    return None
  }
  // Every outline of either end is one of these, each of a different one.
  let matched = []
  for k, end in [lower, upper] {
    let used : Set[Int32] = Set([])
    for raw in end {
      let found = []
      for i, lp in loops {
        let mut whole = true
        for j in 0..<raw.length() {
          if !on_walls(
              [raw[j], raw[(j + 1) % raw.length()]],
              lp.segs,
              tolerance,
            ) {
            whole = false
            break
          }
        }
        if whole {
          found.push(i)
        }
      }
      guard found is [i] && !used.contains(i) else { return None }
      used.insert(i)
      if k == 0 {
        matched.push(loops[i])
      }
    }
  }
  let heights = self.points.map(p => p.dot(axis))
  let flat = self.points.map(p => plane.to_local(p))
  for t in self.triangles {
    let level = (h : Double) => {
      (heights[t.0] - h).abs() <= near * 3.0 &&
      (heights[t.1] - h).abs() <= near * 3.0 &&
      (heights[t.2] - h).abs() <= near * 3.0
    }
    if !level(lo) &&
      !level(hi) &&
      !on_walls([flat[t.0], flat[t.1], flat[t.2]], walls, tolerance) {
      return None
    }
  }
  let raw = lower.map(c => Loop2::polygon(c))
  guard apart(raw, near) &&
    apart(matched, near) &&
    nest(raw, matched) is Some(regions) &&
    carried(plane, regions, hi - lo) is Some(body) &&
    volume_of(body) is Some(volume) else {
    return None
  }
  let band = round(loops) * (hi - lo) * tolerance + near * size * size
  if (volume - self.volume()).abs() <= band {
    Some((body, volume))
  } else {
    None
  }
}
