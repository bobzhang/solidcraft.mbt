// Keeping an arc the arc its tangent lines leave when the corner it rounds turns
// over. Ported from `arc_senses`, `turn` and `settle` in
// `crates/sketch/src/solver.rs`.

///|
/// Does the line leave the arc along its travel at their common end `p` (1), or
/// back through it (-1)? `None` where the two do not share an end there, or
/// neither can be told.
fn tangent_sense(
  sk : Sketch,
  pos : (Int32) -> @values.Vec2,
  arc : Int32,
  line : Int32,
  p : Int32,
) -> Double? {
  guard sk.curves.get(arc) is Some({ kind: Arc(c~, a~, b~), .. }) else {
    return None
  }
  guard sk.curves.get(line) is Some({ kind: Line(a=la, b=lb), .. }) else {
    return None
  }
  let far = if la == p { lb } else if lb == p { la } else { return None }
  let outward = if p == b { 1.0 } else if p == a { -1.0 } else { return None }
  let along = (pos(p) - pos(c)).perp()
  let leaving = pos(far) - pos(p)
  let d = along.dot(leaving) * outward
  if d.abs() > 1.0e-9 * along.len() * leaving.len() {
    Some(if d < 0.0 { -1.0 } else { 1.0 })
  } else {
    None
  }
}

///|
/// One line tangent to an arc: where, by which constraint, and its sense.
priv struct TangentLine {
  line : Int32
  p : Int32
  constraint : Int32
  sense : Double?
}

///|
priv struct ArcSense {
  arc : Int32
  sweep : Double
  lines : Array[TangentLine]
}

///|
/// The free arcs with tangent lines, with the points at `pos`.
fn arc_senses(sk : Sketch, pos : (Int32) -> @values.Vec2) -> Array[ArcSense] {
  let swept = []
  for c in sk.constraints {
    if c is { driven: false, kind: ArcSweep(c~, ..), .. } {
      swept.push(c)
    }
  }
  fn free_arc(i : Int32) {
    sk.curves.get(i) is Some({ kind: Arc(..), fixed: false, link: None, .. }) &&
    !swept.contains(i)
  }

  let touch = Ref(None)
  let mut on_curve : Array[(Int32, Int32)]? = None
  let out : Array[ArcSense] = []
  for ci, constraint in sk.constraints {
    guard constraint is { driven: false, kind: Tangent(a~, b~) as kind, .. } else {
      continue
    }
    let (arc, line) = if free_arc(a) && sk.is_line(b) {
      (a, b)
    } else if free_arc(b) && sk.is_line(a) {
      (b, a)
    } else {
      continue
    }
    let on = match on_curve {
      Some(on) => on
      None => {
        let on = points_on_curves(sk)
        on_curve = Some(on)
        on
      }
    }
    guard touch_point(sk, kind, on, touch) is Some(p) else { continue }
    let tangent = {
      line,
      p,
      constraint: ci,
      sense: tangent_sense(sk, pos, arc, line, p),
    }
    match out.iter().find_first(e => e.arc == arc) {
      Some(e) => e.lines.push(tangent)
      None => {
        guard sk.curves[arc].kind is Arc(c~, a~, b~) else { continue }
        let sweep = rem_euclid(
          (pos(b) - pos(c)).angle() - (pos(a) - pos(c)).angle(),
          @values.TAU,
        )
        out.push({ arc, sweep, lines: [tangent], })
      }
    }
  }
  out
}

///|
/// The senses with the points where the sketch has them.
fn Sketch::arc_senses_now(self : Sketch) -> Array[ArcSense] {
  arc_senses(self, i => self.point(i).unwrap_or(@values.vec2_zero))
}

///|
/// What became of an arc between two poses.
priv enum Turn {
  Kept
  /// The other arc of its circle: its ends change places.
  Swap
  /// The corner mirrored about the line `across`: the end `p` goes there too.
  Mirror(p~ : Int32, across~ : Int32)
  /// It folded over; the tangencies that say so.
  Over(Array[Int32])
}

///|
fn turn(before : ArcSense, after : ArcSense) -> Turn {
  let turned = (after.sweep - before.sweep).abs()
  let jump = turned > PI
  let flip = (turned - PI).abs() <= 1.0e-9
  let lines : Array[(TangentLine, Bool)] = []
  for l in before.lines {
    guard l.sense is Some(was) else { continue }
    guard after.lines.iter().find_first(m => m.line == l.line && m.p == l.p)
      is Some({ sense: Some(is_), .. }) else {
      continue
    }
    lines.push((l, is_ != was))
  }
  let all = lines.all(l => l.1)
  let any = lines.any(l => l.1)
  match (jump, any, all) {
    (false, false, _) => if flip { Swap } else { Kept }
    (true, _, true) => Swap
    (false, true, false) if lines.length() == 2 => {
      let (turned, stayed) = if lines[0].1 {
        (lines[0].0, lines[1].0)
      } else {
        (lines[1].0, lines[0].0)
      }
      Mirror(p=turned.p, across=stayed.line)
    }
    _ => Over(lines.map(l => l.0.constraint))
  }
}

///|
fn Sketch::swap_arc_ends(self : Sketch, arc : Int32) -> Unit {
  if self.curves.get(arc) is Some({ kind: Arc(c~, a~, b~), .. } as curve) {
    curve.kind = Arc(c~, a=b, b=a)
    curve.reversed = !curve.reversed
  }
}

///|
/// Mirror the arc's centre and its end `p` about the line `across`.
fn Sketch::mirror_arc(
  self : Sketch,
  arc : Int32,
  p : Int32,
  across : Int32,
) -> Unit {
  guard self.curves.get(arc) is Some({ kind: Arc(c~, ..), .. }) else { return }
  guard self.is_line(across) else { return }
  let (pa, pb) = self.at_rest().line(across)
  guard (pb - pa).normalized() is Some(d) else { return }
  for i in [c, p] {
    if self.points.get(i) is Some(point) && !point.fixed {
      let q = point.pos - pa
      point.pos = pa + d.scale(q.dot(d)).scale(2.0) - q
    }
  }
  self.swap_arc_ends(arc)
}

///|
/// Is every fillet of `before` the same arc in `after`?
pub fn fillets_kept(before : Sketch, after : Sketch) -> Bool {
  let now = after.arc_senses_now()
  before
  .arc_senses_now()
  .all(b => {
    match now.iter().find_first(a => a.arc == b.arc) {
      Some(a) => turn(b, a) is Kept
      None => true
    }
  })
}

///|
/// Swap the ends of the arcs a solve left as the other arc of their circle; the
/// arcs that turned, with how. Unless `restore`, an arc its lines all leave
/// stays.
fn Sketch::settle(
  self : Sketch,
  before : Array[ArcSense],
  restore : Bool,
) -> Array[(Int32, Turn)] {
  let after = self.arc_senses_now()
  let turns = []
  for b in before {
    guard after.iter().find_first(a => a.arc == b.arc) is Some(a) else {
      continue
    }
    let leave = !a.lines.is_empty() && a.lines.all(l => l.sense == Some(1.0))
    match turn(b, a) {
      Kept => ()
      Swap if leave && !restore => ()
      t => turns.push((b.arc, t))
    }
  }
  for t in turns {
    if t.1 is Swap {
      self.swap_arc_ends(t.0)
    }
  }
  turns
}

///|
/// Solve, then put right each arc that came out as another one; refuse the
/// solve as a fold when one cannot be.
fn solve_sensed(
  sk : Sketch,
  hold : Hold,
  reference : Array[@values.Vec2]?,
  analysis : Analysis,
  edited? : Edited,
  budget~ : Budget = Budget::full(),
) -> SolveReport {
  let stored = sk.points.map(p => p.pos)
  let before = arc_senses(sk, i => {
    match reference {
      Some(r) if i >= 0 && i < r.length() => r[i]
      _ => stored.get(i).unwrap_or(@values.vec2_zero)
    }
  })
  if before.is_empty() {
    return solve_inner(sk, hold, reference, analysis, budget, edited?)
  }
  let start = sk.copy()
  let report = solve_inner(sk, hold, reference, analysis, budget, edited?)
  if !report.ok() {
    return report
  }
  let turns = sk.settle(before, false)
  if turns.any(t => t.1 is Mirror(..)) {
    let solved = sk.copy()
    for t in turns {
      if t.1 is Mirror(p~, across~) {
        sk.mirror_arc(t.0, p, across)
      }
    }
    let again = solve_inner(sk, hold, reference, analysis, budget, edited?)
    if again.ok() && sk.settle(before, true).all(t => t.1 is Swap) {
      return again
    }
    sk.become(solved)
  }
  let folded = []
  fn fold(ci : Int32) {
    if sk.constraints.get(ci) is Some(c) && !folded.contains(c.id) {
      folded.push(c.id)
    }
  }

  for t in turns {
    if t.1 is Over(constraints) {
      constraints.each(fold)
    }
  }
  for t in turns {
    if t.1 is Mirror(..) &&
      before.iter().find_first(b => b.arc == t.0) is Some(b) {
      b.lines.each(l => fold(l.constraint))
    }
  }
  // A swapped arc has its middle on the other side of its circle.
  for t in turns {
    if t.1 is Swap {
      for ci, c in sk.constraints {
        if c.kind is Midpoint(l~, ..) &&
          l == t.0 &&
          sk.constraint_residual(ci) is Some(r) &&
          r > 1.0e-6 {
          fold(ci)
        }
      }
    }
  }
  if folded.is_empty() {
    return report
  }
  sk.become(start)
  for id in folded {
    if !report.failing.contains(id) {
      report.failing.push(id)
    }
    if !report.folded.contains(id) {
      report.folded.push(id)
    }
  }
  { ..report, status: Failed, }
}
