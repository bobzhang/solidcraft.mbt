// Which knots of a net can go. Ported from solidcore-kernel: nurbs/srf_tool/p3.rs
// (`remove_all_knots`), p2.rs (`remove_one_knot`), nurbs/basis_basic.rs
// (`find_all_span_maxima`) and nurbs/srf_deviation.rs (`certified_distance`), for surfaces
// without weights whose knots are clamped.

///|
/// The bound of a knot that isn't one to remove, as within a repeated one.
const NO_KNOT : Double = 1.7976931348623157e+308

///|
/// The bound of a knot that cannot be removed.
const STAYS : Double = 1.0e+25

///|
/// Which knots of the net can go with its surface moving no more than `tolerance`.
fn knot_check(net : ControlNet, tolerance : Double) -> KnotCheck {
  if !(tolerance.is_finite() && tolerance > 0.0) {
    return Skipped("tolerance")
  }
  if net.weights is Some(_) {
    return Skipped("rational")
  }
  if net.clamped != (true, true) {
    return Skipped("unclamped")
  }
  let left = without_knots(net, tolerance) catch {
    _ => return Skipped("failed")
  }
  let (u, v, points) = left
  let count = (points.length(), points[0].length())
  if count == (net.points.length(), net.points[0].length()) {
    return NoneRemovable
  }
  let bound = greatest_distance(net, u, v, points) catch {
    _ => return Skipped("failed")
  }
  if !(bound <= tolerance) {
    return Skipped("past_tolerance")
  }
  Removable(gone(net.knots.0, u), gone(net.knots.1, v), count, bound)
}

///|
/// The knots that `after` has less often than `before`, with how much less.
fn gone(
  before : Array[Double],
  after : Array[Double],
) -> Array[(Double, Int32)] {
  let out : Array[(Double, Int32)] = []
  let mut kept = 0
  let mut i = 0
  while i < before.length() {
    let k = before[i]
    let mut times = 0
    while i < before.length() && before[i] == k {
      times += 1
      i += 1
    }
    while kept < after.length() && after[kept] == k {
      times -= 1
      kept += 1
    }
    if times > 0 {
      out.push((k, times))
    }
  }
  out
}

///|
/// One direction of a surface whose knots are being removed. The lists keep their length;
/// `last` and `top` are the places of the last point and the last knot that count.
priv struct KnotRow {
  degree : Int32
  knots : Array[Double]
  mut last : Int32
  mut top : Int32
  /// The bound of the error of removing the knot, at the last place of each.
  bound : Array[Double]
  /// How often the knot is there, at the last place of each.
  times : Array[Int32]
  /// What counts as nothing when a basis function's peak is looked for.
  fine : Double
}

///|
fn KnotRow::new(
  degree : Int32,
  knots : Array[Double],
  count : Int32,
) -> KnotRow raise {
  let top = knots.length() - 1
  let side = {
    degree,
    knots: knots.copy(),
    last: count - 1,
    top,
    bound: Array::make(top + 1, NO_KNOT),
    times: Array::make(top + 1, 0),
    fine: 1.0e-5 * (knots[top] - knots[0]).abs(),
  }
  for i in 1..<=top {
    if !(knots[i - 1] <= knots[i]) {
      raise Refused("knots out of order")
    }
  }
  let mut i = degree + 1
  while i <= side.last {
    let first = i
    while i <= side.last && knots[i] == knots[i + 1] {
      i += 1
    }
    if i > side.last || i - first + 1 > degree {
      raise Refused("a knot repeated more often than the degree")
    }
    side.times[i] = i - first + 1
    i += 1
  }
  side
}

///|
/// The knot that costs the least: its place and its bound.
fn KnotRow::cheapest(self : KnotRow) -> (Int32, Double) {
  let mut at = self.degree + 1
  for i in (self.degree + 2)..<(self.top - self.degree) {
    if self.bound[i] < self.bound[at] {
      at = i
    }
  }
  (at, self.bound[at])
}

///|
/// Whether there is something between the knot `i` and the next.
fn KnotRow::span(self : KnotRow, i : Int32) -> Bool {
  self.knots[i] != self.knots[i + 1]
}

///|
/// A surface whose knots are being removed.
priv struct Thinning {
  u : KnotRow
  v : KnotRow
  points : Array[Array[@values.Vec3]]
  /// How far the surface may have moved so far, by its spans along u and v.
  moved : Array[Array[Double]]
  tolerance : Double
}

///|
fn Thinning::side(self : Thinning, along_u : Bool) -> KnotRow {
  if along_u {
    self.u
  } else {
    self.v
  }
}

///|
/// The point `i` along one direction, of the line `line` across it.
fn Thinning::point(
  self : Thinning,
  along_u : Bool,
  line : Int32,
  i : Int32,
) -> @values.Vec3 {
  if along_u {
    self.points[i][line]
  } else {
    self.points[line][i]
  }
}

///|
fn Thinning::put(
  self : Thinning,
  along_u : Bool,
  line : Int32,
  i : Int32,
  p : @values.Vec3,
) -> Unit {
  if along_u {
    self.points[i][line] = p
  } else {
    self.points[line][i] = p
  }
}

///|
fn Thinning::moved_at(
  self : Thinning,
  along_u : Bool,
  i : Int32,
  j : Int32,
) -> Double {
  if along_u {
    self.moved[i][j]
  } else {
    self.moved[j][i]
  }
}

///|
fn Thinning::set_moved(
  self : Thinning,
  along_u : Bool,
  i : Int32,
  j : Int32,
  x : Double,
) -> Unit {
  if along_u {
    self.moved[i][j] = x
  } else {
    self.moved[j][i] = x
  }
}

///|
/// The points that take the place of `first..=last` on a line when the knot at `at`, there
/// `times` times, goes once: `new[i - first + 1]` for the point `i`, with the unchanged points
/// beside them. The two halves meet where `ii` and `jj` say.
fn Thinning::removal(
  self : Thinning,
  along_u : Bool,
  line : Int32,
  at : Int32,
  times : Int32,
) -> (Array[@values.Vec3], Int32, Int32) {
  let side = self.side(along_u)
  let knots = side.knots
  let first = at - side.degree
  let last = at - times
  let off = first - 1
  let new = Array::make(last + 2 - off, self.point(along_u, line, off))
  new[last + 1 - off] = self.point(along_u, line, last + 1)
  let k = knots[at]
  let mut i = first
  let mut j = last
  let mut ii = 1
  let mut jj = last - off
  while j - i > 0 {
    let a = (knots[i + side.degree + 1] - knots[i]) / (k - knots[i])
    new[ii] = self.point(along_u, line, i).scale(a) + new[ii - 1].scale(1.0 - a)
    let end = knots[j + side.degree + 1]
    let b = (end - knots[j]) / (end - k)
    new[jj] = self.point(along_u, line, j).scale(b) + new[jj + 1].scale(1.0 - b)
    i += 1
    j -= 1
    ii += 1
    jj -= 1
  }
  (new, ii, jj)
}

///|
/// Raises the bound of the knot at `at` to the error of removing it once from any of the lines
/// `from..=to`.
fn Thinning::weigh(
  self : Thinning,
  along_u : Bool,
  at : Int32,
  from : Int32,
  to : Int32,
) -> Unit {
  let side = self.side(along_u)
  let knots = side.knots
  let first = at - side.degree
  let last = at - side.times[at]
  let mut most = if side.bound[at] == NO_KNOT { -1.0 } else { side.bound[at] }
  for line in from..<=to {
    let (new, ii, jj) = self.removal(along_u, line, at, side.times[at])
    let error = if (last - first) % 2 != 0 {
      (new[ii - 1] - new[jj + 1]).len()
    } else {
      let i = (first + last) / 2
      let t = (knots[at] - knots[i]) / (knots[i + side.degree + 1] - knots[i])
      (self.point(along_u, line, i) -
      (new[jj + 1].scale(t) + new[ii - 1].scale(1.0 - t))).len()
    }
    if error > most {
      most = error
    }
  }
  side.bound[at] = most
}

///|
/// Tries to remove the knot at `at`, whose bound is `cost`, once.
fn Thinning::step(
  self : Thinning,
  along_u : Bool,
  at : Int32,
  cost : Double,
) -> Unit {
  let side = self.side(along_u)
  let other = self.side(!along_u)
  let p = side.degree
  let times = side.times[at]
  let knots = side.knots
  let odd = (p + times) % 2 != 0
  let mut ratio = 0.0
  let k = (p + times + (if odd { 1 } else { 0 })) / 2
  let share : Array[Double] = []
  if odd {
    let a = (knots[at] - knots[at - k]) /
      (knots[at - k + p + 1] - knots[at - k])
    let b = (knots[at] - knots[at - k + 1]) /
      (knots[at - k + p + 2] - knots[at - k + 1])
    ratio = a / (a + b)
    let left = ratio * a
    let right = (1.0 - ratio) * (1.0 - b)
    let (low_l, high_l) = span_extremes(knots, at - k, p, side.fine)
    let (low_r, high_r) = span_extremes(knots, at - k + 1, p, side.fine)
    share.push(left * high_l[0])
    for i in 1..<=p {
      share.push(
        (high_l[i] * left - low_r[i - 1] * right)
        .abs()
        .fmax((high_r[i - 1] * right - low_l[i] * left).abs()),
      )
    }
    share.push(right * high_r[p])
  } else {
    share.append(span_extremes(knots, at - k, p, side.fine).1)
  }
  let spans = (0)
    .until(share.length())
    .map(n => at - k + n)
    .filter(i => side.span(i))
    .collect()
  let others = other.degree
    .until(other.top - other.degree)
    .filter(j => other.span(j))
    .collect()
  for i in spans {
    let more = share[i - at + k] * cost
    for j in others {
      if !(self.moved_at(along_u, i, j) + more <= self.tolerance) {
        side.bound[at] = STAYS
        return
      }
    }
  }
  for i in spans {
    let more = share[i - at + k] * cost
    for j in others {
      self.set_moved(along_u, i, j, self.moved_at(along_u, i, j) + more)
    }
  }
  let first = at - p
  let last = at - times
  let out = (2 * at - times - p) / 2
  for line in 0..<=other.last {
    let (new, ii, jj) = self.removal(along_u, line, at, times)
    if odd {
      new[jj + 1] = new[jj + 1].scale(ratio) + new[ii - 1].scale(1.0 - ratio)
    }
    let mut i = first
    let mut j = last
    while j - i > 0 {
      self.put(along_u, line, i, new[i - first + 1])
      self.put(along_u, line, j, new[j - first + 1])
      i += 1
      j -= 1
    }
    for i in (out + 1)..<=side.last {
      self.put(along_u, line, i - 1, self.point(along_u, line, i))
    }
  }
  // Two spans become one.
  if times == 1 {
    for j in others {
      self.set_moved(
        along_u,
        at - 1,
        j,
        self.moved_at(along_u, at - 1, j).fmax(self.moved_at(along_u, at, j)),
      )
    }
  } else {
    side.times[at - 1] = times - 1
  }
  for i in (at + 1)..<=side.top {
    side.bound[i - 1] = side.bound[i]
    side.times[i - 1] = side.times[i]
    knots[i - 1] = knots[i]
    for j in other.degree..<=other.last {
      self.set_moved(along_u, i - 1, j, self.moved_at(along_u, i, j))
    }
  }
  side.last -= 1
  side.top -= 1
  let from = if at - p > p + 1 { at - p } else { p + 1 }
  let to = if side.last < at + p - times { side.last } else { at + p - times }
  for i in from..<=to {
    if side.span(i) && side.bound[i] != STAYS {
      self.weigh(along_u, i, 0, other.last)
    }
  }
  for j in (other.degree + 1)..<=other.last {
    if other.span(j) && other.bound[j] != STAYS {
      self.weigh(!along_u, j, first, last)
    }
  }
}

///|
/// The knots along u and v and the points left when every knot is removed that can be, the
/// cheapest first, with the surface moving no more than `tolerance`.
fn without_knots(
  net : ControlNet,
  tolerance : Double,
) -> (Array[Double], Array[Double], Array[Array[@values.Vec3]]) raise {
  let finite = (p : @values.Vec3) => {
    p.x.abs() < 1.0e+100 && p.y.abs() < 1.0e+100 && p.z.abs() < 1.0e+100
  }
  if !net.points.iter().all(row => row.iter().all(finite)) {
    raise Refused("a point that is nowhere")
  }
  let u = KnotRow::new(net.degree.0, net.knots.0, net.points.length())
  let v = KnotRow::new(net.degree.1, net.knots.1, net.points[0].length())
  let work = {
    u,
    v,
    points: net.points.map(row => row.copy()),
    moved: Array::makei(u.top + 1, _ => Array::make(v.top + 1, 0.0)),
    tolerance,
  }
  for along_u in [true, false] {
    let side = work.side(along_u)
    for i in (side.degree + 1)..<=side.last {
      if side.times[i] > 0 {
        work.weigh(along_u, i, 0, work.side(!along_u).last)
      }
    }
  }
  // Each step takes a knot away or settles that it stays.
  let most = 2 * (u.top + v.top)
  let mut steps = 0
  while true {
    let (at_u, cost_u) = u.cheapest()
    let (at_v, cost_v) = v.cheapest()
    let done = (cost : Double) => cost == NO_KNOT || cost == STAYS
    if done(cost_u) && done(cost_v) {
      break
    }
    if cost_u < cost_v {
      work.step(true, at_u, cost_u)
    } else {
      work.step(false, at_v, cost_v)
    }
    steps += 1
    if steps > most {
      raise Refused("knots that neither go nor stay")
    }
  }
  (
    Array::makei(u.top + 1, i => u.knots[i]),
    Array::makei(v.top + 1, i => v.knots[i]),
    Array::makei(u.last + 1, i => {
      Array::makei(v.last + 1, j => work.points[i][j])
    }),
  )
}

///|
/// The basis function `N[i, p]` over `knots` and its first two derivatives at `u`, from the left
/// where a knot is.
fn basis_at(
  knots : Array[Double],
  i : Int32,
  p : Int32,
  u : Double,
) -> (Double, Double, Double) {
  let mut row = Array::makei(p + 1, j => {
    let a = knots[i + j]
    let b = knots[i + j + 1]
    if (a < u && u <= b) || (u == knots[0] && a <= u && u < b) {
      1.0
    } else {
      0.0
    }
  })
  let per = (x : Double, d : Double) => if d > 0.0 { x / d } else { 0.0 }
  let slopes = (row : Array[Double], q : Int32) => {
    Array::makei(row.length() - 1, j => {
      q.to_double() *
      (
        per(row[j], knots[i + j + q] - knots[i + j]) -
        per(row[j + 1], knots[i + j + q + 1] - knots[i + j + 1])
      )
    })
  }
  let mut d1 = 0.0
  let mut d2 = 0.0
  for q in 1..<=p {
    if q == p - 1 {
      d2 = slopes(slopes(row, q), p)[0]
    }
    if q == p {
      d1 = slopes(row, p)[0]
    }
    let below = row
    row = Array::makei(below.length() - 1, j => {
      per(u - knots[i + j], knots[i + j + q] - knots[i + j]) * below[j] +
      per(knots[i + j + q + 1] - u, knots[i + j + q + 1] - knots[i + j + 1]) *
      below[j + 1]
    })
  }
  (row[0], d1, d2)
}

///|
/// The place and height of the peak of `N[i, p]`; none when it isn't found.
fn basis_peak(
  knots : Array[Double],
  i : Int32,
  p : Int32,
  fine : Double,
) -> (Double, Double)? {
  let from = knots[i]
  let to = knots[i + p + 1]
  let pace = (to - from) / (p * 10).to_double()
  let mut low = from
  let mut high = from
  while high < to {
    low = high
    high = (high + pace).fmin(to)
    if basis_at(knots, i, p, high).1 < 0.0 {
      break
    }
    if high == low {
      return None
    }
  }
  for _ in 0..<20 {
    let mut u = 0.5 * (low + high)
    for _ in 0..<20 {
      let (n, d1, d2) = basis_at(knots, i, p, u)
      if d1.abs() < fine && n > fine {
        return Some((u, n))
      }
      let step = d1 / d2
      if !step.is_finite() {
        return None
      }
      u -= step
      if u <= from || u >= to {
        break
      }
    }
    let pace = (high - low) / 10.0
    high = low
    for _ in 0..<10 {
      low = high
      high += pace
      if basis_at(knots, i, p, high).1 < 0.0 {
        break
      }
    }
  }
  None
}

///|
/// The least and the greatest of `N[i, p]` over each of its `p + 1` spans; 0 and 1 where its
/// peak isn't found.
fn span_extremes(
  knots : Array[Double],
  i : Int32,
  p : Int32,
  fine : Double,
) -> (Array[Double], Array[Double]) {
  if p == 1 {
    return ([0.0, 0.0], [1.0, 1.0])
  }
  let mut same = 1
  for k in (i + 1)..<(i + p) {
    if knots[k] == knots[k + 1] {
      same += 1
    }
  }
  if same == p {
    let low = Array::make(p + 1, 1.0)
    low[0] = if knots[i] == knots[i + 1] { 1.0 } else { 0.0 }
    low[p] = if knots[i + p] == knots[i + p + 1] { 1.0 } else { 0.0 }
    return (low, Array::make(p + 1, 1.0))
  }
  let unknown = (Array::make(p + 1, 0.0), Array::make(p + 1, 1.0))
  guard basis_peak(knots, i, p, fine) is Some((peak, height)) else {
    return unknown
  }
  guard (0)
    .until(p + 1)
    .find_first(k => peak >= knots[i + k] && peak < knots[i + k + 1])
    is Some(top) else {
    return unknown
  }
  let at = (k : Int32) => basis_at(knots, i, p, knots[i + k]).0
  let low : Array[Double] = []
  let high : Array[Double] = []
  for k in 0..<=p {
    let a = at(k)
    let b = at(k + 1)
    if k < top {
      low.push(a)
      high.push(b)
    } else if k == top {
      low.push(if a < b { a } else { b })
      high.push(height)
    } else {
      low.push(b)
      high.push(a)
    }
  }
  (low, high)
}

///|
/// How far the surface of the net and the one with fewer knots are apart at most at any (u, v),
/// rounding counted: the greatest distance of the control points of the patches both are cut
/// into, for the difference of two patches lies within that of their points.
fn greatest_distance(
  net : ControlNet,
  u : Array[Double],
  v : Array[Double],
  points : Array[Array[@values.Vec3]],
) -> Double raise {
  let (p, q) = net.degree
  let corner = net.points[0][0]
  let breaks = (knots : Array[Double]) => {
    let inner = knots.filter(k => k > knots[0] && k < knots[knots.length() - 1])
    inner.dedup()
    inner
  }
  let at_u = breaks(net.knots.0)
  let at_v = breaks(net.knots.1)
  let mut size = 0.0
  let cut = (
    u : Array[Double],
    v : Array[Double],
    points : Array[Array[@values.Vec3]],
  ) => {
    let rows = points.map(row => {
      let line = row.map(p => {
        let d = p - corner
        size = size.fmax(d.x.abs()).fmax(d.y.abs()).fmax(d.z.abs())
        @geom.HPoint::{ x: d.x, y: d.y, z: d.z, w: 1.0, }
      })
      @nurbs.insert_to_multiplicity(q, v, line, at_v, q).1
    })
    Array::makei(rows[0].length(), j => {
      @nurbs.insert_to_multiplicity(p, u, rows.map(row => row[j]), at_u, p).1
    })
  }
  let gamma = (n : Int32) => {
    let e = n.to_double() * 1.1102230246251565e-16
    e / (1.0 - e)
  }
  let a = cut(net.knots.0, net.knots.1, net.points)
  let b = cut(u, v, points)
  let mut most = 0.0
  for j, column in a {
    for i, x in column {
      let y = b[j][i]
      let d = @values.vec3(x.x - y.x, x.y - y.y, x.z - y.z).len() *
        (1.0 + gamma(8))
      if !(d <= most) {
        most = d
      }
    }
  }
  // The knots put in, each of which rounds every coordinate it makes.
  let joined = (inner : Int32, degree : Int32) => (inner + 2) * degree + 2
  let whole = joined(at_u.length(), p) + joined(at_v.length(), q)
  let rounding = (knots : Int32) => {
    let more = if whole > knots { whole - knots } else { 0 }
    gamma((more + 1) * 12) * 2.0 * size
  }
  let own = rounding(net.knots.0.length() + net.knots.1.length()) +
    rounding(u.length() + v.length()) +
    2.0 * gamma(2) * size
  (most + 2.0 * own) * (1.0 + gamma(2))
}
