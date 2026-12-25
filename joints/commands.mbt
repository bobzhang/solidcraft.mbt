// Making, changing and deleting joints. Ported from `crates/engine/src/cmd/joints.rs`.

///|
/// What a joint is made with. Numbers are text: mm or degrees, with a unit, or an expression
/// over the parameters.
pub(all) struct NewJoint {
  kind : Kind
  a : Origin
  b : Origin
  /// `None` for the next free name of its kind.
  name : String?
  values : Array[String]?
  limits : Array[(String, String)?]
  flip : Bool
  offset : String?
  offset_x : String?
  offset_y : String?
  angle : String?
}

///|
/// A joint with nothing given but its sides.
pub fn NewJoint::new(kind : Kind, a : Origin, b : Origin) -> NewJoint {
  {
    kind,
    a,
    b,
    name: None,
    values: None,
    limits: [],
    flip: false,
    offset: None,
    offset_x: None,
    offset_y: None,
    angle: None,
  }
}

///|
/// What changes in a joint; `None` for what stays.
pub(all) struct Change {
  kind : Kind?
  a : Origin?
  b : Origin?
  name : String?
  flip : Bool?
  offset : String?
  offset_x : String?
  offset_y : String?
  angle : String?
  suppressed : Bool?
  /// Work the offsets and values out so that no part moves.
  keep_in_place : Bool
}

///|
pub fn Change::none() -> Change {
  {
    kind: None,
    a: None,
    b: None,
    name: None,
    flip: None,
    offset: None,
    offset_x: None,
    offset_y: None,
    angle: None,
    suppressed: None,
    keep_in_place: false,
  }
}

///|
/// The design after a command, and what the command says.
pub(all) struct Edited {
  placed : Placed
  joint : UInt64
  warnings : Array[String]
}

///|
/// The largest number of joints a design holds.
fn room_for(count : Int32, more : Int32) -> Unit raise JointError {
  if count + more > MAX_JOINTS {
    raise Invalid("too many joints")
  }
}

///|
/// Text that is not blank.
fn filled(e : String?) -> String? {
  match e {
    Some(e) if !e.trim().is_empty() => Some(e)
    _ => None
  }
}

///|
/// An entry's value, in mm or radians.
pub fn Setting::entry(
  self : Setting,
  e : String,
  angle : Bool,
) -> Double raise JointError {
  let v = (self.eval)(e, if angle { Angle } else { Length })
  if !in_range(v) {
    raise Invalid("values must be within ±1e9")
  }
  v
}

///|
/// An entry kept as an expression when it names a parameter.
fn typed(e : String?) -> String? {
  match e {
    Some(e) if !@expr.references(e).is_empty() => Some(e.trim().to_owned())
    _ => None
  }
}

///|
/// A limit's two ends, in mm or radians.
fn Setting::limit_pair(
  self : Setting,
  ends : (String, String),
  angle : Bool,
) -> (Double, Double) raise JointError {
  let lo = self.entry(ends.0, angle)
  let hi = self.entry(ends.1, angle)
  if lo > hi {
    raise Invalid("joint limit minimum must not exceed maximum")
  }
  (lo, hi)
}

///|
/// The kind's name as its messages write it: `PinSlot`.
fn Kind::title(self : Kind) -> String {
  match self {
    Rigid => "Rigid"
    Revolute => "Revolute"
    Slider => "Slider"
    Cylindrical => "Cylindrical"
    PinSlot => "PinSlot"
    Planar => "Planar"
    Ball => "Ball"
    Parallel => "Parallel"
    Perpendicular => "Perpendicular"
    Angle => "Angle"
    PointOnPlane => "PointOnPlane"
    PointOnLine => "PointOnLine"
    LineOnPlane => "LineOnPlane"
  }
}

///|
/// The values given for a kind, the rest 0.
fn Setting::given_values(
  self : Setting,
  kind : Kind,
  given : ArrayView[String],
) -> Array[Double] raise JointError {
  let n = kind.count()
  if given.length() > n {
    raise Invalid(
      "a \{kind.title()} joint has \{n} values (\{kind.dofs().iter().join(", ")})",
    )
  }
  let out = Array::make(n, 0.0)
  for i, e in given {
    out[i] = self.entry(e, kind.is_angle(i))
  }
  out
}

///|
fn Setting::given_limits(
  self : Setting,
  kind : Kind,
  given : ArrayView[(String, String)?],
) -> Array[(Double, Double)?] raise JointError {
  let n = kind.count()
  if given.length() > n {
    raise Invalid("more limits than values")
  }
  let out = Array::make(n, None)
  for i, ends in given {
    if ends is Some(ends) {
      out[i] = Some(self.limit_pair(ends, kind.is_angle(i)))
    }
  }
  out
}

///|
/// What an automatic name of the kind has before its number.
fn Kind::automatic_prefix(self : Kind) -> String {
  match self {
    Rigid => "Rigid Joint"
    Revolute => "Revolute Joint"
    Slider => "Slider Joint"
    Cylindrical => "Cylindrical Joint"
    PinSlot => "Pin_slot Joint"
    Planar => "Planar Joint"
    Ball => "Ball Joint"
    Parallel => "Parallel Joint"
    Perpendicular => "Perpendicular Joint"
    Angle => "Angle Joint"
    PointOnPlane => "Point_on_plane Joint"
    PointOnLine => "Point_on_line Joint"
    LineOnPlane => "Line_on_plane Joint"
  }
}

///|
/// The name a joint of the kind gets when none is given.
pub fn Assembly::automatic_name(self : Assembly, kind : Kind) -> String {
  let prefix = kind.automatic_prefix()
  let mut n = 1
  while self.joints.iter().any(j => j.name == "\{prefix}\{n}") {
    n += 1
  }
  "\{prefix}\{n}"
}

///|
fn is_number(t : String) -> Bool {
  !t.is_empty() && !t.has_prefix("0") && t.iter().all(c => c is ('0'..<='9'))
}

///|
/// The name a joint takes with another kind; `None` when it keeps its own
/// (`joint_name_for_kind`). The app 0.70.0 leaves the name as it is; the source's own test
/// `edit_joint_shows_and_applies_the_automatic_name_of_the_picked_type` wants it changed.
fn Assembly::name_for_kind(self : Assembly, j : Joint, kind : Kind) -> String? {
  if j.kind == kind {
    return None
  }
  guard j.name.strip_prefix(j.kind.automatic_prefix()) is Some(rest) else {
    return None
  }
  let pieces = rest.to_owned().split(" (").map(p => p.to_owned()).collect()
  let automatic = is_number(pieces[0]) &&
    pieces[1:]
    .iter()
    .all(c => {
      c
      .split("(")
      .all(copy => {
        match copy.strip_suffix(")") {
          Some(n) => is_number(n.to_owned())
          None => false
        }
      })
    })
  if automatic {
    Some(self.automatic_name(kind))
  } else {
    None
  }
}

///|
/// Whether an `x` follows geometry instead of a fixed direction.
fn XRef::follows(self : XRef) -> Bool {
  self is (Reference(_, ..) | PlanarFace(_, ..))
}

///|
/// The alignment an origin follows.
fn Snap::alignment(self : Snap) -> XRef? {
  match self {
    FaceCenter(x=Some(x), ..)
    | CircleCenter(x=Some(x), ..)
    | Plane(x=Some(x), ..)
    | Axis(x=Some(x), ..)
    | SketchPoint(x=Some(x), ..) => if x.follows() { Some(x) } else { None }
    BetweenFaces(snap=Some(snap), ..) => snap.alignment()
    _ => None
  }
}

///|
/// Lateral offsets don't go with an origin whose turn follows geometry.
fn check_alignment(
  a : Origin,
  b : Origin,
  x : Double,
  y : Double,
) -> Unit raise JointError {
  if (x != 0.0 || y != 0.0) &&
    (a.snap.alignment() is Some(_) || b.snap.alignment() is Some(_)) {
    raise Invalid(
      "secondary alignment on lateral-offset joint frames is not supported yet",
    )
  }
}

///|
/// Refuses two origins on one occurrence, and a side on a mirror image.
fn Setting::check_sides(
  self : Setting,
  assembly : Assembly,
  a : Origin,
  b : Origin,
) -> Unit raise JointError {
  if !self.check_inside(assembly, a, b) && a.occurrence == b.occurrence {
    raise Invalid(
      "a joint needs two different occurrences: both origins are on one component; give each part a component of its own first (component.from_bodies)",
    )
  }
  for side in [a, b][:] {
    ignore(self.component_of(side.occurrence))
    for id in [side.occurrence, ..side.inside][:] {
      self.not_an_image(id)
    }
  }
}

///|
/// Whether the joints join its two sides already, grounded parts included (`closes_loop`).
fn Setting::closes_loop(self : Setting, assembly : Assembly, j : Joint) -> Bool {
  let at : Map[UInt64, Array[UInt64]] = Map([])
  let join = (a : UInt64, b : UInt64) => {
    at.get_or_init(a, () => []).push(b)
    at.get_or_init(b, () => []).push(a)
  }
  for o in assembly.joints {
    if !o.suppressed {
      join(o.a.occurrence, o.b.occurrence)
    }
  }
  for p in self.parts {
    if p.grounded {
      join(0, p.id)
    }
  }
  let seen : Ids = SortedSet([j.a.occurrence])
  let pending = [j.a.occurrence]
  while pending.pop() is Some(o) {
    if o == j.b.occurrence {
      return true
    }
    for other in at.get(o).unwrap_or([]) {
      if !seen.contains(other) {
        seen.insert(other)
        pending.push(other)
      }
    }
  }
  false
}

///|
/// The assembly with joint `j` in the place of the one with its id.
fn Assembly::with_joint(self : Assembly, j : Joint) -> Assembly {
  { ..self, joints: self.joints.map(o => if o.id == j.id { j } else { o }), }
}

///|
fn Assembly::find_joint(self : Assembly, id : UInt64) -> Joint raise JointError {
  guard self.joint(id) is Some(j) else { raise Invalid("no joint `\{id}`") }
  j
}

///|
/// Sets of angles tried half a turn round.
const HALF_TURN_TRIALS : Int32 = 16

///|
/// A joint that closes a loop only with one of the loop's angles half a turn round: the design
/// with that angle turned, or `None` (`close_by_half_turn`).
fn Setting::close_by_half_turn(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  before : Solution,
) -> Assembly? raise JointError {
  let joints = assembly.joints
  guard joints.search_by(j => j.id == id) is Some(own_at) else { return None }
  let (from, to) = (joints[own_at].a.occurrence, joints[own_at].b.occurrence)
  // The shortest way from A's occurrence to B's over the other joints.
  let reached : Map[UInt64, Int32] = Map([(from, -1)])
  let mut frontier = [from]
  while !frontier.is_empty() && !reached.contains(to) {
    let next = []
    for at in frontier {
      for k, j in joints {
        if j.id == id || j.suppressed {
          continue
        }
        let other = if j.a.occurrence == at {
          j.b.occurrence
        } else if j.b.occurrence == at {
          j.a.occurrence
        } else {
          continue
        }
        if !reached.contains(other) {
          reached[other] = k
          next.push(other)
        }
      }
    }
    frontier = next
  }
  let path = []
  let mut at = to
  while reached.get(at) is Some(k) && k >= 0 {
    path.push(k)
    let j = joints[k]
    at = if j.a.occurrence == at { j.b.occurrence } else { j.a.occurrence }
  }
  let angles = (ks : Array[Int32]) => {
    let out : Array[(Int32, Int32)] = []
    for k in ks {
      let j = joints[k]
      for i in 0..<j.kind.count() {
        if j.kind.is_angle(i) &&
          j.exprs.value(i) is None &&
          !assembly.links.iter().any(l => l.b == j.id && l.ib == i) {
          out.push((k, i))
        }
      }
    }
    out
  }
  let own = angles([own_at])
  let trials = own.map(v => [v])
  for v in angles(path) {
    trials.push([v])
    for w in own {
      trials.push([v, w])
    }
  }
  for t, turned in trials {
    if t >= HALF_TURN_TRIALS {
      break
    }
    let trial = joints.copy()
    let mut free = true
    for turn in turned {
      let j = trial[turn.0]
      let q = j.stored()
      let was = q[turn.1]
      q[turn.1] = was + PI
      let q = j.clamped(q)
      if !((q[turn.1] - was - PI).abs() <= 1.0e-9) {
        free = false
        break
      }
      trial[turn.0] = { ..j, values: q, }
    }
    if !free {
      continue
    }
    let trial = { ..assembly, joints: trial, }
    let sol = self.solve(trial, count=false)
    if sol.conflicts.length() < before.conflicts.length() &&
      !sol.conflicts.iter().any(c => c.joint == id) &&
      sol.errors.length() <= before.errors.length() {
      return Some(trial)
    }
  }
  None
}

///|
/// Solves after joint `id` was placed, turning an angle of its loop half round if only that
/// closes it.
fn Setting::settle(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
) -> Placed raise JointError {
  let placed = self.resolve(assembly)
  if placed.solution.conflicts.iter().any(c => c.joint == id) {
    let now = self.moved(placed.written)
    if now.close_by_half_turn(placed.written.assembly, id, placed.solution)
      is Some(turned) {
      return now.resolve(turned).after(placed)
    }
  }
  placed
}

///|
/// With the placements an earlier step wrote that this one left.
fn Placed::after(self : Placed, before : Placed) -> Placed {
  let transforms = before.written.transforms.filter(t => {
    !self.written.transforms.iter().any(now => now.0 == t.0)
  })
  transforms.append(self.written.transforms)
  let poses = match self.written.poses {
    Some(poses) => Some(poses)
    None => before.written.poses
  }
  { ..self, written: { ..self.written, transforms, poses, }, }
}

///|
/// Adds a joint and solves (`add_joint`).
fn Setting::add(
  self : Setting,
  assembly : Assembly,
  j : Joint,
  valued : Bool,
) -> Edited raise JointError {
  room_for(assembly.joints.length(), 1)
  let mut j = {
    ..j,
    a: self.through_subassembly(j.a),
    b: self.through_subassembly(j.b),
  }
  self.check_sides(assembly, j.a, j.b)
  if !valued &&
    (
      j.starts_where_it_is() ||
      self.closes_loop(assembly, j) ||
      j.a.snap.is_datum() ||
      j.b.snap.is_datum()
    ) &&
    self.relation_values(j) is Some(q) {
    j = { ..j, values: q, }
  }
  let q = j.clamped(j.stored())
  let warnings = []
  let round = (v : Double) => shown(round_away(v * 1.0e6) / 1.0e6)
  for i, now in q {
    let was = j.stored()[i]
    if now == was || (now.is_nan() && was.is_nan()) {
      continue
    }
    let turns = j.kind.is_angle(i)
    let say = (v : Double) => round(if turns { degrees(v) } else { v })
    let unit = if turns { "deg" } else { "mm" }
    guard j.limit(i) is Some((lo, hi)) else { continue }
    warnings.push(
      "\{j.name} \{j.kind.dofs()[i]} starts at \{say(now)} \{unit}, inside its limits [\{say(lo)}, \{say(hi)}], not at \{say(was)} \{unit}: the part moved there as it was joined",
    )
  }
  j = { ..j, values: q, }
  let placed = self.settle(
    { ..assembly, joints: [..assembly.joints, j], },
    j.id,
  )
  if placed.solution.conflicts.iter().any(c => c.joint == j.id) &&
    self.both_held(j) is Some(why) {
    warnings.push("\{j.name}: \{why}; unground one to let the joint place it")
  }
  { placed, joint: j.id, warnings, }
}

///|
/// Makes a joint and moves the parts to it (`joint.create`); `id` is one the design doesn't
/// use.
pub fn Setting::create(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  given : NewJoint,
) -> Edited raise JointError {
  let j = self.new_joint(assembly, id, given)
  self.add(assembly, j, given.values is Some(_))
}

///|
fn Setting::new_joint(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  given : NewJoint,
) -> Joint raise JointError {
  let kind = given.kind
  // The origins must be there before anything else is looked at.
  ignore(self.origin_frame(given.a))
  ignore(self.origin_frame(given.b))
  let number = (e : String?, angle : Bool) => {
    match filled(e) {
      Some(e) => self.entry(e, angle)
      None => 0.0
    }
  }
  let offset = number(given.offset, false)
  let offset_x = number(given.offset_x, false)
  let offset_y = number(given.offset_y, false)
  check_alignment(given.a, given.b, offset_x, offset_y)
  let angle = number(given.angle, true)
  let values = given.values.unwrap_or([])
  let mut exprs = {
    ..Exprs::none(),
    offset_x: typed(given.offset_x),
    offset_y: typed(given.offset_y),
    offset: typed(given.offset),
    angle: typed(given.angle),
  }
  for i, e in values {
    exprs = exprs.with_value(i, typed(Some(e)))
  }
  for i, ends in given.limits {
    if ends is Some((lo, hi)) {
      exprs = exprs.with_limit(i, (typed(Some(lo)), typed(Some(hi))))
    }
  }
  let name = match filled(given.name) {
    Some(name) => name.trim().to_owned()
    None => assembly.automatic_name(kind)
  }
  let j = {
    ..Joint::new(id, name, kind, given.a, given.b),
    values: self.given_values(kind, values),
    limits: self.given_limits(kind, given.limits),
    flip: given.flip,
    offset,
    offset_x,
    offset_y,
    angle,
    exprs,
  }
  if filled(given.angle) is None &&
    !kind.is_relation() &&
    given.a.snap.alignment() is None &&
    given.b.snap.alignment() is None {
    { ..j, angle: self.least_turn_angle(j), }
  } else {
    j
  }
}

///|
/// The origin that holds the world frame `w` on an occurrence.
fn Setting::held_at(
  self : Setting,
  occurrence : UInt64,
  w : Mat,
) -> Origin raise JointError {
  guard self.world(occurrence).inverse() is Some(inverse) else {
    raise Invalid("occurrence transform")
  }
  Origin::new(occurrence, inverse.times(w).snap())
}

///|
/// A frame as an origin keeps it.
fn Mat::snap(self : Mat) -> Snap {
  Frame(
    origin=self.point(@values.vec3_zero),
    z=self.vector(@values.vec3_z),
    x=Some(self.vector(@values.vec3_x)),
  )
}

///|
/// A joint that leaves its parts where they are (`joint.as_built`), at the origin `at` or at
/// B's own.
pub fn Setting::as_built(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  kind : Kind,
  a : UInt64,
  b : UInt64,
  at? : Origin,
  name? : String,
  limits~ : Array[(String, String)?] = [],
) -> Edited raise JointError {
  let w = match at {
    Some(o) => self.world(o.occurrence).times(self.origin_frame(o))
    None => self.world(b)
  }
  let side = (occurrence : UInt64) => {
    match at {
      Some(o) if o.occurrence == occurrence => o
      _ => self.held_at(occurrence, w)
    }
  }
  let mut side_a = side(a)
  let mut side_b = side(b)
  let mut flip = true
  let mut angle = 0.0
  if at is Some({ snap: CircleCenter(..), occurrence, .. }) && a != b {
    let other = if occurrence == a {
      Some((b, false))
    } else if occurrence == b {
      Some((a, true))
    } else {
      None
    }
    if other is Some((other, on_a)) &&
      self.coaxial_end(kind, other, w, on_a) is Some((snap, f, t)) {
      if on_a {
        side_a = Origin::new(other, snap)
      } else {
        side_b = Origin::new(other, snap)
      }
      flip = f
      angle = t
    }
  }
  let mut exprs = Exprs::none()
  for i, ends in limits {
    if ends is Some((lo, hi)) {
      exprs = exprs.with_limit(i, (typed(Some(lo)), typed(Some(hi))))
    }
  }
  let name = match filled(name) {
    Some(name) => name.trim().to_owned()
    None => assembly.automatic_name(kind)
  }
  self.add(
    assembly,
    {
      ..Joint::new(id, name, kind, side_a, side_b),
      limits: self.given_limits(kind, limits),
      flip,
      angle,
      exprs,
    },
    false,
  )
}

///|
/// The other part's own round end at the frame `w`, with the flip and angle that keep both
/// parts where they are; `None` where it would change how the joint moves (`coaxial_end`).
fn Setting::coaxial_end(
  self : Setting,
  kind : Kind,
  occurrence : UInt64,
  w : Mat,
  on_a : Bool,
) -> (Snap, Bool, Double)? raise JointError {
  if kind.is_relation() {
    return None
  }
  let world = self.world(occurrence)
  guard world.inverse() is Some(inverse) else { return None }
  let component = self.component_of(occurrence) catch { _ => return None }
  guard (self.round_end)(component, inverse.point(w.axis(3))) is Some(snap) else {
    return None
  }
  let found = self.origin_frame(Origin::new(occurrence, snap)) catch {
    NotCovered(why) => raise NotCovered(why)
    _ => return None
  }
  let found = world.times(found)
  let (fa, fb) = if on_a { (found, w) } else { (w, found) }
  guard fa.inverse() is Some(back) else { return None }
  let r = back.times(fb)
  let flip = r.at(2, 2) > 0.0
  let angle = @det.atan2(r.at(0, 1), r.at(0, 0))
  let sn = @det.sin(angle)
  let c = @det.cos(angle)
  let z = if flip { 1.0 } else { -1.0 }
  let want = [[c, sn, 0.0], [-sn * z, c * z, 0.0], [0.0, 0.0, z]]
  for col in 0..<3 {
    if !(r.at(3, col).abs() < 1.0e-6) {
      return None
    }
    for row in 0..<3 {
      if !((want[col][row] - r.at(col, row)).abs() < 1.0e-8) {
        return None
      }
    }
  }
  let keeps = !on_a ||
    kind is Rigid ||
    (flip && kind is (Revolute | Slider | Cylindrical))
  if keeps {
    Some((snap, flip, angle))
  } else {
    None
  }
}

///|
/// What making a rigid group did.
pub(all) struct Grouped {
  placed : Placed
  /// The joints it made.
  joints : Array[UInt64]
  /// Nothing moved: the parts need not be placed again after it.
  settled : Bool
}

///|
/// Rigid joints that hold every other occurrence to the first as they are
/// (`joint.rigid_group`); their ids start at `id`.
pub fn Setting::rigid_group(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  occurrences : Array[UInt64],
) -> Grouped raise JointError {
  if occurrences.length() < 2 || occurrences.length() > 1000 {
    raise Invalid("`occurrences` must list 2…1000 occurrences")
  }
  room_for(assembly.joints.length(), occurrences.length() - 1)
  let first = occurrences[0]
  let joints = assembly.joints.copy()
  let made = []
  for k, other in occurrences[1:] {
    let w = self.world(other)
    let a = self.through_subassembly(self.held_at(first, w))
    let b = self.through_subassembly(self.held_at(other, w))
    self.check_sides(assembly, a, b)
    let id = id + k.to_uint64()
    made.push(id)
    joints.push({
      ..Joint::new(id, "Rigid Group \{first}:\{other}", Rigid, a, b),
      flip: true,
    })
  }
  let mut placed = self.resolve({ ..assembly, joints, }, count=false)
  for id in made {
    if placed.solution.conflicts.iter().any(c => c.joint == id) {
      let now = self.moved(placed.written)
      if now.close_by_half_turn(placed.written.assembly, id, placed.solution)
        is Some(turned) {
        placed = now.resolve(turned, count=false).after(placed)
      }
    }
  }
  {
    placed,
    joints: made,
    settled: placed.written.transforms.is_empty() &&
    placed.written.poses is None,
  }
}

///|
/// Sets or clears the limits of value `index` (`joint.limits`).
pub fn Setting::set_limits(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  index : Int32,
  ends : (String, String)?,
) -> Edited raise JointError {
  let j = assembly.find_joint(id)
  self.free_joint(assembly, id)
  let n = j.kind.count()
  if index < 0 || index >= n {
    raise Invalid("no such value")
  }
  let limits = Array::makei(n, i => j.limits.get(i).unwrap_or(None))
  limits[index] = match ends {
    Some(ends) => Some(self.limit_pair(ends, j.kind.is_angle(index)))
    None => None
  }
  let exprs = j.exprs.with_limit(
    index,
    match ends {
      Some((lo, hi)) => (typed(Some(lo)), typed(Some(hi)))
      None => (None, None)
    },
  )
  let j = { ..j, limits, exprs, }
  let j = { ..j, values: j.clamped(j.stored()), }
  let placed = self.resolve(assembly.with_joint(j))
  { placed, joint: id, warnings: [], }
}

///|
/// Without the joints `ids`, their motion links, and what motion studies say of them
/// (`delete_joints`).
pub fn Setting::delete(
  self : Setting,
  assembly : Assembly,
  ids : Array[UInt64],
) -> Placed raise JointError {
  for id in ids {
    ignore(assembly.find_joint(id))
    self.free_joint(assembly, id, deleting=true)
  }
  let keeps = (key : Map[String, Json]) => {
    match key.get("joint") {
      Some(Number(joint, ..)) =>
        if ids.contains(joint.to_uint64()) {
          None
        } else {
          Some(key)
        }
      _ => Some(key)
    }
  }
  self.resolve({
    ..assembly,
    joints: assembly.joints.filter(j => !ids.contains(j.id)),
    links: assembly.links.filter(l => !ids.contains(l.a) && !ids.contains(l.b)),
    rest: assembly.studies_with(keeps),
  })
}

///|
/// What else the design says of its joints, with every key of its motion studies changed or
/// dropped.
fn Assembly::studies_with(
  self : Assembly,
  change : (Map[String, Json]) -> Map[String, Json]?,
) -> Map[String, Json] {
  guard self.rest.get("studies") is Some(Array(studies)) else {
    return self.rest
  }
  let rest = self.rest.copy()
  rest["studies"] = Json::array(
    studies.map(study => {
      guard study is Object(study) && study.get("keys") is Some(Array(keys)) else {
        return study
      }
      let study = study.copy()
      study["keys"] = Json::array(
        keys.filter_map(key => {
          guard key is Object(key) else { return Some(key) }
          match change(key) {
            Some(key) => Some(Json::object(key))
            None => None
          }
        }),
      )
      Json::object(study)
    }),
  )
  rest
}

///|
/// Without motion link `index`.
pub fn Setting::without_link(
  self : Setting,
  assembly : Assembly,
  index : Int32,
) -> Assembly raise JointError {
  if index < 0 || index >= assembly.links.length() {
    raise Invalid("no such motion link")
  }
  let links = assembly.links.copy()
  let l = links.remove(index)
  self.free_link(l.a, l.b)
  { ..assembly, links, }
}

///|
/// Refuses to move or join an occurrence that a mirror places (`placed_by_mirror`).
fn Setting::not_an_image(
  self : Setting,
  occurrence : UInt64,
) -> Unit raise JointError {
  if self.images.get(occurrence) is Some(source) {
    let name = (o : UInt64) => {
      match self.parts.iter().find_first(p => p.id == o) {
        Some(p) => p.name
        None => o.to_string()
      }
    }
    raise Invalid(
      "\{name(occurrence)} is placed as the mirror image of \{name(source)}: move \{name(source)} instead",
    )
  }
}
