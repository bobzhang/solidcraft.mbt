// Images on sheets and logos: crates/doc/src/drawing/image_tests.rs and drawing_pictures' tests.

///|
fn a_png(width : Int32, height : Int32, shade : Byte) -> Bytes {
  @pixels.to_png(
    width,
    height,
    Bytes::makei(width * height * 4, i => if i % 4 == 3 { 255 } else { shade }),
    0.1,
  )
}

///|
fn over(x0 : Double, y0 : Double, x1 : Double, y1 : Double) -> Aabb2 {
  { min: vec2(x0, y0), max: vec2(x1, y1), }
}

///|
/// A template's drawing with two sheets.
fn two_sheets() -> Drawing raise {
  let d = made("iso-a4-part")
  let sheets = d.stored("sheets")
  guard! sheets[0] is Object(first)
  let second = first.copy()
  second["id"] = id_json(77UL)
  second["name"] = "Second"
  d.with_fields([("sheets", Json::array([sheets[0], Json::object(second)]))])
}

///|
fn pictures(d : Drawing, sheet : Int32) -> Array[(String, Picture)] raise {
  let shown = d.picture(
    d.sheets[sheet].id,
    () => Err(Invalid("no bodies")),
    () => Err(Invalid("no design")),
    None,
  )
  let out = []
  for group in shown.scene.groups {
    for item in group.items {
      if item is Picture(picture) {
        out.push((group.kind.name(), picture))
      }
    }
  }
  out
}

///|
test "a file is kept once and goes with the last that shows it" {
  let ids = IdSource::seeded(3UL)
  let d = two_sheets()
  let (one, two) = (d.sheets[0].id, d.sheets[1].id)
  let file = a_png(30, 20, 9)
  let (d, a) = d.add_image(one, file, over(10.0, 20.0, 40.0, 40.0), ids)
  let (d, b) = d.add_image(two, file, over(10.0, 20.0, 25.0, 30.0), ids)
  assert_eq(d.images.length(), 1)
  let (d, set) = d.set_logo("title", Some(file), ids)
  assert_eq(set, [one, two])
  assert_eq(d.images.length(), 1)
  let d = d.remove_image(a)
  let d = d.remove_image(b)
  assert_eq(d.files().map(f => f.1), [file])
  let (d, _) = d.set_logo("title", None, ids, sheets=[one])
  assert_eq(d.images.length(), 1)
  // The last goes with its sheet.
  assert_eq(d.remove_sheet(two).images.length(), 0)
  let (d, _) = d.set_logo("title", None, ids)
  assert_eq(d.images.length(), 0)
  assert_true(!d.to_json().stringify().contains("image"))
}

///|
test "images are set aside where they are stored, and come back" {
  let ids = IdSource::seeded(3UL)
  let d = two_sheets()
  let one = d.sheets[0].id
  let file = a_png(30, 20, 9)
  let (d, _) = d.add_image(one, file, over(10.0, 20.0, 40.0, 40.0), ids)
  let (d, _) = d.set_logo("title", Some(a_png(4, 4, 80)), ids, sheets=[one])
  let json = d.to_json()
  guard! json
    is Object(
      {
        "image_files": Array([_, _]),
        "placed_images": Array([_]),
        "logo_cells": Array([Object({ "cell": String("title"), .. })]),
        ..
      } as fields,
    )
  assert_true(!fields.contains("images") && !fields.contains("sheet_images"))
  let files = d.files()
  let with_files = Drawing::read(json, files=part => {
    files.iter().find_first(f => f.0 == part).map(f => f.1)
  })
  assert_eq(with_files.to_json(), json)
  assert_eq(pictures(with_files, 0).length(), 2)
  // Without the files they are told as missing, and still kept.
  let without = Drawing::read(json)
  assert_eq(without.to_json(), json)
  let shown = without.picture(
    one,
    () => Err(Invalid("no bodies")),
    () => Err(Invalid("no design")),
    None,
  )
  assert_true(shown.missing.contains("2 pictures whose files weren't read"))
  let said = try Drawing::read(json, files=_ => None) catch {
    e => e.message()
  } noraise {
    _ => ""
  }
  assert_true(said.has_suffix("is missing"))
  // A logo whose cell is gone, and a file nothing then uses, are left out.
  let fields = fields.copy()
  fields["logo_cells"] = Json::array(
    d
    .stored("sheets")
    .map(s => {
      guard s is Object({ "id": id, .. }) else { return s }
      let logo : Json = { "sheet": id, "cell": "gone", "image": id }
      logo
    }),
  )
  assert_eq(Drawing::read(Json::object(fields)).images.length(), 1)
}

///|
test "a logo stands in the middle of its cell's room, in its own shape" {
  let ids = IdSource::seeded(3UL)
  let d = two_sheets()
  let one = d.sheets[0].id
  let (d, _) = d.set_logo("title", Some(a_png(30, 10, 9)), ids, sheets=[one])
  let (d, own) = d.add_image(
    one,
    a_png(5, 5, 9),
    over(10.0, 60.0, 20.0, 70.0),
    ids,
  )
  guard! pictures(d, 0) is [("sheet_image", placed), ("title_block", logo)]
  assert_eq((placed.source, placed.named), (own, own))
  assert_eq(logo.source, 1UL)
  let size = logo.rect.size()
  assert_true((size.x / size.y - 3.0).abs() < 1.0e-12)
  // At its sheet's own resolution, and at another.
  let (covers, w, h, rows) = placed.pixels(dpi=50.8)
  assert_eq((w, h, rows.length()), (20, 20, 1600))
  assert_eq(covers, over(10.0, 60.0, 20.0, 70.0))
}

///|
test "what is off the paper is not in a file" {
  let ids = IdSource::seeded(3UL)
  let d = two_sheets()
  let one = d.sheets[0].id
  let add = (rect : Aabb2) => {
    let (d, _) = d.add_image(one, a_png(8, 4, 9), rect, ids)
    pictures(d, 0)[0].1.on_page(vec2(210.0, 297.0))
  }
  guard! add(over(-1.0, 2.0, 1.0, 3.0)) is Some(half)
  assert_eq((half.width, half.height), (13, 12))
  assert_true(half.covers.min.x < 0.0 && half.covers.min.x > -0.0847)
  assert_true(add(over(-3.0, 2.0, -1.0, 3.0)) is None)
}

///|
test "a DXF leaves pictures out, a PDF and an SVG have them" {
  let ids = IdSource::seeded(3UL)
  let d = two_sheets()
  let one = d.sheets[0].id
  let (d, _) = d.add_image(one, a_png(8, 4, 9), over(1.0, 2.0, 3.0, 3.0), ids)
  let scene : Scene = {
    size: vec2(210.0, 297.0),
    groups: [
      { object: 1UL, kind: SheetImage, items: [Picture(pictures(d, 0)[0].1)], },
    ],
  }
  assert_eq(scene.pictures(), 1)
  assert_true(!scene.to_dxf(_ => 0.5).contains("LWPOLYLINE"))
  let svg = scene.to_svg()
  assert_true(
    svg.contains(
      "<image x=\"1\" y=\"293.984\" width=\"2.032\" height=\"1.016\"",
    ),
  )
}

///|
test "a PDF has a picture's cover beside it, when it has one" {
  let ids = IdSource::seeded(3UL)
  let d = two_sheets()
  let one = d.sheets[0].id
  let thin = @pixels.to_png(1, 1, b"\x09\x09\x09\x80", 0.1)
  let (d, _) = d.add_image(one, a_png(8, 4, 9), over(1.0, 2.0, 3.0, 3.0), ids)
  let (d, _) = d.add_image(one, thin, over(5.0, 2.0, 6.0, 3.0), ids)
  let shown = d.picture(
    one,
    () => Err(Invalid("no bodies")),
    () => Err(Invalid("no design")),
    None,
  )
  let pdf = pdf_of([{ ..shown, missing: [], }], "t")
  let text = String::from_array(
    pdf.to_array().map(b => b.to_int().unsafe_to_char()),
  )
  assert_eq(text.split("/Subtype /Image").count(), 4)
  assert_eq(text.split("/SMask").count(), 2)
  assert_true(text.contains("/XObject << /Im0 "))
}

///|
test "what an image may not be" {
  let ids = IdSource::seeded(3UL)
  let d = two_sheets()
  let one = d.sheets[0].id
  let file = a_png(3, 3, 9)
  let said = (run : () -> Unit raise DrawingError) => {
    try run() catch {
      e => e.message()
    } noraise {
      _ => "nothing"
    }
  }
  let add = (bytes : Bytes, rect : Aabb2) => {
    said(() => ignore(d.add_image(one, bytes, rect, ids)))
  }
  assert_eq(
    add(b"GIF89a", over(0.0, 0.0, 1.0, 1.0)),
    "the file isn't a PNG or JPEG",
  )
  assert_true(
    add(file, over(5.0, 0.0, 5.0, 1.0)).has_suffix(
      "its rectangle has a size and is at most 5000 mm on paper",
    ),
  )
  assert_eq(
    add(Bytes::make((4 << 20) + 1, 0), over(0.0, 0.0, 1.0, 1.0)),
    "the file is over 4 MiB",
  )
  assert_eq(
    said(() => ignore(d.set_logo("nothing", Some(file), ids))),
    "no sheet's title block has a cell named `nothing`",
  )
  let symbol = d.sheets[0].title_block.unwrap().cells
    .iter()
    .find_first(c => c.kind is Symbol)
    .unwrap().name
  assert_eq(
    said(() => ignore(d.set_logo(symbol, Some(file), ids))),
    "`\{symbol}` isn't a text cell",
  )
}

///|
test "a template brings its logos, once" {
  let ids = IdSource::seeded(3UL)
  let file = a_png(30, 10, 9)
  let (from, _) = two_sheets().set_logo("title", Some(file), ids)
  let (from, _) = from.add_image(
    from.sheets[0].id,
    file,
    over(1.0, 1.0, 4.0, 2.0),
    ids,
  )
  let template = read_template(from.as_template().to_file())
  assert_eq(template.sheet_images.length(), 0)
  assert_eq(template.files().map(f => f.1), [file])
  let new = template.from_template("New", [], ids)
  assert_eq(new.logos().length(), 2)
  assert_eq(pictures(new, 1).length(), 1)
  // A drawing that has the file already takes no second one.
  let d = made("iso-a4-part")
  let (d, _) = d.add_image(d.sheets[0].id, file, over(1.0, 1.0, 4.0, 2.0), ids)
  let (d, changed) = d.apply_template(template, ids)
  assert_true(changed[0].title_block && !changed[0].paper)
  assert_eq(d.images.length(), 1)
  assert_eq(d.logos().length(), 1)
  let (_, changed) = d.apply_template(template, ids)
  assert_eq(changed.length(), 0)
  // Another title block takes its logo away.
  let (d, _) = d.apply_template(made("iso-a4-part"), ids)
  assert_eq(d.logos().length(), 0)
}
