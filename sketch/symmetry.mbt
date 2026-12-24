// The plane geometry behind a line symmetry: where a line's ends go so that it
// lies on a mirror image or a bisector. Ported from
// `crates/sketch/src/symmetry_seed.rs`. The solver uses the first and the last;
// the engine command that adds a symmetry uses them all.

///|
/// `v` mirrored about the unit direction `axis`.
fn reflect_along(axis : @values.Vec2, v : @values.Vec2) -> @values.Vec2 {
  axis.scale(2.0 * v.dot(axis)) - v
}

///|
/// A point the mirror image of the line `a0`..`a1` about the axis through `o`
/// and `e` passes through, and its unit direction. `None` when either line has
/// no direction.
pub fn mirror_target(
  a0 : @values.Vec2,
  a1 : @values.Vec2,
  o : @values.Vec2,
  e : @values.Vec2,
) -> (@values.Vec2, @values.Vec2)? {
  guard (e - o).normalized() is Some(axis) else { return None }
  guard reflect_along(axis, a1 - a0).normalized() is Some(direction) else {
    return None
  }
  Some((o + reflect_along(axis, a0 - o), direction))
}

///|
/// The supports a symmetry axis can take so that lines `a0`..`a1` and `b0`..`b1`
/// mirror each other: an anchor point and up to two directions. `mid` is the
/// axis' midpoint, used to place the anchor on a parallel midline. `None` when
/// either line has no direction.
pub fn axis_supports(
  a0 : @values.Vec2,
  a1 : @values.Vec2,
  b0 : @values.Vec2,
  b1 : @values.Vec2,
  mid : @values.Vec2,
) -> (@values.Vec2, (@values.Vec2?, @values.Vec2?))? {
  guard (a1 - a0).normalized() is Some(u) && (b1 - b0).normalized() is Some(v) else {
    return None
  }
  let cross = u.cross(v)
  if cross.abs() <= @geom.EPS {
    // Parallel supports have a parallel midline. Coincident supports also admit a
    // perpendicular axis through any point: that through the axis' midpoint.
    let anchor = (a0 + b0).scale(0.5)
    let perpendicular = if u.cross(b0 - a0).abs() <= @geom.EPS {
      Some(u.perp())
    } else {
      None
    }
    Some((anchor + u.scale((mid - anchor).dot(u)), (Some(u), perpendicular)))
  } else {
    let crossing = a0 + u.scale((b0 - a0).cross(v) / cross)
    Some((crossing, ((u + v).normalized(), (u - v).normalized())))
  }
}

///|
/// How far a line with ends `p` and `q` lies from the line it replaces, with ends
/// `l0` and `l1`.
pub fn seed_distance(
  p : @values.Vec2,
  q : @values.Vec2,
  l0 : @values.Vec2,
  l1 : @values.Vec2,
) -> Double {
  @det.hypot(p.dist(l0), q.dist(l1))
}

///|
/// New positions for the ends of the line `p0`..`p1` put on the line through
/// `anchor` along `direction`, keeping its length when both can move.
pub fn line_on_support(
  p0 : @values.Vec2,
  p1 : @values.Vec2,
  movable : (Bool, Bool),
  anchor : @values.Vec2,
  direction : @values.Vec2,
) -> (@values.Vec2?, @values.Vec2?)? {
  let delta = p1 - p0
  let len = delta.len()
  let along = delta.dot(direction)
  let back = along < 0.0 || 1.0 / along < 0.0
  let step = direction.scale(if back { -len } else { len })
  fn project(point : @values.Vec2) {
    anchor + direction.scale((point - anchor).dot(direction))
  }

  match movable {
    (true, true) => {
      let mid = project((p0 + p1).scale(0.5))
      Some((Some(mid - step.scale(0.5)), Some(mid + step.scale(0.5))))
    }
    (true, false) => Some((Some(project(p1) - step), None))
    (false, true) => Some((None, Some(project(p0) + step)))
    (false, false) => None
  }
}
