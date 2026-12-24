// The parameters of a design: those the user made, those dimensions have, the named
// inputs of features, and what named driven dimensions measure. Ported from
// `crates/doc/src/params.rs`.
//
// The original keeps a design as values of its own types. Here they are read from the
// design's JSON each time its text has changed.

///|
/// Where a parameter comes from.
#derive(Eq, Debug)
pub(all) enum Source {
  /// The user made it.
  User
  /// It is the value of a sketch's dimension.
  Dimension
  /// What a driven dimension measures: it can't be changed.
  Driven
  /// It is an input of a feature.
  Input
}

///|
/// A row of the parameters table.
#derive(Debug)
pub struct Parameter {
  name : String
  expression : String
  /// Its unit, `text` for a text.
  unit : String
  /// Millimetres for a length and degrees for an angle, whatever the unit.
  value : Double?
  /// The value in its unit.
  display_value : Double?
  /// Why it has no value.
  error : String?
  comment : String
  source : Source
  /// The feature it is an input of, or whose sketch has the dimension.
  feature : String?
  /// What the feature calls the input.
  input : String?
  favorite : Bool
  /// What a text parameter comes to.
  text : String?
}

///|
priv struct Stored {
  name : String
  expr : String
  unit : String
  comment : String
  model : Bool
}

///|
/// A feature of the timeline, as far as its parameters go.
priv struct Holder {
  name : String
  /// The feature's JSON.
  saved : Map[String, Json]
  /// Its numeric inputs in order, with the ones that place it among them.
  inputs : Array[@inputs.Input]
  /// The names of the inputs that are values, in their order.
  names : Array[String]
}

///|
/// An input of a feature that has a name.
priv struct Named {
  name : String
  feature : Int32
  input : @inputs.Input
  /// The gap of a hem from before format 62, which means twice what the file says.
  halved : Bool
}

///|
priv struct Table {
  document : Map[String, Json]
  units : String
  params : Array[Stored]
  texts : Array[@paramtext.TextParam]
  features : Array[Holder]
  named : Array[Named]
  driven : Array[DrivenParameter]
  comments : Map[String, String]
  favorites : Array[String]
  /// The names of inputs of features that can't be read, and why.
  unknown : Map[String, String]
  values : Map[String, @expr.Value]
  errors : Map[String, String]
}

///|
/// A design has no more parameters.
const MAX_PARAMS : Int32 = 100000

///|
/// The unit of the design's bare lengths, in millimetres.
fn doc_len(units : String) -> Double {
  match @expr.unit_info(units) {
    Some((Length, scale)) => scale
    _ => 1.0
  }
}

///|
fn text_at(fields : Map[String, Json], name : String) -> String {
  match fields.get(name) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
/// The list a field of the design holds: empty when there is no such field.
fn list_at(
  fields : Map[String, Json],
  name : String,
) -> Array[Json] raise DesignError {
  match fields.get(name) {
    None => []
    Some(Array(items)) => items
    Some(_) => raise Invalid("damaged design: `\{name}` is not a list")
  }
}

///|
fn names_in(items : Array[Json]) -> Array[String] raise DesignError {
  items.map(item => {
    match item {
      String(name) => name
      _ => raise Invalid("damaged design: a parameter's name is no text")
    }
  })
}

///|
/// The parameters of the design as its text is now.
fn Design::table(self : Design) -> Table raise DesignError {
  if self.table is Some(table) {
    return table
  }
  guard parse(self.text) is Object(fields) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let params = []
  for i, item in list_at(fields, "params") {
    guard item is Object(param) &&
      param.get("name") is Some(String(name)) &&
      param.get("expr") is Some(String(expr)) &&
      param.get("unit") is Some(String(unit)) else {
      raise Invalid("damaged design: parameter \{i + 1} is not whole")
    }
    params.push({
      name,
      expr,
      unit,
      comment: text_at(param, "comment"),
      model: param.get("model") is Some(True),
    })
  }
  let texts = []
  for i, item in list_at(fields, "text_params") {
    texts.push(
      @paramtext.TextParam::read(item) catch {
        _ =>
          raise Invalid("damaged design: text parameter \{i + 1} is not whole")
      },
    )
  }
  if params.length() + texts.length() > MAX_PARAMS {
    raise Invalid("document too large")
  }
  let unknown = Map([])
  let features = []
  let named = []
  for at, feature in list_at(fields, "features") {
    guard feature is Object(saved) else {
      raise Invalid("damaged design: feature \{at + 1} is not whole")
    }
    let names = names_in(list_at(saved, "param_names"))
    let name = text_at(saved, "name")
    let inputs = @inputs.inputs(feature) catch {
      why => {
        for input in names {
          unknown[input] = "`\{input}` is an input of `\{name}`, which can't be read: \{why}"
        }
        []
      }
    }
    let values = inputs.filter(input => input.role is Value)
    for i, name in names {
      if name != "" && values.get(i) is Some(input) {
        // The hem's gap was its inner radius (`format/v62/sheet-hem-gap.rs`).
        let halved = self.format < 62 &&
          input.path[:] is [Key("gap")] &&
          text_at(saved, "type") == "sheet_hem"
        let input = if halved {
          { ..input, expr: "2 * (\{input.expr})", }
        } else {
          input
        }
        named.push({ name, feature: at, input, halved, })
      }
    }
    features.push({ name, saved, inputs, names, })
  }
  unknown.remove("")
  let comments = Map([])
  if fields.get("param_comments") is Some(Object(items)) {
    for name, comment in items {
      if comment is String(comment) {
        comments[name] = comment
      }
    }
  }
  let table = {
    document: fields,
    units: match fields.get("units") {
      Some(String(units)) => units
      _ => "mm"
    },
    params,
    texts,
    features,
    named,
    driven: self.driven_parameters(fields, features),
    comments,
    favorites: names_in(list_at(fields, "favorites")),
    unknown,
    values: Map([]),
    errors: Map([]),
  }
  table.evaluate()
  self.table = Some(table)
  table
}

///|
/// The unit of the design's lengths, as its file has it: `mm` when it names none, or none that
/// is known.
pub fn Design::units(self : Design) -> String raise DesignError {
  @expr.length_unit_or_mm(self.table().units)
}

///|
/// The unit of a named length that is not a bare number: the design's length unit when
/// that is not mm.
fn Table::input_unit(self : Table) -> String? {
  let units = self.units.trim().to_owned()
  if @expr.unit_info(units) is Some((Length, _)) && units != "mm" {
    Some(units)
  } else {
    None
  }
}

///|
/// Every parameter with its unit, for evaluation: the stored ones, then the inputs. A
/// bare number stored in an input is mm; anything else that comes out without a unit is
/// in the design's units.
fn Table::defs(self : Table) -> Array[@expr.ParamDef] {
  let out : Array[@expr.ParamDef] = self.params.map(p => {
    name: p.name,
    expr: p.expr,
    unit: p.unit,
  })
  let unit = self.input_unit()
  for named in self.named {
    let expr = named.input.expr
    let unit = match (named.input.kind, unit) {
      (Length, Some(unit)) if !@expr.is_literal(expr) => unit
      (kind, _) => kind.default_unit()
    }
    out.push({ name: named.name, expr, unit, })
  }
  out
}

///|
/// Work out `values` and `errors`, with the driven dimensions as the sketches have
/// them.
fn Table::evaluate(self : Table) -> Unit {
  let driven = Map([])
  let unavailable = self.unknown.copy()
  for d in self.driven {
    let from = "driven dimension `\{d.name}` (from `\{d.sketch}`)"
    if !d.active {
      unavailable[d.name] = "\{from} is unavailable because `\{d.sketch}` is suppressed or rolled back"
    } else if d.value is Some(value) {
      driven[d.name] = value
    } else {
      unavailable[d.name] = "\{from} has no measured value"
    }
  }
  let (values, errors) = @expr.eval_params(
    self.defs(),
    doc_len(self.units),
    driven~,
    unavailable~,
  )
  for name, value in values {
    self.values[name] = value
  }
  for name, error in errors {
    self.errors[name] = error
  }
  for name, error in self.timeline().errors {
    self.values.remove(name)
    self.errors[name] = error
  }
}

///|
fn Table::param(self : Table, name : String) -> Int32? {
  self.params.search_by(p => p.name == name)
}

///|
fn Table::text(self : Table, name : String) -> Int32? {
  self.texts.search_by(p => p.name == name)
}

///|
/// The feature input `name`.
fn Table::input(self : Table, name : String) -> Named? {
  for named in self.named {
    if named.name == name {
      return Some(named)
    }
  }
  None
}

///|
fn Table::is_driven(self : Table, name : String) -> Bool {
  self.driven.any(d => d.name == name)
}

///|
/// Is there a parameter `name`, of any kind.
fn Table::has(self : Table, name : String) -> Bool {
  self.param(name) is Some(_) ||
  self.text(name) is Some(_) ||
  self.features.any(f => f.names.contains(name)) ||
  self.is_driven(name)
}

///|
/// `expr` for an input of `kind`: a typed length that is a bare number means the
/// design's units, and gets that unit written in.
fn Table::with_design_unit(
  self : Table,
  expr : String,
  kind : @expr.Kind,
) -> String {
  // A definition's value reads as the value would: `w = 2` is `w = 2 in`.
  if @expr.definition(expr) is Some((name, right)) &&
    @expr.is_bare_number(right) {
    return "\{name} = \{self.with_design_unit(right, kind)}"
  }
  match self.input_unit() {
    Some(unit) if kind is Length && @expr.is_bare_number(expr) =>
      "\{expr.trim()} \{unit}"
    _ => expr
  }
}

///|
fn look(
  values : Map[String, @expr.Value],
) -> (String) -> @expr.Value raise @expr.ExprError {
  name => {
    match values.get(name) {
      Some(value) => value
      None => raise ExprError("unknown parameter `\{name}`")
    }
  }
}

///|
/// The unit of a new parameter with this expression: a length, area or volume is in the
/// design's units, and a bare number, or what has no kind, is a length.
fn infer_unit(
  values : Map[String, @expr.Value],
  expr : String,
  units : String,
) -> String {
  let kind = @expr.eval_with(expr, look(values)).kind() catch { _ => None }
  match kind {
    Some(Unitless) if !@expr.references(expr).is_empty() => ""
    Some(Unitless) | None => @expr.unit_for_design(Length, units)
    Some(kind) => @expr.unit_for_design(kind, units)
  }
}

///|
/// The parameters of the design as it is now: those of the user and of dimensions in
/// their order, then driven dimensions, inputs of features and texts.
pub fn Design::parameters(self : Design) -> Array[Parameter] raise DesignError {
  self.settle()
  self.table().rows()
}

///|
fn Table::rows(self : Table) -> Array[Parameter] {
  let values = self.values
  let shown = name => {
    values.get(name).map(v => @expr.round_reported(@expr.reported_value(v)))
  }
  let in_unit = (name, unit) => {
    values
    .get(name)
    .map(v => @expr.round_reported(@expr.value_in_unit(v, unit)))
  }
  let row = (name, expression, unit, source : Source) => {
    name,
    expression,
    unit,
    value: shown(name),
    display_value: in_unit(name, unit),
    error: self.errors.get(name),
    comment: self.comments.get(name).unwrap_or(""),
    source,
    feature: None,
    input: None,
    favorite: self.favorites.contains(name),
    text: None,
  }
  let rows = []
  for p in self.params {
    rows.push({
      ..row(p.name, p.expr, p.unit, if p.model { Dimension } else { User }),
      comment: p.comment,
    })
  }
  for d in self.driven {
    let unit = if d.angle { "deg" } else { @expr.length_unit_or_mm(self.units) }
    rows.push({
      ..row(d.name, "(driven)", unit, Driven),
      feature: Some(d.sketch),
      input: Some("Driven Dimension"),
    })
  }
  for named in self.named {
    let kind = named.input.kind
    let value = match values.get(named.name) {
      Some(v) => {
        let v = Some(v.to_kind(kind)) catch { _ => None }
        v.map(v => {
          let v = @expr.Value::of_kind(kind, v)
          @expr.round_reported(@expr.value_in_unit(v, kind.default_unit()))
        })
      }
      None => None
    }
    rows.push({
      ..row(named.name, named.input.expr, kind.default_unit(), Input),
      value,
      display_value: value,
      feature: Some(self.features[named.feature].name),
      input: Some(named.input.label),
    })
  }
  for p in self.texts {
    let (text, error) = try self.text_value(p) catch {
      why => (p.text, Some(why.message()))
    } noraise {
      text => (text, None)
    }
    rows.push({
      ..row(p.name, p.text, "text", User),
      value: None,
      display_value: None,
      comment: p.comment,
      error,
      text: Some(text),
    })
  }
  rows
}

///|
/// What the text `p` comes to.
fn Table::text_value(
  self : Table,
  p : @paramtext.TextParam,
) -> String raise @paramtext.TextError {
  if !p.built {
    return p.text
  }
  @paramtext.text_value(self.texts, p.name, self.values, self.units, has_parameter=name => {
    self.has(name)
  })
}
