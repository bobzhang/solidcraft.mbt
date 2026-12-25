// Moves the joints on a part's chain so that a point of it reaches a target. Ported from
// `crates/doc/src/joints_reach.rs` and `reach` of `crates/engine/src/cmd/joints.rs`.

///|
/// How close counts as reached: mm for the point, degrees for the axis.
const REACH_TOL : Double = 1.0e-4

///|
/// Which joints of a part's chain a reach moves.
#derive(Eq, Debug)
pub(all) enum Scope {
  Chain
  /// Those with both sides inside the component that places the part.
  Subassembly
  /// Its own: the nearest up the chain that moves.
  OwnJoint
}

///|
/// What a reach asks.
pub(all) struct Target {
  occurrence : UInt64
  /// The placement of it that is meant, occurrences from the root down; empty for its first.
  path : Array[UInt64]
  /// The part's point, in the world where it is now, and where it goes.
  at : @values.Vec3
  to : @values.Vec3
  /// An axis of the part, in the world now, and the way it then points.
  axis : (@values.Vec3, @values.Vec3)?
  /// Only these joints move toward the target; the others of their loops follow.
  joints : Array[UInt64]?
  scope : Scope
  /// Values the joints start from, in degrees and mm: where a drag showed them.
  from : Array[(UInt64, Array[Double])]
}

///|
/// A target for a point of a part, with the whole chain free to move.
pub fn Target::new(
  occurrence : UInt64,
  at : @values.Vec3,
  to : @values.Vec3,
) -> Target {
  {
    occurrence,
    path: [],
    at,
    to,
    axis: None,
    joints: None,
    scope: Chain,
    from: [],
  }
}

///|
/// What a drag carries from one frame to the next.
struct Carry {
  mut damping : Double
}

///|
pub fn Carry::new() -> Carry {
  { damping: START_DAMPING, }
}

///|
/// How a reach ended.
pub(all) struct Reached {
  placed : Placed
  /// Where the point is now, and how far that is from the target.
  point : @values.Vec3
  error : Double
  /// How far the axis is from its direction, degrees.
  error_angle : Double?
  reached : Bool
  moved : Bool
  /// The joints whose values the reach set.
  joints : Array[UInt64]
  /// Limits it stopped at: the joint, which value, and whether it is the upper one.
  limits : Array[(UInt64, Int32, Bool)]
  /// The joint whose loop stopped it.
  stopped_by_loop : UInt64?
  /// The two parts of a contact set that met on the way.
  stopped_by_contact : (String, String, Double)?
  /// Why nothing can move.
  reason : String?
}

///|
/// A target in the part's own coordinates.
priv struct Aim {
  occurrence : UInt64
  path : Array[UInt64]
  point : @values.Vec3
  to : @values.Vec3
  axis : (@values.Vec3, @values.Vec3)?
  joints : Ids?
  scope : Scope
}

///|
/// What the solver found: new values, and what stopped it.
priv struct Pose {
  values : Values
  limits : Array[(UInt64, Int32, Bool)]
  stopped_by_loop : UInt64?
}

///|
/// How much a loop's gap outweighs a miss of the target in a step.
const LOOP_WEIGHT : Double = 1.0e3

///|
/// The most a value moves in a step: 10 degrees, or a share of the chain's size.
const REACH_STEP_ANGLE : Double = 0.17453292519943295

///|
const REACH_STEP_SHARE : Double = 0.1

///|
const START_DAMPING : Double = 1.0e-3

///|
const MOST_CARRIED_DAMPING : Double = 1.0e6

///|
/// How hard a solve tries for the nearest pose.
priv struct Effort {
  steps : Int32
  /// Damped tries of a step.
  tries : Int32
  /// A step that moves no value by more than this share of its cap ends it.
  settle : Double
}

///|
let thorough : Effort = { steps: 200, tries: 2147483647, settle: 0.0, }

///|
/// Enough for a frame of a drag.
let one_frame : Effort = { steps: 16, tries: 3, settle: 1.0e-4, }

///|
/// Whether the component `parent` is `within` or placed somewhere inside it.
fn Setting::inside_component(
  self : Setting,
  parent : UInt64,
  within : UInt64,
) -> Bool {
  let seen : Ids = SortedSet([within])
  let walk = [within]
  while walk.pop() is Some(c) {
    if c == parent {
      return true
    }
    for p in self.parts {
      if p.parent == c && !seen.contains(p.component) {
        seen.insert(p.component)
        walk.push(p.component)
      }
    }
  }
  false
}

///|
fn norm(r : ArrayView[Double]) -> Double {
  let mut sum = -0.0
  for v in r {
    sum += v * v
  }
  sum.sqrt()
}

///|
/// Whether `v` is at a limit.
fn rests_at(v : Double, limit : Double) -> Bool {
  @values.is_finite(limit) &&
  (v - limit).abs() <= 1.0e-9 * fmax(limit.abs(), 1.0)
}

///|
fn BallTurn::angles(self : BallTurn, x : Array[Double]) -> FixedArray[Double] {
  let (a, b, c) = self.values(x)
  [a, b, c]
}

///|
/// Whether it starts at a limit where its angles don't lock: then the solve moves the angles.
fn BallTurn::on_a_limit(self : BallTurn) -> Bool {
  let rem = rem_euclid(self.start.1, PI)
  if !(rem > 0.1 && rem < PI - 0.1) {
    return false
  }
  let start = [self.start.0, self.start.1, self.start.2]
  for i, v in start {
    let (lo, hi) = self.bounds[i]
    if rests_at(v, lo) || rests_at(v, hi) {
      return true
    }
  }
  false
}

///|
/// The joints' values for the solve's.
fn apply_balls(x : Array[Double], balls : Array[BallTurn]) -> Array[Double] {
  let v = x.copy()
  for b in balls {
    for i, q in b.angles(x) {
      v[b.at + i] = q
    }
  }
  v
}

///|
/// A solve of a chain and its loops from one set of values.
priv struct Chase {
  tree : Tree
  assembly : Assembly
  aim : Aim
  scale : Double
  vals : Values
  vars : Array[Var]
  closers : Array[UInt64]
  work : Ref[Int32]
}

///|
/// The target's misses at these values: the point's, then the axis's as mm across `scale`.
fn Aim::misses(self : Aim, t : Mat, scale : Double) -> Array[Double] {
  let d = t.point(self.point) - self.to
  let out = [d.x, d.y, d.z]
  if self.axis is Some((a, z)) {
    let w = (t.vector(a) - z).scale(scale)
    out.push(w.x)
    out.push(w.y)
    out.push(w.z)
  }
  out
}

///|
/// How many of the misses are the target's.
fn Aim::rows(self : Aim) -> Int32 {
  if self.axis is Some(_) {
    6
  } else {
    3
  }
}

///|
/// Every joint's values with the solve's at `x`.
fn Chase::at(self : Chase, x : Array[Double]) -> Values {
  let vals = copy_values(self.vals)
  for i, v in self.vars {
    set_value(vals, v, x[i])
  }
  self.assembly.apply_links(vals)
  vals
}

///|
/// The target's misses, then the gaps of the loops, weighted.
fn Chase::misses(self : Chase, x : Array[Double]) -> Array[Double]? {
  self.work.val += 1
  if self.work.val > MAX_LOOP_WORK {
    return None
  }
  let placed = self.tree.at(self.at(x))
  guard placed.world(self.aim.occurrence) is Some(t) else { return None }
  let out = self.aim.misses(t, self.scale)
  let n = out.length()
  if !self.closers.is_empty() &&
    !placed.closure_gaps(self.closers, self.scale, out) {
    return None
  }
  for i in n..<out.length() {
    out[i] *= LOOP_WEIGHT
  }
  if out.all(@values.is_finite) {
    Some(out)
  } else {
    None
  }
}

///|
/// How many steps apart `a` and `b` put the `paced` values, those that links set included.
fn Chase::stride(
  self : Chase,
  paced : Array[(Var, Double)],
  a : Array[Double],
  b : Array[Double],
) -> Double {
  let (wa, wb) = (self.at(a), self.at(b))
  let mut most = 0.0
  for p in paced {
    let from = value_at(wa, p.0).unwrap_or(0.0)
    let to = value_at(wb, p.0).unwrap_or(0.0)
    most = fmax(most, (to - from).abs() / p.1)
  }
  most
}

///|
/// Moves `x` so that the first `mt` values of `f` come as near zero as the limits and the loops,
/// whose gaps are the others, let them; `None` when the loops don't close at the start
/// (`approach`).
fn approach(
  f : Gaps,
  stride : (Array[Double], Array[Double]) -> Double,
  mt : Int32,
  x : Array[Double],
  bounds : Array[(Double, Double)],
  cap : Array[Double],
  tol : Double,
  loose : Double,
  effort : Effort,
  damping : Ref[Double],
) -> Array[Double]? {
  let n = x.length()
  let miss = (r : Array[Double]) => {
    let mut sum = -0.0
    for v in r[:mt] {
      sum += v * v
    }
    sum
  }
  let gaps = (x : Array[Double]) => {
    match f(x) {
      Some(r) => Some(r[mt:].to_owned())
      None => None
    }
  }
  guard f(x) is Some(first) else { return None }
  let loops = first.length() > mt
  let mut loop_tol = tol * LOOP_WEIGHT
  if loops {
    guard close_within(gaps, x, bounds, loop_tol, loose * LOOP_WEIGHT)
      is Some(kept) else {
      return None
    }
    loop_tol = kept
  }
  let close = (x : Array[Double]) => {
    close_within(gaps, x, bounds, loop_tol, loose * LOOP_WEIGHT) is Some(_)
  }
  guard f(x) is Some(r) else { return None }
  let mut r = r
  let mut lambda = damping.val
  let mut kicked = false
  let take = (next : Array[Double], now : Array[Double]) => {
    for i, v in next {
      x[i] = v
    }
    r = now
  }
  // The misses at `next`, its loops closed again, when it is near enough and closer.
  let closer = (next : Array[Double]) => {
    if (!loops || close(next)) &&
      stride(x, next) <= 2.0 &&
      f(next) is Some(rn) &&
      miss(rn) < miss(r) {
      Some(rn)
    } else {
      None
    }
  }
  for _ in 0..<effort.steps {
    if largest(r[:mt]) <= tol {
      break
    }
    let from = x.copy()
    guard jacobian(f, x, r.length()) is Some(jac) else { break }
    let jtj = @linalg.Mat::zeros(n, n)
    let g = Array::make(n, 0.0)
    // The damping scales with the target's rows only, not with the loops' weight.
    let diag = Array::make(n, 0.0)
    for row, ri in r {
      for p in 0..<n {
        let a = jac[row * n + p]
        if a == 0.0 {
          continue
        }
        g[p] -= a * ri
        if row < mt {
          diag[p] += a * a
        }
        for q in p..<n {
          jtj.data[p * n + q] += a * jac[row * n + q]
        }
      }
    }
    for p in 0..<n {
      for q in 0..<p {
        jtj.data[p * n + q] = jtj.data[q * n + p]
      }
    }
    let mut stepped = false
    let mut tries = 0
    while lambda < 1.0e12 && !stepped && tries < effort.tries {
      tries += 1
      let a = jtj.copy()
      for p in 0..<n {
        a.data[p * n + p] += lambda * (1.0 + diag[p])
      }
      if bounded_step(a, g, x, bounds) is Some(d) {
        let full = Array::makei(n, i => x[i] + d[i])
        let mut over = 1.0
        for i in 0..<n {
          over = fmax(over, d[i].abs() / cap[i])
        }
        over = fmax(over, stride(x, full))
        let next = Array::makei(n, i => {
          fmin(fmax(x[i] + d[i] / over, bounds[i].0), bounds[i].1)
        })
        if closer(next) is Some(rn) {
          take(next, rn)
          lambda = if over > 1.0 {
            fmin(lambda * over, 1.0e6)
          } else {
            fmax(lambda / 3.0, 1.0e-9)
          }
          stepped = true
        }
      }
      if !stepped {
        lambda *= 4.0
      }
    }
    if stepped && lambda < 1.0 {
      let mut small = true
      for i in 0..<n {
        if !((x[i] - from[i]).abs() <= effort.settle * cap[i]) {
          small = false
        }
      }
      if small {
        break
      }
    }
    if !stepped {
      // The target straight across a pivot from the point pulls no way: a small kick, once.
      if kicked {
        break
      }
      kicked = true
      for sign in [1.0, -1.0] {
        let next = Array::makei(n, k => {
          let way = if k % 2 == 0 { 1.0 } else { -1.0 }
          fmin(
            fmax(x[k] + sign * 1.0e-3 * cap[k] * way, bounds[k].0),
            bounds[k].1,
          )
        })
        if closer(next) is Some(rn) {
          take(next, rn)
          lambda = 1.0e-3
          stepped = true
          break
        }
      }
      if !stepped {
        break
      }
    }
  }
  damping.val = lambda
  Some(r)
}

///|
/// The nearest pose to the target within the limits, loops kept closed. With `carry` only as near
/// as a frame of a drag gets, without what stopped it (`reach_with`).
fn Setting::chase(
  self : Setting,
  assembly : Assembly,
  r : Aim,
  carry : Carry?,
) -> Pose raise JointError {
  let (setting, assembly) = self.active(assembly)
  setting.check_origins(assembly)
  let held_contents = setting.rigid_group_joints(assembly)
  let expanded = setting.expand(assembly)
  let asked = r.occurrence
  let (occurrence, carried) = setting.stand_in(expanded, asked, r.path)
  let r = if occurrence == asked {
    r
  } else {
    {
      ..r,
      occurrence,
      point: carried.point(r.point),
      axis: r.axis.map(a => (carried.vector(a.0), a.1)),
    }
  }
  let (assembly, start) = match expanded {
    Some(x) => (x.assembly, x.start)
    None => (assembly, no_start)
  }
  let finder : Finder = { setting, found: Map([]), }
  let joined = match collapse(finder, assembly, nothing_held(), held_contents) {
    Some(c) => c.assembly
    None => assembly
  }
  let vals = joined.joint_values()
  let built = build(setting, joined, held_contents, vals, finder, [], start)
  let tree = built.tree
  if tree.fixed.contains(r.occurrence) {
    raise Invalid(
      "it is fixed in place (grounded, or the part its joints are placed from)",
    )
  }
  if !tree.parent.contains(r.occurrence) {
    raise Invalid(
      "no joint places it: it is not connected to anything grounded (ground a part, or join it to a grounded part)",
    )
  }
  if built.afloat.contains(r.occurrence) {
    raise Invalid(
      "it is not connected to anything grounded (ground a part, or join it to a grounded part)",
    )
  }
  let linked : Vars = SortedSet(joined.links.map(l => (l.b, l.ib)))
  let allowed = (id : UInt64) => {
    match r.joints {
      Some(js) => js.contains(id)
      None => true
    }
  }
  let up = tree.path(r.occurrence).1
  let parent_of = (o : UInt64) => {
    match setting.parts.iter().find_first(p => p.id == o) {
      Some(p) => Some(p.parent)
      None => None
    }
  }
  let within = parent_of(asked).unwrap_or(0)
  let sits_in = (o : Origin) => {
    // A side on a copy is on what that is a copy of.
    let part = match expanded {
      Some(x) =>
        match x.copies.bodies.iter().find_first(b => b.id == o.part()) {
          Some(b) => b.inner
          None => o.part()
        }
      None => o.part()
    }
    parent_of(part) is Some(parent) && setting.inside_component(parent, within)
  }
  let inside = (id : UInt64) => {
    within == 0 || (joined.joint(id) is Some(j) && sits_in(j.a) && sits_in(j.b))
  }
  let path : Ids = match r.scope {
    Chain => SortedSet(up)
    Subassembly => SortedSet(up.filter(inside))
    OwnJoint => {
      let own = up
        .iter()
        .find_first(k => {
          guard tree.joints.get(k) is Some(j) else { return false }
          (0).until(j.kind.count()).any(i => !linked.contains((k, i)))
        })
      match own {
        Some(k) => SortedSet([k])
        None => SortedSet([])
      }
    }
  }
  let chosen : Ids = SortedSet(path.iter().filter(allowed).to_array())
  let in_scope = (id : UInt64) => {
    match r.scope {
      Chain => true
      Subassembly => inside(id)
      OwnJoint => path.contains(id)
    }
  }
  // The values that move it: those of its joints, and of the joints that links to those start
  // from.
  let drive : Array[Var] = []
  for id in chosen {
    if tree.joints.get(id) is Some(j) {
      for i in 0..<j.kind.count() {
        if !linked.contains((id, i)) {
          drive.push((id, i))
        }
      }
    }
  }
  let starts = tree.link_chains(joined, chosen, linked).1
  for v in tree.link_chains(joined, path, linked).1 {
    if allowed(v.0) {
      starts.push(v)
    }
  }
  for v in starts {
    if in_scope(v.0) && !drive.contains(v) {
      drive.push(v)
    }
  }
  if drive.is_empty() {
    let why = match (r.scope, r.joints) {
      (Chain, Some(_)) => "none of the joints given moves it"
      (Chain, None) =>
        "no joint on its chain moves (rigid, or set by motion links)"
      (_, Some(_)) if !path.is_empty() && chosen.is_empty() =>
        "none of the joints given is in the scope asked for"
      (Subassembly, _) => "no joint inside its subassembly moves it"
      (OwnJoint, _) =>
        "its own joint doesn't move (rigid, or set by a motion link)"
    }
    raise Invalid(why)
  }
  if built.closing.length() > MAX_CLOSING {
    raise Invalid("the design has more than \{MAX_CLOSING} closed loops")
  }
  // The loops those values are in, and the values of theirs that follow.
  let groups = tree.loop_groups(built.closing, joined, linked)
  let vars = drive.copy()
  let closers : Array[UInt64] = []
  let around = path.copy()
  let taken = Array::make(groups.length(), false)
  while vars.length() <= MAX_LOOP_VALUES && closers.length() <= MAX_LOOPS {
    let more = []
    for g, group in groups {
      if !taken[g] && group.touches.iter().any(v => vars.contains(v)) {
        more.push(g)
      }
    }
    if more.is_empty() {
      break
    }
    for g in more {
      let group = groups[g]
      closers.append(group.closing)
      add_all(around, group.around)
      for v in tree.unknowns(group.around, joined, linked, nothing_held()) {
        if !vars.contains(v) {
          vars.push(v)
        }
      }
      taken[g] = true
    }
  }
  if closers.length() > MAX_LOOPS {
    raise Invalid(
      "its chain and loops have more than \{MAX_LOOPS} closed loops",
    )
  }
  if vars.length() > MAX_LOOP_VALUES {
    raise Invalid(
      "its chain and loops have more than \{MAX_LOOP_VALUES} values",
    )
  }
  let scale = tree.loop_scale(around, vals)
  let raw_bounds = tree.limit_bounds(vars)
  let start = vars.map(v => value_at(vals, v).unwrap_or(0.0))
  // A distance steps by a share of the chain's size, of the way to go or of the point's reach
  // from its joints, whichever is longest.
  let standing = tree.at(vals)
  let mut span = scale
  if standing.world(r.occurrence) is Some(t) {
    let point = t.point(r.point)
    let mut lever = 0.0
    for id in path {
      if tree.joints.get(id) is Some(j) &&
        tree.frames.get(id) is Some(frames) &&
        standing.world(j.a.occurrence) is Some(a) {
        lever = fmax(lever, (a.times(frames.a).axis(3) - point).len())
      }
    }
    span = fmax(fmax(scale, (point - r.to).len()), lever)
  }
  let step = (v : Var) => {
    if tree.joints.get(v.0) is Some(j) && j.kind.is_angle(v.1) {
      REACH_STEP_ANGLE
    } else {
      REACH_STEP_SHARE * span
    }
  }
  let cap = vars.map(step)
  let chase : Chase = {
    tree,
    assembly: joined,
    aim: r,
    scale,
    vals,
    vars,
    closers,
    work: Ref(0),
  }
  let mt = r.rows()
  let tol = fmin(1.0e-10 * scale, 1.0e-7)
  let loose = loose_gap(scale)
  let miss = (res : Array[Double]) => norm(res[:mt])
  // The start for `base` with the ball joints `balls` moved by their turns: the solve's values
  // and their bounds. Every value around but theirs is paced, those that links set too.
  let parametrise = (base : Array[Double], balls : Array[BallTurn]) => {
    let x = base.copy()
    let bounds = raw_bounds.copy()
    for b in balls {
      for k in b.at..<(b.at + 3) {
        x[k] = 0.0
        bounds[k] = no_limits
      }
    }
    let turned : Ids = SortedSet(balls.map(b => vars[b.at].0))
    let paced = []
    for id in around {
      if tree.joints.get(id) is Some(j) && !turned.contains(id) {
        for i in 0..<j.kind.count() {
          paced.push(((id, i), step((id, i))))
        }
      }
    }
    (x, bounds, paced)
  }
  let effort = if carry is Some(_) { one_frame } else { thorough }
  let run = (
    x : Array[Double],
    bounds : Array[(Double, Double)],
    paced : Array[(Var, Double)],
    balls : Array[BallTurn],
    damping : Ref[Double],
  ) => {
    approach(
      x => chase.misses(apply_balls(x, balls)),
      (a, b) => {
        chase.stride(paced, apply_balls(a, balls), apply_balls(b, balls))
      },
      mt,
      x,
      bounds,
      cap,
      tol,
      loose,
      effort,
      damping,
    )
  }
  let mut balls = tree
    .ball_turns(vars, start, raw_bounds)
    .filter(b => !b.on_a_limit())
  let first = parametrise(start, balls)
  let mut x = first.0
  let mut bounds = first.1
  let before = match chase.misses(apply_balls(x, balls)) {
    Some(res) => miss(res)
    None => @double.infinity
  }
  let mut damping = Ref(
    match carry {
      Some(c) => c.damping
      None => START_DAMPING
    },
  )
  guard run(x, bounds, first.2, balls, damping) is Some(res) else {
    raise Invalid(
      "a closed loop on its chain is open and can't close (joint.list shows its conflict)",
    )
  }
  let mut res = res
  // A ball joint that ran into a limit goes on from there by its angles, along the limit.
  if !balls.is_empty() && miss(res) > tol {
    let reached = apply_balls(x, balls)
    let next = tree
      .ball_turns(vars, reached, raw_bounds)
      .filter(b => !b.on_a_limit())
    if balls.iter().any(b => !next.iter().any(n => n.at == b.at)) {
      let (x2, bounds2, paced2) = parametrise(reached, next)
      let damping2 = Ref(START_DAMPING)
      if run(x2, bounds2, paced2, next, damping2) is Some(res2) &&
        miss(res2) <= miss(res) {
        x = x2
        bounds = bounds2
        balls = next
        res = res2
        damping = damping2
      }
    }
  }
  if carry is Some(c) {
    c.damping = if @values.is_finite(damping.val) {
      fmin(fmax(damping.val, 1.0e-9), MOST_CARRIED_DAMPING)
    } else {
      START_DAMPING
    }
  }
  let limits = []
  let mut stopped_by_loop = None
  let short = norm(res[:3]) > REACH_TOL ||
    degrees(norm(res[3:mt]) / scale) > REACH_TOL
  if carry is None && short {
    // The limits it rests on with the target pulling past them.
    let n = x.length()
    let f = (x : Array[Double]) => chase.misses(apply_balls(x, balls))
    if jacobian(f, x, res.length()) is Some(jac) {
      for k, v in x {
        let mut pull = -0.0
        let mut own = -0.0
        for row in 0..<mt {
          let c = jac[row * n + k]
          pull += c * res[row]
          own += c * c
        }
        let pull = -pull
        let eps = 1.0e-6 * own.sqrt() * miss(res)
        let (id, i) = vars[k]
        if rests_at(v, bounds[k].1) && pull > eps {
          limits.push((id, i, true))
        } else if rests_at(v, bounds[k].0) && pull < -eps {
          limits.push((id, i, false))
        }
      }
    }
    for b in balls {
      for i, v in b.angles(x) {
        let (lo, hi) = b.bounds[i]
        if rests_at(v, hi) {
          limits.push((vars[b.at].0, i, true))
        } else if rests_at(v, lo) {
          limits.push((vars[b.at].0, i, false))
        }
      }
    }
    // A value that a link sets, held at its own limit.
    if f(x) is Some(_) {
      let there = chase.at(apply_balls(x, balls))
      for v in linked {
        if !around.contains(v.0) {
          continue
        }
        guard value_at(there, v) is Some(now) else { continue }
        let (lo, hi) = tree.limit_bounds([v])[0]
        if !rests_at(now, lo) && !rests_at(now, hi) {
          continue
        }
        let nudged = (dv : Double) => {
          let w = copy_values(there)
          set_value(w, v, now + dv)
          match tree.at(w).world(r.occurrence) {
            Some(t) => Some(r.misses(t, scale))
            None => None
          }
        }
        guard nudged(1.0e-6) is Some(more) && nudged(-1.0e-6) is Some(less) else {
          continue
        }
        let mut pull = -0.0
        let mut own = -0.0
        for k in 0..<mt {
          let c = (more[k] - less[k]) / 2.0e-6
          pull += c * res[k]
          own += c * c
        }
        let pull = -pull
        let eps = 1.0e-6 * own.sqrt() * miss(res)
        if rests_at(now, hi) && pull > eps {
          limits.push((v.0, v.1, true))
        } else if rests_at(now, lo) && pull < -eps {
          limits.push((v.0, v.1, false))
        }
      }
    }
    // A loop stopped it when the chain gets closer without it.
    if closers.get(0) is Some(id) {
      let k = drive.length()
      let open : Chase = { ..chase, vars: drive, closers: [], }
      let alone = start[:k].to_owned()
      let ro = approach(
        x => open.misses(x),
        (_, _) => 0.0,
        mt,
        alone,
        raw_bounds[:k].to_owned(),
        cap[:k].to_owned(),
        tol,
        loose,
        thorough,
        Ref(START_DAMPING),
      )
      if ro is Some(ro) &&
        miss(ro) < miss(res) - fmax(REACH_TOL, 1.0e-9 * miss(res)) {
        stopped_by_loop = Some(id)
      }
    }
  }
  let values : Values = SortedMap([])
  // Nothing moves for a gain within the solver's noise.
  if before - miss(res) > 1.0e-7 {
    let q = apply_balls(x, balls)
    for k, v in vars {
      if tree.joints.get(v.0) is Some(j) && j.values.get(v.1) != Some(q[k]) {
        values.get_or_init(v.0, () => j.stored())[v.1] = q[k]
      }
    }
  }
  { values, limits, stopped_by_loop, }
}

///|
/// Where an occurrence is at the end of a path, or by its first places without one.
fn Setting::shown_at(
  self : Setting,
  occurrence : UInt64,
  path : Array[UInt64],
) -> Mat raise JointError {
  if path.is_empty() {
    return self.world(occurrence)
  }
  match self.path_world(path) {
    Some(m) if path.last() == Some(occurrence) => m
    _ => raise Invalid("that occurrence path is not in the design")
  }
}

///|
/// Brings a point of a part as near as it goes to a target by moving the joints on its chain
/// (`joint.reach`). With `carry` it is a frame of a drag: quicker, without what stopped it. What
/// can't move is no error: `reason` says why. With contact sets on it starts where `shown`, the last
/// frame of the drag, left the parts.
pub fn Setting::reach(
  self : Setting,
  assembly : Assembly,
  target : Target,
  carry? : Carry,
  shown? : Written,
) -> Reached raise JointError {
  let contact = assembly.rest.get("contact_enabled") is Some(True)
  let occurrence = target.occurrence
  guard self.parts.iter().any(p => p.id == occurrence) else {
    raise Unknown("occurrence \{occurrence}")
  }
  self.not_an_image(occurrence)
  let world = self.shown_at(occurrence, target.path)
  guard world.inverse() is Some(inverse) else {
    raise Invalid("occurrence transform")
  }
  for p in [target.at, target.to] {
    if !(@values.is_finite(p.len()) && p.len() < 1.0e9) {
      raise Invalid("`point` must be [x, y, z]")
    }
  }
  let point = inverse.point(target.at)
  let axis = match target.axis {
    None => None
    Some((a, z)) => {
      let unit = (v : @values.Vec3, what : String) => {
        match v.normalized() {
          Some(v) if v.len() < 1.0e9 => v
          _ => raise Invalid("`\{what}` must be a direction [x, y, z]")
        }
      }
      let z = unit(z, "z")
      Some(
        (
          inverse
          .vector(unit(a, "axis"))
          .normalized()
          .unwrap_or(@values.vec3(0, 0, 1)),
          z,
        ),
      )
    }
  }
  for id in target.joints.unwrap_or([]) {
    ignore(assembly.find_joint(id))
  }
  // Only the joints that start elsewhere than the design has them.
  let seeded = []
  let mut from = assembly
  for start in target.from {
    let (id, given) = start
    let j = assembly.find_joint(id)
    if given.length() != j.kind.count() ||
      !given.all(v => @values.is_finite(v) && v.abs() < 1.0e9) {
      raise Invalid("`from`: \{j.name} takes \{j.kind.count()} finite values")
    }
    let q = j.clamped(
      given.mapi((i, v) => if j.kind.is_angle(i) { v * (PI / 180.0) } else { v }),
    )
    if q != j.values {
      seeded.push(id)
      from = from.with_values(id, q)
    }
  }
  if contact && !seeded.is_empty() {
    raise Invalid(
      "`from` can't be used with contact sets on: the move to it isn't checked for contact",
    )
  }
  let aim : Aim = {
    occurrence,
    path: target.path,
    point,
    to: target.to,
    axis,
    joints: target.joints.map(ids => {
      let ids : Ids = SortedSet(ids)
      ids
    }),
    scope: target.scope,
  }
  let mut way : Written = { transforms: [], poses: None, assembly: from, }
  if contact && shown is Some(shown) {
    way = shown
  }
  let mut reason = None
  let pose = self.moved(way).chase(way.assembly, aim, carry) catch {
      Invalid(why) => {
        reason = Some(why)
        { values: SortedMap([]), limits: [], stopped_by_loop: None, }
      }
      e => raise e
    }
  let mut stopped_by_contact = None
  let went = []
  if contact && !pose.values.is_empty() {
    let driven = self
      .moved(way)
      .drive_all(way.assembly, pose.values.to_array(), [])
    way = self.then(way, driven.placed.written)
    stopped_by_contact = driven.stopped_by_contact
    // (Not while an axis is turned too: each joint would trade the point against the turn.)
    if stopped_by_contact is Some(met) && axis is None {
      let (on, joints) = self.past_contact(
        way,
        aim,
        met,
        pose,
        carry is Some(_),
      )
      way = on
      went.append(joints)
    }
  } else {
    way = { ..way, assembly: way.assembly.with_all(pose.values), }
  }
  let placed = self.moved(way).resolve(way.assembly, count=carry is None)
  let placed = { ..placed, written: self.then(way, placed.written), }
  let now = self.moved(placed.written)
  let t = now.shown_at(occurrence, target.path)
  let got = t.point(point)
  let error = (got - target.to).len()
  let error_angle = match axis {
    None => None
    Some((a, z)) => {
      let v = t.vector(a)
      Some(degrees(@det.atan2(v.cross(z).len(), v.dot(z))))
    }
  }
  {
    placed,
    point: got,
    error,
    error_angle,
    reached: error <= REACH_TOL && error_angle.unwrap_or(0.0) <= REACH_TOL,
    moved: self.moves(placed.written),
    joints: [
      ..pose.values.keys(),
      ..[..seeded, ..went].filter(id => !pose.values.contains(id)),
    ],
    // What it met on the way comes before the limits further on.
    limits: if stopped_by_contact is None {
      pose.limits
    } else {
      []
    },
    stopped_by_loop: if stopped_by_contact is None {
      pose.stopped_by_loop
    } else {
      None
    },
    stopped_by_contact,
    reason,
  }
}

///|
/// The joints with other values for one of them.
fn Assembly::with_values(
  self : Assembly,
  id : UInt64,
  values : Array[Double],
) -> Assembly {
  {
    ..self,
    joints: self.joints.map(j => if j.id == id { { ..j, values, } } else { j }),
  }
}

///|
fn Assembly::with_all(
  self : Assembly,
  values : @sorted_map.SortedMap[UInt64, Array[Double]],
) -> Assembly {
  let mut out = self
  for id, q in values {
    if out.joint(id) is Some(_) {
      out = out.with_values(id, q)
    }
  }
  out
}

///|
/// Two changes one after the other as one: `next` is of the design as `first` left it.
fn Setting::then(self : Setting, first : Written, next : Written) -> Written {
  let now = self.moved(first).moved(next)
  let transforms = []
  for i, p in self.parts {
    let transform = now.parts[i].transform
    if !physical_equal(p.transform, transform) &&
      placement_moved(p.transform, transform) {
      transforms.push((p.id, transform))
    }
  }
  let poses = match next.poses {
    None => first.poses
    poses => poses
  }
  { transforms, poses, assembly: next.assembly, }
}

///|
/// After a contact stopped a reach, the joints of its chain that leave the two parts that met where
/// they are go on toward the point, together, checked for contact as well
/// (`reach_on_past_a_contact`). Gives where that leads and the joints that went on. A move that
/// can't be checked or leads away from the point isn't made.
fn Setting::past_contact(
  self : Setting,
  way : Written,
  aim : Aim,
  met : (String, String, Double),
  pose : Pose,
  frame : Bool,
) -> (Written, Array[UInt64]) raise JointError {
  let still = (way, [])
  let touching : Ids = SortedSet(
    self.parts.filter(p => p.name == met.0 || p.name == met.1).map(p => p.id),
  )
  let placed = (way : Written) => {
    let here = self.moved(way)
    self.then(way, here.resolve(way.assembly, count=false).written)
  }
  let chase = (way : Written, joints : Array[UInt64], frame : Bool) => {
    let aim = { ..aim, joints: Some(SortedSet(joints)), }
    let here = self.moved(way)
    let carry = if frame { Some(Carry::new()) } else { None }
    try here.chase(way.assembly, aim, carry) catch {
      Invalid(_) => @sorted_map.SortedMap([])
      e => raise e
    } noraise {
      found => found.values
    }
  }
  let miss = (way : Written) => {
    (self.moved(way).shown_at(aim.occurrence, aim.path).point(aim.point) -
    aim.to).len()
  }
  let way = placed(way)
  let before = self.moved(way).copies_with(touching)
  let free = []
  let tried : Ids = SortedSet([])
  for joint in pose.values.keys() {
    // One that followed another's move, in a closed loop, moves what that one does.
    if tried.contains(joint) {
      continue
    }
    let alone = chase(way, [joint], true)
    for id in alone.keys() {
      tried.insert(id)
    }
    if alone.is_empty() {
      continue
    }
    let there = placed({ ..way, assembly: way.assembly.with_all(alone), })
    let after = self.moved(there).copies_with(touching)
    if before.length() == after.length() &&
      before.iter().zip(after.iter()).all(two => two.0.near(two.1)) {
      free.push(joint)
    }
  }
  if free.is_empty() {
    return still
  }
  let want = chase(way, free, frame)
  if want.is_empty() {
    return still
  }
  let there = try {
    let driven = self.moved(way).drive_all(way.assembly, want.to_array(), [])
    placed(self.then(way, driven.placed.written))
  } catch {
    _ => return still
  }
  if miss(there) > miss(way) + REACH_TOL {
    return still
  }
  (there, want.keys().collect())
}

///|
/// Where each copy of the parts `ids` is, and of all that is inside them.
fn Setting::copies_with(self : Setting, ids : Ids) -> Array[Mat] {
  let index = Index::of(self)
  let out = []
  let stack : Array[(UInt64, Array[Part], Bool)] = [(0, [], false)]
  while stack.pop() is Some((component, chain, inside)) &&
        out.length() < MAX_COPIES {
    for p in self.parts {
      if p.parent == component && chain.length() < MAX_DEPTH {
        let chain = [..chain, p]
        let inside = inside || ids.contains(p.id)
        if inside {
          out.push(index.along(chain))
        }
        stack.push((p.component, chain, inside))
      }
    }
  }
  out
}

///|
const MAX_COPIES : Int32 = 100000

///|
fn Mat::near(self : Mat, other : Mat) -> Bool {
  let (a, b) = (self.columns(), other.columns())
  for i in 0..<4 {
    for k in 0..<4 {
      if (a[i][k] - b[i][k]).abs() > 1.0e-9 {
        return false
      }
    }
  }
  true
}
