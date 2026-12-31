// Cursor motion that stays on the constraints: it steps only along what the constraints leave
// free, then corrects back onto them. How far the pointer is never competes with the residuals.
// Ported from `crates/sketch/src/cursor.rs`.

///|
const CURSOR_VARS : Int32 = 400

///|
const CURSOR_STEPS : Int32 = 96

///|
const CORRECTION_ITERS : Int32 = 16

///|
const ALL_CORRECTION_ITERS : Int32 = 256

///|
/// The pivots of the null space, with the Jacobian's rows and columns scaled to 1. Constraints
/// that repeat others depend on them only at an exact solution: a smaller number would count
/// what a corrected shape leaves of them as rank, and find no freedom.
const NULL_SPACE_TOL : Double = 1.0e-7

///|
/// Move the point `point` toward `target` as far as the constraints leave it free. `max_step`
/// bounds one step of all the unknowns, before it is corrected; `valid(before, after)` can refuse
/// a corrected shape. Only shapes that hold every constraint and bring the point nearer are kept.
/// False, with the sketch as it was, where it isn't solved, holds no numbers to work with, or has
/// too many unknowns joined to the point. True can also be a shape on the way, where the steps or
/// the `budget` ran out.
pub fn Sketch::move_point_towards(
  self : Sketch,
  point : Int32,
  target : @values.Vec2,
  max_step : Double,
  valid : (Sketch, Sketch) -> Bool,
  budget? : Budget,
) -> Bool {
  self.move_cursor_towards(
    [(point, @values.vec2_x)],
    target,
    max_step,
    budget,
    valid,
  )
}

///|
/// Move a place on the line `line` toward the pointer, as `move_point_towards` does. `grab.x`:
/// its part of the way along the line; `grab.y`: how far it is beside it, to the left, by the
/// line's length. The line may turn, and the place beside it turns with it.
pub fn Sketch::move_line_towards(
  self : Sketch,
  line : Int32,
  grab : @values.Vec2,
  target : @values.Vec2,
  max_step : Double,
  valid : (Sketch, Sketch) -> Bool,
  budget? : Budget,
) -> Bool {
  guard grab.is_finite() &&
    self.curves.get(line) is Some({ kind: Line(a~, b~), .. }) &&
    self.points.get(a) is Some(pa) &&
    self.points.get(b) is Some(pb) else {
    return false
  }
  let d = pb.pos - pa.pos
  if !(d.dot(d) > 1.0e-18 && in_range(pa.pos + weighted(d, grab))) {
    return false
  }
  self.move_cursor_towards(
    [(a, @values.vec2(1.0 - grab.x, -grab.y)), (b, grab)],
    target,
    max_step,
    budget,
    valid,
  )
}

///|
fn affords(budget : Budget?, work : Int64) -> Bool {
  match budget {
    Some(b) => b.try_charge(work)
    None => true
  }
}

///|
/// The weights of `points` add up to (1, 0): moving the points moves the place with them.
fn Sketch::move_cursor_towards(
  self : Sketch,
  points : Array[(Int32, @values.Vec2)],
  target : @values.Vec2,
  max_step : Double,
  budget : Budget?,
  valid : (Sketch, Sketch) -> Bool,
) -> Bool {
  let setup = @cmp.maximum(
    1,
    self.points.length() + self.curves.length() + self.constraints.length(),
  ).to_int64()
  if !affords(budget, setup) {
    return false
  }
  if !in_range(target) ||
    !@values.is_finite(max_step) ||
    max_step <= 0.0 ||
    !self.all_in_range() {
    return false
  }
  let problem = self.copy()
  let lay = layout(problem, Hold::none())
  let active = []
  for entry in points {
    let (p, w) = entry
    if (w.x != 0.0 || w.y != 0.0) && lay.var_of(p) >= 0 {
      active.push((lay.var_of(p), w))
    }
  }
  guard active.get(0) is Some((px, _)) else { return false }
  let (equations, _) = build_equations(problem, lay, points_on_curves(problem))
  let parent = join_unknowns(equations, lay.n)
  for entry in active {
    @union_find.union(parent, px, entry.0)
    @union_find.union(parent, px, entry.0 + 1)
  }
  let root = @union_find.find(parent, px)
  let vars = []
  for v in 0..<lay.n {
    if @union_find.find(parent, v) == root {
      vars.push(v)
    }
  }
  if vars.length() > CURSOR_VARS {
    return false
  }
  let col = Array::make(lay.n, -1)
  columns(col, vars, vars)
  let near = equations.filter(e => e.vars.any(v => col[v] >= 0))
  let mut state : State = { sk: problem, lay, x: initial_x(problem, lay), }
  // Both looks at every equation, before and after, are set aside at once: a search that runs
  // out can then keep its best shape.
  if !affords(budget, state.residual_work(equations) * 2L) {
    return false
  }
  let initial = max_abs(state.evaluate(equations).0)
  if initial >= ACCEPT {
    return false
  }
  let axes = active.map(entry => (col[entry.0], entry.1))
  fn position(s : State) -> @values.Vec2 {
    // From the first point on, so that a small line far from the origin loses nothing.
    let base = s.p(points[0].0)
    let mut at = base
    for entry in points {
      at = at + weighted(s.p(entry.0) - base, entry.1)
    }
    at
  }

  let mut best = problem.copy()
  let mut spent = 0
  // The held solves of a drag accept up to `ACCEPT`: such a shape is corrected first. Where a
  // sketch lets no solve come nearer than that, what the search tries is accepted there too.
  let mut trial_tol = TOL
  if initial >= TOL {
    let (its, residual) = state.minimise(
      near,
      vars,
      col,
      max_iters=CORRECTION_ITERS,
      work?=budget,
    )
    spent += @cmp.maximum(its, 1)
    if !(residual < ACCEPT) {
      return false
    }
    if residual >= TOL {
      trial_tol = ACCEPT
    }
    best.place(state)
    if !best.all_in_range() || !valid(problem, best) {
      return false
    }
  }
  let mut gain = 1.0
  for _ in 0..<CURSOR_STEPS {
    let at = position(state)
    let error = target - at
    if error.len() < 1.0e-7 || spent >= ALL_CORRECTION_ITERS {
      break
    }
    let n = vars.length()
    if !affords(budget, state.residual_work(near) * (2 * n + 1).to_int64()) {
      break
    }
    let j = state.local_system(near, col, n).1
    guard free_directions(j, budget) is Some(z) && !z.is_empty() else { break }
    let direction = target_step(z, axes, error)
    let norm = length_of(direction)
    // Along a curved way the step can come out ever so small though there is room left.
    let scale = if norm > 0.0 { fmin(gain, max_step / norm) } else { gain }
    let directions = [(direction.map(v => v * scale), false)]
    // At the far side of a circle the way to the pointer has no slope: then both ways along
    // what is free are tried.
    let probes = z.map(v => (v, cursor_direction(v, axes).len()))
    probes.sort_by((p, q) => q.1.compare(p.1))
    for i in 0..<@cmp.minimum(2, probes.length()) {
      let v = probes[i].0
      directions.push((v.map(x => x * max_step), true))
      directions.push((v.map(x => -x * max_step), true))
    }
    let old_cost = error.dot(error)
    let mut accepted = None
    search~: for entry in directions {
      let (direction, probe) = entry
      if length_of(direction) < 1.0e-12 {
        continue search~
      }
      let mut alpha = 1.0
      for _ in 0..<(if probe { 1 } else { 8 }) {
        if spent >= ALL_CORRECTION_ITERS {
          break search~
        }
        let trial = state.at(state.x.copy())
        for i, v in vars {
          trial.x[v] += alpha * direction[i]
        }
        let (its, residual) = trial.minimise(
          near,
          vars,
          col,
          max_iters=@cmp.minimum(CORRECTION_ITERS, ALL_CORRECTION_ITERS - spent),
          work?=budget,
        )
        spent += @cmp.maximum(its, 1)
        let used = alpha
        alpha *= 0.5
        if !(residual < trial_tol) {
          if budget is Some(b) && b.exhausted() {
            break search~
          }
          continue
        }
        let next = position(trial)
        let cost = (target - next).dot(target - next)
        // The place itself has to move: correcting moves it by rounding also along a freedom
        // that can't reach it, and such steps would carry the rest of the sketch away.
        if !@values.is_finite(cost) ||
          cost >= old_cost - 1.0e-14 * fmax(old_cost, 1.0) ||
          next.dist(at) < trial_tol {
          continue
        }
        if !affords(budget, setup * 4L) {
          break search~
        }
        let candidate = best.copy()
        candidate.place(trial)
        if !candidate.all_in_range() || !valid(best, candidate) {
          continue
        }
        let reach = (if probe { 1.0 } else { scale }) * used * 1.5
        accepted = Some((trial, candidate, fmin(fmax(reach, 1.0e-8), 1.0e8)))
        break search~
      }
    }
    guard accepted is Some((next, candidate, next_gain)) else { break }
    state = next
    best = candidate
    gain = next_gain
  }
  // Every equation, also those that hold nothing of what moved.
  let last : State = { sk: best, lay, x: state.x, }
  if max_abs(last.evaluate(equations).0) >= ACCEPT {
    return false
  }
  best.refresh_driven_dimensions()
  self.become(best)
  true
}

///|
fn length_of(v : Array[Double]) -> Double {
  norm2(v).sqrt()
}

///|
fn Sketch::all_in_range(self : Sketch) -> Bool {
  self.points.all(p => in_range(p.pos)) &&
  self.curves.all(c => {
    match c.kind {
      Circle(r~, ..) | Ellipse(r~, ..) => radius_in_range(r)
      _ => true
    }
  })
}

///|
/// Directions of length 1, square to each other, that `j` leaves free. `None` where the budget
/// ran out.
fn free_directions(j : @linalg.Mat, budget : Budget?) -> Array[Array[Double]]? {
  let (rows, cols) = (j.rows, j.cols)
  let least = @cmp.minimum(rows, cols)
  if !affords(budget, rows.to_int64() * cols.to_int64() * least.to_int64()) {
    return None
  }
  // The columns are scaled first: a line of nearly no length makes entries so large that the
  // others of their rows would pass for nothing.
  let back = Array::makei(cols, c => {
    let mut m = 0.0
    for r in 0..<rows {
      m = fmax(m, j.get(r, c).abs())
    }
    1.0 / fmax(m, 1.0)
  })
  let a = @linalg.Mat::zeros(rows, cols)
  for r in 0..<rows {
    let mut scale = 0.0
    for c in 0..<cols {
      scale = fmax(scale, j.get(r, c).abs() * back[c])
    }
    if scale > 0.0 {
      for c in 0..<cols {
        a.set(r, c, j.get(r, c) * back[c] / scale)
      }
    }
  }
  guard @linalg.rref(a, NULL_SPACE_TOL) is Some(pivots) else { return None }
  let free = @cmp.maximum(0, cols - pivots.length()).to_int64()
  if !affords(budget, cols.to_int64() * free * free) {
    return None
  }
  let bound = Array::make(cols, false)
  for p in pivots {
    bound[p] = true
  }
  let z : Array[Array[Double]] = []
  for f in 0..<cols {
    if bound[f] {
      continue
    }
    let v = Array::make(cols, 0.0)
    v[f] = 1.0
    for row, pivot in pivots {
      v[pivot] = -a.get(row, f)
    }
    for i, s in back {
      v[i] *= s
    }
    for _ in 0..<2 {
      for q in z {
        let mut d = 0.0
        for i, x in v {
          d += x * q[i]
        }
        for i, x in q {
          v[i] -= d * x
        }
      }
    }
    let norm = length_of(v)
    if @values.is_finite(norm) && norm > 1.0e-10 {
      z.push(v.map(x => x / norm))
    }
  }
  Some(z)
}

///|
/// `v` by `w.x`, and turned a quarter to the left by `w.y`.
fn weighted(v : @values.Vec2, w : @values.Vec2) -> @values.Vec2 {
  if w.y == 0.0 {
    v.scale(w.x)
  } else {
    @values.vec2(v.x * w.x - v.y * w.y, v.y * w.x + v.x * w.y)
  }
}

///|
/// The way the grabbed place goes when the unknowns go along `v`.
fn cursor_direction(
  v : Array[Double],
  axes : Array[(Int32, @values.Vec2)],
) -> @values.Vec2 {
  let mut at = @values.vec2_zero
  for entry in axes {
    let (i, w) = entry
    at = at + weighted(@values.vec2(v[i], v[i + 1]), w)
  }
  at
}

///|
/// The step along the free directions `z` that takes the grabbed place by `error`, as far as
/// they can.
fn target_step(
  z : Array[Array[Double]],
  axes : Array[(Int32, @values.Vec2)],
  error : @values.Vec2,
) -> Array[Double] {
  let mut a = 0.0
  let mut b = 0.0
  let mut c = 0.0
  let ways = z.map(q => cursor_direction(q, axes))
  for d in ways {
    a += d.x * d.x
    b += d.x * d.y
    c += d.y * d.y
  }
  let high = 0.5 * (a + c + @det.hypot(a - c, 2.0 * b))
  let low = if high > 0.0 { fmax(a * c - b * b, 0.0) / high } else { 0.0 }
  let axis = if a >= c {
    @values.vec2(high - c, b).normalized().unwrap_or(@values.vec2_x)
  } else {
    @values.vec2(b, high - a).normalized().unwrap_or(@values.vec2_y)
  }
  let other = @values.vec2(-axis.y, axis.x)
  let mut u = if high > 1.0e-12 {
    axis.scale(axis.dot(error) / high)
  } else {
    @values.vec2_zero
  }
  if low > high * 1.0e-8 {
    u = u + other.scale(other.dot(error) / low)
  }
  let step = Array::make(z[0].length(), 0.0)
  for k, q in z {
    let d = ways[k].dot(u)
    for i, v in q {
      step[i] += d * v
    }
  }
  step
}

///|
/// Put the points and radii where the unknowns are.
fn Sketch::place(self : Sketch, s : State) -> Unit {
  for i, p in self.points {
    let v = s.lay.var_of(i)
    if v >= 0 {
      p.pos = @values.vec2(s.x[v], s.x[v + 1])
    }
  }
  for i, c in self.curves {
    let v = s.lay.radius_var(i)
    if v >= 0 {
      match c.kind {
        Circle(c=centre, ..) => c.kind = Circle(c=centre, r=s.x[v])
        Ellipse(c=centre, m~, ..) => c.kind = Ellipse(c=centre, m~, r=s.x[v])
        _ => ()
      }
    }
  }
}
