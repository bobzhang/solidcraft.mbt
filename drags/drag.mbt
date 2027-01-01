// Dragging sketch geometry without its jumping to another solution. Ported from
// `crates/engine/src/cmd/sketch_drag.rs`.
//
// A sketch mostly has several solutions for one place of the pointer: the elbow of a two-link
// arm up or down, a fillet inside its corner or outside. A long drag therefore goes in short
// steps from where the geometry is to where the pointer puts it, each solved from the one before.
// The steps of the original that several cores solve at once are solved one by one here, which
// ends in the same place.

///|
/// After a step fails, the way to it is halved until what is left is shorter than a step by this.
const HALVINGS : Double = 16.0

///|
/// An arc whose sweep comes this near (radians) to nothing or a full turn has run into its start.
const SWEEP_EPS : Double = 1.0e-6

///|
/// A line or circle larger than the first before a step and smaller than the second after it
/// was shrunk to a point.
const SHRINK_FROM : Double = 1.0e-3

///|
const SHRINK_TO : Double = 1.0e-4

///|
/// A step that takes a point further than this many times the sketch's size and the drag's way
/// has found some far solution: it counts as failed.
const FLUNG : Double = 1000.0

///|
/// How far a drag came.
pub struct Dragged {
  /// The part of the way to the pointer that the geometry followed, 0 to 1.
  reached : Double
  /// The points the drag moves, and where they were before it.
  moving : Array[(Int32, @values.Vec2)]
  priv line : LineGrab?
  /// The work of one frame ran out after some progress: another frame can go on.
  retry : Bool
}

///|
/// Nothing moved.
fn Dragged::none() -> Dragged {
  { reached: 0.0, moving: [], line: None, retry: false, }
}

///|
/// Where what was grabbed at `from` went on its way to `to`: as the point that came furthest
/// toward it.
pub fn Dragged::at(
  self : Dragged,
  sk : @sketch.Sketch,
  from : @values.Vec2,
  to : @values.Vec2,
) -> @values.Vec2 {
  if self.line is Some(grab) && grab.place(sk) is Some(at) {
    return at
  }
  let d = to - from
  let mut best = None
  for p in self.moving {
    guard sk.point(p.0) is Some(now) else { continue }
    let went = now - p.1
    match best {
      Some((_, along)) if along > went.dot(d) => ()
      _ => best = Some((went, went.dot(d)))
    }
  }
  match best {
    Some((went, _)) => from + went
    None => from
  }
}

///|
/// What a drag leaves for the solve after it.
priv enum Left {
  /// The sketch, to be solved from where it is.
  Unsolved
  /// The sketch with a step placed that didn't solve, to be solved with the turns of these
  /// places, the last solved ones.
  MovedFrom(Array[@values.Vec2])
  /// It holds its constraints.
  Solved
}

///|
/// The place where a line was grabbed: along it and beside it, by its length.
priv struct LineGrab {
  curve : Int32
  held : @values.Vec2
}

///|
fn LineGrab::on(
  sk : @sketch.Sketch,
  grab : Grab,
  from : @values.Vec2,
) -> LineGrab? {
  guard grab is Curve(curve) && line_ends(sk, curve) is Some((a, b)) else {
    return None
  }
  let d = b - a
  let len2 = d.dot(d)
  if !(len2 > 1.0e-18) {
    return None
  }
  Some({
    curve,
    held: @values.vec2((from - a).dot(d) / len2, d.cross(from - a) / len2),
  })
}

///|
fn LineGrab::place(self : LineGrab, sk : @sketch.Sketch) -> @values.Vec2? {
  guard line_ends(sk, self.curve) is Some((a, b)) else { return None }
  let d = b - a
  Some(a + d.scale(self.held.x) + @values.vec2(-d.y, d.x).scale(self.held.y))
}

///|
/// What a step changes, kept to take it back.
priv struct Geometry {
  pos : Array[@values.Vec2]
  curves : Array[(@sketch.CurveKind, Bool)]
}

///|
fn Geometry::of(sk : @sketch.Sketch) -> Geometry {
  {
    pos: sk.points.map(p => p.pos),
    curves: sk.curves.map(c => (c.kind, c.reversed)),
  }
}

///|
fn Geometry::restore(self : Geometry, sk : @sketch.Sketch) -> Unit {
  for i, at in self.pos {
    sk.points[i].pos = at
  }
  for i, c in self.curves {
    sk.curves[i].kind = c.0
    sk.curves[i].reversed = c.1
  }
}

///|
/// The lengths of its lines, then and now.
fn Geometry::any_line(
  self : Geometry,
  sk : @sketch.Sketch,
  test_ : (Double, Double) -> Bool,
) -> Bool {
  self.curves.any(c => {
    c.0 is Line(a~, b~) &&
    (self.pos.get(a), self.pos.get(b), sk.point(a), sk.point(b))
    is (Some(a0), Some(b0), Some(a1), Some(b1)) &&
    test_(a0.dist(b0), a1.dist(b1))
  })
}

///|
/// Is some line pressed to less than a thousandth of what it was: it would have to turn over.
fn Geometry::squashed(self : Geometry, sk : @sketch.Sketch) -> Bool {
  self.any_line(sk, (was, now) => was > 1.0e-3 && now < was * 1.0e-3)
}

///|
/// Did the step throw some point further than `reach`, or to no number at all?
fn Geometry::flung(
  self : Geometry,
  sk : @sketch.Sketch,
  reach : Double,
) -> Bool {
  for i, was in self.pos {
    if !(sk.points[i].pos.dist(was) <= reach) {
      return true
    }
  }
  false
}

///|
/// Did some arc's end go through its start, or the arc over to the other side of its chord? By
/// the ends it had before the step, which a solve may change round.
fn Geometry::sweep_wrapped(self : Geometry, sk : @sketch.Sketch) -> Bool {
  let clear = (s : Double) => s >= SWEEP_EPS && s <= TAU - SWEEP_EPS
  self.curves.any(c => {
    c.0 is Arc(c~, a~, b~) &&
    sweep(self.pos.get(c), self.pos.get(a), self.pos.get(b)) is Some(was) &&
    sweep(sk.point(c), sk.point(a), sk.point(b)) is Some(now) &&
    ((now - was).abs() >= PI - SWEEP_EPS || (clear(was) && !clear(now)))
  })
}

///|
/// Did the step shrink a line or circle to a point? A line without length has no direction, and
/// then its constraints hold anything.
fn Geometry::shrank(self : Geometry, sk : @sketch.Sketch) -> Bool {
  if self.any_line(sk, (was, now) => was > SHRINK_FROM && !(now >= SHRINK_TO)) {
    return true
  }
  for i, c in self.curves {
    if (c.0, sk.curves[i].kind) is (Circle(r=was, ..), Circle(r=now, ..)) &&
      was > SHRINK_FROM &&
      !(now >= SHRINK_TO) {
      return true
    }
  }
  false
}

///|
/// How far (radians, at least 0) it is round from `a` to `b` about `o`.
fn sweep(o : @values.Vec2?, a : @values.Vec2?, b : @values.Vec2?) -> Double? {
  guard (o, a, b) is (Some(o), Some(a), Some(b)) else { return None }
  let r = ((b - o).angle() - (a - o).angle()) % TAU
  Some(if r < 0.0 { r + TAU } else { r })
}

///|
/// How one held solve went.
priv enum Step {
  Solved
  Failed
  /// It swept an arc through its own start.
  Wrapped
}

///|
/// Take what is grabbed toward the pointer. A point goes to it, a line with the place where it
/// was grabbed (it may turn), a spline by the pointer's way; a circle, an arc and an ellipse
/// change their radius, a conic how full it is. The rest moves as little as it can and stays on
/// the solution it is on. Where the way crosses what can't be reached, the steps past it are tried
/// from the last solved shape; a point or line that doesn't arrive goes as near as it can.
fn drag_step(
  sk : @sketch.Sketch,
  grab : Grab,
  others : Array[Grab],
  from : @values.Vec2,
  to : @values.Vec2,
  live : Bool,
  report : @sketch.SolveReport?,
) -> (Dragged, Left) {
  // What the constraints pin down can't follow.
  if report is Some(r) &&
    r.ok() &&
    (match grab {
      Point(q) => r.point_determined.get(q)
      Curve(c) => r.curve_determined.get(c)
    })
    is Some(true) {
    return (Dragged::none(), Solved)
  }
  guard from.is_finite() &&
    to.is_finite() &&
    (if others.is_empty() {
      plan(sk, grab, from, to)
    } else {
      plan_group(sk, [grab, ..others], to - from)
    })
    is Some((path, hold)) else {
    return (Dragged::none(), Unsolved)
  }
  let n = step_count(sk, hold, path.length(), STEP_FRACTION)
  let short = step_count(sk, hold, path.length(), SHORT_STEP_FRACTION)
  // Splines whose handles nobody turned stay the natural curve through their points; a turned
  // one's point takes its own handle along.
  let moved = path.points()
  let natural = sk
    .natural_handle_splines()
    .filter(c => {
      !(sk.curves[c].kind is Spline(handles~, ..) &&
      handles.any(h => moved.contains(h)))
    })
  let carried = sk.carried_spline_handles(moved, natural)
  let keep = match grab {
    Point(q) if others.is_empty() => keep_line_ends(sk, q, hold)
    _ => None
  }
  let moving = []
  for q in moved {
    if sk.point(q) is Some(at) {
      moving.push((q, at))
    }
  }
  let line = if others.is_empty() { LineGrab::on(sk, grab, from) } else { None }
  let grabbed_at = () => {
    match (line, grab) {
      (Some(l), _) => l.place(sk)
      (None, Point(q)) => sk.point(q)
      _ => None
    }
  }
  let start = grabbed_at()
  let frame = if live { Some(@sketch.Budget::frame()) } else { None }
  let reach = FLUNG * more(extent(sk) + path.length(), 1.0)
  let as_found = Geometry::of(sk)
  // Whether some solve's construction ran out of work, or its numerical part.
  let mut cut = false
  let mut numeric = false
  fn put(t : Double) {
    path.apply(sk, t)
    sk.renew_natural_handles(natural)
    sk.carry_spline_handles(carried)
  }

  let mut last = Geometry::of(sk)
  fn step(t : Double) -> Step {
    let budget = frame.unwrap_or_else(() => @sketch.Budget::full())
    put(t)
    let mut ok = false
    if keep is Some(keep) {
      ok = sk
        .solve_with(hold=keep, reference=last.pos, analysis=StatusOnly, budget~)
        .ok() &&
        !last.sweep_wrapped(sk) &&
        !last.shrank(sk)
      if !ok {
        last.restore(sk)
        put(t)
      }
    }
    if !ok {
      ok = sk
        .solve_with(hold~, reference=last.pos, analysis=StatusOnly, budget~)
        .ok()
    }
    cut = cut || budget.exhausted()
    numeric = numeric || budget.numeric_exhausted()
    let out : Step = if !ok || last.shrank(sk) {
      Failed
    } else if last.sweep_wrapped(sk) {
      Wrapped
    } else if last.flung(sk, reach) || as_found.squashed(sk) {
      Failed
    } else {
      return Solved
    }
    last.restore(sk)
    out
  }

  // How far the last solved shape is, and the first step since it that failed.
  let mut good = 0.0
  let mut failed = None
  let mut spare = MAX_STEPS
  // The steps are `k` times `dt` from `base`.
  let mut base = 0.0
  let mut dt = 1.0 / n.to_double()
  let mut k = 0
  let mut t = 0.0
  let mut shortened = false
  let mut wrapped = false
  let mut out_of_frame = false
  walk~: while t < 1.0 {
    // The rest of the way waits for the next frame.
    if numeric {
      out_of_frame = true
      break walk~
    }
    if cut && !shortened {
      shortened = true
      let rest = 1.0 - t
      base = t
      dt = rest / steps(rest * short.to_double(), 1.0).to_double()
      k = 0
    }
    k += 1
    t = base + dt * k.to_double()
    if 1.0 - t < 0.5 * dt {
      t = 1.0
    }
    match step(t) {
      Solved => {
        good = t
        failed = None
        if t < 1.0 {
          last = Geometry::of(sk)
        }
        continue walk~
      }
      Wrapped => {
        wrapped = true
        failed = None
        break walk~
      }
      Failed => ()
    }
    // Taking both ends along can be impossible where the line can turn: that is searched below.
    if line is Some(_) {
      failed = Some(t)
      break walk~
    }
    if failed is None {
      // Halve the way to the step that failed. The shortest move comes first: what can't move at
      // all then costs one solve.
      let fine = dt / HALVINGS
      let mut miss = t
      let mut first = true
      while spare > 0 && miss - good > fine && !numeric {
        spare -= 1
        let mid = if first { good + fine } else { 0.5 * (good + miss) }
        first = false
        match step(mid) {
          Solved => {
            good = mid
            last = Geometry::of(sk)
          }
          Wrapped => {
            wrapped = true
            break walk~
          }
          Failed => miss = mid
        }
      }
      failed = Some(t)
    }
  }
  let alone = others.is_empty() && (grab is Point(_) || line is Some(_))
  let missed = match line {
    Some(l) => l.place(sk) is Some(at) && at.dist(to) > 1.0e-7
    None => false
  }
  if !wrapped && alone && (failed is Some(_) || missed) {
    let size = smallest_size(
      sk,
      hold,
      Some(sk.coupled(hold.points, hold.radii)),
    )
    let max_step = more(
      less(size * SHORT_STEP_FRACTION, path.length()),
      MIN_STEP,
    )
    let valid = (before : @sketch.Sketch, after : @sketch.Sketch) => {
      let was = Geometry::of(before)
      !was.sweep_wrapped(after) &&
      !was.shrank(after) &&
      !was.flung(after, reach) &&
      !as_found.squashed(after) &&
      @sketch.fillets_kept(before, after)
    }
    let followed = match (grab, line) {
      (Point(q), _) =>
        sk.move_point_towards(q, to, max_step, valid, budget?=frame)
      (_, Some(l)) =>
        sk.move_line_towards(
          l.curve,
          l.held,
          to,
          max_step,
          valid,
          budget?=frame,
        )
      _ => false
    }
    if followed {
      // The handles follow their points where the sketch still solves with them.
      if !carried.is_empty() {
        let corrected = sk.copy()
        sk.carry_spline_handles(carried)
        let solved = sk
          .solve_with(
            hold~,
            reference=corrected.points.map(p => p.pos),
            analysis=StatusOnly,
            budget=frame.unwrap_or_else(() => @sketch.Budget::full()),
          )
          .ok()
        if !(solved && valid(corrected, sk)) {
          sk.become(corrected)
        }
      }
      let mut reached = 0.0
      let mut progress = false
      if (start, grabbed_at()) is (Some(was), Some(now)) {
        let d = to - was
        reached = if now.dist(to) < 1.0e-6 || d.dot(d) == 0.0 {
          1.0
        } else {
          less(more((now - was).dot(d) / d.dot(d), 0.0), 1.0)
        }
        progress = was.dist(now) > 1.0e-9
      }
      let spent = out_of_frame || (frame is Some(b) && b.exhausted())
      return ({ reached, moving, line, retry: spent && progress, }, Solved)
    }
  }
  let left : Left = match failed {
    Some(t) => {
      path.apply(sk, t)
      MovedFrom(last.pos)
    }
    None => if good > 0.0 { Solved } else { Unsolved }
  }
  ({ reached: good, moving, line, retry: out_of_frame && good > 0.0, }, left)
}
