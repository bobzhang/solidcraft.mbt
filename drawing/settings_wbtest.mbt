// Ported from crates/engine/src/cmd/drawing_tests.rs and crates/doc/src/drawing_tests.rs: a drawing's
// own settings.

///|
fn a_new_drawing() -> Drawing raise DrawingError {
  Drawing::new("D", a_sheet("a3"), None, Third, [], IdSource::seeded(4))
}

///|
fn changed(
  d : Drawing,
  settings : DrawingSettings,
) -> Drawing raise DrawingError {
  d.set_settings(settings)
}

///|
test "a drawing's settings are saved and read again" {
  let none = DrawingSettings::none()
  let d = changed(a_new_drawing(), {
    ..none,
    name: Some("Plate"),
    language: Some("de-DE"),
    units: Some("in"),
    projection: Some(First),
    deferred: Some(true),
    font: Some("  DejaVu Sans "),
    text_height_mm: Some(5),
    line_group: Some(Mm0_7),
    tangent_edges: Some(true),
    revisions_from: Some(0),
    letters_again: Some(false),
    length_format: Some(FractionalInch(32)),
  })
  let read = Drawing::read(d.to_json())
  assert_eq(read.name, "Plate")
  let stored = (key : String) => read.record.get(key)
  assert_eq(stored("language"), Some(Json::string("de-DE")))
  assert_eq(stored("units"), Some({ "fixed": { "unit": "in" } }))
  assert_eq(stored("projection"), Some(Json::string("first")))
  assert_eq(stored("updates"), Some(Json::string("deferred")))
  assert_eq(stored("font"), Some(Json::string("DejaVu Sans")))
  assert_eq(stored("text_height"), Some(number(5)))
  assert_eq(stored("line_group"), Some(Json::string("0.7")))
  assert_eq(stored("tangent_edges"), Some(Json::string("show")))
  assert_eq(stored("view_letters"), Some({ "reuse": false, "given": 0 }))
  assert_eq(
    stored("length_format"),
    Some({ "fractional_inch": { "denominator": 32 } }),
  )
  assert_eq(read.next_revision(), "0")
  // What is usual isn't saved.
  let back = changed(read, {
    ..none,
    units: Some("follow_model"),
    deferred: Some(false),
    font: Some(" "),
    revisions_from: Some(1),
    letters_again: Some(true),
    length_format: Some(Decimal),
  })
  for key in ["updates", "font", "revisions", "view_letters", "length_format"] {
    assert_true(back.record.get(key) is None)
  }
  assert_eq(back.record.get("units"), Some(Json::string("follow_model")))
  assert_eq(back.next_revision(), "1")
}

///|
test "a profile is copied, and the sheets take its zones" {
  let none = DrawingSettings::none()
  for one in drafting_profiles() {
    let d = changed(a_new_drawing(), { ..none, profile: Some(one.0), })
    guard! d.record.get("drafting_profile") is Some(Object(kept))
    assert_eq(kept.get("name"), Some(Json::string(one.1)))
    assert_eq(d.zones is Some(_), one.0 == "asme_y14_5")
    ignore(Drawing::read(d.to_json()))
  }
  assert_true(
    refused_as("unknown drafting profile id", () => {
      ignore(changed(a_new_drawing(), { ..none, profile: Some("din"), }))
    }),
  )
}

///|
test "settings out of their limits are refused" {
  let none = DrawingSettings::none()
  let d = a_new_drawing()
  for tag in ["", "e", "en_GB", "en-", "1n", "x-private", "abcdefghi", "en--GB"] {
    assert_true(
      refused_as("BCP 47", () => {
        ignore(changed(d, { ..none, language: Some(tag), }))
      }),
    )
  }
  for tag in ["en", "en-GB", "zh-Hans-CN", "sl-rozaj-biske-1994"] {
    ignore(changed(d, { ..none, language: Some(tag), }))
  }
  for unit in ["kg", "deg", "", " mm", "parsnip"] {
    assert_true(
      refused_as("not a length unit", () => {
        ignore(changed(d, { ..none, units: Some(unit), }))
      }),
    )
  }
  for font in ["a/b", "C:\\x", "Arial.TTF", "mine.otc "] {
    assert_true(
      refused_as("is a file", () => {
        ignore(changed(d, { ..none, font: Some(font), }))
      }),
    )
  }
  assert_true(
    refused_as("on one line", () => {
      ignore(changed(d, { ..none, font: Some("Arial\n"), }))
    }),
  )
  for height in [0.99, 50.5, -1.0, @double.not_a_number] {
    assert_true(
      refused_as("text height is 1 to 50 mm", () => {
        ignore(changed(d, { ..none, text_height_mm: Some(height), }))
      }),
    )
  }
  for denominator in [0, 1, 3, 128] {
    assert_true(
      refused_as("rounds to 1/2", () => {
        ignore(
          changed(d, {
            ..none,
            length_format: Some(FractionalInch(denominator)),
          }),
        )
      }),
    )
  }
  assert_true(
    refused_as("numbers start at 0 or 1", () => {
      ignore(changed(d, { ..none, revisions_from: Some(2), }))
    }),
  )
  assert_true(
    refused_as("name is 1 to", () => {
      ignore(changed(d, { ..none, name: Some(" "), }))
    }),
  )
}

///|
test "a sheet says that its text is set in another font" {
  let none = DrawingSettings::none()
  let said = (font : String) => {
    let d = changed(a_new_drawing(), { ..none, font: Some(font), })
    d.picture(
      d.sheets[0].id,
      reader(hole_model([])),
      () => Err(Invalid("no subject")),
      None,
    ).to_check
  }
  assert_eq(said("Arial"), [
    "the drawing's font `Arial` isn't here: its text is set in Liberation Sans",
  ])
  assert_eq(said(""), [])
  assert_eq(said("liberation sans"), [])
}
