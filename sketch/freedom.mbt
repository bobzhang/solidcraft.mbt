// Which unknowns the constraints fix. Points held square on by the points
// before them are settled one at a time; the rest by elimination. Ported from
// `pinned`, `accumulate`, `Nearby` and the slides of infinite lines in
// `crates/sketch/src/solver.rs`.

///|
/// The least eigenvalue of `JᵀJ` that fixes a point, and the least share of the
/// greatest.
const PIN_RANK : Double = 1.0e-8

///|
const PIN_CONDITION : Double = 1.0e-8

///|
/// The equations that read one of the sorted `vars`.
fn equations_reading(
  equations : Array[Equation],
  vars : Array[Int32],
) -> Array[Equation] {
  equations.filter(e => e.vars.any(v => index_in(vars, v) >= 0))
}

///|
/// Is each of `vars` fixed by equations whose other unknowns are fixed already?
/// `anchor` is the first unknown of a point taken as fixed, -1 for none. Only the
/// points and radii whose first unknown is a `candidate` are; when `verified`,
/// only by equations that hold: those stay where the seed put them.
fn State::pinned(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  anchor : Int32,
  candidate~ : (Int32) -> Bool = _ => true,
  verified~ : Bool = false,
) -> Array[Bool] {
  let nv = vars.length()
  let lay = self.lay
  // The points and radii, by the place of their first unknown.
  let done = Array::make(nv, false)
  if anchor >= 0 {
    let a = index_in(vars, anchor)
    if a >= 0 {
      done[a] = true
    }
  }
  let of_unit : Array[Array[Int32]] = Array::makei(nv, _ => [])
  let units = equations.mapi((ei, e) => {
    let us = []
    for v in e.vars {
      let u = index_in(vars, lay.unit(v))
      if u >= 0 && us.last() != Some(u) {
        us.push(u)
        of_unit[u].push(ei)
      }
    }
    us
  })
  let pending = units.map(us => us.filter(u => !done[u]).length())
  let ready = []
  for ei = equations.length() - 1; ei >= 0; ei = ei - 1 {
    if pending[ei] == 1 {
      ready.push(ei)
    }
  }
  let gram = Array::makei(nv, _ => [0.0, 0.0, 0.0])
  let bad = Array::make(nv, false)
  let rows = []
  let queue = []
  let out = Array::make(nv, false)
  for ;; {
    while ready.pop() is Some(ei) {
      if units[ei].iter().find_first(u => !done[u]) is Some(u) &&
        !bad[u] &&
        candidate(vars[u]) {
        if verified {
          rows.clear()
          self.block_residuals(equations[ei].block, rows)
          if !(max_abs(rows) < TOL) {
            bad[u] = true
            continue
          }
        }
        self.accumulate(equations[ei].block, vars[u], gram[u])
        queue.push(u)
      }
    }
    guard queue.pop() is Some(u) else { break }
    let w = lay.width(vars[u])
    if done[u] || bad[u] || !full_rank(gram[u], w) {
      continue
    }
    for k in u..<(u + w) {
      done[k] = true
      out[k] = true
    }
    for ei in of_unit[u] {
      if pending[ei] > 0 {
        pending[ei] -= 1
      }
      if pending[ei] == 1 {
        ready.push(ei)
      }
    }
  }
  out
}

///|
/// Add what a block says about the point (or radius) whose first unknown is
/// `first` to its `JᵀJ`: the upper triangle of a 2 by 2 matrix.
fn State::accumulate(
  self : State,
  b : Block,
  first : Int32,
  gram : Array[Double],
) -> Unit {
  if self.bspline_gradient(b) is Some(grad) {
    fn at(v : Int32) -> Double {
      match grad.iter().find_first(g => g.0 == v) {
        Some(g) => g.1
        None => 0.0
      }
    }

    let da = at(first)
    let db = if self.lay.width(first) == 2 { at(first + 1) } else { 0.0 }
    gram[0] += da * da
    gram[1] += da * db
    gram[2] += db * db
    return
  }
  let x = self.x
  let plus = []
  let minus = []
  fn slopes(v : Int32) -> Array[Double] {
    let x0 = x[v]
    let h = self.difference_step(b, v, x0)
    plus.clear()
    x[v] = x0 + h
    self.block_residuals(b, plus)
    minus.clear()
    x[v] = x0 - h
    self.block_residuals(b, minus)
    x[v] = x0
    plus.mapi((k, p) => (p - minus.get(k).unwrap_or(0.0)) / (2.0 * h))
  }

  let da = slopes(first)
  let db = if self.lay.width(first) == 2 { slopes(first + 1) } else { [] }
  for k, a in da {
    let b = db.get(k).unwrap_or(0.0)
    gram[0] += a * a
    gram[1] += a * b
    gram[2] += b * b
  }
}

///|
fn full_rank(gram : Array[Double], width : Int32) -> Bool {
  let (a, b, c) = (gram[0], gram[1], gram[2])
  let (min, max) = if width == 1 {
    (a, a)
  } else {
    let max = 0.5 * (a + c + (@det.powi(a - c, 2) + 4.0 * b * b).sqrt())
    (if max > 0.0 { (a * c - b * b) / max } else { 0.0 }, max)
  }
  @values.is_finite(min) &&
  @values.is_finite(max) &&
  min >= PIN_RANK &&
  min >= PIN_CONDITION * max
}

///|
/// How far a pose is stepped along its freedoms to see which are real.
const NEARBY_STEP : Double = 1.0e-4

///|
const NEARBY_ITERS : Int32 = 8

///|
/// A solved pose a short way along the freedoms, with what is fixed there.
priv struct NearPose {
  determined : Array[Bool]
  reduced : @linalg.Reduced
  x : Array[Double]
}

///|
/// A pose near `self` that solves the equations with the same rank. At a
/// distance's longest reach, for one, the first order takes for fixed what can
/// move; a pose beside it does not. `None` where there is no such pose, or no
/// need of one: nothing is fixed and it is not asked for `anyway`.
fn State::nearby(
  self : State,
  equations : Array[Equation],
  rest : Array[Int32],
  col : Array[Int32],
  j : @linalg.Mat,
  det : Array[Bool],
  rank : Int32,
  anyway : Bool,
) -> NearPose? {
  let m = rest.length()
  if m > MAX_REDUNDANCY_VARS || rank >= m || !(anyway || det.contains(true)) {
    return None
  }
  let (dir, _) = @linalg.null_mix(j, 1.0e-7, k => {
    let t = (k.to_double() + 1.0) * 0.618033988749895
    1.0 + 0.5 * (t - t.trunc())
  })
  let peak = max_abs(dir)
  if !(peak > 0.0) {
    return None
  }
  let step = NEARBY_STEP * self.size_of(rest) / peak
  let y = self.x.copy()
  for i, v in rest {
    y[v] += step * dir[i]
  }
  let there = self.at(y)
  for _ in 0..<NEARBY_ITERS {
    let (r, jy, _) = there.local_system(equations, col, m)
    if !r.all(@values.is_finite) {
      return None
    }
    if max_abs(r) < TOL {
      let reduced = @linalg.Reduced::of(jy, 1.0e-7)
      let (determined, near_rank) = reduced.determined()
      if near_rank != rank {
        return None
      }
      return Some({ determined, reduced, x: y, })
    }
    let g = Array::make(m, 0.0)
    let a = normal_equations(jy, r, m, g)
    let mut diag = 0.0
    for c in 0..<m {
      diag = fmax(diag, a.get(c, c))
    }
    for c in 0..<m {
      a.add_at(c, c, 1.0e-12 * fmax(diag, 1.0e-12))
    }
    guard @linalg.solve(a, g.map(v => -v)) is Some(d) else { return None }
    for i, v in rest {
      y[v] += d[i]
    }
  }
  None
}

///|
/// The defining points of infinite lines nothing else uses, each with its line;
/// none of the points `left_out` of the solve, which move with their group.
fn slide_candidates(
  sk : Sketch,
  lay : Layout,
  left_out : Array[Bool],
) -> Array[(Int32, Int32)] {
  let uses = Array::make(sk.points.length(), 0)
  for c in sk.curves {
    for p in c.kind.point_ids() {
      if p >= 0 && p < uses.length() {
        uses[p] += 1
      }
    }
  }
  let out = []
  for l, curve in sk.curves {
    guard curve is { kind: Line(a~, b~), infinite: true, .. } && a != b else {
      continue
    }
    for p in [a, b] {
      if lay.var_of(p) >= 0 && !left_out[p] && uses[p] == 1 {
        out.push((p, l))
      }
    }
  }
  out
}

///|
/// Does moving the points with these pairs of columns by `d` change no row?
fn slide_moves_no_row(
  j : @linalg.Mat,
  points : Array[(Int32, Int32)],
  d : @values.Vec2,
) -> Bool {
  for r in 0..<j.rows {
    let mut value = 0.0
    let mut size = 0.0
    for p in points {
      let (cx, cy) = p
      let (x, y) = (j.get(r, cx), j.get(r, cy))
      value += @values.vec2(x, y).dot(d)
      size += x.abs() + y.abs()
    }
    if !(value.abs() <= 1.0e-7 * (1.0 + size)) {
      return false
    }
  }
  true
}

///|
/// Is the weighted sum of columns the same in every pose the rows allow?
fn functional_fixed(
  reduced : @linalg.Reduced,
  terms : Array[(Int32, Double)],
) -> Bool {
  reduced
  .null_on(terms.map(t => t.0))
  .all(v => {
    let mut value = 0.0
    let mut size = 0.0
    for i, x in v {
      value += x * terms[i].1
      size += x.abs()
    }
    value.abs() <= 1.0e-7 * (1.0 + size)
  })
}

///|
/// What the analysis of one component settled.
priv struct Component {
  equations : Array[Equation]
  /// Every unknown of the component, and the ones elimination was left with.
  vars : Array[Int32]
  rest : Array[Int32]
  col : Array[Int32]
  j : @linalg.Mat
  reduced : @linalg.Reduced
  rest_det : Array[Bool]
  rest_rank : Int32
  /// The first unknown of the point taken as fixed in a component that reads
  /// nothing fixed, or -1.
  anchor : Int32
  near : NearPose?
}

///|
/// Judge the defining points of infinite lines in a component: into `slides`,
/// which slide along their line moving nothing; into `offset_fixed`, at which
/// the line's offset is fixed all the same. `at` is the component's pose and
/// `here` its candidates: a point, its line and its first unknown.
fn State::judge_slides(
  self : State,
  c : Component,
  here : Array[(Int32, Int32, Int32)],
  slides : Array[Bool],
  offset_fixed : Array[Bool],
) -> Unit {
  let base = self.x
  let m = c.rest.length()
  fn in_rest(v : Int32) -> Int32 {
    c.col[v]
  }

  let near = match c.near {
    Some(_) => c.near
    None =>
      self.nearby(
        c.equations,
        c.rest,
        c.col,
        c.j,
        c.rest_det,
        c.rest_rank,
        true,
      )
  }
  let poses : Array[(@linalg.Mat, State)] = [(c.j, self)]
  if near is Some(n) {
    let there = self.at(n.x.copy())
    poses.push((there.local_system(c.equations, c.col, m).1, there))
  }
  let mut scale = 0.0
  for v in c.vars {
    scale = fmax(scale, base[v].abs())
  }
  let here_residuals = self.evaluate(c.equations).0
  fn slides_at(moved : Array[Int32], l : Int32) -> Bool {
    let cols = []
    for w in moved {
      let (cx, cy) = (in_rest(w), in_rest(w + 1))
      if cx < 0 || cy < 0 {
        return false
      }
      cols.push((cx, cy))
    }
    let mut read = false
    for p in cols {
      for r in 0..<c.j.rows {
        if c.j.get(r, p.0) != 0.0 || c.j.get(r, p.1) != 0.0 {
          read = true
        }
      }
    }
    if read && near is None {
      return false
    }
    for pose in poses {
      let (a, b) = pose.1.line(l)
      match (b - a).normalized() {
        Some(d) => if !slide_moves_no_row(pose.0, cols, d) { return false }
        None => return false
      }
    }
    if !read {
      return true
    }
    // Not to the first order alone: moved half the line's length, too.
    let (a, b) = self.line(l)
    guard (b - a).normalized() is Some(d) else { return false }
    let along = d.scale(0.5 * a.dist(b))
    let there = self.at(base.copy())
    for w in moved {
      there.set_point(w, @values.vec2(base[w], base[w + 1]) + along)
    }
    let there_residuals = there.evaluate(c.equations).0
    if there_residuals.length() != here_residuals.length() {
      return false
    }
    for i, r1 in there_residuals {
      if !((r1 - here_residuals[i]).abs() <= 1.0e-9 * (1.0 + scale)) {
        return false
      }
    }
    true
  }

  for candidate in here {
    let (p, l, v) = candidate
    slides[p] = if c.anchor == v {
      // The anchor cannot move in its own frame: all the others do, back.
      let others = c.vars.filter(w => {
        self.lay.is_point(w) && w % 2 == 0 && w != v
      })
      let points = c.vars.filter(w => self.lay.is_point(w)).length()
      (others.length() + 1) * 2 == points && slides_at(others, l)
    } else {
      slides_at([v], l)
    }
    if c.anchor >= 0 {
      continue
    }
    let (a, b) = self.line(l)
    guard (b - a).normalized() is Some(d) else { continue }
    let terms = []
    if in_rest(v) >= 0 {
      terms.push((in_rest(v), -d.y))
    }
    if in_rest(v + 1) >= 0 {
      terms.push((in_rest(v + 1), d.x))
    }
    offset_fixed[p] = functional_fixed(c.reduced, terms) &&
      (match near {
        Some(n) => functional_fixed(n.reduced, terms)
        None => true
      })
  }
}
