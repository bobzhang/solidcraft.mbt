// Drawing templates and properties: crates/doc/src/drawing/template_tests.rs.

///|
fn made(name : String) -> Drawing raise {
  guard! built_in_template(name) is Some(d)
  d
}

///|
/// `d` with a field of its sheet `at` changed.
fn with_sheet(
  d : Drawing,
  at : Int32,
  change : (Map[String, Json]) -> Unit,
) -> Drawing raise {
  let sheets = d.stored("sheets")
  guard! sheets[at] is Object(fields)
  let fields = fields.copy()
  change(fields)
  sheets[at] = Json::object(fields)
  d.with_fields([("sheets", Json::array(sheets))])
}

///|
/// `d` with cell `name` of its first sheet's title block changed.
fn with_cell(
  d : Drawing,
  name : String,
  change : (Map[String, Json]) -> Unit,
) -> Drawing raise {
  with_sheet(d, 0, sheet => {
    guard sheet.get("title_block") is Some(Object(block)) &&
      block.get("cells") is Some(Array(cells)) else {
      return
    }
    let block = block.copy()
    block["cells"] = Json::array(
      cells.map(cell => {
        guard cell is Object({ "name": String(own), .. } as cell) && own == name else {
          return cell
        }
        let cell = cell.copy()
        change(cell)
        Json::object(cell)
      }),
    )
    sheet["title_block"] = Json::object(block)
  })
}

///|
fn typed(d : Drawing, at : Int32) -> Map[String, Json] {
  match d.stored("sheets")[at] {
    Object({ "title_block_overrides": Object(typed), .. }) => typed
    _ => Map([])
  }
}

///|
fn said(run : () -> Unit raise) -> String {
  try run() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
test "every built-in is a template on its paper" {
  let all = built_in_templates()
  assert_eq(all.length(), 10)
  for one in all {
    let d = made(one.name)
    d.check_template()
    assert_eq(d.sheets.length(), 1)
    let sheet = d.sheets[0]
    let size = one.name[4:6].to_owned()
    assert_true(
      sheet.paper is { size: Standard(own), portrait: false, } && own == size,
    )
    assert_true(sheet.border == Some(BorderProfile::iso()))
    assert_eq(sheet.title_block.map(b => b.cells.length()), Some(19))
    let (note, kind) = if one.assembly {
      (ASSEMBLY_NOTE, "Assembly")
    } else {
      (PART_NOTE, "Part drawing")
    }
    assert_eq(typed(d, 0).get("general_tolerances"), Some(Json::string(note)))
    assert_eq(typed(d, 0).get("document_type"), Some(Json::string(kind)))
    assert_eq(d.name, "ISO " + size.to_upper())
    assert_eq(d.to_json(), made(one.name).to_json())
  }
  for
    name in [
      "iso-a5-part", "iso-a3-parts", "iso-a3-assembly-x", "iso-A3-part", "iso-a3-",
      "a3-part", "iso-", "",
    ] {
    assert_true(built_in_template(name) is None)
  }
  assert_eq(made("iso-a3").to_json(), made("iso-a3-part").to_json())
  assert_eq(default_template(false), "iso-a3-part")
  assert_eq(default_template(true), "iso-a2-assembly")
}

///|
test "a template is saved in a file and read back" {
  let d = made("iso-a2-part")
  assert_eq(read_template(d.to_file()).to_json(), d.to_json())
  // Its plain text is read too.
  assert_eq(
    read_template(@utf8.encode(d.to_json().stringify())).to_json(),
    d.to_json(),
  )
  assert_true(
    said(() => ignore(Drawing::of_file(b"{\"format\":\"solidcraft/99\"}"))).contains(
      "is a SolidCraft design, not a drawing",
    ),
  )
  // Cut short anywhere, it is refused and nothing else happens.
  let file = d.to_file()
  for at = 0; at < file.length(); at = at + 97 {
    assert_true(said(() => ignore(Drawing::of_file(file[:at]))) != "")
  }
}

///|
test "a drawing from a template has ids of its own" {
  let first = made("iso-a1-part")
  let sheets = first.stored("sheets")
  guard! sheets[0] is Object(second)
  let second = second.copy()
  second["id"] = id_json(5)
  second["name"] = "Sheet 2"
  second["title_block_overrides"] = { "material": "See note 3" }
  let template = first.with_fields([
    ("sheets", Json::array([sheets[0], Json::object(second)])),
  ])
  let ids = IdSource::seeded(9)
  let d = template.from_template("Bracket drawing", [template.id], ids)
  assert_eq(d.name, "Bracket drawing")
  for id in d.ids() {
    assert_false(template.ids().contains(id))
  }
  let again = template.from_template(
    "Bracket drawing",
    [template.id],
    IdSource::seeded(9),
  )
  assert_eq(d.to_json(), again.to_json())
  assert_eq(d.sources.length(), 1)
  assert_true(d.sources[0].path is None)
  assert_true(
    d.sheets[0].documents is Some((source, 0.0)) && source == d.sources[0].id,
  )
  assert_true(d.sheets[1].documents is None)
  assert_eq(typed(d, 1).get("material"), Some(Json::string("See note 3")))
  assert_true(
    said(() => ignore(d.from_template("Copy", [], ids))).contains(
      "a template draws no design, and this one has a source, a sheet that documents a component",
    ),
  )
}

///|
test "a template applied gives each sheet its format" {
  let ids = IdSource::seeded(1)
  let d = made("iso-a3-part").from_template("Bracket drawing", [], ids)
  let d = with_sheet(d, 0, sheet => {
    sheet["title_block_overrides"] = {
      "document_type": "Part drawing",
      "general_tolerances": PART_NOTE,
      "material": "See note 3",
      "finish": "Black oxide",
    }
  })
  let (same, changed) = d.apply_template(made("iso-a3-part"), ids)
  assert_eq(changed.length(), 0)
  assert_eq(same.to_json(), d.to_json())
  // Another size and another text in the block.
  let shop = with_cell(made("iso-a2-part"), "general_tolerances", cell => {
    if cell.get("kind") is Some(Object({ "text": Object(text), .. })) {
      let text = text.copy()
      text["content"] = [{ "text": "ISO 13920-B" }]
      cell["kind"] = { "text": Json::object(text) }
    }
  })
  let (applied, changed) = d.apply_template(shop, ids)
  assert_eq(changed, [
    {
      sheet: d.sheets[0].id,
      paper: true,
      border: false,
      title_block: true,
      format: false,
      lost: [],
    },
  ])
  assert_true(applied.sheets[0].paper == shop.sheets[0].paper)
  assert_true(applied.sheets[0].title_block == shop.sheets[0].title_block)
  assert_eq(typed(applied, 0), typed(d, 0))
  assert_eq(applied.id, d.id)
  // A block without a finish cell: its typed text is lost, and said so.
  let renamed = with_cell(made("iso-a3-part"), "finish", cell => {
    cell["name"] = "surface"
  })
  let (applied, changed) = d.apply_template(renamed, ids)
  assert_eq(changed[0].lost, ["finish"])
  let kept = typed(applied, 0).keys().collect()
  kept.sort()
  assert_eq(kept, ["material", "document_type", "general_tolerances"])
  assert_true(
    said(() => ignore(d.apply_template(d, ids))).contains(
      "a template draws no design",
    ),
  )
}

///|
test "a template applied replaces only its sheets' format" {
  let sketch = (id : UInt64, sheet : UInt64, name : String, format : Bool) => {
    let out : Map[String, Json] = Map([
      ("id", id_json(id)),
      ("owner", { "sheet": id_json(sheet) }),
      ("name", Json::string(name)),
      ("sketch", { "entities": [], "constraints": [] }),
    ])
    if format {
      out["format"] = true
    }
    Json::object(out)
  }
  let template = made("iso-a3-part")
  let template = template.with_fields([
    ("sketches", [sketch(77, template.sheets[0].id, "New frame", true)]),
  ])
  let d = made("iso-a3-part").from_template("D", [], IdSource::seeded(1))
  let on = d.sheets[0].id
  let d = d.with_fields([
    (
      "sketches",
      [sketch(78, on, "Old frame", true), sketch(79, on, "Mine", false)],
    ),
  ])
  let (applied, changed) = d.apply_template(template, IdSource::seeded(3))
  assert_eq(changed, [
    {
      sheet: on,
      paper: false,
      border: false,
      title_block: false,
      format: true,
      lost: [],
    },
  ])
  let names = applied
    .stored("sketches")
    .map(s => if s is Object({ "name": String(name), .. }) { name } else { "" })
  names.sort()
  assert_eq(names, ["Mine", "New frame"])
  let left = applied.stored("sketches").filter_map(stored_id)
  assert_true(left.contains(79) && !left.contains(77) && !left.contains(78))
  let (_, changed) = applied.apply_template(template, IdSource::seeded(4))
  assert_eq(changed.length(), 0)
}

///|
test "a property that a format's note reads comes back" {
  let template = made("iso-a3-part")
  let note : Json = {
    "id": id_json(9001),
    "anchor": { "sheet": id_json(template.sheets[0].id) },
    "at": [20, 20],
    "content": [
      { "field": { "source": "drawing", "key": "properties.project" } },
    ],
    "cap_mm": 5,
    "format": true,
  }
  let (template, _) = template
    .with_fields([("notes", [note])])
    .set_properties({ "project": "J-17" })
  let d = made("iso-a3-part").from_template("D", [], IdSource::seeded(1))
  let (applied, changed) = d.apply_template(template, IdSource::seeded(2))
  assert_true(changed[0].format)
  assert_eq(applied.properties().get("project"), Some(Json::string("J-17")))
  let (own, _) = applied.set_properties({ "project": "J-18" })
  let (kept, changed) = own.apply_template(template, IdSource::seeded(3))
  assert_eq(changed.length(), 0)
  assert_eq(kept.properties().get("project"), Some(Json::string("J-18")))
  let (lost, removed) = applied.remove_properties(["project", "author"])
  assert_eq(removed, ["project"])
  let (back, changed) = lost.apply_template(template, IdSource::seeded(3))
  assert_eq(changed.length(), 0)
  assert_eq(back.properties().get("project"), Some(Json::string("J-17")))
}

///|
test "a drawing saved as a template keeps only its format" {
  let (_, bodies) = bodies_of(drilled_box)
  let ids = IdSource::seeded(4)
  let d = made("iso-a3-part").from_template("Plate drawing", [], ids)
  let sheet = d.sheets[0].id
  let (d, view) = d.add_base(
    sheet,
    Front,
    None,
    ViewSettings::none(),
    bodies,
    ids,
  )
  let (d, _) = d.set_properties({ "part_number": "D-1234", "project": "Rig" })
  let d = with_sheet(d, 0, fields => {
    fields["title_block_overrides"] = {
      "general_tolerances": "ISO 2768-m",
      "material": "See note 3",
      "title": "Plate, left",
    }
  })
  let line : Json = {
    "stroke": {
      "path": [{ "Line": { "a": [-5, 0], "b": [5, 0] } }],
      "closed": false,
      "line": "visible",
    },
  }
  let place = (id : UInt64, anchor : Json) => {
    (
      {
        "id": id_json(id),
        "symbol": id_json(500),
        "anchor": anchor,
        "at": [40, 25],
        "scale": 1,
        "angle": 0,
        "answers": {},
      } : Json)
  }
  let d = d.with_fields([
    ("symbols", [{ "id": id_json(500), "name": "Mark", "pieces": [line] }]),
    (
      "placed_symbols",
      [
        place(501, { "sheet": id_json(sheet) }),
        place(502, { "view": id_json(view) }),
      ],
    ),
  ])
  let subject = () => Err(NotYet("a list of nothing"))
  let (d, _) = d.add_parts_list(sheet, ListLook::usual(), subject, None, ids)
  let template = d.as_template()
  template.check_template()
  // Its parts list waits for the design of a new drawing.
  guard! template.stored("tables")
    is [Object({ "kind": Object({ "parts_list": Object(list), .. }), .. })]
  assert_true(list.get("of") is None)
  assert_true(template.sources.is_empty() && template.views.is_empty())
  assert_eq(template.properties(), { "project": "Rig" })
  assert_eq(typed(template, 0), { "general_tolerances": "ISO 2768-m" })
  assert_eq(template.sheets[0].id, sheet)
  guard! read_template(template.to_file()).to_json() is Object(saved)
  assert_eq(saved.get("properties"), Some({ "project": "Rig" }))
  assert_true(saved.get("views") is None && saved.get("sources") is Some([]))
  // Only the symbol on the sheet stays, and a new drawing has a copy of its own.
  assert_eq(template.stored("placed_symbols").filter_map(stored_id), [501])
  let new = read_template(template.to_file()).from_template("New", [], ids)
  guard! new.stored("placed_symbols") is [Object(placed)]
  assert_eq(
    placed.get("symbol"),
    Some(id_json(stored_id(new.stored("symbols")[0]).unwrap())),
  )
  assert_eq(placed.get("anchor"), Some({ "sheet": id_json(new.sheets[0].id) }))
  assert_true(placed.get("id") != Some(id_json(501)))
}

///|
test "properties are set all or none" {
  let d = made("iso-a3-part")
  let (one, changed) = d.set_properties({
    "project": "Rig",
    "cache_level": 3,
    "also_export": ["STEP", "stl"],
    "com.example.tool": { "a": 1 },
    "author": "",
  })
  assert_eq(changed, [
    "also_export", "cache_level", "com.example.tool", "project",
  ])
  assert_eq(one.properties().get("also_export"), Some(["stl", "step"]))
  assert_eq(one.set_properties({ "project": "Rig" }).1, [])
  assert_eq(one.set_properties({ "project": null }).1, ["project"])
  let bad : Array[(String, Json, String)] = [
    ("bom_type", "part", "is a component's part property"),
    ("part_number_expression", "x", "a drawing's number is text"),
    ("cache_level", 10, "a whole number from 1 to 9"),
    ("also_export", ["obj"], "is a list of formats: stl, 3mf, step"),
    ("colour", "red", "`colour` is not a design property"),
    ("com.example.tool", 3, "must hold an object"),
    ("project", 3, "takes text"),
    ("project", Json::string("x".repeat(4097)), "is longer than 4096 bytes"),
  ]
  for one_bad in bad {
    let (key, value, why) = one_bad
    let values : Map[String, Json] = { "author": "Me" }
    values[key] = value
    assert_true(said(() => ignore(one.set_properties(values))).contains(why))
  }
}
