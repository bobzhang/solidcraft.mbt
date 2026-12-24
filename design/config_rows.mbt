// What the table of configurations is changed by, and a row given to the design.

///|
/// A row as it is shown: its cells are in the order of the columns.
pub struct ConfigRow {
  id : UInt64
  name : String
  cells : Array[String]
}

///|
/// The table as it is shown.
pub struct ConfigTable {
  /// The columns with their keys, such as `param:Width`, and how they are headed.
  columns : Array[(Column, String, String)]
  rows : Array[ConfigRow]
  active : String?
  /// Whether the design still has all the values of the active row.
  matches : Bool
  rules : Array[Json]
  /// The materials a cell can name.
  materials : Array[String]
}

///|
/// The design's table of configurations; empty when it has none.
pub fn Design::configurations(self : Design) -> ConfigTable raise DesignError {
  self.settle()
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let configs = configs_of(root)
  let columns = configs
    .columns()
    .map(c => (c, configs.key(c), configs.label(c)))
  let rows = configs
    .rows()
    .map(row => {
      id: id_at(row, "id").unwrap_or(0),
      name: text_at(row, "name"),
      cells: cells_of(row),
    })
  {
    columns,
    rows,
    active: configs.active(),
    matches: self.matches_row(configs),
    rules: items_at(configs.table, "rules"),
    materials: configs.materials(),
  }
}

///|
/// Whether a design has a table of configurations. Quicker than reading it.
pub fn Design::has_configurations(self : Design) -> Bool {
  match field(self.text, past_spaces(self.text, 0), "configs") {
    Some(place) if self.value(place) is Some(Object(table)) =>
      !items_at(table, "columns").is_empty() ||
      !items_at(table, "rows").is_empty() ||
      !items_at(table, "rules").is_empty()
    _ => false
  }
}

///|
/// Whether the design is as its active row makes it.
fn Design::matches_row(self : Design, configs : Configs) -> Bool {
  guard configs.active() is Some(name) &&
    configs.row(Name(name)) is Some(row) &&
    id_at(row, "id") is Some(id) else {
    return false
  }
  try {
    let next = self.copy()
    next.apply_row(Id(id)) |> ignore
    let table = self.table()
    let after = next.table()
    guard parse(next.text) is Object(root) else { return false }
    let made = configs_of(root)
    let plain = (text : String?) => {
      text.map(t => t.replace_all(old=" ", new=""))
    }
    configs
    .columns()
    .all(column => {
      plain(configs.current(table, column)) ==
      plain(made.current(after, column)) &&
      (match column {
        SuppressFolder(id) =>
          configs.held(id).map(item => is_true(item, "suppressed")) ==
          made.held(id).map(item => is_true(item, "suppressed"))
        _ => true
      })
    })
  } catch {
    _ => false
  }
}

///|
/// Change the table, and take it over when nothing was refused.
fn[T] Design::reconfigure(
  self : Design,
  change : (Configs, Table) -> T raise DesignError,
) -> T raise DesignError {
  let root = self.root()
  let configs = configs_of(root)
  let out = change(configs, self.table())
  let table = configs.table
  for name in ["columns", "rows"] {
    own_list(table, name) |> ignore
  }
  for name in ["rules", "suppressed_occurrences"] {
    if items_at(table, name).is_empty() {
      table.remove(name)
    }
  }
  if table.get("row_identities") is Some(Object(ids)) && ids.is_empty() {
    table.remove("row_identities")
  }
  if ["columns", "rows", "rules"]
    .iter()
    .all(name => items_at(table, name).is_empty()) {
    root.remove("configs")
  }
  self.take_root(root)
  out
}

///|
/// Raises for a column whose target the design doesn't have. Bodies are looked for by the caller,
/// who has them.
fn Configs::check_target(
  self : Configs,
  table : Table,
  column : Column,
) -> Unit raise DesignError {
  match column {
    Param(name) =>
      if !table.has(name) || table.is_driven(name) {
        raise Invalid("no parameter `\{name}`")
      }
    Suppress(id) =>
      if self.item("features", id) is None {
        raise Invalid("no feature \{id}")
      }
    SuppressJoint(id) =>
      if self.item("joints", id) is None {
        raise Invalid("no joint \{id}")
      }
    SuppressOccurrence(id) =>
      if self.item("occurrences", id) is None {
        raise Invalid("no occurrence \{id}")
      }
    SuppressFolder(id) =>
      if self.item("timeline_groups", id) is None {
        raise Invalid("no timeline folder \{id}")
      }
    ComponentAppearance(id) =>
      if self.item("components", id) is None {
        raise Invalid("no component definition")
      }
    FaceAppearance(_) =>
      raise Invalid(
        "a column for the look of a face can't be added in this version yet",
      )
    Material(_) | Appearance(_) => ()
  }
}

///|
/// Add columns, each row taking what the design has now. The first ones make a row `Default`.
pub fn Design::configure(
  self : Design,
  columns : ArrayView[Column],
) -> Unit raise DesignError {
  self.reconfigure((configs, table) => {
    let there = configs.columns()
    for column in columns {
      guard !there.contains(column) else { continue }
      configs.check_target(table, column)
      if there.length() >= MAX_COLUMNS {
        raise Invalid("too many columns")
      }
      let now = configs.current(table, column).unwrap_or("")
      there.push(column)
      own_list(configs.table, "columns").push(column.to_json())
      for row in configs.rows() {
        set_cells(row, [..cells_of(row), now])
      }
    }
    if configs.rows().is_empty() {
      let cells = there.map(c => configs.current(table, c).unwrap_or(""))
      configs.add_row("Default", cells) |> ignore
      configs.table["active"] = "Default"
    }
  })
}

///|
/// Take a column out. A placement that it left out is there again.
pub fn Design::remove_column(
  self : Design,
  column : Column,
) -> Unit raise DesignError {
  self.reconfigure((configs, _) => {
    guard configs.columns().search(column) is Some(i) else {
      raise Invalid("not a column of the table")
    }
    own_list(configs.table, "columns").remove(i) |> ignore
    for row in configs.rows() {
      let cells = cells_of(row)
      if i < cells.length() {
        cells.remove(i) |> ignore
      }
      set_cells(row, cells)
    }
    if column is SuppressOccurrence(id) {
      configs.set_left_out(configs.left_out().filter(own => own != id))
    }
  })
}

///|
fn Configs::set_left_out(self : Configs, ids : Array[UInt64]) -> Unit {
  let ids = ids.copy()
  ids.sort()
  self.table["suppressed_occurrences"] = Json::array(ids.map(id_json))
}

///|
/// Raises for a row that can't be: a cell nothing can read, or parameters without a value.
fn Design::check_cells(
  self : Design,
  configs : Configs,
  cells : Array[String],
) -> Unit raise DesignError {
  let changes = []
  for i, column in configs.columns() {
    let cell = cells.get(i).unwrap_or("")
    match column {
      Suppress(_)
      | SuppressJoint(_)
      | SuppressOccurrence(_)
      | SuppressFolder(_) => suppression_cell(cell) |> ignore
      Param(name) => changes.push((name, cell))
      _ => ()
    }
  }
  if !changes.is_empty() {
    self.copy().give_parameters(changes) |> ignore
  }
}

///|
/// Change parameters as `change_parameters` does, without what the rules make of it.
fn Design::give_parameters(
  self : Design,
  changes : ArrayView[(String, String)],
) -> Followed raise DesignError {
  let draft = self.draft()
  let seen : Set[String] = Set([])
  for change in changes {
    let (name, expression) = change
    if seen.contains(name) {
      raise Invalid("duplicate parameter `\{name}`")
    }
    seen.insert(name)
    if !draft.table.has(name) {
      raise Invalid("unknown parameter `\{name}`")
    }
    draft.set(name, expression, None, None, draft.table.values)
  }
  draft.done()
}

///|
/// Change the row `key`, or make one of that name: with the cells of `from`, else what the design
/// has now, and `values` by the keys of their columns. The row's id.
pub fn Design::set_row(
  self : Design,
  key : RowKey,
  from? : RowKey,
  values~ : ArrayView[(String, String)] = [],
  rename? : String,
) -> UInt64 raise DesignError {
  self.reconfigure((configs, table) => {
    let there = configs.row(key)
    let name = match (there, key) {
      (Some(row), _) => text_at(row, "name")
      (None, Id(id)) => raise Invalid("no row \{id}")
      (None, Name(name)) => {
        let name = name.trim().to_owned()
        check_row_name(name)
        name
      }
    }
    let there = there.unwrap_or_else(() => {
      configs.row(Name(name)).unwrap_or(Map([]))
    })
    let is_new = there.is_empty()
    let columns = configs.columns()
    let cells = match from {
      Some(from) =>
        match configs.row(from) {
          Some(row) => cells_of(row)
          None => raise Invalid("no row `\{from.text()}`")
        }
      None =>
        if is_new {
          columns.map(c => configs.current(table, c).unwrap_or(""))
        } else {
          cells_of(there)
        }
    }
    while cells.length() < columns.length() {
      cells.push("")
    }
    for value in values {
      let (at, text) = value
      if too_long(text) {
        raise Invalid("value too long")
      }
      guard columns.search_by(c => configs.key(c) == at || c == Param(at))
        is Some(i) else {
        raise Invalid("`\{at}` is not a column (config.column adds one)")
      }
      cells[i] = match columns[i] {
        Material(_) => configs.material_cell(text).unwrap_or("Default")
        Appearance(_) | ComponentAppearance(_) | FaceAppearance(_) =>
          look_cell(text).map_or("", look_text)
        _ => text
      }
    }
    let rename = rename.map(name => name.trim().to_owned())
    if rename is Some(name) &&
      (is_new || name == "" || @utf8.encode(name).length() > 128) {
      raise Invalid(
        "rename requires an existing row and a nonempty name up to 128 bytes",
      )
    }
    if rename is Some(new) && new != name && configs.row(Name(new)) is Some(_) {
      raise Invalid("configuration name already exists")
    }
    self.check_cells(configs, cells)
    if is_new {
      return configs.add_row(name, cells)
    }
    set_cells(there, cells)
    if rename is Some(new) {
      if configs.active() == Some(name) {
        configs.table["active"] = Json::string(new)
      }
      there["name"] = Json::string(new)
      for one in configs.study_rows() {
        let item = one.1
        if text_at(item, "config") == name {
          item["config"] = Json::string(new)
        }
      }
    }
    id_at(there, "id").unwrap_or(0)
  })
}

///|
fn check_row_name(name : String) -> Unit raise DesignError {
  if name == "" || @utf8.encode(name).length() > 128 {
    let length = @utf8.encode(name).length()
    raise Invalid(
      if length > 128 {
        "`name` is \{length} bytes, and a row's name is at most 128 bytes"
      } else {
        "`name` is required"
      },
    )
  }
}

///|
/// Where motion studies name a row of the table, with the name of the study.
fn Configs::study_rows(self : Configs) -> Array[(String, Map[String, Json])] {
  let out = []
  if self.root.get("assembly") is Some(Object(assembly)) {
    for study in items_at(assembly, "studies") {
      if study is Object(study) {
        for item in items_at(study, "configs") {
          if item is Object(item) {
            out.push((text_at(study, "name"), item))
          }
        }
      }
    }
  }
  out
}

///|
fn Configs::place(
  self : Configs,
  key : RowKey,
  purpose~ : String = "",
) -> Int32 raise DesignError {
  let list = items_at(self.table, "rows")
  guard list.search_by(row => {
      row is Object(row) &&
      (match key {
        Id(id) => id_at(row, "id") == Some(id)
        Name(name) => text_at(row, "name") == name
      })
    })
    is Some(i) else {
    raise Invalid(
      match key {
        Id(id) => "no row \{id}"
        Name(name) => "no row `\{name}`\{purpose}"
      },
    )
  }
  i
}

///|
pub fn Design::delete_row(
  self : Design,
  key : RowKey,
) -> Unit raise DesignError {
  self.reconfigure((configs, _) => {
    let i = configs.place(key)
    let rows = own_list(configs.table, "rows")
    if rows.length() == 1 && !items_at(configs.table, "rules").is_empty() {
      raise Invalid("delete rules before deleting the last configuration row")
    }
    guard rows[i] is Object(row) else { return }
    let name = text_at(row, "name")
    let studies = []
    for one in configs.study_rows() {
      if text_at(one.1, "config") == name && !studies.contains("`\{one.0}`") {
        studies.push("`\{one.0}`")
      }
    }
    if !studies.is_empty() {
      let one = studies.length() == 1
      raise Invalid(
        "motion \{if one { "study" } else { "studies" }} \{studies.join(", ")} switch to `\{name}`: change \{if one { "it" } else { "them" }} first",
      )
    }
    rows.remove(i) |> ignore
    if configs.table.get("row_identities") is Some(Object(ids)) {
      ids.remove(id_at(row, "id").unwrap_or(0).to_string())
    }
    if configs.active() == Some(name) {
      configs.table.remove("active")
    }
  })
}

///|
/// Move a row to a place among the others, from 0.
pub fn Design::move_row(
  self : Design,
  key : RowKey,
  to : Int32,
) -> Unit raise DesignError {
  self.reconfigure((configs, _) => {
    let i = configs.place(key, purpose=" to move")
    let rows = own_list(configs.table, "rows")
    if to < 0 || to >= rows.length() {
      raise Invalid("valid index required")
    }
    let row = rows.remove(i)
    rows.insert(to, row)
  })
}

///|
/// What gave a row to the design did.
pub struct Applied {
  followed : Followed
  /// The rules in their order: id, name, and whether the condition held.
  rules : Array[(String, String, Bool)]
}

///|
/// Give the design the values of a row. Nothing changes when one is refused.
pub fn Design::apply_row(
  self : Design,
  key : RowKey,
) -> Applied raise DesignError {
  let next = self.copy()
  let root = next.root()
  let configs = configs_of(root)
  guard configs.row(key) is Some(row) else {
    raise Invalid("unknown configuration `\{key.text()}`")
  }
  let name = text_at(row, "name")
  let columns = configs.columns()
  let cells = cells_of(row)
  if columns.length() > MAX_COLUMNS ||
    configs.rows().length() > MAX_ROWS ||
    cells.length() != columns.length() {
    raise Invalid("configuration table exceeds limits or has incomplete rows")
  }
  let gone = (what : String) => {
    "unknown configuration `\{name}`: \{what} is gone"
  }
  // What only rules suppress is there at first.
  for rule in items_at(configs.table, "rules") {
    if rule
      is Object(
        { "effect": { "type": "drive_suppression", "feature": id, .. }, .. } as rule,
      ) &&
      !(rule.get("enabled") is Some(False)) &&
      whole(Some(id)) is Some(id) &&
      !columns.contains(Suppress(id)) {
      guard configs.item("features", id) is Some(f) else {
        raise Invalid(gone("feature \{id}"))
      }
      f["suppressed"] = false
    }
  }
  let had = configs.looks("bodies").copy()
  let changes = []
  for i, column in columns {
    let cell = cells[i]
    if too_long(cell) {
      raise Invalid("configuration value too long")
    }
    match column {
      Param(name) => changes.push((name, cell))
      Suppress(id) => {
        let on = suppression_cell(cell)
        guard configs.item("features", id) is Some(f) else {
          raise Invalid(gone("feature \{id}"))
        }
        f["suppressed"] = Json::boolean(on)
      }
      SuppressJoint(id) => {
        let on = suppression_cell(cell)
        guard configs.item("joints", id) is Some(j) else {
          raise Invalid(gone("joint \{id}"))
        }
        suppress_joint(j, on)
      }
      SuppressOccurrence(id) => {
        guard configs.item("occurrences", id) is Some(_) else {
          raise Invalid(gone("occurrence \{id}"))
        }
        let others = configs.left_out().filter(own => own != id)
        if suppression_cell(cell) {
          others.push(id)
        }
        configs.set_left_out(others)
      }
      SuppressFolder(id) => {
        let on = suppression_cell(cell)
        guard configs.item("timeline_groups", id) is Some(_) else {
          raise Invalid(gone("folder \{id}"))
        }
        for item in configs.held(id, lists=["features"]) {
          item["suppressed"] = Json::boolean(on)
        }
        for joint in configs.held(id, lists=["joints"]) {
          suppress_joint(joint, on)
        }
      }
      Material(body) => {
        let of = own_fields(root, "materials")
        match configs.material_cell(cell) {
          Some(name) => of[body] = Json::string(name)
          None => of.remove(body)
        }
      }
      Appearance(body) => set_look(root, "bodies", body, look_cell(cell))
      ComponentAppearance(id) => {
        guard configs.item("components", id) is Some(_) else {
          raise Invalid("unknown component \{id} is gone")
        }
        set_look(root, "components", id.to_string(), look_cell(cell))
      }
      FaceAppearance(_) =>
        raise Invalid(
          "configuration `\{name}` colours a face, which this version can't do yet",
        )
    }
  }
  for column in columns {
    if column is Appearance(body) {
      look_of_copies(root, body, had.get(body))
    }
  }
  configs.table["active"] = Json::string(name)
  if configs.left_out().is_empty() {
    configs.table.remove("suppressed_occurrences")
  }
  next.take_root(root)
  let followed = next.give_parameters(changes) catch {
    e => raise Invalid("configuration `\{name}`: \{e.to_string()}")
  }
  let rules = next.run_rules()
  next.give_back_names(None)
  self.become(next)
  { followed, rules, }
}

///|
/// Whether a row makes the same of the design now as with the rules of `before`, the design
/// before they were changed (`row_as_before`).
pub fn Design::row_is_as(self : Design, before : Design, id : UInt64) -> Bool {
  try {
    let given = (design : Design) => {
      let next = design.copy()
      next.apply_row(Id(id)) |> ignore
      let root = next.root()
      if root.get("configs") is Some(Object(table)) {
        table.remove("rules")
      }
      root
    }
    given(self) == given(before)
  } catch {
    _ => false
  }
}

///|
/// A joint says that it is suppressed, and nothing when it isn't.
fn suppress_joint(joint : Map[String, Json], on : Bool) -> Unit {
  if on {
    joint["suppressed"] = true
  } else {
    joint.remove("suppressed")
  }
}

///|
fn own_fields(fields : Map[String, Json], name : String) -> Map[String, Json] {
  match fields.get(name) {
    Some(Object(own)) => own
    _ => {
      let own = Map([])
      fields[name] = Json::object(own)
      own
    }
  }
}

///|
fn set_look(
  root : Map[String, Json],
  of : String,
  name : String,
  look : Map[String, Json]?,
) -> Unit {
  match look {
    Some(look) =>
      own_fields(own_fields(root, "appearances"), of)[name] = Json::object(look)
    None =>
      if root.get("appearances") is Some(Object(looks)) &&
        looks.get(of) is Some(Object(looks)) {
        looks.remove(name)
      }
  }
}

///|
/// Let the copies of a body that looked as it did look as it does now, and their copies
/// (`propagate_copy_appearances`).
fn look_of_copies(root : Map[String, Json], body : String, had : Json?) -> Unit {
  let looks = match root.get("appearances") {
    Some(Object({ "bodies": Object(looks), .. })) => looks
    _ => Map([])
  }
  let now = looks.get(body)
  guard now != had else { return }
  let same : Set[String] = Set::from_array([body])
  for f in features_of(root, kinds=["move", "pattern", "mirror"]) {
    guard !is_true(f, "suppressed") &&
      (!is_text(f, "type", "move") || is_true(f, "copy")) else {
      continue
    }
    let sources = texts_at(f, "bodies")
    let copies = texts_at(f, "body_names")
    guard !sources.is_empty() && copies.length() % sources.length() == 0 else {
      continue
    }
    let each = copies.length() / sources.length()
    for i, copy in copies {
      if same.contains(sources[i / each]) && looks.get(copy) == had {
        same.insert(copy)
        match now {
          Some(Object(look)) => set_look(root, "bodies", copy, Some(look))
          _ => set_look(root, "bodies", copy, None)
        }
      }
    }
  }
}

///|
fn texts_at(fields : Map[String, Json], name : String) -> Array[String] {
  items_at(fields, name).map(item => {
    if item is String(text) {
      text
    } else {
      ""
    }
  })
}

///|
/// Take what the design has now into a row, the active one when none is given, which is active
/// then. The keys of the columns that changed, and of those a rule sets, which stay.
pub fn Design::take_into_row(
  self : Design,
  key? : RowKey,
) -> (Array[String], Array[String]) raise DesignError {
  let trial = self.copy()
  let (updated, kept) = trial.reconfigure((configs, table) => {
    let key = match (key, configs.active()) {
      (Some(key), _) => key
      (None, Some(name)) => Name(name)
      (None, None) => raise Invalid("no configuration is active; give `row`")
    }
    guard configs.row(key) is Some(row) else {
      raise Invalid("no row `\{key.text()}`")
    }
    let columns = configs.columns()
    let old = cells_of(row)
    let name = text_at(row, "name")
    if old.length() != columns.length() {
      raise Invalid("row `\{name}` has the wrong number of cells")
    }
    let cells = columns.mapi((i, c) => {
      configs.current(table, c).unwrap_or(old[i])
    })
    let kept = []
    if !items_at(configs.table, "rules").is_empty() {
      set_cells(row, cells)
      let next = self.copy()
      next.take_root(configs.root)
      let held = next.apply_row(Name(name)).rules
      for rule in items_at(configs.table, "rules") {
        guard rule is Object({ "effect": Object(effect), .. } as rule) &&
          held.any(h => h.0 == text_at(rule, "id") && h.2) else {
          continue
        }
        let target = match text_at(effect, "type") {
          "drive_parameter" => Param(text_at(effect, "parameter"))
          "drive_suppression" => Suppress(id_at(effect, "feature").unwrap_or(0))
          _ => continue
        }
        if columns.search(target) is Some(i) {
          cells[i] = old[i]
          let key = configs.key(target)
          if !kept.contains(key) {
            kept.push(key)
          }
        }
      }
    }
    let updated = []
    for i, column in columns {
      if cells[i] != old[i] {
        updated.push(configs.key(column))
      }
    }
    set_cells(row, cells)
    configs.table["active"] = Json::string(name)
    (updated, kept)
  })
  self.become(trial)
  (updated, kept)
}

///|
/// What was changed since `before` that the table has no column for, or that a folder's column
/// can't say, each by the key its column would have (`not_captured`).
pub fn Design::not_in_table(
  self : Design,
  before : Design,
) -> Array[String] raise DesignError {
  guard parse(self.text) is Object(root) && parse(before.text) is Object(old) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let configs = configs_of(root)
  let old = configs_of(old)
  let columns = configs.columns()
  let table = self.table()
  let out = []
  for
    kind in [
      ("features", (id : UInt64) => Suppress(id)),
      ("joints", id => SuppressJoint(id)),
    ] {
    let (list, column) = kind
    let kept = Map([])
    for own in columns {
      match own {
        Suppress(id) | SuppressJoint(id) if own == column(id) =>
          if configs.item(list, id) is Some(item) {
            kept[id] = is_true(item, "suppressed")
          }
        SuppressFolder(folder) => {
          let on = configs.current(table, own) == Some("true")
          for item in configs.held(folder, lists=[list]) {
            kept[id_at(item, "id").unwrap_or(0)] = on
          }
        }
        _ => ()
      }
    }
    let items = if list == "joints" {
      joints_of(root)
    } else {
      features_of(root)
    }
    for item in items {
      guard id_at(item, "id") is Some(id) else { continue }
      let now = is_true(item, "suppressed")
      let was = match kept.get(id) {
        Some(on) => on
        None =>
          old.item(list, id).map_or(now, item => is_true(item, "suppressed"))
      }
      if was != now {
        out.push(configs.key(column(id)))
      }
    }
  }
  let had = before.table().written()
  for name, text in table.written() {
    let changed = match had.get(name) {
      Some(old) => old != text
      None => table.param(name) is Some(_) || table.text(name) is Some(_)
    }
    if changed && !columns.contains(Param(name)) {
      out.push("param:\{name}")
    }
  }
  out
}

///|
/// All parameters that can be given a value, as they are written.
fn Table::written(self : Table) -> Map[String, String] {
  let out = Map([])
  for p in self.params {
    out[p.name] = p.expr
  }
  for named in self.named {
    if named.name != "" {
      out[named.name] = named.input.expr
    }
  }
  for p in self.texts {
    out[p.name] = p.text
  }
  out
}
