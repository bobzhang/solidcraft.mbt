// Ported from the tests of `crates/doc/src/text_params.rs`,
// `crates/doc/src/params.rs` and `crates/engine/src/cmd/parameters_tests.rs`, their
// parts that need no design.

///|
test "mass parameters show kilograms in the words" {
  let vals = values([("Weight", "2", "kg"), ("SmallWeight", "125", "g")])
  let none = @paramtext.TextLookup::new([])
  let words = (s : String) => none.eval_words(s, vals, "mm")
  assert_eq(words("'Weight: ' + Weight"), "Weight: 2 kg")
  assert_eq(words("SmallWeight"), "0.125 kg")
  assert_eq(words("number(Weight, 2)"), "2.00")
  assert_eq(words("number(SmallWeight)"), "0.125")
  vals["SquaredMass"] = { v: 4.0, len: 0, ang: 0, mass: 2, }
  assert_eq(
    refusal(() => words("SquaredMass")),
    "expression: `SquaredMass`: expression: a text shows lengths, angles, masses and plain numbers only",
  )
  refusal(() => words("number(SquaredMass)")) |> ignore
}

///|
/// A number expression inside `number()`: the words show its value, hostile input is
/// refused.
test "number shows a number expression" {
  let vals = values([("m_left", "5", "mm")])
  let none = @paramtext.TextLookup::new([])
  let words = (s : String) => none.eval_words(s, vals, "mm")
  assert_eq(words("'M' + number(max(m_left, 2 mm) / (1 mm), 0)"), "M5")
  assert_eq(words("number(m_left * 2, 1)"), "10.0")
  for
    bad in [
      "number(m_left +, 0)", "number(m_left / 0)", "number(nope + 1)", "number((m_left)",
      "number(m_left,)", "number('a' + 1)",
    ] {
    refusal(() => words(bad)) |> ignore
  }
  assert_eq(
    refusal(() => words("number(nope + 1)")),
    "expression: number(nope + 1): expression: unknown parameter `nope`",
  )
}

///|
/// A text parameter typed as a words expression that reads a parameter is built from
/// it and follows it; any other input stays a text as typed. A name it can't read and
/// a circle are errors, not a crash or a hang.
test "a text parameter built from a number parameter follows it" {
  let count = (k : String) => values([("k", k, "")])
  let params = [
    typed("code", " \"STRIP-\" + number(k, 0) "),
    typed("label", "code + '-L'"),
    typed("plain", "STRIP-4"),
    typed("big", "'S' + number(if(gt(k, 9), k, 0), 0)"),
  ]
  assert_true(params[0].built && !params[2].built)
  assert_eq(params[0].text, "\"STRIP-\" + number(k, 0)")
  let read = (name : String, vals : Map[String, @expr.Value]) => {
    @paramtext.text_value(params, name, vals, "mm")
  }
  let vals = count("4")
  assert_eq(read("code", vals), "STRIP-4")
  assert_eq(read("label", vals), "STRIP-4-L")
  assert_eq(read("big", vals), "S0")
  assert_eq(
    @paramtext.TextLookup::new(params).eval_words(
      "label + '/' + plain", vals, "mm",
    ),
    "STRIP-4-L/STRIP-4",
  )
  let vals = count("12")
  assert_eq(read("code", vals), "STRIP-12")
  assert_eq(read("label", vals), "STRIP-12-L")
  assert_eq(read("big", vals), "S12")
  // Typed again as a text, it is a text again.
  params[0] = typed("code", "'STRIP-9'")
  assert_false(params[0].built)
  assert_eq(read("code", vals), "STRIP-9")
  params[0] = typed("code", "'x' + nope")
  assert_eq(
    refusal(() => read("code", vals)),
    "expression: unknown parameter `nope`",
  )
  params[0] = typed("code", "'x' + label")
  assert_eq(
    refusal(() => read("label", vals)),
    "expression: text parameters are built from each other in a circle: label → code → label",
  )
  // Saved with its flag, and read back built.
  let reopened = params.map(p => {
    @paramtext.TextParam::read(@json.parse(p.to_json().stringify()))
  })
  assert_eq(reopened, params)
  assert_true(reopened[3].built && !reopened[2].built)
  assert_eq(@paramtext.text_value(reopened, "big", vals, "mm"), "S12")
}

///|
/// `caption` of the parameter groups' test in `crates/doc/src/params.rs`.
test "names with dots are read in the words" {
  let params = [
    typed("servo.label", "Part"),
    typed("caption", "servo.label + \" \" + number(servo.mount.width)"),
  ]
  let vals = values([("servo.mount.width", "11", "mm")])
  assert_eq(@paramtext.text_value(params, "caption", vals, "mm"), "Part 11")
}

///|
/// A name that has no text of its own but is there, or is a text where a number goes.
test "a name that can't be shown is told apart from one that is not there" {
  let params = [typed("label", "A")]
  let texts = @paramtext.TextLookup::new(params)
  let said = (words : String) => {
    refusal(() => {
      texts.eval_words(words, Map([]), "mm", has_parameter=name => name == "w")
    })
  }
  assert_eq(said("w"), "expression: `w` has no value")
  assert_eq(said("v"), "expression: unknown parameter `v`")
  assert_eq(
    said("number(label)"),
    "expression: `label` is a text parameter: number() takes a number parameter",
  )
  assert_eq(
    said("number(label + 1)"),
    "expression: number(label + 1): expression: `label` is a text parameter: number() takes a number",
  )
  assert_eq(
    refusal(() => texts.text_value("nope", Map([]), "mm")),
    "expression: unknown text parameter `nope`",
  )
}

///|
test "of a repeated name the first wins, and a text wins over a number" {
  let params = [
    typed("a", "first"),
    typed("a", "second"),
    typed("b", "'<' + a"),
  ]
  let vals = values([("a", "5", "mm")])
  assert_eq(@paramtext.text_value(params, "b", vals, "mm"), "<first")
}

///|
/// Circles of one text and of many, and texts that read each other so many times that
/// reading them all would take forever.
test "texts that read each other without an end are refused" {
  let read = (params : Array[@paramtext.TextParam], name : String) => {
    @paramtext.text_value(params, name, Map([]), "mm")
  }
  assert_eq(
    refusal(() => read([typed("a", "'x' + a")], "a")),
    "expression: text parameters are built from each other in a circle: a → a",
  )
  // The circle is named from where it closes.
  let into = [
    typed("start", "'x' + a"),
    typed("a", "b + '-'"),
    typed("b", "'-' + a"),
  ]
  assert_eq(
    refusal(() => read(into, "start")),
    "expression: text parameters are built from each other in a circle: a → b → a",
  )
  let chain = (n : Int32) => {
    Array::makei(n, i => {
      if i + 1 == n {
        typed("t\{i}", "end")
      } else {
        typed("t\{i}", "'' + t\{i + 1}")
      }
    })
  }
  // 256 built texts and the plain one at the end.
  assert_eq(read(chain(257), "t0"), "end")
  let too_many = "expression: text parameters read each other more than 256 times"
  assert_eq(refusal(() => read(chain(258), "t0")), too_many)
  let doubling = Array::makei(60, i => {
    if i == 59 {
      typed("t59", "'' + 'x' + k")
    } else {
      typed("t\{i}", "'' + t\{i + 1} + t\{i + 1}")
    }
  })
  doubling.push(typed("k", ""))
  assert_eq(refusal(() => read(doubling, "t0")), too_many)
  // One text read again is no circle.
  let twice = [
    typed("a", "'<' + b + b"),
    typed("b", "c + '.'"),
    typed("c", "C"),
  ]
  assert_eq(read(twice, "a"), "<C.C.")
}

///|
test "a text that comes to more than 4096 bytes is refused" {
  let params = [typed("a", "x".repeat(4000)), typed("b", "a + '-' + a")]
  assert_eq(
    refusal(() => @paramtext.text_value(params, "b", Map([]), "mm")),
    "expression: the text is too long",
  )
}

///|
test "what a design saves of a text parameter" {
  let saved = (p : @paramtext.TextParam) => p.to_json().stringify()
  assert_eq(saved(typed("a", "TAG")), "{\"name\":\"a\",\"text\":\"TAG\"}")
  assert_eq(
    saved({ ..typed("a", "'x' + k"), comment: "c", }),
    "{\"name\":\"a\",\"text\":\"'x' + k\",\"comment\":\"c\",\"built\":true}",
  )
  let read = (text : String) => {
    @paramtext.TextParam::read(
      @json.parse(text) catch {
        _ => raise @paramtext.Invalid("no JSON")
      },
    )
  }
  assert_eq(
    read("{\"text\":\"TAG\",\"name\":\"a\",\"new\":1}"),
    typed("a", "TAG"),
  )
  // The flag counts, not what the text looks like.
  let kept = read("{\"name\":\"a\",\"text\":\"'x' + k\",\"built\":false}")
  assert_eq(@paramtext.text_value([kept], "a", Map([]), "mm"), "'x' + k")
  assert_eq(refusal(() => read("{\"name\":\"a\"}")), "missing field `text`")
  assert_eq(refusal(() => read("{\"text\":\"a\"}")), "missing field `name`")
  for
    bad in [
      "[]", "null", "3", "{\"name\":1,\"text\":\"\"}", "{\"name\":\"a\",\"text\":null}",
      "{\"name\":\"a\",\"text\":\"\",\"comment\":null}", "{\"name\":\"a\",\"text\":\"\",\"built\":1}",
    ] {
    refusal(() => read(bad)) |> ignore
  }
}

///|
test "the text unit in any case" {
  for unit in ["text", "Text", "TEXT", "tExT", " Text ", "\u{a0}text\t"] {
    assert_true(@paramtext.is_text_unit(unit), msg=unit)
  }
  for unit in ["Textual", "MM", "", "te xt", "ｔext"] {
    assert_false(@paramtext.is_text_unit(unit), msg=unit)
  }
}

///|
/// A text typed quoted whole that reads like one built from parameters, one with a
/// space at an end and one in quotes itself, stay those texts through an export, as a
/// built text stays built.
test "a text is exported so that an import gives it back" {
  for
    pair in [
      ("'STRIP-' + number(k, 0)", "'STRIP-' + number(k, 0)"),
      ("'\"A\" + k'", "'\"A\" + k'"),
      ("'\"it''s\" + k'", "'\"it''s\" + k'"),
      ("'Part '", "'Part '"),
      ("' - '", "' - '"),
      ("'\"A\"'", "'\"A\"'"),
      ("'''tis'''", "\"'tis'\""),
      ("' =x '", "' =x '"),
      ("TAG-1", "TAG-1"),
      ("k", "k"),
    ] {
    let param = typed("t", pair.0)
    let exported = @paramtext.exported(param.text, param.built)
    assert_eq(exported, pair.1)
    assert_eq(typed("t", exported), param)
    let csv = @paramtext.write_rows([
      {
        name: "t",
        unit: "text",
        expression: exported,
        value: None,
        comment: "",
        favorite: false,
      },
    ])
    assert_eq(typed("t", @paramtext.read_rows(csv)[0].expression), param)
  }
}

///|
/// A long text with many apostrophes and a space at its end, typed inside double
/// quotes, is exported inside double quotes too. Exported inside single quotes, each
/// apostrophe would be doubled, and the import would refuse the export as longer than
/// 4096 bytes.
test "a long text full of apostrophes exports no longer than it was typed" {
  let text = "it's ".repeat(818)
  let param = typed("note", "\"\{text}\"")
  assert_eq(param.text, text)
  let csv = @paramtext.write_rows([
    {
      name: "note",
      unit: "text",
      expression: @paramtext.exported(param.text, param.built),
      value: None,
      comment: "",
      favorite: false,
    },
  ])
  assert_eq(typed("note", @paramtext.read_rows(csv)[0].expression), param)
}
