// Assemble Mode: parts are put in place, freely or by their joints, while the steps that make
// geometry wait. All that is done in it becomes one step for undo when it is finished, and is
// gone when it is cancelled.

///|
/// The mode while it is open.
priv struct Assembling {
  /// How many changes could be undone when it began, less than none once the first of its own
  /// changes can't be undone any more.
  from : Int32
  /// The design when it began, and why its joints were not solved.
  design : @design.Design
  unsettled : String
}

///|
let assembling : Ref[Assembling?] = Ref(None)

///|
/// The steps of a design that make its shape, by their number, without the names they are shown
/// with: moves of parts are none of them.
fn shaping(design : @design.Design) -> Map[Int64, Json] raise {
  let out = Map([])
  if design.root().get("features") is Some(Array(all)) {
    for step in all {
      guard step is Object({ "type": String(kind), .. } as step) else {
        continue
      }
      if kind == "capture_position" {
        continue
      }
      let plain = step.copy()
      plain.remove("name")
      let id = id_of(step.get("id")).unwrap_or(0).reinterpret_as_int64()
      out[id] = Json::object(plain)
    }
  }
  out
}

///|
/// Whether a change goes on in Assemble Mode: true when it does, false when the mode is to be
/// finished first, as for a sketch. What changes the shape of the design is refused.
fn may_assemble(before : @design.Design, now : @design.Design) -> Bool raise {
  if assembling.val is None {
    return true
  }
  let (old, new) = (shaping(before), shaping(now))
  let mut on = true
  let look = (step : Json) => {
    let kind = if step is Object({ "type": String(kind), .. }) {
      kind
    } else {
      ""
    }
    match @assembly.step_while_assembling(kind) {
      Works => ()
      Finishes => on = false
      Waits => raise Unfit("\{@assembly.FINISH_FIRST}.")
    }
  }
  for id, step in new {
    if old.get(id) != Some(step) {
      look(step)
    }
  }
  for id, step in old {
    if !new.contains(id) {
      look(step)
    }
  }
  if on && old.keys().collect() != new.keys().collect() {
    raise Unfit("\{@assembly.FINISH_FIRST}.")
  }
  on
}

///|
/// End the mode: the changes made in it are one step for undo.
fn finish_assembling(s : Session) -> Unit {
  if assembling.val is Some(mode) {
    let first = mode.from.max(0) + 1
    while s.undo.length() > first {
      s.undo.pop() |> ignore
    }
  }
  assembling.val = None
}

///|
/// Assemble Mode: `act` is `begin`, `finish`, `cancel` or `state`. Answers `{on, changes}`, or
/// `{error}`.
#export_name("assemble")
pub fn assemble(act : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    match (act, assembling.val) {
      ("begin", None) => {
        s.model.set_marker(present(s))
        assembling.val = Some({
          from: s.undo.length(),
          design: s.model.design.copy(),
          unsettled: s.unsettled,
        })
      }
      ("finish", Some(_)) => finish_assembling(s)
      ("cancel", Some({ from, design, unsettled, })) => {
        if from < 0 || s.undo.length() < from {
          raise Unfit(
            "The undo history no longer leads back to where Assemble began: use Undo to go back.",
          )
        }
        if s.undo.length() > from {
          let now = Past::new(s.model.design.copy(), s.unsettled)
          s.model.design.restore(design)
          s.model.update()
          s.unsettled = unsettled
          while s.undo.length() > from {
            s.undo.pop() |> ignore
          }
          s.undo.push(now)
          s.redo.clear()
          s.model.set_marker(present(s))
        }
        assembling.val = None
      }
      _ => ()
    }
    let changes = match assembling.val {
      Some(mode) => (s.undo.length() - mode.from).max(0)
      None => 0
    }
    Json::object({
      "on": Json::boolean(assembling.val is Some(_)),
      "changes": whole(changes),
    })
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
fn scope_in(asked : Map[String, Json]) -> @joints.Scope {
  match asked.get("scope") {
    Some("subassembly") => Subassembly
    Some("own") => OwnJoint
    _ => Chain
  }
}

///|
/// What a press on `{body, scope}` takes hold of: `{how, path, parts}`, `how` being `joints` (then
/// `joint_try_reach` moves it), `loose` (then `assemble_try`), `mode` (it would be loose in
/// Assemble Mode) or `stays` with `why`; `parts` are the paths of all that goes along.
#export_name("assemble_grip")
pub fn assemble_grip(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("No design is open.")
    }
    let (body, _) = body_of(s, Some(Json::object(asked)))
    let ids = (path : Array[UInt64]) => {
      Json::array(path.map(id => Json::number(id.to_double())))
    }
    let grip = @assembly.grip(
      s.model,
      body.title,
      body.path,
      scope=scope_in(asked),
      assembling=assembling.val is Some(_),
      active=s.active.path,
    )
    match grip {
      ByJoints(path) => { "how": "joints", "path": ids(path) }
      Loose(path) => {
        let all = @assembly.drag_group(s.model, path)
        {
          "how": "loose",
          "path": ids(path),
          "parts": Json::array(all.map(ids)),
        }
      }
      NeedsMode => { "how": "mode" }
      Stays(why) => { "how": "stays", "why": Json::string(sentence(why)) }
    }
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// Moves a loose part and what goes with it: `{path, at, to}`, or `{path, about, axis, angle}`
/// to turn it, in radians.
fn drag_loose(s : Session, text : String) -> Unit raise {
  guard @json.parse(text) is Object(asked) &&
    places_in(asked.get("path")) is Some(path) else {
    raise Unfit("Nothing is held.")
  }
  let pull : @assembly.Pull = match
    (vec(asked.get("at")), vec(asked.get("to")), vec(asked.get("about"))) {
    (Some(at), Some(to), _) => Shift(at~, to~)
    (_, _, Some(origin)) => {
      guard vec(asked.get("axis")) is Some(axis) else {
        raise Unfit("Nothing to turn about.")
      }
      Turn(origin~, axis~, angle=number_or(asked, "angle", 0.0))
    }
    _ => raise Unfit("The tool gave no point.")
  }
  @assembly.drag(s.model, path, pull, capture=true, active=s.active.component)
  |> ignore
}

///|
#export_name("assemble_try")
pub fn assemble_try(text : String) -> String {
  tried(s => drag_loose(s, text))
}

///|
#export_name("assemble_drop")
pub fn assemble_drop(text : String) -> String {
  changed(s => drag_loose(s, text))
}
