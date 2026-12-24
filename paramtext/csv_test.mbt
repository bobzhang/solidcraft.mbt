// Ported from `crates/doc/src/csv_tests.rs`.

///|
/// `text` without the quotes at its ends.
fn bare(text : String) -> String {
  text.trim(chars="\"").to_owned()
}

///|
test "a field a spreadsheet would run gets an apostrophe" {
  for
    pair in [
      ("=1+1", "'=1+1"),
      ("+2 for the fit", "'+2 for the fit"),
      ("-5 mm shim", "'-5 mm shim"),
      ("@SUM(1,1)", "\"'@SUM(1,1)\""),
      ("＝1+1", "'＝1+1"),
      ("＋2", "'＋2"),
      ("－5", "'－5"),
      ("＠x", "'＠x"),
      ("\tx", "\"'\tx\""),
      ("\rx", "\"'\rx\""),
      ("\nx", "\"'\nx\""),
      // Already an apostrophe, then a formula: one more, so the import gives back
      // the original.
      ("'=x", "''=x"),
      ("''-x", "'''-x"),
      // Spaces before a formula count: a spreadsheet may take them off.
      (" =x", "' =x"),
      (" -5", "' -5"),
      ("' @x", "'' @x"),
    ] {
    let (text, written) = pair
    assert_eq(@paramtext.field(text), written)
    assert_eq(@paramtext.unguard(bare(written)).to_owned(), text)
  }
}

///|
test "a whole plain number stays a number" {
  for
    number in [
      "-5", "+5", "-0", "0", "1e-9", "-1.5E+3", ".5", "-.5", "5.", "+1e5", "-12.000000000",
    ] {
    assert_eq(@paramtext.field(number), number)
  }
  // Not plain numbers: Rust's parse takes the words, spaces aren't a number's, and
  // one too large isn't finite.
  for
    text in [
      "-inf", "+inf", "-infinity", "-NaN", "+nan", "-", "+", "--5", "-5 mm", "-5 ",
      "-1e400", "-0x10", "-5,5",
    ] {
    let written = @paramtext.field(text)
    assert_true(
      written.trim_start(chars="\"").has_prefix("'"),
      msg="\{text}: \{written}",
    )
  }
}

///|
/// Where MoonBit's number parsing is not Rust's.
test "plain numbers are told as Rust tells them" {
  for text in ["-1_000", "-1e", "-1e+", "-.", "-.e5", "-1.2.3", "-+5", "-５"] {
    assert_eq(@paramtext.field(text), "'\{text}")
  }
  for
    text in [
      "-0e99999999999999999999", "-1e-99999999999999999999", "-0.0000e999", "-1.7976931348623157e308",
      "-000000000000000000000000000000000000005", "-5e-324", "-1e-400",
    ] {
    assert_eq(@paramtext.field(text), text)
  }
  assert_eq(
    @paramtext.field("-1e99999999999999999999"),
    "'-1e99999999999999999999",
  )
  let long = "-1" + "0".repeat(400)
  assert_eq(@paramtext.field(long), "'" + long)
  assert_eq(@paramtext.field(long + "e-300"), long + "e-300")
}

///|
test "other fields are left as they are" {
  for
    text in [
      "", "Plate", "PL-100", "a=b", "x+1", "'quoted' word", "'", "''", "5 mm", " 5",
      "é=", "μ-5",
    ] {
    assert_eq(@paramtext.field(text), text)
    assert_eq(@paramtext.unguard(text).to_owned(), text)
  }
}

///|
test "a field with a separator, a quote or a break is quoted" {
  assert_eq(@paramtext.field("Plate, 3 mm"), "\"Plate, 3 mm\"")
  assert_eq(@paramtext.field("one; two"), "\"one; two\"")
  assert_eq(@paramtext.field("Pin \"short\""), "\"Pin \"\"short\"\"\"")
  assert_eq(@paramtext.field("a\tb"), "\"a\tb\"")
  assert_eq(
    @paramtext.field("line one\r\nline two"),
    "\"line one\r\nline two\"",
  )
  assert_eq(@paramtext.quoted("Plate"), "\"Plate\"")
  assert_eq(@paramtext.quoted("=A1"), "\"'=A1\"")
  assert_eq(@paramtext.quoted("-5"), "\"-5\"")
}

///|
test "the separator is read from the header outside quotes" {
  for
    pair in [
      ("name,expression", ','),
      ("name;expression", ';'),
      ("name;a,b", ','),
      ("\"a,b\";c", ';'),
      ("\"a;b\"", ','),
      ("name", ','),
      ("", ','),
    ] {
    assert_eq(@paramtext.separator(pair.0), pair.1)
  }
}

///|
/// Random fields from an alphabet heavy in what matters: every formula start,
/// apostrophes, quotes, separators, spaces, digits and the letters of `inf` and
/// `NaN`. Each one reads back exactly, never starts a formula once written unless it
/// is a whole number, and is quoted whenever it holds a separator.
test "every field reads back and never starts a formula" {
  let formula_starts = [
    '=', '+', '-', '@', '\t', '\r', '\n', '＝', '＋', '－', '＠',
  ]
  let alphabet = "'''\"\";,.eE0123456789 infaNxé".to_array()
  alphabet.append(formula_starts)
  let pieces = alphabet.map(c => c.to_string())
  let pick = { seed: 0x9e3779b97f4a7c15UL, }
  // A finite number by the original's `parse::<f64>`, told another way than `field`
  // does: the pieces have no `_`, which only MoonBit reads.
  let is_number = (text : String) => {
    let start = text.strip_prefix("+").unwrap_or(text)
    if start.has_prefix("+") || (start.has_prefix("-") && text.has_prefix("+")) {
      false
    } else {
      let x = @string.parse_double(start) catch { _ => return false }
      !x.is_nan() && !x.is_inf()
    }
  }
  for _ in 0..<50_000 {
    let text = pick.text(pieces, 12)
    let written = @paramtext.field(text)
    let quoted = written.length() >= 2 &&
      written.has_prefix("\"") &&
      written.has_suffix("\"")
    let inner = if quoted {
      written[1:written.length() - 1]
      .to_owned()
      .replace_all(old="\"\"", new="\"")
    } else {
      written
    }
    assert_eq(@paramtext.unguard(inner).to_owned(), text)
    let start = inner.trim_start(chars=" ")
    assert_true(
      !(start.get_char(0) is Some(c) && formula_starts.contains(c)) ||
      is_number(text),
      msg="\{text} written as \{written}",
    )
    assert_true(
      !text.contains_any(chars=",;\"\t\r\n") || written.has_prefix("\""),
      msg="\{text} written as \{written}",
    )
    assert_eq(
      @paramtext.quoted(text),
      "\"" + inner.replace_all(old="\"", new="\"\"") + "\"",
    )
  }
}
