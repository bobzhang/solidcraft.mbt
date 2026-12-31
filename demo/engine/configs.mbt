// The configurations of the design, for the page: its table of rows, each a variant with its own
// values, and their rules. Packages design and configs do the work.

///|
/// The table as JSON: `columns` with `key`, `label` and `target` (as the file has it), `rows` with
/// `id`, `name` and `cells` in the order of the columns, `active`, whether the design still has
/// that row's values (`matches`), `rules` as the file has them, and the `materials` a cell can
/// name. "{}" without a design.
#export_name("configurations")
pub fn configurations() -> String {
  guard session.val is Some(s) else { return "{}" }
  table_of(s).stringify() catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}

///|
fn table_of(s : Session) -> Json raise {
  let table = s.model.design.configurations()
  let columns = table.columns.map(c => {
    Json::object({
      "key": Json::string(c.1),
      "label": Json::string(c.2),
      "target": c.0.to_json(),
    })
  })
  let rows = table.rows.map(row => {
    Json::object({
      "id": Json::number(row.id.to_double()),
      "name": Json::string(row.name),
      "cells": texts(row.cells),
    })
  })
  let out : Map[String, Json] = {
    "columns": Json::array(columns),
    "rows": Json::array(rows),
    "matches": Json::boolean(table.matches),
    "rules": Json::array(table.rules),
    "materials": texts(table.materials),
  }
  if table.active is Some(name) {
    out["active"] = Json::string(name)
  }
  Json::object(out)
}

///|
/// A row by its id, a number, or its name.
fn row_key(value : Json?) -> @design.RowKey? {
  match value {
    Some(String(name)) => Some(Name(name))
    _ => id_of(value).map(id => @design.Id(id))
  }
}

///|
/// Change the table as `text` says, a JSON object. `act` is one of
/// - `columns`: `params` (names), `features`, `joints`, `occurrences`, `folders`,
///   `component_appearances` (ids), `materials`, `appearances` (names of bodies); a table without
///   rows gets one, Default
/// - `remove_column`: `key`
/// - `row`: `row`, its id, or its name, which makes one when there is none; `from`, `values` by
///   the keys of columns, `rename`; with `activate` the design takes the row's values, and the
///   answer is that of `activate`
/// - `delete_row`: `row`; `move_row`: `row`, `index`
/// - `activate`: `row`; `update`: `row` (else the active one) takes what the design has now
/// - `rules`: `rules`, added or put in the place of those with their ids
/// - `delete_rule`: `id`; `move_rule`: `id`, `index`
///
/// The answer is "" or what was done: `{row}`; of `activate` `{failing, new, rules}`, the
/// features that fail, whether that is new, and the rules whose condition held; of `update`
/// `{updated, kept, missing}`, keys of columns: those that changed, those that a rule sets, and
/// those that the table has no column for.
#export_name("configure")
pub fn configure(text : String) -> String {
  let mut out = ""
  let why = changed(shapes=false, s => out = change_table(s, text))
  if why != "" {
    return why
  }
  out
}

///|
fn change_table(s : Session, text : String) -> String raise {
  guard @json.parse(text) is Object({ "act": String(act), .. } as given) else {
    raise Unfit("This is no change of the configurations.")
  }
  let model = s.model
  let row = () => {
    guard row_key(given.get("row")) is Some(key) else {
      raise Unfit("Say which row.")
    }
    key
  }
  let index = () => {
    match given.get("index") {
      Some(Number(n, ..)) if n >= 0 && n < 100000 => Some(n.to_int())
      _ => None
    }
  }
  let says = (name : String) => given.get(name) == Some(Json::boolean(true))
  let answer = (fields : Map[String, Json]) => Json::object(fields).stringify()
  match act {
    "columns" => {
      @configs.configure(model, columns_asked(given))
      s.configured = Some(model.design.copy())
      ""
    }
    "remove_column" => {
      let key = text_of(given.get("key"))
      let table = model.design.configurations()
      guard table.columns.iter().find_first(c => c.1 == key) is Some(column) else {
        raise Unfit("not a column of the table")
      }
      @configs.remove_column(model, column.0)
      ""
    }
    "row" => {
      let values = match given.get("values") {
        Some(Object(values)) =>
          values
          .iter()
          .map(one => {
            (
              one.0,
              match one.1 {
                String(text) => text
                other => other.stringify()
              },
            )
          })
          .collect()
        _ => []
      }
      let id = @configs.set_row(
        model,
        row(),
        from?=row_key(given.get("from")),
        values~,
        rename?=if given.contains("rename") {
          Some(text_of(given.get("rename")))
        } else {
          None
        },
      )
      // Values of the row the design has are for the design too.
      if says("activate") {
        return switch(s, Id(id))
      }
      answer({ "row": Json::number(id.to_double()) })
    }
    "delete_row" => {
      @configs.delete_row(model, row())
      ""
    }
    "move_row" => {
      guard index() is Some(to) else { raise Unfit("valid index required") }
      @configs.move_row(model, row(), to)
      ""
    }
    "activate" => switch(s, row())
    "update" => {
      let missing = match s.configured {
        Some(before) => model.design.not_in_table(before)
        None => []
      }
      let (updated, kept) = @configs.take(model, key?=row_key(given.get("row")))
      s.configured = Some(model.design.copy())
      answer({
        "updated": texts(updated),
        "kept": texts(kept),
        "missing": texts(missing),
      })
    }
    "rules" => {
      @configs.put_rules(model, list_of(given.get("rules")))
      ""
    }
    "delete_rule" => {
      @configs.move_rule(model, text_of(given.get("id")))
      ""
    }
    "move_rule" => {
      guard index() is Some(to) else { raise Unfit("valid index required") }
      @configs.move_rule(model, text_of(given.get("id")), to~)
      ""
    }
    _ => raise Unfit("This is no change of the configurations.")
  }
}

///|
fn switch(s : Session, row : @design.RowKey) -> String raise {
  let done = @configs.activate(s.model, row)
  s.configured = Some(s.model.design.copy())
  Json::object({
    "failing": texts(done.failing),
    "new": Json::boolean(done.new),
    "rules": texts(done.rules),
  }).stringify()
}

///|
fn columns_asked(given : Map[String, Json]) -> Array[@design.Column] raise {
  let out = []
  for
    kind in [
      ("params", name => @design.Param(name)),
      ("materials", name => Material(name)),
      ("appearances", name => Appearance(name)),
    ] {
    for name in list_of(given.get(kind.0)) {
      guard name is String(name) else { raise Unfit("Say which columns.") }
      out.push((kind.1)(name))
    }
  }
  for
    kind in [
      ("features", id => @design.Suppress(id)),
      ("folders", id => SuppressFolder(id)),
      ("joints", id => SuppressJoint(id)),
      ("occurrences", id => SuppressOccurrence(id)),
      ("component_appearances", id => ComponentAppearance(id)),
    ] {
    for id in list_of(given.get(kind.0)) {
      guard id_of(Some(id)) is Some(id) else {
        raise Unfit("Say which columns.")
      }
      out.push((kind.1)(id))
    }
  }
  out
}

///|
/// Build every row as switching to it would, without changing the design: a JSON object with a
/// list of what fails for the id of each row, or why it can't be switched to.
#export_name("check_configurations")
pub fn check_configurations() -> String {
  untry()
  guard session.val is Some(s) else { return "{}" }
  try {
    let out = Map([])
    for one in @configs.failures(s.model) {
      out[one.0.to_string()] = texts(one.1)
    }
    s.shown = s.model.bodies()
    Json::object(out).stringify()
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) }).stringify()
  }
}
