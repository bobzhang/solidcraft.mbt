// Changing the parameters of a design. Ported from `crates/doc/src/params.rs`,
// `crates/doc/src/document.rs` (`set_param`) and `crates/doc/src/text_params.rs`
// (`set_text_param`).
//
// Each change is made in the text of the design and tried there: when it is refused,
// the design stays as it was. Groups of parameters are kept, but not made or changed.

///|
/// Longest expression, text and comment, in bytes of UTF-8.
const MAX_TEXT : Int32 = 4096

///|
fn too_long(text : String) -> Bool {
  text.length() > MAX_TEXT || @utf8.encode(text).length() > MAX_TEXT
}

///|
fn Design::edits(self : Design) -> Edits {
  {
    places: Places::new(self.text),
    changes: [],
    ordered: self.archive is Some(_),
  }
}

///|
/// The place `path` leads to from the whole design.
fn Edits::find(
  self : Edits,
  path : ArrayView[@inputs.Step],
) -> Span raise DesignError {
  match self.places.at(self.places.root(), path) {
    Some(place) => place
    None => raise Invalid("damaged design: a parameter is not where it was")
  }
}

///|
/// Give the field `name` of the object at `path` a value, whether it is there or not.
fn Edits::set_field(
  self : Edits,
  path : ArrayView[@inputs.Step],
  name : String,
  value : Json,
) -> Unit raise DesignError {
  let object = self.find(path)
  match self.places.field(object, name) {
    Some(place) => self.put(place, value)
    None => self.add_fields(object, [(name, value)])
  }
}

///|
/// Add values to the list `name` of the design, which may not be there yet.
fn Edits::add_items(
  self : Edits,
  name : String,
  values : ArrayView[Json],
) -> Unit raise DesignError {
  match self.places.field(self.places.root(), name) {
    Some(list) => self.append(list, values)
    None => self.set_field([], name, Json::array(values.to_owned()))
  }
}

///|
/// The design with the changes made, not yet taken over.
fn Design::with_edits(self : Design, edits : Edits) -> Design raise DesignError {
  self.with_text(spliced(self.text, edits.changes))
}

///|
/// Raises for a design whose parameters can't be changed here.
fn Design::check_open(
  self : Design,
  table : Table,
  units~ : Bool = true,
) -> Unit raise DesignError {
  // Formats 70 and 78 rename the parameters that are called as a unit is now.
  if units && self.format < 78 {
    for p in table.params {
      if @expr.is_reserved(p.name) {
        raise Invalid(
          "the parameter `\{p.name}` of this older design has the name of a unit: SolidCraft renames it when it opens the design and saves it again",
        )
      }
    }
  }
  if table.document.get("configs") is Some(Object(configs)) &&
    configs.get("rules") is Some(Array(rules)) &&
    rules.any(rule => !(rule is Object({ "enabled": False, .. }))) {
    raise Invalid(
      "the design's configurations have rules that go with its parameters, which only SolidCraft follows",
    )
  }
}

///|
/// Raises for a design a later version of SolidCraft saved, in which a parameter may be
/// used at places that nobody knows here.
fn Design::check_places(self : Design) -> Unit raise DesignError {
  if self.newer {
    raise Invalid(
      "a later version of SolidCraft saved this design: it may use the parameter where this version doesn't look",
    )
  }
}

///|
/// The names of the design's namespaces, `a` and `a.b`.
fn Table::namespaces(self : Table) -> Array[String] {
  guard self.document.get("user_parameter_groups")
    is Some(Object({ "groups": Array(groups), .. })) else {
    return []
  }
  let found : Map[UInt64, (String, UInt64?)] = Map([])
  for group in groups {
    if group is Object(group) &&
      group.get("namespace") is Some(True) &&
      group.contains("id") &&
      whole(group.get("id")) is Some(id) {
      let parent = if group.get("parent") is Some(Number(_) as parent) {
        whole(Some(parent))
      } else {
        None
      }
      found[id] = (text_at(group, "name"), parent)
    }
  }
  let out = []
  for id, _ in found {
    let parts = []
    let mut at = Some(id)
    while at is Some(id) &&
          found.get(id) is Some((name, parent)) &&
          parts.length() < 64 {
      parts.push(name)
      at = parent
    }
    if at is None {
      parts.rev_in_place()
      out.push(parts.join("."))
    }
  }
  out
}

///|
/// Raises when no parameter can be called `name`. Whether one is, is not looked at.
fn Table::check_name(self : Table, name : String) -> Unit raise DesignError {
  let namespaces = self.namespaces()
  if name.contains_char('.') {
    let parts = name.split(".").to_array()
    if @utf8.encode(name).length() > 64 ||
      !@expr.parameter_path(name) ||
      parts.any(part => @expr.is_reserved(part.to_owned())) ||
      namespaces.contains(name) {
      raise Invalid("invalid or reserved parameter path `\{name}`")
    }
    let prefix = parts[:parts.length() - 1].to_owned().join(".")
    if !namespaces.contains(prefix) {
      raise Invalid("unknown parameter namespace `\{prefix}`")
    }
    return
  }
  if !@expr.is_name_shaped(name) {
    raise Invalid(
      "`\{name}` is not a valid parameter name (letters, digits and _, starting with a letter)",
    )
  }
  if @utf8.encode(name).length() > 64 {
    raise Invalid("parameter names are at most 64 characters")
  }
  match @expr.reserved_kind(name) {
    Some("constant") =>
      raise Invalid("`\{name}` is a constant, so it cannot be a parameter name")
    Some(kind) =>
      raise Invalid(
        "`\{name}` is a \{kind} name, so it cannot be a parameter name",
      )
    None => ()
  }
  if namespaces.contains(name) {
    raise Invalid("`\{name}` names a namespace")
  }
}

///|
/// Is `text`, typed for a text parameter, built from other parameters.
fn Table::builds_text(self : Table, text : String) -> Bool {
  @paramtext.is_built(text) &&
  (
    !text.contains_char('.') ||
    @paramtext.references(text)
    .iter()
    .all(name => {
      !name.contains_char('.') ||
      (try self.check_name(name) catch {
        _ => false
      } noraise {
        _ => true
      })
    })
  )
}

///|
/// Changes to the parameters being gathered: what is new in the list of parameters is
/// added at once, at the end.
priv struct Draft {
  design : Design
  table : Table
  edits : Edits
  added : Array[Json]
  added_texts : Array[Json]
  /// New comments of inputs and driven dimensions, by name.
  comments : Map[String, String]
  /// The names that are given another expression or text.
  changed : Array[String]
}

///|
fn Design::draft(
  self : Design,
  units~ : Bool = true,
) -> Draft raise DesignError {
  self.settle()
  let table = self.table()
  self.check_open(table, units~)
  {
    design: self,
    table,
    edits: self.edits(),
    added: [],
    added_texts: [],
    comments: Map([]),
    changed: [],
  }
}

///|
/// The design with the changes, as they are.
fn Draft::made(self : Draft) -> Design raise DesignError {
  if !self.added.is_empty() {
    self.edits.add_items("params", self.added)
  }
  if !self.added_texts.is_empty() {
    self.edits.add_items("text_params", self.added_texts)
  }
  if !self.comments.is_empty() {
    let comments = self.table.comments.copy()
    for name, comment in self.comments {
      if comment == "" {
        comments.remove(name)
      } else {
        comments[name] = comment
      }
    }
    self.write_comments(comments)
  }
  self.design.with_edits(self.edits)
}

///|
/// The design with the changes, whose names must all have a value, and nothing an error
/// it did not have.
fn Draft::tried(self : Draft) -> Design raise DesignError {
  let next = self.made()
  let table = next.table()
  for name in self.changed {
    if table.errors.get(name) is Some(error) {
      raise Invalid("parameter `\{name}`: \{error}")
    }
  }
  for name, error in table.errors {
    if !self.table.errors.contains(name) {
      raise Invalid("parameter `\{name}`: \{error}")
    }
  }
  for p in table.texts {
    if p.built && self.changed.contains(p.name) {
      let _ = table.text_value(p) catch {
        why => raise Invalid("parameter `\{p.name}`: \{why.message()}")
      }
    }
  }
  if table.timeline().first is Some(why) {
    raise Invalid(why)
  }
  next.own_loop(table)
  next
}

///|
/// Take the changes over and let the sketches follow.
fn Draft::done(self : Draft) -> Followed raise DesignError {
  let next = self.tried()
  let followed = next.follow(self.table)
  self.design.become(next)
  followed
}

///|
fn check_expression(expression : String) -> Unit raise DesignError {
  if too_long(expression) {
    raise Invalid("expression too long")
  }
  if expression.trim().is_empty() {
    raise Invalid("empty expression")
  }
}

///|
fn check_comment(comment : String?) -> Unit raise DesignError {
  if comment is Some(comment) && too_long(comment) {
    raise Invalid("comment too long")
  }
}

///|
/// Give the text parameter `name`, there or new, a text as typed.
fn Draft::set_text(
  self : Draft,
  name : String,
  text : String,
  comment : String?,
) -> Unit raise DesignError {
  let table = self.table
  let there = table.text(name)
  if there is None {
    table.check_name(name)
  }
  if too_long(text) {
    raise Invalid("text too long")
  }
  check_comment(comment)
  let built = table.builds_text(text)
  let text = if built {
    text.trim().to_owned()
  } else {
    @paramtext.unquote(text)
  }
  self.changed.push(name)
  match there {
    Some(i) => {
      let path : Array[@inputs.Step] = [Key("text_params"), At(i)]
      let place = self.edits.find(path)
      let new = []
      let set = (field, value) => {
        match self.edits.places.field(place, field) {
          Some(old) => self.edits.put(old, value)
          None => new.push((field, value))
        }
      }
      set("text", Json::string(text))
      if built != table.texts[i].built {
        set("built", Json::boolean(built))
      }
      if comment is Some(comment) && comment != table.texts[i].comment {
        set("comment", Json::string(comment))
      }
      self.edits.add_fields(place, new)
    }
    None => {
      if table.has(name) {
        raise Invalid("`\{name}` is a number parameter")
      }
      self.check_room()
      let param : @paramtext.TextParam = {
        name,
        text,
        built,
        comment: comment.unwrap_or(""),
      }
      self.added_texts.push(param.to_json())
    }
  }
}

///|
fn Draft::check_room(self : Draft) -> Unit raise DesignError {
  if self.table.params.length() +
    self.table.texts.length() +
    self.added.length() +
    self.added_texts.length() >=
    MAX_PARAMS {
    raise Invalid("too many parameters")
  }
}

///|
/// Give the parameter `name` an expression: an input of a feature, a stored parameter,
/// or a new one of the user, which takes the unit of its value among `values` when none
/// is given.
fn Draft::set(
  self : Draft,
  name : String,
  expression : String,
  unit : String?,
  comment : String?,
  values : Map[String, @expr.Value],
) -> Unit raise DesignError {
  let table = self.table
  if table.is_driven(name) {
    raise Invalid(
      "`\{name}` is a read-only driven dimension parameter and cannot be edited",
    )
  }
  if table.unknown.get(name) is Some(why) {
    raise Invalid(why)
  }
  if table.input(name) is Some(named) {
    check_expression(expression)
    check_comment(comment)
    self.changed.push(name)
    let expr = table.with_design_unit(expression, named.input.kind)
    self.set_input(named, expr)
    if comment is Some(comment) {
      self.comments[name] = comment
    }
    return
  }
  let as_text = unit.map(@paramtext.is_text_unit)
  match (as_text, table.text(name)) {
    (Some(true), _) | (None, Some(_)) =>
      return self.set_text(name, expression, comment)
    (Some(false), Some(_)) => raise Invalid("`\{name}` is a text parameter")
    _ => ()
  }
  let there = table.param(name)
  if there is None {
    table.check_name(name)
  }
  check_expression(expression)
  if unit is Some(unit) && @expr.unit_problem(unit) is Some(why) {
    raise Invalid(why)
  }
  check_comment(comment)
  if table.has(name) && there is None {
    raise Invalid("`\{name}` is a feature's parameter")
  }
  self.changed.push(name)
  let expr = expression.trim().to_owned()
  let unit = unit.map(unit => unit.trim().to_owned())
  match there {
    Some(i) => {
      let had = table.params[i]
      let place = self.edits.find([Key("params"), At(i)])
      let new = []
      let set = (field, was, now) => {
        if now != was {
          match self.edits.places.field(place, field) {
            Some(old) => self.edits.put(old, Json::string(now))
            None => new.push((field, Json::string(now)))
          }
        }
      }
      set("expr", had.expr, expr)
      set("unit", had.unit, unit.unwrap_or(had.unit))
      set("comment", had.comment, comment.unwrap_or(had.comment))
      self.edits.add_fields(place, new)
    }
    None => {
      self.check_room()
      let unit = match unit {
        Some(unit) => unit
        None => infer_unit(values, expr, table.units)
      }
      let param = Map([
        ("name", Json::string(name)),
        ("expr", Json::string(expr)),
        ("unit", Json::string(unit)),
      ])
      if comment is Some(comment) && comment != "" {
        param["comment"] = Json::string(comment)
      }
      param["model"] = Json::boolean(false)
      self.added.push(Json::object(param))
    }
  }
}

///|
/// Write an input of a feature.
fn Draft::set_input(
  self : Draft,
  named : Named,
  expr : String,
) -> Unit raise DesignError {
  let input = named.input
  if expr == input.expr {
    return
  }
  if named.halved {
    raise Invalid(
      "`\{named.name}` is kept as half of it in a design from before format 62: save the design with SolidCraft first",
    )
  }
  let path : Array[@inputs.Step] = [Key("features"), At(named.feature)]
  path.append(input.path)
  if input.stored {
    self.edits.put(self.edits.find(path), Json::string(expr))
    return
  }
  // The input has its usual value, which the file doesn't say.
  guard path.pop() is Some(Key(name)) &&
    self.edits.places.at(self.edits.places.root(), path) is Some(object) &&
    self.edits.places.text[object.start] == '{' else {
    raise Invalid(
      "`\{named.name}` has its usual value, and this version can't write another where the file has none",
    )
  }
  self.edits.add_fields(object, [(name, Json::string(expr))])
}

///|
/// Write the comments of inputs and driven dimensions, which are kept by name.
fn Draft::write_comments(
  self : Draft,
  comments : Map[String, String],
) -> Unit raise DesignError {
  if comments != self.table.comments {
    let value : Json = Json::object(
      comments.map((_, comment) => Json::string(comment)),
    )
    self.edits.set_field([], "param_comments", sorted(value))
  }
}

///|
/// Change the parameter `name`, of whatever kind, or add it as one of the user. A new
/// one without a unit takes that of its value. Refused when the result has no value.
///
/// The sketches that read it, straight or through other parameters, take the new value
/// and are solved again.
pub fn Design::set_parameter(
  self : Design,
  name : String,
  expression : String,
  unit? : String,
  comment? : String,
) -> Followed raise DesignError {
  let draft = self.draft()
  draft.set(name, expression, unit, comment, draft.table.values)
  draft.done()
}

///|
/// Change parameters that are there, all at once: their expressions may read each other
/// whatever their order. Nothing changes when one is refused.
pub fn Design::change_parameters(
  self : Design,
  changes : ArrayView[(String, String)],
) -> Followed raise DesignError {
  if changes.length() > 500 {
    raise Invalid("too many parameter changes")
  }
  let draft = self.draft()
  let seen = Map([])
  for change in changes {
    let (name, expression) = change
    if seen.contains(name) {
      raise Invalid("duplicate parameter `\{name}`")
    }
    seen[name] = ()
    if !draft.table.has(name) {
      raise Invalid("unknown parameter `\{name}`")
    }
    draft.set(name, expression, None, None, draft.table.values)
  }
  draft.done()
}

///|
/// Set the comment of a parameter; an empty one takes it away.
pub fn Design::set_comment(
  self : Design,
  name : String,
  comment : String,
) -> Unit raise DesignError {
  self.comment_on(name, comment, self.draft())
}

///|
fn Design::comment_on(
  self : Design,
  name : String,
  comment : String,
  draft : Draft,
) -> Unit raise DesignError {
  check_comment(Some(comment))
  let table = draft.table
  if table.param(name) is Some(i) {
    draft.edits.set_field(
      [Key("params"), At(i)],
      "comment",
      Json::string(comment),
    )
  } else if table.text(name) is Some(i) {
    draft.edits.set_field(
      [Key("text_params"), At(i)],
      "comment",
      Json::string(comment),
    )
  } else if table.has(name) {
    draft.comments[name] = comment
  } else {
    raise Invalid("unknown parameter `\{name}`")
  }
  self.become(draft.made())
}

///|
/// Mark a parameter as a favourite, or not.
pub fn Design::set_favorite(
  self : Design,
  name : String,
  on : Bool,
) -> Unit raise DesignError {
  let draft = self.draft()
  if !draft.table.has(name) {
    raise Invalid("unknown parameter `\{name}`")
  }
  draft.set_favorites([(name, on)])
  self.become(draft.made())
}

///|
/// Write the list of favourites anew, in order, as the original keeps it.
fn Draft::set_favorites(
  self : Draft,
  marks : ArrayView[(String, Bool)],
) -> Unit raise DesignError {
  let names = Map([])
  for name in self.table.favorites {
    names[name] = ()
  }
  for mark in marks {
    if mark.1 {
      names[mark.0] = ()
    } else {
      names.remove(mark.0)
    }
  }
  self.write_favorites(names.keys().to_array())
}

///|
fn Draft::write_favorites(
  self : Draft,
  names : Array[String],
) -> Unit raise DesignError {
  names.sort_by((a, b) => a.lexical_compare(b))
  names.dedup()
  if names != self.table.favorites {
    self.edits.set_field(
      [],
      "favorites",
      Json::array(names.map(name => Json::string(name))),
    )
  }
}
