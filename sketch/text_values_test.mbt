// Tests of what texts come to with the design's parameters. The original has none for
// `apply_text_values` itself; the limits and words of its errors are those of its code.

///|
/// A sketch with one text whose numbers and words are `exprs`.
fn lettered(exprs : Json, style? : Json) -> @sketch.Sketch raise {
  let json = saved(@sketch.Sketch::new())
  let source : Map[String, Json] = {
    "type": "text",
    "text": "saved",
    "at": [1.0, 2.0],
    "height": 5.0,
    "angle": 0.25,
    "exprs": exprs,
  }
  if style is Some(style) {
    source["style"] = style
  }
  set_field(json, "links", [
    { "id": "j1", "kind": "text", "source": Json::object(source) },
  ])
  @sketch.Sketch::from_json(json)
}

///|
/// Words from two text parameters and the numbers of `values`, in millimetres.
fn worded(
  values : Map[String, @expr.Value],
) -> (String) -> String raise @paramtext.TextError {
  let params : Array[@paramtext.TextParam] = [
    { name: "Label", text: "AB", built: false, comment: "", },
    { name: "Blank", text: " \u{2028} ", built: false, comment: "", },
    { name: "Long", text: "x".repeat(1001), built: false, comment: "", },
    { name: "Most", text: "\u{1f600}".repeat(1000), built: false, comment: "", },
    {
      name: "Lines",
      text: "a\r\nb\rc\nd\u{2028}\u{feff}e",
      built: false,
      comment: "",
    },
  ]
  let lookup = @paramtext.TextLookup::new(params)
  e => lookup.eval_words(e, values, "mm")
}

///|
fn text_refusal(
  exprs : Json,
  values : Map[String, @expr.Value],
) -> String raise {
  let sk = lettered(exprs)
  refused_by(() => sk.text_values(values, worded(values)) |> ignore)
}

///|
test "a text's numbers and words follow the parameters" {
  let sk = lettered(
    {
      "x": "W / 2",
      "y": "3",
      "height": "W / 8",
      "angle": "A",
      "letter_spacing": "0 - W / 100",
      "line_spacing": "n / 2",
      "text": "Label + '-' + number(W)",
    },
    style={ "bold": true, "letter_spacing": 1.0 },
  )
  let before = saved(sk)
  let values = {
    "W": mm(80.0),
    "A": @expr.Value::angle(0.5),
    "n": @expr.Value::num(3.0),
  }
  guard sk.text_values(values, worded(values)) is [text] else {
    fail("one text")
  }
  assert_eq(text.id, "j1")
  assert_eq(text.at, v(40.0, 3.0))
  assert_eq(text.height, 10.0)
  assert_eq(text.angle, 0.5)
  assert_eq(text.letter_spacing, -0.8)
  assert_eq(text.line_spacing, 1.5)
  assert_true(text.words.has_prefix("AB-80"))
  assert_true(text.changed)
  // The sketch keeps what its curves were made from.
  assert_eq(saved(sk), before)
}

///|
test "bare numbers beside lengths in a text are in the design's unit" {
  let sk = lettered({ "height": "W + 1", "x": "2" })
  let values = Map([("W", mm(25.4)), (@sketch.DESIGN_LEN, mm(25.4))])
  guard sk.text_values(values, worded(values)) is [text] else {
    fail("one text")
  }
  assert_eq(text.height, 50.8)
  assert_eq(text.at, v(2.0, 2.0))
}

///|
test "a text is out of date only while something in it is not as it was saved" {
  let sk = lettered({ "height": "W / 8" })
  let of_width = (w : Double) => {
    let values = { "W": mm(w) }
    sk.text_values(values, worded(values))
  }
  assert_false(of_width(40.0)[0].changed)
  assert_true(sk.unfollowed(texts=of_width(40.0)).is_empty())
  assert_true(of_width(48.0)[0].changed)
  assert_eq(sk.unfollowed(texts=of_width(48.0)).map(u => u.id), ["j1"])
  assert_eq(sk.unfollowed().map(u => u.id), ["j1"])
  // One without expressions is never.
  let plain = lettered({})
  guard plain.text_values(Map([]), worded(Map([]))) is [text] else {
    fail("one text")
  }
  assert_false(text.changed)
  assert_eq(text.words, "saved")
  assert_eq(text.line_spacing, 1.0)
}

///|
test "line breaks and characters that print nothing are cleaned" {
  let sk = lettered({ "text": "Lines" })
  assert_eq(sk.text_values(Map([]), worded(Map([])))[0].words, "a\nb\nc\nd\ne")
  // As many characters as a text may have, each two units long.
  let sk = lettered({ "text": "Most" })
  assert_eq(
    sk.text_values(Map([]), worded(Map([])))[0].words.iter().count(),
    1000,
  )
}

///|
test "what a text cannot be is refused" {
  let values = { "W": mm(80.0), "z": @expr.Value::num(0.0) }
  let refused = (exprs : Json) => text_refusal(exprs, values)
  assert_eq(refused({ "height": "0 - W" }), "a text's height must be positive")
  assert_eq(
    refused({ "height": "W * 1250" }),
    "a text's height must be less than 100000 mm",
  )
  assert_eq(
    refused({ "line_spacing": "z" }),
    "a text's line spacing must be a positive factor",
  )
  assert_eq(
    refused({ "x": "Q" }),
    "expression: text X: expression: unknown parameter `Q`",
  )
  assert_true(refused({ "angle": "W" }).has_prefix("expression: text angle: "))
  assert_true(
    refused({ "text": "Q" }).has_prefix("expression: text: expression: "),
  )
  assert_eq(
    refused({ "text": "Blank" }),
    "text: `Blank` gives no words, or too many",
  )
  assert_eq(
    refused({ "text": "Long" }),
    "text: `Long` gives no words, or too many",
  )
}
