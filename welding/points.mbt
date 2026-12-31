// The spot-weld points of a CSV file: checked rows, or every row's problem. Ported from
// `crates/doc/src/weld_import.rs`.

///|
let point_columns : ReadOnlyArray[String] = [
  "x_mm", "y_mm", "z_mm", "diameter_mm", "external_id", "top_sheet", "sheets",
]

///|
/// So many of the columns, the first ones, have to be there.
const NEEDED_COLUMNS = 4

///|
/// The longest text of a cell, in bytes.
const MOST_TEXT = 256

///|
/// One point of a file.
priv struct PointRow {
  /// The row in the file, the header being row 1.
  row : Int32
  external_id : String?
  point : @values.Vec3
  diameter : Double
  top_sheet : String?
  sheets : Array[String]
}

///|
/// What is wrong in a file: the row (0 for the file as a whole), the column and why.
#derive(Eq, Debug)
pub(all) struct RowFault {
  row : Int32
  field : String?
  reason : String
}

///|
fn RowFault::shown(self : RowFault) -> String {
  match (self.row, self.field) {
    (0, _) => self.reason
    (row, Some(field)) => "row \{row}, `\{field}`: \{self.reason}"
    (row, None) => "row \{row}: \{self.reason}"
  }
}

///|
priv suberror Faulty {
  Faulty(Array[RowFault])
}

///|
fn[T] faulty(row : Int32, field? : String, reason : String) -> T raise Faulty {
  raise Faulty([{ row, field, reason, }])
}

///|
/// The settings of a resistance spot weld at one fixed point.
fn spot_at(point : @values.Vec3, diameter : Double) -> @weld.Settings {
  {
    ..@weld.Settings::default(),
    weld_type: "spot",
    process: Some("21"),
    size: { "d": diameter },
    picks: { "point": [{ ..no_pick, point: Some(point), }] },
  }
}

///|
let no_pick : @weld.Pick = {
  point: None,
  edge: None,
  face: None,
  body: None,
  index: None,
  name: None,
  from_edges: None,
  source: None,
}

///|
/// The points of a file.
fn read_points(bytes : Bytes) -> Array[PointRow] raise Faulty {
  let text = @utf8.decode(bytes, ignore_bom=true) catch {
    _ =>
      faulty(
        0,
        "the file is not UTF-8 text (first bad byte at \{good_bytes(bytes)})",
      )
  }
  let text = match text {
    ['\u{feff}', .. rest] => rest.to_owned()
    _ => text
  }
  let records = csv_records(text)
  guard records is [(_, header), .. rows] else {
    faulty(0, "the file is empty: it needs a header row")
  }
  let columns = columns_in(header)
  let most = @weld.MOST_WELDS * @weld.MOST_PICKS
  if rows.length() > most {
    faulty(0, "the file has \{rows.length()} rows; at most \{most} can be read")
  }
  let points = []
  let faults = []
  for one in rows {
    points.push(point_in(one.0, one.1, columns)) catch {
      Faulty(more) => faults.append(more)
    }
  }
  if points.is_empty() && faults.is_empty() {
    faulty(0, "the file has a header row and no points")
  }
  if !faults.is_empty() {
    raise Faulty(faults)
  }
  points
}

///|
/// How many bytes from the start are good UTF-8.
fn good_bytes(bytes : Bytes) -> Int32 {
  let mut i = 0
  while i < bytes.length() {
    let b = bytes[i].to_int()
    let next = (k : Int32, lo : Int32, hi : Int32) => {
      i + k < bytes.length() &&
      bytes[i + k].to_int() >= lo &&
      bytes[i + k].to_int() <= hi
    }
    let more = if b < 0x80 {
      0
    } else if b >= 0xC2 && b < 0xE0 && next(1, 0x80, 0xBF) {
      1
    } else if b >= 0xE0 &&
      b < 0xF0 &&
      next(
        1,
        if b == 0xE0 {
          0xA0
        } else {
          0x80
        },
        if b == 0xED {
          0x9F
        } else {
          0xBF
        },
      ) &&
      next(2, 0x80, 0xBF) {
      2
    } else if b >= 0xF0 &&
      b < 0xF5 &&
      next(
        1,
        if b == 0xF0 {
          0x90
        } else {
          0x80
        },
        if b == 0xF4 {
          0x8F
        } else {
          0xBF
        },
      ) &&
      next(2, 0x80, 0xBF) &&
      next(3, 0x80, 0xBF) {
      3
    } else {
      return i
    }
    i += more + 1
  }
  i
}

///|
/// The records of a file with their rows: split at line ends outside quotes, blank ones left out.
fn csv_records(text : String) -> Array[(Int32, Array[String])] raise Faulty {
  let out = []
  let mut row = 1
  let mut start = 1
  let mut quoted = false
  let mut line = StringBuilder()
  let close = () => {
    let whole = line.to_string()
    let record = match whole {
      [.. rest, '\r'] => rest.to_owned()
      _ => whole
    }
    if !record.trim().is_empty() {
      out.push((start, cells_in(record, start)))
    }
    line = StringBuilder()
  }
  for c in text {
    if c == '"' {
      quoted = !quoted
    }
    if c == '\n' {
      row += 1
      if !quoted {
        close()
        start = row
        continue
      }
    }
    line.write_char(c)
  }
  if quoted {
    faulty(start, "a quote is opened and never closed")
  }
  close()
  out
}

///|
fn cells_in(record : String, row : Int32) -> Array[String] raise Faulty {
  let mut quoted = false
  let raw = [StringBuilder()]
  for c in record {
    if c == '"' {
      quoted = !quoted
    }
    if c == ',' && !quoted {
      raw.push(StringBuilder())
    } else {
      raw[raw.length() - 1].write_char(c)
    }
  }
  raw.map(cell => {
    let cell = cell.to_string().trim().to_owned()
    if !cell.contains("\"") {
      return cell
    }
    if cell.length() >= 2 && cell.has_prefix("\"") && cell.has_suffix("\"") {
      let inner = cell[1:cell.length() - 1].to_owned()
      let whole = inner.replace_all(old="\"\"", new="")
      if !whole.contains("\"") {
        return inner.replace_all(old="\"\"", new="\"")
      }
    }
    faulty(
      row, "a quoted cell must start and end with a quote, with quotes inside it doubled",
    )
  })
}

///|
/// Which cell of a row holds each column.
fn columns_in(header : Array[String]) -> Map[String, Int32] raise Faulty {
  let found : Map[String, Int32] = Map([])
  for i, name in header {
    if !point_columns.contains(name) {
      let known = point_columns.iter().map(k => "`\{k}`").collect().join(", ")
      faulty(1, "unknown column `\{start_of(name)}`; the columns are \{known}")
    }
    if found.contains(name) {
      faulty(1, field=name, "the column is there twice")
    }
    found[name] = i
  }
  for i in 0..<NEEDED_COLUMNS {
    if !found.contains(point_columns[i]) {
      faulty(1, field=point_columns[i], "the column is missing")
    }
  }
  found
}

///|
/// A cell's text in a message.
fn start_of(text : String) -> String {
  let out = StringBuilder()
  let mut left = 40
  for c in text {
    if left == 0 {
      break
    }
    out.write_char(c)
    left -= 1
  }
  out.to_string()
}

///|
/// The number a cell holds; not a finite one for the words that name such, `None` for no number.
fn number_in(text : String) -> Double? {
  let chars = text.to_array()
  let mut i = 0
  let digits = () => {
    let from = i
    while i < chars.length() && chars[i] is ('0'..<='9') {
      i += 1
    }
    i - from
  }
  if chars.get(0) is Some('+' | '-') {
    i = 1
  }
  let word = String::from_array(chars[i:]).to_lower()
  if word is ("nan" | "inf" | "infinity") {
    return Some(1.0 / 0.0)
  }
  let mut any = digits()
  if chars.get(i) == Some('.') {
    i += 1
    any += digits()
  }
  if any == 0 {
    return None
  }
  if chars.get(i) is Some('e' | 'E') {
    i += 1
    if chars.get(i) is Some('+' | '-') {
      i += 1
    }
    if digits() == 0 {
      return None
    }
  }
  if i != chars.length() {
    return None
  }
  // a number past the largest is not finite
  let plain = if text.has_prefix("+") { text[1:].to_owned() } else { text }
  Some(@string.parse_double(plain) catch { _ => 1.0 / 0.0 })
}

///|
fn point_in(
  row : Int32,
  cells : Array[String],
  columns : Map[String, Int32],
) -> PointRow raise Faulty {
  if cells.length() > columns.length() {
    faulty(
      row,
      "the row has \{cells.length()} cells and the header \{columns.length()}",
    )
  }
  let faults : Array[RowFault] = []
  let wrong = (field : String, reason : String) => {
    faults.push({ row, field: Some(field), reason, })
  }
  let cell = (name : String) => {
    match columns.get(name) {
      Some(i) => cells.get(i).unwrap_or("")
      None => ""
    }
  }
  let number = (name : String) => {
    let text = cell(name)
    if text.is_empty() {
      wrong(name, "the value is missing")
      return 0.0
    }
    match number_in(text) {
      Some(x) if x.is_finite() => x
      Some(_) => {
        wrong(name, "`\{start_of(text)}` is not a finite number")
        0.0
      }
      None => {
        wrong(
          name,
          "`\{start_of(text)}` is not a number: write plain millimetres, with `.` as the decimal mark and no unit",
        )
        0.0
      }
    }
  }
  let x = number("x_mm")
  let y = number("y_mm")
  let z = number("z_mm")
  let diameter = number("diameter_mm")
  let words = (name : String) => {
    let value = cell(name).trim().to_owned()
    if @utf8.encode(value).length() > MOST_TEXT ||
      value.iter().any(c => c < ' ' || (c >= '\u{7f}' && c <= '\u{9f}')) {
      wrong(
        name,
        "the text must be at most \{MOST_TEXT} bytes, with no control characters",
      )
      return None
    }
    if value.is_empty() {
      None
    } else {
      Some(value)
    }
  }
  let external_id = words("external_id")
  let top_sheet = words("top_sheet")
  let sheets = match words("sheets") {
    Some(names) =>
      names.split(";").map(name => name.trim().to_owned()).collect()
    None => []
  }
  if sheets.any(name => name.is_empty()) {
    wrong("sheets", "a sheet's name is empty: separate the names with one `;`")
  }
  let point = @values.vec3(x, y, z)
  if faults.is_empty() {
    let settings = spot_at(point, diameter)
    settings.check() catch {
      e => {
        let of_pick = settings.picks["point"].any(p => {
          p.check() catch {
            _ => return true
          }
          false
        })
        faults.push({
          row,
          field: if of_pick {
            None
          } else {
            Some("diameter_mm")
          },
          reason: e.message(),
        })
      }
    }
  }
  if !faults.is_empty() {
    raise Faulty(faults)
  }
  { row, external_id, point, diameter, top_sheet, sheets, }
}
