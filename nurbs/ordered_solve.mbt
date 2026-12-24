// `solidcore-nurbs/src/ordered_solve.rs`: ordered Cholesky and Schur-complement solves for
// bounded spline fitting.
//
// Migrated from SolidCraft's original fill solver. Both Cholesky variants and the ordered-map
// Schur reduction retain their existing arithmetic order. Malformed public dimensions are
// refused before allocation or reduction.
//
// The original shares a big band over threads; here its blocks are factored one after
// another, which gives the same bits (`Band::factor_blocks`).

///|
/// A bounded ordered linear solve refusal, preserving its numerical stage.
#derive(Eq, Debug)
pub(all) suberror LinearSolveFailure {
  /// The bounded storage allocation failed. (Never raised here: MoonBit has no allocation
  /// that can fail and be caught.)
  Allocation
  /// The block reconstruction does not produce finite values.
  BlocksNonFinite
  /// The banded fit does not produce finite values.
  FitNonFinite
  /// The banded fit has no positive Cholesky pivot.
  FitSingular
  /// Buffer or ownership dimensions disagree.
  InvalidShape
  /// The dense patch does not produce finite values.
  PatchNonFinite
  /// The dense patch has no positive finite Cholesky pivot.
  PatchSingular
  /// More coordinates (`given`) are shared than the bounded Schur solve permits.
  SharedLimit(given~ : Int32)
  /// A declared dimension exceeds the solver bound.
  TooLarge
}

///|
pub impl Show for LinearSolveFailure with fn output(self, logger) {
  logger.write_string(
    match self {
      Allocation => "the ordered solve storage cannot be allocated"
      BlocksNonFinite => "the patches' equations have no finite solution"
      FitNonFinite => "the fit is not finite"
      FitSingular => "the fit's equations are singular"
      InvalidShape => "the fit's equations are out of shape"
      PatchNonFinite => "the patch's equations have no finite solution"
      PatchSingular => "the patch's equations are singular"
      SharedLimit(given~) =>
        "\{given} unknowns shared by the patches about the centre (at most 4000)"
      TooLarge => "the ordered solve dimension exceeds its limit"
    },
  )
}

///|
pub extend LinearSolveFailure with Show::{to_string}

///|
/// The ordered solve's refusals in a spline's words (`spline.rs`).
pub fn SplineError::from_linear_solve(
  failure : LinearSolveFailure,
) -> SplineError {
  match failure {
    SharedLimit(_) | TooLarge | Allocation =>
      SplineError::TooLarge(failure.to_string())
    _ => Invalid(failure.to_string())
  }
}

///|
/// Maximum scalar unknowns: three coordinates for 6000 free control points.
pub const MAX_COORDINATES : Int32 = 18_000

///|
/// Maximum shared scalar unknowns, retaining the existing dense Schur bound.
pub const MAX_SHARED_UNKNOWNS : Int32 = 4000

///|
fn check_dimension(n : Int32) -> Unit raise LinearSolveFailure {
  if n < 0 {
    raise InvalidShape
  }
  if n > MAX_COORDINATES {
    raise LinearSolveFailure::TooLarge
  }
}

///|
/// A symmetric banded matrix: the upper band, row `r` holding columns `r ..= r + bw`.
struct Band {
  n : Int32
  bw : Int32
  a : Array[Double]
}

///|
/// Allocate a bounded symmetric matrix with the supplied upper half-bandwidth.
pub fn Band::new(n : Int32, bw : Int32) -> Band raise LinearSolveFailure {
  check_dimension(n)
  if bw < 0 || bw > MAX_COORDINATES {
    raise InvalidShape
  }
  // (at most 18,000 × 18,001)
  { n, bw, a: Array::make(n * (bw + 1), 0.0), }
}

///|
/// Where the entry `(r, s)`, `r ≤ s`, is held.
fn Band::index(self : Band, r : Int32, s : Int32) -> Int32? {
  if r < 0 || r > s || s >= self.n || s - r > self.bw {
    None
  } else {
    Some(r * (self.bw + 1) + s - r)
  }
}

///|
/// Add `v` at `(r, s)` with `r ≤ s` (the lower half is the same by symmetry: callers adding
/// a full outer product reach each stored entry once through `r ≤ s`).
pub fn Band::add(self : Band, r : Int32, s : Int32, v : Double) -> Unit {
  if self.index(r, s) is Some(i) {
    self.a[i] += v
  }
}

///|
/// Solve `A·x = b` by banded Cholesky factorisation `A = Uᵀ·U`; an error when `A` is not
/// positive definite.
pub fn Band::solve(
  self : Band,
  b : ArrayView[Double],
) -> Array[Double] raise LinearSolveFailure {
  self.factor_rows().substitute(b)
}

///|
/// The factor of the band, by rows (the band itself is left as it is). Each update visits
/// contiguous entries and subtracts the preceding rows in their original order.
///
/// A band with `SHARED_WORK` or more work is factored by blocks (`Band::factor_blocks`), to
/// the same bits.
pub fn Band::factor_rows(self : Band) -> Band raise LinearSolveFailure {
  let own = { ..self, a: self.a.copy(), }
  let bw = self.bw.to_int64()
  if self.n.to_int64() * bw * bw >= SHARED_WORK {
    own.factor_blocks()
  } else {
    own.factor_alone()
  }
  own
}

///|
/// `Band::factor_rows` in place, row by row: each row's square root taken, then the row
/// subtracted from every later row it reaches.
fn Band::factor_alone(self : Band) -> Unit raise LinearSolveFailure {
  for r in 0..<self.n {
    self.finish_row(r)
    self.subtract_row(r, r + 1, self.n)
  }
}

///|
/// Row `r`, every earlier row already subtracted from it, divided by its diagonal's square
/// root.
fn Band::finish_row(self : Band, r : Int32) -> Unit raise LinearSolveFailure {
  let w = self.bw + 1
  let at = r * w
  let d = self.a[at]
  if !(d > 0.0) {
    raise FitSingular
  }
  let d = @det.sqrt(d)
  self.a[at] = d
  for k in 1..<w {
    self.a[at + k] = self.a[at + k] / d
  }
}

///|
/// The finished row `r` subtracted from the rows `from ..< to` that it reaches (all after
/// it).
fn Band::subtract_row(self : Band, r : Int32, from : Int32, to : Int32) -> Unit {
  let a = self.a
  let w = self.bw + 1
  let end = (r + w).min(self.n)
  for s in from..<end.min(to) {
    let src = r * w + (s - r)
    let us = a[src]
    if us == 0.0 {
      continue
    }
    let dst = s * w
    for k in 0..<(end - s) {
      a[dst + k] = a[dst + k] - us * a[src + k]
    }
  }
}

///|
/// `Band::factor_alone` by blocks of rows (the original's `factor_shared`, on one thread), to
/// the same bits: each block, once every earlier block is factored and subtracted from it,
/// is factored as `Band::factor_alone` factors its rows. An entry is changed by the same
/// subtractions in the same order (the earlier rows' in row order, then its row's division);
/// four rows at a time are read together where all four reach.
fn Band::factor_blocks(self : Band) -> Unit raise LinearSolveFailure {
  let n = self.n
  if n == 0 {
    raise InvalidShape
  }
  let w = self.bw + 1
  let a = FixedArray::makei(self.a.length(), i => self.a[i])
  for b0 = 0; b0 < n; b0 = b0 + BLOCK {
    let end = (b0 + BLOCK).min(n)
    // Every earlier row that reaches the block, in order.
    let mut r = (b0 - self.bw).max(0)
    while r + 4 <= b0 {
      subtract_four(a, n, w, r, b0, end)
      r += 4
    }
    while r < b0 {
      subtract_one(a, n, w, r, b0, end)
      r += 1
    }
    for r in b0..<end {
      let at = r * w
      let d = a[at]
      if !(d > 0.0) {
        raise FitSingular
      }
      let d = @det.sqrt(d)
      a[at] = d
      for k in 1..<w {
        a[at + k] = a[at + k] / d
      }
      subtract_one(a, n, w, r, r + 1, end)
    }
  }
  for i, x in a {
    self.a[i] = x
  }
}

///|
/// `Band::subtract_row` on a band's entries.
fn subtract_one(
  a : FixedArray[Double],
  n : Int32,
  w : Int32,
  r : Int32,
  from : Int32,
  to : Int32,
) -> Unit {
  let end = (r + w).min(n)
  for s in from..<end.min(to) {
    let src = r * w + (s - r)
    let us = a[src]
    if us == 0.0 {
      continue
    }
    let dst = s * w
    for k in 0..<(end - s) {
      a[dst + k] = a[dst + k] - us * a[src + k]
    }
  }
}

///|
/// The rows `r ..< r + 4` subtracted, in this order, from the rows `from ..< to`, all after them.
fn subtract_four(
  a : FixedArray[Double],
  n : Int32,
  w : Int32,
  r : Int32,
  from : Int32,
  to : Int32,
) -> Unit {
  // as far as the first of them reaches
  let end = (r + w).min(n)
  let shared = end.min(to)
  for s in from..<shared {
    let s0 = r * w + (s - r)
    let s1 = s0 + w - 1
    let s2 = s1 + w - 1
    let s3 = s2 + w - 1
    let (u0, u1, u2, u3) = (a[s0], a[s1], a[s2], a[s3])
    if u0 == 0.0 || u1 == 0.0 || u2 == 0.0 || u3 == 0.0 {
      for i in 0..<4 {
        subtract_one(a, n, w, r + i, s, s + 1)
      }
      continue
    }
    let dst = s * w
    let m = end - s
    for k in 0..<m {
      a[dst + k] = a[dst + k] -
        u0 * a[s0 + k] -
        u1 * a[s1 + k] -
        u2 * a[s2 + k] -
        u3 * a[s3 + k]
    }
    // the last columns, which the later ones alone reach
    for k in m..<((r + 1 + w).min(n) - s) {
      a[dst + k] = a[dst + k] - u1 * a[s1 + k]
    }
    for k in m..<((r + 2 + w).min(n) - s) {
      a[dst + k] = a[dst + k] - u2 * a[s2 + k]
    }
    for k in m..<((r + 3 + w).min(n) - s) {
      a[dst + k] = a[dst + k] - u3 * a[s3 + k]
    }
  }
  // the rows only the later ones reach
  for i in 1..<4 {
    subtract_one(a, n, w, r + i, from.max(shared), to)
  }
}

///|
/// Solve `Uᵀ·U·x = b` with a factor from `Band::factor_rows`.
pub fn Band::substitute(
  self : Band,
  b : ArrayView[Double],
) -> Array[Double] raise LinearSolveFailure {
  let { n, bw, a, } = self
  let w = bw + 1
  if b.length() != n {
    raise InvalidShape
  }
  let b = b.to_owned()
  // Uᵀ·y = b, then U·x = y.
  for r in 0..<n {
    let mut v = b[r]
    for k in (r - bw).max(0)..<r {
      v -= a[k * w + (r - k)] * b[k]
    }
    b[r] = v / a[r * w]
  }
  for r = n - 1; r >= 0; r = r - 1 {
    let mut v = b[r]
    for s in (r + 1)..<(r + bw + 1).min(n) {
      v -= a[r * w + (s - r)] * b[s]
    }
    b[r] = v / a[r * w]
  }
  if b.any(x => !x.is_finite()) {
    raise FitNonFinite
  }
  b
}

///|
/// Rows in a block of `Band::factor_blocks`.
const BLOCK : Int32 = 8

///|
/// Work (rows times the half-bandwidth squared) from which `Band::factor_rows` takes a band
/// by blocks: a fill's grid of 64 spans (about 4500 rows, half-bandwidth 200) and up.
const SHARED_WORK : Int64 = 0x800_0000L

///|
/// The normal equations' matrix: banded where the band is narrow against the size, else
/// dense.
struct Normal {
  storage : NormalStorage
}

///|
priv enum NormalStorage {
  Banded(Band)
  Dense(Array[Double], Int32)
  Blocks(BlockNormal)
}

///|
/// Choose banded or dense storage using the existing bandwidth threshold.
pub fn Normal::new(n : Int32, bw : Int32) -> Normal raise LinearSolveFailure {
  check_dimension(n)
  if bw < 0 || bw > MAX_COORDINATES {
    raise InvalidShape
  }
  {
    storage: if 4 * bw < n {
      Banded(Band::new(n, bw))
    } else {
      Dense(Array::make(n * n, 0.0), n)
    },
  }
}

///|
/// Coordinate owners, with shared coordinates represented by `None`.
pub fn Normal::blocks(
  owner : ArrayView[Int32?],
) -> Normal raise LinearSolveFailure {
  { storage: Blocks(BlockNormal::new(owner)), }
}

///|
/// Add `v` at `(r, s)` (callers add both halves of a symmetric matrix).
pub fn Normal::add(self : Normal, r : Int32, s : Int32, v : Double) -> Unit {
  match self.storage {
    Banded(b) => b.add(r, s, v)
    Dense(a, n) => if r >= 0 && r < n && s >= 0 && s < n { a[r * n + s] += v }
    Blocks(m) => m.add(r, s, v)
  }
}

///|
/// Solve using the retained representation and deterministic reduction order. (The matrix is
/// left as it is.)
pub fn Normal::solve(
  self : Normal,
  b : ArrayView[Double],
) -> Array[Double] raise LinearSolveFailure {
  match self.storage {
    Banded(m) => m.solve(b)
    Dense(a, n) => cholesky(a.copy(), b, n)
    Blocks(m) => m.solve(b)
  }
}

///|
/// Entries of a sparse matrix in the order of their row, then their column.
type Entries = @sorted_map.SortedMap[(Int32, Int32), Double]

///|
/// The normal equations of patches about a centre, solved by blocks: each patch's interior
/// unknowns (coordinates of control points only that patch holds, coupled to no other
/// patch's) form a banded block, eliminated exactly onto the shared unknowns (the spokes',
/// the centre's, and any a row couples across patches) by their Schur complement, which is
/// solved dense; the interiors then follow by back substitution. Entries are kept sparse
/// until the blocks are known (callers add both halves of the symmetric matrix), in ordered
/// maps: the eliminations sum them in their order, so a hashed map's order (another each run)
/// would make the fill differ in its last bits from one run to the next, and a design read
/// back another surface.
priv struct BlockNormal {
  /// Each coordinate's patch when only one patch holds its point, else `None`.
  owner : Array[Int32?]
  entries : Entries
  mut invalid_shape : Bool
}

///|
/// One patch's solved interior block `A_kk`: `g = A_kk⁻¹ b_k` and, for each shared column `j`
/// coupled to the patch, `z_j = A_kk⁻¹ A_k,j`.
priv struct SolvedPart {
  g : Array[Double]
  z : Array[(Int32, Array[Double])]
}

///|
fn BlockNormal::new(
  owner : ArrayView[Int32?],
) -> BlockNormal raise LinearSolveFailure {
  check_dimension(owner.length())
  if owner.any(o => o is Some(p) && (p < 0 || p >= MAX_COORDINATES)) {
    raise InvalidShape
  }
  {
    owner: owner.to_owned(),
    entries: @sorted_map.SortedMap([]),
    invalid_shape: false,
  }
}

///|
fn BlockNormal::add(
  self : BlockNormal,
  r : Int32,
  s : Int32,
  v : Double,
) -> Unit {
  let n = self.owner.length()
  if r < 0 || r >= n || s < 0 || s >= n {
    self.invalid_shape = true
    return
  }
  if v != 0.0 {
    accumulate(self.entries, (r, s), v)
  }
}

///|
/// `v` added to the entry at `key`, 0 where there is none yet.
fn accumulate(entries : Entries, key : (Int32, Int32), v : Double) -> Unit {
  entries[key] = entries.get(key).unwrap_or(0.0) + v
}

///|
fn BlockNormal::solve(
  self : BlockNormal,
  b : ArrayView[Double],
) -> Array[Double] raise LinearSolveFailure {
  let n = self.owner.length()
  if self.invalid_shape || b.length() != n {
    raise InvalidShape
  }
  // A coordinate coupled to another patch's interior is shared too.
  let owner = self.owner.copy()
  for key in self.entries.keys() {
    let (r, c) = key
    if self.owner[r] is Some(a) && self.owner[c] is Some(b) && a != b {
      owner[r] = None
      owner[c] = None
    }
  }
  let shared = []
  let mut patches = 0
  for x, o in owner {
    match o {
      None => shared.push(x)
      Some(p) => patches = patches.max(p + 1)
    }
  }
  let m = shared.length()
  if m > MAX_SHARED_UNKNOWNS {
    raise SharedLimit(given=m)
  }
  // Each coordinate's place among the shared, or in its patch's interior.
  let place = Array::make(n, 0)
  for i, x in shared {
    place[x] = i
  }
  let interior : Array[Array[Int32]] = Array::makei(patches, _ => [])
  for x, o in owner {
    if o is Some(p) {
      place[x] = interior[p].length()
      interior[p].push(x)
    }
  }
  // The shared block, and per patch its block, its coupling to the shared unknowns.
  let s_mat = Array::make(m * m, 0.0)
  let blocks : Array[Entries] = Array::makei(patches, _ => {
    @sorted_map.SortedMap([])
  })
  let couple : Array[Entries] = Array::makei(patches, _ => {
    @sorted_map.SortedMap([])
  })
  for key, v in self.entries {
    let (r, c) = key
    let pr = place[r]
    let pc = place[c]
    match (owner[r], owner[c]) {
      (None, None) => s_mat[pr * m + pc] += v
      (Some(p), Some(_)) => accumulate(blocks[p], (pr, pc), v)
      // Interior row, shared column (the transposed entry is its mirror).
      (Some(p), None) => accumulate(couple[p], (pr, pc), v)
      (None, Some(_)) => ()
    }
  }
  let rhs = shared.map(x => b[x])
  let solved_parts = Array::makei(patches, p => {
    eliminate_patch(interior[p], blocks[p], couple[p], b, s_mat, rhs, m)
  })
  let xs = if m > 0 { cholesky(s_mat, rhs, m) } else { [] }
  let x = Array::make(n, 0.0)
  for i, id in shared {
    x[id] = xs[i]
  }
  for p, part in solved_parts {
    for r, id in interior[p] {
      let mut v = part.g[r]
      for column in part.z {
        v -= column.1[r] * xs[column.0]
      }
      x[id] = v
    }
  }
  if x.any(v => !v.is_finite()) {
    raise BlocksNonFinite
  }
  x
}

///|
/// One patch's interior block solved, and eliminated from the shared unknowns' matrix `s_mat`
/// (`m × m`) and right-hand side `rhs`.
fn eliminate_patch(
  ids : Array[Int32],
  block : Entries,
  couple : Entries,
  b : ArrayView[Double],
  s_mat : Array[Double],
  rhs : Array[Double],
  m : Int32,
) -> SolvedPart raise LinearSolveFailure {
  let k = ids.length()
  if k == 0 {
    return { g: [], z: [], }
  }
  let mut bw = 0
  for key in block.keys() {
    bw = bw.max((key.0 - key.1).abs())
  }
  let band = Band::new(k, bw)
  for key, v in block {
    band.add(key.0, key.1, v)
  }
  let band = band.factor_rows()
  // g = A_kk⁻¹ b_k; per shared column j coupled to this patch, z_j = A_kk⁻¹ A_k,j.
  let g = band.substitute(ids.map(x => b[x]))
  let by_column : @sorted_map.SortedMap[Int32, Array[(Int32, Double)]] = @sorted_map.SortedMap([],
  )
  for key, v in couple {
    let (r, j) = key
    by_column.get_or_init(j, () => []).push((r, v))
  }
  let z = []
  for j, entries in by_column {
    let column = Array::make(k, 0.0)
    for entry in entries {
      column[entry.0] += entry.1
    }
    z.push((j, band.substitute(column)))
  }
  // S −= A_Bk·Z, rhs −= A_Bk·g, A_Bk the transpose of the coupling.
  for i, entries in by_column {
    let dot = (w : Array[Double]) => {
      // (Rust's float sum starts at -0)
      entries.fold(init=-0.0, (sum, entry) => sum + entry.1 * w[entry.0])
    }
    rhs[i] -= dot(g)
    for column in z {
      s_mat[i * m + column.0] -= dot(column.1)
    }
  }
  { g, z, }
}

///|
/// Solve the symmetric positive definite `a·x = b` (dense, `n × n`), `a` factored in place.
fn cholesky(
  a : Array[Double],
  b : ArrayView[Double],
  n : Int32,
) -> Array[Double] raise LinearSolveFailure {
  check_dimension(n)
  if a.length() != n * n || b.length() != n {
    raise InvalidShape
  }
  let b = b.to_owned()
  for c in 0..<n {
    let mut d = a[c * n + c]
    for k in 0..<c {
      let x = a[c * n + k]
      d -= x * x
    }
    if !(d > 0.0) || !d.is_finite() {
      raise PatchSingular
    }
    let d = @det.sqrt(d)
    a[c * n + c] = d
    for r in (c + 1)..<n {
      let mut v = a[r * n + c]
      for k in 0..<c {
        v -= a[r * n + k] * a[c * n + k]
      }
      a[r * n + c] = v / d
    }
  }
  for r in 0..<n {
    let mut v = b[r]
    for k in 0..<r {
      v -= a[r * n + k] * b[k]
    }
    b[r] = v / a[r * n + r]
  }
  for r = n - 1; r >= 0; r = r - 1 {
    let mut v = b[r]
    for k in (r + 1)..<n {
      v -= a[k * n + r] * b[k]
    }
    b[r] = v / a[r * n + r]
  }
  if b.any(x => !x.is_finite()) {
    raise PatchNonFinite
  }
  b
}
