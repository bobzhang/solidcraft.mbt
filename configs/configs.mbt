// The table of configurations of a design with its bodies: switching to a row, and changes of the
// table that every row must still build with. Ported from `crates/engine/src/cmd/config.rs`.
//
// A change that is refused leaves the design as it was.

///|
fn[T] refuse(why : String) -> T raise @timeline.Refused {
  raise @timeline.Refused(why)
}

///|
/// The features that fail, by their id, each as its name and why.
fn failing(model : @build.Model) -> Map[UInt64, String] {
  let out = Map([])
  for result in model.features() {
    if result.outcome is Failed(why) {
      out[result.id] = "\{result.name}: \{why}"
    }
  }
  out
}

///|
/// Raises when a row can't be given to the design, or a feature would fail that doesn't now.
fn check_row(model : @build.Model, id : UInt64, name : String) -> Unit raise {
  let had = failing(model)
  let before = model.design.copy()
  let mut why : String? = None
  try {
    model.design.apply_row(Id(id)) |> ignore
    model.update()
    let new = []
    for id, what in failing(model) {
      if had.get(id) != Some(what) {
        new.push(what)
      }
    }
    if !new.is_empty() {
      why = Some(
        "configuration `\{name}` would fail to rebuild: \{new.join("; ")}",
      )
    }
  } catch {
    e => why = Some(@timeline.said(e))
  }
  model.design.restore(before)
  model.update()
  if why is Some(why) {
    refuse(why)
  }
}

///|
/// Raises when a row no longer builds with the rules of the table. Without rules a row is looked
/// at when it is switched to. With `before`, the design before its rules were changed, only
/// rows that this changes are built.
fn check_rows(model : @build.Model, before? : @design.Design) -> Unit raise {
  let table = model.design.configurations()
  if table.rules.is_empty() {
    return
  }
  if table.rows.is_empty() {
    refuse("rules require at least one configuration row")
  }
  for row in table.rows {
    if before is Some(before) && model.design.row_is_as(before, row.id) {
      continue
    }
    check_row(model, row.id, row.name) catch {
      why => refuse("row `\{row.name}`: \{@timeline.said(why)}")
    }
  }
}

///|
/// Change the table with `change`, and see that its rows still build. When only `rules` change,
/// rows that they leave as they were are not built.
fn[T] edit(
  model : @build.Model,
  change : () -> T raise,
  rules~ : Bool = false,
) -> T raise @timeline.Refused {
  @timeline.changing(model, () => {
    let before = if rules { Some(model.design.copy()) } else { None }
    let out = change()
    model.update()
    check_rows(model, before?)
    out
  })
}

///|
/// Add columns; with no rows yet, one called Default takes what the design has.
pub fn configure(
  model : @build.Model,
  columns : Array[@design.Column],
) -> Unit raise @timeline.Refused {
  for column in columns {
    if column is (Material(body) | Appearance(body)) &&
      !model.own_bodies().iter().any(b => b.name == body) {
      refuse("no body `\{body}`")
    }
  }
  @timeline.changing(model, () => model.design.configure(columns))
}

///|
pub fn remove_column(
  model : @build.Model,
  column : @design.Column,
) -> Unit raise @timeline.Refused {
  edit(model, () => model.design.remove_column(column))
}

///|
/// Change or add a row, as `Design::set_row` does.
pub fn set_row(
  model : @build.Model,
  key : @design.RowKey,
  from? : @design.RowKey,
  values~ : Array[(String, String)] = [],
  rename? : String,
) -> UInt64 raise @timeline.Refused {
  @timeline.changing(model, () => {
    let id = model.design.set_row(key, from?, values~, rename?)
    let table = model.design.configurations()
    if !table.rules.is_empty() &&
      table.rows.iter().find_first(row => row.id == id) is Some(row) {
      check_row(model, id, row.name)
    }
    id
  })
}

///|
pub fn delete_row(
  model : @build.Model,
  key : @design.RowKey,
) -> Unit raise @timeline.Refused {
  @timeline.changing(model, () => model.design.delete_row(key))
}

///|
/// Move a row to a place among the others, from 0.
pub fn move_row(
  model : @build.Model,
  key : @design.RowKey,
  to : Int32,
) -> Unit raise @timeline.Refused {
  @timeline.changing(model, () => model.design.move_row(key, to))
}

///|
/// What a switch to a row did.
pub struct Switched {
  /// The features that fail now, each as its name and why.
  failing : Array[String]
  /// Whether some of them did not fail before.
  new : Bool
  /// The names of the rules whose condition held.
  rules : Array[String]
}

///|
/// Switch to a row: the design takes its values and is built. Features that fail then are told
/// of, and the row stays, so that they can be put right in it.
pub fn activate(
  model : @build.Model,
  key : @design.RowKey,
) -> Switched raise @timeline.Refused {
  @timeline.changing(model, () => {
    let had = failing(model)
    let done = model.design.apply_row(key)
    model.update()
    let now = failing(model)
    {
      failing: now.values().collect(),
      new: now.iter().any(f => had.get(f.0) != Some(f.1)),
      rules: done.rules.filter(rule => rule.2).map(rule => rule.1),
    }
  })
}

///|
/// Take what the design has now into a row, as `Design::take_into_row` does.
pub fn take(
  model : @build.Model,
  key? : @design.RowKey,
) -> (Array[String], Array[String]) raise @timeline.Refused {
  edit(model, () => model.design.take_into_row(key?))
}

///|
/// Add rules, or put them in the place of those with their ids.
pub fn put_rules(
  model : @build.Model,
  rules : Array[Json],
) -> Unit raise @timeline.Refused {
  edit(
    model,
    () => {
      for rule in rules {
        model.design.put_rule(rule)
      }
    },
    rules=true,
  )
}

///|
/// Delete the rule `id`, or move it to the place `to` among the others.
pub fn move_rule(
  model : @build.Model,
  id : String,
  to? : Int32,
) -> Unit raise @timeline.Refused {
  edit(model, () => model.design.move_rule(id, to), rules=true)
}

///|
/// Build each row as switching to it would, and give what fails in it by the row's id, or why it
/// can't be switched to. The design stays as it is.
pub fn failures(
  model : @build.Model,
) -> Array[(UInt64, Array[String])] raise @timeline.Refused {
  let out = []
  let marker = model.marker()
  try {
    let before = model.design.copy()
    for row in model.design.configurations().rows {
      let mut why = []
      try {
        model.design.apply_row(Id(row.id)) |> ignore
        model.update()
        why = failing(model).values().collect()
      } catch {
        e => why = [@timeline.said(e)]
      }
      out.push((row.id, why))
      model.design.restore(before)
    }
    model.update()
    model.set_marker(marker)
  } catch {
    e => refuse(@timeline.said(e))
  }
  out
}
