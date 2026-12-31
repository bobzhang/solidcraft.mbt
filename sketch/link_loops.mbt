// The loops of a face's outline, and which loop of a new reading each one is. Ported from
// `crates/sketch/src/link_loops.rs`.

///|
/// One closed loop of an outline.
priv struct Boundary {
  curves : Array[Int32]
  shapes : Array[Shape]
  bounds : @geom.Aabb2
  /// How many other loops it lies in.
  depth : Int32
  /// How many lines, arcs and circles it has.
  signature : (Int32, Int32, Int32)
}

///|
/// For each point of two readings: the loops it is on, by their number in the new one, where it is
/// within them, and the lines that end at it.
priv struct Roles {
  old : Array[Array[Int32]]
  fresh : Array[Array[Int32]]
  old_at : Array[@values.Vec2]
  fresh_at : Array[@values.Vec2]
  /// The directions of the lines at each point as they run, and as they leave it.
  old_lines : LineRoles
  fresh_lines : LineRoles
}

///|
priv struct LineRoles {
  along : Array[Array[@values.Vec2]]
  leaving : Array[Array[@values.Vec2]]
}

///|
fn same_lines(a : Array[@values.Vec2], b : Array[@values.Vec2]) -> Bool {
  a.length() == b.length() && a.all(x => b.any(y => x.dot(y).abs() > 0.98))
}

///|
/// Whether lines leave two points the same ways, each direction of one matched with another of the
/// other. Never for more than 8 lines.
fn same_leaving(a : Array[@values.Vec2], b : Array[@values.Vec2]) -> Bool {
  letrec assign = (i : Int32, used : Array[Bool]) => {
    if i == a.length() {
      return true
    }
    for k, y in b {
      if used[k] || a[i].dot(y) <= 0.98 {
        continue
      }
      used[k] = true
      if assign(i + 1, used) {
        return true
      }
      used[k] = false
    }
    false
  }
  a.length() == b.length() &&
  a.length() <= 8 &&
  assign(0, Array::make(b.length(), false))
}

///|
/// Whether `p` is on the shape, within `tol`.
fn Shape::carries(self : Shape, p : @values.Vec2, tol : Double) -> Bool {
  match self {
    Line(a~, b~) => {
      let d = b - a
      let t = (p - a).dot(d) / fmax(d.len2(), 1.0e-30)
      let slack = tol / fmax(d.len(), tol)
      t >= -slack && t <= 1.0 + slack && (a + d.scale(t)).dist(p) <= tol
    }
    Round(c~, r~, start~, sweep~) =>
      (p.dist(c) - r).abs() <= tol &&
      (
        sweep >= @values.TAU - 1.0e-12 ||
        rem_euclid((p - c).angle() - start, @values.TAU) <= sweep + tol / r
      )
  }
}

///|
/// Where two shapes meet, worked out so that a small one against a huge one keeps its digits.
fn stable_intersections(
  a : Shape,
  b : Shape,
  tol : Double,
) -> Array[@values.Vec2] {
  match (a, b) {
    (Line(a~, b~), Round(c~, r~, ..)) | (Round(c~, r~, ..), Line(a~, b~)) => {
      guard (b - a).normalized() is Some(along) else { return [] }
      let foot = a + along.scale((c - a).dot(along))
      let distance = foot.dist(c)
      if distance > r + tol {
        return []
      }
      let half = (fmax(r - distance, 0.0) * (r + distance)).sqrt()
      [foot - along.scale(half), foot + along.scale(half)]
    }
    (Round(c=ac, r=ar, ..), Round(c=bc, r=br, ..)) => {
      let (small, r, large, radius) = if ar <= br {
        (ac, ar, bc, br)
      } else {
        (bc, br, ac, ar)
      }
      let delta = large - small
      let distance = delta.len()
      if distance <= tol ||
        distance > radius + r + tol ||
        distance < radius - r - tol {
        return []
      }
      let direction = delta.over(distance)
      let along = ((distance - radius) * (distance + radius) + r * r) /
        (2.0 * distance)
      let height = (fmax(r - along, 0.0) * fmax(r + along, 0.0)).sqrt()
      let foot = small + direction.scale(along)
      let across = direction.perp().scale(height)
      [foot - across, foot + across]
    }
    _ => intersections(a, b)
  }
}

///|
/// Whether two shapes meet nowhere but at the points `shared`.
fn Shape::clear_of(
  self : Shape,
  other : Shape,
  shared : Array[@values.Vec2],
  tol : Double,
) -> Bool {
  let allowed = (p : @values.Vec2) => {
    shared.any(q => {
      q.dist(p) <= 1.0e-7 + 128.0 * EPSILON * (1.0 + fmax(p.len(), q.len()))
    })
  }
  // Shapes that lie along one another have no single points where they cross.
  for pair in [(self, other), (other, self)] {
    let (s, o) = pair
    let end = s.range().1
    for t in [0.0, 0.5 * end, end] {
      let p = s.point(t)
      if o.carries(p, tol) && !allowed(p) {
        return false
      }
    }
  }
  stable_intersections(self, other, tol).all(p => {
    !self.carries(p, tol) || !other.carries(p, tol) || allowed(p)
  })
}

///|
/// Whether `p` lies in the loop; `None` where it is too near its outline, or level with a corner.
fn Boundary::contains(self : Boundary, p : @values.Vec2, tol : Double) -> Bool? {
  let mut crossings = 0
  for shape in self.shapes {
    let whole = shape is Round(sweep~, ..) && sweep >= @values.TAU - 1.0e-12
    if !whole {
      for t in [0.0, shape.range().1] {
        if (shape.point(t).y - p.y).abs() <= tol {
          return None
        }
      }
    }
    match shape {
      Line(a~, b~) =>
        if (a.y > p.y) != (b.y > p.y) {
          let x = a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)
          if (x - p.x).abs() <= tol {
            return None
          }
          if x > p.x {
            crossings += 1
          }
        }
      Round(c~, r~, start~, sweep~) => {
        let y = (p.y - c.y) / r
        if (y.abs() - 1.0).abs() <= tol / r {
          return None
        }
        if y.abs() < 1.0 {
          let angle = @det.asin(y)
          for theta in [angle, PI - angle] {
            if whole || rem_euclid(theta - start, @values.TAU) < sweep {
              let x = c.x + r * @det.cos(theta)
              if (x - p.x).abs() <= tol {
                return None
              }
              if x > p.x {
                crossings += 1
              }
            }
          }
        }
      }
    }
  }
  Some(crossings % 2 == 1)
}

///|
/// The shape of a line, an arc or a circle of a layout.
fn LCurve::shape_at(self : LCurve, pts : Array[@values.Vec2]) -> Shape? {
  match self {
    Line(a, b) => Some(Line(a=pts[a], b=pts[b]))
    Arc(c, a, b) => {
      let c = pts[c]
      let start = (pts[a] - c).angle()
      let sweep = rem_euclid((pts[b] - c).angle() - start, @values.TAU)
      Some(Round(c~, r=c.dist(pts[a]), start~, sweep~))
    }
    Circle(c, r) => Some(Round(c=pts[c], r~, start=0.0, sweep=@values.TAU))
    _ => None
  }
}

///|
/// The loops that lines, arcs and circles make. `None` where they don't close, cross or touch, or
/// another kind of curve is among them. Two loops may meet at a corner.
fn boundaries(
  curves : Array[LCurve],
  pts : Array[@values.Vec2],
) -> Array[Boundary]? {
  let shapes = []
  let at : Array[Array[Int32]] = Array::makei(pts.length(), _ => [])
  for i, c in curves {
    guard c.shape_at(pts) is Some(shape) else { return None }
    shapes.push(shape)
    if c.chain_ends() is Some((a, b)) {
      at[a].push(i)
      at[b].push(i)
    }
  }
  if at.any(v => !v.is_empty() && v.length() != 2 && v.length() != 4) {
    return None
  }
  let visited = Array::make(curves.length(), false)
  let loops : Array[Boundary] = []
  for first in 0..<curves.length() {
    if visited[first] {
      continue
    }
    let members = []
    let pending = [first]
    while pending.pop() is Some(i) {
      if visited[i] {
        continue
      }
      visited[i] = true
      members.push(i)
      if curves[i].chain_ends() is Some((a, b)) {
        pending.append(at[a])
        pending.append(at[b])
      }
    }
    let mut bounds = @geom.aabb2_empty
    let mut lines = 0
    let mut arcs = 0
    let mut circles = 0
    for i in members {
      let shape = shapes[i]
      bounds = bounds.add(shape.point(0.0)).add(shape.point(shape.range().1))
      if shape is Round(c~, r~, ..) {
        for angle in [0.0, PI / 2.0, PI, 3.0 * PI / 2.0] {
          let p = c + @values.vec2(@det.cos(angle), @det.sin(angle)).scale(r)
          if shape.carries(p, 1.0e-7) {
            bounds = bounds.add(p)
          }
        }
      }
      match curves[i] {
        Line(_, _) => lines += 1
        Arc(_, _, _) => arcs += 1
        _ => circles += 1
      }
    }
    loops.push({
      curves: members,
      shapes: members.map(i => shapes[i]),
      bounds,
      depth: 0,
      signature: (lines, arcs, circles),
    })
  }
  let mut scale = 1.0
  for l in loops {
    scale = fmax(scale, l.bounds.diagonal())
  }
  let tol = fmax(scale * 1.0e-10, 1.0e-7)
  let mut work = 0
  for i, one in loops {
    for j in i..<loops.length() {
      let two = loops[j]
      for m, a in one.shapes {
        for n in (if i == j { m + 1 } else { 0 })..<two.shapes.length() {
          work += 1
          if work > 262144 {
            return None
          }
          let shared = []
          if i == j &&
            curves[one.curves[m]].chain_ends() is Some((a, b)) &&
            curves[two.curves[n]].chain_ends() is Some((c, d)) {
            for p in [a, b] {
              if p == c || p == d {
                shared.push(pts[p])
              }
            }
          }
          if !a.clear_of(two.shapes[n], shared, tol) {
            return None
          }
        }
      }
    }
  }
  let out = []
  for i, l in loops {
    let mut depth = 0
    for j, other in loops {
      if i == j {
        continue
      }
      // The first point of this loop that isn't level with a corner of the other one.
      let mut inside = None
      for shape in l.shapes {
        for t in [0.317, 0.613, 0.823] {
          if inside is None {
            inside = other.contains(shape.point(shape.range().1 * t), tol)
          }
        }
      }
      guard inside is Some(inside) else { return None }
      if inside {
        depth += 1
      }
    }
    out.push({ ..l, depth, })
  }
  Some(out)
}

///|
/// Whether loops of the outline meet at a corner: more than two curves end at one point.
fn meets_at_corner(curves : Array[LCurve], points : Int32) -> Bool {
  let ends = Array::make(points, 0)
  for c in curves {
    if c is (Line(a, b) | Arc(_, a, b)) {
      ends[a] += 1
      ends[b] += 1
    }
  }
  ends.any(n => n > 2)
}

///|
/// How many loops the one of each curve lies in: 0 for the outer one. `None` where the loops can't be
/// told apart. One loop alone is the outer one, whatever its curves are.
fn loop_depths(
  curves : Array[LCurve],
  pts : Array[@values.Vec2],
) -> Array[Int32]? {
  let depths = Array::make(curves.length(), 0)
  match boundaries(curves, pts) {
    Some(loops) => {
      for l in loops {
        for i in l.curves {
          depths[i] = l.depth
        }
      }
      Some(depths)
    }
    None => if one_chain(curves, pts.length()) { Some(depths) } else { None }
  }
}

///|
/// Whether the curves hang together end to end.
fn one_chain(curves : Array[LCurve], points : Int32) -> Bool {
  let at : Array[Array[Int32]] = Array::makei(points, _ => [])
  for i, c in curves {
    if c.chain_ends() is Some((a, b)) {
      at[a].push(i)
      at[b].push(i)
    }
  }
  let reached = Array::make(curves.length(), false)
  let pending = [0]
  while pending.pop() is Some(i) {
    if i >= curves.length() || reached[i] {
      continue
    }
    reached[i] = true
    if curves[i].chain_ends() is Some((a, b)) {
      for p in [a, b] {
        pending.append(at[p])
        at[p] = []
      }
    }
  }
  !reached.contains(false)
}

///|
/// Which loop of the new reading each point of the old one is on, where each loop has clearly one that
/// it is. In `named_order` the curves of both are the same ones one by one, so a loop is the one with
/// the same curves, however far it went or how large it became.
fn loop_roles(
  old_curves : Array[LCurve],
  a : Array[@values.Vec2],
  fresh_curves : Array[LCurve],
  b : Array[@values.Vec2],
  named_order : Bool,
) -> Roles? {
  guard boundaries(old_curves, a) is Some(previous) &&
    boundaries(fresh_curves, b) is Some(incoming) &&
    previous.length() == incoming.length() else {
    return None
  }
  let bounds = (loops : Array[Boundary]) => {
    let mut box = @geom.aabb2_empty
    for l in loops {
      box = box.union(l.bounds)
    }
    box
  }
  let outer_a = bounds(previous)
  let outer_b = bounds(incoming)
  // The loop of the new reading whose first curve is a given one.
  let by_curve : Map[Int32, Int32] = Map([])
  if named_order {
    for i, y in incoming {
      for c in y.curves {
        by_curve[c] = i
      }
    }
  }
  let to = []
  let used = Array::make(incoming.length(), false)
  for x in previous {
    let i = if named_order {
      guard by_curve.get(x.curves[0]) is Some(i) else { return None }
      let y = incoming[i]
      if x.depth != y.depth ||
        x.signature != y.signature ||
        x.curves.length() != y.curves.length() ||
        !x.curves.all(c => by_curve.get(c) == Some(i)) {
        return None
      }
      i
    } else {
      let at = outer_a.relative(x.bounds.center())
      let mut best = -1
      let mut least = @double.infinity
      let mut second = @double.infinity
      let mut several = false
      for i, y in incoming {
        if x.depth != y.depth || x.signature != y.signature {
          continue
        }
        let d = at.dist(outer_b.relative(y.bounds.center()))
        several = best >= 0
        if best < 0 || d < least {
          second = least
          least = d
          best = i
        } else {
          second = fmin(second, d)
        }
      }
      if best < 0 || (several && (least >= 0.1 || least >= second * 0.5)) {
        return None
      }
      // How large the loop is within the whole outline changes little.
      let y = incoming[best]
      let old_size = outer_a.relative(x.bounds.max) -
        outer_a.relative(x.bounds.min)
      let new_size = outer_b.relative(y.bounds.max) -
        outer_b.relative(y.bounds.min)
      if old_size.dist(new_size) >= 0.1 {
        return None
      }
      best
    }
    if used[i] {
      return None
    }
    used[i] = true
    to.push(i)
  }
  let same = Array::makei(incoming.length(), i => i)
  guard loops_of_points(previous, old_curves, a, to) is Some((old, old_at)) &&
    loops_of_points(incoming, fresh_curves, b, same) is Some((fresh, fresh_at)) &&
    lines_at_points(previous, old_curves, a) is Some(old_lines) &&
    lines_at_points(incoming, fresh_curves, b) is Some(fresh_lines) else {
    return None
  }
  Some({ old, fresh, old_at, fresh_at, old_lines, fresh_lines, })
}

///|
/// The loops each point is on, numbered by `to`, and where it is within them.
fn loops_of_points(
  loops : Array[Boundary],
  curves : Array[LCurve],
  pts : Array[@values.Vec2],
  to : Array[Int32],
) -> (Array[Array[Int32]], Array[@values.Vec2])? {
  let on : Array[Array[Int32]] = Array::makei(pts.length(), _ => [])
  let at = Array::make(pts.length(), @values.vec2(0.0, 0.0))
  for i, l in loops {
    for c in l.curves {
      for p in curves[c].points() {
        if !on[p].contains(to[i]) {
          on[p].push(to[i])
          at[p] = at[p] + l.bounds.relative(pts[p])
        }
      }
    }
  }
  for p, there in on {
    if there.is_empty() {
      return None
    }
    there.sort()
    at[p] = at[p].over(there.length().to_double())
  }
  Some((on, at))
}

///|
/// The directions of the lines at each point, in a frame as large as their loop.
fn lines_at_points(
  loops : Array[Boundary],
  curves : Array[LCurve],
  pts : Array[@values.Vec2],
) -> LineRoles? {
  let along : Array[Array[@values.Vec2]] = Array::makei(pts.length(), _ => [])
  let leaving : Array[Array[@values.Vec2]] = Array::makei(pts.length(), _ => [])
  for l in loops {
    let size = l.bounds.max - l.bounds.min
    for i in l.curves {
      if curves[i] is Line(a, b) {
        let d = pts[b] - pts[a]
        guard @values.vec2(
            d.x / fmax(size.x, 1.0e-9),
            d.y / fmax(size.y, 1.0e-9),
          ).normalized()
          is Some(d) else {
          return None
        }
        along[a].push(d)
        along[b].push(d)
        leaving[a].push(d)
        leaving[b].push(-d)
      }
    }
  }
  Some({ along, leaving, })
}
