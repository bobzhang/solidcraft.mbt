// The rules of a table of configurations: what a condition makes of the design after a row was
// given to it, or a parameter changed. Ported from `crates/doc/src/config_rules.rs`.

///|
const MAX_RULES : Int32 = 2048

///|
/// Most conditions in one rule, and how deep they may be in one another.
const MAX_NODES : Int32 = 64

///|
const MAX_RULE_DEPTH : Int32 = 8

///|
fn[T] unruly(why : String) -> T raise DesignError {
  raise Invalid("configuration rules: \{why}")
}

///|
fn check_rule_expression(value : Json?) -> Unit raise DesignError {
  guard value is Some(String(text)) else { unruly("expression must be text") }
  if text.trim() == "" || too_long(text) {
    unruly("expression is empty or too long")
  }
}

///|
fn check_rule_parameter(value : Json?) -> Unit raise DesignError {
  guard value is Some(String(name)) else { unruly("parameter name required") }
  if @utf8.encode(name).length() > 64 || !@expr.parameter_path(name) {
    unruly("invalid parameter name")
  }
}

///|
/// Raises for fields a rule doesn't have, as SolidCraft would for the file.
fn only(
  fields : Map[String, Json],
  names : ArrayView[String],
) -> Unit raise DesignError {
  for name in fields.keys() {
    if !names.contains(name) {
      unruly("unknown field `\{name}`")
    }
  }
}

///|
/// Raises for a rule that is none (`validate_rule_value`).
fn check_rule(rule : Json) -> Unit raise DesignError {
  guard rule is Object(rule) else { unruly("rule must be an object") }
  only(rule, [
    "id", "name", "enabled", "length_unit", "enforce_on_edit", "condition", "effect",
  ])
  for limit in [("id", 64), ("name", 128)] {
    guard rule.get(limit.0) is Some(String(text)) else {
      unruly("rule id and name are required")
    }
    if text.trim() == "" || text.iter().count() > limit.1 {
      unruly("rule id or name is empty or too long")
    }
  }
  if rule.get("length_unit") is Some(unit) &&
    !(unit is String("mm" | "cm" | "m" | "in" | "ft")) {
    unruly("invalid rule length unit")
  }
  if rule.get("enabled") is Some(on) && !(on is (True | False)) {
    unruly("enabled must be true or false")
  }
  if rule.get("enforce_on_edit") is Some(on) && !(on is (True | False)) {
    unruly("enforce_on_edit must be true or false")
  }
  guard rule.get("condition") is Some(condition) else {
    unruly("condition required")
  }
  let todo = [(condition, 1)]
  let mut count = 0
  while todo.pop() is Some((condition, depth)) {
    count += 1
    if depth > MAX_RULE_DEPTH || count > MAX_NODES {
      unruly("condition nesting or node limit exceeded")
    }
    guard condition is Object({ "type": String(kind), .. } as condition) else {
      unruly("condition type required")
    }
    match kind {
      "all" | "any" => {
        only(condition, ["type", "conditions"])
        guard condition.get("conditions") is Some(Array(inner)) else {
          unruly("conditions must be an array")
        }
        if inner.is_empty() || inner.length() > MAX_NODES {
          unruly("condition group is empty or too large")
        }
        for one in inner {
          todo.push((one, depth + 1))
        }
      }
      "not" => {
        only(condition, ["type", "condition"])
        guard condition.get("condition") is Some(inner) else {
          unruly("nested condition required")
        }
        todo.push((inner, depth + 1))
      }
      "parameter" => {
        only(condition, ["type", "parameter", "operator", "expression"])
        check_rule_parameter(condition.get("parameter"))
        check_rule_expression(condition.get("expression"))
        guard condition.get("operator")
          is Some(String("eq" | "ne" | "lt" | "le" | "gt" | "ge")) else {
          unruly("unknown operator")
        }
      }
      "suppression" => check_switch(condition)
      "always" => only(condition, ["type"])
      _ => unruly("unknown condition type")
    }
  }
  guard rule.get("effect") is Some(Object(effect)) else {
    unruly("effect required")
  }
  let kind = text_at(effect, "type")
  if kind != "drive_suppression" {
    check_rule_parameter(effect.get("parameter"))
  }
  match kind {
    "drive_parameter" => {
      only(effect, ["type", "parameter", "expression"])
      check_rule_expression(effect.get("expression"))
    }
    "parameter_range" => {
      only(effect, ["type", "parameter", "minimum", "maximum"])
      check_rule_expression(effect.get("minimum"))
      check_rule_expression(effect.get("maximum"))
    }
    "allow_parameter_values" => {
      only(effect, ["type", "parameter", "expressions"])
      guard effect.get("expressions") is Some(Array(allowed)) else {
        unruly("allowed values must be an array")
      }
      if allowed.is_empty() || allowed.length() > 128 {
        unruly("allowed values are empty or too many")
      }
      for one in allowed {
        check_rule_expression(Some(one))
      }
    }
    "drive_suppression" => check_switch(effect)
    _ => unruly("unknown effect type")
  }
}

///|
fn check_switch(fields : Map[String, Json]) -> Unit raise DesignError {
  only(fields, ["type", "feature", "value"])
  guard id_at(fields, "feature") is Some(_) &&
    fields.get("value") is Some(True | False) else {
    unruly("a feature's id and true or false are needed")
  }
}

///|
fn enabled(rule : Map[String, Json]) -> Bool {
  !(rule.get("enabled") is Some(False))
}

///|
fn effect_of(rule : Map[String, Json]) -> Map[String, Json] {
  if rule.get("effect") is Some(Object(effect)) {
    effect
  } else {
    Map([])
  }
}

///|
fn length_unit(rule : Map[String, Json]) -> String? {
  if rule.get("length_unit") is Some(String(unit)) {
    Some(unit)
  } else {
    None
  }
}

///|
/// The parameters a rule names, in its expressions too.
fn rule_reads(rule : Map[String, Json]) -> Array[String] {
  let out = []
  let read = (fields : Map[String, Json]) => {
    if fields.get("parameter") is Some(String(name)) {
      out.push(name)
    }
    for name in ["expression", "minimum", "maximum"] {
      if fields.get(name) is Some(String(text)) {
        out.append(@expr.references(text))
      }
    }
    for text in texts_at(fields, "expressions") {
      out.append(@expr.references(text))
    }
  }
  conditions_in(rule).each(read)
  read(effect_of(rule))
  out
}

///|
/// Every condition of a rule, those within others too.
fn conditions_in(rule : Map[String, Json]) -> Array[Map[String, Json]] {
  let out = []
  let todo = [rule.get("condition")]
  while todo.pop() is Some(one) {
    guard one is Some(Object(one)) && out.length() <= MAX_NODES else {
      continue
    }
    out.push(one)
    todo.push(one.get("condition"))
    for inner in items_at(one, "conditions") {
      todo.push(Some(inner))
    }
  }
  out
}

///|
/// As rules compare values.
fn near(a : Double, b : Double) -> Bool {
  let size = Double::max(Double::max(a.abs(), b.abs()), 1.0)
  (a - b).abs() <= 1.0e-9 * size
}

///|
/// The value of a parameter, and that of what it is compared with, in the same unit.
fn Table::operands(
  self : Table,
  parameter : String,
  expression : String,
  unit : String?,
) -> (Double, Double) raise DesignError {
  guard self.values.get(parameter) is Some(left) else {
    unruly("parameter `\{parameter}` is missing or invalid")
  }
  let named = match self.param(parameter) {
    Some(i) => self.params[i].unit
    None =>
      match left.kind() {
        Some(Length) => unit.unwrap_or(self.units)
        Some(kind) => kind.default_unit()
        None => ""
      }
  }
  let defaults = @expr.Defaults::for_unit(named, doc_len(self.units))
  guard left.kind() is Some(kind) else {
    unruly(
      "comparison requires a length, angle, mass, volume, area or unit-less value",
    )
  }
  let right = @expr.eval_with(expression, defaults~, name => {
    match self.values.get(name) {
      Some(value) => value
      None =>
        raise ExprError("configuration rules: unknown parameter `\{name}`")
    }
  }).to_kind(kind, defaults~) catch {
    e => raise Invalid(e.message())
  }
  if left.v.is_nan() || left.v.is_inf() || right.is_nan() || right.is_inf() {
    unruly("comparison requires finite values")
  }
  (left.v, right)
}

///|
/// Whether a condition holds. `off` says which features are suppressed.
fn Table::holds(
  self : Table,
  condition : Json?,
  unit : String?,
  off : Map[UInt64, Bool],
) -> Bool raise DesignError {
  guard condition is Some(Object({ "type": String(kind), .. } as condition)) else {
    unruly("condition type required")
  }
  match kind {
    "always" => true
    "all" => {
      for one in items_at(condition, "conditions") {
        if !self.holds(Some(one), unit, off) {
          return false
        }
      }
      true
    }
    "any" => {
      for one in items_at(condition, "conditions") {
        if self.holds(Some(one), unit, off) {
          return true
        }
      }
      false
    }
    "not" => !self.holds(condition.get("condition"), unit, off)
    "suppression" => {
      guard id_at(condition, "feature") is Some(id) && off.get(id) is Some(now) else {
        unruly("condition feature is gone")
      }
      now == is_true(condition, "value")
    }
    _ => {
      let (a, b) = self.operands(
        text_at(condition, "parameter"),
        text_at(condition, "expression"),
        unit,
      )
      match text_at(condition, "operator") {
        "eq" => near(a, b)
        "ne" => !near(a, b)
        "lt" => a < b
        "le" => a <= b || near(a, b)
        "gt" => a > b
        _ => a >= b || near(a, b)
      }
    }
  }
}

///|
/// Whether the parameter is in the range, or one of the values, that a rule allows.
fn Table::allowed(
  self : Table,
  effect : Map[String, Json],
  unit : String?,
) -> Bool raise DesignError {
  let name = text_at(effect, "parameter")
  match text_at(effect, "type") {
    "parameter_range" => {
      let (value, least) = self.operands(name, text_at(effect, "minimum"), unit)
      let (_, most) = self.operands(name, text_at(effect, "maximum"), unit)
      least <= most &&
      (value >= least || near(value, least)) &&
      (value <= most || near(value, most))
    }
    "allow_parameter_values" => {
      let mut found = false
      for text in texts_at(effect, "expressions") {
        let (a, b) = self.operands(name, text, unit)
        found = found || near(a, b)
      }
      found
    }
    _ => true
  }
}

///|
/// The rules of the design, checked, when it has some.
fn Design::rules(self : Design) -> Array[Map[String, Json]] raise DesignError {
  guard field(self.text, past_spaces(self.text, 0), "configs") is Some(place) &&
    self.value(place) is Some(Object(table)) else {
    return []
  }
  let rules = items_at(table, "rules")
  if rules.length() > MAX_RULES {
    unruly("too many rules")
  }
  let out = []
  let ids : Set[String] = Set([])
  for rule in rules {
    check_rule(rule)
    if rule is Object(rule) {
      if ids.contains(text_at(rule, "id")) {
        unruly("duplicate rule id")
      }
      ids.insert(text_at(rule, "id"))
      out.push(rule)
    }
  }
  out
}

///|
/// Which features are suppressed, by their id.
fn Table::suppressed(self : Table) -> Map[UInt64, Bool] {
  let out = Map([])
  for f in items_at(self.document, "features") {
    if f is Object(f) && id_at(f, "id") is Some(id) {
      out[id] = is_true(f, "suppressed")
    }
  }
  out
}

///|
/// Suppress features, or not.
fn Design::switch_features(
  self : Design,
  switched : Map[UInt64, Bool],
) -> Unit raise DesignError {
  let root = self.root()
  for f in items_at(root, "features") {
    if f is Object(f) &&
      id_at(f, "id") is Some(id) &&
      switched.get(id) is Some(on) &&
      is_true(f, "suppressed") != on {
      f["suppressed"] = Json::boolean(on)
    }
  }
  self.take_root(root)
}

///|
/// Let the rules set what they set, in their order, and then see that what they allow holds
/// (`evaluate_configuration_rules`). The id and the name of each, and whether its condition held.
fn Design::run_rules(
  self : Design,
) -> Array[(String, String, Bool)] raise DesignError {
  let rules = self.rules()
  let done = []
  if rules.is_empty() {
    return done
  }
  let configured = self.configurations_columns()
  let later = []
  for rule in rules {
    let table = self.table()
    let name = text_at(rule, "name")
    if rule_reads(rule)
      .iter()
      .find_first(p => table.text(p) is Some(_) || !table.has(p))
      is Some(missing) {
      unruly("rule `\{name}` references missing parameter `\{missing}`")
    }
    let effect = effect_of(rule)
    let kind = text_at(effect, "type")
    let target = text_at(effect, "parameter")
    if kind == "drive_parameter" && !configured.contains(Param(target)) {
      unruly("rule `\{name}` target is not configured")
    }
    let unit = length_unit(rule)
    let held = (enabled(rule) &&
    self.table().holds(rule.get("condition"), unit, table.suppressed())) catch {
      e => unruly("rule `\{name}`: \{e.to_string()}")
    }
    done.push((text_at(rule, "id"), name, held))
    guard held else { continue }
    match kind {
      "drive_parameter" => {
        let text = text_at(effect, "expression")
        table.check_drive(target, text)
        let text = if table.param(target) is None &&
          unit is Some(unit) &&
          unit != table.units &&
          table.values.get(target) is Some(value) &&
          value.kind() is Some(Length) {
          "\{table.operands(target, text, Some(unit)).1} mm"
        } else {
          text
        }
        (self.give_parameters([(target, text)]) |> ignore) catch {
          e => unruly("rule `\{name}`: \{e.to_string()}")
        }
      }
      "drive_suppression" => {
        let id = id_at(effect, "feature").unwrap_or(0)
        if !table.suppressed().contains(id) {
          unruly("rule feature is gone")
        }
        self.switch_features(Map([(id, is_true(effect, "value"))]))
      }
      _ => later.push((name, effect, unit))
    }
  }
  let table = self.table()
  for one in later {
    let (name, effect, unit) = one
    if !table.allowed(effect, unit) {
      unruly("rule `\{name}` restricts the final value")
    }
  }
  done
}

///|
fn Design::configurations_columns(
  self : Design,
) -> Array[Column] raise DesignError {
  guard parse(self.text) is Object(root) else { return [] }
  configs_of(root).columns()
}

///|
/// Raises when the expression of a parameter comes back to it.
fn Table::check_drive(
  self : Table,
  parameter : String,
  expression : String,
) -> Unit raise DesignError {
  let todo = @expr.references(expression)
  let seen : Set[String] = Set([])
  while todo.pop() is Some(name) {
    if name == parameter {
      unruly("drive for `\{parameter}` creates a parameter cycle")
    }
    guard !seen.contains(name) else { continue }
    seen.insert(name)
    if self.param(name) is Some(i) {
      todo.append(@expr.references(self.params[i].expr))
    } else if self.input(name) is Some(named) {
      todo.append(@expr.references(named.input.expr))
    }
  }
}

///|
/// After a parameter was changed by hand: the rules that suppress a feature and read what
/// changed do so, and those that ask for it must hold (`apply_suppression_rules`,
/// `check_edit_limits`). `before` is the table before the change.
fn Design::rules_after_edit(
  self : Design,
  before : Table,
) -> Unit raise DesignError {
  let rules = self.rules().filter(enabled)
  if rules.is_empty() {
    return
  }
  let table = self.table()
  let changed : Set[String] = Set([])
  for name, value in table.values {
    guard before.values.get(name) is Some(old) &&
      near(old.v, value.v) &&
      old.len == value.len &&
      old.ang == value.ang else {
      changed.insert(name)
      continue
    }
  }
  for name in before.values.keys() {
    if !table.values.contains(name) {
      changed.insert(name)
    }
  }
  let off = table.suppressed()
  let switched : Map[UInt64, Bool] = Map([])
  if !changed.is_empty() {
    for rule in rules {
      let effect = effect_of(rule)
      guard text_at(effect, "type") == "drive_suppression" else { continue }
      let reads = rule_reads(rule).iter().any(name => changed.contains(name)) ||
        conditions_in(rule)
        .iter()
        .any(c => {
          text_at(c, "type") == "suppression" &&
          switched.contains(id_at(c, "feature").unwrap_or(0))
        })
      guard reads &&
        (table.holds(rule.get("condition"), length_unit(rule), off) catch {
          _ => false
        }) &&
        id_at(effect, "feature") is Some(id) &&
        off.get(id) is Some(now) &&
        now != is_true(effect, "value") else {
        continue
      }
      off[id] = !now
      switched[id] = !now
    }
  }
  if !switched.is_empty() {
    self.switch_features(switched)
    self.give_back_names(Some(switched))
  }
  let table = self.table()
  for rule in rules {
    let effect = effect_of(rule)
    guard is_true(rule, "enforce_on_edit") &&
      text_at(effect, "type") is ("parameter_range" | "allow_parameter_values") else {
      continue
    }
    let name = text_at(rule, "name")
    let unit = length_unit(rule)
    let held = table.holds(rule.get("condition"), unit, table.suppressed()) catch {
      e => unruly("rule `\{name}`: \{e.to_string()}")
    }
    if held && !table.allowed(effect, unit) {
      unruly("rule `\{name}` restricts the final value")
    }
  }
}

///|
/// Features of which the table has one at a time may ask for the same name for their bodies: the
/// one that is there gets it. `scope` limits this to pairs with a feature that was switched
/// (`restore_active_configuration_body_names`).
fn Design::give_back_names(
  self : Design,
  scope : Map[UInt64, Bool]?,
) -> Unit raise DesignError {
  let root = self.root()
  let configs = configs_of(root)
  let driven : Set[UInt64] = Set([])
  for column in configs.columns() {
    match column {
      Suppress(id) => driven.insert(id)
      SuppressFolder(id) =>
        for item in configs.held(id, lists=["features"]) {
          if id_at(item, "id") is Some(id) {
            driven.insert(id)
          }
        }
      _ => ()
    }
  }
  for rule in self.rules() {
    if enabled(rule) &&
      text_at(effect_of(rule), "type") == "drive_suppression" &&
      id_at(effect_of(rule), "feature") is Some(id) {
      driven.insert(id)
    }
  }
  if driven.length() < 2 {
    return
  }
  let all = features_of(root)
  let limit = match whole(root.get("marker")) {
    Some(n) if root.contains("marker") => Int32::min(n.to_int(), all.length())
    _ => all.length()
  }
  let id = (f : Map[String, Json]) => id_at(f, "id").unwrap_or(0)
  let has = (f : Map[String, Json], lists : Array[String], name : String) => {
    lists.iter().any(list => texts_at(f, list).contains(name))
  }
  let names = ["body_names", "kept_names"]
  let asked = ["requested_body_names", "requested_kept_names"]
  let inside = (f : Map[String, Json]) => {
    scope.map_or(true, s => s.contains(id(f)))
  }
  let claimed : Set[String] = Set([])
  let updates = []
  for f in all[:limit] {
    if is_true(f, "suppressed") ||
      !driven.contains(id(f)) ||
      is_text(f, "type", "import") {
      continue
    }
    for k, list in asked {
      let wanted = texts_at(f, list)
      guard !wanted.is_empty() else { continue }
      let now = texts_at(f, names[k])
      while now.length() < wanted.length() {
        now.push("")
      }
      let mut new = false
      for i, name in wanted {
        let name = name.trim().to_owned()
        guard name != "" && now[i] != name && !claimed.contains(name) else {
          continue
        }
        let peer = all
          .iter()
          .any(o => {
            id(o) != id(f) &&
            is_true(o, "suppressed") &&
            driven.contains(id(o)) &&
            (inside(f) || inside(o)) &&
            (has(o, names, name) || has(o, asked, name))
          })
        let taken = all[:limit]
          .iter()
          .any(o => {
            id(o) != id(f) && !is_true(o, "suppressed") && has(o, names, name)
          })
        if peer && !taken {
          now[i] = name
          claimed.insert(name)
          new = true
        }
      }
      if new {
        updates.push((f, names[k], now))
      }
    }
  }
  guard !updates.is_empty() else { return }
  for update in updates {
    let (f, list, now) = update
    f[list] = Json::array(now.map(name => Json::string(name)))
  }
  self.take_root(root)
}

///|
/// Add a rule, or put it in the place of the one with its id.
pub fn Design::put_rule(self : Design, rule : Json) -> Unit raise DesignError {
  check_rule(rule)
  guard rule is Object(rule) else { return }
  self.reconfigure((configs, table) => {
    let rules = own_list(configs.table, "rules")
    let id = text_at(rule, "id")
    let at = rules.search_by(r => r is Object(r) && text_at(r, "id") == id)
    let rule = rule.copy()
    if !rule.contains("length_unit") {
      let old = match at {
        Some(i) if rules[i] is Object(old) => length_unit(old)
        _ => None
      }
      rule["length_unit"] = Json::string(old.unwrap_or(table.units))
    }
    if !rule.contains("enabled") {
      rule["enabled"] = true
    }
    if rule.get("enforce_on_edit") is Some(False) {
      rule.remove("enforce_on_edit")
    }
    match at {
      Some(i) => rules[i] = Json::object(rule)
      None => {
        if rules.length() >= MAX_RULES {
          raise Invalid("too many rules")
        }
        rules.push(Json::object(rule))
      }
    }
  })
}

///|
/// Delete the rule `id`, or move it to a place among the others, from 0.
pub fn Design::move_rule(
  self : Design,
  id : String,
  to : Int32?,
) -> Unit raise DesignError {
  self.reconfigure((configs, _) => {
    let rules = own_list(configs.table, "rules")
    guard rules.search_by(r => r is Object(r) && text_at(r, "id") == id)
      is Some(i) else {
      raise Invalid("unknown rule")
    }
    if to is Some(to) && (to < 0 || to >= rules.length()) {
      raise Invalid("valid index required")
    }
    let rule = rules.remove(i)
    if to is Some(to) {
      rules.insert(to, rule)
    }
  })
}
