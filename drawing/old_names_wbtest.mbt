// Things on the walls of a pocket in sheet metal, in drawings that version 21.2 or SolidCraft saved.
// The pocket is 20 mm from one end of a sheet of 100 mm and 10 mm wide. SolidCraft calls its wall at
// 20 mm `F5:+x`, version 21.2 called it `F5:-x`.

///|
let pocket : String =
  #|{"format":"solidcraft/99","name":"b","units":"mm","params":[],"features":[{"id":3,"name":"Box1","suppressed":false,"body_names":["Plate"],"requested_body_names":["Plate"],"param_names":["d1","d2","d3"],"type":"box","corner":[0,0,0],"length":"100","width":"60","height":"2","operation":"new_body"},{"id":4,"name":"ConvertToSheetMetal1","suppressed":false,"body_names":["Plate"],"face_names":["F3:+z"],"type":"sheet_convert","body":"Plate","face":[50,30,2]},{"id":5,"name":"W","suppressed":false,"param_names":["d4","d5","d6"],"name_kept_by":[],"type":"box","corner":[20,20,1],"length":"10","width":"15","height":"20","operation":"cut"}],"next_id":6,"components":[{"id":1,"identification_color_index":0,"name":"part","parent":0}],"next_component_color_index":1,"occurrences":[{"id":2,"component":1,"parent":0,"name":"part:1","transform":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"grounded":true}],"drawings":

///|
/// As SolidCraft lays it out: the first dimension is its own, the second one and the note were put on
/// the wall at 20 mm with version 21.2.
let pocket_drawing : String =
  #|[
  #|  {
  #|    "format": "solidcraft-drawing/32",
  #|    "id": "6tcv7gdfj9xde",
  #|    "name": "D",
  #|    "sources": [
  #|      {
  #|        "id": "37w32st749qgg"
  #|      }
  #|    ],
  #|    "units": "follow_model",
  #|    "projection": "third",
  #|    "language": "en",
  #|    "line_group": "0.5",
  #|    "text_height": 3.5,
  #|    "sheets": [
  #|      {
  #|        "id": "5h1n4cgjr3277",
  #|        "name": "Sheet 1",
  #|        "sheet": {
  #|          "size": {
  #|            "standard": "a3"
  #|          },
  #|          "orientation": "landscape"
  #|        },
  #|        "dpi": 300.0
  #|      }
  #|    ],
  #|    "views": [
  #|      {
  #|        "id": "fhwrn5xq7ggap",
  #|        "sheet": "5h1n4cgjr3277",
  #|        "kind": {
  #|          "base": {
  #|            "source": "37w32st749qgg",
  #|            "view": "top"
  #|          }
  #|        },
  #|        "place": {
  #|          "at": [210.0, 148.5]
  #|        },
  #|        "settings": {
  #|          "scale": "2:1"
  #|        }
  #|      }
  #|    ],
  #|    "dimensions": [
  #|      {
  #|        "id": "1mx0q34x9vv6x",
  #|        "view": "fhwrn5xq7ggap",
  #|        "kind": {
  #|          "faces": {
  #|            "a": {
  #|              "body": "Plate",
  #|              "origin_feature": 4,
  #|              "name": "F4:side(F3:+x|F3:+z)"
  #|            },
  #|            "b": {
  #|              "body": "Plate",
  #|              "origin_feature": 4,
  #|              "name": "F5:+x"
  #|            },
  #|            "direction": "horizontal"
  #|          }
  #|        },
  #|        "offset_mm": 35.0,
  #|        "text": "centred",
  #|        "decimals": 2,
  #|        "last_good": 80.0
  #|      },
  #|      {
  #|        "id": "64p6bw1y1zw41",
  #|        "view": "fhwrn5xq7ggap",
  #|        "kind": {
  #|          "faces": {
  #|            "a": {
  #|              "body": "Plate",
  #|              "origin_feature": 4,
  #|              "name": "F4:side(F3:+z|F3:-x)"
  #|            },
  #|            "b": {
  #|              "body": "Plate",
  #|              "origin_feature": 4,
  #|              "name": "F5:-x"
  #|            },
  #|            "direction": "horizontal"
  #|          }
  #|        },
  #|        "offset_mm": 45.0,
  #|        "text": "centred",
  #|        "decimals": 2,
  #|        "last_good": 20.0
  #|      }
  #|    ],
  #|    "notes": [
  #|      {
  #|        "id": "7wn54h0x9d7jm",
  #|        "anchor": {
  #|          "edge": {
  #|            "view": "fhwrn5xq7ggap",
  #|            "edge": {
  #|              "body": "Plate",
  #|              "origin_feature": 4,
  #|              "name": "F3:+z|F5:-x"
  #|            }
  #|          }
  #|        },
  #|        "at": [-80.0, 58.5],
  #|        "content": [
  #|          {
  #|            "text": "WALL"
  #|          }
  #|        ],
  #|        "align": "left"
  #|      }
  #|    ]
  #|  }
  #|]

///|
/// The same as version 21.2 writes it.
fn rewritten() -> String raise {
  "\{@json.parse(pocket_drawing, preserve_number_repr=true).stringify()}}"
}

///|
fn opened(text : String) -> (@build.Model, Bodies) raise {
  let model = @build.Model::open(@utf8.encode(text))
  model.update()
  (model, Bodies::of(model))
}

///|
fn values(d : Drawing, bodies : Bodies) -> Array[Double] raise {
  d
  .dimensions()
  .map(id => (d.read_dimension(id, bodies).value * 1.0e6).round() / 1.0e6)
}

///|
fn note_edge(d : Drawing) -> String {
  picks_in(Json::array(d.stored("notes"))).join(";")
}

///|
test "what version 21.2 put on a pocket's wall stays there and is to be confirmed" {
  let (model, bodies) = opened(pocket + rewritten())
  let stored = drawings_of(model.design)[0]
  // Each is told already before the names are put right.
  assert_eq(stored.to_confirm().length(), 3)
  let d = stored.with_present_names(bodies)
  assert_eq(d.to_confirm().map(one => one.what), [
    "dimension", "dimension", "note",
  ])
  assert_eq(values(d, bodies), [80.0, 20.0])
  assert_eq(note_edge(d), "Plate\nF3:+z|F5:+x")
  // Saved and opened again.
  keep_drawings(model.design, [d])
  let (model, bodies) = opened(@utf8.decode(model.save()))
  let d = drawings_of(model.design)[0].with_present_names(bodies)
  assert_eq(d.to_confirm().length(), 3)
  assert_eq(values(d, bodies), [80.0, 20.0])
  assert_eq(note_edge(d), "Plate\nF3:+z|F5:+x")
  // Another change leaves it to be confirmed.
  let renamed = d.rename_sheet(d.sheets[0].id, "Other")
  assert_eq(renamed.to_confirm().length(), 3)
  let left = d.to_confirm()
  let d = d.confirm([left[0].id])
  assert_eq(d.to_confirm().length(), 2)
  let d = d.confirm(left[1:].map(one => one.id))
  assert_eq(d.to_confirm().length(), 0)
  keep_drawings(model.design, [d])
  let (model, bodies) = opened(@utf8.decode(model.save()))
  let d = drawings_of(model.design)[0].with_present_names(bodies)
  assert_eq(d.to_confirm().length(), 0)
  assert_eq(values(d, bodies), [80.0, 20.0])
}

///|
test "a drawing SolidCraft saved last is taken as it is" {
  let (model, bodies) = opened(pocket + pocket_drawing + "}")
  let d = drawings_of(model.design)[0].with_present_names(bodies)
  assert_eq(d.to_confirm().length(), 0)
  assert_eq(values(d, bodies), [80.0, 30.0])
  assert_eq(note_edge(d), "Plate\nF3:+z|F5:-x")
}

///|
test "a sheet names what is to be confirmed, also when nobody asked for the present names" {
  let (model, bodies) = opened(pocket + rewritten())
  let d = drawings_of(model.design)[0]
  let picture = d.picture(
    d.sheets[0].id,
    () => Ok(bodies),
    () => Err(Invalid("no subject")),
    None,
  )
  let told = picture.to_check.filter(why => why.contains("named differently"))
  assert_eq(told.length(), 3)
}

///|
test "what is put on something else is no longer to be confirmed" {
  let (model, bodies) = opened(pocket + rewritten())
  let d = drawings_of(model.design)[0].with_present_names(bodies)
  let note = d.to_confirm()[2]
  let moved = d.with_fields([
    (
      "notes",
      renamed_picks(Json::array(d.stored("notes")), (_, _) => "F3:+z|F5:-x"),
    ),
  ])
  assert_eq(moved.to_confirm().length(), 2)
  assert_true(!moved.to_confirm().iter().any(one => one.id == note.id))
}

///|
/// The file saved and opened again: how much is to be confirmed, what is on which wall, and the
/// dimensions, however often it is saved.
fn seen_again(design : @design.Design) -> (Int32, String, Array[Double]) raise {
  let mut out = (0, "", [])
  let mut bytes = design.save()
  for _ in 0..<2 {
    let model = @build.Model::open(bytes)
    model.update()
    let bodies = Bodies::of(model)
    let all = drawings_of(model.design).map(d => d.with_present_names(bodies))
    keep_drawings(model.design, all)
    bytes = model.save()
    let d = all[0]
    let values = d
      .dimensions()
      .map(id => {
        let value = d.read_dimension(id, bodies).value catch { _ => 0.0 }
        (value * 1.0e6).round() / 1.0e6
      })
    out = (d.to_confirm().length(), note_edge(d), values)
  }
  out
}

///|
let on_its_wall : String = "Plate\nF3:+z|F5:+x"

///|
test "no change of a drawing takes away that it is to be looked at" {
  let ids = IdSource::seeded(7)
  let view = decode_id("fhwrn5xq7ggap").unwrap()
  let sheet = decode_id("5h1n4cgjr3277").unwrap()
  let first = decode_id("1mx0q34x9vv6x").unwrap()
  let note = decode_id("7wn54h0x9d7jm").unwrap()
  let a3 : Paper = { size: Standard("a3"), portrait: false, }
  let changes : Array[
    (String, Int32, (Drawing, Bodies) -> Drawing raise DrawingError),
  ] = [
    ("nothing", 3, (d, _) => d),
    ("a sheet's name", 3, (d, _) => d.rename_sheet(sheet, "Other")),
    (
      "the drawing's name",
      3,
      (d, _) => {
        d.set_settings({ ..DrawingSettings::none(), name: Some("Other"), })
      },
    ),
    (
      "a view's name",
      3,
      (d, bodies) => {
        d.change_view(
          view,
          { ..ViewChanges::none(), name: Some("Plan"), },
          bodies,
        )
      },
    ),
    (
      "a view's scale",
      3,
      (d, bodies) => {
        d.change_view(
          view,
          { ..ViewChanges::none(), scale: Some(Some(Scale::new(1.0, 1.0))), },
          bodies,
        )
      },
    ),
    ("a view's place", 3, (d, _) => d.move_view(view, vec2(150.0, 120.0))),
    ("another sheet", 3, (d, _) => d.add_sheet("Two", a3, None, ids).0),
    (
      "a copy of the view",
      6,
      (d, _) => {
        let (d, two) = d.add_sheet("Two", a3, None, ids)
        d.copy_view_to_sheet(view, two, None, Some(true), ids).0
      },
    ),
    (
      "the view on another sheet",
      3,
      (d, _) => {
        let (d, two) = d.add_sheet("Two", a3, None, ids)
        d.move_view_to_sheet(view, two, None).0
      },
    ),
    (
      "another view",
      3,
      (d, bodies) => {
        d.add_base(
          sheet,
          Front,
          Some(vec2(100.0, 50.0)),
          ViewSettings::none(),
          bodies,
          ids,
        ).0
      },
    ),
    ("a note's text", 3, (d, _) => d.set_note(note, text="other")),
    ("a note's place", 3, (d, _) => d.move_note(note, vec2(-60.0, 50.0))),
    ("a dimension's decimals", 3, (d, _) => d.set_dimension(first, decimals=1)),
    (
      "a dimension's place",
      3,
      (d, bodies) => d.move_dimension(first, vec2(0.0, 80.0), bodies),
    ),
    ("a dimension less", 2, (d, _) => d.remove_dimension(first)),
    ("the spacing", 3, (d, _) => d.set_dimension_spacing(12.0)),
    ("the standard", 3, (d, _) => d.set_gdt_standard(true)),
    ("a copy as JSON", 3, (d, _) => drawings_in(Json::array([d.to_json()]))[0]),
    ("a file of its own", 3, (d, _) => Drawing::of_file(d.to_file())),
  ]
  for change in changes {
    for named in [false, true] {
      let (model, bodies) = opened(pocket + rewritten())
      let d = drawings_of(model.design)[0]
      let d = if named { d.with_present_names(bodies) } else { d }
      keep_drawings(model.design, [(change.2)(d, bodies)])
      let (left, edges, values) = seen_again(model.design)
      let copies = change.1 / 3
      let wanted = (
        change.1,
        Array::make(fmax(copies.to_double(), 1.0).to_int(), on_its_wall).join(
          ";",
        ),
      )
      if (left, edges) != wanted ||
        !values.iter().all(v => v == 80.0 || v == 20.0) {
        fail(
          "\{change.0}, \{named}: \{left} to confirm, \{edges}, \{@debug.to_string(values)}",
        )
      }
    }
  }
}

///|
test "no change of the model takes away that a drawing is to be looked at" {
  let changes : Array[(String, (@design.Design) -> Unit raise)] = [
    ("a step's name", d => d.rename_feature(5, "Other")),
    ("units", d => d.change_units("in") |> ignore),
    (
      "undone",
      d => {
        let before = d.copy()
        d.rename_feature(5, "Other")
        d.restore(before)
      },
    ),
    (
      "undone and done again",
      d => {
        let before = d.copy()
        d.rename_feature(5, "Other")
        let after = d.copy()
        d.restore(before)
        d.restore(after)
      },
    ),
    (
      "another body's name",
      d => {
        d.rename_body({
          old: "Nobody",
          name: "Somebody",
          maker: 3,
          slot: Made(0),
          own: InOrder(["Plate"]),
          held: [],
          from: 0,
          along: Map([]),
        })
        d.rename_body({
          old: "Somebody",
          name: "Plate",
          maker: 3,
          slot: Made(0),
          own: InOrder(["Somebody"]),
          held: [],
          from: 0,
          along: Map([]),
        })
      },
    ),
  ]
  for change in changes {
    let (model, _) = opened(pocket + rewritten())
    (change.1)(model.design)
    let (left, edges, values) = seen_again(model.design)
    if left != 3 || edges != on_its_wall || values != [80.0, 20.0] {
      fail(
        "\{change.0}: \{left} to confirm, \{edges}, \{@debug.to_string(values)}",
      )
    }
  }
  // The step that made the wall deleted and brought back: nothing is told about it meanwhile.
  let (model, _) = opened(pocket + rewritten())
  let before = model.design.copy()
  model.design.delete_feature(5) |> ignore
  // The dimensions and the note stay as they were saved, as the wall may come back.
  assert_eq(seen_again(model.design).0, 3)
  model.design.restore(before)
  assert_eq(seen_again(model.design), (3, on_its_wall, [80.0, 20.0]))
}

///|
test "one end of a dimension on something else leaves the other to be looked at" {
  let (model, bodies) = opened(pocket + rewritten())
  let d = drawings_of(model.design)[0]
  let id = decode_id("64p6bw1y1zw41").unwrap()
  // Its other end stays on the pocket's wall.
  let border = (d : Drawing) => {
    let items = d
      .stored("dimensions")
      .map(item => {
        guard stored_id(item) == Some(id) else { return item }
        renamed_picks(item, (_, name) => {
          if name.has_prefix("F4:") {
            "F4:side(F3:+x|F3:+z)"
          } else {
            name
          }
        })
      })
    d.with_fields([("dimensions", Json::array(items))])
  }
  // With old names that can't be told apart any more.
  assert_true(
    try border(d) catch {
      _ => true
    } noraise {
      _ => false
    },
  )
  let d = border(d.with_present_names(bodies))
  assert_eq(d.to_confirm().length(), 3)
  assert_eq(values(d, bodies), [80.0, 80.0])
}

///|
test "a wall that comes back when its step is no longer suppressed" {
  // Suppressed here: the walls were told before that.
  let design = just_opened(pocket + rewritten())
  design.suppress_feature(5, true)
  assert_eq(seen_again(design).0, 3)
  design.suppress_feature(5, false)
  design.set_parameter("d1", "110") |> ignore
  assert_eq(seen_again(design), (3, on_its_wall, [90.0, 20.0]))
  // Suppressed in the file: they can be told only when it is back, before the next change.
  let without = pocket.replace(
    old="\"name\":\"W\",\"suppressed\":false",
    new="\"name\":\"W\",\"suppressed\":true",
  )
  let design = just_opened(without + rewritten())
  design.rename_feature(3, "Other")
  let d = drawings_of(design)[0]
  assert_eq(d.to_confirm().map(one => one.can_confirm), [false, false, false])
  design.suppress_feature(5, false)
  design.set_parameter("d1", "110") |> ignore
  assert_eq(seen_again(design), (3, on_its_wall, [90.0, 20.0]))
}

///|
/// A design just opened, with nothing asked of its drawings.
fn just_opened(text : String) -> @design.Design raise {
  @design.Design::open(@utf8.encode(text))
}

///|
test "a plate made longer at once, without a word about the drawing" {
  // The value in the file would fit the other wall by chance: 110 - 30 = 80.
  for length in ["110", "105", "130"] {
    let design = just_opened(pocket + rewritten())
    design.set_parameter("d1", length) |> ignore
    let longer = @string.parse_double(length)
    assert_eq(seen_again(design), (3, on_its_wall, [longer - 20.0, 20.0]))
  }
  // The pocket made longer, and both at once.
  let design = just_opened(pocket + rewritten())
  design.set_parameter("d4", "12") |> ignore
  assert_eq(seen_again(design), (3, on_its_wall, [80.0, 20.0]))
  let design = just_opened(pocket + rewritten())
  design.change_parameters([("d1", "110"), ("d4", "12")]) |> ignore
  design.set_parameter("d1", "120") |> ignore
  assert_eq(seen_again(design), (3, on_its_wall, [100.0, 20.0]))
}

///|
test "the walls are told once, and undone with the change" {
  let design = just_opened(pocket + rewritten())
  let before = design.copy()
  design.set_parameter("d1", "110") |> ignore
  let after = design.copy()
  // The names are told already, with the design as it was.
  assert_true(drawings_of(design)[0].to_confirm().all(one => one.can_confirm))
  design.restore(before)
  assert_eq(seen_again(design), (3, on_its_wall, [80.0, 20.0]))
  design.restore(after)
  assert_eq(seen_again(design), (3, on_its_wall, [90.0, 20.0]))
  // Undone, and another change instead.
  design.restore(before)
  design.set_parameter("d1", "130") |> ignore
  assert_eq(seen_again(design), (3, on_its_wall, [110.0, 20.0]))
}

///|
test "a sheet's name changed first, then the plate" {
  let design = just_opened(pocket + rewritten())
  let sheet = decode_id("5h1n4cgjr3277").unwrap()
  keep_drawings(design, [drawings_of(design)[0].rename_sheet(sheet, "Other")])
  design.set_parameter("d1", "110") |> ignore
  assert_eq(seen_again(design), (3, on_its_wall, [90.0, 20.0]))
}

///|
test "a package's plate made longer at once" {
  let drawing = @json.parse(rewritten()[:rewritten().length() - 1])
  guard! drawing is Array([one])
  guard! one is Object({ "id": String(id), .. })
  let document = pocket[:pocket.length() - ",\"drawings\":".length()].to_owned() +
    "}"
  let package_ = @zip.write([
    ("container.json", b"{\"format\":\"solidcraft-container/1\"}"[:]),
    ("document.json", @utf8.encode(document)[:]),
    ("drawings/\{id}.json", @utf8.encode(one.stringify(indent=2))[:]),
  ])
  let design = @design.Design::open(package_)
  design.set_parameter("d1", "110") |> ignore
  assert_eq(seen_again(design), (3, on_its_wall, [90.0, 20.0]))
}

///|
test "a body renamed at once, then the plate made longer" {
  let model = @build.Model::open(@utf8.encode(pocket + rewritten()))
  @timeline.rename_body(model, "Plate", "Panel") |> ignore
  model.design.set_parameter("d1", "110") |> ignore
  assert_eq(
    seen_again(model.design),
    (3, on_its_wall.replace(old="Plate", new="Panel"), [90.0, 20.0]),
  )
}

///|
test "a sketch replaced at once" {
  let sketch =
    #|{"id":2,"type":"sketch","name":"Sketch1","sketch":{"points":[],"curves":[],"constraints":[]},"plane":{"type":"origin","name":"XY"}},
  let with_sketch = pocket.replace(
    old="\"features\":[",
    new="\"features\":[\{sketch}",
  )
  let known = (design : @design.Design) => {
    drawings_of(design)[0].to_confirm().all(one => one.can_confirm)
  }
  let replaced = () => {
    let design = just_opened(with_sketch + rewritten())
    assert_false(known(design))
    let sketch = design.sketch(0).sketch
    sketch.add_point(vec2(1.0, 2.0)) |> ignore
    design.replace(0, sketch) |> ignore
    design
  }
  // The sketch goes into the design's text only when something asks or it is saved.
  assert_true(known(replaced()))
  let saved = @design.Design::open(replaced().save())
  assert_true(known(saved))
  assert_eq(seen_again(saved), (3, on_its_wall, [80.0, 20.0]))
}

///|
test "names with numbers of the kernel" {
  for name in ["F9:face:11", "F3:+z|F8:face:9", "F5:side:c0#1", "F3:+z~2"] {
    assert_true(has_a_number(name))
  }
  for
    name in [
      "F3:+z|F5:+x", "F5:side:l3@F7", "F4:side(F3:+x|F3:+z)", "F3:-y#[F5:+x]",
    ] {
    assert_false(has_a_number(name))
  }
}

///|
test "a thing on a face that has only a number is to be looked at, in sheet metal" {
  let model = @build.Model::open(@utf8.encode(pocket + rewritten()))
  model.update()
  guard! model.own_bodies() is [body]
  guard! body.named_edges() is Some(named)
  // The body is sheet metal: a number may be another's, a role isn't.
  assert_true(named.number_until_21("F5:face:9"))
  assert_true(named.number_until_21("F3:+z|F5:face:9"))
  assert_true(named.number_until_21("F4:side:c1#2"))
  assert_false(named.number_until_21("F3:+z|F5:+x"))
}

///|
test "a drawing on numbered edges: on the list for a sheet, not for a solid" {
  // A round pocket made of a circle; its rim is in two halves of one circle, its hole's wall in two.
  let plate = (steps : String) => {
    "{\"format\":\"solidcraft/99\",\"name\":\"b\",\"units\":\"mm\",\"params\":[],\"features\":[{\"id\":3,\"name\":\"Box1\",\"suppressed\":false,\"body_names\":[\"Plate\"],\"requested_body_names\":[\"Plate\"],\"param_names\":[\"d1\",\"d2\",\"d3\"],\"type\":\"box\",\"corner\":[0,0,0],\"length\":\"100\",\"width\":\"60\",\"height\":\"2\",\"operation\":\"new_body\"}\{steps}],\"next_id\":6,\"drawings\":"
  }
  let on = (name : String) => {
    let text = rewritten()
    text.replace_all(old="F3:+z|F5:-x", new=name)
  }
  let sheet = ",{\"id\":4,\"name\":\"ConvertToSheetMetal1\",\"suppressed\":false,\"body_names\":[\"Plate\"],\"face_names\":[\"F3:+z\"],\"type\":\"sheet_convert\",\"body\":\"Plate\",\"face\":[50,30,2]}"
  // The note is on an edge with a number that the body has or had.
  let design = just_opened(plate(sheet) + on("F3:+z|F5:face:9"))
  let model = @build.Model::of(design)
  let d = drawings_of(design)[0].with_present_names(Bodies::of(model))
  guard! d.to_confirm().iter().find_first(one => one.what == "note") is Some(_)
  let design = just_opened(
    plate("") +
    on("F3:+x|F3:+z#1").replace_all(
      old="\"origin_feature\":4",
      new="\"origin_feature\":3",
    ),
  )
  let model = @build.Model::of(design)
  let d = drawings_of(design)[0].with_present_names(Bodies::of(model))
  assert_true(d.to_confirm().iter().all(one => one.what != "note"))
}

///|
/// The drawing of version 21.2 with other saved values.
fn saved_values(first : String, second : String) -> String raise {
  rewritten()
  .replace(old="\"last_good\":80.0", new="\"last_good\":\{first}")
  .replace(old="\"last_good\":20.0", new="\"last_good\":\{second}")
}

///|
test "a dimension that measures something else now comes first and says how much" {
  let (model, bodies) = opened(pocket + saved_values("80.0", "25.5"))
  let d = drawings_of(model.design)[0].with_present_names(bodies)
  let plain = d.to_confirm()
  assert_true(plain.iter().all(one => one.changed is None))
  let list = d.to_confirm(bodies~)
  assert_eq(list.length(), 3)
  assert_eq(list[0].id, plain[1].id)
  assert_eq(list[0].changed, Some((25.5, Some(20.0))))
  assert_true(
    list[0].why.has_suffix(" (it was 25.50, here it is 20.00)"),
    msg=list[0].why,
  )
  assert_eq(list[1:].map(one => one.id), [plain[0].id, plain[2].id])
  assert_true(list[1:].iter().all(one => one.changed is None))
  // Moving it doesn't take away what it was; confirming it does.
  let moved = d.with_fields([
    (
      "dimensions",
      Json::array(
        d
        .stored("dimensions")
        .map(item => {
          let fields = fields_in(item).copy()
          fields["offset_mm"] = 50
          fields["last_good"] = 20
          Json::object(fields)
        }),
      ),
    ),
  ])
  assert_eq(moved.to_confirm(bodies~)[0].changed, Some((25.5, Some(20.0))))
  let sure = moved.confirm([list[0].id], bodies~)
  assert_eq(sure.to_confirm(bodies~).length(), 2)
  assert_true(
    given(fields_in(sure.stored("dimensions")[1]), "last_good")
    is Some(Number(20, ..)),
  )
}

///|
/// A sheet of 68.11 mm with a jog, and the length of the jog's edge in a drawing of version 21.2. Two of
/// the names it goes by have a number.
let jog : String =
  #|{"format":"solidcraft/99","name":"jog","units":"mm","next_id":90,"params":[],"sheet":{"active":"M","rules":[{"name":"M","thickness":"2 mm","bend_radius":"2 mm","k_factor":"0.4","gap":"Thickness","relief_width":"2 mm","relief_depth":"1 mm","corner_relief":"Thickness * 4.0","corner_relief_shape":"notch","hem_gap":"0.01 mm"}]},"features":[{"id":1,"name":"Sk1","type":"sketch","suppressed":false,"plane":{"type":"origin","name":"XY"},"sketch":{"constraints":[],"counters":{},"points":[{"id":"p0","pos":[27.0,-27.8],"fixed":false},{"id":"p1","pos":[95.11,-27.8],"fixed":false},{"id":"p2","pos":[95.11,12.8],"fixed":false},{"id":"p3","pos":[27.0,12.8],"fixed":false}],"curves":[{"id":"e0","type":"line","a":0,"b":1,"construction":false},{"id":"e1","type":"line","a":1,"b":2,"construction":false},{"id":"e2","type":"line","a":2,"b":3,"construction":false},{"id":"e3","type":"line","a":3,"b":0,"construction":false}]}},{"id":2,"name":"S2","type":"sheet_base","suppressed":false,"sketch":1,"profiles":{"type":"all"},"body_names":["P"],"flip":false},{"id":5,"name":"S5","type":"sheet_jog","suppressed":false,"a":[27.0,-7.5,0],"b":[95.11,-7.5,0],"offset":"10","measure":"outside","angle":"45 deg","position":"start"}],"drawings":[{"format":"solidcraft-drawing/32","id":"64p6bw1y1zw41","name":"D","sources":[{"id":"8rjnp40m7ahqc"}],"units":"follow_model","projection":"third","language":"en","line_group":"0.5","text_height":3.5,"sheets":[{"id":"7wn54h0x9d7jm","name":"Sheet 1","sheet":{"size":{"standard":"a3"},"orientation":"landscape"},"border":null,"dpi":300,"documents":{"source":"8rjnp40m7ahqc","component":0},"excluded":{"count":false,"print":false}}],"views":[{"id":"34txg2xmg4tdv","sheet":"7wn54h0x9d7jm","kind":{"base":{"source":"8rjnp40m7ahqc","view":"top"}},"place":{"at":[210,148.5]},"settings":{"scale":"1:1"}}],"dimensions":[{"id":"6nf5ve2ar02fe","view":"34txg2xmg4tdv","kind":{"linear":{"a":{"body":"P","origin_feature":2,"edges":["F2:top#[F2:side:e2,F5:bend.inner:F2:top]|F5:bend.inner:F2:top#[F2:top]","F2:side:e1#[F2:side:e2]|F2:top#[F2:side:e2,F5:bend.inner:F2:top]","F2:side:e1#[F2:side:e2]|F5:bend.end0:F2:top#2","F5:bend.end0:F2:top#2|F5:bend.inner:F2:top#[F2:top]"]},"b":{"body":"P","origin_feature":2,"edges":["F2:top#[F2:side:e2,F5:bend.inner:F2:top]|F5:bend.inner:F2:top#[F2:top]","F2:side:e3#[F2:side:e2]|F2:top#[F2:side:e2,F5:bend.inner:F2:top]","F2:side:e3#[F2:side:e2]|F5:bend.end1:F2:top#2","F5:bend.end1:F2:top#2|F5:bend.inner:F2:top#[F2:top]"]},"direction":"horizontal","reading":"projected"}},"offset_mm":-10,"text":"centred","decimals":2,"last_good":68.11}],"notes":[]}]}

///|
test "a dimension on numbered edges that measures what was saved with it needs no look" {
  let list = (saved : String) => {
    let text = jog.replace(old=",\"last_good\":68.11", new=saved)
    let (model, bodies) = opened(text)
    let stored = drawings_of(model.design)[0]
    // It is known only when the body is there.
    assert_eq(stored.to_confirm().length(), 1)
    let d = stored.with_present_names(bodies)
    let picture = d.picture(
      d.sheets[0].id,
      () => Ok(bodies),
      () => Err(Invalid("no subject")),
      None,
    )
    let list = d.to_confirm(bodies~)
    assert_true(list.iter().all(one => picture.to_check.contains(one.why)))
    list
  }
  assert_eq(list(",\"last_good\":68.11").length(), 0)
  // Another value, and none.
  guard! list(",\"last_good\":60") is [one]
  guard! one.changed is Some((60, Some(now)))
  assert_true((now - 68.11).abs() < 1.0e-9)
  assert_true(one.why.has_suffix("(it was 60.00, here it is 68.11)"))
  guard! list("") is [one]
  assert_true(one.changed is None)
}

///|
test "two readings at one place of a view" {
  let top = NamedView::Top.basis()
  let at = (points : Array[Vec3]) => {
    value: 5.0,
    members: [],
    points,
    reach: ([], []),
    sign: None,
    by_size: false,
    by_place: false,
  }
  let one = at([vec3(1.0, 2.0, 0.0), vec3(6.0, 2.0, 0.0)])
  assert_true(one.same_on(at([vec3(1.0, 2.0, 9.0), vec3(6.0, 2.0, -3.0)]), top))
  // As long, but elsewhere.
  assert_false(
    one.same_on(at([vec3(6.0, 2.0, 0.0), vec3(11.0, 2.0, 0.0)]), top),
  )
}
