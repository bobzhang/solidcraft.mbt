// `solidcore-ops/src/net_sheet.rs` (`sheet_from_net`, `sheet_from_surface`): a sheet of one
// face on a given control net, over the surface's whole box. The checks its body must pass are
// those of `solidcore-kernel/src/surface/surface/assert_valid.rs` that a net can fail.

///|
/// The most control points a given net has in all.
pub const MAX_NET_POINTS : Int32 = 65536

///|
/// The largest coordinate a control point may have.
const NET_MAX_COORD : Double = 1.0e9

///|
/// The kernel's parameter tolerance: knots closer than this would be merged or spread apart.
const NET_KNOT_ZERO : Double = 1.2e-8

///|
/// The tolerance a net's points coincide within: a tenth of the zone tolerance.
const NET_POINT_ZERO : Double = 1.0e-6

///|
/// Half the zone tolerance: a side shorter than this is nearly a point.
const NET_APPROX_ZERO : Double = 5.0e-6

///|
/// Why a sheet is not made on a given net: the refusal's stable code and its words.
pub struct NetRefusal {
  code : String
  words : String
}

///|
/// What a net makes: the sheet, or the reason there is none.
pub(all) enum NetSheet {
  Sheet(Made)
  Refusal(NetRefusal)
}

///|
fn net_stop(code : String, words : String) -> NetSheet {
  Refusal({ code, words, })
}

///|
fn net_way(direction : Int32) -> String {
  if direction == 0 {
    "u"
  } else {
    "v"
  }
}

///|
/// A net's own fault with its code: `NetSheetRefusal::code`.
fn net_fault(fault : @nurbs.NetFault) -> NetSheet {
  let code = match fault {
    Degree(_) => "degree"
    Count(_) => "count"
    KnotCount(..) => "knot_count"
    Knots | Clamp(..) | Unclamped => "knots"
    EmptyDomain => "empty_domain"
    Point | TooFar(..) => "point"
    Weight | NotFinite => "weight"
    Ragged | WeightLayout(..) => "ragged"
  }
  net_stop(code, fault.to_string())
}

///|
/// The clamped uniform knots of `count` points of `degree`: `clamped_uniform`.
fn net_uniform(count : Int32, degree : Int32) -> Array[Double] {
  let spans = count - degree
  let knots = Array::make(degree + 1, 0.0)
  for i in 1..<spans {
    knots.push(i.to_double() / spans.to_double())
  }
  for _ in 0..<(degree + 1) {
    knots.push(1.0)
  }
  knots
}

///|
/// Two neighbouring knots the kernel would move: `knots_fixup_would_move`.
fn net_close_knots(knots : Array[Double]) -> (Double, Double)? {
  guard knots is [first, .., last] else { return None }
  let zero = 1.0e-12 * (1.0 + fmax(first.abs(), last.abs()))
  for i in 1..<knots.length() {
    let (a, b) = (knots[i - 1], knots[i])
    let kept = if b - a < zero {
      a.reinterpret_as_uint64() == b.reinterpret_as_uint64()
    } else {
      b - a >= NET_KNOT_ZERO
    }
    if !kept {
      return Some((a, b))
    }
  }
  None
}

///|
/// A clamped tensor net as the checks read it: `points[i * count.1 + j]`, i along u, and its
/// weights (all 1 in a polynomial net).
priv struct Lattice {
  degree : (Int32, Int32)
  knots : (Array[Double], Array[Double])
  count : (Int32, Int32)
  points : Array[@values.Vec3]
  weights : Array[Double]
  homogeneous : Array[@geom.HPoint]
}

///|
fn Lattice::of(
  surface : @nurbs.Surface,
  degree : (Int32, Int32),
) -> Lattice raise SurfacesError {
  let (knots, rows) = match surface {
    Spline(u_knots~, v_knots~, points~) =>
      ((u_knots, v_knots), points.map(r => r.map(p => hp(p, 1.0))))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (
        (u_knots, v_knots),
        homogeneous.map(r => {
          r.map(p => {
            let h : @geom.HPoint = { x: p.0, y: p.1, z: p.2, w: p.3, }
            h
          })
        }),
      )
  }
  let homogeneous = rows.flatten()
  {
    degree,
    knots,
    count: (rows.length(), at(rows, 0).length()),
    points: homogeneous.map(h => v3(h.x / h.w, h.y / h.w, h.z / h.w)),
    weights: homogeneous.map(h => h.w),
    homogeneous,
  }
}

///|
fn Lattice::point(
  self : Lattice,
  i : Int32,
  j : Int32,
) -> @values.Vec3 raise SurfacesError {
  if i < 0 || j < 0 || i >= self.count.0 || j >= self.count.1 {
    raise Broken("a control net's index")
  }
  at(self.points, i * self.count.1 + j)
}

///|
fn[T] net_turn(nu : Int32, nv : Int32, a : Array[T]) -> Array[T] {
  Array::makei(nu * nv, k => a[k % nu * nv + k / nu])
}

///|
/// The same net with u and v exchanged.
fn Lattice::turned(self : Lattice) -> Lattice {
  let (nu, nv) = self.count
  {
    degree: (self.degree.1, self.degree.0),
    knots: (self.knots.1, self.knots.0),
    count: (nv, nu),
    points: net_turn(nu, nv, self.points),
    weights: net_turn(nu, nv, self.weights),
    homogeneous: net_turn(nu, nv, self.homogeneous),
  }
}

///|
/// The point and first derivatives at the fractions `(u, v)` of the box.
fn Lattice::at(
  self : Lattice,
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  let place = (knots : Array[Double], f : Double) => {
    let (a, b) = (knots[0], knots[knots.length() - 1])
    if f <= 0.0 {
      a
    } else if f >= 1.0 {
      b
    } else {
      a + f * (b - a)
    }
  }
  // The evaluator's first direction is the one that runs fastest: v here.
  match
    @nurbs.nurbs_derivs(
      (self.degree.1, self.degree.0),
      (self.knots.1, self.knots.0),
      (self.count.1, self.count.0),
      self.homogeneous,
      (place(self.knots.1, v), place(self.knots.0, u)),
    ) {
    Some((p, dv, du)) => Some((p, du, dv))
    None => None
  }
}

///|
/// The lengths of the box's sides.
fn Lattice::sides(self : Lattice) -> (Double, Double) {
  let length = (k : Array[Double]) => k[k.length() - 1] - k[0]
  (length(self.knots.0), length(self.knots.1))
}

///|
/// The largest coordinate of a point.
fn net_reach(p : @values.Vec3) -> Double {
  fmax(fmax(p.x.abs(), p.y.abs()), p.z.abs())
}

///|
let net_corners : Array[(Double, Double)] = [
  (0.0, 0.0),
  (1.0, 1.0),
  (0.0, 1.0),
  (1.0, 0.0),
]

///|
let net_samples : Array[(Double, Double)] = [
  (0.5, 0.333),
  (0.5, 0.666),
  (0.333, 0.5),
  (0.666, 0.5),
]

///|
let net_diagonals : Array[(Double, Double)] = [
  (0.333, 0.333),
  (0.666, 0.666),
  (0.333, 0.666),
  (0.666, 0.333),
]

///|
/// Whether the surface is one point as far as its samples tell: `base_is_degenerate_point`.
fn Lattice::is_point(self : Lattice) -> Bool {
  let (su, sv) = self.sides()
  let side = fmax(su, sv)
  let start = match self.at(0.0, 0.0) {
    Some(d) => d.0
    None => return false
  }
  let end = match self.at(1.0, 1.0) {
    Some(d) => d.0
    None => return false
  }
  let tol = fmax(
    NET_POINT_ZERO,
    1.0e-12 * (1.0 + fmax(net_reach(start), net_reach(end))),
  )
  let one = (uv : (Double, Double)) => {
    match self.at(uv.0, uv.1) {
      None => false
      Some((p, du, dv)) =>
        p.dist(start) < tol && du.len() * side < tol && dv.len() * side < tol
    }
  }
  net_corners.all(one) && net_samples.all(one) && one((0.5, 0.5))
}

///|
/// The angle between two directions in degrees, 0 to 180; 0 where one has no length.
fn net_angle(a : @values.Vec3, b : @values.Vec3) -> Double {
  @det.atan2(a.cross(b).len(), a.dot(b)) * (180.0 / @det.acos(-1.0))
}

///|
fn net_parallel(a : @values.Vec3, b : @values.Vec3, degrees : Double) -> Bool {
  let angle = net_angle(a, b)
  angle <= degrees || angle >= 180.0 - degrees
}

///|
/// Whether the surface lies on one curve as far as its samples tell:
/// `base_is_degenerate_curve`.
fn Lattice::is_curve(self : Lattice) -> Bool {
  let (su, sv) = self.sides()
  let places = [..net_corners, ..net_samples, ..net_diagonals, (0.5, 0.5)]
  let found = []
  for uv in places {
    match self.at(uv.0, uv.1) {
      Some(d) => found.push(d)
      None => return false
    }
  }
  let tol = NET_POINT_ZERO
  let flat = (d : (@values.Vec3, @values.Vec3, @values.Vec3)) => {
    let (a, b) = (d.1.len(), d.2.len())
    if !(a > 0.0) || !(b > 0.0) || !net_parallel(d.1, d.2, 1.0e-4) {
      return false
    }
    let sine = d.1.scale(1.0 / a).cross(d.2.scale(1.0 / b)).len()
    let short = fmin(a * su, b * sv)
    sine == 0.0 ||
    short * sine <= fmax(tol, 16.0 * 2.220446049250313e-16 * short)
  }
  if found.all(flat) {
    return true
  }
  let zero = 1.0e-12 *
    (1.0 + fmax(net_reach(found[0].0), net_reach(found[2].0)))
  let still = (speed : Double, side : Double) => {
    speed <= tol || (speed <= zero && speed * side <= zero)
  }
  found.all(d => still(d.1.len(), su)) || found.all(d => still(d.2.len(), sv))
}

///|
/// The distinct knots with how often each is repeated.
fn net_multiplicities(knots : Array[Double]) -> Array[(Double, Int32)] {
  let out : Array[(Double, Int32)] = []
  for k in knots {
    match out.last() {
      Some((value, n)) if value == k => out[out.length() - 1] = (value, n + 1)
      _ => out.push((k, 1))
    }
  }
  out
}

///|
/// Whether, at an interior knot of u, a span of v has all its control points on one point:
/// one of the two walks of `has_internal_pole`.
fn Lattice::pole_across_u(self : Lattice) -> Bool raise SurfacesError {
  let (du, dv) = self.degree
  let us = net_multiplicities(self.knots.0)
  let vs = net_multiplicities(self.knots.1)
  let mut before = at(us, 0).1
  for i in 1..<(us.length() - 1) {
    let m = us[i].1
    before += m
    let rows = du - (m - 1)
    if rows < 0 {
      continue
    }
    let first = before - 1 - du
    // At a full break the end row of one piece and the start row of the other.
    let groups = if rows == 0 {
      [(first - 1, 1), (first, 1)]
    } else {
      [(first, rows)]
    }
    for group in groups {
      let mut along = 0
      for j in 0..<(vs.length() - 1) {
        along += vs[j].1
        let start = along - 1 - dv
        let p = self.point(group.0, start)
        let mut same = true
        for k in 0..<group.1 {
          for l in 0..<=dv {
            if !(self.point(group.0 + k, start + l).dist(p) < NET_POINT_ZERO) {
              same = false
            }
          }
        }
        if same {
          return true
        }
      }
    }
  }
  false
}

///|
/// The longest side of the box of some points.
fn net_box_side(points : Array[@values.Vec3]) -> Double {
  guard points is [first, ..] else { return 0.0 }
  let mut low = first
  let mut high = first
  for p in points {
    low = v3(fmin(low.x, p.x), fmin(low.y, p.y), fmin(low.z, p.z))
    high = v3(fmax(high.x, p.x), fmax(high.y, p.y), fmax(high.z, p.z))
  }
  fmax(fmax(high.x - low.x, high.y - low.y), high.z - low.z)
}

///|
/// The points of row `i`.
fn Lattice::row(
  self : Lattice,
  i : Int32,
) -> Array[@values.Vec3] raise SurfacesError {
  let out = []
  for j in 0..<self.count.1 {
    out.push(self.point(i, j))
  }
  out
}

///|
/// Whether the rows `low..=high`, all of one point each and holding a knot of index `k`, make
/// the line at that knot one point: `one_point` of `has_degenerate_control_point_row`.
fn Lattice::one_point(
  self : Lattice,
  low : Int32,
  high : Int32,
  k : Int32,
) -> Bool raise SurfacesError {
  let degree = self.degree.0
  let knots = self.knots.0
  let u = at(knots, k)
  let basis = Array::makei(high - low + 1, i => {
    @nurbs.local_basis(knots[low + i:low + i + degree + 2], u, Left, 0)[0]
  })
  let start = self.point(low, 0)
  let mut largest = 0.0
  let ring = []
  for j in 0..<self.count.1 {
    let mut sum = v3(0.0, 0.0, 0.0)
    let mut total = 0.0
    for l in low..<=high {
      let p = self.point(l, j)
      largest = fmax(largest, net_reach(p))
      let n = at(basis, l - low) * at(self.weights, l * self.count.1 + j)
      sum = sum + (p - start).scale(n)
      total += n
    }
    if !(total > 0.0) {
      return true
    }
    ring.push(v3(sum.x / total, sum.y / total, sum.z / total))
  }
  let margin = (5.0 + 8.0 * degree.to_double()) *
    2.220446049250313e-16 *
    largest
  net_box_side(ring) + margin <= NET_POINT_ZERO
}

///|
/// Whether a line at an interior knot of u collapses to a point with the rows it hangs on:
/// one of the two passes of `has_degenerate_control_point_row`.
fn Lattice::row_collapses(self : Lattice) -> Bool raise SurfacesError {
  let degree = self.degree.0
  let last = self.count.0 - 1
  let small = []
  for i in 0..<=last {
    small.push(net_box_side(self.row(i)) <= NET_POINT_ZERO)
  }
  let marks = net_multiplicities(self.knots.0)
  let mut c = 0
  for i, mark in marks {
    let m = mark.1
    c += m
    if i == 0 || i + 1 == marks.length() {
      continue
    }
    let k = c - m
    let (low, high) = (k + m - 1 - degree, k - 1)
    let supports = if low <= high {
      [(low, high)]
    } else {
      [(high, high), (low, low)]
    }
    for s in supports {
      let (low, high) = s
      if low < 0 || high > last {
        continue
      }
      // Only an interior row starts the search.
      if high < 1 || low > last - 1 {
        continue
      }
      let mut all = true
      for l in low..<=high {
        all = all && small[l]
      }
      if all && (low == high || self.one_point(low, high, k)) {
        return true
      }
    }
  }
  false
}

///|
/// Whether two steps of a net turn back: by more than 170 degrees.
fn net_turns_back(a : @values.Vec3, b : @values.Vec3) -> Bool {
  net_angle(a, b) > 170.0
}

///|
const NET_UNIT : Double = 1.1102230246251565e-16

///|
fn net_gamma(k : Int32) -> Double {
  let n = k.to_double() * NET_UNIT
  n / (1.0 - n)
}

///|
/// The rounding of the step between two control points: `step_within_rounding`.
fn net_step_rounding(p : @values.Vec3, q : @values.Vec3) -> Double {
  let l = p.len() + q.len()
  2.0 * NET_UNIT * l + net_gamma(3) * l
}

///|
/// Whether a line of control points turns back on itself; a `closed` one is compared across
/// its joint as well, where a gap within the closing tolerance is no step:
/// `grid_non_monotonic`.
fn net_line_folds(line : Array[@values.Vec3], closed : Bool) -> Bool {
  let n = line.length()
  if n < 2 {
    return false
  }
  let step = (p : @values.Vec3, q : @values.Vec3) => {
    let d = q - p
    if d.len() <= net_step_rounding(p, q) {
      None
    } else {
      Some(d)
    }
  }
  let mut last : @values.Vec3? = None
  let mut gap : @values.Vec3? = None
  if closed {
    last = step(line[n - 1], line[0])
    if last is Some(d) && d.len() <= NET_POINT_ZERO {
      gap = last
      last = None
    }
  }
  let mut first = last
  for i in 1..<n {
    guard step(line[i - 1], line[i]) is Some(d) else { continue }
    if last is Some(before) && net_turns_back(d, before) {
      return true
    }
    if first is None {
      first = Some(d)
    }
    last = Some(d)
  }
  if closed && last is Some(z) && first is Some(a) && net_turns_back(a, z) {
    match gap {
      None => true
      Some(g) => net_turns_back(g, z) || net_turns_back(a, g)
    }
  } else {
    false
  }
}

///|
/// Whether some row turns back, but for an end row that is a pole.
fn Lattice::rows_fold(
  self : Lattice,
  closed : Bool,
  poles~ : Bool = true,
) -> Bool raise SurfacesError {
  let (nu, nv) = self.count
  for i in 0..<nu {
    let row = self.row(i)
    if poles &&
      (i == 0 || i == nu - 1) &&
      net_box_side(row) <= NET_POINT_ZERO &&
      Array::makei(nv, j => self.weights[i * nv + j]).all(w => w > 0.0) {
      continue
    }
    if net_line_folds(row, closed) {
      return true
    }
  }
  false
}

///|
/// Whether every row advances along its chord: half of `advancing_control_lines`.
fn Lattice::rows_advance(
  self : Lattice,
  interior : Bool,
) -> Bool raise SurfacesError {
  let (nu, nv) = self.count
  if nu < 2 || nv < 2 {
    return false
  }
  let skip = if interior { 1 } else { 0 }
  for i in skip..<(nu - skip) {
    let row = self.row(i)
    let (a, b) = (row[0], row[nv - 1])
    let chord = b - a
    let length = chord.len()
    let mut before : @values.Vec3? = None
    for j in 1..<nv {
      let step = row[j] - row[j - 1]
      if interior && before is Some(last) && net_turns_back(step, last) {
        return false
      }
      before = Some(step)
      let bound = net_step_rounding(row[j - 1], row[j]) * length +
        step.len() * net_step_rounding(a, b) +
        net_gamma(5) * step.len() * length
      if !(step.dot(chord) > bound) {
        return false
      }
    }
  }
  true
}

///|
/// The same surface with every span of v halved by `degree` knots at its middle.
fn Lattice::finer(self : Lattice) -> Lattice? {
  let (nu, nv) = self.count
  let degree = self.degree.1
  let marks = net_multiplicities(self.knots.1)
  let mids = []
  for i in 1..<marks.length() {
    let (low, high) = (marks[i - 1].0, marks[i].0)
    let mid = low + (high - low) * 0.5
    if low < mid && mid < high {
      mids.push(mid)
    }
  }
  if mids.is_empty() || (nv + mids.length() * degree) * nu > 32768 {
    return None
  }
  let mut knots = self.knots.1
  let homogeneous = []
  for i in 0..<nu {
    let (k, row) = @nurbs.insert_to_multiplicity(
      degree,
      self.knots.1,
      self.homogeneous[i * nv:(i + 1) * nv],
      mids,
      degree,
    ) catch {
      _ => return None
    }
    knots = k
    homogeneous.append(row)
  }
  if nu == 0 || homogeneous.any(h => !(h.w > 0.0)) {
    return None
  }
  Some({
    degree: self.degree,
    knots: (self.knots.0, knots),
    count: (nu, homogeneous.length() / nu),
    points: homogeneous.map(h => v3(h.x / h.w, h.y / h.w, h.z / h.w)),
    weights: homogeneous.map(h => h.w),
    homogeneous,
  })
}

///|
/// Whether finer nets of the same surface show it doesn't turn back: `certify_monotone_net`.
fn Lattice::certified(self : Lattice) -> Bool raise SurfacesError {
  let turned = self.turned()
  if self.points.length() > 32768 ||
    self.weights.any(w => !(w > 0.0)) ||
    !self.rows_advance(true) ||
    !turned.rows_advance(true) {
    return false
  }
  let good = (net : Lattice) => {
    let other = net.turned()
    net.rows_advance(false) &&
    other.rows_advance(false) &&
    !net.rows_fold(false, poles=false) &&
    !other.rows_fold(false, poles=false)
  }
  // v first, then u, three times each.
  let mut net = self
  for _ in 0..<2 {
    if net.degree.1 >= 3 {
      for _ in 0..<3 {
        guard net.finer() is Some(next) else { break }
        net = next
        if good(net) {
          return true
        }
      }
    }
    net = net.turned()
  }
  false
}

///|
/// Whether the surface closes on itself along u: `base_is_closed` on the points of its two
/// sides.
fn Lattice::closes(self : Lattice, tolerance? : Double) -> Bool {
  for j in 0..<=5 {
    let f = (j.to_double() + 1.0) / 7.0
    guard self.at(0.0, f) is Some((p, _, _)) &&
      self.at(1.0, f) is Some((q, _, _)) &&
      self.at(0.5, f) is Some((m, _, _)) else {
      return false
    }
    let tol = tolerance.unwrap_or(1.0e-9 * (1.0 + net_reach(q)))
    if p.dist(q) > tol || fmax(m.dist(p), m.dist(q)) < 2.0 * tol {
      return false
    }
  }
  true
}

///|
/// Whether the side at the fraction `f` of u is one point, and whether it is nearly one:
/// `find_singularities`.
fn Lattice::side_point(self : Lattice, f : Double) -> (Bool, Bool) {
  let (su, sv) = self.sides()
  let samples = [0.15, 0.35, 0.65, 0.85]
  let mut along_u = 0.0
  let mut along_v = 0.0
  let mut n = 0
  for a in samples {
    for b in samples {
      if self.at(a, b) is Some((_, du, dv)) {
        along_u += du.len()
        along_v += dv.len()
        n += 1
      }
    }
  }
  if n == 0 {
    return (false, false)
  }
  along_u = along_u / n.to_double() * su
  along_v = along_v / n.to_double() * sv
  let size = fmax((along_u * along_u + along_v * along_v).sqrt(), 1.0)
  let mut exact = true
  let seen = []
  for j in 0..<5 {
    guard self.at(f, j.to_double() / 4.0) is Some((p, _, dv)) else {
      return (false, false)
    }
    let reach = sv * dv.len()
    if reach > NET_APPROX_ZERO {
      return (false, false)
    }
    if reach > size * 1.0e-5 {
      exact = false
    }
    seen.push(p)
  }
  let long = net_box_side(seen)
  if long > NET_APPROX_ZERO {
    return (false, false)
  }
  let zero = 1.0e-12 * (1.0 + along_v)
  if exact && long > zero {
    let i = if f == 0.0 { 0 } else { self.count.0 - 1 }
    let nv = self.count.1
    let row = Array::makei(nv, j => self.points[i * nv + j])
    exact = net_box_side(row) <= zero
  }
  (exact, true)
}

///|
/// How far apart two edges of the sheet may run and still lie on each other: twice the zone
/// tolerance, as the app's checks measure it.
const NET_EDGES_MEET : Double = 2.0e-5

///|
/// Whether two sides of the face lie on each other over a stretch longer than a point, other
/// than the two of one seam (`assert_test_face34`): told from points along each side.
fn Lattice::sides_overlap(
  self : Lattice,
  closed_u : Bool,
  closed_v : Bool,
  points : Array[Bool],
) -> Bool {
  let parts = 128
  // Sides as `findings` lists them: u at its start and end, then v at its start and end.
  let on = (k : Int32, f : Double) => {
    let found = match k {
      0 => self.at(0.0, f)
      1 => self.at(1.0, f)
      2 => self.at(f, 0.0)
      _ => self.at(f, 1.0)
    }
    match found {
      Some((p, _, _)) => Some(p)
      None => None
    }
  }
  let lines = Array::makei(4, k => {
    let line = []
    for i in 0..<=parts {
      if on(k, i.to_double() / parts.to_double()) is Some(p) {
        line.push(p)
      }
    }
    line
  })
  if lines.any(l => l.length() != parts + 1) {
    return false
  }
  // A side hardly longer than that lies near its neighbours whichever way it runs, and the app
  // takes it (four nets with a side of 3e-5 to 4e-5 mm).
  let short = lines.map(l => net_box_side(l) <= 2.5 * NET_EDGES_MEET)
  let near = (p : @values.Vec3, k : Int32) => {
    let line = lines[k]
    for i in 0..<parts {
      let step = line[i].dist(line[i + 1])
      if fmin(p.dist(line[i]), p.dist(line[i + 1])) > step + NET_EDGES_MEET {
        continue
      }
      let mut lo = i.to_double() / parts.to_double()
      let mut hi = (i.to_double() + 1.0) / parts.to_double()
      let away = (f : Double) => {
        match on(k, f) {
          Some(q) => p.dist(q)
          None => @double.infinity
        }
      }
      for _ in 0..<40 {
        let third = (hi - lo) / 3.0
        if away(lo + third) <= away(hi - third) {
          hi = hi - third
        } else {
          lo = lo + third
        }
      }
      if fmin(away(lo), away(hi)) <= NET_EDGES_MEET {
        return true
      }
    }
    false
  }
  for a in 0..<4 {
    for b in 0..<4 {
      if a == b ||
        points[a] ||
        points[b] ||
        short[a] ||
        short[b] ||
        (closed_u && a < 2 && b < 2) ||
        (closed_v && a >= 2 && b >= 2) {
        continue
      }
      let mut start : @values.Vec3? = None
      for p in lines[a] {
        if !near(p, b) {
          start = None
          continue
        }
        match start {
          Some(q) => if p.dist(q) > NET_EDGES_MEET { return true }
          None => start = Some(p)
        }
      }
    }
  }
  false
}

///|
/// The names of the body check's findings on a net's surface, kinks apart; `None` where one is
/// a point inside the surface.
fn Lattice::findings(self : Lattice) -> Array[String]? raise SurfacesError {
  let turned = self.turned()
  let out = []
  let flat = net_corners.any(uv => {
    match self.at(uv.0, uv.1) {
      Some((_, du, dv)) =>
        du.len() > 2.0e-5 && dv.len() > 2.0e-5 && net_parallel(du, dv, 0.5)
      None => false
    }
  })
  if flat {
    out.push("Bad Surf FlatCorner")
  }
  let sides = [
    self.side_point(0.0),
    self.side_point(1.0),
    turned.side_point(0.0),
    turned.side_point(1.0),
  ]
  if sides.any(s => s.1 && !s.0) {
    out.push("Bad Surf Pole Approximation")
  }
  if self.pole_across_u() ||
    turned.pole_across_u() ||
    self.row_collapses() ||
    turned.row_collapses() {
    return None
  }
  let (closed_u, closed_v) = (
    self.closes(tolerance=NET_POINT_ZERO),
    turned.closes(tolerance=NET_POINT_ZERO),
  )
  if (self.rows_fold(closed_v) || turned.rows_fold(closed_u)) &&
    (closed_u || closed_v || !self.certified()) {
    out.push("Bad NonMonotonic CPts")
  }
  if self.sides_overlap(self.closes(), turned.closes(), sides.map(s => s.1)) {
    out.push("Bad Surf Coincidence at Seam")
  }
  Some(out)
}

///|
/// The side `k` of the net's face (0: v at its start, 1: u at its end, 2: v at its end, 3: u
/// at its start) as a curve.
fn Lattice::side(
  self : Lattice,
  k : Int32,
  rational : Bool,
) -> @brep.Curve raise SurfacesError {
  let (nu, nv) = self.count
  let (knots, places) = match k {
    0 => (self.knots.0, Array::makei(nu, i => i * nv))
    1 => (self.knots.1, Array::makei(nv, j => (nu - 1) * nv + j))
    2 => (self.knots.0, Array::makei(nu, i => i * nv + nv - 1))
    _ => (self.knots.1, Array::makei(nv, j => j))
  }
  if rational {
    let homogeneous = []
    for i in places {
      homogeneous.push(at(self.homogeneous, i))
    }
    RationalSpline(knots~, homogeneous~)
  } else {
    let points = []
    for i in places {
      points.push(at(self.points, i))
    }
    Spline(knots~, points~)
  }
}

///|
/// The face over the surface's whole box: `face_on`. A side of one point has no edge, a
/// direction that closes one seam edge used twice.
fn Lattice::face(
  self : Lattice,
  surface : @nurbs.Surface,
) -> Made raise SurfacesError {
  let turned = self.turned()
  let ends = (k : Array[Double]) => (k[0], k[k.length() - 1])
  let (u, v) = (ends(self.knots.0), ends(self.knots.1))
  let gone = [
    turned.side_point(0.0).1,
    self.side_point(1.0).1,
    turned.side_point(1.0).1,
    self.side_point(0.0).1,
  ]
  let seam_u = !gone[1] && !gone[3] && self.closes()
  let seam_v = !gone[0] && !gone[2] && turned.closes()
  let (nu, nv) = self.count
  let corners = [
    self.point(0, 0),
    self.point(nu - 1, 0),
    self.point(nu - 1, nv - 1),
    self.point(0, nv - 1),
  ]
  // Corner k starts side k, but for sides 2 and 3, which run against the loop.
  let ends_of = [(0, 1), (1, 2), (3, 2), (0, 3)]
  let vertex = [0, 1, 2, 3]
  let merge = (a : Int32, b : Int32) => {
    let (x, y) = (vertex[a], vertex[b])
    let low = Int32::min(x, y)
    for i in 0..<4 {
      if vertex[i] == x || vertex[i] == y {
        vertex[i] = low
      }
    }
  }
  for k in 0..<4 {
    if gone[k] {
      merge(ends_of[k].0, ends_of[k].1)
    }
  }
  if seam_u {
    merge(0, 1)
    merge(3, 2)
  }
  if seam_v {
    merge(0, 3)
    merge(1, 2)
  }
  let net = Net::new(1.0e-5)
  for p in corners {
    net.vertices.push({ point: p, tolerance: 1.0e-5, })
  }
  let (rational, record) : (Bool, @brep.Surface) = match surface {
    Spline(u_knots~, v_knots~, points~) =>
      (false, Spline(u_knots~, v_knots~, points~))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (
        true,
        RationalSpline(
          u_knots~,
          v_knots~,
          homogeneous=homogeneous.map(r => {
            r.map(p => {
              let h : @geom.HPoint = { x: p.0, y: p.1, z: p.2, w: p.3, }
              h
            })
          }),
        ),
      )
  }
  let edge = [-1, -1, -1, -1]
  let uses : Array[NUse] = []
  for k in 0..<4 {
    if gone[k] {
      continue
    }
    let interval = if k % 2 == 0 { u } else { v }
    let twin = if k == 2 && seam_v {
      edge[0]
    } else if k == 3 && seam_u {
      edge[1]
    } else {
      -1
    }
    if twin >= 0 {
      edge[k] = twin
    } else {
      edge[k] = net.edges.length()
      net.edges.push({
        curve: self.side(k, rational),
        nurbs: None,
        interval,
        ends: (vertex[ends_of[k].0], vertex[ends_of[k].1]),
        tolerance: 1.0e-5,
      })
    }
    let (a, b) = match k {
      0 => (v2(u.0, v.0), v2(u.1, v.0))
      1 => (v2(u.1, v.0), v2(u.1, v.1))
      2 => (v2(u.0, v.1), v2(u.1, v.1))
      _ => (v2(u.0, v.0), v2(u.0, v.1))
    }
    uses.push({
      edge: edge[k],
      forward: k < 2,
      pcurve: uv_line(a, b, interval),
    })
  }
  if uses.is_empty() {
    raise NotCovered("a net all of whose sides are points")
  }
  net.faces.push({
    surface: record,
    nurbs: None,
    domain: (u, v),
    loops: [uses],
    forward: true,
    from: { origins: [], change: Generated, },
  })
  net.made()
}

///|
/// A sheet of one face on the B-spline surface a control net gives: `points[i][j]` the point of
/// u index i and v index j, of `degree` (u, v) on full `knots` (clamped uniform when missing),
/// rational with `weights`. Unclamped knots are clamped by knot insertion.
pub fn sheet_from_net(
  degree : (Int32, Int32),
  points : Array[Array[@values.Vec3]],
  knots? : (Array[Double], Array[Double]),
  weights? : Array[Array[Double]],
) -> NetSheet raise SurfacesError {
  let nu = points.length()
  let nv = match points {
    [first, ..] => first.length()
    [] => 0
  }
  let longest = points.fold(init=0, (n, r) => Int32::max(n, r.length()))
  let total = points.fold(init=0L, (n, r) => n + r.length().to_int64())
  let line = @nurbs.CLAMPED_MAX_CONTROLS
  if total > MAX_NET_POINTS.to_int64() || nu > line || longest > line {
    return net_stop(
      "too_many_points",
      "a net of \{nu} × \{longest} control points (\{total} in all): at most \{MAX_NET_POINTS} in all and \{line} along u or v",
    )
  }
  if points.any(r => r.length() != nv) {
    return net_fault(Ragged)
  }
  for direction, way in [(nu, degree.0), (nv, degree.1)] {
    let (count, d) = way
    if d < 1 || d > @nurbs.MAX_SPLINE_DEGREE {
      return net_fault(Degree(d))
    }
    if count < 2 || count <= d {
      return net_stop(
        "count",
        "\{count} control points along \{net_way(direction)} for degree \{d}: at least 2 and degree + 1 are needed",
      )
    }
  }
  let near = (x : Double) => x.abs() <= NET_MAX_COORD
  if !points.all(r => r.all(p => near(p.x) && near(p.y) && near(p.z))) {
    return net_stop(
      "point", "a control point coordinate that is not a finite number within 1000000000 mm",
    )
  }
  let (u, v) = match knots {
    Some(k) => k
    None => (net_uniform(nu, degree.0), net_uniform(nv, degree.1))
  }
  let surface = @nurbs.tensor_net(
    degree,
    (u, v),
    points,
    weights?=weights.map(w => w[:]),
  ) catch {
    e => return net_fault(e)
  }
  let found = @nurbs.record_spline(surface, NET_MAX_COORD) catch {
    e => return net_fault(e)
  }
  guard found is Some(degree) else {
    return net_stop("not_spline", "not a B-spline surface")
  }
  let net = Lattice::of(surface, degree)
  for direction, way in [(net.knots.0, degree.0), (net.knots.1, degree.1)] {
    let (knots, d) = way
    let along = "along \{net_way(direction)}: "
    if net_close_knots(knots) is Some(values) {
      return net_stop(
        "knots_too_close",
        along + @nurbs.SpacingFault::TooClose(values~).to_string(),
      )
    }
    @nurbs.split_knots(knots, d) catch {
      e => return net_stop("split_knot", along + e.to_string())
    }
  }
  if net.is_point() || net.is_curve() {
    return net_stop(
      "degenerate", "the surface spans no area: its control points lie on one point or one curve",
    )
  }
  match net.findings() {
    None =>
      net_stop(
        "internal_pole", "the control net collapses to a point inside the surface (an internal pole)",
      )
    Some([]) => Sheet(net.face(surface))
    Some(names) =>
      net_stop(
        "invalid_sheet",
        "the sheet fails the body check: " + names.join(", "),
      )
  }
}
