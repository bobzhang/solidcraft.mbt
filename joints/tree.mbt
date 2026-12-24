// The tree the solver places occurrences along, out from the fixed ones.

///|
/// A joint's frames in the coordinates of its occurrences, for one solve.
priv struct Frames {
  a : Mat
  b : Mat
  inverse_a : Mat?
  inverse_b : Mat?
}

///|
fn Frames::of(a : Mat, b : Mat) -> Frames {
  { a, b, inverse_a: a.inverse(), inverse_b: b.inverse(), }
}

///|
/// B's world placement from A's for the joint's values, or A's from B's.
fn Frames::through(
  self : Frames,
  j : Joint,
  q : Array[Double],
  from_a : Bool,
  t : Mat,
) -> Mat? {
  guard self.inverse_b is Some(inverse_b) else { return None }
  let link = j.link(q).times(inverse_b)
  if from_a {
    Some(t.times(self.a).times(link))
  } else {
    guard link.inverse() is Some(back) && self.inverse_a is Some(inverse_a) else {
      return None
    }
    Some(t.times(back).times(inverse_a))
  }
}

///|
/// What an occurrence is placed from: another one, the joint, and whether from its A side.
priv struct Step {
  from : UInt64
  joint : UInt64
  from_a : Bool
}

///|
priv struct Tree {
  joints : @sorted_map.SortedMap[UInt64, Joint]
  frames : @sorted_map.SortedMap[UInt64, Frames]
  fixed : Worlds
  parent : @sorted_map.SortedMap[UInt64, Step]
  /// The placed occurrences in the order they were placed.
  order : Array[UInt64]
}

///|
fn Tree::step(
  self : Tree,
  joint : UInt64,
  from_a : Bool,
  t : Mat,
  vals : Values,
) -> Mat? {
  guard self.frames.get(joint) is Some(frames) &&
    self.joints.get(joint) is Some(j) else {
    return None
  }
  frames.through(j, vals.get(joint).unwrap_or([]), from_a, t)
}

///|
/// Where every placed occurrence is for these values.
fn Tree::place(self : Tree, vals : Values) -> Worlds {
  let placed = self.fixed.copy()
  for occ in self.order {
    if self.parent.get(occ) is Some(p) &&
      placed.get(p.from) is Some(t) &&
      self.step(p.joint, p.from_a, t, vals) is Some(m) {
      placed[occ] = m
    }
  }
  placed
}

///|
/// The occurrence a placement starts from, and the joints from it up to there.
fn Tree::path(self : Tree, occurrence : UInt64) -> (UInt64, Array[UInt64]) {
  let up = []
  let mut at = occurrence
  while self.parent.get(at) is Some(p) {
    if up.length() > self.order.length() {
      break
    }
    up.push(p.joint)
    at = p.from
  }
  (at, up)
}

///|
/// Placements worked out as they are asked for, for one set of values.
priv struct Placements {
  tree : Tree
  values : Values
  placed : Map[UInt64, Mat]
}

///|
fn Tree::at(self : Tree, values : Values) -> Placements {
  { tree: self, values, placed: Map([]), }
}

///|
fn Placements::world(self : Placements, occurrence : UInt64) -> Mat? {
  let path = []
  let mut at = occurrence
  let known = (occ : UInt64) => {
    match self.placed.get(occ) {
      None => self.tree.fixed.get(occ)
      placed => placed
    }
  }
  while known(at) is None {
    if path.length() >= self.tree.order.length() {
      return None
    }
    guard self.tree.parent.get(at) is Some(p) else { return None }
    path.push((at, p))
    at = p.from
  }
  guard known(at) is Some(t) else { return None }
  let mut t = t
  while path.pop() is Some((occurrence, p)) {
    guard self.tree.step(p.joint, p.from_a, t, self.values) is Some(m) else {
      return None
    }
    t = m
    self.placed[occurrence] = m
  }
  Some(t)
}

///|
/// Three points `scale` apart, whose places give a placement.
fn probes(scale : Double) -> FixedArray[@values.Vec3] {
  [@values.vec3_zero, @values.vec3_x.scale(scale), @values.vec3_y.scale(scale)]
}

///|
/// How far each closing joint is from meeting: three points of B's joint frame, `scale` apart,
/// where the joint wants them against where the tree puts them. False when one has no place.
fn Placements::closure_gaps(
  self : Placements,
  closing : Array[UInt64],
  scale : Double,
  out : Array[Double],
) -> Bool {
  let points = probes(scale)
  for id in closing {
    guard self.tree.joints.get(id) is Some(j) &&
      self.tree.frames.get(id) is Some(frames) &&
      self.world(j.b.occurrence) is Some(tb) &&
      self.world(j.a.occurrence) is Some(ta) &&
      self.tree.step(id, true, ta, self.values) is Some(want) else {
      return false
    }
    for p in points {
      let at = frames.b.point(p)
      let d = want.point(at) - tb.point(at)
      out.push(d.x)
      out.push(d.y)
      out.push(d.z)
    }
  }
  true
}

///|
/// The joint graph laid out for a solve.
priv struct Built {
  tree : Tree
  placed : Worlds
  /// The joints left over, which close loops.
  closing : Array[UInt64]
  dof : @sorted_map.SortedMap[UInt64, Int32]
  /// Occurrences placed only from one that was held because nothing fixed reaches it.
  afloat : Ids
  /// Copies and mirror images placed from the occurrence they follow.
  driven : Array[(UInt64, UInt64)]
  jointed_copies : Ids
}

///|
/// The most joints a solve takes.
const MAX_JOINTS : Int32 = 10000

///|
/// The occurrences a joint has, the A side first.
fn Joint::ends(self : Joint) -> FixedArray[UInt64] {
  [self.a.occurrence, self.b.occurrence]
}

///|
/// Finds origins' frames, each once for a solve.
priv struct Finder {
  setting : Setting
  found : Map[String, Result[Mat, JointError]]
}

///|
fn Finder::frame(self : Finder, o : Origin) -> Mat raise JointError {
  if o.snap is Frame(..) && o.inside.is_empty() {
    return self.setting.origin_frame(o)
  }
  // The same place on every copy of a component, but for a datum, which is found in the world.
  let whose = if o.snap.is_datum() || !o.inside.is_empty() {
    "o\{o.occurrence}"
  } else {
    "c\{self.setting.component_of(o.occurrence)}" catch {
      _ => "o\{o.occurrence}"
    }
  }
  let key = "\{whose} \{o.inside.iter().map(id => id.to_string()).join(",")} \{o.snap.to_json().stringify()}"
  let result = match self.found.get(key) {
    Some(result) => result
    None => {
      let result = Ok(self.setting.origin_frame(o)) catch { err => Err(err) }
      self.found[key] = result
      result
    }
  }
  result.unwrap_or_error()
}

///|
/// Both frames of a joint, A's with its lateral offsets.
fn Finder::frames(self : Finder, j : Joint) -> Frames raise JointError {
  let a = self.frame(j.a)
  let b = self.frame(j.b)
  Frames::of(j.offset_frame_a(a), b)
}

///|
/// Lay out the joint graph (`build`): the tree out from the fixed occurrences and the joints
/// left over. Joints that can't be used go to `errors`.
fn build(
  setting : Setting,
  assembly : Assembly,
  held_contents : Array[Joint],
  vals : Values,
  finder : Finder,
  errors : Array[Report],
  start : Start,
) -> Built {
  let joints = []
  for j in [..assembly.joints, ..held_contents] {
    if !j.suppressed && joints.length() < MAX_JOINTS {
      joints.push(j)
    }
  }
  let index = Index::of(setting)
  let frames : @sorted_map.SortedMap[UInt64, Frames] = SortedMap([])
  for j in joints {
    if !(in_range(j.offset_x) && in_range(j.offset_y)) {
      errors.push(
        j.report("joint lateral offsets must be finite and smaller than 1e9 mm"),
      )
      continue
    }
    if !j.exprs.is_empty() {
      try {
        ignore(setting.expressed(j))
        ignore(setting.expressed_limits(j))
      } catch {
        err => {
          errors.push(j.report(err.message()))
          continue
        }
      }
    }
    try finder.frames(j) catch {
      err => {
        errors.push(j.report(err.message()))
        // A rigid joint whose origin is lost still holds its two parts as they are now.
        if j.kind is Rigid &&
          index.world(j.a.occurrence).inverse() is Some(inverse) &&
          j.link([]).inverse() is Some(back) {
          let held = inverse.times(index.world(j.b.occurrence)).times(back)
          frames[j.id] = Frames::of(held, Mat::identity())
        }
      }
    } noraise {
      found => frames[j.id] = found
    }
  }
  // Fixed: the root and the grounded occurrences.
  let placed : Worlds = SortedMap([])
  let dof : @sorted_map.SortedMap[UInt64, Int32] = SortedMap([])
  placed[0] = Mat::identity()
  dof[0] = 0
  for p in setting.parts {
    if p.grounded {
      placed[p.id] = index.world(p.id)
      dof[p.id] = 0
    }
  }
  let seeds : @sorted_map.SortedMap[UInt64, UInt64] = SortedMap([])
  for copy, seed in setting.copies {
    seeds[copy] = seed
  }
  for image, source in setting.images {
    if !seeds.contains(image) {
      seeds[image] = source
    }
  }
  let ends = []
  for j in joints {
    ends.push(j.a.occurrence)
    ends.push(j.b.occurrence)
  }
  let keep_first = !ends.iter().any(o => placed.contains(o))
  let joined : Map[UInt64, Array[UInt64]] = Map([])
  for j in joints {
    let (a, b) = (j.a.occurrence, j.b.occurrence)
    joined.get_or_init(a, () => []).push(b)
    if a != b {
      joined.get_or_init(b, () => []).push(a)
    }
  }
  // A group of joined occurrences that nothing fixed reaches keeps one of its own where it is.
  let afloat : Ids = SortedSet([])
  let grouped : Ids = SortedSet([])
  for nth, from in ends {
    if grouped.contains(from) {
      continue
    }
    let group : Ids = SortedSet([])
    let walk = [from]
    for i = 0; i < walk.length(); i = i + 1 {
      let occ = walk[i]
      if grouped.contains(occ) {
        continue
      }
      grouped.insert(occ)
      group.insert(occ)
      walk.append(joined.get(occ).unwrap_or([]))
    }
    if group.iter().any(o => placed.contains(o) || seeds.contains(o)) {
      continue
    }
    let ends = match start.anchor {
      Some(o) if group.contains(o) => [o]
      _ => ends[nth:].to_owned()
    }
    for occ in ends {
      if group.contains(occ) &&
        (index.by_id.contains(occ) || start.anchor == Some(occ)) {
        placed[occ] = index.world(occ)
        dof[occ] = 0
        if !(keep_first && nth == 0) {
          afloat.insert(occ)
        }
        break
      }
    }
  }
  let tree : Tree = {
    joints: SortedMap([]),
    frames,
    fixed: placed.copy(),
    parent: SortedMap([]),
    order: [],
  }
  for j in [..assembly.joints, ..held_contents] {
    tree.joints[j.id] = j
  }
  // The values that move an occurrence: how many no link reads or sets, and the others.
  let sources = assembly.link_sources()
  let shared : Vars = SortedSet([])
  for _, from in sources {
    for v in from {
      shared.insert(v)
    }
  }
  let moved_by : Map[UInt64, (Int32, Vars)] = Map([])
  let at : Map[UInt64, Array[Joint]] = Map([])
  for j in joints {
    let (a, b) = (j.a.occurrence, j.b.occurrence)
    at.get_or_init(a, () => []).push(j)
    if a != b {
      at.get_or_init(b, () => []).push(j)
    }
  }
  let used : Ids = SortedSet([])
  let queue : @deque.Deque[(Step, UInt64)] = Deque([])
  let reach_from = (occ : UInt64) => {
    for j in at.get(occ).unwrap_or([]) {
      if used.contains(j.id) || !frames.contains(j.id) {
        continue
      }
      let from_a = j.a.occurrence == occ
      let other = if from_a { j.b.occurrence } else { j.a.occurrence }
      if !placed.contains(other) {
        queue.push_back(({ from: occ, joint: j.id, from_a, }, other))
      }
    }
  }
  // `capped`: at most six, as the count of the first tree is.
  let walk = (capped : Bool) => {
    while queue.pop_front() is Some((step, other)) {
      if placed.contains(other) || used.contains(step.joint) {
        continue
      }
      guard placed.get(step.from) is Some(t) &&
        tree.step(step.joint, step.from_a, t, vals) is Some(m) else {
        continue
      }
      used.insert(step.joint)
      placed[other] = m
      tree.parent[other] = step
      tree.order.push(other)
      if afloat.contains(step.from) {
        afloat.insert(other)
      }
      let mut own = 0
      let common : Vars = SortedSet([])
      if moved_by.get(step.from) is Some((n, vars)) {
        own = n
        for v in vars {
          common.insert(v)
        }
      }
      if tree.joints.get(step.joint) is Some(j) {
        for i in 0..<j.kind.count() {
          let v = (j.id, i)
          match sources.get(v) {
            Some(from) =>
              for v in from {
                common.insert(v)
              }
            None if shared.contains(v) => common.insert(v)
            None => own += 1
          }
        }
      }
      let count = own + common.length()
      dof[other] = if capped && count > 6 { 6 } else { count }
      moved_by[other] = (own, common)
      reach_from(other)
    }
  }
  // With a plane or an axis among the joints, what is grounded is followed to the end before
  // the root: the joint to the datum then closes a loop.
  let datum = match start.datum {
    Some(datum) => datum
    None => joints.iter().any(j => j.a.snap.is_datum() || j.b.snap.is_datum())
  }
  let starts = placed.keys()
  if datum {
    for occ in starts {
      if occ != 0 {
        reach_from(occ)
      }
    }
    walk(true)
    reach_from(0)
    walk(true)
  } else {
    for occ in starts {
      reach_from(occ)
    }
    walk(true)
  }
  // Copies and mirror images no joint places follow their source, and what is joined to them
  // goes on from there.
  let driven = []
  if !seeds.is_empty() {
    while true {
      let more = []
      for copy, seed in seeds {
        if !placed.contains(copy) && placed.contains(seed) {
          more.push((copy, seed))
        }
      }
      if more.is_empty() {
        break
      }
      for pair in more {
        let (copy, seed) = pair
        let world = index.solved_world(placed, copy)
        placed[copy] = world
        tree.fixed[copy] = world
        if dof.get(seed) is Some(n) {
          dof[copy] = n
        }
        if afloat.contains(seed) {
          afloat.insert(copy)
        }
        if moved_by.get(seed) is Some(moved) {
          moved_by[copy] = moved
        }
        driven.push(pair)
        reach_from(copy)
      }
      walk(false)
    }
  }
  let closing = []
  for j in joints {
    if used.contains(j.id) || !frames.contains(j.id) {
      continue
    }
    let (a, b) = (j.a.occurrence, j.b.occurrence)
    if placed.contains(a) && placed.contains(b) {
      closing.push(j.id)
    } else if index.by_id.contains(a) && index.by_id.contains(b) {
      errors.push(
        j.report(
          "nothing fixed or held reaches its parts, so the joint places neither",
        ),
      )
    }
  }
  let jointed_copies : Ids = SortedSet([])
  for copy, _ in setting.copies {
    if tree.parent.contains(copy) {
      jointed_copies.insert(copy)
    }
  }
  { tree, placed, closing, dof, afloat, driven, jointed_copies, }
}
