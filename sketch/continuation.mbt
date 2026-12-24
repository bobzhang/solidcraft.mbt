// Solving after dimension values changed: from the solved state of the old values
// to the new ones, in steps where one jump fails or turns part of the sketch over.
// Ported from `solve_after_value_edit`, `ValueEdit` and `continue_values` in
// `crates/sketch/src/solver.rs`.
//
// Not ported: remembering repeated runs, which only saves time.

///|
/// A continuation steps an edit in sixty-fourths of it.
const SUBSTEPS : Int32 = 64

///|
/// The iterations one continuation may take over all its steps.
const CONTINUATION_ITERS : Int32 = 4 * MAX_ITERS

///|
/// The triangles of distances whose turn is watched in one component.
const MAX_TRIPLES : Int32 = 1024

///|
/// The pairs of neighbours looked at to find those triangles.
const MAX_TRIPLE_WORK : Int32 = 100_000

///|
/// An orientation is one to keep when its offset is at least this share of its
/// size: nearer to flat, rounding decides the sign.
const ORIENTED : Double = 1.0e-3

///|
/// How many steps `solve_in_steps` tries an edit in.
let edit_steps : FixedArray[Int32] = [2, 4, 8, 16]

///|
/// The arithmetic (dense operations) one value edit may cost over all its solves.
const EDIT_WORK : Int64 = 256_000_000_000L

///|
/// What a solve after an edit knows: the value each constraint had.
priv struct Edited {
  old : Array[Double?]
}

///|
/// An orientation the constraints leave open: its mirror image satisfies them
/// too, so an edit of their values must keep it.
priv enum Orient {
  /// The turn of three points joined by distances.
  Turn(Int32, Int32, Int32)
  /// The side of the first point the second is on along x, for a distance of
  /// the given size.
  SideX(Int32, Int32, Double)
  SideY(Int32, Int32, Double)
  /// The side of a line (the second) that a point (the first) is on.
  OfLine(Int32, Int32, Double)
  /// Which of two nested circles holds the other.
  RadiusOrder(Int32, Int32)
  /// The way along the line (the third) from the first point to the second.
  Along(Int32, Int32, Int32, Double)
  /// Which way the first line points along the second or, where the flag is set, across
  /// it. Only a walk of moved points keeps it, not a value edit.
  Sense(Int32, Int32, Bool)
}

///|
/// The largest coordinate of `v`.
fn mag(v : @values.Vec2) -> Double {
  fmax(v.x.abs(), v.y.abs())
}

///|
/// The sign of an offset between two places, for loci of `size` and coordinates
/// up to `coords`; `None` too close to zero to tell.
fn side(delta : Double, size : Double, coords : Double) -> Double? {
  if clear_of_zero(delta, size, coords) {
    Some(if delta < 0.0 { -1.0 } else { 1.0 })
  } else {
    None
  }
}

///|
/// The signed offset an orientation is the sign of, its size, and how large the
/// coordinates are.
fn State::offset(self : State, o : Orient) -> (Double, Double, Double)? {
  fn coords(ps : FixedArray[@values.Vec2]) -> Double {
    let mut m = 0.0
    for p in ps {
      m = fmax(m, mag(p))
    }
    m
  }

  match o {
    Turn(a, b, c) => {
      let (pa, pb, pc) = (self.p(a), self.p(b), self.p(c))
      let size = fmax(fmax(pa.dist(pb), pa.dist(pc)), pb.dist(pc))
      guard (pb - pa).normalized() is Some(d) else { return None }
      Some((d.cross(pc - pa), size, coords([pa, pb, pc])))
    }
    SideX(p, q, size) => {
      let (pp, pq) = (self.p(p), self.p(q))
      Some((pq.x - pp.x, size, coords([pp, pq])))
    }
    SideY(p, q, size) => {
      let (pp, pq) = (self.p(p), self.p(q))
      Some((pq.y - pp.y, size, coords([pp, pq])))
    }
    OfLine(p, l, size) => {
      let (a, b) = self.line(l)
      let pp = self.p(p)
      guard (b - a).normalized() is Some(d) else { return None }
      Some((d.cross(pp - a), size, coords([pp, a, b])))
    }
    RadiusOrder(a, b) => {
      let (ca, ra) = self.round(a)
      let (cb, rb) = self.round(b)
      Some((ra - rb, (ra - rb).abs(), fmax(fmax(ra, rb), coords([ca, cb]))))
    }
    Along(p, q, l, size) => {
      let (a, b) = self.line(l)
      let (pp, pq) = (self.p(p), self.p(q))
      guard (b - a).normalized() is Some(d) else { return None }
      Some((d.dot(pq - pp), size, coords([pp, pq, a, b])))
    }
    Sense(a, b, square) => {
      let ((a0, a1), (b0, b1)) = (self.line(a), self.line(b))
      let (da, db) = (a1 - a0, b1 - b0)
      guard (da.normalized(), db.normalized()) is (Some(ua), Some(ub)) else {
        return None
      }
      let size = fmin(da.len(), db.len())
      Some(
        (
          (if square { ua.cross(ub) } else { ua.dot(ub) }) * size,
          size,
          coords([a0, a1, b0, b1]),
        ),
      )
    }
  }
}

///|
/// The sign of an orientation as things stand.
fn State::orientation(self : State, o : Orient) -> Double? {
  match self.offset(o) {
    Some((delta, size, coords)) => side(delta, size, coords)
    None => None
  }
}

///|
/// The sign of an orientation an edit must keep: `None` where it is not clear.
fn State::reference_orientation(self : State, o : Orient) -> Double? {
  match self.offset(o) {
    Some((delta, size, coords)) if delta.abs() > ORIENTED * size =>
      side(delta, size, coords)
    _ => None
  }
}

///|
/// The value `t` of the way from `old` to `new`; an angle turns the short way.
fn value_at(
  kind : ConstraintKind,
  old : Double,
  new : Double,
  t : Double,
) -> Double {
  if t >= 1.0 {
    return new
  }
  match kind {
    LineAngle(..) | Angle(..) => old + wrap_angle(new - old) * t
    _ => old + (new - old) * t
  }
}

///|
/// Whether there is a way from `old` to `new`: an arc whose sweep changes sign
/// swaps its ends, with nothing between.
fn steppable(kind : ConstraintKind, old : Double, new : Double) -> Bool {
  !(kind is ArcSweep(..) && old * new <= 0.0)
}

///|
/// A changed constraint of a component: its place among the equations, its index,
/// what it asks for now, and its value before.
priv struct Change {
  equation : Int32
  constraint : Int32
  kind : ConstraintKind
  old : Double
}

///|
/// An orientation, the constraints that set it, and its sign before the edit.
priv struct Kept {
  orient : Orient
  by : Array[Int32]
  sign : Double?
}

///|
/// The changed values of one component, with the orientations to keep.
priv struct ValueEdit {
  changed : Array[Change]
  orients : Array[Kept]
}

///|
/// The values of `equations` that differ from `old`, `self` being the state
/// before the edit. `None` when there are none.
fn State::value_edit(
  self : State,
  equations : Array[Equation],
  old : Array[Double?],
) -> ValueEdit? {
  let changed = []
  for i, e in equations {
    guard e.block is User(ci, kind) else { continue }
    if old.get(ci) is Some(Some(o)) &&
      kind.value() is Some(n) &&
      @values.is_finite(o) &&
      @values.is_finite(n) &&
      o != n {
      changed.push({ equation: i, constraint: ci, kind, old: o, })
    }
  }
  if changed.is_empty() {
    return None
  }
  let orients = self
    .orients(equations)
    .map(o => { orient: o.0, by: o.1, sign: self.reference_orientation(o.0), })
  Some({ changed, orients, })
}

///|
/// The equations with the changed values `j` sixty-fourths of the way.
fn ValueEdit::equations_at(
  self : ValueEdit,
  equations : Array[Equation],
  j : Int32,
) -> Array[Equation] {
  let t = j.to_double() / SUBSTEPS.to_double()
  let out = equations.copy()
  for c in self.changed {
    if c.kind.value() is Some(n) {
      let kind = c.kind.with_value(value_at(c.kind, c.old, n, t))
      out[c.equation] = { ..out[c.equation], block: User(c.constraint, kind), }
    }
  }
  out
}

///|
/// Whether `before` solves the equations for the old values: only then is there
/// a state to step from, and orientations to keep.
fn ValueEdit::starts_solved(
  self : ValueEdit,
  before : State,
  equations : Array[Equation],
) -> Bool {
  max_abs(before.evaluate(self.equations_at(equations, 0)).0) < ACCEPT
}

///|
fn ValueEdit::continuable(self : ValueEdit) -> Bool {
  self.changed.all(c => c.kind.value() is Some(n) && steppable(c.kind, c.old, n))
}

///|
/// The constraints setting an orientation that `now` has the other way round.
fn ValueEdit::flipped(self : ValueEdit, now : State) -> Array[Int32] {
  let out = []
  for k in self.orients {
    if k.sign is Some(before) &&
      now.orientation(k.orient) is Some(after) &&
      before != after {
      out.append(k.by)
    }
  }
  out
}

///|
/// Solved, with every orientation as it was.
fn ValueEdit::holds(self : ValueEdit, residual : Double, now : State) -> Bool {
  residual < ACCEPT && self.flipped(now).is_empty()
}

///|
/// The centre point of a circle or arc, or -1.
fn Sketch::centre_point(self : Sketch, c : Int32) -> Int32 {
  match self.curves.get(c) {
    Some({ kind: Circle(c~, ..) | Arc(c~, ..), .. }) => c
    _ => -1
  }
}

///|
/// The orientations the equations leave open, each with the constraints that set
/// it: the sides of unsigned offsets, the way along a line two points on it are
/// apart, and the turns of triangles of distances.
fn State::orients(
  self : State,
  equations : Array[Equation],
) -> Array[(Orient, Array[Int32])] {
  let sk = self.sk
  fn free(p : Int32) -> Bool {
    self.lay.var_of(p) >= 0
  }

  let out : Array[(Orient, Array[Int32])] = []
  fn apart(axis : LinearAxis, p : Int32, q : Int32, size : Double, ci : Int32) {
    if p >= 0 && q >= 0 && (free(p) || free(q)) {
      out.push(
        (
          if axis is Horizontal {
            SideX(p, q, size)
          } else {
            SideY(p, q, size)
          },
          [ci],
        ),
      )
    }
  }

  let joins : Array[(Int32, Int32)] = []
  let edges : Array[(Int32, Int32, Int32)] = []
  let spans : Array[(Int32, Int32, Double, Int32)] = []
  for e in equations {
    guard e.block is (User(ci, kind) | TangentAt(ci, kind, _)) else { continue }
    match kind {
      Coincident(p~, q~) => joins.push((p, q))
      Distance(p~, q~, value~) => {
        edges.push((p, q, ci))
        spans.push((p, q, value, ci))
      }
      Length(l~, ..) =>
        if sk.curves.get(l) is Some({ kind: Line(a~, b~), .. }) {
          edges.push((a, b, ci))
        }
      DistanceX(p~, q~, value~) => apart(Horizontal, p, q, value, ci)
      DistanceY(p~, q~, value~) => apart(Vertical, p, q, value, ci)
      PointLineDistance(p~, l~, value~) => out.push((OfLine(p, l, value), [ci]))
      LinearDiameter(p~, l~, value~) =>
        out.push((OfLine(p, l, value / 2.0), [ci]))
      CircleCircleDistance(a~, b~, circles=Nested, ..) =>
        out.push((RadiusOrder(a, b), [ci]))
      CircleCircleDistance(a~, b~, value~, circles~, axis~) =>
        if !(axis is Aligned) {
          let size = circles.centres_apart(
            value,
            self.round(a).1,
            self.round(b).1,
          )
          apart(axis, sk.centre_point(a), sk.centre_point(b), size, ci)
        }
      PointCircleDistance(p~, c~, value~, inside~, far~, axis~) =>
        if !(axis is Aligned) {
          let size = apart_for_circle_edge_gap(
            value,
            self.round(c).1,
            inside,
            far,
          )
          apart(axis, sk.centre_point(c), p, size, ci)
        }
      LineCircleDistance(l~, c~, value~, far~, ..) => {
        let centre = sk.centre_point(c)
        if centre >= 0 {
          let r = self.round(c).1
          let size = if far { value - r } else { value + r }
          out.push((OfLine(centre, l, size), [ci]))
        }
      }
      Tangent(a~, b~) => {
        let (l, c) = if sk.is_line(a) { (a, b) } else { (b, a) }
        let centre = sk.centre_point(c)
        if sk.is_line(l) && centre >= 0 {
          out.push((OfLine(centre, l, self.round(c).1), [ci]))
        }
      }
      _ => ()
    }
  }
  self.orients_along(spans, out)
  self.triangles(joins, edges, out)
  out
}

///|
/// The way along a line that two of its points are apart, where only a distance
/// holds them. A point is on a line as one of its ends, held on it, coincident
/// with either, or by where it is.
fn State::orients_along(
  self : State,
  spans : Array[(Int32, Int32, Double, Int32)],
  out : Array[(Orient, Array[Int32])],
) -> Unit {
  if spans.is_empty() {
    return
  }
  let sk = self.sk
  let lines_at : Map[Int32, Array[Int32]] = Map([])
  fn add(p : Int32, l : Int32) {
    match lines_at.get(p) {
      Some(lines) => lines.push(l)
      None => lines_at[p] = [l]
    }
  }

  let together : Map[Int32, Array[Int32]] = Map([])
  fn join(p : Int32, q : Int32) {
    match together.get(p) {
      Some(others) => others.push(q)
      None => together[p] = [q]
    }
  }

  for l, c in sk.curves {
    if c.kind is Line(a~, b~) {
      add(a, l)
      add(b, l)
    }
  }
  for c in sk.constraints {
    match c.kind {
      PointOnCurve(p~, c~) if sk.is_line(c) => add(p, c)
      Coincident(p~, q~) => {
        join(p, q)
        if p != q {
          join(q, p)
        }
      }
      _ => ()
    }
  }
  fn lines_of(p : Int32) -> Array[Int32] {
    let lines = lines_at.get(p).unwrap_or([]).copy()
    for q in together.get(p).unwrap_or([]) {
      lines.append(lines_at.get(q).unwrap_or([]))
    }
    lines
  }

  fn lies_on(x : Int32, l : Int32) -> Bool {
    let (a, b) = self.line(l)
    let px = self.p(x)
    let reach = 1.0e-7 * fmax(fmax(fmax(mag(a), mag(b)), mag(px)), 1.0)
    (b - a).normalized() is Some(d) && d.cross(px - a).abs() <= reach
  }

  for span in spans {
    let (p, q, value, ci) = span
    if self.lay.var_of(p) < 0 && self.lay.var_of(q) < 0 {
      continue
    }
    let (lp, lq) = (lines_of(p), lines_of(q))
    let line = [..lp, ..lq]
      .iter()
      .find_first(l => {
        (lp.contains(l) || lies_on(p, l)) &&
        (lq.contains(l) || lies_on(q, l)) &&
        // Not where the distance is the line's own length.
        !(sk.curves.get(l) is Some(c) && c.kind.uses(p) && c.kind.uses(q))
      })
    if line is Some(l) {
      out.push((Along(p, q, l, value), [ci]))
    }
  }
}

///|
/// The triangles of the distances `edges`, points of `joins` counting as one.
fn State::triangles(
  self : State,
  joins : Array[(Int32, Int32)],
  edges : Array[(Int32, Int32, Int32)],
  out : Array[(Orient, Array[Int32])],
) -> Unit {
  let place : Map[Int32, Int32] = Map([])
  fn put(p : Int32) {
    if !place.contains(p) {
      place[p] = place.length()
    }
  }

  for j in joins {
    put(j.0)
    put(j.1)
  }
  for e in edges {
    put(e.0)
    put(e.1)
  }
  let parent = Array::makei(place.length(), i => i)
  fn at(p : Int32) -> Int32 {
    place.get(p).unwrap_or(0)
  }

  for j in joins {
    @union_find.union(parent, at(j.0), at(j.1))
  }
  // A group stands for the first of its points met; it is free when any is.
  let first : Map[Int32, Int32] = Map([])
  let free : Map[Int32, Unit] = Map([])
  fn group(p : Int32) -> Int32 {
    let root = @union_find.find(parent, at(p))
    let r = match first.get(root) {
      Some(r) => r
      None => {
        first[root] = p
        p
      }
    }
    if self.lay.var_of(p) >= 0 {
      free[r] = ()
    }
    r
  }

  let next_to : Map[Int32, Map[Int32, Int32]] = Map([])
  fn link(a : Int32, b : Int32, ci : Int32) {
    let near = match next_to.get(a) {
      Some(near) => near
      None => {
        let near = Map([])
        next_to[a] = near
        near
      }
    }
    if !near.contains(b) {
      near[b] = ci
    }
  }

  for e in edges {
    let a = group(e.0)
    let b = group(e.1)
    if a != b {
      link(a, b, e.2)
      link(b, a, e.2)
    }
  }
  let corners = next_to.keys().collect()
  corners.sort()
  let mut work = 0
  let mut found = 0
  for a in corners {
    guard next_to.get(a) is Some(na) else { continue }
    let others = na.keys().filter(k => k > a).collect()
    others.sort()
    for i, b in others {
      guard next_to.get(b) is Some(nb) && na.get(b) is Some(ab) else {
        continue
      }
      for k in (i + 1)..<others.length() {
        let c = others[k]
        work += 1
        if work > MAX_TRIPLE_WORK || found >= MAX_TRIPLES {
          return
        }
        if nb.get(c) is Some(bc) &&
          na.get(c) is Some(ac) &&
          (free.contains(a) || free.contains(b) || free.contains(c)) {
          found += 1
          out.push((Turn(a, b, c), [ab, bc, ac]))
        }
      }
    }
  }
}

///|
/// Solve a component from `self`, its state before the edit, with its values
/// stepped from old to new. A step that fails or turns something over is halved,
/// and one that holds doubled. The iterations taken, and whether the new values
/// were reached; `self` is left at the last step that held.
fn State::continue_values(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  col : Array[Int32],
  edit : ValueEdit,
  budget : Budget,
) -> (Int32, Bool) {
  let mut t = 0
  let mut h = SUBSTEPS / 2
  let mut spent = 0
  let stops = budget.numeric_stops
  while t < SUBSTEPS &&
        spent < CONTINUATION_ITERS &&
        !(stops && budget.numeric_exhausted()) {
    let next = if t + h < SUBSTEPS { t + h } else { SUBSTEPS }
    let left = CONTINUATION_ITERS - spent
    let saved = vars.map(v => self.x[v])
    let work = if stops { budget.meter() } else { None }
    let (its, residual) = self.minimise(
      edit.equations_at(equations, next),
      vars,
      col,
      max_iters=if left < MAX_ITERS { left } else { MAX_ITERS },
      work?,
    )
    if work is Some(meter) {
      budget.charge_numeric(
        if meter.exhausted() {
          @int64.MAX_VALUE
        } else {
          meter.spent()
        },
      )
    }
    spent += if its < 1 { 1 } else { its }
    if edit.holds(residual, self) {
      t = next
      h = if 2 * h < SUBSTEPS { 2 * h } else { SUBSTEPS }
      continue
    }
    for i, v in vars {
      self.x[v] = saved[i]
    }
    if h <= 1 {
      break
    }
    h /= 2
  }
  (spent, t >= SUBSTEPS)
}

///|
/// Solve after dimension values changed. The sketch must be as it was solved for
/// `old`, the values by constraint id (`driving_values` before the change).
///
/// A part of the sketch that one jump to the new values leaves unsolved, or
/// turns over, is solved again in steps from the old values. When the only
/// solution found turns something over it is kept, and the constraints whose
/// orientation changed are in `folded`: see `SolveReport::keeps_orientation`.
///
/// Where fixed points moved as well, `reference` is where every point was in that
/// solved state: which way fillets turned, and what new constraints are measured on,
/// are read there, and no steps are tried.
pub fn Sketch::solve_after_value_edit(
  self : Sketch,
  old : Map[String, Double],
  analysis~ : Analysis = Full,
  reference? : Array[@values.Vec2],
) -> SolveReport {
  self.solve_edited(old, analysis, reference, EDIT_WORK)
}

///|
/// `solve_after_value_edit` with `work` for its numerical solves.
fn Sketch::solve_edited(
  self : Sketch,
  old : Map[String, Double],
  analysis : Analysis,
  reference : Array[@values.Vec2]?,
  work : Int64,
) -> SolveReport {
  let drawn = reference.unwrap_or(self.points.map(p => p.pos))
  // A new constraint was edited from what it measures on the drawn geometry.
  let old = old.copy()
  let at_drawn = if reference is None {
    self
  } else {
    let at = self.copy()
    at.place_points(drawn)
    at
  }
  for c in self.constraints {
    if !old.contains(c.id) && at_drawn.measure(c.kind) is Some(value) {
      old[c.id] = value
    }
  }
  let before = self.copy()
  let budget = Budget::full().for_edit(work)
  let edited = { old: self.constraints.map(c => old.get(c.id)), }
  let mut report = solve_sensed(
    self,
    Hold::none(),
    reference,
    analysis,
    edited~,
    budget~,
  )
  if reference is None &&
    !report.keeps_orientation() &&
    before.solve_in_steps(old, analysis, budget) is Some((stepped, r)) {
    self.become(stepped)
    report = r
  }
  self.keep_sides_at_zero(drawn)
  report
}

///|
/// A value edit made in a few steps, each a whole solve from the last one's
/// result, with more steps each try. This reaches some values that following one
/// branch of solutions does not. `None` when no try does.
fn Sketch::solve_in_steps(
  self : Sketch,
  old : Map[String, Double],
  analysis : Analysis,
  budget : Budget,
) -> (Sketch, SolveReport)? {
  let changed : Array[(Int32, Double, Double)] = []
  for i, c in self.constraints {
    if c.kind.value() is Some(new) &&
      old.get(c.id) is Some(was) &&
      was != new &&
      @values.is_finite(was) &&
      @values.is_finite(new) {
      if !steppable(c.kind, was, new) {
        return None
      }
      changed.push((i, was, new))
    }
  }
  if changed.is_empty() || !self.solved_for(old) {
    return None
  }
  tries~: for steps in edit_steps {
    if budget.numeric_exhausted() {
      return None
    }
    let at = self.copy()
    let mut values = old
    let mut last = None
    for k in 1..<=steps {
      if budget.numeric_exhausted() {
        return None
      }
      let t = k.to_double() / steps.to_double()
      for c in changed {
        let (i, was, new) = c
        at.constraints[i].set_value(
          if k == steps {
            new
          } else {
            was + (new - was) * t
          },
        )
      }
      let from = values
      let left = budget.numeric_left.unwrap_or(0L)
      let step = Budget::full().for_edit(left)
      let report = solve_sensed(
        at,
        Hold::none(),
        None,
        if k == steps {
          analysis
        } else {
          StatusOnly
        },
        edited={ old: at.constraints.map(c => from.get(c.id)), },
        budget=step,
      )
      budget.charge_numeric(left - step.numeric_left.unwrap_or(0L))
      if !report.keeps_orientation() {
        continue tries~
      }
      values = at.driving_values()
      last = Some(report)
    }
    return last.map(report => (at, report))
  }
  None
}

///|
/// Whether the sketch as it stands is solved for the values `old`.
fn Sketch::solved_for(self : Sketch, old : Map[String, Double]) -> Bool {
  let was = self.copy()
  for c in was.constraints {
    if c.kind.value() is Some(_) && old.get(c.id) is Some(v) {
      c.set_value(v)
    }
  }
  let lay = layout(was, Hold::none())
  let s : State = { sk: was, lay, x: initial_x(was, lay), }
  let (equations, _) = build_equations(was, lay, points_on_curves(was))
  max_abs(s.evaluate(equations).0) < ACCEPT
}

///|
/// Remember which side a distance came from when it is 0. An unsigned distance
/// opens from 0 towards its second point being past the first, so where that
/// point was behind it at `before`, the two are swapped.
pub fn Sketch::keep_sides_at_zero(
  self : Sketch,
  before : Array[@values.Vec2],
) -> Unit {
  fn now(p : Int32, q : Int32) -> @values.Vec2? {
    match (self.points.get(p), self.points.get(q)) {
      (Some(a), Some(b)) => Some(b.pos - a.pos)
      _ => None
    }
  }

  fn was(p : Int32, q : Int32) -> @values.Vec2? {
    match (before.get(p), before.get(q)) {
      (Some(a), Some(b)) => Some(b - a)
      _ => None
    }
  }

  // Points held level (true) or plumb: a distance between them has a side too.
  let aligned : Map[(Int32, Int32), (Bool, Bool)] = Map([])
  fn align(p : Int32, q : Int32, level : Bool) {
    let (l, u) = aligned.get((p, q)).unwrap_or((false, false))
    aligned[(p, q)] = (l || level, u || !level)
  }

  for c in self.constraints {
    if !c.driven {
      match c.kind {
        HorizontalPoints(p~, q~) => {
          align(p, q, true)
          align(q, p, true)
        }
        VerticalPoints(p~, q~) => {
          align(p, q, false)
          align(q, p, false)
        }
        _ => ()
      }
    }
  }
  for c in self.constraints {
    match c.kind {
      Distance(p~, q~, value~) if value.abs() <= TOL && !c.driven =>
        if now(p, q) is Some(d) &&
          d.len() <= TOL &&
          was(p, q) is Some(w) &&
          aligned.get((p, q)) is Some((level, plumb)) &&
          ((level && w.x < -TOL) || (plumb && w.y < -TOL)) {
          c.kind = Distance(p=q, q=p, value~)
        }
      DistanceX(p~, q~, value~) if value.abs() <= TOL =>
        if now(p, q) is Some(d) &&
          d.x.abs() <= TOL &&
          was(p, q) is Some(w) &&
          w.x < -TOL {
          c.kind = DistanceX(p=q, q=p, value~)
        }
      DistanceY(p~, q~, value~) if value.abs() <= TOL =>
        if now(p, q) is Some(d) &&
          d.y.abs() <= TOL &&
          was(p, q) is Some(w) &&
          w.y < -TOL {
          c.kind = DistanceY(p=q, q=p, value~)
        }
      _ => ()
    }
  }
}
