// Ported from the tests of `crates/doc/src/text_params.rs`.

///|
test "words expressions join quoted texts and parameters" {
  let look = (name : String, _ : @paramtext.Shown) => {
    match name {
      "Label" => "TAG-1"
      _ => raise @paramtext.Expression("unknown text parameter `\{name}`")
    }
  }
  assert_eq(@paramtext.eval("Label + '-L'", look), "TAG-1-L")
  assert_eq(@paramtext.eval("\"it's \" + Label", look), "it's TAG-1")
  assert_eq(@paramtext.eval("'it''s'", look), "it's")
  assert_eq(@paramtext.eval("'a+b' + 'c'", look), "a+bc")
  for
    bad in [
      "", "Label +", "+ 'a'", "Label 'a'", "'open", "Label - 'a'", "Other",
    ] {
    refusal(() => @paramtext.eval(bad, look)) |> ignore
  }
  debug_inspect(
    @paramtext.references("Label + 'Label' + Other + Label"),
    content=(
      #|["Label", "Other"]
    ),
  )
  assert_eq(
    @paramtext.rename_reference("Label+'Label-' + Label", "Label", "Tag"),
    "Tag+'Label-' + Tag",
  )
  assert_eq(@paramtext.unquote(" 'A B' "), "A B")
  assert_eq(@paramtext.unquote("\"it''s\""), "it''s")
  assert_eq(@paramtext.unquote("'it''s'"), "it's")
  assert_eq(@paramtext.unquote("'a' + 'b'"), "'a' + 'b'")
  assert_eq(@paramtext.unquote("TAG-1"), "TAG-1")
}

///|
test "what is wrong with a words expression is said as the original says it" {
  let said = (s : String) => {
    refusal(() => @paramtext.eval(s, (name, _) => name))
  }
  let usage = "expression: number() takes a number parameter or expression and, if wanted, its decimals: number(Width, 2)"
  for
    pair in [
      ("", "expression: the text expression is empty"),
      (" \u{3000}", "expression: the text expression is empty"),
      ("a +", "expression: the text expression ends with +"),
      (
        "a - b", "expression: unexpected `-`: a text expression joins quoted texts and text parameters with +",
      ),
      (
        "+ a", "expression: unexpected `+`: a text expression joins quoted texts and text parameters with +",
      ),
      ("'a", "expression: a text in quotes (') is not closed"),
      ("\"a\"\"", "expression: a text in quotes (\") is not closed"),
      ("a..b", "expression: invalid text parameter path `a..b`"),
      ("p1.x", "expression: invalid text parameter path `p1.x`"),
      ("number()", usage),
      ("number(a, 256)", usage),
      ("number(a, 99999999999999999999)", usage),
      ("number(a, 9)", "expression: number() shows at most 8 decimals"),
      ("number(a + 1)", "expression: number() takes a number parameter here"),
      ("x".repeat(4097), "expression: text expression too long"),
      ("é".repeat(2049), "expression: text expression too long"),
    ] {
    assert_eq(said(pair.0), pair.1)
  }
  // 4096 bytes are not too many.
  assert_eq(
    @paramtext.eval("'" + "é".repeat(2047) + "'", (name, _) => name),
    "é".repeat(2047),
  )
}

///|
/// A number parameter in the words shows its value; `number()` drops the unit and can
/// fix the decimals; a rename reaches inside `number()`.
test "number parameters show their value in the words" {
  let look = (name : String, show : @paramtext.Shown) => {
    match name {
      "Width" => @paramtext.show_number(@expr.Value::length(85.0), "mm", show)
      "Gap" => @paramtext.show_number(@expr.Value::length(12.7), "in", show)
      "Tilt" =>
        @paramtext.show_number(@expr.Value::angle(radians(30.0)), "mm", show)
      "Count" => @paramtext.show_number(@expr.Value::num(4.0), "mm", show)
      "Area" =>
        @paramtext.show_number(@expr.Value::of_kind(Area, 1.0), "mm", show)
      _ => raise @paramtext.Expression("unknown parameter `\{name}`")
    }
  }
  assert_eq(@paramtext.eval("'Width: ' + Width", look), "Width: 85 mm")
  assert_eq(@paramtext.eval("Gap", look), "0.5 in")
  assert_eq(@paramtext.eval("Tilt + ' / ' + Count", look), "30° / 4")
  assert_eq(
    @paramtext.eval("number(Width) + 'x' + number( Width , 2 )", look),
    "85x85.00",
  )
  assert_eq(@paramtext.eval("number(Tilt, 1)", look), "30.0")
  for
    bad in [
      "number(Width", "number()", "number(Width, x)", "number(Width, 9)", "number(Width 2)",
      "Area", "number('a')",
    ] {
    refusal(() => @paramtext.eval(bad, look)) |> ignore
  }
  debug_inspect(
    @paramtext.references("number(Width, 1) + Count"),
    content=(
      #|["Width", "Count"]
    ),
  )
  debug_inspect(
    @paramtext.references("'M' + number(max(Width, 2 mm) / (1 mm), 0)"),
    content=(
      #|["Width"]
    ),
  )
  assert_eq(
    @paramtext.rename_reference(
      "number( max(Width, 2 mm) / (1 mm) , 0)", "Width", "W",
    ),
    "number( max(W, 2 mm) / (1 mm) , 0)",
  )
  assert_eq(
    @paramtext.rename_reference(
      "number(Width, 1) + Width + 'Width'", "Width", "W",
    ),
    "number(W, 1) + W + 'Width'",
  )
  assert_eq(
    @paramtext.show_number(@expr.Value::length(-0.0001), "mm", Named),
    "0 mm",
  )
  refusal(() => {
    @paramtext.show_number(@expr.Value::num(@double.not_a_number), "mm", Named)
  })
  |> ignore
}

///|
/// A value that rounds to nothing shows as `0`, never `-0`, whether the words give
/// the decimals or not.
test "a number that rounds to zero shows no minus sign" {
  let small = @expr.Value::length(-0.0004)
  assert_eq(@paramtext.show_number(small, "mm", Named), "0 mm")
  assert_eq(@paramtext.show_number(small, "mm", Number(None)), "0")
  assert_eq(@paramtext.show_number(small, "mm", Number(Some(0))), "0")
  assert_eq(@paramtext.show_number(small, "mm", Number(Some(2))), "0.00")
  assert_eq(
    @paramtext.show_number(
      @expr.Value::angle(radians(-0.001)),
      "mm",
      Number(Some(1)),
    ),
    "0.0",
  )
  // A negative that does not round to zero keeps its sign.
  assert_eq(
    @paramtext.show_number(@expr.Value::length(-0.006), "mm", Number(Some(2))),
    "-0.01",
  )
  assert_eq(
    @paramtext.show_number(@expr.Value::length(-0.4), "mm", Number(Some(1))),
    "-0.4",
  )
}

///|
test "numbers are shown in the design's units and within a range" {
  let shown = (v : @expr.Value, units : String) => {
    @paramtext.show_number(v, units, Named)
  }
  assert_eq(shown(@expr.Value::length(1500.0), "m"), "1.5 m")
  assert_eq(shown(@expr.Value::length(1500.0), "cm"), "150 cm")
  // What is no length unit is read as millimetres.
  assert_eq(shown(@expr.Value::length(1500.0), "kg"), "1500 mm")
  assert_eq(shown(@expr.Value::length(1500.0), "nope"), "1500 mm")
  assert_eq(shown(@expr.Value::num(1.0e12), "mm"), "1000000000000")
  assert_eq(shown(@expr.Value::num(1200.0), "mm"), "1200")
  for
    x in [
      1.1e12, -1.1e12, @double.infinity, @double.neg_infinity, @double.not_a_number,
    ] {
    assert_eq(
      refusal(() => shown(@expr.Value::num(x), "mm")),
      "expression: the number is out of range for a text",
    )
  }
  assert_eq(
    refusal(() => shown(@expr.Value::of_kind(Volume, 1.0), "mm")),
    "expression: a text shows lengths, angles, masses and plain numbers only",
  )
}

///|
test "built texts are told from texts as typed" {
  for
    built in [
      "'STRIP-' + k", "\"STRIP-\" + k", "'STRIP-' + number(k, 0)", "number(k)", "Label + '-L'",
      "'S' + number(if(gt(k, 9), k, 0), 0)", " 'a' + k ",
    ] {
    assert_true(@paramtext.is_built(built), msg=built)
  }
  for
    typed in [
      "STRIP-4", "k", "'STRIP-4'", "'a' + 'b'", "concat(\"STRIP-\", k)", "M6 + washer",
      "a = b", "",
    ] {
    assert_false(@paramtext.is_built(typed), msg=typed)
  }
}

///|
/// A name in other letters, and one that only starts as `number` does.
test "names are read as Rust tells letters" {
  debug_inspect(
    @paramtext.references("'a' + größe + π2 + numbers + number + 長さ"),
    content=(
      #|["größe", "π2", "numbers", "number", "長さ"]
    ),
  )
  debug_inspect(
    @paramtext.references("servo.label + 'x' + number (servo.width)"),
    content=(
      #|["servo.label", "servo.width"]
    ),
  )
  assert_eq(
    @paramtext.rename_reference(
      "'😀' + größe + '😀größe'", "größe", "w",
    ),
    "'😀' + w + '😀größe'",
  )
  // `²` continues a name and starts none.
  debug_inspect(
    @paramtext.references("a²"),
    content=(
      #|["a²"]
    ),
  )
  assert_true(@paramtext.references("²a").is_empty())
  // What does not parse is left alone.
  assert_eq(@paramtext.rename_reference("k + ", "k", "n"), "k + ")
}

///|
/// Inch and foot marks after a number and constants work in `number()`; quoted texts
/// do not.
test "number takes unit marks and constants" {
  let none = @paramtext.TextLookup::new([])
  let words = (s : String) => none.eval_words(s, Map([]), "mm")
  assert_eq(words("number(1\" / (1 mm), 1)"), "25.4")
  assert_eq(words("number(1' / (1 mm), 1)"), "304.8")
  assert_eq(words("number(pi, 2)"), "3.14")
  for
    bad in [
      "number('a')", "number(\"a\")", "number('a)')", "number(\"a,1\")", "number(1 + 'a)')",
    ] {
    refusal(() => words(bad)) |> ignore
  }
  let look = (name : String, _ : @paramtext.Shown) => {
    match name {
      "Pitch" => "1.5"
      _ => raise @paramtext.Expression("unknown `\{name}`")
    }
  }
  assert_eq(@paramtext.eval("number(Pitch)", look), "1.5")
  debug_inspect(
    @paramtext.references("number(Pitch, 1)"),
    content=(
      #|["Pitch"]
    ),
  )
}
