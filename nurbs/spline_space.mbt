// `solidcore-nurbs/src/spline_space.rs`: clamped spline operators and
// deterministic confluent interpolation. (Its `Monotone` is in `monotone.mbt`.)
//
// Piegl and Tiller, The NURBS Book §§2, 5.2, 5.5 and 9.2. Ordered LU reduction and
// first-maximum pivot ownership retain the authoring operator's arithmetic. Basis
// evaluation and Boehm insertion reuse the existing evaluator.

///|
/// Most basis functions in a densely factored interpolation space.
pub const MAX_SPACE_DIMENSION : Int32 = 2048

///|
/// Why a spline-space operation is refused. The kernel maps each to its own error.
#derive(Eq, Debug)
pub(all) suberror SpaceRefusal {
  /// Control, condition or matrix counts do not agree.
  CurveDefinition
  /// The degree is not one the space takes.
  Degree
  /// An index is out of range.
  Index
  /// The input data is not valid.
  Input
  /// The knot vector is not valid here, or two spaces do not nest.
  Knots
  /// Bounded storage could not be allocated. (Never raised here: MoonBit has no
  /// allocation that can fail and be caught.)
  Memory
  /// A calculation did not give finite values.
  Numerical
  /// A parameter is not finite or lies outside its domain.
  Parameter
  /// The interpolation conditions do not determine a spline.
  Singular
  /// A declared dimension bound was exceeded.
  Storage
}

///|
fn[T] filled(count : Int32, value : T) -> Array[T] raise SpaceRefusal {
  if count > MAX_SPACE_DIMENSION * MAX_SPACE_DIMENSION {
    raise Storage
  }
  Array::make(count, value)
}

///|
/// Values on which the factored linear operator acts, without changing reduction
/// order.
pub(open) trait Linear {
  /// Additive identity.
  fn zero() -> Self
  /// Ordered sum.
  fn plus(Self, Self) -> Self
  /// Ordered scalar product.
  fn times(Self, Double) -> Self
  /// Four raw components for shared homogeneous knot insertion.
  fn to_h(Self) -> @geom.HPoint
  /// Recover the linear value from homogeneous components.
  fn from_h(@geom.HPoint) -> Self
  /// Whether all components are finite.
  fn finite(Self) -> Bool
}

///|
pub impl Linear for @geom.HPoint with fn zero() {
  @geom.hpoint_zero
}

///|
pub impl Linear for @geom.HPoint with fn plus(self, other) {
  self + other
}

///|
pub impl Linear for @geom.HPoint with fn times(self, scalar) {
  self.scale(scalar)
}

///|
pub impl Linear for @geom.HPoint with fn to_h(self) {
  self
}

///|
pub impl Linear for @geom.HPoint with fn from_h(value) {
  value
}

///|
pub impl Linear for @geom.HPoint with fn finite(self) {
  self.is_finite()
}

///|
/// Numbers carried by the spline space, as its raw components `(x, 0, 0, 0)`.
pub impl Linear for Double with fn zero() {
  0.0
}

///|
pub impl Linear for Double with fn plus(self, other) {
  self + other
}

///|
pub impl Linear for Double with fn times(self, scalar) {
  self * scalar
}

///|
pub impl Linear for Double with fn to_h(self) {
  { x: self, y: 0.0, z: 0.0, w: 0.0, }
}

///|
pub impl Linear for Double with fn from_h(value) {
  value.x
}

///|
pub impl Linear for Double with fn finite(self) {
  self.is_finite()
}

///|
/// A clamped B-spline space: a degree and a knot vector whose first and last
/// `degree + 1` knots are the domain's ends, interior knots repeated at most
/// `degree` times (the space's splines are continuous).
#derive(Eq, Debug)
struct Space {
  degree : Int32
  knots : Array[Double]
}

///|
/// Validate the bounded clamped knot space.
pub fn Space::new(
  degree : Int32,
  knots : ArrayView[Double],
) -> Space raise SpaceRefusal {
  if degree < 1 || degree > MAX_SPLINE_DEGREE {
    raise Degree
  }
  let n = knots.length() - degree - 1
  if n <= degree {
    raise Knots
  }
  if n > MAX_SPACE_DIMENSION {
    raise Storage
  }
  let _ = clamped_validate(knots, n, Ref(16_384L)) catch {
    _ => raise SpaceRefusal::Knots
  }
  { degree, knots: knots.to_owned(), }
}

///|
/// Polynomials of `degree` on `[a, b]` (one Bézier piece).
pub fn Space::polynomial(
  degree : Int32,
  a : Double,
  b : Double,
) -> Space raise SpaceRefusal {
  if degree < 1 || degree > MAX_SPLINE_DEGREE {
    raise Degree
  }
  let knots = Array::make(degree + 1, a)
  knots.append(Array::make(degree + 1, b))
  Space::new(degree, knots)
}

///|
/// Splines of `degree` with a simple knot at every interior break: `breaks`
/// increase strictly, the first and last are the domain's ends.
pub fn Space::with_breaks(
  degree : Int32,
  breaks : ArrayView[Double],
) -> Space raise SpaceRefusal {
  if breaks.length() == 0 {
    raise Input
  }
  if breaks.length() > MAX_SPACE_DIMENSION {
    raise Storage
  }
  if !strictly_increasing(breaks) {
    raise Input
  }
  if degree < 1 || degree > MAX_SPLINE_DEGREE {
    raise Degree
  }
  let last = breaks.length() - 1
  let knots = Array::make(degree + 1, breaks[0])
  if last > 1 {
    knots.append(breaks[1:last])
  }
  knots.append(Array::make(degree + 1, breaks[last]))
  Space::new(degree, knots)
}

///|
/// Whether each number is below the next (a NaN beside another is not).
fn strictly_increasing(v : ArrayView[Double]) -> Bool {
  for i in 1..<v.length() {
    if !(v[i - 1] < v[i]) {
      return false
    }
  }
  true
}

///|
/// Polynomial degree.
pub fn Space::degree(self : Space) -> Int32 {
  self.degree
}

///|
/// Complete immutable clamped knot vector.
pub fn Space::knots(self : Space) -> ArrayView[Double] {
  self.knots
}

///|
/// The number of basis functions (control points of a spline in the space).
pub fn Space::count(self : Space) -> Int32 {
  self.knots.length() - self.degree - 1
}

///|
/// The domain `(a, b)`.
pub fn Space::domain(self : Space) -> (Double, Double) {
  (self.knots[0], self.knots[self.knots.length() - 1])
}

///|
/// The `der`-th derivatives at `t` of the `p + 1` basis functions from `first`,
/// read from one side.
fn Space::basis_from(
  self : Space,
  first : Int32,
  t : Double,
  side : Side,
  der : Int32,
) -> Array[Double] {
  let p = self.degree
  Array::makei(p + 1, k => {
    let i = first + k
    local_basis_array(
      self.knots[i:i + p + 2],
      t,
      side,
      der.min(MAX_SPLINE_DEGREE),
    )
    .get(der)
    .unwrap_or(0.0)
  })
}

///|
/// The `der`-th derivatives at `t` (clamped to the domain) of the basis functions
/// that do not vanish there: the index of the first one and their values.
pub fn Space::basis(
  self : Space,
  t : Double,
  der : Int32,
) -> (Int32, Array[Double]) raise SpaceRefusal {
  let (a, b) = self.domain()
  if !t.is_finite() {
    raise Parameter
  }
  if der < 0 {
    raise Index
  }
  let t = t.fmax(a).fmin(b)
  let p = self.degree
  guard find_span(self.knots, p, self.count(), t) is Some(span) else {
    raise Knots
  }
  let side = if t >= b { Left } else { Right }
  (span - p, self.basis_from(span - p, t, side, der))
}

///|
/// `Space::basis` from the left of `t`: at an interior knot, the derivatives of the
/// polynomial piece that ends there (elsewhere the same as from the right).
pub fn Space::basis_left(
  self : Space,
  t : Double,
  der : Int32,
) -> (Int32, Array[Double]) raise SpaceRefusal {
  let (a, b) = self.domain()
  if !t.is_finite() {
    raise Parameter
  }
  if der < 0 {
    raise Index
  }
  let t = t.fmax(a).fmin(b)
  if t <= a {
    return self.basis(t, der)
  }
  // The span [k_s, k_{s+1}) with k_s < t ≤ k_{s+1}. (`t` is at most the last knot,
  // which repeats `p + 1` times, so `s < count`.)
  let span = partition_point(self.knots, x => x < t) - 1
  if span < self.degree {
    raise Knots
  }
  let first = span - self.degree
  (first, self.basis_from(first, t, Left, der))
}

///|
/// The `der`-th derivative at `t` of the spline with control values `ctrl`.
pub fn[T : Linear] Space::eval(
  self : Space,
  ctrl : ArrayView[T],
  t : Double,
  der : Int32,
) -> T raise SpaceRefusal {
  T::from_h(self.eval_mapped(ctrl, t, der, v => v.to_h()))
}

///|
/// Evaluate only local controls through a representation callback, without copying
/// a net.
pub fn[C] Space::eval_mapped(
  self : Space,
  ctrl : ArrayView[C],
  t : Double,
  der : Int32,
  value : (C) -> @geom.HPoint,
) -> @geom.HPoint raise SpaceRefusal {
  if ctrl.length() != self.count() {
    raise CurveDefinition
  }
  let (first, values) = self.basis(t, der)
  let mut result = @geom.hpoint_zero
  for k, n in values {
    result = result + value(ctrl[first + k]).scale(n)
  }
  if !result.is_finite() {
    raise Numerical
  }
  result
}

///|
/// The splines of this space with `breaks` added as simple knots (those already
/// knots are left as they are). The result contains this space.
pub fn Space::refined(
  self : Space,
  breaks : ArrayView[Double],
) -> Space raise SpaceRefusal {
  let (a, b) = self.domain()
  if breaks.length() > MAX_SPACE_DIMENSION {
    raise Storage
  }
  let knots = self.knots.copy()
  for x in breaks {
    if x > a && x < b && !knots.contains(x) {
      knots.push(x)
    }
  }
  knots.sort_by(total_cmp)
  Space::new(self.degree, knots)
}

///|
/// A condition on a spline: the value (`der` = 0) or a derivative at `t`.
#derive(Eq, Debug)
pub(all) struct Cond {
  /// Condition parameter.
  t : Double
  /// Derivative order.
  der : Int32
}

///|
/// Interpolation in a space: the spline whose values and derivatives at the
/// conditions are given (as many conditions as the space has basis functions). The
/// system is factored once; each `Interpolant::fit` solves it for new data, so one
/// interpolant serves many curves and the rows of a surface alike (the operator is
/// linear).
#derive(Debug)
struct Interpolant {
  space : Space
  conds : Array[Cond]
  lu : Lu
  /// Rows past the conditions whose data is 0: a periodic interpolant's seam rows
  /// (`Interpolant::periodic`); none otherwise.
  seam : Int32
}

///|
/// Factor a determined confluent interpolation system.
pub fn Interpolant::new(
  space : Space,
  conds : ArrayView[Cond],
) -> Interpolant raise SpaceRefusal {
  let n = space.count()
  if conds.length() != n {
    raise CurveDefinition
  }
  let a = filled(n * n, 0.0)
  for r, c in conds {
    let (first, values) = space.basis(c.t, c.der)
    for k, v in values {
      a[r * n + first + k] = v
    }
  }
  { space, conds: conds.to_owned(), lu: Lu::new(n, a), seam: 0, }
}

///|
/// Periodic interpolation: the spline of `space` (domain `[a, b]`, degree `p`) whose
/// values at `nodes` (in `[a, b)`, increasing) are given and whose value and first
/// `p - 1` derivatives at `b` are those at `a`, so that it closes on itself with the
/// continuity of its interior knots (C^{p-1} across the seam where they are simple).
/// The `p` seam rows, `B(b) - B(a)` for each derivative order, take 0 as data
/// (`Interpolant::fit` adds them), so the space needs `nodes + p` basis functions: a
/// space with simple knots at `a = t_0 < ... < t_n = b` interpolated at `t_0 ..
/// t_{n-1}` (Schoenberg's periodic interpolation at the knots, which odd degrees
/// always solve; de Boor, A Practical Guide to Splines, ch. IV). In the clamped form
/// the spline's first and last control values are its value at the seam, equal to
/// rounding.
pub fn Interpolant::periodic(
  space : Space,
  nodes : ArrayView[Double],
) -> Interpolant raise SpaceRefusal {
  let n = space.count()
  let p = space.degree()
  let (a, b) = space.domain()
  if nodes.length() != n - p {
    raise CurveDefinition
  }
  if nodes.any(t => !(t.is_finite() && t >= a && t < b)) ||
    !strictly_increasing(nodes) {
    raise Parameter
  }
  let matrix = filled(n * n, 0.0)
  for r, t in nodes {
    let (first, values) = space.basis(t, 0)
    for k, v in values {
      matrix[r * n + first + k] = v
    }
  }
  // Each seam row equilibrated: divided by its own largest coefficient. A derivative
  // of order d of the basis grows as the spans next to the seam to the power -d (a
  // short domain, or one short span beside the seam as with breaks `[0, 1e-8, 0.5,
  // 1]`, gives curvature coefficients near 6e16), and an unscaled row would set the
  // factorisation's pivot floor, relative to the matrix's largest entry, far above
  // the value rows' pivots. Equilibrated, every row's largest entry is 1 and the
  // value rows' at least 1/(p + 1) (a partition of unity over p + 1 functions). The
  // rows take 0 as data, so the solution is unchanged.
  let seam_row = filled(n, 0.0)
  for der in 0..<p {
    seam_row.fill(0.0)
    for side in [(b, 1.0), (a, -1.0)] {
      let (t, sign) = side
      let (first, values) = space.basis(t, der)
      for k, v in values {
        seam_row[first + k] = seam_row[first + k] + sign * v
      }
    }
    let big = seam_row.fold(init=0.0, (m, x) => m.fmax(x.abs()))
    let unit = if big > 0.0 && big.is_finite() { 1.0 / big } else { 1.0 }
    let r = nodes.length() + der
    for c, v in seam_row {
      matrix[r * n + c] = v * unit
    }
  }
  let lu = Lu::new(n, matrix)
  { space, conds: nodes.map(t => { t, der: 0, }), lu, seam: p, }
}

///|
/// Interpolation by a single polynomial piece of the lowest degree that meets
/// `conds` (degree one less than their number, at least one: a lone value is held
/// constant), on `[a, b]`; with more than four conditions, a cubic spline whose
/// interior knots average the conditions' parameters (taken as a sequence with one
/// entry per condition, NURBS Book eq. 9.8 applied to that confluent sequence, which
/// keeps every basis function's support over the condition it is matched with).
pub fn Interpolant::lowest(
  conds : ArrayView[Cond],
  a : Double,
  b : Double,
) -> Interpolant raise SpaceRefusal {
  if conds.length() > MAX_SPACE_DIMENSION {
    raise Storage
  }
  if conds.any(c => !c.t.is_finite() || c.t < a || c.t > b) {
    raise Parameter
  }
  let conds = conds.to_owned()
  if conds is [c] {
    // A constant: the value and a zero slope (the caller supplies zero data for it).
    conds.push({ t: c.t, der: 1, })
  }
  let k = conds.length()
  if k <= 4 {
    return Interpolant::new(Space::polynomial((k - 1).max(1), a, b), conds)
  }
  let tau = conds.map(c => c.t)
  tau.sort_by(total_cmp)
  let breaks = [a]
  for j in 1..<(k - 3) {
    breaks.push((tau[j] + tau[j + 1] + tau[j + 2]) / 3.0)
  }
  breaks.push(b)
  if !strictly_increasing(breaks) {
    raise Parameter
  }
  Interpolant::new(Space::with_breaks(3, breaks), conds)
}

///|
/// The complete cubic spline interpolant of a space with simple knots at `breaks`:
/// values at the breaks and first derivatives at both ends of the domain (NURBS Book
/// §9.2.2, end derivatives given). `space` must have as many basis functions as there
/// are breaks and two more, as a cubic space with those breaks does.
pub fn Interpolant::complete(
  space : Space,
  breaks : ArrayView[Double],
) -> Interpolant raise SpaceRefusal {
  let (a, b) = space.domain()
  let conds = breaks.map(t => Cond::{ t, der: 0, })
  conds.push({ t: a, der: 1, })
  conds.push({ t: b, der: 1, })
  Interpolant::new(space, conds)
}

///|
/// Space retained by the factored interpolation operator.
pub fn Interpolant::space(self : Interpolant) -> Space {
  self.space
}

///|
/// Ordered interpolation conditions.
pub fn Interpolant::conds(self : Interpolant) -> ArrayView[Cond] {
  self.conds
}

///|
/// The control values of the spline meeting the conditions with `data` (one per
/// condition).
pub fn[T : Linear] Interpolant::fit(
  self : Interpolant,
  data : ArrayView[T],
) -> Array[T] raise SpaceRefusal {
  if data.length() != self.conds.length() {
    raise CurveDefinition
  }
  let all = data.to_owned()
  all.append(Array::make(self.seam, T::zero()))
  let out = self.lu.solve(all)
  if out.any(x => !x.finite()) {
    raise Numerical
  }
  out
}

///|
/// Ordered dense LU with partial pivoting; ties retain the first row.
#derive(Debug)
priv struct Lu {
  n : Int32
  a : Array[Double]
  piv : Array[Int32]
}

///|
/// Factors the `n × n` matrix `a`, given row by row, in place.
fn Lu::new(n : Int32, a : Array[Double]) -> Lu raise SpaceRefusal {
  if n > MAX_SPACE_DIMENSION {
    raise Storage
  }
  if n <= 0 || n * n != a.length() {
    raise CurveDefinition
  }
  if a.any(x => !x.is_finite()) {
    raise Numerical
  }
  let scale = a.fold(init=0.0, (m, x) => m.fmax(x.abs()))
  if scale <= 0.0 || !scale.is_finite() {
    raise Singular
  }
  let piv = filled(n, 0)
  for k in 0..<n {
    let mut best = k
    let mut big = 0.0
    for r in k..<n {
      let x = a[r * n + k].abs()
      if x > big {
        best = r
        big = x
      }
    }
    if !big.is_finite() || big <= scale * 1.0e-13 {
      raise Singular
    }
    piv[k] = best
    if best != k {
      for c in 0..<n {
        a.swap(k * n + c, best * n + c)
      }
    }
    let d = a[k * n + k]
    for r in (k + 1)..<n {
      let f = a[r * n + k] / d
      a[r * n + k] = f
      if f != 0.0 {
        for c in (k + 1)..<n {
          a[r * n + c] = a[r * n + c] - f * a[k * n + c]
        }
      }
    }
  }
  { n, a, piv, }
}

///|
fn[T : Linear] Lu::solve(
  self : Lu,
  b : ArrayView[T],
) -> Array[T] raise SpaceRefusal {
  let n = self.n
  if b.length() != n {
    raise CurveDefinition
  }
  if b.any(x => !x.finite()) {
    raise Numerical
  }
  let x = b.to_owned()
  for k, p in self.piv {
    x.swap(k, p)
  }
  for r in 0..<n {
    let mut acc = x[r]
    for c in 0..<r {
      acc = acc.plus(x[c].times(-self.a[r * n + c]))
    }
    x[r] = acc
  }
  for r = n - 1; r >= 0; r = r - 1 {
    let mut acc = x[r]
    for c in (r + 1)..<n {
      acc = acc.plus(x[c].times(-self.a[r * n + c]))
    }
    x[r] = acc.times(1.0 / self.a[r * n + r])
  }
  x
}

///|
/// The control values in `to` of the spline with control values `ctrl` in `from`,
/// which `to` contains: the same domain, a degree at least as high, and every knot of
/// `from` among those of `to` (with a polynomial `from` when the degree rises).
/// Exact: Bézier degree elevation (NURBS Book §5.5) to the target degree, then Boehm
/// knot insertion (§5.2) of the knots `to` adds.
pub fn[T : Linear] embed(
  from : Space,
  ctrl : ArrayView[T],
  to : Space,
) -> Array[T] raise SpaceRefusal {
  if ctrl.length() != from.count() {
    raise CurveDefinition
  }
  let (a0, b0) = from.domain()
  let (a1, b1) = to.domain()
  if a0 != a1 || b0 != b1 {
    raise Knots
  }
  let mut p = from.degree
  let mut knots = from.knots
  let mut pts = ctrl.to_owned()
  if p > to.degree {
    raise Knots
  }
  if p < to.degree {
    if from.count() != p + 1 {
      raise Degree
    }
    while p < to.degree {
      pts = elevate_bezier(pts)
      p += 1
    }
    knots = Array::make(p + 1, a0)
    knots.append(Array::make(p + 1, b0))
  }
  // The knots `to` adds: a merge of the two sorted vectors.
  let missing = []
  let mut j = 0
  for x in to.knots {
    match knots.get(j) {
      Some(k) if k == x => j += 1
      Some(k) if k < x => raise SpaceRefusal::Knots
      _ => missing.push(x)
    }
  }
  if j != knots.length() {
    raise Knots
  }
  let mut h = pts.map(x => x.to_h())
  for x in missing {
    let (nk, nh) = insert_guide_knot(p, knots, h, x) catch {
      _ => raise SpaceRefusal::Knots
    }
    knots = nk
    h = nh
  }
  if knots != to.knots {
    raise Knots
  }
  if h.any(x => !x.is_finite()) {
    raise Numerical
  }
  h.map(x => T::from_h(x))
}

///|
/// The matrix of `embed` from `from` to `to`: for each control value in `to`, the
/// control values of `from` it combines and their coefficients, zeros left out.
/// Column `j` is `embed` of the `j`-th unit vector, so the matrix carries any spline
/// of `from` into `to` exactly as `embed` does (Boehm knot insertion, NURBS Book
/// §5.2), and is refused where it is. A fill that ties one patch's boundary to
/// another's finer one solves for the coarser points through it.
pub fn embedding(
  from : Space,
  to : Space,
) -> Array[Array[(Int32, Double)]] raise SpaceRefusal {
  let n = from.count()
  let rows = Array::makei(to.count(), _ => [])
  let unit = Array::make(n, 0.0)
  for j in 0..<n {
    unit[j] = 1.0
    let column = embed(from, unit, to)
    unit[j] = 0.0
    if column.length() != rows.length() {
      raise CurveDefinition
    }
    for r, c in column {
      if c != 0.0 {
        rows[r].push((j, c))
      }
    }
  }
  rows
}

///|
/// The tensor-product interpolant of the data `f(k, l)`, condition `k` of `along`
/// and condition `l` of `across`: `along` applied to each column of data (fixed `l`),
/// then `across` to each row of the control values found (fixed control index along).
/// The net is `net[a][b]`, `a` along and `b` across. Interpolation is linear in the
/// data, so the order of the two steps does not change the net (up to rounding).
pub fn[T : Linear] tensor_fit(
  along : Interpolant,
  across : Interpolant,
  f : (Int32, Int32) -> T,
) -> Array[Array[T]] raise SpaceRefusal {
  let ns = along.conds.length()
  let cols = Array::makei(across.conds.length(), l => {
    along.fit(Array::makei(ns, k => f(k, l)))
  })
  // (a periodic fit gives more control values than it has conditions, one per basis
  // function of its space, as every fit does)
  Array::makei(along.space.count(), a => across.fit(cols.map(c => c[a])))
}

///|
/// A tensor-product net evaluated from precomputed basis functions: `Σ N_k M_l net[i +
/// k][j + l]` for `n = (i, N)` along and `m = (j, M)` across, as `Space::basis` returns
/// them (values or derivatives). Entries outside the net count as zero.
pub fn[T : Linear] contract(
  net : ArrayView[Array[T]],
  n : (Int32, Array[Double]),
  m : (Int32, Array[Double]),
) -> T {
  let mut sum = T::zero()
  for k, nk in n.1 {
    guard net.get(n.0 + k) is Some(col) else { continue }
    for l, ml in m.1 {
      if col.get(m.0 + l) is Some(p) {
        sum = sum.plus(p.times(nk * ml))
      }
    }
  }
  sum
}

///|
/// A Bézier piece's control values one degree higher, the same polynomial (NURBS Book
/// eq. 5.36): `Qᵢ = (i/(p+1))·Pᵢ₋₁ + (1 − i/(p+1))·Pᵢ`.
fn[T : Linear] elevate_bezier(pts : ArrayView[T]) -> Array[T] {
  let p = (pts.length() - 1).max(0)
  let at = (i : Int32) => pts.get(i).unwrap_or(T::zero())
  Array::makei(p + 2, i => {
    let a = i.to_double() / (p + 1).to_double()
    let prev = if i == 0 { T::zero() } else { at(i - 1).times(a) }
    prev.plus(at(i).times(1.0 - a))
  })
}
