// The places of each part of a design, in the order of `param_users` in
// `crates/doc/src/params.rs`.

///|
/// What is needed of a joint to say who uses a parameter: its name and what its values are.
priv struct Joint {
  name : String
  values : ReadOnlyArray[String]
}

///|
/// What the value `index` of the joint is.
fn Joint::value(self : Joint, index : Int32) -> String {
  self.values.get(index).unwrap_or("value")
}

///|
/// The values each kind of joint has (`JointKind::dofs` in `crates/doc/src/joints.rs`).
fn joint_values(kind : Node) -> ReadOnlyArray[String] raise UsesError {
  match kind.text() {
    "rigid" => []
    "revolute" => ["angle"]
    "slider" => ["distance"]
    "cylindrical" => ["angle", "distance"]
    "pin_slot" => ["angle", "slide"]
    "planar" => ["x", "y", "angle"]
    "ball" => ["yaw", "pitch", "roll"]
    "parallel" => ["x", "y", "z", "angle"]
    "perpendicular" | "angle" => ["x", "y", "z", "turn", "spin"]
    "point_on_plane" => ["x", "y", "yaw", "pitch", "roll"]
    "point_on_line" => ["slide", "yaw", "pitch", "roll"]
    "line_on_plane" => ["x", "y", "turn", "spin"]
    _ => kind.damaged("a kind of joint")
  }
}

///|
/// The joints of the assembly by id. Of several with one id the first counts.
fn joints_by_id(root : Node) -> Map[UInt64, Joint] raise UsesError {
  let out : Map[UInt64, Joint] = Map([])
  guard root.field("assembly") is Some(assembly) else { return out }
  for joint in assembly.list("joints") {
    let id = joint.need("id").id()
    if !out.contains(id) {
      out[id] = {
        name: joint.name(),
        values: joint_values(joint.need("kind")),
      }
    }
  }
  out
}

///|
/// The name of the joint a place is about, or its id when it is gone.
fn joint_name(joints : Map[UInt64, Joint], id : UInt64) -> String {
  match joints.get(id) {
    Some(joint) => joint.name
    None => id.to_string()
  }
}

///|
/// The namespaces of parameters, by path: `servo.arm`. Groups that are damaged are passed
/// over, as the original drops them when it opens a design.
fn namespaces(root : Node) -> @set.Set[String] raise UsesError {
  let out = @set.Set([])
  guard root.field("user_parameter_groups")
    is Some({ value: Object({ "groups": Array(groups), .. }), .. }) else {
    return out
  }
  let by_id : Map[Double, (String, Double?)] = Map([])
  for group in groups {
    if group
      is Object(
        {
          "id": Number(id, ..),
          "name": String(name),
          "namespace": True,
          "parent"? : parent,
          ..
        },
      ) {
      match parent {
        None | Some(Null) => by_id[id] = (name, None)
        Some(Number(parent, ..)) => by_id[id] = (name, Some(parent))
        _ => ()
      }
    }
  }
  for id, _ in by_id {
    let names = []
    let mut next = Some(id)
    // A namespace is at most eight deep.
    while next is Some(id) &&
          names.length() < 8 &&
          by_id.get(id) is Some((name, parent)) {
      names.push(name)
      next = parent
    }
    if next is None {
      names.rev_in_place()
      out.insert(names.join("."))
    }
  }
  out
}

///|
/// Whether a cell of a text parameter is built from parameters where the original looks
/// for users (`Document::builds_text` in `crates/doc/src/text_params.rs`): then the
/// namespaces it names have to be there.
fn builds_text(text : String, namespaces : @set.Set[String]) -> Bool {
  @paramtext.is_built(text) &&
  @paramtext.references(text).all(name => {
    guard name.rev_split_once(".") is Some((space, _)) else { return true }
    !longer_than_utf8(name, 64) &&
    !name.split(".").any(part => @expr.is_reserved(part.to_owned())) &&
    !namespaces.contains(name) &&
    namespaces.contains(space.to_owned())
  })
}

///|
fn configuration_places(
  root : Node,
  texts : @set.Set[String],
  namespaces : @set.Set[String],
  out : Array[Place],
) -> Unit raise UsesError {
  guard root.field("configs") is Some(configs) else { return }
  for rule in configs.list("rules") {
    rule_places(rule, out)
  }
  let rows = []
  for row in configs.list("rows") {
    rows.push((row, row.list("cells")))
  }
  for i, column in configs.list("columns") {
    // A column for a feature that is switched off, a material and so on names none.
    guard column.value is Object(_) && column.field("param") is Some(param) else {
      continue
    }
    let target = param.text()
    let key = "param:\{target}"
    param.found(Name, "configuration column \{key}", out)
    for row in rows {
      let (row, cells) = row
      guard cells.get(i) is Some(cell) else { continue }
      let reads : Reads = if !texts.contains(target) {
        NumericOverride
      } else if builds_text(cell.text(), namespaces) {
        Text
      } else if @paramtext.is_built(cell.text()) {
        UnlistedText
      } else {
        continue
      }
      cell.found(reads, "configuration `\{row.name()}` (\{key})", out)
    }
  }
}

///|
/// The deepest that conditions of a configuration rule may be in each other, and how many
/// there may be (`crates/doc/src/config_rules.rs`).
const MAX_CONDITION_DEPTH : Int32 = 8

///|
const MAX_CONDITIONS : Int32 = 64

///|
/// The places of a configuration rule: those of its condition and then its effect
/// (`ConfigRule::visit_parameters` in `crates/doc/src/config_rules.rs`).
fn rule_places(rule : Node, out : Array[Place]) -> Unit raise UsesError {
  let user = "configuration column rule `\{rule.name()}`"
  // Those still to look at, the next one last.
  let left = [(rule.need("condition"), 1)]
  let mut count = 0
  while left.pop() is Some((condition, depth)) {
    count += 1
    if depth > MAX_CONDITION_DEPTH || count > MAX_CONDITIONS {
      raise Invalid(
        "configuration rules: condition nesting or node limit exceeded",
      )
    }
    match condition.kind() {
      "all" | "any" =>
        for inner in condition.need("conditions").items().rev() {
          left.push((inner, depth + 1))
        }
      "not" => left.push((condition.need("condition"), depth + 1))
      "parameter" => {
        condition.need("parameter").found(Name, user, out)
        condition.need("expression").found(Numeric, user, out)
      }
      "always" | "suppression" => ()
      _ => raise Invalid("configuration rules: unknown condition type")
    }
  }
  let effect = rule.need("effect")
  match effect.kind() {
    "drive_parameter" => {
      effect.need("parameter").found(Name, user, out)
      effect.need("expression").found(Numeric, user, out)
    }
    "parameter_range" => {
      effect.need("parameter").found(Name, user, out)
      effect.need("minimum").found(Numeric, user, out)
      effect.need("maximum").found(Numeric, user, out)
    }
    "allow_parameter_values" => {
      effect.need("parameter").found(Name, user, out)
      for expression in effect.need("expressions").items() {
        expression.found(Numeric, user, out)
      }
    }
    "drive_suppression" => ()
    _ => raise Invalid("configuration rules: unknown effect type")
  }
}

///|
/// The size of the thread a feature cuts or taps, when it is built from parameters.
fn thread_size(feature : Node) -> Node? raise UsesError {
  let size = match feature.kind() {
    "thread" => feature.option("designation")
    "hole" => feature.option("thread")
    _ => None
  }
  guard size is Some(size) &&
    !@paramtext.references(size.text()).is_empty() &&
    !is_literal_thread_size(size.text()) else {
    return None
  }
  Some(size)
}

///|
fn thread_size_place(
  feature : Node,
  out : Array[Place],
) -> Unit raise UsesError {
  if thread_size(feature) is Some(size) {
    size.found(Text, "\{feature.name()} (Thread size)", out)
  }
}

///|
/// The values a feature that captures the position of joints gives them.
fn capture_places(
  feature : Node,
  joints : Map[UInt64, Joint],
  out : Array[Place],
) -> Unit raise UsesError {
  guard feature.kind() == "capture_position" else { return }
  for captured in feature.list("joints") {
    for i, expression in captured.list("exprs") {
      if expression.value is Null {
        continue
      }
      let id = captured.need("joint").id()
      let value = match joints.get(id) {
        Some(joint) => joint.value(i)
        None => "value"
      }
      expression.found(
        Numeric,
        "\{feature.name()} (\{joint_name(joints, id)} (\{value}))",
        out,
      )
    }
  }
}

///|
/// The expressions of the joints themselves (this and the next three:
/// `Assembly::exprs` in `crates/doc/src/joints.rs`).
fn joint_places(assembly : Node, out : Array[Place]) -> Unit raise UsesError {
  for node in assembly.list("joints") {
    let joint : Joint = {
      name: node.name(),
      values: joint_values(node.need("kind")),
    }
    let user = input => "joint \{joint.name} (\{input})"
    let given = []
    if node.field("exprs") is Some(expressions) {
      for key in ["offset_x", "offset_y", "offset", "angle"] {
        if expressions.option(key) is Some(expression) {
          expression.found(Numeric, user(key), out)
        }
      }
      for i, expression in expressions.list("values") {
        given.push(expression.value)
        if !(expression.value is Null) {
          expression.found(Numeric, user(joint.value(i)), out)
        }
      }
      for i, limits in expressions.list("limits") {
        let limits = limits.exactly(2)
        for end in [(0, "minimum"), (1, "maximum")] {
          let (at, name) = end
          if !(limits[at].value is Null) {
            limits[at].found(Numeric, user("\{joint.value(i)} \{name}"), out)
          }
        }
      }
    }
    for i, expression in node.list("base_exprs") {
      if expression.value is Null {
        continue
      }
      // The same as the value it has now is listed there already.
      let reads : Reads = if given.get(i) == Some(expression.value) {
        UnlistedNumeric
      } else {
        Numeric
      }
      expression.found(reads, user("\{joint.value(i)} (before capture)"), out)
    }
  }
}

///|
/// The items of a list that has to have `count` of them.
fn Node::exactly(self : Node, count : Int32) -> Array[Node] raise UsesError {
  let items = self.items()
  if items.length() != count {
    self.damaged("a list of \{count}")
  }
  items
}

///|
fn link_places(
  assembly : Node,
  joints : Map[UInt64, Joint],
  out : Array[Place],
) -> Unit raise UsesError {
  for link in assembly.list("links") {
    // A link is named by the joint it drives.
    let user = input => {
      "joint \{joint_name(joints, link.need("b").id())} (\{input})"
    }
    if link.option("offset_expr") is Some(offset) {
      offset.found(Numeric, user("link offset"), out)
    }
    guard link.option("coupling") is Some(coupling) else { continue }
    let sizes = match coupling.kind() {
      "gear" => [coupling.need("ra"), coupling.need("rb")]
      "rack_pinion" => [coupling.need("radius")]
      "screw" => [coupling.need("pitch")]
      "cam" =>
        match coupling.field("follower") {
          Some(follower) if follower.kind() == "roller" =>
            [follower.need("radius")]
          _ => []
        }
      _ => coupling.damaged("a kind of coupling")
    }
    for size in sizes {
      match size.value {
        String(_) => size.found(Numeric, user("coupling"), out)
        // A length, or a circle it is measured on.
        Number(_) | Object(_) => ()
        _ => size.damaged("a size")
      }
    }
  }
}

///|
fn trace_places(
  assembly : Node,
  joints : Map[UInt64, Joint],
  out : Array[Place],
) -> Unit raise UsesError {
  for trace in assembly.list("traces") {
    let motion = trace.need("motion")
    guard motion.kind() == "joint" else { continue }
    for end in ["from", "to"] {
      if motion.field(end) is Some({ value: String(_), .. } as value) {
        let joint = joint_name(joints, motion.need("joint").id())
        let sketch = trace.need("sketch").id()
        value.found(Numeric, "joint \{joint} (trace \{sketch} \{end})", out)
      }
    }
  }
}

///|
/// The values that motion studies give joints at their steps.
fn study_step_places(
  assembly : Node,
  joints : Map[UInt64, Joint],
  out : Array[Place],
) -> Unit raise UsesError {
  for study in assembly.list("studies") {
    for key in study.list("keys") {
      let expressions = key.list("exprs")
      if expressions.is_empty() {
        continue
      }
      let points = key.list("points")
      for i, expression in expressions {
        if expression.value is Null {
          continue
        }
        let study = "motion study \{study.name()}"
        // An expression past the last point belongs to no step.
        let (reads, input) : (Reads, String) = match points.get(i) {
          Some(point) =>
            (
              Numeric,
              "\{study} step \{number_text(point.exactly(2)[0].number())}",
            )
          None => (UnlistedNumeric, study)
        }
        let joint = joint_name(joints, key.need("joint").id())
        expression.found(reads, "joint \{joint} (\{input})", out)
      }
    }
  }
}

///|
/// The formulas motion studies move joints by between their steps
/// (`Assembly::study_curve_exprs` in `crates/doc/src/joints.rs`).
fn curve_places(
  assembly : Node,
  joints : Map[UInt64, Joint],
  out : Array[Place],
) -> Unit raise UsesError {
  for study in assembly.list("studies") {
    for key in study.list("keys") {
      for curve in key.list("curves") {
        if curve.value is Null {
          continue
        }
        let joint = joint_name(joints, key.need("joint").id())
        curve.found(
          Curve,
          "joint \{joint} (motion study \{study.name()} curve)",
          out,
        )
      }
    }
  }
}

///|
/// The parameters that motion studies change, and what to.
fn study_parameter_places(
  assembly : Node,
  texts : @set.Set[String],
  out : Array[Place],
) -> Unit raise UsesError {
  for study in assembly.list("studies") {
    for change in study.list("params") {
      let name = change.name()
      let user = "configuration column motion study `\{study.name()}` param `\{name}`"
      change.need("name").found(Name, user, out)
      let value = change.need("value")
      let reads : Reads = if !texts.contains(name) {
        NumericOverride
      } else if @paramtext.is_built(value.text()) {
        TextOverride
      } else {
        TypedOverride
      }
      value.found(reads, user, out)
    }
  }
}

///|
/// The text `key` of an object's metadata. What is not a text, or is empty, counts as not
/// there (`Metadata::text` in `crates/doc/src/metadata.rs`).
fn metadata_text(owner : Node, key : String) -> Node? raise UsesError {
  guard owner.field("metadata") is Some(metadata) &&
    metadata.field(key) is Some({ value: String(text), .. } as node) &&
    !text.is_empty() else {
    return None
  }
  Some(node)
}

///|
/// The quantities of components in bills of materials, and the part numbers.
fn metadata_places(root : Node, out : Array[Place]) -> Unit raise UsesError {
  let components = root.list("components")
  for component in components {
    if metadata_text(component, "bom_quantity") is Some(quantity) {
      quantity.found(Numeric, "component \{component.name()} (quantity)", out)
    }
  }
  if metadata_text(root, "part_number_expression") is Some(number) {
    number.found(Text, "the design's part number", out)
  }
  for component in components {
    if metadata_text(component, "part_number_expression") is Some(number) {
      number.found(Text, "component \{component.name()} (part number)", out)
    }
  }
}

///|
/// The occurrences that are moved by expressions (`ExpressedMove::exprs` in
/// `crates/doc/src/assembly.rs`).
fn move_places(root : Node, out : Array[Place]) -> Unit raise UsesError {
  for occurrence in root.list("occurrences") {
    for move_ in occurrence.list("expressed_moves") {
      for what in ["translate", "origin"] {
        guard move_.field(what) is Some(point) else { continue }
        for i, expression in point.exactly(3) {
          if !(expression.value is Null) {
            expression.found(
              Numeric,
              "occurrence \{occurrence.name()} (\{what} \{["x", "y", "z"][i]})",
              out,
            )
          }
        }
      }
    }
  }
}

///|
/// The fields of a sheet metal rule that are expressions, in order (`SheetRule::fields` in
/// `crates/doc/src/sheet.rs`).
let sheet_fields : ReadOnlyArray[String] = [
  "thickness", "k_factor", "bend_radius", "relief_width", "relief_depth", "corner_relief",
  "hem_gap", "gap", "unfold_value",
]

///|
/// Those of a plastic rule (`PlasticRule::fields` in `crates/doc/src/plastic.rs`).
let plastic_fields : ReadOnlyArray[String] = [
  "thickness", "nominal_radius", "clearance", "knife_edge", "reveal_height", "thickness_variation",
  "draft", "max_thickness", "min_thickness", "min_draft",
]

///|
fn sheet_places(root : Node, out : Array[Place]) -> Unit raise UsesError {
  field_places(root, "sheet", "sheet metal", sheet_fields, out)
}

///|
fn plastic_places(root : Node, out : Array[Place]) -> Unit raise UsesError {
  field_places(root, "plastic", "plastic", plastic_fields, out)
}

///|
fn field_places(
  root : Node,
  key : String,
  kind : String,
  fields : ReadOnlyArray[String],
  out : Array[Place],
) -> Unit raise UsesError {
  guard root.field(key) is Some(settings) else { return }
  for rule in settings.list("rules") {
    for field in fields {
      if rule.field(field) is Some(expression) {
        expression.found(
          RuleField(field),
          "\{kind} rule \{rule.name()} (\{field})",
          out,
        )
      }
    }
  }
}

///|
/// The planes canvases lie on, and those that occurrences are mirrored in.
fn plane_places(root : Node, out : Array[Place]) -> Unit raise UsesError {
  for canvas in root.list("canvases") {
    if canvas.field("plane") is Some(plane) {
      walk_plane(plane, "canvas \{canvas.name()}", out)
    }
  }
  guard root.field("assembly") is Some(assembly) else { return }
  let mirrors = assembly.list("mirrors")
  if mirrors.is_empty() {
    return
  }
  let names : Map[UInt64, String] = Map([])
  for occurrence in root.list("occurrences") {
    let id = occurrence.need("id").id()
    if !names.contains(id) {
      names[id] = occurrence.name()
    }
  }
  for mirror in mirrors {
    let id = mirror.need("occurrence").id()
    let name = names.get(id).unwrap_or(id.to_string())
    walk_plane(mirror.need("plane"), "mirror plane of \{name}", out)
  }
}

///|
/// The deepest that planes made from other planes are looked into.
const MAX_PLANES : Int32 = 64

///|
/// The expressions of a plane and of the planes it is made from (`walk_exprs` of
/// `PlaneRef` in `crates/doc/src/walk.rs`).
fn walk_plane(
  plane : Node,
  owner : String,
  out : Array[Place],
) -> Unit raise UsesError {
  let user = label => "\{owner} (\{label})"
  let mut plane = plane
  for _ in 0..<MAX_PLANES {
    match plane.kind() {
      "offset" => {
        plane.need("distance").found(Numeric, user("Offset"), out)
        plane = plane.need("base")
      }
      "at_angle" => {
        plane.need("angle").found(Numeric, user("Angle"), out)
        point_places(
          plane.need("axis_origin"),
          ["Axis X", "Axis Y", "Axis Z"],
          user,
          out,
        )
        plane = plane.need("base")
      }
      "flipped" | "through_point" => plane = plane.need("base")
      "along_path" => {
        plane.need("t").found(Numeric, user("Distance (0 to 1)"), out)
        return
      }
      "tangent" => {
        if plane.option("angle") is Some(angle) {
          angle.found(Numeric, user("Angle"), out)
        }
        return
      }
      "placed" => {
        point_places(plane.need("origin"), ["X", "Y", "Z"], user, out)
        return
      }
      _ => return
    }
  }
}

///|
/// The coordinates of a point that are expressions, not numbers.
fn point_places(
  point : Node,
  labels : ReadOnlyArray[String],
  user : (String) -> String,
  out : Array[Place],
) -> Unit raise UsesError {
  for i, coordinate in point.exactly(3) {
    if !(coordinate.value is Number(_)) {
      coordinate.found(Numeric, user(labels[i]), out)
    }
  }
}
