// Renaming and removing the parameters of a design. Ported from `rename_param_with`,
// `apply_parameter_rename`, `param_users` and `remove_param` in
// `crates/doc/src/params.rs`.

///|
/// Everything that uses the parameter `name`: parameters, inputs of features,
/// dimensions of sketches and whatever else in the design has an expression.
pub fn Design::parameter_users(
  self : Design,
  name : String,
) -> Array[String] raise DesignError {
  self.settle()
  let table = self.table()
  let out = []
  // The places come in three parts: the configurations', the features' with the rest
  // of each feature, and the others.
  let places = table.places()
  let list = (part : Array[@uses.Place]) => {
    out.append(@uses.users(part, place => reads_name(place, name)))
  }
  list(places.filter(place => place.path[:] is [Key("configs"), ..]))
  let of_features = Map([])
  for place in places {
    if place.path[:] is [Key("features"), At(i), ..] {
      of_features.get_or_init(i, () => []).push(place)
    }
  }
  let of_sketches = Map([])
  for index, saved in self.sketches {
    of_sketches[saved.feature] = index
  }
  let reads = expr => @expr.references(expr).contains(name)
  for p in table.params {
    if p.name != name && reads(p.expr) {
      out.push("parameter \{p.name}")
    }
  }
  for p in table.texts {
    if p.built && p.name != name && @paramtext.references(p.text).contains(name) {
      out.push("parameter \{p.name}")
    }
  }
  for at, feature in table.features {
    let here = of_features.get(at).unwrap_or([])
    let mut slot = 0
    let mut placed = false
    let mut turned = false
    for input in feature.inputs {
      match input.role {
        Value => {
          if reads(input.expr) {
            match feature.names.get(slot) {
              Some(name) if name != "" => out.push("parameter \{name}")
              _ => out.push("\{feature.name} (\{input.label})")
            }
          }
          slot += 1
        }
        Placement =>
          if reads(input.expr) {
            // A direction has no unit.
            if input.kind is Unitless {
              turned = true
            } else {
              placed = true
            }
          }
      }
    }
    list(here.filter(place => place.reads is Text))
    if placed {
      out.push("\{feature.name} (Position)")
    }
    if turned {
      out.push("\{feature.name} (Axis)")
    }
    if of_sketches.get(at) is Some(index) {
      self.sketch_users(table, index, name, out)
    }
    list(here.filter(place => !(place.reads is Text)))
  }
  list(
    places.filter(place => {
      !(place.path[:] is [Key("configs") | Key("features"), ..])
    }),
  )
  out
}

///|
/// The dimensions and other expressions of a sketch that read the parameter `name`.
fn Design::sketch_users(
  self : Design,
  table : Table,
  index : Int32,
  name : String,
  out : Array[String],
) -> Unit raise DesignError {
  let saved = self.sketches[index]
  guard mentions(table.sketch_json(saved), [name]) else { return }
  let sketch = self.sketch(index).sketch
  let mut dimensions = false
  for c in sketch.constraints {
    if c.param is Some(param) && param == name {
      dimensions = true
      out.push("\{saved.name} dimension \{c.id}")
    }
  }
  if !dimensions && sketch.parameters_read().contains(name) {
    out.push("\{saved.name} (an expression in the sketch)")
  }
}

///|
fn Table::sketch_json(self : Table, saved : SavedSketch) -> Json {
  match self.features.get(saved.feature) {
    Some(feature) => feature.saved.get("sketch").unwrap_or(null)
    None => null
  }
}

///|
/// Remove a stored parameter or a text. Refused while something uses it.
pub fn Design::remove_parameter(
  self : Design,
  name : String,
) -> Unit raise DesignError {
  let draft = self.draft()
  let table = draft.table
  let (list, i) = match (table.text(name), table.param(name)) {
    (Some(i), _) => ("text_params", i)
    (None, Some(i)) => ("params", i)
    (None, None) =>
      raise Invalid(
        if table.is_driven(name) {
          "`\{name}` is a driven dimension parameter: delete or edit the sketch dimension instead"
        } else if table.has(name) {
          "`\{name}` is a feature's input: delete or edit the feature instead"
        } else {
          "unknown parameter `\{name}`"
        },
      )
  }
  self.check_places()
  let users = self.parameter_users(name)
  if !users.is_empty() {
    raise Invalid("`\{name}` is used by \{users.join(", ")}")
  }
  let edits = draft.edits
  let place = edits.find([Key(list)])
  edits.take_out(edits.places.items(place.start), i)
  // A group lists its members by name.
  if draft.grouped(name) is Some((members, i)) {
    edits.take_out(whole_fields(members), i)
  }
  draft.write_favorites(table.favorites.filter(other => other != name))
  self.become(draft.made())
}

///|
/// The members of the groups of parameters, and the place of `name` among them.
fn Draft::grouped(self : Draft, name : String) -> (Array[Entry], Int32)? {
  let places = self.edits.places
  guard places.at(places.root(), [Key("user_parameter_groups"), Key("members")])
    is Some(members) else {
    return None
  }
  let entries = places.entries(members.start)
  entries.search_by(e => e.name == name).map(i => (entries, i))
}

///|
/// Rename a parameter, of whatever kind. Every expression, dimension, favourite and
/// comment that says its name follows. Returns how many references changed.
pub fn Design::rename_parameter(
  self : Design,
  old : String,
  new : String,
) -> Int32 raise DesignError {
  self.rename_with(old, new, false)
}

///|
/// Gives the parameters of an older design that are named after what are units now other names,
/// as the original does when it opens it: `g` becomes `g_param`, also in `2 g`, which was twice
/// `g` (`rename_unit_word_params` of `crates/doc/src/params.rs`). What can't be renamed is left,
/// and the bodies that need it are refused.
fn Design::free_unit_words(
  self : Design,
  words : Array[String],
) -> Unit raise DesignError {
  for old in words {
    let table = self.table()
    if !@expr.is_reserved(old) || !table.has(old) {
      continue
    }
    let mut new = "\{old}_param"
    let mut k = 2
    while table.has(new) {
      new = "\{old}_param\{k}"
      k += 1
    }
    try {
      self.rename_with(old, new, true) |> ignore
      let note = "renamed from `\{old}`, which is now a unit"
      let had = self.table().comment_of(new)
      let comment = if had == "" { note } else { "\{had} (\{note})" }
      self.comment_on(new, comment, self.draft(units=false))
    } catch {
      _ => ()
    }
  }
}

///|
fn Table::comment_of(self : Table, name : String) -> String {
  if self.param(name) is Some(i) {
    self.params[i].comment
  } else if self.text(name) is Some(i) {
    self.texts[i].comment
  } else {
    self.comments.get(name).unwrap_or("")
  }
}

///|
fn Design::rename_with(
  self : Design,
  old : String,
  new : String,
  word : Bool,
) -> Int32 raise DesignError {
  let new = new.trim().to_owned()
  let draft = self.draft(units=!word)
  let table = draft.table
  if !table.has(old) {
    raise Invalid("unknown parameter `\{old}`")
  }
  if old == new {
    return 0
  }
  if table.unknown.get(old) is Some(why) {
    raise Invalid(why)
  }
  self.check_places()
  table.check_name(new)
  let prefix = (name : String) => {
    match name.rev_find(".") {
      Some(at) => name[:at].to_owned()
      None => ""
    }
  }
  if prefix(old) != prefix(new) {
    raise Invalid(
      "a parameter can't go into another namespace here: `\{old}` to `\{new}`",
    )
  }
  if table.has(new) {
    raise Invalid("there is already a parameter `\{new}`")
  }
  if @uses.rename_problem(Json::object(table.document), old, new) is Some(why) {
    raise Invalid(why)
  }
  let edits = draft.edits
  let numeric = expr => {
    if word {
      @expr.rename_word(expr, old, new)
    } else {
      @expr.rename_reference(expr, old, new)
    }
  }
  let count = Ref(0)
  let put = (path : Array[@inputs.Step], was : String, now, what) => {
    if now != was {
      if too_long(now) {
        raise Invalid(
          "renaming `\{old}` to `\{new}` makes \{what} longer than 4096 bytes",
        )
      }
      edits.put(edits.find(path), Json::string(now))
      count.val += 1
    }
  }
  let name_at = (path : Array[@inputs.Step]) => {
    edits.put(edits.find(path), Json::string(new))
  }
  for i, p in table.texts {
    if p.name == old {
      name_at([Key("text_params"), At(i), Key("name")])
    }
    if p.built {
      put(
        [Key("text_params"), At(i), Key("text")],
        p.text,
        @paramtext.rename_reference(p.text, old, new),
        "text parameter `\{p.name}`",
      )
    }
  }
  for i, p in table.params {
    if p.name == old {
      name_at([Key("params"), At(i), Key("name")])
    }
    put(
      [Key("params"), At(i), Key("expr")],
      p.expr,
      numeric(p.expr),
      "parameter `\{p.name}`",
    )
  }
  for at, feature in table.features {
    let here : Array[@inputs.Step] = [Key("features"), At(at)]
    for i, name in feature.names {
      if name == old {
        name_at([..here, Key("param_names"), At(i)])
      }
    }
    for input in feature.inputs {
      // What is not in the file is a type's usual value, which reads nothing.
      if input.stored {
        put(
          [..here, ..input.path],
          input.expr,
          numeric(input.expr),
          "feature `\{feature.name}` expression",
        )
      }
    }
  }
  for saved in self.sketches {
    guard mentions(table.sketch_json(saved), [old]) else { continue }
    let opened = self.original(saved)
    let sketch = opened.sketch.copy()
    let n = sketch.rename_parameter(old, new, word~) catch {
      e => raise Invalid("\{saved.name}: \{said(e)}")
    }
    if sketch != opened.sketch {
      let text = self.written(saved, opened, sketch) catch {
        Invalid(why) => raise Invalid("\{saved.name}: \{why}")
      }
      edits.changes.push((saved.place, text))
      count.val += n
    }
  }
  let is_text = table.text(old) is Some(_)
  for place in table.places() {
    put(
      place.path.map(step => {
        match step {
          Key(name) => @inputs.Step::Key(name)
          At(i) => At(i)
        }
      }),
      place.text,
      renamed(place, old, new, is_text, word),
      table.called(place),
    )
  }
  if draft.grouped(old) is Some((members, i)) {
    edits.put(members[i].key, Json::string(new))
  }
  draft.write_favorites(
    table.favorites.map(name => if name == old { new } else { name }),
  )
  if table.comments.get(old) is Some(comment) {
    draft.comments[old] = ""
    draft.comments[new] = comment
  }
  // No value changes with a name.
  let next = draft.made()
  if word {
    // They were wrong while the name was read as a unit.
    self.become(next)
    return count.val
  }
  let after = next.table()
  for name, value in table.values {
    let name = if name == old { new } else { name }
    if after.values.get(name) != Some(value) {
      raise Invalid(
        "renaming `\{old}` to `\{new}` would change the value of `\{name}`",
      )
    }
  }
  self.become(next)
  count.val
}
