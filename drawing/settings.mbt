// Ported from crates/engine/src/cmd/drawing.rs (drawing.set), crates/doc/src/drafting_profile.rs and
// the checks of a drawing's settings in crates/doc/src/drawing.rs.

///|
/// The longest language tag.
const MAX_LANGUAGE_CHARS : Int32 = 35

///|
/// The longest name of a font family, in bytes.
const MAX_FONT_NAME : Int32 = 1024

///|
/// How a drawing writes the lengths of its dimensions.
#derive(Eq, Debug)
pub(all) enum LengthFormat {
  Decimal
  /// Inches as a whole number and a fraction rounded to 1/2, 1/4, … 1/64, where the drawing's unit
  /// is the inch.
  FractionalInch(Int32)
}

///|
/// Changes of a drawing's own settings; what is `None` stays.
pub(all) struct DrawingSettings {
  name : String?
  /// A built-in drafting profile's id (`drafting_profiles`): how its numbers are written.
  profile : String?
  /// The content's language, a BCP 47 tag.
  language : String?
  /// One length unit such as "mm", or "follow_model".
  units : String?
  projection : Projection?
  /// Whether its views wait for an update when the model changes. This port only saves it: when to
  /// draw a view again is the caller's.
  deferred : Bool?
  /// The font family its text is set in; "" is the built-in font.
  font : String?
  /// The height of its dimensions' texts.
  text_height_mm : Double?
  line_group : LineGroup?
  /// Whether its views draw the edges where faces meet smoothly.
  tangent_edges : Bool?
  /// What new revisions count from, 0 or 1.
  revisions_from : Int32?
  /// Whether a deleted view's letter is given again.
  letters_again : Bool?
  length_format : LengthFormat?
}

///|
/// No changes, for `{ ..DrawingSettings::none(), name: … }`.
pub fn DrawingSettings::none() -> DrawingSettings {
  {
    name: None,
    profile: None,
    language: None,
    units: None,
    projection: None,
    deferred: None,
    font: None,
    text_height_mm: None,
    line_group: None,
    tangent_edges: None,
    revisions_from: None,
    letters_again: None,
    length_format: None,
  }
}

///|
/// The built-in drafting profiles: each one's id and the name people see. The first is the default.
pub fn drafting_profiles() -> Array[(String, String)] {
  [
    ("iso_decimal_point", "ISO, decimal point"),
    ("iso_129_1", "ISO 129-1"),
    ("asme_y14_5", "ASME Y14.5"),
  ]
}

///|
/// The record of a built-in drafting profile, as a drawing keeps its copy.
fn profile_record(id : String) -> Json raise DrawingError {
  let asme = id == "asme_y14_5"
  for one in drafting_profiles() {
    guard one.0 == id else { continue }
    let record : Map[String, Json] = {
      "id": Json::string(id),
      "version": if asme {
        2
      } else {
        1
      },
      "name": Json::string(one.1),
      "edition": if asme {
        "ASME Y14.5-2018"
      } else {
        "ISO 129-1:2018"
      },
      "number": {
        "marker": if id == "iso_129_1" {
          "comma"
        } else {
          "point"
        },
        "groups": false,
        "leading_zero": true,
        "trailing_zeros": Json::boolean(!asme),
        "ties": "half_even",
      },
      "length_decimals": 2,
      "angle_decimals": 2,
      "tolerance_decimals": 2,
      "repeat": if asme {
        "x"
      } else {
        "times"
      },
    }
    if asme {
      record["trailing_zeros_outside_mm"] = true
      record["border_zones"] = {
        "cap_mm": 6,
        "min_cap_mm": 6,
        "strip_mm": 10,
        "tight_strip_mm": 8.5,
      }
    }
    return Json::object(record)
  }
  raise Invalid("unknown drafting profile id")
}

///|
/// The drawing with its settings changed.
pub fn Drawing::set_settings(
  self : Drawing,
  settings : DrawingSettings,
) -> Drawing raise DrawingError {
  let changes : Array[(String, Json)] = []
  if settings.profile is Some(id) {
    changes.push(("drafting_profile", profile_record(id)))
    changes.push(("sheets", self.sheets_with_own_zones()))
  }
  if settings.name is Some(name) {
    changes.push(("name", Json::string(name)))
  }
  if settings.language is Some(language) {
    changes.push(("language", Json::string(language)))
  }
  if settings.units is Some(units) {
    let units : Json = if units == "follow_model" {
      "follow_model"
    } else {
      { "fixed": { "unit": Json::string(units) } }
    }
    changes.push(("units", units))
  }
  if settings.projection is Some(projection) {
    changes.push(("projection", Json::string(projection.name())))
  }
  if settings.deferred is Some(deferred) {
    changes.push(("updates", if deferred { "deferred" } else { null }))
  }
  if settings.line_group is Some(group) {
    changes.push(("line_group", Json::string(group.name())))
  }
  if settings.tangent_edges is Some(shown) {
    changes.push(("tangent_edges", if shown { "show" } else { "hide" }))
  }
  if settings.font is Some(font) {
    // As given too: trimming would hide a line's end.
    check_font_family(font)
    let font = font.trim().to_owned()
    changes.push(("font", if font == "" { null } else { Json::string(font) }))
  }
  if settings.text_height_mm is Some(height) {
    check_text_height(height)
    changes.push(("text_height", number(height)))
  }
  if settings.letters_again is Some(again) {
    let letters : Json = if again && self.letters_given == 0 {
      null
    } else {
      {
        "reuse": Json::boolean(again),
        "given": number(self.letters_given.to_double()),
      }
    }
    changes.push(("view_letters", letters))
  }
  match settings.length_format {
    Some(Decimal) => changes.push(("length_format", null))
    Some(FractionalInch(denominator)) =>
      changes.push(
        (
          "length_format",
          {
            "fractional_inch": {
              "denominator": number(denominator.to_double()),
            },
          },
        ),
      )
    None => ()
  }
  let next = self.with_fields(changes)
  match settings.revisions_from {
    Some(start) => next.count_revisions_from(start)
    None => next
  }
}

///|
/// Checks the settings of a stored drawing.
fn check_settings(fields : Map[String, Json]) -> Unit raise DrawingError {
  let language = as_text(needed(fields, "language"), "the drawing's language")
  require(
    is_language_tag(language),
    "the language is not a BCP 47 tag of 2 to \{MAX_LANGUAGE_CHARS} characters (such as `en` or `en-GB`)",
  )
  if given(fields, "font") is Some(json) {
    check_font_family(as_text(json, "the drawing's font")) catch {
      e => raise Invalid("the drawing's font: \{e.message()}")
    }
  }
  if given(fields, "text_height") is Some(json) {
    check_text_height(as_number(json, "the drawing's text height"))
  }
  match given(fields, "units") {
    None | Some(String("follow_model")) => ()
    Some(Object({ "fixed": Object({ "unit": String(unit), .. }), .. })) =>
      require(
        unit.trim() == unit &&
        @expr.unit_info(@expr.canonical_unit(unit)) is Some((Length, _)),
        "the drawing's unit is not a length unit (such as `mm` or `in`)",
      )
    _ => raise Invalid("unknown units of the drawing")
  }
  match given(fields, "updates") {
    None | Some(String("automatic" | "deferred")) => ()
    _ => raise Invalid("`updates` is automatic or deferred")
  }
  match given(fields, "length_format") {
    None | Some(String("decimal")) => ()
    Some(
      Object(
        {
          "fractional_inch": Object(
            { "denominator": Number(2 | 4 | 8 | 16 | 32 | 64, ..), .. },
          ),
          ..
        },
      ),
    ) => ()
    _ =>
      raise Invalid(
        "the drawing's length format rounds to 1/2, 1/4, 1/8, 1/16, 1/32 or 1/64",
      )
  }
}

///|
/// The one font family this port sets a drawing's text in.
const BUILT_IN_FONT : String = "Liberation Sans"

///|
/// The font family the drawing asks for, when it isn't the one its text is set in here.
fn Drawing::other_font(self : Drawing) -> String? {
  match self.record.get("font") {
    Some(String(font)) if !font.trim().is_empty() &&
      font.trim().to_lower() != BUILT_IN_FONT.to_lower() => Some(font)
    _ => None
  }
}

///|
fn check_text_height(mm : Double) -> Unit raise DrawingError {
  require(mm >= 1.0 && mm <= 50.0, "the drawing's text height is 1 to 50 mm")
}

///|
/// Refuses what is no name of a font family: a file above all, which wouldn't travel with the
/// drawing.
fn check_font_family(name : String) -> Unit raise DrawingError {
  require(
    @utf8.encode(name).length() <= MAX_FONT_NAME &&
    !name.iter().any(c => is_control(c)),
    "a font family's name is at most 1024 bytes on one line",
  )
  let lower = name.trim().to_lower()
  let file = lower.contains("/") ||
    lower.contains("\\") ||
    [".ttf", ".otf", ".ttc", ".otc"].iter().any(end => lower.has_suffix(end))
  require(
    !file,
    "`\{name}` is a file: drawings name fonts by family, so they travel",
  )
}
