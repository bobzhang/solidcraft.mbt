// Ported from solidcore-kernel: nurbs/srf_adv/p5.rs (`skin_boundary_fit` without rails),
// nurbs/srf_fit.rs (`chord_dir`), nurbs/crv_fit/p1.rs and p2.rs (the knots and the systems),
// primitive/primitive_creation/p3/construct.rs (`SectionPlanes`, `refined_across_sections`),
// surface/surface/assert_valid.rs (`grid_non_monotonic`) and sweep/skin_ends.rs
// (`skinned_surface_with_chord_ends`): the skin through a loft's sections.

///|
/// `MODEL_TOL` of NLib.
const MODEL_TOL : Double = 1.0e-7

///|
/// A skin: its sections are its v curves, `rows[i]` the control points at u index `i`.
priv struct Skin {
  u_degree : Int32
  v_degree : Int32
  u_knots : Array[Double]
  v_knots : Array[Double]
  rows : Array[Array[@geom.HPoint]]
}

///|
/// The chord-length parameters of compatible sections: by the distances between their
/// homogeneous control points, or with `measured`, where any is rational, between points on
/// them at their Greville abscissae and half-way between these.
fn chord_params(
  curves : Array[SectionCurve],
  measured : Bool,
) -> Array[Double] raise LoftError {
  let last = curves.length() - 1
  let t = Array::make(curves.length(), 0.0)
  t[last] = 1.0
  let first = at(curves, 0)
  let columns = if measured && curves.iter().any(c => c.is_rational()) {
    let p = first.degree
    let lo = at(first.knots, 0)
    let hi = at(first.knots, first.knots.length() - 1)
    let greville = Array::makei(first.points.length(), j => {
      let mut sum = 0.0
      for r in 1..<=p {
        sum = sum + first.knots[j + r]
      }
      fmin(fmax(sum * (1.0 / p.to_double()), lo), hi)
    })
    let params : Array[Double] = []
    for j, g in greville {
      params.push(g)
      if greville.get(j + 1) is Some(next) && next > g {
        params.push(0.5 * (g + next))
      }
    }
    let out : Array[Array[@geom.HPoint]] = []
    for c in curves {
      let row : Array[@geom.HPoint] = []
      for u in params {
        let q = c.eval(u)
        row.push(hp(q.x, q.y, q.z, 1.0))
      }
      out.push(row)
    }
    out
  } else {
    curves.map(c => c.points)
  }
  let mut count = columns[0].length()
  for j in 0..<columns[0].length() {
    let steps = [0.0]
    let mut sum = 0.0
    for i in 1..<=last {
      let d = homogeneous_dist(at(columns[i - 1], j), at(columns[i], j))
      steps.push(d)
      sum = sum + d
    }
    if sum > MODEL_TOL {
      let mut d = 0.0
      for i in 1..<last {
        d = d + steps[i]
        t[i] = t[i] + d / sum
      }
    } else {
      count = count - 1
    }
  }
  guard count > 0 else {
    raise Failed("the loft's sections lie on one another")
  }
  for i in 1..<last {
    t[i] = t[i] / count.to_double()
  }
  t
}

///|
fn mean_of(
  u : Array[Double],
  from : Int32,
  count : Int32,
) -> Double raise LoftError {
  let mut sum = 0.0
  for j in from..<(from + count) {
    sum = sum + at(u, j)
  }
  sum / count.to_double()
}

///|
/// The knots that interpolate at `u` with degree `p`, with a derivative at either end or none.
fn skin_knots(
  u : Array[Double],
  p : Int32,
  start : Bool,
  end : Bool,
) -> Array[Double] raise LoftError {
  let k = u.length() - 1
  let first = at(u, 0)
  let last = at(u, k)
  let inner : Array[Double] = []
  match (start, end) {
    (false, false) =>
      for i in 1..<=(k - p) {
        inner.push(mean_of(u, i, p))
      }
    (true, true) => {
      guard p > 1 else { raise Failed("a ruled skin with end derivatives") }
      for i in 0..<=(k - p + 1) {
        inner.push(mean_of(u, i, p))
      }
    }
    _ => {
      guard p > 1 && p <= k + 1 else {
        raise Failed("a ruled skin with an end derivative")
      }
      // the end with the derivative takes its own knot, from the parameters next to it
      if start {
        for i in 0..<=(k - p) {
          inner.push(mean_of(u, i, p))
        }
      } else {
        for i in 1..<=(k - p + 1) {
          inner.push(mean_of(u, i, p))
        }
      }
    }
  }
  let out = Array::make(p + 1, first)
  out.append(inner)
  for _ in 0..<=p {
    out.push(last)
  }
  out
}

///|
/// The span of `t` and the basis functions of degree `p` that do not vanish on it.
fn basis_at(
  knots : Array[Double],
  p : Int32,
  t : Double,
) -> (Int32, Array[Double]) raise LoftError {
  let n = knots.length() - p - 2
  let mut span = p
  while span < n && at(knots, span + 1) <= t {
    span = span + 1
  }
  let out = Array::make(p + 1, 0.0)
  let left = Array::make(p + 1, 0.0)
  let right = Array::make(p + 1, 0.0)
  out[0] = 1.0
  for j in 1..<=p {
    left[j] = t - at(knots, span + 1 - j)
    right[j] = at(knots, span + j) - t
    let mut saved = 0.0
    for r in 0..<j {
      let temp = out[r] / (right[r + 1] + left[j - r])
      out[r] = saved + right[r + 1] * temp
      saved = left[j - r] * temp
    }
    out[j] = saved
  }
  (span, out)
}

///|
/// The columns `x` of `a x = b` (Gaussian elimination with row exchanges).
fn solved(
  a : Array[Array[Double]],
  b : Array[Array[@geom.HPoint]],
) -> Array[Array[@geom.HPoint]] raise LoftError {
  let n = a.length()
  // a row's last entry that isn't zero: the systems of long skins are narrow bands
  let ends = a.map(row => {
    let mut last = row.length() - 1
    while last > 0 && row[last] == 0.0 {
      last = last - 1
    }
    last
  })
  for c in 0..<n {
    let mut best = c
    for r in (c + 1)..<n {
      if a[r][c].abs() > a[best][c].abs() {
        best = r
      }
    }
    guard a[best][c].abs() > 1.0e-14 else {
      raise Failed("the skin's interpolation is singular")
    }
    if best != c {
      let t = a[c]
      a[c] = a[best]
      a[best] = t
      let t = b[c]
      b[c] = b[best]
      b[best] = t
      let t = ends[c]
      ends[c] = ends[best]
      ends[best] = t
    }
    for r in (c + 1)..<n {
      let f = a[r][c] / a[c][c]
      if f == 0.0 {
        continue
      }
      for k in c..<=ends[c] {
        a[r][k] = a[r][k] - f * a[c][k]
      }
      if ends[r] < ends[c] {
        ends[r] = ends[c]
      }
      for k, q in b[c] {
        b[r][k] = combine2(1.0, b[r][k], -f, q)
      }
    }
  }
  for c in 0..<n {
    let r = n - 1 - c
    let width = b[r].length()
    for k in 0..<width {
      let mut q = b[r][k]
      for j in (r + 1)..<=ends[r] {
        if a[r][j] != 0.0 {
          q = combine2(1.0, q, -a[r][j], b[j][k])
        }
      }
      b[r][k] = h_scaled(q, 1.0 / a[r][r])
    }
  }
  b
}

///|
/// The skin through compatible sections at the parameters `ts`, of degree `degree` across them
/// at most, leaving an end with the derivatives given there, one for each control point.
fn skin_through(
  curves : Array[SectionCurve],
  degree : Int32,
  ts : Array[Double],
  start : Array[@geom.HPoint]?,
  end : Array[@geom.HPoint]?,
) -> Skin raise LoftError {
  let k = curves.length() - 1
  let first = at(curves, 0)
  let conditions = k +
    (if start is Some(_) { 1 } else { 0 }) +
    (if end is Some(_) { 1 } else { 0 })
  let p = if degree < conditions { degree } else { conditions }
  for i in 1..<ts.length() {
    guard ts[i] > ts[i - 1] else {
      raise Failed("two of the loft's sections have one parameter")
    }
  }
  let knots = skin_knots(ts, p, start is Some(_), end is Some(_))
  let rows = if p == 1 && conditions == k {
    curves.map(c => c.points)
  } else {
    let n = conditions + 1
    let a : Array[Array[Double]] = []
    let b : Array[Array[@geom.HPoint]] = []
    let unit = (places : Array[(Int32, Double)]) => {
      let row = Array::make(n, 0.0)
      for x in places {
        row[x.0] = x.1
      }
      row
    }
    for i, t in ts {
      if i == k && end is Some(d) {
        a.push(unit([(n - 2, -1.0), (n - 1, 1.0)]))
        let f = (at(knots, n - 1 + p) - at(knots, n - 1)) / p.to_double()
        b.push(d.map(q => h_scaled(q, f)))
      }
      if i == 0 {
        a.push(unit([(0, 1.0)]))
      } else if i == k {
        a.push(unit([(n - 1, 1.0)]))
      } else {
        let (span, values) = basis_at(knots, p, t)
        a.push(unit(values.mapi((j, v) => (span - p + j, v))))
      }
      b.push(curves[i].points.copy())
      if i == 0 && start is Some(d) {
        a.push(unit([(0, -1.0), (1, 1.0)]))
        let f = (at(knots, p + 1) - at(knots, 1)) / p.to_double()
        b.push(d.map(q => h_scaled(q, f)))
      }
    }
    guard a.length() == n &&
      b.iter().all(r => r.length() == first.points.length()) else {
      raise Failed("the skin's conditions do not fit")
    }
    solved(a, b)
  }
  let rational = curves.iter().any(c => c.is_rational())
  let rows = rows.map(r => {
    r.map(h => if rational { h } else { { ..h, w: 1.0, } })
  })
  for r in rows {
    for h in r {
      guard h_finite(h) && h.w > 0.0 else {
        raise Failed(
          "the skin through the sections has a weight of zero or less",
        )
      }
    }
  }
  {
    u_degree: p,
    v_degree: first.degree,
    u_knots: knots,
    v_knots: first.knots,
    rows,
  }
}

///|
fn Skin::points(self : Skin) -> Array[@values.Vec3] {
  let out : Array[@values.Vec3] = []
  for r in self.rows {
    for h in r {
      out.push(h_point(h))
    }
  }
  out
}

///|
fn Skin::transposed(self : Skin) -> Skin {
  let width = match self.rows.get(0) {
    Some(r) => r.length()
    None => 0
  }
  {
    u_degree: self.v_degree,
    v_degree: self.u_degree,
    u_knots: self.v_knots,
    v_knots: self.u_knots,
    rows: Array::makei(width, j => self.rows.map(r => r[j])),
  }
}

///|
/// The skin with each of `params`, inside its v range, inserted once.
fn Skin::with_v_knots(
  self : Skin,
  params : Array[Double],
) -> Skin raise LoftError {
  let mut knots = self.v_knots
  let mut rows = self.rows
  for u in params {
    let next : Array[Array[@geom.HPoint]] = []
    let mut made = knots
    for r in rows {
      let (k, q) = insert_once(self.v_degree, knots, r, u)
      made = k
      next.push(q)
    }
    knots = made
    rows = next
  }
  { ..self, v_knots: knots, rows, }
}

///|
/// The parts of the skin before and after `v`.
fn Skin::split_v(self : Skin, v : Double) -> (Skin, Skin) raise LoftError {
  let p = self.v_degree
  let mut had = 0
  for u in self.v_knots {
    if u == v {
      had = had + 1
    }
  }
  let full = self.with_v_knots(
    Array::make(if had < p { p - had } else { 0 }, v),
  )
  let mut first = 0
  while first < full.v_knots.length() && full.v_knots[first] < v {
    first = first + 1
  }
  // the first of the p knots at v; the point between the parts has the index before it
  let left_knots = Array::makei(first, i => full.v_knots[i])
  for _ in 0..<=p {
    left_knots.push(v)
  }
  let right_knots = [v]
  for i in first..<full.v_knots.length() {
    right_knots.push(full.v_knots[i])
  }
  let split = first - 1
  let left = full.rows.map(r => Array::makei(split + 1, i => r[i]))
  let right = full.rows.map(r => {
    Array::makei(r.length() - split, i => r[split + i])
  })
  (
    { ..self, v_knots: left_knots, rows: left, },
    { ..self, v_knots: right_knots, rows: right, },
  )
}

///|
/// The skin with a knot at the middle of every span across the sections.
fn Skin::halved_u(self : Skin) -> Skin raise LoftError {
  let t = self.transposed()
  let mids : Array[Double] = []
  for i in 1..<t.v_knots.length() {
    let a = t.v_knots[i - 1]
    let b = t.v_knots[i]
    let m = a + (b - a) * 0.5
    if a < m && m < b {
      mids.push(m)
    }
  }
  t.with_v_knots(mids).transposed()
}

///|
/// The section curve at `u` (`v` running), or across the sections at `v`.
fn Skin::iso_u(self : Skin, u : Double) -> SectionCurve raise LoftError {
  let t = self.transposed()
  {
    degree: self.v_degree,
    knots: self.v_knots,
    points: curve_points(t.v_degree, t.v_knots, t.rows, u),
  }
}

///|
/// The homogeneous point at `t` of each curve of `rows` on `knots`.
fn curve_points(
  p : Int32,
  knots : Array[Double],
  rows : Array[Array[@geom.HPoint]],
  t : Double,
) -> Array[@geom.HPoint] raise LoftError {
  if t <= at(knots, 0) {
    return rows.map(r => r[0])
  }
  if t >= at(knots, knots.length() - 1) {
    return rows.map(r => r[r.length() - 1])
  }
  let (span, values) = basis_at(knots, p, t)
  rows.map(r => {
    let mut q = hp(0.0, 0.0, 0.0, 0.0)
    for j, v in values {
      q = combine2(1.0, q, v, r[span - p + j])
    }
    q
  })
}

///|
/// Whether two steps of a net's line turn back, by more than 170 degrees.
fn turns_back(v1 : @values.Vec3, v0 : @values.Vec3) -> Bool {
  let l = v1.len() * v0.len()
  guard l > 0.0 else { return false }
  let c = clamp(v1.dot(v0) / l, -1.0, 1.0)
  @det.acos(c) * 180.0 / PI > 170.0
}

///|
/// Whether an open line of control points turns back on itself, steps within the rounding of
/// their ends passed over.
fn line_turns_back(points : Array[@values.Vec3]) -> Bool {
  let unit = EPSILON / 2.0
  let gamma3 = 3.0 * unit / (1.0 - 3.0 * unit)
  let mut before : @values.Vec3? = None
  for i in 1..<points.length() {
    let p0 = points[i - 1]
    let p1 = points[i]
    let step = p1 - p0
    if step.len() <= (2.0 * unit + gamma3) * (p0.len() + p1.len()) {
      continue
    }
    if before is Some(v) && turns_back(step, v) {
      return true
    }
    before = Some(step)
  }
  false
}

///|
/// Whether a line of the net across the sections, or an inner row of one of the pieces its
/// faces are made of, turns back.
fn Skin::turns_back(self : Skin) -> Bool raise LoftError {
  for r in self.transposed().rows {
    if line_turns_back(r.map(h_point)) {
      return true
    }
  }
  for piece in self.pieces([]) {
    for i in 1..<(piece.rows.length() - 1) {
      if line_turns_back(piece.rows[i].map(h_point)) {
        return true
      }
    }
  }
  false
}

///|
/// The skin with its net refined across the sections while it turns back, three times at most.
fn Skin::refined(self : Skin) -> Skin raise LoftError {
  if self.u_degree < 2 {
    return self
  }
  let mut out = self
  for _ in 0..<3 {
    if !out.turns_back() {
      break
    }
    out = out.halved_u()
  }
  out
}

///|
/// The planes of three sections or more, all parallel and strictly in order along the first
/// one's normal.
priv struct SectionPlanes {
  origin : @values.Vec3
  unit : @values.Vec3
  /// Points and outward normals of the two end caps.
  ends : ((@values.Vec3, @values.Vec3), (@values.Vec3, @values.Vec3))
  last : Double
  params : Array[Double]
}

///|
/// Whether two unit vectors are parallel, either way round, within the kernel's angular zero.
fn parallel(a : @values.Vec3, b : @values.Vec3) -> Bool {
  let l = a.len() * b.len()
  l > 0.0 && a.cross(b).len() / l <= eff_zero_rad
}

///|
fn SectionPlanes::of(
  planes : Array[(@values.Vec3, @values.Vec3)],
) -> SectionPlanes? {
  guard planes.length() >= 3 &&
    planes.get(0) is Some((origin, normal)) &&
    planes.last() is Some((end_point, end_normal)) else {
    return None
  }
  let unit = normal.scale(1.0 / normal.len())
  let heights : Array[Double] = []
  for p in planes {
    if !parallel(unit, p.1) {
      return None
    }
    heights.push(unit.dot(p.0 - origin))
  }
  let last = heights[heights.length() - 1]
  let mut up = true
  let mut down = true
  for i in 1..<heights.length() {
    up = up && heights[i] > heights[i - 1]
    down = down && heights[i] < heights[i - 1]
  }
  guard (up || down) && last.is_finite() && last != 0.0 else { return None }
  let params = heights.map(h => h / last)
  params[0] = 0.0
  params[params.length() - 1] = 1.0
  let sign = if last > 0.0 { 1.0 } else { -1.0 }
  let toward = unit.scale(sign)
  let end_out = if end_normal.dot(toward) > 0.0 {
    end_normal
  } else {
    end_normal.scale(-1.0)
  }
  Some({
    origin,
    unit,
    ends: ((origin, normal.scale(-sign)), (end_point, end_out)),
    last,
    params,
  })
}

///|
fn SectionPlanes::leaves(
  self : SectionPlanes,
  skin : Skin,
  tol : Double,
) -> Bool {
  let (low, high) = if self.last > 0.0 {
    (-tol, self.last + tol)
  } else {
    (self.last - tol, tol)
  }
  skin
  .points()
  .iter()
  .any(p => {
    let h = self.unit.dot(p - self.origin)
    !(h >= low && h <= high)
  })
}

///|
fn outside(v : Double, lo : Double, hi : Double) -> Double {
  fmax(fmax(lo - v, v - hi), 0.0)
}

///|
fn SectionPlanes::reach(
  self : SectionPlanes,
  points : Array[@values.Vec3],
  within : (@values.Vec3, @values.Vec3),
) -> Double {
  let (low, high) = if self.last > 0.0 {
    (0.0, self.last)
  } else {
    (self.last, 0.0)
  }
  let (lo, hi) = within
  let mut far = 0.0
  for p in points {
    if !p.is_finite() {
      return @double.infinity
    }
    far = fmax(far, outside(self.unit.dot(p - self.origin), low, high))
    far = fmax(far, outside(p.x, lo.x, hi.x))
    far = fmax(far, outside(p.y, lo.y, hi.y))
    far = fmax(far, outside(p.z, lo.z, hi.z))
  }
  far
}

///|
/// Which of the two end planes a control point between the skin's first and last rows lies
/// behind.
fn SectionPlanes::behind(self : SectionPlanes, skin : Skin) -> (Bool, Bool) {
  let mut first = false
  let mut last = false
  for i in 1..<(skin.rows.length() - 1) {
    for h in skin.rows[i] {
      let p = h_point(h)
      let (a, b) = self.ends
      first = first || !(a.1.dot(p - a.0) <= 0.0)
      last = last || !(b.1.dot(p - b.0) <= 0.0)
    }
  }
  (first, last)
}

///|
/// Points of the skin itself, on a grid across and along every span.
fn Skin::samples(self : Skin) -> Array[@values.Vec3] raise LoftError {
  let out : Array[@values.Vec3] = []
  let last = at(self.u_knots, self.u_knots.length() - 1)
  for i in 0..<=24 {
    let c = self.iso_u(last * i.to_double() / 24.0)
    let (spans, _) = beziers(c)
    for s in spans {
      for j in 0..<=6 {
        let (l, _) = split_span(s, j.to_double() / 6.0)
        out.push(h_point(l[l.length() - 1]))
      }
    }
  }
  out
}

///|
/// The skins of a loft's loops, all at the same choice: at the chord-length parameters; at the
/// planes' distances where the first leaves the slab between the end planes and that one
/// reaches less far; or, for `chord_ends`, with the ends it goes behind leaving toward their
/// neighbours. Also the parameters where they aren't the chord-length ones.
fn unconditioned(
  layers : Array[Array[SectionCurve]],
  degree : Int32,
  planes : Array[(@values.Vec3, @values.Vec3)],
  tol : Double,
  measured : Bool,
  chord_ends~ : Bool = false,
) -> (Array[Skin], Array[Double]?) raise LoftError {
  let ready : Array[(Array[SectionCurve], Array[Double])] = []
  let skins : Array[Skin] = []
  for sections in layers {
    let curves = compatible(sections)
    let ts = chord_params(curves, measured)
    skins.push(skin_through(curves, degree, ts, None, None))
    ready.push((curves, ts))
  }
  guard SectionPlanes::of(planes) is Some(slab) else { return (skins, None) }
  if !skins.iter().any(s => slab.leaves(s, tol)) {
    return (skins, None)
  }
  let again : Array[Skin] = []
  for x in ready {
    again.push(skin_through(x.0, degree, slab.params, None, None))
  }
  let inf = @double.infinity
  let mut lo = v3(inf, inf, inf)
  let mut hi = v3(-inf, -inf, -inf)
  for sections in layers {
    for c in sections {
      for h in c.points {
        let p = h_point(h)
        lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
        hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
      }
    }
  }
  let mut chord = 0.0
  let mut plane = 0.0
  for s in skins {
    chord = fmax(chord, slab.reach(s.points(), (lo, hi)))
  }
  for s in again {
    plane = fmax(plane, slab.reach(s.points(), (lo, hi)))
  }
  if plane < chord {
    return (again, Some(slab.params))
  }
  // The original may still prove, on the surface itself, that the skin at the planes' distances
  // lies closer. Where samples don't rule that out it isn't decided here.
  if chord_ends && layers.length() == 1 {
    let upper = slab.reach(at(again, 0).samples(), (lo, hi))
    let mut out = 0.0
    for p in at(skins, 0).samples() {
      let (a, b) = slab.ends
      out = fmax(out, fmax(a.1.dot(p - a.0), b.1.dot(p - b.0)))
    }
    if out > fmax(upper, tol) {
      raise Unsupported(
        "a loft whose sections move far sideways between near planes (which of two skins the original takes is not decided here)",
      )
    }
  }
  let mut first = false
  let mut last = false
  for s in skins {
    let (a, b) = slab.behind(s)
    first = first || a
    last = last || b
  }
  if !(chord_ends && (first || last)) {
    return (skins, None)
  }
  let out : Array[Skin] = []
  for x in ready {
    let (curves, ts) = x
    let k = curves.length() - 1
    let step = (i : Int32, j : Int32) => {
      let dt = ts[j] - ts[i]
      Array::makei(curves[i].points.length(), c => {
        combine2(1.0 / dt, curves[j].points[c], -1.0 / dt, curves[i].points[c])
      })
    }
    out.push(
      skin_through(
        curves,
        degree,
        ts,
        if first {
          Some(step(0, 1))
        } else {
          None
        },
        if last {
          Some(step(k - 1, k))
        } else {
          None
        },
      ),
    )
  }
  (out, None)
}
