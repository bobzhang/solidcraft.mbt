// Solving after fixed points moved far from the solved state: they are walked there in
// steps. Ported from `solve_after_link_move`, `flips` and `senses` in
// `crates/sketch/src/solver.rs`.

///|
/// The finest steps a move is split into: a walk that needs smaller ones gives up.
const LINK_STEPS : Int32 = 4096

///|
/// The walk's first step (in `LINK_STEPS`), small enough to stay on the solved state's
/// branch.
const LINK_FIRST_STEP : Int32 = 4

///|
/// The most solves one walk may spend.
const LINK_STEP_SOLVES : Int32 = 400

///|
/// In a finest step, a line no longer than this many times the farthest a point moves
/// in the step may turn end for end: the points may run it through zero length.
const THROUGH_ZERO : Double = 4.0

///|
/// A given line whose direction has come this near the opposite one (one plus the
/// cosine of its turn, about 2.6°) was turned end for end by what moved it.
const END_FOR_END : Double = 1.0e-3

///|
/// Put the points where `at` has them.
fn Sketch::place_points(self : Sketch, at : Array[@values.Vec2]) -> Unit {
  for i, p in self.points {
    if at.get(i) is Some(pos) {
      p.pos = pos
    }
  }
}

///|
/// Points no solve moves: fixed ones, and those coincident with one.
fn Sketch::given_points(self : Sketch) -> Array[Bool] {
  let n = self.points.length()
  let parent = Array::makei(n, i => i)
  for c in self.constraints {
    if c.kind is Coincident(p~, q~) && p >= 0 && q >= 0 && p < n && q < n {
      @union_find.union(parent, p, q)
    }
  }
  let held = Array::make(n, false)
  for i, locked in self.fixed_points() {
    if locked {
      held[@union_find.find(parent, i)] = true
    }
  }
  Array::makei(n, i => held[@union_find.find(parent, i)])
}

///|
/// The senses of the lines the equations hold parallel or square to each other, each
/// with its constraint; `self` is the state to compare with and `now` the solved one.
/// Left out are pairs of which both lines are given, those with a given line that has
/// come end for end since, and those with a line no longer than `reach` in either.
fn State::senses(
  self : State,
  now : State,
  equations : Array[Equation],
  reach : Double,
) -> Array[(Orient, Array[Int32])] {
  let sk = self.sk
  let given = sk.given_points()
  fn is_given(l : Int32) -> Bool {
    sk.curves.get(l) is Some({ kind: Line(a~, b~), .. }) &&
    given.get(a).unwrap_or(false) &&
    given.get(b).unwrap_or(false)
  }

  fn turned(l : Int32) -> Bool {
    let ((a0, a1), (b0, b1)) = (self.line(l), now.line(l))
    match ((a1 - a0).normalized(), (b1 - b0).normalized()) {
      (Some(u), Some(v)) => u.dot(v) < END_FOR_END - 1.0
      _ => true
    }
  }

  fn short(l : Int32) -> Bool {
    let ((a0, a1), (b0, b1)) = (self.line(l), now.line(l))
    fmin(a0.dist(a1), b0.dist(b1)) <= reach
  }

  let out : Array[(Orient, Array[Int32])] = []
  for e in equations {
    guard e.block is (User(ci, kind) | TangentAt(ci, kind, _)) else { continue }
    let (l, m, square) = match kind {
      Parallel(a~, b~) => (a, b, false)
      Perpendicular(a~, b~) => (a, b, true)
      _ => continue
    }
    if sk.is_line(l) &&
      sk.is_line(m) &&
      !(is_given(l) && is_given(m)) &&
      ![l, m].any(x => (is_given(x) && turned(x)) || short(x)) {
      out.push((Sense(l, m, square), [ci]))
    }
  }
  out
}

///|
/// Which orientations `flips` compares.
#derive(Eq)
priv enum Turned {
  /// The sides and turns a value edit keeps too.
  Sides
  /// The senses of parallel and perpendicular lines.
  Senses
  Both
}

///|
/// The constraints whose orientation in `self` is not what it was in `stored`, by id. A
/// sense is no reference for a line no longer than `reach`.
fn Sketch::flips(
  self : Sketch,
  stored : Sketch,
  which : Turned,
  reach : Double,
) -> Array[String] {
  if !(self.points.map(p => p.id) == stored.points.map(p => p.id) &&
    self.curves.length() == stored.curves.length() &&
    self.constraints.map(c => c.id) == stored.constraints.map(c => c.id)) {
    return []
  }
  fn state(sk : Sketch) -> State {
    let lay = layout(sk, Hold::none())
    { sk, lay, x: initial_x(sk, lay), }
  }

  let (before, now) = (state(stored), state(self))
  let (equations, _) = build_equations(
    stored,
    before.lay,
    points_on_curves(stored),
  )
  let checked = if which == Senses { [] } else { before.orients(equations) }
  if which != Sides {
    checked.append(before.senses(now, equations, reach))
  }
  let out = []
  for entry in checked {
    let (o, by) = entry
    if before.reference_orientation(o) is Some(b) &&
      now.orientation(o) is Some(n) &&
      b != n {
      for ci in by {
        if stored.constraints.get(ci) is Some(c) && !out.contains(c.id) {
          out.push(c.id)
        }
      }
    }
  }
  out
}

///|
/// The constraints whose orientation a solve turned over from the state `stored`, by
/// id: the sides and turns a value edit keeps, and the senses of parallel and
/// perpendicular lines. A turned sense only asks for `solve_after_link_move`.
pub fn Sketch::flips_from_stored(
  self : Sketch,
  stored : Sketch,
) -> Array[String] {
  self.flips(stored, Both, 0.0)
}

///|
/// `flips_from_stored` without the senses: what a solve after fixed points moved must
/// not turn over.
pub fn Sketch::side_flips_from_stored(
  self : Sketch,
  stored : Sketch,
) -> Array[String] {
  self.flips(stored, Sides, 0.0)
}

///|
/// Where a walk has a sketch: its points, and the radius of each circle and ellipse.
priv struct Walked {
  points : Array[@values.Vec2]
  radii : Array[Double?]
}

///|
fn Walked::of(sk : Sketch) -> Walked {
  {
    points: sk.points.map(p => p.pos),
    radii: sk.curves.map(c => {
      match c.kind {
        Circle(r~, ..) | Ellipse(r~, ..) => Some(r)
        _ => None
      }
    }),
  }
}

///|
/// Carried on past `self` by `k` times the way from `prev` to it.
fn Walked::carried_on(self : Walked, prev : Walked, k : Double) -> Walked {
  {
    points: self.points.mapi((i, s) => s + (s - prev.points[i]).scale(k)),
    radii: self.radii.mapi((i, s) => {
      match (s, prev.radii[i]) {
        (Some(s), Some(p)) => Some(s + (s - p) * k)
        _ => s
      }
    }),
  }
}

///|
/// The radius a linked circle or ellipse keeps.
fn Curve::linked_radius(self : Curve) -> Double? {
  match self {
    { link: Some(_), kind: Circle(r~, ..) | Ellipse(r~, ..), .. } => Some(r)
    _ => None
  }
}

///|
/// The fixed points of a walk that move, with where from and where to.
priv struct Walk {
  target : Sketch
  moving : Array[(Int32, @values.Vec2, @values.Vec2)]
  /// The linked circles and ellipses that change size, with from what and to what.
  sizing : Array[(Int32, Double, Double)]
}

///|
/// The sketch `t` of the way: the moving points there, the rest where `solved` has it.
fn Walk::at(self : Walk, t : Double, solved : Walked) -> Sketch {
  let step = self.target.copy()
  step.place_points(solved.points)
  for i, c in step.curves {
    match (c.kind, solved.radii.get(i)) {
      (Circle(c=centre, ..), Some(Some(r))) => c.kind = Circle(c=centre, r~)
      (Ellipse(c=centre, m~, ..), Some(Some(r))) =>
        c.kind = Ellipse(c=centre, m~, r~)
      _ => ()
    }
  }
  for m in self.moving {
    let (i, from, to) = m
    step.points[i].pos = from + (to - from).scale(t)
  }
  for s in self.sizing {
    let (i, from, to) = s
    let c = step.curves[i]
    let r = from + (to - from) * t
    match c.kind {
      Circle(c=centre, ..) => c.kind = Circle(c=centre, r~)
      Ellipse(c=centre, m~, ..) => c.kind = Ellipse(c=centre, m~, r~)
      _ => ()
    }
  }
  step
}

///|
/// `solve_after_value_edit` where fixed points moved far from where `stored` has them
/// and that solve fails or turns the sketch over. The changed values are solved first
/// with the points where they were; then the points are walked to where they are now, in
/// steps that halve where one fails or turns a constraint over and grow again where they
/// solve, each solved from the last two solutions carried on. `old` are the values
/// `stored` is solved for. `None`, and nothing changed, when nothing moved, the sketches
/// have other points, or the walk does not reach the end.
pub fn Sketch::solve_after_link_move(
  self : Sketch,
  stored : Sketch,
  old : Map[String, Double],
  analysis~ : Analysis = Full,
) -> SolveReport? {
  if self.points.map(p => p.id) != stored.points.map(p => p.id) ||
    self.curves.length() != stored.curves.length() {
    return None
  }
  let moving = []
  let mut span = 0.0
  for i, p in self.points {
    let from = stored.points[i].pos
    if p.is_held() && from != p.pos {
      moving.push((i, from, p.pos))
      span = fmax(span, from.dist(p.pos))
    }
  }
  // A linked circle keeps its radius as a constant: it is walked with the points.
  let sizing = []
  for i, c in self.curves {
    if stored.curves[i].linked_radius() is Some(from) &&
      c.linked_radius() is Some(to) &&
      from != to {
      sizing.push((i, from, to))
      span = fmax(span, (to - from).abs())
    }
  }
  if moving.is_empty() && sizing.is_empty() {
    return None
  }
  let walk = { target: self.copy(), moving, sizing, }
  let first = walk.at(0.0, Walked::of(stored))
  if !first.solve_after_value_edit(old, analysis=StatusOnly).keeps_orientation() {
    return None
  }
  guard walk.follow(Walked::of(first), span) is Some(solved) else {
    return None
  }
  let done = walk.at(1.0, solved)
  let end = done.copy()
  let report = done.solve_with(reference=solved.points, analysis~)
  // Sides and turns are the stored sketch's; the senses are the walk's end's, which kept
  // them step by step except where a line ran through zero length.
  if report.keeps_orientation() &&
    done.flips(stored, Sides, 0.0).is_empty() &&
    done.flips(end, Senses, 0.0).is_empty() {
    self.become(done)
    Some(report)
  } else {
    None
  }
}

///|
/// Walk from the solution `solved` at the start to the end. A step grows while it
/// solves, and stays below one that failed until a run of solved steps lets it grow
/// again.
fn Walk::follow(self : Walk, solved : Walked, span : Double) -> Walked? {
  fn share(t : Int32) -> Double {
    t.to_double() / LINK_STEPS.to_double()
  }

  let values = self.target.driving_values()
  let mut solved = solved
  let mut prev : (Int32, Walked)? = None
  let mut t = 0
  let mut h = LINK_FIRST_STEP
  let mut cap = LINK_STEPS
  let mut run = 0
  let mut spent = 0
  while t < LINK_STEPS {
    if spent >= LINK_STEP_SOLVES {
      return None
    }
    spent += 1
    let next = if t + h < LINK_STEPS { t + h } else { LINK_STEPS }
    let start = match prev {
      Some((tp, before)) if tp < t =>
        solved.carried_on(before, (next - t).to_double() / (t - tp).to_double())
      _ => solved
    }
    let step = self.at(share(next), start)
    let last = self.at(share(t), solved)
    let was = last.points.map(p => p.pos)
    let moved = step.points.map(p => p.pos) != was
    // A sense that turns in a larger step halves it.
    let reach = if h == 1 {
      THROUGH_ZERO * span * (next - t).to_double() / LINK_STEPS.to_double()
    } else {
      0.0
    }
    let report = if moved {
      step.solve_after_value_edit(values, reference=was, analysis=StatusOnly)
    } else {
      step.solve_after_value_edit(values, analysis=StatusOnly)
    }
    if report.keeps_orientation() && step.flips(last, Both, reach).is_empty() {
      prev = Some((t, solved))
      solved = Walked::of(step)
      t = next
      run += 1
      if run >= 3 {
        cap = if 2 * cap < LINK_STEPS { 2 * cap } else { LINK_STEPS }
        run = 0
      }
      h = if 2 * h < cap { 2 * h } else { cap }
    } else if h > 1 {
      cap = h / 2
      run = 0
      h /= 2
    } else {
      return None
    }
  }
  Some(solved)
}
