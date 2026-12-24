// Ported from solidcore-sweep: sweep/loft_sections/runs.rs.
// A loft section's runs of one drawn curve, each joined into one B-spline, and every column of
// runs brought to one parameter and one knot vector for the skin. The module notes there say
// why; the comments here only name the parts.
//
// Left out: `unify_curves` and `joined_any_degree`, which only the rails and sheets call.

///|
/// The highest degree a section curve may have.
const MAX_CURVE_DEGREE : Int32 = 25

///|
/// The most Bézier spans the curves of one section may have in all.
const MAX_SPANS : Int32 = 100_000

///|
/// How many times the shared-knot merge of a column repeats at most.
const SHARE_PASSES : Int32 = 16

///|
/// Knots of two sections closer than would put their control points this near share one knot.
const MIN_CONTROL_GAP : Double = 1.0e-6

///|
/// How far, in units of the last place of the largest coordinate, a joint knot's removal may
/// move the curve.
const REMOVAL : Double = 128.0

///|
/// The kernel's zero of a first derivative (`EFF_ZERO_SQRT`).
const ONE_DERIVATIVE : Double = 1.0e-6

///|
/// The highest degree a matched run may reach (NLib's largest).
const MATCHED_MAX_DEGREE : Int32 = 17

///|
/// How far apart, against the size of their coordinates, two runs' ends may lie and still meet.
const JOINT_GAP : Double = 1.0e-9

///|
/// An exact curve of a loft section: its degree, its clamped knots and its homogeneous control
/// points.
priv struct SectionCurve {
  degree : Int32
  knots : Array[Double]
  points : Array[@geom.HPoint]
}

///|
/// A loft section as its pieces, end to end, and which of them come from one drawn curve:
/// `joins[i]` says piece `i` comes from the same drawn curve as piece `i - 1`.
priv struct RunSection {
  pieces : Array[SectionCurve]
  joins : Array[Bool]
}

///|
/// A run of a section as the skin takes it.
priv struct SectionRun {
  /// The run as one curve, on [0, 1].
  curve : SectionCurve
  /// The section's pieces the run covers, in order.
  pieces : Array[Int32]
  /// The piece the run is, unchanged, where it is one piece left as given.
  given : Int32?
}

///|
fn hp(x : Double, y : Double, z : Double, w : Double) -> @geom.HPoint {
  { x, y, z, w, }
}

///|
fn h_lerp(a : @geom.HPoint, b : @geom.HPoint, t : Double) -> @geom.HPoint {
  {
    x: a.x + (b.x - a.x) * t,
    y: a.y + (b.y - a.y) * t,
    z: a.z + (b.z - a.z) * t,
    w: a.w + (b.w - a.w) * t,
  }
}

///|
fn h_scaled(a : @geom.HPoint, s : Double) -> @geom.HPoint {
  { x: a.x * s, y: a.y * s, z: a.z * s, w: a.w * s, }
}

///|
fn h_point(h : @geom.HPoint) -> @values.Vec3 {
  v3(h.x / h.w, h.y / h.w, h.z / h.w)
}

///|
fn h_finite(h : @geom.HPoint) -> Bool {
  h.x.is_finite() && h.y.is_finite() && h.z.is_finite() && h.w.is_finite()
}

///|
/// A chain of Bézier spans of one degree, end to end, each over its width of the chain's
/// parameter: what a run is joined from.
priv struct Chain {
  degree : Int32
  spans : Array[Array[@geom.HPoint]]
  widths : Array[Double]
  pieces : Array[Int32]
  given : Int32?
  /// Joined from more than one piece (or a half of such a run).
  joined : Bool
}

///|
/// Checks a section curve: degree, counts, clamped non-decreasing finite knots with a span,
/// finite points and positive finite weights.
fn check_curve(c : SectionCurve) -> Unit raise LoftError {
  let p = c.degree
  let n = c.points.length()
  guard p >= 1 &&
    p <= MAX_CURVE_DEGREE &&
    n > p &&
    n <= MAX_SPANS &&
    c.knots.length() == n + p + 1 else {
    raise Invalid(
      "a loft section curve's degree, points and knots do not agree",
    )
  }
  for i, u in c.knots {
    guard u.is_finite() && (i == 0 || !(u < c.knots[i - 1])) else {
      raise Invalid(
        "a loft section curve's knots are not finite and increasing",
      )
    }
  }
  let a = c.knots[p]
  let b = c.knots[n]
  let mut clamped = b > a
  for i in 0..<c.knots.length() {
    if i <= p {
      clamped = clamped && c.knots[i] == a
    }
    if i >= n {
      clamped = clamped && c.knots[i] == b
    }
  }
  guard clamped else {
    raise Invalid("a loft section curve's knots are not clamped round a span")
  }
  for e in interior(p, c.knots) {
    guard e.1 <= p else {
      raise Invalid(
        "a loft section curve has an inner knot more often than its degree",
      )
    }
  }
  for h in c.points {
    guard h_finite(h) && h.w > 0.0 else {
      raise Invalid(
        "a loft section curve's points are not finite or its weights not positive",
      )
    }
  }
}

///|
/// The knots and points of degree `p` with `u` inserted once (Boehm), for `u` strictly inside
/// the curve's range.
fn insert_once(
  p : Int32,
  knots : Array[Double],
  points : Array[@geom.HPoint],
  u : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise LoftError {
  let mut k = knots.length() - 1
  while k >= 0 && !(at(knots, k) <= u) {
    k = k - 1
  }
  guard k >= p && k + 1 < knots.length() && k < points.length() else {
    raise Failed("a knot cannot be inserted")
  }
  let out : Array[@geom.HPoint] = []
  for i in 0..<(points.length() + 1) {
    if i + p <= k {
      out.push(at(points, i))
    } else if i > k {
      out.push(at(points, i - 1))
    } else {
      let ui = at(knots, i)
      let alpha = (u - ui) / (at(knots, i + p) - ui)
      guard alpha.is_finite() else { raise Failed("a knot cannot be inserted") }
      out.push(h_lerp(at(points, i - 1), at(points, i), alpha))
    }
  }
  let kn : Array[Double] = []
  for i, x in knots {
    kn.push(x)
    if i == k {
      kn.push(u)
    }
  }
  (kn, out)
}

///|
/// The distinct interior knots of a clamped knot vector of degree `p` with their
/// multiplicities.
fn interior(p : Int32, knots : Array[Double]) -> Array[(Double, Int32)] {
  let n = knots.length() - p - 1
  let out : Array[(Double, Int32)] = []
  for i in (p + 1)..<n {
    let u = knots[i]
    match out.last() {
      Some((x, m)) if x == u => out[out.length() - 1] = (x, m + 1)
      _ => out.push((u, 1))
    }
  }
  out
}

///|
/// A checked section curve's Bézier spans and their widths (its knot spans).
fn beziers(
  c : SectionCurve,
) -> (Array[Array[@geom.HPoint]], Array[Double]) raise LoftError {
  check_curve(c)
  let p = c.degree
  let mut knots = c.knots
  let mut points = c.points
  for e in interior(p, c.knots) {
    for _ in e.1..<p {
      let (k, q) = insert_once(p, knots, points, e.0)
      knots = k
      points = q
    }
  }
  let breaks : Array[Double] = []
  for i in p..<(knots.length() - p) {
    let u = at(knots, i)
    if breaks.last() != Some(u) {
      breaks.push(u)
    }
  }
  let widths : Array[Double] = []
  let spans : Array[Array[@geom.HPoint]] = []
  for j in 0..<(breaks.length() - 1) {
    widths.push(breaks[j + 1] - breaks[j])
    let span : Array[@geom.HPoint] = []
    for i in 0..<=p {
      span.push(at(points, j * p + i))
    }
    spans.push(span)
  }
  guard spans.length() <= MAX_SPANS else {
    raise Failed("a loft section curve's spans do not decompose")
  }
  (spans, widths)
}

///|
/// A Bézier span's control points one degree higher, the same curve.
fn elevated(span : Array[@geom.HPoint]) -> Array[@geom.HPoint] {
  let p = span.length() - 1
  Array::makei(p + 2, i => {
    let a = i.to_double() / (p + 1).to_double()
    let zero = hp(0.0, 0.0, 0.0, 0.0)
    let before = if i == 0 { zero } else { h_scaled(span[i - 1], a) }
    let here = if i > p { zero } else { h_scaled(span[i], 1.0 - a) }
    hp(
      before.x + here.x,
      before.y + here.y,
      before.z + here.z,
      before.w + here.w,
    )
  })
}

///|
/// A rational Bézier span's derivative (in space) at its start or end, on a span of width 1.
fn end_derivative(span : Array[@geom.HPoint], at_end : Bool) -> @values.Vec3? {
  let p = span.length() - 1
  if p < 1 {
    return None
  }
  let (a, b) = if at_end { (span[p - 1], span[p]) } else { (span[0], span[1]) }
  let d = if at_end {
    (h_point(b) - h_point(a)).scale(a.w / b.w)
  } else {
    (h_point(b) - h_point(a)).scale(b.w / a.w)
  }
  let d = d.scale(p.to_double())
  if d.is_finite() {
    Some(d)
  } else {
    None
  }
}

///|
/// Whether two derivatives meet without a corner: both of some length, turning by no more than
/// the kernel's angular zero.
fn smooth(arrives : @values.Vec3, leaves : @values.Vec3) -> Bool {
  let la = arrives.len()
  let ll = leaves.len()
  if !(la > 0.0 && ll > 0.0) {
    return false
  }
  let cos = arrives.dot(leaves) / (la * ll)
  let sin = arrives.cross(leaves).len() / (la * ll)
  cos > 0.0 && sin <= eff_zero_rad
}

///|
/// Whether the section curve `next` carries on `prev` without a corner.
fn carries_on(prev : SectionCurve, next : SectionCurve) -> Bool {
  let (a, _) = beziers(prev) catch { _ => return false }
  let (b, _) = beziers(next) catch { _ => return false }
  match (a.last(), b.get(0)) {
    (Some(x), Some(y)) =>
      match (end_derivative(x, true), end_derivative(y, false)) {
        (Some(d), Some(e)) => smooth(d, e)
        _ => false
      }
    _ => false
  }
}

///|
/// The pieces `run` of `section` joined into one chain, each at the speed the one before ends
/// with and at the weight it ends with.
fn chain_run(section : RunSection, run : Array[Int32]) -> Chain raise LoftError {
  let parts : Array[(Array[Array[@geom.HPoint]], Array[Double])] = []
  let mut degree = 1
  for i in run {
    guard section.pieces.get(i) is Some(piece) else {
      raise Invalid("a run's piece is missing")
    }
    let part = beziers(piece)
    for s in part.0 {
      if s.length() - 1 > degree {
        degree = s.length() - 1
      }
    }
    parts.push(part)
  }
  let spans : Array[Array[@geom.HPoint]] = []
  let widths : Array[Double] = []
  for k, given in parts {
    let part = given.0.map(s => {
      let mut s = s
      while s.length() < degree + 1 {
        s = elevated(s)
      }
      s
    })
    let own = given.1
    let mut scale = 1.0 / sum_of(own)
    if k > 0 {
      let before = at(spans, spans.length() - 1)
      let last = at(before, before.length() - 1)
      let width = at(widths, widths.length() - 1)
      let first_width = at(own, 0)
      let first = at(part, 0)
      scale = match
        (end_derivative(before, true), end_derivative(first, false)) {
        (Some(a), Some(b)) => {
          let a = a.scale(1.0 / width)
          let b = b.scale(1.0 / first_width)
          if a.len() > 0.0 && b.len() > 0.0 {
            b.len() / a.len()
          } else {
            width / first_width
          }
        }
        _ => width / first_width
      }
      let ratio = last.w / at(first, 0).w
      guard ratio.is_finite() && ratio > 0.0 else {
        raise Failed("a run's joint weights")
      }
      for s in 0..<part.length() {
        part[s] = part[s].map(h => h_scaled(h, ratio))
      }
      part[0][0] = last
    }
    guard scale.is_finite() && scale > 0.0 else {
      raise Failed("a run's widths")
    }
    for w in own {
      widths.push(w * scale)
    }
    spans.append(part)
  }
  guard spans.length() <= MAX_SPANS &&
    widths.iter().all(w => w.is_finite() && w > 0.0) else {
    raise Invalid("a run's spans have no width or are too many")
  }
  {
    degree,
    spans,
    widths,
    pieces: run.copy(),
    given: None,
    joined: run.length() > 1,
  }
}

///|
/// `w'/w` of a Bézier span at its start or end, on its own width 1.
fn weight_slope(span : Array[@geom.HPoint], at_end : Bool) -> Double? {
  let p = span.length() - 1
  if p < 1 {
    return None
  }
  let (h, d) = if at_end {
    (span[p], span[p].w - span[p - 1].w)
  } else {
    (span[0], span[1].w - span[0].w)
  }
  Some(p.to_double() * d / h.w)
}

///|
/// A chain's length (8-point Gauss-Legendre on each span).
fn Chain::length(self : Chain) -> Double {
  let mut total = 0.0
  for s in self.spans {
    for node in @nurbs.gauss_8 {
      total = total + node.1 * 0.5 * speed(s, 0.5 * (node.0 + 1.0))
    }
  }
  total
}

///|
/// A Bézier span's speed at `t` (on its own width 1), from the legs of de Casteljau's
/// construction.
fn speed(s : Array[@geom.HPoint], t : Double) -> Double {
  let (left, right) = split_span(s, t)
  let p = (s.length() - 1).to_double()
  guard right.get(0) is Some(m) else { return 0.0 }
  let d = if t < 0.5 {
    guard right.get(1) is Some(b) else { return 0.0 }
    (h_point(b) - h_point(m)).scale(b.w / m.w * p / (1.0 - t))
  } else {
    guard left.get(left.length() - 2) is Some(a) else { return 0.0 }
    (h_point(m) - h_point(a)).scale(a.w / m.w * p / t)
  }
  let v = d.len()
  if v.is_finite() {
    v
  } else {
    0.0
  }
}

///|
/// A Bézier span split at `t` by de Casteljau's construction on its homogeneous points.
fn split_span(
  s : Array[@geom.HPoint],
  t : Double,
) -> (Array[@geom.HPoint], Array[@geom.HPoint]) {
  let mut row = s
  let left : Array[@geom.HPoint] = []
  let right : Array[@geom.HPoint] = []
  while !row.is_empty() {
    left.push(row[0])
    right.push(row[row.length() - 1])
    let from = row
    row = Array::makei(from.length() - 1, i => h_lerp(from[i], from[i + 1], t))
  }
  right.rev_in_place()
  (left, right)
}

///|
/// A chain cut in half at the middle of its parameter.
fn Chain::halves(self : Chain) -> (Chain, Chain) raise LoftError {
  let mid = 0.5 * sum_of(self.widths)
  let mut before = 0.0
  let a : Chain = { ..self, spans: [], widths: [], given: None, }
  let b : Chain = { ..self, spans: [], widths: [], given: None, }
  for i, s in self.spans {
    let w = at(self.widths, i)
    let after = before + w
    if after <= mid {
      a.spans.push(s)
      a.widths.push(w)
    } else if before >= mid {
      b.spans.push(s)
      b.widths.push(w)
    } else {
      let (l, r) = split_span(s, (mid - before) / w)
      a.spans.push(l)
      a.widths.push(mid - before)
      b.spans.push(r)
      b.widths.push(after - mid)
    }
    before = after
  }
  guard !a.spans.is_empty() && !b.spans.is_empty() else {
    raise Failed("a run cannot be cut in half")
  }
  (a, b)
}

///|
/// A chain's breaks on [0, 1].
fn Chain::breaks(self : Chain) -> Array[Double] {
  let total = sum_of(self.widths)
  let mut at = 0.0
  let out : Array[Double] = []
  for i in 0..<(self.widths.length() - 1) {
    at = at + self.widths[i]
    out.push(at / total)
  }
  out
}

///|
/// A chain's B-spline at the breaks `breaks`: knots of full multiplicity, then each joint knot
/// removed as often as is certified to move the curve by rounding at most.
fn Chain::bspline(
  self : Chain,
  breaks : Array[Double],
) -> SectionCurve raise LoftError {
  simplified(self.full(breaks), breaks)
}

///|
/// A chain's B-spline on knots of full multiplicity at the breaks `breaks`.
fn Chain::full(
  self : Chain,
  breaks : Array[Double],
) -> SectionCurve raise LoftError {
  let p = self.degree
  guard breaks.length() + 1 == self.spans.length() else {
    raise Failed("a run's breaks")
  }
  let points : Array[@geom.HPoint] = []
  for j, s in self.spans {
    for i, h in s {
      if j == 0 || i > 0 {
        points.push(h)
      }
    }
  }
  let knots = Array::make(p + 1, 0.0)
  for u in breaks {
    for _ in 0..<p {
      knots.push(u)
    }
  }
  for _ in 0..<=p {
    knots.push(1.0)
  }
  let out : SectionCurve = { degree: p, knots, points, }
  check_curve(out)
  out
}

///|
/// `c` with each knot of `breaks` removed as often as `REMOVAL` certifies.
fn simplified(
  c : SectionCurve,
  breaks : Array[Double],
) -> SectionCurve raise LoftError {
  if breaks.is_empty() {
    return c
  }
  let polynomial = c.points.iter().all(h => h.w == 1.0)
  let mut size = 1.0
  for h in c.points {
    let q = h_point(h)
    size = fmax(fmax(fmax(size, q.x.abs()), q.y.abs()), q.z.abs())
  }
  let tol = REMOVAL * EPSILON * size
  let mut out = c
  for u in breaks {
    out = remove_knot(out, u, tol, !polynomial)
  }
  check_curve(out)
  out
}

///|
/// The curves of one column of chains on one degree and one knot vector over [0, 1], sharing a
/// knot where the sections nearly agree.
fn unify_column(given : Array[Chain]) -> Array[SectionCurve] raise LoftError {
  let mut p = 1
  for c in given {
    if c.degree > p {
      p = c.degree
    }
  }
  let chains : Array[Chain] = given.map(c => {
    ..c,
    degree: p,
    spans: c.spans.map(s => {
      let mut s = s
      while s.length() < p + 1 {
        s = elevated(s)
      }
      s
    }),
  })
  let breaks = chains.map(c => c.breaks())
  let needed : Array[Array[Bool]] = []
  for i, c in chains {
    let own = c.bspline(breaks[i])
    needed.push(breaks[i].map(u => own.knots.contains(u)))
  }
  let mut shortest = @double.infinity
  for c in chains {
    shortest = fmin(shortest, c.length())
  }
  let near = if shortest.is_finite() && shortest > 0.0 {
    fmax(ONE_DERIVATIVE, MIN_CONTROL_GAP * p.to_double() / shortest)
  } else {
    ONE_DERIVATIVE
  }
  let moved = breaks.map(b => b.copy())
  for _ in 0..<SHARE_PASSES {
    let mut all : Array[(Double, Int32, Int32)] = []
    for s, b in moved {
      for i, u in b {
        if needed[s][i] {
          all.push((u, s, i))
        }
      }
    }
    all = stable_sort(all, (a, b) => {
      let c = total_cmp(a.0, b.0)
      if c != 0 {
        c
      } else {
        a.1.compare(b.1)
      }
    })
    let mut changed = false
    let mut k = 0
    while k < all.length() {
      let first = all[k].0
      let members = [all[k]]
      let mut j = k + 1
      while j < all.length() {
        let next = all[j]
        if next.0 - first > near || members.iter().any(m => m.1 == next.1) {
          break
        }
        members.push(next)
        j = j + 1
      }
      if members.length() > 1 {
        let mean = sum_of(members.map(m => m.0)) / members.length().to_double()
        for m in members {
          changed = changed || moved[m.1][m.2] != mean
          moved[m.1][m.2] = mean
        }
      }
      k = j
    }
    if !changed {
      break
    }
  }
  for i, m in moved {
    carry_unneeded(m, breaks[i], needed[i])
  }
  let curves : Array[SectionCurve] = []
  for i, c in chains {
    let b = moved[i]
    for j, u in b {
      guard u > 0.0 && u < 1.0 && (j == 0 || u > b[j - 1]) else {
        raise Failed("a column's shared knots do not keep their order")
      }
    }
    curves.push(c.bspline(b))
  }
  onto_union(p, curves)
}

///|
/// Curves of degree `p` on [0, 1], each with the knots of all of them.
fn onto_union(
  p : Int32,
  curves : Array[SectionCurve],
) -> Array[SectionCurve] raise LoftError {
  let mut union : Array[(Double, Int32)] = []
  for c in curves {
    for e in interior(p, c.knots) {
      match union.search_by(x => x.0 == e.0) {
        Some(i) => if e.1 > union[i].1 { union[i] = e }
        None => union.push(e)
      }
    }
  }
  union = stable_sort(union, (a, b) => total_cmp(a.0, b.0))
  let out : Array[SectionCurve] = []
  for c in curves {
    let have = interior(p, c.knots)
    let mut knots = c.knots
    let mut points = c.points
    for e in union {
      let had = match have.search_by(x => x.0 == e.0) {
        Some(i) => have[i].1
        None => 0
      }
      for _ in had..<e.1 {
        let (k, q) = insert_once(p, knots, points, e.0)
        knots = k
        points = q
      }
    }
    let made : SectionCurve = { degree: p, knots, points, }
    check_curve(made)
    guard out.is_empty() || out[0].knots == made.knots else {
      raise Failed("a column's curves do not share their knots")
    }
    out.push(made)
  }
  out
}

///|
/// Moves each break of one chain its curve does not need with the needed breaks round it.
fn carry_unneeded(
  moved : Array[Double],
  given : Array[Double],
  needed : Array[Bool],
) -> Unit {
  let mut from = (0.0, 0.0)
  let mut i = 0
  while i < given.length() {
    let mut end = i
    while end < given.length() && !needed.get(end).unwrap_or(true) {
      end = end + 1
    }
    let to = if end < given.length() {
      (given[end], moved[end])
    } else {
      (1.0, 1.0)
    }
    for k in i..<end {
      moved[k] = from.1 +
        (given[k] - from.0) / (to.0 - from.0) * (to.1 - from.1)
    }
    from = to
    i = end + 1
  }
}

///|
/// Whether piece `i` of a closed section starts a loop of its own: it does not start where the
/// piece before it ends.
fn RunSection::starts_loop(self : RunSection, i : Int32) -> Bool {
  if i == 0 {
    return true
  }
  match (self.pieces.get(i - 1), self.pieces.get(i)) {
    (Some(a), Some(b)) =>
      match (a.points.last(), b.points.get(0)) {
        (Some(end), Some(start)) => {
          let start = h_point(start)
          (h_point(end) - start).len() > JOINT_GAP * (1.0 + start.len())
        }
        _ => true
      }
    _ => true
  }
}

///|
/// A section's runs as chains, and the runs (`from`, `to`) each of its loops covers.
fn RunSection::chains(
  self : RunSection,
  closed : Bool,
) -> (Array[Chain], Array[(Int32, Int32)]) raise LoftError {
  let n = self.pieces.length()
  guard n > 0 else { raise Invalid("a loft section has no pieces") }
  let runs : Array[Array[Int32]] = []
  let loops : Array[Int32] = []
  for i in 0..<n {
    let new_loop = closed && self.starts_loop(i)
    if new_loop {
      loops.push(runs.length())
    }
    let joins = i > 0 &&
      !new_loop &&
      self.joins.get(i).unwrap_or(false) &&
      (closed || carries_on(self.pieces[i - 1], self.pieces[i]))
    if joins && !runs.is_empty() {
      runs[runs.length() - 1].push(i)
    } else {
      runs.push([i])
    }
  }
  let chains : Array[Chain] = []
  for run in runs {
    let c = chain_run(self, run)
    chains.push(if run is [one] { { ..c, given: Some(one), } } else { c })
  }
  let ranges : Array[(Int32, Int32)] = []
  if closed {
    for k, from in loops {
      ranges.push((from, loops.get(k + 1).unwrap_or(chains.length())))
    }
  } else {
    ranges.push((0, chains.length()))
  }
  (chains, ranges)
}

///|
/// The loft's sections as runs, every section with the same number, in order: the runs of each
/// column on one degree and one knot vector where any of them is joined from several pieces,
/// else each run as its piece was given (or its half).
fn loft_runs(
  sections : Array[RunSection],
  closed : Bool,
  tangent_joints : Bool,
) -> Array[Array[SectionRun]] raise LoftError {
  let mut all : Array[Array[Chain]] = []
  let mut loops : Array[(Int32, Int32)] = []
  let mut aligned = true
  let mut most = 0
  for i, s in sections {
    let (c, l) = s.chains(closed)
    if i == 0 {
      loops = l
    } else if l != loops {
      aligned = false
    }
    if c.length() > most {
      most = c.length()
    }
    all.push(c)
  }
  if closed && all.iter().any(s => s.length() != most) {
    raise Invalid("closed loft sections with different numbers of runs")
  }
  for s, given in all {
    let mut runs = given
    while runs.length() < most {
      let mut best = 0
      for i, c in runs {
        // the last of equal longest, as Rust's `max_by`
        if total_cmp(c.length(), runs[best].length()) >= 0 {
          best = i
        }
      }
      let (a, b) = at(runs, best).halves()
      let next : Array[Chain] = []
      for i, c in runs {
        if i == best {
          next.push(a)
          next.push(b)
        } else {
          next.push(c)
        }
      }
      runs = next
    }
    all[s] = runs
  }
  if tangent_joints && (aligned || !closed) {
    all = smooth_joints(all, if closed { loops } else { [(0, most)] }, closed)
  }
  let out : Array[Array[SectionRun]] = sections.map(_ => [])
  for k in 0..<most {
    let column : Array[Chain] = []
    for s in all {
      column.push(at(s, k))
    }
    let unified = column.iter().any(c => c.joined)
    let curves : Array[SectionCurve] = if unified {
      unify_column(column)
    } else {
      let made : Array[SectionCurve] = []
      for s, c in column {
        made.push(
          match c.given {
            Some(i) => normalized(at(sections[s].pieces, i))
            None => c.bspline(c.breaks())
          },
        )
      }
      made
    }
    for s, c in column {
      out[s].push({
        curve: curves[s],
        pieces: c.pieces,
        given: if unified {
          None
        } else {
          c.given
        },
      })
    }
  }
  out
}

///|
/// A checked curve with its knots mapped onto [0, 1] (the same curve).
fn normalized(c : SectionCurve) -> SectionCurve {
  let a = c.knots.get(c.degree).unwrap_or(0.0)
  let b = c.knots.get(c.points.length()).unwrap_or(1.0)
  let knots = c.knots.map(u => {
    if u <= a {
      0.0
    } else if u >= b {
      1.0
    } else {
      (u - a) / (b - a)
    }
  })
  { ..c, knots, }
}
