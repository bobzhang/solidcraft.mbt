// Fairing a B-spline curve's or surface's control points: crates/kernel-solidcore/src/fair.rs,
// with `FairOptions` and `FairReport` of crates/kernel-api/src/op_values.rs. The control points
// inside the net move to the least-bending shape while its ends, or its boundary rows, stay
// exactly where they were.
//
// The energy is `∫‖C″‖² dt` for a curve and `∫∫ ‖S_uu‖² + 2‖S_uv‖² + ‖S_vv‖² du dv` for a
// surface, quadratic in the control points: each step is a fraction of the exact minimiser over
// the free ones, held within the tolerance of where the design put each.

///|
/// Why a net isn't faired.
pub(all) suberror FairError {
  FairInvalid(String)
  FairTooLarge(String)
}

///|
/// The most steps one run takes.
pub const MAX_FAIR_ITERATIONS : Int64 = 1000L

///|
/// The most control points one run takes, and the most entries of its banded system.
pub const MAX_FAIR_POINTS : Int32 = 16384

///|
const MAX_FAIR_BAND : Int64 = 2097152L

///|
/// How often a step is halved, the smallest part of a step worth taking, and how far inside the
/// tolerance a step is held.
const FAIR_HALVINGS : Int32 = 40

///|
const FAIR_MIN_STEP : Double = 1.0e-12

///|
const FAIR_SLACK : Double = 1.0 - 1.0e-12

///|
/// The terms `(order in u, order in v, weight)` of a curve's energy and of a surface's.
let curve_energy : Array[(Int32, Int32, Double)] = [(2, 0, 1.0)]

///|
let surface_energy : Array[(Int32, Int32, Double)] = [
  (2, 0, 1.0),
  (1, 1, 2.0),
  (0, 2, 1.0),
]

///|
let fair_nodes : FixedArray[(Double, Double)] = [
  (-0.8611363115940526, 0.3478548451374538),
  (-0.3399810435848563, 0.6521451548625462),
  (0.3399810435848563, 0.6521451548625462),
  (0.8611363115940526, 0.3478548451374538),
]

///|
/// How a run behaves: the part of each step taken (more than 0, at most 1), the most steps,
/// whether the layer beside the boundary is held too, and how far a control point may move (mm).
pub struct FairOptions {
  strength : Double
  iterations : Int32
  keep_edges : Bool
  tolerance : Double
}

///|
/// Checked options.
pub fn FairOptions::new(
  strength : Double,
  iterations : Int64,
  keep_edges : Bool,
  tolerance : Double,
) -> FairOptions raise FairError {
  if !(strength.is_finite() && strength > 0.0 && strength <= 1.0) {
    raise FairInvalid(
      "the fairing strength \{strength} must be greater than 0 and at most 1",
    )
  }
  if iterations <= 0L || iterations > MAX_FAIR_ITERATIONS {
    raise FairInvalid(
      "\{iterations} fairing iterations (1 to \{MAX_FAIR_ITERATIONS})",
    )
  }
  if !(tolerance.is_finite() && tolerance > 0.0) {
    raise FairInvalid(
      "the fairing tolerance \{tolerance} must be a positive number of mm",
    )
  }
  { strength, iterations: iterations.to_int(), keep_edges, tolerance, }
}

///|
/// What a run did: the energy before, after and after each step, the steps taken and the
/// farthest any control point moved (mm).
pub(all) struct FairReport {
  energy_before : Double
  energy_after : Double
  steps : Int32
  movement : Double
  energy_trace : Array[Double]
}

///|
/// The reports of several faces together: the energies summed, the most steps, the largest
/// movement; a face that stopped early keeps its last energy for the steps the others take.
pub fn FairReport::together(reports : Array[FairReport]) -> FairReport {
  let sum = (f : (FairReport) -> Double) => {
    reports.fold(init=0.0, (a, r) => a + f(r))
  }
  let longest = reports.fold(init=0, (n, r) => {
    Int32::max(n, r.energy_trace.length())
  })
  {
    energy_before: sum(r => r.energy_before),
    energy_after: sum(r => r.energy_after),
    steps: reports.fold(init=0, (n, r) => Int32::max(n, r.steps)),
    movement: reports.fold(init=0.0, (m, r) => fmax(m, r.movement)),
    energy_trace: Array::makei(longest, k => {
      sum(r => r.energy_trace.get(k).unwrap_or(r.energy_after))
    }),
  }
}

///|
/// One parameter direction's Gram matrices of the basis functions' derivatives of order 0, 1 and
/// 2, banded: `count * (degree + 1)` entries each.
priv struct Gram {
  count : Int32
  bw : Int32
  g : Array[Array[Double]]
}

///|
fn Gram::new(
  degree : Int32,
  knots : Array[Double],
  count : Int32,
) -> Gram raise FairError {
  let bw = degree
  let g = Array::makei(3, _ => Array::make(count * (bw + 1), 0.0))
  for s in degree..<count {
    let (a, b) = (knots[s], knots[s + 1])
    if !(b > a) {
      continue
    }
    for node in fair_nodes {
      let t = 0.5 * (a + b) + 0.5 * (b - a) * node.0
      let first = s - degree
      let ders = Array::makei(degree + 1, k => {
        @nurbs.local_basis(knots[first + k:first + k + degree + 2], t, Right, 2)
      })
      let weight = 0.5 * (b - a) * node.1
      let value = (rel : Int32, r : Int32) => ders[rel].get(r).unwrap_or(0.0)
      for i in 0..<ders.length() {
        for k in i..<ders.length() {
          let slot = (first + i) * (bw + 1) + (k - i)
          for r in 0..<3 {
            g[r][slot] += weight * value(i, r) * value(k, r)
          }
        }
      }
    }
  }
  if g.iter().any(m => m.iter().any(v => !v.is_finite())) {
    raise FairInvalid(energy_not_finite)
  }
  { count, bw, g, }
}

///|
let energy_not_finite : String = "the fairness energy of this net is not a finite number"

///|
/// The entry of two basis functions; zero outside the band.
fn Gram::at(self : Gram, r : Int32, i : Int32, k : Int32) -> Double {
  let (row, off) = if i <= k { (i, k - i) } else { (k, i - k) }
  if off > self.bw || row >= self.count {
    return 0.0
  }
  self.g[r][row * (self.bw + 1) + off]
}

///|
/// A net to fair: `ctrl` holds the control points u fastest, `n` numbers each. A curve is a net
/// of one control point of degree 0 across.
priv struct FairNet {
  degree : (Int32, Int32)
  count : (Int32, Int32)
  n : Int32
  ctrl : Array[Double]
  gram : (Gram, Gram)
  terms : Array[(Int32, Int32, Double)]
}

///|
fn FairNet::new(
  degree : (Int32, Int32),
  knots : (Array[Double], Array[Double]),
  count : (Int32, Int32),
  n : Int32,
  ctrl : Array[Double],
  terms : Array[(Int32, Int32, Double)],
) -> FairNet raise FairError {
  if count.0.to_int64() * count.1.to_int64() > MAX_FAIR_POINTS.to_int64() {
    raise FairTooLarge(
      "fairing \{count.0} × \{count.1} control points (at most \{MAX_FAIR_POINTS} in all)",
    )
  }
  for d in [(degree.0, count.0, knots.0), (degree.1, count.1, knots.1)] {
    let (p, c, kn) = d
    if p > @nurbs.MAX_SPLINE_DEGREE {
      raise FairTooLarge(
        "fairing a spline of degree \{p} (at most \{@nurbs.MAX_SPLINE_DEGREE})",
      )
    }
    if p < 0 || c <= p {
      raise FairInvalid(
        "\{c} control points is too few across one direction of a spline of degree \{p}",
      )
    }
    if kn.length() != c + p + 1 {
      raise FairInvalid(
        "\{kn.length()} knots across one direction, expected \{c + p + 1} for \{c} control points of degree \{p}",
      )
    }
    @nurbs.check_knots(kn) catch {
      TooLarge(m) => raise FairTooLarge("fairing: \{m}")
      e => raise FairInvalid("fairing: \{e.message()}")
    }
    if !(kn[p] < kn[c]) {
      raise FairInvalid("the fairing's parameter range is empty")
    }
  }
  let terms = terms.filter(t => t.0 <= degree.0 && t.1 <= degree.1)
  if terms.is_empty() {
    raise FairInvalid(
      "a net of degree \{degree.0} × \{degree.1} does not bend: there is nothing to fair",
    )
  }
  {
    degree,
    count,
    n,
    ctrl,
    gram: (
      Gram::new(degree.0, knots.0, count.0),
      Gram::new(degree.1, knots.1, count.1),
    ),
    terms,
  }
}

///|
/// The energy of the net `ctrl`; `grad` gets the matrix times its control points.
fn FairNet::energy_gradient(
  self : FairNet,
  ctrl : Array[Double],
  grad : Array[Double],
) -> Double {
  let (cu, cv) = self.count
  let (pu, pv) = self.degree
  let n = self.n
  let mut energy = 0.0
  let acc = Array::make(n, 0.0)
  for j in 0..<cv {
    for i in 0..<cu {
      acc.fill(0.0)
      for t in self.terms {
        for l in Int32::max(j - pv, 0)..<=Int32::min(j + pv, cv - 1) {
          let across = self.gram.1.at(t.1, j, l)
          for k in Int32::max(i - pu, 0)..<=Int32::min(i + pu, cu - 1) {
            let a = t.2 * self.gram.0.at(t.0, i, k) * across
            if a == 0.0 {
              continue
            }
            let at = (l * cu + k) * n
            for c in 0..<n {
              acc[c] += a * ctrl[at + c]
            }
          }
        }
      }
      let at = (j * cu + i) * n
      let mut own = 0.0
      for c in 0..<n {
        own += ctrl[at + c] * acc[c]
        grad[at + c] = acc[c]
      }
      energy += own
    }
  }
  energy
}

///|
/// The energy's matrix over the free control points, factorised.
fn FairNet::system(
  self : FairNet,
  interior : Interior,
) -> FairBand raise FairError {
  let (cu, cv) = self.count
  let (pu, pv) = self.degree
  let rows = if cv > 1 { Int32::min(interior.rows - 1, pv) } else { 0 }
  let band = FairBand::new(interior.points.length(), pu + rows * interior.cols)
  for r, at in interior.points {
    let (i, j) = (at % cu, at / cu)
    for t in self.terms {
      for l in Int32::max(j - pv, 0)..<=Int32::min(j + pv, cv - 1) {
        for k in Int32::max(i - pu, 0)..<=Int32::min(i + pu, cu - 1) {
          let s = interior.slot[l * cu + k]
          if s >= 0 {
            band.add(
              r,
              s,
              t.2 * self.gram.0.at(t.0, i, k) * self.gram.1.at(t.1, j, l),
            )
          }
        }
      }
    }
  }
  band.factorised()
}

///|
/// Whether holding `keep` layers at each end holds every control point.
fn FairNet::all_held(self : FairNet, keep : Int32) -> Bool {
  let held = (c : Int32) => c > 1 && c <= 2 * keep
  held(self.count.0) || held(self.count.1)
}

///|
/// The report of a run that moved nothing.
fn FairNet::unmoved(self : FairNet) -> FairReport raise FairError {
  let energy = self.energy_gradient(
    self.ctrl,
    Array::make(self.ctrl.length(), 0.0),
  )
  if !energy.is_finite() {
    raise FairInvalid(energy_not_finite)
  }
  let energy = fmax(energy, 0.0)
  {
    energy_before: energy,
    energy_after: energy,
    steps: 0,
    movement: 0.0,
    energy_trace: [],
  }
}

///|
/// The net with its free control points moved; the held ones are the same bits.
fn FairNet::fair(
  self : FairNet,
  opts : FairOptions,
) -> (Array[Double], FairReport) raise FairError {
  let n = self.n
  if self.ctrl.iter().any(x => !x.is_finite()) {
    raise FairInvalid("a control point is not a finite number")
  }
  let interior = Interior::new(self, if opts.keep_edges { 2 } else { 1 })
  let system = self.system(interior)
  let mut current = self.ctrl.copy()
  let grad = Array::make(self.ctrl.length(), 0.0)
  let energy_before = self.energy_gradient(self.ctrl, grad)
  if !energy_before.is_finite() {
    raise FairInvalid(energy_not_finite)
  }
  let energy_before = fmax(energy_before, 0.0)
  let size = interior.size(self.ctrl, n)
  let free = interior.points.length()
  let step = Array::make(free * n, 0.0)
  let b = Array::make(free, 0.0)
  let trace = []
  for _ in 0..<opts.iterations {
    let e_now = self.energy_gradient(current, grad)
    if !e_now.is_finite() {
      break
    }
    for c in 0..<n {
      for slot, at in interior.points {
        b[slot] = -grad[at * n + c]
      }
      system.solve(b)
      for slot in 0..<free {
        step[slot * n + c] = b[slot]
      }
    }
    if step.iter().all(x => x == 0.0) {
      break
    }
    let mut s = fmin(
      opts.strength,
      interior.limit(self.ctrl, current, step, n, opts.tolerance),
    )
    if !(s > 0.0) {
      break
    }
    // a step this much shorter than the net is the rounding of the arithmetic that found it
    let longest = step.iter().fold(init=0.0, (m, x) => fmax(m, x.abs()))
    if s * longest <= FAIR_MIN_STEP * size {
      break
    }
    let mut taken = false
    for _ in 0..<FAIR_HALVINGS {
      let candidate = interior.apply(current, step, n, s)
      let e = self.energy_gradient(candidate, grad)
      if e < e_now {
        current = candidate
        trace.push(fmax(e, 0.0))
        taken = true
        break
      }
      s *= 0.5
      if s <= FAIR_MIN_STEP {
        break
      }
    }
    if !taken {
      break
    }
  }
  (
    current,
    {
      energy_before,
      energy_after: trace.last().unwrap_or(energy_before),
      steps: trace.length(),
      movement: interior.movement(self.ctrl, current, n),
      energy_trace: trace,
    },
  )
}

///|
/// The control points a run may move (`points`), the place of each in the system (`slot`, -1
/// where it is held) and how many there are across u and v.
priv struct Interior {
  points : Array[Int32]
  slot : Array[Int32]
  cols : Int32
  rows : Int32
}

///|
fn Interior::new(net : FairNet, keep : Int32) -> Interior raise FairError {
  let (cu, cv) = net.count
  let (i0, i1) = free_span(cu, keep)
  let (j0, j1) = free_span(cv, keep)
  let points = []
  let slot = Array::make(cu * cv, -1)
  for j in j0..<j1 {
    for i in i0..<i1 {
      slot[j * cu + i] = points.length()
      points.push(j * cu + i)
    }
  }
  if points.length() < 2 {
    raise FairInvalid(
      "fairing needs at least two interior control points; this \{cu} × \{cv} net has \{points.length()}",
    )
  }
  { points, slot, cols: i1 - i0, rows: j1 - j0, }
}

///|
/// The distance between control point `p` of one net and `q` of another.
fn fair_dist(
  a : Array[Double],
  p : Int32,
  b : Array[Double],
  q : Int32,
  n : Int32,
) -> Double {
  let mut sum = 0.0
  for c in 0..<n {
    let d = a[p * n + c] - b[q * n + c]
    sum += d * d
  }
  sum.sqrt()
}

///|
fn Interior::apply(
  self : Interior,
  current : Array[Double],
  d : Array[Double],
  n : Int32,
  s : Double,
) -> Array[Double] {
  let out = current.copy()
  for slot, at in self.points {
    for c in 0..<n {
      out[at * n + c] += s * d[slot * n + c]
    }
  }
  out
}

///|
/// How big the free part is: the farthest of its control points from the first.
fn Interior::size(self : Interior, ctrl : Array[Double], n : Int32) -> Double {
  let first = self.points[0]
  self.points.fold(init=0.0, (m, at) => {
    fmax(m, fair_dist(ctrl, first, ctrl, at, n))
  })
}

///|
/// The largest part of the step `d`, at most all of it, that keeps every control point within
/// `tolerance` of where it was in `input`.
fn Interior::limit(
  self : Interior,
  input : Array[Double],
  current : Array[Double],
  d : Array[Double],
  n : Int32,
  tolerance : Double,
) -> Double {
  let mut s = 1.0
  for slot, at in self.points {
    let mut a = 0.0
    let mut half = 0.0
    let mut gone = 0.0
    for c in 0..<n {
      let v = d[slot * n + c]
      let delta = current[at * n + c] - input[at * n + c]
      a += v * v
      half += delta * v
      gone += delta * delta
    }
    if a <= 0.0 {
      continue
    }
    let b = 2.0 * half
    let c = gone - tolerance * tolerance
    let disc = b * b - 4.0 * a * c
    let root = if disc >= 0.0 { (-b + disc.sqrt()) / (2.0 * a) } else { 0.0 }
    s = fmin(s, fmax(root, 0.0))
  }
  fmin(fmax(s * FAIR_SLACK, 0.0), 1.0)
}

///|
fn Interior::movement(
  self : Interior,
  input : Array[Double],
  current : Array[Double],
  n : Int32,
) -> Double {
  self.points.fold(init=0.0, (m, at) => {
    fmax(m, fair_dist(input, at, current, at, n))
  })
}

///|
/// The control points of one direction a run may move, `lo` to before `hi`.
fn free_span(count : Int32, keep : Int32) -> (Int32, Int32) raise FairError {
  if count == 1 {
    return (0, 1)
  }
  if count <= 2 * keep {
    raise FairInvalid(
      "fairing a net \{count} control points across one direction and holding \{keep} at each edge leaves nothing to move",
    )
  }
  (keep, count - keep)
}

///|
/// A symmetric banded matrix, its upper triangle: row `r` holds the columns `r` to `r + bw`.
priv struct FairBand {
  n : Int32
  bw : Int32
  a : Array[Double]
  mut scale : Double
}

///|
fn FairBand::new(n : Int32, bw : Int32) -> FairBand raise FairError {
  let len = (bw.to_int64() + 1L) * n.to_int64()
  if len > MAX_FAIR_BAND {
    raise FairTooLarge("a fairing system of \{n} unknowns \{bw} apart")
  }
  { n, bw, a: Array::make(len.to_int(), 0.0), scale: 1.0, }
}

///|
/// The entry at `r`, `s` with `r <= s`; zero outside the band.
fn FairBand::get(self : FairBand, r : Int32, s : Int32) -> Double {
  if s - r <= self.bw && s < self.n {
    self.a[r * (self.bw + 1) + (s - r)]
  } else {
    0.0
  }
}

///|
/// Adds `v` at `r`, `s`; only the upper triangle is kept.
fn FairBand::add(self : FairBand, r : Int32, s : Int32, v : Double) -> Unit {
  if r <= s && s - r <= self.bw && s < self.n {
    self.a[r * (self.bw + 1) + (s - r)] += v
  }
}

///|
/// `A = UᵀU` in place, scaled by the largest entry of its diagonal first.
fn FairBand::factorised(self : FairBand) -> FairBand raise FairError {
  let (n, bw) = (self.n, self.bw)
  let mut scale = 0.0
  for r in 0..<n {
    scale = fmax(scale, self.get(r, r).abs())
  }
  if !(scale > 0.0) || !scale.is_finite() {
    raise FairInvalid(
      "the fairness energy does not depend on any interior control point: nothing to fair",
    )
  }
  self.scale = scale
  for i in 0..<self.a.length() {
    self.a[i] = self.a[i] / scale
  }
  for r in 0..<n {
    let mut d = self.get(r, r)
    for k in Int32::max(r - bw, 0)..<r {
      let u = self.get(k, r)
      d -= u * u
    }
    if !(d > 0.0) {
      raise FairInvalid(
        "the fairing equations are singular (an interior control point that does not move the geometry)",
      )
    }
    let d = d.sqrt()
    self.a[r * (bw + 1)] = d
    for s in (r + 1)..<Int32::min(r + bw + 1, n) {
      let mut v = self.get(r, s)
      for k in Int32::max(s - bw, 0)..<r {
        v -= self.get(k, r) * self.get(k, s)
      }
      self.a[r * (bw + 1) + (s - r)] = v / d
    }
  }
  self
}

///|
/// Solves `A x = b` in place.
fn FairBand::solve(self : FairBand, b : Array[Double]) -> Unit raise FairError {
  let (n, bw) = (self.n, self.bw)
  for i in 0..<n {
    b[i] = b[i] / self.scale
  }
  for r in 0..<n {
    let mut v = b[r]
    for k in Int32::max(r - bw, 0)..<r {
      v -= self.get(k, r) * b[k]
    }
    b[r] = v / self.get(r, r)
  }
  for r = n - 1; r >= 0; r = r - 1 {
    let mut v = b[r]
    for s in (r + 1)..<Int32::min(r + bw + 1, n) {
      v -= self.get(r, s) * b[s]
    }
    b[r] = v / self.get(r, r)
  }
  if b.iter().any(x => !x.is_finite()) {
    raise FairInvalid("the fairing step is not a finite number")
  }
}

///|
/// The points of a curve in any number of dimensions flat; refused where they differ in it.
fn flat_points(
  ctrl : Array[Array[Double]],
) -> (Int32, Array[Double]) raise FairError {
  let n = match ctrl {
    [first, ..] => first.length()
    [] => 0
  }
  if ctrl.iter().any(p => p.length() != n) {
    raise FairInvalid("control points of different dimensions")
  }
  (n, ctrl.flatten())
}

///|
/// A curve's control points faired, its two ends held (`fair_curve`).
pub fn fair_curve(
  degree : Int32,
  knots : Array[Double],
  ctrl : Array[Array[Double]],
  opts : FairOptions,
) -> (Array[Array[Double]], FairReport) raise FairError {
  let (n, flat) = flat_points(ctrl)
  let net = FairNet::new(
    (degree, 0),
    (knots, [0.0, 1.0]),
    (ctrl.length(), 1),
    n,
    flat,
    curve_energy,
  )
  let (moved, report) = net.fair(opts)
  (
    Array::makei(ctrl.length(), i => Array::makei(n, c => moved[i * n + c])),
    report,
  )
}

///|
/// A surface's net faired with its boundary held, the weights kept: `points[i][j]` the
/// homogeneous control point of u index `i` and v index `j`. A net whose every control point is
/// held is given back as it is with a report of no steps (`held_face`, `fair_bspline_surface`,
/// `fair_nurbs_surface`).
pub fn fair_net(
  degree : (Int32, Int32),
  knots : (Array[Double], Array[Double]),
  points : Array[Array[@geom.HPoint]],
  opts : FairOptions,
) -> (Array[Array[@geom.HPoint]], FairReport) raise FairError {
  let (cu, cv) = match points {
    [first, ..] => (points.length(), first.length())
    [] => (0, 0)
  }
  if points.iter().any(r => r.length() != cv) {
    raise FairInvalid("the surface's control net is not rectangular")
  }
  if cu == 0 || cv == 0 {
    raise FairInvalid("the surface has no control points")
  }
  let flat = []
  for j in 0..<cv {
    for i in 0..<cu {
      guard points[i][j].project() is Some(p) else {
        raise FairInvalid("a control point has no position: its weight is zero")
      }
      flat.push(p.x)
      flat.push(p.y)
      flat.push(p.z)
    }
  }
  let net = FairNet::new(degree, knots, (cu, cv), 3, flat, surface_energy)
  if net.all_held(if opts.keep_edges { 2 } else { 1 }) {
    return (points, net.unmoved())
  }
  let (moved, report) = net.fair(opts)
  let out = Array::makei(cu, i => {
    Array::makei(cv, j => {
      let at = (j * cu + i) * 3
      let w = points[i][j].w
      // a held point keeps its bits
      if moved[at] == flat[at] &&
        moved[at + 1] == flat[at + 1] &&
        moved[at + 2] == flat[at + 2] {
        points[i][j]
      } else {
        (
          { x: moved[at] * w, y: moved[at + 1] * w, z: moved[at + 2] * w, w, } :
          @geom.HPoint)
      }
    })
  })
  (out, report)
}
