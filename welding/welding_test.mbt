///|
fn model_of(root : Json) -> @build.Model raise {
  let base : Map[String, Json] = {
    "format": "solidcraft/99",
    "name": "m",
    "units": "mm",
    "next_id": 50,
    "params": [],
    "components": [],
    "occurrences": [],
    "features": [],
  }
  if root is Object(more) {
    for key, value in more {
      base[key] = value
    }
  }
  @build.Model::open(@utf8.encode(Json::object(base).stringify()))
}

///|
fn settings(asked : Json) -> @weld.Settings raise {
  guard asked is Object(asked) else { fail("not a request") }
  @welding.asked_settings(model_of({}), asked).0
}

///|
fn refusal(f : () -> Unit raise) -> String {
  try {
    f()
    "accepted"
  } catch {
    e => @timeline.said(e)
  }
}

///|
fn weld(id : Int32, number : Int32, asked : Json) -> Json raise {
  let settings = settings(asked)
  {
    "id": id,
    "number": number,
    "settings": settings.to_json(),
    "symbol": settings.symbol().to_json(),
  }
}

///|
fn saved(model : @build.Model, key : String) -> Json? raise {
  model.design.root().get(key)
}

///|
test "a request gives the settings it saves" {
  for name in @weld.types {
    settings({ "weld_type": Json::string(name) }).check()
  }
  for groove in @weld.grooves {
    let s = settings({
      "weld_type": "butt",
      "groove": Json::string(groove),
      "penetration": "partial",
      "size": { "h": "1 mm", "s": "2 mm" },
      "root": "backing_run",
      "root_gap": "0 mm",
      "add_fillet": true,
      "symbol_standard": "iso2553_2019_b",
    })
    assert_eq(s.groove, groove)
    assert_eq(s.size.get("s"), Some(2.0))
    assert_eq(s.root_gap, Some(0.0))
    assert_true(s.add_fillet)
    assert_eq(@weld.Settings::read(s.to_json()), s)
  }
  for root in @weld.roots {
    assert_eq(
      settings({ "weld_type": "butt", "root": Json::string(root) }).root,
      root,
    )
  }
  let s = settings({
    "weld_type": "fillet",
    "size": { "a": 3, "z1": 4, "z2": 6, "s": 5 },
  })
  assert_eq(s.size.get("z2"), Some(6.0))
  for mode in ["pitch", "count", "points"] {
    let s = settings({ "weld_type": "tack", "tack_mode": Json::string(mode) })
    assert_eq(s.tack_mode, mode)
  }
  let s = settings({
    "weld_type": "tack",
    "tack_mode": "count",
    "size": { "l": "5 mm", "n": "2+3" },
  })
  assert_eq(s.size.get("n"), Some(5.0))
  let s = settings({
    "weld_type": "butt",
    "size": { "h": "1 mm" },
    "process": "135",
    "side": "other",
    "ends": "rounded",
  })
  assert_eq((s.density, s.size.length(), s.side), (None, 1, "other"))
  let s = settings({
    "weld_type": "fillet",
    "process": "522+15",
    "position": "PB",
    "quality": "ISO 13919-1-C",
    "wps": "WPS-017",
    "ndt": { "methods": { "VT": 100, "UT": 10 }, "note": "to ISO 17640" },
    "tail_text": "see note 4",
    "filler": "ISO 14341-A G 3Si1",
  })
  assert_eq(s.position, Some("PB"))
  assert_eq(s.quality, Some("ISO 13919-1-C"))
  assert_eq(s.ndt.unwrap().methods.get("UT"), Some(10.0))
  assert_eq(
    s.symbol().tail,
    Some("522+15/ISO 13919-1-C/PB/ISO 14341-A G 3Si1/WPS WPS-017/see note 4"),
  )
  let s = settings({
    "weld_type": "seam",
    "spot_look": "marks_ball",
    "nugget_depth": 0.3,
  })
  assert_eq((s.spot_look, s.nugget_depth), ("marks_ball", Some(0.3)))
  let s = settings({
    "weld_type": "fillet",
    "spans": { "count": 2, "length_mm": "1 cm", "pitch_mm": "40 mm" },
  })
  let spans = s.spans.unwrap()
  assert_eq((spans.count, spans.length_mm, spans.pitch_mm), (2, 10.0, 40.0))
  let s = settings({
    "weld_type": "fillet",
    "both_sides": true,
    "other_side": { "weld_type": "fillet", "size": { "a": "0.5 cm" } },
  })
  assert_eq(s.other_side.unwrap().size.get("a"), Some(5.0))
  let s = settings({
    "weld_type": "fillet",
    "both_sides": true,
    "other_side": { "weld_type": "butt", "groove": "bevel" },
  })
  let other = s.other_side.unwrap()
  assert_eq((other.size.get("h"), other.face), (Some(1.0), "flat"))
  assert_eq(
    settings({ "weld_type": "fillet", "extent": ["5 mm", "2 cm"] }).extent,
    Some((5.0, 20.0)),
  )
  let row : Json = { "count": 4, "length_mm": "30 mm", "pitch_mm": "50 mm" }
  let s = settings({
    "weld_type": "fillet",
    "spans": row,
    "sections": [
      { "number": 2, "start": "6.5 cm", "length": "35 mm", "ends": "tapered" },
      { "number": 3, "skip": true },
    ],
  })
  assert_eq(
    (s.sections[0].start, s.sections[0].length, s.sections[0].ends),
    (Some(65.0), Some(35.0), Some("tapered")),
  )
  assert_true(s.sections[1].skip)
  let s = settings({
    "weld_type": "fillet",
    "different_halves": true,
    "face": "convex",
    "face2": "flat",
    "size": { "z": 6, "h": 1, "h2": 0.5 },
    "size_by_leg": true,
  })
  assert_eq((s.face2, s.size.get("h2")), (Some("flat"), Some(0.5)))
}

///|
test "requests that make no weld are refused in words" {
  let row : Json = { "count": 4, "length_mm": 30, "pitch_mm": 50 }
  let spans = (count : Json, length : Json, pitch : Json) => {
    let spans : Json = {
      "count": count,
      "length_mm": length,
      "pitch_mm": pitch,
    }
    ({ "weld_type": "fillet", "spans": spans } : Json)
  }
  let cases : Array[Json] = [
    { "weld_type": "groove" },
    { "weld_type": 7 },
    { "weld_type": "fillet", "process": "MAG" },
    { "weld_type": "fillet", "process": "1234" },
    { "weld_type": "fillet", "process": "１２" },
    { "weld_type": "fillet", "process": 7 },
    { "weld_type": "fillet", "side": "left" },
    { "weld_type": "fillet", "ends": "round" },
    { "weld_type": "fillet", "ends": 3 },
    { "weld_type": "spot", "spot_look": "unknown" },
    { "weld_type": "fillet", "reference_plane": "0" },
    { "weld_type": "butt", "size": { "d": 3 } },
    { "weld_type": "fillet", "size": { "d": 5 } },
    { "weld_type": "fillet", "size": { "a": 0 } },
    { "weld_type": "fillet", "size": { "a": -1 } },
    { "weld_type": "fillet", "size": { "a": 100001 } },
    { "weld_type": "fillet", "size": { "a": "NaN" } },
    { "weld_type": "fillet", "size": { "a": "1 / 0" } },
    { "weld_type": "fillet", "size": { "a": "2 deg" } },
    { "weld_type": "fillet", "size": { "a": [] } },
    { "weld_type": "fillet", "size": {} },
    { "weld_type": "fillet", "face": "inward" },
    { "weld_type": "fillet", "pattern_count": 2 },
    { "weld_type": "fillet", "density": -1 },
    { "weld_type": "fillet", "picks": { "line": ["Edge 1"] } },
    { "weld_type": "fillet", "picks": { "unknown": [] } },
    { "weld_type": "fillet", "picks": { "line": [{ "edge": [0, 0, 0] }] } },
    {
      "weld_type": "fillet",
      "picks": { "point": [{ "point": [1.0e10, 0, 0] }] },
    },
    spans(1.5, 10, 40),
    spans(0, 10, 40),
    spans(10001, 10, 40),
    spans(2, 0, 40),
    spans(2, 10, -1),
    { "weld_type": "fillet", "position": "PL" },
    { "weld_type": "fillet", "quality": "ISO 5817-A" },
    { "weld_type": "fillet", "ndt": { "methods": { "XR": 10 } } },
    { "weld_type": "fillet", "ndt": { "methods": { "UT": 0 } } },
    { "weld_type": "fillet", "wps": "two\nlines" },
    { "weld_type": "fillet", "nugget_depth": 0.3 },
    { "weld_type": "seam", "nugget_depth": 1 },
    { "weld_type": "seam", "nugget_depth": 0 },
    {
      "weld_type": "fillet",
      "both_sides": true,
      "other_side": { "weld_type": "butt", "groove": "w" },
    },
    { "weld_type": "fillet", "extent": ["0 mm", "0 mm"] },
    {
      "weld_type": "fillet",
      "spans": row,
      "sections": [{ "number": 2, "skip": true }, { "number": 2 }],
    },
    { "weld_type": "fillet", "spans": row, "sections": [{ "number": 0 }] },
    {
      "weld_type": "fillet",
      "spans": row,
      "sections": [{ "number": 1, "ends": "pointy" }],
    },
    { "weld_type": "fillet", "sections": [{ "number": 1, "skip": true }] },
    { "weld_type": "fillet", "different_halves": true, "face2": "unknown" },
    { "weld_type": "butt", "face2": "flat" },
    { "weld_type": "butt", "size": { "h": 1, "h2": 1 } },
    { "weld_type": "butt", "groove": "unknown" },
    { "weld_type": "butt", "penetration": "partial" },
    { "weld_type": "butt", "size": { "h": 1, "s": 2 } },
    { "weld_type": "butt", "root": "unknown" },
    {
      "weld_type": "butt",
      "root": "as_welded",
      "picks": { "backing": [{ "point": [0, 0, 0] }] },
    },
    { "weld_type": "butt", "root_gap": -1 },
    { "weld_type": "butt", "root_gap": "1/0" },
    { "weld_type": "fillet", "symbol_standard": "jis" },
    { "weld_type": "tack", "tack_mode": "unknown" },
    { "weld_type": "tack", "tack_mode": "count", "size": { "l": 5, "n": 1.5 } },
    { "weld_type": "tack", "tack_mode": "count", "size": { "l": 5, "n": 0 } },
    {
      "weld_type": "tack",
      "tack_mode": "count",
      "size": { "l": 5, "n": "2 mm" },
    },
    { "weld_type": "tack", "tack_mode": "points", "size": { "l": 5, "e": 40 } },
    { "weld_type": "plug", "size": { "fill": 20 } },
    { "weld_type": "fillet", "symbol_look": { "font_size": 0 } },
    {
      "weld_type": "stud",
      "picks": { "point": [{ "point": [0, 0, 0], "source": { "id": "A" } }] },
    },
    {
      "weld_type": "spot",
      "picks": {
        "point": [
          { "point": [0, 0, 0], "source": { "id": "A" } },
          { "point": [9, 0, 0], "source": { "id": "A" } },
        ],
      },
    },
    {
      "weld_type": "fillet",
      "symbol": {
        "arrow_side": null,
        "other_side": null,
        "field": false,
        "all_round": false,
        "tail": "",
      },
    },
  ]
  let words = cases.map(asked => {
    let why = refusal(() => ignore(settings(asked)))
    if why == "accepted" {
      "ACCEPTED \{asked.stringify()}"
    } else {
      why
    }
  })
  inspect(
    words.join("\n"),
    content=(
      #|unknown weld type
      #|invalid type: integer `7`, expected a string
      #|process must be ISO 4063 numbers of 1-3 digits, each with an optional variant (131-D), joined by + for a hybrid
      #|process must be ISO 4063 numbers of 1-3 digits, each with an optional variant (131-D), joined by + for a hybrid
      #|process must be ISO 4063 numbers of 1-3 digits, each with an optional variant (131-D), joined by + for a hybrid
      #|invalid type: integer `7`, expected a string
      #|unknown side
      #|unknown ends
      #|invalid type: integer `3`, expected a string
      #|unknown spot_look
      #|unknown reference_plane
      #|`size.d` is not a size of a butt weld: give h, s, t, a, z, w
      #|`size.d` is not a size of a fillet weld: give a, z, z1, z2, h, h2, s
      #|size values must be between 1e-6 and 100000 mm with known size keys
      #|size values must be between 1e-6 and 100000 mm with known size keys
      #|size values must be between 1e-6 and 100000 mm with known size keys
      #|unknown parameter `NaN`
      #|division by zero
      #|expected a length, got an angle
      #|`a` must be a number or an expression
      #|size values must be between 1e-6 and 100000 mm with known size keys
      #|unknown weld face
      #|unknown field `pattern_count`, expected one of `weld_type`, `symbol_standard`, `groove`, `penetration`, `root`, `tack_mode`, `root_gap`, `add_fillet`, `picks`, `size`, `face`, `face2`, `size_by_leg`, `blend_toes`, `sheet_picked`, `tangent_chain`, `spans`, `both_sides`, `staggered`, `sharp_mitre`, `wrap_corners`, `corners`, `corners_at`, `merge_crossing`, `different_halves`, `field_weld`, `all_around`, `all_around_kept_off`, `passes_shown`, `passes`, `pass_height`, `passes_vertical`, `penetration_shown`, `side`, `ends`, `last_end`, `process`, `spot_look`, `nugget_depth`, `reference_plane`, `density`, `overlap`, `tolerances`, `position`, `quality`, `wps`, `ndt`, `tail_text`, `filler`, `treatment`, `plain_texture`, `bead_colour`, `spots_grouped`, `symbol_look`, `stretch`, `contact`, `other_side`, `extent`, `sections`, `path`, `angle`, `root_face`, `root_radius`, `flip_up`
      #|density and overlap must be finite and between 1e-6 and 100000
      #|invalid type: string "Edge 1", expected struct WeldPick
      #|invalid weld pick groups or too many picks
      #|an edge or face pick needs body and index
      #|invalid pick coordinates
      #|invalid type: floating point `1.5`, expected u32
      #|spans need count 1..=10000 and positive finite length and pitch
      #|spans need count 1..=10000 and positive finite length and pitch
      #|spans need count 1..=10000 and positive finite length and pitch
      #|spans need count 1..=10000 and positive finite length and pitch
      #|unknown welding position
      #|quality must be a known standard and level, e.g. ISO 5817-C
      #|ndt needs a method or a note; methods VT, PT, MT, UT, RT with an extent above 0 and at most 100 %
      #|ndt needs a method or a note; methods VT, PT, MT, UT, RT with an extent above 0 and at most 100 %
      #|wps must be one plain line of at most 64 bytes
      #|a nugget depth is a seam weld's, over 0 and under 1
      #|a nugget depth is a seam weld's, over 0 and under 1
      #|a nugget depth is a seam weld's, over 0 and under 1
      #|other side: unknown groove
      #|a weld's From/To is a start of 0 or more and a positive length, finite
      #|a section needs a number 1..=10000 named once per side, a start of 0 or more and a positive length, finite, and ends square, tapered or rounded
      #|a section needs a number 1..=10000 named once per side, a start of 0 or more and a positive length, finite, and ends square, tapered or rounded
      #|a section needs a number 1..=10000 named once per side, a start of 0 or more and a positive length, finite, and ends square, tapered or rounded
      #|sections are lengths of an intermittent weld: give it spans
      #|unknown weld face
      #|the second half's face belongs to a fillet weld
      #|the second half's face belongs to a fillet weld
      #|unknown groove
      #|partial penetration requires s; full penetration omits s
      #|partial penetration requires s; full penetration omits s
      #|unknown root
      #|a backing pick is one face of a butt weld with a backing strip root
      #|root gap must be finite and between 0 and 100000 mm
      #|division by zero
      #|unknown symbol_standard
      #|unknown tack_mode
      #|tack sizes must match its mode; n must be a positive integer
      #|size values must be between 1e-6 and 100000 mm with known size keys
      #|expected a unit-less number, got a length (a count needs a unit-less value: divide by a length, e.g. `floor(L / (210 mm))`)
      #|tack sizes must match its mode; n must be a positive integer
      #|`size.fill` is not a size of a plug weld: give h, e
      #|a symbol's font size is 4 to 72 points
      #|a source id belongs to a spot weld's point
      #|the source id `A` is on two points
      #|welding symbol: tail must contain text and be at most 512 bytes
    ),
  )
}

///|
fn three() -> @build.Model raise {
  model_of({
    "welds": [
      weld(1, 1, { "weld_type": "fillet", "wps": "WPS-1" }),
      weld(2, 2, { "weld_type": "fillet", "wps": "WPS-1" }),
      weld(3, 3, { "weld_type": "fillet" }),
    ],
  })
}

///|
test "the order of welding is set, read and left by a deleted weld" {
  let model = three()
  assert_eq(@welding.weld_sequence(model), [])
  assert_true(saved(model, "weld_sequence") is None)
  assert_eq(@welding.set_weld_sequence(model, [3, 1]), [(3, "W3"), (1, "W1")])
  assert_eq(saved(model, "weld_sequence"), Some([3, 1]))
  for
    wrong in [
      (([1, 1] : Array[UInt64]), "weld 1 is in the order twice"),
      ([999999], "weld 999999 does not exist"),
    ] {
    assert_eq(
      refusal(() => ignore(@welding.set_weld_sequence(model, wrong.0))),
      wrong.1,
    )
  }
  ignore(@welding.show_symbols(model, [3, 1], false))
  ignore(@welding.delete_welds(model, [3]))
  assert_eq(@welding.weld_sequence(model), [(1, "W1")])
  assert_eq(@welding.hidden_symbols(model), [1])
  assert_eq(@welding.set_weld_sequence(model, []), [])
  assert_true(saved(model, "weld_sequence") is None)
  ignore(@welding.delete_welds(model, [1, 2]))
  assert_true(saved(model, "welds") is None)
  assert_true(saved(model, "visibility") is None)
}

///|
test "the data of several welds is edited at once, or of none" {
  let model = three()
  @welding.edit_welds(
    model,
    [1, 2],
    { "process": "135", "quality": "ISO 5817-C", "tail_text": "site" },
    ["wps"],
  )
  for w in @welding.welds(model) {
    if w.id == 3 {
      assert_eq(w.settings.process, None)
    } else {
      let s = w.settings
      assert_eq((s.process, s.quality), (Some("135"), Some("ISO 5817-C")))
      assert_eq((s.tail_text, s.wps), (Some("site"), None))
      assert_eq(w.symbol, Some(s.symbol()))
    }
  }
  let before = model.design.save()
  let edit = (
    ids : Array[UInt64],
    set : Map[String, Json],
    clear : Array[String],
  ) => refusal(() => @welding.edit_welds(model, ids, set, clear))
  inspect(
    [
      edit([1, 2, 3], { "quality": "ISO 5817-A" }, []),
      edit([1, 999999], { "process": "135" }, []),
      edit([1, 1], { "process": "135" }, []),
      edit([1], { "weld_type": "butt" }, []),
      edit([1], { "wps": "x" }, ["wps"]),
      edit([1], {}, []),
      edit([], { "wps": "x" }, []),
      edit([1], {}, ["wps", "wps"]),
    ].join("\n"),
    content=(
      #|W1: quality must be a known standard and level, e.g. ISO 5817-C
      #|weld 999999 does not exist
      #|weld 1 is given twice
      #|`weld_type` cannot be edited here; editable: process, position, quality, wps, filler, tail_text, ndt
      #|`wps` is both set and cleared
      #|give set or clear
      #|ids must name 1 to 1000 welds
      #|`wps` is cleared twice (entry 2)
    ),
  )
  assert_eq(model.design.save(), before)
  @welding.edit_welds(model, [1], { "process": null }, [])
  assert_eq(@welding.welds(model)[0].settings.process, None)
}

///|
test "the execution class is set, read and taken away" {
  let model = three()
  assert_eq(@welding.execution_class(model), None)
  @welding.set_execution_class(model, Some("EXC2"))
  assert_eq(saved(model, "weld_execution_class"), Some("EXC2"))
  inspect(
    refusal(() => @welding.set_execution_class(model, Some("exc2"))),
    content="class must be EXC1, EXC2, EXC3 or EXC4",
  )
  @welding.set_execution_class(model, None)
  assert_true(saved(model, "weld_execution_class") is None)
  assert_eq(
    @welding.execution_class(model_of({ "weld_execution_class": "EXC9" })),
    None,
  )
}

///|
test "welds are suppressed, and their symbols deleted, hidden, moved and restyled" {
  let model = three()
  ignore(@welding.suppress_welds(model, [1, 2], true))
  assert_eq(@welding.welds(model).map(w => w.suppressed), [true, true, false])
  ignore(@welding.suppress_welds(model, [1, 2], false))
  let before = model.design.save()
  inspect(
    refusal(() => ignore(@welding.suppress_welds(model, [1, 1001], true))),
    content="weld graphic does not exist",
  )
  inspect(
    refusal(() => ignore(@welding.suppress_welds(model, [], true))),
    content="no weld named",
  )
  assert_eq(model.design.save(), before)
  ignore(@welding.delete_symbols(model, [2]))
  assert_eq(@welding.welds(model).map(w => w.symbol_deleted), [
    false, true, false,
  ])
  ignore(@welding.delete_symbols(model, [2], restore=true))
  assert_eq(@welding.show_symbols(model, [2], false), [2])
  assert_eq(@welding.show_symbols(model, [2], false), [])
  assert_eq(@welding.show_symbols(model, [1, 2], true), [2])
  assert_eq(model.design.save(), before)
  inspect(
    refusal(() => ignore(@welding.show_symbols(model, [1, 1], true))),
    content="weld graphic 1 is listed twice",
  )
  let offset = @values.vec3(2.0, 30.0, -4.0)
  ignore(@welding.place_symbol(model, 1, offset~, along=0.25))
  let place = @welding.place_symbol(model, 1, along=0.75)
  assert_eq((place.offset, place.along), (Some(offset), Some(0.75)))
  assert_eq(@welding.welds(model)[0].symbol_place, Some(place))
  for
    bad in [
      () => @welding.place_symbol(model, 1, along=1.5),
      () => {
        @welding.place_symbol(model, 1, offset=@values.vec3(1.0e7, 0.0, 0.0))
      },
      () => @welding.place_symbol(model, 1001, along=0.5),
    ] {
    assert_true(refusal(() => ignore(bad())) != "accepted")
  }
  ignore(@welding.place_symbol(model, 1, reset=true))
  assert_eq(model.design.save(), before)
  let look = @weld.Look::read({ "font": "monospace", "line_width": 2 })
  ignore(@welding.set_symbol_look(model, None, Some(look)))
  assert_eq(@welding.symbols_look(model), Some(look))
  ignore(@welding.set_symbol_look(model, Some(1), Some(look)))
  assert_eq(@welding.welds(model)[0].settings.symbol_look, Some(look))
  let none = @weld.Look::read({})
  ignore(@welding.set_symbol_look(model, Some(1), Some(none)))
  ignore(@welding.set_symbol_look(model, None, None))
  assert_eq(model.design.save(), before)
  inspect(
    refusal(() => {
      let huge = @weld.Look::read({ "font_size": 500 })
      ignore(@welding.set_symbol_look(model, None, Some(huge)))
    }),
    content="a symbol's font size is 4 to 72 points",
  )
}

///|
fn welded() -> @build.Model raise {
  model_of({
    "welds": [
      weld(12, 3, {
        "weld_type": "fillet",
        "size": { "a": 4 },
        "spans": { "count": 5, "length_mm": 40, "pitch_mm": 100 },
        "both_sides": true,
        "passes": [1, 2, 3],
        "process": "135",
        "position": "PB",
        "wps": "WPS-014",
        "quality": "ISO 5817-C",
        "ndt": { "methods": { "VT": 100, "MT": 10 } },
        "filler": "ISO 14341-A G 3Si1",
      }),
      weld(13, 1, { "weld_type": "spot", "size": { "d": 5 }, "process": "21" }),
    ],
  })
}

///|
test "the list for quality assurance as JSON" {
  let list = @json.parse(@welding.welds_json(welded()))
  json_inspect(list, content={
    "format": "solidcraft.weld_qa",
    "version": 1,
    "units": { "length": "mm", "ndt": "percent" },
    "welds": [
      {
        "id": 13,
        "number": 1,
        "label": null,
        "weld_type": "spot",
        "process": "21",
        "position": null,
        "wps": null,
        "execution_class": null,
        "quality": null,
        "ndt": null,
        "filler": null,
        "tail_text": null,
        "joint_length_mm": null,
        "deposited_length_mm": null,
        "passes": null,
        "layer_count": null,
        "pass_total": null,
        "sides": [
          {
            "side": "arrow",
            "size": { "d": 5 },
            "spans": null,
            "deposited_length_mm": null,
          },
        ],
        "status": null,
        "status_reason": null,
      },
      {
        "id": 12,
        "number": 3,
        "label": null,
        "weld_type": "fillet",
        "process": "135",
        "position": "PB",
        "wps": "WPS-014",
        "execution_class": null,
        "quality": "ISO 5817-C",
        "ndt": { "methods": { "MT": 10, "VT": 100 }, "note": null },
        "filler": "ISO 14341-A G 3Si1",
        "tail_text": null,
        "joint_length_mm": null,
        "deposited_length_mm": 400,
        "passes": [1, 2, 3],
        "layer_count": 3,
        "pass_total": 6,
        "sides": [
          {
            "side": "arrow",
            "size": { "a": 4 },
            "spans": { "count": 5, "length_mm": 40, "pitch_mm": 100 },
            "deposited_length_mm": 200,
          },
          {
            "side": "other",
            "size": { "a": 4 },
            "spans": { "count": 5, "length_mm": 40, "pitch_mm": 100 },
            "deposited_length_mm": 200,
          },
        ],
        "status": null,
        "status_reason": null,
      },
    ],
  })
  json_inspect(@json.parse(@welding.welds_json(model_of({}))), content={
    "format": "solidcraft.weld_qa",
    "version": 1,
    "units": { "length": "mm", "ndt": "percent" },
    "welds": [],
  })
}

///|
test "the list as CSV has a row for each side" {
  let (text, rows) = @welding.welds_csv(welded())
  assert_eq(rows, 3)
  inspect(
    text,
    content=(
      #|"id","number","label","side","side_count","weld_type","size_a_mm","size_z_mm","size_z1_mm","size_z2_mm","size_h_mm","size_s_mm","size_d_mm","size_w_mm","size_t_mm","size_l_mm","size_e_mm","size_c_mm","size_n","spans_count","spans_length_mm","spans_pitch_mm","joint_length_mm","deposited_length_mm","passes","layer_count","pass_total","process","position","wps","execution_class","quality","ndt_vt_percent","ndt_pt_percent","ndt_mt_percent","ndt_ut_percent","ndt_rt_percent","ndt_note","filler","tail_text","status","status_reason","size_h2_mm","size_o_mm"
      #|"13","1","","arrow","1","spot","","","","","","","5.0","","","","","","","","","","","","","","","21","","","","","","","","","","","","","","","",""
      #|"12","3","","arrow","2","fillet","4.0","","","","","","","","","","","","","5","40.0","100.0","","200.0","1;2;3","3","6","135","PB","WPS-014","","ISO 5817-C","100.0","","10.0","","","","ISO 14341-A G 3Si1","","","","",""
      #|"12","3","","other","2","fillet","4.0","","","","","","","","","","","","","5","40.0","100.0","","200.0","1;2;3","3","6","135","PB","WPS-014","","ISO 5817-C","100.0","","10.0","","","","ISO 14341-A G 3Si1","","","","",""
      #|
    ),
  )
  let (text, rows) = @welding.welds_csv(
    model_of({
      "welds": [
        weld(1, 1, {
          "weld_type": "fillet",
          "process": "522+15",
          "wps": "=HYPERLINK(\"http://x\")",
          "tail_text": "Naht \"A\", 2. Lage; prüfen 溶接",
          "filler": "-G 3Si1",
          "ndt": { "note": "@see sheet 2", "methods": {} },
        }),
      ],
    }),
  )
  assert_eq(rows, 1)
  assert_true(text.contains("\"'=HYPERLINK(\"\"http://x\"\")\""))
  assert_true(text.contains("\"Naht \"\"A\"\", 2. Lage; prüfen 溶接\""))
  assert_true(text.contains("\"'-G 3Si1\""))
  assert_true(text.contains("\"'@see sheet 2\""))
  assert_true(text.contains("\"522+15\""))
}

///|
test "filters narrow the list" {
  let model = welded()
  let numbers = (wanted : @welding.Wanted) => {
    guard @json.parse(@welding.welds_json(model, wanted~))
      is { "welds": Array(welds), .. } else {
      fail("no list")
    }
    welds.filter_map(w => {
      if w is { "number": Number(n, ..), .. } {
        Some(n)
      } else {
        None
      }
    })
  }
  let all = @welding.Wanted::all()
  assert_eq(numbers(all), [1.0, 3.0])
  assert_eq(numbers({ ..all, numbers: Some([3]), }), [3.0])
  assert_eq(numbers({ ..all, process: Some(["13"]), }), [])
  assert_eq(numbers({ ..all, weld_type: Some(["fillet"]), }), [3.0])
  assert_eq(numbers({ ..all, ids: Some([]), }), [])
  let refused = wanted => refusal(() => ignore(numbers(wanted)))
  inspect(
    [
      refused({ ..all, ids: Some([99]), }),
      refused({ ..all, numbers: Some([7]), }),
      refused({ ..all, weld_type: Some(["braze"]), }),
      refused({ ..all, ids: Some(Array::make(1001, 12)), }),
    ].join("\n"),
    content=(
      #|`ids`: no weld has the identity 99
      #|`numbers`: there is no weld W7
      #|`weld_type`: `braze` is not a weld type (fillet, butt, edge, plug, spot, seam, stud, surfacing, tack)
      #|a filter names at most 1000 values
    ),
  )
}
