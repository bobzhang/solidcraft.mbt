// The solve: split the equations into components, minimise each, and count what
// stays free. Ported from `solve_inner` in `crates/sketch/src/solver.rs`.

///|
#derive(Eq, Debug)
pub(all) enum SolveStatus {
  /// Every constraint holds.
  Solved
  /// The constraints conflict, or the solver could not satisfy them; the
  /// geometry is as it was before.
  Failed
}

///|
/// How much a solve finds out besides whether it succeeds.
#derive(Eq, Debug)
pub(all) enum Analysis {
  /// Freedoms and redundant constraints.
  Full
  /// Freedoms.
  Freedom
  /// Nothing: a solve that is failing gives up sooner.
  StatusOnly
}

///|
#derive(Eq, Debug)
pub(all) struct SolveReport {
  status : SolveStatus
  /// The freedoms left, counting where each infinite line's points sit on it.
  dof : Int32
  /// Of `dof`, the points of infinite lines that slide along them moving nothing.
  sliding : Int32
  iterations : Int32
  /// The largest residual (mm).
  max_residual : Double
  /// The constraints a failed solve leaves violated, and the ones in `folded`.
  failing : Array[String]
  /// The tangencies that would turn an arc over, or, after a value edit that
  /// only solves so, the constraints whose orientation changed.
  folded : Array[String]
  /// The components a value edit solved in steps from their old values.
  continuations : Int32
  /// Per point and per curve: is it fully fixed?
  point_determined : Array[Bool]
  curve_determined : Array[Bool]
  /// Constraints that only say what the ones before them say. Only from a full
  /// analysis, in components of at most a few hundred unknowns.
  redundant : Array[String]
  /// The unknowns of the largest component past `MAX_COMPONENT_VARS`.
  oversized : Int32?
  /// Whether that component holds a group, which joins to its axis every member
  /// another constraint also reads.
  oversized_group : Bool
  /// The solve of the 3D constraints, which only `Sketch::follow_parameters` does, for a
  /// sketch with drawn 3D curves. Neither its freedoms nor its failures are counted above.
  wires : WireReport?
}

///|
pub fn SolveReport::ok(self : SolveReport) -> Bool {
  self.status is Solved
}

///|
/// Solved, with nothing turned over: what a value edit should accept.
pub fn SolveReport::keeps_orientation(self : SolveReport) -> Bool {
  self.ok() && self.folded.is_empty()
}

///|
/// The freedoms to show: not where the points of an infinite line sit on it, and those of the
/// drawn 3D curves too.
pub fn SolveReport::shown_dof(self : SolveReport) -> Int32 {
  let flat = if self.dof > self.sliding { self.dof - self.sliding } else { 0 }
  match self.wires {
    Some(wires) => flat + wires.dof
    None => flat
  }
}

///|
pub fn SolveReport::fully_constrained(self : SolveReport) -> Bool {
  self.shown_dof() == 0
}

///|
/// Why a solve failed or turned something over: the constraints that would turn,
/// or else `conflict` of the ones still violated, separated by commas.
pub fn SolveReport::failure(
  self : SolveReport,
  conflict : (String) -> String,
) -> String {
  if self.oversized is Some(n) {
    let joined = "the sketch joins \{n} unknowns (point coordinates and radii) in one connected group, more than the \{MAX_COMPONENT_VARS} the solver takes at once"
    return if self.oversized_group {
      "\{joined}; a sketch group joins to its axis every point of it that another constraint also holds: constrain fewer of its points, fix both ends of its axis, or ungroup it"
    } else {
      "\{joined}; a pattern joins all its copies: make fewer copies, or split them over several patterns or sketches"
    }
  }
  if self.folded.is_empty() {
    conflict(self.failing.join(", "))
  } else {
    "the new values would flip the sketch over (\{self.folded.join(", ")} would change orientation)"
  }
}

///|
/// Move the sketch's points and radii so that every constraint holds, as little
/// as may be; on failure nothing moves.
pub fn Sketch::solve(self : Sketch) -> SolveReport {
  self.solve_with()
}

///|
/// `solve`, holding the points and radii of `hold`. `reference` is where the
/// points were before they were dragged, which says what arc each fillet was and
/// which side and turn each point the constraints pin down keeps. `budget` is
/// work shared with other solves, the steps of a drag frame (`Budget::frame`).
pub fn Sketch::solve_with(
  self : Sketch,
  hold~ : Hold = Hold::none(),
  reference? : Array[@values.Vec2],
  analysis~ : Analysis = Full,
  budget~ : Budget = Budget::full(),
) -> SolveReport {
  solve_sensed(self, hold, reference, analysis, budget~)
}

///|
/// The unknowns joined by the equations that read them together.
fn join_unknowns(equations : Array[Equation], n : Int32) -> Array[Int32] {
  let parent = Array::makei(n, i => i)
  for e in equations {
    for v in e.vars {
      @union_find.union(parent, e.vars[0], v)
    }
  }
  parent
}

///|
/// Find lines mirrored about an axis whose lengths the solve changed though
/// nothing asked it to, and solve again from where they keep them. The
/// iterations taken, and the residual left when the lengths could be kept.
fn State::keep_symmetry_lengths(
  self : State,
  equations : Array[Equation],
  vars : Array[Int32],
  x0 : Array[Double],
  col : Array[Int32],
  give_up : Bool,
  edit : ValueEdit?,
  budget : Budget,
) -> (Int32, Double?) {
  let lines : Array[(Int32, Int32, Int32)] = []
  fn mirrored(line : Int32, other : Int32, axis : Int32) {
    if !lines.any(l => l.0 == line) {
      lines.push((line, other, axis))
    }
  }

  for e in equations {
    if e.block is User(_, SymmetricLines(a~, b~, l~)) {
      mirrored(a, b, l)
      mirrored(b, a, l)
    }
  }
  if lines.is_empty() {
    return (0, None)
  }
  lines.sort_by_key(l => l.0)
  let before = self.at(x0)
  fn free(p : Int32) -> Int32 {
    let v = self.lay.var_of(p)
    if v >= 0 && col[v] >= 0 {
      v
    } else {
      -1
    }
  }

  let moves : Array[(Int32, @values.Vec2)] = []
  let held = []
  for entry in lines {
    let (line, other, axis) = entry
    guard self.sk.curves.get(line) is Some({ kind: Line(a=p, b=q), .. }) &&
      self.sk.is_line(other) &&
      self.sk.is_line(axis) else {
      continue
    }
    let (s0, s1) = before.line(line)
    let (n0, n1) = self.line(line)
    let len = s0.dist(s1)
    if !(@values.is_finite(len) && len > 0.0) ||
      (n0.dist(n1) - len).abs() <= 1.0e-12 * len {
      continue
    }
    let (m0, m1) = self.line(other)
    let (o, e) = self.line(axis)
    let support = match mirror_target(m0, m1, o, e) {
      Some(t) => Some(t)
      None => (n1 - n0).normalized().map(d => (n0, d))
    }
    guard support is Some((anchor, direction)) else { continue }
    if direction.cross((s1 - s0).scale(1.0 / len)).abs() <= 1.0e-12 {
      continue
    }
    let (vp, vq) = (free(p), free(q))
    guard line_on_support(s0, s1, (vp >= 0, vq >= 0), anchor, direction)
      is Some((np, nq)) else {
      continue
    }
    if np is Some(at) {
      moves.push((vp, at))
    }
    if nq is Some(at) {
      moves.push((vq, at))
    }
    held.push(Length(l=line, value=len))
  }
  if held.is_empty() {
    return (0, None)
  }
  let first = vars.map(v => self.x[v])
  let flips = match edit {
    Some(e) => e.flipped(self)
    None => []
  }
  for m in moves {
    self.set_point(m.0, m.1)
  }
  let more = equations.copy()
  for kind in held {
    let block = User(-1, kind)
    more.push({ block, vars: block_vars(self.sk, self.lay, block).0, })
  }
  let (its, r) = self.minimise_in(more, vars, col, budget, give_up)
  if r < ACCEPT &&
    (
      edit is None ||
      (edit is Some(e) && e.flipped(self).all(ci => flips.contains(ci)))
    ) {
    return (its, Some(r))
  }
  for i, v in vars {
    self.x[v] = first[i]
  }
  (its, None)
}

///|
/// Constraints whose curves shrank to nothing: an angle of a line without a
/// length, a tangency of a circle without a radius. They are named in
/// `failing` or `named`, and true is returned when there is one.
fn State::find_collapsed(
  self : State,
  equations : Array[Equation],
  failing : Array[String],
  named : Array[String],
) -> Bool {
  let sk = self.sk
  let rest = sk.at_rest()
  fn collapsed_line(l : Int32) {
    let (a, b) = self.line(l)
    let original = if sk.is_line(l) {
      let (a, b) = rest.line(l)
      a.dist(b)
    } else {
      1.0
    }
    a.dist(b) < ACCEPT * original
  }

  let mut degenerate = false
  for e in equations {
    guard e.block.constraint() is Some(ci) && sk.constraints.get(ci) is Some(c) else {
      continue
    }
    match c.kind {
      Angle(a~, b~, ..) if collapsed_line(a) || collapsed_line(b) => {
        add_id(failing, c.id)
        degenerate = true
      }
      LineAngle(l~, ..) if collapsed_line(l) => {
        add_id(failing, c.id)
        degenerate = true
      }
      Tangent(a~, b~) => {
        fn collapsed(cv : Int32) {
          !sk.is_line(cv) && !sk.is_freeform(cv) && self.round(cv).1 < ACCEPT
        }

        let gone = collapsed(a) || collapsed(b)
        let touch = []
        if e.block is TangentAt(_, _, _) {
          self.residuals(c.kind, touch)
        }
        if gone || touch.any(v => !(v.abs() < ACCEPT)) {
          add_id(named, c.id)
        }
        degenerate = degenerate || gone
      }
      _ => ()
    }
  }
  degenerate
}

///|
fn add_id(ids : Array[String], id : String) -> Unit {
  if !ids.contains(id) {
    ids.push(id)
  }
}

///|
/// Turn each arc whose sweep dimension has the other sign round.
fn Sketch::orient_swept_arcs(self : Sketch) -> Array[(Curve, CurveKind, Bool)] {
  let before = []
  for constraint in self.constraints {
    guard constraint is { driven: false, kind: ArcSweep(c~, value~), .. } else {
      continue
    }
    guard self.curves.get(c) is Some(curve) else { continue }
    if @values.is_finite(value) &&
      curve.kind is Arc(..) &&
      curve.reversed != (value < 0.0) {
      before.push((curve, curve.kind, curve.reversed))
      self.swap_arc_ends(c)
    }
  }
  before
}

///|
fn solve_inner(
  sk : Sketch,
  hold : Hold,
  reference : Array[@values.Vec2]?,
  analysis : Analysis,
  budget : Budget,
  edited? : Edited,
) -> SolveReport {
  if cancelled() {
    return {
      status: Failed,
      dof: 0,
      sliding: 0,
      iterations: 0,
      max_residual: @double.max_value,
      failing: [],
      folded: [],
      continuations: 0,
      point_determined: [],
      curve_determined: [],
      redundant: [],
      oversized: None,
      oversized_group: false,
      wires: None,
    }
  }
  sk.prune_patterns()
  sk.prune_groups() |> ignore
  sk.refresh_pattern_shapes()
  sk.place_pierced_points()
  let orientation_before = sk.orient_swept_arcs()
  let lay = layout(sk, hold)
  let x0 = initial_x(sk, lay)
  let s : State = { sk, lay, x: x0.copy(), }
  let on_curve = points_on_curves(sk)
  let (equations, reads_constant) = build_equations(sk, lay, on_curve)
  // Group members nothing else reads are placed after the solve.
  let (equations, reads_constant, left_out) = carry(
    sk, lay, equations, reads_constant,
  )
  let n_points = sk.points.length()
  let carried = left_out.point_mask(n_points)
  let slides = Array::make(n_points, false)
  let offset_fixed = Array::make(n_points, false)
  let candidates : Map[Int32, (Int32, Int32)] = Map([])
  if !(analysis is StatusOnly) {
    let read = Array::make(lay.n, false)
    for e in equations {
      for v in e.vars {
        read[v] = true
      }
    }
    for candidate in slide_candidates(sk, lay, carried) {
      let v = lay.var_of(candidate.0)
      candidates[v] = candidate
      // What no equation reads slides; the others are judged below.
      if !read[v] && !read[v + 1] {
        slides[candidate.0] = true
      }
    }
  }
  // A drag step solves against its reference and moves only held points; any
  // other solve applies edits.
  let edits = reference is None || edited is Some(_)
  let start = s.seed_start(
    x0, equations, on_curve, reference, edits, carried, budget,
  )

  // Components, in the order of their first unknown.
  let parent = join_unknowns(equations, lay.n)
  let place = Array::make(lay.n, -1)
  let components : Array[(Array[Int32], Array[Int32])] = []
  for v in 0..<lay.n {
    let root = @union_find.find(parent, v)
    if place[root] < 0 {
      place[root] = components.length()
      components.push(([], []))
    }
    components[place[root]].0.push(v)
  }
  let constants = []
  for i, e in equations {
    if e.vars.is_empty() {
      constants.push(e)
    } else {
      components[place[@union_find.find(parent, e.vars[0])]].1.push(i)
    }
  }
  let solvable = []
  let mut oversized = None
  let mut oversized_group = false
  for c in components {
    let (vars, indices) = c
    let size = vars.length()
    if indices.is_empty() {
      continue
    }
    if size <= MAX_COMPONENT_VARS {
      solvable.push((vars, indices, indices.map(i => equations[i])))
    } else if oversized is Some(most) && most > size {
      ()
    } else {
      oversized = Some(size)
      oversized_group = indices.any(i => {
        equations[i].block
        is (Frame(..) | FrameLength(..) | FrameRadius(..) | Carried(_))
      })
    }
  }
  let col = Array::make(lay.n, -1)
  let give_up = analysis is StatusOnly
  let mut iterations = 0
  let mut continuations = 0
  let folded = []
  for c in solvable {
    let (vars, _, sub) = c
    columns(col, vars, vars)
    let mut residual = max_abs(s.evaluate(sub).0)
    if !(residual < TOL) {
      let (its, r) = s.solve_component(sub, vars, col, start, budget, give_up)
      iterations += its
      residual = r
    }
    let edit = match edited {
      Some(e) => s.at(x0).value_edit(sub, e.old)
      None => None
    }
    let mut report_flips = false
    if edit is Some(edit) &&
      !edit.holds(residual, s) &&
      edit.starts_solved(s.at(x0), sub) {
      if edit.continuable() {
        continuations += 1
        let jumped = vars.map(v => s.x[v])
        for v in vars {
          s.x[v] = x0[v]
        }
        let (its, reached) = s.continue_values(sub, vars, col, edit, budget)
        iterations += its
        let mut done = reached
        if !done {
          // From the last step that held, in one jump.
          let (its, r) = s.minimise_in(sub, vars, col, budget, false)
          iterations += its
          done = edit.holds(r, s)
        }
        if done {
          residual = 0.0
        } else {
          for i, v in vars {
            s.x[v] = jumped[i]
          }
        }
      }
      report_flips = true
    }
    let (its, kept) = s.keep_symmetry_lengths(
      sub, vars, x0, col, give_up, edit, budget,
    )
    iterations += its
    if kept is Some(r) {
      residual = r
    }
    if report_flips && residual < ACCEPT && edit is Some(edit) {
      for ci in edit.flipped(s) {
        if sk.constraints.get(ci) is Some(c) {
          add_id(folded, c.id)
        }
      }
    }
    columns(col, [], vars)
  }

  left_out.place(s)
  let analysis = if cancelled() { StatusOnly } else { analysis }
  let mut max_residual = if oversized is Some(_) {
    @double.max_value
  } else {
    left_out.implied_residual(s)
  }
  let failing = []
  let named = []
  let redundant = []
  fn check(sub : Array[Equation]) {
    let (r, owner) = s.evaluate(sub)
    max_residual = fmax(max_residual, max_abs(r))
    for row, v in r {
      if !(v.abs() < ACCEPT) &&
        sub[owner[row]].block.constraint() is Some(ci) &&
        sk.constraints.get(ci) is Some(c) {
        add_id(failing, c.id)
      }
    }
    r.length()
  }

  let det = Array::make(lay.n, false)
  let mut rank = if analysis is StatusOnly {
    0
  } else {
    left_out.settle_constant(lay, det)
  }
  let mut degenerate = false
  let pose = s.lifted().unwrap_or(s)
  for c in solvable {
    let (vars, indices, sub) = c
    let rows = check(sub)
    if s.find_collapsed(sub, failing, named) {
      degenerate = true
    }
    if analysis is StatusOnly {
      continue
    }
    // A component that reads nothing fixed moves as a whole: judge the rest of
    // it against one of its points.
    let floating = indices.all(i => !reads_constant[i])
    let anchor = if floating && lay.is_point(vars[0]) { vars[0] } else { -1 }
    let pins = pose.pinned(sub, vars, anchor)
    let mut comp_rank = 0
    let rest = []
    for i, v in vars {
      if pins[i] {
        comp_rank += 1
      } else if anchor < 0 || (v != anchor && v != anchor + 1) {
        rest.push(v)
      }
    }
    columns(col, rest, vars)
    let reading = equations_reading(sub, rest)
    let (_, j, _) = pose.local_system(reading, col, rest.length())
    let reduced = @linalg.Reduced::of(j, 1.0e-7)
    let (rest_det, rest_rank) = if j.rows > 0 {
      reduced.determined()
    } else {
      (Array::make(rest.length(), false), 0)
    }
    let mut near = pose.nearby(
      reading, rest, col, j, rest_det, rest_rank, false,
    )
    comp_rank += rest_rank
    rank += comp_rank
    if analysis is Full &&
      rows > comp_rank &&
      vars.length() <= MAX_REDUNDANCY_VARS {
      let (dependent, _) = pose.dependent_blocks(sub, vars, -1)
      for i, d in dependent {
        if d &&
          sub[i].block.constraint() is Some(ci) &&
          sk.constraints.get(ci) is Some(c) {
          add_id(redundant, c.id)
        }
      }
    }
    for i, v in vars {
      let k = index_in(rest, v)
      let fixed = if k >= 0 { rest_det[k] } else { pins[i] }
      det[v] = fixed && !(anchor >= 0 && lay.is_point(v))
    }
    // The group members left out that follow an axis of this component.
    let frames = left_out.in_component(lay, vars)
    if !frames.is_empty() {
      let cols = rest.length()
      let here : Freedoms = { pose, reduced, col, cols, }
      let (added, still_while_turning) = here.settle(frames, anchor >= 0, det)
      rank += added
      if near is None && still_while_turning {
        near = pose.nearby(reading, rest, col, j, rest_det, rest_rank, true)
      }
      if near is Some(n) {
        let there : Freedoms = {
          pose: pose.at(n.x),
          reduced: n.reduced,
          col,
          cols,
        }
        there.unsettle(frames, det)
      }
    }
    let here = []
    for v in vars {
      if candidates.get(v) is Some((p, l)) {
        here.push((p, l, v))
      }
    }
    if !here.is_empty() {
      pose.judge_slides(
        {
          equations: reading,
          vars,
          rest,
          col,
          j,
          reduced,
          rest_det,
          rest_rank,
          anchor,
          near,
        },
        here,
        slides,
        offset_fixed,
      )
    }
    if near is Some(n) {
      for i, v in rest {
        if !n.determined[i] {
          det[v] = false
        }
      }
    }
    columns(col, [], vars)
  }
  if !constants.is_empty() {
    check(constants) |> ignore
  }
  if degenerate {
    max_residual = fmax(max_residual, 1.0)
  }

  let closed = s.close_splines()
  if closed is Refused {
    max_residual = fmax(max_residual, 1.0)
  }

  let status = if max_residual < ACCEPT { Solved } else { Failed }
  if status is Failed {
    for id in named {
      add_id(failing, id)
    }
    for entry in orientation_before.rev() {
      let (curve, kind, reversed) = entry
      curve.kind = kind
      curve.reversed = reversed
    }
  } else {
    for i, p in sk.points {
      if lay.var_of(i) >= 0 {
        p.pos = s.p(i)
      }
    }
    if closed is Closed(places) {
      for i, p in sk.points {
        p.pos = places[i]
      }
    }
    for i, c in sk.curves {
      let v = lay.radius_var(i)
      if v >= 0 {
        let r = fmax(s.x[v].abs(), 1.0e-9)
        match c.kind {
          Circle(c=centre, ..) => c.kind = Circle(c=centre, r~)
          Ellipse(c=centre, m~, ..) => c.kind = Ellipse(c=centre, m~, r~)
          _ => ()
        }
      }
    }
  }
  for id in folded {
    add_id(failing, id)
  }
  sk.refresh_driven_dimensions()

  let (dof, point_determined, curve_determined) = if analysis is StatusOnly {
    (0, [], [])
  } else {
    fn fixed(v : Int32) {
      v < 0 || det[v]
    }

    fn point_fixed(p : Int32) {
      let v = lay.var_of(p)
      v < 0 || (det[v] && det[v + 1])
    }

    let points = Array::makei(n_points, point_fixed)
    let curves = sk.curves.mapi((i, c) => {
      c.kind
      .point_ids()
      .all(p => {
        // An infinite line is where it is although a point slides along it.
        point_fixed(p) ||
        (c.infinite && c.kind is Line(..) && slides[p] && offset_fixed[p])
      }) &&
      fixed(lay.radius_var(i))
    })
    (lay.n - rank, points, curves)
  }
  let mut slid = 0
  if status is Solved {
    for slides in slides {
      if slides && slid < dof {
        slid += 1
      }
    }
  }
  {
    status,
    dof,
    sliding: slid,
    iterations,
    max_residual: if @values.is_finite(max_residual) {
      max_residual
    } else {
      @double.max_value
    },
    failing,
    folded,
    continuations,
    point_determined,
    curve_determined,
    redundant,
    oversized,
    oversized_group,
    wires: None,
  }
}
