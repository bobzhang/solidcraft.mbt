// Lists of parameters, as CSV and JSON. Ported from `crates/doc/src/params.rs`:
// `params_csv`, and of `import_params` reading the rows and the checks that need no
// design. Looking names up in the design, changing it and evaluating the result are for
// the caller.

///|
/// The most parameters a design has, and a list of them.
const MAX_PARAMS : Int32 = 100_000

///|
/// The longest expression or text of a parameter, in UTF-8 bytes.
const MAX_LEN : Int32 = 4096

///|
/// How deep JSON may nest for the original to read it.
const MAX_DEPTH : Int32 = 127

///|
/// One row of an imported list of parameters. What the list does not say is None: an
/// existing parameter keeps it.
#derive(Eq, Debug)
pub(all) struct Row {
  name : String
  expression : String
  unit : String?
  comment : String?
  favorite : Bool?
}

///|
/// The rows of a list of parameters: CSV with a header, or JSON `[{name, expression,
/// unit?, comment?, favorite?}]`.
pub fn read_rows(text : String) -> Array[Row] raise TextError {
  let start = trim_start(text)
  let rows = if start.length() > 0 && start[0] == '[' {
    json_rows(text)
  } else {
    csv_rows(text)
  }
  if rows.length() > MAX_PARAMS {
    raise Invalid("too many parameters")
  }
  for row in rows {
    if longer_than_utf8(row.expression, MAX_LEN) {
      raise Expression("expression too long")
    }
  }
  rows
}

///|
/// A key given twice in one object is refused, as everywhere in this project; the
/// original takes the last.
fn json_rows(text : String) -> Array[Row] raise TextError {
  if @jsontext.depth(text) > MAX_DEPTH {
    raise Invalid("parameters JSON: nested too deeply")
  }
  let list = @json.parse(
    text,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    e => raise Invalid("parameters JSON: \{e}")
  }
  if !in_range(list) {
    raise Invalid("parameters JSON: number out of range")
  }
  guard list is Array(items) else {
    raise Invalid("parameters JSON must be a list")
  }
  items.map(json_row)
}

///|
/// Whether every number in `value` is one a double can be: the original refuses JSON
/// with a larger one anywhere. Nests no deeper than `MAX_DEPTH`.
fn in_range(value : Json) -> Bool {
  match value {
    Number(x, ..) => !x.is_inf()
    Array(items) => items.all(in_range)
    Object(fields) => {
      for item in fields.values() {
        if !in_range(item) {
          return false
        }
      }
      true
    }
    _ => true
  }
}

///|
fn json_row(value : Json) -> Row raise TextError {
  let get = (key : String) => {
    if value is Object(fields) {
      fields.get(key)
    } else {
      None
    }
  }
  // A number may stand for its text.
  let text = (key : String) => {
    match get(key) {
      Some(String(s)) => Some(s)
      Some(Number(x, ..)) => Some(display_number(x))
      _ => None
    }
  }
  guard text("name") is Some(name) else {
    raise Invalid("a parameter without `name`")
  }
  let expression = match text("expression") {
    Some(expression) => expression
    None => text("value").unwrap_or("")
  }
  let favorite = match get("favorite") {
    None | Some(Null) => None
    Some(True) => Some(true)
    Some(False) => Some(false)
    Some(String(mark)) => Some(favorite_mark(mark))
    Some(_) => Some(favorite_mark(""))
  }
  { name, expression, unit: text("unit"), comment: text("comment"), favorite, }
}

///|
fn csv_rows(text : String) -> Array[Row] raise TextError {
  let text = if text.length() > 0 && text[0] == '\u{FEFF}' {
    text[1:]
  } else {
    text[:]
  }
  let records = Pieces::new(text, '\n')
  let header_line = records.next().unwrap_or("")
  let separator = separator(header_line)
  let header = csv_fields(header_line, separator)
  let column = (name : String) => {
    header.search_by(h => trim(h).equal_ignore_ascii_case(name))
  }
  let expression_column = match column("expression") {
    Some(i) => Some(i)
    None => column("value")
  }
  guard column("name") is Some(name_at) &&
    expression_column is Some(expression_at) else {
    raise Invalid("the CSV needs `name` and `expression` columns")
  }
  let unit_at = column("unit")
  let comment_at = column("comment")
  let favorite_at = column("favorite")
  let rows = []
  // One more than the most, so that the caller sees there are too many.
  while rows.length() <= MAX_PARAMS && records.next() is Some(record) {
    if trim(record).is_empty() {
      continue
    }
    let cells = csv_fields(record, separator)
    let get = (at : Int32?) => {
      match at {
        Some(i) if cells.get(i) is Some(cell) => Some(trim(cell).to_owned())
        _ => None
      }
    }
    let comment = match comment_at {
      Some(i) => cells.get(i)
      None => None
    }
    let favorite = match get(favorite_at) {
      Some(mark) if mark != "" => Some(favorite_mark(mark))
      _ => None
    }
    rows.push({
      name: get(Some(name_at)).unwrap_or(""),
      expression: get(Some(expression_at)).unwrap_or(""),
      unit: get(unit_at),
      comment,
      favorite,
    })
  }
  rows
}

///|
/// The `favorite` cell export writes: `true` or `false`.
fn favorite_mark(text : String) -> Bool raise TextError {
  let mark = StringBuilder()
  for c in trim(text) {
    mark.write_char(c.to_ascii_lowercase())
  }
  match mark.to_string() {
    "true" => true
    "false" => false
    other => raise Invalid("`favorite` must be true or false, not `\{other}`")
  }
}

///|
/// The records of a CSV text or the fields of a record: `text` split at each
/// `separator` outside quotes. A doubled quote toggles twice before the next
/// separator, leaving it inside the same field.
priv struct Pieces {
  text : StringView
  separator : UInt16
  /// Where the next piece starts; past the end when there is none.
  mut start : Int32
}

///|
/// `separator` is ASCII.
fn Pieces::new(text : StringView, separator : Char) -> Pieces {
  { text, separator: separator.to_int().to_uint16(), start: 0, }
}

///|
fn Pieces::next(self : Pieces) -> StringView? {
  let end = self.text.length()
  guard self.start <= end else { return None }
  let from = self.start
  let mut quoted = false
  let mut i = from
  while i < end {
    let unit = self.text[i]
    if unit == '"' {
      quoted = !quoted
    } else if unit == self.separator && !quoted {
      break
    }
    i += 1
  }
  self.start = i + 1
  Some(self.text[from:i])
}

///|
fn csv_fields(
  record : StringView,
  separator : Char,
) -> Array[String] raise TextError {
  let pieces = Pieces::new(record, separator)
  let out = []
  while pieces.next() is Some(raw) {
    // `unguard` takes off the `'` an export put before a value a spreadsheet would
    // run.
    let field = trim(raw)
    if !field.contains_code_unit('"') {
      out.push(unguard(field).to_owned())
      continue
    }
    let n = field.length()
    guard n >= 2 &&
      field[0] == '"' &&
      field[n - 1] == '"' &&
      !has_single(field[1:n - 1], '"') else {
      raise Invalid("invalid quoting in parameter CSV")
    }
    let inner = field[1:n - 1].to_owned().replace_all(old="\"\"", new="\"")
    out.push(unguard(inner).to_owned())
  }
  out
}

///|
/// One parameter as the exported table shows it.
#derive(Eq, Debug)
pub(all) struct CsvRow {
  name : String
  /// `text` for a text parameter.
  unit : String
  /// The expression as typed; for a text parameter what `exported` makes of its text.
  expression : String
  /// The number in the parameter's own unit, rounded for reading
  /// (`@expr.round_reported`); None for a text or a value that can't be worked out.
  value : Double?
  comment : String
  favorite : Bool
}

///|
/// Parameters as CSV (`name,unit,expression,value,comment,favorite`). The `value`
/// column is for people; `read_rows` reads `expression`. A text field a spreadsheet
/// would run as a formula is written as text (`field`).
pub fn write_rows(rows : ArrayView[CsvRow]) -> String {
  let out = StringBuilder()
  out.write_string("name,unit,expression,value,comment,favorite\n")
  for row in rows {
    let value = match row.value {
      Some(v) => display_number(v)
      None => ""
    }
    out.write_string(
      "\{field(row.name)},\{field(row.unit)},\{field(row.expression)},\{value},\{field(row.comment)},\{row.favorite}\n",
    )
  }
  out.to_string()
}
