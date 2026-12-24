///|
/// `all_kinds` lists every kind once: a new kind fails to build in this match,
/// which counts them, so it can't be left out of it (where `of_dims` would never
/// find it).
test "every kind is listed once" {
  let kinds = (k : Kind) => {
    match k {
      Length | Angle | Unitless | Mass | Volume | Area => 6
    }
  }
  assert_eq(all_kinds.length(), kinds(Length))
  for k in all_kinds {
    assert_eq(all_kinds.filter(x => x == k).length(), 1)
    assert_eq(Kind::of_dims(k.dims()), Some(k))
  }
}

///|
test "numbers print as Rust prints them" {
  for
    pair in [
      (2.0, "2"),
      (-0.0, "-0"),
      (0.1, "0.1"),
      (-2.5, "-2.5"),
      (1.0e21, "1000000000000000000000"),
      (1.2345e22, "12345000000000000000000"),
      (1.5e-7, "0.00000015"),
      (-1.0e-10, "-0.0000000001"),
      (infinity, "inf"),
      (-infinity, "-inf"),
      (infinity - infinity, "NaN"),
    ] {
    assert_eq(display_number(pair.0), pair.1)
  }
}

///|
test "number texts read as Rust reads them" {
  assert_eq(parse_number("5."), Some(5.0))
  assert_eq(parse_number(".5"), Some(0.5))
  assert_eq(parse_number("1e400"), Some(infinity))
  assert_eq(parse_number("1e-400"), Some(0.0))
  assert_eq(parse_number("7".repeat(4000)), Some(infinity))
  for bad in ["", ".", "..", "1..2", "1.2.3", ".e3"] {
    assert_eq(parse_number(bad), None, msg=bad)
  }
}

///|
/// The order of UTF-8 bytes: neither the shorter first, nor by UTF-16 unit.
test "names sort by code point" {
  let names = ["b", "ab", "\u{FF5E}", "\u{1F600}", "a", "é", ""]
  names.sort_by(compare_code_points)
  assert_eq(names, ["", "a", "ab", "b", "é", "\u{FF5E}", "\u{1F600}"])
}

///|
test "character classes are Unicode's" {
  for
    c in [
      'a', 'Z', 'µ', 'ª', 'ż', 'я', '中', 'ｍ', '\u{20000}', '\u{1D49C}',
    ] {
    assert_true(is_alphabetic(c) && is_alphanumeric(c), msg=c.to_string())
  }
  for c in ['0', '²', '³', '½', '１', '٣', 'Ⅷ'] {
    assert_true(is_alphanumeric(c), msg=c.to_string())
  }
  for
    c in ['_', '°', '×', '″', '€', ' ', '\u{0}', '\u{1F600}', '\u{FFFD}'] {
    assert_true(!is_alphanumeric(c), msg=c.to_string())
  }
  // Core has the numeric categories too, of an older Unicode: what it knows is
  // here.
  for code in 0x80..<0x20000 {
    if code.to_char() is Some(c) && c.is_numeric() {
      assert_true(in_ranges(numeric_ranges, code), msg=code.to_string())
    }
  }
}
