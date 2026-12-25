// The units a design's lengths are given in. Ported from `document_units` in
// `crates/engine/src/cmd/browser.rs`, `keep_length_units` in
// `crates/engine/src/cmd/clipboard_foreign.rs` and `preserve_configuration_units` in
// `crates/doc/src/config.rs`.

///|
/// The units a design can be in.
let design_units : Array[String] = ["mm", "cm", "m", "in", "ft"]

///|
/// The lengths among the inputs of features as the geometry reads them, `None` for one that
/// can't be read.
fn Table::lengths(self : Table) -> Array[Double?] {
  let out = []
  for f in self.features {
    for input in f.inputs {
      if input.role is Value && input.kind is Length {
        out.push(self.reading(input))
      }
    }
  }
  out
}

///|
fn Table::read(
  self : Table,
  name : String,
) -> @expr.Value raise @expr.ExprError {
  match self.values.get(name) {
    Some(value) => value
    None => raise ExprError("unknown parameter `\{name}`")
  }
}

///|
/// The same parameters in other units, the ones in `kept` with their numbers in the unit `old`.
fn Table::in_units(
  self : Table,
  units : String,
  old : String,
  kept : Array[Int32],
) -> Table {
  let params = self.params.mapi((i, p) => {
    if kept.contains(i) {
      { ..p, expr: "\{p.expr.trim()} \{old}", unit: old, }
    } else {
      p
    }
  })
  let table = { ..self, units, params, values: Map([]), errors: Map([]), }
  table.evaluate()
  table
}

///|
/// How many lengths are what they were.
fn same_lengths(now : Array[Double?], before : Array[Double?]) -> Int32 {
  let mut n = 0
  for i, was in before {
    if was is Some(was) &&
      now.get(i) is Some(Some(x)) &&
      (x - was).abs() <= 1.0e-9 * Double::max(was.abs(), 1.0) {
      n += 1
    }
  }
  n
}

///|
/// Give the design's lengths in `units` from now on: mm, cm, m, in or ft. Nothing changes its
/// size: what was read in the old unit without naming it, a parameter without a unit or a sum in
/// a feature, names it now, in the rows and rules of the configurations too. The parameters that
/// were written anew. Texts made of parameters show lengths in the new units.
///
/// The original leaves a design changed where that can't be written, and formulas and counts
/// broken that read a parameter it gave a unit. Here the parameters stay as they are then, and
/// only what reads them names the unit; what still would come out otherwise is refused, and
/// nothing changes.
pub fn Design::change_units(
  self : Design,
  units : String,
) -> Array[String] raise DesignError {
  if !design_units.contains(units) {
    raise Invalid(
      "`units` must be one of \{design_units.join(", ")} (not `\{units}`)",
    )
  }
  let base = self.copy()
  // As it is written: a component gets its missing placement here.
  let root = base.root()
  let table = base.table()
  if table.units == units {
    return []
  }
  self.check_open(table)
  let row = if root.contains("configs") {
    let configs = configs_of(root)
    match configs.active() {
      Some(name) if base.matches_row(configs) => Some(name)
      _ => None
    }
  } else {
    None
  }
  let kept = table.to_keep(units)
  let next = base.given_in(units, kept, row) catch {
    e if kept.is_empty() => raise e
    _ => {
      kept.clear()
      base.given_in(units, kept, row)
    }
  }
  self.become(next)
  kept.map(i => table.params[i].name)
}

///|
/// The parameters without a unit whose numbers stand for lengths of features.
fn Table::to_keep(self : Table, units : String) -> Array[Int32] {
  let before = self.lengths()
  let kept = []
  let mut same = same_lengths(
    self.in_units(units, self.units, kept).lengths(),
    before,
  )
  for i, p in self.params {
    if same == before.length() {
      break
    }
    if p.model || p.unit != "" || !@expr.is_bare_number(p.expr) {
      continue
    }
    // Only when writing the old unit puts more lengths back to what they were.
    let n = same_lengths(
      self.in_units(units, self.units, [..kept, i]).lengths(),
      before,
    )
    if n > same {
      kept.push(i)
      same = n
    }
  }
  kept
}

///|
/// The design in `units`, the parameters `kept` with the unit they had, `row` the row of the
/// configurations it is as. Raises where something would come out otherwise.
fn Design::given_in(
  self : Design,
  units : String,
  kept : Array[Int32],
  row : String?,
) -> Design raise DesignError {
  let next = self.copy()
  let root = next.root()
  let table = next.table()
  let old = table.units
  let now = table.in_units(units, old, kept)
  root["units"] = Json::string(units)
  let stored = list_at(root, "params")
  for i in kept {
    if stored[i] is Object(p) {
      p["expr"] = Json::string(now.params[i].expr)
      p["unit"] = Json::string(old)
    }
  }
  // A sum or a parameter with no unit typed straight into a feature keeps the old unit too.
  let features = list_at(root, "features")
  for at, f in now.features {
    for input in f.inputs {
      if input.stored &&
        input.kind is Length &&
        now.keeping(input.expr, old) is Some(new) {
        put_at(features[at], input.path, new)
      }
    }
    if features[at] is Object({ "sketch": Object(sketch), .. }) {
      now.keep_sketch(sketch, old)
    }
  }
  let names = kept.map(i => table.params[i].name)
  if root.contains("configs") {
    now.keep_configurations(configs_of(root), old, names)
  }
  next.take_root(root)
  next.follow_units(table)
  if row is Some(name) {
    let left = next.apply_row(Name(name)).followed.left
    if left.get(0) is Some((_, why)) {
      raise Invalid("can't change the units to \{units}: \{why}")
    }
  }
  self.check_same(next, names, "")
  // The rows that aren't active are looked at as they would be.
  if root.contains("configs") {
    for each in configs_of(root).rows() {
      guard id_at(each, "id") is Some(id) else { continue }
      let before = self.copy()
      (before.apply_row(Id(id)) |> ignore) catch {
        _ => continue
      }
      let name = " in the configuration `\{text_at(each, "name")}`"
      let after = next.copy()
      (after.apply_row(Id(id)) |> ignore) catch {
        e =>
          raise Invalid(
            "can't change the units to \{units}\{name}: \{e.to_string()}",
          )
      }
      before.check_same(after, names, name)
    }
  }
  next
}

///|
fn Design::follow_units(
  self : Design,
  before : Table,
) -> Unit raise DesignError {
  if self.follow(before).left.get(0) is Some((_, why)) {
    raise Invalid("can't change the units to \{self.table().units}: \{why}")
  }
}

///|
/// Raises when a value, a feature or a sketch of `after`, the design in other units, is not as
/// here. `kept` are the parameters whose numbers got a unit, `where_` says which configuration
/// is looked at.
fn Design::check_same(
  self : Design,
  after : Design,
  kept : Array[String],
  where_ : String,
) -> Unit raise DesignError {
  let (was, now) = (self.table(), after.table())
  let otherwise = (what : String) => {
    Invalid(
      "can't change the units to \{now.units}: \{what} would come out otherwise\{where_}; write its unit first",
    )
  }
  for i, f in was.features {
    let others = now.features[i].inputs
    for k, input in f.inputs {
      if was.reading(input) is Some(x) &&
        !(others.get(k) is Some(other) &&
        now.reading(other) is Some(y) &&
        near(x, y)) {
        raise otherwise("`\{input.expr}` in \{f.name}")
      }
    }
  }
  for name, value in was.values {
    if kept.contains(name) {
      continue
    }
    guard now.values.get(name) is Some(v) &&
      v.kind() == value.kind() &&
      near(v.v, value.v) else {
      raise otherwise("the parameter `\{name}`")
    }
  }
  // A joint reads a number in millimetres whatever the units are. What the rows and rules of the
  // configurations say is looked at by what they make of the design.
  let places = now.places()
  for i, place in was.places() {
    if place.reads is (Text | Name | TextOverride | UnlistedText | RuleField(_)) ||
      place.path[:] is [Key("configs"), ..] {
      continue
    }
    guard was.raw(place.text) is Some(x) else { continue }
    guard places.get(i) is Some(other) &&
      now.raw(other.text) is Some(y) &&
      x.kind() == y.kind() &&
      near(x.v, y.v) else {
      raise otherwise("`\{place.text}` of \{place.user}")
    }
  }
  for i, saved in self.sketches {
    if saved.suppressed {
      continue
    }
    let before = was.solved(self.original(saved).sketch, saved.feature) catch {
      _ => continue
    }
    let sketch = now.solved(
      after.original(after.sketches[i]).sketch,
      saved.feature,
    ) catch {
      _ => raise otherwise("the sketch `\{saved.name}`")
    }
    let same = before.points.length() == sketch.points.length() &&
      before.patterns == sketch.patterns &&
      before.points
      .mapi((k, p) => {
        let q = sketch.points[k].pos
        near(p.pos.x, q.x) && near(p.pos.y, q.y)
      })
      .all(ok => ok)
    if !same {
      raise otherwise("the sketch `\{saved.name}`")
    }
  }
}

///|
/// The value of a feature's input, in millimetres, radians or by number.
fn Table::reading(self : Table, input : @inputs.Input) -> Double? {
  let defaults = if @expr.is_literal(input.expr) {
    @expr.Defaults::default()
  } else {
    { ..@expr.Defaults::default(), len: doc_len(self.units), }
  }
  try
    @expr.eval_with(input.expr, defaults~, name => self.read(name)).to_kind(
      input.kind,
      defaults~,
    )
  catch {
    _ => None
  } noraise {
    v => Some(v)
  }
}

///|
/// What an expression comes to with bare numbers in millimetres.
fn Table::raw(self : Table, expression : String) -> @expr.Value? {
  try @expr.eval_with(expression, name => self.read(name)) catch {
    _ => None
  } noraise {
    v => Some(v)
  }
}

///|
/// A length's expression that names the unit `old` where it left it to the design. `None` when
/// it says the same without.
fn Table::keeping(self : Table, expression : String, old : String) -> String? {
  guard @expr.unit_info(old.trim().to_owned()) is Some((Length, scale)) else {
    return None
  }
  // The radius of a diameter from an older design. The original has it follow the units, which
  // makes it another size.
  if expression.trim().strip_prefix("(") is Some(rest) &&
    rest.strip_suffix(") / 2") is Some(number) &&
    @expr.is_bare_number(number.to_owned()) {
    return Some("(\{number.trim()} \{old.trim()}) / 2")
  }
  if @expr.is_literal(expression) {
    return None
  }
  let value = @expr.eval_with(expression, name => self.read(name)) catch {
    _ => return None
  }
  let new = if value.unitless() {
    "(\{@expr.without_formula_marker(expression)}) * \{scale} mm"
  } else {
    guard @expr.with_unit_on_added_numbers(
        expression,
        old.trim().to_owned(),
        scale,
        name => self.read(name),
      )
      is Some(new) else {
      return None
    }
    new
  }
  if too_long(new) {
    None
  } else {
    Some(new)
  }
}

///|
/// The places typed for a sketch's points and texts keep the unit `old`.
fn Table::keep_sketch(
  self : Table,
  sketch : Map[String, Json],
  old : String,
) -> Unit {
  let keep = (fields : Map[String, Json], names : Array[String]) => {
    for name in names {
      if fields.get(name) is Some(String(text)) &&
        self.keeping(text, old) is Some(new) {
        fields[name] = Json::string(new)
      }
    }
  }
  for p in items_at(sketch, "points") {
    if p is Object({ "exprs": Object(typed), .. }) {
      keep(typed, ["x", "y"])
    }
  }
  for link in items_at(sketch, "links") {
    if link
      is Object(
        {
          "source": Object(
            { "type": String("text"), "exprs": Object(typed), .. },
          ),
          ..
        },
      ) {
      keep(typed, ["x", "y", "height", "letter_spacing"])
    }
  }
}

///|
/// Put the text `new` where `path` leads.
fn put_at(value : Json, path : ArrayView[@inputs.Step], new : String) -> Unit {
  match (value, path) {
    (Object(fields), [Key(name)]) => fields[name] = Json::string(new)
    (Array(items), [At(i)]) =>
      if i >= 0 && i < items.length() {
        items[i] = Json::string(new)
      }
    (Object(fields), [Key(name), .. rest]) =>
      if fields.get(name) is Some(inner) {
        put_at(inner, rest, new)
      }
    (Array(items), [At(i), .. rest]) =>
      if items.get(i) is Some(inner) {
        put_at(inner, rest, new)
      }
    _ => ()
  }
}

///|
/// What a row or a rule gives a length: a number in the unit `bare`, anything else read in the
/// unit `old`. `None` when it stays as it is.
fn Table::cell_keeping(
  self : Table,
  text : String,
  length : Bool,
  bare : String,
  old : String,
) -> String? {
  if @expr.is_bare_number(text) {
    Some("\{text.trim()} \{bare}")
  } else if length {
    self.keeping(text, old)
  } else {
    None
  }
}

///|
/// The numbers that rows and rules give to lengths keep the unit `old`: those of features'
/// inputs, and of the parameters `kept`.
fn Table::keep_configurations(
  self : Table,
  configs : Configs,
  old : String,
  kept : Array[String],
) -> Unit raise DesignError {
  let lengths = Set([])
  for named in self.named {
    if named.input.kind is Length {
      lengths.insert(named.name)
    }
  }
  let columns = configs.columns()
  for row in configs.rows() {
    let cells = cells_of(row)
    let mut changed = false
    for i, column in columns {
      if column is Param(name) &&
        (lengths.contains(name) || kept.contains(name)) &&
        cells.get(i) is Some(cell) &&
        self.cell_keeping(cell, lengths.contains(name), old, old) is Some(new) {
        cells[i] = new
        changed = true
      }
    }
    if changed {
      set_cells(row, cells)
    }
  }
  for rule in items_at(configs.table, "rules") {
    guard rule is Object(rule) else { continue }
    let own = match length_unit(rule) {
      Some(unit) => unit
      None => {
        rule["length_unit"] = Json::string(old)
        old
      }
    }
    let keep = (fields : Map[String, Json]) => {
      guard fields.get("parameter") is Some(String(name)) else { return }
      let unit = if kept.contains(name) {
        old
      } else if lengths.contains(name) {
        own
      } else {
        return
      }
      let with_unit = (text : Json) => {
        if text is String(old_text) &&
          self.cell_keeping(old_text, lengths.contains(name), unit, old)
          is Some(new) {
          Json::string(new)
        } else {
          text
        }
      }
      for name in ["expression", "minimum", "maximum"] {
        if fields.get(name) is Some(text) {
          fields[name] = with_unit(text)
        }
      }
      if fields.get("expressions") is Some(Array(texts)) {
        fields["expressions"] = Json::array(texts.map(with_unit))
      }
    }
    conditions_in(rule).each(keep)
    keep(effect_of(rule))
  }
}
