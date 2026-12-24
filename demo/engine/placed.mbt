// Steps on bodies that a component places, and steps in designs that are not in millimetres:
// what SolidCraft's commands do to the places and the lengths they are given before they save
// them (`frames.rs` and `in_design_units` of its engine).

///|
/// From the design into the frame of one placed body.
priv struct Inward {
  /// Row by row: three factors and what is added.
  rows : Array[Array[Double]]
}

///|
/// Whether two placements turn alike, and with `columns` 4 are at one place too.
fn same_place(
  a : @build.Placement,
  b : @build.Placement,
  columns : Int32,
) -> Bool {
  for c in 0..<columns {
    for r in 0..<3 {
      let (x, y) = (a.columns[c][r], b.columns[c][r])
      if (x - y).abs() > 1.0e-12 * (1.0 + x.abs()) {
        return false
      }
    }
  }
  true
}

///|
/// `None` for a body that is where its component has it.
fn Inward::of(b : @build.Shown) -> Inward? raise Unfit {
  let m = b.place.columns
  if same_place(b.place, @build.Placement::identity(), 4) {
    return None
  }
  let axis = (c : Int32) => {
    ({ x: m[c][0], y: m[c][1], z: m[c][2], } : @values.Vec3)
  }
  let (x, y, z) = (axis(0), axis(1), axis(2))
  let det = dot(x, cross(y, z))
  guard det.abs() > 1.0e-14 else {
    raise Unfit("\{b.title} is placed in a way that can't be undone.")
  }
  let back = [cross(y, z), cross(z, x), cross(x, y)].map(row => {
    row.scale(1.0 / det)
  })
  Some({ rows: back.map(row => [row.x, row.y, row.z, -dot(row, axis(3))]), })
}

///|
fn Inward::apply(
  self : Inward,
  v : @values.Vec3,
  moved : Double,
) -> @values.Vec3 {
  let at = (r : Int32) => {
    let row = self.rows[r]
    // The plus takes the minus of a zero away.
    row[0] * v.x + row[1] * v.y + row[2] * v.z + row[3] * moved + 0.0
  }
  { x: at(0), y: at(1), z: at(2), }
}

///|
/// A saved point, or with `moved` 0 a direction. What is no triple of numbers stays.
fn Inward::json(self : Inward, value : Json, moved : Double) -> Json {
  match vec(Some(value)) {
    Some(v) => point(self.apply(v, moved))
    None => value
  }
}

///|
/// A saved plane: one of the design's three becomes one given by its place, since the
/// component of the body has three of its own.
fn Inward::plane(self : Inward, value : Json) -> Json {
  match value {
    Object({ "type": String("origin"), "name": String(name), .. }) => {
      guard @values.Plane::named(name) is Some(plane) else { return value }
      {
        "type": "custom",
        "plane": {
          "origin": point(self.apply(plane.origin, 1.0)),
          "x_dir": point(self.apply(plane.x, 0.0)),
          "y_dir": point(self.apply(plane.y, 0.0)),
        },
      }
    }
    Object({ "type": String("custom"), "plane": Object(plane), .. }) => {
      let plane = plane.copy()
      for part in [("origin", 1.0), ("x_dir", 0.0), ("y_dir", 0.0)] {
        if plane.get(part.0) is Some(v) {
          plane[part.0] = self.json(v, part.1)
        }
      }
      { "type": "custom", "plane": Json::object(plane) }
    }
    Object({ "type": String("offset"), "base": base, .. } as offset) => {
      let offset = offset.copy()
      offset["base"] = self.plane(base)
      Json::object(offset)
    }
    _ => value
  }
}

///|
/// How far to move, as typed: numbers turn into numbers, and an expression keeps the
/// parameters it reads (`map_vector_expr`).
fn Inward::travel(self : Inward, by : ArrayView[String]) -> Json {
  let number = (text : String) => {
    if @expr.is_bare_number(text) {
      Some(@expr.eval_with(text, _ => raise @expr.ExprError("")).v) catch {
        _ => None
      }
    } else {
      None
    }
  }
  if by.map(number) is [Some(x), Some(y), Some(z)] {
    let v = self.apply({ x, y, z, }, 0.0)
    return [
      Json::string("\{v.x}"),
      Json::string("\{v.y}"),
      Json::string("\{v.z}"),
    ]
  }
  let out = []
  for row in self.rows {
    let terms = []
    let mut constant = 0.0
    for i, text in by {
      let c = row[i]
      if c.abs() < 1.0e-12 {
        continue
      }
      match number(text) {
        Some(v) => constant += c * v
        None =>
          terms.push(
            if (c - 1.0).abs() < 1.0e-12 {
              "(\{text})"
            } else {
              "\{c} * (\{text})"
            },
          )
      }
    }
    if constant.abs() < 1.0e-12 {
      constant = 0.0
    }
    out.push(
      Json::string(
        if terms.is_empty() {
          "\{constant} mm"
        } else if constant == 0.0 {
          terms.join(" + ")
        } else {
          "\{terms.join(" + ")} \{if constant < 0.0 { "-" } else { "+" }} \{constant.abs()} mm"
        },
      ),
    )
  }
  Json::array(out)
}

///|
/// The body whose frame a step keeps its places in: the first one picked.
fn first_picked(s : Session, asked : Map[String, Json]) -> @build.Shown? {
  let key = match asked {
    { "face": Object({ "body": String(key), .. }), .. } => key
    { "edges": Array([Object({ "body": String(key), .. }), ..]), .. } => key
    { "spots": Array([Object({ "body": String(key), .. }), ..]), .. } => key
    { "bodies": Array([String(key), ..]), .. } => key
    _ => return None
  }
  s.shown.iter().find_first(b => b.key == key)
}

///|
/// Take the places of a new step on a placed body from the design into that body's frame,
/// and say which placements and bodies it is for, as SolidCraft's commands do.
fn placed_step(
  s : Session,
  kind : String,
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> Unit raise Unfit {
  let picked = first_picked(s, asked)
  if kind is ("mirror" | "pattern") {
    copies_from(s, asked, fields)
  }
  if kind == "hole" && picked is Some(b) && b.component != 0 {
    fields["participants"] = [Json::string(b.name)]
  } else if fields.get("operation") is Some(String("cut" | "intersect")) &&
    !(kind
    is ("box" | "cylinder" | "cone" | "sphere" | "torus" | "coil" | "combine")) &&
    !s.shown.is_empty() &&
    s.shown.all(b => b.component != 0) {
    // The design has no body of its own: the step takes part in those of its components.
    fields["participants"] = ["*"]
  }
  if kind == "emboss" &&
    picked is Some(b) &&
    !b.path.is_empty() &&
    fields.get("face") is Some(Object(face)) {
    face["path"] = Json::array(b.path.map(id => Json::number(id.to_double())))
  }
  guard picked is Some(b) && Inward::of(b) is Some(inward) else { return }
  let points = name => {
    if fields.get(name) is Some(Array(all)) {
      fields[name] = Json::array(all.map(p => inward.json(p, 1.0)))
    }
  }
  let point = name => {
    if fields.get(name) is Some(at) {
      fields[name] = inward.json(at, 1.0)
    }
  }
  let way = name => {
    if fields.get(name) is Some(v) {
      fields[name] = inward.json(v, 0.0)
    }
  }
  let plane = name => {
    if fields.get(name) is Some(p) {
      fields[name] = inward.plane(p)
    }
  }
  match kind {
    "fillet" | "chamfer" | "sheet_flange" | "sheet_hem" => points("edges")
    "vertex_chamfer" => points("vertices")
    "shell" | "offset_face" | "delete_face" => points("faces")
    "draft" => {
      points("faces")
      plane("neutral")
      way("pull")
    }
    "replace_face" => {
      points("faces")
      plane("target")
    }
    "dome" | "thread" | "lip" | "sheet_convert" => point("face")
    "hole" => {
      point("position")
      way("direction")
    }
    "split" => plane("plane")
    "scale" => point("origin")
    "align" => {
      point("from")
      point("to")
      way("from_normal")
      way("to_normal")
      plane("to_plane")
    }
    "move" => {
      let turns = !(fields.get("angle") is Some(String("" | "0" | "0 deg")))
      // One step has one frame: bodies that stand another way need a step of their own.
      if asked.get("bodies") is Some(Array(keys)) {
        for other in s.shown {
          if keys.contains(Json::string(other.key)) &&
            !same_place(other.place, b.place, if turns { 4 } else { 3 }) {
            raise Unfit(
              "\{b.title} and \{other.title} are placed differently. Move them one at a time.",
            )
          }
        }
      }
      if fields.get("translate")
        is Some(Array([String(x), String(y), String(z)])) {
        fields["translate"] = inward.travel([x, y, z])
      }
      way("rotate_axis")
      fields["origin"] = inward.json([0, 0, 0], 1.0)
    }
    _ => ()
  }
}

///|
/// The placement each body to be copied was picked at, once components are placed.
fn copies_from(
  s : Session,
  asked : Map[String, Json],
  fields : Map[String, Json],
) -> Unit {
  guard asked.get("bodies") is Some(Array(keys)) else { return }
  let picked = keys.filter_map(key => {
    s.shown.iter().find_first(b => Json::string(b.key) == key)
  })
  let still = @build.Placement::identity()
  let seen : Map[(UInt64, String), Bool] = Map([])
  let mut placed = false
  for b in s.shown {
    if b.place != still || seen.contains((b.component, b.name)) {
      placed = true
    }
    seen[(b.component, b.name)] = true
  }
  if placed || picked.any(b => b.component != 0) {
    fields["placements"] = Json::array(
      picked.map(b => {
        Json::array(b.path.map(id => Json::number(id.to_double())))
      }),
    )
  }
}

///|
/// The length unit of the design: a new parameter without one gets it.
fn units_of(design : @design.Design) -> String {
  let name = "unit_of_this_design"
  try {
    let probe = design.copy()
    probe.set_parameter(name, "1 mm") |> ignore
    match probe.parameters().iter().find_first(p => p.name == name) {
      Some(p) => @expr.length_unit_or_mm(p.unit)
      None => "mm"
    }
  } catch {
    _ => "mm"
  }
}

///|
/// Its millimetres.
fn unit_size(s : Session) -> Double {
  match @expr.unit_info(s.units) {
    Some((_, scale)) => scale
    None => 1.0
  }
}

///|
/// What the design's parameters are, as an expression reads them.
fn read_parameter(
  s : Session,
  name : String,
) -> @expr.Value raise @expr.ExprError {
  let all = s.model.design.parameters() catch { _ => [] }
  guard all.iter().find_first(p => p.name == name)
    is Some({ value: Some(value), unit, .. }) else {
    raise @expr.ExprError("unknown parameter `\{name}`")
  }
  match unit {
    "" => @expr.Value::num(value)
    "deg" | "rad" => @expr.Value::angle(value)
    _ => @expr.Value::length(value)
  }
}

///|
/// A length as typed, with the design's unit written out where it has none: a number stored
/// alone is millimetres (`with_design_unit`, and `expression` of SolidCraft's dialogs).
fn in_units(s : Session, text : String) -> String {
  if s.units == "mm" {
    return text
  }
  if @expr.definition(text) is Some((name, right)) && right.trim() != "" {
    return "\{name} = \{in_units(s, right)}"
  }
  if @expr.is_bare_number(text) {
    return "\{text.trim()} \{s.units}"
  }
  let plain = try {
    @expr.eval_with(text, name => read_parameter(s, name)).to_kind(Unitless)
    |> ignore
    true
  } catch {
    _ => false
  }
  if plain {
    "(\{text.trim()}) * 1 \{s.units}"
  } else {
    text
  }
}

///|
/// The lengths typed into a new step, each with its unit.
fn step_in_units(s : Session, feature : @design.NewFeature) -> Unit {
  if s.units == "mm" {
    return
  }
  let whole = feature.fields.copy()
  whole["type"] = Json::string(feature.kind)
  let inputs = @inputs.inputs(Json::object(whole)) catch { _ => return }
  for input in inputs {
    guard input.kind is Length && input.path is [Key(first), .. rest] else {
      continue
    }
    if feature.fields.get(first) is Some(value) {
      feature.fields[first] = rewritten(s, value, rest)
    }
  }
}

///|
fn rewritten(s : Session, value : Json, path : ArrayView[@inputs.Step]) -> Json {
  match (path, value) {
    ([], String(text)) => Json::string(in_units(s, text))
    ([Key(name), .. rest], Object(fields)) if fields.get(name) is Some(inner) => {
      let fields = fields.copy()
      fields[name] = rewritten(s, inner, rest)
      Json::object(fields)
    }
    ([At(i), .. rest], Array(all)) if all.get(i) is Some(inner) => {
      let all = all.copy()
      all[i] = rewritten(s, inner, rest)
      Json::array(all)
    }
    _ => value
  }
}
