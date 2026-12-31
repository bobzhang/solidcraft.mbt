// The demo's engine: one open design, and what the page asks of it. A function that can
// fail gives its reason as text, "" when it worked.

///|
priv struct Session {
  mut model : @build.Model
  name : String
  /// The unit of its lengths, such as `mm` or `in`.
  /// The design from before each change, and after those undone.
  undo : Array[Past]
  redo : Array[Past]
  /// Why the joints could not put the parts in place after the last change, or "".
  mut unsettled : String
  /// The bodies the page was last told of, by the index it has for them.
  mut shown : Array[@build.Shown]
  /// The looks of those that have none but their material's.
  mut made_looks : Map[String, ((Int32, Int32, Int32), Double)]
  /// Measures by body and revision, so a body is measured once.
  mut measured : Map[(String, Int32), String]
  /// The design as it is, while a feature is only being tried.
  mut tried : @design.Design?
  /// The component that is worked on, and where.
  mut active : @components.Active
  /// The design when it last had the values of a row of its configurations, or was opened.
  mut configured : @design.Design?
}

///|
/// A design that undo or redo brings back, with why its joints were not solved and a number of
/// its own.
priv struct Past {
  design : @design.Design
  unsettled : String
  number : Int32
}

///|
let pasts : Ref[Int32] = Ref(0)

///|
fn Past::new(design : @design.Design, unsettled : String) -> Past {
  pasts.val += 1
  { design, unsettled, number: pasts.val, }
}

///|
let session : Ref[Session?] = Ref(None)

///|
/// How many changes can be undone.
const MOST_UNDO : Int32 = 100

///|
/// The colour of a body without an appearance, SolidCraft's in its dark theme.
let plain : (Int32, Int32, Int32) = (152, 156, 162)

///|
fn reason(error : Error) -> String {
  match error {
    @design.Invalid(why) => sentence(why)
    @sketch.Invalid(why) => sentence(why)
    @sketch.Unknown(what) => "There is no \{what} in the sketch."
    @sketch.WrongKind(_, why) => sentence(why)
    @sketch.Duplicate(what) => "\{what} is there twice."
    @sketch.TooLarge => "The sketch is too large."
    @sketchedit.Refused(why) => sentence(why)
    @timeline.Refused(why) => sentence(why)
    @inspect.Refused(why) => sentence(why)
    @viewfile.Refused(why) => sentence(why)
    @build.TemplateError(why) => sentence(why)
    @build.ProfileError(why) => sentence(why)
    @forms.FormError(why) =>
      sentence(why.strip_prefix("subdivision: ").unwrap_or(why).to_owned())
    e => sentence(e.to_string())
  }
}

///|
/// A message as the page shows it: a sentence, without the commands of SolidCraft's own
/// command line that some of them go on to name.
fn sentence(text : String) -> String {
  let text = match text.find(" (after sketch.edit") {
    Some(at) => text[:at].to_owned()
    None => text
  }
  // SolidCraft leaves this out too where it shows a reason.
  let text = match text.strip_prefix("the operation failed: ") {
    Some(rest) => rest.to_owned()
    None => text
  }
  // What isn't covered is named without the end of its sentence.
  if text.strip_suffix(",") is Some(what) {
    return "This port can't do that yet: \{what}."
  }
  match text.get_char(0) {
    Some(c) if c.is_ascii_lowercase() => "\{c.to_ascii_uppercase()}\{text[1:]}"
    Some(_) => text
    None => "It did not work."
  }
}

///|
/// Open the design whose file is the first `length` bytes of the memory.
#export_name("open")
pub fn open(length : Int32, name : String) -> String {
  let model = @build.Model::open(received(length)) catch {
    e => return reason(e)
  }
  assembling.val = None
  sculpt.val = None
  session.val = Some({
    model,
    name,
    undo: [],
    redo: [],
    unsettled: "",
    shown: [],
    made_looks: Map([]),
    measured: Map([]),
    tried: None,
    active: @components.Active::design(),
    configured: if model.design.has_configurations() {
      Some(model.design.copy()) catch {
        _ => None
      }
    } else {
      None
    },
  })
  ""
}

///|
/// What the lengths of the design are given in.
fn Session::units(self : Session) -> String {
  self.model.design.units() catch {
    _ => "mm"
  }
}

///|
/// How many features the design is now after: all, unless its file has the history rolled back.
fn present(s : Session) -> Int32 {
  let all = s.model.features().length()
  match (s.model.design.rolled_to() catch { _ => None }) {
    Some(n) => n
    None => all
  }
}

///|
/// Change the design with `change` and build what that touches. A change that fails
/// leaves the design as it was. Its joints are solved again, unless the change does that itself.
/// `shapes` is false for what may change steps in Assemble Mode, such as a parameter.
fn changed(
  change : (Session) -> Unit raise,
  solve~ : Bool = true,
  shapes~ : Bool = true,
) -> String {
  guard session.val is Some(s) else { return "No design is open." }
  let before = s.model.design.copy() catch { e => return reason(e) }
  let unsettled = s.unsettled
  let mut assembles = true
  try {
    change(s)
    if shapes {
      assembles = may_assemble(before, s.model.design)
    }
    s.model.update()
    record_numbers(s)
    if solve {
      settle_joints(s)
    }
  } catch {
    e => {
      let why = reason(e)
      s.unsettled = unsettled
      try {
        s.model.design.restore(before)
        s.model.update()
      } catch {
        _ => ()
      }
      return why
    }
  }
  if !assembles {
    finish_assembling(s)
  }
  if s.undo.length() >= MOST_UNDO {
    s.undo.remove(0) |> ignore
    assembling.val = assembling.val.map(m => { ..m, from: m.from - 1, })
  }
  s.undo.push(Past::new(before, unsettled))
  s.redo.clear()
  s.model.set_marker(present(s))
  ""
}

///|
/// Put the parts where the joints hold them after a change, where the history stands. Where
/// that can't be worked out they stay put, and `unsettled` says why.
fn settle_joints(s : Session) -> Unit {
  s.model.set_marker(present(s))
  s.unsettled = try s.model.solve_joints() |> ignore catch {
    e => reason(unjointed(e))
  } noraise {
    _ => ""
  }
}

///|
/// Give a parameter another expression.
#export_name("set")
pub fn set(name : String, expression : String) -> String {
  changed(shapes=false, s => {
    s.model.design.set_parameter(name, expression) |> ignore
  })
}

///|
/// Give several parameters other expressions, as one change; `text` is a JSON object.
#export_name("set_all")
pub fn set_all(text : String) -> String {
  changed(shapes=false, s => {
    guard @json.parse(text) is Object(all) else {
      raise Unfit("These are not parameters.")
    }
    for name, expression in all {
      guard expression is String(expression) else { continue }
      s.model.design.set_parameter(name, expression) |> ignore
    }
  })
}

///|
/// Do something with a parameter of the user: `text` is a JSON object with `act`, its `name` and
/// what the act needs.
#export_name("param")
pub fn param(text : String) -> String {
  changed(shapes=false, s => {
    let design = s.model.design
    match @json.parse(text) {
      {
        "act": "add",
        "name": String(name),
        "expression": String(expression),
        "unit": String(unit),
        "comment": String(comment),
        ..
      } => {
        if design.parameters().any(p => p.name == name) {
          raise Unfit("There is a parameter \{name} already.")
        }
        design.set_parameter(name, expression, unit~, comment~) |> ignore
      }
      {
        "act": "edit",
        "name": String(name),
        "to": String(to),
        "comment": String(comment),
        ..
      } => {
        if design.parameters().any(p => p.name == name && p.comment != comment) {
          design.set_comment(name, comment)
        }
        if to != name {
          design.rename_parameter(name, to) |> ignore
        }
      }
      { "act": "favorite", "name": String(name), "on": on, .. } =>
        design.set_favorite(name, on is True)
      { "act": "delete", "name": String(name), .. } =>
        design.remove_parameter(name)
      { "act": "import", "text": String(list), .. } =>
        design.import_parameters(list) |> ignore
      {
        "act": "move",
        "name": String(name),
        "target": String(target),
        "after": after,
        ..
      } => {
        let root = design.root()
        move_parameter(root, name, target, after is True)
        design.take_root(root)
      }
      Object({ "act": "group", .. } as asked) => {
        let root = design.root()
        change_parameter_groups(root, asked)
        design.take_root(root)
      }
      _ => raise Unfit("The parameter can't be changed like that.")
    }
  })
}

///|
/// Where the parameter `name` is used, as a JSON array.
#export_name("param_users")
pub fn param_users(name : String) -> String {
  guard session.val is Some(s) else { return "[]" }
  let users = s.model.design.parameter_users(name) catch { _ => [] }
  Json::array(users.map(u => Json::string(u))).stringify()
}

///|
/// The parameters of the user as CSV, as SolidCraft exports them; empty when they can't be told.
#export_name("params_csv")
pub fn params_csv() -> String {
  guard session.val is Some(s) else { return "" }
  s.model.design.parameters_csv() catch {
    _ => ""
  }
}

///|
/// Delete a step of the history, by its index, and what is made from it when it is a
/// sketch; with a pattern of components the copies it made.
#export_name("delete_step")
pub fn delete_step(index : Int32) -> String {
  changed(s => {
    let step = step_at(s, index)
    if @components.delete_pattern(s.model, step) is None {
      // The bodies that stay keep the names they have.
      let leaving = s.model.design.copy().delete_feature(step)
      s.model.keep_names(leaving~) |> ignore
      s.model.design.delete_feature(step) |> ignore
    }
  })
}

///|
/// Leave a step out of the model, or take it back in.
#export_name("suppress")
pub fn suppress(index : Int32, suppressed : Bool) -> String {
  changed(s => {
    let step = step_at(s, index)
    if suppressed {
      s.model.keep_names(leaving=[step]) |> ignore
    }
    s.model.design.suppress_feature(step, suppressed)
  })
}

///|
/// Give a step another name.
#export_name("rename")
pub fn rename(index : Int32, name : String) -> String {
  changed(s => s.model.design.rename_feature(step_at(s, index), name))
}

///|
/// Give a body a colour, `r`, `g` and `b` from 0 to 255, and an opacity; a negative `r` takes
/// its own look away.
#export_name("paint")
pub fn paint(
  body : String,
  r : Int32,
  g : Int32,
  b : Int32,
  opacity : Double,
) -> String {
  changed(s => {
    let color = if r < 0 { None } else { Some((r, g, b)) }
    s.model.design.set_body_look(own_name(s, body), color, opacity~)
  })
}

///|
/// The name of the body that a listed name shows: `Plate (Plate:2)` is a second place of `Plate`.
fn own_name(s : Session, name : String) -> String raise Unfit {
  if s.shown.iter().find_first(b => b.title == name) is Some(b) {
    return b.name
  }
  guard s.shown.iter().any(b => b.name == name) else {
    raise Unfit("The body is not there any more.")
  }
  name
}

///|
fn step_at(s : Session, index : Int32) -> UInt64 raise Unfit {
  match s.model.features().get(index) {
    Some(f) => f.id
    None => raise Unfit("The step is not there any more.")
  }
}

///|
fn swap(from : (Session) -> Array[Past], to : (Session) -> Array[Past]) -> Unit {
  guard session.val is Some(s) && from(s).pop() is Some(kept) else { return }
  try {
    let now = s.model.design.copy()
    s.model.design.restore(kept.design)
    s.model.update()
    to(s).push(Past::new(now, s.unsettled))
    s.unsettled = kept.unsettled
    s.model.set_marker(present(s))
  } catch {
    _ => ()
  }
}

///|
#export_name("undo")
pub fn undo() -> Unit {
  swap(s => s.undo, s => s.redo)
}

///|
#export_name("redo")
pub fn redo() -> Unit {
  swap(s => s.redo, s => s.undo)
}

///|
/// The last `most` changes that can be undone, the oldest first: the number of the design from
/// before each, and why its joints were not solved.
#export_name("undo_list")
pub fn undo_list(most : Int32) -> String {
  guard session.val is Some(s) else { return "[]" }
  let from = (s.undo.length() - most).max(0)
  Json::array(
    s.undo[from:]
    .iter()
    .map(p => Json::array([whole(p.number), Json::string(p.unsettled)]))
    .to_array(),
  ).stringify()
}

///|
/// Write the file of the design with this number in the list of `undo_list` to the memory: its
/// length, or -1.
#export_name("undo_file")
pub fn undo_file(number : Int32) -> Int32 {
  guard session.val is Some(s) &&
    s.undo.iter().find_first(p => p.number == number) is Some(past) else {
    return -1
  }
  let bytes = past.design.copy().save() catch { _ => return -1 }
  guard reserve(bytes.length()) else { return -1 }
  for i, byte in bytes {
    store_byte(i, byte)
  }
  bytes.length()
}

///|
/// Make the design whose file is in the memory the one that the next undo brings back.
#export_name("undo_add")
pub fn undo_add(length : Int32, unsettled : String) -> String {
  guard session.val is Some(s) else { return "No design is open." }
  let design = @design.Design::open(received(length)) catch {
    e => return reason(e)
  }
  s.undo.push(Past::new(design, unsettled))
  ""
}

///|
/// Make the design what it was in the file in the memory, one it had itself before, as a change
/// that can be undone.
#export_name("go_back_to")
pub fn go_back_to(length : Int32) -> String {
  let bytes = received(length)
  changed(s => s.model.design.restore(@design.Design::open(bytes)))
}

///|
/// Show the bodies as they are after the first `n` features.
#export_name("marker")
pub fn marker(n : Int32) -> Unit {
  if session.val is Some(s) {
    let n = n.clamp(min=0, max=s.model.features().length())
    // The history of a design that was saved rolled back is where its file says.
    if (s.model.design.rolled_to() catch { _ => None }) is Some(at) && at != n {
      try {
        s.model.design.roll_to(n)
        s.model.update()
      } catch {
        _ => ()
      }
    }
    s.model.set_marker(n)
  }
}

///|
/// Put the design's file in the memory; its length, or -1.
#export_name("save")
pub fn save() -> Int32 {
  guard session.val is Some(s) else { return -1 }
  let bytes = s.model.save() catch { _ => return -1 }
  guard reserve(bytes.length()) else { return -1 }
  for i, byte in bytes {
    store_byte(i, byte)
  }
  bytes.length()
}

///|
fn text(value : String?) -> Json {
  match value {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
fn number(value : Double?) -> Json {
  match value {
    Some(x) if !x.is_nan() && !x.is_inf() => Json::number(x)
    _ => Json::null()
  }
}

///|
fn whole(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
/// The design as JSON, for the page.
#export_name("state")
pub fn state() -> String {
  guard session.val is Some(s) else { return "null" }
  let model = s.model
  s.shown = model.bodies()
  s.made_looks = material_looks(s)
  if s.active.component != 0 {
    s.active = @components.still(model, s.active) catch {
      _ => @components.Active::design()
    }
  }
  let places : Map[Int32, Int32] = Map([])
  for b in s.shown {
    places[b.own_revision] = places.get(b.own_revision).unwrap_or(0) + 1
  }
  let (lineless, off, marks) = (edgeless(s), turned_off(s), print_marks(s))
  let bodies = s.shown.map(b => {
    let (color, opacity) = shown_look(s, b)
    let (r, g, blue) = color.unwrap_or(plain)
    let out : Map[String, Json] = {
      "key": Json::string(b.key),
      "revision": whole(b.revision),
      "own": whole(b.own_revision),
      "name": Json::string(b.title),
      "component": Json::number(b.component.to_double()),
      "shown": Json::boolean(b.visible),
      "color": Json::array([whole(r), whole(g), whole(blue)]),
      "opacity": Json::number(opacity),
      "sheet": Json::boolean(b.sheet),
      "by": Json::array(b.features.map(whole)),
    }
    if printed_on(s, marks, b) is Some(face) {
      out["printFace"] = whole(face)
    }
    if lineless.contains(b.name) {
      out["edgeless"] = true
    }
    if off.any(path => below(path, b.path)) {
      out["off"] = true
    }
    if !b.face_looks.is_empty() {
      out["faceLooks"] = Json::array(
        b.face_looks.map(f => {
          let (at, (r, g, blue), opacity) = f
          Json::array([
            whole(at),
            Json::array([whole(r), whole(g), whole(blue)]),
            Json::number(opacity),
          ])
        }),
      )
    }
    if !b.path.is_empty() {
      out["path"] = Json::array(b.path.map(id => Json::number(id.to_double())))
      out["called"] = Json::string(b.name)
    }
    // Where each of several places of one body is, row by row: the page draws one mesh there.
    if places.get(b.own_revision) is Some(n) && n > 1 {
      let at = []
      for r in 0..<3 {
        for c in 0..<4 {
          at.push(Json::number(b.place.columns[c][r]))
        }
      }
      out["at"] = Json::array(at)
    }
    if b.not_final is Some(why) {
      out["note"] = Json::string(sentence(why))
    } else if b.brep is None {
      out["note"] = Json::string("This port could not build it.")
    }
    if b.name_note is Some(why) {
      out["nameNote"] = Json::string(sentence(why))
    }
    if b.face_looks_doubt is Some(why) {
      out["looksNote"] = Json::string(sentence(why))
    }
    if b.remark is Some(what) {
      out["remark"] = Json::string(sentence(what))
    }
    Json::object(out)
  })
  let features = Array::from_iter(model.features().iter()).map(f => {
    let (status, what) = match f.outcome {
      Sketch(..) =>
        (
          "ok",
          match f.kind {
            "construction_plane" => "Construction plane"
            "construction_axis" => "Construction axis"
            "construction_point" => "Construction point"
            _ => "Sketch"
          },
        )
      Made => ("ok", "Built")
      Suppressed => ("off", "Suppressed: left out of the model")
      NotCovered(_) => ("not", "Not covered by this port")
      Failed(_) => ("error", "Failed")
    }
    let out : Map[String, Json] = {
      "id": Json::number(f.id.to_double()),
      "name": Json::string(f.name),
      "type": Json::string(f.kind),
      "op": text(f.operation),
      "component": Json::number(f.component.to_double()),
      "status": Json::string(status),
      "what": Json::string(what),
      "bodies": Json::array(f.bodies.map(b => Json::string(b.name))),
    }
    if f.reason() is Some(why) {
      out["note"] = Json::string(sentence(why))
    } else if !f.notes.is_empty() {
      out["note"] = Json::string(sentence(f.notes.join("; ")))
    }
    Json::object(out)
  })
  let parameters = (model.design.parameters() catch { _ => [] }).map(p => {
    let user = p.source is User
    let out : Map[String, Json] = {
      "name": Json::string(p.name),
      "expression": Json::string(p.expression),
      "unit": Json::string(p.unit),
      "value": number(p.display_value),
      "comment": Json::string(p.comment),
      "user": Json::boolean(user),
      "favorite": Json::boolean(p.favorite),
    }
    if p.error is Some(why) {
      out["error"] = Json::string(sentence(why))
    }
    if user && (Some(model.uses(p.name)) catch { _ => None }) is Some(n) {
      out["uses"] = whole(n)
    }
    Json::object(out)
  })
  let root = model.design.root() catch { _ => Map([]) }
  let unlisted = components_unlisted(root)
  Json::object({
    "name": Json::string(s.name),
    "units": Json::string(s.units()),
    "unitSize": Json::number(unit_size(s)),
    "marker": whole(model.marker()),
    "paramGroups": parameter_groups_json(root),
    "unsettled": Json::string(s.unsettled),
    "edited": Json::boolean(!s.undo.is_empty()),
    "canUndo": Json::boolean(!s.undo.is_empty()),
    "canRedo": Json::boolean(!s.redo.is_empty()),
    "active": Json::number(s.active.component.to_double()),
    "components": Json::array(
      model
      .components()
      .map(c => {
        Json::object({
          "id": Json::number(c.id.to_double()),
          "name": Json::string(c.name),
          "parent": Json::number(c.parent.to_double()),
          "unlisted": Json::boolean(unlisted.contains(c.id)),
        })
      }),
    ),
    "folders": folders_shown(s),
    "params": Json::array(parameters),
    "features": Json::array(features),
    "bodies": Json::array(bodies),
    "constructions": constructions(s),
    "frame": s.model.setting("view_frame").unwrap_or(Json::null()),
  }).stringify()
}

///|
/// The main inputs of a feature with their values, and the parameter each follows, as JSON.
#export_name("inputs")
pub fn inputs(feature : Int32) -> String {
  guard session.val is Some(s) else { return "[]" }
  let own = s.model.own_parameters(feature)
  Json::array(
    s.model
    .inputs(feature)
    .map(pair => {
      let line = [Json::string(pair.0), Json::string(pair.1)]
      if own.iter().find_first(o => o.0 == pair.0) is Some((_, name)) {
        line.push(Json::string(name))
      }
      Json::array(line)
    }),
  ).stringify()
}

///|
/// The names and shapes of a body's faces, as JSON.
#export_name("faces")
pub fn faces(body : Int32) -> String {
  guard session.val is Some(s) &&
    s.shown.get(body) is Some(b) &&
    b.brep is Some(brep) else {
    return "[]"
  }
  Json::array(
    brep.faces.mapi((i, face) => {
      Json::object({
        "name": Json::string(
          match b.faces.get(i) {
            Some(f) => f.name
            None => ""
          },
        ),
        "kind": Json::string(kind(face.surface)),
      })
    }),
  ).stringify()
}

///|
fn kind(surface : @brep.Surface) -> String {
  match surface {
    Plane(..) | PlaneThrough(..) => "Plane"
    Cylinder(..) => "Cylinder"
    Cone(..) => "Cone"
    Sphere(..) | BallPatch(..) => "Sphere"
    Torus(..) => "Torus"
    PlacedRevolution(..) => "Revolved"
    Sweep(_) => "Swept"
    Blend(_) => "Round"
    _ => "Spline"
  }
}

///|
/// The volume, area and counts of every body the page was told of, as JSON.
#export_name("measures")
pub fn measures() -> String {
  guard session.val is Some(s) else { return "[]" }
  let kept = Map([])
  let own = Map([])
  let out = StringBuilder()
  out.write_string("[")
  for i, b in s.shown {
    if i > 0 {
      out.write_string(",")
    }
    let key = (b.key, b.revision)
    // Another place of a body measured already has the same, but for where it is.
    if own.get(b.own_revision) is Some(line) {
      out.write_string(line)
      continue
    }
    let line = match s.measured.get(key) {
      Some(line) => line
      None => measured(b)
    }
    own[b.own_revision] = unplaced(line)
    kept[key] = line
    out.write_string(line)
  }
  // Bodies out of sight at an earlier point of the history stay measured.
  for key, line in s.measured {
    if !kept.contains(key) && kept.length() < 20000 {
      kept[key] = line
    }
  }
  s.measured = kept
  out.write_string("]")
  out.to_string()
}

///|
/// All the numbers of one body, with where it is, as JSON.
#export_name("measure")
pub fn measure(body : Int32) -> String {
  guard session.val is Some(s) && s.shown.get(body) is Some(b) else {
    return "{}"
  }
  let key = (b.key, b.revision)
  if s.measured.get(key) is Some(line) {
    return line
  }
  let line = measured(b)
  s.measured[key] = line
  line
}

///|
/// Measures without those that change when the body moves.
fn unplaced(line : String) -> String {
  guard (Some(@json.parse(line)) catch { _ => None }) is Some(Object(all)) else {
    return line
  }
  for name in ["centre", "min", "max"] {
    all.remove(name)
  }
  Json::object(all).stringify()
}

///|
fn measured(b : @build.Shown) -> String {
  guard b.brep is Some(brep) else { return "{}" }
  // Counted as SolidCraft shows them, with the pieces of one face or edge as one.
  let (faces, edges, vertices) = try {
    let n = @counts.merged(brep, keep=@build.split_lines(brep, b.faces))
    (n.faces, n.edges, n.vertices)
  } catch {
    _ => (brep.faces.length(), brep.edges.length(), brep.vertices.length())
  }
  let out : Map[String, Json] = {
    "faces": whole(faces),
    "edges": whole(edges),
    "vertices": whole(vertices),
  }
  try {
    let found = @tess.measure(brep)
    let at = (p : @values.Vec3) => {
      Json::array([p.x, p.y, p.z].map(v => number(Some(v))))
    }
    out["min"] = at(found.min)
    out["max"] = at(found.max)
    match b.holes {
      Some({ unknown: Some(why), .. }) =>
        out["unmeasured"] = Json::string(sentence(why))
      Some(h) => {
        // The record of a perforated sheet lacks the holes.
        let volume = found.volume - h.volume
        out["volume"] = number(Some(volume))
        out["area"] = number(Some(found.area + h.area))
        out["centre"] = at(
          found.centre + (found.centre - h.centre).scale(h.volume / volume),
        )
      }
      None => {
        // An open sheet has no volume.
        out["volume"] = if b.sheet {
          Json::null()
        } else {
          number(Some(found.volume))
        }
        out["area"] = number(Some(found.area))
        out["centre"] = at(found.centre)
      }
    }
    if !b.sheet && !out.contains("unmeasured") {
      let volume = found.volume -
        (if b.holes is Some(h) { h.volume } else { 0.0 })
      if !fair_volume(volume, found.area) {
        out["volume"] = Json::null()
        out["faulty"] = Json::string(
          "This body's volume can't be worked out; its shape is probably faulty.",
        )
      }
    }
  } catch {
    e => out["unmeasured"] = Json::string(sentence(e.message()))
  }
  Json::object(out).stringify()
}

///|
/// Whether a closed body of this area can have this volume: more than nothing, beyond rounding.
fn fair_volume(volume : Double, area : Double) -> Bool {
  !volume.is_nan() && !volume.is_inf() && volume > 1.0e-12 * area * area.sqrt()
}
