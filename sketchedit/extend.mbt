// Extend: lines and arcs grown to the first geometry on their way, and two of them grown
// until they meet. Ported from `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// How far a line with nothing in its way extends.
const EXTEND_REACH : Double = 50.0

///|
/// Most exact pieces one search looks at.
const MAX_PIECES : Int32 = 16384

///|
/// One end of a line growing along its own support, and what stops it.
priv struct LineAim {
  /// The end that grows.
  end : Int32
  /// The point the extension stops at: the first geometry on the way, or the reach past the
  /// end when nothing is in the way.
  hit : @values.Vec2
  /// The curve that stops it there, and the stop as the sketch's own point when the sketch
  /// already has one there.
  cutter : Int32?
  stop : Int32?
}

///|
/// The end of a line a growth starts from.
priv struct LineEnd {
  end : Int32
  at_b : Bool
  end_pt : @values.Vec2
  dir : @values.Vec2
  length : Double
  sh : @sketch.Shape
}

///|
/// The end of line `ci` nearest `toward`, with the checks that it may move. `None` for an
/// infinite line or a curve that is not a line.
fn line_end(
  sk : @sketch.Sketch,
  ci : Int32,
  toward : @values.Vec2,
) -> LineEnd? raise Refused {
  guard sk.curves.get(ci) is Some(curve) &&
    !curve.infinite &&
    curve.kind is Line(a=pa, b=pb) else {
    return None
  }
  guard @sketch.shape_of(sk, ci) is Some(sh) else { raise Refused("curve") }
  let (qa, qb) = (at_point(sk, pa), at_point(sk, pb))
  let at_b = toward.dist(qb) <= toward.dist(qa)
  let (end, end_pt) = if at_b { (pb, qb) } else { (pa, qa) }
  guard (end_pt - (if at_b { qa } else { qb })).normalized() is Some(dir) else {
    raise Refused("cannot determine extension direction")
  }
  // A neighbour running on the same way as the extension has it nowhere to go.
  for oi, c in sk.curves {
    if oi == ci || c.spline_guide_owner() is Some(_) || !c.kind.uses(end) {
      continue
    }
    // Arcs do not block a line: the line runs past the point they share.
    if c.kind is Line(a=na, b=nb) {
      let other = if na == end { nb } else { na }
      let way = at_point(sk, other) - end_pt
      if way.cross(dir).abs() < 1.0e-6 && way.dot(dir) > 1.0e-6 {
        raise Refused("that end is connected to other geometry")
      }
    }
  }
  Some({ end, at_b, end_pt, dir, length: qa.dist(qb), sh, })
}

///|
/// The curves an extension of `ci` may stop on, each with its exact pieces.
fn stops_for(
  sk : @sketch.Sketch,
  ci : Int32,
  near : @values.Vec2,
) -> Array[(Int32, Array[@values.Seg2])] raise Refused {
  let out = []
  let mut count = 0
  let sources = sk.cut_sources()
  for oi, other in sk.curves {
    if oi == ci ||
      other.spline_guide_owner() is Some(_) ||
      sources.get(oi).unwrap_or(false) {
      continue
    }
    let mut pieces = pieces_of(sk, oi)
    // An infinite line is a boundary along its whole line.
    if other.infinite {
      pieces = pieces.map(s => endless(s, near))
    }
    count += pieces.length()
    if count > MAX_PIECES {
      raise Refused("too many exact curve pieces to extend safely")
    }
    out.push((oi, pieces))
  }
  out
}

///|
/// The first geometry a line meets when it grows past the end of `ci` nearest `at`, or the
/// reach past that end when nothing is in the way. Of two curves stopping it equally far the
/// first is taken.
fn line_aim(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> LineAim? raise Refused {
  guard line_end(sk, ci, at) is Some(le) else { return None }
  let { end, at_b, end_pt, dir, length, sh, } = le
  let mut best : (Double, @values.Vec2, Int32)? = None
  let budget = { left: 1000000, }
  for other in stops_for(sk, ci, sh.point(sh.param(at))) {
    let (oi, pieces) = other
    for piece in pieces {
      for q in hits(sh, piece, budget) {
        let t = sh.param(q)
        let travel = if at_b { (t - 1.0) * length } else { -t * length }
        if travel <= TOL * 10.0 {
          continue
        }
        if best is Some((nearest, _, _)) && !(travel < nearest - TOL) {
          continue
        }
        best = Some((travel, q, oi))
      }
    }
  }
  match best {
    Some((_, q, oi)) =>
      Some({ end, hit: q, cutter: Some(oi), stop: stop_point(sk, ci, q), })
    None =>
      Some({
        end,
        hit: end_pt + dir.scale(EXTEND_REACH),
        cutter: None,
        stop: None,
      })
  }
}

///|
/// What an extend at `at` would add to line or arc `ci`, as points from the end that grows,
/// for the page to show under the cursor. `None` where extend refuses.
pub fn extend_piece(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> Array[@values.Vec2]? {
  try {
    editable(sk, ci, "Extend", live=true)
    refuse_offset_ends(sk, ci, "extend")
    if line_aim(sk, ci, at) is Some(aim) {
      return Some([at_point(sk, aim.end), aim.hit])
    }
    arc_aim(sk, ci, at).map(aim => aim.points())
  } catch {
    _ => None
  }
}

///|
/// One end of an arc growing along the arc's own circle, and what stops it. Arcs extend both
/// ways: past their `b` end counter-clockwise and past their `a` end clockwise. The path ends
/// at the arc's far end, where the arc itself begins again.
priv struct ArcAim {
  /// The arc's end that grows, and the far end the extension must not pass.
  end : Int32
  far : Int32
  /// Whether the growing end is the arc's `b` end.
  at_b : Bool
  centre : @values.Vec2
  radius : Double
  /// The angle the growing end sits at, and how far round the circle the extension travels.
  end_angle : Double
  travel : Double
  /// The point the extension stops at, and the curve that stops it there.
  hit : @values.Vec2
  cutter : Int32?
}

///|
/// The extension as points along the circle, the growing end first.
fn ArcAim::points(self : ArcAim) -> Array[@values.Vec2] {
  let n = 64
  let dir = if self.at_b { 1.0 } else { -1.0 }
  Array::makei(n + 1, i => {
    self.centre +
    @geom.from_angle(
      self.end_angle + dir * self.travel * i.to_double() / n.to_double(),
    ).scale(self.radius)
  })
}

///|
/// The end of an arc a growth starts from, the far end it must not pass, and the circle.
priv struct ArcEnd {
  end : Int32
  far : Int32
  far_pt : @values.Vec2
  at_b : Bool
  centre : @values.Vec2
  r : Double
  end_angle : Double
  /// How far round the circle the growth may travel: up to the far end.
  reach : Double
  angle_tol : Double
  far_tol : Double
}

///|
/// The end of arc `ci` nearest `toward`. `None` for a whole circle or a curve that is not an
/// arc.
fn arc_end(
  sk : @sketch.Sketch,
  ci : Int32,
  toward : @values.Vec2,
) -> ArcEnd? raise Refused {
  guard kind_of(sk, ci) is Some(Arc(a~, b~, ..)) &&
    @sketch.shape_of(sk, ci) is Some(Round(c=centre, r~, start~, sweep~)) else {
    return None
  }
  let finite = x => !(x : Double).is_nan() && !x.is_inf()
  if !(finite(r) && r > 0.0) || !finite(start) || !finite(sweep) {
    raise Refused("the arc's circle is not usable")
  }
  // A whole circle has no end to grow from.
  if sweep >= TAU - 1.0e-12 {
    return None
  }
  let (qa, qb) = (at_point(sk, a), at_point(sk, b))
  let at_b = toward.dist(qb) <= toward.dist(qa)
  let (end, far, far_pt, end_angle) = if at_b {
    (b, a, qa, start + sweep)
  } else {
    (a, b, qb, start)
  }
  Some({
    end,
    far,
    far_pt,
    at_b,
    centre,
    r,
    end_angle,
    reach: TAU - sweep,
    angle_tol: TOL / r,
    far_tol: TOL * 10.0 / r,
  })
}

///|
/// The first geometry an arc meets when it grows from the end of `ci` nearest `at`. With
/// nothing in the way the extension runs on to the arc's own far end, closing the arc into a
/// full circle.
fn arc_aim(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> ArcAim? raise Refused {
  guard arc_end(sk, ci, at) is Some(ae) else { return None }
  let {
    end,
    far,
    far_pt,
    at_b,
    centre,
    r,
    end_angle,
    reach,
    angle_tol,
    far_tol,
  } = ae
  let circle = @sketch.Shape::Round(c=centre, r~, start=0.0, sweep=TAU)
  let mut best : (Double, @values.Vec2, Int32)? = None
  let keep = (travel : Double, q, oi) => {
    if best is Some((nearest, _, _)) && !(travel < nearest - angle_tol) {
      return
    }
    best = Some((travel, q, oi))
  }
  let budget = { left: 1000000, }
  for other in stops_for(sk, ci, centre) {
    let (oi, pieces) = other
    // A circle passes over arcs lying on it, so no intersection reports them: an arc on the
    // same circle stops the extension where it begins along the way.
    if kind_of(sk, oi) is Some(Arc(..)) &&
      @sketch.shape_of(sk, oi)
      is Some(Round(c=other_c, r=other_r, start=os, sweep=ow)) &&
      other_c.dist(centre) <= TOL * 10.0 &&
      (other_r - r).abs() <= TOL * 10.0 {
      if !(ow > 0.0) || ow.is_inf() || os.is_nan() || os.is_inf() {
        raise Refused("another arc on the same circle is not usable")
      }
      let (entry, travel) = if at_b {
        (os, rem_euclid(os - end_angle, TAU))
      } else {
        (os + ow, rem_euclid(end_angle - os - ow, TAU))
      }
      // Lying on that arc already, or on the point it goes on from, leaves no gap to fill:
      // the extension could only double the arc that is there.
      let into = if at_b {
        rem_euclid(end_angle - os, TAU)
      } else {
        rem_euclid(os + ow - end_angle, TAU)
      }
      if travel <= angle_tol || into <= angle_tol || into < ow - angle_tol {
        raise Refused(
          "the arc already continues into another arc on its circle",
        )
      }
      if travel > reach + far_tol {
        continue
      }
      keep(travel, centre + @geom.from_angle(entry).scale(r), oi)
      continue
    }
    for piece in pieces {
      for q in hits(circle, piece, budget) {
        let angle = (q - centre).angle()
        let travel = rem_euclid(
          if at_b {
            angle - end_angle
          } else {
            end_angle - angle
          },
          TAU,
        )
        // The growing end itself (within the intersection's tolerance), or past the arc's far
        // end (where the extension would run over the arc).
        if travel <= far_tol || travel > reach + far_tol {
          continue
        }
        keep(travel, q, oi)
      }
    }
  }
  // Nothing stops the arc on its way round: it grows to its own far end.
  let (travel, hit, cutter) = match best {
    Some(best) => best
    None => (reach, far_pt, ci)
  }
  Some({
    end,
    far,
    at_b,
    centre,
    radius: r,
    end_angle,
    travel,
    hit,
    cutter: Some(cutter),
  })
}

///|
/// The point the extension ends at when the sketch already has one there: the arc's own far
/// end, or the end of another curve. `None` when the stop needs a new point.
fn arc_stop(sk : @sketch.Sketch, ci : Int32, aim : ArcAim) -> Int32? {
  let at_hit = p => sk.point(p) is Some(q) && q.dist(aim.hit) <= TOL * 10.0
  if at_hit(aim.far) {
    return Some(aim.far)
  }
  for i, c in sk.curves {
    if i != ci && c.kind.ends() is Some((a, b)) {
      if at_hit(a) {
        return Some(a)
      }
      if at_hit(b) {
        return Some(b)
      }
    }
  }
  None
}

///|
/// Add the arc an extension needs: on the same circle as `ci`, from the growing end to the
/// stop, sweeping the way the extension went. The id of the point it ends at.
fn add_arc_extension(
  sk : @sketch.Sketch,
  ci : Int32,
  aim : ArcAim,
  stop : Int32?,
) -> String raise Refused {
  guard kind_of(sk, ci) is Some(Arc(c~, ..)) else {
    raise Refused("only arcs extend along their circle")
  }
  let stop = match stop {
    Some(p) => p
    None => new_point(sk, aim.hit)
  }
  // An arc always sweeps counter-clockwise from `a` to `b`.
  let kind : @sketch.CurveKind = if aim.at_b {
    Arc(c~, a=aim.end, b=stop)
  } else {
    Arc(c~, a=stop, b=aim.end)
  }
  asked(() => sk.add_curve(kind)) |> ignore
  point_id(sk, stop)
}

///|
/// The point the extension stops at when the sketch already has one there: an end of another
/// curve at the hit, or a point held at another line's middle there.
fn stop_point(sk : @sketch.Sketch, ci : Int32, q : @values.Vec2) -> Int32? {
  let is_there = p => sk.point(p) is Some(at) && at.dist(q) <= TOL * 10.0
  for i, c in sk.curves {
    if i != ci &&
      c.spline_guide_owner() is None &&
      c.kind.ends() is Some((a, b)) {
      if is_there(a) {
        return Some(a)
      }
      if is_there(b) {
        return Some(b)
      }
    }
  }
  held_middle(sk, q, l => l != ci)
}

///|
/// Add the line an extension needs, from the growing end to the stop. A new point stopped in
/// the middle of a curve is pinned onto it. The id of the point it ends at.
fn add_line_extension(
  sk : @sketch.Sketch,
  aim : LineAim,
) -> String raise Refused {
  let b = match aim.stop {
    Some(p) => p
    None => {
      let p = new_point(sk, aim.hit)
      if aim.cutter is Some(cutter) {
        pin(sk, p, cutter)
      }
      p
    }
  }
  asked(() => sk.add_curve(Line(a=aim.end, b~))) |> ignore
  point_id(sk, b)
}

///|
/// Whether the growing end of an arc already carries geometry: another curve starts there, or
/// a constraint holds the point.
fn arc_end_held(sk : @sketch.Sketch, ci : Int32, end : Int32) -> Bool {
  for i, c in sk.curves {
    if i != ci && c.kind.uses(end) {
      return true
    }
  }
  sk.constraints.any(c => holds(c.kind, end))
}

///|
/// Whether constraint `kind` holds point `end` where Extend would have to move it.
fn holds(kind : @sketch.ConstraintKind, end : Int32) -> Bool {
  match kind {
    Coincident(p~, q~)
    | HorizontalPoints(p~, q~)
    | VerticalPoints(p~, q~)
    | Symmetric(p~, q~, ..) => p == end || q == end
    Fix(p~) | PointOnCurve(p~, ..) | PointAlong(p~, ..) | Midpoint(p~, ..) =>
      p == end
    _ => false
  }
}

///|
/// Solve `sk` with everything held but the points `moving`: true when they stay at `to` and
/// the others where `before` has them.
fn moves_alone(
  sk : @sketch.Sketch,
  moving : Array[Int32],
  to : @values.Vec2,
  before : Array[@values.Vec2],
) -> Bool {
  let points = []
  for i in 0..<sk.points.length() {
    if !moving.contains(i) {
      points.push(i)
    }
  }
  let radii = Array::makei(sk.curves.length(), i => i)
  if !sk.solve_with(hold={ points, radii, }, analysis=StatusOnly).ok() {
    return false
  }
  if moving.get(0) is Some(end) && !(at_point(sk, end).dist(to) <= TOL) {
    return false
  }
  points.all(i => {
    match before.get(i) {
      Some(was) => sk.points[i].pos.dist(was) <= TOL
      None => true
    }
  })
}

///|
/// Extend an arc, in either direction, up to the first geometry on the way. A free end grows
/// in place; an end that already carries geometry, or a stop at the arc's own far end, is
/// joined by a new arc instead.
fn grow_arc(
  sk : @sketch.Sketch,
  ci : Int32,
  aim : ArcAim,
) -> String raise Refused {
  let stop = arc_stop(sk, ci, aim)
  // The arc's own far end is where the arc begins again: moving the end onto it would leave a
  // whole circle.
  if (stop is Some(p) && p == aim.far) || arc_end_held(sk, ci, aim.end) {
    return add_arc_extension(sk, ci, aim, stop)
  }
  // A free end moves along instead, if the solver lets it.
  let attempt = sk.copy()
  attempt.points[aim.end].pos = aim.hit
  let before = attempt.points.map(p => p.pos)
  if !moves_alone(attempt, [aim.end], aim.hit, before) {
    return add_arc_extension(sk, ci, aim, stop)
  }
  sk.become(attempt)
  // Held to the point that is already there or to what else stopped it.
  match (stop, aim.cutter) {
    (Some(stop), _) =>
      if stop != aim.end {
        put_c(sk, Coincident(p=aim.end, q=stop))
      }
    (None, Some(cutter)) => pin(sk, aim.end, cutter)
    (None, None) => ()
  }
  point_id(sk, aim.end)
}

///|
/// Extend line or arc `ci` from the end nearest `at` up to the first geometry on its way. The
/// id of the point it now ends at. The edit is strict: use `edit(…, strict=true)`.
pub fn extend_curve(
  sk : @sketch.Sketch,
  ci : Int32,
  at : @values.Vec2,
) -> String raise Refused {
  solved_first(sk)
  editable(sk, ci, "Extend", live=true)
  let ci = detach_linked(sk, ci)
  refuse_offset_ends(sk, ci, "extend")
  guard sk.curves.get(ci) is Some(curve) else { raise Refused("curve") }
  if curve.infinite {
    raise Refused(
      "an infinite line has no end to extend: make it a normal line first",
    )
  }
  if curve.kind is Arc(..) {
    guard arc_aim(sk, ci, at) is Some(aim) else {
      raise Refused(
        "an arc that is already a whole circle has no end to extend",
      )
    }
    return grow_arc(sk, ci, aim)
  }
  if curve.kind is (Conic(..) | Spline(periodic=false, ..)) {
    raise Refused("splines and conics cannot be extended here yet")
  }
  guard line_aim(sk, ci, at) is Some(aim) else {
    raise Refused("only lines, arcs, conics and open splines can be extended")
  }
  grow_line(sk, ci, aim)
}

///|
/// The commands that measure the drawing solve it first.
fn solved_first(sk : @sketch.Sketch) -> Unit raise Refused {
  let report = sk.solve_with(analysis=Freedom)
  if !report.keeps_orientation() {
    raise Refused(
      report.failure(_ => {
        "solve the existing sketch constraints before extending"
      }),
    )
  }
}

///|
/// Grow line `ci` past the end `aim` names, to `aim.hit`. The line itself lengthens when the
/// solver can put that end there, including when another curve shares the end or the end is
/// coincident with another curve's point. A point that has to stay is left behind and the line
/// takes a new end. A new line is added only when the end cannot move and nothing on the line
/// itself explains why.
fn grow_line(
  sk : @sketch.Sketch,
  ci : Int32,
  aim : LineAim,
) -> String raise Refused {
  let end = aim.end
  let mut neighbors = false
  for i, c in sk.curves {
    if i != ci && c.spline_guide_owner() is None && c.kind.uses(end) {
      neighbors = true
    }
  }
  // An end that is only held on curves lets go of them, so the line itself runs on. When the
  // solve can't put it there, nothing is released.
  let on_curve = (c : @sketch.Constraint) => {
    c.kind is PointOnCurve(p~, ..) && p == end
  }
  if sk.constraints.any(on_curve) &&
    !sk.constraints.any(c => !on_curve(c) && holds(c.kind, end)) {
    let released = sk.copy()
    keep_constraints(released, c => !on_curve(c))
    if move_end(released, end, aim) is Some(moved) {
      sk.become(released)
      return moved
    }
  }
  // An end that is fixed, or held on a point no curve uses, leaves that point where it is and
  // the line takes a new end. Another curve that shares the point keeps it.
  if held_by_a_point(sk, end) &&
    detach_line_end(sk, ci, end, aim) is Some(moved) {
    return moved
  }
  // A corner shared with another curve, or coincident with a point that curve uses, moves when
  // that point can come along. When it cannot, the line still takes a new end and the old
  // point stays. A dimension on the line itself is named instead of a second line.
  if neighbors || coincident_with_a_used_point(sk, end) {
    if move_cluster(sk, end, aim) is Some(moved) {
      return moved
    }
    if detach_line_end(sk, ci, end, aim) is Some(moved) {
      return moved
    }
    if constraint_on_the_line(sk, ci) is Some(why) {
      raise Refused("\{why} holds this end, so the line cannot extend")
    }
    return add_line_extension(sk, aim)
  }
  // An end held by a constraint, or lying on a circle or arc, stays where it is too: the
  // extension is a new line from it.
  let ep = at_point(sk, end)
  let held = sk.constraints.any(c => holds(c.kind, end)) ||
    sk.curves.any(curve => {
      match curve.kind {
        // On the circle means its distance to the centre equals the radius.
        Circle(c~, r~) => ((ep - at_point(sk, c)).len() - r).abs() < TOL
        // An arc's own start or end: it sits on that arc.
        Arc(a~, b~, ..) =>
          ep.dist(at_point(sk, a)) < 1.0e-6 || ep.dist(at_point(sk, b)) < 1.0e-6
        _ => false
      }
    })
  if held {
    return add_line_extension(sk, aim)
  }
  // A free end moves along instead, if the solver lets it; else a new line.
  match move_end(sk, end, aim) {
    Some(moved) => moved
    None => add_line_extension(sk, aim)
  }
}

///|
/// Give line `ci` a new end at the stop and leave `end` where it is, with whatever holds it
/// and whichever other curves use it. `None` when the line itself cannot reach it.
fn detach_line_end(
  sk : @sketch.Sketch,
  ci : Int32,
  end : Int32,
  aim : LineAim,
) -> String? raise Refused {
  let detached = sk.copy()
  let new = new_point(detached, aim.hit)
  swap_point(detached, ci, end, new)
  // An id naming this line's own end goes on naming it: the point left behind takes the new
  // one.
  let own = detached.points[end]
  let line = curve_id(detached, ci)
  if own.id == "\{line}.start" || own.id == "\{line}.end" {
    let fresh = detached.points[new]
    detached.points[end] = { ..own, id: fresh.id, }
    detached.points[new] = { ..fresh, id: own.id, }
  }
  if move_end(detached, new, aim) is Some(moved) {
    sk.become(detached)
    return Some(moved)
  }
  None
}

///|
/// Whether `end` is coincident with a point that some curve uses.
fn coincident_with_a_used_point(sk : @sketch.Sketch, end : Int32) -> Bool {
  let roots = coincident_points(sk)
  guard roots.get(end) is Some(mine) else { return false }
  for i, root in roots {
    if root == mine && i != end && sk.point_used_by_curve(i) {
      return true
    }
  }
  false
}

///|
/// Hold `end` to the point that is already at the stop, or to what else stopped it.
fn hold_end(
  sk : @sketch.Sketch,
  end : Int32,
  aim : LineAim,
  with_it : Array[Int32],
) -> Unit raise Refused {
  match (aim.stop, aim.cutter) {
    (Some(stop), _) =>
      if !with_it.contains(stop) {
        put_c(sk, Coincident(p=end, q=stop))
      }
    (None, Some(cutter)) => pin(sk, end, cutter)
    (None, None) => ()
  }
}

///|
/// Move `end` and every point coincident with it to the stop. Other points stay. `None` when
/// the solver cannot put the end there.
fn move_cluster(
  sk : @sketch.Sketch,
  end : Int32,
  aim : LineAim,
) -> String? raise Refused {
  let roots = coincident_points(sk)
  let mine = roots.get(end).unwrap_or(end)
  let cluster = [end]
  for i, root in roots {
    if root == mine && i != end {
      cluster.push(i)
    }
  }
  // A fixed, linked or pierced point in the cluster has to stay.
  let locked = sk.locked_points()
  if cluster.any(i => locked.get(i).unwrap_or(false)) {
    return None
  }
  move_points(sk, cluster, aim)
}

///|
/// Move point `end` to the stop, held to what stopped it. The attempt is made on a copy, so an
/// end the solver cannot put there leaves the sketch as it was and gives `None`.
fn move_end(
  sk : @sketch.Sketch,
  end : Int32,
  aim : LineAim,
) -> String? raise Refused {
  move_points(sk, [end], aim)
}

///|
fn move_points(
  sk : @sketch.Sketch,
  points : Array[Int32],
  aim : LineAim,
) -> String? raise Refused {
  guard points is [end, ..] else { return None }
  let attempt = sk.copy()
  for i in points {
    attempt.points[i].pos = aim.hit
  }
  hold_end(attempt, end, aim, points)
  let before = sk.points.map(p => p.pos)
  if !moves_alone(attempt, points, aim.hit, before) {
    return None
  }
  sk.become(attempt)
  Some(point_id(sk, end))
}

///|
/// A constraint on line `ci` that stops the line itself from lengthening, in words a person
/// can read.
fn constraint_on_the_line(sk : @sketch.Sketch, ci : Int32) -> String? {
  for c in sk.constraints {
    match c.kind {
      Length(l~, ..) if l == ci => return Some("a length dimension")
      Equal(a~, b~) if a == ci || b == ci => return Some("an Equal constraint")
      Midpoint(l~, ..) if l == ci => return Some("a Midpoint constraint")
      LineAngle(l~, ..) if l == ci => return Some("an angle dimension")
      _ => ()
    }
  }
  None
}

///|
/// Whether point `end` stays put for its own sake: it is fixed, or coincident with points no
/// curve uses, and no other constraint speaks of it.
fn held_by_a_point(sk : @sketch.Sketch, end : Int32) -> Bool {
  let bare = p => !sk.point_used_by_curve(p)
  let mut held = sk.points.get(end) is Some(p) && p.fixed
  for constraint in sk.constraints {
    match constraint.kind {
      Fix(p~) if p == end => held = true
      Coincident(p~, q~) if (p == end && bare(q)) || (q == end && bare(p)) =>
        held = true
      PointOnCurve(p~, ..) if p == end => ()
      kind => if kind.indices().0.contains(end) { return false }
    }
  }
  held
}

///|
/// A grow step ready to apply: a line's or an arc's aim.
priv enum Grow {
  Line(LineAim)
  Arc(ArcAim)
}

///|
/// How a line or arc of a two-curve extension reaches the meeting point `q`: the growth to
/// apply and its length. `None` when `q` lies behind the chosen end, or when the curve cannot
/// grow at all.
fn reach_to(
  sk : @sketch.Sketch,
  ci : Int32,
  toward : @values.Vec2,
  q : @values.Vec2,
) -> (Grow, Double)? raise Refused {
  if line_end(sk, ci, toward) is Some(le) {
    let t = le.sh.param(q)
    let travel = if le.at_b { (t - 1.0) * le.length } else { -t * le.length }
    if travel < -TOL * 10.0 {
      return None
    }
    let aim : LineAim = {
      end: le.end,
      hit: q,
      cutter: None,
      stop: stop_point(sk, ci, q),
    }
    return Some((Line(aim), fmax(travel, 0.0)))
  }
  guard arc_end(sk, ci, toward) is Some(ae) else { return None }
  let angle = (q - ae.centre).angle()
  let travel = rem_euclid(
    if ae.at_b {
      angle - ae.end_angle
    } else {
      ae.end_angle - angle
    },
    TAU,
  )
  // Just behind the growing end is the end itself, not a whole turn round.
  let travel = if travel >= TAU - ae.angle_tol { 0.0 } else { travel }
  if travel > ae.reach + ae.far_tol {
    return None
  }
  let aim = {
    end: ae.end,
    far: ae.far,
    at_b: ae.at_b,
    centre: ae.centre,
    radius: ae.r,
    end_angle: ae.end_angle,
    travel,
    hit: q,
    cutter: None,
  }
  Some((Arc(aim), travel * ae.r))
}

///|
/// The line or circle a curve lies on, before its ends are checked.
priv enum Support {
  Line(@values.Vec2, @values.Vec2)
  Circle(@values.Vec2, Double)
}

///|
fn support_of(sk : @sketch.Sketch, ci : Int32) -> Support raise Refused {
  guard sk.curves.get(ci) is Some(c) &&
    !c.infinite &&
    c.kind is (Line(..) | Arc(..)) else {
    raise Refused(
      "only lines and arcs can be extended, and an infinite line has no end",
    )
  }
  match @sketch.shape_of(sk, ci) {
    Some(Line(a~, b~)) =>
      if (b - a).len() > TOL {
        Line(a, b - a)
      } else {
        raise Refused("a line with no length has no direction to extend")
      }
    Some(Round(c~, r~, ..)) if r > 0.0 && !r.is_inf() => Circle(c, r)
    _ => raise Refused("the curve's geometry is not usable")
  }
}

///|
/// Where two supports meet.
fn support_meets(a : Support, b : Support) -> Array[@values.Vec2] raise Refused {
  match (a, b) {
    (Line(p1, d1), Line(p2, d2)) => {
      let den = d1.cross(d2)
      if den.abs() <= 1.0e-12 * d1.len() * d2.len() {
        // Zero from the first line to the second's start: they are collinear.
        if (p2 - p1).cross(d1).abs() / d1.len() <= TOL * 10.0 {
          raise Refused(
            "these lines are collinear: they lie on one line and never meet at a point",
          )
        }
        raise Refused("these lines are parallel: they never meet")
      }
      [p1 + d1.scale((p2 - p1).cross(d2) / den)]
    }
    (Line(p, d), Circle(c, r)) | (Circle(c, r), Line(p, d)) => {
      // |p + s d - c| = r, a quadratic in s.
      let f = p - c
      let (qa, qb, qc) = (d.dot(d), 2.0 * d.dot(f), f.dot(f) - r * r)
      let disc = qb * qb - 4.0 * qa * qc
      if disc >= -1.0e-9 {
        let root = fmax(disc, 0.0).sqrt()
        [
          p + d.scale((-qb - root) / (2.0 * qa)),
          p + d.scale((-qb + root) / (2.0 * qa)),
        ]
      } else {
        []
      }
    }
    (Circle(c1, r1), Circle(c2, r2)) => {
      let dv = c2 - c1
      let d = dv.len()
      if d <= TOL {
        if (r1 - r2).abs() <= TOL * 10.0 {
          raise Refused(
            "these arcs lie on one circle: they do not meet at a point",
          )
        }
        return []
      }
      if d > r1 + r2 + TOL * 10.0 || d < (r1 - r2).abs() - TOL * 10.0 {
        return []
      }
      let along = (r1 * r1 - r2 * r2 + d * d) / (2.0 * d)
      let h = fmax(r1 * r1 - along * along, 0.0).sqrt()
      let u = dv.scale(1.0 / d)
      let m = c1 + u.scale(along)
      let perp = @values.vec2(-u.y, u.x)
      [m + perp.scale(h), m - perp.scale(h)]
    }
  }
}

///|
/// Extend two lines or arcs of the sketch until they meet, and join their two grown ends
/// there. Each grows from the end `ats` names for it, or from the end nearest the meeting
/// point. The id of the meeting point. The edit is strict: use `edit(…, strict=true)`.
pub fn extend_pair(
  sk : @sketch.Sketch,
  first : Int32,
  second : Int32,
  ats? : (@values.Vec2, @values.Vec2),
) -> String raise Refused {
  solved_first(sk)
  let cs = [first, second]
  for c in cs {
    editable(sk, c, "Extend")
  }
  if first == second {
    raise Refused(
      "`curves` names the same curve twice: give two different curves",
    )
  }
  for c in cs {
    refuse_offset_ends(sk, c, "extend")
  }
  let cands = support_meets(support_of(sk, first), support_of(sk, second))
  if cands.is_empty() {
    raise Refused(
      "these curves do not meet: there is no point to extend them to",
    )
  }
  let toward = (i, q) => {
    match ats {
      Some((a, b)) => if i == 0 { a } else { b }
      None => q
    }
  }
  // Each meeting point both curves reach by growing from their chosen ends, with the total
  // length grown. A candidate one curve cannot reach is skipped; its error is kept, and
  // returned only when no candidate works.
  let valid : Array[(@values.Vec2, Double)] = []
  let mut first_err = None
  for q in cands {
    if !q.is_finite() {
      continue
    }
    try {
      let one = reach_to(sk, first, toward(0, q), q)
      let two = reach_to(sk, second, toward(1, q), q)
      if (one, two) is (Some((_, l0)), Some((_, l1))) &&
        valid.all(x => x.0.dist(q) > TOL * 10.0) {
        valid.push((q, l0 + l1))
      }
    } catch {
      e => if first_err is None { first_err = Some(e) }
    }
  }
  if valid.is_empty() {
    if first_err is Some(e) {
      raise e
    }
    raise Refused(
      "the curves meet only where growing one would shorten it: the meeting point lies on a curve's body or behind its chosen end; pick the other end with `at`, or extend one curve to the point by hand",
    )
  }
  // The least total growth wins. Two meeting points with the same growth leave no reason to
  // choose one, so that is refused.
  let least = valid.fold(init=@double.infinity, (m, x) => fmin(m, x.1))
  guard valid.filter(x => x.1 - least <= TOL * 10.0) is [(q, _)] else {
    raise Refused(
      "the curves meet at two points that take the same growth: extend one of them by hand",
    )
  }
  if least <= TOL * 10.0 {
    raise Refused("the two curves already meet there: nothing to extend")
  }
  // The first grown end becomes the stop of the second, so the second joins it.
  let mut joined = ""
  for i, ci in cs {
    guard reach_to(sk, ci, toward(i, q), q) is Some((grow, len)) else {
      raise Refused("the curves do not meet beyond their ends")
    }
    let end = match grow {
      Line(aim) => aim.end
      Arc(aim) => aim.end
    }
    joined = if len <= TOL * 10.0 {
      point_id(sk, end)
    } else {
      match grow {
        Line(aim) => grow_line(sk, ci, aim)
        Arc(aim) => grow_arc(sk, ci, aim)
      }
    }
  }
  joined
}
