// Text parameters: named texts (`Label` = `TAG-1`) that the words of a sketch text can
// be built from. Ported from `crates/doc/src/text_params.rs`, over a list of them in
// place of the whole design. Adding, changing and removing them is for the caller.
//
// A text parameter can be built from others: typed as a words expression that reads a
// parameter and quotes its texts or shows a number with `number()` (`'STRIP-' +
// number(k, 0)`), it keeps that expression and reads what it comes to now. Any other
// input, a bare name included, is a text as typed.

///|
/// The unit that marks a text parameter where parameters are listed, added or
/// imported.
pub const TEXT_UNIT : String = "text"

///|
/// A named text.
#derive(Eq, Debug)
pub(all) struct TextParam {
  name : String
  text : String
  /// `text` is a words expression built from parameters (`is_built`), not the text
  /// itself.
  built : Bool
  comment : String
}

///|
/// A text parameter as a design has it. Fields it does not know are passed over, as
/// the original does.
pub fn TextParam::read(value : Json) -> TextParam raise TextError {
  guard value is Object(fields) else {
    raise Invalid("a text parameter is not an object")
  }
  let text = (key : String) => {
    match fields.get(key) {
      None => None
      Some(String(s)) => Some(s)
      Some(_) => raise Invalid("`\{key}` of a text parameter is not a text")
    }
  }
  guard text("name") is Some(name) else {
    raise Invalid("missing field `name`")
  }
  guard text("text") is Some(words) else {
    raise Invalid("missing field `text`")
  }
  let comment = text("comment").unwrap_or("")
  let built = match fields.get("built") {
    None | Some(False) => false
    Some(True) => true
    Some(_) =>
      raise Invalid("`built` of a text parameter is neither true nor false")
  }
  { name, text: words, built, comment, }
}

///|
/// The text parameter as a design has it: an empty comment and a `built` that is
/// false are left out.
pub fn TextParam::to_json(self : TextParam) -> Json {
  let fields : Map[String, Json] = Map([])
  fields["name"] = Json::string(self.name)
  fields["text"] = Json::string(self.text)
  if self.comment != "" {
    fields["comment"] = Json::string(self.comment)
  }
  if self.built {
    fields["built"] = Json::boolean(true)
  }
  Json::object(fields)
}

///|
/// Is `unit` the text unit, ignoring ASCII case and surrounding white space?
pub fn is_text_unit(unit : String) -> Bool {
  trim(unit).equal_ignore_ascii_case(TEXT_UNIT)
}

///|
/// A text as typed for a text parameter: inside matching quotes, what they hold (a
/// quote doubled inside stands for one); else the text itself, without surrounding
/// spaces.
pub fn unquote(s : String) -> String {
  let t = trim(s)
  let n = t.length()
  if n >= 2 && t[0] is ('\'' | '"') && t[n - 1] == t[0] {
    let inner = t[1:n - 1]
    // Only a text whose inner quotes all come in pairs is one quoted text.
    if !has_single(inner, t[0]) {
      let q = if t[0] == '"' { "\"" } else { "'" }
      return inner.to_owned().replace_all(old=q + q, new=q)
    }
  }
  t.to_owned()
}

///|
/// A text parameter's text as a parameters export writes it: a text as typed that an
/// import would read as something else, as one quoted text with its quotes doubled, so
/// the import gives back the same text. That is a text that reads like one built from
/// parameters (`"A" + k`), which the import would build, and a text with a space at an
/// end or in quotes itself (`"A"`), which the import would take off (`unquote`).
/// Anything else as it is. The quote is the one the text holds fewer of, so the export
/// is never longer than the text as it was typed, and an import, which takes at most
/// 4096 bytes, takes it back.
pub fn exported(text : String, built : Bool) -> String {
  if built || (!is_built(text) && unquote(text) == text) {
    return text
  }
  let mut double = 0
  let mut single = 0
  for i in 0..<text.length() {
    match text[i] {
      '"' => double += 1
      '\'' => single += 1
      _ => ()
    }
  }
  let q = if double < single { "\"" } else { "'" }
  "\{q}\{text.replace_all(old=q, new=q + q)}\{q}"
}

///|
/// Most built text parameters one evaluation reads, counting a text read twice twice:
/// built texts that read each other many times over are refused instead of taking ever
/// longer.
const MAX_BUILT_READS : Int32 = 256

///|
/// The text parameters by name, for reading many of them: make one for a whole list.
/// Of a repeated name the first wins.
struct TextLookup {
  by_name : Map[String, TextParam]
}

///|
pub fn TextLookup::new(params : ArrayView[TextParam]) -> TextLookup {
  let by_name = Map([])
  for p in params {
    if !by_name.contains(p.name) {
      by_name[p.name] = p
    }
  }
  { by_name, }
}

///|
/// One evaluation: what it reads from, the built text parameters it is reading
/// through (to name a circle) and how many it has read.
priv struct Reading {
  texts : Map[String, TextParam]
  values : Map[String, @expr.Value]
  units : String
  has_parameter : (String) -> Bool
  path : Array[String]
  mut count : Int32
}

///|
/// What text parameter `name` reads now: its text, or what the words expression of a
/// text built from parameters comes to. Number parameters come from `values`, and
/// lengths are shown in `units`, the design's. `has_parameter` tells a parameter that
/// has no value from a name nothing has, for the message; without it no name is known.
pub fn TextLookup::text_value(
  self : TextLookup,
  name : String,
  values : Map[String, @expr.Value],
  units : String,
  has_parameter~ : (String) -> Bool = _ => false,
) -> String raise TextError {
  let reading = {
    texts: self.by_name,
    values,
    units,
    has_parameter,
    path: [],
    count: 0,
  }
  reading.text_value(name)
}

///|
/// The words a words expression comes to, with the arguments of `text_value`.
pub fn TextLookup::eval_words(
  self : TextLookup,
  words : String,
  values : Map[String, @expr.Value],
  units : String,
  has_parameter~ : (String) -> Bool = _ => false,
) -> String raise TextError {
  let reading = {
    texts: self.by_name,
    values,
    units,
    has_parameter,
    path: [],
    count: 0,
  }
  reading.words(words)
}

///|
/// `TextLookup::text_value` of one text parameter in a list.
pub fn text_value(
  params : ArrayView[TextParam],
  name : String,
  values : Map[String, @expr.Value],
  units : String,
  has_parameter~ : (String) -> Bool = _ => false,
) -> String raise TextError {
  TextLookup::new(params).text_value(name, values, units, has_parameter~)
}

///|
fn Reading::text_value(self : Reading, name : String) -> String raise TextError {
  guard self.texts.get(name) is Some(p) else {
    raise Expression("unknown text parameter `\{name}`")
  }
  if !p.built {
    return p.text
  }
  if self.path.search(name) is Some(at) {
    let circle = self.path[at:].to_owned()
    circle.push(name)
    raise Expression(
      "text parameters are built from each other in a circle: \{circle.join(" → ")}",
    )
  }
  if self.count >= MAX_BUILT_READS {
    raise Expression(
      "text parameters read each other more than \{MAX_BUILT_READS} times",
    )
  }
  self.count += 1
  self.path.push(name)
  // An error ends the whole evaluation, so the path matters no more after one.
  let words = self.words(p.text)
  self.path.pop() |> ignore
  words
}

///|
fn Reading::words(self : Reading, words : String) -> String raise TextError {
  eval_with_numbers(words, (name, show) => self.parameter(name, show), (
    expr,
    show,
  ) => self.number(expr, show))
}

///|
/// What the words show for the parameter `name`.
fn Reading::parameter(
  self : Reading,
  name : String,
  show : Shown,
) -> String raise TextError {
  if self.texts.contains(name) {
    if show != Named {
      raise Expression(
        "`\{name}` is a text parameter: number() takes a number parameter",
      )
    }
    return self.text_value(name)
  }
  guard self.values.get(name) is Some(value) else {
    raise Expression(
      if (self.has_parameter)(name) {
        "`\{name}` has no value"
      } else {
        "unknown parameter `\{name}`"
      },
    )
  }
  show_number(value, self.units, show) catch {
    e => raise Expression("`\{name}`: \{e}")
  }
}

///|
/// What `number(expr)` shows.
fn Reading::number(
  self : Reading,
  expr : String,
  show : Shown,
) -> String raise TextError {
  let value = @expr.eval_with(expr, name => {
    if self.texts.contains(name) {
      raise @expr.ExprError(
        "`\{name}` is a text parameter: number() takes a number",
      )
    }
    guard self.values.get(name) is Some(value) else {
      raise @expr.ExprError("unknown parameter `\{name}`")
    }
    value
  }) catch {
    e => raise Expression("number(\{expr}): \{e}")
  }
  show_number(value, self.units, show)
}
