// CSV text fields, as every SolidCraft export writes them and the parameter import
// reads them. Ported from `crates/doc/src/csv.rs`.
//
// A spreadsheet reads a field that starts with `=`, `+`, `-` or `@` as a formula, so a
// part numbered `=1+1` would show `2`. A field like that is written with a `'` first,
// which spreadsheets show as text (OWASP's CSV Injection page). `unguard` takes the
// `'` off again when SolidCraft reads its own file back.
//
// Core's `encoding/csv` doesn't do for this: its `encode` leaves `;` and tabs without
// quotes, and its `decode` refuses a space beside a quoted field, which SolidCraft reads.
// The tests have it read what is written here.

///|
/// Whether a character makes a spreadsheet read the field it starts as a formula,
/// from OWASP's list. The full-width forms act as formulas in some locales, such as
/// Japanese, so they are here too.
fn is_formula_start(unit : UInt16) -> Bool {
  unit
  is ('='
  | '+'
  | '-'
  | '@'
  | '\t'
  | '\r'
  | '\n'
  | '＝'
  | '＋'
  | '－'
  | '＠')
}

///|
/// Whether a field needs quotes: it has a separator (`;` as well as `,`, since a
/// spreadsheet set to `;` splits there and the new cell could start a formula), a
/// quote, a tab or a line break.
fn needs_quotes(text : String) -> Bool {
  for i in 0..<text.length() {
    if text[i] is (',' | ';' | '"' | '\t' | '\r' | '\n') {
      return true
    }
  }
  false
}

///|
/// The separator a CSV file uses, read from its header line: `;` when the header has
/// a `;` and no `,` outside quotes, else `,`. Spreadsheets set to German, French,
/// Spanish and many other languages write `;` because their decimal mark is a comma,
/// so a value such as `2,5 mm` is one field there. A header names columns and never
/// holds a comma, so this is safe to read from.
pub fn separator(header : StringView) -> Char {
  let mut quoted = false
  let mut semicolon = false
  let mut comma = false
  for i in 0..<header.length() {
    match header[i] {
      '"' => quoted = !quoted
      ';' if !quoted => semicolon = true
      ',' if !quoted => comma = true
      _ => ()
    }
  }
  if semicolon && !comma {
    ';'
  } else {
    ','
  }
}

///|
/// A text field, quoted only when it needs quotes.
pub fn field(text : String) -> String {
  let text = guarded(text)
  if needs_quotes(text) {
    quote(text)
  } else {
    text
  }
}

///|
/// A text field, always in quotes.
pub fn quoted(text : String) -> String {
  quote(guarded(text))
}

///|
/// A field as SolidCraft wrote it, with the `'` that `field` or `quoted` put first
/// taken off. A field without one is returned as it is.
pub fn unguard(text : StringView) -> StringView {
  if text.length() > 0 && text[0] == '\'' && starts_a_formula(text[1:]) {
    text[1:]
  } else {
    text
  }
}

///|
/// `text` with a `'` first when a spreadsheet would read it as a formula. A field
/// that already starts with `'` and then a formula gets one more, so `unguard` gives
/// back exactly what was written. A whole plain number (`-5`, `+1e-9`) is read as
/// that number, not as a formula, so it is left as it is.
fn guarded(text : String) -> String {
  if starts_a_formula(text) && !plain_number(text) {
    "'\{text}"
  } else {
    text
  }
}

///|
/// Whether `text`, after any `'` and spaces it starts with, starts as a formula does.
/// Spaces count because a spreadsheet may take them off as it reads (LibreOffice's
/// "Trim spaces").
fn starts_a_formula(text : StringView) -> Bool {
  let mut i = 0
  while i < text.length() && text[i] is ('\'' | ' ') {
    i += 1
  }
  i < text.length() && is_formula_start(text[i])
}

///|
/// A finite number and nothing else, spaces included, as Rust's `f64` parsing reads
/// one (it takes `inf` and `NaN` too, which are not finite).
fn plain_number(text : StringView) -> Bool {
  let n = text.length()
  let digits_end = (from : Int32) => {
    let mut i = from
    while i < n && text[i] is ('0'..<='9') {
      i += 1
    }
    i
  }
  let start = if n > 0 && text[0] is ('+' | '-') { 1 } else { 0 }
  let mut i = digits_end(start)
  let mut digits = i - start
  if i < n && text[i] == '.' {
    let end = digits_end(i + 1)
    digits += end - i - 1
    i = end
  }
  guard digits > 0 else { return false }
  if i < n && text[i] is ('e' | 'E') {
    let sign = i + 1 < n && text[i + 1] is ('+' | '-')
    let from = if sign { i + 2 } else { i + 1 }
    i = digits_end(from)
    guard i > from else { return false }
  }
  guard i == n else { return false }
  // The shape is right, so the only failure left is a number out of range.
  let value = @string.parse_double(text[start:]) catch { _ => return false }
  !value.is_inf()
}

///|
fn quote(text : String) -> String {
  "\"\{text.replace_all(old="\"", new="\"\"")}\""
}
