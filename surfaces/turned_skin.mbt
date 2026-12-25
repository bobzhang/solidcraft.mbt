// The offset net of a surface of revolution, built as one: its profile's offset, a cubic, turned
// on the base's own circles. Ported from
// solidcore-kernel/src/offset/construction/sheets/revolution.rs (`recognise`, `turned`,
// `profile_jets`, `profile_net_knots`, `joint_rows`) and its revolution/joint.rs (`one_jet`,
// `held_before`, `held_after`). Left out: profiles that touch the axis or are of a degree above
// three, the raising of the circles' degree (which changes nothing in space), and the rounds of
// proof after the sampled ones.

///|
/// The relative distance within which a base counts as turned.
const RECOGNITION : Double = 1.0e-9

///|
/// A base's structure as a surface of revolution, its circles along u of the net as held.
priv struct Turned {
  origin : @values.Vec3
  axis : @values.Vec3
  /// The circles' control points about the axis on the unit circle, their weights and knots.
  dirs : Array[@values.Vec3]
  weights : Array[Double]
  knots : Array[Double]
  /// Whether the circles run along the base's v.
  swapped : Bool
  /// The profile as (along the axis, from it, 0) with its weights, and its knots.
  profile : Array[@geom.HPoint]
  profile_knots : Array[Double]
  /// The centre and radius of a profile that is an arc.
  round : (@values.Vec3, Double)?
}

///|
fn Skin::turned(self : Skin) -> Turned? raise SurfacesError {
  guard self.surface is RationalSpline(u_knots~, v_knots~, homogeneous=net) else {
    return None
  }
  let flipped = Array::makei(at(net, 0).length(), j => net.map(r => at(r, j)))
  match recognise_along_u(net, u_knots, v_knots, false) {
    Some(t) => Some(t)
    None => recognise_along_u(flipped, v_knots, u_knots, true)
  }
}

///|
/// Whether this is an arc turned about an axis at most a few millionths off its plane: a bend's wall that the
/// original holds as a net, its ends given with six places.
fn Skin::nearly_ring(self : Skin) -> Bool raise SurfacesError {
  guard self.surface is RationalSpline(u_knots~, v_knots~, homogeneous=net) else {
    return false
  }
  let flipped = Array::makei(at(net, 0).length(), j => net.map(r => at(r, j)))
  let round = (t : Turned?) => t is Some({ round: Some(_), .. })
  round(recognise_along_u(net, u_knots, v_knots, false, reach=1.0e3)) ||
  round(recognise_along_u(flipped, v_knots, u_knots, true, reach=1.0e3))
}

///|
fn recognise_along_u(
  net : Array[Array[@geom.HPoint]],
  knots : Array[Double],
  profile_knots : Array[Double],
  swapped : Bool,
  reach~ : Double = 1.0,
) -> Turned? raise SurfacesError {
  let n = net.length()
  let m = at(net, 0).length()
  if n < 3 || m < 2 || n % 2 == 0 || knots.length() != n + 3 {
    return None
  }
  for i in 0..<((n - 3) / 2) {
    if at(knots, 3 + 2 * i) != at(knots, 4 + 2 * i) {
      return None
    }
  }
  let mut size = 0.0
  for r in net {
    for h in r {
      guard h.w > 0.0 && h.w.is_finite() else { return None }
      let p = plain(h)
      size = fmax(size, fmax(p.x.abs(), fmax(p.y.abs(), p.z.abs())))
    }
  }
  let near = RECOGNITION * reach * (1.0 + size)
  let point = (i : Int32, j : Int32) => plain(net[i][j])
  let spread = (j : Int32) => {
    let mut far = 0.0
    for i in 0..<n {
      far = fmax(far, point(i, j).dist(point(0, j)))
    }
    far
  }
  let mut widest = 0
  for j in 1..<m {
    if spread(j) >= spread(widest) {
      widest = j
    }
  }
  if !(spread(widest) > near) {
    return None
  }
  let (a, mid, b) = (point(0, widest), point(1, widest), point(2, widest))
  let normal = (mid - a).cross(b - mid)
  guard normal.len() > 0.0 else { return None }
  let axis = normal.scale(1.0 / normal.len())
  let inward = axis.cross(mid - a)
  let across = inward.dot(b - mid)
  if !(across.abs() > near * (b - mid).len()) {
    return None
  }
  let origin = a + inward.scale((b - a).dot(b - mid) / across)
  let radius = a.dist(origin)
  guard radius > near else { return None }
  let mut extent = 0.0
  for i in 0..<n {
    for j in 0..<m {
      let from = point(i, j) - origin
      extent = fmax(extent, (from - axis.scale(from.dot(axis))).len())
    }
  }
  let near = RECOGNITION * reach * (1.0 + extent) +
    64.0 * 2.220446049250313e-16 * size
  let dirs = Array::makei(n, i => {
    (point(i, widest) - origin).scale(1.0 / radius)
  })
  let weights = Array::makei(n, i => net[i][widest].w / net[0][widest].w)
  if dirs[n - 1].dist(dirs[0]) <= near / radius &&
    (weights[n - 1] - weights[0]).abs() <= RECOGNITION * weights[0] {
    dirs[n - 1] = dirs[0]
    weights[n - 1] = weights[0]
  }
  // `unit_circle_chain`
  let tol = near / radius
  for i in 0..<(n / 2) {
    let (d0, d1, d2) = (dirs[2 * i], dirs[2 * i + 1], dirs[2 * i + 2])
    let ends = (weights[2 * i] * weights[2 * i + 2]).sqrt()
    let on = (d : @values.Vec3) => {
      d.dot(axis).abs() <= tol && (d.len() - 1.0).abs() <= tol
    }
    let square = (end : @values.Vec3) => {
      (d1 - end).dot(end).abs() <= tol * (1.0 + d1.dist(end))
    }
    let good = on(d0) &&
      on(d2) &&
      d1.dot(axis).abs() <= tol &&
      square(d0) &&
      square(d2) &&
      (weights[2 * i + 1] * d1.len() - ends).abs() <= (tol + RECOGNITION) * ends
    if !good {
      return None
    }
  }
  let e0 = dirs[0]
  let mut miss = 0.0
  let profile = []
  for j in 0..<m {
    let from = point(0, j) - origin
    let (x, r) = (from.dot(axis), from.dot(e0))
    for i in 0..<n {
      let there = origin + axis.scale(x) + dirs[i].scale(r)
      let w = net[i][j].w
      miss = fmax(miss, point(i, j).dist(there))
      if point(i, j).dist(there) > near ||
        (w - weights[i] * net[0][j].w).abs() > RECOGNITION * w {
        return None
      }
    }
    profile.push(hp(v3(x, r, 0.0), net[0][j].w))
  }
  // an arc turned about an axis a rounding off its plane is no ring to the original
  let round = if reach > 1.0 || miss <= 1.0e-11 * (1.0 + extent) {
    round_profile(profile, profile_knots, near)
  } else {
    None
  }
  // a profile closed on itself is left to the general net, unless it is round
  if round is None && plain(profile[0]).dist(plain(profile[m - 1])) <= near {
    return None
  }
  if spread(0) <= near || spread(m - 1) <= near {
    raise NotCovered("the offset of a spline surface that comes to a point")
  }
  Some({
    origin,
    axis,
    dirs,
    weights,
    knots,
    swapped,
    profile,
    profile_knots,
    round,
  })
}

///|
/// The centre and radius of a profile of rational quadratics that all run along one circle. Two conics
/// that share more than four points are one, so seven on each span tell. New in this port: SMLib knows
/// such a net for a turned arc and moves it exactly.
fn round_profile(
  profile : Array[@geom.HPoint],
  knots : Array[Double],
  near : Double,
) -> (@values.Vec3, Double)? {
  let n = profile.length()
  guard n >= 3 && knots.length() == n + 3 else { return None }
  let spans = distinct(knots)
  let space = @nurbs.Space::new(2, knots) catch { _ => return None }
  let points = []
  for i in 1..<spans.length() {
    let (a, b) = (spans[i - 1], spans[i])
    for k in 0..<7 {
      let t = if k == 6 { b } else { a + (b - a) * k.to_double() / 6.0 }
      let read = () => {
        if k == 6 {
          space.basis_left(t, 0)
        } else {
          space.basis(t, 0)
        }
      }
      let (first, values) = read() catch { _ => return None }
      let mut sum = h4_zero
      for j, v in values {
        guard profile.get(first + j) is Some(h) else { return None }
        sum = sum.plus(h_of(h), v)
      }
      points.push(v3(sum.x / sum.w, sum.y / sum.w, 0.0))
    }
  }
  // the circle through three points of the first span
  guard points is [a, _, _, b, _, _, c, ..] else { return None }
  let (u, v) = (b - a, c - a)
  let turn = u.x * v.y - u.y * v.x
  let (uu, vv) = (u.dot(u), v.dot(v))
  guard turn.abs() > 1.0e-9 * uu else { return None }
  let centre = a +
    v3(
      (v.y * uu - u.y * vv) / (2.0 * turn),
      (u.x * vv - v.x * uu) / (2.0 * turn),
      0.0,
    )
  let radius = a.dist(centre)
  if radius > near &&
    points.iter().all(p => (p.dist(centre) - radius).abs() <= near) {
    Some((centre, radius))
  } else {
    None
  }
}

///|
fn quarter(v : @values.Vec3) -> @values.Vec3 {
  v3(-v.y, v.x, 0.0)
}

///|
/// The profile moved by `d` along its tangent turned a quarter: its point and derivatives up to
/// `order` (two at most) at `t`, on the span that starts there or (`before`) the one that ends.
fn Turned::jet(
  self : Turned,
  space : @nurbs.Space,
  t : Double,
  before : Bool,
  d : Double,
  order : Int32,
) -> Array[@values.Vec3] raise SurfacesError {
  // the homogeneous derivatives, then the curve's own (the rational rule)
  let h = Array::makei(order + 2, r => {
    let read = () => {
      if before {
        space.basis_left(t, r)
      } else {
        space.basis(t, r)
      }
    }
    let (first, values) = read() catch {
      _ => raise NotCovered("the offset of a spline surface with uneven knots")
    }
    let mut sum = h4_zero
    for k, v in values {
      sum = sum.plus(h_of(at(self.profile, first + k)), v)
    }
    sum
  })
  let c : Array[@values.Vec3] = []
  for r in 0..<h.length() {
    let mut p = v3(h[r].x, h[r].y, 0.0)
    let mut times = 1.0
    for i in 1..<(r + 1) {
      times = times * (r - i + 1).to_double() / i.to_double()
      p = p - c[r - i].scale(times * h[i].w)
    }
    c.push(p.scale(1.0 / h[0].w))
  }
  let s = c[1].len()
  guard s > 1.0e-12 else {
    raise NotCovered("the offset of a spline surface that comes to a point")
  }
  let tangent = c[1].scale(1.0 / s)
  let out = [c[0] + quarter(tangent).scale(d)]
  if order >= 1 {
    let s1 = c[1].dot(c[2]) / s
    let t1 = (c[2] - tangent.scale(s1)).scale(1.0 / s)
    out.push(c[1] + quarter(t1).scale(d))
    if order >= 2 {
      let s2 = (c[2].dot(c[2]) + c[1].dot(c[3]) - s1 * s1) / s
      let t2 = (c[3] - t1.scale(2.0 * s1) - tangent.scale(s2)).scale(1.0 / s)
      out.push(c[2] + quarter(t2).scale(d))
    }
  }
  out
}

///|
/// The two sides' derivatives at a knot rebuilt on one jet: `one_jet`, to the second order.
fn one_jet(
  before : Array[@values.Vec3],
  after : Array[@values.Vec3],
) -> (Array[@values.Vec3], Array[@values.Vec3]) raise SurfacesError {
  let split = (o : Array[@values.Vec3]) => {
    let s1 = o[1].len()
    guard s1 > 0.0 else {
      raise NotCovered("the offset of a spline surface that comes to a point")
    }
    let t = o[1].scale(1.0 / s1)
    let (k, s2) = if o.length() > 2 {
      (o[2].dot(quarter(t)) / (s1 * s1), o[2].dot(t))
    } else {
      (0.0, 0.0)
    }
    (t, k, s1, s2)
  }
  let (ta, ka, a1, a2) = split(before)
  let (tb, kb, b1, b2) = split(after)
  let sum = ta + tb
  guard ta.dot(tb) > 0.0 && sum.len() > 0.0 else {
    raise NotCovered("the offset of a spline surface with a crease")
  }
  let t = sum.scale(1.0 / sum.len())
  let k = 0.5 * (ka + kb)
  let point = (before[0] + after[0]).scale(0.5)
  let join = (s1 : Double, s2 : Double) => {
    let all = [point, t.scale(s1), quarter(t).scale(k * s1 * s1) + t.scale(s2)]
    all[:before.length()].to_owned()
  }
  (join(a1, a2), join(b1, b2))
}

///|
/// The control points at and before a knot of full multiplicity that give the net the
/// derivatives `o` on the span that ends there: `held_before`.
fn held_before(
  u : Array[Double],
  q : Int32,
  first : Int32,
  o : Array[@values.Vec3],
) -> Array[@values.Vec3] raise SurfacesError {
  let i = first - 1
  let d = [[o[0]]]
  for r in 1..<o.length() {
    let j = i - r
    let mut next = o[r]
    let row = [next]
    for s = r - 1; s >= 0; s = s - 1 {
      let span = at(u, j + q + 1) - at(u, j + s + 1)
      guard span > 0.0 else { raise Broken("a joint's empty span") }
      next = at(at(d, r - 1), s) - next.scale(span / (q - s).to_double())
      row.push(next)
    }
    row.rev_in_place()
    d.push(row)
  }
  d.map(r => r[0])
}

///|
/// `held_after`.
fn held_after(
  u : Array[Double],
  q : Int32,
  first : Int32,
  o : Array[@values.Vec3],
) -> Array[@values.Vec3] raise SurfacesError {
  let n = u.length()
  held_before(
    Array::makei(n, i => -u[n - 1 - i]),
    q,
    n - first - q,
    o.mapi((r, x) => if r % 2 == 0 { x } else { -x }),
  )
}

///|
/// The control points of the cubic on `knots` through `values` at its Greville points, those of
/// `held` given: `interpolate_1d_held`. The matrix is banded and needs no pivoting.
fn interpolate_held(
  knots : Array[Double],
  nodes : Array[Double],
  values : Array[@values.Vec3],
  held : Array[@values.Vec3?],
) -> Array[@values.Vec3] raise SurfacesError {
  let n = nodes.length()
  let space = @nurbs.Space::new(DEGREE, knots) catch {
    _ => raise NotCovered("the offset of a spline surface with uneven knots")
  }
  // row i: its columns i - 3 ..= i + 3
  let width = 2 * DEGREE + 1
  let band = Array::make(n * width, 0.0)
  let right = values.copy()
  for i in 0..<n {
    if at(held, i) is Some(p) {
      band[i * width + DEGREE] = 1.0
      right[i] = p
      continue
    }
    let (first, row) = space.basis(nodes[i], 0) catch {
      _ => raise NotCovered("the offset of a spline surface with uneven knots")
    }
    for k, v in row {
      let c = first + k - i + DEGREE
      if c >= 0 && c < width {
        band[i * width + c] = v
      } else if v != 0.0 {
        raise Broken("a collocation row out of its band")
      }
    }
  }
  for c in 0..<n {
    let pivot = band[c * width + DEGREE]
    guard pivot.abs() > 1.0e-14 else {
      raise NotCovered("the offset of a spline surface with uneven knots")
    }
    for r in (c + 1)..<(if c + DEGREE + 1 < n { c + DEGREE + 1 } else { n }) {
      let f = band[r * width + c - r + DEGREE] / pivot
      if f == 0.0 {
        continue
      }
      for k in c..<(if c + DEGREE + 1 < n { c + DEGREE + 1 } else { n }) {
        band[r * width + k - r + DEGREE] -= f * band[c * width + k - c + DEGREE]
      }
      right[r] = right[r] - right[c].scale(f)
    }
  }
  for r = n - 1; r >= 0; r = r - 1 {
    let mut p = right[r]
    for k in (r + 1)..<(if r + DEGREE + 1 < n { r + DEGREE + 1 } else { n }) {
      p = p - right[k].scale(band[r * width + k - r + DEGREE])
    }
    right[r] = p.scale(1.0 / band[r * width + DEGREE])
  }
  right
}

///|
/// The surface of revolution moved by `d`, to within `tol`: `turned`.
fn Skin::moved_turned(
  self : Skin,
  rev : Turned,
  d : Double,
  tol : Double,
) -> @brep.Surface raise SurfacesError {
  let breaks = Breaks::of(rev.profile_knots, rev.profile.length())
  if breaks.degree > 3 {
    raise NotCovered("the offset of a turned spline of a degree above three")
  }
  let space = @nurbs.Space::new(breaks.degree, rev.profile_knots) catch {
    _ => raise NotCovered("the offset of a spline surface with uneven knots")
  }
  let (lo, hi) = (at(breaks.at, 0), at(breaks.at, breaks.at.length() - 1))
  let circle = at(rev.knots, 0)
  let on = (t : Double) => {
    let (p, n, _) = if rev.swapped {
      self.at(t, circle)
    } else {
      self.at(circle, t)
    }
    let from = p + n.scale(d) - rev.origin
    v3(from.dot(rev.axis), from.dot(at(rev.dirs, 0)), 0.0)
  }
  // which way along the turned tangent the face looks
  let t = 0.5 * (at(breaks.at, 0) + at(breaks.at, 1))
  let way = if rev.jet(space, t, false, d, 0)[0].dist(on(t)) <=
    1.0e-6 * (1.0 + d.abs()) {
    d
  } else {
    -d
  }
  if rev.jet(space, t, false, way, 0)[0].dist(on(t)) > 1.0e-6 * (1.0 + d.abs()) {
    raise Broken("a turned profile that isn't its surface's")
  }
  if rev.round is Some((centre, radius)) {
    // an arc's offset is the arc scaled about its centre, on the same parameters
    let from = rev.jet(space, t, false, 0.0, 0)[0] - centre
    let scale = (rev.jet(space, t, false, way, 0)[0] - centre).dot(from) /
      (radius * radius)
    guard scale > RECOGNITION else {
      raise NotCovered("offsetting a spline surface by more than it curves")
    }
    let net = rev.dirs.mapi((i, dir) => {
      rev.profile.map(h => {
        let c = centre + (plain(h) - centre).scale(scale)
        hp(
          rev.origin + rev.axis.scale(c.x) + dir.scale(c.y),
          rev.weights[i] * h.w,
        )
      })
    })
    let (circles, spans) = (distinct(rev.knots), distinct(rev.profile_knots))
    if rev.swapped {
      let made : @brep.Surface = RationalSpline(
        u_knots=rev.profile_knots.copy(),
        v_knots=rev.knots.copy(),
        homogeneous=Array::makei(rev.profile.length(), j => net.map(r => r[j])),
      )
      self.unfolded(made, spans, circles)
      return made
    }
    let made : @brep.Surface = RationalSpline(
      u_knots=rev.knots.copy(),
      v_knots=rev.profile_knots.copy(),
      homogeneous=net,
    )
    self.unfolded(made, circles, spans)
    return made
  }
  let target = if breaks.degree > 2 { breaks.degree - 1 } else { 1 }
  let joints = []
  for i in 1..<(breaks.at.length() - 1) {
    let (x, m) = (at(breaks.at, i), at(breaks.times, i))
    let c = breaks.degree - m
    let order = if c > 0 {
      if c < target {
        c
      } else {
        target
      }
    } else if c == 0 && self.meets(Some(x), rev.swapped, d, tol) {
      1
    } else {
      raise NotCovered("the offset of a spline surface with a crease")
    }
    let sides = one_jet(
      rev.jet(space, x, true, way, order),
      rev.jet(space, x, false, way, order),
    )
    joints.push((x, order, sides))
  }
  let extra : Array[Double] = []
  for _ in 0..<MAX_ROUNDS {
    // `profile_net_knots`
    let inner = joints.map(j => (j.0, DEGREE))
    let order_at = (x : Double) => {
      match joints.iter().find_first(j => j.0 == x) {
        Some(j) => j.1
        None => 0
      }
    }
    for i in 1..<breaks.at.length() {
      let (a, b) = (breaks.at[i - 1], breaks.at[i])
      let room = order_at(a) + order_at(b) + 3 - (DEGREE + 1)
      for e in 1..<(room + 1) {
        inner.push((a + (b - a) / (room + 1).to_double() * e.to_double(), 1))
      }
    }
    for x in extra {
      if !inner.iter().any(k => k.0 == x) {
        inner.push((x, 1))
      }
    }
    inner.sort_by((a, b) => a.0.compare(b.0))
    let knots = Array::make(DEGREE + 1, lo)
    for k in inner {
      for _ in 0..<k.1 {
        knots.push(k.0)
      }
    }
    knots.append(Array::make(DEGREE + 1, hi))
    let nodes = greville(knots, DEGREE).map(t => fmin(fmax(t, lo), hi))
    // `joint_rows`
    let held : Array[@values.Vec3?] = nodes.map(_ => None)
    for j in joints {
      guard knots.search(j.0) is Some(first) else {
        raise Broken("a profile joint is not a knot")
      }
      for r, p in held_before(knots, DEGREE, first, j.2.0) {
        put(held, first - 1 - r, Some(p))
      }
      for r, p in held_after(knots, DEGREE, first, j.2.1) {
        if r > 0 {
          put(held, first - 1 + r, Some(p))
        }
      }
    }
    let profile = interpolate_held(knots, nodes, nodes.map(on), held)
    let net = rev.dirs.mapi((i, dir) => {
      profile.map(c => {
        hp(rev.origin + rev.axis.scale(c.x) + dir.scale(c.y), rev.weights[i])
      })
    })
    let made : @brep.Surface = if rev.swapped {
      RationalSpline(
        u_knots=knots,
        v_knots=rev.knots.copy(),
        homogeneous=Array::makei(profile.length(), j => net.map(r => r[j])),
      )
    } else {
      RationalSpline(u_knots=rev.knots.copy(), v_knots=knots, homogeneous=net)
    }
    let (circles, spans) = (distinct(rev.knots), distinct(knots))
    let mut worst = 0.0
    let add = []
    for j in 1..<spans.length() {
      let mut most = 0.0
      for i in 1..<circles.length() {
        let round = (circles[i - 1], circles[i])
        let along = (spans[j - 1], spans[j])
        let box = if rev.swapped { (along, round) } else { (round, along) }
        most = fmax(most, self.patch_bound(made, d, box).0)
      }
      worst = fmax(worst, most)
      if most > tol {
        add.push(0.5 * (spans[j - 1] + spans[j]))
      }
    }
    if worst <= tol {
      if rev.swapped {
        self.unfolded(made, spans, circles)
      } else {
        self.unfolded(made, circles, spans)
      }
      return made
    }
    for x in add {
      if !extra.contains(x) {
        extra.push(x)
      }
    }
    if extra.length() > MAX_SPANS {
      break
    }
  }
  raise NotCovered("the offset of a spline surface that needs too fine a net")
}
