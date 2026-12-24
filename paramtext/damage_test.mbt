// Random input: refused or read, never a crash.

///|
/// Pieces of tables, of words expressions and of what breaks them. A half surrogate
/// pair is no character, but a MoonBit text may have one.
let pieces : Array[String] = [
  "name", "expression", "unit", "comment", "favorite", "value", "text", ",", ";",
  "\n", "\r\n", "\"", "\"\"", "'", "''", "[", "]", "{", "}", ":", "true", "false",
  "null", "\"name\"", "\"expression\"", "a", "b", "k", "1", "2.5", "1e999", "-",
  "+", "=", "@", " ", "\t", "\u{feff}", "\u{a0}", "é", "😀", "\\", "\\u", "d800",
  "number(", "number", ")", "(", "/", "*", ".", "a.b", ".x", "mm", "\u{0}", "²",
]

///|
/// One UTF-16 unit of `text` taken out, doubled or changed.
fn damage(pick : Pick, text : String) -> String {
  if text.length() == 0 {
    return text
  }
  let at = pick.of(text.length())
  let (before, after) = (text[:at], text[at + 1:])
  match pick.of(4) {
    0 => "\{before}\{after}"
    1 => "\{before}\{text[at:at + 1]}\{text[at:]}"
    2 => before.to_owned()
    _ => "\{before}\{pieces[pick.of(pieces.length())]}\{after}"
  }
}

///|
/// Everything that reads a text, on `text`. What was read is written and read again.
fn read_all(text : String) -> Unit raise {
  let rows : Array[@paramtext.Row] = @paramtext.read_rows(text) catch {
    _ => []
  }
  let ordered : Array[Int32] = @paramtext.import_order(rows, name => name == "a") catch {
    _ => []
  }
  assert_true(ordered.is_empty() || ordered.length() == rows.length())
  let table = rows.map(r => @paramtext.CsvRow::{
    name: r.name.trim().to_owned(),
    unit: "",
    expression: r.expression.trim().to_owned(),
    value: None,
    comment: r.comment.unwrap_or(""),
    favorite: r.favorite == Some(true),
  })
  let again = @paramtext.read_rows(@paramtext.write_rows(table))
  assert_eq(again.length(), table.length())
  for i, r in again {
    assert_eq(r.name, table[i].name)
    assert_eq(r.expression, table[i].expression)
  }
  let texts = @paramtext.TextLookup::new([
    { name: "a", text, built: true, comment: "", },
    { name: "b", text: "a + '-' + k", built: true, comment: "", },
  ])
  let vals = Map([("k", @expr.Value::length(2.5))])
  for name in ["a", "b"] {
    let words = texts.text_value(name, vals, "mm") catch { _ => "" }
    assert_true(words.length() <= 4096)
  }
  // Renaming what is read and back changes nothing.
  let read = @paramtext.references(text)
  if !read.contains("other") {
    for name in read {
      let renamed = @paramtext.rename_reference(text, name, "other")
      assert_eq(@paramtext.rename_reference(renamed, "other", name), text)
    }
  }
}

///|
test "random pieces never crash" {
  let pick = { seed: 0x9e3779b97f4a7c15UL, }
  for _ in 0..<20_000 {
    let text = pick.text(pieces, 14)
    read_all(text)
    read_all("name,expression,comment,favorite\n" + text)
    read_all("'x' + " + text)
  }
}

///|
test "damaged tables and words never crash" {
  let pick = { seed: 0x2545f4914f6cdd1dUL, }
  let whole = [
    "name,unit,expression,value,comment,favorite\nw,mm,15 mm,15,\"a, \"\"b\"\"\",true\nt,text,'=x,,'+1 😀,false\n",
    "[{\"name\":\"w\",\"expression\":\"k + 1\",\"unit\":\"mm\",\"favorite\":true},{\"name\":\"é\",\"value\":2.5e1,\"comment\":\"\\ud83d\\ude00\"}]",
    "'STRIP-' + number(max(k, 2 mm) / (1 mm), 2) + \"it's\" + k + '😀' + number(k)",
  ]
  for _ in 0..<5_000 {
    for text in whole {
      let mut text = text
      for _ in 0..<(1 + pick.of(4)) {
        text = damage(pick, text)
      }
      read_all(text)
    }
  }
}

///|
/// Every text as typed comes back from its export: what the import makes of it is the
/// same text, and not a built one.
test "random texts come back from their export" {
  let pick = { seed: 0xda942042e4dd58b5UL, }
  for _ in 0..<20_000 {
    let text = pick.text(pieces, 10)
    let exported = @paramtext.exported(text, false)
    assert_false(@paramtext.is_built(exported), msg=text)
    assert_eq(@paramtext.unquote(exported), text)
  }
}
