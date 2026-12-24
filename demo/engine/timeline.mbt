// The order of the history and its folders, for the page. Package timeline does the work; steps
// go by their places here.

///|
fn ids_of_steps(s : Session, given : Map[String, Json]) -> Array[UInt64] raise {
  list_of(given.get("steps")).map(at => {
    guard at is Number(at, ..) else { raise Unfit("There is no such step.") }
    step_at(s, at.to_int())
  })
}

///|
fn folder_id(given : Map[String, Json], name : String) -> UInt64? {
  match given.get(name) {
    Some(Number(id, ..)) => Some(id.to_uint64())
    _ => None
  }
}

///|
/// Change the history as `text` says: `act` is `move` (`steps`, `folders`, `before` which step or
/// the end, `into` which folder), `group` (`steps`, `folders`, `name`), `ungroup` (`folders`),
/// `rename` (`folder`, `name`), `into` (`steps`, `folders`, `folder` or none) or `paste` (`steps`,
/// `by` how far from them).
#export_name("history")
pub fn history(text : String) -> String {
  guard session.val is Some(s) else { return "No design is open." }
  let marker = s.model.marker()
  let steps = s.model.features().length()
  let mut pasted = 0
  let why = changed(s => {
    guard @json.parse(text) is Object({ "act": String(act), .. } as given) else {
      raise Unfit("This is no change of the history.")
    }
    let ids = ids_of_steps(s, given)
    let folders = list_of(given.get("folders")).filter_map(id => {
      if id is Number(id, ..) {
        Some(id.to_uint64())
      } else {
        None
      }
    })
    match act {
      "move" => {
        guard given.get("before") is Some(Number(before, ..)) else {
          raise Unfit("Say where to.")
        }
        let before = before.to_int()
        let slot : @design.Slot = Position(before)
        match (ids, folders, given.get("into")) {
          ([id], [], None) => {
            let from = s.model.design.history().place(id)
            let to = if before > from { before - 1 } else { before }
            @timeline.reorder(s.model, id, Position(to)) |> ignore
          }
          (_, [], None) => @timeline.reorder_many(s.model, ids, slot) |> ignore
          _ =>
            @timeline.move_many(
              s.model,
              ids,
              folders,
              folder_id(given, "into"),
              slot,
            )
            |> ignore
        }
      }
      "into" =>
        @timeline.move_to_folder(
          s.model,
          ids,
          [],
          folders,
          folder_id(given, "folder"),
        )
      "group" | "ungroup" | "rename" => {
        let history = s.model.design.history()
        match (act, folder_id(given, "folder")) {
          ("group", _) =>
            history.group(ids, [], folders, name=text_of(given.get("name")))
            |> ignore
          ("ungroup", _) => history.ungroup(folders)
          (_, Some(id)) => history.rename_folder(id, text_of(given.get("name")))
          _ => raise Unfit("Say which folder.")
        }
        s.model.design.take_history(history)
      }
      "paste" => {
        let by = list_of(given.get("by")).map(x => {
          if x is Number(x, ..) {
            x
          } else {
            0
          }
        })
        let by = if by is [x, y, z] { (x, y, z) } else { (0, 0, 0) }
        pasted = @timeline.paste(s.model, ids, by~).length()
      }
      _ => raise Unfit("There is no such change of the history.")
    }
  })
  if why == "" && marker < steps {
    s.model.set_marker(marker + pasted)
  }
  why
}

///|
/// What deleting the step at `index` takes with it, as JSON: `with` it, what `fails` after, and
/// sentences on what is `unknown`.
#export_name("dependents")
pub fn dependents(index : Int32) -> String {
  guard session.val is Some(s) else { return "{}" }
  try {
    let found = @timeline.dependents(s.model, step_at(s, index))
    let list = (names : Array[String]) => {
      Json::array(names.map(n => Json::string(n)))
    }
    Json::object({
      "with": list(found.deleted_with_it),
      "fails": list(found.would_fail),
      "unknown": list(found.unknown),
    }).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}

///|
/// Work every step out again from nothing.
#export_name("compute_all")
pub fn compute_all() -> String {
  guard session.val is Some(s) else { return "No design is open." }
  try {
    let marker = s.model.marker()
    s.model = @build.Model::of(s.model.design)
    s.model.set_marker(marker)
    ""
  } catch {
    e => reason(e)
  }
}

///|
/// The folders in `parent`, each before those in it, with the steps each has: gives all of these.
fn folders_in(
  history : @design.History,
  parent : UInt64?,
  depth : Int32,
  out : Array[Json],
) -> Array[Int32] raise {
  let all = []
  for folder in history.folders {
    guard folder.parent == parent && depth < 64 else { continue }
    let at = out.length()
    out.push(Json::null())
    let own = folder.features.map(id => history.place(id))
    let steps = [..own, ..folders_in(history, Some(folder.id), depth + 1, out)]
    steps.sort()
    let places = (list : Array[Int32]) => {
      Json::array(list.map(i => Json::number(i.to_double())))
    }
    out[at] = Json::object({
      "id": Json::number(folder.id.to_double()),
      "name": Json::string(folder.name),
      "depth": Json::number(depth.to_double()),
      "own": places(own),
      "steps": places(steps),
    })
    all.append(steps)
  }
  all
}

///|
/// The folders of the history as JSON, those in others after them: `id`, `name`, `depth`, the
/// places of its `own` steps and of all `steps` in it.
#export_name("folders")
pub fn folders() -> String {
  guard session.val is Some(s) else { return "[]" }
  try {
    let out = []
    folders_in(s.model.design.history(), None, 0, out) |> ignore
    Json::array(out).stringify()
  } catch {
    _ => "[]"
  }
}
