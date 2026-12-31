// Lines, arcs and circles through the points where a plane crosses a mesh. Ported from the fitting
// part of `crates/doc/src/project.rs`.

///|
using @values {type Vec2, type Vec3, type Plane}

///|
extend Vec2 with @geom.Vec2Geom::{
  angle,
  cross,
  dist,
  dot,
  len,
  len2,
  lerp,
  normalized,
  perp,
}

///|
extend Vec3 with @geom.Vec3Geom::{cross, dist, dot, len, lerp, normalized}

///|
extend Plane with @geom.PlaneGeom::{height, to_local}

///|
/// A curve of a section, in the plane's own coordinates.
#derive(Eq, @debug.Debug)
pub(all) enum Curve {
  Line(Vec2, Vec2)
  /// Its middle and its ends, run from the first to the second against the clock.
  Arc(Vec2, Vec2, Vec2)
  Circle(Vec2, Double)
}

///|
const TAU : Double = 6.283185307179586

///|
const PI : Double = 3.141592653589793

///|
/// The most points of one chain that are fitted; of a longer one every second, third and so on.
const MAX_CHAIN : Int32 = 4000

///|
/// The most segments that are joined into chains.
const MAX_SEGMENTS : Int32 = 200_000

///|
fn degrees(x : Double) -> Double {
  x * (PI / 180.0)
}

///|
fn fmin(a : Double, b : Double) -> Double {
  Double::min(a, b)
}

///|
fn fmax(a : Double, b : Double) -> Double {
  Double::max(a, b)
}

///|
/// The angle from `from` on, in 0 to a full turn.
fn turn_of(angle : Double, from : Double) -> Double {
  let t = (angle - from) % TAU
  if t < 0.0 {
    t + TAU
  } else {
    t
  }
}

///|
/// The circle nearest to the points by least squares, about their mean.
fn ls_circle(p : ArrayView[Vec2]) -> (Vec2, Double)? {
  if p.length() < 3 {
    return None
  }
  let mut m : Vec2 = { x: 0.0, y: 0.0, }
  for q in p {
    m = m + q
  }
  m = m.over(p.length().to_double())
  // x² + y² + D x + E y + F = 0
  let a = Array::makei(3, _ => [0.0, 0.0, 0.0])
  let r = [0.0, 0.0, 0.0]
  for q in p {
    let (x, y) = (q.x - m.x, q.y - m.y)
    let row = [x, y, 1.0]
    let rhs = -(x * x + y * y)
    for i in 0..<3 {
      for j in 0..<3 {
        a[i][j] += row[i] * row[j]
      }
      r[i] += row[i] * rhs
    }
  }
  let det = (m : Array[Array[Double]]) => {
    m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) -
    m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
    m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0])
  }
  let d0 = det(a)
  if d0.abs() < 1.0e-30 {
    return None
  }
  let solved = Array::makei(3, k => {
    det(
      Array::makei(3, i => {
        Array::makei(3, j => if j == k { r[i] } else { a[i][j] })
      }),
    ) /
    d0
  })
  let c : Vec2 = { x: -solved[0] / 2.0, y: -solved[1] / 2.0, }
  let rr = c.len2() - solved[2]
  let c = c + m
  if rr > 0.0 && c.is_finite() && rr.sqrt() < 1.0e7 {
    Some((c, rr.sqrt()))
  } else {
    None
  }
}

///|
fn fits_line(p : ArrayView[Vec2], tol : Double) -> Bool {
  guard p is [a, .., b] else { return false }
  let d = b - a
  let l = d.len()
  if !(l > tol) {
    return false
  }
  let u = d.over(l)
  let mut last = -tol
  for q in p {
    let t = (q - a).dot(u)
    if !(u.cross(q - a).abs() <= tol && t >= last - tol && t <= l + tol) {
      return false
    }
    last = t
  }
  true
}

///|
/// The circle that the chain runs along, and how far it goes round, with a sign.
fn fits_circle(
  p : ArrayView[Vec2],
  tol : Double,
  tight : Bool,
) -> (Vec2, Double, Double)? {
  if p.length() < 3 || (!tight && p.length() < 5) {
    return None
  }
  guard ls_circle(p) is Some((c, r)) else { return None }
  if r > 1.0e6 || p.iter().any(q => (q.dist(c) - r).abs() > tol) {
    return None
  }
  let mut sweep = 0.0
  for i in 1..<p.length() {
    let mut d = (p[i] - c).angle() - (p[i - 1] - c).angle()
    if d > PI {
      d -= TAU
    } else if d < -PI {
      d += TAU
    }
    // The chords of an arc are short: points that jump around the circle are a polygon in it.
    if d.abs() > 1.0 || (sweep != 0.0 && d * sweep < 0.0) {
      return None
    }
    sweep += d
  }
  Some((c, r, sweep))
}

///|
/// The point of the circle in the direction of `q`.
fn on_circle(c : Vec2, r : Double, q : Vec2) -> Vec2 {
  c + (q - c).normalized().unwrap_or({ x: 1.0, y: 0.0, }).scale(r)
}

///|
fn arc_curve(
  p : ArrayView[Vec2],
  c : Vec2,
  r : Double,
  sweep : Double,
  tol : Double,
) -> Curve {
  let (a, b) = (p[0], p[p.length() - 1])
  if sweep.abs() >= TAU - 1.0e-3 || a.dist(b) <= tol {
    return Circle(c, r)
  }
  let (a, b) = (on_circle(c, r, a), on_circle(c, r, b))
  if sweep > 0.0 {
    Arc(c, a, b)
  } else {
    Arc(c, b, a)
  }
}

///|
/// Fits lines and arcs to a chain of points that are within `loose` of the curve. Sharp corners
/// always part it. `tight`: with coarse arcs kept as arcs.
fn fit_chain(
  raw : ArrayView[Vec2],
  loose : Double,
  tight : Bool,
  out : Array[Curve],
) -> Unit {
  if raw.is_empty() || !raw.iter().all(q => q.is_finite()) {
    return
  }
  let mut lo = raw[0]
  let mut hi = raw[0]
  for q in raw {
    lo = { x: fmin(lo.x, q.x), y: fmin(lo.y, q.y), }
    hi = { x: fmax(hi.x, q.x), y: fmax(hi.y, q.y), }
  }
  let extent = fmax(hi.x - lo.x, hi.y - lo.y)
  let tol = fmax(loose, 1.0e-9)
  let mut p : Array[Vec2] = []
  for q in raw {
    if p.is_empty() || p[p.length() - 1].dist(q) > tol * 1.0e-3 {
      p.push(q)
    }
  }
  if p.length() > MAX_CHAIN {
    let step = (p.length() + MAX_CHAIN - 1) / MAX_CHAIN
    let some = []
    for i in 0..<p.length() {
      if i % step == 0 {
        some.push(p[i])
      }
    }
    let last = p[p.length() - 1]
    if some[some.length() - 1] != last {
      some.push(last)
    }
    p = some
  }
  if p.length() < 2 || extent <= 1.0e-9 {
    return
  }
  let n = p.length()
  let closed = n > 3 && p[0].dist(p[n - 1]) <= tol
  let turn = (i : Int32) => {
    if !closed && (i == 0 || i + 1 >= n) {
      return 0.0
    }
    let before = if i == 0 { n - 2 } else { i - 1 }
    let after = if i + 1 >= n { 1 } else { i + 1 }
    match ((p[i] - p[before]).normalized(), (p[after] - p[i]).normalized()) {
      (Some(u), Some(v)) => @det.atan2(u.cross(v), u.dot(v)).abs()
      _ => 0.0
    }
  }
  // A coarse round turns by up to about 35 degrees from chord to chord.
  let sharp = degrees(if tight { 50.0 } else { 30.0 })
  let corners = []
  for i in 0..<n {
    if turn(i) > sharp {
      corners.push(i)
    }
  }
  if closed && corners is [first, ..] {
    // The loop starts and ends at a corner.
    let q = [..p[first:n - 1], ..p[:first + 1]]
    let m = q.length()
    let cuts = corners
      .map(c => (c + n - 1 - first) % (n - 1))
      .filter(c => c > 0 && c < m - 1)
    cuts.sort()
    cuts.push(m - 1)
    let mut start = 0
    for c in cuts {
      fit_piece(q[start:c + 1], tol, tight, out)
      start = c
    }
    return
  }
  let cuts = corners.filter(c => c > 0 && c < n - 1)
  cuts.push(n - 1)
  let mut start = 0
  for c in cuts {
    fit_piece(p[start:c + 1], tol, tight, out)
    start = c
  }
}

///|
/// Fits a chain without corners: as one line or arc, else as the longest there are, from its start.
fn fit_piece(
  p : ArrayView[Vec2],
  tol : Double,
  tight : Bool,
  out : Array[Curve],
) -> Unit {
  let n = p.length()
  if n < 2 {
    return
  }
  // An almost straight run is a line, and no arc of a huge radius.
  let curved = (sweep : Double) => !tight || sweep.abs() >= degrees(20.0)
  let whole = () => {
    guard fits_circle(p, tol, tight) is Some((c, r, sweep)) else { return None }
    if curved(sweep) || (!fits_line(p, tol) && sweep.abs() >= degrees(2.0)) {
      Some(arc_curve(p, c, r, sweep, tol))
    } else {
      None
    }
  }
  if tight && n >= 4 && whole() is Some(arc) {
    out.push(arc)
    return
  }
  if fits_line(p, tol) {
    out.push(Line(p[0], p[n - 1]))
    return
  }
  if !tight && whole() is Some(arc) {
    out.push(arc)
    return
  }
  let mut i = 0
  while i + 1 < n {
    let mut line = i + 1
    while line + 1 < n && fits_line(p[i:line + 2], tol) {
      line += 1
    }
    let mut round = i + 1
    let mut arc = None
    while round + 1 < n && fits_circle(p[i:round + 2], tol, tight) is Some(f) {
      arc = Some(f)
      round += 1
    }
    if round >= line + 2 &&
      round - i >= 3 &&
      arc is Some((c, r, sweep)) &&
      curved(sweep) {
      out.push(arc_curve(p[i:round + 1], c, r, sweep, tol))
      i = round
    } else {
      out.push(Line(p[i], p[line]))
      i = line
    }
  }
}

///|
/// Joins segments into chains at their ends and fits each. `rejoin`: a closed chain that comes out
/// as several pieces is fitted again from where the first one ends, for a loop without corners
/// starts anywhere, and is cut in two there.
fn fit_segments(
  segments : ArrayView[(Vec2, Vec2)],
  size : Double,
  tight : Bool,
  tol : Double,
  rejoin : Bool,
) -> Array[Curve] {
  let q = size * 1.0e-7
  let nodes : Array[(Int64, Int64, Vec2, Array[Int32])] = []
  let known : Map[(Int64, Int64), Int32] = Map([])
  let node = (p : Vec2) => {
    let key = ((p.x / q).round().to_int64(), (p.y / q).round().to_int64())
    match known.get(key) {
      Some(i) => i
      None => {
        nodes.push((key.0, key.1, p, []))
        known[key] = nodes.length() - 1
        nodes.length() - 1
      }
    }
  }
  let sides : Array[(Int32, Int32)] = []
  let seen : Set[(Int32, Int32)] = Set([])
  for s in segments {
    let (a, b) = (node(s.0), node(s.1))
    if a == b || seen.contains((a, b)) || seen.contains((b, a)) {
      continue
    }
    seen.insert((a, b))
    nodes[a].3.push(sides.length())
    nodes[b].3.push(sides.length())
    sides.push((a, b))
    if sides.length() > MAX_SEGMENTS {
      break
    }
  }
  let order = Array::makei(nodes.length(), i => i).filter(i => {
    !nodes[i].3.is_empty()
  })
  order.sort_by((i, j) => {
    let by_x = nodes[i].0.compare(nodes[j].0)
    if by_x != 0 {
      by_x
    } else {
      nodes[i].1.compare(nodes[j].1)
    }
  })
  let used = Array::make(sides.length(), false)
  let free = (i : Int32) => nodes[i].3.iter().find_first(s => !used[s])
  let walk = (start : Int32) => {
    let chain = [nodes[start].2]
    let mut at = start
    while free(at) is Some(s) {
      used[s] = true
      at = if sides[s].0 == at { sides[s].1 } else { sides[s].0 }
      chain.push(nodes[at].2)
      // A chain ends where more than two meet.
      if nodes[at].3.length() != 2 {
        break
      }
    }
    chain
  }
  let out = []
  // The open chains start at ends and where more meet; what is left are loops.
  for i in order {
    if nodes[i].3.length() != 2 {
      while free(i) is Some(_) {
        fit_chain(walk(i), tol, tight, out)
      }
    }
  }
  for i in order {
    while free(i) is Some(_) {
      let chain = walk(i)
      let mut pieces = []
      fit_chain(chain, tol, tight, pieces)
      if rejoin &&
        pieces.length() > 1 &&
        from_first_joint(chain, pieces[0]) is Some(chain) {
        pieces = []
        fit_chain(chain, tol, tight, pieces)
      }
      out.append(pieces)
    }
  }
  if tight {
    snap_tangent_arcs(out, size * 1.0e-3)
  }
  out
}

///|
/// A loop, its last point its first, begun at the point nearest where its first piece ends.
fn from_first_joint(chain : Array[Vec2], first : Curve) -> Array[Vec2]? {
  let start = chain[0]
  let (a, b) = match first {
    Line(a, b) | Arc(_, a, b) => (a, b)
    Circle(_, _) => return None
  }
  let joint = if a.dist(start) >= b.dist(start) { a } else { b }
  let n = chain.length()
  let mut best = None
  for i in 1..<(n - 1) {
    let d = chain[i].dist(joint)
    if best is None || (best is Some((_, least)) && d < least) {
      best = Some((i, d))
    }
  }
  guard best is Some((k, _)) else { return None }
  Some([..chain[k:n - 1], ..chain[:k + 1]])
}

///|
/// An end of an arc on a line: how far from the line's end, which line and which end of it, the
/// way to the middle from there, and how far that is.
priv struct Touch {
  gap : Double
  line : Int32
  first : Bool
  way : Vec2
  far : Double
}

///|
/// Makes each arc touch the lines it runs into, ending on them there, with one radius: a fitted
/// arc is only near that.
fn snap_tangent_arcs(out : Array[Curve], tol : Double) -> Unit {
  for i in 0..<out.length() {
    guard out[i] is Arc(c, a, b) else { continue }
    let r = (c.dist(a) + c.dist(b)) / 2.0
    let touches = [a, b].map(e => {
      let found : Array[Touch] = []
      for j, g in out {
        guard g is Line(p, q) && (q - p).normalized() is Some(u) else {
          continue
        }
        let foot = p + u.scale((c - p).dot(u))
        let far = c.dist(foot)
        if (far - r).abs() > tol || foot.dist(e) > 0.5 * r {
          continue
        }
        guard (c - foot).normalized() is Some(way) else { continue }
        // The line ends beside the arc, and touches it before that end.
        let first = p.dist(e) <= q.dist(e)
        let (near, other) = if first { (p, q) } else { (q, p) }
        if (foot - other).dot(near - other) <= 0.0 || near.dist(foot) > 0.25 * r {
          continue
        }
        // Where the arc meets another piece already, a line further on isn't its neighbour.
        let gap = near.dist(e)
        let meets = (g : Curve) => {
          match g {
            Line(s, t) | Arc(_, s, t) => s.dist(e) <= tol || t.dist(e) <= tol
            Circle(_, _) => false
          }
        }
        let mut other_meets = false
        if gap > tol {
          for k, g in out {
            if k != i && k != j && meets(g) {
              other_meets = true
              break
            }
          }
        }
        if !other_meets {
          found.push({ gap, line: j, first, way, far, })
        }
      }
      found.sort_by((x, y) => {
        let by_gap = x.gap.compare(y.gap)
        if by_gap != 0 {
          by_gap
        } else {
          x.line.compare(y.line)
        }
      })
      found
    })
    // Each end takes the nearest line, and not both the same.
    let (one, two) = match (touches[0], touches[1]) {
      ([x, ..], [y, ..]) if x.line == y.line =>
        if x.gap <= y.gap {
          (Some(x), touches[1].iter().find_first(h => h.line != x.line))
        } else {
          (touches[0].iter().find_first(h => h.line != y.line), Some(y))
        }
      (x, y) => (x.get(0), y.get(0))
    }
    let mut c = c
    let mut r = r
    match (one, two) {
      (Some(x), Some(y)) => {
        // One circle that touches both lines.
        let det = x.way.cross(y.way)
        if det.abs() > 1.0e-6 {
          let m = (x.far + y.far) / 2.0
          let (r1, r2) = (m - x.far, m - y.far)
          c = c +
            {
              x: (r1 * y.way.y - r2 * x.way.y) / det,
              y: (x.way.x * r2 - y.way.x * r1) / det,
            }
          r = m
        }
      }
      (Some(x), None) | (None, Some(x)) => r = x.far
      (None, None) => ()
    }
    let end = (hit : Touch?, e : Vec2) => {
      guard hit is Some(hit) else { return on_circle(c, r, e) }
      let t = c - hit.way.scale(r)
      if out[hit.line] is Line(p, q) {
        out[hit.line] = if hit.first { Line(t, q) } else { Line(p, t) }
      }
      t
    }
    let na = end(one, a)
    let nb = end(two, b)
    out[i] = Arc(c, na, nb)
  }
}
