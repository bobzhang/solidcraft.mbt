// Ported from crates/engine/src/cmd/drawing_view.rs (`default_view_shift`, `clear_of`): how a view
// placed by default keeps clear of the others and inside its sheet.

///|
/// How far a view with the box `ours` moves from its usual place, out along `toward` past what is in
/// its way, or back to its parent into the sheet; nothing where neither works.
fn Room::shift(
  self : Room,
  ours : Aabb2,
  parent : Aabb2,
  others : Array[Aabb2],
  toward : Vec2,
) -> Vec2 {
  let none = vec2(0.0, 0.0)
  if self.clear_of(ours, others, toward) is Some(by) {
    return by
  }
  if self.holds(ours) || others.iter().any(o => shares_area(ours, o)) {
    return none
  }
  let back = -toward
  guard into_space(back, ours, self.space) is Some(to_border) else {
    return none
  }
  let inside = shifted(ours, back.scale(to_border))
  let past_block = match self.block {
    Some(block) if !self.clear_of_block(inside) =>
      past_by_gap(back, inside, block, 0.0)
    _ => 0.0
  }
  let pull = to_border + past_block
  // It stops at its parent.
  let gap = -past_by_gap(toward, ours, parent, 0.0)
  if !finite(pull) || pull > gap + EPS {
    return none
  }
  let by = back.scale(pull)
  let at = shifted(ours, by)
  if self.holds(at) && !others.iter().any(o => shares_area(at, o)) {
    by
  } else {
    none
  }
}

///|
fn shares_area(a : Aabb2, b : Aabb2) -> Bool {
  fmin(a.max.x, b.max.x) - fmax(a.min.x, b.min.x) > EPS &&
  fmin(a.max.y, b.max.y) - fmax(a.min.y, b.min.y) > EPS
}

///|
/// How far along `toward` the box clears all in its way by the usual gap, inside the room.
fn Room::clear_of(
  self : Room,
  ours : Aabb2,
  others : Array[Aabb2],
  toward : Vec2,
) -> Vec2? {
  let in_way = others.copy()
  if self.block is Some(block) {
    in_way.push(block)
  }
  let mut by = vec2(0.0, 0.0)
  // Each is passed once, one step leads into the room, and the last is taken.
  for _ in 0..<(others.length() + 3) {
    let at = shifted(ours, by)
    let reach = if by == vec2(0.0, 0.0) {
      at
    } else {
      behind(at, toward, DEFAULT_GAP_MM)
    }
    let mut step = None
    for other in in_way {
      if shares_area(reach, other) {
        let past = past_by_gap(toward, at, other, DEFAULT_GAP_MM)
        step = Some(
          match step {
            Some(far) => fmax(far, past)
            None => past
          },
        )
      }
    }
    match step {
      Some(step) =>
        if finite(step) && step > 0.0 {
          by = by + toward.scale(step)
        } else {
          return None
        }
      None => {
        if self.holds(at) {
          return Some(by)
        }
        guard into_space(toward, at, self.space) is Some(step) && step > 0.0 else {
          return None
        }
        by = by + toward.scale(step)
      }
    }
  }
  None
}

///|
/// The box grown by `gap` on the side it came from.
fn behind(at : Aabb2, toward : Vec2, gap : Double) -> Aabb2 {
  let grow = (q : Double, lo : Double, hi : Double) => {
    if q > EPS {
      (lo - gap, hi)
    } else if q < -EPS {
      (lo, hi + gap)
    } else {
      (lo, hi)
    }
  }
  let (x0, x1) = grow(toward.x, at.min.x, at.max.x)
  let (y0, y1) = grow(toward.y, at.min.y, at.max.y)
  { min: vec2(x0, y0), max: vec2(x1, y1), }
}

///|
/// How far the box moves along `toward` to be inside `space`; None when that way doesn't lead in.
fn into_space(toward : Vec2, at : Aabb2, space : Aabb2) -> Double? {
  let enters = (
    q : Double,
    lo : Double,
    hi : Double,
    space_lo : Double,
    space_hi : Double,
  ) => {
    match (lo < space_lo - EPS, hi > space_hi + EPS) {
      (false, false) => Some(0.0)
      (true, false) if q > EPS => Some((space_lo - lo) / q)
      (false, true) if q < -EPS => Some((space_hi - hi) / q)
      _ => None
    }
  }
  guard enters(toward.x, at.min.x, at.max.x, space.min.x, space.max.x)
    is Some(x) &&
    enters(toward.y, at.min.y, at.max.y, space.min.y, space.max.y) is Some(y) else {
    return None
  }
  let step = fmax(x, y)
  if finite(step) {
    Some(step)
  } else {
    None
  }
}

///|
/// How far along `toward` the box is `gap` past `other` on one axis.
fn past_by_gap(
  toward : Vec2,
  at : Aabb2,
  other : Aabb2,
  gap : Double,
) -> Double {
  let clears = (
    q : Double,
    lo : Double,
    hi : Double,
    their_lo : Double,
    their_hi : Double,
  ) => {
    if q > EPS {
      (their_hi + gap - lo) / q
    } else if q < -EPS {
      (their_lo - gap - hi) / q
    } else {
      @double.infinity
    }
  }
  fmin(
    clears(toward.x, at.min.x, at.max.x, other.min.x, other.max.x),
    clears(toward.y, at.min.y, at.max.y, other.min.y, other.max.y),
  )
}
