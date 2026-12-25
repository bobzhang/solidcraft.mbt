// The flat pattern of a sheet metal body as files for the shop. Ported from
// crates/engine/src/cmd/sheet.rs (`dxf_options`): what an export is asked for.

///|
extend @values.Vec2 with @geom.Vec2Geom::{angle, dist, normalized, perp}

///|
extend @values.Loop2 with @profile.Loop2Geom::{contains}

///|
extend @values.Seg2 with @profile.Seg2Geom::{distance_to, end, mid, start}

///|
using @values {type Vec2, type Loop2, vec2}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// Why there is no file.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// The words of the refusal.
pub fn Refused::message(self : Refused) -> String {
  let Refused(why) = self
  why
}

///|
pub impl Show for Refused with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// How the file of a flat pattern is written.
pub(all) struct Options {
  /// In inches, else in millimetres.
  inches : Bool
  /// Ellipses and splines as arcs and lines within a thousandth of a millimetre, else as they are.
  arcs : Bool
  /// Letters as single contours to mark, else as cuts.
  etch : Bool
  /// The height in millimetres of the note beside each bend.
  bend_notes : Double?
  bend_lines : Bool
  /// Letters and notes.
  markings : Bool
  /// Everything on layer 0.
  one_layer : Bool
  /// What a shop has for its layers.
  profile : Profile?
}

///|
/// What is asked for where nothing is.
pub fn Options::new() -> Options {
  {
    inches: false,
    arcs: false,
    etch: false,
    bend_notes: None,
    bend_lines: true,
    markings: true,
    one_layer: false,
    profile: None,
  }
}

///|
/// The options of `sheet.export_dxf`: units, curves, text, note_height, bend_notes, bend_lines,
/// markings, layers, hardware_notes and profile.
pub fn Options::read(asked : Json) -> Options raise Refused {
  let fields : Map[String, Json] = if asked is Object(fields) {
    fields
  } else {
    Map([])
  }
  let given : (String) -> Json? = key => {
    match fields.get(key) {
      Some(Null) => None
      other => other
    }
  }
  // One of two words, in any case; `true` for the second.
  let second = (value : Json?, a : String, b : String, why : String) => {
    match value {
      None => false
      Some(String(word)) if word.to_lower() == a => false
      Some(String(word)) if word.to_lower() == b => true
      _ => raise Refused(why)
    }
  }
  let word : (String) -> Json? = key => {
    match given(key) {
      Some(String(_)) as value => value
      _ => None
    }
  }
  let flag = (key : String, otherwise : Bool) => {
    match given(key) {
      None => otherwise
      Some(True) => true
      Some(False) => false
      _ => raise Refused("`\{key}` must be true or false")
    }
  }
  let inches = second(
    word("units"),
    "mm",
    "inches",
    "`units` must be mm or inches",
  )
  let arcs = second(
    word("curves"),
    "exact",
    "arcs",
    "`curves` must be exact or arcs",
  )
  let etch = second(given("text"), "cut", "etch", "`text` must be cut or etch")
  let height = match given("note_height") {
    None => 3.0
    Some(Number(mm, ..)) if mm >= 0.1 && mm <= 100.0 => mm
    _ => raise Refused("`note_height` must be a number of mm from 0.1 to 100")
  }
  let bend_notes = if flag("bend_notes", false) { Some(height) } else { None }
  let bend_lines = flag("bend_lines", true)
  let markings = flag("markings", true)
  let one_layer = second(
    given("layers"),
    "roles",
    "single",
    "`layers` must be roles or single",
  )
  // No body here has press-in hardware to note.
  flag("hardware_notes", false) |> ignore
  let profile = match given("profile") {
    None => None
    Some(Object(_) as value) =>
      Some(Profile::read(value)) catch {
        Refused(why) => raise Refused("`profile`: \{why}")
      }
    _ => raise Refused("`profile` must be a profile object")
  }
  if profile is Some(_) && one_layer {
    raise Refused(
      "`layers: single` writes everything on layer 0 and a `profile` gives each role its layer: use one of them",
    )
  }
  { inches, arcs, etch, bend_notes, bend_lines, markings, one_layer, profile, }
}
