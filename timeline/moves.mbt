// Changes of the timeline that depend on what the features make: another order of them, and what
// a feature takes with it when it goes. Ported from `reorder`, `check_reorder`, `move_to_group`,
// `dependents`, `newly_broken` and `blend_across_join` of `crates/engine/src/cmd/edit.rs` and
// `pin_body_names` of `crates/engine/src/lib.rs`.
//
// A change that is refused leaves the design as it was.

///|
/// Why the timeline can't be changed so, in a sentence.
#derive(Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// A feature that no longer does its work after a change, and why.
#derive(Eq, Debug)
pub struct Broken {
  id : UInt64
  name : String
  why : String
}

///|
fn works(result : @build.FeatureResult) -> Bool {
  result.outcome is (Made | Sketch(..))
}

///|
/// Do what `change` does to the design and build it again, or take it back and raise.
pub fn[T] changing(
  model : @build.Model,
  change : () -> T raise,
) -> T raise Refused {
  let before = model.design.copy() catch { e => raise Refused(said(e)) }
  let marker = model.marker()
  model.write_poses() catch {
    e => raise Refused(said(e))
  }
  change() catch {
    e => {
      try {
        model.design.restore(before)
        model.update()
      } catch {
        _ => ()
      }
      model.set_marker(marker)
      raise Refused(said(e))
    }
  }
}

///|
/// The words of an error.
pub fn said(error : Error) -> String {
  match error {
    Refused(why) => why
    @design.Invalid(why) => why
    e => e.to_string()
  }
}

///|
/// Kinds of features that make bodies of their own without an operation that says so.
let makers : Array[String] = [
  "pattern", "mirror", "split", "import", "mesh_import", "sheet_base", "sheet_contour",
  "frame_member", "unstitch", "stitch", "form", "bounding_solid", "patch",
]

///|
/// Write down the names of all bodies, so that they don't go by the order of the features that
/// make them.
pub fn keep_names(model : @build.Model) -> Unit raise {
  let names = Map([])
  for result in model.features() {
    match result.outcome {
      Made => {
        let made = result.after.filter(b => b.feature == result.id)
        if !made.is_empty() {
          names[result.id] = made.map(b => b.name)
        }
      }
      NotCovered(what) =>
        if (
            result.operation == Some("new_body") ||
            makers.contains(result.kind) ||
            result.kind.has_prefix("surface_")
          ) &&
          !names_bodies(model.design.feature_fields(result.id)) {
          raise Refused(
            "\{result.name} can't be rebuilt here yet (\{what}), so the names its bodies have are not known: open the design in SolidCraft to move features.",
          )
        }
      _ => ()
    }
  }
  model.design.keep_body_names(names)
}

///|
fn names_bodies(fields : Map[String, Json]) -> Bool {
  fields.get("body_names") is Some(Array([_, ..]))
}

///|
/// The features that worked and no longer do, and a sentence for each that did and now can't be
/// rebuilt here.
pub fn newly_broken(
  before : Map[UInt64, Bool],
  left_out : Map[UInt64, Array[String]],
  model : @build.Model,
) -> (Array[Broken], Array[String]) {
  let out = []
  let unknown = []
  for i, result in model.features() {
    guard before.get(result.id) == Some(true) else { continue }
    let broken = why => out.push({ id: result.id, name: result.name, why, })
    match result.outcome {
      Failed(why) => broken(why)
      NotCovered(what) =>
        unknown.push(
          "This port can't tell what becomes of \{result.name} there: \{what} can't be rebuilt yet.",
        )
      _ => {
        // A pattern may only leave copies out.
        let had = left_out.get(result.id).unwrap_or([])
        if result.notes
          .iter()
          .find_first(n => leaves_out(n) && !had.contains(n))
          is Some(why) {
          broken(why)
        } else if lost_anchor(model, i) is Some(why) && !had.contains(why) {
          broken(why)
        }
      }
    }
  }
  (out, unknown)
}

///|
fn leaves_out(note : String) -> Bool {
  note.contains("left out")
}

///|
/// How the features did before a change.
pub fn standing(
  model : @build.Model,
) -> (Map[UInt64, Bool], Map[UInt64, Array[String]]) {
  let worked = Map([])
  let left_out = Map([])
  for i, result in model.features() {
    worked[result.id] = works(result)
    let notes = result.notes.filter(leaves_out)
    if lost_anchor(model, i) is Some(why) {
      notes.push(why)
    }
    left_out[result.id] = notes
  }
  (worked, left_out)
}

///|
/// Why a sketch on a face has nothing to lie on: no body has the name of the one it is on when
/// its turn comes. It is drawn as it was saved then.
fn lost_anchor(model : @build.Model, i : Int32) -> String? {
  let results = model.features()
  if results[i].kind != "sketch" {
    return None
  }
  let fields = model.design.feature_fields(results[i].id) catch {
    _ => return None
  }
  guard fields
    is {
      "plane": Object(
        {
          "anchor": Object(
            { "target": Object({ "body": String(name), .. }), .. },
          ),
          ..
        },
      ),
      ..
    } else {
    return None
  }
  if i > 0 && results[i - 1].after.any(b => b.name == name) {
    None
  } else {
    Some("unknown anchored body `\{name}`")
  }
}

///|
/// Give the design another order and folders, and see what that breaks. `what` says in a refusal
/// what was moved; `moved` is the one feature that did, with the places it left and has.
fn take(
  model : @build.Model,
  history : @design.History,
  what : String,
  moved? : (UInt64, Int32, Int32),
  allow_errors~ : Bool,
) -> Array[Broken] raise {
  let had = model.design.history()
  if had.order == history.order {
    model.design.take_history(history)
    model.update()
    return []
  }
  let (worked, left_out) = standing(model)
  let ahead = model.design.ahead_of_used(history)
  model.design.take_history(history)
  model.update()
  if moved is Some((id, from, to)) &&
    worked.get(id) == Some(true) &&
    model.features()[to].outcome is Failed(_) {
    follow_join(model, had.order, id, from, to)
  }
  let (broken, unknown) = newly_broken(worked, left_out, model)
  if !allow_errors {
    if !broken.is_empty() {
      if moved is Some((id, from, to)) {
        if broken.iter().find_first(b => b.id == id) is Some(own) {
          let hint = if to < from {
            "; if it uses a feature that would now come after it, move that feature earlier first"
          } else {
            "; a feature it would now come after changes what it works on"
          }
          raise Refused("\{what} breaks \{own.name} (\{own.why})\{hint}")
        }
        let list = broken.map(b => "\{b.name} (\{b.why})").join("; ")
        raise Refused("moving \{history.name(id)} there breaks \{list}")
      }
      let list = broken.map(b => "\{b.name} (\{b.why})").join("; ")
      raise Refused("\{what} breaks \{list}")
    }
    if !ahead.is_empty() {
      let why = ahead.map(one => {
        let them = if one.1.length() == 1 { "it" } else { "them" }
        "\{history.name(one.0)} uses \{@design.and_list(one.1)}, so it must come after \{them}"
      })
      raise Refused(
        "\{what} would put a feature before one it uses: \{why.join("; ")}",
      )
    }
  }
  if unknown.get(0) is Some(why) {
    raise Refused(why)
  }
  for one in ahead {
    if !broken.any(b => b.id == one.0) {
      let comes = if one.1.length() == 1 { "comes" } else { "come" }
      broken.push({
        id: one.0,
        name: history.name(one.0),
        why: "it uses \{@design.and_list(one.1)}, which now \{comes} after it",
      })
    }
  }
  broken
}

///|
/// A round or a chamfer moved across a join may find its edges on another body than before: on the
/// tool the join takes, or on the joined body. It goes there when all its edges are on exactly one
/// such body, by their names.
fn follow_join(
  model : @build.Model,
  had : Array[UInt64],
  id : UInt64,
  from : Int32,
  to : Int32,
) -> Unit raise {
  let fields = model.design.feature_fields(id)
  guard model.features()[to].kind is ("fillet" | "chamfer" as kind) &&
    fields.get("body") is Some(String(owner)) &&
    fields.get("edges") is Some(Array([_, ..] as edges)) &&
    fields.get("edge_names") is Some(Array(names)) &&
    names.length() == edges.length() &&
    !names.contains("") else {
    return
  }
  let state = if to > 0 { model.features()[to - 1].after } else { [] }
  let crossed = if to < from { had[to:from] } else { had[from + 1:to + 1] }
  let mut found : String? = None
  for step in crossed {
    let join = model.design.feature_fields(step)
    guard join
      is {
        "type": String("combine"),
        "target": String(target),
        "tools": Array(tools),
        ..
      } &&
      join.get("operation").unwrap_or("join") == "join" &&
      join.get("keep_tools").unwrap_or(false) == false &&
      join.get("placement") is (None | Some(Array([]))) else {
      continue
    }
    let candidates = if to < from && owner == target {
      tools
    } else if to > from && tools.contains(Json::string(owner)) {
      [Json::string(target)]
    } else {
      continue
    }
    for candidate in candidates {
      guard candidate is String(name) &&
        state.iter().find_first(b => b.name == name) is Some(body) else {
        continue
      }
      let there = edge_names(body)
      if names
        .iter()
        .all(n => there.iter().filter(x => Json::string(x) == n).count() == 1) {
        if found is Some(_) {
          return
        }
        found = Some(name)
      }
    }
  }
  guard found is Some(body) else { return }
  let before = model.design.copy()
  fields["body"] = Json::string(body)
  fields.remove("edge_refs")
  model.design.redefine_feature(id, {
    kind,
    title: "",
    fields,
    inputs: 0,
    bodies: 0,
  })
  model.update()
  if !works(model.features()[to]) {
    model.design.restore(before)
    model.update()
  }
}

///|
/// The names of a body's edges: those of the two faces beside each.
fn edge_names(body : @build.Body) -> Array[String] {
  guard body.shape.brep is Some(brep) else { return [] }
  brep.edges
  .iter()
  .filter_map(edge => {
    let faces = edge.uses
      .iter()
      .filter_map(used => body.shape.faces.get(used.face).map(f => f.name))
      .collect()
    faces.sort_by((a, b) => a.lexical_compare(b))
    if faces is [a, b] {
      Some("\{a}|\{b}")
    } else {
      None
    }
  })
  .collect()
}

///|
/// What came of moving a feature.
pub struct Moved {
  from : Int32
  to : Int32
  /// What it broke, when that was allowed.
  broken : Array[Broken]
}

///|
/// Move the feature `id` to another place of the timeline. Refused when a feature that worked
/// would no longer, or would come before one it uses, unless `allow_errors`.
pub fn reorder(
  model : @build.Model,
  id : UInt64,
  slot : @design.Slot,
  allow_errors~ : Bool = false,
) -> Moved raise Refused {
  changing(model, () => {
    let history = model.design.history()
    let (from, to) = history.reorder(id, slot)
    if from == to {
      return { from, to, broken: [], }
    }
    keep_names(model)
    let broken = take(
      model,
      history,
      "moving \{history.name(id)} to position \{to}",
      moved=(id, from, to),
      allow_errors~,
    )
    { from, to, broken, }
  })
}

///|
/// Move several features together, in the order they have.
pub fn reorder_many(
  model : @build.Model,
  ids : Array[UInt64],
  slot : @design.Slot,
  allow_errors~ : Bool = false,
) -> Array[Broken] raise Refused {
  changing(model, () => {
    let history = model.design.history()
    history.reorder_many(ids, slot)
    keep_names(model)
    take(model, history, "moving the selected features there", allow_errors~)
  })
}

///|
/// Move features and folders to a slot and into the folder `into`, or out of all folders.
pub fn move_many(
  model : @build.Model,
  features : Array[UInt64],
  folders : Array[UInt64],
  into : UInt64?,
  slot : @design.Slot,
  allow_errors~ : Bool = false,
) -> Array[Broken] raise Refused {
  changing(model, () => {
    let history = model.design.history()
    history.move_many(features, folders, into, slot)
    keep_names(model)
    take(model, history, "moving the selected features there", allow_errors~)
  })
}

///|
/// Put features, joints and folders into the folder `into`, or out of all folders. Out of them,
/// the features go right after a folder they would split.
pub fn move_to_folder(
  model : @build.Model,
  features : Array[UInt64],
  joints : Array[UInt64],
  folders : Array[UInt64],
  into : UInt64?,
) -> Unit raise Refused {
  changing(model, () => {
    let history = model.design.history()
    let split = history.move_to_folder(features, joints, folders, into)
    if !split.is_empty() {
      keep_names(model)
    }
    let after = @design.and_list(split.map(name => "`\{name}`"))
    take(
      model,
      history,
      "moving the features to after timeline folder \{after}",
      allow_errors=false,
    )
    |> ignore
  })
}

///|
/// What goes with a feature that is deleted.
pub struct Dependents {
  /// The names of the features made from it, which go with it.
  deleted_with_it : Array[String]
  /// The names of those that stay and would fail.
  would_fail : Array[String]
  /// A sentence for each that can't be rebuilt here then, so that it may fail or not.
  unknown : Array[String]
}

///|
/// What deleting the feature `id` would do. The design stays as it is.
pub fn dependents(
  model : @build.Model,
  id : UInt64,
) -> Dependents raise Refused {
  let before = model.design.copy() catch { e => raise Refused(said(e)) }
  let marker = model.marker()
  let names = Map([])
  for result in model.features() {
    names[result.id] = result.name
  }
  let (worked, left_out) = standing(model)
  let found = try {
    let gone = model.design.delete_feature(id)
    model.update()
    let (broken, unknown) = newly_broken(worked, left_out, model)
    Ok({
      deleted_with_it: gone.filter(x => x != id).filter_map(x => names.get(x)),
      would_fail: broken.filter(b => !leaves_out(b.why)).map(b => b.name),
      unknown,
    })
  } catch {
    e => Err(said(e))
  }
  model.design.restore(before) catch {
    e => raise Refused(said(e))
  }
  model.update() catch {
    e => raise Refused(said(e))
  }
  model.set_marker(marker)
  match found {
    Ok(found) => found
    Err(why) => raise Refused(why)
  }
}

///|
/// Paste copies of the features `ids`, moved by `by`, where the timeline is rolled to; the marker
/// goes after them. Copies that can't be built are pasted too, as SolidCraft does.
pub fn paste(
  model : @build.Model,
  ids : Array[UInt64],
  by~ : (Double, Double, Double) = (0, 0, 0),
) -> Array[@design.Pasted] raise Refused {
  changing(model, () => {
    let made = Map([])
    let taken = Set([])
    for result in model.features() {
      if result.outcome is NotCovered(what) && ids.contains(result.id) {
        raise Refused(
          "\{result.name} can't be rebuilt here yet (\{what}), so the names its bodies have are not known: open the design in SolidCraft to copy it.",
        )
      }
      if result.outcome is Made {
        let bodies = result.after.filter(b => b.feature == result.id)
        made[result.id] = (bodies.map(b => b.name), [])
      }
    }
    let place = model.marker()
    if place > 0 {
      for body in model.features()[place - 1].after {
        taken.insert(body.name)
      }
    }
    let pasted = model.design.paste_features(ids, made, taken, by~, at=place)
    model.update()
    model.set_marker(place + pasted.length())
    pasted
  })
}
