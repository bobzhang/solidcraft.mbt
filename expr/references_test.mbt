///|
test "qualified parameters are single references but point coordinates are not" {
  let e = "servo.width + 2 * servo.mounting.hole + .5 mm + servo.width"
  assert_eq(@expr.references(e), ["servo.width", "servo.mounting.hole"])
  assert_true(@expr.point_members(e).is_empty())
  assert_eq(@expr.rename_reference(e, "width", "other"), e)
  let mixed = "servo.width + servo.x + line.start.y"
  assert_eq(@expr.references(mixed), ["servo.width"])
  assert_eq(@expr.point_members(mixed), [("servo", "x"), ("line.start", "y")])
  assert_eq(
    @expr.rename_reference(mixed, "servo.width", "pcb.width"),
    "pcb.width + servo.x + line.start.y",
  )
  let defs = [
    def("servo.width", "2.5 cm", "mm"),
    def("servo.mounting.hole", "1 mm", "mm"),
    def("answer", e, "mm"),
  ]
  let (values, errors) = @expr.eval_params(defs, 1.0)
  assert_eq(errors.to_array(), [])
  assert_eq(values["answer"], @expr.Value::length(52.5))
  let cycle = [def("a.width", "b.width", "mm"), def("b.width", "a.width", "mm")]
  assert_eq(@expr.eval_params(cycle, 1.0).1.length(), 2)
  assert_eq(@expr.definition("servo.width = 1"), Some(("servo.width", "1")))
  for bad in ["servo.", "servo..width", ".servo.width", "servo.missing"] {
    ignore(refusal(() => @expr.eval_with(bad, no_names)))
  }
}

///|
test "rename and literals" {
  let rename = @expr.rename_reference
  let rename_word = @expr.rename_word
  assert_eq(
    rename("width*2 + widths + width(1) + sin(width)", "width", "w"),
    "w*2 + widths + width(1) + sin(w)",
  )
  assert_eq(rename("10 mm", "mm", "x"), "10 mm")
  // An older build's reading renames a word even where it is now a unit; calls
  // stay.
  assert_eq(
    rename_word("10 mm + mm(1) + mms + sin(mm) + 2mm^2", "mm", "mm_param"),
    "10 mm_param + mm(1) + mms + sin(mm_param) + 2mm_param^2",
  )
  assert_eq(
    rename_word("width*2 + width(1)", "width", "w"),
    rename("width*2 + width(1)", "width", "w"),
  )
  assert_eq(
    rename_word("1 $ mm", "mm", "x"),
    "1 $ mm",
    msg="text that doesn't lex is kept",
  )
  let is_literal = @expr.is_literal
  let is_bare_number = @expr.is_bare_number
  assert_true(is_literal("20") && is_literal("-1.5 in") && is_literal("3 deg"))
  assert_true(
    !is_literal("d1") && !is_literal("2 * 3") && !is_literal("2 width"),
  )
  assert_true(
    is_bare_number(" -1.5 ") &&
    is_bare_number("+2") &&
    !is_bare_number("20 mm") &&
    !is_bare_number("(2)"),
  )
  // A leading `=` only marks a formula: `=5` is the bare number `5`, not `==5`.
  assert_true(
    is_bare_number("=5") &&
    is_bare_number(" = -1.5") &&
    !is_bare_number("=5 mm") &&
    !is_bare_number("==5") &&
    !is_bare_number("=d3"),
  )
  assert_eq(@expr.length_unit_or_mm(" in "), "in")
  assert_eq(@expr.length_unit_or_mm("deg"), "mm")
  assert_eq(@expr.length_unit_or_mm(""), "mm")
}

///|
/// A rename to a name that starts like an exponent (`e3`) keeps a product
/// written without a sign (`2x`) a product: closed up, `2e3` would read as the
/// number 2000.
test "a rename keeps the new name apart from the number before it" {
  let rename = @expr.rename_reference
  assert_eq(rename("2x", "x", "e3"), "2 e3")
  assert_eq(rename("2x + 1.5x", "x", "E3"), "2 E3 + 1.5 E3")
  assert_eq(rename("2x+1", "x", "e"), "2 e+1")
  assert_eq(rename("2 1/8x-1", "x", "e"), "2 1/8 e-1")
  assert_eq(@expr.rename_word("2x", "x", "e3"), "2 e3")
  // Nothing would join: a space is there, no number is before it, or the name
  // can't be an exponent.
  assert_eq(rename("2 x + (2)x + x", "x", "e3"), "2 e3 + (2)e3 + e3")
  assert_eq(rename("2x + 2x*3", "x", "edge"), "2edge + 2edge*3")
  assert_eq(rename("2x + 1", "x", "e"), "2e + 1")
  let worth = (s : String, name : String) => {
    let lookup = (n : String) => {
      guard n == name else { raise @expr.ExprError("unknown parameter `\{n}`") }
      @expr.Value::num(7.0)
    }
    @expr.eval_with(s, lookup).v
  }
  // Before a sign alone, `e` is no exponent, but a mixed number stops being one
  // there: `2 1/8e+e` is 2 × 1/8 × e + e. A name that stood so still stands so,
  // and a name that did not is kept apart, so each expression keeps its value.
  assert_eq(rename("2 1/8e+e", "e", "E"), "2 1/8E+E")
  assert_eq(worth("2 1/8e+e", "e"), 8.75)
  assert_eq(worth("2 1/8E+E", "E"), 8.75)
  assert_eq(rename("2 1/8x+x", "x", "e"), "2 1/8 e+e")
  assert_eq(worth("2 1/8x+x", "x"), 21.875)
  assert_eq(worth("2 1/8 e+e", "e"), 21.875)
  assert_eq(rename("2e+e", "e", "e3"), "2 e3+e3")
  for
    pair in [
      ("2x", "e3"),
      ("2x + 1", "E3"),
      ("2x+1", "e"),
      ("2x-1", "e"),
      ("2.x", "e3"),
      ("1,5x", "e2"),
      ("2 1/8x", "e3"),
      ("2 1/8x+1", "e"),
      ("2x^2", "e2"),
      ("２x", "e3"),
    ] {
    let (typed, to) = pair
    let renamed = rename(typed, "x", to)
    assert_eq(
      worth(renamed, to),
      worth(typed, "x"),
      msg="\{typed} renamed to \{renamed}",
    )
  }
}

///|
/// `name = expression` splits at the first `=` when the left side is shaped like
/// a name; the right side is any text, checked by whoever evaluates it.
test "definitions split on a name and an equals sign" {
  for
    split in [
      ("w = 20", "w", "20"),
      ("w=20", "w", "20"),
      ("  w  =  20 mm ", "w", "20 mm"),
      ("w = (a + b) / 2", "w", "(a + b) / 2"),
      ("w = 2 * (3 + sin(45 deg))", "w", "2 * (3 + sin(45 deg))"),
      ("w = 1 in - 5.4 mm", "w", "1 in - 5.4 mm"),
      ("_w1 = 1", "_w1", "1"),
      ("szerokość = 20", "szerokość", "20"),
      // A `#` before the name marks it as a new parameter's.
      ("#w = 20", "w", "20"),
      ("  #w=20 mm", "w", "20 mm"),
      // Reserved names split too: the parameter check names the reason.
      ("mm = 5", "mm", "5"),
      ("w = a = 3", "w", "a = 3"),
      // An empty expression is the caller's error to report.
      ("w =", "w", ""),
      ("w = ", "w", ""),
    ] {
    let (text, name, rhs) = split
    assert_eq(@expr.definition(text), Some((name, rhs)), msg=text)
  }
  for
    text in [
      "20", "20 mm", "width / 2", "= 20", "=", "", "2w = 3", "a b = 3", "a-b = 3",
      "w.x = 3", "(w) = 3", "-w = 3", "# = 3", "#= 3", "##w = 3", "# w = 3", "#2w = 3",
      "#w", "w == 3",
    ] {
    assert_eq(@expr.definition(text), None, msg=text)
  }
}

///|
/// Until the design stores it, a definition is worth its expression: the name is
/// not a reference, it is never a plain number, and it renames like its
/// expression.
test "a definition evaluates as its expression" {
  let rename = @expr.rename_reference
  let ev = (s : String) => {
    let look = (n : String) => {
      guard n == "a" else { raise @expr.ExprError("unknown parameter `\{n}`") }
      @expr.Value::length(4.0)
    }
    @expr.eval_with(s, look).to_kind(Length)
  }
  assert_eq(ev("w = 20"), 20.0)
  assert_eq(ev("#w = a * 2"), 8.0)
  assert_eq(ev("szerokość=1 in"), 25.4)
  assert_eq(@expr.references("w = a + b"), ["a", "b"])
  assert_true(@expr.references("w = 3").is_empty())
  assert_eq(rename("w = a * 2", "a", "len"), "w = len * 2")
  assert_eq(rename("a = a * 2", "a", "len"), "a = len * 2")
  assert_true(!@expr.is_literal("w = 20") && !@expr.is_bare_number("w = 20"))
  assert_true(refusal(() => ev("w = w")).contains("unknown parameter `w`"))
  assert_true(
    refusal(() => ev("w =")).contains("`w =` needs a value after the `=`"),
  )
  for bad in ["w = = 3", "2 = 3", "w == 3", "w = 3 = 4", "= 5 ="] {
    ignore(refusal(() => ev(bad)))
  }
  // A diameter definition kept as a radius, `(D = 8) / 2`, is worth half its
  // expression; only that whole shape, so other text with an `=` inside still
  // fails.
  let halved = @expr.halved_definition
  assert_eq(ev("(D = 8) / 2"), 4.0)
  assert_eq(ev("(#D = (a + 4)) / 2"), 4.0)
  assert_eq(halved("(D = (a + 4)) / 2"), Some(("D", "(a + 4)")))
  // Full-width parentheses inside count as the lexer reads them, and the slices
  // stay in the text as typed.
  assert_eq(halved("(D = (8\u{FF09}) / 2"), Some(("D", "(8\u{FF09}")))
  assert_eq(ev("(D = (8\u{FF09}) / 2"), 4.0)
  assert_eq(
    halved("(D = \u{FF08}8\u{FF09}) / 2"),
    Some(("D", "\u{FF08}8\u{FF09}")),
  )
  assert_eq(ev("(D = \u{FF08}a + 4\u{FF09}) / 2"), 4.0)
  assert_eq(@expr.references("(D = a * 2) / 2"), ["a"])
  assert_eq(rename("(a = a * 2) / 2", "a", "len"), "(a = len * 2) / 2")
  for
    bad in [
      "(D = 8) / 3", "(D = 8) + (1) / 2", "2 * (D = 8) / 2", "(2 = 8) / 2", "(D == 8) / 2",
    ] {
    assert_true(halved(bad) is None, msg=bad)
    ignore(refusal(() => ev(bad)))
  }
}
