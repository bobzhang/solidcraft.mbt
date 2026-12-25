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
  /// The parts already in each other where the search starts, and how deep, in mm. They stop it
  /// only once they go deeper.
  overlapping : Array[(String, String, Double)]
  /// The pairs of bodies declared to meet, with why. They are not checked.
  intended : Array[(String, String, String)]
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
  /// The pairs of the design's contact sets, instead of `among`.
  contact_sets : Bool
  /// Pairs that aren't checked, either way round.
  exclude : Array[(Excluded, Excluded)]
}

///|
/// A side of a pair that isn't checked: an occurrence with all under it (0 for the bodies of the
/// root), or a body by the name it has where it is placed.
#derive(Eq)
pub(all) enum Excluded {
  Part(UInt64)
  Body(String)
}

///|
pub fn Ask::of(joint : UInt64) -> Ask {
  {
    joint,
    index: None,
    refine: None,
    step: None,
    among: None,
    against: None,
    contact_sets: false,
    exclude: [],
  }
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
/// A joint that can be moved (`swept_joint`).
fn Scene::moving(
  self : Scene,
  id : UInt64,
) -> @joints.Joint raise @joints.JointError {
  guard self.assembly.joint(id) is Some(joint) else {
    raise Unknown("joint \{id}")
  }
  if joint.kind.dofs().is_empty() {
    raise Invalid("a rigid joint does not move")
  }
  if keeps_value(self.assembly, id) {
    raise Invalid(
      "\{joint.name} is suppressed: it moves nothing (joint.edit with suppressed: false turns it back on)",
    )
  }
  joint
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
  let joint = self.moving(id)
  let count = joint.kind.dofs().length()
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
  let (geometry, intended) = geometry.set_aside()
  if (ask.among is Some(_) || ask.contact_sets) && !paired {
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
      Some(
        geometry.sweep({
          id,
          index,
          from: now,
          to,
          step,
          refine,
          free: true,
          gaps: false,
          most: MOST_WORK,
        }),
      )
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
    overlapping: match first {
      Some(s) => s.overlapping
      None => []
    },
    intended,
  }
}

///|
/// The pairs of parts to check (`checked_pairs`).
fn Scene::checked(self : Scene, ask : Ask) -> Geometry raise @joints.JointError {
  self.chosen(ask).without(ask.exclude)
}

///|
/// Less the pairs left out.
fn Geometry::without(
  self : Geometry,
  exclude : Array[(Excluded, Excluded)],
) -> Geometry raise @joints.JointError {
  if exclude.is_empty() {
    return self
  }
  let names = self.bodies.map(b => (self.scene.called)(b.solid, b.path))
  for pair in exclude {
    for side in [pair.0, pair.1] {
      if side is Body(name) && !names.contains(name) {
        raise Invalid(
          "`exclude_pairs`: \"\{name}\" names neither an occurrence nor a body in the check",
        )
      }
    }
    if pair.0 == pair.1 && !(pair.0 is Part(0)) {
      raise Invalid(
        if pair.0 is Body(_) {
          "each of `exclude_pairs` names two different bodies"
        } else {
          "each of `exclude_pairs` names two different occurrences"
        },
      )
    }
  }
  let under = (i : Int32, side : Excluded) => {
    match side {
      Body(name) => names[i] == name
      Part(0) => self.bodies[i].path.is_empty()
      Part(id) => self.bodies[i].path.contains(id)
    }
  }
  let pairs = self.pairs.filter(p => {
    !exclude.any(x => {
      (under(p.a, x.0) && under(p.b, x.1)) ||
      (under(p.a, x.1) && under(p.b, x.0))
    })
  })
  { ..self, pairs, }
}

///|
/// The parts at the top of the design that aren't among these, and the bodies of the root:
/// `against: "*"`.
pub fn rest_of(
  setting : @joints.Setting,
  among : Array[UInt64],
) -> Array[UInt64] raise @joints.JointError {
  if among.is_empty() {
    raise Invalid(
      "list the occurrences to check against the rest of the design",
    )
  }
  let top = setting.parts.filter_map(p => {
    if p.parent == 0 && !setting.inactive.contains(p.id) {
      Some(p.id)
    } else {
      None
    }
  })
  [..top, 0].filter(id => !among.contains(id))
}

///|
fn Scene::chosen(self : Scene, ask : Ask) -> Geometry raise @joints.JointError {
  if ask.contact_sets && !(ask.among is None && ask.against is Some(_)) {
    if ask.among is Some(_) {
      raise Invalid("give `occurrences` or `contact_sets`, not both")
    }
    let sets = if self.assembly.rest.get("contact_all") is Some(True) {
      [[..self.setting.parts.map(p => p.id), 0]]
    } else {
      self.contact_sets(self.assembly)
    }
    if sets.is_empty() {
      raise Invalid("the design has no contact sets")
    }
    return Geometry::of_sets(self, sets)
  }
  // A part listed twice is one part.
  let once = (list : Array[UInt64]) => Set::from_iter(list.iter()).to_array()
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
      let among = once(among)
      let against = against.map(once)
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
  /// Without the value's own limit.
  free : Bool
  /// Measure the gaps at every sample.
  gaps : Bool
  /// The work it may take.
  most : Double
}

///|
priv struct Swept {
  /// The last value clear, and what stopped it there.
  stop : (Double, Stop)?
  touching : Array[(String, String)]
  overlapping : Array[(String, String, Double)]
  samples : Array[Sample]
  nearest : Map[String, Nearest]
  turning : Array[(String, String)]
  ran_out : String?
  /// The design where it stopped.
  end : Pose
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
  WorkRanOut(String)
}

///|
fn Way::reached(self : Way, pose : Pose) -> Double {
  match pose.assembly.joint(self.id) {
    Some(j) => j.values.get(self.index).unwrap_or(0.0)
    None => 0.0
  }
}

///|
/// A value in degrees or mm.
fn Way::shown(self : Way, assembly : @joints.Assembly, v : Double) -> Double {
  if assembly.joint(self.id) is Some(j) && j.kind.is_angle(self.index) {
    degrees(v)
  } else {
    v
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
/// Parts that touch at the start stop it once they share volume: the original first encloses how
/// deep they go into each other, and goes by the volume where that leaves it open; the stop is
/// the same within `refine`. Parts that start in each other stop it once they go deeper.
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
              if way.free && i == way.index {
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
  let samples : Array[Sample] = []
  let nearest : Map[String, Nearest] = Map([])
  if self.work.spent > way.most {
    return {
      stop: Some((way.from, Budget)),
      touching: [],
      overlapping: [],
      samples,
      nearest,
      turning: [],
      ran_out: Some("work"),
      end: pose,
    }
  }
  let keys = Set::from_iter(met.iter().map(g => g.pair.key()))
  let apart = self.pairs.filter(p => !keys.contains(p.key()))
  let resting = self.pairs.filter(p => keys.contains(p.key()))
  let kept : Array[Resting?] = Array::make(resting.length(), None)
  // A pair already in each other goes by its depth, which bodies with curved faces have to a
  // little more than their meshes are off.
  let margin = (pair : Pair) => fmax(touch, 2.0 * self.pair_chord(pair))
  let overlapping : Array[(String, String, Double)] = []
  // How deep, and whether that is sure.
  let inside : Array[(Double, Bool)?] = resting.map(pair => {
    let least = margin(pair)
    let (deep, sure) = self.deep(pair, start, touch, least)
    if deep <= least {
      return None
    }
    let (a, b) = (pair.ma.name, pair.mb.name)
    match overlapping.search_by(o => o.0 == a && o.1 == b) {
      Some(k) => overlapping[k] = (a, b, fmax(overlapping[k].2, deep))
      None => overlapping.push((a, b, deep))
    }
    Some((deep, sure))
  })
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
  // Whether each resting pair only turned in place wherever it was looked at.
  let in_place : Array[Bool?] = Array::make(resting.length(), None)
  // What a pair shares more than where it started counts from a layer a touch deep.
  let resting_of = (i : Int32) => {
    match kept[i] {
      Some(r) => r
      None => {
        let pair = resting[i]
        let size = self.pair_size(pair)
        let v = volume(pair, start)
        let most = if self.pair_chord(pair) > 0.0 || v > 0.0 {
          v + 1.0e-6 * size * size * size
        } else {
          0.0
        }
        let r : Resting = { pair, most, }
        kept[i] = Some(r)
        r
      }
    }
  }
  // Which of the resting pairs has gone into the other.
  let gone_in = (frames : Array[@joints.Mat]) => {
    let turned = resting.map(p => self.turned_in_place(p, start, frames, touch))
    for i, yes in turned {
      in_place[i] = Some(in_place[i].unwrap_or(true) && yes)
    }
    for i, pair in resting {
      if turned[i] || !moved(pair, start, frames) {
        continue
      }
      if inside[i] is Some((deep, known)) {
        let most = deep + margin(pair)
        let (now, sure) = self.deep(pair, frames, touch, most)
        if now > most && known {
          return Some(pair)
        }
        if now <= most && sure {
          continue
        }
      }
      let r = resting_of(i)
      if volume(r.pair, frames) > r.most {
        return Some(pair)
      }
    }
    None
  }
  // What is met there: the pair, where, and whether it touched at the start.
  let contact = (frames : Array[@joints.Mat]) => {
    let near = self.gaps(apart, frames, touch)
    if self.work.spent > way.most {
      raise WorkRanOut("work")
    }
    if near is [g, ..] {
      return Some((g.pair, (g.at.0 + g.at.1).scale(0.5), false))
    }
    if volumes > MOST_VOLUMES {
      raise WorkRanOut("intersections")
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
  // What a clear place says of the gaps.
  let record = (v : Double, frames : Array[@joints.Mat]) => {
    let value = way.shown(self.scene.assembly, v)
    if !way.gaps {
      samples.push({ value, gap: None, })
      return
    }
    let gaps = self.gaps(apart, frames, @double.infinity)
    if self.work.spent > way.most {
      raise WorkRanOut("work")
    }
    samples.push({
      value,
      gap: match gaps {
        [g, ..] => Some((g.mm, g.pair.ma.name, g.pair.mb.name))
        [] => None
      },
    })
    for g in gaps {
      let (a, b) = (g.pair.ma.name, g.pair.mb.name)
      for one in [(a, b), (b, a)] {
        if nearest.get(one.0) is Some(was) && was.mm <= g.mm {
          continue
        }
        nearest[one.0] = { mm: g.mm, at: value, to: one.1, }
      }
    }
  }
  let turning = () => {
    let out : Array[(String, String)] = []
    for i, yes in in_place {
      let (a, b) = (resting[i].ma.name, resting[i].mb.name)
      if yes is Some(true) && !out.contains((a, b)) && !out.contains((b, a)) {
        out.push((a, b))
      }
    }
    out
  }
  let ended = (stop : (Double, Stop)?, end : Pose, ran_out : String?) => Swept::{
    stop,
    touching,
    overlapping,
    samples,
    nearest,
    turning: turning(),
    ran_out,
    end,
  }
  let (targets, cut, cut_by) = self.targets(way, pose)
  let mut lo = pose
  let mut lo_at = start
  let mut lo_v = way.from
  // The clear places, for bodies with curved faces that start in each other.
  let round_inside = inside
    .mapi((i, d) => d is Some(_) && self.pair_chord(resting[i]) > 0.0)
    .contains(true)
  let steps : Array[(Pose, Array[@joints.Mat], Double)] = [
    (pose, start, way.from),
  ]
  let run : () -> Swept raise @joints.JointError = () => {
    try {
      record(way.from, start)
      for target in targets {
        let (next, by_loop) = way.drive(lo, target)
        let v = way.reached(next)
        let frames = self.frames(next)
        if contact(frames) is Some(found) {
          let mut hit = found
          let mut hi_at = frames
          let mut hi_v = v
          // A place where the work runs out leaves the contact found, less refined.
          let mut ran_out : String? = Some("bisections")
          for _ in 0..<MOST_HALVINGS {
            let only = if hit.2 && self.pair_chord(hit.0) > 0.0 {
              Some(hit.0)
            } else {
              None
            }
            if self.travel(only, lo_at, hi_at) <= way.refine {
              ran_out = None
              break
            }
            let mid = (lo_v + hi_v) / 2.0
            let (tried, _) = way.drive(lo, mid)
            let frames = self.frames(tried)
            let found = contact(frames) catch {
              WorkRanOut(why) => {
                ran_out = Some(why)
                break
              }
              e => raise e
            }
            match found {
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
          return ended(
            Some((lo_v, Contact(a=hit.0.ma.name, b=hit.0.mb.name, at=hit.1))),
            lo,
            ran_out,
          )
        }
        if (v - lo_v).abs() > 1.0e-12 {
          record(v, frames) catch {
            WorkRanOut(why) => return ended(Some((v, Budget)), next, Some(why))
          }
        }
        if by_loop {
          return ended(Some((v, Loop)), next, None)
        }
        if (v - target).abs() > 1.0e-9 {
          return ended(Some((v, Limit)), next, None)
        }
        lo = next
        lo_at = frames
        lo_v = v
        if round_inside {
          steps.push((next, frames, v))
        }
      }
      if cut {
        ended(Some((lo_v, Budget)), lo, Some(cut_by))
      } else {
        ended(None, lo, None)
      }
    } catch {
      WorkRanOut(why) => ended(Some((lo_v, Budget)), lo, Some(why))
      @joints.JointError::Invalid(why) => raise Invalid(why)
      @joints.JointError::Unknown(why) => raise Unknown(why)
      @joints.JointError::Expression(why) => raise Expression(why)
      @joints.JointError::NotCovered(why) => raise NotCovered(why)
      _ => raise Invalid("the search failed")
    }
  }
  let swept = run()
  guard round_inside &&
    swept.stop is (None | Some((_, Contact(..) | Limit | Loop))) else {
    return swept
  }
  let end = way.reached(swept.end)
  if end == way.from {
    return swept
  }
  steps.push((swept.end, self.frames(swept.end), end))
  // Their meshes stop them later than the solids do: where one has gone deeper, it stops where
  // what it shares first grew (`exact_onset`). The first of those counts.
  let mut first : (Pose, Array[@joints.Mat], Double, Int32)? = None
  let sign = if way.to < way.from { -1.0 } else { 1.0 }
  for i, deep in inside {
    guard deep is Some((deep, _)) else { continue }
    let pair = resting[i]
    let last = steps[steps.length() - 1]
    if self.pair_chord(pair) <= 0.0 ||
      !moved(pair, start, last.1) ||
      self.turned_in_place(pair, start, last.1, touch) {
      continue
    }
    if !(swept.stop is Some((_, Contact(..)))) {
      let most = deep + touch
      let (now, sure) = self.deep(pair, last.1, touch, most)
      if now <= most && sure {
        continue
      }
    }
    let most = resting_of(i).most
    if volume(pair, last.1) <= most {
      continue
    }
    let mut below = 0
    let mut above = steps.length() - 1
    while above - below > 1 {
      let mid = (below + above) / 2
      if volume(pair, steps[mid].1) > most {
        above = mid
      } else {
        below = mid
      }
    }
    let mut lo = steps[below]
    let mut hi = steps[above]
    for _ in 0..<MOST_HALVINGS {
      if self.travel(Some(pair), lo.1, hi.1) <= way.refine {
        break
      }
      let mid = (lo.2 + hi.2) / 2.0
      let (tried, _) = way.drive(lo.0, mid)
      let frames = self.frames(tried)
      if volume(pair, frames) > most {
        hi = (tried, frames, mid)
      } else {
        lo = (tried, frames, mid)
      }
    }
    if !(first is Some(f) && (f.2 - lo.2) * sign <= 0.0) {
      first = Some((lo.0, lo.1, lo.2, i))
    }
  }
  guard first is Some((pose, frames, v, i)) else { return swept }
  let pair = resting[i]
  let at = match self.gaps([pair], frames, @double.infinity) {
    [g, ..] => (g.at.0 + g.at.1).scale(0.5)
    [] => @values.vec3(0.0, 0.0, 0.0)
  }
  let last = way.shown(self.scene.assembly, v)
  {
    ..swept,
    stop: Some((v, Contact(a=pair.ma.name, b=pair.mb.name, at~))),
    // Clear by the meshes only.
    samples: swept.samples.filter(x => (x.value - last) * sign <= 1.0e-9),
    ran_out: if swept.ran_out == Some("bisections") {
      None
    } else {
      swept.ran_out
    },
    end: pose,
  }
}

///|
/// The values to look at, whether they stop short of the end, and for want of what.
fn Geometry::targets(
  self : Geometry,
  way : Way,
  pose : Pose,
) -> (Array[Double], Bool, String) raise @joints.JointError {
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
  let cut_by = if way.step is Some(_) || count > MOST_SAMPLES.to_double() {
    "samples"
  } else {
    "work"
  }
  (targets, cut, cut_by)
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
