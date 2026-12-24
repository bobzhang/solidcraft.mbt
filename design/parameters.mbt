// A dimension's value is kept twice: in the sketch, and as the parameter of the design
// it is named after, which is the one that counts (`Document::apply_dimension_values`
// in `crates/doc/src/document.rs`). So a changed dimension changes its parameter too,
// as typing a new value in SolidCraft does.

///|
/// A parameter of the design, and where its expression is.
priv struct Written {
  expr : String
  place : Span
}

///|
/// The parameter `name`.
fn Design::parameter(self : Design, name : String) -> Written? {
  guard field(self.text, past_spaces(self.text, 0), "params") is Some(list) else {
    return None
  }
  for item in items(self.text, list.start) {
    if self.string_at(item, "name") is Some((found, _)) &&
      found == name &&
      self.string_at(item, "expr") is Some((expr, place)) {
      return Some({ expr, place, })
    }
  }
  None
}

///|
/// The field `name` of the object in `place`, when it is a string.
fn Design::string_at(
  self : Design,
  place : Span,
  name : String,
) -> (String, Span)? {
  guard self.text[place.start] == '{' &&
    field(self.text, place.start, name) is Some(value) &&
    self.value(value) is Some(String(text)) else {
    return None
  }
  Some((text, value))
}

///|
fn Design::value(self : Design, place : Span) -> Json? {
  Some(parse(self.text[place.start:place.end].to_owned())) catch {
    _ => None
  }
}

///|
/// Has the table of configurations a column for the parameter `name`.
fn Design::configured(self : Design, name : String) -> Bool {
  guard field(self.text, past_spaces(self.text, 0), "configs") is Some(table) &&
    self.text[table.start] == '{' &&
    field(self.text, table.start, "columns") is Some(columns) &&
    self.value(columns) is Some(columns) else {
    return false
  }
  let left = [columns]
  while left.pop() is Some(value) {
    match value {
      String(s) => if s == name { return true }
      Array(items) => left.append(items)
      Object(fields) =>
        for item in fields.values() {
          left.push(item)
        }
      _ => ()
    }
  }
  false
}

///|
/// The values that dimensions take from parameters, by the parameter's name.
fn parameter_values(
  sketch : @sketch.Sketch,
) -> Map[String, @sketch.ConstraintKind] raise DesignError {
  let out : Map[String, @sketch.ConstraintKind] = Map([])
  for c in sketch.constraints {
    if c.param is Some(name) && !c.driven && c.kind.value() is Some(value) {
      if out.get(name) is Some(other) && other.value() != Some(value) {
        raise Invalid("two dimensions give `\{name}` different values")
      }
      out[name] = c.kind
    }
  }
  out
}

///|
/// The new expressions of the parameters whose dimensions `new` has other values for
/// than `old`. Refused where the value is not simply written there: a formula, or a
/// configuration, would be lost or would win.
fn Design::parameter_changes(
  self : Design,
  old : @sketch.Sketch,
  new : @sketch.Sketch,
) -> Map[String, String] raise DesignError {
  let changes = Map([])
  // A file may say two things of one parameter: then every value of it is a change.
  let before = parameter_values(old) catch { _ => Map([]) }
  for name, kind in parameter_values(new) {
    guard kind.value() is Some(value) else { continue }
    if before.get(name) is Some(was) &&
      was.value() == Some(value) &&
      was.is_angle() == kind.is_angle() {
      continue
    }
    guard self.parameter(name) is Some(parameter) else {
      raise Invalid(
        "a dimension has the parameter `\{name}`, which is not there",
      )
    }
    if !@expr.is_literal(parameter.expr) {
      raise Invalid(
        "the value of `\{name}` comes from its formula `\{parameter.expr}`, so it can't be changed in the sketch",
      )
    }
    if self.configured(name) {
      raise Invalid(
        "the value of `\{name}` comes from the design's configurations, so it can't be changed in the sketch",
      )
    }
    changes[name] = expression(name, value, kind.is_angle())
  }
  changes
}

///|
/// A length in millimetres or an angle in radians, as an expression.
fn expression(
  name : String,
  value : Double,
  angle : Bool,
) -> String raise DesignError {
  let (kind, shown, unit) = if angle {
    let degrees = @expr.reported_value(@expr.Value::angle(value))
    (@expr.Kind::Angle, @expr.round_reported(degrees), "deg")
  } else {
    (@expr.Kind::Length, value, "mm")
  }
  let number = @jsontext.number(shown)
  let number = match number.strip_suffix(".0") {
    Some(whole) => whole.to_owned()
    None => number
  }
  let text = "\{number} \{unit}"
  let read = @expr.eval_with(text, _ => raise @expr.ExprError("")).to_kind(kind) catch {
    _ => raise Invalid("`\{name}` can't have the value \{text}")
  }
  // Rounding degrees is all that may differ.
  if !((read - value).abs() <= 1.0e-10 * value.abs()) {
    raise Invalid("`\{name}` can't have the value \{text}")
  }
  text
}
