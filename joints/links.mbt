// Motion links: a value of one joint that follows a value of another.

///|
/// Passes over the motion links at most: a chain of up to this many carries its value
/// through, in whatever order its links are stored.
const MAX_LINK_PASSES : Int32 = 64

///|
/// Whether b follows a table: a cam of this design, or one that came with a linked design.
pub fn MotionLink::is_cam(self : MotionLink) -> Bool {
  self.carried_cam || self.coupling is Some(Cam(_))
}

///|
/// b's value for a's value `x`, before b's limits. No number for a cam without a whole table, so
/// that b stays where it is.
fn MotionLink::follow(self : MotionLink, x : Double) -> Double {
  if self.is_cam() {
    if self.lift.length() == CAM_SAMPLES {
      lift_at(self.lift, x) + self.offset
    } else {
      @double.not_a_number
    }
  } else {
    self.ratio * x + self.offset
  }
}

///|
fn value_at(vals : Values, v : Var) -> Double? {
  match vals.get(v.0) {
    Some(q) => q.get(v.1)
    None => None
  }
}

///|
fn set_value(vals : Values, v : Var, x : Double) -> Unit {
  if vals.get(v.0) is Some(q) && v.1 < q.length() {
    q[v.1] = x
  }
}

///|
fn copy_values(vals : Values) -> Values {
  let out : Values = SortedMap([])
  for id, q in vals {
    out[id] = q.copy()
  }
  out
}

///|
/// The links pass after pass until nothing changes, each linked value within its joint's
/// limits (`apply_links`).
fn Assembly::apply_links(self : Assembly, vals : Values) -> Unit {
  if self.links.is_empty() {
    return
  }
  let limits = self.links.map(l => {
    match self.joint(l.b) {
      Some(j) => j.limit(l.ib)
      None => None
    }
  })
  let linked = () => self.links.map(l => value_at(vals, (l.b, l.ib)))
  let mut before = linked()
  for _ in 0..<MAX_LINK_PASSES {
    for i, l in self.links {
      guard value_at(vals, (l.a, l.ia)) is Some(from) else { continue }
      let mut next = l.follow(from)
      if !@values.is_finite(next) {
        continue
      }
      if limits[i] is Some((lo, hi)) {
        next = fmin(fmax(next, lo), hi)
      }
      set_value(vals, (l.b, l.ib), next)
    }
    let now = linked()
    if now == before {
      break
    }
    before = now
  }
}

///|
/// Within the joint's limits.
pub fn Joint::clamped(self : Joint, q : Array[Double]) -> Array[Double] {
  Array::makei(q.length(), i => {
    match self.limit(i) {
      // Rust's `clamp`: a value that is no number stays so.
      Some((lo, hi)) =>
        if q[i] < lo {
          lo
        } else if q[i] > hi {
          hi
        } else {
          q[i]
        }
      None => q[i]
    }
  })
}

///|
/// The stored values, as many as its kind has.
fn Joint::stored(self : Joint) -> Array[Double] {
  Array::makei(self.kind.count(), i => self.values.get(i).unwrap_or(0.0))
}

///|
/// Every joint's values after motion links and limits (`joint_values`).
pub fn Assembly::joint_values(self : Assembly) -> Values {
  let vals : Values = SortedMap([])
  for j in self.joints {
    vals[j.id] = j.stored()
  }
  self.apply_links(vals)
  for j in self.joints {
    if vals.get(j.id) is Some(q) {
      vals[j.id] = j.clamped(q)
    }
  }
  vals
}

///|
/// The values a solve of loops leaves alone: those a link sets and those an expression does.
fn Assembly::set_values(self : Assembly) -> Vars {
  let out : Vars = SortedSet([])
  for l in self.links {
    out.insert((l.b, l.ib))
  }
  for j in self.joints {
    for i, e in j.exprs.values {
      if e is Some(_) {
        out.insert((j.id, i))
      }
    }
  }
  out
}

///|
/// The values that move each value a link sets: those its chain starts from, which no link
/// sets (`link_sources`).
fn Assembly::link_sources(
  self : Assembly,
) -> @sorted_map.SortedMap[(UInt64, Int32), Vars] {
  let into : @sorted_map.SortedMap[(UInt64, Int32), Array[Var]] = SortedMap([])
  for l in self.links {
    into.get_or_init((l.b, l.ib), () => []).push((l.a, l.ia))
  }
  let sources : @sorted_map.SortedMap[(UInt64, Int32), Vars] = SortedMap([])
  if into.is_empty() {
    return sources
  }
  let real : Vars = SortedSet([])
  for j in self.joints {
    for i in 0..<j.kind.count() {
      real.insert((j.id, i))
    }
  }
  for v, _ in into {
    let from : Vars = SortedSet([])
    let seen : Vars = SortedSet([v])
    let mut frontier = [v]
    for _ in 0..<MAX_LINK_PASSES {
      let next = []
      for w in frontier {
        for w in into.get(w).unwrap_or([]) {
          if seen.contains(w) {
            continue
          }
          seen.insert(w)
          if into.contains(w) {
            next.push(w)
          } else if real.contains(w) {
            from.insert(w)
          }
        }
      }
      if next.is_empty() {
        break
      }
      frontier = next
    }
    sources[v] = from
  }
  sources
}

///|
/// Largest length a coupling takes (mm).
const MAX_SIZE : Double = 1.0e7

///|
/// A coupling's length in mm: positive and finite (`size_of`).
pub fn Setting::length_of(
  self : Setting,
  size : Size,
) -> Double raise JointError {
  let v = match size {
    Length(v) => v
    Expression(e) => (self.eval)(e, Length)
    Circle(o) => (self.radius)(o)
  }
  if @values.is_finite(v) && v > 1.0e-9 && v <= MAX_SIZE {
    v
  } else {
    raise Invalid(
      "a gear, rack, screw or roller needs a positive length, not \{shown(v)}",
    )
  }
}

///|
/// The ratio a link's coupling gives it and a cam's table, empty for the others; `None` for a
/// plain link (`coupling_values`).
pub fn Setting::coupled(
  self : Setting,
  assembly : Assembly,
  l : MotionLink,
) -> (Double, Array[Double])? raise JointError {
  guard l.coupling is Some(coupling) else { return None }
  if coupling is Cam(cam) {
    return Some((1.0, self.cam_table(assembly, l, cam)))
  }
  let angle = (id : UInt64, i : Int32) => {
    assembly.joint(id) is Some(j) && j.kind.is_angle(i)
  }
  let turn_a = angle(l.a, l.ia)
  let turn_b = angle(l.b, l.ib)
  // Travel per radian, for a turn coupled to a travel either way round.
  let travel = (k : Double) => {
    match (turn_a, turn_b) {
      (true, false) => k
      (false, true) => 1.0 / k
      _ => raise Invalid("a rack or a screw couples a turn and a travel")
    }
  }
  let sign = (reverse : Bool) => if reverse { -1.0 } else { 1.0 }
  let ratio = match coupling {
    Gear(ra~, rb~, internal~, reverse~) => {
      if !(turn_a && turn_b) {
        raise Invalid("gears couple two turns")
      }
      self.length_of(ra) / self.length_of(rb) * sign(!internal) * sign(reverse)
    }
    RackPinion(radius~, reverse~) =>
      travel(self.length_of(radius)) * sign(reverse)
    Screw(pitch~, reverse~) =>
      travel(self.length_of(pitch) / TAU) * sign(reverse)
    Cam(_) => 1.0
  }
  Some((ratio, []))
}

///|
/// What a motion link is, as messages write it after "motion link" (`coupling_words`).
pub fn MotionLink::words(self : MotionLink) -> String {
  match self.coupling {
    Some(Gear(..)) => " (gears)"
    Some(RackPinion(..)) => " (rack and pinion)"
    Some(Screw(..)) => " (screw)"
    Some(Cam(_)) => " (cam)"
    None => if self.carried_cam { " (cam)" } else { "" }
  }
}
