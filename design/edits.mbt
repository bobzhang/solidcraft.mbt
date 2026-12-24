// Changes to the text of a design: values replaced, added and removed at places given
// by paths, with everything else left as it is written there. Written for this port,
// like `spans.mbt`.

///|
/// The objects and lists of a text that were looked into, so that many places are
/// found in one pass.
priv struct Places {
  text : String
  fields : Map[Int32, Array[Entry]]
  lists : Map[Int32, Array[Span]]
}

///|
/// A field of an object: its key as written, the name that is, and its value.
priv struct Entry {
  key : Span
  name : String
  value : Span
}

///|
fn Places::new(text : String) -> Places {
  { text, fields: Map([]), lists: Map([]), }
}

///|
/// The fields of the object that opens at `start`; none when it is no object.
fn Places::entries(self : Places, start : Int32) -> Array[Entry] {
  if self.fields.get(start) is Some(found) {
    return found
  }
  let text = self.text
  let found = []
  if start < text.length() && text[start] == '{' {
    let mut i = past_spaces(text, start + 1)
    while i < text.length() && text[i] == '"' {
      let key = { start: i, end: past_string(text, i), }
      let value = past_spaces(text, past_spaces(text, key.end) + 1)
      if value >= text.length() {
        break
      }
      let end = past_value(text, value)
      found.push({
        key,
        name: spelled(text[key.start:key.end].to_owned()),
        value: { start: value, end, },
      })
      i = past_spaces(text, end)
      if i < text.length() && text[i] == ',' {
        i = past_spaces(text, i + 1)
      } else {
        break
      }
    }
  }
  self.fields[start] = found
  found
}

///|
/// The values of the list that opens at `start`; none when it is no list.
fn Places::items(self : Places, start : Int32) -> Array[Span] {
  if self.lists.get(start) is Some(found) {
    return found
  }
  let found = if start < self.text.length() && self.text[start] == '[' {
    items(self.text, start)
  } else {
    []
  }
  self.lists[start] = found
  found
}

///|
/// The string that `quoted`, as JSON writes it, is.
fn spelled(quoted : String) -> String {
  if quoted.contains_char('\\') {
    try @json.parse(quoted) catch {
      _ => quoted
    } noraise {
      String(s) => s
      _ => quoted
    }
  } else {
    quoted[1:quoted.length() - 1].to_owned()
  }
}

///|
fn Places::field(self : Places, object : Span, name : String) -> Span? {
  for entry in self.entries(object.start) {
    if entry.name == name {
      return Some(entry.value)
    }
  }
  None
}

///|
/// The whole design.
fn Places::root(self : Places) -> Span {
  let start = past_spaces(self.text, 0)
  { start, end: past_value(self.text, start), }
}

///|
/// The value that `path` leads to from `from`.
fn Places::at(
  self : Places,
  from : Span,
  path : ArrayView[@inputs.Step],
) -> Span? {
  let mut here = from
  for step in path {
    let next = match step {
      Key(name) => self.field(here, name)
      At(i) => self.items(here.start).get(i)
    }
    guard next is Some(next) else { return None }
    here = next
  }
  Some(here)
}

///|
/// Changes being gathered: each a part of the text and what comes there instead.
priv struct Edits {
  places : Places
  changes : Array[(Span, String)]
  /// Keys in order, as the original has them in a package.
  ordered : Bool
}

///|
fn Edits::put(self : Edits, place : Span, value : Json) -> Unit {
  self.changes.push((place, value.stringify()))
}

///|
/// The white space between the bracket or comma before `start` and it.
fn space_before(text : String, start : Int32) -> String {
  let mut from = start
  while from > 0 && text[from - 1] is (' ' | '\t' | '\n' | '\r') {
    from -= 1
  }
  text[from:start].to_owned()
}

///|
/// `value` written as the value at `like` is: on lines, or on one.
fn Edits::shaped(self : Edits, value : Json, like : Span) -> String {
  let value = if self.ordered { sorted(value) } else { value }
  let text = self.places.text
  if text[like.start:like.end].contains_char('\n') {
    on_lines(text, like, value.stringify(indent=2))
  } else {
    value.stringify()
  }
}

///|
/// Add values to the end of a list.
fn Edits::append(self : Edits, list : Span, values : ArrayView[Json]) -> Unit {
  if values.is_empty() {
    return
  }
  match self.places.items(list.start).last() {
    None =>
      self.put(
        list,
        Json::array(values.map(v => if self.ordered { sorted(v) } else { v })),
      )
    Some(last) => {
      let space = space_before(self.places.text, last.start)
      let out = StringBuilder()
      for value in values {
        out.write_string(",")
        out.write_string(space)
        out.write_string(self.shaped(value, last))
      }
      self.changes.push(({ start: last.end, end: last.end, }, out.to_string()))
    }
  }
}

///|
/// Give an object new fields. It must have none of these names.
fn Edits::add_fields(
  self : Edits,
  object : Span,
  fields : ArrayView[(String, Json)],
) -> Unit {
  if fields.is_empty() {
    return
  }
  match self.places.entries(object.start).last() {
    None => self.put(object, Json::object(Map::from_array(fields.to_owned())))
    Some(last) => {
      let space = space_before(self.places.text, last.key.start)
      let colon = if self.places.text[last.key.end:last.value.start].contains_char(
          ' ',
        ) {
        ": "
      } else {
        ":"
      }
      let out = StringBuilder()
      for field in fields {
        let (name, value) = field
        out.write_string(",")
        out.write_string(space)
        out.write_string(Json::string(name).stringify())
        out.write_string(colon)
        out.write_string(value.stringify())
      }
      self.changes.push(
        ({ start: last.value.end, end: last.value.end, }, out.to_string()),
      )
    }
  }
}

///|
/// Take the `i`th of `parts`, the values of a list or the fields of an object, out.
fn Edits::take_out(self : Edits, parts : Array[Span], i : Int32) -> Unit {
  guard parts.get(i) is Some(part) else { return }
  let place = if i > 0 && parts.get(i - 1) is Some(before) {
    { start: before.end, end: part.end, }
  } else if parts.get(i + 1) is Some(after) {
    { start: part.start, end: after.start, }
  } else {
    part
  }
  self.changes.push((place, ""))
}

///|
fn whole_fields(entries : Array[Entry]) -> Array[Span] {
  entries.map(e => { start: e.key.start, end: e.value.end, })
}

///|
/// The text with the changes made. No two of them may overlap.
fn spliced(text : String, changes : Array[(Span, String)]) -> String {
  if changes.is_empty() {
    return text
  }
  let changes = changes.copy()
  changes.sort_by_key(change => change.0.start)
  let out = StringBuilder()
  let mut at = 0
  for change in changes {
    let (place, new) = change
    out.write_view(text[at:place.start])
    out.write_string(new)
    at = place.end
  }
  out.write_view(text[at:])
  out.to_string()
}

///|
/// `new`, a value laid out by itself, as it goes in the place of the value at `like`:
/// its lines indented as the line that is on.
fn on_lines(text : String, like : Span, new : String) -> String {
  let mut start = like.start
  while start > 0 && text[start - 1] != '\n' {
    start -= 1
  }
  let mut end = start
  while text[end] is (' ' | '\t') {
    end += 1
  }
  let line_end = if text[like.start:like.end].contains("\r\n") {
    "\r\n"
  } else {
    "\n"
  }
  // Line feeds in a string of JSON are escaped, so all of these end lines.
  new.replace_all(old="\n", new=line_end + text[start:end].to_owned())
}
