// Positions captured in the timeline: where the components stand after each step. Ported from
// `replay_occurrence_transforms`, `compute_capture_position_step` and `eval_delta` of
// `crates/doc/src/assembly.rs`, and `CaptureStepper` of `crates/doc/src/eval.rs`. A design that also
// has joints stands as its file says; where captures and joints put its parts is worked out to say
// which of them should be elsewhere.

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
/// What a joint is at: the values, and the expressions they come from.
fn joint_at(j : @joints.Joint, values : Json?, exprs : Json?) -> @joints.Joint {
  let numbers = match values {
    Some(Array(list)) => list
    _ => []
  }
  let texts = match exprs {
    Some(Array(list)) => list
    _ => []
  }
  let count = j.values.length()
  {
    ..j,
    values: Array::makei(count, i => {
      match numbers.get(i) {
        Some(Number(x, ..)) => x
        _ => 0.0
      }
    }),
    exprs: {
      ..j.exprs,
      values: Array::makei(count, i => {
        match texts.get(i) {
          Some(String(e)) => Some(e)
          _ => None
        }
      }),
    },
  }
}

///|
/// The parts that captured positions and joints put elsewhere than they stand, at the marker; none
/// when that can't be worked out.
fn Model::parts_elsewhere(self : Model) -> Set[UInt64]? {
  let document = self.run.document
  guard document.has_captures() && document.has_joints() else {
    return Some(Set([]))
  }
  let before = document.occurrences.copy()
  defer document.put_back(before)
  document.to_bases()
  let at : Map[UInt64, (Json?, Json?)] = Map([])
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
        at[id] = (joint.get("values"), joint.get("exprs"))
      }
    }
  }
  try {
    let assembly = self.joints()
    // A joint that begins later in the timeline holds nothing before.
    if assembly.joints.any(j => j.rest.contains("starts_at")) {
      return None
    }
    let joints = assembly.joints.map(j => {
      if j.kind is Rigid {
        j
      } else if at.get(j.id) is Some((values, exprs)) {
        joint_at(j, values, exprs)
      } else if j.rest.get("base_values") is Some(base) {
        joint_at(j, Some(base), j.rest.get("base_exprs"))
      } else {
        j
      }
    })
    let placed = self
      .joint_setting()
      .resolve({ ..assembly, joints, }, count=false)
    if !placed.solution.errors.is_empty() || placed.solution.ran_out {
      return None
    }
    let to : Map[UInt64, Placement] = Map([])
    for t in placed.written.transforms {
      to[t.0] = { columns: t.1.columns(), }
    }
    let out = Set([])
    for i, o in document.occurrences {
      if before[i].transform.moved_to(to.get(o.id).unwrap_or(o.transform)) {
        out.insert(o.id)
      }
    }
    Some(out)
  } catch {
    _ => None
  }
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
const STANDS_ELSEWHERE : String = "It should stand elsewhere: the design has captured positions and joints, which are not worked out again yet."

///|
const MAY_STAND_ELSEWHERE : String = "It may stand elsewhere: the design has captured positions and joints, which are not worked out again yet."
