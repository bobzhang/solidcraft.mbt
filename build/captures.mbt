// Positions captured in the timeline: where the components stand after each step. Ported from
// `replay_occurrence_transforms`, `compute_capture_position_step` and `eval_delta` of
// `crates/doc/src/assembly.rs`, and `CaptureStepper` of `crates/doc/src/eval.rs`. A design that also
// has joints has them solved with the captured values, at the marker and for its file; a step before
// the last captured position is made with the parts as at the end, and says so.

///|
/// Moves in one step, at most (`MAX_PLACEMENTS`).
const MAX_CAPTURED : Int32 = 10000

///|
/// Where the components stand from a step on.
priv struct Pose {
  /// How many steps come before.
  after : Int32
  at : Map[UInt64, Placement]
}

///|
/// Whether the timeline tells where components stand (`has_capture_position_timeline`).
fn Document::has_captures(self : Document) -> Bool {
  self.features.any(f => f.kind == "capture_position") ||
  self.occurrences.any(o => o.base is Some(_))
}

///|
/// Whether joints hold parts where they are.
fn Document::has_joints(self : Document) -> Bool {
  let assembly = object_in(self.root.get("assembly"))
  list_in(assembly, "joints").any(j => j is Object(j) && !is_on(j, "suppressed"))
}

///|
/// The rigid motion of one captured move (`eval_delta`).
fn Run::captured_motion(
  self : Run,
  move_ : Map[String, Json],
) -> Placement raise Failure {
  let t = match move_.get("translate") {
    None => @values.vec3_zero
    json => self.point(json)
  }
  if field(move_, "rotation") is Some(turn) {
    guard Placement::read(turn) is Some(m) &&
      m.is_placement() &&
      m.columns[3][:3].iter().all(v => v.abs() < 1.0e-9) else {
      raise Invalid("invalid captured move rotation")
    }
    m.columns[3] = [t.x, t.y, t.z, 1.0]
    guard m.is_placement() else {
      raise Invalid("captured move placement is out of range")
    }
    return m
  }
  let origin = match field(move_, "origin") {
    None => @values.vec3_zero
    json => self.point(json)
  }
  let angle = match field(move_, "angle") {
    None => 0.0
    _ => self.value_of(move_, "angle", Angle)
  }
  guard @values.is_finite(angle) else {
    raise Invalid("captured move angle must be finite")
  }
  let axis = match field(move_, "rotate_axis") {
    None => @values.vec3_z
    json => {
      let v = self.triple(json, Unitless)
      if !v.is_finite() || (angle != 0.0 && v.dot(v) == 0.0) {
        raise Invalid("captured move rotation axis must be finite and nonzero")
      }
      v
    }
  }
  let m = Placement::rigid(t, origin, axis, angle)
  guard m.is_placement() else {
    raise Invalid("captured move placement is out of range")
  }
  m
}

///|
/// The world placement of the component the last of `path` is in (`path_parent_world`).
fn Document::parent_on(
  self : Document,
  path : Json?,
  moved : Occurrence,
) -> Placement? {
  guard path is Some(Array([.. before, last])) &&
    before.length() <= MAX_PLACEMENT_DEPTH &&
    whole(Some(last)) == Some(moved.id) else {
    return None
  }
  let mut m = Placement::identity()
  let mut component = 0UL
  for id in before {
    guard whole(Some(id)) is Some(id) &&
      self.occurrences
      .iter()
      .find_first(o => o.id == id && o.parent == component)
      is Some(o) else {
      return None
    }
    m = m.times(o.transform)
    component = o.component
  }
  if component == moved.parent {
    Some(m)
  } else {
    None
  }
}

///|
/// Moves the components one step captured, all of them or, when it fails, none.
fn Run::move_captured(self : Run, f : Feature) -> Unit raise Failure {
  let document = self.document
  let moves = list_in(f.fields, "moves")
  if moves.length() > MAX_CAPTURED {
    raise Invalid("too many captured occurrence moves")
  }
  let before = document.occurrences.copy()
  errdefer document.put_back(before)
  for item in moves {
    guard item is Object(move_) && whole(move_.get("occurrence")) is Some(id) else {
      raise Invalid("damaged design: a captured move is not whole")
    }
    let motion = self.captured_motion(move_)
    guard document.occurrences.search_by(o => o.id == id) is Some(i) else {
      continue
    }
    let o = document.occurrences[i]
    let motion = if move_.get("space") is Some(String("world")) && o.parent != 0 {
      let parent = document
        .parent_on(move_.get("path"), o)
        .unwrap_or_else(() => document.component_transform(o.parent))
      guard parent.inverse() is Some(back) else {
        raise Invalid("parent placement is singular")
      }
      back.times(motion).times(parent)
    } else {
      motion
    }
    let next = motion.times(o.transform)
    guard next.is_placement() else {
      raise Invalid("captured move placement is out of range")
    }
    document.occurrences[i] = { ..o, transform: next, }
  }
}

///|
/// Puts the components back where they stood.
fn Document::put_back(self : Document, before : Array[Occurrence]) -> Unit {
  for i, o in before {
    self.occurrences[i] = o
  }
}

///|
/// A step that captures positions. Where joints hold parts it is only checked.
fn Run::capture_step(self : Run, f : Feature) -> Unit raise Failure {
  let before = self.document.occurrences.copy()
  self.move_captured(f)
  if self.document.has_joints() {
    self.document.put_back(before)
  }
}

///|
/// Before the first step: the components where they were made.
fn Run::start_poses(self : Run) -> Unit {
  let document = self.document
  guard document.has_captures() else { return }
  if document.has_joints() {
    // The steps before the last captured position were made with the parts elsewhere.
    self.posed_from = document.features
      .rev_iter()
      .find_first(f => f.kind == "capture_position" && !f.suppressed)
      .bind(f => document.index.get(f.id))
      .unwrap_or(0)
    return
  }
  document.to_bases()
  self.note_pose(0)
}

///|
fn Document::to_bases(self : Document) -> Unit {
  for i, o in self.occurrences {
    if o.base is Some(base) {
      self.occurrences[i] = { ..o, transform: base, }
    }
  }
}

///|
/// Keeps where the components stand after the first `after` steps.
fn Run::note_pose(self : Run, after : Int32) -> Unit {
  let at = Map([])
  for o in self.document.occurrences {
    at[o.id] = o.transform
  }
  self.poses.push({ after, at, })
}

///|
fn Run::pose(self : Run, marker : Int32) -> Pose? {
  let mut found = None
  for pose in self.poses {
    if pose.after <= marker {
      found = Some(pose)
    }
  }
  found
}

///|
/// Puts the components where they stand after the first `marker` steps. Copies that a pattern of
/// components places stay where it put them.
fn Run::take_pose(self : Run, marker : Int32) -> Unit {
  guard self.pose(marker) is Some(pose) else { return }
  let copies = Set([])
  for _, ids in self.placed_by {
    for id in ids {
      copies.insert(id)
    }
  }
  for i, o in self.document.occurrences {
    if !copies.contains(o.id) && pose.at.get(o.id) is Some(transform) {
      self.document.occurrences[i] = { ..o, transform, }
    }
  }
}

///|
/// What a joint is at, in its limits: the values, one for each way it moves, and the expressions
/// that drive them.
fn joint_at(
  j : @joints.Joint,
  values : Array[Double],
  exprs : Array[String?],
) -> @joints.Joint {
  let count = j.kind.count()
  {
    ..j,
    values: Array::makei(count, i => {
      let v = values.get(i).unwrap_or(0.0)
      match j.limits.get(i) {
        Some(Some((lo, hi))) =>
          Double::max(Double::min(lo, hi), Double::min(Double::max(lo, hi), v))
        _ => v
      }
    }),
    exprs: { ..j.exprs, values: driving(exprs, count), },
  }
}

///|
/// The first `count` expressions, without the empty places after the last.
fn driving(exprs : Array[String?], count : Int32) -> Array[String?] {
  let exprs = exprs[:Int32::min(count, exprs.length())].to_owned()
  while exprs.last() is Some(None) {
    exprs.pop() |> ignore
  }
  exprs
}

///|
fn joint_numbers(json : Json?) -> Array[Double] {
  match json {
    Some(Array(list)) => list.map(v => if v is Number(x, ..) { x } else { 0.0 })
    _ => []
  }
}

///|
fn joint_texts(json : Json?) -> Array[String?] {
  match json {
    Some(Array(list)) =>
      list.map(e => if e is String(e) { Some(e) } else { None })
    _ => []
  }
}

///|
/// The values a step captured of a joint, worked out, and the expressions that go on driving it:
/// one without a parameter only sets it (`eval_captured_joint`).
fn Run::captured_values(
  self : Run,
  j : @joints.Joint,
  item : Map[String, Json],
) -> (Array[Double], Array[String?]) raise Failure {
  let values = joint_numbers(item.get("values"))
  let exprs = joint_texts(item.get("exprs"))
  for i in 0..<Int32::min(exprs.length(), j.kind.count()) {
    guard exprs[i] is Some(e) else { continue }
    let v = self.document.val(
      e,
      if j.kind.is_angle(i) {
        Angle
      } else {
        Length
      },
    )
    while values.length() <= i {
      values.push(0.0)
    }
    values[i] = v
    if @expr.references(e).is_empty() {
      exprs[i] = None
    }
  }
  guard values.all(v => @values.is_finite(v) && v.abs() < 1.0e9) else {
    raise Invalid("captured joint \{j.name} value is out of range")
  }
  (values, exprs)
}

///|
fn exprs_json(exprs : Array[String?]) -> Json {
  Json::array(
    driving(exprs, exprs.length()).map(e => e.map_or(null, e => Json::string(e))),
  )
}

///|
/// Where captured positions and joints put the parts, and what the joints are at then.
priv struct Settled {
  at : Map[UInt64, Placement]
  assembly : @joints.Assembly
  /// Where flexible occurrences show their parts, when that changed.
  poses : Array[@joints.PlacedPose]?
}

///|
/// Whether the design has captured positions and joints.
fn Document::is_held(self : Document) -> Bool {
  self.has_captures() && self.has_joints()
}

///|
/// Whether the joints are of those whose captured positions are known to come out as SolidCraft
/// has them.
fn compared(assembly : @joints.Assembly) -> Bool {
  assembly.links.all(l => l.lift.is_empty()) &&
  assembly.joints.all(j => j.constraint is None && !j.rest.contains("starts_at"))
}

///|
/// Whether the joint was moved after its position was captured. SolidCraft leaves the parts there
/// then, though it counts the joint as at the captured values.
fn driven_since(j : @joints.Joint) -> Bool {
  guard j.rest.get("captured") is Some(captured) else { return false }
  let there = joint_at(j, joint_numbers(Some(captured)), j.exprs.values)
  there.values.length() != j.values.length() ||
  there.values.mapi((i, v) => (v - j.values[i]).abs() > 1.0e-9).any(x => x)
}

///|
/// The joints solved with the values captured before the marker, the parts starting from where the
/// captured moves put them; none when that can't be worked out.
fn Model::settled(self : Model) -> Settled? {
  let document = self.run.document
  let before = document.occurrences.copy()
  defer document.put_back(before)
  document.to_bases()
  let captured : Map[UInt64, Map[String, Json]] = Map([])
  for f in document.features[:self.marker] {
    if f.kind != "capture_position" || f.suppressed {
      continue
    }
    // A step that fails moves nothing.
    self.run.move_captured(f) catch {
      _ => ()
    }
    for item in list_in(f.fields, "joints") {
      if item is Object(joint) && whole(joint.get("joint")) is Some(id) {
        captured[id] = joint
      }
    }
  }
  let numbers = (list : Array[Double]) => {
    Json::array(list.map(v => Json::number(v)))
  }
  try {
    let assembly = self.joints()
    if !compared(assembly) || assembly.joints.any(driven_since) {
      return None
    }
    let joints = assembly.joints.map(j => {
      if j.kind is Rigid {
        j
      } else if captured.get(j.id) is Some(item) {
        let (values, exprs) = self.run.captured_values(j, item)
        let rest = j.rest.copy()
        if !rest.contains("base_values") {
          rest["base_values"] = numbers(j.values)
          if j.exprs.values.any(e => e is Some(_)) {
            rest["base_exprs"] = exprs_json(j.exprs.values)
          }
        }
        rest["captured"] = numbers(values)
        { ..joint_at(j, values, exprs), rest, }
      } else if j.rest.get("base_values") is Some(base) {
        let rest = j.rest.copy()
        rest.remove("captured")
        {
          ..joint_at(
            j,
            joint_numbers(Some(base)),
            joint_texts(rest.get("base_exprs")),
          ),
          rest,
        }
      } else {
        j
      }
    })
    let placed = self
      .joint_setting()
      .resolve({ ..assembly, joints, }, count=false)
    if !placed.solution.errors.is_empty() ||
      placed.solution.ran_out ||
      !values_kept(joints, placed.written.assembly.joints) {
      return None
    }
    let to : Map[UInt64, Placement] = Map([])
    for o in document.occurrences {
      to[o.id] = o.transform
    }
    for t in placed.written.transforms {
      to[t.0] = { columns: t.1.columns(), }
    }
    Some({
      at: to,
      assembly: placed.written.assembly,
      poses: placed.written.poses,
    })
  } catch {
    _ => None
  }
}

///|
/// Whether the solve left every joint at the value it was given. In a closed loop it can't, and
/// then SolidCraft's result depends on where the parts stood before each change.
fn values_kept(
  given : Array[@joints.Joint],
  solved : Array[@joints.Joint],
) -> Bool {
  for i, j in given {
    for k, v in j.values {
      let end = match j.limits.get(k) {
        Some(Some((lo, hi))) =>
          if v < lo {
            lo
          } else if v > hi {
            hi
          } else {
            v
          }
        _ => v
      }
      if !((solved[i].values[k] - end).abs() <= 1.0e-6) {
        return false
      }
    }
  }
  true
}

///|
/// Whether two joints are at the same values, captured there or not.
fn same_values(a : @joints.Joint, b : @joints.Joint) -> Bool {
  a.values.length() == b.values.length() &&
  a.values.mapi((i, v) => (v - b.values[i]).abs() <= 1.0e-12).all(x => x) &&
  driving(a.exprs.values, a.values.length()) ==
  driving(b.exprs.values, b.values.length()) &&
  a.rest.contains("captured") == b.rest.contains("captured") &&
  joint_numbers(a.rest.get("captured")) == joint_numbers(b.rest.get("captured"))
}

///|
/// Writes where captured positions and joints put the parts at the end of the history into the
/// design. Whether that changed it.
fn Model::settle_captures(self : Model) -> Bool raise @design.DesignError {
  let document = self.run.document
  guard document.is_held() else { return false }
  let shown = self.marker
  self.marker = document.marker
  defer {
    self.marker = shown
  }
  guard self.settled() is Some(settled) else { return false }
  let first = Map([])
  for f in document.features {
    if f.kind == "capture_position" {
      for item in list_in(f.fields, "moves") {
        if item is Object(move_) && whole(move_.get("occurrence")) is Some(id) {
          first[id] = true
        }
      }
    }
  }
  let moved = []
  for o in document.occurrences {
    if settled.at.get(o.id) is Some(now) && o.transform.moved_to(now) {
      let base = if first.contains(o.id) && o.base is None {
        Some(o.transform.columns)
      } else {
        None
      }
      moved.push((o.id, now.columns, base))
    }
  }
  let same = settled.poses is None &&
    ({
      let was = self.joints() catch { _ => return false }
      was.joints.length() == settled.assembly.joints.length() &&
      was.joints
      .mapi((i, j) => same_values(j, settled.assembly.joints[i]))
      .all(x => x)
    })
  if moved.is_empty() && same {
    return false
  }
  self.design.place_occurrences(
    moved,
    assembly=if same { None } else { settled.assembly.to_json() },
  )
  true
}

///|
/// Puts the parts where captured positions and joints have them at the marker.
fn Model::stand(self : Model) -> Unit {
  let document = self.run.document
  self.run.astray = false
  document.poses = None
  guard document.is_held() else { return }
  match self.run.filed {
    Some(filed) => document.put_back(filed)
    None => self.run.filed = Some(document.occurrences.copy())
  }
  let settled = match self.run.settled_at.get(self.marker) {
    Some(settled) => settled
    None => {
      let settled = self.settled()
      self.run.settled_at[self.marker] = settled
      settled
    }
  }
  match settled {
    Some(settled) => {
      for i, o in document.occurrences {
        if settled.at.get(o.id) is Some(transform) {
          document.occurrences[i] = { ..o, transform, }
        }
      }
      document.poses = settled.poses
    }
    None => self.run.astray = true
  }
}

///|
/// Whether captured positions and joints say where the parts stand.
pub fn Model::parts_known(self : Model) -> Bool {
  !self.run.astray
}

///|
/// Writes where the captured positions put the components into the design
/// (`sync_capture_position_state`).
pub fn Model::write_poses(self : Model) -> Unit raise @design.DesignError {
  guard !self.run.poses.is_empty() else { return }
  let captured = Set([])
  for f in self.run.document.features {
    if f.kind == "capture_position" {
      for item in list_in(f.fields, "moves") {
        if item is Object(move_) && whole(move_.get("occurrence")) is Some(id) {
          captured.insert(id)
        }
      }
    }
  }
  let saved = Map([])
  for item in list_in(self.run.document.root, "occurrences") {
    if item is Object({ "id": id, "transform": at, .. }) &&
      whole(Some(id)) is Some(id) &&
      Placement::read(at) is Some(at) {
      saved[id] = at
    }
  }
  guard self.run.pose(self.run.document.marker) is Some(pose) else { return }
  let moved = []
  for o in self.run.document.occurrences {
    if saved.get(o.id) is Some(was) &&
      pose.at.get(o.id) is Some(now) &&
      was.moved_to(now) {
      let first = if captured.contains(o.id) && o.base is None {
        Some(was.columns)
      } else {
        None
      }
      moved.push((o.id, now.columns, first))
    }
  }
  if !moved.is_empty() {
    self.design.place_occurrences(moved)
  }
}

///|
/// Whether `to` is another place (`placement_moved`).
fn Placement::moved_to(self : Placement, to : Placement) -> Bool {
  guard @joints.Mat::from_columns(self.columns) is Some(a) &&
    @joints.Mat::from_columns(to.columns) is Some(b) else {
    return true
  }
  @joints.placement_moved(a, b)
}

///|
const POSED_ELSEWHERE : String = "It may differ: the parts stood elsewhere at this step, and the design has captured positions and joints, which are not worked out again yet."

///|
const MAY_STAND_ELSEWHERE : String = "It may stand elsewhere: the design has captured positions and joints, which are not worked out again yet."
