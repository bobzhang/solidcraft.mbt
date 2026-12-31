// New in this port, not ported: shells of a body between two flat ends whose walls are free
// surfaces, some of them flat, as a loft or a profile swept along a spline has them. Each wall's
// offset is laid out anew, so that its four borders lie on the ends' planes and against the walls
// beside it, and fitted to the true offset within WALL_FIT. The original
// (solidcore-ops/src/offset.rs) fits its nets too; its app's volumes are up to 8e-6 of the
// shell's away from the true ones.

///|
/// How far a fitted wall may be from the true offset, mm.
const WALL_FIT : Double = 3.0e-7

///|
/// A wall between the two ends: its face, its surface carried on past its sides, the way its
/// material lies along the surface's own normal, its domain,
/// whether its u is the face's v, how deep the hollow lies behind it,
/// whether the face itself is flat (its surface here is then ruled between its two sides),
/// how far `v` is carried on, and its edges at the first end, the second, and where u is least and most.
priv struct TubeWall {
  face : Int32
  surface : @brep.Surface
  into : Double
  swapped : Bool
  flat : Bool
  domain : ((Double, Double), (Double, Double))
  depth : Double
  beyond : Double
  low : Int32
  high : Int32
  left : Int32
  right : Int32
}

///|
/// The knots and points of a curve carried on by `before` and `after`: its first and last
/// polynomials go on. None where it doesn't begin and end in its first and last points.
fn widened(
  knots : Array[Double],
  points : Array[@geom.HPoint],
  before : Double,
  after : Double,
) -> (Array[Double], Array[@geom.HPoint])? raise DressError {
  let count = points.length()
  let degree = knots.length() - count - 1
  guard degree >= 1 && count > degree else { return None }
  let lo = at(knots, 0)
  let hi = at(knots, knots.length() - 1)
  guard at(knots, degree) == lo && at(knots, count) == hi else { return None }
  let wide = knots.mapi((i, k) => {
    if i <= degree {
      lo - before
    } else if i >= count {
      hi + after
    } else {
      k
    }
  })
  // the polynomial of the span from knot `s` on, by its polar form
  let polar = (s : Int32, args : Array[Double]) => {
    let d = Array::makei(degree + 1, j => at(points, s - degree + j))
    for r in 1..<=degree {
      let a = at(args, r - 1)
      for j = degree; j >= r; j = j - 1 {
        let i = s - degree + j
        let k = (a - at(knots, i)) /
          (at(knots, i + degree + 1 - r) - at(knots, i))
        let (p, q) = (d[j - 1], d[j])
        d[j] = {
          x: (1.0 - k) * p.x + k * q.x,
          y: (1.0 - k) * p.y + k * q.y,
          z: (1.0 - k) * p.z + k * q.z,
          w: (1.0 - k) * p.w + k * q.w,
        }
      }
    }
    d[degree]
  }
  let made = points.copy()
  // (a curve of few pieces has points that both ends change: one end after the other)
  if before > 0.0 && after > 0.0 {
    guard widened(knots, points, before, 0.0) is Some((k, p)) else {
      return None
    }
    return widened(k, p, 0.0, after)
  }
  if before > 0.0 {
    for i in 0..<degree {
      made[i] = polar(degree, Array::makei(degree, j => wide[i + 1 + j]))
    }
  } else if after > 0.0 {
    for i in (count - degree)..<count {
      made[i] = polar(count - 1, Array::makei(degree, j => wide[i + 1 + j]))
    }
  }
  Some((wide, made))
}

///|
/// The surface carried on past its sides where u is least and most, `u` how far.
fn widened_surface(
  surface : @brep.Surface,
  u : Double,
) -> @brep.Surface? raise DressError {
  let (us, vs, net) = match surface {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    Spline(u_knots~, v_knots~, points~) =>
      (
        u_knots,
        v_knots,
        points.map(r => {
          r.map(p => ({ x: p.x, y: p.y, z: p.z, w: 1.0, } : @geom.HPoint))
        }),
      )
    _ => return None
  }
  let rows = net
  let mut knots = us
  let wide = Array::makei(rows.length(), _ => ([] : Array[@geom.HPoint]))
  for j in 0..<at(rows, 0).length() {
    guard widened(us, rows.map(r => r[j]), u, u) is Some((k, c)) else {
      return None
    }
    knots = k
    for i, h in c {
      wide[i].push(h)
    }
  }
  Some(RationalSpline(u_knots=knots, v_knots=vs, homogeneous=wide))
}

///|
/// The wall's place in the hollow, `depth` into the material, and the way in there. Past its
/// four borders the moved wall goes straight on, as the original's does (its app's volumes and
/// areas say so).
fn TubeWall::inner(
  self : TubeWall,
  p : @values.Vec2,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let ((u0, u1), _) = self.domain
  let u = fmin(fmax(p.x, u0), u1)
  let (here, n) = self.between_ends(v2(u, p.y))
  guard u != p.x else { return (here, n) }
  let h = (if p.x < u0 { 1.0e-4 } else { -1.0e-4 }) * (u1 - u0)
  let (a, _) = self.between_ends(v2(u + h, p.y))
  let (b, _) = self.between_ends(v2(u + 2.0 * h, p.y))
  let along = (here.scale(-3.0) + a.scale(4.0) - b).scale(1.0 / (2.0 * h))
  (here + along.scale(p.x - u), n)
}

///|
/// The same between the wall's two sides, and straight on past its first and last v.
fn TubeWall::between_ends(
  self : TubeWall,
  p : @values.Vec2,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let (_, (v0, v1)) = self.domain
  let v = fmin(fmax(p.y, v0), v1)
  let (here, n) = self.moved(p.x, v)
  guard v != p.y else { return (here, n) }
  let h = (if p.y < v0 { 1.0e-4 } else { -1.0e-4 }) * (v1 - v0)
  let (_, _, sv) = surface_at(self.surface, p.x, v)
  let (_, a) = self.moved(p.x, v + h)
  let (_, b) = self.moved(p.x, v + 2.0 * h)
  let turn = (n.scale(-3.0) + a.scale(4.0) - b).scale(self.depth / (2.0 * h))
  (here + (sv + turn).scale(p.y - v), n)
}

///|
/// The corner of the wall's domain nearest to `p`.
fn TubeWall::corner_at(
  self : TubeWall,
  p : @values.Vec3,
) -> @values.Vec2 raise DressError {
  let ((u0, u1), (v0, v1)) = self.domain
  let mut best = v2(u0, v0)
  let mut near = @double.infinity
  for c in [v2(u0, v0), v2(u1, v0), v2(u0, v1), v2(u1, v1)] {
    let (q, _, _) = surface_at(self.surface, c.x, c.y)
    let far = (q - p).len()
    if far < near {
      near = far
      best = c
    }
  }
  best
}

///|
/// The same between the wall's ends.
fn TubeWall::moved(
  self : TubeWall,
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let (s, su, sv) = surface_at(self.surface, u, v)
  let n = su.cross(sv)
  guard n.len() > 1.0e-12 * (1.0 + su.len() * sv.len()) else {
    raise NotCovered("a wall that comes to a point")
  }
  let n = unit_of(n).scale(self.into)
  (s + n.scale(self.depth), n)
}

///|
/// A place where `f` is 0, from `start` on, by Newton's steps with slopes read off nearby.
fn root_of(
  f : (Array[Double]) -> Array[Double] raise DressError,
  start : Array[Double],
  steps : Array[Double],
) -> Array[Double] raise DressError {
  let n = start.length()
  let x = start.copy()
  let mut last = @double.infinity
  for _ in 0..<30 {
    let y = f(x)
    let size = y.iter().fold(init=0.0, (m, a) => fmax(m, a.abs()))
    if size < 1.0e-13 || (size < 1.0e-10 && size >= 0.5 * last) {
      return x
    }
    last = size
    // the slopes in rows, with what is to go at their end
    let rows = Array::makei(n, i => {
      let row = Array::make(n + 1, 0.0)
      row[n] = -at(y, i)
      row
    })
    for j in 0..<n {
      let h = at(steps, j)
      let there = x.copy()
      there[j] = x[j] + h
      let a = f(there)
      there[j] = x[j] - h
      let b = f(there)
      for i in 0..<n {
        rows[i][j] = (at(a, i) - at(b, i)) / (2.0 * h)
      }
    }
    for c in 0..<n {
      let mut best = c
      for r in c..<n {
        if rows[r][c].abs() > rows[best][c].abs() {
          best = r
        }
      }
      let row = rows[best]
      rows[best] = rows[c]
      rows[c] = row
      guard row[c].abs() > 1.0e-12 else { break }
      for r in 0..<n {
        if r != c {
          let k = rows[r][c] / row[c]
          for i in c..<(n + 1) {
            rows[r][i] = rows[r][i] - k * row[i]
          }
        }
      }
    }
    for i in 0..<n {
      let by = rows[i][n] / rows[i][i]
      guard by.is_finite() else {
        raise NotCovered("walls that don't meet when they are moved")
      }
      x[i] = x[i] + by
    }
  }
  raise NotCovered("walls that don't meet when they are moved")
}

///|
/// What is left, of 1, of the wall's tighter bend at `p` when it has moved in by its depth: at 0
/// and below its offset folds over there.
fn TubeWall::room(self : TubeWall, p : @values.Vec2) -> Double raise DressError {
  let ((u0, u1), (v0, v1)) = self.domain
  let (_, su, sv) = surface_at(self.surface, p.x, p.y)
  let hu = 1.0e-5 * (u1 - u0)
  let hv = 1.0e-5 * (v1 - v0)
  let slope = (a : @values.Vec2, b : @values.Vec2, h : Double) => {
    (self.inner(b).1 - self.inner(a).1).scale(self.depth / (2.0 * h))
  }
  let du = su + slope(v2(p.x - hu, p.y), v2(p.x + hu, p.y), hu)
  let dv = sv + slope(v2(p.x, p.y - hv), v2(p.x, p.y + hv), hv)
  let n = su.cross(sv)
  let all = n.dot(n)
  // the two bends' shares, by their product and their mean
  let product = du.cross(dv).dot(n) / all
  let mean = (du.cross(sv) + su.cross(dv)).dot(n) / (2.0 * all)
  mean - fmax(mean * mean - product, 0.0).sqrt()
}

///|
/// The least `room` of the places `at_` gives for (s, x), both from 0 to 1, read on the grid of
/// `ss` and `xs` and then closer and closer about the least.
fn TubeWall::least_room(
  self : TubeWall,
  at_ : (Double, Double) -> @values.Vec2 raise DressError,
  ss : Array[Double],
  xs : Array[Double],
) -> Double raise DressError {
  let mut least = @double.infinity
  let mut where_ = (0.5, 0.5)
  for s in ss {
    for x in xs {
      let r = self.room(at_(s, x))
      if r < least {
        least = r
        where_ = (s, x)
      }
    }
  }
  let mut ds = 1.0 / ss.length().to_double()
  let mut dx = 1.0 / xs.length().to_double()
  for _ in 0..<24 {
    let mut better = false
    let (s, x) = where_
    for q in [(s - ds, x), (s + ds, x), (s, x - dx), (s, x + dx)] {
      if q.0 < 0.0 || q.0 > 1.0 || q.1 < 0.0 || q.1 > 1.0 {
        continue
      }
      let r = self.room(at_(q.0, q.1))
      if r < least {
        least = r
        where_ = q
        better = true
      }
    }
    if !better {
      ds = 0.5 * ds
      dx = 0.5 * dx
    }
  }
  least
}

///|
/// Each stretch between the joints in `n` parts.
fn Along::parted(self : Along, n : Int32) -> Array[Double] {
  let out : Array[Double] = []
  for i in 1..<self.joints.length() {
    let (a, b) = (self.joints[i - 1], self.joints[i])
    for k in 0..<n {
      out.push(a + (b - a) * k.to_double() / n.to_double())
    }
  }
  out.push(1.0)
  out
}

///|
/// The first place from `start` on where `f` is 0, looked for in steps of `h` the way it comes
/// nearer when it rises with its place (or falls: not `rising`), inside `most`.
fn next_zero(
  f : (Double) -> Double raise DressError,
  start : Double,
  h : Double,
  most : (Double, Double),
  rising : Bool,
) -> Double raise DressError {
  let first = (start, f(start))
  let up = (first.1 < 0.0) == rising
  let mut last = first
  let mut span : ((Double, Double), (Double, Double))? = None
  for _ in 0..<70 {
    // (nearer than this the sign says nothing)
    if last.1.abs() < 1.0e-13 {
      return last.0
    }
    let x = if up { fmin(last.0 + h, most.1) } else { fmax(last.0 - h, most.0) }
    guard x != last.0 else { break }
    let next = (x, f(x))
    if next.1 * last.1 <= 0.0 {
      span = Some(if up { (last, next) } else { (next, last) })
      break
    }
    last = next
  }
  guard span is Some((a, b)) else {
    raise NotCovered("a wall that doesn't reach its end when it is moved")
  }
  // halved where the straight guess gains too little
  let mut a = a
  let mut b = b
  for i in 0..<100 {
    if a.1 == 0.0 || b.1 == 0.0 || b.0 - a.0 <= 1.0e-16 * (1.0 + b.0.abs()) {
      break
    }
    let x = if i % 3 == 2 {
      0.5 * (a.0 + b.0)
    } else {
      let x = a.0 - a.1 * (b.0 - a.0) / (b.1 - a.1)
      // (a little past it, so that both ends close in)
      let over = 0.01 * (x - 0.5 * (a.0 + b.0)).abs() * 1.0e-3
      if a.1.abs() < b.1.abs() {
        x + over
      } else {
        x - over
      }
    }
    let x = if x > a.0 && x < b.0 { x } else { 0.5 * (a.0 + b.0) }
    let next = (x, f(x))
    if next.1 * a.1 > 0.0 {
      a = next
    } else {
      b = next
    }
    if next.1.abs() < 1.0e-14 {
      return next.0
    }
  }
  if a.1.abs() < b.1.abs() {
    a.0
  } else {
    b.0
  }
}

///|
/// How a curve through samples is fitted in cubic pieces: where it is read, its knots, and each
/// control point as a sum of the readings.
priv struct Readings {
  places : Array[Double]
  knots : Array[Double]
  points : Array[Array[(Int32, Double)]]
}

///|
/// Between the `breaks` the curve is smooth; `pieces` for each stretch between them. `even`: over
/// the breaks its slope runs on, but for the first one inside and the last.
fn Readings::over(
  breaks : Array[Double],
  pieces : Array[Int32],
  even : Bool,
) -> Readings raise DressError {
  let places : Array[Double] = []
  let first = at(breaks, 0)
  let knots = [first, first, first, first]
  let points : Array[Array[(Int32, Double)]] = []
  let read = (x : Double) => {
    places.push(x)
    places.length() - 1
  }
  for k in 1..<breaks.length() {
    let lo = at(breaks, k - 1)
    let hi = at(breaks, k)
    let count = at(pieces, k - 1)
    let step = (hi - lo) / count.to_double()
    let e = fmin(1.0e-3, 0.05 * step)
    for i in 0..<=count {
      let x = if i == 0 {
        lo
      } else if i == count {
        hi
      } else {
        lo + i.to_double() * step
      }
      // the value there, and the slope times a third of a piece
      let here = read(x)
      let slope = {
        let k = step / 3.0 / (12.0 * e)
        if i > 0 && i < count {
          [
            (read(x + e), 8.0 * k),
            (read(x - e), -8.0 * k),
            (read(x + 2.0 * e), -k),
            (read(x - 2.0 * e), k),
          ]
        } else {
          let (e, k) = if i == 0 { (e, k) } else { (-e, -k) }
          [
            (here, -25.0 * k),
            (read(x + e), 48.0 * k),
            (read(x + 2.0 * e), -36.0 * k),
            (read(x + 3.0 * e), 16.0 * k),
            (read(x + 4.0 * e), -3.0 * k),
          ]
        }
      }
      if i > 0 {
        points.push([(here, 1.0), ..slope.map(p => (p.0, -p.1))])
        let ends = i == count && k + 1 == breaks.length()
        let smooth = even && k > 1 && k + 2 < breaks.length()
        if i == count && !smooth {
          points.push([(here, 1.0)])
          knots.push(x)
        }
        if ends {
          knots.push(x)
        }
        knots.push(x)
        knots.push(x)
      } else if k == 1 {
        points.push([(here, 1.0)])
      }
      if i < count {
        points.push([(here, 1.0), ..slope])
      }
    }
  }
  { places, knots, points, }
}

///|
/// How far the joint before `x` lies from it.
fn step_before(joints : Array[Double], x : Double) -> Double {
  let mut before = 0.0
  for j in joints {
    if j < x {
      before = j
    }
  }
  x - before
}

///|
fn weighed(
  parts : Array[(Int32, Double)],
  from : (Int32) -> @values.Vec3,
) -> @values.Vec3 {
  let mut sum = @values.vec3_zero
  for p in parts {
    sum = sum + from(p.0).scale(p.1)
  }
  sum
}

///|
/// The net's columns as rows.
fn[P] transposed(net : Array[Array[P]]) -> Array[Array[P]] {
  guard net is [first, ..] else { return net }
  Array::makei(first.length(), j => {
    let row = []
    for r in net {
      if r.get(j) is Some(p) {
        row.push(p)
      }
    }
    row
  })
}

///|
/// The surface with its two directions changed over.
fn turned_over(surface : @brep.Surface) -> @brep.Surface {
  match surface {
    Spline(u_knots~, v_knots~, points~) =>
      Spline(u_knots=v_knots, v_knots=u_knots, points=transposed(points))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      RationalSpline(
        u_knots=v_knots,
        v_knots=u_knots,
        homogeneous=transposed(homogeneous),
      )
    _ => surface
  }
}

///|
/// The edges on the four sides of the face's domain, where it has just these: where v is least,
/// most, and u is least and most, or the other way round when `swapped`.
fn Draft::wall_sides(
  self : Draft,
  f : DFace,
  ring : Array[DUse],
  swapped : Bool,
) -> Array[Int32]? raise DressError {
  let (us, vs) = if swapped { (f.domain.1, f.domain.0) } else { f.domain }
  let flip = (p : @values.Vec2) => if swapped { v2(p.y, p.x) } else { p }
  let sides : Array[Int32] = [-1, -1, -1, -1]
  for q in ring {
    let (a, b) = self.use_ends(q)
    let (t0, t1) = at(self.edges, q.edge).interval
    let (m, _) = pcurve_at(q.pcurve, 0.5 * (t0 + t1))
    let places = [flip(a), flip(b), flip(m)]
    let on = (w : Double, size : Double, read : (@values.Vec2) -> Double) => {
      places.iter().all(p => (read(p) - w).abs() < 1.0e-9 * size)
    }
    let k = if on(vs.0, vs.1 - vs.0, p => p.y) {
      0
    } else if on(vs.1, vs.1 - vs.0, p => p.y) {
      1
    } else if on(us.0, us.1 - us.0, p => p.x) {
      2
    } else if on(us.1, us.1 - us.0, p => p.x) {
      3
    } else {
      return None
    }
    guard sides[k] < 0 else { return None }
    sides[k] = q.edge
  }
  Some(sides)
}

///|
/// A flat face as a wall, ruled between its two sides, and its edges in a wall's order: the
/// first and second on the same ends as those of `like`. None where its edges on the ends aren't
/// straight or its sides aren't given alike.
fn Draft::flat_wall(
  self : Draft,
  i : Int32,
  ring : Array[DUse],
  like : TubeWall,
) -> (@brep.Surface, Array[Int32])? raise DressError {
  let faces_of = (e : Int32) => {
    let (a, b) = self.edge_faces(e)
    [a, b]
  }
  let on = (e : Int32) => {
    // the end that both edges lie on, if one does
    ring
    .map(q => q.edge)
    .filter(d => {
      let there = faces_of(e).filter(f => f != like.face)
      faces_of(d).iter().any(f => f != i && there.contains(f))
    })
  }
  guard (on(like.low), on(like.high)) is ([low], [high]) && low != high else {
    return None
  }
  guard ring.map(q => q.edge).filter(e => e != low && e != high) is [one, other] else {
    return None
  }
  let ends_of = (e : Int32) => {
    let d = at(self.edges, e)
    let c = d.nurbs.unwrap_or(d.curve)
    let (a, _) = curve_at(c, d.interval.0)
    let (b, _) = curve_at(c, d.interval.1)
    let (m, _) = curve_at(c, 0.5 * (d.interval.0 + d.interval.1))
    (a, b, m)
  }
  for e in [low, high] {
    let (a, b, m) = ends_of(e)
    let along = b - a
    guard along.len() > 1.0e-9 &&
      (m - a).cross(along).len() < 1.0e-9 * along.len() else {
      return None
    }
  }
  // a side's knots, over 0 to 1, and points from the first end to the second
  let side = (e : Int32) => {
    let d = at(self.edges, e)
    let from = at(self.edges, low).ends
    let forward = d.ends.0 == from.0 || d.ends.0 == from.1
    let (a, b, _) = ends_of(e)
    let whole = (p : @values.Vec3) => {
      ({ x: p.x, y: p.y, z: p.z, w: 1.0, } : @geom.HPoint)
    }
    let (knots, points) = match d.nurbs.unwrap_or(d.curve) {
      Line(..) => ([0.0, 0.0, 1.0, 1.0], [whole(a), whole(b)])
      Spline(knots~, points~) => (knots, points.map(whole))
      RationalSpline(knots~, homogeneous~) => (knots, homogeneous)
      _ => return None
    }
    let (lo, hi) = if d.nurbs.unwrap_or(d.curve) is Line(..) {
      (0.0, 1.0)
    } else {
      d.interval
    }
    guard knots is [first, .., last] && first == lo && last == hi else {
      return None
    }
    let knots = knots.map(k => (k - lo) / (hi - lo))
    Some(
      if forward {
        (knots, points)
      } else {
        (knots.rev().map(k => 1.0 - k), points.rev())
      },
    )
  }
  guard side(one) is Some((knots, first)) &&
    side(other) is Some((knots2, second)) &&
    knots.length() == knots2.length() &&
    knots.iter().zip(knots2.iter()).all(p => (p.0 - p.1).abs() < 1.0e-12) &&
    first.length() == second.length() else {
    return None
  }
  let ruled = (a : Array[@geom.HPoint], b : Array[@geom.HPoint]) => {
    let across = [0.0, 0.0, 1.0, 1.0]
    if a.iter().all(p => p.w == 1.0) && b.iter().all(p => p.w == 1.0) {
      let flat = (row : Array[@geom.HPoint]) => row.map(p => v3(p.x, p.y, p.z))
      (
        Spline(u_knots=across, v_knots=knots, points=[flat(a), flat(b)]) :
        @brep.Surface)
    } else {
      RationalSpline(u_knots=across, v_knots=knots, homogeneous=[a, b])
    }
  }
  let surface = ruled(first, second)
  let (_, su, sv) = surface_at(surface, 0.5, 0.5)
  let (_, out) = self.flat_face(i)
  if su.cross(sv).dot(out) * like.into < 0.0 {
    Some((surface, [low, high, one, other]))
  } else {
    Some((ruled(second, first), [low, high, other, one]))
  }
}

///|
/// The walls between the flat faces `ends`, or None where it isn't such a body. The hollow is
/// `t` deep behind those not `opened`.
fn Draft::tube_walls(
  self : Draft,
  ends : (Int32, Int32),
  opened : Array[Int32],
  t : Double,
) -> Array[TubeWall]? raise DressError {
  let rim = (f : Int32) => {
    let edges : Array[Int32] = []
    if at(self.faces, f).loops is [ring] {
      for q in ring {
        edges.push(q.edge)
      }
    }
    edges
  }
  let (first, second) = (rim(ends.0), rim(ends.1))
  let walls : Array[TubeWall] = []
  let add = (
    i : Int32,
    surface : @brep.Surface,
    domain : ((Double, Double), (Double, Double)),
    into : Double,
    swapped : Bool,
    flat : Bool,
    sides : Array[Int32],
  ) => {
    let ((u0, u1), (v0, v1)) = domain
    // (carried on by some wall thicknesses, but by no more than its own size)
    let mut slow_u = @double.infinity
    let mut slow_v = @double.infinity
    for j in 0..<=8 {
      for k in 0..<=8 {
        let (_, su, sv) = surface_at(
          surface,
          u0 + (u1 - u0) * j.to_double() / 8.0,
          v0 + (v1 - v0) * k.to_double() / 8.0,
        )
        slow_u = fmin(slow_u, su.len())
        slow_v = fmin(slow_v, sv.len())
      }
    }
    let beyond = fmin(4.0 * t / slow_v, 0.5 * (v1 - v0))
    guard widened_surface(surface, fmin(2.0 * t / slow_u, 0.5 * (u1 - u0)))
      is Some(wide) else {
      return false
    }
    walls.push({
      face: i,
      surface: wide,
      beyond,
      into,
      domain,
      swapped,
      flat,
      depth: if opened.contains(i) {
        0.0
      } else {
        t
      },
      low: sides[0],
      high: sides[1],
      left: sides[2],
      right: sides[3],
    })
    true
  }
  let flats : Array[(Int32, Array[DUse])] = []
  for i, f in self.faces {
    if i == ends.0 || i == ends.1 {
      continue
    }
    guard f.loops is [[_, _, _, _] as ring] else { return None }
    if f.surface is Plane(..) {
      flats.push((i, ring))
      continue
    }
    guard f.surface is (Spline(..) | RationalSpline(..)) && f.nurbs is None else {
      return None
    }
    // the wall as it is, or, as a loft has them, with its two directions changed over
    let mut found : (Bool, Array[Int32])? = None
    for swapped in [false, true] {
      if self.wall_sides(f, ring, swapped) is Some(sides) &&
        (
          (first.contains(at(sides, 0)) && second.contains(at(sides, 1))) ||
          (first.contains(at(sides, 1)) && second.contains(at(sides, 0)))
        ) {
        found = Some((swapped, sides))
        break
      }
    }
    guard found is Some((swapped, sides)) else { return None }
    let domain = if swapped { (f.domain.1, f.domain.0) } else { f.domain }
    let surface = if swapped { turned_over(f.surface) } else { f.surface }
    let into = if f.forward != swapped { -1.0 } else { 1.0 }
    guard add(i, surface, domain, into, swapped, false, sides) else {
      return None
    }
  }
  guard walls is [like, ..] else { return None }
  for pair in flats {
    let (i, ring) = pair
    guard self.flat_wall(i, ring, like) is Some((surface, sides)) else {
      return None
    }
    guard add(
      i,
      surface,
      ((0.0, 1.0), (0.0, 1.0)),
      like.into,
      false,
      true,
      sides,
    ) else {
      return None
    }
  }
  guard !walls.is_empty() &&
    first.length() == walls.length() &&
    second.length() == walls.length() else {
    return None
  }
  Some(walls)
}

///|
/// How the hollow's walls run along the outer ones, from 0 to 1: evenly with them from joint to
/// joint, but for the first stretch and the last, which begin and end wherever the hollow does.
priv struct Along {
  joints : Array[Double]
  /// The part of the outer wall's way at the first joint inside and at the last, if there are any.
  inside : (Double, Double)?
}

///|
/// The joints among `places`, parts of the way in order, that lie well between `from` and `to`.
fn Along::between(places : Array[Double], from : Double, to : Double) -> Along {
  let joints = [0.0]
  let mut inside : (Double, Double)? = None
  let mut last = from
  for x in places {
    if x > last + 1.0e-6 && x > from + 1.0e-3 && x < to - 1.0e-3 {
      joints.push((x - from) / (to - from))
      inside = Some((inside.unwrap_or((x, x)).0, x))
      last = x
    }
  }
  joints.push(1.0)
  { joints, inside, }
}

///|
/// The place along between `from` and `to`, at `x`, as a part of the outer wall's way.
fn Along::part(self : Along, x : Double, from : Double, to : Double) -> Double {
  let n = self.joints.length()
  guard self.inside is Some((first, last)) &&
    self.joints.get(1) is Some(a) &&
    self.joints.get(n - 2) is Some(b) else {
    return from + (to - from) * x
  }
  if x < a {
    from + (first - from) * (x / a)
  } else if x > b {
    last + (to - last) * ((x - b) / (1.0 - b))
  } else if b > a {
    first + (last - first) * ((x - a) / (b - a))
  } else {
    first
  }
}

///|
/// Where a wall's offset has one of its sides, between the ends: at 0 the end where v is least.
/// Each place is worked out once.
priv struct SideWay {
  way : (Double) -> @values.Vec2 raise DressError
  known : Map[Int64, @values.Vec2]
}

///|
fn SideWay::of(way : (Double) -> @values.Vec2 raise DressError) -> SideWay {
  { way, known: Map([]), }
}

///|
fn SideWay::at_part(
  self : SideWay,
  x : Double,
) -> @values.Vec2 raise DressError {
  let key = x.reinterpret_as_int64()
  if self.known.get(key) is Some(p) {
    return p
  }
  let p = (self.way)(x)
  self.known[key] = p
  p
}

///|
/// The hollow of the body between the flat faces `ends`, `t` in from each face not `opened`, with
/// every index kept.
fn Draft::tube_hollow(
  self : Draft,
  walls : Array[TubeWall],
  ends : (Int32, Int32),
  opened : Array[Int32],
  t : Double,
) -> Draft raise DressError {
  // the planes of the hollow's ends: the way out of the body, and how far along that
  let plane_of = (f : Int32) => {
    let (o, n) = self.flat_face(f)
    let by = if opened.contains(f) { 0.0 } else { t }
    (n, o.dot(n) - by)
  }
  let ending = (e : Int32) => {
    let (a, b) = self.edge_faces(e)
    if a == ends.0 || b == ends.0 {
      ends.0
    } else {
      ends.1
    }
  }
  let owner = (e : Int32) => plane_of(ending(e))
  let scale = bounds(self)
  let size = (scale.1 - scale.0).len()
  // each wall's place at `u` where its offset meets the plane, near `v`
  let meets = (
    w : TubeWall,
    u : Double,
    plane : (@values.Vec3, Double),
    v : Double,
  ) => {
    // (from the wall's own end on: where it bends tightly there may be a second place)
    let f = (v : Double) => w.inner(v2(u, v)).0.dot(plane.0) - plane.1
    let (_, (v0, v1)) = w.domain
    let rising = v == v1
    guard rising || v == v0 else { raise Broken("a wall's end") }
    let found = next_zero(
      f,
      v,
      w.beyond / 64.0,
      (v - w.beyond, v + w.beyond),
      rising,
    )
    v2(u, found)
  }
  // the joints along, one list for all the walls
  let way = {
    let mut from = @double.neg_infinity
    let mut to = @double.infinity
    let mut knots : Array[Double]? = None
    for w in walls {
      let ((u0, u1), (v0, v1)) = w.domain
      for k in 0..<=16 {
        let u = u0 + (u1 - u0) * k.to_double() / 16.0
        from = fmax(from, (meets(w, u, owner(w.low), v0).y - v0) / (v1 - v0))
        to = fmin(to, (meets(w, u, owner(w.high), v1).y - v0) / (v1 - v0))
      }
      guard w.surface is (Spline(v_knots~, ..) | RationalSpline(v_knots~, ..)) else {
        raise Broken("a free wall without knots")
      }
      let own = v_knots
        .map(k => (k - v0) / (v1 - v0))
        .filter(k => k > 1.0e-9 && k < 1.0 - 1.0e-9)
      if knots is Some(k) {
        guard k.length() == own.length() &&
          k.iter().zip(own.iter()).all(p => (p.0 - p.1).abs() < 1.0e-9) else {
          raise NotCovered("walls whose joints lie unevenly")
        }
      } else {
        knots = Some(own)
      }
    }
    guard from < to - 1.0e-3 else {
      raise NotCovered("walls that leave no cavity")
    }
    // (the wall's own ends too, where all the walls run on past them)
    Along::between([0.0, ..knots.unwrap_or([]), 1.0], from, to)
  }
  // the two walls beside each edge that runs from end to end, and the hollow's line there
  let ways : Map[Int32, (SideWay, SideWay)] = Map([])
  for w in walls {
    let e = w.right
    guard walls.iter().find_first(o => o.left == e) is Some(o) else {
      raise NotCovered("walls that turn against each other")
    }
    let ((_, u1), (v0, v1)) = w.domain
    let ((o0, _), other) = o.domain
    let (low, high) = (owner(w.low), owner(w.high))
    let mut sharp : Int32 = 0
    let mut least = @double.infinity
    let mut most = 0.0
    for k in 0..<=16 {
      let x = k.to_double() / 16.0
      let v = v0 + (v1 - v0) * x
      let q = v2(o0, other.0 + (other.1 - other.0) * x)
      let (_, n) = w.inner(v2(u1, v))
      let (_, m) = o.inner(q)
      let (p, _, _) = surface_at(w.surface, u1, v)
      let (p2, _, _) = surface_at(o.surface, q.x, q.y)
      guard (p - p2).len() < 1.0e-7 * (1.0 + size) else {
        raise NotCovered("walls that don't run side by side")
      }
      // (into the material the two lean towards each other where the corner points out)
      let bend = (n - m).len()
      if bend > 1.0e-6 {
        sharp += 1
        least = fmin(least, bend)
        most = fmax(most, bend)
      }
    }
    let smooth = sharp == 0
    // (as between a square and a circle: sharp at one end, smooth at the other)
    let fading = !smooth && (sharp < 17 || least < 1.0e-3)
    guard !fading || most > 1.0e-2 else {
      raise NotCovered("walls that hardly turn beside each other")
    }
    guard (!smooth && !fading) || w.depth == o.depth else {
      raise NotCovered("an opened wall that runs smoothly into the next")
    }
    if smooth {
      let a = meets(w, u1, low, v0).y
      let b = meets(w, u1, high, v1).y
      let over = (x : Double) => {
        way.part(x, (a - v0) / (v1 - v0), (b - v0) / (v1 - v0))
      }
      ways[e] = (
        SideWay::of(x => v2(u1, v0 + (v1 - v0) * over(x))),
        SideWay::of(x => v2(o0, other.0 + (other.1 - other.0) * over(x))),
      )
      continue
    }
    let ((w0, _), _) = w.domain
    let ((_, o1), _) = o.domain
    let steps = [
      1.0e-6 * (u1 - w0),
      1.0e-6 * (o1 - o0),
      1.0e-6 * (other.1 - other.0),
      1.0e-6 * (v1 - v0),
    ]
    // `share` of the way in
    let gap = (x : Array[Double], v : Double, share : Double) => {
      let p = { ..w, depth: share * w.depth, }.inner(v2(at(x, 0), v)).0
      let q = { ..o, depth: share * o.depth, }.inner(v2(at(x, 1), at(x, 2))).0
      [p.x - q.x, p.y - q.y, p.z - q.z]
    }
    // the corner followed in from where it is, in `n` steps or, where that fails, in more
    let followed = (
      f : (Array[Double], Double) -> Array[Double] raise DressError,
      start : Array[Double],
      steps : Array[Double],
    ) => {
      let mut found : Array[Double]? = None
      for n in ([4, 16, 64] : Array[Int32]) {
        let mut x = start
        let mut before = start
        let made = try {
          for k in 1..<=n {
            let guess = x.mapi((i, a) => 2.0 * a - at(before, i))
            before = x
            x = root_of(
              y => f(y, k.to_double() / n.to_double()),
              if k == 1 {
                x
              } else {
                guess
              },
              steps,
            )
          }
          Some(x)
        } catch {
          _ => None
        }
        if made is Some(x) {
          found = Some(x)
          break
        }
      }
      guard found is Some(x) else {
        raise NotCovered("walls that don't meet when they are moved")
      }
      x
    }
    if fading {
      // the corner on the first wall's line at `v`. Where the walls hardly turn the equations
      // say nothing about it; its first-order place, half the turn on each wall, is then good
      // to the turn's square
      let inside = (v : Double) => {
        let part = (v - v0) / (v1 - v0)
        let q = other.0 + (other.1 - other.0) * part
        let (_, su, sv) = surface_at(w.surface, u1, fmin(fmax(v, v0), v1))
        let (_, ou, ov) = surface_at(
          o.surface,
          o0,
          fmin(fmax(q, other.0), other.1),
        )
        let (_, n) = w.inner(v2(u1, v))
        let (_, m) = o.inner(v2(o0, q))
        let up = unit_of(sv)
        let across = unit_of(up.cross(n + m))
        let turn = (m - n).scale(w.depth)
        let half = 0.5 * turn.dot(across)
        let du = half / su.dot(across)
        let dw = -half / ou.dot(across)
        let dq = (du * su.dot(up) - dw * ou.dot(up)) / ov.dot(up)
        let first = [u1 + du, o0 + dw, q + dq]
        if (m - n).len() < 1.0e-5 {
          return first
        }
        let direct = Some(root_of(y => gap(y, v, 1.0), first, steps)) catch {
          _ => None
        }
        match direct {
          Some(x) => x
          None => followed((x, share) => gap(x, v, share), [u1, o0, q], steps)
        }
      }
      let ending_at = (plane : (@values.Vec3, Double), v : Double) => {
        next_zero(
          v => w.inner(v2(at(inside(v), 0), v)).0.dot(plane.0) - plane.1,
          v,
          w.beyond / 64.0,
          (v - w.beyond, v + w.beyond),
          v == v1,
        )
      }
      let a = (ending_at(low, v0) - v0) / (v1 - v0)
      let b = (ending_at(high, v1) - v0) / (v1 - v0)
      let along = (x : Double) => v0 + (v1 - v0) * way.part(x, a, b)
      ways[e] = (
        SideWay::of(x => {
          let v = along(x)
          v2(at(inside(v), 0), v)
        }),
        SideWay::of(x => {
          let y = inside(along(x))
          v2(at(y, 1), at(y, 2))
        }),
      )
      continue
    }
    let corner = (end : Int32, v : Double, q : Double) => {
      let (n, c) = plane_of(end)
      let by = if opened.contains(end) { 0.0 } else { t }
      followed(
        (x, share) => {
          let v = at(x, 3)
          let p = { ..w, depth: share * w.depth, }.inner(v2(at(x, 0), v)).0
          [..gap(x, v, share), p.dot(n) - (c + (1.0 - share) * by)]
        },
        [u1, o0, q, v],
        steps,
      )
    }
    let a = corner(ending(w.low), v0, other.0)
    let b = corner(ending(w.high), v1, other.1)
    let there = (x : Double) => {
      let y = way.part(
        x,
        (at(a, 3) - v0) / (v1 - v0),
        (at(b, 3) - v0) / (v1 - v0),
      )
      let v = v0 + (v1 - v0) * y
      let from = [
        at(a, 0) + (at(b, 0) - at(a, 0)) * y,
        at(a, 1) + (at(b, 1) - at(a, 1)) * y,
        other.0 + (other.1 - other.0) * y,
      ]
      let direct = Some(root_of(y => gap(y, v, 1.0), from, steps)) catch {
        _ => None
      }
      let found = match direct {
        Some(x) => x
        None =>
          followed((x, share) => gap(x, v, share), [u1, o0, at(from, 2)], steps)
      }
      (found, v)
    }
    ways[e] = (
      SideWay::of(x => {
        let (y, v) = there(x)
        v2(at(y, 0), v)
      }),
      SideWay::of(x => {
        let (y, _) = there(x)
        v2(at(y, 1), at(y, 2))
      }),
    )
  }
  let out = Draft::new(self.tolerance)
  for v in self.vertices {
    ignore(out.vertex(v.point, fmin(v.tolerance, 2.0e-5)))
  }
  for e in self.edges {
    ignore(out.edge(e))
  }
  for i, f in self.faces {
    out.faces.push({ ..f, from: Inner(i), })
  }
  let curve = (
    e : Int32,
    knots : Array[Double],
    points : Array[@values.Vec3],
    near : Bool,
  ) => {
    // the edge keeps its direction: `near`, the way the wall's own parameter goes
    let old = at(self.edges, e)
    let end = at(knots, knots.length() - 1)
    let (knots, points) = if near {
      (knots, points)
    } else {
      (knots.rev().map(k => end - k), points.rev())
    }
    out.edges[e] = {
      curve: Spline(knots~, points~),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: old.ends,
      tolerance: fmin(old.tolerance, 2.0e-5),
    }
  }
  for w in walls {
    guard ways.get(w.right) is Some((right, _)) &&
      ways.get(w.left) is Some((_, left)) else {
      raise Broken("a wall without its sides")
    }
    let left = (x : Double) => left.at_part(x)
    let right = (x : Double) => right.at_part(x)
    let ((u0, u1), (v0, v1)) = w.domain
    let (low, high) = (owner(w.low), owner(w.high))
    let corners = (left(0.0), right(0.0), left(1.0), right(1.0))
    guard corners.0.x < corners.1.x && corners.2.x < corners.3.x else {
      raise NotCovered("walls that leave no cavity")
    }
    // the profile's own joints, but for those near the sides
    let mut from = @double.neg_infinity
    let mut to = @double.infinity
    for k in 0..<=16 {
      let x = k.to_double() / 16.0
      from = fmax(from, (left(x).x - u0) / (u1 - u0))
      to = fmin(to, (right(x).x - u0) / (u1 - u0))
    }
    guard from < to - 1.0e-3 else {
      raise NotCovered("walls that leave no cavity")
    }
    guard w.surface
      is (Spline(u_knots~, v_knots~, ..)
      | RationalSpline(u_knots~, v_knots~, ..)) else {
      raise Broken("a free wall without knots")
    }
    let round = Along::between(
      u_knots
      .map(k => (k - u0) / (u1 - u0))
      .filter(k => k > 1.0e-9 && k < 1.0 - 1.0e-9),
      from,
      to,
    )
    // whether the outer wall's bend runs on over its joints along, so that the hollow's slope does
    let even = v_knots
      .iter()
      .all(k => {
        k <= v0 || k >= v1 || v_knots.iter().filter(j => j == k).count() == 1
      })
    let of_u = (u : Double) => (u - u0) / (u1 - u0)
    let of_v = (v : Double) => (v - v0) / (v1 - v0)
    let floor = SideWay::of(s => {
      let u = u0 +
        (u1 - u0) * round.part(s, of_u(corners.0.x), of_u(corners.1.x))
      meets(w, u, low, v0)
    })
    let roof = SideWay::of(s => {
      let u = u0 +
        (u1 - u0) * round.part(s, of_u(corners.2.x), of_u(corners.3.x))
      meets(w, u, high, v1)
    })
    let floor = (s : Double) => floor.at_part(s)
    let roof = (s : Double) => roof.at_part(s)
    // the place at (s, x), from those on the four sides there
    let place = (
      s : Double,
      x : Double,
      b : @values.Vec2,
      r : @values.Vec2,
      l : @values.Vec2,
      q : @values.Vec2,
    ) => {
      let up = (a : @values.Vec2, b : @values.Vec2) => {
        way.part(x, of_v(a.y), of_v(b.y))
      }
      let v = up(b, r) +
        (1.0 - s) * (of_v(l.y) - up(corners.0, corners.2)) +
        s * (of_v(q.y) - up(corners.1, corners.3))
      let u = round.part(s, of_u(l.x), of_u(q.x))
      v2(u0 + (u1 - u0) * u, v0 + (v1 - v0) * v)
    }
    // where the wall bends more tightly than it is thick its offset folds over, however well the
    // volumes agree
    if w.depth > 0.0 {
      let least = w.least_room(
        (s, x) => place(s, x, floor(s), roof(s), left(x), right(x)),
        round.parted(8),
        way.parted(5),
      )
      guard least > 0.02 else {
        raise NotCovered("a wall as thick as a bend it follows")
      }
    }
    // where an end's edge crosses a joint of the way its bend jumps: a joint of the fit there
    let joints = round.joints.copy()
    let ladder = round.parted(8)
    for border in [floor, roof] {
      let places = ladder.map(s => border(s).y)
      for k in [v0, ..v_knots.filter(k => k > v0 && k < v1), v1] {
        for i in 1..<ladder.length() {
          let (lo, hi) = (at(places, i - 1) - k, at(places, i) - k)
          guard lo * hi < 0.0 else { continue }
          let mut a = ladder[i - 1]
          let mut b = ladder[i]
          for _ in 0..<40 {
            let m = 0.5 * (a + b)
            if (border(m).y - k) * lo > 0.0 {
              a = m
            } else {
              b = m
            }
          }
          let s = 0.5 * (a + b)
          if joints.iter().all(j => (j - s).abs() > 1.0e-3) {
            joints.push(s)
          }
        }
      }
    }
    joints.sort()
    let across = Array::make(joints.length() - 1, (4 : Int32))
    let along = Array::make(way.joints.length() - 1, (1 : Int32))
    let mut made : (Readings, Readings, Array[Array[@values.Vec3]])? = None
    for _ in 0..<12 {
      let rs = Readings::over(joints, across, false)
      let rx = Readings::over(way.joints, along, even)
      guard rs.points.length() * rx.points.length() < 120000 else {
        raise NotCovered("a wall that takes too many pieces")
      }
      let floors = rs.places.map(s => (floor(s), roof(s)))
      let sides = rx.places.map(x => (left(x), right(x)))
      let columns : Array[Array[@values.Vec3]] = []
      for i, s in rs.places {
        let (b, r) = at(floors, i)
        let read : Array[@values.Vec3] = []
        for j, x in rx.places {
          let (l, q) = at(sides, j)
          read.push(w.inner(place(s, x, b, r, l, q)).0)
        }
        columns.push(rx.points.map(p => weighed(p, k => read[k])))
      }
      let net = rs.points.map(p => {
        Array::makei(rx.points.length(), j => weighed(p, k => columns[k][j]))
      })
      let surface : @brep.Surface = Spline(
        u_knots=rs.knots,
        v_knots=rx.knots,
        points=net,
      )
      // between the places read, first along the profile, then along the way
      let off = (s : Double, x : Double) => {
        let (p, n) = w.inner(place(s, x, floor(s), roof(s), left(x), right(x)))
        let (q, su, sv) = surface_at(surface, s, x)
        // (a wall bent more tightly than it is thick would fold over)
        guard su.cross(sv).dot(n) * w.into > 0.0 else {
          raise NotCovered("a wall as thick as a bend it follows")
        }
        (q - p).len()
      }
      let more = (n : Int32, far : Double) => {
        if far <= WALL_FIT {
          n
        } else {
          let by = fmin((far / WALL_FIT).sqrt().sqrt() * 1.1, 6.0)
          (n.to_double() * by).ceil().to_int()
        }
      }
      let mut close = true
      let refine = (
        joints : Array[Double],
        pieces : Array[Int32],
        others : Array[Double],
        read : (Double, Double) -> Double raise DressError,
      ) => {
        for k in 0..<pieces.length() {
          let (a, b) = (at(joints, k), at(joints, k + 1))
          let n = at(pieces, k)
          let mut far = 0.0
          for i in 0..<n {
            let m = a + (b - a) * (i.to_double() + 0.5) / n.to_double()
            for o in others {
              far = fmax(far, read(m, o))
            }
          }
          if far > WALL_FIT {
            close = false
          }
          pieces[k] = more(n, far)
        }
      }
      // (each way where the other's pieces meet, so that only its own error is seen)
      let mids = (joints : Array[Double], pieces : Array[Int32]) => {
        Array::makei(pieces.length(), k => {
          let part = (pieces[k] / 2).to_double() / pieces[k].to_double()
          joints[k] + (joints[k + 1] - joints[k]) * part
        })
      }
      let some = way.joints.filter(x => {
        x == 0.0 ||
        x == 1.0 ||
        (x * 5.0).floor() != ((x - step_before(way.joints, x)) * 5.0).floor()
      })
      let rows = [0.0, ..mids(joints, across), 1.0]
      refine(joints, across, some, off)
      refine(way.joints, along, rows, (x, s) => off(s, x))
      if close {
        made = Some((rs, rx, net))
        break
      }
    }
    guard made is Some((rs, rx, net)) else {
      raise NotCovered("a wall that isn't fitted closely enough")
    }
    let top = at(net, 0).length() - 1
    let old = at(self.faces, w.face)
    // an opened wall stays as it is, the hollow's outline drawn on it
    let own = opened.contains(w.face) && !w.flat
    let drawn = (
      r : Readings,
      way : (Double) -> @values.Vec2 raise DressError,
      near : Bool,
    ) => {
      let read = r.places.map(x => way(x))
      let points = r.points.map(p => {
        let q = weighed(p, k => v3(read[k].x, read[k].y, 0.0))
        // (in the face's own directions)
        if w.swapped {
          v2(q.y, q.x)
        } else {
          v2(q.x, q.y)
        }
      })
      let (knots, points) = if near {
        (r.knots, points)
      } else {
        (r.knots.rev().map(k => 1.0 - k), points.rev())
      }
      (Spline(knots~, points~) : @brep.Curve2)
    }
    let loops = old.loops.map(l => {
      l.map(q => {
        // which side of the wall it is (an edge may be two), and which way it goes there
        let (t0, t1) = at(self.edges, q.edge).interval
        let (a, b) = if w.flat {
          (
            w.corner_at(at(self.vertices, at(self.edges, q.edge).ends.0).point),
            w.corner_at(at(self.vertices, at(self.edges, q.edge).ends.1).point),
          )
        } else {
          let (a, _) = pcurve_at(q.pcurve, t0)
          let (b, _) = pcurve_at(q.pcurve, t1)
          if w.swapped {
            (v2(a.y, a.x), v2(b.y, b.x))
          } else {
            (a, b)
          }
        }
        let (near, c, d, on) = if q.edge == w.low || q.edge == w.high {
          let (v, side) = if q.edge == w.low { (0.0, 0) } else { (1.0, top) }
          let near = a.x < b.x
          curve(q.edge, rs.knots, net.map(c => c[side]), near)
          (
            near,
            v2(0.0, v),
            v2(1.0, v),
            (rs, if side == 0 { floor } else { roof }),
          )
        } else {
          let near = a.y < b.y
          let u = if q.edge == w.left &&
            (q.edge != w.right || a.x < 0.5 * (u0 + u1)) {
            // (the side it shares with the next wall is written by this wall alone)
            curve(q.edge, rx.knots, net[0], near)
            0.0
          } else {
            1.0
          }
          (
            near,
            v2(u, 0.0),
            v2(u, 1.0),
            (rx, if u == 0.0 { left } else { right }),
          )
        }
        if own {
          return { ..q, pcurve: drawn(on.0, on.1, near), }
        }
        let (c, d) = if w.swapped {
          (v2(c.y, c.x), v2(d.y, d.x))
        } else {
          (c, d)
        }
        let (c, d) = if near { (c, d) } else { (d, c) }
        { ..q, pcurve: straight2((0.0, 1.0), c, d), }
      })
    })
    let made : @brep.Surface = Spline(
      u_knots=rs.knots,
      v_knots=rx.knots,
      points=net,
    )
    out.faces[w.face] = if own {
      { ..old, loops, from: Inner(w.face), }
    } else {
      {
        surface: if w.swapped {
          turned_over(made)
        } else {
          made
        },
        nurbs: None,
        domain: ((0.0, 1.0), (0.0, 1.0)),
        loops,
        forward: old.forward,
        from: Inner(w.face),
      }
    }
    // the corners of its first side
    let e = at(out.edges, w.left)
    guard e.curve is Spline(points~, ..) else {
      raise Broken("an edge's curve")
    }
    out.vertices[e.ends.0] = {
      ..at(out.vertices, e.ends.0),
      point: at(points, 0),
    }
    out.vertices[e.ends.1] = {
      ..at(out.vertices, e.ends.1),
      point: at(points, points.length() - 1),
    }
  }
  for f in [ends.0, ends.1, ..walls.filter(w => w.flat).map(w => w.face)] {
    let old = at(self.faces, f)
    let (n, _) = plane_of(f)
    guard old.surface is Plane(origin~, u_axis~, v_axis~) else {
      raise NotCovered("a flat end given another way")
    }
    let by = if opened.contains(f) { 0.0 } else { -t }
    let surface : @brep.Surface = Plane(
      origin=origin + n.scale(by),
      u_axis~,
      v_axis~,
    )
    out.faces[f] = {
      ..old,
      surface,
      loops: old.loops.map(l => {
        l.map(q => {
          ..q,
          pcurve: plane_pcurve(surface, at(out.edges, q.edge)),
        })
      }),
      from: Inner(f),
    }
  }
  out
}

///|
/// The shell with walls `t` into the body, or None where the body isn't such a one or a wall is
/// among the opened faces.
fn Draft::hollowed_tube(
  self : Draft,
  opened : Array[Int32],
  t : Double,
) -> Dressed? raise DressError {
  guard opened.length() < self.faces.length() &&
    self.faces.iter().any(f => f.surface is (Spline(..) | RationalSpline(..))) else {
    return None
  }
  let flat : Array[Int32] = []
  let across = self.faces.length() - 2
  for i, f in self.faces {
    if f.surface is Plane(..) && f.loops is [ring] && ring.length() == across {
      flat.push(i)
    }
  }
  // which two flat faces are the ends; where it can be more than one pair they must agree
  let mut found : (Dressed, Double, Double)? = None
  for j, b in flat {
    for a in flat[:j] {
      guard self.tube_walls((a, b), opened, t) is Some(walls) else { continue }
      let made = self.hollowed_along(walls, (a, b), opened, t)
      let (volume, area) = Draft::reading(made.body).measure()
      if found is Some((_, v, s)) {
        guard (volume - v).abs() < 1.0e-8 * v && (area - s).abs() < 1.0e-8 * s else {
          raise NotCovered("walls that can be followed in two ways")
        }
      } else {
        found = Some((made, volume, area))
      }
    }
  }
  found.map(f => f.0)
}

///|
/// The same for the walls between the flat faces `ends`.
fn Draft::hollowed_along(
  self : Draft,
  walls : Array[TubeWall],
  ends : (Int32, Int32),
  opened : Array[Int32],
  t : Double,
) -> Dressed raise DressError {
  let hollow = self.tube_hollow(walls, ends, opened, t)
  let kept = Array::makei(self.faces.length(), i => !opened.contains(i))
  hollow.stays_apart(self, kept, t - 4.0 * WALL_FIT)
  let (outside, _) = self.measure()
  let (inside, _) = hollow.measure()
  guard inside > 0.0 && inside < outside else {
    raise NotCovered("walls that leave no cavity")
  }
  let order = [
    ..walls.map(w => w.face).filter(f => !opened.contains(f)),
    ..[ends.0, ends.1].filter(f => !opened.contains(f)),
  ]
  let made = joined(self, hollow, opened, order)
  made.checked(v => (v - (outside - inside)).abs() <= 1.0e-9 * outside)
}
