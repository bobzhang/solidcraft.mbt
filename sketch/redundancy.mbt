// Constraints that say only what the ones before them say. Ported from
// `crates/sketch/src/redundancy.rs`.

///|
/// A row whose part outside the rows before it is at most this share of it
/// depends on them.
const DEPENDENT : Double = 1.0e-6

///|
/// The most unknowns in a component the redundancy analysis looks at.
const MAX_REDUNDANCY_VARS : Int32 = 400

///|
fn dot(a : Array[Double], b : Array[Double]) -> Double {
  let mut sum = 0.0
  for i, x in a {
    sum += x * b[i]
  }
  sum
}

///|
/// Which equations add no rank to the ones before them, at `self`; and for the
/// equation `support`, when it is one of those, the ones that imply it.
fn State::dependent_blocks(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  support : Int32,
) -> (Array[Bool], Array[Int32]) {
  let col = Array::make(self.lay.n, -1)
  columns(col, vars, vars)
  let (_, j, owner) = self.local_system(equations, col, vars.length())
  classify_rows(j, owner, equations.length(), support)
}

///|
fn classify_rows(
  j : @linalg.Mat,
  owner : Array[Int32],
  block_count : Int32,
  support : Int32,
) -> (Array[Bool], Array[Int32]) {
  let n = j.cols
  let directions : Array[Array[Double]] = []
  let basis : Array[(Array[Double], Int32)] = []
  let has_rows = Array::make(block_count, false)
  let adds_rank = Array::make(block_count, false)
  let target_rows = []
  for k, b in owner {
    let v = Array::makei(n, c => j.get(k, c))
    let norm = dot(v, v).sqrt()
    let w = v.copy()
    if @values.is_finite(norm) && norm > 0.0 {
      // Twice, for what rounding leaves the first time.
      for _ in 0..<2 {
        for q in directions {
          let d = dot(q, w)
          if d != 0.0 {
            for i, qi in q {
              w[i] -= d * qi
            }
          }
        }
      }
    }
    let left = dot(w, w).sqrt()
    has_rows[b] = true
    if @values.is_finite(norm) &&
      @values.is_finite(left) &&
      norm > 0.0 &&
      left > DEPENDENT * norm {
      directions.push(w.map(x => x / left))
      if support >= 0 {
        basis.push((v, b))
      }
      adds_rank[b] = true
    } else if b == support {
      target_rows.push(v)
    }
  }
  let dependent = has_rows.mapi((i, h) => h && !adds_rank[i])
  let by = []
  if support >= 0 &&
    support < block_count &&
    dependent[support] &&
    !basis.is_empty() {
    let m = basis.length()
    let g = @linalg.Mat::zeros(m, m)
    for r in 0..<m {
      for c in 0..<m {
        g.set(r, c, dot(basis[r].0, basis[c].0))
      }
    }
    for v in target_rows {
      guard @linalg.solve(g, basis.map(b => dot(b.0, v))) is Some(a) else {
        continue
      }
      let mut big = 0.0
      for x in a {
        big = fmax(big, x.abs())
      }
      for i, ak in a {
        let b = basis[i].1
        if ak.abs() > 1.0e-6 * big && !by.contains(b) {
          by.push(b)
        }
      }
    }
    by.sort()
  }
  (dependent, by)
}

///|
/// How far a constraint is from holding on the sketch as it stands (mm); `None`
/// for a reference dimension or an unknown index.
pub fn Sketch::constraint_residual(self : Sketch, ci : Int32) -> Double? {
  match self.constraints.get(ci) {
    Some(c) if !c.driven => Some(self.kind_residual(c.kind))
    _ => None
  }
}

///|
/// How far `k` would be from holding on the sketch as it stands (mm).
pub fn Sketch::kind_residual(self : Sketch, k : ConstraintKind) -> Double {
  let state = self.at_rest()
  let r = []
  if touch_point(self, k, points_on_curves(self), Ref(None)) is Some(p) {
    state.block_residuals(TangentAt(-1, k, p), r)
  }
  state.residuals(k, r)
  max_abs(r)
}

///|
/// The constraints that together already say what constraint `ci` says, in
/// order; none when it removes a freedom of its own.
pub fn Sketch::determined_by(self : Sketch, ci : Int32) -> Array[Int32] {
  let lay = layout(self, Hold::none())
  let s : State = { sk: self, lay, x: initial_x(self, lay), }
  let (equations, constant) = build_equations(self, lay, points_on_curves(self))
  let (equations, _, _) = carry(self, lay, equations, constant)
  let mut target = -1
  for i, e in equations {
    if e.block.constraint() == Some(ci) {
      target = i
      break
    }
  }
  if target < 0 || equations[target].vars.is_empty() {
    return []
  }
  let parent = join_unknowns(equations, lay.n)
  let root = @union_find.find(parent, equations[target].vars[0])
  let vars = []
  for v in 0..<lay.n {
    if @union_find.find(parent, v) == root {
      vars.push(v)
    }
  }
  if vars.length() > MAX_REDUNDANCY_VARS {
    return []
  }
  let sub = []
  for i, e in equations {
    if i != target &&
      !e.vars.is_empty() &&
      @union_find.find(parent, e.vars[0]) == root {
      sub.push(e)
    }
  }
  sub.push(equations[target])
  let pose = s.lifted().unwrap_or(s)
  let (_, by) = pose.dependent_blocks(sub, vars, sub.length() - 1)
  let out = []
  for k in by {
    if sub[k].block.constraint() is Some(c) {
      out.push(c)
    }
  }
  out.sort()
  out.dedup()
  out
}
