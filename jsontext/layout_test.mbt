// The original's tests of its layout, from `crates/doc/src/json_layout.rs`.

///|
test "without number lists it is the ordinary two space layout" {
  let v : Json = {
    "name": "Plate \"A\" {v2} [draft], 1:2",
    "path": "C:\\designs\\plate.sc",
    "notes": ["a,b", "", "\u{2300}20 mm", "\u{1F527}"],
    "empty_list": [],
    "empty_object": {},
    "flags": [true, false, null],
    "features": [
      { "id": 1, "kind": { "extrude": { "distance": 10.0 } } },
      { "id": 2, "name": "Sketch2" },
    ],
    "mixed": [1, "two", 3.5],
    "nested": [[{ "x": 1 }], [[]]],
  }
  assert_eq(@jsontext.pretty(v.stringify()), v.stringify(indent=2))
}

///|
test "a short list of numbers stays on one line" {
  let v = "{\"axis\":[0,0,1],\"rows\":[[1.0,0.0],[0.0,1.0]],\"text\":[1.4749999990191256,-0.0],\"tiny\":[1e-12,2.5e+20]}"
  assert_eq(
    @jsontext.pretty(v),
    "{\n  \"axis\": [0, 0, 1],\n  \"rows\": [\n    [1.0, 0.0],\n    [0.0, 1.0]\n  ],\n  \"text\": [1.4749999990191256, -0.0],\n  \"tiny\": [1e-12, 2.5e+20]\n}",
  )
}

///|
test "a long list of numbers keeps one a line" {
  let list = (n : Int32) => {
    let numbers = Array::makei(n, i => i.to_string()).join(",")
    @jsontext.pretty("{\"v\":[\{numbers}]}").split("\n").count()
  }
  assert_eq(list(17), 17 + 4)
  assert_eq(list(16), 3)
}

///|
test "the text reads back as the same value" {
  let v = @json.parse(
    "{\"a\":[1,2],\"b\":{\"c\":[[-1.5e-7,3],\"x,y\"],\"d\":[{\"e\":[0.1,0.2,0.3]}]},\"f\":\"]]}\"}",
  )
  let text = @jsontext.pretty(v.stringify())
  assert_true(@json.parse(text) == v)
  assert_eq(@jsontext.pretty(@json.parse(text).stringify()), text)
}

///|
test "broken text is laid out as far as it goes" {
  for
    broken in [
      "", "[", "{\"a\":[1,2", "\"open", "\"esc\\", "]]}}", "[1,2,", "{\"k\":\"\u{e9}\"",
      "\u{e9}[1]", " \u{e9} \"x", "]]]", "[\"open", "\u{e9}[",
    ] {
    @jsontext.pretty(broken) |> ignore
    @jsontext.compact(broken) |> ignore
    @jsontext.depth(broken) |> ignore
  }
}

///|
test "depth counts brackets outside strings" {
  assert_eq(@jsontext.depth("{\"a\": [1, {\"b\": \"[[[{{\"}]}"), 3)
  assert_eq(@jsontext.depth("[]"), 1)
  assert_eq(@jsontext.depth("12"), 0)
  assert_eq(@jsontext.depth("[".repeat(500) + "]".repeat(500)), 500)
}

///|
test "compact undoes any layout" {
  let v : Json = {
    "name": "a b\tc\r\nd",
    "pos": [40.5, 6.5],
    "rows": [[1, 0], [0, 1]],
    "f": [{ "x": "{ [ , ] }" }],
    "e": {},
  }
  let text = v.stringify()
  let laid_out = @jsontext.pretty(text)
  assert_eq(@jsontext.compact(laid_out), text)
  assert_eq(@jsontext.compact(laid_out.replace_all(old="\n", new="\r\n")), text)
  assert_eq(@jsontext.compact(v.stringify(indent=2)), text)
}
