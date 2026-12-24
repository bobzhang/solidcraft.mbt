// The solve of the constraints among the points of drawn 3D curves, in a pass of its own
// after the planar sketch: the planar solve never sees them and they never move planar
// geometry. Points made coincident are one unknown, and a fixed point is a constant. The
// rest is solved group by connected group with Levenberg–Marquardt, over exact
// derivatives. Ported from `crates/sketch/src/wire_solve.rs`, with `apply_wire_values`
// and the end of `solve_sketch_once` in `crates/doc/src/document.rs`.

///|
/// Every residual below this ends the solve, in millimetres.
const WIRE_TOL : Double = 1.0e-10

///|
const MAX_WIRE_ITERS : Int32 = 200

///|
/// Most unknowns in one connected group.
const MAX_WIRE_VARS : Int32 = 1500

///|
/// Most equations in one connected group.
const MAX_WIRE_ROWS : Int32 = 3000

///|
/// The multiply-adds one solve may spend on its linear systems and its count of freedoms.
const WIRE_WORK : Double = 4.0e9

///|
/// The most a point moves in one step, as a share of the size of its group: a line is
/// turned in small steps, and not sent straight off, which stretches it.
const MAX_WIRE_STEP : Double = 0.05

///|
/// Most times one run nudges a start that stalls.
const MAX_NUDGES : Int32 = 3

///|
/// How the solve of the 3D constraints went. Neither its freedoms nor its failures are in
/// the report of the planar sketch.
#derive(Eq, Debug)
pub(all) struct WireReport {
  /// Every 3D constraint holds.
  ok : Bool
  /// The freedoms left to the drawn 3D points. Zero from a solve that did not count them.
  dof : Int32
  /// The constraints that a failed solve leaves violated.
  failing : Array[String]
  /// The unknowns of a connected group too large to solve, and its equations.
  oversized : Int32?
  oversized_rows : Int32?
  /// The work ran out: the groups left are where they were, and none of their
  /// constraints is said to conflict.
  out_of_time : Bool
  /// The count ran out of work: `dof` has some groups as if nothing constrained them.
  uncounted : Bool
  /// The driving constraints held to something whose place `WirePlaces` did not have. When
  /// `Sketch::follow_wires` finds one it leaves all the 3D curves and constraints as they
  /// were saved. The original always knows these places.
  unplaced : Array[String]
  /// The dimensions that only measure, but something whose place `WirePlaces` did not
  /// have: they keep the values they were saved with.
  unmeasured : Array[String]
}

///|
/// Why it failed, in the words a refused edit uses; `conflict` words the list of the
/// constraints left violated.
pub fn WireReport::failure(
  self : WireReport,
  conflict : (String) -> String,
) -> String {
  if !self.unplaced.is_empty() {
    return "the 3D constraints \{self.unplaced.join(", ")} are held to geometry whose place is not known here"
  }
  if self.oversized is Some(n) {
    let rows = self.oversized_rows.unwrap_or(0)
    return "the 3D sketch joins \{n} unknowns (3D point coordinates) and \{rows} constraint equations in one connected group, more than the \{MAX_WIRE_VARS} unknowns or \{MAX_WIRE_ROWS} equations the 3D solver takes at once: split the 3D curves over several sketches"
  }
  if self.failing.is_empty() && self.out_of_time {
    return "the 3D sketch is too large to solve in time: split its 3D curves over several sketches"
  }
  conflict(self.failing.join(", "))
}

///|
/// Does the sketch have drawn 3D curves, which a solve could move.
pub fn Sketch::has_drawn_wires(self : Sketch) -> Bool {
  self.wires.any(w => w.link is None && w.saved is { "fit": Array([_, ..]), .. })
}

///|
/// Give the 3D dimensions and the 3D points placed by expressions their values from the
/// design's parameters, and solve the 3D constraints. Call it after the planar solve; it
/// never moves planar geometry. `values` is as for `Sketch::apply_values`, which leaves
/// these to this function.
///
/// When a driving constraint is held to something `places` does not have, nothing changes
/// and the report has it in `unplaced`. A solve that fails does not raise: its report says
/// so, and the curves of the constraints that failed are where they were. When it raises,
/// the sketch is as it was. A curve taken from the model is where it was saved.
///
/// Give the report to `Sketch::unfollowed`.
pub fn Sketch::follow_wires(
  self : Sketch,
  values : Map[String, @expr.Value],
  places~ : WirePlaces = WirePlaces::default(),
  count~ : Bool = true,
) -> WireReport raise SketchError {
  let next = self.copy()
  let unplaced = next.apply_wire_values(values, places)
  if !unplaced.is_empty() {
    return { ..WireReport::new(), ok: false, unplaced, }
  }
  let report = next.solve_wires(places~, count~)
  self.become(next)
  report
}

///|
/// Give the 3D dimensions and points their values, without a solve; or, when constraints
/// are held to something `places` does not have, only say which.
fn Sketch::apply_wire_values(
  self : Sketch,
  values : Map[String, @expr.Value],
  places : WirePlaces,
) -> Array[String] raise SketchError {
  if self.wire_constraints.is_empty() {
    return []
  }
  let space = self.in_space(places)
  let unplaced = space.unplaced()
  if !unplaced.is_empty() {
    return unplaced
  }
  let scale = design_scale(values)
  for i, entry in space.laws {
    if entry.param is Some(name) && !entry.driven {
      guard values.get(name) is Some(value) else {
        raise Invalid("unknown parameter `\{name}`")
      }
      let kind : @expr.Kind = if entry.law.is_angle() { Angle } else { Length }
      let v = value.to_kind(kind) catch { e => raise Invalid(e.to_string()) }
      if entry.law.value() is Some(was) && v != was {
        self.wire_constraints[i] = self.wire_constraints[i].with_number(
          "value",
          Json::number(v),
        )
      }
    }
    if entry.law is Fix3(at~, ..) && entry.exprs is [x, y, z] {
      let value = (e : String?, keep : Double) => {
        match e {
          Some(e) =>
            worked_out(values, e, Length, scale) catch {
              why => raise Invalid(why.to_string())
            }
          None => keep
        }
      }
      let to = @values.vec3(value(x, at.x), value(y, at.y), value(z, at.z))
      if to != at {
        // Saved numbers are finite; the rest is checked with all the others below.
        if !to.is_finite() {
          raise Invalid("invalid value: \{entry.id}: 3D point out of range")
        }
        self.wire_constraints[i] = self.wire_constraints[i].with_number(
          "at",
          to.to_json(),
        )
      }
    }
  }
  { ..space, laws: self.wire_constraints.map(c => c.space_law(places)), }.validate_all() catch {
    Invalid(why) => raise Invalid("invalid value: \{why}")
    other => raise other
  }
  []
}

///|
/// Is it held to a plane of the model or to planar geometry whose place is not known.
fn SpaceSketch::is_unplaced(self : SpaceSketch, law : WireLaw) -> Bool {
  !law.is_resolved() || (self.plane is None && self.names_flat(law))
}

///|
/// The driving constraints that are.
fn SpaceSketch::unplaced(self : SpaceSketch) -> Array[String] {
  self.laws.filter_map(entry => {
    if !entry.driven && self.is_unplaced(entry.law) {
      Some(entry.id)
    } else {
      None
    }
  })
}

///|
/// Do all the driving 3D constraints hold as the curves are now.
pub fn Sketch::wire_constraints_hold(
  self : Sketch,
  places~ : WirePlaces = WirePlaces::default(),
) -> Bool raise SketchError {
  let space = self.in_space(places)
  space.laws.all(entry => {
    entry.driven ||
    (
      entry.law.is_resolved() &&
      space.operands(entry.law) is Some(at) &&
      within_accept(entry.law.residuals_at(at.map(o => o.1.at())))
    )
  })
}

///|
fn WireReport::new() -> WireReport {
  {
    ok: true,
    dof: 0,
    failing: [],
    oversized: None,
    oversized_rows: None,
    out_of_time: false,
    uncounted: false,
    unplaced: [],
    unmeasured: [],
  }
}

///|
/// What a constraint reads, for the solve: one of the drawn points, or a fixed place.
priv enum SolveRef {
  Slot(Int32)
  Place(@values.Vec3)
}

///|
/// A driving constraint with what it reads.
priv struct WireTie {
  id : String
  law : WireLaw
  refs : Array[SolveRef]
}

///|
/// A point of a group's constraint: an unknown, or a constant.
priv enum BlockPoint {
  Var(Int32)
  Const(@values.Vec3)
}

///|
/// One constraint of a group.
priv struct WireBlock {
  /// None for what only keeps the middle point of a fillet's arc between its ends, so that
  /// it cannot slide along the circle or fall onto an end.
  tie : (String, WireLaw)?
  points : Array[BlockPoint]
  /// The unknowns it reads, each once, in the order its derivatives have them.
  vars : Array[Int32]
}

///|
fn WireBlock::new(
  tie : (String, WireLaw)?,
  points : Array[BlockPoint],
) -> WireBlock {
  let vars = []
  for p in points {
    if p is Var(v) && !vars.contains(v) {
      vars.push(v)
    }
  }
  { tie, points, vars, }
}

///|
/// The point `v` of the unknowns `x`.
fn unknown_at(x : Array[Double], v : Int32) -> @values.Vec3 {
  @values.vec3(x[3 * v], x[3 * v + 1], x[3 * v + 2])
}

///|
fn BlockPoint::at(self : BlockPoint, x : Array[Double]) -> @values.Vec3 {
  match self {
    Var(v) => unknown_at(x, v)
    Const(at) => at
  }
}

///|
fn WireBlock::in_mm(self : WireBlock) -> Bool {
  match self.tie {
    Some((_, law)) => law.in_mm()
    None => true
  }
}

///|
fn[T : Num] WireBlock::residuals_of(
  self : WireBlock,
  at : Array[V3[T]],
  out : Array[T],
) -> Unit {
  match self.tie {
    Some((_, law)) => law.residuals(at, out)
    None =>
      if at is [s, m, e, ..] {
        out.push(arc_midpoint3(s, m, e))
      } else {
        out.push(T::num(@double.not_a_number))
      }
  }
}

///|
fn WireBlock::rows(self : WireBlock) -> Int32 {
  let out : Array[Double] = []
  self.residuals_of(self.points.map(_ => V3::of(@values.vec3_zero)), out)
  out.length()
}

///|
fn WireBlock::residuals(
  self : WireBlock,
  x : Array[Double],
  out : Array[Double],
) -> Unit {
  self.residuals_of(self.points.map(p => V3::of(p.at(x))), out)
}

///|
/// Its residuals with their derivatives by `vars`, three of each.
fn WireBlock::jacobian(self : WireBlock, x : Array[Double]) -> Array[Dual] {
  let at : Array[V3[Dual]] = self.points.map(p => {
    match p {
      Var(v) => {
        let q = unknown_at(x, v)
        let k = 3 * self.vars.search(v).unwrap_or(0)
        {
          x: Dual::unknown(q.x, k),
          y: Dual::unknown(q.y, k + 1),
          z: Dual::unknown(q.z, k + 2),
        }
      }
      Const(q) => V3::of(q)
    }
  })
  let out = []
  self.residuals_of(at, out)
  out
}

///|
fn WireBlock::holds(self : WireBlock, x : Array[Double]) -> Bool {
  let r = []
  self.residuals(x, r)
  within_accept(r)
}

///|
/// The columns of its derivatives.
fn WireBlock::columns(self : WireBlock) -> Array[Int32] {
  let out = []
  for v in self.vars {
    for axis in 0..<3 {
      out.push(3 * v + axis)
    }
  }
  out
}

///|
fn all_hold(blocks : Array[WireBlock], x : Array[Double]) -> Bool {
  blocks.all(b => b.holds(x))
}

///|
fn block_names(blocks : Array[WireBlock]) -> Array[String] {
  blocks.filter_map(b => b.tie.map(t => t.0))
}

///|
/// Solve the 3D constraints, moving the points of drawn 3D curves. With `hold` that point
/// stays where it is when the constraints allow; otherwise it moves like any other. With
/// `count` the freedoms left are counted. A constraint held to something `places` does not
/// have fails. What fails leaves its points where they were. Dimensions that only measure
/// take what they measure.
pub fn Sketch::solve_wires(
  self : Sketch,
  places~ : WirePlaces = WirePlaces::default(),
  hold? : WirePoint,
  count~ : Bool = true,
) -> WireReport raise SketchError {
  let space = self.in_space(places)
  let mut ok = true
  let mut dof = 0
  let failing : Array[String] = []
  let mut oversized : (Int32, Int32)? = None
  let mut out_of_time = false
  let mut uncounted = false
  let mut unmeasured : Array[String] = []
  let report = () => {
    ok,
    dof,
    failing,
    oversized: oversized.map(o => o.0),
    oversized_rows: oversized.map(o => o.1),
    out_of_time,
    uncounted,
    unplaced: [],
    unmeasured,
  }
  // Every point of every drawn curve, curve by curve.
  let first : Map[String, Int32] = Map([])
  let positions : Array[@values.Vec3] = []
  for w in space.curves {
    if w.is_drawn() {
      first[w.id] = positions.length()
      positions.append(w.fit)
    }
  }
  if space.laws.all(c => c.driven) {
    if count {
      dof = positions.length() * 3
    }
    unmeasured = self.measure_driven_wires(places)
    return report()
  }
  let slot = (p : WirePoint) => {
    match (first.get(p.wire), space.spatial.get(p.wire)) {
      (Some(s), Some(w)) if p.index >= 0 && p.index < w.fit.length() =>
        Some(s + p.index)
      _ => None
    }
  }
  let ties : Array[WireTie] = []
  for entry in space.laws {
    if entry.driven {
      continue
    }
    let refs = if entry.law.is_resolved() {
      space
      .operands(entry.law)
      .map(at => {
        at.map(o => {
          match (o.1, slot(o.0)) {
            (Moving(_), Some(s)) => Slot(s)
            (at, _) => Place(at.at())
          }
        })
      })
    } else {
      None
    }
    match refs {
      Some(refs) => ties.push({ id: entry.id, law: entry.law, refs, })
      None => {
        ok = false
        failing.push(entry.id)
      }
    }
  }
  // Points made coincident are one: classes of points, each one unknown or a constant.
  let parent = Array::makei(positions.length(), i => i)
  for tie in ties {
    if tie is { law: Coincident3(_), refs: [Slot(a), Slot(b)], .. } {
      @union_find.union(parent, a, b)
    }
  }
  let class_ = Array::makei(positions.length(), s => @union_find.find(parent, s))
  let held = hold.bind(slot)
  let held_class = held.map(h => class_[h])
  // Where each class starts: where it is fixed, else where the held point is, else where
  // its first point is.
  let start : Map[Int32, @values.Vec3] = Map([])
  for s, c in class_ {
    if !start.contains(c) {
      start[c] = positions[s]
    }
  }
  if held is Some(h) {
    start[class_[h]] = positions[h]
  }
  // Classes that a failure leaves where their points are.
  let failed : Set[Int32] = Set([])
  let fixed : Map[Int32, @values.Vec3] = Map([])
  for tie in ties {
    let (s, at) = match tie {
      { law: Fix3(at~, ..), refs: [Slot(s)], .. } => (s, at)
      {
        law: Coincident3(_),
        refs: [Slot(s), Place(at)]
        | [Place(at), Slot(s)],
        ..
      } => (s, at)
      _ => continue
    }
    let c = class_[s]
    match fixed.get(c) {
      // Points that are joined fixed in different places.
      Some(was) =>
        if dist3(was, at) > ACCEPT {
          ok = false
          failing.push(tie.id)
          failed.insert(c)
        }
      None => {
        fixed[c] = at
        start[c] = at
      }
    }
  }
  // The other constraints, grouped by the free classes they connect.
  let rel = ties.filter(t => !(t.law is (Coincident3(_) | Fix3(_))))
  let classes_of = (tie : WireTie) => {
    tie.refs.filter_map(r => if r is Slot(s) { Some(class_[s]) } else { None })
  }
  let group_parent = Array::makei(positions.length(), i => i)
  for tie in rel {
    let free = classes_of(tie).filter(c => !fixed.contains(c))
    for i in 1..<free.length() {
      @union_find.union(group_parent, free[i - 1], free[i])
    }
  }
  let groups : @sorted_map.SortedMap[Int32, Array[WireTie]] = SortedMap([])
  for tie in rel {
    let classes = classes_of(tie)
    match classes.iter().find_first(c => !fixed.contains(c)) {
      Some(c) => {
        let root = @union_find.find(group_parent, c)
        match groups.get(root) {
          Some(members) => members.push(tie)
          None => groups[root] = [tie]
        }
      }
      // Every point is fixed: it holds or it doesn't.
      None => {
        let at = tie.refs.map(r => {
          match r {
            Slot(s) => start[class_[s]]
            Place(at) => at
          }
        })
        if classes.any(c => failed.contains(c)) ||
          !within_accept(tie.law.residuals_at(at)) {
          ok = false
          failing.push(tie.id)
          for c in classes {
            failed.insert(c)
          }
        }
      }
    }
  }
  let solved : Map[Int32, @values.Vec3] = Map([])
  let work = Ref(0.0)
  // The arcs of fillets, which points a constraint reads by themselves, and the fillets
  // of each group.
  let fillets = space.fillets(ties)
  let pinned = pinned_points(ties)
  let fillets_by_group : Map[Int32, Array[FilletArc]] = Map([])
  for f in fillets {
    let roots = []
    for index in 0..<3 {
      guard slot({ wire: f.arc, index, }) is Some(s) &&
        !fixed.contains(class_[s]) else {
        continue
      }
      let root = @union_find.find(group_parent, class_[s])
      if !roots.contains(root) {
        roots.push(root)
        match fillets_by_group.get(root) {
          Some(list) => list.push(f)
          None => fillets_by_group[root] = [f]
        }
      }
    }
  }
  // Each group's classes, constraints and fixed classes, for a curve that can't be made
  // again below.
  let group_of : Map[Int32, Int32] = Map([])
  let group_vars : Array[Array[Int32]] = []
  let group_names : Array[Array[String]] = []
  let group_reads : Array[Array[Int32]] = []
  // The groups solved, counted once all are: the count must not use up the work a later
  // group needs.
  let to_count : Array[(Array[WireBlock], Array[Double])] = []
  for group_root, members in groups {
    let vars : Array[Int32] = []
    let var_of : Map[Int32, Int32] = Map([])
    let blocks = members.map(tie => {
      let points = tie.refs.map(r => {
        match r {
          Place(at) => Const(at)
          Slot(s) => {
            let c = class_[s]
            match (fixed.get(c), var_of.get(c)) {
              (Some(at), _) => Const(at)
              (None, Some(v)) => Var(v)
              (None, None) => {
                let v = vars.length()
                var_of[c] = v
                vars.push(c)
                Var(v)
              }
            }
          }
        }
      })
      WireBlock::new(Some((tie.id, tie.law)), points)
    })
    let n = vars.length() * 3
    let mut rows = 0
    for b in blocks {
      rows += b.rows()
    }
    for c in vars {
      group_of[c] = group_vars.length()
    }
    let names = block_names(blocks)
    let reads = members
      .iter()
      .flat_map(t => classes_of(t).iter())
      .filter(c => fixed.contains(c))
      .to_array()
    group_vars.push(vars)
    group_names.push(names)
    group_reads.push(reads)
    let fail = () => {
      ok = false
      for c in vars {
        failed.insert(c)
      }
    }
    let too_large = () => {
      if n > MAX_WIRE_VARS || rows > MAX_WIRE_ROWS {
        if !(oversized is Some((m, _)) && m > n) {
          oversized = Some((n, rows))
        }
        fail()
        true
      } else {
        false
      }
    }
    if too_large() {
      continue
    }
    if reads.any(c => failed.contains(c)) {
      failing.append(names)
      fail()
      continue
    }
    let group_fillets = fillets_by_group.get(group_root).unwrap_or([])
    // Each fillet's middle point stays between its ends, unless something else holds it.
    for f in group_fillets {
      let ends = arc_points(f.arc).filter_map(slot).map(s => class_[s])
      guard ends is [_, mid, _] &&
        !pinned.contains({ wire: f.arc, index: 1, }) &&
        held_class != Some(mid) &&
        !fixed.contains(mid) &&
        var_of.contains(mid) else {
        continue
      }
      let points = ends.filter_map(c => {
        match (fixed.get(c), var_of.get(c)) {
          (Some(at), _) => Some(Const(at))
          (None, Some(v)) => Some(Var(v))
          (None, None) => None
        }
      })
      if points.length() == 3 {
        blocks.push(WireBlock::new(None, points))
        rows += 1
      }
    }
    if too_large() {
      continue
    }
    let x0 = []
    for c in vars {
      let p = start[c]
      x0.push(p.x)
      x0.push(p.y)
      x0.push(p.z)
    }
    let hold_var = held_class.bind(c => var_of.get(c))
    let mut end : WireEnd = Diverged
    if hold_var is Some(h) {
      end = solve_wire_group(blocks, x0, hold=h, work)
      if end is Done(x) && !all_hold(blocks, x) {
        end = Diverged
      }
    } else if !all_hold(blocks, x0) &&
      seed_fillets(group_fillets, ties, slot, class_, fixed, start, var_of, x0)
      is Some(seed) {
      match solve_wire_group(blocks, seed, work) {
        Done(x) if !all_hold(blocks, x) => ()
        Diverged => ()
        seeded => end = seeded
      }
    }
    if end is Diverged {
      end = solve_wire_group(blocks, x0, work)
    }
    match end {
      Done(x) =>
        if all_hold(blocks, x) {
          for v, c in vars {
            solved[c] = unknown_at(x, v)
          }
          if count {
            to_count.push((blocks, x))
          }
        } else {
          failing.append(block_names(blocks.filter(b => !b.holds(x))))
          fail()
        }
      Diverged => {
        failing.append(names)
        fail()
      }
      // This group and the ones after it stay where they are.
      OutOfTime => {
        out_of_time = true
        fail()
        work.val = @double.infinity
      }
    }
  }
  let mut rank = 0
  for entry in to_count {
    match group_rank(entry.0, entry.1, work) {
      Some(r) => rank += r
      None => uncounted = true
    }
  }
  if count {
    let free = Set([])
    for c in class_ {
      if !fixed.contains(c) {
        free.insert(c)
      }
    }
    let left = free.length() * 3 - rank
    dof = if left > 0 { left } else { 0 }
  }
  // A group that fails takes its constraints with it.
  let fail_group = (g : Int32) => {
    for c in group_vars[g] {
      failed.insert(c)
    }
    for id in group_names[g] {
      if !failing.contains(id) {
        failing.push(id)
      }
    }
    ok = false
  }
  // Each point goes where its class is, but for the classes that failed, and each curve is
  // made again from its points. A curve that can no longer be made, as an arc whose points
  // are now in a line, fails its group, which stays where it was; the rest is placed again
  // without it.
  for _ in 0..<=group_vars.length() {
    // A group must have used the same fixed points that are written back.
    for _ in 0..<group_vars.length() {
      let mut changed = false
      for g, reads in group_reads {
        if reads.any(c => failed.contains(c)) {
          if !group_vars[g].all(c => failed.contains(c)) {
            changed = true
          }
          fail_group(g)
        }
      }
      if !changed {
        break
      }
    }
    let place = (s : Int32) => {
      let c = class_[s]
      if failed.contains(c) {
        positions[s]
      } else {
        solved.get(c).unwrap_or(start[c])
      }
    }
    let rebuilt = []
    let mut broken = None
    for i, w in space.curves {
      guard first.get(w.id) is Some(s) else { continue }
      let fit = Array::makei(w.fit.length(), k => place(s + k))
      if fit == w.fit {
        continue
      }
      let built = if !fit.all(in_range3) {
        None
      } else if w.arc is Some(_) {
        match fit {
          [a, b, c] =>
            arc_from_3_points(a, b, c).map(arc => {
              (Some(arc), arc.polyline(WIRE_ARC_TOL))
            })
          _ => None
        }
      } else {
        Some((None, w.samples_of(fit))) catch {
          _ => None
        }
      }
      match built {
        Some((arc, pts)) => rebuilt.push((i, fit, arc, pts))
        None => {
          broken = Some((s, w.fit.length()))
          break
        }
      }
    }
    guard broken is Some((s, n)) else {
      for entry in rebuilt {
        let (i, fit, arc, pts) = entry
        self.wires[i] = self.wires[i].redrawn(fit, arc, pts)
      }
      break
    }
    ok = false
    for i in s..<(s + n) {
      match group_of.get(class_[i]) {
        Some(g) => fail_group(g)
        None => failed.insert(class_[i])
      }
    }
  }
  unmeasured = self.measure_driven_wires(places)
  report()
}

///|
/// Give the 3D dimensions that only measure what they measure; one that measures nothing
/// keeps its value. Gives back those held to something whose place is not known.
fn Sketch::measure_driven_wires(
  self : Sketch,
  places : WirePlaces,
) -> Array[String] raise SketchError {
  let unmeasured = []
  if !self.wire_constraints.any(c => c.saved is { "driven": True, .. }) {
    return unmeasured
  }
  let space = self.in_space(places)
  for i, entry in space.laws {
    if entry.driven && space.is_unplaced(entry.law) {
      unmeasured.push(entry.id)
    }
    if entry.driven &&
      entry.law.value() is Some(was) &&
      space.operands(entry.law) is Some(at) &&
      entry.law.measure_at(at.map(o => o.1.at())) is Some(v) &&
      v != was {
      self.wire_constraints[i] = self.wire_constraints[i].with_number(
        "value",
        Json::number(v),
      )
    }
  }
  unmeasured
}

///|
/// How the solve of one group ended.
priv enum WireEnd {
  /// Where it ended, solved or not.
  Done(Array[Double])
  /// The numbers stopped being finite.
  Diverged
  OutOfTime
}

///|
/// The normal equations of a group, dense for a small one.
priv enum WireSystem {
  Dense(@linalg.Mat)
  Sparse(
    pattern~ : @linalg.Pattern,
    normal~ : @linalg.Normal,
    slots~ : @linalg.Slots,
  )
}

///|
fn WireSystem::new(
  n : Int32,
  columns : Array[Array[Int32]],
  sparse : Bool,
) -> WireSystem {
  if !sparse {
    return Dense(@linalg.Mat::zeros(n, n))
  }
  let pattern = @linalg.Pattern::new(n, columns)
  let normal = @linalg.Normal::new(n, columns)
  Sparse(pattern~, normal~, slots=pattern.bind(normal))
}

///|
fn WireSystem::clear(self : WireSystem) -> Unit {
  match self {
    Dense(a) => a.data.fill(0.0)
    Sparse(normal~, ..) => normal.clear()
  }
}

///|
fn WireSystem::add(self : WireSystem, i : Int32, j : Int32, v : Double) -> Unit {
  match self {
    Dense(a) => a.add_at(i, j, v)
    Sparse(normal~, ..) =>
      if normal.slot(i, j) is Some(s) {
        normal.vals[s] += v
      }
  }
}

///|
/// The largest number on the diagonal.
fn WireSystem::top(self : WireSystem, n : Int32) -> Double {
  let mut top = 0.0
  for c in 0..<n {
    top = fmax(
      top,
      match self {
        Dense(a) => a.get(c, c)
        Sparse(normal~, ..) => normal.get(c, c)
      },
    )
  }
  top
}

///|
/// Solve with `damp` added to the diagonal. A sparse factorisation that cannot be trusted
/// falls back to the dense one.
fn WireSystem::solve(
  self : WireSystem,
  damp : Double,
  g : Array[Double],
  work : Ref[Double],
) -> Array[Double]? {
  let dense = (a : @linalg.Mat) => {
    for c in 0..<a.rows {
      a.add_at(c, c, damp)
    }
    @linalg.solve(a, g, ops=work)
  }
  match self {
    Dense(a) => dense(a.copy())
    Sparse(pattern~, normal~, slots~) => {
      work.val += pattern.solve_ops()
      match
        pattern.solve_bound(normal, slots, Array::make(g.length(), damp), g) {
        Some(x) => Some(x)
        None => dense(normal.dense())
      }
    }
  }
}

///|
/// Levenberg–Marquardt on one group from `x0`; with `hold` that point is also pulled to
/// where it starts. The damping is the same for every unknown, so that a step moves the
/// points as little as it can, and goes with the largest curvature, so that a group solves
/// alike at any size.
fn solve_wire_group(
  blocks : Array[WireBlock],
  x0 : Array[Double],
  hold? : Int32,
  work : Ref[Double],
  sparse_from~ : Int32 = SPARSE_MIN_VARS,
) -> WireEnd {
  let n = x0.length()
  let target = hold.map(h => unknown_at(x0, h))
  // The size of the group: every point its constraints read, fixed ones too.
  let size = {
    let far = @double.infinity
    let mut lo = @values.vec3(far, far, far)
    let mut hi = @values.vec3(-far, -far, -far)
    for b in blocks {
      for p in b.points {
        let at = p.at(x0)
        lo = @geom.Vec3Geom::min(lo, at)
        hi = @geom.Vec3Geom::max(hi, at)
      }
    }
    if lo.x <= hi.x {
      fmax(dist3(lo, hi), 1.0)
    } else {
      1.0
    }
  }
  let columns = blocks.map(b => b.columns())
  let system = WireSystem::new(n, columns, n >= sparse_from)
  // The held point's distance from where it was put, along each axis.
  let pull = (x : Array[Double]) => {
    match (hold, target) {
      (Some(h), Some(t)) => {
        let d = unknown_at(x, h) - t
        [d.x, d.y, d.z]
      }
      _ => []
    }
  }
  let residuals = (x : Array[Double]) => {
    let out = []
    for b in blocks {
      b.residuals(x, out)
    }
    out.append(pull(x))
    out
  }
  let mut x = x0.copy()
  let mut r = residuals(x)
  let mm_ranges = []
  let mut row = 0
  for b in blocks {
    let end = row + b.rows()
    if b.in_mm() {
      mm_ranges.push((row, end))
    }
    row = end
  }
  let costs = [norm2(r)]
  let mut lambda = 1.0e-3
  let mut nudges = 0
  for _ in 0..<MAX_WIRE_ITERS {
    if r.all(v => v.abs() < WIRE_TOL) {
      break
    }
    if costs.length() > STALL_ITERS {
      let was = costs[costs.length() - STALL_ITERS - 1]
      let now = costs[costs.length() - 1]
      if was - now <= STALL_DECREASE * was &&
        r.any(v => v.abs() > STALL_RESIDUAL) {
        break
      }
    }
    // (JᵀJ + λI) dx = −Jᵀr, constraint by constraint over the unknowns each reads.
    let g = Array::make(n, 0.0)
    system.clear()
    for at, b in blocks {
      let cols = columns[at]
      for row in b.jacobian(x) {
        for i, ci in cols {
          let ji = row.d[i]
          if ji == 0.0 {
            continue
          }
          g[ci] -= ji * row.v
          for j, cj in cols {
            let jj = row.d[j]
            if jj != 0.0 {
              system.add(ci, cj, ji * jj)
            }
          }
        }
      }
    }
    let off = pull(x)
    if hold is Some(h) {
      for axis, v in off {
        system.add(3 * h + axis, 3 * h + axis, 1.0)
        g[3 * h + axis] -= v
      }
    }
    let top = system.top(n)
    // How far a point has still to go, from the residuals that are lengths and the held
    // point's distance from where it was put.
    let mut off_mm = if off is [dx, dy, dz] {
      len3(@values.vec3(dx, dy, dz))
    } else {
      0.0
    }
    for range in mm_ranges {
      for i in range.0..<range.1 {
        off_mm = fmax(off_mm, r[i].abs())
      }
    }
    let mut cost = norm2(r)
    let mut improved = false
    for _ in 0..<12 {
      if work.val > WIRE_WORK {
        // Out of work, though perhaps already solved to what is accepted.
        return if within_accept(r) { Done(x) } else { OutOfTime }
      }
      let damp = lambda * (top + 1.0e-12)
      guard system.solve(damp, g, work) is Some(dx) else {
        lambda *= 10.0
        continue
      }
      // At least twice what is still off, so a length asked to grow far gets there.
      let reach = fmax(MAX_WIRE_STEP * size, 2.0 * off_mm)
      let mut longest = 0.0
      for v in 0..<(n / 3) {
        longest = fmax(longest, len3(unknown_at(dx, v)))
      }
      let s = if longest > reach { reach / longest } else { 1.0 }
      let trial = Array::makei(n, i => {
        x[i] + (if longest > reach { dx[i] * s } else { dx[i] })
      })
      let rt = residuals(trial)
      if rt.all(@values.is_finite) {
        let trial_cost = norm2(rt)
        if trial_cost < cost {
          x = trial
          r = rt
          cost = trial_cost
          lambda = fmax(lambda / 3.0, 1.0e-12)
          improved = true
          break
        }
      }
      lambda *= 4.0
    }
    costs.push(cost)
    if !improved {
      // No step helps: a constraint whose residual does not change to first order where it
      // starts stalls the rest, as lines that are parallel and must make an angle. Its
      // points are nudged off that start. Not while a point is pulled: what that pass
      // comes to is thrown away anyway.
      if hold is None && nudges < MAX_NUDGES && nudge(blocks, x, nudges) {
        nudges += 1
        r = residuals(x)
        costs.clear()
        costs.push(norm2(r))
        lambda = 1.0e-3
        continue
      }
      break
    }
  }
  if x.all(@values.is_finite) {
    Done(x)
  } else {
    Diverged
  }
}

///|
/// Move the free points of the constraints that are still off by a thousandth of each
/// one's own size, the shortest step between its points, in directions that `round` fixes.
/// Tells whether any moved.
fn nudge(blocks : Array[WireBlock], x : Array[Double], round : Int32) -> Bool {
  let mut moved = false
  let stuck = blocks.filter(b => !b.holds(x))
  for b in stuck {
    let at = b.points.map(p => p.at(x))
    let mut size = @double.infinity
    for i in 1..<at.length() {
      let d = dist3(at[i - 1], at[i])
      if d > 1.0e-9 {
        size = fmin(size, d)
      }
    }
    if !@values.is_finite(size) {
      size = 1.0
    }
    for v in b.vars {
      for axis in 0..<3 {
        let k = (3 * v + axis + 7 * round).to_double() + 1.0
        let turn = k * 0.618033988749895
        x[3 * v + axis] += 1.0e-3 * size * (turn - turn.floor() - 0.5)
        moved = true
      }
    }
  }
  moved
}

///|
/// The rank of a solved group's constraints: the freedoms they take. None when the work
/// runs out.
fn group_rank(
  blocks : Array[WireBlock],
  x : Array[Double],
  work : Ref[Double],
) -> Int32? {
  if work.val > WIRE_WORK {
    return None
  }
  let rows = blocks.map(b => (b.columns(), b.jacobian(x)))
  let mut count = 0
  for entry in rows {
    count += entry.1.length()
  }
  let j = @linalg.Mat::zeros(count, x.length())
  let mut row = 0
  for entry in rows {
    for r in entry.1 {
      for i, c in entry.0 {
        j.set(row, c, r.d[i])
      }
      row += 1
    }
  }
  @linalg.rank(j, 1.0e-8, ops=work, budget=WIRE_WORK)
}

///|
/// A drawn arc that rounds the corner between two lines, tangent to both.
priv struct FilletArc {
  arc : String
  line_a : String
  end_a : Int32
  line_b : String
  end_b : Int32
  radius : Double
}

///|
/// The fillets, with the radius each is to have: that of its dimension or of an arc it is
/// equal to, or the one it has.
fn SpaceSketch::fillets(
  self : SpaceSketch,
  ties : Array[WireTie],
) -> Array[FilletArc] {
  let radii : Map[String, Double] = Map([])
  let queue = @deque.Deque([])
  let equal : Map[String, Array[String]] = Map([])
  let starts : Map[String, (String, Int32)] = Map([])
  let ends : Map[String, (String, Int32)] = Map([])
  let join = (a : String, b : String) => {
    match equal.get(a) {
      Some(list) => list.push(b)
      None => equal[a] = [b]
    }
  }
  for tie in ties {
    match tie.law {
      Radius3(arc~, value~) => {
        if !radii.contains(arc) {
          queue.push_back(arc)
        }
        radii[arc] = value
      }
      Equal3(a, b, arcs=true) => {
        join(a, b)
        join(b, a)
      }
      Tangent3(line~, arc~, line_end~, arc_end~) =>
        if arc_end == 0 && !starts.contains(arc) {
          starts[arc] = (line, line_end)
        } else if arc_end == 2 && !ends.contains(arc) {
          ends[arc] = (line, line_end)
        }
      _ => ()
    }
  }
  while queue.pop_front() is Some(arc) {
    guard radii.get(arc) is Some(r) && equal.get(arc) is Some(others) else {
      continue
    }
    for other in others {
      if !radii.contains(other) {
        radii[other] = r
        queue.push_back(other)
      }
    }
  }
  let out = []
  for w in self.curves {
    if w is { link: None, arc: Some(arc), fit: [_, _, _], .. } &&
      starts.get(w.id) is Some((line_a, end_a)) &&
      ends.get(w.id) is Some((line_b, end_b)) &&
      line_a != line_b {
      let radius = radii.get(w.id).unwrap_or(arc.radius)
      out.push({ arc: w.id, line_a, end_a, line_b, end_b, radius, })
    }
  }
  out
}

///|
/// The points a constraint reads by themselves, and not only as part of a curve.
fn pinned_points(ties : Array[WireTie]) -> Set[WirePoint] {
  let out = Set([])
  for tie in ties {
    if !(tie.law
      is (Tangent3(_)
      | TangentCurve3(_)
      | TangentToPlane3(_)
      | Radius3(_)
      | Equal3(_, _, arcs=true))) {
      for p in tie.law.points() {
        out.insert(p)
      }
    }
  }
  out
}

///|
/// A point held on a line, which may be the corner a fillet took off.
priv struct OnLine {
  class_ : Int32?
  point : WirePoint
  at : @values.Vec3
  is_fixed : Bool
}

///|
fn OnLine::same(self : OnLine, other : OnLine) -> Bool {
  (self.class_ is Some(a) && other.class_ is Some(b) && a == b) ||
  self.point == other.point
}

///|
/// The unknowns `x0` with the fillets put where the corners they were made from and the
/// far ends of their lines are now. None when that changes nothing.
fn seed_fillets(
  fillets : Array[FilletArc],
  ties : Array[WireTie],
  slot : (WirePoint) -> Int32?,
  class_ : Array[Int32],
  fixed : Map[Int32, @values.Vec3],
  start : Map[Int32, @values.Vec3],
  var_of : Map[Int32, Int32],
  x0 : Array[Double],
) -> Array[Double]? {
  if fillets.is_empty() {
    return None
  }
  let on_lines : Map[String, Array[OnLine]] = Map([])
  for tie in ties {
    guard tie.law is PointOnLine3(p~, line~) && tie.refs is [first, ..] else {
      continue
    }
    let found = match first {
      Slot(s) => {
        let c = class_[s]
        match (fixed.get(c), start.get(c)) {
          (Some(at), _) => { class_: Some(c), point: p, at, is_fixed: true, }
          (None, Some(at)) =>
            { class_: Some(c), point: p, at, is_fixed: false, }
          (None, None) => continue
        }
      }
      Place(at) => { class_: None, point: p, at, is_fixed: true, }
    }
    match on_lines.get(line) {
      Some(list) => list.push(found)
      None => on_lines[line] = [found]
    }
  }
  let x = x0.copy()
  let mut changed = false
  for f in fillets {
    guard on_lines.get(f.line_a) is Some(on_a_line) &&
      on_lines.get(f.line_b) is Some(on_b_line) else {
      continue
    }
    // The corner both lines go through, a fixed one rather than another.
    let mut corner : OnLine? = None
    for a in on_a_line {
      guard on_b_line.iter().find_first(b => a.same(b)) is Some(b) else {
        continue
      }
      let is_fixed = a.is_fixed || b.is_fixed
      if is_fixed || !(corner is Some({ is_fixed: true, .. })) {
        corner = Some({ ..a, is_fixed, })
      }
    }
    guard corner is Some(corner) else { continue }
    let far_for = (line : String, corner_end : Int32) => {
      let apart = (at : @values.Vec3) => distinct_points3(at, corner.at, ACCEPT)
      let opposite = slot({ wire: line, index: 1 - corner_end, }).map(s => {
        class_[s]
      })
      if opposite is Some(c) && fixed.get(c) is Some(at) && apart(at) {
        return Some(at)
      }
      let others = on_lines
        .get(line)
        .unwrap_or([])
        .filter(o => !corner.same(o) && apart(o.at))
      if others.iter().find_first(o => o.is_fixed) is Some(o) {
        return Some(o.at)
      }
      if opposite is Some(c) && start.get(c) is Some(at) && apart(at) {
        return Some(at)
      }
      others.get(0).map(o => o.at)
    }
    guard far_for(f.line_a, f.end_a) is Some(far_a) &&
      far_for(f.line_b, f.end_b) is Some(far_b) &&
      corner_round_fit3(corner.at, far_a, far_b, f.radius)
      is Some((on_a, middle, on_b)) else {
      continue
    }
    let write = (wire : String, index : Int32, at : @values.Vec3) => {
      guard slot({ wire, index, }) is Some(s) &&
        var_of.get(class_[s]) is Some(v) else {
        return
      }
      if unknown_at(x, v) != at {
        x[3 * v] = at.x
        x[3 * v + 1] = at.y
        x[3 * v + 2] = at.z
        changed = true
      }
    }
    write(f.line_a, f.end_a, on_a)
    write(f.arc, 0, on_a)
    write(f.arc, 1, middle)
    write(f.arc, 2, on_b)
    write(f.line_b, f.end_b, on_b)
  }
  if changed {
    Some(x)
  } else {
    None
  }
}
