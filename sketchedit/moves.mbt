// Moving, turning, copying and scaling what is drawn, from `move_copy_in_plane`, `scale` and
// their helpers in `crates/engine/src/cmd/sketch_modify.rs`. Texts and 3D curves are not
// covered: their points are linked, which is refused.

///|
/// What a move did besides moving.
pub struct Moved {
  /// The constraints that held the moved to what stays, and no longer could.
  released : Array[String]
  /// What keeps a turned rectangle square instead of its level and upright sides.
  added : Array[String]
  /// The dimensions of the direction of a line that was turned, which the caller has to give
  /// their new values (radians).
  angles : Array[(String, Double)]
}

///|
/// What a scale changed: the dimensions that went with the curves, which the caller has to
/// multiply too, and the constraints let go.
pub struct Scaled {
  dimensions : Array[String]
  released : Array[String]
}

///|
/// The points a constraint is about, those of its curves too.
fn points_of(
  sk : @sketch.Sketch,
  kind : @sketch.ConstraintKind,
) -> Array[Int32] {
  let (points, curves) = kind.indices()
  let out = points.copy()
  for c in curves {
    if sk.curves.get(c) is Some(curve) {
      out.append(curve.kind.point_ids())
    }
  }
  out
}

///|
/// The points of the curves, then the lone ones, each once.
fn involved_points(
  sk : @sketch.Sketch,
  cs : Array[Int32],
  ps : Array[Int32],
) -> Array[Int32] {
  let out = []
  let add = q => if !out.contains(q) { out.push(q) }
  for c in cs {
    if sk.curves.get(c) is Some(curve) {
      curve.kind.point_ids().each(add)
    }
  }
  ps.each(add)
  out
}

///|
/// Add every curve of the closed groups the curves and points belong to; the groups.
fn with_groups(
  sk : @sketch.Sketch,
  cs : Array[Int32],
  ps : Array[Int32],
) -> Array[String] {
  let groups = sk
    .groups_touching(cs, ps)
    .filter(id => sk.groups.any(g => g.id == id && !g.is_open()))
  for c in sk.group_curves(groups, true) {
    if !cs.contains(c) {
      cs.push(c)
    }
  }
  groups
}

///|
/// An ellipse goes with its axes, and an axis with its ellipse.
fn with_ellipse_axes(sk : @sketch.Sketch, cs : Array[Int32]) -> Unit {
  let axes = e => {
    let out = []
    if sk.ellipse_axis_lines(e) is Some((major, minor)) {
      if major is Some((l, _)) {
        out.push(l)
      }
      if minor is Some((l, _, _)) {
        out.push(l)
      }
    }
    out
  }
  for e in 0..<sk.curves.length() {
    guard sk.curves[e].kind is Ellipse(..) else { continue }
    let lines = axes(e)
    if cs.contains(e) || lines.any(l => cs.contains(l)) {
      for c in [e, ..lines] {
        if !cs.contains(c) {
          cs.push(c)
        }
      }
    }
  }
}

///|
/// The free points held by the moved ones alone, as the centre of a rounded rectangle is: they
/// move too.
fn riders(sk : @sketch.Sketch, moved : Array[Int32]) -> Array[Int32] {
  let out = []
  for q, p in sk.points {
    if moved.contains(q) ||
      p.fixed ||
      p.link is Some(_) ||
      sk.curves.any(c => c.kind.uses(q)) {
      continue
    }
    let tied = sk.constraints
      .map(c => points_of(sk, c.kind))
      .filter(points => points.contains(q))
    if !tied.is_empty() &&
      tied.all(points => points.all(p => p == q || moved.contains(p))) {
      out.push(q)
    }
  }
  out
}

///|
/// A residual above this is a constraint that doesn't hold, judged by the size of what it is
/// about; a direction has no length to judge by.
fn broken_at(sk : @sketch.Sketch, kind : @sketch.ConstraintKind) -> Double {
  let direction = match kind {
    Parallel(..) | Perpendicular(..) => true
    Horizontal(l~) | Vertical(l~) => sk.curves[l].infinite
    _ => false
  }
  if direction {
    return 1.0e-7
  }
  let mut far = 1.0
  for q in points_of(sk, kind) {
    far = fmax(far, at_point(sk, q).len())
  }
  1.0e-7 * far
}

///|
fn holds_at(sk : @sketch.Sketch, i : Int32) -> Bool {
  sk.constraint_residual(i) is Some(r) &&
  r <= broken_at(sk, sk.constraints[i].kind)
}

///|
/// The constraints that tie points about to move to points that stay, and hold now.
fn holding(sk : @sketch.Sketch, moved : Array[Int32]) -> Array[String] {
  let out = []
  for i, c in sk.constraints {
    let touched = points_of(sk, c.kind)
    if touched.any(q => moved.contains(q)) &&
      touched.any(q => !moved.contains(q)) &&
      holds_at(sk, i) {
      out.push(c.id)
    }
  }
  out
}

///|
/// Let go what no longer holds of `held`: the solve would pull the moved back and bend it. All
/// of `held` that is gone.
fn release_broken(sk : @sketch.Sketch, held : Array[String]) -> Array[String] {
  let broken = []
  for i, c in sk.constraints {
    if held.contains(c.id) &&
      sk.constraint_residual(i) is Some(r) &&
      r > broken_at(sk, c.kind) {
      broken.push(c.id)
    }
  }
  sk.constraints.retain(c => !broken.contains(c.id))
  held.filter(id => !sk.constraints.any(c => c.id == id))
}

///|
/// Put the curves and points through `f`; radii are multiplied by `k`.
fn transform_in_place(
  sk : @sketch.Sketch,
  cs : Array[Int32],
  ps : Array[Int32],
  f : (@values.Vec2) -> @values.Vec2,
  k : Double,
) -> Unit raise Refused {
  let points = involved_points(sk, cs, ps)
  let goes = q => f(at_point(sk, q)).dist(at_point(sk, q)) > TOL
  for q in points {
    let p = sk.points[q]
    if (p.fixed || p.link is Some(_)) && goes(q) {
      let why = if p.link is Some(_) { "projected" } else { "fixed" }
      raise Refused("point `\{p.id}` is \{why} and cannot move")
    }
  }
  let points = points.filter(q => {
    !sk.points[q].fixed && sk.points[q].link is None
  })
  // What held a point to the origin does not go along.
  let moved = points.filter(goes)
  if sk.point_index("origin") is Some(origin) {
    sk.constraints.retain(c => {
      !(c.kind is Coincident(p~, q~) &&
      ((moved.contains(p) && q == origin) || (moved.contains(q) && p == origin)))
    })
  }
  for q in points {
    sk.points[q].pos = f(at_point(sk, q))
  }
  for c in cs {
    match sk.curves[c].kind {
      Circle(c=p, r~) => sk.curves[c].kind = Circle(c=p, r=r * k)
      Ellipse(c=p, m~, r~) => sk.curves[c].kind = Ellipse(c=p, m~, r=r * k)
      _ => ()
    }
  }
  sk.follow_pattern_seeds()
}

///|
/// Turn the constraints that follow the axes of the sketch with what was turned by `angle`:
/// they swap at odd quarter turns, and at an angle that is no quarter they go, a rectangle
/// staying one by what takes their place.
fn rotate_axis_constraints(
  sk : @sketch.Sketch,
  moved : Array[Int32],
  angle : Double,
) -> (Array[String], Array[(String, Double)]) raise Refused {
  let quarters = rem_euclid(angle, TAU) / (PI / 2.0)
  let turns = quarters.round()
  let square = (quarters - turns).abs() < 1.0e-10
  if square && rem_euclid(turns, 4.0) == 0.0 {
    return ([], [])
  }
  let odd = square && rem_euclid(turns, 2.0) == 1.0
  let angles = []
  let (level, upright) = ([], [])
  keep_constraints(sk, c => {
    if c.driven {
      return true
    }
    let points = points_of(sk, c.kind)
    if points.is_empty() || !points.all(q => moved.contains(q)) {
      return true
    }
    let swapped : @sketch.ConstraintKind = match c.kind {
      Horizontal(l~) => Vertical(l~)
      Vertical(l~) => Horizontal(l~)
      HorizontalPoints(p~, q~) => VerticalPoints(p~, q~)
      VerticalPoints(p~, q~) => HorizontalPoints(p~, q~)
      DistanceX(p~, q~, value~) => DistanceY(p~, q~, value~)
      DistanceY(p~, q~, value~) => DistanceX(p~, q~, value~)
      PointCircleDistance(p~, c~, value~, inside~, far~, axis~) if !(axis
        is Aligned) =>
        PointCircleDistance(
          p~,
          c~,
          value~,
          inside~,
          far~,
          axis=quarter_turned(axis),
        )
      CircleCircleDistance(a~, b~, value~, circles~, axis~) if !(axis is Aligned) =>
        CircleCircleDistance(
          a~,
          b~,
          value~,
          circles~,
          axis=quarter_turned(axis),
        )
      LineAngle(l~, value~) => {
        let turned = rem_euclid(value + angle + PI, TAU) - PI
        c.kind = LineAngle(l~, value=turned)
        angles.push((c.id, turned))
        return true
      }
      _ => return true
    }
    if odd {
      c.kind = swapped
    }
    if !square {
      match c.kind {
        Horizontal(l~) => level.push(l)
        Vertical(l~) => upright.push(l)
        _ => ()
      }
    }
    square
  })
  (keep_rectangles(sk, level, upright), angles)
}

///|
fn quarter_turned(axis : @sketch.LinearAxis) -> @sketch.LinearAxis {
  match axis {
    Aligned => Aligned
    Horizontal => Vertical
    Vertical => Horizontal
  }
}

///|
/// Lines that were level and upright and are neither any more: parallel among themselves, and
/// one pair perpendicular, where the rest doesn't say so already.
fn keep_rectangles(
  sk : @sketch.Sketch,
  level : Array[Int32],
  upright : Array[Int32],
) -> Array[String] raise Refused {
  guard level.get(0) is Some(h) && upright.get(0) is Some(v) else { return [] }
  let wanted : Array[@sketch.ConstraintKind] = []
  for b in level[1:] {
    wanted.push(Parallel(a=h, b~))
  }
  for b in upright[1:] {
    wanted.push(Parallel(a=v, b~))
  }
  wanted.push(Perpendicular(a=h, b=v))
  let added = []
  for kind in wanted {
    if sk.same_constraint(kind) is Some(_) {
      continue
    }
    let id = add_c(sk, kind)
    let report = sk.copy().solve()
    if report.ok() && !report.redundant.contains(id) {
      added.push(id)
    } else {
      sk.constraints.retain(c => c.id != id)
    }
  }
  added
}

///|
fn turned(
  center : @values.Vec2,
  angle : Double,
  by : @values.Vec2,
) -> (@values.Vec2) -> @values.Vec2 {
  let (s, c) = (@det.sin(angle), @det.cos(angle))
  q => {
    let d = q - center
    center + @values.vec2(d.x * c - d.y * s, d.x * s + d.y * c) + by
  }
}

///|
/// Turn curves and points, by id, by `angle` (radians) about `center`, then move them.
/// What ties them to the rest is let go where it can't hold.
pub fn move_entities(
  sk : @sketch.Sketch,
  ids : Array[String],
  by : @values.Vec2,
  angle~ : Double = 0.0,
  center~ : @values.Vec2 = @values.vec2(0.0, 0.0),
) -> Moved raise Refused {
  let (cs, ps) = entities(sk, ids)
  let groups = with_groups(sk, cs, ps)
  with_ellipse_axes(sk, cs)
  for g in with_groups(sk, cs, ps) {
    if !groups.contains(g) {
      groups.push(g)
    }
  }
  ps.append(riders(sk, involved_points(sk, cs, ps)))
  let moved = involved_points(sk, cs, ps)
  let held = holding(sk, moved)
  transform_in_place(sk, cs, ps, turned(center, angle, by), 1.0)
  let released = release_broken(sk, held)
  let before = sk.constraints.map(c => c.id)
  let (added, angles) = rotate_axis_constraints(sk, moved, angle)
  sk.hold_added(groups, before)
  { released, added, angles, }
}

///|
/// Copy curves and points, by id, turned by `angle` (radians) about `center` and moved. The
/// copies are free: only what is drawn is copied. The ids of the new curves.
pub fn copy_entities(
  sk : @sketch.Sketch,
  ids : Array[String],
  by : @values.Vec2,
  angle~ : Double = 0.0,
  center~ : @values.Vec2 = @values.vec2(0.0, 0.0),
) -> Array[String] raise Refused {
  let (cs, ps) = entities(sk, ids)
  // The copy of a whole group is a group with an axis of its own.
  let whole = sk.groups.filter(g => {
    !g.is_open() &&
    g.curves.all(id => sk.curve_index(id) is Some(c) && cs.contains(c))
  })
  let axes = whole.filter_map(g => sk.curve_index(g.axis))
  let sources = []
  for c in cs {
    if !axes.contains(c) && !sources.contains(c) {
      sources.push(c)
    }
  }
  let (made, _) = copy_through(
    sk,
    sources,
    ps,
    turned(center, angle, by),
    _ => false,
    flip=false,
  )
  for g in whole {
    let copies = []
    for id in g.curves {
      if sk.curve_index(id) is Some(c) &&
        sources.search(c) is Some(k) &&
        made.get(k) is Some(n) {
        copies.push(curve_id(sk, n))
      }
    }
    if copies.length() == g.curves.length() {
      ignore(sk.make_group(copies, g.scale, name?=g.name)) catch {
        e => raise Refused(words(e))
      }
    }
  }
  ids_of(sk, made)
}

///|
/// Scale curves and points, by id, by `factor` about `base`, with the dimensions among them.
pub fn scale_entities(
  sk : @sketch.Sketch,
  ids : Array[String],
  factor : Double,
  base~ : @values.Vec2 = @values.vec2(0.0, 0.0),
) -> Scaled raise Refused {
  if !(factor >= 1.0e-6 && factor <= 1.0e6) {
    raise Refused("`factor` must be a number from 0.000001 to 1000000")
  }
  let (cs, ps) = entities(sk, ids)
  let groups = with_groups(sk, cs, ps)
  with_ellipse_axes(sk, cs)
  for g in with_groups(sk, cs, ps) {
    if !groups.contains(g) {
      groups.push(g)
    }
  }
  let moved = involved_points(sk, cs, ps)
  let held = holding(sk, moved)
  transform_in_place(sk, cs, ps, q => base + (q - base).scale(factor), factor)
  sk.scale_group_lengths(groups, factor) catch {
    e => raise Refused(words(e))
  }
  let dimensions = []
  if factor != 1.0 {
    for c in sk.constraints {
      guard c.kind.value() is Some(value) && !c.driven && !c.kind.is_angle() else {
        continue
      }
      let points = points_of(sk, c.kind)
      // A circle's centre may go with another curve while its radius stays.
      let round_stays = c.kind.indices().1.any(i => {
        !cs.contains(i) && sk.curves[i].kind is (Circle(..) | Ellipse(..))
      })
      if points.is_empty() || !points.all(q => moved.contains(q)) || round_stays {
        continue
      }
      c.set_value(value * factor)
      dimensions.push(c.id)
    }
  }
  { dimensions, released: release_broken(sk, held), }
}
