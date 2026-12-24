// Solving from the constructive seed: where each component starts, which values
// stay where the seed put them, and what is tried when that fails. Ported from
// `solve_inner`, `carry_with_seeded` and `lm_in` in
// `crates/sketch/src/solver.rs`.

///|
/// What the seed did to the unknowns.
priv struct SeededStart {
  /// Per unknown: the seed constructed it, so it may stay where it was put.
  constructed : Array[Bool]
  /// Per unknown the seed moved: where it would have started without the seed.
  /// Empty when the seed moved nothing.
  unseeded : Array[Double?]
}

///|
/// Move the unknowns, which are where the sketch is (`x0`), to where the solve
/// starts: the places the seed constructs, off the places its slopes are blind
/// at. The equations read `on_curve` as the points on curves.
fn State::seed_start(
  self : State,
  x0 : Array[Double],
  equations : Array[Equation],
  on_curve : Array[(Int32, Int32)],
  reference : Array[@values.Vec2]?,
  edits : Bool,
  left_out : Array[Bool],
  budget : Budget,
) -> SeededStart {
  let (sk, lay, x) = (self.sk, self.lay, self.x)
  let constructed = Array::make(lay.n, false)
  let mut plain : Array[Double]? = None
  if seed_on.val {
    let seeded = seed_leaving_out(
      sk,
      lay.pvar.map(v => v < 0),
      reference,
      edits,
      on_curve,
      left_out,
      budget,
    )
    for i, v in lay.pvar {
      if v >= 0 &&
        seeded.pos[i] is Some(at) &&
        seeded.placed_by[i] is Some(how) &&
        how.anchors() {
        self.set_point(v, at)
        // A floated cluster's pose is a guess: a start, never pinned.
        if how.builds() {
          constructed[v] = true
          constructed[v + 1] = true
        }
      }
    }
    for i, v in lay.rvar {
      if v >= 0 && seeded.radius[i] is Some(r) {
        x[v] = r
        constructed[v] = true
      }
    }
    if x != x0 {
      let start = self.at(x0.copy())
      start.nudge_line_angles()
      start.nudge_arc_centres()
      plain = Some(start.x)
    }
  }
  self.nudge_line_angles()
  self.nudge_arc_centres()
  self.carry_with_seeded(x0, constructed, equations, on_curve)
  let unseeded = match plain {
    Some(plain) => plain.mapi((v, p) => if p != x[v] { Some(p) } else { None })
    None => []
  }
  { constructed, unseeded, }
}

///|
/// An arc's ends follow its centre: when the seed moved the centre and did not
/// construct an end, that end starts carried along, so the arc keeps its radius
/// instead of being turned. So does a point held on a circle or an arc.
fn State::carry_with_seeded(
  self : State,
  x0 : Array[Double],
  constructed : Array[Bool],
  equations : Array[Equation],
  on_curve : Array[(Int32, Int32)],
) -> Unit {
  let (lay, x) = (self.lay, self.x)
  // How far the seed moved the centre `c`, when it constructed and moved it.
  fn moved(c : Int32) -> @values.Vec2? {
    let v = lay.var_of(c)
    if v < 0 || !constructed[v] {
      return None
    }
    let d = @values.vec2(x[v] - x0[v], x[v + 1] - x0[v + 1])
    if d.x != 0.0 || d.y != 0.0 {
      Some(d)
    } else {
      None
    }
  }

  let carried : Array[(Int32, @values.Vec2)] = []
  for e in equations {
    guard e.block is ArcEnds(c~, a~, b~) && moved(c) is Some(d) else {
      continue
    }
    for p in [a, b] {
      let v = lay.var_of(p)
      if v >= 0 && !constructed[v] {
        carried.push((v, d))
      }
    }
  }
  let by_arcs : Map[Int32, Unit] = Map([])
  for entry in carried {
    by_arcs[entry.0] = ()
  }
  for on in on_curve {
    let (p, curve) = on
    let v = lay.var_of(p)
    guard v >= 0 &&
      self.sk.curves.get(curve)
      is Some({ kind: Circle(c~, ..) | Arc(c~, ..), .. }) &&
      moved(c) is Some(d) else {
      continue
    }
    if !constructed[v] && !by_arcs.contains(v) {
      carried.push((v, d))
      by_arcs[v] = ()
    }
  }
  for entry in carried {
    let (v, d) = entry
    x[v] += d.x
    x[v + 1] += d.y
  }
}

///|
/// `minimise` for a whole solve: its work is counted against `budget` where that
/// counts the numerical solves, and a solve that is counted never gives up.
fn State::minimise_in(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  col : Array[Int32],
  budget : Budget,
  give_up : Bool,
) -> (Int32, Double) {
  guard budget.meter() is Some(meter) else {
    return self.minimise(equations, vars, col, give_up~)
  }
  let out = self.minimise(equations, vars, col, work=meter)
  budget.charge_numeric(
    if meter.exhausted() {
      @int64.MAX_VALUE
    } else {
      meter.spent()
    },
  )
  out
}

///|
/// Solve one component that does not hold where it starts, `self`; the
/// iterations taken and the largest residual left. `col` numbers `vars`.
///
/// What the seed constructed and the constraints pin down stays where the seed
/// put it, and the rest is solved with those values as constants. Where that
/// fails, or the seeded start does, the whole component is solved again from
/// where it would have started without the seed.
fn State::solve_component(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  col : Array[Int32],
  start : SeededStart,
  budget : Budget,
  give_up : Bool,
) -> (Int32, Double) {
  let x = self.x
  let from = vars.map(v => x[v])
  let mut iterations = 0
  let mut residual = @double.infinity
  let mut pinned_failed = false
  let mut solved = false
  if vars.any(v => start.constructed[v]) {
    let pin = self.pinned(
      equations,
      vars,
      -1,
      candidate=v => start.constructed[v],
      verified=true,
    )
    if pin.contains(true) {
      let rest = []
      for i, v in vars {
        if !pin[i] {
          rest.push(v)
        }
      }
      if rest.is_empty() {
        residual = 0.0
      } else {
        let reading = equations_reading(equations, rest)
        columns(col, rest, vars)
        let (its, r) = self.minimise_in(reading, rest, col, budget, give_up)
        iterations += its
        residual = r
        if residual < ACCEPT {
          residual = fmin(
            residual,
            self.polish(reading, rest, col, residual, budget),
          )
        }
        columns(col, vars, vars)
      }
      solved = residual < ACCEPT
      if !solved {
        for i, v in vars {
          x[v] = from[i]
        }
        pinned_failed = true
      }
    }
  }
  let unseeded = start.unseeded
  let reseeded = !unseeded.is_empty() && vars.any(v => unseeded[v] is Some(_))
  if !(solved || (pinned_failed && reseeded)) {
    let (its, r) = self.minimise_in(equations, vars, col, budget, give_up)
    iterations += its
    residual = r
  }
  if !(residual < ACCEPT) && reseeded {
    for i, v in vars {
      x[v] = unseeded[v].unwrap_or(from[i])
    }
    let (its, r) = self.minimise_in(equations, vars, col, budget, give_up)
    iterations += its
    residual = r
  }
  // A pinned solve that succeeded was polished with its pins.
  if residual < ACCEPT && !solved {
    residual = fmin(
      residual,
      self.polish(equations, vars, col, residual, budget),
    )
  }
  (iterations, residual)
}
