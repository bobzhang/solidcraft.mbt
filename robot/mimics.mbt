// Motion links between a robot's joints, ported from `resolve_mimics` of crates/io/src/urdf.rs.

///|
/// Motion links as mimics. A tool takes a mimic only of a joint that is none itself, so a chain of
/// links goes back to its first driver.
/// One of them for each joint of the robot, and what is left out in `format`; `limit_of` is what
/// that format has for a joint's limit.
fn Robot::mimics(
  self : Robot,
  format : String,
  limit_of : (RobotJoint) -> (Double, Double)?,
  warn : (String) -> Unit,
) -> Array[Mimic?] {
  let assembly = self.assembly
  let out : Array[Mimic?] = Array::make(self.joints.length(), None)
  let name = (id : UInt64) => {
    match assembly.joints.iter().find_first(j => j.id == id) {
      Some(j) => j.name
      None => id.to_string()
    }
  }
  let index : Map[(UInt64, Int32), Int32] = Map([])
  for k, j in self.joints {
    if j.source is Some(source) {
      index[source] = k
    }
  }
  let linear : Map[(UInt64, Int32), @joints.MotionLink] = Map([])
  for l in assembly.links {
    if !l.is_cam() {
      linear[(l.b, l.ib)] = l
    }
  }
  for l in assembly.links {
    let follower = name(l.b)
    if l.is_cam() {
      warn(
        "the cam driving `\{follower}` is not linear: `\{follower}` is left free in the \{format}",
      )
      continue
    }
    guard index.get((l.b, l.ib)) is Some(at) else {
      warn(
        "the motion link to `\{follower}` is left out: that joint is not in the \{format}",
      )
      continue
    }
    // Back to the first driver; the farthest one that is in the robot counts.
    let mut driver = (l.a, l.ia)
    let mut ratio = l.ratio
    let mut offset = l.offset
    let mut found : (Int32, Double, Double)? = match index.get(driver) {
      Some(k) => Some((k, ratio, offset))
      None => None
    }
    let seen : Set[(UInt64, Int32)] = Set([(l.b, l.ib)])
    let mut round = false
    while linear.get(driver) is Some(before) {
      if seen.contains(driver) {
        round = true
        break
      }
      seen.insert(driver)
      offset += ratio * before.offset
      ratio *= before.ratio
      driver = (before.a, before.ia)
      if index.get(driver) is Some(k) {
        found = Some((k, ratio, offset))
      }
    }
    if round {
      warn(
        "motion links form a cycle through `\{follower}`: it is left free in the \{format}",
      )
      continue
    }
    guard found is Some((from, ratio, offset)) else {
      warn(
        "the joint driving `\{follower}` is not in the \{format}: `\{follower}` is left free",
      )
      continue
    }
    if !@values.is_finite(ratio) || !@values.is_finite(offset) {
      warn(
        "the motion link to `\{follower}` is not usable numbers: `\{follower}` is left free in the \{format}",
      )
      continue
    }
    let (d, f) = (self.joints[from], self.joints[at])
    if limit_of(f) is Some((lo, hi)) {
      let within = match limit_of(d) {
        Some((a, b)) => {
          let (a, b) = (ratio * a + offset, ratio * b + offset)
          Double::min(a, b) >= lo - 1.0e-9 && Double::max(a, b) <= hi + 1.0e-9
        }
        None => false
      }
      if !within {
        warn(
          "the range of `\{d.name}` can exceed the limit of `\{follower}` it drives",
        )
      }
    }
    out[at] = Some({
      joint: from,
      multiplier: ratio * f.step.unit() / d.step.unit(),
      offset: offset * f.step.unit(),
    })
  }
  out
}

///|
/// What a value of this step is multiplied by for m or rad.
fn Step::unit(self : Step) -> Double {
  if self is Prismatic {
    1.0e-3
  } else {
    1.0
  }
}
