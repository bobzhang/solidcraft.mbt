// Levenberg–Marquardt over the equations of one component. Ported from
// `lm_compute`, `SparseSystem` and `polish` in `crates/sketch/src/solver.rs`,
// without the memo of earlier runs.

///|
const MAX_ITERS : Int32 = 500

///|
/// Components of at least this many unknowns solve with the sparse
/// factorisation.
const SPARSE_MIN_VARS : Int32 = 64

///|
/// Unknowns in one connected component; a larger one is reported as failed.
pub const MAX_COMPONENT_VARS : Int32 = 4000

///|
/// A solve that only asks whether it succeeds gives up when over this many
/// iterations the sum of squares fell by at most `STALL_DECREASE` of itself with
/// a residual still above `STALL_RESIDUAL`.
const STALL_ITERS : Int32 = 20

///|
const STALL_DECREASE : Double = 1.0e-5

///|
const STALL_RESIDUAL : Double = 1.0e-4

///|
/// A point held on a curve follows the curve rather than the curve it.
const SLIDE_WEIGHT : Double = 0.01

///|
/// A mirror axis stays put when the geometry it mirrors is edited.
const MIRROR_AXIS_WEIGHT : Double = 1.0e8

///|
/// The normal equations kept sparse, with where each block adds to them.
priv struct SparseSystem {
  pattern : @linalg.Pattern
  normal : @linalg.Normal
  slots : @linalg.Slots
  blocks : Array[BlockColumns]
}

///|
priv struct BlockColumns {
  /// The unknowns with a column.
  vars : Array[Int32]
  cols : Array[Int32]
  /// The slot of each pair of columns, -1 for none.
  pairs : Array[Int32]
}

///|
fn SparseSystem::new(
  equations : Array[Equation],
  col : Array[Int32],
  n : Int32,
) -> SparseSystem {
  let blocks = equations.map(e => {
    let vars = e.vars.filter(v => col[v] >= 0 && col[v] < n)
    { vars, cols: vars.map(v => col[v]), pairs: [], }
  })
  let groups = blocks.map(b => b.cols)
  let pattern = @linalg.Pattern::new(n, groups)
  let normal = @linalg.Normal::new(n, groups)
  let slots = pattern.bind(normal)
  for b in blocks {
    for ci in b.cols {
      for cj in b.cols {
        b.pairs.push(normal.slot(ci, cj).unwrap_or(-1))
      }
    }
  }
  { pattern, normal, slots, blocks, }
}

///|
/// Fill the normal equations at `s` for the residuals `r`, and `g` with the
/// gradient. False when an entry had no place.
fn SparseSystem::fill(
  self : SparseSystem,
  s : State,
  equations : Array[Equation],
  r : Array[Double],
  g : Array[Double],
) -> Bool {
  self.normal.clear()
  let vals = self.normal.vals
  let plus = []
  let minus = []
  let jac : Array[Double] = []
  let mut row = 0
  let mut whole = true
  for at, e in equations {
    let columns = self.blocks[at]
    let m = columns.vars.length()
    jac.clear()
    let rows = s.differentiate(e.block, columns.vars, plus, minus, (k, i, d) => {
      while jac.length() < (k + 1) * m {
        jac.push(0.0)
      }
      jac[k * m + i] = d
    })
    for k in 0..<rows {
      let ri = r[row + k]
      for i in 0..<m {
        let di = jac[k * m + i]
        if di == 0.0 {
          continue
        }
        g[columns.cols[i]] += di * ri
        for j in 0..<m {
          let dj = jac[k * m + j]
          if dj == 0.0 {
            continue
          }
          let slot = columns.pairs[i * m + j]
          if slot >= 0 {
            vals[slot] += di * dj
          } else {
            whole = false
          }
        }
      }
    }
    row += rows
  }
  whole
}

///|
/// Solve for a step: `carried`, times `lambda`, is added to the matrix, and
/// `shift` to its diagonal. The matrix is afterwards what it was. `None` when the
/// factorisation cannot be trusted or an entry has no place.
fn SparseSystem::solve(
  self : SparseSystem,
  carried : Array[(Int32, Int32, Double)],
  lambda : Double,
  shift : Array[Double],
  rhs : Array[Double],
) -> Array[Double]? {
  let vals = self.normal.vals
  let slots = []
  for entry in carried {
    guard self.normal.slot(entry.0, entry.1) is Some(slot) else { return None }
    slots.push(slot)
  }
  let saved = slots.map(slot => vals[slot])
  for i, slot in slots {
    vals[slot] += lambda * carried[i].2
  }
  let step = self.pattern.solve_bound(
    self.normal,
    self.slots,
    shift,
    rhs,
    stop=cancelled,
  )
  for i, slot in slots {
    vals[slot] = saved[i]
  }
  step
}

///|
/// `JᵀJ`, with `g` filled with `Jᵀr`.
fn normal_equations(
  j : @linalg.Mat,
  r : Array[Double],
  n : Int32,
  g : Array[Double],
) -> @linalg.Mat {
  let a = @linalg.Mat::zeros(n, n)
  let nz : Array[(Int32, Double)] = []
  for row in 0..<j.rows {
    nz.clear()
    for c in 0..<n {
      let d = j.get(row, c)
      if d != 0.0 {
        nz.push((c, d))
      }
    }
    for entry in nz {
      let (li, di) = entry
      g[li] += di * r[row]
      for other in nz {
        let (lk, dk) = other
        a.add_at(li, lk, di * dk)
      }
    }
  }
  a
}

///|
/// What evaluating the residuals once costs.
fn State::residual_work(self : State, equations : Array[Equation]) -> Int64 {
  let mut work = if self.lay.n < 1 { 1L } else { self.lay.n.to_int64() }
  for e in equations {
    let n = e.vars.length()
    work += if n < 1 { 1L } else { n.to_int64() }
  }
  work
}

///|
/// The unknowns given to `minimise` so far, and its runs, for tests.
let lm_vars : Ref[Int32] = Ref(0)

///|
let lm_runs : Ref[Int32] = Ref(0)

///|
/// The unknowns each iteration of `minimise` worked on, summed, for tests.
let lm_work : Ref[Int64] = Ref(0L)

///|
/// Solve the equations for `vars`, moving them in `s.x`; the iterations taken
/// and the largest residual left. `col` numbers `vars`. It stops where it is
/// once `work` runs out.
fn State::minimise(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  col : Array[Int32],
  max_iters~ : Int32 = MAX_ITERS,
  give_up~ : Bool = false,
  tol~ : Double = TOL,
  work? : Budget,
) -> (Int32, Double) {
  let n = vars.length()
  let x = self.x
  let evaluation = if work is Some(_) {
    self.residual_work(equations)
  } else {
    0L
  }
  if work is Some(w) && !w.try_charge(evaluation) {
    return (0, @double.infinity)
  }
  lm_vars.val += n
  lm_runs.val += 1
  let sparse = if n >= SPARSE_MIN_VARS {
    Some(SparseSystem::new(equations, col, n))
  } else {
    None
  }
  let weight = vars.map(v => {
    if self.lay.heavy[v] {
      MIRROR_AXIS_WEIGHT
    } else if self.lay.slide[v] {
      SLIDE_WEIGHT
    } else {
      1.0
    }
  })
  let mut lambda = 1.0e-3
  let mut r = self.evaluate(equations).0
  let mut f = norm2(r)
  let costs = []
  for it in 0..<max_iters {
    let worst = max_abs(r)
    if cancelled() || worst < tol {
      return (it, worst)
    }
    if give_up {
      if it >= STALL_ITERS {
        let earlier = costs[it - STALL_ITERS]
        if worst > STALL_RESIDUAL && earlier - f <= STALL_DECREASE * earlier {
          return (it, worst)
        }
      }
      costs.push(f)
    }
    if work is Some(w) {
      let n = n.to_int64()
      let rows = r.length().to_int64()
      if !w.try_charge(n * n * rows + evaluation * (2L * n + 1L)) {
        return (it, worst)
      }
    }
    lm_work.val += n.to_int64()
    let g = Array::make(n, 0.0)
    let mut dense : @linalg.Mat? = None
    match sparse {
      Some(system) if system.fill(self, equations, r, g) => ()
      _ => {
        g.fill(0.0)
        let j = self.local_system(equations, col, n).1
        dense = Some(normal_equations(j, r, n, g))
      }
    }
    // Group members left out of the solve weigh on their axis as they did in it.
    let carried = self.damping(equations, col, n)
    let rhs = g.map(v => -v)
    let mut improved = false
    for _ in 0..<30 {
      if work is Some(w) {
        let n = n.to_int64()
        if !w.try_charge(n * n * n + evaluation) {
          return (it, max_abs(r))
        }
      }
      let shift = weight.map(w => lambda * w + 1.0e-12)
      // A member in the solve took `1/(1 + λ)` of its axis' move in a step and
      // left the rest to its rows.
      let carried_lambda = lambda / (1.0 + lambda)
      fn damped(a : @linalg.Mat) {
        let m = a.copy()
        for i, s in shift {
          m.add_at(i, i, s)
        }
        for entry in carried {
          m.add_at(entry.0, entry.1, carried_lambda * entry.2)
        }
        @linalg.solve(m, rhs, stop=cancelled)
      }

      let step = match (dense, sparse) {
        (Some(a), _) => damped(a)
        (None, Some(system)) =>
          match system.solve(carried, carried_lambda, shift, rhs) {
            Some(step) => Some(step)
            None =>
              if cancelled() {
                None
              } else {
                damped(system.normal.dense())
              }
          }
        (None, None) => None
      }
      if cancelled() {
        return (it, max_abs(r))
      }
      guard step is Some(step) else {
        lambda *= 10.0
        continue
      }
      let saved = vars.map(v => x[v])
      for i, v in vars {
        x[v] += step[i]
      }
      let trial = self.evaluate(equations).0
      let ft = norm2(trial)
      if @values.is_finite(ft) && ft < f {
        r = trial
        f = ft
        lambda = fmax(lambda / 3.0, 1.0e-12)
        improved = true
        break
      }
      for i, v in vars {
        x[v] = saved[i]
      }
      lambda *= 4.0
      if lambda > 1.0e12 {
        break
      }
    }
    if !improved {
      return (it, max_abs(r))
    }
  }
  (max_iters, max_abs(r))
}

///|
const POLISH_ITERS : Int32 = 3

///|
/// The residual rounding leaves, by the size of the coordinates.
const POLISH_RESOLUTION : Double = 1.4210854715202004e-14

///|
/// A few more steps on a solved component, down to what rounding leaves.
fn State::polish(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  col : Array[Int32],
  residual : Double,
  budget : Budget,
) -> Double {
  let tol = self.size_of(vars) * POLISH_RESOLUTION
  if !(residual >= tol) {
    return residual
  }
  // The unknowns are counted once, at the solve this finishes.
  let counted = (lm_vars.val, lm_runs.val)
  let work = budget.meter()
  let (_, r) = self.minimise(
    equations,
    vars,
    col,
    max_iters=POLISH_ITERS,
    tol~,
    work?,
  )
  if work is Some(meter) {
    budget.charge_numeric(meter.spent())
  }
  lm_vars.val = counted.0
  lm_runs.val = counted.1
  r
}

///|
/// The largest coordinate or radius of `vars`, at least 1.
fn State::size_of(self : State, vars : Array[Int32]) -> Double {
  let mut size = 1.0
  for v in vars {
    size = fmax(size, self.x[v].abs())
  }
  size
}
