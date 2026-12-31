// Dragging a loose part, by a point of it or about a line, and the parts joined to it with it
// (`occurrence.drag`). A part that joints hold to something fixed goes with `joints`' drag
// instead, as far as they allow. Ported from `crates/engine/src/cmd/component_drag.rs`, and from
// `capture_now` and `merge_move` of `component.rs`.

///|
/// The most placements one drag moves.
const MOST_MOVED = 1000

///|
pub(all) enum Pull {
  /// The point `at` goes to `to`.
  Shift(at~ : @values.Vec3, to~ : @values.Vec3)
  /// A turn about the line through `origin` along `axis`, in radians.
  Turn(origin~ : @values.Vec3, axis~ : @values.Vec3, angle~ : Double)
}

///|
/// The parts and joints of a design, as a drag looks them up.
priv struct Parts {
  setting : @joints.Setting
  assembly : @joints.Assembly
  by_id : Map[UInt64, @joints.Part]
  /// The component each was made in.
  made_in : Map[UInt64, UInt64]
  /// The components each is placed in.
  placed_in : Map[UInt64, Array[UInt64]]
  /// The components around an occurrence, as found.
  around : Map[UInt64, Set[UInt64]]
}

///|
fn Parts::of(model : @build.Model) -> Parts raise @timeline.Refused {
  let setting = model.joint_setting() catch { e => refuse(@timeline.said(e)) }
  let assembly = model.joints() catch { e => refuse(@timeline.said(e)) }
  if !items(root_of(model), "welds").is_empty() {
    refuse(
      "the design has welds, whose parts move as one: this port can't drag its parts yet",
    )
  }
  let by_id = Map([])
  let placed_in : Map[UInt64, Array[UInt64]] = Map([])
  for p in setting.parts {
    if !by_id.contains(p.id) {
      by_id[p.id] = p
    }
    if p.parent != 0 && !setting.inactive.contains(p.id) {
      match placed_in.get(p.component) {
        Some(list) => if !list.contains(p.parent) { list.push(p.parent) }
        None => placed_in[p.component] = [p.parent]
      }
    }
  }
  let made_in = Map([])
  for c in model.components() {
    if !made_in.contains(c.id) {
      made_in[c.id] = c.parent
    }
  }
  { setting, assembly, by_id, made_in, placed_in, around: Map([]), }
}

///|
fn Parts::name(self : Parts, id : UInt64) -> String {
  self.by_id.get(id).map_or("\{id}", p => p.name)
}

///|
/// The components an occurrence is in: those its parent was made in, and is placed in.
fn Parts::components_around(self : Parts, id : UInt64) -> Set[UInt64] {
  if self.around.get(id) is Some(found) {
    return found
  }
  let out : Set[UInt64] = Set([])
  if self.by_id.get(id) is Some(p) && p.parent != 0 {
    let mut c = p.parent
    while !out.contains(c) {
      out.insert(c)
      guard c != 0 && self.made_in.get(c) is Some(up) else { break }
      c = up
    }
    let seen : Set[UInt64] = Set([p.parent])
    let walk = self.placed_in.get(p.parent).unwrap_or([]).copy()
    while walk.pop() is Some(c) {
      if !seen.contains(c) {
        seen.insert(c)
        out.insert(c)
        walk.append(self.placed_in.get(c).unwrap_or([]))
      }
    }
  }
  self.around[id] = out
  out
}

///|
/// Whether `id` is the placement `top` or inside its component.
fn Parts::within(self : Parts, id : UInt64, top : UInt64) -> Bool {
  id == top ||
  (
    self.by_id.get(top) is Some(t) &&
    self.components_around(id).contains(t.component)
  )
}

///|
/// The component that holds a part still where it is in it, by a rigid group, a link or a rigid
/// joint to the component itself, and whether by a link.
fn Parts::held_in(self : Parts, id : UInt64) -> (UInt64, Bool)? {
  guard self.by_id.get(id) is Some(p) && p.parent != 0 else { return None }
  if self.setting.trees.any(t => t.occurrences.contains(id)) {
    return Some((p.parent, true))
  }
  let is_parent = (o : UInt64) => {
    self.setting.parts.any(x => x.id == o && x.component == p.parent)
  }
  if self.assembly.rigid_groups.any(g => g.members.contains(id)) ||
    self.assembly.joints.any(j => {
      j.kind == Rigid &&
      !j.suppressed &&
      (
        (j.b.occurrence == id && is_parent(j.a.occurrence)) ||
        (j.a.occurrence == id && is_parent(j.b.occurrence))
      )
    }) {
    return Some((p.parent, false))
  }
  None
}

///|
/// The part a path ends at, and where the path has the component it is placed in.
fn Parts::placement(
  self : Parts,
  path : ArrayView[UInt64],
) -> (@joints.Part, @joints.Mat) raise @timeline.Refused {
  if path.length() > 64 {
    refuse("occurrence path must contain 1..64 ids")
  }
  guard path.last() is Some(id) else {
    refuse("give `occurrence` or `path` (1..64 occurrence ids)")
  }
  for i, one in path {
    if path[:i].contains(one) {
      refuse("occurrence path repeats an id")
    }
  }
  guard self.by_id.get(id) is Some(p) &&
    !path.any(id => self.setting.inactive.contains(id)) &&
    self.setting.path_world(path) is Some(_) &&
    self.setting.path_world(path[:path.length() - 1]) is Some(above) else {
    refuse("occurrence path has a missing or mismatched parent")
  }
  (p, above)
}

///|
/// What moves when the placement `path` is dragged, each by its path: itself first, then the parts
/// joined to it by joints that hold none of them to anything fixed. Refused, with why, for a part
/// that can't be dragged.
pub fn drag_group(
  model : @build.Model,
  path : Array[UInt64],
) -> Array[Array[UInt64]] raise @timeline.Refused {
  Parts::of(model).group(path)
}

///|
fn Parts::group(
  self : Parts,
  path : Array[UInt64],
) -> Array[Array[UInt64]] raise @timeline.Refused {
  let (part, _) = self.placement(path)
  if part.grounded {
    refuse("\{part.name} is grounded")
  }
  let dragged = part.id
  if self.held_in(dragged) is Some((top, by_link)) {
    let top = self.setting.names.get(top).unwrap_or("its component")
    refuse(
      if by_link {
        "\{part.name} is inside the linked subassembly \{top}, which places it: drag \{top}, or drive the joints of a flexible occurrence of it"
      } else {
        "\{part.name} is held in \{top} by a rigid group: drag \{top}, or Unlock Contents first"
      },
    )
  }
  let joints = self.assembly.joints.filter(j => !j.suppressed)
  let members = [dragged]
  let components : Set[UInt64] = Set([part.component])
  let inside = (id : UInt64) => {
    members.contains(id) ||
    self.components_around(id).iter().any(c => components.contains(c))
  }
  for _ in 0..<MOST_MOVED {
    let mut next = None
    for j in joints {
      match (inside(j.a.occurrence), inside(j.b.occurrence)) {
        (true, false) => next = Some((j, j.b.occurrence))
        (false, true) => next = Some((j, j.a.occurrence))
        _ => continue
      }
      break
    }
    guard next is Some((joint, other)) else { break }
    if other == 0 {
      refuse("\{joint.name} holds \{part.name} to the design's origin")
    }
    if self.setting.parts.any(p => p.id == other && p.grounded) {
      refuse(
        "\{joint.name} holds \{part.name} to grounded \{self.name(other)}: it moves only as far as its joints allow (joint.reach)",
      )
    }
    if path.contains(other) || self.within(dragged, other) {
      refuse(
        "\{joint.name} holds \{part.name} to the assembly it is in: drag \{self.name(other)}",
      )
    }
    members.push(other)
    if self.by_id.get(other) is Some(p) {
      components.insert(p.component)
    }
    if members.length() > MOST_MOVED {
      refuse(
        "the chain of joints \{part.name} is in moves more than \{MOST_MOVED} parts",
      )
    }
  }
  // A member inside another one goes with it.
  let out = [path.copy()]
  for m in members {
    if m != dragged && !members.any(o => o != m && self.within(m, o)) {
      out.push(self.setting.path_of(m))
    }
  }
  out
}

///|
/// Drags the placement `path`, and with it what `drag_group` says. With `capture`, as in Assemble
/// Mode, the timeline keeps where the parts stood and a Capture Position step has the move, in the
/// component `active`; a run of drags goes into one step. Otherwise the parts have always stood
/// where they are now. The occurrences that moved.
pub fn drag(
  model : @build.Model,
  path : Array[UInt64],
  pull : Pull,
  capture~ : Bool = false,
  active~ : UInt64 = 0,
) -> Array[UInt64] raise @timeline.Refused {
  let motion = pull.matrix()
  let parts = Parts::of(model)
  let (part, above) = parts.placement(path)
  if parts.setting.images.get(part.id) is Some(source) {
    let source = parts.name(source)
    refuse(
      "\{part.name} is placed as the mirror image of \{source}: move \{source} instead",
    )
  }
  let group = parts.group(path)
  let own = in_frame(motion, above)
  // The joints hold the parts at their first places, so the others go as the part does there.
  let first = parts.setting.path_of(part.id)
  let (_, first_above) = parts.placement(first)
  guard first_above.inverse() is Some(back) else {
    refuse("parent frame is singular")
  }
  let there = first_above.times(own).times(back)
  let moves = group.map(path => {
    let (p, above) = parts.placement(path)
    let by = if p.id == part.id { own } else { in_frame(there, above) }
    let next = by.times(p.transform)
    if !next.is_placement() {
      refuse("drag exceeds supported numeric range")
    }
    (p.id, p.transform, next)
  })
  if motion != @joints.Mat::identity() {
    @timeline.changing(model, () => {
      let root = model.design.root()
      let occurrences = items(root, "occurrences")
      for m in moves {
        let (id, was, next) = m
        let at = occurrences
          .iter()
          .find_first(o => {
            o is Object({ "id": its, .. }) && whole(its) == Some(id)
          })
        guard at is Some(Object(o)) else { continue }
        if capture {
          if !o.contains("base_transform") {
            o["base_transform"] = matrix_json(was)
          }
        } else if o.get("base_transform") is Some(base) &&
          matrix(base) is Some(base) {
          let moved = was
            .inverse()
            .map(back => base.times(back.times(next)))
            .filter(m => m.is_placement())
          o["base_transform"] = matrix_json(moved.unwrap_or(next))
        }
        o["transform"] = matrix_json(next)
      }
      if capture {
        record(model, root, parts.setting, moves, active)
      } else {
        model.design.take_root(root)
        model.update()
      }
    })
  }
  moves.map(m => m.0)
}

///|
/// A motion of the world as one of the frame `above`.
fn in_frame(
  motion : @joints.Mat,
  above : @joints.Mat,
) -> @joints.Mat raise @timeline.Refused {
  guard above.inverse() is Some(back) else {
    refuse("parent frame is singular")
  }
  back.times(motion).times(above)
}

///|
fn Pull::matrix(self : Pull) -> @joints.Mat raise @timeline.Refused {
  let near = (v : @values.Vec3) => {
    v.x.abs() <= 1.0e9 && v.y.abs() <= 1.0e9 && v.z.abs() <= 1.0e9
  }
  match self {
    Shift(at~, to~) => {
      if !near(at) || !near(to) {
        refuse("`at` and `point` must be [x, y, z]")
      }
      moved_by(to - at)
    }
    Turn(origin~, axis~, angle~) => {
      if !near(origin) || !(angle.abs() <= 1.0e9) {
        refuse("rotate needs a finite origin and angle")
      }
      let largest = Double::max(
        axis.x.abs(),
        Double::max(axis.y.abs(), axis.z.abs()),
      )
      if !(largest > 1.0e-9 && largest < 1.0e150) {
        refuse(
          "rotate: axis is too short or too long to give a direction (largest component above 1e-9 and below 1e150)",
        )
      }
      turned(@values.vec3(0.0, 0.0, 0.0), origin, axis, angle)
    }
  }
}

///|
fn moved_by(v : @values.Vec3) -> @joints.Mat raise @timeline.Refused {
  placed([[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [v.x, v.y, v.z, 1]])
}

///|
fn placed(
  columns : Array[Array[Double]],
) -> @joints.Mat raise @timeline.Refused {
  guard @joints.Mat::from_columns(columns) is Some(m) else {
    refuse("drag exceeds supported numeric range")
  }
  m
}

///|
/// A turn about the line through `origin` along `axis`, then `by`.
fn turned(
  by : @values.Vec3,
  origin : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> @joints.Mat raise @timeline.Refused {
  if angle == 0.0 {
    return moved_by(by)
  }
  let length = (axis.x * axis.x + axis.y * axis.y + axis.z * axis.z).sqrt()
  let (x, y, z) = (axis.x / length, axis.y / length, axis.z / length)
  let (s, c) = (@det.sin(angle), @det.cos(angle))
  let t = 1.0 - c
  let turn = placed([
    [t * x * x + c, t * x * y + s * z, t * x * z - s * y, 0],
    [t * x * y - s * z, t * y * y + c, t * y * z + s * x, 0],
    [t * x * z + s * y, t * y * z - s * x, t * z * z + c, 0],
    [0, 0, 0, 1],
  ])
  moved_by(by).times(
    moved_by(origin).times(
      turn.times(moved_by(@values.vec3(-origin.x, -origin.y, -origin.z))),
    ),
  )
}

///|
fn matrix(json : Json) -> @joints.Mat? {
  guard json is Array(columns) && columns.length() == 4 else { return None }
  let out = []
  for column in columns {
    guard column is Array(column) && column.length() == 4 else { return None }
    let numbers = column.filter_map(v => {
      if v is Number(v, ..) {
        Some(v)
      } else {
        None
      }
    })
    if numbers.length() != 4 {
      return None
    }
    out.push(numbers)
  }
  @joints.Mat::from_columns(out)
}

///|
fn matrix_json(m : @joints.Mat) -> Json {
  Json::array(m.columns().map(c => Json::array(c.map(v => Json::number(v)))))
}

///|
/// A move from one placement to another as a Capture Position step has it; None where it is none.
fn captured(
  id : UInt64,
  from : @joints.Mat,
  to : @joints.Mat,
) -> Map[String, Json]? {
  guard from.inverse() is Some(back) else { return None }
  let delta = to.times(back)
  guard delta.is_placement() else { return None }
  let columns = delta.columns()
  let by = columns[3]
  columns[3] = [0, 0, 0, 1]
  let out : Map[String, Json] = {
    "occurrence": Json::number(id.to_double(), repr=id.to_string()),
    "translate": Json::array(
      by[:3]
      .iter()
      .map(v => Json::string(if v == 0.0 { "0" } else { "\{in_full(v)} mm" }))
      .collect(),
    ),
  }
  if @joints.Mat::from_columns(columns) is Some(turn) &&
    !(0)
    .until(16)
    .all(i => {
      let own = if i % 5 == 0 { 1.0 } else { 0.0 }
      (columns[i / 4][i % 4] - own).abs() < 1.0e-12
    }) {
    out["rotation"] = matrix_json(turn)
  }
  Some(out)
}

///|
/// Records moves just made: in the Capture Position step right before where new steps go, or in a
/// new one.
fn record(
  model : @build.Model,
  root : Map[String, Json],
  setting : @joints.Setting,
  moves : Array[(UInt64, @joints.Mat, @joints.Mat)],
  active : UInt64,
) -> Unit raise {
  let steps = moves.filter_map(m => {
    captured(m.0, m.1, m.2).map(step => (m.0, m.1, m.2, step))
  })
  if steps.is_empty() {
    model.design.take_root(root)
    model.update()
    return
  }
  let features = items(root, "features")
  let at = match root.get("marker") {
    Some(m) if whole(m) is Some(m) => Int32::min(m.to_int(), features.length())
    _ => features.length()
  }
  let before = if at > 0 { Some(features[at - 1]) } else { None }
  let id = match before {
    Some(Object({ "type": String("capture_position"), "id": id, .. } as step)) if !(step.get(
        "suppressed",
      )
      is Some(True)) &&
      whole(id) is Some(id) => {
      let list = items(step, "moves").copy()
      let named = names_by_move(step, list)
      for s in steps {
        add_move(setting, list, named, s)
      }
      model.design.take_root(root)
      let fields : Map[String, Json] = {
        "moves": Json::array(list),
        "param_names": Json::array(named.flatten().map(n => Json::string(n))),
      }
      if step.get("joints") is Some(joints) {
        fields["joints"] = joints
      }
      model.design.redefine_feature(
        id,
        {
          kind: "capture_position",
          title: "CapturePosition",
          fields,
          inputs: 0,
          bodies: 0,
        },
        give=["param_names"],
      )
      id
    }
    _ => {
      model.design.take_root(root)
      let fields : Map[String, Json] = {
        "moves": Json::array(steps.map(s => Json::object(s.3))),
      }
      if active != 0 {
        fields["component"] = Json::number(
          active.to_double(),
          repr=active.to_string(),
        )
      }
      model.design.add_feature({
        kind: "capture_position",
        title: "CapturePosition",
        fields,
        inputs: 3 * steps.length(),
        bodies: 0,
      })
    }
  }
  model.update()
  for i, result in model.features() {
    if result.id == id {
      if result.outcome is Failed(why) {
        refuse(why)
      }
      model.set_marker(Int32::max(model.marker(), i + 1))
    }
  }
  if !model.parts_known() {
    refuse(
      "the design's joints can't be worked out here with the position captured",
    )
  }
}

///|
/// How many inputs a captured move has.
fn inputs_of(step : Json) -> Int32 {
  guard step is Object(step) else { return 0 }
  let count = items(step, "translate").length() + items(step, "origin").length()
  if step.contains("angle") {
    count + 1
  } else {
    count
  }
}

///|
fn names_by_move(
  step : Map[String, Json],
  moves : Array[Json],
) -> Array[Array[String]] {
  let names = items(step, "param_names")
  let mut at = 0
  moves.map(m => {
    Array::makei(inputs_of(m), _ => {
      let name = match names.get(at) {
        Some(String(name)) => name
        _ => ""
      }
      at += 1
      name
    })
  })
}

///|
/// Adds a move to a step's. When the step moves the part already, by plain moves in its own frame,
/// they become one, from where the part stood before the step.
fn add_move(
  setting : @joints.Setting,
  list : Array[Json],
  named : Array[Array[String]],
  move_ : (UInt64, @joints.Mat, @joints.Mat, Map[String, Json]),
) -> Unit {
  let (id, was, next, step) = move_
  let is_mine = (m : Json) => {
    m is Object({ "occurrence": its, .. }) && whole(its) == Some(id)
  }
  let joined = try {
    let mut earlier = @joints.Mat::identity()
    let mut any = false
    for m in list {
      if m is Object(m) && is_mine(Json::object(m)) {
        if m.get("space") is Some(String("world")) || m.contains("path") {
          raise @timeline.Refused::Refused("not in its own frame")
        }
        any = true
        earlier = motion_of(setting, m).times(earlier)
      }
    }
    if any && earlier.inverse() is Some(back) {
      captured(id, back.times(was), next)
    } else {
      None
    }
  } catch {
    _ => None
  }
  match joined {
    Some(one) => {
      let at = list.search_by(is_mine).unwrap_or(list.length())
      // It has the names of the first of the moves it replaces.
      let kept = named[at]
      for i = list.length() - 1; i >= 0; i = i - 1 {
        if is_mine(list[i]) {
          list.remove(i) |> ignore
          named.remove(i) |> ignore
        }
      }
      list.insert(at, Json::object(one))
      named.insert(at, Array::makei(3, i => kept.get(i).unwrap_or("")))
    }
    None => {
      list.push(Json::object(step))
      named.push(["", "", ""])
    }
  }
}

///|
/// The motion of a captured move.
fn motion_of(
  setting : @joints.Setting,
  step : Map[String, Json],
) -> @joints.Mat raise {
  let point = (name : String) => {
    match step.get(name) {
      None => @values.vec3(0.0, 0.0, 0.0)
      Some(Array(list)) if list.length() == 3 => {
        let of = (i : Int32) => {
          match list[i] {
            Number(v, ..) => v
            String(text) => (setting.eval)(text, Length)
            _ => refuse("not a length")
          }
        }
        @values.vec3(of(0), of(1), of(2))
      }
      _ => refuse("not a point")
    }
  }
  let by = point("translate")
  if step.get("rotation") is Some(turn) {
    guard matrix(turn) is Some(turn) else {
      refuse("invalid captured move rotation")
    }
    let columns = turn.columns()
    columns[3] = [by.x, by.y, by.z, 1.0]
    return placed(columns)
  }
  let angle = match step.get("angle") {
    None => 0.0
    Some(Number(v, ..)) => v
    Some(String(text)) => (setting.eval)(text, Angle)
    _ => refuse("not an angle")
  }
  let axis = match step.get("rotate_axis") {
    Some([Number(x, ..), Number(y, ..), Number(z, ..)]) => @values.vec3(x, y, z)
    _ => @values.vec3(0.0, 0.0, 1.0)
  }
  turned(by, point("origin"), axis, angle)
}

///|
/// A number as Rust's `{}` prints it, written out in full.
fn in_full(x : Double) -> String {
  let sign = if x < 0.0 { "-" } else { "" }
  let text = x.abs().to_string()
  guard text.split_once("e") is Some((mantissa, power)) else {
    return sign + text
  }
  let power = @string.parse_int(power) catch { _ => return sign + text }
  let (whole, fraction) = mantissa.split_once(".").unwrap_or((mantissa, ""))
  let digits = "\{whole}\{fraction}"
  // Where the point goes in `digits`.
  let point = whole.length() + power
  if point <= 0 {
    "\{sign}0.\{"0".repeat(-point)}\{digits}"
  } else if point >= digits.length() {
    "\{sign}\{digits}\{"0".repeat(point - digits.length())}"
  } else {
    "\{sign}\{digits[:point]}.\{digits[point:]}"
  }
}
