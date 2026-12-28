// solidcore/crates/solidcore-kernel/src/nurbs/srf_rebuild.rs: a B-spline surface refitted to new
// degrees with spans of one length over its own domain, and the boundary rows such a refit holds
// exactly. New in this port: the least-squares fit solves the normal equations of `nurbs/`, and a
// row whose degree rises is read off its blossoms where the original raises it and inserts knots
// (the same row but for rounding). Left out: the kernel's cancel token.

///|
/// The most control points a refit makes along one direction.
pub const MAX_REFIT_COUNT : Int32 = 4096

///|
/// The most control points `uniform_on` places knots for.
const MAX_PLACED : Int32 = 16385

///|
/// The kernel's zero for parameters.
const PARAM_ZERO : Double = 1.2e-8

///|
/// A side of a surface's box: u at its start, u at its end, v at its start, v at its end.
#derive(Eq, Compare, @debug.Debug)
pub(all) enum BoxSide {
  Left
  Right
  Bottom
  Top
}

///|
/// Whether a row along the side runs along v.
pub fn BoxSide::runs_along_v(self : BoxSide) -> Bool {
  self is (Left | Right)
}

///|
/// The control points a refit of `degree` with `spans` spans makes along one direction.
pub fn refit_count(degree : Int32, spans : Int32) -> Int32? {
  if degree <= 0 ||
    degree > @nurbs.MAX_SPLINE_DEGREE ||
    spans <= 0 ||
    spans > MAX_REFIT_COUNT - degree ||
    spans + degree < 2 {
    None
  } else {
    Some(spans + degree)
  }
}

///|
/// The samples of a refit of `count` control points: four for each, and one more.
fn refit_samples(count : Int32) -> Int32 {
  4 * count + 1
}

///|
/// The samples a refit takes, rows times columns.
pub fn refit_budget(degree : (Int32, Int32), spans : (Int32, Int32)) -> Int64? {
  match (refit_count(degree.0, spans.0), refit_count(degree.1, spans.1)) {
    (Some(u), Some(v)) =>
      Some(refit_samples(u).to_int64() * refit_samples(v).to_int64())
    _ => None
  }
}

///|
/// The clamped knots of `count` control points of `degree`, their spans of one length, on `[a, b]`.
fn uniform_on(
  count : Int32,
  degree : Int32,
  a : Double,
  b : Double,
) -> Array[Double] raise {
  if count > MAX_PLACED {
    raise RefitInvalid("more control points than a refit places")
  }
  if !(a.is_finite() && b.is_finite() && a < b) {
    raise RefitInvalid("a domain not finite or not rising")
  }
  let length = b - a
  if !length.is_finite() {
    raise RefitInvalid("a domain longer than the floating range")
  }
  if degree < 1 || count <= degree {
    raise RefitInvalid("a degree or span count out of range")
  }
  let spans = count - degree
  let knots = Array::make(degree + 1, a)
  for i in 1..<spans {
    knots.push(a + length * (i.to_double() / spans.to_double()))
  }
  for _ in 0..<=degree {
    knots.push(b)
  }
  for i in degree..<(degree + spans) {
    if !(knots[i] < knots[i + 1]) {
      raise RefitInvalid("a domain too narrow for its knots")
    }
  }
  knots
}

///|
fn check_clamped(s : TensorNet) -> Unit raise {
  let (nu, nv) = s.count()
  if !(ends_clamped(s.knots.0, s.degree.0) &&
    ends_clamped(s.knots.1, s.degree.1)) {
    raise RefitInvalid("knots not clamped")
  }
  if nu < 1 ||
    nv < 1 ||
    s.points.any(r => r.length() != nv) ||
    s.knots.0.length() != nu + s.degree.0 + 1 ||
    s.knots.1.length() != nv + s.degree.1 + 1 {
    raise RefitInvalid("knots that do not fit the net")
  }
}

///|
/// The control points along u and along v.
pub fn TensorNet::count(self : TensorNet) -> (Int32, Int32) {
  match self.points {
    [first, ..] => (self.points.length(), first.length())
    [] => (0, 0)
  }
}

///|
/// The knots a refit of `s` is made on; `None` for a degree or span count out of range.
pub fn refit_knots(
  s : TensorNet,
  degree : (Int32, Int32),
  spans : (Int32, Int32),
) -> (Array[Double], Array[Double])? raise RefitError {
  only_refit(() => {
    check_clamped(s)
    guard refit_count(degree.0, spans.0) is Some(nu) &&
      refit_count(degree.1, spans.1) is Some(nv) else {
      return None
    }
    let (u, v) = s.knots
    Some(
      (
        uniform_on(nu, degree.0, u[0], u[u.length() - 1]),
        uniform_on(nv, degree.1, v[0], v[v.length() - 1]),
      ),
    )
  })
}

///|
/// The control points of the patches the certified bound of `s` against a surface of `degree` on
/// `knots` cuts each of them into.
pub fn certificate_points(
  s : TensorNet,
  degree : (Int32, Int32),
  knots : (Array[Double], Array[Double]),
) -> Int64 {
  patch_points(
    (s.knots.0, knots.0),
    (s.knots.1, knots.1),
    (s.degree.0.max(degree.0), s.degree.1.max(degree.1)),
  )
}

///|
/// The least-squares spline of `space` through the first and last of the samples at `params`: how to
/// make it from any row of samples (`approx_knots`).
fn least_squares(
  space : @nurbs.Space,
  params : Array[Double],
) -> ((Array[@values.Vec3]) -> Array[@values.Vec3] raise) raise {
  let n = space.count() - 1
  let p = space.degree()
  let m = params.length() - 1
  if n < 2 {
    return q => [q[0], q[m]]
  }
  let rows = []
  let normal = @nurbs.Normal::new(n - 1, p)
  for k in 1..<m {
    let (first, values) = space.basis(params[k], 0)
    rows.push((first, values))
    for i, a in values {
      let r = first + i
      if r < 1 || r > n - 1 {
        continue
      }
      for j, b in values {
        let s = first + j
        if s >= 1 && s <= n - 1 {
          normal.add(r - 1, s - 1, a * b)
        }
      }
    }
  }
  q => {
    let (x, y, z) = (
      Array::make(n - 1, 0.0),
      Array::make(n - 1, 0.0),
      Array::make(n - 1, 0.0),
    )
    // measured from the first point, so that samples in a plane or on a line stay there
    let from = q[0]
    let end = q[m] - from
    for k in 1..<m {
      let (first, values) = rows[k - 1]
      let mut d = q[k] - from
      let last = n - first
      if last < values.length() {
        d = d - end.scale(values[last])
      }
      for i, a in values {
        let r = first + i
        if r >= 1 && r <= n - 1 {
          x[r - 1] += a * d.x
          y[r - 1] += a * d.y
          z[r - 1] += a * d.z
        }
      }
    }
    let (x, y, z) = (normal.solve(x), normal.solve(y), normal.solve(z))
    let out = [from]
    for i in 0..<(n - 1) {
      out.push(from + v3(x[i], y[i], z[i]))
    }
    out.push(q[m])
    out
  }
}

///|
/// The point a row of control points is, where it is one: the same numbers, or for a rational
/// surface the same point projectively. Its first Euclidean point.
fn exact_pole(row : Array[@geom.HPoint], rational : Bool) -> @values.Vec3? {
  guard row is [c, .. rest] else { return None }
  let same = (q : @geom.HPoint) => {
    if rational {
      q.x * c.w == c.x * q.w && q.y * c.w == c.y * q.w && q.z * c.w == c.z * q.w
    } else {
      q.x == c.x && q.y == c.y && q.z == c.z
    }
  }
  if !rest.iter().all(same) {
    return None
  }
  if rational {
    Some(v3(c.x / c.w, c.y / c.w, c.z / c.w))
  } else {
    Some(v3(c.x, c.y, c.z))
  }
}

///|
/// The row of the net along `side`, in the order of the other parameter.
pub fn TensorNet::row_along(
  self : TensorNet,
  side : BoxSide,
) -> Array[@geom.HPoint] {
  let (nu, nv) = self.count()
  match side {
    Left => self.points[0].copy()
    Right => self.points[nu - 1].copy()
    Bottom => self.points.map(r => r[0])
    Top => self.points.map(r => r[nv - 1])
  }
}

///|
/// Its row along `side` made `row`; false where that has another length.
pub fn TensorNet::set_row(
  self : TensorNet,
  side : BoxSide,
  row : Array[@geom.HPoint],
) -> Bool {
  let (nu, nv) = self.count()
  if row.length() != (if side.runs_along_v() { nv } else { nu }) {
    return false
  }
  for k, p in row {
    match side {
      Left => self.points[0][k] = p
      Right => self.points[nu - 1][k] = p
      Bottom => self.points[k][0] = p
      Top => self.points[k][nv - 1] = p
    }
  }
  true
}

///|
/// `s` refitted to `degree` with `spans` spans of one length each way over its own domain: the
/// least-squares fit through its boundary rows of its samples at even steps, four for each
/// control point each way and one more. A side that is a pole stays its point.
pub fn refit(
  s : TensorNet,
  degree : (Int32, Int32),
  spans : (Int32, Int32),
  max_samples : Int64,
) -> TensorNet raise RefitError {
  only_refit(() => {
    check_net_as(s, s.rational)
    guard refit_count(degree.0, spans.0) is Some(nu) &&
      refit_count(degree.1, spans.1) is Some(nv) &&
      refit_knots(s, degree, spans) is Some((uk, vk)) else {
      raise RefitInvalid("a degree or span count out of range")
    }
    let (mu, mv) = (refit_samples(nu), refit_samples(nv))
    if mu.to_int64() * mv.to_int64() > max_samples {
      raise RefitInvalid("too many samples")
    }
    let steps = (count : Int32, knots : Array[Double]) => {
      uniform_on(count, 1, knots[0], knots[knots.length() - 1])[1:count + 1].to_owned()
    }
    let (pu, pv) = (steps(mu, uk), steps(mv, vk))
    let (own_u, own_v) = (
      @nurbs.Space::new(s.degree.0, s.knots.0),
      @nurbs.Space::new(s.degree.1, s.knots.1),
    )
    let at_v = pv.map(t => own_v.basis_left(t, 0))
    let grid = pu.map(t => {
      let bu = own_u.basis_left(t, 0)
      at_v.map(bv => {
        let q = @nurbs.contract(s.points, bu, bv)
        if s.rational {
          v3(q.x / q.w, q.y / q.w, q.z / q.w)
        } else {
          v3(q.x, q.y, q.z)
        }
      })
    })
    let fit_u = least_squares(@nurbs.Space::new(degree.0, uk), pu)
    let columns = Array::makei(mv, b => fit_u(grid.map(row => row[b])))
    let fit_v = least_squares(@nurbs.Space::new(degree.1, vk), pv)
    let points = Array::makei(nu, i => {
      fit_v(columns.map(c => c[i])).map(p => @geom.HPoint::weighted(p, 1.0))
    })
    let out : TensorNet = { degree, knots: (uk, vk), points, rational: false, }
    for side in [BoxSide::Left, Bottom, Right, Top] {
      if exact_pole(s.row_along(side), s.rational) is Some(p) {
        let n = if side.runs_along_v() { nv } else { nu }
        ignore(
          out.set_row(side, Array::make(n, @geom.HPoint::weighted(p, 1.0))),
        )
      }
    }
    if !out.points.all(r => r.all(p => p.is_finite())) {
      raise RefitInvalid("the fit is not finite")
    }
    out
  })
}

///|
/// Each distinct value strictly inside a knot vector's ends, with how often it is there.
fn inner_knots(knots : Array[Double]) -> Array[(Double, Int32)] {
  guard knots is [a, .., b] else { return [] }
  let out : Array[(Double, Int32)] = []
  for k in knots {
    if !(k > a && k < b) {
      continue
    }
    match out {
      [.., (x, m)] if x == k => out[out.length() - 1] = (x, m + 1)
      _ => out.push((k, 1))
    }
  }
  out
}

///|
/// A boundary row of a surface in a refit's space: its control points in the order of the other
/// parameter, and the knots they are on.
#derive(Eq, @debug.Debug)
pub(all) struct HeldRow {
  points : Array[@geom.HPoint]
  knots : Array[Double]
}

///|
/// The target's slots the rounded own knots take, one each and in order, so that the knots placed
/// rise from `start`; `None` where there are none (`rounded_slots`).
fn rounded_slots(
  target : Array[(Double, Int32)],
  fixed : Array[(Double, Int32)?],
  own : Array[(Double, Int32)],
  slack : Double,
  start : Double,
) -> Array[Int32]? {
  // each state reached at a slot (own knots placed, whether this slot took one), with the one
  // it came from
  let steps : Array[Array[((Int32, Bool), (Int32, Bool))]] = []
  let mut alive = [(0, false)]
  for i, goal in target {
    let (y, wanted) = goal
    let next : Array[((Int32, Bool), (Int32, Bool))] = []
    let enter = (to : (Int32, Bool), from : (Int32, Bool)) => {
      if !next.any(s => s.0 == to) {
        next.push((to, from))
      }
    }
    for from in alive {
      let (j, took) = from
      let before = if took {
        own[j - 1].0
      } else if i > 0 {
        target[i - 1].0
      } else {
        start
      }
      if y > before {
        enter((j, false), from)
      }
      if fixed[i] is None &&
        own.get(j) is Some((x, m)) &&
        (x - y).abs() <= slack &&
        m <= wanted &&
        x > before {
        enter((j + 1, true), from)
      }
    }
    if target.get(i + 1) is Some((later, _)) {
      next.retain(s => {
        match own.get(s.0.0) {
          Some((x, _)) => later - x <= slack
          None => true
        }
      })
    }
    if next.is_empty() {
      return None
    }
    next.sort_by((a, b) => a.0.compare(b.0))
    alive = next.map(s => s.0)
    steps.push(next)
  }
  guard alive.iter().find_first(s => s.0 == own.length()) is Some(end) else {
    return None
  }
  let mut at = end
  let slots = Array::make(own.length(), 0)
  for i = steps.length() - 1; i >= 0; i = i - 1 {
    guard steps[i].iter().find_first(s => s.0 == at) is Some((_, before)) else {
      return None
    }
    if at.1 {
      slots[at.0 - 1] = i
    }
    at = before
  }
  Some(slots)
}

///|
/// The control points of the row `points` of degree `p` on `own`, raised to degree `q` on `knots`,
/// which hold it: each the blossom of the raised row at the `q` knots after its own.
fn raised_row(
  points : Array[@geom.HPoint],
  own : Array[Double],
  p : Int32,
  knots : Array[Double],
  q : Int32,
) -> Array[@geom.HPoint] raise {
  let count = knots.length() - q - 1
  let pieces : Map[Int32, Array[@geom.HPoint]] = Map([])
  let out = []
  for i in 0..<count {
    // a span among the knots i ..= i + q + 1, the middlemost with length
    let mut span = -1
    let mut away = 0
    for j in i..<=(i + q) {
      let off = (2 * j - (2 * i + q)).abs()
      if knots[j] < knots[j + 1] && (span < 0 || off < away) {
        span = j
        away = off
      }
    }
    if span < 0 {
      raise internal("a knot more often than its degree")
    }
    let (a, b) = (knots[span], knots[span + 1])
    let piece = match pieces.get(span) {
      Some(piece) => piece
      None => {
        let cut = BezierPiece::of(own, p, a, b, q)
        let piece = cut.weights.map(w => {
          let mut sum : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
          for h, x in w {
            sum = sum + points[cut.first + h].scale(x)
          }
          sum
        })
        pieces[span] = piece
        piece
      }
    }
    let d = piece.copy()
    for r in 1..<=q {
      let f = (knots[i + r] - a) / (b - a)
      for h in 0..<=(q - r) {
        d[h] = d[h].scale(1.0 - f) + d[h + 1].scale(f)
      }
    }
    out.push(d[0])
  }
  out
}

///|
/// The boundary row of `s` along `side` in the space of `degree` on `knots`, where that space holds it:
/// decided from the knots alone, a knot of `s` within the rounding of placing it standing for the
/// space's. The row comes on the knots returned with it.
pub fn held_row(
  s : TensorNet,
  side : BoxSide,
  degree : Int32,
  knots : Array[Double],
) -> HeldRow? raise RefitError {
  only_refit(() => {
    check_clamped(s)
    let (own_degree, own_knots) = if side.runs_along_v() {
      (s.degree.1, s.knots.1)
    } else {
      (s.degree.0, s.knots.0)
    }
    let count = knots.length() - degree - 1
    if !ends_clamped(knots, degree) || count < 1 {
      raise RefitInvalid("knots not clamped")
    }
    let row = s.row_along(side)
    if own_degree > degree || (s.rational && !row.all(c => c.w == 1.0)) {
      return None
    }
    let raise_by = degree - own_degree
    let (a, b) = (knots[0], knots[knots.length() - 1])
    if own_knots[0] != a || own_knots[own_knots.length() - 1] != b {
      return None
    }
    let slack = 8.0 *
      2.220446049250313e-16 *
      fmax(fmax(a.abs(), b.abs()), b - a)
    let own = inner_knots(own_knots).map(k => (k.0, k.1 + raise_by))
    let target = inner_knots(knots)
    // each own knot must be a target knot at least as often: an exact match first, then one within
    // the slack in knot order, each target knot taken by one own knot only
    let matched : Array[(Double, Int32)?] = target.map(_ => None)
    let rounded = []
    for k in own {
      match target.search_by(t => t.0 == k.0) {
        Some(at) => {
          if k.1 > target[at].1 {
            return None
          }
          matched[at] = Some(k)
        }
        None => rounded.push(k)
      }
    }
    guard rounded_slots(target, matched, rounded, slack, a) is Some(taken) else {
      return None
    }
    for i, at in taken {
      matched[at] = Some(rounded[i])
    }
    let placed = target.mapi((i, t) => {
      match matched[i] {
        Some((x, _)) => x
        None => t.0
      }
    })
    for i in 1..<placed.length() {
      if placed[i - 1] >= placed[i] {
        return None
      }
    }
    let refined = Array::make(degree + 1, a)
    for i, t in target {
      for _ in 0..<t.1 {
        refined.push(placed[i])
      }
    }
    for _ in 0..<=degree {
      refined.push(b)
    }
    if refined.length() != knots.length() {
      raise internal("a refined row of another length than its knots")
    }
    let points = if refined == own_knots && raise_by == 0 {
      row
    } else if raise_by == 0 {
      let from = @nurbs.Space::new(degree, own_knots)
      @nurbs.embed(from, row, @nurbs.Space::new(degree, refined))
    } else {
      raised_row(row, own_knots, own_degree, refined, degree)
    }
    Some({ points: points.map(p => { ..p, w: 1.0, }), knots: refined, })
  })
}

///|
/// `knots` carried onto the domain of `onto`, the other way round for `reversed`, its ends exact;
/// `None` where the new domain can't hold them.
pub fn knots_onto(
  knots : Array[Double],
  onto : Array[Double],
  reversed : Bool,
) -> Array[Double]? raise RefitError {
  if knots.length() != onto.length() {
    raise RefitInvalid("knot vectors of different lengths")
  }
  guard knots is [first, .., last] && onto is [a, .., b] else {
    raise RefitInvalid("an empty knot vector")
  }
  if !(last > first && b > a) {
    raise RefitInvalid("a domain with no length")
  }
  if !reversed && first == a && last == b {
    return Some(knots.copy())
  }
  let (span, to) = (last - first, b - a)
  let place = (k : Double) => {
    if k == first {
      if reversed {
        b
      } else {
        a
      }
    } else if k == last {
      if reversed {
        a
      } else {
        b
      }
    } else if reversed {
      a + to * ((last - k) / span)
    } else {
      a + to * ((k - first) / span)
    }
  }
  let source = if reversed { knots.rev().map(k => -k) } else { knots }
  let out = (if reversed { knots.rev() } else { knots }).map(place)
  for i, k in out {
    if !k.is_finite() {
      return None
    }
    if i > 0 {
      let (s0, s1, o0) = (source[i - 1], source[i], out[i - 1])
      if (s0 < s1) != (o0 < k) || (s0 == s1) != (o0 == k) {
        return None
      }
    }
  }
  Some(out)
}

///|
/// Whether two knot vectors are one up to an affine map, to the kernel's zero for parameters.
pub fn knots_match(
  a : Array[Double],
  b : Array[Double],
  reversed : Bool,
) -> Bool raise RefitError {
  guard a is [first, .., last] else {
    raise RefitInvalid("an empty knot vector")
  }
  guard knots_onto(b, a, reversed) is Some(mapped) else { return false }
  let span = last - first
  for i, x in a {
    if !((x - mapped[i]).abs() <= PARAM_ZERO * span) {
      return false
    }
  }
  true
}
