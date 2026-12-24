// How far a joint moves before its parts meet. Ported from `find_limits` and `run` of
// `crates/engine/src/cmd/motion_sweep.rs`.

///|
/// What ends a side of a value's range.
#derive(Eq, Debug)
pub(all) enum Stop {
  /// Two parts meet, at a point of the world.
  Contact(a~ : String, b~ : String, at~ : @values.Vec3)
  /// A closed loop can't close any farther.
  Loop
  /// Another value's limit.
  Limit
  /// Nothing is met within a turn.
  Turn
  /// Nothing is met as far as the parts reach.
  Range
  /// The search took too much work: checked clear up to there.
  Budget
}

///|
/// The range of one value of a joint, in degrees or mm.
#derive(Eq, Debug)
pub(all) struct Found {
  index : Int32
  /// What the value is: `rotation`, `slide`, ….
  dof : String
  angle : Bool
  /// The value now.
  value : Double
  /// `None` for a side without an end.
  min : Double?
  max : Double?
  min_by : Stop
  max_by : Stop
  /// How far each side was searched.
  range : Double
}

///|
#derive(Eq, Debug)
pub(all) struct Limits {
  values : Array[Found]
  /// The most a part moves between where a stop was found and where the parts meet, in mm.
  refine : Double
  /// How far the meshes may be off the faces: 0 when they are all flat.
  tolerance : Double
  /// How many pairs of parts were checked.
  pairs : Int32
  /// The parts that touch where the search starts. They stop it only once they go into each
  /// other.
  touching : Array[(String, String)]
}

///|
/// What to search.
pub(all) struct Ask {
  joint : UInt64
  /// One value; every value when `None`.
  index : Int32?
  /// In mm, 0.01 when `None`.
  refine : Double?
  /// Between two samples, in degrees or mm; fine enough that no part jumps another when `None`.
  step : Double?
  /// The occurrences to check against each other, 0 for the root's bodies; all when `None`.
  among : Array[UInt64]?
  /// Check `among` only against these.
  against : Array[UInt64]?
}

///|
pub fn Ask::of(joint : UInt64) -> Ask {
  { joint, index: None, refine: None, step: None, among: None, against: None, }
}

///|
const MOST_SAMPLES = 4096

///|
const MOST_HALVINGS = 64

///|
/// The vertices to place in one sweep.
const MOST_PLACED = 50000000

///|
/// The work of one side: half of what 32 bits hold, as in the browser.
const MOST_WORK : Double = 2147483647.0

///|
/// The most shared volumes one side works out.
const MOST_VOLUMES = 2048

///|
const PI = 3.141592653589793

///|
const TURN : Double = 6.283185307179586

///|
fn degrees(v : Double) -> Double {
  v * (180.0 / PI)
}

///|
fn radians(v : Double) -> Double {
  v * (PI / 180.0)
}

///|
fn above_zero(
  value : Double?,
  name : String,
  most : Double,
) -> Double? raise @joints.JointError {
  if value is Some(v) && !(@values.is_finite(v) && v > 0.0 && v <= most) {
    raise Invalid("`\{name}` must be a number above 0, at most \{most}")
  }
  value
}

///|
/// Whether a joint keeps its value when it is asked for another.
fn keeps_value(assembly : @joints.Assembly, id : UInt64) -> Bool {
  assembly.joint(id) is Some(j) &&
  j.suppressed &&
  !assembly.links.any(l => l.a == id || l.b == id)
}

///|
/// Why a value has nothing to search: a motion link sets it.
fn followed(assembly : @joints.Assembly, id : UInt64, index : Int32) -> String? {
  guard assembly.links.iter().find_first(l => l.b == id && l.ib == index)
    is Some(link) else {
    return None
  }
  if keeps_value(assembly, link.a) {
    return None
  }
  guard assembly.joint(id) is Some(follower) &&
    assembly.joint(link.a) is Some(driver) else {
    return None
  }
  let dof = (j : @joints.Joint, i : Int32) => {
    j.kind.dofs().get(i).unwrap_or("value")
  }
  let from = if link.a == id { "its" } else { "\{driver.name}'s" }
  Some(
    "\{follower.name}'s \{dof(follower, index)} follows \{from} \{dof(driver, link.ia)} through a motion link\{link.words()}: sweep that value instead",
  )
}

///|
/// How far each value of a joint can go either way from where it is, until parts meet, a loop
/// can't close or another limit is reached. The value's own limits are left out. The design is
/// only read.
pub fn Scene::find_limits(
  self : Scene,
  ask : Ask,
) -> Limits raise @joints.JointError {
  let id = ask.joint
  guard self.assembly.joint(id) is Some(joint) else {
    raise Unknown("joint \{id}")
  }
  let count = joint.kind.dofs().length()
  if count == 0 {
    raise Invalid("a rigid joint does not move")
  }
  if keeps_value(self.assembly, id) {
    raise Invalid(
      "\{joint.name} is suppressed: it moves nothing (joint.edit with suppressed: false turns it back on)",
    )
  }
  let asked : Array[Int32] = match ask.index {
    Some(i) => {
      if i < 0 || i >= count {
        raise Invalid("`index` must be below \{count}, the joint's value count")
      }
      [i]
    }
    None => Array::makei(count, i => i)
  }
  let free = asked.filter(i => followed(self.assembly, id, i) is None)
  if free.is_empty() {
    for i in asked {
      if followed(self.assembly, id, i) is Some(why) {
        raise Invalid(why)
      }
    }
  }
  let refine = above_zero(ask.refine, "refine", 1000.0).unwrap_or(0.01)
  let step = above_zero(ask.step, "step", 1.0e9)
  let geometry = self.checked(ask)
  let paired = !geometry.pairs.is_empty()
  if ask.among is Some(_) && !paired {
    raise Invalid(
      "no pairs of parts to check: list two or more `occurrences` with bodies, or give `against`",
    )
  }
  let start : Pose = { setting: self.setting, assembly: self.assembly, }
  let reach = if paired {
    geometry.bounds(geometry.frames(start)).size().len()
  } else {
    0.0
  }
  if paired && !(@values.is_finite(reach) && reach > 0.0) {
    raise Invalid("the parts have no size to search over")
  }
  let values : Array[Found] = []
  let mut first : Swept? = None
  for index in free {
    let angle = joint.kind.is_angle(index)
    let shown = (v : Double) => if angle { degrees(v) } else { v }
    let now = joint.values.get(index).unwrap_or(0.0)
    if !@values.is_finite(now) {
      raise Invalid("the joint's value is not a number")
    }
    let range = if angle { TURN } else { reach }
    let step = match step {
      Some(x) => Some(if angle { radians(x) } else { x })
      None => if paired { None } else { Some(radians(1.0)) }
    }
    let side = (to : Double) => {
      if !angle && !paired {
        return None
      }
      Some(geometry.sweep({ id, index, from: now, to, step, refine, }))
    }
    // An angle is searched a turn up, then down to a turn below where that stopped.
    let up = side(now + range)
    let up_stop = match up {
      Some(s) => s.stop
      None => None
    }
    let to = if angle {
      (match up_stop {
        Some((v, _)) => v
        None => now
      }) -
      TURN
    } else {
      now - range
    }
    let down_stop = match side(to) {
      Some(s) => s.stop
      None => None
    }
    let open = (stop : (Double, Stop)?) => {
      match stop {
        Some((v, by)) => (Some(v), by)
        None => (None, Stop::Range)
      }
    }
    let (min, max) : ((Double?, Stop), (Double?, Stop)) = match
      (angle, up_stop, down_stop) {
      (true, None, None) =>
        ((Some(now - TURN / 2.0), Turn), (Some(now + TURN / 2.0), Turn))
      (true, None, Some((v, by))) => ((Some(v), by), (Some(v + TURN), Turn))
      (true, Some((v, by)), None) => ((Some(v - TURN), Turn), (Some(v), by))
      (_, up, down) => (open(down), open(up))
    }
    values.push({
      index,
      dof: joint.kind.dofs()[index],
      angle,
      value: shown(now),
      min: min.0.map(shown),
      max: max.0.map(shown),
      min_by: min.1,
      max_by: max.1,
      range: shown(range),
    })
    if first is None {
      first = up
    }
  }
  let keys : Set[(Key, Key)] = Set([])
  if first is Some(_) {
    for pair in geometry.pairs {
      keys.insert(pair.key())
    }
  }
  {
    values,
    refine,
    tolerance: match first {
      Some(_) => {
        let mut most = 0.0
        for i in 0..<geometry.bodies.length() {
          most = fmax(most, geometry.solid(i).chord)
        }
        most
      }
      None => 0.0
    },
    pairs: keys.length(),
    touching: match first {
      Some(s) => s.touching
      None => []
    },
  }
}

///|
/// The pairs of parts to check (`checked_pairs`).
fn Scene::checked(self : Scene, ask : Ask) -> Geometry raise @joints.JointError {
  let known = (list : Array[UInt64]) => {
    for id in list {
      if id != 0 && !self.setting.parts.any(p => p.id == id) {
        raise @joints.JointError::Unknown("occurrence \{id}")
      }
    }
  }
  match (ask.among, ask.against) {
    (None, Some(_)) =>
      raise Invalid(
        "`against` checks the `occurrences` against other parts: list them too",
      )
    (None, None) =>
      Geometry::of(
        self,
        [..self.setting.parts.map(p => p.id), 0],
        None,
        "check fewer parts: list the `occurrences`",
      )
    (Some(among), against) => {
      known(among)
      known(against.unwrap_or([]))
      let own = self.solids.filter(s => s.component == 0).length()
      let mut members = 0
      for id in [..among, ..against.unwrap_or([])] {
        members += if id == 0 && own > 1 { own } else { 1 }
      }
      if members < 2 {
        raise Invalid(
          "list two or more occurrences to check against each other",
        )
      }
      Geometry::of(
        self,
        among,
        against,
        if against is Some(_) {
          "list fewer or smaller parts in `occurrences` or `against`"
        } else {
          "list fewer or smaller parts in `occurrences`"
        },
      )
    }
  }
}

///|
/// One way to go.
priv struct Way {
  id : UInt64
  index : Int32
  from : Double
  to : Double
  step : Double?
  refine : Double
}

///|
priv struct Swept {
  /// The last value clear, and what stopped it there.
  stop : (Double, Stop)?
  touching : Array[(String, String)]
}

///|
/// A pair of bodies whose parts touch where the sweep starts.
priv struct Resting {
  pair : Pair
  /// They have gone into each other once they share more than this.
  most : Double
}

///|
/// Raised where a sweep has looked at as much as it may.
priv suberror WorkRanOut {
  WorkRanOut
}

///|
fn Way::reached(self : Way, pose : Pose) -> Double {
  match pose.assembly.joint(self.id) {
    Some(j) => j.values.get(self.index).unwrap_or(0.0)
    None => 0.0
  }
}

///|
/// The design with the value driven to `v`, and whether a loop stopped it.
fn Way::drive(
  self : Way,
  pose : Pose,
  v : Double,
) -> (Pose, Bool) raise @joints.JointError {
  guard pose.assembly.joint(self.id) is Some(j) else {
    raise Unknown("joint \{self.id}")
  }
  let to = Array::makei(j.kind.dofs().length(), i => {
    if i == self.index {
      v
    } else {
      j.values.get(i).unwrap_or(0.0)
    }
  })
  let driven = pose.setting.drive(
    pose.assembly,
    self.id,
    to,
    [self.index],
    measuring=true,
  )
  let written = driven.placed.written
  (
    { setting: pose.setting.moved(written), assembly: written.assembly, },
    driven.stopped_by_loop is Some(_),
  )
}

///|
/// Drives a value from `from` toward `to` until something stops it (`run`).
///
/// Parts that touch at the start stop it once they share volume. The original first encloses how
/// deep they go into each other, and goes by the volume where that leaves it open; the stop is
/// the same within `refine`.
fn Geometry::sweep(
  self : Geometry,
  way : Way,
) -> Swept raise @joints.JointError {
  self.work.spent = 0.0
  let rest = Map::from_iter(self.scene.assembly.rest.iter())
  rest.remove("contact_enabled")
  let at_rest : Pose = {
    setting: self.scene.setting,
    assembly: {
      ..self.scene.assembly,
      rest,
      joints: self.scene.assembly.joints.map(j => {
        if j.id == way.id {
          {
            ..j,
            limits: j.limits.mapi((i, l) => {
              if i == way.index {
                None
              } else {
                l
              }
            }),
          }
        } else {
          j
        }
      }),
    },
  }
  let (pose, by_loop) = way.drive(at_rest, way.from)
  if by_loop {
    raise Invalid(
      "the joint cannot reach `from`: a closed loop it is in does not close there",
    )
  }
  if (way.reached(pose) - way.from).abs() > 1.0e-9 {
    raise Invalid("`from` is outside the joint's limits")
  }
  let mut scale = 1.0
  for i in 0..<self.bodies.length() {
    scale = fmax(scale, self.solid(i).size)
  }
  let touch = 1.0e-6 * scale
  let start = self.frames(pose)
  let met = self.gaps(self.pairs, start, touch)
  let touching = met.map(g => (g.pair.ma.name, g.pair.mb.name))
  if self.work.spent > MOST_WORK {
    return { stop: Some((way.from, Budget)), touching: [], }
  }
  let keys = Set::from_iter(met.iter().map(g => g.pair.key()))
  let apart = self.pairs.filter(p => !keys.contains(p.key()))
  let resting = self.pairs.filter(p => keys.contains(p.key()))
  let kept : Array[Resting?] = Array::make(resting.length(), None)
  let mut volumes = 0
  let volume = (pair : Pair, frames : Array[@joints.Mat]) => {
    volumes += 1
    self.shared(pair, frames, touch) catch {
      NotCovered(why) | Invalid(why) =>
        raise @joints.JointError::NotCovered(
          "the limits of \{pair.ma.name} and \{pair.mb.name}, which touch: the volume they share can't be worked out (\{why})",
        )
      e => raise e
    }
  }
  // Which of the resting pairs has gone into the other.
  let gone_in = (frames : Array[@joints.Mat]) => {
    for i, pair in resting {
      if !moved(pair, start, frames) ||
        self.turned_in_place(pair, start, frames, touch) {
        continue
      }
      let r = match kept[i] {
        Some(r) => r
        None => {
          let size = self.pair_size(pair)
          let layer = 1.0e-6 * size * size * size
          let v = volume(pair, start)
          if v > layer {
            raise @joints.JointError::NotCovered(
              "the limits of parts that are already in each other: \{pair.ma.name} and \{pair.mb.name}",
            )
          }
          let most = if self.pair_chord(pair) > 0.0 || v > 0.0 {
            v + layer
          } else {
            0.0
          }
          let r : Resting = { pair, most, }
          kept[i] = Some(r)
          r
        }
      }
      if volume(r.pair, frames) > r.most {
        return Some(pair)
      }
    }
    None
  }
  // What is met there: the pair, where, and whether it touched at the start.
  let contact = (frames : Array[@joints.Mat]) => {
    let near = self.gaps(apart, frames, touch)
    if self.work.spent > MOST_WORK {
      raise WorkRanOut
    }
    if near is [g, ..] {
      return Some((g.pair, (g.at.0 + g.at.1).scale(0.5), false))
    }
    if volumes > MOST_VOLUMES {
      raise WorkRanOut
    }
    match gone_in(frames) {
      None => None
      Some(pair) => {
        let at = match self.gaps([pair], frames, touch) {
          [g, ..] => (g.at.0 + g.at.1).scale(0.5)
          [] => @values.vec3(0.0, 0.0, 0.0)
        }
        Some((pair, at, true))
      }
    }
  }
  let (targets, cut) = self.targets(way, pose)
  let mut lo = pose
  let mut lo_at = start
  let mut lo_v = way.from
  let stop : (Double, Stop)? = try {
    for target in targets {
      let (next, by_loop) = way.drive(lo, target)
      let v = way.reached(next)
      let frames = self.frames(next)
      if contact(frames) is Some(found) {
        let mut hit = found
        let mut hi_at = frames
        let mut hi_v = v
        for _ in 0..<MOST_HALVINGS {
          let only = if hit.2 && self.pair_chord(hit.0) > 0.0 {
            Some(hit.0)
          } else {
            None
          }
          if self.travel(only, lo_at, hi_at) <= way.refine {
            break
          }
          let mid = (lo_v + hi_v) / 2.0
          let (tried, _) = way.drive(lo, mid)
          let frames = self.frames(tried)
          match contact(frames) {
            Some(found) => {
              hit = found
              hi_at = frames
              hi_v = mid
            }
            None => {
              lo = tried
              lo_at = frames
              lo_v = mid
            }
          }
        }
        return {
          stop: Some(
            (lo_v, Contact(a=hit.0.ma.name, b=hit.0.mb.name, at=hit.1)),
          ),
          touching,
        }
      }
      if by_loop {
        return { stop: Some((v, Loop)), touching, }
      }
      if (v - target).abs() > 1.0e-9 {
        return { stop: Some((v, Limit)), touching, }
      }
      lo = next
      lo_at = frames
      lo_v = v
    }
    if cut {
      Some((lo_v, Budget))
    } else {
      None
    }
  } catch {
    WorkRanOut => Some((lo_v, Budget))
    @joints.JointError::Invalid(why) => raise Invalid(why)
    @joints.JointError::Unknown(why) => raise Unknown(why)
    @joints.JointError::Expression(why) => raise Expression(why)
    @joints.JointError::NotCovered(why) => raise NotCovered(why)
    _ => raise Invalid("the search failed")
  }
  { stop, touching, }
}

///|
/// The values to look at, and whether they stop short of the end for want of work.
fn Geometry::targets(
  self : Geometry,
  way : Way,
  pose : Pose,
) -> (Array[Double], Bool) raise @joints.JointError {
  let (count, end, most) = match way.step {
    Some(h) => (((way.to - way.from).abs() / h).ceil(), way.to, MOST_SAMPLES)
    None => {
      let (end, _) = way.drive(pose, way.to)
      let (count, most) = self.samples(pose, end)
      let got = way.reached(end)
      let short = (got - way.to).abs() > 1.0e-9 && @values.is_finite(got)
      (count, if short { got } else { way.to }, most)
    }
  }
  if !@values.is_finite(count) {
    raise Invalid(
      "`step` makes more than \{MOST_SAMPLES} samples: take a larger step",
    )
  }
  let count = fmax(count, 1.0)
  let cut = count > most.to_double()
  let taken = if cut { most } else { count.to_int() }
  let targets = Array::makei(taken, k => {
    way.from + (end - way.from) * (k + 1).to_double() / count
  })
  if !cut && (end - way.to).abs() > 1.0e-9 {
    targets.push(way.to)
  }
  (targets, cut)
}

///|
/// How many samples the way from `start` to `end` needs so that no part passes through another
/// between two, and how many there may be (`samples_within`).
fn Geometry::samples(
  self : Geometry,
  start : Pose,
  end : Pose,
) -> (Double, Int32) raise @joints.JointError {
  let bounds = self
    .bounds(self.frames(start))
    .union(self.bounds(self.frames(end)))
  let mut linear = 0.0
  let mut angular = 0.0
  let mut radius = 0.0
  // With the values that follow others through motion links.
  let from = start.assembly.joint_values()
  let to = end.assembly.joint_values()
  for j in start.assembly.joints {
    if j.suppressed {
      continue
    }
    for i in 0..<j.kind.dofs().length() {
      let at = (vals : @joints.Values) => {
        match vals.get(j.id) {
          Some(q) => q.get(i).unwrap_or(0.0)
          None => 0.0
        }
      }
      let by = (at(from) - at(to)).abs()
      if !j.kind.is_angle(i) {
        linear += by
        continue
      }
      angular += by
      if by == 0.0 {
        continue
      }
      for pose in [start, end] {
        let (a, b) = pose.setting.pivots(j)
        for p in [a, b] {
          let far = (lo : Double, hi : Double, at : Double) => {
            fmax((lo - at).abs(), (hi - at).abs())
          }
          let corner = @values.vec3(
            far(bounds.min.x, bounds.max.x, p.x),
            far(bounds.min.y, bounds.max.y, p.y),
            far(bounds.min.z, bounds.max.z, p.z),
          )
          radius = fmax(radius, corner.len())
        }
      }
    }
  }
  let count = fmax(
    fmax(
      (linear + angular * (radius + linear)) / self.step,
      angular / radians(1.0),
    ).ceil(),
    1.0,
  )
  if !@values.is_finite(count) {
    raise Invalid(
      "motion exceeds contact sweep sampling budget; drive the joint in smaller increments (or give a `step`)",
    )
  }
  let mut placed = self.pairs.length()
  for i in 0..<self.bodies.length() {
    placed += self.solid(i).points.length()
  }
  let placed = if placed < 1 { 1 } else { placed }
  let most = MOST_PLACED / placed
  (count, if most < MOST_SAMPLES { most } else { MOST_SAMPLES })
}
