// The values and angles a joint starts with when it is made or changed. Ported from
// `least_turn_angle` and `values_holding_poses` of `crates/doc/src/joints.rs` and from
// `crates/doc/src/joints_relations.rs`.

///|
/// The rest angle that turns B least: the joint's own angle within a half turn, or a half
/// turn more (`least_turn_angle`).
pub fn Setting::least_turn_angle(self : Setting, j : Joint) -> Double {
  let base = {
    let b = rem_euclid(j.angle, PI)
    if @values.is_finite(b) && PI - b > 1.0e-9 {
      b
    } else {
      0.0
    }
  }
  let fa = self.origin_frame(j.a) catch { _ => return base }
  let fb = self.origin_frame(j.b) catch { _ => return base }
  let frames = Frames::of(j.offset_frame_a(fa), fb)
  let ta = self.world(j.a.occurrence)
  let tb = self.world(j.b.occurrence)
  let q = j.clamped(j.stored())
  let turn = (angle : Double) => {
    match frames.through({ ..j, angle, }, q, true, ta) {
      Some(m) => Some(mismatch(m, tb).1)
      None => None
    }
  }
  match (turn(base), turn(base + PI)) {
    (Some(none), Some(half)) if half + 1.0e-9 < none => base + PI
    _ => base
  }
}

///|
/// The values that come nearest to holding both parts where they are, when an origin has
/// moved inside its part (`values_holding_poses`).
pub fn Setting::values_holding_poses(
  self : Setting,
  j : Joint,
) -> Array[Double]? {
  let n = j.kind.count()
  if n == 0 {
    return None
  }
  let fa = self.origin_frame(j.a) catch { _ => return None }
  let fb = self.origin_frame(j.b) catch { _ => return None }
  let frames = Frames::of(j.offset_frame_a(fa), fb)
  let ta = self.world(j.a.occurrence)
  let tb = self.world(j.b.occurrence)
  let x = j.clamped(j.stored())
  let bounds = Array::makei(n, i => {
    if j.exprs.value(i) is Some(_) {
      (x[i], x[i])
    } else {
      j.limit(i).unwrap_or((@double.neg_infinity, @double.infinity))
    }
  })
  // B's origin, and its axes at 10 mm.
  let gaps = (q : Array[Double]) => {
    guard frames.through(j, q, true, ta) is Some(m) else { return None }
    let out = []
    for part in [(3, 1.0), (0, 10.0), (1, 10.0), (2, 10.0)][:] {
      for r in 0..<3 {
        out.push((m.at(part.0, r) - tb.at(part.0, r)) * part.1)
      }
    }
    if out.all(@values.is_finite) {
      Some(out)
    } else {
      None
    }
  }
  ignore(least_squares(gaps, x, bounds, 1.0e-9))
  if x.all(@values.is_finite) {
    Some(x)
  } else {
    None
  }
}

///|
/// Starting turns tried for each of the first three angles.
let turns : ReadOnlyArray[Double] = [0.0, HALF_PI, PI, -HALF_PI]

///|
/// The values that move B least from where it is now (`relation_values`): for relations,
/// constraints and joints that close a loop.
pub fn Setting::relation_values(self : Setting, j : Joint) -> Array[Double]? {
  let fa = self.origin_frame(j.a) catch { _ => return None }
  let fb = self.origin_frame(j.b) catch { _ => return None }
  let size = match (self.component_of(j.b.part()) catch { _ => 0 }) {
    0 if j.b.part() != 0 => 0.0
    component => (self.size)(component)
  }
  values_between(
    j,
    self.world(j.a.occurrence).times(j.offset_frame_a(fa)),
    self.world(j.b.occurrence).times(fb),
    size,
  )
}

///|
/// The values that bring B's frame nearest to `fb`, both frames in the world; a turn weighs
/// as far as it moves a point `size` away.
///
/// An angle relation is fitted at its own angle, not at the tilt its parts have: SolidCraft 0.70.0
/// does so too (30 of them made at random, their values the same to the last bit). 0.71.0 starts
/// them at the tilt the parts have.
fn values_between(
  j : Joint,
  fa : Mat,
  fb : Mat,
  size : Double,
) -> Array[Double]? {
  guard fa.inverse() is Some(inverse) else { return None }
  let now = inverse.times(fb)
  let scale = if size < 1.0 { 1.0 } else if size > 1.0e5 { 1.0e5 } else { size }
  let n = j.kind.count()
  let angles = []
  for i in 0..<n {
    if j.kind.is_angle(i) {
      angles.push(i)
    }
  }
  let gaps = (q : Array[Double]) => {
    let m = j.link(q)
    let out = []
    for c in 0..<4 {
      let w = if c == 3 { 1.0 } else { scale }
      for r in 0..<3 {
        out.push((m.at(c, r) - now.at(c, r)) * w)
      }
    }
    if out.all(@values.is_finite) {
      Some(out)
    } else {
      None
    }
  }
  let bounds = Array::make(n, (@double.neg_infinity, @double.infinity))
  let tried = if angles.length() < 3 { angles.length() } else { 3 }
  let mut best : (Double, Array[Double])? = None
  let mut starts = 1
  for _ in 0..<tried {
    starts *= 4
  }
  for k in 0..<starts {
    let q = Array::make(n, 0.0)
    let mut code = k
    for i in 0..<tried {
      q[angles[i]] = turns[code % 4]
      code /= 4
    }
    ignore(least_squares(gaps, q, bounds, 0.0))
    guard gaps(q) is Some(r) else { continue }
    let cost = sum_of_squares(r)
    if best is Some((least, _)) && !(cost < least - 1.0e-12) {
      continue
    }
    best = Some((cost, q))
  }
  guard best is Some((_, q)) else { return None }
  for i in angles {
    q[i] = rem_euclid(q[i] + PI, TAU) - PI
  }
  // A mate that centres its faces brings their centres together.
  if j.constraint is Some(Mate) &&
    j.center_faces &&
    j.a.snap is FaceCenter(..) &&
    j.b.snap is FaceCenter(..) {
    for i, name in j.kind.dofs() {
      if name is ("x" | "y") {
        q[i] = 0.0
      }
    }
  }
  Some(q)
}
